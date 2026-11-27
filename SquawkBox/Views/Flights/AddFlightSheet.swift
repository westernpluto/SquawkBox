import SwiftUI

struct AddFlightSheet: View {
    @Environment(FlightTracker.self) private var tracker
    @Environment(LocationProvider.self) private var location
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var origin: Airport?
    @State private var destination: Airport?
    @State private var isAdding = false
    @State private var overhead: [AircraftState] = []
    @State private var loadingOverhead = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Flight number, registration or hex", text: $query)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit(add)
                } footer: {
                    Text("Examples: UA1, BAW117, DAL40, N12345, ~a1b2c3 (hex).")
                }

                Section {
                    AirportField(title: "From", airport: $origin)
                    AirportField(title: "To", airport: $destination)
                } header: {
                    Text("Route (optional)")
                } footer: {
                    Text("Enter the route from your airline's app so SquawkBox follows the right aircraft. Leave it blank to look it up automatically.")
                }

                Section {
                    if overhead.isEmpty {
                        Button {
                            loadingOverhead = true
                            location.request()
                        } label: {
                            HStack {
                                Label("Find Flights Overhead", systemImage: "location.viewfinder")
                                if loadingOverhead { Spacer(); ProgressView() }
                            }
                        }
                        if let error = location.errorText {
                            Text(error).font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        ForEach(overhead, id: \.hex) { ac in
                            Button {
                                Task {
                                    await tracker.track(query: ac.callsign ?? "~\(ac.hex)", knownHex: ac.hex)
                                    dismiss()
                                }
                            } label: {
                                HStack {
                                    VStack(alignment: .leading) {
                                        Text(ac.callsign ?? ac.registration ?? ac.hex.uppercased()).font(.headline)
                                        Text([ac.typeCode, ac.registration].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(Formatters.altitude(ac.altitudeFeet)).font(.callout.monospacedDigit())
                                }
                            }
                            .tint(.primary)
                        }
                    }
                } header: {
                    Text("Nearby")
                }
            }
            .navigationTitle("Track Flight")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .cancel) { dismiss() } label: {
                        Label("Close", systemImage: "xmark")
                    }
                }
                ToolbarItem(placement: .topBarPinnedTrailing) {
                    Button(action: add) {
                        if isAdding { ProgressView() } else { Label("Track", systemImage: "checkmark") }
                    }
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || isAdding)
                }
            }
            .onAppear { focused = true }
            .onChange(of: location.location) { _, newValue in
                guard let point = newValue else { return }
                Task {
                    let found = (try? await FlightDataService.shared.aircraftNear(point, radiusNM: 30)) ?? []
                    overhead = found.filter { $0.position != nil && !$0.onGround }
                        .sorted { ($0.position!.distanceNM(to: point)) < ($1.position!.distanceNM(to: point)) }
                    loadingOverhead = false
                }
            }
        }
    }

    private func add() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        isAdding = true
        Task {
            let both = origin != nil && destination != nil
            await tracker.track(query: q, origin: both ? origin : nil, destination: both ? destination : nil)
            isAdding = false
            dismiss()
        }
    }
}
