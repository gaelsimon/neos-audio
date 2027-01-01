import Testing
@testable import Neos
import NeosDomain

struct SpeakerSetTests {
    private func group(_ leader: Int, _ companions: Int...) -> SpeakerGroup {
        SpeakerGroup(
            gid: leader, name: "", players: [GroupPlayer(name: "", pid: leader, role: .leader)]
                + companions.map { GroupPlayer(name: "", pid: $0, role: .member) }
        )
    }

    private func sets(_ groups: [SpeakerGroup], _ requests: [Int: Set<Int>] = [:]) -> [[Int]] {
        SpeakerSet.all(players: [1, 2, 3, 4], groups: groups, requests: requests).map(\.pids)
    }

    @Test func speakersOutsideAGroupAreOnTheirOwn() {
        #expect(sets([]) == [[1], [2], [3], [4]])
    }

    @Test func aGroupIsListedWhereItsLeaderIs() {
        #expect(sets([group(3, 1)]) == [[2], [3, 1], [4]])
    }

    @Test func aMemberTheListDoesNotHoldIsLeftOut() {
        #expect(sets([group(1, 2, 9)]) == [[1, 2], [3], [4]])
    }

    @Test func whatWasAskedForShowsAtOnce() {
        #expect(sets([], [1: [2, 3]]) == [[1, 2, 3], [4]])
    }

    @Test func aSpeakerTakenFromAnotherGroupLeavesIt() {
        #expect(sets([group(3, 4)], [1: [4]]) == [[1, 4], [2], [3]])
    }

    @Test func aLeaderTakenIntoAnotherGroupLeavesItsSpeakersToThemselves() {
        #expect(sets([group(3, 4)], [1: [3]]) == [[1, 3], [2], [4]])
    }

    @Test func aFollowerAskedToLeadLeavesTheGroupItFollowed() {
        #expect(sets([group(1, 2, 3)], [2: [4]]) == [[1, 3], [2, 4]])
    }

    @Test func onlyTheSpeakersThatMoveAreMarkedAsChanging() {
        let all = SpeakerSet.all(players: [1, 2, 3, 4], groups: [group(1, 2)], requests: [1: [2, 3]])
        #expect(all.map(\.changingPIDs) == [[3], []])
    }

    @Test func aSpeakerAskedToLeaveIsMarkedToo() {
        let all = SpeakerSet.all(players: [1, 2, 3], groups: [group(1, 2)], requests: [1: []])
        #expect(all.map(\.pids) == [[1], [2], [3]])
        #expect(all.map(\.changingPIDs) == [[], [2], []])
    }

    @Test func theDevicesGroupComesWithASettledSetOnly() {
        #expect(SpeakerSet.all(players: [1, 2, 3], groups: [group(1, 2)], requests: [:]).first?.group == group(1, 2))
        #expect(SpeakerSet.all(players: [1, 2, 3], groups: [group(1, 2)], requests: [1: [2, 3]]).first?.group == nil)
    }
}
