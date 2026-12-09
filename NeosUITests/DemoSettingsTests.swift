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

    func testAmpSettingsHome150IsSelected() {
        navigateToAmpSettings()
        // The standalone speaker (Home 150) should be the selected player,
        // not an AVR zone; verifies the preferredPlayer selection logic.
        let home150Button = app.buttons.matching(identifier: AccessibilityID.AmpSettings.playerRow(927_361_084))
            .matching(NSPredicate(format: "label == %@", "Living Room")).firstMatch
        let avrMainButton = app.buttons.matching(identifier: AccessibilityID.AmpSettings.playerRow(1_845_498_270))
            .matching(NSPredicate(format: "label == %@", "Denon AVR-X2800H")).firstMatch
        waitForElement(home150Button)

        XCTAssertEqual(
            home150Button.value as? String, "selected",
            "Home 150 should be the selected player"
        )
        XCTAssertEqual(
            avrMainButton.value as? String, "unselected",
            "AVR main zone should not be selected"
        )
    }

    func testASpeakerOutsideAGroupCanBeGrouped() {
        navigateToAmpSettings()
        let groupButton = ampSettings.groupButton(927_361_084)
        waitForElement(groupButton)
        XCTAssertTrue(groupButton.exists, "Living Room should offer to group it with others")
    }

    // MARK: - Player Selection

    // Demo PIDs (must match DemoDataProvider in the app target)
    private let avrMainPID = 1_845_498_270
    private let officePID = 1_845_498_271
    private let home150PID = 927_361_084

    func testSelectAVRMainZoneSwitchesSelectedPlayer() {
        navigateToAmpSettings()
        let avrButton = ampSettings.playerButton(avrMainPID, label: "Denon AVR-X2800H")
        let home150Button = ampSettings.playerButton(home150PID, label: "Living Room")
        waitForElement(avrButton)

        // Precondition: Home 150 is selected
        XCTAssertEqual(home150Button.value as? String, "selected")
        XCTAssertEqual(avrButton.value as? String, "unselected")

        // Act: click the AVR main zone row
        avrButton.click()

        // Assert: AVR becomes selected, Home 150 deselected
        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "selected"),
            object: avrButton
        )
        wait(for: [expectation], timeout: 3)
        XCTAssertEqual(avrButton.value as? String, "selected", "AVR main zone should now be selected")
        XCTAssertEqual(home150Button.value as? String, "unselected", "Home 150 should now be unselected")
    }

    func testSelectOfficeSwitchesSelectedPlayer() {
        navigateToAmpSettings()
        let officeButton = ampSettings.playerButton(officePID, label: "Office")
        waitForElement(officeButton)

        officeButton.click()

        let expectation = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "selected"),
            object: officeButton
        )
        wait(for: [expectation], timeout: 3)
        XCTAssertEqual(officeButton.value as? String, "selected", "Office should now be selected")
    }

    func testSelectingTheReceiverShowsItsZones() {
        navigateToAmpSettings()
        let avrButton = ampSettings.playerButton(avrMainPID, label: "Denon AVR-X2800H")
        waitForElement(avrButton)
        // The class shares one app: start from Living Room, whatever an earlier test chose.
        ampSettings.playerButton(home150PID, label: "Living Room").click()
        let zone2Gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"),
            object: ampSettings.zoneControl(AccessibilityID.AmpSettings.zone2Toggle)
        )
        wait(for: [zone2Gone], timeout: 3)

        avrButton.click()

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

    func testReselectHome150AfterSwitching() {
        navigateToAmpSettings()
        let avrButton = ampSettings.playerButton(avrMainPID, label: "Denon AVR-X2800H")
        let home150Button = ampSettings.playerButton(home150PID, label: "Living Room")
        waitForElement(avrButton)

        // Switch to AVR, then back to Home 150
        avrButton.click()
        let switched = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "selected"),
            object: avrButton
        )
        wait(for: [switched], timeout: 3)

        home150Button.click()
        let restored = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "selected"),
            object: home150Button
        )
        wait(for: [restored], timeout: 3)
        XCTAssertEqual(home150Button.value as? String, "selected", "Home 150 should be selected again")
        XCTAssertEqual(avrButton.value as? String, "unselected")
    }

    // MARK: - Group Creation Form

    /// The sheet is closed again after the test: the app is shared by the whole class and a sheet blocks it.
    private func openGroupEditor(for pid: Int) {
        navigateToAmpSettings()
        let groupButton = ampSettings.groupButton(pid)
        waitForElement(groupButton)
        groupButton.click()
        waitForElement(ampSettings.createGroupButton)
        addTeardownBlock { [app] in
            let cancel = app.sheets.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.click() }
        }
    }

    func testCreateGroupButtonDisabledWithNoMembers() {
        openGroupEditor(for: home150PID)
        XCTAssertFalse(
            ampSettings.createGroupButton.isEnabled,
            "Group should be disabled while no speaker is switched on"
        )
    }

    func testMemberTogglesListEverySpeakerButTheLeader() {
        openGroupEditor(for: home150PID)
        let avrToggle = ampSettings.memberToggle(avrMainPID)
        let officeToggle = ampSettings.memberToggle(officePID)
        let home150Toggle = ampSettings.memberToggle(home150PID)
        XCTAssertTrue(avrToggle.exists, "The receiver should have a member toggle")
        XCTAssertTrue(officeToggle.exists, "Office should have a member toggle")
        XCTAssertFalse(home150Toggle.exists, "The leader should have no member toggle")
    }

    func testMemberToggleIsClickable() {
        openGroupEditor(for: home150PID)
        let memberToggle = ampSettings.memberToggle(avrMainPID)
        waitForElement(memberToggle)

        memberToggle.click()
        let toggled = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == 1"),
            object: memberToggle
        )
        wait(for: [toggled], timeout: 3)
        XCTAssertTrue(ampSettings.createGroupButton.isEnabled)
    }

    /// ShadowTD: adding a speaker to a group must keep the ones already in it.
    func testEditingAGroupStartsWithItsMembersOn() {
        openGroupEditor(for: 5_003)
        let bathroom = ampSettings.memberToggle(5_004)
        waitForElement(bathroom)
        XCTAssertEqual(bathroom.value as? Int, 1, "Bathroom is in Den's group already")
    }
}
