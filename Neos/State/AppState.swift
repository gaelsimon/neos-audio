import Foundation
import SwiftUI
import NeosDomain

@Observable
@MainActor
final class AppState: StateUpdater {
    struct DiagnosticEvent: Identifiable, Sendable {
        let id: UUID
        let source: String
        let message: String
        let date: Date

        init(source: String, message: String, date: Date = .now) {
            self.id = UUID()
            self.source = source
            self.message = message
            self.date = date
        }
    }

    // MARK: - Domain State (driven by AudioService via StateUpdater)

    // Connection
    var connectionState: ConnectionState = .disconnected
    var discoveredDevices: [DiscoveredDevice] = []
    var connectedDevice: DiscoveredDevice?
    /// Serials of known stereo/surround followers, hidden from the pre-connect discovery list.
    var knownFollowerSerials: Set<String> = FollowerCache.load()
    /// Follower names, used for discovery entries without a serial (Bonjour reports none).
    var knownFollowerNames: Set<String> = FollowerCache.loadFollowerNames()
    /// Demo data must never reach the real caches; a demo name would hide a real speaker.
    var persistsDiscoveryCaches = true
    /// Leader serial and leader name → pair room name, for naming a pair before connecting.
    var knownPairNames: [String: String] = FollowerCache.loadPairNames()
    /// Short names chosen here for a set of speakers, keyed as `GroupNameStore` does.
    var groupAliases: [String: String] = GroupNameStore.load()

    // Power
    var isPoweredOn: Bool = true
    /// The address of the receiver whose power Neos can switch: the selected speaker's, when it answered on port 23.
    var powerControlHost: String?
    /// The zones of that receiver, when it has any.
    var receiverZones: ReceiverZones?

    // Players
    var players: [Player] = []
    var selectedPlayerID: Int?
    var groups: [SpeakerGroup] = []
    /// GIDs of multi-room groups (members stay listed). Empty until classified, so groups
    /// collapse by default.
    var multiRoomGroupIDs: Set<Int> = []
    /// Stereo and surround seats by pid, read over UPnP; the CLI may list such a pair as one player.
    var pairMemberships: [Int: PairMembership] = [:]
    /// Names the devices hold for their multi-room zones, by gid; the HEOS app's presets set them.
    var zoneNames: [Int: String] = [:]

    // Playback (forwarded from sub-state)
    var playState: PlayState { playback.playState }
    var nowPlaying: NowPlayingMedia { playback.nowPlaying }
    var nowPlayingOptions: [ServiceOption] { playback.nowPlayingOptions }
    var trackMetadata: TrackMetadata? { playback.trackMetadata }
    var volume: Int { playback.volume }
    var maxVolume: Int? { playback.maxVolume }
    var isMuted: Bool { playback.isMuted }
    var repeatMode: RepeatMode { playback.repeatMode }
    var shuffleMode: ShuffleMode { playback.shuffleMode }
    var playbackPosition: Int { playback.playbackPosition }
    var playbackDuration: Int { playback.playbackDuration }
    var lastProgressUpdate: Date { playback.lastProgressUpdate }
    /// Playing, and the amp has confirmed it, so the timeline may advance.
    var isTimelineRunning: Bool { playback.isPlaying && !playback.awaitingResumeConfirmation }

    // Queue (forwarded from sub-state)
    var queue: [QueueItem] { playback.queue }

    // Groups
    var groupVolumes: [Int: Int] = [:]
    var groupMutes: [Int: Bool] = [:]
    // Per-speaker volume (by pid), for individual sliders in a multi-room group.
    var playerVolumes: [Int: Int] = [:]
    var adjustingVolumePIDs: Set<Int> = []

    // Browse (forwarded from sub-state)
    var musicSources: [MusicSource] {
        get { browse.musicSources }
        set { browse.musicSources = newValue }
    }
    var serviceCapabilities: [Int: ServiceCapabilities] {
        get { browse.serviceCapabilities }
        set { browse.serviceCapabilities = newValue }
    }
    var searchCriteria: [Int: [SearchCriteria]] {
        get { browse.searchCriteria }
        set { browse.searchCriteria = newValue }
    }

    // Account
    var signedInUser: String?

    // Stream Play Context (forwarded from sub-state)
    typealias StreamPlayContext = PlaybackState.StreamPlayContext
    var pendingStreamContext: PlaybackState.StreamPlayContext? {
        get { playback.pendingStreamContext }
        set { playback.pendingStreamContext = newValue }
    }

    // MARK: - UI State (owned by view models / views, not from StateUpdater)

    private(set) var isLoadingTrack: Bool = false
    private var trackLoadGeneration: UInt64 = 0
    private(set) var ampWait: AmpWait?
    /// Turns true only once a wait outlasts a quick answer, so the spinner does not flash.
    private(set) var showsAmpWait = false
    private var ampWaitTask: Task<Void, Never>?
    var isAdjustingVolume: Bool = false
    private(set) var error: AppError?
    var discoveryError: String?
    var isDiscovering: Bool = false
    var toast: ToastMessage?
    var toastHosts = ToastHosts()
    var availableUpdate: UpdateChecker.Update?
    var isQueuePanelOpen: Bool = false
    var isNowPlayingCanvasOpen: Bool = false
    /// Asked for by the iPhone and iPad player, which closes: the tab on screen opens it.
    var pageRequestedFromPlayer: NowPlayingPage?
    /// Drives the search field's focus; shared so the menu bar can focus it too.
    var isSearchFieldFocused: Bool = false
    var canvasDominantColors: [Color] = DominantColorExtractor.defaultColors
    var diagnostics: [DiagnosticEvent] = []
    private var toastDismissTask: Task<Void, Never>?
    private var lastErrorMessage: String?
    private var lastErrorAt: Date?
    private var trackLoadWatchdog: Task<Void, Never>?
    /// Called for every device discovery reports, so a remembered speaker can reconnect on its own.
    @ObservationIgnored var onDeviceDiscovered: ((DiscoveredDevice) -> Void)?
    @ObservationIgnored var onAccountReported: ((String?) -> Void)?
    /// A raw stream's address is worth reading now, without waiting out the retry gaps.
    @ObservationIgnored var onTrackMetadataWanted: (() -> Void)?
    /// The speaker plays the radio that was asked for here.
    @ObservationIgnored var onRadioStarted: (() -> Void)?

    // MARK: - Sub-States

    let imageCache = ImageCacheState()
    let browse = BrowseState()
    let playback = PlaybackState()

    // Forwarding; keeps all existing call sites working
    var customStationImages: [String: String] { imageCache.customStationImages }
    var cachedImageURLs: [String: String] { imageCache.cachedImageURLs }

    var selectedPlayer: Player? {
        players.first { $0.pid == selectedPlayerID }
    }

    /// Main-list players with collapsed groups reduced to their leader; multi-room members stay.
    var displayPlayers: [Player] {
        players.collapsingGroups(groups, expanded: multiRoomGroupIDs)
    }

    /// The speakers a group can be made of: a stereo or surround follower goes with its leader, whether
    /// the device says so over UPnP or the CLI lists the pair as a group.
    var groupablePlayers: [Player] {
        let pairFollowers = Set(groups.filter { !multiRoomGroupIDs.contains($0.gid) }
            .flatMap(\.players).filter { $0.role != .leader }.map(\.pid))
        return players.filter { player in
            if pairFollowers.contains(player.pid) { return false }
            guard let seat = pairMemberships[player.pid] else { return true }
            return !(seat.isChannelSeat && seat.role == .follower)
        }
    }

    /// Discovery list with stereo/surround followers hidden, so a pair shows as one card: the seat the
    /// device itself reported first, the remembered followers for devices that could not be asked.
    var visibleDiscoveredDevices: [DiscoveredDevice] {
        discoveredDevices
            .filter { !($0.pair?.isChannelSeat == true && $0.pair?.role == .follower) }
            .hidingKnownFollowers(knownFollowerSerials, names: knownFollowerNames)
    }

    /// The room name the device reported for its pair, else the group name when the player leads a
    /// *collapsed* group, else its own name.
    func displayName(for player: Player) -> String {
        if let roomName = pairMemberships[player.pid]?.roomName {
            return roomName
        }
        if let group = groups.group(ledBy: player.pid), !multiRoomGroupIDs.contains(group.gid) {
            return group.collapsedDisplayName
        }
        return player.name
    }

    /// A group member's name; a pair leader shows its room name.
    func displayName(for member: GroupPlayer) -> String {
        pairMemberships[member.pid]?.roomName ?? member.name
    }

    /// Pre-connect name for a discovered device; a pair leader shows its room name.
    func displayName(for device: DiscoveredDevice) -> String {
        if let roomName = device.pair?.roomName {
            return roomName
        }
        if !device.serialNumber.isEmpty, let paired = knownPairNames[device.serialNumber] {
            return paired
        }
        return knownPairNames[device.friendlyName] ?? device.friendlyName
    }

    /// Display name for the current selection (group name for a collapsed leader).
    var selectedPlayerDisplayName: String? {
        selectedPlayer.map { displayName(for: $0) }
    }

    /// Where the music goes: the multi-room group's name, else the selection's display name.
    var playbackTargetName: String? {
        guard let player = selectedPlayer else { return nil }
        if let group = groups.first(where: { $0.players.contains { $0.pid == player.pid } }),
           multiRoomGroupIDs.contains(group.gid) {
            return displayName(for: group)
        }
        return displayName(for: player)
    }

    /// The name chosen here for this set of speakers, else the one the devices hold for the zone,
    /// else the "A + B" HEOS makes up.
    func displayName(for group: SpeakerGroup) -> String {
        if let alias = groupAliases[GroupNameStore.key(for: group)] {
            return alias
        }
        if let zoneName = zoneNames[group.gid], !zoneName.isEmpty {
            return zoneName
        }
        return group.name
    }

    var isPlaying: Bool { playback.isPlaying }
    var progressPercent: Double { playback.progressPercent }

    func interpolatedPosition(at now: Date) -> Int {
        playback.interpolatedPosition(at: now)
    }

    func interpolatedProgressPercent(at now: Date) -> Double {
        playback.interpolatedProgressPercent(at: now)
    }

    var isConnected: Bool {
        connectionState == .connected
    }

    /// True from the first connection until the user disconnects; a drop in between is a reconnection.
    private(set) var hasEstablishedSession = false

    // MARK: - StateUpdater

    func setConnectionState(_ state: ConnectionState) {
        connectionState = state
        switch state {
        case .connected:
            hasEstablishedSession = true
        case .disconnected:
            hasEstablishedSession = false
            resetPlaybackState()
            serviceCapabilities = [:]
            searchCriteria = [:]
        case .connecting, .reconnecting:
            break
        }
    }

    private func resetPlaybackState() {
        endAmpWait()
        playback.reset()
        imageCache.resetAliases()
    }

    func setPlayers(_ players: [Player]) {
        self.players = players
    }

    func setGroups(_ groups: [SpeakerGroup]) {
        // Only drop the classification when the group set changes, so a plain reload
        // (e.g. opening settings) doesn't wipe the current pair/multi-room split.
        if Set(groups.map(\.gid)) != Set(self.groups.map(\.gid)) {
            self.multiRoomGroupIDs = []
        }
        self.groups = groups
    }

    func setPairMemberships(_ memberships: [Int: PairMembership]) {
        pairMemberships = memberships
    }

    func setZoneNames(_ names: [Int: String]) {
        zoneNames = names
    }

    /// An empty alias forgets the set's name.
    func setGroupAlias(_ alias: String, for group: SpeakerGroup) {
        let key = GroupNameStore.key(for: group)
        if alias.isEmpty {
            groupAliases.removeValue(forKey: key)
        } else {
            groupAliases[key] = alias
        }
        guard persistsDiscoveryCaches else { return }
        GroupNameStore.save(groupAliases)
    }

    func setMultiRoomGroups(_ gids: Set<Int>, unconfirmed: Set<Int>) {
        self.multiRoomGroupIDs = gids
        guard persistsDiscoveryCaches else { return }
        // No groups means no pair: clear the caches so an ungrouped speaker reappears in discovery.
        guard !groups.isEmpty else {
            knownFollowerSerials = []
            knownFollowerNames = []
            knownPairNames = [:]
            FollowerCache.clear()
            return
        }
        // A wrong entry hides a real speaker from discovery, so only groups whose channels we
        // actually read may feed the caches. `gids` alone still drives the collapse on screen:
        // an unconfirmed group stays collapsed there, it just never gets remembered as a pair.
        let evidenced = gids.union(unconfirmed)
        // Remember this system's stereo/surround followers so the next launch hides them pre-connect.
        let followers = groups.collapsedFollowerSerials(players: players, expanded: evidenced)
        knownFollowerSerials = followers
        FollowerCache.save(followers)
        let followerNames = groups.collapsedFollowerNames(expanded: evidenced)
        knownFollowerNames = followerNames
        FollowerCache.saveFollowerNames(followerNames)
        let pairNames = groups.collapsedPairNames(players: players, expanded: evidenced)
        knownPairNames = pairNames
        FollowerCache.savePairNames(pairNames)
    }

    func setMusicSources(_ sources: [MusicSource]) {
        self.musicSources = sources
    }

    func setSelectedPlayerID(_ pid: Int) {
        // Collapsed groups target the leader; expanded members stay selectable.
        self.selectedPlayerID = groups.leaderPID(for: pid, expanded: multiRoomGroupIDs)
    }

    // MARK: - Track Loading

    /// Clears the error dedupe so a user retry gets feedback.
    private func resetErrorDedupe() {
        lastErrorMessage = nil
        lastErrorAt = nil
    }

    /// Arms the spinner and its watchdog: a device that never reports the track must not strand it.
    /// Returns the load's generation; hand it to `failTrackLoad` so a superseded play cannot roll it back.
    @discardableResult
    func beginTrackLoad(timeout: Duration = .seconds(30)) -> UInt64 {
        resetErrorDedupe()
        trackLoadGeneration += 1
        isLoadingTrack = true
        trackLoadWatchdog?.cancel()
        trackLoadWatchdog = Task {
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            isLoadingTrack = false
        }
        return trackLoadGeneration
    }

    /// Clears the spinner and disarms the watchdog, so an older load cannot clear a newer one.
    func endTrackLoad() {
        trackLoadWatchdog?.cancel()
        trackLoadWatchdog = nil
        isLoadingTrack = false
    }

    /// Rolls back a failed play. A superseded generation is ignored: its error must not take down
    /// the spinner and stream context of the play the user is actually waiting for.
    func failTrackLoad(generation: UInt64) {
        guard generation == trackLoadGeneration else { return }
        endTrackLoad()
        pendingStreamContext = nil
    }

    /// A waking amp took 15 s to start playing; the watchdog ends a wait it never answers.
    func awaitAmp(_ wait: AmpWait, timeout: Duration = .seconds(30), showAfter delay: Duration = .milliseconds(500)) {
        ampWait = wait
        ampWaitTask?.cancel()
        ampWaitTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            showsAmpWait = true
            try? await Task.sleep(for: timeout)
            guard !Task.isCancelled else { return }
            ampWait = nil
            showsAmpWait = false
        }
    }

    func endAmpWait() {
        ampWaitTask?.cancel()
        ampWaitTask = nil
        ampWait = nil
        showsAmpWait = false
    }

    // MARK: - Playback

    func setNowPlaying(_ media: NowPlayingMedia) {
        endTrackLoad()
        let contextWasUnbound = playback.pendingStreamContext.map { $0.enrichedDeviceMID == nil } ?? false
        var enrichedMedia = namedByPlayContext(media)

        let startsStream = contextWasUnbound && playback.pendingStreamContext?.enrichedDeviceMID != nil
        enrichedMedia = keepingStreamName(enrichedMedia, startsStream: startsStream)
        enrichedMedia = withKnownStationArtwork(withKnownStationName(enrichedMedia))

        // A different track, which on a station is a different song under the same mid.
        if enrichedMedia.isDifferentTrack(from: playback.nowPlaying) {
            playback.trackMetadata = nil
        }
        // A different mid is a different stream, and only that restarts the timeline. A station
        // moving to its next song keeps playing, so the position must not go back to zero.
        if enrichedMedia.mid != playback.nowPlaying.mid {
            if case .seek = ampWait { endAmpWait() }
            playback.nowPlayingOptions = []
            playback.playbackPosition = 0
            playback.lastProgressUpdate = Date()
            playback.positionBaselineAt = Date()
        }
        playback.nowPlaying = enrichedMedia

        // Cache mid → imageURL for later lookup (e.g. favorites with empty image_url)
        if !enrichedMedia.imageURL.isEmpty {
            var entries: [(mid: String, imageURL: String)] = []
            if !enrichedMedia.mid.isEmpty, enrichedMedia.mid != HEOSConstants.urlStreamPlaceholderID {
                entries.append((mid: enrichedMedia.mid, imageURL: enrichedMedia.imageURL))
            }
            // A station's albumID is its ID (e.g. "s44491"), which matches favorites mid; a track's names no image.
            if enrichedMedia.type == .station, !enrichedMedia.albumID.isEmpty, enrichedMedia.albumID != enrichedMedia.mid {
                entries.append((mid: enrichedMedia.albumID, imageURL: enrichedMedia.imageURL))
            }
            imageCache.cacheImageEntries(entries)
        }
    }

    /// A paused TuneIn station comes back with no artwork and under a longer mid; its station id still finds the image.
    private func withKnownStationArtwork(_ media: NowPlayingMedia) -> NowPlayingMedia {
        guard media.type == .station, media.imageURL.isEmpty,
              let known = imageCache.cachedImageURLs[media.albumID], !known.isEmpty else { return media }
        return NowPlayingMedia(
            type: media.type, song: media.song, album: media.album, artist: media.artist,
            imageURL: known, albumID: media.albumID, mid: media.mid,
            qid: media.qid, sid: media.sid, station: media.station
        )
    }

    func setNowPlayingOptions(_ options: [ServiceOption]) {
        playback.nowPlayingOptions = options
    }

    func setTrackMetadata(_ metadata: TrackMetadata?) {
        playback.trackMetadata = metadata
        guard playback.nowPlaying.isUnnamedStream else {
            playback.trackMetadataIsStale = false
            return
        }
        readStreamAddress(metadata?.streamURL)
    }

    func setVolume(_ level: Int) {
        guard !isAdjustingVolume else { return }
        playback.volume = level
    }

    func setMuted(_ muted: Bool) {
        playback.isMuted = muted
    }

    func setRepeatMode(_ mode: RepeatMode) {
        playback.repeatMode = mode
    }

    func setShuffleMode(_ mode: ShuffleMode) {
        playback.shuffleMode = mode
    }

    /// The amp reports 0 before the real position on a resume, a new track and a seek; the duration is kept regardless.
    func setProgress(position: Int, duration: Int) {
        playback.playbackDuration = duration
        if position == 0, let baseline = playback.positionBaselineAt,
           Date().timeIntervalSince(baseline) <= Self.staleZeroWindow {
            return
        }
        switch ampWait {
        case .seek(let target):
            guard abs(position - target) <= Self.seekLandingTolerance else { return }
            endAmpWait()
        case .resume:
            if position == 0 { return }
        case nil:
            break
        }
        movePosition(to: position)
    }

    /// The bar moves at once; the amp's reports are held off until one lands near the target.
    func beginSeek(toMillis target: Int) {
        movePosition(to: target)
        awaitAmp(.seek(toMillis: target), timeout: .seconds(10))
    }

    private func movePosition(to position: Int) {
        playback.positionBaselineAt = nil
        playback.awaitingResumeConfirmation = false
        playback.playbackPosition = position
        playback.lastProgressUpdate = Date()
    }

    /// Measured across twenty track starts: the first position lands between 0 and 3.1s in.
    private static let staleZeroWindow: TimeInterval = 5
    /// A seek is sent in whole seconds and the amp reports every 5 s.
    private static let seekLandingTolerance = 5000

    func setQueue(_ items: [QueueItem]) {
        playback.queue = items
        playback.queueNeedsReload = false
    }

    /// The queue_changed fetch can be lost or time out, so the queue view refetches on its next visit.
    func noteQueueEdit() {
        playback.queueNeedsReload = true
    }

    func setSignedInUser(_ username: String?) {
        self.signedInUser = username
        onAccountReported?(username)
    }

    func setError(_ error: AppError?) {
        self.error = error
        guard let error, Self.isShown(error) else { return }
        let message = error.message
        // The amp retries a failed stream and errors again seconds later; one banner is enough.
        if message == lastErrorMessage, let at = lastErrorAt,
           Date().timeIntervalSince(at) < 10 { return }
        lastErrorMessage = message
        lastErrorAt = Date()
        showToast(message, icon: DS.Icons.warning, style: .error)
    }

    /// The amp's own system errors answer no action the user took.
    private static func isShown(_ error: AppError) -> Bool {
        switch error {
        case .deviceError, .discoveryFailed, .generic: false
        default: true
        }
    }

    func setGroupVolume(gid: Int, level: Int) {
        self.groupVolumes[gid] = level
    }

    func setGroupMuted(gid: Int, muted: Bool) {
        self.groupMutes[gid] = muted
    }

    func setPlayerVolume(pid: Int, level: Int) {
        guard !adjustingVolumePIDs.contains(pid) else { return }
        self.playerVolumes[pid] = level
    }

    /// Marks a speaker's slider as being dragged so incoming events don't fight the drag.
    func setAdjustingVolume(pid: Int, _ adjusting: Bool) {
        if adjusting {
            adjustingVolumePIDs.insert(pid)
        } else {
            adjustingVolumePIDs.remove(pid)
        }
    }

    func setPowerState(_ isPoweredOn: Bool) {
        self.isPoweredOn = isPoweredOn
    }

    func setPowerControlHost(_ host: String?) {
        powerControlHost = host
    }

    func setReceiverZones(_ zones: ReceiverZones?) {
        receiverZones = zones
    }

    func setMaxVolume(_ level: Int?) {
        playback.speakerVolumeLimit = level.map { max(1, $0) }
    }

    func setServiceCapabilities(sid: Int, capabilities: ServiceCapabilities) {
        self.serviceCapabilities[sid] = capabilities
    }

    func addDiscoveredDevice(_ device: DiscoveredDevice) {
        // Skip IPv6 addresses; HEOS CLI requires IPv4
        guard !device.host.contains(":") else { return }

        if let idx = discoveredDevices.firstIndex(where: { $0.host == device.host }) {
            // Replace if new entry has richer metadata (e.g. friendly name from UPnP) or a newer seat
            let existing = discoveredDevices[idx]
            if existing.friendlyName == existing.host, device.friendlyName != device.host {
                discoveredDevices[idx] = device
            } else if device.pair != existing.pair, device.friendlyName != device.host {
                discoveredDevices[idx] = device
            }
        } else {
            discoveredDevices.append(device)
        }

        onDeviceDiscovered?(device)
    }

    // MARK: - Toast

    func showToast(_ text: String, icon: String = DS.Icons.success, style: ToastMessage.Style = .success) {
        toastDismissTask?.cancel()
        toast = ToastMessage(text: text, icon: icon, style: style)
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(2.5))
            guard !Task.isCancelled else { return }
            toast = nil
        }
    }

    func showNoPlayerToast() {
        showToast("No player selected", icon: DS.Icons.noPlayer, style: .error)
    }

    func reportNonFatal(source: String, message: String) {
        diagnostics.append(DiagnosticEvent(source: source, message: message))
        if diagnostics.count > 100 {
            diagnostics.removeFirst(diagnostics.count - 100)
        }
    }
}
