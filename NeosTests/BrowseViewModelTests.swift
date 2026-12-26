import XCTest
@testable import Neos
import HEOSKit
import NeosDomain

final class BrowseViewModelTests: XCTestCase {
    @MainActor
    func testBrowseSourceIgnoresStaleResponseFromPreviousSelection() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let backend = MockBrowseBackend()

        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { sid in
                try await backend.browseSource(sid: sid)
            },
            browseContainer: { sid, cid, range in
                try await backend.browseContainer(sid: sid, cid: cid, range: range)
            }
        )

        let sourceA = MusicSource(sid: 101, name: "Source A")
        let sourceB = MusicSource(sid: 202, name: "Source B")

        viewModel.selectSource(sourceA)
        viewModel.selectSource(sourceB)

        await waitUntil(timeout: 1.0) {
            await backend.pendingSourceRequestCount() == 2
        }

        await backend.resumeBrowseSource(
            sid: 202,
            with: BrowseResult(items: [BrowseItem(name: "B track", cid: "b-cid", browsable: true)])
        )
        await waitUntil { viewModel.items.map(\.name) == ["B track"] }

        XCTAssertEqual(viewModel.items.map(\.name), ["B track"])
        XCTAssertEqual(viewModel.browseStack.last?.sid, 202)

        await backend.resumeBrowseSource(
            sid: 101,
            with: BrowseResult(items: [BrowseItem(name: "A track", cid: "a-cid", browsable: true)])
        )
        await yieldForTask()

        XCTAssertEqual(viewModel.items.map(\.name), ["B track"])
        XCTAssertFalse(viewModel.isLoading)
    }

    @MainActor
    func testMenuOptionsLeaveOutThePlayableContainerFlag() {
        let state = AppState()
        let viewModel = BrowseViewModel(service: HEOSService(stateUpdater: state), state: state)
        viewModel.browseOptions = [
            ServiceOption(context: .browse, id: 21, name: "Playable Container"),
            ServiceOption(context: .browse, id: ServiceOption.addToFavoritesID, name: "Add to HEOS Favorites"),
            ServiceOption(context: .play, id: ServiceOption.thumbsUpID, name: "Thumbs Up"),
        ]

        XCTAssertEqual(viewModel.menuOptions.map(\.id), [ServiceOption.addToFavoritesID])
    }

    @MainActor
    func testGoBackPushesToForwardStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 2)
        XCTAssertFalse(viewModel.canGoForward)

        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 1)
        XCTAssertTrue(viewModel.canGoForward)
    }

    // MARK: - Pages

    @MainActor
    func testAPageHandsANewPlaceOverInsteadOfLoadingIt() async {
        let state = AppState()
        var containerFetches = 0
        let viewModel = BrowseViewModel(
            service: HEOSService(stateUpdater: state),
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Album", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in
                containerFetches += 1
                return BrowseResult(items: [])
            }
        )
        viewModel.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await waitUntil { viewModel.items.map(\.name) == ["Album"] }
        var opened: [BrowseLocation] = []
        viewModel.openPage = { opened.append($0) }

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        XCTAssertEqual(opened.map { $0.browseStack.map(\.cid) }, [[nil, "c1"]])
        XCTAssertEqual(viewModel.browseStack.count, 1)
        XCTAssertEqual(viewModel.items.map(\.name), ["Album"])
        XCTAssertEqual(containerFetches, 0)
    }

    @MainActor
    func testAPageHandsSettingsOverAndStaysWhereItIs() {
        let state = AppState()
        let viewModel = BrowseViewModel(service: HEOSService(stateUpdater: state), state: state)
        var opened: [BrowseLocation] = []
        viewModel.openPage = { opened.append($0) }

        viewModel.navigateToSettings()

        XCTAssertEqual(opened.map(\.destination), [.settings])
        XCTAssertEqual(viewModel.currentDestination, .home)
    }

    @MainActor
    func testStartingAPageLoadsItsPlace() async {
        let state = AppState()
        let viewModel = BrowseViewModel(
            service: HEOSService(stateUpdater: state),
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, cid, _ in BrowseResult(items: [BrowseItem(name: "Track in \(cid)", mid: "m1", playable: true)]) }
        )
        let root = BrowseTarget(sid: 1, name: "TIDAL", serviceName: "TIDAL")
        let album = BrowseTarget(sid: 1, cid: "c1", name: "Album", mediaType: .album, serviceName: "TIDAL")

        viewModel.start(at: BrowseLocation(destination: .browse(root), browseStack: [root, album], searchContext: nil))
        await waitUntil { viewModel.items.map(\.name) == ["Track in c1"] }

        XCTAssertEqual(viewModel.browseStack, [root, album])
        XCTAssertFalse(viewModel.canGoBack)
    }

    @MainActor
    func testAPageStartedOnASourceLoadsItsFirstPage() async {
        let state = AppState()
        var askedFor: [Int] = []
        let viewModel = BrowseViewModel(
            service: HEOSService(stateUpdater: state),
            state: state,
            browseSource: { sid in
                askedFor.append(sid)
                return BrowseResult(items: [BrowseItem(name: "Albums", cid: "albums", browsable: true)])
            }
        )
        let source = MusicSource(sid: 5, name: "Deezer")

        viewModel.start(at: .root(of: source))
        await waitUntil { viewModel.items.map(\.name) == ["Albums"] }

        XCTAssertEqual(askedFor, [5])
        XCTAssertEqual(viewModel.currentLocationName, "Deezer")
        XCTAssertFalse(viewModel.canGoBack)
    }

    @MainActor
    func testSelectingASourceOpensTheSamePlaceATabStartsOn() {
        let state = AppState()
        let viewModel = BrowseViewModel(service: HEOSService(stateUpdater: state), state: state)
        var opened: [BrowseLocation] = []
        viewModel.openPage = { opened.append($0) }
        let source = MusicSource(sid: 5, name: "Deezer")

        viewModel.selectSource(source)

        XCTAssertEqual(opened, [.root(of: source)])
    }

    @MainActor
    func testTheQueueIsAPlaceWithoutAPath() {
        XCTAssertEqual(BrowseLocation.queue.destination, .queue)
        XCTAssertTrue(BrowseLocation.queue.browseStack.isEmpty)
    }

    @MainActor
    func testAnAlbumPageOpensOnItsArtwork() async {
        let state = AppState()
        let viewModel = BrowseViewModel(
            service: HEOSService(stateUpdater: state),
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: [BrowseItem(name: "Track", mid: "m1", playable: true)]) }
        )
        let root = BrowseTarget(sid: 1, name: "TIDAL", serviceName: "TIDAL")
        let album = BrowseTarget(sid: 1, cid: "c1", name: "Album", mediaType: .album, serviceName: "TIDAL")

        viewModel.start(at: BrowseLocation(destination: .browse(root), browseStack: [root, album], searchContext: nil))
        await waitUntil { !viewModel.items.isEmpty }

        XCTAssertTrue(viewModel.opensOnArtwork)
    }

    @MainActor
    func testAPageOutsideAContainerOpensOnItsTitle() {
        let state = AppState()
        let viewModel = BrowseViewModel(service: HEOSService(stateUpdater: state), state: state)

        XCTAssertFalse(viewModel.opensOnArtwork)
    }

    // MARK: - Scroll Restoration

    @MainActor
    private func openAlbumFromScrolledList(headerScrolledAway: Bool) async -> BrowseViewModel {
        let state = AppState()
        let albums = (1...200).map { BrowseItem(name: "Album \($0)", cid: "al-\($0)", browsable: true) }
        let viewModel = BrowseViewModel(
            service: MockAudioService(),
            state: state,
            browseSource: { _ in BrowseResult(items: albums) },
            browseContainer: { _, _, _ in BrowseResult(items: [BrowseItem(name: "Track", type: .song, mid: "t1", playable: true)]) }
        )
        viewModel.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await waitUntil { viewModel.items.count == 200 }
        viewModel.visibleTopID = "al-180"
        viewModel.isHeaderScrolledAway = headerScrolledAway
        viewModel.browseItem(albums[179])
        await waitUntil { viewModel.items.map(\.name) == ["Track"] }
        return viewModel
    }

    @MainActor
    func testBackReturnsToTheRowThatWasAtTheTop() async {
        let viewModel = await openAlbumFromScrolledList(headerScrolledAway: true)

        viewModel.goBack()

        XCTAssertEqual(viewModel.items.count, 200)
        XCTAssertEqual(viewModel.visibleTopID, "al-180")
        XCTAssertTrue(viewModel.isHeaderScrolledAway)
    }

    @MainActor
    func testBackToAPageWithItsHeaderInViewStaysAtTheTop() async {
        let viewModel = await openAlbumFromScrolledList(headerScrolledAway: false)

        viewModel.goBack()

        XCTAssertNil(viewModel.visibleTopID)
    }

    @MainActor
    func testANewPageStartsAtTheTop() async {
        let viewModel = await openAlbumFromScrolledList(headerScrolledAway: true)

        XCTAssertNil(viewModel.visibleTopID)
        XCTAssertFalse(viewModel.isHeaderScrolledAway)
    }

    @MainActor
    func testARestoredPositionSurvivesASecondRoundTrip() async {
        let viewModel = await openAlbumFromScrolledList(headerScrolledAway: true)
        viewModel.goBack()

        viewModel.browseItem(BrowseItem(name: "Album 180", cid: "al-180", browsable: true))
        await waitUntil { viewModel.items.map(\.name) == ["Track"] }
        viewModel.goBack()

        XCTAssertEqual(viewModel.visibleTopID, "al-180")
    }

    @MainActor
    func testForwardReturnsToTheRowThatWasAtTheTop() async {
        let viewModel = await openAlbumFromScrolledList(headerScrolledAway: true)
        viewModel.visibleTopID = "t1"
        viewModel.isHeaderScrolledAway = true

        viewModel.goBack()
        viewModel.goForward()

        XCTAssertEqual(viewModel.visibleTopID, "t1")
    }

    @MainActor
    func testGoForwardRestoresBrowseStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward)

        viewModel.goForward()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 2)
        XCTAssertEqual(viewModel.browseStack.last?.name, "Album")
        XCTAssertFalse(viewModel.canGoForward)
    }

    @MainActor
    func testCanGoForwardReflectsStackState() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        XCTAssertFalse(viewModel.canGoForward)

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward)

        viewModel.goForward()
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward)
    }

    @MainActor
    func testBrowseItemClearsForwardStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward)

        viewModel.browseItem(BrowseItem(name: "Other Album", cid: "c2", browsable: true))
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward)
    }

    @MainActor
    func testBrowseSourceClearsForwardStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward)

        let source2 = MusicSource(sid: 2, name: "Spotify")
        viewModel.selectSource(source2)
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward)
    }

    @MainActor
    func testNavigateToBreadcrumbClearsForwardStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: [BrowseItem(name: "Inner", cid: "c2", browsable: true)]) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "SubFolder", cid: "c2", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward)

        viewModel.navigateToBreadcrumb(at: 0)
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward)
    }

    // MARK: - isSubSource Property Tests

    @MainActor
    func testIsSubSourceProperty() {
        // DLNA server with SID, no CID -> sub-source
        let nas = BrowseItem(name: "NAS", type: .dlnaServer, sid: 5555)
        XCTAssertTrue(nas.isSubSource)

        // HEOS server with SID, no CID -> sub-source
        let heosServer = BrowseItem(name: "Server", type: .heosServer, sid: 999)
        XCTAssertTrue(heosServer.isSubSource)

        // HEOS service with SID, no CID -> sub-source
        let heosService = BrowseItem(name: "Svc", type: .heosService, sid: 888)
        XCTAssertTrue(heosService.isSubSource)

        // Song with CID -> NOT sub-source
        let track = BrowseItem(name: "Track", type: .song, cid: "c1", playable: true)
        XCTAssertFalse(track.isSubSource)

        // Container with CID -> NOT sub-source
        let folder = BrowseItem(name: "Folder", type: .container, cid: "0$1", browsable: true)
        XCTAssertFalse(folder.isSubSource)

        // Music service type -> NOT sub-source (external services handled differently)
        let musicService = BrowseItem(name: "Spotify", type: .musicService, sid: 100)
        XCTAssertFalse(musicService.isSubSource)
    }

    // MARK: - browseSubSource Navigation Tests

    @MainActor
    private func enterSubSource(sid: Int, criteria: [SearchCriteria]) async -> (BrowseViewModel, AppState, MockAudioService) {
        let state = AppState()
        let service = MockAudioService()
        service.searchCriteriaBySID[sid] = criteria
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )
        viewModel.selectSource(MusicSource(sid: 1024, name: "Local Music"))
        await yieldForTask()
        viewModel.browseSubSource(BrowseItem(name: "Kantele NAS", type: .heosServer, sid: sid))
        await waitUntil { service.calls.contains("getSearchCriteria:\(sid)") }
        await yieldForTask()
        return (viewModel, state, service)
    }

    @MainActor
    func testEnteringALocalServerLoadsItsCapabilities() async {
        let (_, state, _) = await enterSubSource(sid: 5555, criteria: MockData.searchCriteria)
        await waitUntil { state.serviceCapabilities[5555] != nil }

        XCTAssertEqual(state.serviceCapabilities[5555]?.canBrowseArtists, true)
    }

    @MainActor
    func testALocalServerThatCannotSearchGetsNoCapabilities() async {
        let (_, state, service) = await enterSubSource(sid: 5556, criteria: [])

        XCTAssertTrue(service.calls.contains("getSearchCriteria:5556"))
        XCTAssertNil(state.serviceCapabilities[5556])
    }

    @MainActor
    func testBrowseSubSourcePushesTargetWithSubSourceSID() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // Browse into parent source (Local Music, SID 1024)
        let source = MusicSource(sid: 1024, name: "Local Music")
        viewModel.selectSource(source)
        await yieldForTask()

        // Browse into sub-source (NAS, SID 5555)
        let subSource = BrowseItem(name: "Nasperes", type: .dlnaServer, sid: 5555)
        viewModel.browseSubSource(subSource)
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 2)
        XCTAssertEqual(viewModel.browseStack.last?.sid, 5555, "Sub-source target should use the sub-source's own SID")
        XCTAssertNil(viewModel.browseStack.last?.cid, "Sub-source target should have nil CID")
        XCTAssertEqual(viewModel.browseStack.last?.name, "Nasperes")
        XCTAssertEqual(viewModel.browseStack.first?.sid, 1024, "Root target should retain parent SID")
    }

    @MainActor
    func testBrowseSubSourceClearsForwardStack() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // Build a forward stack: source -> item -> goBack
        let source = MusicSource(sid: 1024, name: "Local Music")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Folder", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.goBack()
        await yieldForTask()

        XCTAssertTrue(viewModel.canGoForward, "Should have forward entry after goBack")

        // browseSubSource should clear forward stack
        let subSource = BrowseItem(name: "Nasperes", type: .dlnaServer, sid: 5555)
        viewModel.browseSubSource(subSource)
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward, "browseSubSource should clear forward history")
    }

    @MainActor
    func testBackFromSubSourceReturnesToParentSID() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // source(1024) -> subSource(5555) -> item(cid: "0$1")
        let source = MusicSource(sid: 1024, name: "Local Music")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseSubSource(BrowseItem(name: "Nasperes", type: .dlnaServer, sid: 5555))
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Music", cid: "0$1", browsable: true))
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 3)

        // Go back from container -> should be at sub-source (SID 5555)
        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.last?.sid, 5555, "After first goBack, should be at sub-source SID")
        XCTAssertEqual(viewModel.browseStack.count, 2)

        // Go back from sub-source -> should be at parent (SID 1024)
        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.last?.sid, 1024, "After second goBack, should be at parent SID")
        XCTAssertEqual(viewModel.browseStack.count, 1)
    }

    // MARK: - Cross-Destination History Tests

    @MainActor
    func testCrossDestinationBackAndForward() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // Home -> Spotify -> Album -> Queue
        let source = MusicSource(sid: 1, name: "Spotify")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        viewModel.selectQueue()

        XCTAssertEqual(viewModel.currentDestination, .queue)

        // Back -> should return to Album (browse with 2-item stack)
        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 2)
        XCTAssertEqual(viewModel.browseStack.last?.name, "Album")

        // Forward -> should return to Queue
        viewModel.goForward()

        XCTAssertEqual(viewModel.currentDestination, .queue)

        // Back -> Album, Back -> Spotify root, Back -> Home
        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.last?.name, "Album")

        viewModel.goBack()
        await yieldForTask()

        XCTAssertEqual(viewModel.browseStack.count, 1)
        XCTAssertEqual(viewModel.browseStack.first?.name, "Spotify")

        viewModel.goBack()

        XCTAssertEqual(viewModel.currentDestination, .home)
        XCTAssertFalse(viewModel.canGoBack)
    }

    @MainActor
    func testHistoryTruncationOnNewNavigation() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // Home -> Spotify -> Album
        let source = MusicSource(sid: 1, name: "Spotify")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()

        // Go back twice: at Home
        viewModel.goBack()
        await yieldForTask()

        viewModel.goBack()

        XCTAssertEqual(viewModel.currentDestination, .home)
        XCTAssertTrue(viewModel.canGoForward)

        // Navigate to a new source; should truncate forward history
        let source2 = MusicSource(sid: 2, name: "TIDAL")
        viewModel.selectSource(source2)
        await yieldForTask()

        XCTAssertFalse(viewModel.canGoForward)
        XCTAssertTrue(viewModel.canGoBack)
    }

    @MainActor
    func testNavigateToHomeFromBrowse() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let viewModel = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "Spotify")
        viewModel.selectSource(source)
        await yieldForTask()

        viewModel.navigateToHome()

        XCTAssertEqual(viewModel.currentDestination, .home)
        XCTAssertTrue(viewModel.canGoBack)
        XCTAssertFalse(viewModel.canGoForward)

        // Back should go to Spotify
        viewModel.goBack()
        await yieldForTask()

        if case .browse(let target) = viewModel.currentDestination {
            XCTAssertEqual(target.sid, 1)
        } else {
            XCTFail("Expected browse destination")
        }
    }

    // MARK: - Content Loading Tests

    @MainActor
    func testNavigatingAwayMidLoadClearsLoadingState() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in
                try? await Task.sleep(for: .milliseconds(50))
                return BrowseResult(items: [BrowseItem(name: "Folder", cid: "c1", browsable: true)])
            }
        )

        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        XCTAssertTrue(vm.isLoading)

        // Leaving mid-fetch must clear the spinner.
        vm.navigateToHome()
        XCTAssertFalse(vm.isLoading)
    }

    @MainActor
    func testRetryRefetchesCurrentBreadcrumb() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Folder", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: [BrowseItem(name: "Track", cid: "t1", playable: true)]) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.selectSource(source)
        await yieldForTask()

        vm.browseItem(BrowseItem(name: "Folder", cid: "c1", browsable: true))
        await yieldForTask()

        XCTAssertEqual(vm.items.first?.name, "Track")

        vm.retry()
        await yieldForTask()

        XCTAssertEqual(vm.items.first?.name, "Track")
        XCTAssertFalse(vm.isLoading)
    }

    @MainActor
    func testShouldLoadMoreReturnsTrueNearEnd() async {
        let state = AppState()
        let mock = MockAudioService()
        let items = (0..<20).map { BrowseItem(name: "Item\($0)", cid: "c\($0)", browsable: true) }
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Folder", cid: "f1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: items, count: 100) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.selectSource(source)
        await yieldForTask()

        vm.browseItem(BrowseItem(name: "Folder", cid: "f1", browsable: true))
        await yieldForTask()

        XCTAssertEqual(vm.items.count, 20)
        XCTAssertTrue(vm.hasMore)
        XCTAssertTrue(vm.shouldLoadMore(at: 18))
    }

    @MainActor
    func testShouldLoadMoreReturnsFalseWhenNoMore() async {
        let state = AppState()
        let mock = MockAudioService()
        let items = (0..<5).map { BrowseItem(name: "Item\($0)", cid: "c\($0)", browsable: true) }
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Folder", cid: "f1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: items, count: 5) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.selectSource(source)
        await yieldForTask()

        vm.browseItem(BrowseItem(name: "Folder", cid: "f1", browsable: true))
        await yieldForTask()

        XCTAssertFalse(vm.hasMore)
        XCTAssertFalse(vm.shouldLoadMore(at: 3))
    }

    // MARK: - Navigation Tests

    @MainActor
    func testNavigateToContainerPushesStackWithCID() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.navigateToContainer(source: source, containerName: "My Album", cid: "album-123", mediaType: .album)
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.count, 2)
        XCTAssertEqual(vm.browseStack[0].sid, 1)
        XCTAssertNil(vm.browseStack[0].cid)
        XCTAssertEqual(vm.browseStack[1].cid, "album-123")
        XCTAssertEqual(vm.browseStack[1].name, "My Album")
    }

    @MainActor
    func testNavigateToSettingsSetsDestination() {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(service: mock, state: state)

        vm.navigateToSettings()

        XCTAssertEqual(vm.currentDestination, .settings)
        XCTAssertTrue(vm.items.isEmpty)
    }

    @MainActor
    func testIsBrowsingReturnsTrueForCurrentSource() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 42, name: "Spotify")
        vm.selectSource(source)
        await yieldForTask()

        XCTAssertTrue(vm.isBrowsing(sid: 42))
    }

    @MainActor
    func testIsBrowsingReturnsFalseForOtherSource() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 42, name: "Spotify")
        vm.selectSource(source)
        await yieldForTask()

        XCTAssertFalse(vm.isBrowsing(sid: 99))
    }

    // MARK: - Computed Property Tests

    @MainActor
    func testSelectedSourceReturnsMatchingSource() async {
        let state = AppState()
        let mock = MockAudioService()
        state.musicSources = [MusicSource(sid: 1, name: "Tidal"), MusicSource(sid: 2, name: "Spotify")]
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        vm.selectSource(MusicSource(sid: 2, name: "Spotify"))
        await yieldForTask()

        XCTAssertEqual(vm.selectedSource?.sid, 2)
        XCTAssertEqual(vm.selectedSource?.name, "Spotify")
    }

    @MainActor
    func testSelectedSourceReturnsNilWhenNotBrowsing() {
        let state = AppState()
        let mock = MockAudioService()
        state.musicSources = [MusicSource(sid: 1, name: "Tidal")]
        let vm = BrowseViewModel(service: mock, state: state)

        XCTAssertNil(vm.selectedSource)
    }

    @MainActor
    func testCurrentLocationNameShowsSourceName() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        XCTAssertEqual(vm.currentLocationName, "Home")

        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()

        XCTAssertEqual(vm.currentLocationName, "TIDAL")
    }

    @MainActor
    func testHasMoreReflectsPaginationState() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        // At home, hasMore is false (not in container)
        XCTAssertFalse(vm.hasMore)

        // Browse into a source root (no CID); still false
        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()

        XCTAssertFalse(vm.hasMore)
    }

    // MARK: - Playback Tests

    @MainActor
    func testPlayItemSetsPlayingItemID() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = 123
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.selectSource(source)
        await yieldForTask()

        let item = BrowseItem(name: "Song", mid: "mid-1", playable: true)
        vm.playItem(item)

        // playingItemID is set synchronously before the async Task runs
        XCTAssertEqual(vm.playingItemID, item.id)

        await yieldForTask()

        // After async completes, playingItemID is cleared
        XCTAssertNil(vm.playingItemID)
    }

    /// Clicking a second track before the first answers: the first play is superseded, so its failure
    /// must not report an error about the item already dropped nor clear the new row's spinner.
    @MainActor
    func testASupersededPlayReportsNothingAndLeavesTheNewRowSpinning() async throws {
        let state = AppState()
        state.selectedPlayerID = 123
        let mock = MockAudioService()
        mock.addToQueueFailingMIDs = ["mid-first"]
        mock.addToQueueSlowMIDs = ["mid-second"]
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let first = BrowseItem(name: "First", mid: "mid-first", playable: true)
        let second = BrowseItem(name: "Second", mid: "mid-second", playable: true)
        vm.playItem(first)
        vm.playItem(second)

        // The failing play has resolved by now; the slow one is still in flight.
        try await Task.sleep(for: .milliseconds(60))

        XCTAssertNil(state.toast)
        XCTAssertEqual(vm.playingItemID, second.id)

        // Drain the slow play: a task still in flight competes with the next test's yields.
        try await Task.sleep(for: .milliseconds(250))
        XCTAssertNil(vm.playingItemID)
    }

    @MainActor
    func testAddToQueueCallsService() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = 123
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.selectSource(source)
        await yieldForTask()

        let item = BrowseItem(name: "Song", cid: "c1", mid: "mid-1", playable: true)
        vm.addToQueue(item)
        await yieldForTask()

        XCTAssertTrue(mock.calls.contains("addToQueue:123"))
    }

    @MainActor
    func testAFolderRowAddsTheWholeFolder() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = 123
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )
        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()
        let album = BrowseItem(name: "Album", type: .album, cid: "album-7", mid: "album-mid", playable: true, browsable: true)

        vm.addToQueue(album)
        await yieldForTask()

        XCTAssertEqual(mock.lastAddedToQueue?.cid, "album-7")
        XCTAssertNil(mock.lastAddedToQueue?.mid, "A mid would ask the speaker for one track of the folder")
    }

    @MainActor
    func testPlayContainerRequiresPlayerSelected() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = nil
        let vm = BrowseViewModel(service: mock, state: state)

        vm.playContainer()
        await yieldForTask()

        XCTAssertEqual(state.toast?.text, "No player selected")
        XCTAssertEqual(state.toast?.style, .error)
    }

    @MainActor
    func testShuffleContainerTurnsShuffleOnBeforeReplacingTheQueue() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = 123
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )
        vm.navigateToContainer(source: MusicSource(sid: 1, name: "TIDAL"), containerName: "Album", cid: "c1", mediaType: .album)
        await yieldForTask()

        vm.shuffleContainer()
        await yieldForTask()

        let relevant = mock.calls.filter { $0.hasPrefix("setPlayMode") || $0.hasPrefix("addToQueue") }
        XCTAssertEqual(relevant, ["setPlayMode:123:\(state.repeatMode):on", "addToQueue:123"])
        XCTAssertEqual(state.shuffleMode, .on)
    }

    @MainActor
    func testShuffleContainerRequiresPlayerSelected() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = nil
        let vm = BrowseViewModel(service: mock, state: state)

        vm.shuffleContainer()
        await yieldForTask()

        XCTAssertEqual(state.toast?.text, "No player selected")
    }

    @MainActor
    func testAddContainerToQueueRequiresPlayerSelected() async {
        let state = AppState()
        let mock = MockAudioService()
        state.selectedPlayerID = nil
        let vm = BrowseViewModel(service: mock, state: state)

        vm.addContainerToQueue()
        await yieldForTask()

        XCTAssertEqual(state.toast?.text, "No player selected")
        XCTAssertEqual(state.toast?.style, .error)
    }

    @MainActor
    func testPlayNextOnAnAlbumQueuesItAfterTheCurrentTrack() async {
        let state = AppState()
        state.selectedPlayerID = 1
        let mock = MockAudioService()
        let vm = BrowseViewModel(service: mock, state: state, browseContainer: { _, _, _ in BrowseResult(items: []) })
        let album = BrowseTarget(sid: 1, cid: "c1", name: "Album", mediaType: .album, serviceName: "TIDAL")
        vm.start(at: BrowseLocation(destination: .browse(album), browseStack: [album], searchContext: nil))

        vm.addContainerToQueue(criteria: .playNext)
        await waitUntil { state.toast != nil }

        XCTAssertEqual(mock.lastAddCriteria, .playNext)
        XCTAssertEqual(state.toast?.text, "Playing next")
    }

    // MARK: - Cross-Link Tests

    @MainActor
    func testPushAlbumCrossLinkPassesCIDAsIs() async {
        let state = AppState()
        let mock = MockAudioService()
        state.musicSources = [MusicSource(sid: 1, name: "TIDAL")]
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        vm.pushAlbumCrossLink(sid: 1, cid: "LIBALBUM-12345", albumName: "My Album")
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.last?.cid, "LIBALBUM-12345")
        XCTAssertEqual(vm.browseStack.last?.name, "My Album")
    }

    @MainActor
    func testPushArtistCrossLinkPassesCIDAsIs() async {
        let state = AppState()
        let mock = MockAudioService()
        state.musicSources = [MusicSource(sid: 1, name: "TIDAL")]
        let vm = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        vm.pushArtistCrossLink(sid: 1, cid: "LIBARTIST-67890", artistName: "The Artist")
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.last?.cid, "LIBARTIST-67890")
        XCTAssertEqual(vm.browseStack.last?.name, "The Artist")
    }

    // MARK: - Back-Navigation Cache Tests

    @MainActor
    func testGoBackRestoresCachedItems() async {
        let sourceItems = [BrowseItem(name: "Album1", cid: "c1", browsable: true)]
        let containerItems = [BrowseItem(name: "Track1"), BrowseItem(name: "Track2")]
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: sourceItems) },
            browseContainer: { _, _, _ in BrowseResult(items: containerItems) }
        )

        // Navigate to source
        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()
        XCTAssertEqual(vm.items.count, 1)

        // Drill into container
        vm.browseItem(BrowseItem(name: "Album1", cid: "c1", browsable: true))
        await yieldForTask()
        XCTAssertEqual(vm.items.count, 2)

        // Go back; should instantly restore source items from cache
        vm.goBack()
        XCTAssertEqual(vm.items.map(\.name), ["Album1"])
        XCTAssertFalse(vm.isLoading)
    }

    @MainActor
    func testGoForwardRestoresCachedItems() async {
        let sourceItems = [BrowseItem(name: "Album1", cid: "c1", browsable: true)]
        let containerItems = [BrowseItem(name: "Track1"), BrowseItem(name: "Track2")]
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: sourceItems) },
            browseContainer: { _, _, _ in BrowseResult(items: containerItems) }
        )

        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()

        vm.browseItem(BrowseItem(name: "Album1", cid: "c1", browsable: true))
        await yieldForTask()

        // Back then forward; forward should also use cache
        vm.goBack()
        vm.goForward()
        XCTAssertEqual(vm.items.map(\.name), ["Track1", "Track2"])
        XCTAssertFalse(vm.isLoading)
    }

    @MainActor
    func testDrillDownAlwaysFetchesFresh() async {
        var fetchCount = 0
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "A", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in
                fetchCount += 1
                return BrowseResult(items: [BrowseItem(name: "T\(fetchCount)")])
            }
        )

        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()

        vm.browseItem(BrowseItem(name: "A", cid: "c1", browsable: true))
        await yieldForTask()
        XCTAssertEqual(fetchCount, 1)

        // Go back then drill down again; should fetch fresh, not use cache
        vm.goBack()
        vm.browseItem(BrowseItem(name: "A", cid: "c1", browsable: true))
        await yieldForTask()
        XCTAssertEqual(fetchCount, 2)
    }

    @MainActor
    func testBackFromNonBrowseDoesNotCrash() async {
        let state = AppState()
        let service = HEOSService(stateUpdater: state)
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "A")]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        vm.selectSource(MusicSource(sid: 1, name: "TIDAL"))
        await yieldForTask()

        vm.navigateToSettings()
        vm.goBack()

        // Should restore cached source items
        XCTAssertEqual(vm.items.map(\.name), ["A"])
    }

    // MARK: - Breadcrumb Navigation

    @MainActor
    private func makeDeepBrowse(
        service: any AudioService,
        state: AppState,
        onSource: @escaping () -> Void = {},
        onContainer: @escaping () -> Void = {}
    ) async -> BrowseViewModel {
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in
                onSource()
                return BrowseResult(items: [BrowseItem(name: "Album", cid: "c1", browsable: true)])
            },
            browseContainer: { _, _, _ in
                onContainer()
                return BrowseResult(items: [BrowseItem(name: "Child", cid: "cx", browsable: true)])
            }
        )

        vm.selectSource(MusicSource(sid: 1, name: "MinimServer"))
        await yieldForTask()
        vm.browseItem(BrowseItem(name: "Album", cid: "c1", browsable: true))
        await yieldForTask()
        vm.browseItem(BrowseItem(name: "A-E", cid: "c2", browsable: true))
        await yieldForTask()
        vm.browseItem(BrowseItem(name: "Abbey Road", cid: "c3", browsable: true))
        await yieldForTask()
        return vm
    }

    @MainActor
    func testNavigateToBreadcrumbTruncatesStack() async {
        let state = AppState()
        let vm = await makeDeepBrowse(service: HEOSService(stateUpdater: state), state: state)

        XCTAssertEqual(vm.browseStack.map(\.name), ["MinimServer", "Album", "A-E", "Abbey Road"])

        vm.navigateToBreadcrumb(at: 1)
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.map(\.name), ["MinimServer", "Album"])
    }

    @MainActor
    func testNavigateToBreadcrumbIgnoresCurrentLevel() async {
        var containerFetches = 0
        let state = AppState()
        let vm = await makeDeepBrowse(
            service: HEOSService(stateUpdater: state),
            state: state,
            onContainer: { containerFetches += 1 }
        )
        let fetchesBefore = containerFetches

        vm.navigateToBreadcrumb(at: vm.browseStack.count - 1)
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.count, 4)
        XCTAssertEqual(containerFetches, fetchesBefore)
    }

    @MainActor
    func testNavigateToBreadcrumbRootBrowsesSourceNotContainer() async {
        var sourceFetches = 0
        var containerFetches = 0
        let state = AppState()
        let vm = await makeDeepBrowse(
            service: HEOSService(stateUpdater: state),
            state: state,
            onSource: { sourceFetches += 1 },
            onContainer: { containerFetches += 1 }
        )
        let containerBefore = containerFetches

        vm.navigateToBreadcrumb(at: 0)
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.map(\.name), ["MinimServer"])
        XCTAssertEqual(sourceFetches, 2)
        XCTAssertEqual(containerFetches, containerBefore)
        XCTAssertEqual(vm.items.map(\.name), ["Album"])
    }

    @MainActor
    func testGoBackAfterBreadcrumbReturnsToDeepLocation() async {
        let state = AppState()
        let vm = await makeDeepBrowse(service: HEOSService(stateUpdater: state), state: state)

        vm.navigateToBreadcrumb(at: 0)
        await yieldForTask()
        XCTAssertEqual(vm.browseStack.count, 1)

        vm.goBack()
        await yieldForTask()

        XCTAssertEqual(vm.browseStack.map(\.name), ["MinimServer", "Album", "A-E", "Abbey Road"])
    }

    @MainActor
    func testNavigateToBreadcrumbClearsSearchContext() async {
        let state = AppState()
        let service = MockAudioService()
        let vm = BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in BrowseResult(items: [BrowseItem(name: "Album", cid: "c1", browsable: true)]) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )

        let source = MusicSource(sid: 1, name: "TIDAL")
        vm.navigateToSearchResults(source: source, categoryName: "Albums", query: "daft", scid: 3)
        await yieldForTask()
        XCTAssertNotNil(vm.searchContext)

        vm.navigateToBreadcrumb(at: 0)
        await yieldForTask()

        XCTAssertNil(vm.searchContext)
        XCTAssertEqual(vm.browseStack.map(\.name), ["TIDAL"])
        XCTAssertEqual(vm.items.map(\.name), ["Album"])
    }

    // MARK: - Local server preferences

    @MainActor
    func testHiddenServerIsLeftOutOfLocalMusic() async {
        let suiteName = "BrowseViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = LocalServerPreferences(defaults: defaults)
        prefs.setShown(false, for: "NAS")
        let vm = BrowseViewModel(
            service: MockAudioService(),
            state: AppState(),
            browseSource: { _ in
                BrowseResult(items: [
                    BrowseItem(name: "NAS", type: .heosServer, sid: -1),
                    BrowseItem(name: "Kantele NAS", type: .heosServer, sid: -2),
                ])
            },
            serverPreferences: prefs
        )

        vm.selectSource(MusicSource(sid: HEOSConstants.localMusicSID, name: "Local Music", type: "heos_server"))
        await waitUntil { !vm.items.isEmpty }

        XCTAssertEqual(vm.items.map(\.name), ["Kantele NAS"])
    }

    @MainActor
    func testGoingBackLeavesOutAServerHiddenSince() async {
        let suiteName = "BrowseViewModelTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let prefs = LocalServerPreferences(defaults: defaults)
        let localMusic = MusicSource(sid: HEOSConstants.localMusicSID, name: "Local Music", type: "heos_server")
        let vm = BrowseViewModel(
            service: MockAudioService(),
            state: AppState(),
            browseSource: { _ in
                BrowseResult(items: [
                    BrowseItem(name: "NAS", type: .heosServer, sid: -1),
                    BrowseItem(name: "Kantele NAS", type: .heosServer, sid: -2),
                ])
            },
            browseContainer: { _, _, _ in BrowseResult(items: [BrowseItem(name: "Album", type: .album, cid: "a", browsable: true)]) },
            serverPreferences: prefs
        )
        vm.selectSource(localMusic)
        await waitUntil { vm.items.count == 2 }
        vm.navigateToContainer(source: localMusic, containerName: "Folder", cid: "folder")
        await waitUntil { vm.items.map(\.name) == ["Album"] }

        prefs.setShown(false, for: "NAS")
        vm.goBack()

        XCTAssertEqual(vm.items.map(\.name), ["Kantele NAS"])
    }

    @MainActor
    func testRefusedBrowseWhileSignedInReportsTheLostAccount() async {
        let state = AppState()
        state.signedInUser = "user"
        var reported: [String?] = []
        state.onAccountReported = { reported.append($0) }
        let viewModel = BrowseViewModel(
            service: MockAudioService(),
            state: state,
            browseSource: { _ in
                throw NSError(domain: "heos", code: 8, userInfo: [NSLocalizedDescriptionKey: "User not logged in"])
            },
            browseContainer: { _, _, _ in MockData.deezerRoot }
        )

        viewModel.selectSource(MusicSource(sid: 10, name: "Tidal", type: "music_service", available: true))
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertNil(state.signedInUser)
        XCTAssertEqual(reported, [nil])
    }

    @MainActor
    func testARefusedBrowseKeepsTheAccountTheSpeakerStillHolds() async {
        let state = AppState()
        state.signedInUser = "user"
        var reported: [String?] = []
        state.onAccountReported = { reported.append($0) }
        let mock = MockAudioService()
        mock.accountUser = "user"
        let viewModel = BrowseViewModel(
            service: mock,
            state: state,
            browseSource: { _ in
                throw NSError(domain: "heos", code: 8, userInfo: [NSLocalizedDescriptionKey: "User not logged in"])
            },
            browseContainer: { _, _, _ in MockData.deezerRoot }
        )

        viewModel.selectSource(MusicSource(sid: 9, name: "SoundCloud", type: "music_service", available: true))
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertEqual(reported.count, 0, "Reporting a lost account sends a sign-in")
    }

    @MainActor
    func testAuthErrorsAreRecognisedByTheirWording() {
        XCTAssertTrue(BrowseViewModel.isAuthError("User not logged in"))
        XCTAssertTrue(BrowseViewModel.isAuthError("Not signed in"))
        XCTAssertFalse(BrowseViewModel.isAuthError("Timed out"))
    }

    @MainActor
    func testReportedBrowseErrorKeepsTheAccountWhenItIsNotAboutAuth() async {
        let state = AppState()
        state.signedInUser = "user"
        let viewModel = BrowseViewModel(service: MockAudioService(), state: state)

        await viewModel.reportBrowseError(
            NSError(domain: "heos", code: 12, userInfo: [NSLocalizedDescriptionKey: "System error"]),
            requestID: viewModel.beginBrowseRequest()
        )

        XCTAssertEqual(viewModel.errorMessage, "System error")
        XCTAssertEqual(state.signedInUser, "user")
    }

    @MainActor
    private func refusedViewModel(signedInUser: String?, service: MockAudioService) -> BrowseViewModel {
        let state = AppState()
        state.signedInUser = signedInUser
        return BrowseViewModel(
            service: service,
            state: state,
            browseSource: { _ in
                throw NSError(domain: "heos", code: 8, userInfo: [NSLocalizedDescriptionKey: "User not logged in"])
            },
            browseContainer: { _, _, _ in MockData.deezerRoot }
        )
    }

    private let soundCloud = MusicSource(sid: 9, name: "SoundCloud", type: "music_service", available: true)

    @MainActor
    func testARefusalOnAnAccountTheSpeakerHoldsBlamesTheServiceLink() async {
        let mock = MockAudioService()
        mock.accountUser = "user"
        let viewModel = refusedViewModel(signedInUser: "user", service: mock)

        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertEqual(viewModel.refusedAccess, .serviceLinkExpired)
    }

    @MainActor
    func testARefusalAfterTheSpeakerDroppedItsAccountAsksToSignIn() async {
        let viewModel = refusedViewModel(signedInUser: "user", service: MockAudioService())

        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertEqual(viewModel.refusedAccess, .accountSignedOut)
    }

    @MainActor
    func testARefusalWhileSignedOutAsksToSignInWithoutAskingTheSpeaker() async {
        let mock = MockAudioService()
        let viewModel = refusedViewModel(signedInUser: nil, service: mock)

        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertEqual(viewModel.refusedAccess, .accountSignedOut)
        XCTAssertFalse(mock.calls.contains("checkAccount"))
    }

    @MainActor
    func testARefusalShowsWhyTheSpeakerCouldNotBeAsked() async {
        let mock = MockAudioService()
        mock.checkAccountError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timed out"])
        let viewModel = refusedViewModel(signedInUser: "user", service: mock)

        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        XCTAssertEqual(viewModel.errorMessage, "Timed out")
        XCTAssertNil(viewModel.refusedAccess)
    }

    @MainActor
    func testARefusalWhileSignedOutStillAsksToSignInOnceTheAccountIsBack() async {
        let viewModel = refusedViewModel(signedInUser: nil, service: MockAudioService())
        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        viewModel.state.signedInUser = "user"

        XCTAssertEqual(viewModel.refusedAccess, .accountSignedOut)
    }

    @MainActor
    func testAPageRefusedWhileSignedOutLoadsAgainOnceTheAccountIsBack() async {
        var refusals = 1
        let state = AppState()
        let viewModel = BrowseViewModel(
            service: MockAudioService(),
            state: state,
            browseSource: { _ in
                if refusals > 0 {
                    refusals -= 1
                    throw NSError(domain: "heos", code: 8, userInfo: [NSLocalizedDescriptionKey: "User not logged in"])
                }
                return MockData.deezerRoot
            },
            browseContainer: { _, _, _ in MockData.deezerRoot }
        )
        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }
        state.signedInUser = "user"

        viewModel.accountChanged(signedIn: true)
        await waitUntil { !viewModel.items.isEmpty }

        XCTAssertNil(viewModel.errorMessage)
    }

    @MainActor
    func testAnExpiredServiceLinkDoesNotReloadWhenTheAccountIsReported() async {
        let mock = MockAudioService()
        mock.accountUser = "user"
        let viewModel = refusedViewModel(signedInUser: "user", service: mock)
        viewModel.selectSource(soundCloud)
        await waitUntil { viewModel.errorMessage != nil }

        viewModel.accountChanged(signedIn: true)

        XCTAssertFalse(viewModel.isLoading)
    }

    @MainActor
    func testAnErrorThatIsNotARefusalHasNoRefusedAccess() async {
        let viewModel = BrowseViewModel(service: MockAudioService(), state: AppState())

        await viewModel.reportBrowseError(
            NSError(domain: "heos", code: 12, userInfo: [NSLocalizedDescriptionKey: "System error"]),
            requestID: viewModel.beginBrowseRequest()
        )

        XCTAssertNil(viewModel.refusedAccess)
    }

    @MainActor
    func testAPagePlayedWholeCountsAsMusicStarted() async {
        let state = AppState()
        state.selectedPlayerID = 123
        let vm = BrowseViewModel(
            service: MockAudioService(),
            state: state,
            browseSource: { _ in BrowseResult(items: []) },
            browseContainer: { _, _, _ in BrowseResult(items: []) }
        )
        vm.navigateToContainer(source: MusicSource(sid: 1, name: "TIDAL"), containerName: "Album", cid: "c1", mediaType: .album)
        await yieldForTask()

        vm.playContainer()
        await waitUntil { state.playback.musicStarts == 1 }

        XCTAssertEqual(state.playback.musicStarts, 1)
    }
}

private actor MockBrowseBackend {
    private var sourceContinuations: [Int: CheckedContinuation<BrowseResult, Error>] = [:]

    func browseSource(sid: Int) async throws -> BrowseResult {
        try await withCheckedThrowingContinuation { continuation in
            sourceContinuations[sid] = continuation
        }
    }

    func browseContainer(sid: Int, cid: String, range: ClosedRange<Int>?) async throws -> BrowseResult {
        _ = sid
        _ = cid
        _ = range
        return BrowseResult(items: [])
    }

    func pendingSourceRequestCount() -> Int {
        sourceContinuations.count
    }

    func resumeBrowseSource(sid: Int, with result: BrowseResult) {
        guard let continuation = sourceContinuations.removeValue(forKey: sid) else {
            return
        }
        continuation.resume(returning: result)
    }

    // MARK: - Library options

    @MainActor
    func testRemovingAnAlbumFromTheLibrarySendsItsContainer() async {
        let state = AppState()
        state.selectedPlayerID = 1
        let mock = MockAudioService()
        let viewModel = BrowseViewModel(service: mock, state: state)
        let album = BrowseItem(name: "Album", type: .album, cid: "LIBALBUM-Alb.1", sid: 2)

        viewModel.executeServiceOption(ServiceOption(context: .browse, id: 6, name: "Remove Album from Library"), for: album)

        await waitUntil { mock.lastServiceOptionParams != nil }
        XCTAssertEqual(mock.lastServiceOptionParams, ["cid": "LIBALBUM-Alb.1"])
    }
}
