import XCTest
@testable import Neos
import NeosDomain

final class GroupViewModelTests: XCTestCase {

    // MARK: - refresh

    @MainActor
    func testRefreshRereadsSpeakersThroughTheService() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.refresh()

        await yieldForTask()
        XCTAssertEqual(mock.calls, ["refreshSpeakers"])
        XCTAssertFalse(vm.isLoadingGroups)
        XCTAssertNil(state.error)
    }

    @MainActor
    func testRefreshReportsAFailure() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.refreshSpeakersError = NSError(domain: "test", code: 1)
        let vm = GroupViewModel(service: mock, state: state)

        vm.refresh()

        await yieldForTask()
        XCTAssertNotNil(state.error)
        XCTAssertFalse(vm.isLoadingGroups)
    }

    // MARK: - Joining and leaving

    /// Study leads the kitchen; the bedroom and the attic play on their own. Study is the chosen speaker.
    @MainActor
    private func house(_ groups: [SpeakerGroup]? = nil) -> (AppState, MockAudioService, GroupViewModel) {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        state.players = ["Study", "Kitchen", "Bedroom", "Attic"].enumerated().map { Player(pid: $0.offset + 1, name: $0.element) }
        state.groups = groups ?? [group(1, 2)]
        state.multiRoomGroupIDs = Set(state.groups.map(\.gid))
        state.selectedPlayerID = 1
        let mock = MockAudioService()
        mock.groups = state.groups
        return (state, mock, GroupViewModel(service: mock, state: state, tapDelay: .zero, settleDelay: .zero, holdDelay: .milliseconds(5)))
    }

    private func group(_ leader: Int, _ companions: Int...) -> SpeakerGroup {
        let names = [1: "Study", 2: "Kitchen", 3: "Bedroom", 4: "Attic"]
        let pids = [leader] + companions
        return SpeakerGroup(
            gid: leader, name: pids.compactMap { names[$0] }.joined(separator: " + "),
            players: pids.map { GroupPlayer(name: names[$0] ?? "", pid: $0, role: $0 == leader ? .leader : .member) }
        )
    }

    @MainActor
    private func setGroups(_ mock: MockAudioService) -> [String] {
        mock.calls.filter { $0.hasPrefix("createGroup") || $0.hasPrefix("ungroup") }
    }

    @MainActor
    func testJoiningKeepsTheSpeakersAlreadyInTheGroup() async {
        let (state, mock, vm) = house()
        mock.groupsAfterSetGroup = [group(1, 2, 3)]

        vm.join([3], to: 1)

        await waitUntil { vm.currentSet?.changingPIDs.isEmpty == true }
        XCTAssertEqual(mock.calls.prefix(2), ["createGroup:1:[2, 3]", "getGroups"])
        XCTAssertEqual(vm.currentSet?.pids, [1, 2, 3])
        XCTAssertNil(state.error)
    }

    @MainActor
    func testASpeakerShowsInTheGroupBeforeTheDevicesAnswer() {
        let (_, mock, vm) = house()

        vm.join([3], to: 1)

        XCTAssertEqual(vm.currentSet?.pids, [1, 2, 3])
        XCTAssertEqual(vm.currentSet?.changingPIDs, [3])
        XCTAssertTrue(mock.calls.isEmpty)
    }

    @MainActor
    func testTheRowsStayInPlaceUntilTheDevicesAnswer() async {
        let (_, mock, vm) = house()
        mock.groupsAfterSetGroup = [group(1, 2, 3)]

        vm.toggle([3], with: 1)

        XCTAssertEqual(vm.layout.map(\.pids), [[1, 2], [3], [4]])
        XCTAssertTrue(vm.plays([3], with: 1))
        XCTAssertTrue(vm.isChanging([3]))
        await waitUntil { vm.layout.map(\.pids) == [[1, 2, 3], [4]] }
        XCTAssertFalse(vm.isChanging([3]))
    }

    @MainActor
    func testASecondTapOnTheSameRowTakesTheFirstBack() async {
        let (_, mock, vm) = house()

        vm.toggle([3], with: 1)
        vm.toggle([3], with: 1)

        XCTAssertFalse(vm.plays([3], with: 1))
        await waitUntil { vm.currentSet?.group != nil }
        XCTAssertTrue(mock.calls.isEmpty)
    }

    @MainActor
    func testTapsInARowGoOutAsOneCommand() async {
        let (_, mock, vm) = house([])
        mock.groupsAfterSetGroup = [group(1, 2, 3, 4)]

        vm.join([2], to: 1)
        vm.join([3], to: 1)
        vm.join([4], to: 1)

        await waitUntil { vm.currentSet?.changingPIDs.isEmpty == true }
        let sent = setGroups(mock)
        XCTAssertEqual(sent, ["createGroup:1:[2, 3, 4]"])
    }

    @MainActor
    func testATapTakenBackSendsNothing() async {
        let (state, mock, vm) = house()

        vm.join([3], to: 1)
        vm.leave(3)

        await waitUntil { vm.currentSet?.group != nil }
        XCTAssertTrue(mock.calls.isEmpty)
        XCTAssertNil(state.error)
    }

    @MainActor
    func testLeavingSendsTheOthers() async {
        let (_, mock, vm) = house([group(1, 2, 3)])
        mock.groupsAfterSetGroup = [group(1, 3)]

        vm.leave(2)

        await waitUntil { vm.currentSet?.group != nil }
        let sent = setGroups(mock)
        XCTAssertEqual(sent, ["createGroup:1:[3]"])
    }

    @MainActor
    func testTheLastOneToLeaveEndsTheGroup() async {
        let (state, mock, vm) = house()
        mock.groupsAfterSetGroup = []

        vm.leave(2)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        XCTAssertEqual(mock.calls.first, "ungroup:1")
        XCTAssertEqual(vm.sets.map(\.pids), [[1], [2], [3], [4]])
        XCTAssertNil(state.error)
    }

    /// The group keeps a speaker it was asked to drop: this used to pass for a success.
    @MainActor
    func testASpeakerTheDevicesKeepIsReported() async {
        let (state, mock, vm) = house([group(1, 2, 3)])
        mock.createGroupError = NSError(domain: "test", code: 1)

        vm.leave(2)

        await waitUntil { state.error != nil }
        XCTAssertEqual(state.error, .groupFailed("Still in the group: Kitchen"))
        XCTAssertEqual(vm.currentSet?.pids, [1, 2, 3])
    }

    @MainActor
    func testASpeakerThatDidNotJoinIsNamedAndGoesBack() async {
        let (state, mock, vm) = house()
        mock.groupsAfterSetGroup = [group(1, 2, 3)]

        vm.groupEverySpeaker(with: 1)

        await waitUntil { state.error != nil }
        XCTAssertEqual(state.error, .groupFailed("Could not join: Attic"))
        XCTAssertEqual(vm.currentSet?.pids, [1, 2, 3])
        XCTAssertEqual(vm.currentSet?.changingPIDs, [])
    }

    /// The amp often refuses or times out a set_group it then carries out.
    @MainActor
    func testARefusalIsForgottenWhenTheGroupFormedAnyway() async {
        let (state, mock, vm) = house()
        mock.createGroupError = NSError(domain: "test", code: 1)
        mock.groupsAfterSetGroup = [group(1, 2, 3)]

        vm.join([3], to: 1)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        XCTAssertNil(state.error)
        XCTAssertEqual(vm.currentSet?.pids, [1, 2, 3])
    }

    @MainActor
    func testAnErrorIsReportedWhenTheGroupsCannotBeReadBack() async {
        let (state, mock, vm) = house()
        mock.createGroupError = NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timed out"])
        mock.getGroupsError = NSError(domain: "test", code: 2)

        vm.join([3], to: 1)

        await waitUntil { state.error != nil }
        XCTAssertEqual(state.error, .groupFailed("Timed out"))
        XCTAssertEqual(vm.currentSet?.pids, [1, 2])
    }

    @MainActor
    func testAGroupJustFormedIsNotTakenForAPair() async {
        let (state, mock, vm) = house([])
        mock.groupsAfterSetGroup = [group(1, 2)]

        vm.join([2], to: 1)
        await waitUntil { vm.currentSet?.group != nil }
        // A pair among the speakers makes the channels read as one.
        state.setMultiRoomGroups([], unconfirmed: [])

        XCTAssertEqual(state.multiRoomGroupIDs, [1])
    }

    @MainActor
    func testThePreviousNameOfTheZoneDoesNotOutliveItsSpeakers() async {
        let (state, mock, vm) = house()
        state.setZoneNames([1: "Downstairs"])
        mock.groupsAfterSetGroup = [group(1, 2, 3)]

        vm.join([3], to: 1)

        await waitUntil { vm.currentSet?.group != nil && vm.currentSet?.pids.count == 3 }
        XCTAssertEqual(vm.currentSet.map(vm.name(of:)), "Study + Kitchen + Bedroom")
    }

    @MainActor
    func testTheChosenSpeakerLeavingHandsOverToTheLeader() {
        let (state, _, vm) = house()
        state.selectedPlayerID = 2
        var chosen: [Int] = []
        vm.onSpeakerChosen = { chosen.append($0.pid) }

        vm.leave(2)

        XCTAssertEqual(chosen, [1])
    }

    @MainActor
    func testAnotherSpeakerLeavingChoosesNobody() {
        let (_, _, vm) = house()
        vm.onSpeakerChosen = { _ in XCTFail("The chosen speaker did not move") }

        vm.leave(2)
    }

    @MainActor
    func testAWholeGroupCanJoinAnother() async {
        let (_, mock, vm) = house([group(1, 2), group(3, 4)])
        mock.groupsAfterSetGroup = [group(1, 2, 3, 4)]

        vm.join([3, 4], to: 1)

        await waitUntil { vm.sets.count == 1 && vm.currentSet?.group != nil }
        let sent = setGroups(mock)
        XCTAssertEqual(sent, ["createGroup:1:[2, 3, 4]"])
    }

    @MainActor
    func testTheLastGroupAskedForWinsASpeaker() async {
        let (_, mock, vm) = house([])
        mock.groupsAfterSetGroup = [group(2, 3)]

        vm.join([3], to: 1)
        vm.join([3], to: 2)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        let sent = setGroups(mock)
        XCTAssertEqual(sent, ["createGroup:2:[3]"])
    }

    // MARK: - Ungrouping

    @MainActor
    func testUngroupingIsConfirmedByTheDevices() async {
        let (state, mock, vm) = house()
        mock.ungroupError = NSError(domain: "test", code: 1)
        mock.groupsAfterSetGroup = []

        vm.ungroup(leader: 1)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        XCTAssertNil(state.error)
        XCTAssertTrue(state.groups.isEmpty)
    }

    @MainActor
    func testAGroupThatStaysIsReported() async {
        let (state, mock, vm) = house()
        mock.ungroupError = NSError(domain: "test", code: 1)

        vm.ungroup(leader: 1)

        await waitUntil { state.error != nil }
        XCTAssertEqual(state.error, .groupFailed("Still in the group: Kitchen"))
    }

    @MainActor
    func testAPairListedAsAGroupCanBeSplit() async {
        let (state, mock, vm) = house()
        state.multiRoomGroupIDs = []
        mock.groupsAfterSetGroup = []

        vm.ungroup(leader: 1)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        XCTAssertEqual(mock.calls.first, "ungroup:1")
    }

    // MARK: - Saved groups

    @MainActor
    func testANamedGroupIsOfferedAgainOnceItsSpeakersAreApart() {
        let (state, _, vm) = house([])
        state.setGroupAlias("Evening", for: group(1, 2, 3))

        XCTAssertEqual(vm.currentSet.map(vm.savedGroups(for:)), [.init(name: "Evening", pids: [1, 2, 3])])
    }

    @MainActor
    func testTheGroupPlayingIsNotOffered() {
        let (state, _, vm) = house()
        state.setGroupAlias("Downstairs", for: group(1, 2))

        XCTAssertEqual(vm.currentSet.map(vm.savedGroups(for:)), [])
    }

    /// The queue stays with its speaker, so a set without it would play something else.
    @MainActor
    func testAGroupWithoutTheLeaderIsNotOffered() {
        let (state, _, vm) = house()
        state.setGroupAlias("Upstairs", for: group(3, 4))

        XCTAssertEqual(vm.currentSet.map(vm.savedGroups(for:)), [])
    }

    @MainActor
    func testAGroupWithASpeakerThatIsGoneIsNotOffered() {
        let (state, _, vm) = house([])
        state.setGroupAlias("Garden", for: group(1, 9))

        XCTAssertEqual(vm.currentSet.map(vm.savedGroups(for:)), [])
    }

    @MainActor
    func testRegroupingGivesTheSavedSpeakersToTheLeader() async {
        let (_, mock, vm) = house()
        mock.groupsAfterSetGroup = [group(1, 3, 4)]

        vm.regroup(.init(name: "Evening", pids: [1, 3, 4]), with: 1)

        await waitUntil { mock.calls.contains("refreshSpeakers") }
        XCTAssertEqual(mock.calls.first, "createGroup:1:[3, 4]")
    }

    @MainActor
    func testASavedGroupCanBeForgotten() {
        let (state, _, vm) = house([])
        state.setGroupAlias("Evening", for: group(1, 2, 3))

        vm.forget(.init(name: "Evening", pids: [1, 2, 3]))

        XCTAssertTrue(state.groupAliases.isEmpty)
    }

    // MARK: - Names

    @MainActor
    func testASetIsNamedAfterItsSpeakersUntilTheDevicesNameIt() {
        let (_, _, vm) = house()
        vm.join([3], to: 1)

        XCTAssertEqual(vm.currentSet.map(vm.name(of:)), "Study + Kitchen + Bedroom")
        XCTAssertEqual(vm.currentSet.map(vm.shortName(of:)), "Study + 2")
    }

    @MainActor
    func testASavedNameComesBackWithItsSpeakers() {
        let (state, _, vm) = house()
        state.setGroupAlias("Evening", for: group(1, 2, 3))

        vm.join([3], to: 1)

        XCTAssertEqual(vm.currentSet.map(vm.shortName(of:)), "Evening")
        XCTAssertEqual(vm.currentSet.map(vm.isNamed), true)
    }

    // MARK: - renameGroup

    private func formedGroup(leader: Int, members: [Int]) -> SpeakerGroup {
        SpeakerGroup(gid: leader, name: "Den + Bath", players:
            [GroupPlayer(name: "Den", pid: leader, role: .leader)]
            + members.map { GroupPlayer(name: "Bath \($0)", pid: $0, role: .member) })
    }

    @MainActor
    func testRenameGroupStoresTheAliasAndOffersItToTheDevices() async {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        let group = formedGroup(leader: 1, members: [2])

        vm.renameGroup(group, to: "  All  ")

        await waitUntil { mock.calls.contains("renameGroup:1:All") }
        XCTAssertEqual(state.displayName(for: group), "All")
    }

    @MainActor
    func testRenameGroupKeepsTheAliasWhenTheDevicesRefuse() async {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        let mock = MockAudioService()
        mock.renameGroupError = NSError(domain: "test", code: 1)
        let vm = GroupViewModel(service: mock, state: state)
        let group = formedGroup(leader: 1, members: [2])

        vm.renameGroup(group, to: "All")

        await waitUntil { !state.diagnostics.isEmpty }
        XCTAssertEqual(state.displayName(for: group), "All")
        XCTAssertNil(state.error)
    }

    @MainActor
    func testRenameGroupTruncatesLongNames() async {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        let group = formedGroup(leader: 1, members: [2])

        vm.renameGroup(group, to: String(repeating: "a", count: 40))

        await yieldForTask()
        XCTAssertEqual(state.displayName(for: group).count, GroupViewModel.maxGroupNameLength)
    }

    @MainActor
    func testRenameGroupToNothingForgetsTheAliasWithoutAskingTheDevices() async {
        let state = AppState()
        state.persistsDiscoveryCaches = false
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        let group = formedGroup(leader: 1, members: [2])
        vm.renameGroup(group, to: "All")

        vm.renameGroup(group, to: " ")

        await yieldForTask()
        XCTAssertEqual(state.displayName(for: group), "Den + Bath")
        XCTAssertEqual(mock.calls.filter { $0.hasPrefix("renameGroup") }, ["renameGroup:1:All"])
    }

    // MARK: - Volumes

    @MainActor
    func testTheVolumesOfAGroupAreReadFromItsSpeakers() async {
        let (state, mock, vm) = house()
        mock.playerVolumes = [1: 37, 2: 12]

        vm.loadGroupVolumes()

        await waitUntil { state.playerVolumes.count == 2 }
        XCTAssertEqual(state.playerVolumes, [1: 37, 2: 12])
        XCTAssertEqual(state.outputVolume, 37)
    }

    @MainActor
    func testASpeakerVolumeStaysWithinTheVolumeLimit() async {
        let (state, mock, vm) = house()
        state.playback.volumeLimit = 40

        vm.setVolume(90, of: 2)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setVolume") } }
        XCTAssertEqual(mock.calls, ["setVolume:2:40"])
        XCTAssertEqual(state.playerVolumes[2], 40)
    }

    @MainActor
    func testTheConnectedSpeakersOwnLimitLeavesAnotherSpeakerAlone() async {
        let (state, mock, vm) = house()
        state.setMaxVolume(40)

        vm.setVolume(90, of: 2)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setVolume") } }
        XCTAssertEqual(mock.calls, ["setVolume:2:90"])
    }

    @MainActor
    func testSlidersMovedTogetherDoNotCancelEachOther() async {
        let (_, mock, vm) = house()

        vm.setVolume(30, of: 1)
        vm.setVolume(60, of: 2)

        await waitUntil { mock.calls.count == 2 }
        XCTAssertEqual(Set(mock.calls), ["setVolume:1:30", "setVolume:2:60"])
    }

    @MainActor
    func testAGroupVolumeMovesEachSpeakerByItsShare() async {
        let (state, mock, vm) = house()
        state.playerVolumes = [1: 50, 2: 25]

        vm.setVolume(10, of: state.groups[0])

        await waitUntil { mock.calls.count == 2 }
        XCTAssertEqual(Set(mock.calls), ["setVolume:1:10", "setVolume:2:5"])
        XCTAssertEqual(state.playerVolumes, [1: 10, 2: 5])
    }

    /// HEOS itself brings both back at the same volume.
    @MainActor
    func testAGroupTakenDownToZeroComesBackAsItWas() {
        let (state, _, vm) = house()
        state.playerVolumes = [1: 50, 2: 25]

        vm.setVolume(0, of: state.groups[0])
        XCTAssertEqual(state.playerVolumes, [1: 0, 2: 0])
        vm.setVolume(50, of: state.groups[0])

        XCTAssertEqual(state.playerVolumes, [1: 50, 2: 25])
    }

    @MainActor
    func testASpeakerMovedOnItsOwnSetsANewBalance() {
        let (state, _, vm) = house()
        state.playerVolumes = [1: 50, 2: 25]
        vm.setVolume(40, of: state.groups[0])

        vm.setVolume(40, of: 2)
        vm.setVolume(20, of: state.groups[0])

        XCTAssertEqual(state.playerVolumes, [1: 20, 2: 20])
    }

    @MainActor
    func testAGroupWhoseSpeakersWereNotReadIsMovedAsAWhole() async {
        let (state, mock, vm) = house()
        state.playback.volumeLimit = 40

        vm.setVolume(90, of: state.groups[0])

        await waitUntil { mock.calls.contains { $0.hasPrefix("setGroupVolume") } }
        XCTAssertEqual(mock.calls, ["setGroupVolume:1:40"])
        XCTAssertEqual(state.outputVolume, 40)
    }

    @MainActor
    func testAVolumeTheSpeakerRefusesIsReported() async {
        let (state, mock, vm) = house()
        mock.setVolumeError = NSError(domain: "test", code: 1)

        vm.setVolume(10, of: 2)

        await waitUntil { state.error != nil }
    }

    @MainActor
    func testAHeldSliderIgnoresWhatTheSpeakerReportsUntilALittleAfter() async {
        let (state, _, vm) = house()
        state.playerVolumes = [2: 20]

        vm.setAdjustingVolume(of: [2], true)
        vm.setVolume(30, of: 2)
        state.setPlayerVolume(pid: 2, level: 21)
        XCTAssertEqual(state.playerVolumes[2], 30)
        vm.setAdjustingVolume(of: [2], false)
        XCTAssertTrue(state.adjustingVolumePIDs.contains(2))

        await waitUntil { state.adjustingVolumePIDs.isEmpty }
        state.setPlayerVolume(pid: 2, level: 21)
        XCTAssertEqual(state.playerVolumes[2], 21)
    }

    @MainActor
    func testMutingAGroupShowsAtOnceAndGoesBackWhenRefused() async {
        let (state, mock, vm) = house()
        mock.toggleGroupMuteError = NSError(domain: "test", code: 1)

        vm.toggleMute(of: state.groups[0])
        XCTAssertTrue(state.isOutputMuted)

        await waitUntil { state.error != nil }
        XCTAssertEqual(mock.calls, ["toggleGroupMute:1"])
        XCTAssertFalse(state.isOutputMuted)
    }

    // MARK: - The speakers a group can be made of

    @MainActor
    private func studyAndKitchen() -> AppState {
        let state = AppState()
        state.players = [Player(pid: 1, name: "Study"), Player(pid: 2, name: "Kitchen"), Player(pid: 3, name: "Bedroom")]
        state.groups = [SpeakerGroup(gid: 1, name: "Study + Kitchen", players: [
            GroupPlayer(name: "Study", pid: 1, role: .leader),
            GroupPlayer(name: "Kitchen", pid: 2, role: .member)
        ])]
        state.multiRoomGroupIDs = [1]
        return state
    }

    @MainActor
    func testAPairFollowerIsNotOfferedOnItsOwn() {
        let state = studyAndKitchen()
        state.pairMemberships = [
            2: PairMembership(groupUUID: "u", role: .follower, channel: "RIGHT", name: "Kitchen"),
            3: PairMembership(groupUUID: "v", role: .none, channel: "NORMAL", name: "")
        ]

        XCTAssertEqual(state.groupablePlayers.map(\.pid), [1, 3])
    }

    @MainActor
    func testAPairTheCLIListsAsAGroupOffersOnlyItsLeader() {
        let state = studyAndKitchen()
        state.multiRoomGroupIDs = []

        XCTAssertEqual(state.groupablePlayers.map(\.pid), [1, 3])
    }
}
