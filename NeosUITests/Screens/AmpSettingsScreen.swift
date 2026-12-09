import XCTest

struct AmpSettingsScreen: Screen {
    let app: XCUIApplication

    var view: XCUIElement { app.descendants(matching: .any)[AccessibilityID.AmpSettings.view] }

    func playerRow(_ pid: Int) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.AmpSettings.playerRow(pid)]
    }

    var powerButton: XCUIElement { app.descendants(matching: .any)[AccessibilityID.AmpSettings.powerButton] }

    /// The player-name button inside a player row (excludes the power button).
    func playerButton(_ pid: Int, label: String) -> XCUIElement {
        app.buttons.matching(identifier: AccessibilityID.AmpSettings.playerRow(pid))
            .matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    // Group management
    func groupButton(_ pid: Int) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.Group.groupButton(pid)]
    }

    var editor: XCUIElement { app.descendants(matching: .any)[AccessibilityID.Group.editor].firstMatch }
    var createGroupButton: XCUIElement { app.buttons[AccessibilityID.Group.createButton].firstMatch }

    func zoneControl(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func memberToggle(_ pid: Int) -> XCUIElement {
        app.descendants(matching: .any)[AccessibilityID.Group.memberToggle(pid)]
    }
}
