import Foundation
import Observation

/// All ATC feeds the app knows about: a bundled, verified list, feeds discovered by
/// probing LiveATC mount names for an airport, and feeds the user added.
@MainActor
@Observable
final class FeedCatalog {
    private(set) var bundled: [ATCFeed] = []
    private(set) var discovered: [String: [ATCFeed]] = [:]   // airport ICAO -> feeds
    private(set) var custom: [ATCFeed] = []
    private(set) var probing: Set<String> = []

    private let customKey = "customFeeds.v1"
    private let discoveredKey = "discoveredFeeds.v1"
    private let prober = FeedProber()

    init() {
        loadBundled()
        let defaults = UserDefaults.standard
        if let data = defaults.data(forKey: customKey),
           let feeds = try? JSONDecoder().decode([ATCFeed].self, from: data) {
            custom = feeds
        }
        if let data = defaults.data(forKey: discoveredKey),
           let cache = try? JSONDecoder().decode([String: [ATCFeed]].self, from: data) {
            discovered = cache
        }
    }

    var allFeeds: [ATCFeed] {
        var seen = Set<String>()
        return (custom + bundled + discovered.values.flatMap { $0 }).filter { seen.insert($0.id).inserted }
    }

    var airportsWithFeeds: [String] {
        Array(Set(allFeeds.compactMap(\.airportICAO))).sorted()
    }

    func feeds(atAirport icao: String) -> [ATCFeed] {
        let key = icao.uppercased()
        return allFeeds.filter { $0.airportICAO == key }.sorted { $0.facility < $1.facility }
    }

    func feed(withID id: String) -> ATCFeed? { allFeeds.first { $0.id == id } }

    /// Feeds with a known location within `radiusNM` of a point, nearest first.
    func feeds(near point: GeoPoint, radiusNM: Double) -> [(feed: ATCFeed, distance: Double)] {
        allFeeds.compactMap { feed in
            guard let loc = feed.location else { return nil }
            let d = loc.distanceNM(to: point)
            return d <= radiusNM ? (feed, d) : nil
        }
        .sorted { $0.distance < $1.distance }
    }

    /// Discover LiveATC feeds for an airport by probing conventional mount names.
    func discover(airport: Airport) async {
        await discover(icao: airport.icao, location: airport.location)
    }

    func discover(icao rawICAO: String, location: GeoPoint? = nil) async {
        let icao = rawICAO.uppercased()
        guard icao.count == 4, !probing.contains(icao) else { return }
        probing.insert(icao)
        defer { probing.remove(icao) }

        let location = location ?? bundled.first { $0.airportICAO == icao }?.location
        let found = await prober.probe(icao: icao, location: location)
        let known = Set(bundled.map(\.id))
        discovered[icao] = found.filter { !known.contains($0.id) }
        persistDiscovered()
    }

    func addCustom(_ feed: ATCFeed) {
        custom.removeAll { $0.id == feed.id }
        custom.append(feed)
        persistCustom()
    }

    func removeCustom(_ feed: ATCFeed) {
        custom.removeAll { $0.id == feed.id }
        persistCustom()
    }

    private func loadBundled() {
        struct File: Decodable {
            struct Entry: Decodable {
                var mount: String; var name: String; var airport: String; var facility: ATCFacility
                var latitude: Double; var longitude: Double
            }
            var feeds: [Entry]
        }
        guard let url = Bundle.main.url(forResource: "feeds", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return }
        bundled = file.feeds.map {
            ATCFeed.liveATC(mount: $0.mount, name: $0.name, airport: $0.airport, facility: $0.facility,
                     location: GeoPoint(latitude: $0.latitude, longitude: $0.longitude))
        }
    }

    private func persistCustom() {
        if let data = try? JSONEncoder().encode(custom) { UserDefaults.standard.set(data, forKey: customKey) }
    }

    private func persistDiscovered() {
        if let data = try? JSONEncoder().encode(discovered) { UserDefaults.standard.set(data, forKey: discoveredKey) }
    }
}

/// Checks which LiveATC mount names exist for an airport. The LiveATC redirector answers
/// every mount with a redirect; the stream server then returns audio for real mounts and
/// 404 for unknown ones.
actor FeedProber {
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 8
        return URLSession(configuration: c)
    }()

    func probe(icao: String, location: GeoPoint?) async -> [ATCFeed] {
        let lower = icao.lowercased()
        let candidates: [(String, ATCFacility)] = ATCFacility.allCases.flatMap { facility in
            facility.mountSuffixes.map { ("\(lower)_\($0)", facility) }
        }
        return await withTaskGroup(of: ATCFeed?.self) { group in
            for (mount, facility) in candidates {
                group.addTask { [session] in
                    let feed = ATCFeed.liveATC(mount: mount, name: "\(icao) \(facility.title)",
                                               airport: icao, facility: facility, location: location)
                    var request = URLRequest(url: feed.streamURL)
                    request.setValue("bytes=0-1023", forHTTPHeaderField: "Range")
                    guard case let (bytes, response)? = try? await session.bytes(for: request),
                          let http = response as? HTTPURLResponse else { return nil }
                    bytes.task.cancel()
                    let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
                    return (200..<300).contains(http.statusCode) && (type.contains("audio") || type.contains("mpeg") || type.contains("ogg")) ? feed : nil
                }
            }
            var result: [ATCFeed] = []
            for await feed in group { if let feed { result.append(feed) } }
            return result.sorted { $0.facility < $1.facility }
        }
    }
}
