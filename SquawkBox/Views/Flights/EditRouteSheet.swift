import SwiftUI

/// Lets the user correct a flight's route when the route database is wrong.
struct EditRouteSheet: View {
    var flightID: UUID

    @Environment(FlightTracker.self) private var tracker
    @Environment(\.dismiss) private var dismiss
    @State private var origin: Airport?
    @State private var destination: Airport?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AirportField(title: "From", airport: $origin)
                    AirportField(title: "To", airport: $destination)
                } footer: {
                    Text("Use the route shown in your airline's app. The free route database is crowd-sourced and can be out of date, especially for regional flights. SquawkBox keeps your route and only shows a live aircraft that is actually flying it.")
                }
            }
            .navigationTitle("Fix Route")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: { Label("Close", systemImage: "xmark") }
                }
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Button {
                        guard let origin, let destination else { return }
                        saving = true
                        Task {
                            await tracker.setRoute(origin: origin, destination: destination, for: flightID)
                            saving = false
                            dismiss()
                        }
                    } label: {
                        if saving { ProgressView() } else { Label("Save", systemImage: "checkmark") }
                    }
                    .disabled(origin == nil || destination == nil || origin == destination || saving)
                }
            }
            .onAppear {
                let route = tracker.flight(id: flightID)?.route
                origin = origin ?? route?.origin
                destination = destination ?? route?.destination
            }
        }
    }
}

/// A text field that resolves an airport code (ORD, YUL, CYUL) or name.
struct AirportField: View {
    var title: String
    @Binding var airport: Airport?
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).foregroundStyle(.secondary).frame(width: 48, alignment: .leading)
                TextField("Airport code or city", text: $text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($focused)
                    .onChange(of: text) { _, newValue in
                        if let exact = AirportDatabase.shared.airport(code: newValue), newValue.count >= 3 {
                            airport = exact
                        } else if airport.map({ $0.iata != newValue.uppercased() && $0.icao != newValue.uppercased() }) ?? false {
                            airport = nil
                        }
                    }
                if airport != nil {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        .accessibilityLabel("Airport found")
                }
            }
            if let airport {
                Text("\(airport.name)\(airport.city.map { ", \($0)" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
            } else if focused {
                ForEach(AirportDatabase.shared.search(text), id: \.icao) { match in
                    Button {
                        airport = match
                        text = match.iata ?? match.icao
                        focused = false
                    } label: {
                        Text("\(match.shortCode) · \(match.name)").font(.caption).lineLimit(1)
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .onAppear { if text.isEmpty, let airport { text = airport.iata ?? airport.icao } }
        .onChange(of: airport) { _, newValue in
            if let a = newValue, !focused { text = a.iata ?? a.icao }
        }
    }
}
