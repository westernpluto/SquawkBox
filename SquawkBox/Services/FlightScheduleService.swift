import Foundation

/// Airline-accurate schedules from FlightAware AeroAPI (the same kind of licensed schedule
/// data search engines show). Needs a free personal API key, entered in Settings.
///
/// One lookup gives the real origin/destination, the callsign the aircraft broadcasts
/// (`atc_ident`, e.g. RPA3575 for UA3575) and the tail number, so the live aircraft is
/// found exactly instead of guessed.
actor FlightScheduleService {
    static let shared = FlightScheduleService()
    static let keychainAccount = "flightaware.aeroapi"

    enum ScheduleError: LocalizedError {
        case invalidKey, http(Int), notFound
        var errorDescription: String? {
            switch self {
            case .invalidKey: "FlightAware rejected the API key. Check it in Settings."
            case .http(let code): "FlightAware returned HTTP \(code)."
            case .notFound: "FlightAware has no flight with that number in the next two days."
            }
        }
    }

    private let base = URL(string: "https://aeroapi.flightaware.com/aeroapi/")!
    private let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()
    private var cache: [String: (date: Date, schedule: FlightSchedule)] = [:]

    var hasKey: Bool { !(Keychain.get(Self.keychainAccount) ?? "").isEmpty }

    /// The most relevant leg for a flight number: in the air now, else the next departure,
    /// else the most recent one.
    func schedule(for ident: String, maxAge: TimeInterval = 600) async throws -> FlightSchedule? {
        guard let key = Keychain.get(Self.keychainAccount), !key.isEmpty else { return nil }
        let normalized = ident.uppercased().replacingOccurrences(of: " ", with: "")
        if let hit = cache[normalized], Date.now.timeIntervalSince(hit.date) < maxAge { return hit.schedule }

        var components = URLComponents(url: base.appendingPathComponent("flights").appendingPathComponent(normalized),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(name: "ident_type", value: "designator")]
        var request = URLRequest(url: components.url!)
        request.setValue(key, forHTTPHeaderField: "x-apikey")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 401 || status == 403 { throw ScheduleError.invalidKey }
        if status == 404 { throw ScheduleError.notFound }
        guard (200..<300).contains(status) else { throw ScheduleError.http(status) }

        let decoded = try JSONDecoder().decode(AeroFlightsResponse.self, from: data)
        guard let pick = Self.pickRelevant(decoded.flights), let schedule = pick.model else {
            throw ScheduleError.notFound
        }
        cache[normalized] = (.now, schedule)
        return schedule
    }

    /// Validates a key with a cheap request.
    func test(key: String) async -> Bool {
        var request = URLRequest(url: base.appendingPathComponent("airports/KORD"))
        request.setValue(key, forHTTPHeaderField: "x-apikey")
        guard case let (_, response)? = try? await session.data(for: request) else { return false }
        return (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func clearCache() { cache.removeAll() }

    static func pickRelevant(_ flights: [AeroFlight], now: Date = .now) -> AeroFlight? {
        let live = flights.filter { !$0.cancelled && $0.actual_off != nil && $0.actual_on == nil }
        if let enRoute = live.max(by: { ($0.actualOff ?? .distantPast) < ($1.actualOff ?? .distantPast) }) {
            return enRoute
        }
        let upcoming = flights
            .filter { !$0.cancelled && $0.actual_on == nil && ($0.departure ?? .distantPast) > now.addingTimeInterval(-3 * 3600) }
            .min { ($0.departure ?? .distantFuture) < ($1.departure ?? .distantFuture) }
        if let upcoming { return upcoming }
        return flights.max { ($0.departure ?? .distantPast) < ($1.departure ?? .distantPast) }
    }
}

/// Schedule details for one leg of a flight.
struct FlightSchedule: Codable, Hashable, Sendable {
    var ident: String
    var identIATA: String?
    var atcIdent: String?
    var operatorICAO: String?
    var registration: String?
    var aircraftType: String?
    var status: String?
    var originCode: String
    var destinationCode: String
    var scheduledOut: Date?
    var estimatedOut: Date?
    var actualOff: Date?
    var scheduledIn: Date?
    var estimatedIn: Date?
    var actualOn: Date?
    var cancelled: Bool
    var diverted: Bool

    /// The callsign the aircraft transmits.
    var broadcastCallsign: String { atcIdent ?? ident }
}

// MARK: - Wire format

struct AeroFlightsResponse: Decodable {
    var flights: [AeroFlight]
}

struct AeroFlight: Decodable {
    struct Place: Decodable {
        var code: String?
        var code_icao: String?
        var code_iata: String?
        var best: String? { code_icao ?? code ?? code_iata }
    }

    var ident: String
    var ident_icao: String?
    var ident_iata: String?
    var atc_ident: String?
    var operator_icao: String?
    var registration: String?
    var aircraft_type: String?
    var status: String?
    var origin: Place?
    var destination: Place?
    var scheduled_out: String?
    var estimated_out: String?
    var scheduled_off: String?
    var actual_off: String?
    var actual_on: String?
    var scheduled_in: String?
    var estimated_in: String?
    var cancelled: Bool
    var diverted: Bool

    private static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    var actualOff: Date? { Self.date(actual_off) }
    var departure: Date? { Self.date(scheduled_out) ?? Self.date(scheduled_off) }

    var model: FlightSchedule? {
        guard let o = origin?.best, let d = destination?.best else { return nil }
        return FlightSchedule(
            ident: ident_icao ?? ident, identIATA: ident_iata, atcIdent: atc_ident,
            operatorICAO: operator_icao, registration: registration, aircraftType: aircraft_type,
            status: status, originCode: o, destinationCode: d,
            scheduledOut: Self.date(scheduled_out), estimatedOut: Self.date(estimated_out),
            actualOff: Self.date(actual_off), scheduledIn: Self.date(scheduled_in),
            estimatedIn: Self.date(estimated_in), actualOn: Self.date(actual_on),
            cancelled: cancelled, diverted: diverted)
    }
}
