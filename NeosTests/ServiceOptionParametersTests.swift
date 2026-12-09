import XCTest
@testable import Neos
import NeosDomain

final class ServiceOptionParametersTests: XCTestCase {
    private func parameters(_ id: Int) -> [String: String] {
        ServiceOption(context: .browse, id: id, name: "")
            .parameters(mid: "Tra.1", cid: "LIBPLAYLIST-pp.2", name: "Road Trip", pid: -40)
    }

    func testTrackAndStationLibraryOptionsSendTheMediaID() {
        for id in [1, 3, 5, 7] {
            XCTAssertEqual(parameters(id), ["mid": "Tra.1"], "option \(id)")
        }
    }

    func testAlbumAndPlaylistRemovalsSendTheContainerID() {
        for id in [2, 6, 8] {
            XCTAssertEqual(parameters(id), ["cid": "LIBPLAYLIST-pp.2"], "option \(id)")
        }
    }

    func testAddingAPlaylistToTheLibraryAlsoSendsItsName() {
        XCTAssertEqual(parameters(4), ["cid": "LIBPLAYLIST-pp.2", "name": "Road Trip"])
    }

    func testThumbsSendThePlayer() {
        XCTAssertEqual(parameters(ServiceOption.thumbsUpID), ["pid": "-40"])
        XCTAssertEqual(parameters(ServiceOption.thumbsDownID), ["pid": "-40"])
    }

    func testFavouritesKeepTheirArguments() {
        XCTAssertEqual(parameters(ServiceOption.addToFavoritesID), ["mid": "Tra.1", "name": "Road Trip"])
        XCTAssertEqual(parameters(ServiceOption.removeFromFavoritesID), ["mid": "Tra.1"])
    }

    func testAnOptionWithoutAnIDLeavesItOut() {
        let option = ServiceOption(context: .browse, id: 2, name: "")
        XCTAssertEqual(option.parameters(mid: "Tra.1", cid: nil, name: nil, pid: nil), [:])
    }
}
