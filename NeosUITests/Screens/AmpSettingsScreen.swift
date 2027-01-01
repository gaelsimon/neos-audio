import XCTest

struct AmpSettingsScreen: Screen {
    let app: XCUIApplication

    var view: XCUIElement { app.descendants(matching: .any)[AccessibilityID.AmpSettings.view] }

    func playerRow(_ pid: Int) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.AmpSettings.playerRow(pid)].firstMatch
    }

    var powerButton: XCUIElement { app.descendants(matching: .any)[AccessibilityID.AmpSettings.powerButton] }

    // Group management
    var popover: XCUIElement { app.descendants(matching: .any)[AccessibilityID.Group.popover].firstMatch }

    /// Names the group on screen, which is then offered again once its speakers are apart.
    func saveButton(_ leader: Int) -> XCUIElement {
        app.buttons[AccessibilityID.Group.renameButton(leader)].firstMatch
    }

    func nameField(_ gid: Int) -> XCUIElement {
        app.textFields[AccessibilityID.Group.nameField(gid)].firstMatch
    }

    func savedGroup(_ name: String) -> XCUIElement {
        app.buttons[AccessibilityID.Group.saved(name)].firstMatch
    }

    func zoneControl(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func memberToggle(_ pid: Int) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.Group.memberToggle(pid)].firstMatch
    }
}
