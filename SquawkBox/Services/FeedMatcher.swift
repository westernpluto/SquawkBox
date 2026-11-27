import Foundation

/// Works out which ATC facilities are most likely talking to a flight right now.
@MainActor
enum FeedMatcher {
    static func recommendations(for flight: TrackedFlight, catalog: FeedCatalog) -> [FeedRecommendation] {
        let phase = flight.phase
        var recs: [FeedRecommendation] = []

        func add(_ feeds: [ATCFeed], facilities: [ATCFacility], reason: String, base: Int) {
            for feed in feeds {
                guard let rank = facilities.firstIndex(of: feed.facility) else { continue }
                recs.append(FeedRecommendation(feed: feed, reason: reason, score: base - rank * 5))
            }
        }

        let origin = flight.plausibleRoute?.origin
        let dest = flight.plausibleRoute?.destination
        let originFeeds = origin.map { catalog.feeds(atAirport: $0.icao) } ?? []
        let destFeeds = dest.map { catalog.feeds(atAirport: $0.icao) } ?? []

        switch phase {
        case .notAirborne, .unknown:
            add(originFeeds, facilities: [.delivery, .ground, .atis, .combined, .tower], reason: "Before departure at \(origin?.shortCode ?? "origin")", base: 60)
            add(destFeeds, facilities: [.atis], reason: "Destination weather", base: 20)
        case .taxiOut:
            add(originFeeds, facilities: [.ground, .tower, .combined, .delivery], reason: "Taxiing at \(origin?.shortCode ?? "origin")", base: 100)
        case .departure:
            add(originFeeds, facilities: [.departure, .tower, .combined, .approach], reason: "Climbing out of \(origin?.shortCode ?? "origin")", base: 100)
        case .cruise:
            if let pos = flight.state?.position {
                for (feed, distance) in catalog.feeds(near: pos, radiusNM: 250)
                where [.center, .approach, .departure, .combined].contains(feed.facility) {
                    let score = (feed.facility == .center ? 95 : 70) - Int(distance / 10)
                    recs.append(FeedRecommendation(feed: feed, reason: "\(Int(distance)) NM from the aircraft", score: score))
                }
            }
            add(destFeeds, facilities: [.atis], reason: "Destination weather", base: 30)
        case .arrival:
            add(destFeeds, facilities: [.approach, .combined, .atis, .tower], reason: "Descending into \(dest?.shortCode ?? "destination")", base: 100)
        case .final:
            add(destFeeds, facilities: [.tower, .combined, .approach], reason: "On final at \(dest?.shortCode ?? "destination")", base: 110)
        case .taxiIn:
            add(destFeeds, facilities: [.ground, .tower, .combined], reason: "Taxiing in at \(dest?.shortCode ?? "destination")", base: 100)
        }

        // Without a usable route, fall back to the feeds nearest the aircraft.
        if let pos = flight.state?.position, recs.allSatisfy({ $0.feed.facility == .atis }) {
            let wanted: [ATCFacility]
            let radius: Double
            switch phase {
            case .taxiOut, .taxiIn: wanted = [.ground, .tower, .combined, .delivery]; radius = 8
            case .departure: wanted = [.departure, .tower, .approach, .combined]; radius = 60
            case .arrival, .final: wanted = [.approach, .tower, .combined, .departure]; radius = 60
            default: wanted = [.center, .approach, .departure, .combined, .tower]; radius = 150
            }
            for (feed, distance) in catalog.feeds(near: pos, radiusNM: radius) {
                guard let rank = wanted.firstIndex(of: feed.facility) else { continue }
                recs.append(FeedRecommendation(feed: feed, reason: "\(Int(distance)) NM from the aircraft",
                                               score: 90 - rank * 5 - Int(distance / 5)))
            }
        }

        // Custom feeds the user tied to one of the flight's airports always appear.
        for feed in catalog.custom where feed.airportICAO != nil &&
            (feed.airportICAO == origin?.icao || feed.airportICAO == dest?.icao) {
            recs.append(FeedRecommendation(feed: feed, reason: "Your feed for \(feed.airportICAO!)", score: 50))
        }

        var seen = Set<String>()
        return recs.sorted { $0.score > $1.score }.filter { seen.insert($0.id).inserted }
    }
}
