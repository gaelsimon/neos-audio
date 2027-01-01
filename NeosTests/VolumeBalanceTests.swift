import Testing
@testable import Neos

/// The figures are a MODEL 40n's own, read back after each group/set_volume.
struct VolumeBalanceTests {
    @Test func aGroupIsAsLoudAsItsLoudestSpeaker() {
        #expect(VolumeBalance(levels: [1: 10, 2: 5]).loudest == 10)
    }

    @Test func goingUpTheSpeakersCloseInOnTheTop() {
        #expect(VolumeBalance(levels: [1: 10, 2: 5]).levels(at: 20) == [1: 20, 2: 16])
    }

    @Test func goingDownTheyKeepTheirProportions() {
        #expect(VolumeBalance(levels: [1: 50, 2: 25]).levels(at: 10) == [1: 10, 2: 5])
    }

    @Test func aHalfIsRoundedUp() {
        #expect(VolumeBalance(levels: [1: 10, 2: 5]).levels(at: 5) == [1: 5, 2: 3])
    }

    @Test func atTheTopTheyAreAllAtTheTop() {
        #expect(VolumeBalance(levels: [1: 55, 2: 30]).levels(at: 100) == [1: 100, 2: 100])
    }

    @Test func itsOwnVolumeChangesNothing() {
        #expect(VolumeBalance(levels: [1: 55, 2: 30]).levels(at: 55) == [1: 55, 2: 30])
    }

    @Test func speakersAllAtZeroRiseTogether() {
        #expect(VolumeBalance(levels: [1: 0, 2: 0]).levels(at: 12) == [1: 12, 2: 12])
    }

    @Test func aGroupAtTheTopStaysThere() {
        #expect(VolumeBalance(levels: [1: 100, 2: 40]).levels(at: 100) == [1: 100, 2: 40])
    }

    @Test func itHoldsForItsSpeakersAtAnyVolume() {
        let balance = VolumeBalance(levels: [1: 50, 2: 25])
        #expect(balance.holds(for: [1: 0, 2: 0]))
        #expect(balance.holds(for: [1: 10, 2: 6]))
        #expect(balance.holds(for: [1: 100, 2: 100]))
    }

    @Test func itNoLongerHoldsOnceASpeakerWasMovedAlone() {
        #expect(!VolumeBalance(levels: [1: 50, 2: 25]).holds(for: [1: 50, 2: 40]))
    }

    @Test func itDoesNotHoldForOtherSpeakers() {
        let balance = VolumeBalance(levels: [1: 50, 2: 25])
        #expect(!balance.holds(for: [1: 50, 3: 25]))
        #expect(!balance.holds(for: [1: 50, 2: 25, 3: 10]))
    }
}
