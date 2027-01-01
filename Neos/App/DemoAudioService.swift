import Foundation
import NeosDomain

#if DEBUG
/// Stands in for a speaker in demo mode: it answers from the demo's data and keeps what was played, queued and set.
@MainActor
final class DemoAudioService: AudioService, @unchecked Sendable {
    /// Hears of every change, the way a speaker's events reach the app.
    private let state: (any StateUpdater)?
    private let now: () -> Date
    private(set) var playback = DemoDataProvider.opening
    /// When `playback` was last brought up to the present.
    private var clockedAt: Date
    private let trackEnd = CancellableTaskHandle()
    private var volumes: [Int: Int] = [:]
    private var mutedPlayers: Set<Int> = []
    private var groups = DemoDataProvider.groups
    private var favorites = DemoDataProvider.favorites
    private var signedInUser: String? = DemoDataProvider.account

    init(state: (any StateUpdater)? = nil, now: @escaping () -> Date = Date.init) {
        self.state = state
        self.now = now
        clockedAt = now()
        awaitTrackEnd()
    }

    // MARK: - Connection

    func connect(host: String, port: Int, cachedPlayerID: Int?) async throws {}
    func disconnect() async {}

    // MARK: - Discovery

    func discoverDevices() async throws -> [DiscoveredDevice] { [] }
    nonisolated func startContinuousDiscovery() {}
    func stopContinuousDiscovery() async {}

    // MARK: - Player Actions

    func play(pid: Int) async throws {
        change { $0.set(.play) }
    }

    func pause(pid _: Int) async throws {
        change { $0.set(.pause) }
    }

    func stop(pid _: Int) async throws {
        change { $0.set(.stop) }
    }

    func next(pid _: Int) async throws {
        try change { try $0.skip(by: 1) }
    }

    func previous(pid _: Int) async throws {
        try change { try $0.skip(by: -1) }
    }

    func getVolume(pid: Int) async throws -> Int {
        volume(of: pid)
    }

    func setVolume(pid: Int, level: Int) async throws {
        volumes[pid] = level
        publishVolume(of: pid)
        for group in groups where group.players.contains(where: { $0.pid == pid }) {
            state?.setGroupVolume(gid: group.gid, level: self.level(of: group))
        }
    }

    func toggleMute(pid: Int) async throws {
        mutedPlayers.formSymmetricDifference([pid])
        publishMutes()
    }

    func setPlayMode(pid _: Int, repeat repeatMode: RepeatMode, shuffle: ShuffleMode) async throws {
        playback.repeatMode = repeatMode
        playback.shuffleMode = shuffle
        state?.setRepeatMode(repeatMode)
        state?.setShuffleMode(shuffle)
    }

    // MARK: - Queue Actions

    func getQueue(pid: Int, range: ClosedRange<Int>?) async throws -> [QueueItem] {
        guard let range else { return playback.queue }
        return Array(playback.queue.dropFirst(range.lowerBound).prefix(range.count))
    }

    func playQueueItem(pid _: Int, qid: Int) async throws {
        change { $0.play(qid: qid) }
    }

    func removeFromQueue(pid _: Int, qids: [Int]) async throws {
        change { $0.remove(qids: qids) }
    }

    func clearQueue(pid _: Int) async throws {
        change { $0.clear() }
    }

    func moveQueueItem(pid _: Int, from sourceQIDs: [Int], to destQID: Int) async throws {
        change { $0.move(qids: sourceQIDs, to: destQID) }
    }

    // MARK: - Group Actions

    func getGroups() async throws -> [SpeakerGroup] { groups }

    func refreshSpeakers() async throws {
        publishSpeakers()
    }

    /// A speaker that joins leaves the group it was in, and a group left without its leader or its members is gone.
    func createGroup(leaderPID: Int, memberPIDs: [Int]) async throws {
        let joining = [leaderPID] + memberPIDs.filter { $0 != leaderPID }
        let players = joining.compactMap { pid in DemoDataProvider.players.first { $0.pid == pid } }
        guard players.count == joining.count, players.count > 1 else { return }
        groups = groups.compactMap { $0.without(Set(joining)) }
        groups.append(SpeakerGroup(
            gid: leaderPID,
            name: players.map(\.name).joined(separator: " + "),
            players: players.map { GroupPlayer(name: $0.name, pid: $0.pid, role: $0.pid == leaderPID ? .leader : .member) }
        ))
        restorePairs()
        publishSpeakers()
    }

    func ungroup(pid: Int) async throws {
        groups.removeAll { $0.gid == pid }
        if !DemoDataProvider.pairs.contains(where: { $0.gid == pid }) { restorePairs() }
        publishSpeakers()
    }

    /// A pair that left a group is listed again, as a real one is.
    private func restorePairs() {
        let taken = Set(groups.flatMap(\.players).map(\.pid))
        groups.insert(contentsOf: DemoDataProvider.pairs.filter { $0.players.allSatisfy { !taken.contains($0.pid) } }, at: 0)
    }

    /// As the amplifier does it: the speakers keep their proportions going down, and close in on 100 going up.
    func setGroupVolume(gid: Int, level: Int) async throws {
        guard let group = groups.first(where: { $0.gid == gid }) else { return }
        let balance = VolumeBalance(levels: Dictionary(uniqueKeysWithValues: group.players.map { ($0.pid, volume(of: $0.pid)) }))
        volumes.merge(balance.levels(at: level)) { _, new in new }
        group.players.forEach { publishVolume(of: $0.pid) }
        state?.setGroupVolume(gid: gid, level: self.level(of: group))
    }

    func toggleGroupMute(gid: Int) async throws {
        guard let group = groups.first(where: { $0.gid == gid }) else { return }
        let pids = Set(group.players.map(\.pid))
        if isMuted(group) {
            mutedPlayers.subtract(pids)
        } else {
            mutedPlayers.formUnion(pids)
        }
        publishMutes()
    }

    // MARK: - Browse Actions

    func getMusicSources() async throws -> [MusicSource] {
        signedInUser == nil ? DemoDataProvider.sourcesWithServicesRefused(signedIn: false) : DemoDataProvider.musicSources
    }

    func browseSource(sid: Int, range: ClosedRange<Int>?) async throws -> BrowseResult {
        if let items = DemoCatalog.root(of: sid) {
            return DemoCatalog.page(items, range)
        }
        switch sid {
        case HEOSConstants.favoritesSID:
            return BrowseResult(
                items: favorites, returned: favorites.count, count: favorites.count, options: [DemoCatalog.removeFavorite]
            )
        case HEOSConstants.historySID:
            return DemoCatalog.page(DemoDataProvider.history, nil)
        case DemoCatalog.deezerSID:
            return DemoCatalog.page(DemoDataProvider.deezerCategories, nil)
        case DemoCatalog.tidalSID:
            return DemoCatalog.page(DemoDataProvider.tidalCategories, nil)
        default:
            return BrowseResult(items: [])
        }
    }

    func browseContainer(sid: Int, cid: String, range: ClosedRange<Int>?) async throws -> BrowseResult {
        if cid == DemoCatalog.brokenCID {
            throw DemoCatalog.Failure()
        }
        return DemoCatalog.page(DemoCatalog.container(sid: sid, cid: cid) ?? [], range)
    }

    func playStation(pid _: Int, sid: Int, cid _: String, mid: String, name: String) async throws {
        change { $0.play(stream: DemoCatalog.station(sid: sid, mid: mid, name: name)) }
    }

    /// The app names the stream from what the user picked: the speaker only knows it is a URL.
    func playURL(pid _: Int, url _: String) async throws {
        change { $0.playURL() }
    }

    func playInput(pid _: Int, input: String) async throws {
        change { $0.play(stream: DemoCatalog.input(input)) }
    }

    func addToQueue(pid _: Int, sid: Int, cid: String, mid: String?, criteria: AddCriteria) async throws {
        let tracks = DemoCatalog.tracks(sid: sid, cid: cid, mid: mid)
        change { $0.add(tracks, criteria) }
    }

    func getHistory(range: ClosedRange<Int>?) async throws -> BrowseResult {
        DemoCatalog.page(DemoDataProvider.history, nil)
    }

    func renamePlaylist(sid: Int, cid: String, name: String) async throws {}
    func deletePlaylist(sid: Int, cid: String) async throws {}

    func setServiceOption(sid: Int, option: Int, params: [String: String]) async throws {
        guard let mid = params["mid"] else { return }
        switch option {
        case ServiceOption.addToFavoritesID where !favorites.contains(where: { $0.mid == mid }):
            favorites.append(DemoCatalog.favorite(named: params["name"] ?? mid, mid: mid, sid: sid))
        case ServiceOption.removeFromFavoritesID:
            favorites.removeAll { $0.mid == mid }
        default:
            break
        }
    }

    // MARK: - Search Actions

    func getSearchCriteria(sid: Int) async throws -> [SearchCriteria] {
        DemoCatalog.criteria(for: sid)
    }

    func search(sid: Int, query: String, scid: Int, range: ClosedRange<Int>?) async throws -> BrowseResult {
        DemoCatalog.page(DemoCatalog.search(sid: sid, scid: scid, query: query), range)
    }

    // MARK: - Account Actions

    func signIn(username: String, password _: String) async throws {
        signedInUser = username
    }

    func signOut() async throws {
        signedInUser = nil
    }

    func checkAccount() async throws -> String? { signedInUser }

    // MARK: - Power Control

    private var receiverZones = ReceiverZones(mainZoneOn: true, zone2On: false, zone2Volume: 40, zone2Muted: false)

    func powerOn() async throws {}
    func powerOff() async throws {}

    func setZone(_ zone: ReceiverZone, on: Bool) async throws {
        switch zone {
        case .main: receiverZones.mainZoneOn = on
        case .zone2: receiverZones.zone2On = on
        }
        state?.setReceiverZones(receiverZones)
    }

    func setZone2Volume(_ level: Int) async throws {
        receiverZones.zone2Volume = level
        state?.setReceiverZones(receiverZones)
    }

    func setZone2Muted(_ muted: Bool) async throws {
        receiverZones.zone2Muted = muted
        state?.setReceiverZones(receiverZones)
    }

    func selectPlayer(pid: Int, host: String) async {
        publishVolume(of: pid)
        publishMutes()
        let isReceiver = host == DemoDataProvider.connectedDevice.host
        state?.setPowerControlHost(isReceiver ? host : nil)
        state?.setReceiverZones(isReceiver ? receiverZones : nil)
    }

    // MARK: - UPnP Transport

    func seek(target: TimeInterval) async throws {
        change { $0.seek(to: Int(target * 1000)) }
    }

    func getPositionInfo() async throws -> PositionInfo? { nil }

    /// An input and a bare URL carry no description of their audio.
    func fetchTrackMetadata() async throws -> TrackMetadata? {
        switch playback.nowPlaying.sid {
        case DemoCatalog.auxSID, DemoCatalog.localMusicSID: nil
        default: playback.stream == nil ? DemoDataProvider.trackQuality : DemoDataProvider.stationQuality
        }
    }

    func getTransportActions() async throws -> Set<String> { [] }

    // MARK: - Playback Sync

    func resyncPlaybackState(pid _: Int) async {
        refresh()
    }

    // MARK: - Time

    /// Applies a command to the playback as it stands now, then tells the app.
    private func change(_ command: (inout DemoPlayback) throws -> Void) rethrows {
        catchUp()
        defer {
            publishPlayback()
            awaitTrackEnd()
        }
        try command(&playback)
    }

    private func catchUp() {
        let present = now()
        playback.elapse(Int(present.timeIntervalSince(clockedAt) * 1000))
        clockedAt = present
    }

    /// The queue moves on by itself when the playing track ends.
    private func awaitTrackEnd() {
        trackEnd.cancel()
        guard playback.playState == .play, playback.duration > 0 else { return }
        let remaining = playback.duration - playback.position
        trackEnd.replace(with: Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(remaining))
            guard !Task.isCancelled else { return }
            self?.refresh()
        })
    }

    /// Brings the playback up to now and tells the app.
    private func refresh() {
        change { _ in
            // Only time has moved.
        }
    }

    // MARK: - What the app hears

    private func publishPlayback() {
        guard let state else { return }
        let media = playback.nowPlaying
        state.setNowPlaying(media)
        let isStation = playback.stream != nil && media.sid != DemoCatalog.auxSID
        state.setNowPlayingOptions(isStation ? [DemoCatalog.addFavorite] : [])
        state.setPlayState(playback.playState)
        state.setQueue(playback.queue)
        if media.mid.isEmpty {
            // Nothing plays any more: the length of the last track must not stay on the timeline.
            state.setProgress(position: 0, duration: 0)
        } else {
            // AppState drops a position of exactly zero near a restart, as the stale first report of a real speaker.
            state.setProgress(position: max(playback.position, 1), duration: playback.duration)
        }
    }

    private func publishVolume(of pid: Int) {
        state?.setPlayerVolume(pid: pid, level: volume(of: pid))
        if pid == state?.selectedPlayerID {
            state?.setVolume(volume(of: pid))
        }
    }

    private func publishMutes() {
        guard let state else { return }
        if let pid = state.selectedPlayerID { state.setMuted(mutedPlayers.contains(pid)) }
        groups.forEach { state.setGroupMuted(gid: $0.gid, muted: isMuted($0)) }
    }

    /// A group is muted once all of its speakers are.
    private func isMuted(_ group: SpeakerGroup) -> Bool {
        group.players.allSatisfy { mutedPlayers.contains($0.pid) }
    }

    private func publishSpeakers() {
        guard let state else { return }
        state.setPlayers(DemoDataProvider.players)
        state.setGroups(groups)
        state.setPairMemberships(DemoDataProvider.pairMemberships)
        // Only the pair the demo opens with is one; any group made since is multi-room.
        state.setMultiRoomGroups(Set(groups.filter { !DemoDataProvider.pairs.contains($0) }.map(\.gid)))
        for group in groups {
            state.setGroupVolume(gid: group.gid, level: level(of: group))
        }
    }

    private func volume(of pid: Int) -> Int {
        volumes[pid] ?? DemoDataProvider.volume(for: pid)
    }

    private func level(of group: SpeakerGroup) -> Int {
        DemoDataProvider.level(of: group) { volume(of: $0) }
    }
}

private extension SpeakerGroup {
    func without(_ leaving: Set<Int>) -> SpeakerGroup? {
        let staying = players.filter { !leaving.contains($0.pid) }
        guard staying.count < players.count else { return self }
        guard staying.count > 1, staying.contains(where: { $0.role == .leader }) else { return nil }
        return SpeakerGroup(gid: gid, name: staying.map(\.name).joined(separator: " + "), players: staying)
    }
}
#endif
