import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    static let shared = AppSettings()

    var refreshInterval: Double { didSet { defaults.set(refreshInterval, forKey: "refreshInterval") } }
    var maxSimultaneousFeeds: Int { didSet { defaults.set(maxSimultaneousFeeds, forKey: "maxSimultaneousFeeds") } }
    var autoTuneByDefault: Bool { didSet { defaults.set(autoTuneByDefault, forKey: "autoTuneByDefault") } }
    var mixWithOtherAudio: Bool { didSet { defaults.set(mixWithOtherAudio, forKey: "mixWithOtherAudio") } }
    var showsTrail: Bool { didSet { defaults.set(showsTrail, forKey: "showsTrail") } }
    var showsPlannedRoute: Bool { didSet { defaults.set(showsPlannedRoute, forKey: "showsPlannedRoute") } }

    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "refreshInterval": 5.0,
            "maxSimultaneousFeeds": 3,
            "autoTuneByDefault": true,
            "mixWithOtherAudio": false,
            "showsTrail": true,
            "showsPlannedRoute": true,
        ])
        refreshInterval = defaults.double(forKey: "refreshInterval")
        maxSimultaneousFeeds = defaults.integer(forKey: "maxSimultaneousFeeds")
        autoTuneByDefault = defaults.bool(forKey: "autoTuneByDefault")
        mixWithOtherAudio = defaults.bool(forKey: "mixWithOtherAudio")
        showsTrail = defaults.bool(forKey: "showsTrail")
        showsPlannedRoute = defaults.bool(forKey: "showsPlannedRoute")
    }
}
