import XCTest
import SwiftUI
@testable import Neos

@MainActor
final class FadingHorizontalScrollTests: XCTestCase {
    /// A menu bar panel lays its content out before it is in a window.
    func testARowBuiltBeforeItsWindowStillFadesTheEdgeItOverflows() async throws {
        let row = FadingHorizontalScroll(gradientColor: .black) {
            HStack(spacing: 0) {
                ForEach(0..<20, id: \.self) { _ in Color.red.frame(width: 64, height: 64) }
            }
        }
        .frame(width: 200, height: 64)
        let host = NSHostingView(rootView: row)
        host.frame = NSRect(x: 0, y: 0, width: 200, height: 64)
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))

        let window = NSWindow(
            contentRect: NSRect(x: -9000, y: -9000, width: 200, height: 64),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        for _ in 0..<6 {
            host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
        }

        let rep = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: rep)
        let edge = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide - 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))
        let middle = try XCTUnwrap(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB))

        XCTAssertGreaterThan(middle.redComponent, 0.8)
        XCTAssertLessThan(edge.redComponent, 0.2)
    }
}
