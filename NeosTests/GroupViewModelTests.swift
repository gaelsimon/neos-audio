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

    // MARK: - createGroup

    @MainActor
    func testCreateGroupGuardsEmptyMembers() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.selectedMemberPIDs = []
        vm.createGroup(leaderPID: 1)

        await yieldForTask()
        let calls = mock.calls
        XCTAssertFalse(calls.contains(where: { $0.hasPrefix("createGroup") }))
    }

    @MainActor
    func testCreateGroupExcludesLeaderFromMembers() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.selectedMemberPIDs = [1, 2, 3]
        vm.createGroup(leaderPID: 1)

        await yieldForTask()
        let calls = mock.calls
        // Should have called createGroup with leader 1 and members [2, 3] (1 excluded)
        XCTAssertTrue(calls.contains(where: { $0.hasPrefix("createGroup:1:") }))
        XCTAssertFalse(vm.isCreatingGroup)
    }

    @MainActor
    func testCreateGroupGuardsOnlyLeaderInMembers() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        // Only the leader is selected; filtering it out leaves empty
        vm.selectedMemberPIDs = [1]
        vm.createGroup(leaderPID: 1)

        await yieldForTask()
        let calls = mock.calls
        XCTAssertFalse(calls.contains(where: { $0.hasPrefix("createGroup") }))
    }

    @MainActor
    func testCreateGroupClearsSelectionOnSuccess() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.selectedMemberPIDs = [1, 2]
        vm.createGroup(leaderPID: 1)

        await yieldForTask()
        XCTAssertTrue(vm.selectedMemberPIDs.isEmpty)
    }

    @MainActor
    func testCreateGroupRefreshesSpeakersOnSuccess() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup && !vm.isLoadingGroups }
        XCTAssertEqual(mock.calls, ["createGroup:1:[2]", "refreshSpeakers"])
    }

    // MARK: - loadGroups

    @MainActor
    func testLoadGroupsUpdatesState() async {
        let state = AppState()
        let mock = MockAudioService()
        let group = SpeakerGroup(gid: 10, name: "Living", players: [])
        mock.groups = [group]
        let vm = GroupViewModel(service: mock, state: state)

        vm.loadGroups()

        await yieldForTask()
        XCTAssertEqual(state.groups.count, 1)
        XCTAssertEqual(state.groups[0].gid, 10)
        XCTAssertFalse(vm.isLoadingGroups)
    }

    // MARK: - ungroup

    @MainActor
    func testUngroupCallsService() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.ungroup(pid: 5)

        await yieldForTask()
        let calls = mock.calls
        XCTAssertTrue(calls.contains("ungroup:5"))
        XCTAssertFalse(vm.isUngrouping)
    }

    @MainActor
    func testUngroupSetsErrorOnFailure() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.ungroupError = NSError(domain: "test", code: 1)
        mock.groups = [formedGroup(leader: 5, members: [6])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.ungroup(pid: 5)

        await waitUntil { !vm.isUngrouping }
        XCTAssertNotNil(state.error)
    }

    // MARK: - set_group answered with an error while the group formed

    private func formedGroup(leader: Int, members: [Int]) -> SpeakerGroup {
        SpeakerGroup(gid: leader, name: "Den + Bath", players:
            [GroupPlayer(name: "Den", pid: leader, role: .leader)]
            + members.map { GroupPlayer(name: "Bath \($0)", pid: $0, role: .member) })
    }

    @MainActor
    func testCreateGroupErrorIsSwallowedWhenTheGroupFormedAnyway() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.createGroupError = NSError(domain: "test", code: 1)
        mock.groups = [formedGroup(leader: 1, members: [2])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup }
        XCTAssertNil(state.error)
        XCTAssertTrue(vm.selectedMemberPIDs.isEmpty)
        XCTAssertEqual(state.groups.map(\.gid), [1])
    }

    @MainActor
    func testCreateGroupRefreshesSpeakersWhenTheGroupFormedAnyway() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.createGroupError = NSError(domain: "test", code: 1)
        mock.groups = [formedGroup(leader: 1, members: [2])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup && !vm.isLoadingGroups }
        XCTAssertTrue(mock.calls.contains("refreshSpeakers"))
    }

    @MainActor
    func testCreateGroupErrorIsReportedWhenNoGroupFormed() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.createGroupError = NSError(domain: "test", code: 1)
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup }
        XCTAssertNotNil(state.error)
        XCTAssertEqual(vm.selectedMemberPIDs, [2])
    }

    @MainActor
    func testCreateGroupErrorIsReportedWhenAnotherLeaderFormedIt() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.createGroupError = NSError(domain: "test", code: 1)
        mock.groups = [formedGroup(leader: 2, members: [1])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup }
        XCTAssertNotNil(state.error)
    }

    @MainActor
    func testUngroupErrorIsSwallowedWhenTheGroupIsGone() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.ungroupError = NSError(domain: "test", code: 1)
        state.groups = [formedGroup(leader: 5, members: [6])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.ungroup(pid: 5)

        await waitUntil { !vm.isUngrouping }
        XCTAssertNil(state.error)
        XCTAssertTrue(state.groups.isEmpty)
    }

    @MainActor
    func testUngroupRefreshesSpeakersOnSuccess() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.ungroup(pid: 5)

        await waitUntil { !vm.isUngrouping && !vm.isLoadingGroups }
        XCTAssertEqual(mock.calls, ["ungroup:5", "refreshSpeakers"])
    }

    @MainActor
    func testUngroupRefreshesSpeakersWhenTheGroupIsGone() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.ungroupError = NSError(domain: "test", code: 1)
        state.groups = [formedGroup(leader: 5, members: [6])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.ungroup(pid: 5)

        await waitUntil { !vm.isUngrouping && !vm.isLoadingGroups }
        XCTAssertTrue(mock.calls.contains("refreshSpeakers"))
    }

    @MainActor
    func testCreateGroupErrorIsReportedWhenTheGroupsCannotBeReRead() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.createGroupError = NSError(domain: "test", code: 1)
        mock.getGroupsError = NSError(domain: "test", code: 2)
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.selectedMemberPIDs = [2]
        vm.createGroup(leaderPID: 1)

        await waitUntil { !vm.isCreatingGroup }
        XCTAssertNotNil(state.error)
    }

    @MainActor
    func testUngroupErrorIsReportedWhenTheGroupsCannotBeReRead() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.ungroupError = NSError(domain: "test", code: 1)
        mock.getGroupsError = NSError(domain: "test", code: 2)
        state.groups = [formedGroup(leader: 5, members: [6])]
        let vm = GroupViewModel(service: mock, state: state, groupSettleDelay: .zero)

        vm.ungroup(pid: 5)

        await waitUntil { !vm.isUngrouping }
        XCTAssertNotNil(state.error)
        XCTAssertEqual(state.groups.map(\.gid), [5])
    }

    // MARK: - renameGroup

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

    // MARK: - Per-speaker volume

    @MainActor
    func testLoadMemberVolumesPopulatesEachMember() async {
        let state = AppState()
        let mock = MockAudioService()
        mock.playerVolume = 37
        let vm = GroupViewModel(service: mock, state: state)
        let group = SpeakerGroup(gid: 1, name: "Den + Bath", players: [
            GroupPlayer(name: "Den", pid: 5003, role: .leader),
            GroupPlayer(name: "Bath", pid: 5004, role: .member)
        ])

        vm.loadMemberVolumes(for: group)

        await yieldForTask()
        XCTAssertEqual(state.playerVolumes[5003], 37)
        XCTAssertEqual(state.playerVolumes[5004], 37)
    }

    @MainActor
    func testAMemberVolumeStaysWithinTheVolumeLimit() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        state.playback.volumeLimit = 40

        vm.setMemberVolume(pid: 5004, level: 90)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setVolume:5004") } }
        XCTAssertEqual(mock.calls.filter { $0.hasPrefix("setVolume") }, ["setVolume:5004:40"])
    }

    @MainActor
    func testTheConnectedSpeakersOwnLimitLeavesAnotherMemberAlone() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        state.setMaxVolume(40)

        vm.setMemberVolume(pid: 5004, level: 90)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setVolume:5004") } }
        XCTAssertEqual(mock.calls.filter { $0.hasPrefix("setVolume") }, ["setVolume:5004:90"])
    }

    @MainActor
    func testAGroupVolumeStaysWithinTheVolumeLimit() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        state.playback.volumeLimit = 40

        vm.setGroupVolume(gid: 5003, level: 90)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setGroupVolume") } }
        XCTAssertEqual(mock.calls.filter { $0.hasPrefix("setGroupVolume") }, ["setGroupVolume:5003:40"])
    }

    @MainActor
    func testTheConnectedSpeakersOwnLimitLeavesTheGroupVolumeAlone() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)
        state.setMaxVolume(40)

        vm.setGroupVolume(gid: 5003, level: 90)

        await waitUntil { mock.calls.contains { $0.hasPrefix("setGroupVolume") } }
        XCTAssertEqual(mock.calls.filter { $0.hasPrefix("setGroupVolume") }, ["setGroupVolume:5003:90"])
    }

    @MainActor
    func testSetMemberVolumeCallsServiceWithPid() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        vm.setMemberVolume(pid: 5004, level: 25)

        // Debounced ~100ms; poll rather than fixed sleep.
        for _ in 0..<100 where !mock.calls.contains("setVolume:5004:25") {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(mock.calls.contains("setVolume:5004:25"))
    }

    @MainActor
    func testConcurrentMemberVolumesBothSent() async {
        let state = AppState()
        let mock = MockAudioService()
        let vm = GroupViewModel(service: mock, state: state)

        // Two sliders moving at once must not cancel each other's debounce.
        vm.setMemberVolume(pid: 5003, level: 30)
        vm.setMemberVolume(pid: 5004, level: 60)

        for _ in 0..<100 where !(mock.calls.contains("setVolume:5003:30") && mock.calls.contains("setVolume:5004:60")) {
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(mock.calls.contains("setVolume:5003:30"))
        XCTAssertTrue(mock.calls.contains("setVolume:5004:60"))
    }

    @MainActor
    func testSetAdjustingMemberVolumeTogglesState() {
        let state = AppState()
        let vm = GroupViewModel(service: MockAudioService(), state: state)
        vm.setAdjustingMemberVolume(pid: 5004, true)
        XCTAssertTrue(state.adjustingVolumePIDs.contains(5004))
        vm.setAdjustingMemberVolume(pid: 5004, false)
        XCTAssertFalse(state.adjustingVolumePIDs.contains(5004))
    }

    // MARK: - Changing a group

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

    /// ShadowTD: adding the bedroom to study + kitchen dropped the kitchen, as HEOS keeps only what is ticked.
    @MainActor
    func testTheLeaderOfAGroupStartsWithItsMembersTicked() {
        let state = studyAndKitchen()
        let vm = GroupViewModel(service: MockAudioService(), state: state)

        vm.prepareForm(leaderPID: 1)

        XCTAssertEqual(vm.selectedMemberPIDs, [2])
        XCTAssertNotNil(vm.existingGroup(ledBy: 1))
    }

    @MainActor
    func testASpeakerLeadingNoGroupStartsWithNothingTicked() {
        let state = studyAndKitchen()
        let vm = GroupViewModel(service: MockAudioService(), state: state)
        vm.selectedMemberPIDs = [1]

        vm.prepareForm(leaderPID: 3)

        XCTAssertEqual(vm.selectedMemberPIDs, [])
        XCTAssertNil(vm.existingGroup(ledBy: 2))
    }

    @MainActor
    func testAStereoPairIsNotAGroupToChange() {
        let state = studyAndKitchen()
        state.multiRoomGroupIDs = []
        let vm = GroupViewModel(service: MockAudioService(), state: state)

        vm.prepareForm(leaderPID: 1)

        XCTAssertEqual(vm.selectedMemberPIDs, [])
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
