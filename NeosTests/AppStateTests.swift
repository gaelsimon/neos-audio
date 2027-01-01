import XCTest
@testable import Neos
import NeosDomain

final class AppStateTests: XCTestCase {

    // MARK: - setConnectionState

    @MainActor
    func testDisconnectResetsPlaybackState() {
        let state = AppState()
        state.playback.playState = .play
        state.playback.nowPlaying = NowPlayingMedia(song: "Test", mid: "m1")
        state.playback.playbackPosition = 5000
        state.playback.playbackDuration = 200_000
        state.playback.queue = [QueueItem(qid: 1, song: "Q1")]
        state.serviceCapabilities = [1: ServiceCapabilities()]
        state.searchCriteria = [1: [SearchCriteria(scid: 1, name: "Track")]]

        state.setConnectionState(.disconnected)

        XCTAssertEqual(state.connectionState, .disconnected)
        XCTAssertEqual(state.playState, .stop)
        XCTAssertEqual(state.nowPlaying, NowPlayingMedia())
        XCTAssertNil(state.trackMetadata)
        XCTAssertEqual(state.playbackPosition, 0)
        XCTAssertEqual(state.playbackDuration, 0)
        XCTAssertTrue(state.queue.isEmpty)
        XCTAssertTrue(state.serviceCapabilities.isEmpty)
        XCTAssertTrue(state.searchCriteria.isEmpty)
    }

    @MainActor
    func testConnectDoesNotResetState() {
        let state = AppState()
        state.playback.playState = .play

        state.setConnectionState(.connected)

        XCTAssertEqual(state.playState, .play)
        XCTAssertEqual(state.connectionState, .connected)
    }

    // MARK: - setPlayState

    @MainActor
    func testSetPlayStateResetsInterpolationAnchorOnResume() {
        let state = AppState()
        state.playback.playState = .pause
        state.playback.lastProgressUpdate = .distantPast

        let before = Date()
        state.setPlayState(.play)
        let after = Date()

        XCTAssertEqual(state.playState, .play)
        XCTAssertGreaterThanOrEqual(state.lastProgressUpdate, before)
        XCTAssertLessThanOrEqual(state.lastProgressUpdate, after)
    }

    @MainActor
    func testSetPlayStateDoesNotResetAnchorWhenAlreadyPlaying() {
        let state = AppState()
        state.playback.playState = .play
        let anchor = Date.distantPast
        state.playback.lastProgressUpdate = anchor

        state.setPlayState(.play)

        XCTAssertEqual(state.lastProgressUpdate, anchor)
    }

    @MainActor
    func testSetPlayStateClearsLoadingFlag() {
        let state = AppState()
        state.beginTrackLoad()

        state.setPlayState(.pause)

        XCTAssertFalse(state.isLoadingTrack)
    }

    @MainActor
    func testPlaybackStartingKeepsLoadingUntilTrackArrives() {
        let state = AppState()
        state.beginTrackLoad()

        // A waking amp reports play long before it can describe the track.
        state.setPlayState(.play)

        XCTAssertTrue(state.isLoadingTrack)
    }

    @MainActor
    func testTrackArrivingClearsLoadingFlag() {
        let state = AppState()
        state.beginTrackLoad()

        state.setNowPlaying(NowPlayingMedia(song: "Song", mid: "m1"))

        XCTAssertFalse(state.isLoadingTrack)
    }

    @MainActor
    func testWatchdogClearsLoadingWhenTheDeviceStaysSilent() async throws {
        let state = AppState()
        state.beginTrackLoad(timeout: .milliseconds(50))

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertFalse(state.isLoadingTrack)
    }

    @MainActor
    func testANewLoadDisarmsTheOlderWatchdog() async throws {
        let state = AppState()
        // The first load's watchdog must not clear the spinner of the load that replaced it.
        state.beginTrackLoad(timeout: .milliseconds(50))
        state.beginTrackLoad(timeout: .seconds(30))

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertTrue(state.isLoadingTrack)
    }

    // MARK: - Waiting for the amp

    @MainActor
    func testASeekKeepsItsPlaceWhenTheAmpFirstReportsZero() {
        let state = AppState()
        state.beginSeek(toMillis: 1_992_000)

        state.setProgress(position: 0, duration: 3_709_000)

        XCTAssertEqual(state.playbackPosition, 1_992_000)
        XCTAssertEqual(state.ampWait, .seek(toMillis: 1_992_000))
    }

    @MainActor
    func testASeekEndsWhenTheAmpReportsWhereItLanded() {
        let state = AppState()
        state.beginSeek(toMillis: 1_992_000)

        state.setProgress(position: 1_991_000, duration: 3_709_000)

        XCTAssertNil(state.ampWait)
        XCTAssertEqual(state.playbackPosition, 1_991_000)
    }

    @MainActor
    func testASeekEndsWhenAnotherTrackStarts() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "Show", mid: "m1"))
        state.beginSeek(toMillis: 1_992_000)

        state.setNowPlaying(NowPlayingMedia(song: "Next", mid: "m2"))

        XCTAssertNil(state.ampWait)
    }

    @MainActor
    func testAPlayWaitEndsWhenTheAmpStartsPlaying() {
        let state = AppState()
        state.setPlayStateOptimistically(.play)
        state.awaitAmp(.resume)

        state.setPlayState(.play)

        XCTAssertNil(state.ampWait)
    }

    @MainActor
    func testAResumeKeepsThePausedPlaceWhenTheAmpFirstReportsZero() {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 2_100_000, duration: 3_709_000)
        state.setPlayState(.pause)
        state.setPlayStateOptimistically(.play)
        state.awaitAmp(.resume)

        state.setProgress(position: 0, duration: 3_709_000)

        XCTAssertEqual(state.playbackPosition, 2_100_000)
    }

    @MainActor
    func testPausingDropsTheWait() {
        let state = AppState()
        state.beginSeek(toMillis: 60_000)

        state.setPlayStateOptimistically(.pause)

        XCTAssertNil(state.ampWait)
    }

    @MainActor
    func testAQuickAnswerShowsNoSpinner() {
        let state = AppState()

        state.awaitAmp(.resume)

        XCTAssertFalse(state.isWaitingForAmp)
    }

    @MainActor
    func testASlowAnswerShowsTheSpinner() async throws {
        let state = AppState()
        state.awaitAmp(.resume, showAfter: .milliseconds(20))

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertTrue(state.isWaitingForAmp)
    }

    @MainActor
    func testAWaitTheAmpNeverAnswersEnds() async throws {
        let state = AppState()
        state.awaitAmp(.resume, timeout: .milliseconds(50), showAfter: .zero)

        try await Task.sleep(for: .milliseconds(300))

        XCTAssertFalse(state.isWaitingForAmp)
        XCTAssertNil(state.ampWait)
    }

    @MainActor
    func testASupersededPlayCannotRollBackTheLoadThatReplacedIt() {
        let state = AppState()
        let first = state.beginTrackLoad()
        // The user clicked another track before the first one answered.
        let second = state.beginTrackLoad()
        state.pendingStreamContext = .init(
            pid: 1, stationName: "Second", browseMID: "mid-2", imageURL: "", streamURL: "http://s/2",
            previousMID: ""
        )

        // The first play now reports its failure; it owns neither the spinner nor the context.
        state.failTrackLoad(generation: first)

        XCTAssertTrue(state.isLoadingTrack)
        XCTAssertNotNil(state.pendingStreamContext)

        state.failTrackLoad(generation: second)

        XCTAssertFalse(state.isLoadingTrack)
        XCTAssertNil(state.pendingStreamContext)
    }

    // MARK: - setNowPlaying

    @MainActor
    func testSetNowPlayingClearsMetadataOnNewTrack() {
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(mid: "old")
        state.playback.trackMetadata = TrackMetadata()
        state.playback.playbackPosition = 5000

        state.setNowPlaying(NowPlayingMedia(mid: "new"))

        XCTAssertNil(state.trackMetadata)
        XCTAssertEqual(state.playbackPosition, 0)
        XCTAssertEqual(state.nowPlaying.mid, "new")
    }

    @MainActor
    func testSetNowPlayingKeepsMetadataOnSameTrack() {
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(mid: "same")
        let metadata = TrackMetadata()
        state.playback.trackMetadata = metadata
        state.playback.playbackPosition = 5000

        state.setNowPlaying(NowPlayingMedia(song: "Updated Title", mid: "same"))

        XCTAssertNotNil(state.trackMetadata)
        XCTAssertEqual(state.playbackPosition, 5000)
        XCTAssertEqual(state.nowPlaying.song, "Updated Title")
    }

    // MARK: - setVolume

    @MainActor
    func testSetVolumeIgnoredDuringAdjusting() {
        let state = AppState()
        state.playback.volume = 30
        state.isAdjustingVolume = true

        state.setVolume(80)

        XCTAssertEqual(state.volume, 30)
    }

    @MainActor
    func testSetVolumeAppliesWhenNotAdjusting() {
        let state = AppState()
        state.playback.volume = 30

        state.setVolume(80)

        XCTAssertEqual(state.volume, 80)
    }

    // MARK: - interpolatedPosition

    @MainActor
    func testInterpolatedPositionReturnsBareWhenPaused() {
        let state = AppState()
        state.playback.playState = .pause
        state.playback.playbackPosition = 5000

        XCTAssertEqual(state.interpolatedPosition(at: Date()), 5000)
    }

    @MainActor
    func testInterpolatedPositionAdvancesWhilePlaying() {
        let state = AppState()
        state.playback.playState = .play
        state.playback.playbackPosition = 5000
        state.playback.playbackDuration = 300_000
        state.playback.lastProgressUpdate = Date().addingTimeInterval(-2.0)

        let pos = state.interpolatedPosition(at: Date())

        // Should be approximately 5000 + 2000 = 7000ms
        XCTAssertGreaterThan(pos, 6500)
        XCTAssertLessThan(pos, 7500)
    }

    @MainActor
    func testInterpolatedPositionClampsToDuration() {
        let state = AppState()
        state.playback.playState = .play
        state.playback.playbackPosition = 299_000
        state.playback.playbackDuration = 300_000
        state.playback.lastProgressUpdate = Date().addingTimeInterval(-10.0)

        let pos = state.interpolatedPosition(at: Date())

        XCTAssertEqual(pos, 300_000)
    }

    // MARK: - addDiscoveredDevice

    @MainActor
    func testAddDiscoveredDeviceAppendsNew() {
        let state = AppState()
        let dev = DiscoveredDevice(host: "192.168.1.10")

        state.addDiscoveredDevice(dev)

        XCTAssertEqual(state.discoveredDevices.count, 1)
        XCTAssertEqual(state.discoveredDevices[0].host, "192.168.1.10")
    }

    @MainActor
    func testAddDiscoveredDeviceSkipsIPv6() {
        let state = AppState()
        let dev = DiscoveredDevice(host: "fe80::1%en0")

        state.addDiscoveredDevice(dev)

        XCTAssertTrue(state.discoveredDevices.isEmpty)
    }

    @MainActor
    func testAddDiscoveredDeviceDeduplicatesByHost() {
        let state = AppState()
        let dev1 = DiscoveredDevice(host: "192.168.1.10", friendlyName: "192.168.1.10")
        let dev2 = DiscoveredDevice(host: "192.168.1.10", friendlyName: "192.168.1.10")

        state.addDiscoveredDevice(dev1)
        state.addDiscoveredDevice(dev2)

        XCTAssertEqual(state.discoveredDevices.count, 1)
    }

    @MainActor
    func testAddDiscoveredDeviceUpgradesFriendlyName() {
        let state = AppState()
        let bare = DiscoveredDevice(host: "192.168.1.10", friendlyName: "192.168.1.10")
        let rich = DiscoveredDevice(host: "192.168.1.10", friendlyName: "Living Room")

        state.addDiscoveredDevice(bare)
        state.addDiscoveredDevice(rich)

        XCTAssertEqual(state.discoveredDevices.count, 1)
        XCTAssertEqual(state.discoveredDevices[0].friendlyName, "Living Room")
    }

    @MainActor
    func testAddDiscoveredDeviceDoesNotDowngradeName() {
        let state = AppState()
        let rich = DiscoveredDevice(host: "192.168.1.10", friendlyName: "Living Room")
        let bare = DiscoveredDevice(host: "192.168.1.10", friendlyName: "192.168.1.10")

        state.addDiscoveredDevice(rich)
        state.addDiscoveredDevice(bare)

        XCTAssertEqual(state.discoveredDevices[0].friendlyName, "Living Room")
    }

    // MARK: - showToast

    @MainActor
    func testShowToastSetsToast() {
        let state = AppState()

        state.showToast("Saved!")

        XCTAssertNotNil(state.toast)
        XCTAssertEqual(state.toast?.text, "Saved!")
    }

    // MARK: - setMaxVolume

    @MainActor
    func testSetMaxVolumeClampsBelowOne() {
        let state = AppState()

        state.setMaxVolume(0)

        XCTAssertEqual(state.maxVolume, 1)
    }

    @MainActor
    func testSetMaxVolumeNilClearsValue() {
        let state = AppState()
        state.setMaxVolume(50)

        state.setMaxVolume(nil)

        XCTAssertNil(state.maxVolume)
    }

    @MainActor
    func testTheSpeakersOwnLimitDoesNotLiftTheOneSetInSettings() {
        let state = AppState()
        state.playback.volumeLimit = 40

        state.setMaxVolume(57)

        XCTAssertEqual(state.maxVolume, 40)
    }

    @MainActor
    func testALowerSpeakerLimitWinsOverTheOneSetInSettings() {
        let state = AppState()
        state.playback.volumeLimit = 80

        state.setMaxVolume(57)

        XCTAssertEqual(state.maxVolume, 57)
    }

    @MainActor
    func testTheLimitSetInSettingsOutlastsTheConnection() {
        let state = AppState()
        state.playback.volumeLimit = 40
        state.setMaxVolume(57)

        state.setMaxVolume(nil)

        XCTAssertEqual(state.maxVolume, 40)
    }

    // MARK: - Computed Properties

    @MainActor
    func testIsPlayingReflectsPlayState() {
        let state = AppState()
        XCTAssertFalse(state.isPlaying)

        state.playback.playState = .play
        XCTAssertTrue(state.isPlaying)
    }

    @MainActor
    func testProgressPercentCalculation() {
        let state = AppState()
        state.playback.playbackPosition = 50_000
        state.playback.playbackDuration = 200_000

        XCTAssertEqual(state.progressPercent, 0.25, accuracy: 0.001)
    }

    @MainActor
    func testProgressPercentZeroWhenNoDuration() {
        let state = AppState()
        state.playback.playbackDuration = 0

        XCTAssertEqual(state.progressPercent, 0)
    }

    // MARK: - playbackTargetName

    @MainActor
    func testPlaybackTargetNameIsTheMultiRoomGroupName() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Den"), Player(pid: 2, name: "Bath")]
        state.groups = [SpeakerGroup(gid: 1, name: "Den + Bath", players: [
            GroupPlayer(name: "Den", pid: 1, role: .leader),
            GroupPlayer(name: "Bath", pid: 2, role: .member)
        ])]
        state.multiRoomGroupIDs = [1]
        state.selectedPlayerID = 2

        XCTAssertEqual(state.playbackTargetName, "Den + Bath")
    }

    @MainActor
    func testPlaybackTargetNameIsThePairNameForACollapsedPair() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Kitchen Left"), Player(pid: 2, name: "Kitchen Right")]
        state.groups = [SpeakerGroup(gid: 1, name: "Kitchen Left", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])]
        state.selectedPlayerID = 1

        XCTAssertEqual(state.playbackTargetName, "Kitchen")
    }

    @MainActor
    func testPlaybackTargetNameIsNilWithoutASelection() {
        XCTAssertNil(AppState().playbackTargetName)
    }

    // MARK: - Group names

    private func denAndBath() -> SpeakerGroup {
        SpeakerGroup(gid: 1, name: "Den + Bath", players: [
            GroupPlayer(name: "Den", pid: 1, role: .leader),
            GroupPlayer(name: "Bath", pid: 2, role: .member)
        ])
    }

    @MainActor
    func testGroupDisplayNameFallsBackToTheHEOSName() {
        XCTAssertEqual(AppState().displayName(for: denAndBath()), "Den + Bath")
    }

    @MainActor
    func testGroupDisplayNameUsesTheZoneNameTheDevicesHold() {
        let state = AppState()
        state.setZoneNames([1: "All Rooms"])

        XCTAssertEqual(state.displayName(for: denAndBath()), "All Rooms")
    }

    @MainActor
    func testGroupDisplayNameIgnoresAnEmptyZoneName() {
        let state = AppState()
        state.setZoneNames([1: ""])

        XCTAssertEqual(state.displayName(for: denAndBath()), "Den + Bath")
    }

    @MainActor
    func testGroupAliasWinsOverTheZoneName() {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        state.setZoneNames([1: "All Rooms"])
        state.setGroupAlias("All", for: denAndBath())

        XCTAssertEqual(state.displayName(for: denAndBath()), "All")
    }

    @MainActor
    func testGroupAliasFollowsTheSpeakerSetWhoeverLeads() {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        state.setGroupAlias("All", for: denAndBath())
        let bathLed = SpeakerGroup(gid: 2, name: "Bath + Den", players: [
            GroupPlayer(name: "Bath", pid: 2, role: .leader),
            GroupPlayer(name: "Den", pid: 1, role: .member)
        ])

        XCTAssertEqual(state.displayName(for: bathLed), "All")
    }

    @MainActor
    func testEmptyGroupAliasForgetsTheName() {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        state.setGroupAlias("All", for: denAndBath())
        state.setGroupAlias("", for: denAndBath())

        XCTAssertEqual(state.displayName(for: denAndBath()), "Den + Bath")
    }

    @MainActor
    func testPlaybackTargetNameUsesTheGroupAlias() {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        state.players = [Player(pid: 1, name: "Den"), Player(pid: 2, name: "Bath")]
        state.groups = [denAndBath()]
        state.multiRoomGroupIDs = [1]
        state.selectedPlayerID = 2
        state.setGroupAlias("All", for: denAndBath())

        XCTAssertEqual(state.playbackTargetName, "All")
    }

    // MARK: - queueNeedsReload

    @MainActor
    func testQueueEditIsClearedByTheNextQueueFromTheAmp() {
        let state = AppState()
        state.noteQueueEdit()
        XCTAssertTrue(state.playback.queueNeedsReload)

        state.setQueue([])

        XCTAssertFalse(state.playback.queueNeedsReload)
    }

    // MARK: - reportNonFatal

    @MainActor
    func testReportNonFatalCapsAt100() {
        let state = AppState()
        for i in 0..<110 {
            state.reportNonFatal(source: "test", message: "msg \(i)")
        }

        XCTAssertEqual(state.diagnostics.count, 100)
    }

    @MainActor
    func testSwitchingStationsDoesNotLetTheOldStreamStealTheContext() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.playback.nowPlaying = NowPlayingMedia(song: "Url Stream", mid: "https://old.example.com/live")
        state.pendingStreamContext = .init(
            pid: 42, stationName: "New Station", browseMID: "u33", imageURL: "new.jpg",
            streamURL: "https://new.example.com/live", previousMID: "https://old.example.com/live"
        )

        // The amp replays the outgoing station as a generic Url Stream event.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "https://old.example.com/live"))
        XCTAssertNil(state.nowPlaying.station)
        XCTAssertNotNil(state.pendingStreamContext)

        // The new station then arrives and gets its name.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "https://new.example.com/live"))
        XCTAssertEqual(state.nowPlaying.station, "New Station")
        XCTAssertEqual(state.browseMID(forDeviceMID: "https://new.example.com/live"), "u33")
        XCTAssertNil(state.browseMID(forDeviceMID: "https://old.example.com/live"))
    }

    @MainActor
    func testStartingAPlayLetsTheSameErrorShowAgain() {
        let state = AppState()
        state.setError(.playbackFailed("Unable to stream from TuneIn. Please try again later."))
        state.toast = nil

        // The user retries the same station.
        _ = state.beginTrackLoad()
        state.setError(.playbackFailed("Unable to stream from TuneIn. Please try again later."))

        XCTAssertEqual(state.toast?.text, "Unable to stream from TuneIn. Please try again later.")
    }

    @MainActor
    func testResolvedImageURLUpgradesPlaintextArtwork() {
        let state = AppState()

        XCTAssertEqual(
            state.resolvedImageURL(forMID: "s1", originalURL: "http://art.example.com/a.jpg"),
            "https://art.example.com/a.jpg"
        )
        // Device-hosted artwork stays plaintext; the local network is allowed.
        XCTAssertEqual(
            state.resolvedImageURL(forMID: "s2", originalURL: "http://192.168.8.219:8200/a.jpg"),
            "http://192.168.8.219:8200/a.jpg"
        )
    }

    // MARK: - Artwork Resolution

    @MainActor
    func testCustomArtworkIsNotUpgradedBackToTheOriginal() {
        let state = AppState()
        state.imageCache.customStationImages["s1"] = "https://example.com/my-cover.jpg"

        let artwork = state.artwork(forMID: "s1", originalURL: "https://cdns-images.dzcdn.net/images/x/250x250.jpg")

        XCTAssertEqual(artwork.base?.absoluteString, "https://example.com/my-cover.jpg")
        // The upgrade must never be the artwork the custom image replaced.
        XCTAssertNotEqual(artwork.highRes?.absoluteString.contains("dzcdn.net"), true)
    }

    @MainActor
    func testArtworkUpgradeComesFromTheImageActuallyShown() {
        let state = AppState()

        let artwork = state.artwork(forMID: "s2", originalURL: "https://cdns-images.dzcdn.net/images/x/250x250.jpg")

        XCTAssertEqual(artwork.base?.absoluteString, "https://cdns-images.dzcdn.net/images/x/250x250.jpg")
        XCTAssertEqual(artwork.highRes?.absoluteString, "https://cdns-images.dzcdn.net/images/x/1000x1000.jpg")
    }

    @MainActor
    func testTwoURLStreamsSharingAPlaceholderMidStillEnrich() {
        // Captured from the amp: every raw url stream is reported as mid "1".
        let state = AppState()
        state.selectedPlayerID = 42
        state.playback.nowPlaying = NowPlayingMedia(song: "Url Stream", mid: "1")
        state.pendingStreamContext = .init(
            pid: 42, stationName: "France Musique", browseMID: "u40", imageURL: "",
            streamURL: "https://icecast.radiofrance.fr/francemusique-hifi.aac", previousMID: "1"
        )

        // The outgoing stream is replayed under the same placeholder mid.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "1"))
        XCTAssertNotNil(state.pendingStreamContext)

        // The station we asked for arrives, indistinguishable except for its turn.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "1"))
        XCTAssertEqual(state.nowPlaying.station, "France Musique")
        XCTAssertEqual(state.browseMID(forDeviceMID: "1"), "u40")
    }

    @MainActor
    func testFavoriteMatchesWhenTheDeviceSwitchesScheme() {
        // Captured: the same station reported over http on one play and https on the next.
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(mid: "https://provisioning.streamtheworld.com/pls/KLINAMAAC")
        let favorite = BrowseItem(
            name: "KLIN", type: .station,
            mid: "http://provisioning.streamtheworld.com/pls/KLINAMAAC"
        )

        XCTAssertTrue(state.isNowPlaying(favorite))
    }

    @MainActor
    func testTuneInFavoriteMatchesWithAnEmptyStationName() {
        // Captured: album_id carries the station id while station comes back empty.
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(
            albumID: "s44491", mid: "https://open.live.bbc.co.uk/mediaselector/6/redir", station: ""
        )
        let favorite = BrowseItem(name: "BBC Radio 6 Music", type: .station, mid: "s44491")

        XCTAssertTrue(state.isNowPlaying(favorite))
    }

    @MainActor
    func testATrackIsNotMatchedByItsAlbumID() {
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(albumID: "82425106", mid: "82425107")
        let track = BrowseItem(name: "Some Song", type: .song, mid: "82425106")

        XCTAssertFalse(state.isNowPlaying(track))
    }

    // MARK: - Station Row Matching

    @MainActor
    func testAStationDoesNotKeepTheLengthOfTheTrackBefore() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "Song", mid: "track"))
        state.setProgress(position: 16_000, duration: 188_000)

        state.setNowPlaying(NowPlayingMedia(type: .station, song: "FIP", mid: "s15198"))

        XCTAssertEqual(state.playbackDuration, 0)
    }

    @MainActor
    func testANewTrackKeepsTheLastLengthUntilItsOwnComes() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "Song", mid: "track"))
        state.setProgress(position: 16_000, duration: 188_000)

        state.setNowPlaying(NowPlayingMedia(song: "Next", mid: "next"))

        XCTAssertEqual(state.playbackDuration, 188_000)
    }

    @MainActor
    func testStationNamedAfterItsStreamIsHighlighted() {
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(mid: "https://icecast.radiofrance.fr/fip-hifi.aac")
        let row = BrowseItem(name: "https://icecast.radiofrance.fr/fip-hifi.aac", type: .station, mid: "u32")

        XCTAssertTrue(state.isNowPlaying(row))
    }

    @MainActor
    func testTwoStationsSharingAFileNameAreToldApart() {
        let state = AppState()
        state.playback.nowPlaying = NowPlayingMedia(mid: "https://a.example.com/classic.aac")
        let playing = BrowseItem(name: "https://a.example.com/classic.aac", type: .station, mid: "u1")
        let other = BrowseItem(name: "https://b.example.com/classic.aac", type: .station, mid: "u2")

        XCTAssertTrue(state.isNowPlaying(playing))
        XCTAssertFalse(state.isNowPlaying(other))
        // And they no longer read the same in the list.
        XCTAssertNotEqual(playing.displayTitle, other.displayTitle)
    }

    // MARK: - Timeline Hold On Resume

    @MainActor
    func testTimelineHoldsUntilTheAmpConfirmsTheResume() async throws {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 16_000, duration: 188_000)
        state.setPlayStateOptimistically(.pause)

        state.setPlayStateOptimistically(.play)
        try await Task.sleep(for: .milliseconds(120))

        // The amp has not answered, so the position must not have moved.
        XCTAssertFalse(state.isTimelineRunning)
        XCTAssertEqual(state.playback.interpolatedPosition(at: Date()), state.playbackPosition)
    }

    @MainActor
    func testTimelineRunsOnceTheAmpConfirms() async throws {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 16_000, duration: 188_000)
        state.setPlayStateOptimistically(.pause)
        state.setPlayStateOptimistically(.play)

        // The amp reports that it resumed.
        state.setPlayState(.play)
        XCTAssertTrue(state.isTimelineRunning)

        try await Task.sleep(for: .milliseconds(120))
        XCTAssertGreaterThan(state.playback.interpolatedPosition(at: Date()), state.playbackPosition)
    }

    @MainActor
    func testAProgressReportAlsoReleasesTheHold() {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 16_000, duration: 188_000)
        state.setPlayStateOptimistically(.pause)
        state.setPlayStateOptimistically(.play)

        state.setProgress(position: 16_500, duration: 188_000)

        XCTAssertTrue(state.isTimelineRunning)
    }

    // MARK: - Progress On Pause

    @MainActor
    func testPausingFreezesWherePlaybackActuallyGot() async throws {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 16_000, duration: 188_000)

        // Playback runs on past the last position the amp sent.
        try await Task.sleep(for: .milliseconds(150))
        state.setPlayState(.pause)

        // Pausing must not rewind to the amp's last report.
        XCTAssertGreaterThan(state.playbackPosition, 16_000)
        XCTAssertLessThan(state.playbackPosition, 17_000)
    }

    // MARK: - Progress On Resume

    @MainActor
    func testAStationMovingToItsNextSongDropsTheOldTrackMetadata() {
        let state = AppState()
        let station = "http://s-09.wefunkradio.com:81/wefunk64.mp3"
        state.setNowPlaying(NowPlayingMedia(song: "estrelar", imageURL: "http://art/a.jpg", mid: station))
        state.setTrackMetadata(TrackMetadata(codec: "MP3", albumArtURI: "http://old/art.png"))

        // Same mid, the station's own URL, and a different song. This is a different track.
        state.setNowPlaying(NowPlayingMedia(song: "i'll be gone", imageURL: "http://art/b.jpg", mid: station))

        XCTAssertNil(state.trackMetadata)
    }

    /// What the Marantz reports for BBC Radio 4 on TuneIn, playing and then paused.
    private func bbcRadio4(paused: Bool) -> NowPlayingMedia {
        let stream = "https://open.live.bbc.co.uk/mediaselector/6/redir/version/2.0/mediaset/audio-syndication-low/vpid/bbc_radio_fourfm"
        return NowPlayingMedia(
            type: .station, song: paused ? "96 kbps hls" : "",
            imageURL: paused ? "" : "https://cdn-profiles.tunein.com/s25419/images/logod.png?t=1",
            albumID: "s25419", mid: paused ? stream + "?jwt_auth=token" : String(stream.prefix(40)) + "s25419",
            qid: 1, sid: 3, station: paused ? "BBC Radio 4 (London, UK)" : "BBC Radio 4"
        )
    }

    @MainActor
    func testAPausedStationKeepsItsArtwork() {
        let state = AppState()
        state.setNowPlaying(bbcRadio4(paused: false))

        state.setNowPlaying(bbcRadio4(paused: true))

        XCTAssertEqual(state.nowPlaying.imageURL, "https://cdn-profiles.tunein.com/s25419/images/logod.png?t=1")
    }

    /// What the Marantz reports for a raw URL stream, a TuneIn custom URL among them.
    private let urlStream = NowPlayingMedia(
        type: .song, song: "Url Stream", album: "Url Stream", artist: "Url Stream",
        albumID: "1", mid: "1", qid: 1, sid: 1024
    )

    @MainActor
    func testAURLStreamTakesNoImageFromAnEarlierTrack() {
        let state = AppState()
        // SoundCloud tracks report "1" as their album id, the URL streams' placeholder.
        state.setNowPlaying(NowPlayingMedia(
            type: .song, song: "Shambhala", imageURL: "https://i1.sndcdn.com/\(UUID().uuidString).jpg",
            albumID: "1", mid: "soundcloud:tracks:\(UUID().uuidString)", sid: 9
        ))

        state.setNowPlaying(urlStream)

        XCTAssertEqual(state.resolvedImageURL(forMID: state.nowPlaying.mid, originalURL: state.nowPlaying.imageURL), "")
    }

    @MainActor
    func testATracksAlbumIDKeysNoImage() {
        let state = AppState()
        let album = "album-\(UUID().uuidString)"

        state.setNowPlaying(NowPlayingMedia(type: .song, song: "Track", imageURL: "https://art/x.jpg", albumID: album, mid: "t1"))

        XCTAssertNil(state.cachedImageURLs[album])
    }

    @MainActor
    func testAURLStreamsImageIsNotKeptUnderThePlaceholder() {
        let state = AppState()
        let image = "https://art/\(UUID().uuidString).jpg"

        state.setNowPlaying(NowPlayingMedia(type: .song, song: "Url Stream", imageURL: image, albumID: "1", mid: "1", sid: 1024))

        XCTAssertNotEqual(state.cachedImageURLs["1"], image)
    }

    @MainActor
    func testATrackWithoutArtworkTakesNoStationsImage() {
        let state = AppState()
        state.setNowPlaying(bbcRadio4(paused: false))

        state.setNowPlaying(NowPlayingMedia(type: .song, song: "Track", albumID: "s25419", mid: "t1"))

        XCTAssertEqual(state.nowPlaying.imageURL, "")
    }

    @MainActor
    func testAStationMovingToItsNextSongKeepsPlayingTheTimeline() {
        let state = AppState()
        let station = "http://s-09.wefunkradio.com:81/wefunk64.mp3"
        state.setNowPlaying(NowPlayingMedia(song: "estrelar", imageURL: "http://art/a.jpg", mid: station))
        state.setProgress(position: 90_000, duration: 0)

        state.setNowPlaying(NowPlayingMedia(song: "i'll be gone", imageURL: "http://art/b.jpg", mid: station))

        // The stream never stopped, so the position must not go back to the start.
        XCTAssertEqual(state.playbackPosition, 90_000)
    }

    @MainActor
    func testTheSameTrackReportedAgainKeepsItsMetadata() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "estrelar", imageURL: "http://art/a.jpg", mid: "s1"))
        state.setTrackMetadata(TrackMetadata(codec: "MP3"))

        // The amp repeats now-playing events for the track already on screen.
        state.setNowPlaying(NowPlayingMedia(song: "estrelar", imageURL: "http://art/a.jpg", mid: "s1"))

        XCTAssertNotNil(state.trackMetadata)
    }

    @MainActor
    func testANewTrackIgnoresTheZeroTheAmpReportsFirst() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "A", mid: "A"))
        let baseline = state.playback.lastProgressUpdate

        // Arrives a couple of seconds in, reporting a position playback has already passed.
        state.setProgress(position: 0, duration: 519_000)

        // The interpolation baseline must not move, or the bar jumps back to the start.
        XCTAssertEqual(state.playback.lastProgressUpdate, baseline)
        XCTAssertEqual(state.playbackPosition, 0)
    }

    @MainActor
    func testTheDurationIsTakenFromTheZeroTheAmpReportsFirst() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "A", mid: "A"))

        state.setProgress(position: 0, duration: 519_000)

        // The amp sends the duration with that first event; dropping it leaves no bar.
        XCTAssertEqual(state.playbackDuration, 519_000)
    }

    @MainActor
    func testTheRealPositionAfterANewTrackIsTaken() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "A", mid: "A"))
        state.setProgress(position: 0, duration: 519_000)

        state.setProgress(position: 1_000, duration: 519_000)

        XCTAssertEqual(state.playbackPosition, 1_000)
    }

    @MainActor
    func testAZeroLongAfterTheTrackStartedIsTaken() {
        let state = AppState()
        state.setNowPlaying(NowPlayingMedia(song: "A", mid: "A"))
        state.setProgress(position: 30_000, duration: 519_000)
        // Past the window, so a zero is the track really being back at the start.
        state.playback.positionBaselineAt = Date().addingTimeInterval(-30)

        state.setProgress(position: 0, duration: 519_000)

        XCTAssertEqual(state.playbackPosition, 0)
    }

    @MainActor
    func testResumeIgnoresTheZeroTheAmpReportsFirst() {
        let state = AppState()
        state.setProgress(position: 16_000, duration: 188_000)
        state.setPlayState(.pause)
        state.setPlayState(.play)

        state.setProgress(position: 0, duration: 188_000)

        XCTAssertEqual(state.playbackPosition, 16_000)
    }

    @MainActor
    func testTheRealPositionAfterAResumeIsTaken() {
        let state = AppState()
        state.setProgress(position: 16_000, duration: 188_000)
        state.setPlayState(.pause)
        state.setPlayState(.play)
        state.setProgress(position: 0, duration: 188_000)

        state.setProgress(position: 17_000, duration: 188_000)

        XCTAssertEqual(state.playbackPosition, 17_000)
    }

    @MainActor
    func testZeroIsTakenWhenPlaybackDidNotJustResume() {
        let state = AppState()
        state.setPlayState(.play)
        state.setProgress(position: 16_000, duration: 188_000)

        // A second zero, with no resume in between, is a real one.
        state.setProgress(position: 0, duration: 188_000)

        XCTAssertEqual(state.playbackPosition, 0)
    }

    // MARK: - Now Playing Display

    @MainActor
    func testPlayingStationWithoutTrackNameShowsTheStation() {
        let media = NowPlayingMedia(song: "", mid: "https://bbc/6music", station: "BBC Radio 6 Music")

        XCTAssertEqual(media.displayedTitle, "BBC Radio 6 Music")
        // Would only repeat the title.
        XCTAssertNil(media.displayedStation)
    }

    @MainActor
    func testStationWithATrackNameKeepsBothLines() {
        let media = NowPlayingMedia(song: "Roy Ayers", mid: "https://wefunk", station: "WEFUNK Radio")

        XCTAssertEqual(media.displayedTitle, "Roy Ayers")
        XCTAssertEqual(media.displayedStation, "WEFUNK Radio")
    }

    @MainActor
    func testAnInputNamedAsBothSongAndStationShowsOneLine() {
        let media = NowPlayingMedia(type: .station, song: "Line In", mid: "inputs/line_in_1", station: "Line In")

        XCTAssertEqual(media.displayedTitle, "Line In")
        XCTAssertNil(media.displayedStation)
    }

    @MainActor
    func testNothingPlayingStillSaysNotPlaying() {
        XCTAssertEqual(NowPlayingMedia().displayedTitle, "Not Playing")
    }

    // MARK: - Errors

    @MainActor
    func testAFailedGroupingShowsABanner() {
        let state = AppState()

        state.setError(.groupFailed("The speaker did not answer"))

        XCTAssertEqual(state.toast?.text, "The speaker did not answer")
    }

    @MainActor
    func testAnAmpSystemErrorShowsNoBanner() {
        let state = AppState()

        state.setError(.deviceError("Command under process"))

        XCTAssertNil(state.toast)
    }

    // MARK: - Playback Error Dedupe

    @MainActor
    func testRepeatedPlaybackErrorShowsOneBanner() {
        let state = AppState()

        state.setError(.playbackFailed("Unable to stream from TuneIn. Please try again later."))
        XCTAssertEqual(state.toast?.text, "Unable to stream from TuneIn. Please try again later.")

        state.toast = nil
        state.setError(.playbackFailed("Unable to stream from TuneIn. Please try again later."))
        XCTAssertNil(state.toast)

        state.setError(.playbackFailed("A different error"))
        XCTAssertEqual(state.toast?.text, "A different error")
    }

    // MARK: - Stream Play Context

    @MainActor
    func testSetNowPlayingEnrichesGenericURLStream() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.pendingStreamContext = .init(
            pid: 42, stationName: "My Radio",
            browseMID: "https://stream.example.com/live",
            imageURL: "https://example.com/art.jpg",
            streamURL: "https://stream.example.com/live",
            previousMID: state.nowPlaying.mid
        )

        let generic = NowPlayingMedia(
            song: "Url Stream", album: "Url Stream", artist: "Url Stream",
            mid: "https://stream.example.com/live"
        )
        state.setNowPlaying(generic)

        XCTAssertEqual(state.nowPlaying.station, "My Radio")
        XCTAssertEqual(state.nowPlaying.imageURL, "https://example.com/art.jpg")
        // Context stays alive for subsequent device events with same stream
        XCTAssertNotNil(state.pendingStreamContext)
    }

    @MainActor
    func testOldTrackTailEventDoesNotKillFreshStreamContext() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.playback.nowPlaying = NowPlayingMedia(song: "Old Song", mid: "old-track-mid")
        state.pendingStreamContext = .init(
            pid: 42, stationName: "Fresh Station",
            browseMID: "u32", imageURL: "art.jpg",
            streamURL: "https://stream.example.com/live",
            previousMID: "old-track-mid"
        )

        // The device replays the outgoing track before the stream starts.
        state.setNowPlaying(NowPlayingMedia(song: "Old Song", mid: "old-track-mid"))
        XCTAssertNotNil(state.pendingStreamContext)

        // The stream then arrives and still gets enriched.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "https://device.resolved/url"))
        XCTAssertEqual(state.nowPlaying.station, "Fresh Station")
    }

    @MainActor
    func testGenuinelyNewTrackDropsStaleStreamContext() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.pendingStreamContext = .init(
            pid: 42, stationName: "Stale Station", browseMID: "u32", imageURL: "art.jpg",
            streamURL: "https://stream.example.com/live", previousMID: "old-track-mid"
        )

        state.setNowPlaying(NowPlayingMedia(song: "Some New Song", mid: "another-track"))

        XCTAssertNil(state.pendingStreamContext)
        XCTAssertNil(state.nowPlaying.station)
    }

    @MainActor
    func testStreamContextBoundToOneStreamDoesNotEnrichAnother() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.pendingStreamContext = .init(
            pid: 42, stationName: "First Station", browseMID: "u32", imageURL: "art.jpg",
            streamURL: "https://one.example.com/live", previousMID: ""
        )
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "https://one.example.com/live"))
        XCTAssertEqual(state.nowPlaying.station, "First Station")

        // A different stream starts (e.g. from the amp itself): no stolen identity.
        state.setNowPlaying(NowPlayingMedia(song: "Url Stream", mid: "https://two.example.com/live"))
        XCTAssertNil(state.nowPlaying.station)
        XCTAssertNil(state.pendingStreamContext)
    }

    @MainActor
    func testRepeatedUrlStreamEventsAllGetEnriched() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.pendingStreamContext = .init(
            pid: 42, stationName: "My Radio",
            browseMID: "https://stream.example.com/live",
            imageURL: "https://example.com/art.jpg",
            streamURL: "https://stream.example.com/live",
            previousMID: state.nowPlaying.mid
        )

        let generic = NowPlayingMedia(
            song: "Url Stream", album: "Url Stream", artist: "Url Stream",
            mid: "https://stream.example.com/live"
        )

        // Device fires 3 now_playing_changed events
        state.setNowPlaying(generic)
        XCTAssertEqual(state.nowPlaying.station, "My Radio")

        state.setNowPlaying(generic)
        XCTAssertEqual(state.nowPlaying.station, "My Radio")

        state.setNowPlaying(generic)
        XCTAssertEqual(state.nowPlaying.station, "My Radio")
    }

    @MainActor
    func testSetNowPlayingDoesNotEnrichNonGenericMedia() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.pendingStreamContext = .init(
            pid: 42, stationName: "Old Station",
            browseMID: "u32", imageURL: "",
            streamURL: "https://old.url", previousMID: ""
        )

        let real = NowPlayingMedia(
            song: "Real Song", album: "Real Album", artist: "Real Artist",
            mid: "s12345", sid: 5
        )
        state.setNowPlaying(real)

        XCTAssertNil(state.nowPlaying.station)
        // Context cleared because a non-"Url Stream" track started
        XCTAssertNil(state.pendingStreamContext)
    }

    @MainActor
    func testSetNowPlayingIgnoresContextForWrongPlayer() {
        let state = AppState()
        state.selectedPlayerID = 99
        state.pendingStreamContext = .init(
            pid: 42, stationName: "Wrong Player",
            browseMID: "u32", imageURL: "",
            streamURL: "https://stream.example.com", previousMID: ""
        )

        let generic = NowPlayingMedia(
            song: "Url Stream", mid: "https://stream.example.com"
        )
        state.setNowPlaying(generic)

        XCTAssertNil(state.nowPlaying.station)
    }

    @MainActor
    func testStreamMIDAliasResolvesCustomArtwork() {
        let state = AppState()
        state.selectedPlayerID = 42
        state.imageCache.customStationImages["u32"] = "https://example.com/custom-art.jpg"
        state.pendingStreamContext = .init(
            pid: 42, stationName: nil, browseMID: "u32",
            imageURL: "", streamURL: "https://icecast.radiofrance.fr/fip-hifi.aac",
            previousMID: ""
        )

        let generic = NowPlayingMedia(
            song: "Url Stream", mid: "https://icecast.radiofrance.fr/fip-hifi.aac"
        )
        state.setNowPlaying(generic)

        let resolved = state.resolvedImageURL(
            forMID: state.nowPlaying.mid, originalURL: ""
        )
        XCTAssertEqual(resolved, "https://example.com/custom-art.jpg")
    }

    @MainActor
    func testDisconnectClearsPendingStreamContext() {
        let state = AppState()
        state.pendingStreamContext = .init(
            pid: 42, stationName: "Test",
            browseMID: "u32", imageURL: "",
            streamURL: "https://example.com", previousMID: ""
        )

        state.setConnectionState(.disconnected)

        XCTAssertNil(state.pendingStreamContext)
    }

    @MainActor
    func testReconnectingKeepsTheSessionAndItsPlaybackState() {
        let state = AppState()
        state.setConnectionState(.connected)
        state.playback.playState = .play
        state.playback.nowPlaying = NowPlayingMedia(song: "Test", mid: "m1")

        state.setConnectionState(.reconnecting)

        XCTAssertTrue(state.hasEstablishedSession)
        XCTAssertEqual(state.playState, .play)
        XCTAssertEqual(state.nowPlaying.song, "Test")
    }

    @MainActor
    func testDisconnectEndsTheSession() {
        let state = AppState()
        state.setConnectionState(.connected)

        state.setConnectionState(.disconnected)

        XCTAssertFalse(state.hasEstablishedSession)
    }

    // MARK: - Group collapse / expand

    @MainActor
    func testGroupCollapsesByDefaultThenExpandsWhenMultiRoom() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Kitchen Left"), Player(pid: 2, name: "Kitchen Right")]
        state.setGroups([SpeakerGroup(gid: 1, name: "Kitchen", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])])

        // Collapsed by default: one row, labelled with the group name.
        XCTAssertEqual(state.displayPlayers.map(\.pid), [1])
        XCTAssertEqual(state.displayName(for: state.players[0]), "Kitchen")

        // Classified as multi-room: both rows, individual names.
        state.setMultiRoomGroups([1])
        XCTAssertEqual(state.displayPlayers.map(\.pid), [1, 2])
        XCTAssertEqual(state.displayName(for: state.players[0]), "Kitchen Left")
    }

    // MARK: - UPnP pair seats

    private func seat(_ role: PairMembership.Role, _ channel: String, _ name: String = "Kitchen") -> PairMembership {
        PairMembership(groupUUID: "g1", role: role, channel: channel, name: name)
    }

    @MainActor
    func testPairRoomNameNamesAGroupMember() {
        let state = AppState()
        state.setPairMemberships([1: seat(.leader, "LEFT")])

        XCTAssertEqual(state.displayName(for: GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader)), "Kitchen")
        XCTAssertEqual(state.displayName(for: GroupPlayer(name: "Bedroom", pid: 2, role: .member)), "Bedroom")
    }

    /// Newer firmware lists a pair as one player and no group: the UPnP room name is all we have.
    @MainActor
    func testPairRoomNameNamesAPlayerTheCLIListsAlone() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Kitchen Left"), Player(pid: 2, name: "Bedroom")]

        state.setPairMemberships([1: seat(.leader, "LEFT")])

        XCTAssertEqual(state.displayName(for: state.players[0]), "Kitchen")
        XCTAssertEqual(state.displayName(for: state.players[1]), "Bedroom")
    }

    @MainActor
    func testPairRoomNameWinsOverTheGroupNameHeuristic() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Kitchen Left"), Player(pid: 2, name: "Kitchen Right")]
        state.setGroups([SpeakerGroup(gid: 1, name: "Kitchen Left + Kitchen Right", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])])

        state.setPairMemberships([1: seat(.leader, "LEFT", "Cuisine"), 2: seat(.follower, "RIGHT", "Cuisine")])

        XCTAssertEqual(state.displayName(for: state.players[0]), "Cuisine")
    }

    @MainActor
    func testANormalSeatLeavesThePlayerNameAlone() {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Den")]

        state.setPairMemberships([1: seat(.leader, "NORMAL", "Den + Bath")])

        XCTAssertEqual(state.displayName(for: state.players[0]), "Den")
    }

    @MainActor
    func testADiscoveredFollowerSeatHidesItsCardAndNamesTheLeader() {
        let state = AppState()
        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left", pair: seat(.leader, "LEFT")),
            DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right", pair: seat(.follower, "RIGHT")),
            DiscoveredDevice(host: "10.0.0.3", friendlyName: "Bath", pair: seat(.follower, "NORMAL", "Den + Bath"))
        ]

        XCTAssertEqual(state.visibleDiscoveredDevices.map(\.friendlyName), ["Kitchen Left", "Bath"])
        XCTAssertEqual(state.displayName(for: state.discoveredDevices[0]), "Kitchen")
        XCTAssertEqual(state.displayName(for: state.discoveredDevices[2]), "Bath")
    }

    @MainActor
    func testAddDiscoveredDeviceTakesANewerSeat() {
        let state = AppState()
        state.addDiscoveredDevice(DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right"))

        state.addDiscoveredDevice(DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right", pair: seat(.follower, "RIGHT")))

        XCTAssertEqual(state.discoveredDevices.count, 1)
        XCTAssertEqual(state.discoveredDevices[0].pair?.role, .follower)
        XCTAssertTrue(state.visibleDiscoveredDevices.isEmpty)
    }

    // MARK: - Stereo follower discovery

    @MainActor
    func testStereoPairFollowerHiddenFromDiscoveryList() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = AppState()
        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left", serialNumber: "SN-L"),
            DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right", serialNumber: "SN-R")
        ]
        state.players = [
            Player(pid: 1, name: "Kitchen Left", serial: "SN-L"),
            Player(pid: 2, name: "Kitchen Right", serial: "SN-R")
        ]
        state.setGroups([SpeakerGroup(gid: 1, name: "Kitchen", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])])

        // Stereo classification (members not multi-room) records the follower serial and persists it.
        state.setMultiRoomGroups([])
        XCTAssertEqual(state.knownFollowerSerials, ["SN-R"])
        XCTAssertEqual(state.visibleDiscoveredDevices.map(\.serialNumber), ["SN-L"])
        XCTAssertEqual(FollowerCache.load(), ["SN-R"])
    }

    @MainActor
    func testMultiRoomMembersNotHiddenFromDiscoveryList() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = AppState()
        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", serialNumber: "SN-L"),
            DiscoveredDevice(host: "10.0.0.2", serialNumber: "SN-R")
        ]
        state.players = [
            Player(pid: 1, name: "Kitchen", serial: "SN-L"),
            Player(pid: 2, name: "Bedroom", serial: "SN-R")
        ]
        state.setGroups([SpeakerGroup(gid: 1, name: "Everywhere", players: [
            GroupPlayer(name: "Kitchen", pid: 1, role: .leader),
            GroupPlayer(name: "Bedroom", pid: 2, role: .member)
        ])])

        state.setMultiRoomGroups([1])
        XCTAssertTrue(state.knownFollowerSerials.isEmpty)
        XCTAssertEqual(state.visibleDiscoveredDevices.count, 2)
    }

    // MARK: - Stereo pair naming

    @MainActor
    private func makePairState() -> AppState {
        let state = AppState()
        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left", serialNumber: "SN-L"),
            DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right", serialNumber: "SN-R")
        ]
        state.players = [
            Player(pid: 1, name: "Kitchen Left", serial: "SN-L"),
            Player(pid: 2, name: "Kitchen Right", serial: "SN-R")
        ]
        // HEOS reports the leader's name as the group name for a configured pair.
        state.setGroups([SpeakerGroup(gid: 1, name: "Kitchen Left", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])])
        return state
    }

    @MainActor
    func testPairLeaderShowsRoomNameNotLeaderName() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([])

        XCTAssertEqual(state.displayName(for: state.players[0]), "Kitchen")
    }

    @MainActor
    func testPairNameIsPersistedForPreConnectDiscovery() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([])

        // Keyed by serial and by leader name; discovery may report either.
        let expected = ["SN-L": "Kitchen", "Kitchen Left": "Kitchen"]
        XCTAssertEqual(state.knownPairNames, expected)
        XCTAssertEqual(FollowerCache.loadPairNames(), expected)
    }

    @MainActor
    func testDiscoveredPairLeaderUsesCachedRoomName() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setMultiRoomGroups([])

        let leader = state.visibleDiscoveredDevices[0]
        XCTAssertEqual(state.displayName(for: leader), "Kitchen")
    }

    @MainActor
    func testBonjourPairLeaderWithoutSerialStillShowsRoomName() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setMultiRoomGroups([])

        // Bonjour reports no serial, so only the leader name can carry the mapping.
        let bonjourLeader = DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left")
        XCTAssertEqual(state.displayName(for: bonjourLeader), "Kitchen")
    }

    @MainActor
    func testBonjourFollowerWithoutSerialIsHidden() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setMultiRoomGroups([])

        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left"),
            DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right")
        ]

        XCTAssertEqual(state.visibleDiscoveredDevices.map(\.friendlyName), ["Kitchen Left"])
    }

    /// A group whose UPnP channels could not be read only collapses by fallback: caching its
    /// members by name would hide a plain multi-room speaker from discovery for good.
    @MainActor
    func testUnclassifiedGroupDoesNotHideItsMembersFromDiscovery() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertTrue(state.knownFollowerNames.isEmpty)
        XCTAssertTrue(FollowerCache.loadFollowerNames().isEmpty)
        state.discoveredDevices = [
            DiscoveredDevice(host: "10.0.0.1", friendlyName: "Kitchen Left"),
            DiscoveredDevice(host: "10.0.0.2", friendlyName: "Kitchen Right")
        ]
        XCTAssertEqual(
            state.visibleDiscoveredDevices.map(\.friendlyName),
            ["Kitchen Left", "Kitchen Right"]
        )
    }

    /// The speaker that did not answer used to vanish with the group taken for a pair.
    @MainActor
    func testAGroupWhoseChannelsWentUnreadStillShowsItsSpeakers() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertEqual(state.multiRoomGroupIDs, [1])
    }

    @MainActor
    func testAKnownPairStaysOneSpeakerWhenItsChannelsGoUnread() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setMultiRoomGroups([])

        state.setMultiRoomGroups([], unconfirmed: [1])
        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertTrue(state.multiRoomGroupIDs.isEmpty)
    }

    @MainActor
    func testOneHalfReadAsPairedIsEnough() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setPairMemberships([1: PairMembership(groupUUID: "kitchen", role: .leader, channel: "LEFT", name: "Kitchen")])

        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertTrue(state.multiRoomGroupIDs.isEmpty)
    }

    /// Same fallback, reached by serial: a Bonjour result that does carry one must not be
    /// hidden either, or a multi-room speaker vanishes until the channels read cleanly again.
    @MainActor
    func testUnclassifiedGroupDoesNotCacheItsMembersBySerial() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertTrue(state.knownFollowerSerials.isEmpty)
        XCTAssertTrue(FollowerCache.load().isEmpty)
        XCTAssertEqual(
            state.visibleDiscoveredDevices.map(\.friendlyName),
            ["Kitchen Left", "Kitchen Right"]
        )
    }

    /// A name learned from an unread group would survive as a pair label it was never proven to be.
    @MainActor
    func testUnclassifiedGroupDoesNotCacheAPairName() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()

        state.setMultiRoomGroups([], unconfirmed: [1])

        XCTAssertTrue(state.knownPairNames.isEmpty)
        XCTAssertTrue(FollowerCache.loadPairNames().isEmpty)
    }

    @MainActor
    func testDemoDataNeverTouchesTheRealCaches() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.persistsDiscoveryCaches = false

        state.setMultiRoomGroups([])

        XCTAssertTrue(state.knownFollowerNames.isEmpty)
        XCTAssertTrue(FollowerCache.loadFollowerNames().isEmpty)
        XCTAssertTrue(FollowerCache.loadPairNames().isEmpty)
    }

    @MainActor
    func testUngroupingClearsTheHidingCaches() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setMultiRoomGroups([])
        XCTAssertFalse(state.knownFollowerNames.isEmpty)

        // The pair was taken apart, so the follower must become selectable again.
        state.setGroups([])
        state.setMultiRoomGroups([])

        XCTAssertTrue(state.knownFollowerNames.isEmpty)
        XCTAssertTrue(state.knownPairNames.isEmpty)
        XCTAssertTrue(FollowerCache.loadFollowerNames().isEmpty)
    }

    @MainActor
    func testUnknownDeviceKeepsItsFriendlyName() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = AppState()
        let device = DiscoveredDevice(host: "10.0.0.9", friendlyName: "Office", serialNumber: "SN-X")

        XCTAssertEqual(state.displayName(for: device), "Office")
    }

    @MainActor
    func testCorrectGroupNameIsLeftAlone() {
        FollowerCache.clear()
        defer { FollowerCache.clear() }
        let state = makePairState()
        state.setGroups([SpeakerGroup(gid: 1, name: "Kitchen", players: [
            GroupPlayer(name: "Kitchen Left", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen Right", pid: 2, role: .member)
        ])])

        state.setMultiRoomGroups([])

        XCTAssertEqual(state.displayName(for: state.players[0]), "Kitchen")
    }

    // MARK: - Per-speaker volume

    @MainActor
    func testSetPlayerVolumeStoresPerPid() {
        let state = AppState()
        state.setPlayerVolume(pid: 5001, level: 42)
        state.setPlayerVolume(pid: 5002, level: 38)
        XCTAssertEqual(state.playerVolumes[5001], 42)
        XCTAssertEqual(state.playerVolumes[5002], 38)
    }

    @MainActor
    func testSetPlayerVolumeIgnoredWhileAdjusting() {
        let state = AppState()
        state.setPlayerVolume(pid: 5001, level: 40)
        state.setAdjustingVolume(pid: 5001, true)

        state.setPlayerVolume(pid: 5001, level: 90) // event during drag, must be ignored

        XCTAssertEqual(state.playerVolumes[5001], 40)

        state.setAdjustingVolume(pid: 5001, false)
        state.setPlayerVolume(pid: 5001, level: 90)
        XCTAssertEqual(state.playerVolumes[5001], 90)
    }

    @MainActor
    func testAdjustingOnePidDoesNotBlockAnother() {
        let state = AppState()
        state.setAdjustingVolume(pid: 5001, true)
        state.setPlayerVolume(pid: 5002, level: 55)
        XCTAssertEqual(state.playerVolumes[5002], 55)
    }

    // MARK: - A radio started from here

    @MainActor
    private func radioStarts(awaited: Bool, reports: [PlayState]) -> Int {
        let state = AppState()
        var starts = 0
        state.onRadioStarted = { starts += 1 }
        state.playback.awaitsRadioStart = awaited
        reports.forEach(state.setPlayState)
        return starts
    }

    @MainActor
    func testTheSpeakerPlayingTheRadioAskedForReportsItsStart() {
        XCTAssertEqual(radioStarts(awaited: true, reports: [.stop, .play]), 1)
    }

    @MainActor
    func testARadioStartIsReportedOnce() {
        XCTAssertEqual(radioStarts(awaited: true, reports: [.play, .pause, .play]), 1)
    }

    @MainActor
    func testPlayWithNoRadioAskedForReportsNoStart() {
        XCTAssertEqual(radioStarts(awaited: false, reports: [.play]), 0)
    }

    @MainActor
    func testARadioStillLoadingHasNotStarted() {
        XCTAssertEqual(radioStarts(awaited: true, reports: [.stop]), 0)
    }

    // MARK: - Receiver

    @MainActor
    func testTheReceiverItCanSwitchAndItsZonesAreKept() {
        let state = AppState()

        state.setPowerControlHost("192.0.2.10")
        state.setReceiverZones(ReceiverZones(mainZoneOn: false, zone2On: true, zone2Volume: 14))

        XCTAssertEqual(state.powerControlHost, "192.0.2.10")
        XCTAssertEqual(state.receiverZones?.zone2Volume, 14)
    }
}
