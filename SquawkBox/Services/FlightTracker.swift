import Foundation
import Observation

/// Owns the list of tracked flights, polls live positions and auto-tunes ATC.
@MainActor
@Observable
final class FlightTracker {
    private(set) var flights: [TrackedFlight] = []
    var selectedFlightID: UUID?
    private(set) var isRefreshing = false
    private(set) var lastRefresh: Date?

    @ObservationIgnored private let service = FlightDataService.shared
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private let storageKey = "trackedFlights.v1"
    @ObservationIgnored weak var audio: ATCAudioEngine?
    @ObservationIgnored weak var catalog: FeedCatalog?
    @ObservationIgnored private var lastPhase: [UUID: FlightPhase] = [:]

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let saved = try? JSONDecoder().decode([TrackedFlight].self, from: data) {
            flights = saved
        }
        selectedFlightID = flights.first?.id
    }

    var selectedFlight: TrackedFlight? {
        guard let selectedFlightID else { return nil }
        return flights.first { $0.id == selectedFlightID }
    }

    func flight(id: UUID) -> TrackedFlight? { flights.first { $0.id == id } }

    // MARK: Managing flights

    @discardableResult
    func track(query: String, knownHex: String? = nil, origin: Airport? = nil, destination: Airport? = nil) async -> TrackedFlight {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let existing = flights.first(where: { $0.query == trimmed || ($0.state?.hex != nil && $0.state?.hex == knownHex) }) {
            selectedFlightID = existing.id
            return existing
        }
        var flight = TrackedFlight(query: trimmed)
        flight.autoTuneATC = AppSettings.shared.autoTuneByDefault
        if let knownHex {
            flight.state = AircraftState(hex: knownHex, onGround: false, timestamp: .now)
        }
        flights.insert(flight, at: 0)
        selectedFlightID = flight.id
        persist()
        if let origin, let destination {
            await setRoute(origin: origin, destination: destination, for: flight.id)
        } else {
            await refresh(flightID: flight.id)
        }
        return self.flight(id: flight.id) ?? flight
    }

    /// Correct the route when the route database is wrong (e.g. UA3575 listed as ORD→PWM
    /// when today it flies ORD→YUL). The route is kept and used to verify the live aircraft.
    func setRoute(origin: Airport, destination: Airport, for flightID: UUID) async {
        guard let flight = flight(id: flightID) else { return }
        let callsign: String
        if let existing = flight.route?.callsignICAO {
            callsign = existing
        } else if case .callsign(let cs) = FlightDataService.classify(flight.query) {
            callsign = cs
        } else {
            callsign = flight.state?.callsign ?? flight.query
        }
        await service.forgetOperator(for: callsign)
        update(flightID) { f in
            f.route = FlightRoute(callsignICAO: callsign, callsignIATA: f.route?.callsignIATA,
                                  airlineName: f.route?.airlineName, airlineCallsign: f.route?.airlineCallsign,
                                  origin: origin, destination: destination)
            f.routeIsUserSet = true
            // Re-verify the aircraft against the corrected route.
            if let s = f.state, let r = f.route, !FlightDataService.isPlausible(s, for: r) {
                f.state = nil
                f.trail = []
            }
        }
        lastPhase[flightID] = nil
        persist()
        await refresh(flightID: flightID)
    }

    func remove(_ flightID: UUID) {
        flights.removeAll { $0.id == flightID }
        audio?.autoTune(flightID: flightID, to: [])
        lastPhase[flightID] = nil
        if selectedFlightID == flightID { selectedFlightID = flights.first?.id }
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        flights.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    func setAutoTune(_ enabled: Bool, for flightID: UUID) {
        update(flightID) { $0.autoTuneATC = enabled }
        if !enabled {
            // Keep playing what's on, but stop following the flight.
            audio?.channels.filter { $0.autoTunedFor == flightID }.forEach { $0.autoTunedFor = nil }
        }
        persist()
    }

    func removeLanded() {
        for flight in flights where flight.phase == .taxiIn { remove(flight.id) }
    }

    // MARK: Polling

    func startPolling() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refreshAll()
                let interval = AppSettings.shared.refreshInterval
                try? await Task.sleep(for: .seconds(max(interval, 2)))
            }
        }
    }

    func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    func refreshAll() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false; lastRefresh = .now }
        await withTaskGroup(of: Void.self) { group in
            for flight in flights {
                group.addTask { await self.refresh(flightID: flight.id) }
            }
        }
    }

    func refresh(flightID: UUID) async {
        guard let flight = flight(id: flightID) else { return }

        // 1. Route (once per callsign; never replace a route the user entered).
        var route = flight.route
        if route == nil, !flight.routeIsUserSet, case .callsign(let cs) = FlightDataService.classify(flight.query) {
            route = await service.route(for: cs)
        }

        // 2. Live position.
        var state: AircraftState?
        var errorText: String?
        do {
            state = try await service.liveState(for: flight.query, knownHex: flight.state?.hex, route: route)
        } catch FlightDataError.rateLimited {
            // Keep the last known position; the next refresh will catch up.
            state = flight.state?.position != nil ? flight.state : nil
        } catch {
            errorText = error.localizedDescription
        }

        // A route the user entered is authoritative: ignore any aircraft that isn't on it.
        if flight.routeIsUserSet, let r = route, let s = state, s.position != nil,
           !FlightDataService.isPlausible(s, for: r) {
            await service.forgetOperator(for: r.callsignICAO)
            state = nil
            errorText = "No aircraft on \(r.origin.shortCode) → \(r.destination.shortCode) is broadcasting this flight number yet."
        }

        // 3. Route from the live callsign when the user searched by registration / hex.
        if route == nil, !flight.routeIsUserSet, let cs = state?.callsign {
            route = await service.route(for: cs)
        }

        // 4. Aircraft details (once).
        var aircraft = flight.aircraft
        if aircraft == nil, let key = state?.hex ?? state?.registration {
            aircraft = await service.aircraft(for: key)
        }

        let resolvedRoute = route
        let resolvedAircraft = aircraft
        let clearPosition = flight.routeIsUserSet && state == nil && errorText != nil
        update(flightID) { f in
            f.route = resolvedRoute
            if clearPosition { f.state = nil; f.trail = [] }
            f.aircraft = resolvedAircraft
            f.lastError = errorText
            if let state {
                f.state = state
                if let p = state.position, AppSettings.shared.showsTrail, f.trail.last != p {
                    f.trail.append(p)
                    if f.trail.count > 2_000 { f.trail.removeFirst(f.trail.count - 2_000) }
                }
            } else if errorText == nil, f.state?.position != nil,
                      let ts = f.state?.timestamp, Date.now.timeIntervalSince(ts) > 600 {
                // Aircraft stopped broadcasting for 10 minutes (landed and shut down, or out of coverage).
                f.state = nil
            }
        }

        // 5. Discover feeds for the airports involved.
        if let catalog, let r = resolvedRoute {
            if catalog.feeds(atAirport: r.origin.icao).isEmpty, catalog.discovered[r.origin.icao] == nil {
                await catalog.discover(airport: r.origin)
            }
            if catalog.feeds(atAirport: r.destination.icao).isEmpty, catalog.discovered[r.destination.icao] == nil {
                await catalog.discover(airport: r.destination)
            }
        }

        applyAutoTune(flightID: flightID, force: false)
        persist()
    }

    /// Start listening to the ATC that is most likely talking to this flight.
    func listen(to flightID: UUID) {
        update(flightID) { $0.autoTuneATC = true }
        applyAutoTune(flightID: flightID, force: true)
        persist()
    }

    func isFollowingOnRadio(_ flightID: UUID) -> Bool {
        audio?.channels.contains { $0.autoTunedFor == flightID } ?? false
    }

    /// Re-tunes when the phase of flight changes, but only for flights the user is already
    /// following on the radio (or when forced by the user).
    private func applyAutoTune(flightID: UUID, force: Bool) {
        guard let flight = flight(id: flightID), flight.autoTuneATC, let audio, let catalog else { return }
        let phase = flight.phase
        let changed = lastPhase[flightID] != phase
        lastPhase[flightID] = phase
        guard force || (changed && isFollowingOnRadio(flightID)) else { return }
        let limit = max(1, min(2, AppSettings.shared.maxSimultaneousFeeds))
        let picks = FeedMatcher.recommendations(for: flight, catalog: catalog).prefix(limit).map(\.feed)
        audio.autoTune(flightID: flightID, to: Array(picks))
    }

    // MARK: Helpers

    private func update(_ id: UUID, _ change: (inout TrackedFlight) -> Void) {
        guard let index = flights.firstIndex(where: { $0.id == id }) else { return }
        change(&flights[index])
    }

    private func persist() {
        var copy = flights
        for i in copy.indices { copy[i].trail = Array(copy[i].trail.suffix(500)) }
        if let data = try? JSONEncoder().encode(copy) {
            UserDefaults.standard.set(data, forKey: storageKey)
        }
    }
}
