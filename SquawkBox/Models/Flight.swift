import Foundation

/// An airport as returned by the route database.
struct Airport: Codable, Hashable, Sendable {
    var icao: String
    var iata: String?
    var name: String
    var city: String?
    var country: String?
    var latitude: Double
    var longitude: Double
    var elevationFeet: Int?

    var location: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }
    var shortCode: String { iata ?? icao }
}

/// The scheduled route for a callsign.
struct FlightRoute: Codable, Hashable, Sendable {
    var callsignICAO: String
    var callsignIATA: String?
    var airlineName: String?
    var airlineCallsign: String?
    var origin: Airport
    var destination: Airport
}

/// Static aircraft information (type, owner, photo).
struct AircraftInfo: Codable, Hashable, Sendable {
    var registration: String?
    var typeName: String?
    var icaoType: String?
    var manufacturer: String?
    var owner: String?
    var photoURL: URL?
    var thumbnailURL: URL?
}

/// A live ADS-B state vector.
struct AircraftState: Codable, Hashable, Sendable {
    var hex: String
    var callsign: String?
    var registration: String?
    var typeCode: String?
    var position: GeoPoint?
    var altitudeFeet: Int?
    var onGround: Bool
    var groundSpeedKnots: Double?
    var trackDegrees: Double?
    var verticalRateFPM: Int?
    var squawk: String?
    var emergency: String?
    var timestamp: Date

    var isEmergencySquawk: Bool {
        ["7500", "7600", "7700"].contains(squawk ?? "") || (emergency.map { $0 != "none" } ?? false)
    }

    var squawkMeaning: String? {
        switch squawk {
        case "7500": "Unlawful interference"
        case "7600": "Radio failure"
        case "7700": "General emergency"
        default: emergency.flatMap { $0 == "none" ? nil : $0.capitalized }
        }
    }
}

/// Coarse phase of flight used to pick the ATC facilities that are talking to the aircraft.
enum FlightPhase: String, Codable, Sendable, CaseIterable {
    case unknown, notAirborne, taxiOut, departure, cruise, arrival, final, taxiIn

    var title: String {
        switch self {
        case .unknown: "Unknown"
        case .notAirborne: "Not airborne"
        case .taxiOut: "Taxiing out"
        case .departure: "Departing"
        case .cruise: "En route"
        case .arrival: "Arriving"
        case .final: "On final"
        case .taxiIn: "Landed"
        }
    }

    var systemImage: String {
        switch self {
        case .unknown, .notAirborne: "airplane.circle"
        case .taxiOut, .taxiIn: "road.lanes"
        case .departure: "airplane.departure"
        case .cruise: "airplane"
        case .arrival, .final: "airplane.arrival"
        }
    }
}

/// A flight the user is tracking.
struct TrackedFlight: Codable, Identifiable, Hashable, Sendable {
    var id = UUID()
    /// What the user typed: a flight number (UA1 / UAL1), registration or ICAO hex.
    var query: String
    var addedAt = Date()
    var route: FlightRoute?
    var aircraft: AircraftInfo?
    var state: AircraftState?
    var trail: [GeoPoint] = []
    var autoTuneATC = true
    var lastError: String?
    /// True when the user entered the route themselves (the route database can be stale).
    var routeIsUserSet = false
    /// Airline schedule (FlightAware), when an API key is configured.
    var schedule: FlightSchedule?

    /// The route comes from the airline schedule or the user, so it can be trusted.
    var routeIsVerified: Bool { routeIsUserSet || schedule != nil }

    enum CodingKeys: String, CodingKey {
        case id, query, addedAt, route, aircraft, state, trail, autoTuneATC, lastError, routeIsUserSet, schedule
    }

    init(query: String) { self.query = query }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        query = try c.decode(String.self, forKey: .query)
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? .now
        route = try c.decodeIfPresent(FlightRoute.self, forKey: .route)
        aircraft = try c.decodeIfPresent(AircraftInfo.self, forKey: .aircraft)
        state = try c.decodeIfPresent(AircraftState.self, forKey: .state)
        trail = try c.decodeIfPresent([GeoPoint].self, forKey: .trail) ?? []
        autoTuneATC = try c.decodeIfPresent(Bool.self, forKey: .autoTuneATC) ?? true
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
        routeIsUserSet = try c.decodeIfPresent(Bool.self, forKey: .routeIsUserSet) ?? false
        schedule = try c.decodeIfPresent(FlightSchedule.self, forKey: .schedule)
    }

    var displayName: String {
        route?.callsignIATA ?? state?.callsign ?? route?.callsignICAO ?? query.uppercased()
    }

    var subtitle: String {
        if let route { return "\(route.origin.shortCode) → \(route.destination.shortCode)" }
        if let reg = state?.registration ?? aircraft?.registration { return reg }
        return "Route unknown"
    }

    var phase: FlightPhase { FlightPhaseEstimator.phase(for: self) }

    /// The route, unless the aircraft is nowhere near it. Route databases are crowd-sourced
    /// and a callsign is sometimes reused, so a stale route must not drive ATC choices.
    var plausibleRoute: FlightRoute? {
        guard let route else { return nil }
        if routeIsVerified { return route }
        guard let pos = state?.position else { return route }
        let o = route.origin.location, d = route.destination.location
        let total = o.distanceNM(to: d)
        let viaAircraft = o.distanceNM(to: pos) + pos.distanceNM(to: d)
        return viaAircraft <= total * 1.25 + 100 ? route : nil
    }

    var routeLooksStale: Bool { route != nil && plausibleRoute == nil }

    /// The callsign the aircraft actually broadcasts, when it differs from the flight number
    /// (regional partners such as Republic flying "UA3575" as "RPA3575").
    var operatingCallsign: String? {
        guard let live = state?.callsign?.uppercased(), let marketed = route?.callsignICAO.uppercased(),
              live != marketed else { return nil }
        return live
    }

    /// 0...1 progress along the great-circle route.
    var progress: Double? {
        guard let route = plausibleRoute, let pos = state?.position else { return nil }
        let total = route.origin.location.distanceNM(to: route.destination.location)
        guard total > 1 else { return nil }
        let remaining = pos.distanceNM(to: route.destination.location)
        return min(max(1 - remaining / total, 0), 1)
    }

    static func == (lhs: TrackedFlight, rhs: TrackedFlight) -> Bool {
        lhs.id == rhs.id && lhs.state == rhs.state && lhs.route == rhs.route
            && lhs.autoTuneATC == rhs.autoTuneATC && lhs.aircraft == rhs.aircraft && lhs.lastError == rhs.lastError
            && lhs.routeIsUserSet == rhs.routeIsUserSet && lhs.schedule == rhs.schedule
    }

    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum FlightPhaseEstimator {
    static func phase(for flight: TrackedFlight) -> FlightPhase {
        guard let state = flight.state else { return .notAirborne }
        guard let pos = state.position else { return .unknown }
        let alt = state.altitudeFeet ?? 0
        let vs = state.verticalRateFPM ?? 0
        guard let route = flight.plausibleRoute else {
            if state.onGround { return .taxiOut }
            if vs > 500 && alt < 18_000 { return .departure }
            if vs < -500 && alt < 18_000 { return .arrival }
            return .cruise
        }
        let dOrigin = pos.distanceNM(to: route.origin.location)
        let dDest = pos.distanceNM(to: route.destination.location)

        if state.onGround || alt < 100 {
            return dDest < dOrigin ? .taxiIn : .taxiOut
        }
        if dDest < 12 && alt < 4_000 { return .final }
        if dDest < 150 && dDest < dOrigin && vs < 500 && (vs < -300 || alt < 12_000) { return .arrival }
        if dOrigin < 80 && alt < 18_000 { return .departure }
        if vs > 500 && alt < 18_000 { return .departure }
        return .cruise
    }
}
