import Foundation

enum FlightDataError: LocalizedError {
    case badResponse(Int)
    case rateLimited
    case notFound

    var errorDescription: String? {
        switch self {
        case .badResponse(let code): "The flight data service returned HTTP \(code)."
        case .rateLimited: "The flight data service is busy. Retrying shortly."
        case .notFound: "No matching aircraft is broadcasting right now."
        }
    }
}

/// Talks to free, key-less community ADS-B services:
/// - adsb.lol (live positions, ODbL)  https://api.adsb.lol
/// - adsbdb.com (routes and aircraft) https://api.adsbdb.com
actor FlightDataService {
    static let shared = FlightDataService()

    private let session: URLSession
    private let decoder = JSONDecoder()
    private let liveBase = URL(string: "https://api.adsb.lol/v2/")!
    private let dbBase = URL(string: "https://api.adsbdb.com/v0/")!
    private var routeCache: [String: FlightRoute?] = [:]
    private var aircraftCache: [String: AircraftInfo?] = [:]
    private var operatorForCallsign: [String: String] = [:]
    private var lastRegionalScan: [String: Date] = [:]
    /// Simple client-side pacing so bursts (many flights, regional scans) stay under the
    /// community API's rate limit.
    private var nextRequestAllowed = Date.distantPast
    private let minimumRequestSpacing: TimeInterval = 0.4

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.httpAdditionalHeaders = ["User-Agent": "SquawkBox/1.0 (iOS)"]
        session = URLSession(configuration: config)
    }

    // MARK: Query classification

    enum QueryKind: Equatable {
        case hex(String)
        case registration(String)
        case callsign(String)
    }

    static func classify(_ raw: String) -> QueryKind {
        let q = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased().replacingOccurrences(of: " ", with: "")
        if q.hasPrefix("~") { return .hex(String(q.dropFirst()).lowercased()) }
        if isHex(q) && q.range(of: "^[A-Z]{2,3}[0-9]+[A-Z]?$", options: .regularExpression) == nil {
            return .hex(q.lowercased())
        }
        if q.contains("-") || q.range(of: "^N[0-9][0-9A-Z]{0,4}$", options: .regularExpression) != nil {
            return .registration(q)
        }
        return .callsign(q)
    }

    static func isHex(_ q: String) -> Bool {
        q.range(of: "^[0-9A-F]{6}$", options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: Live state

    /// Regional airlines that fly under a mainline airline's flight numbers. Their aircraft
    /// broadcast the operator's own callsign (e.g. UA3575 is flown by Republic as RPA3575),
    /// so a search for the marketing callsign alone finds nothing.
    static let regionalOperators: [String: [String]] = [
        "UAL": ["SKW", "RPA", "ASH", "GJS", "UCA", "AWI"],          // United Express
        "AAL": ["ENY", "PDT", "JIA", "SKW", "RPA", "ASH"],          // American Eagle
        "DAL": ["EDV", "SKW", "RPA", "CPZ", "GJS"],                 // Delta Connection
        "ASA": ["QXE", "SKW"],                                      // Alaska / Horizon
        "ACA": ["JZA", "CJT", "PVL"],                               // Air Canada Express
        "WJA": ["WEN"],                                             // WestJet Encore
        "KLM": ["KLC"],                                             // KLM Cityhopper
        "DLH": ["CLH", "DLA"],                                      // Lufthansa CityLine / Air Dolomiti
        "BAW": ["CFE", "EFW"],                                      // BA CityFlyer / Euroflyer
        "AFR": ["HOP"],                                             // Air France HOP
        "SAS": ["SZS", "CLX"],                                      // SAS Connect / Link
        "QFA": ["QLK", "NWK"],                                      // QantasLink
        "ANA": ["AKX"],                                             // ANA Wings
        "JAL": ["JAC", "JLJ"],                                      // J-Air / JAC
    ]

    /// Live state for a query. `route` (when known) is used to reject aircraft that are
    /// nowhere near the flight, which matters when trying regional operators' callsigns.
    func liveState(for query: String, knownHex: String?, route: FlightRoute?) async throws -> AircraftState? {
        if let knownHex, let s = try await fetchStates(path: "hex/\(knownHex)").first { return s }
        switch Self.classify(query) {
        case .hex(let hex):
            return try await fetchStates(path: "hex/\(hex)").first
        case .registration(let reg):
            return try await fetchStates(path: "reg/\(reg)").first
        case .callsign(let cs):
            let marketed = (route?.callsignICAO ?? cs).uppercased()
            if operatorForCallsign[marketed] != nil {
                return try await regionalOperatorState(callsignICAO: marketed, route: route)
            }
            var candidates: [String] = []
            for c in [route?.callsignICAO, cs].compactMap({ $0 }) where !candidates.contains(c) { candidates.append(c) }
            for c in candidates {
                if let s = try await fetchStates(path: "callsign/\(c)").first { return s }
            }
            if let s = try await regionalOperatorState(callsignICAO: route?.callsignICAO ?? cs, route: route) {
                return s
            }
            // An ambiguous 6-character entry may be an ICAO hex address.
            if Self.isHex(cs) { return try await fetchStates(path: "hex/\(cs.lowercased())").first }
            return nil
        }
    }

    private func regionalOperatorState(callsignICAO: String, route: FlightRoute?) async throws -> AircraftState? {
        let upper = callsignICAO.uppercased()
        guard upper.count > 3 else { return nil }
        let airline = String(upper.prefix(3))
        let number = String(upper.dropFirst(3))
        guard let operators = Self.regionalOperators[airline], number.first?.isNumber == true else { return nil }

        // Remember which operator flies this number, and don't re-scan every partner on every
        // refresh: the community API rate-limits bursts of requests.
        if let known = operatorForCallsign[upper] {
            return try await fetchStates(path: "callsign/\(known)\(number)").first
        }
        if let last = lastRegionalScan[upper], Date.now.timeIntervalSince(last) < 60 { return nil }
        lastRegionalScan[upper] = .now

        var found: [(op: String, state: AircraftState)] = []
        for op in operators {
            let states = (try? await fetchStates(path: "callsign/\(op)\(number)")) ?? []
            found += states.map { (op, $0) }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard !found.isEmpty else { return nil }
        let pick: (op: String, state: AircraftState)?
        if let route {
            // The same number can be a different flight for the regional carrier, so only accept
            // an aircraft that is on (or at an airport of) the marketed route.
            pick = found
                .filter { Self.isPlausible($0.state, for: route) }
                .min { Self.offRouteNM($0.state, route) < Self.offRouteNM($1.state, route) }
        } else {
            pick = found.count == 1 ? found[0] : nil
        }
        if let pick { operatorForCallsign[upper] = pick.op }
        return pick?.state
    }


    /// Forget which regional operator was matched for a callsign (e.g. after the user fixes the route).
    func forgetOperator(for callsignICAO: String) {
        operatorForCallsign[callsignICAO.uppercased()] = nil
        lastRegionalScan[callsignICAO.uppercased()] = nil
    }

    static func isPlausible(_ state: AircraftState, for route: FlightRoute) -> Bool {
        guard let pos = state.position else { return false }
        let total = route.origin.location.distanceNM(to: route.destination.location)
        return offRouteNM(state, route) <= total * 0.25 + 100
            || pos.distanceNM(to: route.origin.location) < 15
            || pos.distanceNM(to: route.destination.location) < 15
    }

    /// Extra distance flown by going via the aircraft instead of directly.
    static func offRouteNM(_ state: AircraftState, _ route: FlightRoute) -> Double {
        guard let pos = state.position else { return .infinity }
        let o = route.origin.location, d = route.destination.location
        return o.distanceNM(to: pos) + pos.distanceNM(to: d) - o.distanceNM(to: d)
    }

    /// Exact lookups used when the airline schedule tells us the tail number / ATC callsign.
    func state(registration: String) async throws -> AircraftState? {
        try await fetchStates(path: "reg/\(registration.uppercased())").first
    }

    func state(callsign: String) async throws -> AircraftState? {
        try await fetchStates(path: "callsign/\(callsign.uppercased())").first
    }

    func aircraftNear(_ point: GeoPoint, radiusNM: Int = 40) async throws -> [AircraftState] {
        let r = min(max(radiusNM, 1), 250)
        let path = String(format: "point/%.4f/%.4f/%d", point.latitude, point.longitude, r)
        return try await fetchStates(path: path)
    }

    private func fetchStates(path: String) async throws -> [AircraftState] {
        let wait = nextRequestAllowed.timeIntervalSinceNow
        nextRequestAllowed = max(nextRequestAllowed, .now) + minimumRequestSpacing
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }

        let url = URL(string: path, relativeTo: liveBase)!
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            if http.statusCode == 429 {
                let retryAfter = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 10
                nextRequestAllowed = max(nextRequestAllowed, Date.now + retryAfter)
                throw FlightDataError.rateLimited
            }
            throw FlightDataError.badResponse(http.statusCode)
        }
        let decoded = try decoder.decode(ADSBLolResponse.self, from: data)
        let now = Date()
        return decoded.ac.map { $0.state(now: now) }
    }

    // MARK: Route & aircraft metadata

    func route(for callsign: String) async -> FlightRoute? {
        let key = callsign.uppercased()
        if let cached = routeCache[key] { return cached }
        let url = dbBase.appendingPathComponent("callsign").appendingPathComponent(key)
        var result: FlightRoute?
        if case let (data, _)? = try? await session.data(from: url),
           let decoded = try? decoder.decode(ADSBDBCallsignResponse.self, from: data) {
            result = decoded.response.flightroute.model
        }
        routeCache[key] = result
        return result
    }

    func aircraft(for hexOrRegistration: String) async -> AircraftInfo? {
        let key = hexOrRegistration.uppercased()
        if let cached = aircraftCache[key] { return cached }
        let url = dbBase.appendingPathComponent("aircraft").appendingPathComponent(key)
        var result: AircraftInfo?
        if case let (data, _)? = try? await session.data(from: url),
           let decoded = try? decoder.decode(ADSBDBAircraftResponse.self, from: data) {
            result = decoded.response.aircraft.model
        }
        aircraftCache[key] = result
        return result
    }
}

// MARK: - Wire formats

private struct ADSBLolResponse: Decodable {
    var ac: [ADSBLolAircraft]
}

private struct ADSBLolAircraft: Decodable {
    enum Altitude: Decodable {
        case feet(Int), ground
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let v = try? c.decode(Double.self) { self = .feet(Int(v)) } else { self = .ground }
        }
    }

    var hex: String
    var flight: String?
    var r: String?
    var t: String?
    var lat: Double?
    var lon: Double?
    var alt_baro: Altitude?
    var alt_geom: Double?
    var gs: Double?
    var track: Double?
    var true_heading: Double?
    var baro_rate: Double?
    var geom_rate: Double?
    var squawk: String?
    var emergency: String?
    var seen: Double?

    func state(now: Date) -> AircraftState {
        var altitude: Int?
        var ground = false
        switch alt_baro {
        case .feet(let f): altitude = f
        case .ground: ground = true; altitude = 0
        case nil: altitude = alt_geom.map { Int($0) }
        }
        let position = (lat != nil && lon != nil) ? GeoPoint(latitude: lat!, longitude: lon!) : nil
        let callsign = flight?.trimmingCharacters(in: .whitespaces)
        return AircraftState(
            hex: hex.lowercased(),
            callsign: (callsign?.isEmpty ?? true) ? nil : callsign,
            registration: r,
            typeCode: t,
            position: position,
            altitudeFeet: altitude,
            onGround: ground,
            groundSpeedKnots: gs,
            trackDegrees: track ?? true_heading,
            verticalRateFPM: (baro_rate ?? geom_rate).map { Int($0) },
            squawk: squawk,
            emergency: emergency,
            timestamp: now.addingTimeInterval(-(seen ?? 0))
        )
    }
}

private struct ADSBDBCallsignResponse: Decodable {
    struct Inner: Decodable { var flightroute: Route }
    struct Airline: Decodable { var name: String?; var callsign: String? }
    struct AirportDTO: Decodable {
        var icao_code: String
        var iata_code: String?
        var name: String
        var municipality: String?
        var country_name: String?
        var latitude: Double
        var longitude: Double
        var elevation: Int?
        var model: Airport {
            Airport(icao: icao_code, iata: iata_code, name: name, city: municipality, country: country_name,
                    latitude: latitude, longitude: longitude, elevationFeet: elevation)
        }
    }
    struct Route: Decodable {
        var callsign: String
        var callsign_icao: String?
        var callsign_iata: String?
        var airline: Airline?
        var origin: AirportDTO
        var destination: AirportDTO
        var model: FlightRoute {
            FlightRoute(callsignICAO: callsign_icao ?? callsign, callsignIATA: callsign_iata,
                        airlineName: airline?.name, airlineCallsign: airline?.callsign,
                        origin: origin.model, destination: destination.model)
        }
    }
    var response: Inner
}

private struct ADSBDBAircraftResponse: Decodable {
    struct Inner: Decodable { var aircraft: AircraftDTO }
    struct AircraftDTO: Decodable {
        var type: String?
        var icao_type: String?
        var manufacturer: String?
        var registration: String?
        var registered_owner: String?
        var url_photo: String?
        var url_photo_thumbnail: String?
        var model: AircraftInfo {
            AircraftInfo(registration: registration, typeName: type, icaoType: icao_type, manufacturer: manufacturer,
                         owner: registered_owner, photoURL: url_photo.flatMap(URL.init(string:)),
                         thumbnailURL: url_photo_thumbnail.flatMap(URL.init(string:)))
        }
    }
    var response: Inner
}
