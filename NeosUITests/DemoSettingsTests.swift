import XCTest

/// Tests for Settings and Amp Settings views in demo mode.
/// Covers account section, volume limit, about, and amp player listing.
final class DemoSettingsTests: DemoTestCase {

    private var settings: SettingsScreen { SettingsScreen(app: app) }
    private var ampSettings: AmpSettingsScreen { AmpSettingsScreen(app: app) }
    private var topBar: TopBarScreen { TopBarScreen(app: app) }
    private var sidebar: SidebarScreen { SidebarScreen(app: app) }

    /// Both helpers stay on the page when it is already showing, so a run of tests on one page opens it once.
    private func navigateToSettings() {
        if settings.view.exists { return }
        waitForElement(topBar.profileButton)
        topBar.profileButton.click()
        waitForElement(settings.view)
    }

    private func navigateToAmpSettings() {
        if ampSettings.view.exists { return }
        waitForElement(sidebar.ampCard)
        sidebar.ampCard.click()
        waitForElement(ampSettings.view)
    }

    // MARK: - Account Settings (Signed In State)

    func testSettingsViewExists() {
        navigateToSettings()
        XCTAssertTrue(settings.view.exists)
    }

    func testSignedInUserDisplayed() {
        navigateToSettings()
        waitForElement(settings.signedInUser)
        XCTAssertTrue(settings.signedInUser.exists, "Signed-in user label should exist in demo mode")
    }

    func testSignOutButtonExistsWhenSignedIn() {
        navigateToSettings()
        waitForElement(settings.signOutButton)
        XCTAssertTrue(settings.signOutButton.exists, "Sign out button should exist when signed in")
    }

    func testSignInFormNotVisibleWhenSignedIn() {
        navigateToSettings()
        waitForElement(settings.signedInUser)
        XCTAssertFalse(settings.emailField.exists, "Email field should not exist when signed in")
        XCTAssertFalse(settings.passwordField.exists, "Password field should not exist when signed in")
    }

    // MARK: - Volume Limit

    func testVolumeLimitToggleExists() {
        navigateToSettings()
        let toggle = app.descendants(matching: .any)[AccessibilityID.Settings.volumeLimitToggle]
        waitForElement(toggle)
        XCTAssertTrue(toggle.exists, "Volume limit toggle should exist")
    }

    // MARK: - Cache

    func testCacheSizeLabelExists() {
        navigateToSettings()
        let label = app.descendants(matching: .any)[AccessibilityID.Settings.cacheSizeLabel]
        waitForElement(label)
        XCTAssertTrue(label.exists, "Cache size label should exist")
    }

    func testClearCacheButtonExists() {
        navigateToSettings()
        let button = app.descendants(matching: .any)[AccessibilityID.Settings.clearCacheButton]
        waitForElement(button)
        XCTAssertTrue(button.exists, "Clear cache button should exist")
    }

    // MARK: - About

    func testAboutVersionExists() {
        navigateToSettings()
        let version = app.descendants(matching: .any)[AccessibilityID.Settings.aboutVersion]
        waitForElement(version)
        XCTAssertTrue(version.exists, "About version should exist")
    }

    func testAboutBuildExists() {
        navigateToSettings()
        let build = app.descendants(matching: .any)[AccessibilityID.Settings.aboutBuild]
        waitForElement(build)
        XCTAssertTrue(build.exists, "About build should exist")
    }

    func testAboutCopyrightExists() {
        navigateToSettings()
        let copyright = app.descendants(matching: .any)[AccessibilityID.Settings.aboutCopyright]
        waitForElement(copyright)
        XCTAssertTrue(copyright.exists, "About copyright should exist")
    }

    // MARK: - Diagnostics

    func testCopyDiagnosticsButtonExists() {
        navigateToSettings()
        let button = app.descendants(matching: .any)[AccessibilityID.Settings.copyDiagnosticsButton]
        waitForElement(button)
        XCTAssertTrue(button.exists, "Copy diagnostics button should exist")
    }

    // MARK: - Amp Settings

    func testAmpSettingsViewExists() {
        navigateToAmpSettings()
        XCTAssertTrue(ampSettings.view.exists)
    }

    func testAmpSettingsShowsAllPlayerRows() {
        navigateToAmpSettings()
        // Demo has 3 players: the receiver, Office, Living Room
        let avrMain = ampSettings.playerRow(1_845_498_270)
        let office = ampSettings.playerRow(1_845_498_271)
        let home150 = ampSettings.playerRow(927_361_084)

        waitForElement(avrMain)
        XCTAssertTrue(avrMain.exists, "AVR main zone row should exist")
        XCTAssertTrue(office.exists, "Office row should exist")
        XCTAssertTrue(home150.exists, "Living Room row should exist")
    }

    /// A name is a button, and the title of the card once it is the chosen speaker.
    private func wait(for speaker: XCUIElement, toBe value: String, file: StaticString = #filePath, line: UInt = #line) {
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: speaker)
        XCTAssertEqual(XCTWaiter().wait(for: [reached], timeout: 3), .completed, "Never \(value)", file: file, line: line)
    }

    /// The class shares one app: every test on speakers starts from Living Room on its own.
    private func chooseLivingRoomAlone() {
        navigateToAmpSettings()
        let livingRoom = ampSettings.playerRow(home150PID)
        waitForElement(livingRoom)
        if livingRoom.value as? String != "selected" { livingRoom.click() }
        wait(for: livingRoom, toBe: "selected")
        for pid in [avrMainPID, officePID] where ampSettings.memberToggle(pid).value as? String == "on" {
            ampSettings.memberToggle(pid).click()
            wait(for: ampSettings.memberToggle(pid), toBe: "off")
        }
    }

    // MARK: - Player Selection

    // Demo PIDs (must match DemoDataProvider in the app target)
    private let avrMainPID = 1_845_498_270
    private let officePID = 1_845_498_271
    private let home150PID = 927_361_084

    /// The speaker on its own and not the receiver's zone: the preferred one of the two.
    func testAmpSettingsHome150IsSelected() {
        chooseLivingRoomAlone()
        XCTAssertEqual(ampSettings.playerRow(avrMainPID).value as? String, "unselected")
    }

    func testChoosingAnotherSpeakerAndComingBack() {
        chooseLivingRoomAlone()

        ampSettings.playerRow(officePID).click()
        wait(for: ampSettings.playerRow(officePID), toBe: "selected")
        XCTAssertEqual(ampSettings.playerRow(home150PID).value as? String, "unselected")

        ampSettings.playerRow(home150PID).click()
        wait(for: ampSettings.playerRow(home150PID), toBe: "selected")
        XCTAssertEqual(ampSettings.playerRow(officePID).value as? String, "unselected")
    }

    func testSelectingTheReceiverShowsItsZones() {
        chooseLivingRoomAlone()
        let zone2Gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: ampSettings.zoneControl(AccessibilityID.AmpSettings.zone2Toggle)
        )
        wait(for: [zone2Gone], timeout: 3)

        ampSettings.playerRow(avrMainPID).click()

        let zone2 = ampSettings.zoneControl(AccessibilityID.AmpSettings.zone2Toggle)
        waitForElement(zone2)
        XCTAssertTrue(ampSettings.zoneControl(AccessibilityID.AmpSettings.mainZoneToggle).exists)
        let volume = app.sliders[AccessibilityID.AmpSettings.zone2Volume]
        XCTAssertFalse(volume.isEnabled, "Zone 2 volume waits for Zone 2 to be on")
        zone2.click()
        let switchedOn = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 1"), object: zone2)
        wait(for: [switchedOn], timeout: 3)
        XCTAssertTrue(volume.isEnabled)
    }

    // MARK: - Groups

    private func waitForTitle(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let named = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", title), object: ampSettings.playerRow(home150PID)
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [named], timeout: 3), .completed,
            "Titled \(ampSettings.playerRow(home150PID).label)", file: file, line: line
        )
    }

    func testAClickAddsASpeakerAndAnotherTakesItOut() {
        chooseLivingRoomAlone()

        ampSettings.memberToggle(officePID).click()
        waitForTitle("Living Room + Office")
        wait(for: ampSettings.memberToggle(officePID), toBe: "on")

        ampSettings.memberToggle(officePID).click()
        waitForTitle("Living Room")
    }

    func testTheSpeakerThatHoldsTheQueueHasNoButtonToLeave() {
        chooseLivingRoomAlone()
        ampSettings.memberToggle(officePID).click()
        waitForTitle("Living Room + Office")

        XCTAssertTrue(ampSettings.memberToggle(home150PID).exists)
        XCTAssertFalse(app.checkBoxes[AccessibilityID.Group.memberToggle(home150PID)].exists)
    }

    func testANamedGroupComesBackInOneClick() {
        chooseLivingRoomAlone()
        ampSettings.memberToggle(avrMainPID).click()
        waitForTitle("Living Room + Denon AVR-X2800H")

        ampSettings.saveButton(home150PID).click()
        waitForElement(ampSettings.nameField(home150PID))
        ampSettings.nameField(home150PID).typeText("Evening\r")
        waitForTitle("Evening")

        ampSettings.memberToggle(avrMainPID).click()
        waitForTitle("Living Room")
        ampSettings.savedGroup("Evening").click()
        waitForTitle("Evening")
    }

    func testThePlayerBarOpensTheSpeakers() {
        chooseLivingRoomAlone()
        let target = app.buttons[AccessibilityID.Player.speakerName].firstMatch
        waitForElement(target)

        target.click()

        waitForElement(ampSettings.popover)
        app.typeKey(.escape, modifierFlags: [])
        waitForElementToDisappear(ampSettings.popover, timeout: 3)
    }
}
