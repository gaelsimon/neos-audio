import XCTest
@testable import Neos
import NeosDomain

/// What the player's volume shows and moves when the chosen speaker plays in a group.
@MainActor
final class OutputVolumeTests: XCTestCase {
    private let state = AppState()
    private let mock = MockAudioService()
    private lazy var player = PlayerViewModel(service: mock, state: state)

    override func setUp() {
        state.persistsDiscoveryCaches = false
        state.players = [Player(pid: 1, name: "Den"), Player(pid: 2, name: "Bath"), Player(pid: 3, name: "Attic")]
        state.groups = [group([1, 2])]
        state.multiRoomGroupIDs = [1]
        state.selectedPlayerID = 2
        state.playerVolumes = [1: 50, 2: 25]
    }

    private func group(_ pids: [Int]) -> SpeakerGroup {
        let members = pids.compactMap { pid in state.players.first { $0.pid == pid } }
        return SpeakerGroup(gid: 1, name: members.map(\.name).joined(separator: " + "), players: members.map {
            GroupPlayer(name: $0.name, pid: $0.pid, role: $0.pid == 1 ? .leader : .member)
        })
    }

    func testAGroupShowsItsLoudestSpeaker() {
        XCTAssertEqual(state.outputVolume, 50)
    }

    func testASpeakerOnItsOwnShowsItsVolume() {
        state.selectedPlayerID = 3
        state.setVolume(12)
        XCTAssertEqual(state.outputVolume, 12)
    }

    func testAGroupShowsWhatTheDevicesSayUntilItsSpeakersAreRead() {
        state.playerVolumes = [1: 50]
        state.setGroupVolume(gid: 1, level: 33)
        XCTAssertEqual(state.outputVolume, 33)
    }

    func testThePlayersVolumeMovesTheWholeGroup() async {
        player.setVolume(10)

        await waitUntil { self.mock.calls.count == 2 }
        XCTAssertEqual(Set(mock.calls), ["setVolume:1:10", "setVolume:2:5"])
        XCTAssertEqual(state.volume, 5)
    }

    func testThePlayersVolumeLeavesZone2AsItIs() async {
        state.setReceiverZones(ReceiverZones(mainZoneOn: true, zone2On: true, zone2Volume: 40, zone2Muted: false))

        player.setVolume(10)

        await waitUntil { self.mock.calls.count == 2 }
        XCTAssertEqual(Set(mock.calls), ["setVolume:1:10", "setVolume:2:5"])
        XCTAssertEqual(state.receiverZones?.zone2Volume, 40)
    }

    func testAStepStartsFromTheGroupsVolume() {
        player.stepVolume(by: -5)
        XCTAssertEqual(state.outputVolume, 45)
    }

    func testAGroupIgnoresTheConnectedSpeakersOwnLimit() {
        state.setMaxVolume(40)
        XCTAssertEqual(state.maxOutputVolume, 100)
        state.playback.volumeLimit = 60
        XCTAssertEqual(state.maxOutputVolume, 60)
    }

    func testMutingThePlayerMutesTheGroup() async {
        player.toggleMute()

        await waitUntil { !self.mock.calls.isEmpty }
        XCTAssertEqual(mock.calls, ["toggleGroupMute:1"])
        XCTAssertTrue(state.isOutputMuted)
    }

    func testAnswersToEarlierLevelsDoNotPullTheGroupBackWhileItIsMoved() {
        player.setAdjustingVolume(true)
        player.setVolume(20)
        state.setPlayerVolume(pid: 1, level: 50)
        state.setVolume(25)

        XCTAssertEqual(state.outputVolume, 20)
        XCTAssertEqual(state.volume, 10)
    }

    func testAPairListedAsAGroupMovesBothHalves() async {
        state.multiRoomGroupIDs = []
        state.selectedPlayerID = 1

        player.setVolume(10)

        await waitUntil { self.mock.calls.count == 2 }
        XCTAssertEqual(Set(mock.calls), ["setVolume:1:10", "setVolume:2:5"])
    }

    // MARK: - Classification

    func testAnotherGroupAppearingLeavesThisOneAsItWas() {
        let other = SpeakerGroup(gid: 9, name: "", players: [GroupPlayer(name: "", pid: 9, role: .leader)])
        state.setGroups([group([1, 2]), other])
        XCTAssertEqual(state.multiRoomGroupIDs, [1])
    }

    func testAGroupJustSeenShowsItsSpeakersBeforeTheyAreAsked() {
        state.groups = []
        state.multiRoomGroupIDs = []
        state.setGroups([group([1, 2])])
        XCTAssertEqual(state.multiRoomGroupIDs, [1])
    }

    func testAPairSeenBeforeIsOneSpeakerAtOnce() {
        state.groups = []
        state.multiRoomGroupIDs = []
        state.knownFollowerNames = ["Bath"]
        state.setGroups([group([1, 2])])
        XCTAssertTrue(state.multiRoomGroupIDs.isEmpty)
    }

    func testAGroupThatIsGoneLeavesNoClassification() {
        state.setGroups([])
        XCTAssertTrue(state.multiRoomGroupIDs.isEmpty)
    }

    func testOnlyAChangeOfGroupsIsReported() {
        var changes = 0
        state.onGroupsChanged = { changes += 1 }
        state.setGroups([group([1, 2])])
        XCTAssertEqual(changes, 0)
        state.setGroups([group([1, 2, 3])])
        XCTAssertEqual(changes, 1)
    }

    // MARK: - Names

    func testTwoSpeakersAreBothNamed() {
        XCTAssertEqual(state.shortPlaybackTargetName, "Den + Bath")
    }

    func testMoreAreCounted() {
        state.groups = [group([1, 2, 3])]
        XCTAssertEqual(state.shortPlaybackTargetName, "Den + 2")
    }

    func testANameGivenHereStaysWhole() {
        state.groups = [group([1, 2, 3])]
        state.setGroupAlias("Everywhere", for: group([1, 2, 3]))
        XCTAssertEqual(state.shortPlaybackTargetName, "Everywhere")
    }

    func testAPairsNameGivenHereIsUsedEverywhere() {
        state.multiRoomGroupIDs = []
        state.setGroupAlias("Salon", for: group([1, 2]))
        XCTAssertEqual(state.displayName(for: state.players[0]), "Salon")
    }
}
