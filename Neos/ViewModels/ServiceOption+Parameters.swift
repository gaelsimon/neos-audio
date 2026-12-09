import NeosDomain

extension ServiceOption {
    static let libraryRemovalIDs: ClosedRange<Int> = 5...8

    /// The arguments `set_service_option` takes beside the sid, per option id; the speaker refuses an option without them.
    func parameters(mid: String?, cid: String?, name: String?, pid: Int?) -> [String: String] {
        var params: [String: String] = [:]
        switch id {
        case 1, 3, 5, 7, Self.removeFromFavoritesID:
            params["mid"] = mid
        case 2, 6, 8:
            params["cid"] = cid
        case 4:
            params["cid"] = cid
            params["name"] = name
        case Self.thumbsUpID, Self.thumbsDownID:
            params["pid"] = pid.map(String.init)
        case Self.addToFavoritesID:
            params["mid"] = mid
            params["name"] = name
        default:
            break
        }
        return params
    }
}
