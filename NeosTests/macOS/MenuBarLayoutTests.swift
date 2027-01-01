import XCTest
import SwiftUI
@testable import Neos
import NeosDomain

/// The menu bar window offers its content no height: a part that can shrink is not shown.
@MainActor
final class MenuBarLayoutTests: XCTestCase {
    private let width: CGFloat = 280

    private func heights<V: View>(of view: V) -> (squeezed: CGFloat, stretched: CGFloat) {
        let controller = NSHostingController(rootView: view.frame(width: width))
        return (
            controller.sizeThatFits(in: NSSize(width: width, height: 0)).height,
            controller.sizeThatFits(in: NSSize(width: width, height: 10_000)).height
        )
    }

    func testAShelfKeepsItsTilesWhateverHeightItIsOffered() {
        let items = (1...5).map { BrowseItem(name: "Station \($0)", type: .station, mid: "s\($0)", playable: true) }
        let shelf = MenuBarShelf(title: "Favorites", items: items, sid: 1028, accessibilityID: "shelf") { _, _ in }

        let (squeezed, stretched) = heights(of: shelf)

        XCTAssertGreaterThan(squeezed, DS.ImageSize.menuBarTile)
        XCTAssertEqual(squeezed, stretched)
    }
}
