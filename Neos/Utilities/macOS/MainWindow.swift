import AppKit
import SwiftUI

/// The app's window, which the menu bar brings back.
@MainActor
enum MainWindow {
    /// SwiftUI names a window after its scene: "main-AppWindow-1".
    static func isMain(_ identifier: String?) -> Bool {
        identifier?.hasPrefix("\(NeosApp.mainWindowID)-") == true
    }

    static func show(opening openWindow: OpenWindowAction) {
        NSApp.activate()
        if let window = NSApp.windows.first(where: { isMain($0.identifier?.rawValue) }) {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: NeosApp.mainWindowID)
        }
    }
}
