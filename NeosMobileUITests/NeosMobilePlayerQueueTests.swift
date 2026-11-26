import XCTest

/// The player's controls have no backing of their own, so a long Up Next must stop above them.
final class NeosMobilePlayerQueueTests: MobileDemoTestCase {

    func testALongUpNextStaysAboveTheControls() {
        openLibraryPage("Deezer")
        open("Playlists", "Road Trip")
        let play = element(AccessibilityID.Browse.playContainer)
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        let before = nowPlaying
        play.tap()
        XCTAssertTrue(waitUntil { nowPlaying != before }, "Still playing \(before)")
        openPlayer()
        let volume = element(AccessibilityID.Player.volumeSlider)
        XCTAssertTrue(volume.waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let alone = volume.screenshot().image

        app.buttons["Queue"].firstMatch.tap()

        XCTAssertTrue(element(AccessibilityID.QueuePanel.upNextSection).waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1)
        let withQueue = volume.screenshot().image
        let changed = Self.changedShare(alone, withQueue)
        XCTAssertLessThan(changed, 0.01, "Up Next shows through the volume slider (\(Int(changed * 100)) % of it changed)")
    }

    /// The share of pixels that differ visibly between two pictures of the same place.
    private static func changedShare(_ first: UIImage, _ second: UIImage) -> Double {
        guard let a = pixels(first), let b = pixels(second), a.count == b.count, !a.isEmpty else { return 1 }
        var changed = 0
        for index in stride(from: 0, to: a.count, by: 4) {
            let delta = (0..<3).map { abs(Int(a[index + $0]) - Int(b[index + $0])) }.max() ?? 0
            if delta > 40 { changed += 1 }
        }
        return Double(changed) / Double(a.count / 4)
    }

    private static func pixels(_ image: UIImage) -> [UInt8]? {
        guard let cgImage = image.cgImage else { return nil }
        let width = cgImage.width, height = cgImage.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? data : nil
    }
}
