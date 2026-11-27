import Foundation

enum ATCFacility: String, Codable, Sendable, CaseIterable, Comparable {
    case atis, delivery, ground, tower, departure, approach, center, combined, custom

    var title: String {
        switch self {
        case .atis: "ATIS"
        case .delivery: "Clearance Delivery"
        case .ground: "Ground"
        case .tower: "Tower"
        case .departure: "Departure"
        case .approach: "Approach"
        case .center: "Center"
        case .combined: "Combined"
        case .custom: "Custom"
        }
    }

    var systemImage: String {
        switch self {
        case .atis: "info.circle"
        case .delivery: "doc.text"
        case .ground: "road.lanes"
        case .tower: "building.columns"
        case .departure: "airplane.departure"
        case .approach: "airplane.arrival"
        case .center: "dot.radiowaves.left.and.right"
        case .combined: "square.stack.3d.up"
        case .custom: "antenna.radiowaves.left.and.right"
        }
    }

    /// LiveATC-style mount suffixes probed for an airport.
    var mountSuffixes: [String] {
        switch self {
        case .atis: ["atis"]
        case .delivery: ["del", "cd"]
        case .ground: ["gnd"]
        case .tower: ["twr"]
        case .departure: ["dep"]
        case .approach: ["app", "final"]
        case .center: ["ctr"]
        case .combined: ["gnd_twr", "twr_app", "app_dep"]
        case .custom: []
        }
    }

    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static func < (lhs: ATCFacility, rhs: ATCFacility) -> Bool { lhs.order < rhs.order }
}

/// A live ATC audio feed.
struct ATCFeed: Codable, Identifiable, Hashable, Sendable {
    /// Stable ID: the LiveATC mount name, or "custom:<url>".
    var id: String
    var name: String
    var airportICAO: String?
    var facility: ATCFacility
    var streamURL: URL
    var location: GeoPoint?

    static let liveATCBase = URL(string: "https://d.liveatc.net/")!

    static func liveATC(mount: String, name: String, airport: String?, facility: ATCFacility, location: GeoPoint? = nil) -> ATCFeed {
        ATCFeed(id: mount, name: name, airportICAO: airport?.uppercased(), facility: facility,
                streamURL: liveATCBase.appendingPathComponent(mount), location: location)
    }

    static func custom(name: String, url: URL, airport: String? = nil, facility: ATCFacility = .custom) -> ATCFeed {
        ATCFeed(id: "custom:\(url.absoluteString)", name: name, airportICAO: airport?.uppercased(),
                facility: facility, streamURL: url, location: nil)
    }
}

/// A feed suggested for a flight, with a reason.
struct FeedRecommendation: Identifiable, Hashable, Sendable {
    var feed: ATCFeed
    var reason: String
    var score: Int
    var id: String { feed.id }
}
