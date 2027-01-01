import Foundation
import NeosDomain

/// Minimal mock conforming to AudioService for ViewModel unit tests.
/// Records calls and returns configurable stub values.
/// Uses @MainActor to avoid data races; tests are @MainActor anyway.
@MainActor
final class MockAudioService: AudioService, @unchecked Sendable {

    // MARK: - Call Recording

    var calls: [String] = []

    // MARK: - Stub Responses

    var playError: Error?
    var pauseError: Error?
    var nextError: Error?
    var previousError: Error?
    var setVolumeError: Error?
    var playModeError: Error?
    var seekError: Error?
    var searchResult: BrowseResult = MockData.searchTracks
    var browseResult: BrowseResult = MockData.deezerRoot
    var historyResult: BrowseResult = MockData.historyRoot
    var queueItems: [QueueItem] = MockData.queueItems
    var queueRangesAsked: [ClosedRange<Int>?] = []
    var groups: [SpeakerGroup] = []
    var searchCriteria: [SearchCriteria] = MockData.searchCriteria
    var getGroupsError: Error?
    var refreshSpeakersError: Error?
    var createGroupError: Error?
    /// What `groups` becomes once a set_group was sent, whatever the answer to it.
    var groupsAfterSetGroup: [SpeakerGroup]?
    var toggleGroupMuteError: Error?
    var ungroupError: Error?
    var removeFromQueueError: Error?
    var playQueueItemError: Error?
    var getQueueError: Error?
    var clearQueueError: Error?
    var signInError: Error?
    var signOutError: Error?
    var accountUser: String?
    var discoveredDevicesList: [DiscoveredDevice] = [MockData.discoveredDevice]
    var discoverError: Error?
    var connectError: Error?
    /// Leading connect() calls that fail before one succeeds, for retry tests.
    var failingConnectAttempts = 0
    var powerOffError: Error?
    var powerOnError: Error?

    // MARK: - Connection

    func connect(host: String, port: Int, cachedPlayerID: Int?) async throws {
        calls.append("connect")
        if failingConnectAttempts > 0 {
            failingConnectAttempts -= 1
            throw connectError ?? NSError(domain: "mock", code: 1)
        }
        if let error = connectError { throw error }
    }

    func disconnect() async {
        calls.append("disconnect")
    }

    func suspend() async {
        calls.append("suspend")
    }

    func resume() async {
        calls.append("resume")
    }

    // MARK: - Discovery

    func discoverDevices() async throws -> [DiscoveredDevice] {
        calls.append("discoverDevices")
        if let error = discoverError { throw error }
        return discoveredDevicesList
    }

    nonisolated func startContinuousDiscovery() {}

    func stopContinuousDiscovery() async {
        calls.append("stopContinuousDiscovery")
    }

    // MARK: - Player Actions

    func play(pid: Int) async throws {
        calls.append("play:\(pid)")
        if let error = playError { throw error }
    }

    func pause(pid: Int) async throws {
        calls.append("pause:\(pid)")
        if let error = pauseError { throw error }
    }

    func stop(pid: Int) async throws {
        calls.append("stop:\(pid)")
    }

    func next(pid: Int) async throws {
        calls.append("next:\(pid)")
        if let error = nextError { throw error }
    }

    func previous(pid: Int) async throws {
        calls.append("previous:\(pid)")
        if let error = previousError { throw error }
    }

    var playerVolume: Int = 50
    /// By pid, ahead of `playerVolume`.
    var playerVolumes: [Int: Int] = [:]
    var getVolumeError: Error?

    func getVolume(pid: Int) async throws -> Int {
        calls.append("getVolume:\(pid)")
        if let error = getVolumeError { throw error }
        return playerVolumes[pid] ?? playerVolume
    }

    func setVolume(pid: Int, level: Int) async throws {
        calls.append("setVolume:\(pid):\(level)")
        if let error = setVolumeError { throw error }
    }

    var toggleMuteError: Error?

    func toggleMute(pid: Int) async throws {
        calls.append("toggleMute:\(pid)")
        if let error = toggleMuteError { throw error }
    }

    func setPlayMode(pid: Int, repeat repeatMode: RepeatMode, shuffle: ShuffleMode) async throws {
        calls.append("setPlayMode:\(pid):\(repeatMode):\(shuffle)")
        if let error = playModeError { throw error }
    }

    // MARK: - Queue Actions

    func getQueue(pid: Int, range: ClosedRange<Int>?) async throws -> [QueueItem] {
        calls.append("getQueue:\(pid)")
        queueRangesAsked.append(range)
        if let error = getQueueError { throw error }
        return queueItems
    }

    func playQueueItem(pid: Int, qid: Int) async throws {
        calls.append("playQueueItem:\(pid):\(qid)")
        if let error = playQueueItemError { throw error }
    }

    func removeFromQueue(pid: Int, qids: [Int]) async throws {
        calls.append("removeFromQueue:\(pid):\(qids)")
        if let error = removeFromQueueError { throw error }
    }

    func clearQueue(pid: Int) async throws {
        calls.append("clearQueue:\(pid)")
        if let error = clearQueueError { throw error }
    }

    func moveQueueItem(pid: Int, from sourceQIDs: [Int], to destQID: Int) async throws {
        calls.append("moveQueueItem:\(pid)")
    }

    // MARK: - Group Actions

    func getGroups() async throws -> [SpeakerGroup] {
        calls.append("getGroups")
        if let error = getGroupsError { throw error }
        return groups
    }

    func refreshSpeakers() async throws {
        calls.append("refreshSpeakers")
        if let error = refreshSpeakersError { throw error }
    }

    func createGroup(leaderPID: Int, memberPIDs: [Int]) async throws {
        calls.append("createGroup:\(leaderPID):\(memberPIDs)")
        groups = groupsAfterSetGroup ?? groups
        if let error = createGroupError { throw error }
    }

    func ungroup(pid: Int) async throws {
        calls.append("ungroup:\(pid)")
        groups = groupsAfterSetGroup ?? groups
        if let error = ungroupError { throw error }
    }

    var renameGroupError: Error?

    func renameGroup(gid: Int, name: String) async throws {
        calls.append("renameGroup:\(gid):\(name)")
        if let error = renameGroupError { throw error }
    }

    func setGroupVolume(gid: Int, level: Int) async throws {
        calls.append("setGroupVolume:\(gid):\(level)")
    }

    func toggleGroupMute(gid: Int) async throws {
        calls.append("toggleGroupMute:\(gid)")
        if let error = toggleGroupMuteError { throw error }
    }

    // MARK: - Browse Actions

    var musicSources: [MusicSource] = []

    func getMusicSources() async throws -> [MusicSource] {
        calls.append("getMusicSources")
        return musicSources
    }

    var browseResultsBySID: [Int: BrowseResult] = [:]

    func browseSource(sid: Int, range: ClosedRange<Int>?) async throws -> BrowseResult {
        calls.append("browseSource:\(sid)")
        return browseResultsBySID[sid] ?? browseResult
    }

    var browseContainerError: Error?

    func browseContainer(sid: Int, cid: String, range: ClosedRange<Int>?) async throws -> BrowseResult {
        calls.append("browseContainer:\(sid):\(cid)")
        if let error = browseContainerError { throw error }
        return browseResult
    }

    func playStation(pid: Int, sid: Int, cid: String, mid: String, name: String) async throws {
        calls.append("playStation:\(pid):sid=\(sid):cid=\(cid)")
    }

    var playURLError: Error?

    func playURL(pid: Int, url: String) async throws {
        calls.append("playURL:\(pid)")
        if let error = playURLError { throw error }
    }

    func playInput(pid: Int, input: String) async throws {
        calls.append("playInput:\(pid):\(input)")
    }

    /// Per-mid outcomes, so a test can let one play fail while another is still in flight.
    var addToQueueFailingMIDs: Set<String> = []
    var addToQueueSlowMIDs: Set<String> = []

    var lastAddedToQueue: (cid: String, mid: String?)?
    var lastAddCriteria: AddCriteria?

    func addToQueue(pid: Int, sid: Int, cid: String, mid: String?, criteria: AddCriteria) async throws {
        calls.append("addToQueue:\(pid)")
        lastAddedToQueue = (cid, mid)
        lastAddCriteria = criteria
        if let mid, addToQueueSlowMIDs.contains(mid) {
            try? await Task.sleep(for: .milliseconds(200))
        }
        if let mid, addToQueueFailingMIDs.contains(mid) {
            throw NSError(domain: "mock", code: 2, userInfo: [NSLocalizedDescriptionKey: "addToQueue failed"])
        }
    }

    var historyError: Error?

    func getHistory(range: ClosedRange<Int>?) async throws -> BrowseResult {
        calls.append("getHistory")
        if let error = historyError { throw error }
        return historyResult
    }

    func renamePlaylist(sid: Int, cid: String, name: String) async throws {
        calls.append("renamePlaylist")
    }

    func deletePlaylist(sid: Int, cid: String) async throws {
        calls.append("deletePlaylist")
    }

    var lastServiceOptionParams: [String: String]?

    func setServiceOption(sid: Int, option: Int, params: [String: String]) async throws {
        calls.append("setServiceOption")
        lastServiceOptionParams = params
    }

    // MARK: - Search Actions

    var searchCriteriaBySID: [Int: [SearchCriteria]] = [:]

    func getSearchCriteria(sid: Int) async throws -> [SearchCriteria] {
        calls.append("getSearchCriteria:\(sid)")
        return searchCriteriaBySID[sid] ?? searchCriteria
    }

    /// How long a search on a criteria takes to answer, keyed by scid.
    var searchDelays: [Int: Duration] = [:]

    /// Categories whose search is refused, keyed by scid.
    var searchFailingSCIDs: Set<Int> = []

    /// Searches run side by side, so the call log is kept on the main actor.
    func search(sid: Int, query: String, scid: Int, range: ClosedRange<Int>?) async throws -> BrowseResult {
        await MainActor.run { calls.append("search:\(sid):\(query):\(scid)") }
        if let delay = searchDelays[scid] { try await Task.sleep(for: delay) }
        if searchFailingSCIDs.contains(scid) {
            throw NSError(domain: "mock", code: 9, userInfo: [NSLocalizedDescriptionKey: "search failed"])
        }
        return searchResult
    }

    // MARK: - Account Actions

    func signIn(username: String, password: String) async throws {
        calls.append("signIn:\(username)")
        if let error = signInError { throw error }
    }

    func signOut() async throws {
        calls.append("signOut")
        if let error = signOutError { throw error }
    }

    var checkAccountError: Error?
    /// The answer to `checkAccount` waits for it.
    var beforeCheckAccountAnswers: (() async -> Void)?

    func checkAccount() async throws -> String? {
        calls.append("checkAccount")
        await beforeCheckAccountAnswers?()
        if let error = checkAccountError { throw error }
        return accountUser
    }

    // MARK: - Selection

    func selectPlayer(pid: Int, host: String) async {
        calls.append("selectPlayer:\(pid)@\(host)")
    }

    // MARK: - Receiver zones

    var zoneError: Error?

    func setZone(_ zone: ReceiverZone, on: Bool) async throws {
        calls.append("setZone:\(zone):\(on)")
        if let zoneError { throw zoneError }
    }

    func setZone2Volume(_ level: Int) async throws {
        calls.append("setZone2Volume:\(level)")
        if let zoneError { throw zoneError }
    }

    func setZone2Muted(_ muted: Bool) async throws {
        calls.append("setZone2Muted:\(muted)")
        if let zoneError { throw zoneError }
    }

    // MARK: - Power Control

    func powerOn() async throws {
        calls.append("powerOn")
        if let error = powerOnError { throw error }
    }
    func powerOff() async throws {
        calls.append("powerOff")
        if let error = powerOffError { throw error }
    }

    // MARK: - UPnP Transport

    func seek(target: TimeInterval) async throws {
        calls.append("seek:\(target)")
        if let error = seekError { throw error }
    }

    func getPositionInfo() async throws -> PositionInfo? {
        calls.append("getPositionInfo")
        return nil
    }

    var trackMetadata: TrackMetadata?

    func fetchTrackMetadata() async throws -> TrackMetadata? {
        calls.append("fetchTrackMetadata")
        return trackMetadata
    }

    func getTransportActions() async throws -> Set<String> {
        calls.append("getTransportActions")
        return []
    }

    // MARK: - Playback Sync

    func resyncPlaybackState(pid: Int) async {
        calls.append("resyncPlaybackState:\(pid)")
    }
}
