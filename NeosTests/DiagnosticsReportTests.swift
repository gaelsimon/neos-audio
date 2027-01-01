import XCTest
@testable import Neos
import NeosDomain

@MainActor
final class DiagnosticsReportTests: XCTestCase {
    private func lines(_ state: AppState, denied: Bool = false) -> [String] {
        DiagnosticsReport(state: state, isLocalNetworkDenied: denied, environment: "Neos test")
            .text.components(separatedBy: "\n")
    }

    func testWithNothingFoundItSaysWhatRanAndWhereTheConnectionStands() {
        XCTAssertEqual(lines(AppState()), [
            "Neos test", "Connection: disconnected", "Speakers found: 0", "", "No diagnostic events",
        ])
    }

    func testARefusedLocalNetworkIsNamed() {
        XCTAssertTrue(lines(AppState(), denied: true).contains("Local network access: denied"))
    }

    func testTheLastScanErrorIsKept() {
        let state = AppState()
        state.discoveryError = "Discovery failed: timed out"

        XCTAssertTrue(lines(state).contains("Last scan: Discovery failed: timed out"))
    }

    func testTheModelsOfTheSpeakersAreListedOnce() {
        let state = AppState()
        state.players = [
            Player(pid: 1, name: "Den", model: "HEOS 1"),
            Player(pid: 2, name: "Bath", model: "HEOS 1"),
            Player(pid: 3, name: "Amp", model: "MODEL 40n"),
        ]

        XCTAssertTrue(lines(state).contains("Models: HEOS 1, MODEL 40n"))
    }

    func testEachEventIsALineWithItsSource() {
        let state = AppState()
        state.reportNonFatal(source: "connect", message: "refused")

        XCTAssertTrue(lines(state).last?.hasSuffix("[connect] refused") == true)
    }

    func testTheAppsOwnEnvironmentNamesTheAppAndTheDevice() {
        XCTAssertTrue(DiagnosticsReport.environment.hasPrefix("Neos "))
        XCTAssertTrue(DiagnosticsReport.environment.contains(DeviceIdiom.name))
    }
}
