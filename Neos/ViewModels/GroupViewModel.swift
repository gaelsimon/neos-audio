import Foundation
import NeosDomain

/// Which speakers play together. A change shows at once, goes to the devices, and stays only if they report it.
@Observable
@MainActor
final class GroupViewModel {
    /// A named set of speakers, to be grouped again in one go.
    struct SavedGroup: Identifiable, Equatable {
        let name: String
        let pids: Set<Int>

        var id: Set<Int> { pids }
    }

    private struct Request: Equatable {
        let companions: Set<Int>
        /// The speakers the answer is checked on: a pair's second speaker may be listed or not.
        let among: Set<Int>
    }

    private let service: any AudioService
    private let state: AppState
    private let levels: SpeakerLevels
    private let loadGroupsTask = CancellableTaskHandle()
    private let requestTask = CancellableTaskHandle()
    private let renameTask = CancellableTaskHandle()
    private let holdTask = CancellableTaskHandle()
    private let groupsTracker = RequestTracker()

    private(set) var isLoadingGroups = false
    /// By leader.
    private var requests: [Int: Request] = [:]
    private var isSendingRequests = false
    /// The layout from before the first of several taps.
    private var heldLayout: [SpeakerSet]?

    /// The chosen speaker left the music it followed: the leader takes its place.
    @ObservationIgnored var onSpeakerChosen: ((Player) -> Void)?

    /// Taps in a row go out as one command.
    private let tapDelay: Duration
    /// The amp often fails or times out set_group while the group forms anyway; it settles within a second.
    private let settleDelay: Duration
    private let holdDelay: Duration
    private static let readsPerRequest = 3

    init(
        service: any AudioService, state: AppState,
        tapDelay: Duration = .milliseconds(350), settleDelay: Duration = .seconds(1), holdDelay: Duration = .milliseconds(900)
    ) {
        self.service = service
        self.state = state
        self.tapDelay = tapDelay
        self.settleDelay = settleDelay
        self.holdDelay = holdDelay
        levels = SpeakerLevels(service: service, state: state)
    }

    // MARK: - Reading

    /// Re-reads players and groups from the device and tells pairs from multi-room groups.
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

    var sets: [SpeakerSet] {
        sets(with: requests.mapValues(\.companions))
    }

    /// As the devices last reported them, held until the taps end so that no row moves under a finger.
    var layout: [SpeakerSet] {
        heldLayout ?? sets(with: [:])
    }

    private func sets(with requests: [Int: Set<Int>]) -> [SpeakerSet] {
        SpeakerSet.all(
            players: state.groupablePlayers.map(\.pid),
            groups: state.groups.filter { state.multiRoomGroupIDs.contains($0.gid) },
            requests: requests
        )
    }

    /// The set the chosen speaker plays in.
    var currentSet: SpeakerSet? {
        sets.first { set in state.selectedPlayerID.map(set.pids.contains) ?? false }
    }

    /// The name given to these speakers, the devices' own for their group, or the speakers one after the other.
    func name(of set: SpeakerSet) -> String {
        if let group = set.group { return state.displayName(for: group) }
        if set.isGroup, let alias = state.groupAliases[GroupNameStore.key(for: set.pids)] { return alias }
        return set.pids.map(speakerName).joined(separator: " + ")
    }

    /// Whether the name is one somebody gave, and not the speakers one after the other.
    func isNamed(_ set: SpeakerSet) -> Bool {
        name(of: set) != set.pids.map(speakerName).joined(separator: " + ")
    }

    /// "Den + 2" for a set nobody named, where there is no room for every speaker.
    func shortName(of set: SpeakerSet) -> String {
        guard set.pids.count > 2, !isNamed(set) else { return name(of: set) }
        return "\(speakerName(set.leaderPID)) + \(set.companionPIDs.count)"
    }

    func speakerName(_ pid: Int) -> String {
        if let player = state.players.first(where: { $0.pid == pid }) { return state.displayName(for: player) }
        return state.groups.flatMap(\.players).first { $0.pid == pid }?.name ?? ""
    }

    // MARK: - Changing

    func join(_ pids: [Int], to leader: Int) {
        request(companions(of: leader).union(pids).subtracting([leader]), with: leader)
    }

    /// Brings the speakers in, or takes them out when they already are, asked for or not.
    func toggle(_ pids: [Int], with leader: Int) {
        if plays(pids, with: leader) {
            pids.forEach(leave)
        } else {
            join(pids, to: leader)
        }
    }

    func plays(_ pids: [Int], with leader: Int) -> Bool {
        companions(of: leader).isSuperset(of: pids)
    }

    func isChanging(_ pids: [Int]) -> Bool {
        sets.contains { !$0.changingPIDs.isDisjoint(with: pids) }
    }

    func leave(_ pid: Int) {
        guard let set = sets.first(where: { $0.companionPIDs.contains(pid) }) else { return }
        request(Set(set.companionPIDs).subtracting([pid]), with: set.leaderPID)
        if pid == state.selectedPlayerID, let leader = state.players.first(where: { $0.pid == set.leaderPID }) {
            onSpeakerChosen?(leader)
        }
    }

    func groupEverySpeaker(with leader: Int) {
        join(state.groupablePlayers.map(\.pid), to: leader)
    }

    func regroup(_ saved: SavedGroup, with leader: Int) {
        request(saved.pids.subtracting([leader]), with: leader)
    }

    func ungroup(leader: Int) {
        let group = state.groups.group(ledBy: leader)
        let isPair = group.map { !state.multiRoomGroupIDs.contains($0.gid) } ?? false
        request([], with: leader, among: isPair ? group.map { Set($0.players.map(\.pid)) } : nil)
    }

    private func companions(of leader: Int) -> Set<Int> {
        Set(sets.first { $0.leaderPID == leader }?.companionPIDs ?? [])
    }

    private func holdLayout() {
        heldLayout = layout
        holdTask.replace(with: Task {
            repeat { try? await Task.sleep(for: holdDelay) } while !Task.isCancelled && !requests.isEmpty
            guard !Task.isCancelled else { return }
            heldLayout = nil
        })
    }

    private func request(_ companions: Set<Int>, with leader: Int, among: Set<Int>? = nil) {
        holdLayout()
        let moving = companions.union([leader])
        // What was asked last wins: a speaker is in one group at a time.
        requests = requests.filter { !companions.contains($0.key) }.mapValues {
            Request(companions: $0.companions.subtracting(moving), among: $0.among)
        }
        requests[leader] = Request(companions: companions, among: among ?? Set(state.groupablePlayers.map(\.pid)))
        sendRequests()
    }

    /// One at a time: the devices answer a set_group by rebuilding groups the next one may touch.
    private func sendRequests() {
        guard !isSendingRequests else { return }
        isSendingRequests = true
        requestTask.replace(with: Task {
            defer { isSendingRequests = false }
            while let leader = requests.keys.min() {
                try? await Task.sleep(for: tapDelay)
                guard !Task.isCancelled else { return }
                guard let request = requests[leader] else { continue }
                let failure = isReported(request, leader: leader) ? nil : await send(request, leader: leader)
                // Changed while it was being sent: the newer one goes out next.
                guard requests[leader] == request else { continue }
                requests[leader] = nil
                if let failure { state.setError(.groupFailed(failure)) }
            }
        })
    }

    /// What went wrong, or nil once the devices report what was asked.
    private func send(_ request: Request, leader: Int) async -> String? {
        var failure: Error?
        do {
            if request.companions.isEmpty {
                try await service.ungroup(pid: leader)
            } else {
                let members = state.players.map(\.pid).filter(request.companions.contains)
                try await service.createGroup(leaderPID: leader, memberPIDs: members)
            }
        } catch {
            failure = error
        }
        var wasRead = false
        for attempt in 0..<Self.readsPerRequest {
            if failure != nil || attempt > 0 { try? await Task.sleep(for: settleDelay) }
            guard !Task.isCancelled else { return nil }
            guard let groups = try? await service.getGroups() else { continue }
            wasRead = true
            state.setGroups(groups)
            guard isReported(request, leader: leader) else { continue }
            noteFormed(groups.group(ledBy: leader), by: request)
            try? await service.refreshSpeakers()
            return nil
        }
        return wasRead ? disagreement(with: request, leader: leader) : failure?.localizedDescription ?? "The speakers did not answer."
    }

    private func isReported(_ request: Request, leader: Int) -> Bool {
        reportedCompanions(of: leader, among: request.among) == request.companions
    }

    private func reportedCompanions(of leader: Int, among pids: Set<Int>) -> Set<Int> {
        state.groups.group(ledBy: leader)?.companions(of: leader, among: pids) ?? []
    }

    /// Made of speakers that were separate, so it is no pair whatever their channels say.
    private func noteFormed(_ group: SpeakerGroup?, by request: Request) {
        guard let group, !request.companions.isEmpty else { return }
        state.noteMultiRoomGroup(group)
    }

    private func disagreement(with request: Request, leader: Int) -> String {
        let reported = reportedCompanions(of: leader, among: request.among)
        let missing = request.companions.subtracting(reported)
        let pids = missing.isEmpty ? reported.subtracting(request.companions) : missing
        let names = state.players.map(\.pid).filter(pids.contains).map(speakerName).joined(separator: ", ")
        return missing.isEmpty ? "Still in the group: \(names)" : "Could not join: \(names)"
    }

    // MARK: - Names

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

    /// The named groups `set` can become: those its leader is part of, as the queue stays with the leader.
    func savedGroups(for set: SpeakerSet) -> [SavedGroup] {
        let groupable = Set(state.groupablePlayers.map(\.pid))
        return state.groupAliases
            .compactMap { key, name in
                let pids = GroupNameStore.pids(of: key)
                guard pids.count > 1, pids.contains(set.leaderPID), pids.isSubset(of: groupable) else { return nil }
                return pids == Set(set.pids) ? nil : SavedGroup(name: name, pids: pids)
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func forget(_ saved: SavedGroup) {
        state.forgetGroupAlias(of: saved.pids)
    }

    // MARK: - Volumes

    func setVolume(_ level: Int, of pid: Int) {
        levels.set(level, of: pid)
    }

    func setVolume(_ level: Int, of group: SpeakerGroup) {
        levels.set(level, of: group)
    }

    func toggleMute(of group: SpeakerGroup) {
        levels.toggleMute(of: group)
    }

    func setAdjustingVolume(of pids: [Int], _ adjusting: Bool) {
        levels.setAdjusting(pids, adjusting)
    }

    func loadVolumes() {
        levels.load(state.players.map(\.pid))
    }

    func loadGroupVolumes() {
        levels.load(state.groups.flatMap(\.players).map(\.pid))
    }
}
