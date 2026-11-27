import Foundation

enum Formatters {
    static func altitude(_ feet: Int?) -> String {
        guard let feet else { return "—" }
        if feet <= 0 { return "Ground" }
        if feet >= 18_000 { return "FL\(String(format: "%03ld", (feet + 50) / 100))" }
        return "\(feet.formatted(.number.grouping(.automatic))) ft"
    }

    static func speed(_ knots: Double?) -> String {
        guard let knots else { return "—" }
        return "\(Int(knots.rounded())) kt"
    }

    static func heading(_ degrees: Double?) -> String {
        guard let degrees else { return "—" }
        return String(format: "%03ld°", ((Int(degrees.rounded()) % 360) + 360) % 360)
    }

    static func verticalRate(_ fpm: Int?) -> String {
        guard let fpm else { return "—" }
        if abs(fpm) < 100 { return "Level" }
        return "\(fpm > 0 ? "↑" : "↓") \(abs(fpm).formatted()) fpm"
    }

    static func distance(_ nm: Double) -> String {
        "\(Int(nm.rounded()).formatted()) NM"
    }

    static func ago(_ date: Date?) -> String {
        guard let date else { return "never" }
        let s = Int(Date.now.timeIntervalSince(date))
        if s < 5 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        return "\(s / 60)m ago"
    }
}
