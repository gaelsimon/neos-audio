import XCTest

/// Grouping speakers from the iPhone and iPad sheet.
final class NeosMobileSpeakersTests: MobileDemoTestCase {
    private let livingRoom = 927_361_084
    private let office = 1_845_498_271

    private func mark(_ pid: Int) -> XCUIElement { element(AccessibilityID.Group.memberToggle(pid)) }

    private func openSpeakers() {
        app.buttons["Speakers"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Speakers"].waitForExistence(timeout: 5))
        XCTAssertTrue(mark(office).waitForExistence(timeout: 5))
    }

    private func close() {
        app.navigationBars["Speakers"].buttons["Done"].tap()
    }

    func testATapAddsASpeakerAndAnotherTakesItOut() {
        openSpeakers()
        mark(office).tap()
        XCTAssertTrue(waitUntil(5) { element(AccessibilityID.AmpSettings.playerRow(livingRoom)).label == "Living Room + Office" })
        XCTAssertEqual(mark(office).value as? String, "on")

        mark(office).tap()

        XCTAssertTrue(waitUntil(5) { element(AccessibilityID.AmpSettings.playerRow(livingRoom)).label == "Living Room" })
        close()
    }

    func testEverywhereTakesEverySpeaker() {
        openSpeakers()
        element(AccessibilityID.Group.everywhere).tap()

        XCTAssertTrue(waitUntil(5) { mark(office).value as? String == "on" })
        XCTAssertFalse(element(AccessibilityID.Group.everywhere).exists)
        close()
    }
}
