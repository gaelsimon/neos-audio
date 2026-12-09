import Foundation
import NeosDomain

@Observable
@MainActor
final class GroupViewModel {
    private let service: any AudioService
    private let state: AppState
    private let groupVolumeTask = CancellableTaskHandle()
    @ObservationIgnored private var memberVolumeTasks: [Int: CancellableTaskHandle] = [:]
    private let memberVolumesLoadTask = CancellableTaskHandle()
    private let loadGroupsTask = CancellableTaskHandle()
    private let createGroupTask = CancellableTaskHandle()
    private let ungroupTask = CancellableTaskHandle()
    private let renameTask = CancellableTaskHandle()
    private let groupsTracker = RequestTracker()

    var selectedMemberPIDs: Set<Int> = []
    private(set) var isLoadingGroups = false
    private(set) var isCreatingGroup = false
    private(set) var isUngrouping = false

    /// The amp often fails or times out set_group while the group forms anyway; it settles within a second.
    private let groupSettleDelay: Duration

    init(service: any AudioService, state: AppState, groupSettleDelay: Duration = .seconds(1)) {
        self.service = service
        self.state = state
        self.groupSettleDelay = groupSettleDelay
    }

    func loadGroups() {
        let requestID = groupsTracker.next()
        isLoadingGroups = true
        loadGroupsTask.replace(with: Task {
            do {
                let groups = try await service.getGroups()
                guard groupsTracker.isCurrent(requestID), !Task.isCancelled else { return }
                state.setGroups(groups)
            } catch {
                guard groupsTracker.isCurrent(requestID), !Task.isCancelled else { return }
                state.setError(.groupFailed(error.localizedDescription))
            }
            guard groupsTracker.isCurrent(requestID), !Task.isCancelled else { return }
            isLoadingGroups = false
        })
    }

    /// Re-reads players and groups from the device and reclassifies them; a plain `loadGroups`
    /// drops the pair/multi-room split whenever the group set changes.
    func refresh() {
        let requestID = groupsTracker.next()
        isLoadingGroups = true
        loadGroupsTask.replace(with: Task {
            do {
                try await service.refreshSpeakers()
            } catch {
                guard groupsTracker.isCurrent(requestID), !Task.isCancelled else { return }
                state.setError(.groupFailed(error.localizedDescription))
            }
            guard groupsTracker.isCurrent(requestID), !Task.isCancelled else { return }
            isLoadingGroups = false
        })
    }

    /// The multi-room group `leaderPID` already leads; HEOS replaces a group with what is ticked, so its members start ticked.
    func existingGroup(ledBy leaderPID: Int) -> SpeakerGroup? {
        state.groups.first { group in
            state.multiRoomGroupIDs.contains(group.gid) && group.players.contains { $0.pid == leaderPID && $0.role == .leader }
        }
    }

    func prepareForm(leaderPID: Int?) {
        guard let leaderPID, let group = existingGroup(ledBy: leaderPID) else {
            selectedMemberPIDs = []
            return
        }
        let groupable = Set(state.groupablePlayers.map(\.pid))
        selectedMemberPIDs = Set(group.players.map(\.pid).filter { $0 != leaderPID && groupable.contains($0) })
    }

    func createGroup(leaderPID: Int) {
        let memberPIDs = Array(selectedMemberPIDs.filter { $0 != leaderPID })
        guard !memberPIDs.isEmpty else { return }
        isCreatingGroup = true
        createGroupTask.replace(with: Task {
            do {
                try await service.createGroup(leaderPID: leaderPID, memberPIDs: memberPIDs)
                guard !Task.isCancelled else { return }
                selectedMemberPIDs = []
                refresh()
            } catch {
                guard !Task.isCancelled else { return }
                if await groupsAfterSettling().contains(where: { $0.leads(leaderPID, over: memberPIDs) }) {
                    selectedMemberPIDs = []
                    refresh()
                } else {
                    state.setError(.groupFailed(error.localizedDescription))
                }
            }
            guard !Task.isCancelled else { return }
            isCreatingGroup = false
        })
    }

    func ungroup(pid: Int) {
        isUngrouping = true
        ungroupTask.replace(with: Task {
            do {
                try await service.ungroup(pid: pid)
                guard !Task.isCancelled else { return }
                refresh()
            } catch {
                guard !Task.isCancelled else { return }
                if await groupsAfterSettling().contains(where: { $0.leader?.pid == pid }) {
                    state.setError(.groupFailed(error.localizedDescription))
                } else {
                    refresh()
                }
            }
            guard !Task.isCancelled else { return }
            isUngrouping = false
        })
    }

    /// Short enough to show whole in the player bar.
    static let maxGroupNameLength = 24

    /// Keeps the name here for this set of speakers and offers it to the devices; a device that
    /// refuses it changes nothing on screen.
    func renameGroup(_ group: SpeakerGroup, to name: String) {
        let trimmed = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maxGroupNameLength))
        state.setGroupAlias(trimmed, for: group)
        guard !trimmed.isEmpty else { return }
        renameTask.replace(with: Task {
            do {
                try await service.renameGroup(gid: group.gid, name: trimmed)
            } catch {
                guard !Task.isCancelled else { return }
                state.reportNonFatal(source: "group.rename", message: error.localizedDescription)
            }
        })
    }

    /// Re-reads the groups once the amp has had time to apply a set_group it did not acknowledge.
    private func groupsAfterSettling() async -> [SpeakerGroup] {
        try? await Task.sleep(for: groupSettleDelay)
        guard !Task.isCancelled, let groups = try? await service.getGroups() else { return state.groups }
        state.setGroups(groups)
        return groups
    }

    func setGroupVolume(gid: Int, level: Int) {
        let level = withinTheVolumeLimit(level)
        groupVolumeTask.replace(with: Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            do {
                try await service.setGroupVolume(gid: gid, level: level)
            } catch {
                state.setError(.groupFailed(error.localizedDescription))
            }
        })
    }

    /// Sets one speaker's volume, debounced per speaker so sliders never cancel each other.
    func setMemberVolume(pid: Int, level: Int) {
        let level = withinTheVolumeLimit(level)
        let handle = memberVolumeTasks[pid] ?? CancellableTaskHandle()
        memberVolumeTasks[pid] = handle
        handle.replace(with: Task {
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            do {
                try await service.setVolume(pid: pid, level: level)
            } catch {
                state.setError(.groupFailed(error.localizedDescription))
            }
        })
    }

    // maxVolume also holds the connected speaker's own limit, which says nothing of the other speakers.
    private func withinTheVolumeLimit(_ level: Int) -> Int {
        min(level, state.playback.volumeLimit ?? 100)
    }

    /// Fetches each member's current volume for the sliders.
    func loadMemberVolumes(for group: SpeakerGroup) {
        memberVolumesLoadTask.replace(with: Task {
            for player in group.players {
                guard !Task.isCancelled else { return }
                if let level = try? await service.getVolume(pid: player.pid) {
                    guard !Task.isCancelled else { return }
                    state.setPlayerVolume(pid: player.pid, level: level)
                }
            }
        })
    }

    func setAdjustingMemberVolume(pid: Int, _ adjusting: Bool) {
        state.setAdjustingVolume(pid: pid, adjusting)
    }
}

private extension SpeakerGroup {
    func leads(_ leaderPID: Int, over memberPIDs: [Int]) -> Bool {
        leader?.pid == leaderPID && memberPIDs.allSatisfy { pid in players.contains { $0.pid == pid } }
    }
}
