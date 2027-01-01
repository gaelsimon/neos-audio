import Foundation
import NeosDomain

/// Sets the volume of one speaker or of a whole group, on screen first.
@MainActor
final class SpeakerLevels {
    private let service: any AudioService
    private let state: AppState
    private var volumeTasks: [Int: CancellableTaskHandle] = [:]
    private var releaseTasks: [Int: CancellableTaskHandle] = [:]
    private let groupVolumeTask = CancellableTaskHandle()
    private let muteTask = CancellableTaskHandle()
    private let loadTask = CancellableTaskHandle()

    /// Long enough for the answers to the last levels sent, which would pull the slider back.
    private static let releaseDelay: Duration = .milliseconds(300)

    init(service: any AudioService, state: AppState) {
        self.service = service
        self.state = state
    }

    func set(_ level: Int, of pid: Int) {
        let level = withinTheLimit(level)
        state.showVolume(level, of: pid)
        handle(pid, in: &volumeTasks).replace(with: Task {
            do {
                try await service.setVolume(pid: pid, level: level)
            } catch {
                guard !Task.isCancelled else { return }
                state.setError(.groupFailed(error.localizedDescription))
            }
        })
    }

    /// Speaker by speaker: the group's own command forgets their balance on the way down.
    func set(_ level: Int, of group: SpeakerGroup) {
        let level = withinTheLimit(level)
        guard let current = state.volumes(of: group) else {
            setUnread(level, of: group)
            return
        }
        var balance = state.volumeBalances[group.gid] ?? VolumeBalance(levels: current)
        if !balance.holds(for: current) { balance = VolumeBalance(levels: current) }
        state.volumeBalances[group.gid] = balance
        for (pid, target) in balance.levels(at: level) where target != current[pid] {
            set(target, of: pid)
        }
    }

    private func setUnread(_ level: Int, of group: SpeakerGroup) {
        state.groupVolumes[group.gid] = level
        groupVolumeTask.replace(with: Task {
            do {
                try await service.setGroupVolume(gid: group.gid, level: level)
            } catch {
                guard !Task.isCancelled else { return }
                state.setError(.groupFailed(error.localizedDescription))
            }
        })
    }

    private func withinTheLimit(_ level: Int) -> Int {
        max(0, min(level, state.playback.volumeLimit ?? 100))
    }

    /// While a slider is held, what the speakers report does not move it.
    func setAdjusting(_ pids: [Int], _ adjusting: Bool) {
        for pid in pids {
            if adjusting {
                releaseTasks[pid]?.cancel()
                state.setAdjustingVolume(pid: pid, true)
                continue
            }
            handle(pid, in: &releaseTasks).replace(with: Task {
                try? await Task.sleep(for: Self.releaseDelay)
                guard !Task.isCancelled else { return }
                state.setAdjustingVolume(pid: pid, false)
            })
        }
    }

    func toggleMute(of group: SpeakerGroup) {
        let wasMuted = state.groupMutes[group.gid] ?? false
        state.setGroupMuted(gid: group.gid, muted: !wasMuted)
        muteTask.replace(with: Task {
            do {
                try await service.toggleGroupMute(gid: group.gid)
            } catch {
                guard !Task.isCancelled else { return }
                state.setGroupMuted(gid: group.gid, muted: wasMuted)
                state.setError(.groupFailed(error.localizedDescription))
            }
        })
    }

    func load(_ pids: [Int]) {
        loadTask.replace(with: Task {
            for pid in pids {
                guard let level = try? await service.getVolume(pid: pid) else { continue }
                guard !Task.isCancelled else { return }
                state.setPlayerVolume(pid: pid, level: level)
            }
        })
    }

    private func handle(_ pid: Int, in handles: inout [Int: CancellableTaskHandle]) -> CancellableTaskHandle {
        if let handle = handles[pid] { return handle }
        let handle = CancellableTaskHandle()
        handles[pid] = handle
        return handle
    }
}
