import XCTest
@testable import Neos

@MainActor
final class MainWindowTests: XCTestCase {
    func testAWindowOfTheMainSceneIsRecognised() {
        XCTAssertTrue(MainWindow.isMain("main-AppWindow-1"))
    }

    func testOtherWindowsAreNot() {
        XCTAssertFalse(MainWindow.isMain("mainframe-AppWindow-1"))
        XCTAssertFalse(MainWindow.isMain(nil))
    }

    func testTheHostAppsOwnWindowCarriesTheSceneName() {
        XCTAssertTrue(NSApp.windows.contains { MainWindow.isMain($0.identifier?.rawValue) })
    }
}
