import SwiftUI

struct FlightDetailView: View {
    var flight: TrackedFlight

    @Environment(FlightTracker.self) private var tracker
    @Environment(FeedCatalog.self) private var catalog
    @Environment(ATCAudioEngine.self) private var audio

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let state = flight.state, state.isEmergencySquawk {
                        EmergencyBanner(state: state)
                    }
                    RouteCard(flight: flight)
                    TelemetryGrid(flight: flight, width: proxy.size.width)
                    ATCSection(flight: flight)
                    if let aircraft = flight.aircraft {
                        AircraftCard(aircraft: aircraft, typeCode: flight.state?.typeCode)
                    }
                    footer
                }
                .padding()
                .frame(maxWidth: 760)
                .frame(maxWidth: .infinity)
            }
        }
        .refreshable { await tracker.refresh(flightID: flight.id) }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let error = flight.lastError {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Text("Position \(Formatters.ago(flight.state?.timestamp)) · Data: adsb.lol (ODbL), adsbdb.com · Audio: LiveATC.net")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

struct EmergencyBanner: View {
    var state: AircraftState
    var body: some View {
        Label {
            VStack(alignment: .leading) {
                Text("Squawk \(state.squawk ?? "—")").font(.headline)
                Text(state.squawkMeaning ?? "Emergency").font(.subheadline)
            }
        } icon: {
            Image(systemName: "exclamationmark.octagon.fill")
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(.red.gradient, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

struct RouteCard: View {
    var flight: TrackedFlight
    @State private var editingRoute = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(flight.phase.title, systemImage: flight.phase.systemImage)
                    .font(.subheadline.bold())
                    .foregroundStyle(Color.squawkAmber)
                Spacer()
                if let airline = flight.route?.airlineName {
                    Text(airline).font(.subheadline).foregroundStyle(.secondary)
                }
                Button {
                    editingRoute = true
                } label: {
                    Label(flight.route == nil ? "Set Route" : "Fix Route", systemImage: "pencil")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(flight.route == nil ? "Set route" : "Fix route")
            }
            if flight.routeIsUserSet {
                Label("Route set by you", systemImage: "person.fill.checkmark")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let route = flight.route {
                HStack(alignment: .top) {
                    airport(route.origin, alignment: .leading)
                    Spacer()
                    Image(systemName: "airplane").font(.title2).foregroundStyle(.secondary).padding(.top, 6)
                    Spacer()
                    airport(route.destination, alignment: .trailing)
                }
                if let operating = flight.operatingCallsign {
                    Label("Operated as \(operating)\(flight.state?.registration.map { " · \($0)" } ?? "")",
                          systemImage: "person.badge.shield.checkmark")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if flight.routeLooksStale {
                    Label("This route may be out of date: the aircraft is far from it. ATC suggestions use its position instead.",
                          systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if let progress = flight.progress {
                    ProgressView(value: progress)
                        .tint(Color.squawkAmber)
                    if let pos = flight.state?.position {
                        Text("\(Formatters.distance(pos.distanceNM(to: route.destination.location))) to go")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else {
                Text(flight.state == nil
                     ? "Looking for \(flight.query)… It will appear once it's broadcasting ADS-B."
                     : "No route on file for this callsign.")
                    .foregroundStyle(.secondary)
            }
            if !flight.routeIsUserSet {
                Button("Route wrong? Set it from your airline's app") { editingRoute = true }
                    .font(.caption)
                    .buttonStyle(.borderless)
            }
        }
        .sheet(isPresented: $editingRoute) {
            EditRouteSheet(flightID: flight.id)
                .presentationDetents([.medium, .large])
                .presentationPlacement(.leading)
        }
        .padding()
        .background(.background.secondary, in: .rect(cornerRadius: 20))
    }

    private func airport(_ airport: Airport, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(airport.shortCode).font(.system(.largeTitle, design: .rounded).bold())
            Text(airport.city ?? airport.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

struct TelemetryGrid: View {
    var flight: TrackedFlight
    var width: CGFloat

    var body: some View {
        let s = flight.state
        let items: [(String, String, String)] = [
            ("Altitude", Formatters.altitude(s?.altitudeFeet), "arrow.up.and.down"),
            ("Speed", Formatters.speed(s?.groundSpeedKnots), "speedometer"),
            ("Heading", Formatters.heading(s?.trackDegrees), "safari"),
            ("Vertical", Formatters.verticalRate(s?.verticalRateFPM), "chart.line.uptrend.xyaxis"),
            ("Squawk", s?.squawk ?? "—", "number"),
            ("Aircraft", s?.typeCode ?? flight.aircraft?.icaoType ?? "—", "airplane"),
        ]
        // Even column counts split cleanly across the fold.
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12),
                            count: max(2, min(evenColumnCount(for: width - 32, minimumColumnWidth: 130), 6)))
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Label(item.0, systemImage: item.2).font(.caption).foregroundStyle(.secondary)
                    Text(item.1).font(.title3.monospacedDigit().bold()).lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(.background.secondary, in: .rect(cornerRadius: 14))
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct ATCSection: View {
    var flight: TrackedFlight

    @Environment(FlightTracker.self) private var tracker
    @Environment(FeedCatalog.self) private var catalog
    @Environment(ATCAudioEngine.self) private var audio
    @State private var showingAllFeeds = false

    var body: some View {
        let recs = FeedMatcher.recommendations(for: flight, catalog: catalog)
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Air Traffic Control").font(.title3.bold())
                Spacer()
                if isProbing { ProgressView().controlSize(.small) }
            }

            Button {
                if tracker.isFollowingOnRadio(flight.id) {
                    audio.autoTune(flightID: flight.id, to: [])
                } else {
                    tracker.listen(to: flight.id)
                }
            } label: {
                Label(tracker.isFollowingOnRadio(flight.id) ? "Stop Following on Radio" : "Listen to This Flight",
                      systemImage: tracker.isFollowingOnRadio(flight.id) ? "stop.fill" : "headphones")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .disabled(recs.isEmpty && !tracker.isFollowingOnRadio(flight.id))

            Toggle(isOn: Binding(get: { flight.autoTuneATC },
                                 set: { tracker.setAutoTune($0, for: flight.id) })) {
                VStack(alignment: .leading) {
                    Text("Auto-tune by phase of flight")
                    Text("Switches from Ground → Tower → Departure → Center → Approach as the flight progresses.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            if recs.isEmpty {
                Text(isProbing ? "Searching for ATC feeds…" : "No ATC feeds found for this flight's airports yet. Add one in Radio → Add Feed.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(recs.prefix(6)) { rec in
                        FeedRow(feed: rec.feed, detail: rec.reason)
                    }
                }
            }

            if let route = flight.route {
                DisclosureGroup("All feeds at \(route.origin.shortCode) & \(route.destination.shortCode)", isExpanded: $showingAllFeeds) {
                    VStack(spacing: 8) {
                        ForEach(catalog.feeds(atAirport: route.origin.icao) + catalog.feeds(atAirport: route.destination.icao)) { feed in
                            FeedRow(feed: feed, detail: feed.airportICAO ?? "")
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    private var isProbing: Bool {
        guard let r = flight.route else { return false }
        return catalog.probing.contains(r.origin.icao) || catalog.probing.contains(r.destination.icao)
    }
}

struct AircraftCard: View {
    var aircraft: AircraftInfo
    var typeCode: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let url = aircraft.photoURL ?? aircraft.thumbnailURL {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                        // Hero image extends under a vertical bar on iPhone Duo.
                        .backgroundExtensionEffect()
                } placeholder: {
                    Rectangle().fill(.quaternary)
                }
                .frame(height: 180)
                .clipped()
            }
            VStack(alignment: .leading, spacing: 4) {
                Text([aircraft.manufacturer, aircraft.typeName].compactMap { $0 }.joined(separator: " "))
                    .font(.headline)
                if let reg = aircraft.registration {
                    Text("Registration \(reg)").font(.subheadline)
                }
                if let owner = aircraft.owner {
                    Text(owner).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .clipShape(.rect(cornerRadius: 20))
    }
}
