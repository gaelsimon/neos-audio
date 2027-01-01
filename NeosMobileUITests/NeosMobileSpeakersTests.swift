import XCTest

/// Grouping speakers from the iPhone and iPad sheet.
final class NeosMobileSpeakersTests: MobileDemoTestCase {
    private let livingRoom = 927_361_084
    private let office = 1_845_498_271
    private let kitchen = 5_001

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

    func testANamedGroupComesBackInOneTap() {
        let title = element(AccessibilityID.AmpSettings.playerRow(livingRoom))
        openSpeakers()
        mark(kitchen).tap()
        XCTAssertTrue(element(AccessibilityID.Group.renameButton(livingRoom)).waitForExistence(timeout: 5))
        element(AccessibilityID.Group.renameButton(livingRoom)).tap()
        element(AccessibilityID.Group.nameField(livingRoom)).typeText("Evening\n")
        XCTAssertTrue(waitUntil(5) { title.label == "Evening" })
        mark(kitchen).tap()
        XCTAssertTrue(element(AccessibilityID.Group.saved("Evening")).waitForExistence(timeout: 5))
        XCTAssertEqual(title.label, "Living Room")

        element(AccessibilityID.Group.saved("Evening")).tap()

        XCTAssertTrue(waitUntil(5) { title.label == "Evening" })
        mark(kitchen).tap()
        XCTAssertTrue(waitUntil(5) { title.label == "Living Room" })
        close()
    }

    func testEverywhereTakesEverySpeaker() {
        openSpeakers()
        element(AccessibilityID.Group.everywhere).tap()

        XCTAssertTrue(waitUntil(5) { mark(office).value as? String == "on" })
        XCTAssertTrue(waitUntil(5) { !element(AccessibilityID.Group.everywhere).exists })
        close()
    }
}
