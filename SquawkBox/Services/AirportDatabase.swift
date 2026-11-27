import Foundation

/// Bundled airport list (OurAirports, public domain): scheduled-service airports with an ICAO code.
final class AirportDatabase: @unchecked Sendable {
    static let shared = AirportDatabase()

    private lazy var airports: [Airport] = load()
    private lazy var byCode: [String: Airport] = {
        var map: [String: Airport] = [:]
        for a in airports {
            map[a.icao] = a
            if let iata = a.iata, map[iata] == nil { map[iata] = a }
        }
        return map
    }()
    private let lock = NSLock()

    /// Look up by IATA (YUL) or ICAO (CYUL) code.
    func airport(code: String) -> Airport? {
        let key = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !key.isEmpty else { return nil }
        lock.lock(); defer { lock.unlock() }
        return byCode[key]
    }

    /// Prefix / name search for the route editor.
    func search(_ text: String, limit: Int = 8) -> [Airport] {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard q.count >= 2 else { return [] }
        lock.lock(); defer { lock.unlock() }
        let exact = byCode[q].map { [$0] } ?? []
        let rest = airports.filter { a in
            a.icao != exact.first?.icao &&
            (a.icao.hasPrefix(q) || (a.iata?.hasPrefix(q) ?? false)
             || (q.count >= 3 && ((a.city?.uppercased().contains(q) ?? false) || a.name.uppercased().contains(q))))
        }
        return Array((exact + rest).prefix(limit))
    }

    private func load() -> [Airport] {
        struct File: Decodable { var airports: [[Value]] }
        enum Value: Decodable {
            case s(String), d(Double), null
            init(from decoder: Decoder) throws {
                let c = try decoder.singleValueContainer()
                if c.decodeNil() { self = .null }
                else if let d = try? c.decode(Double.self) { self = .d(d) }
                else { self = .s(try c.decode(String.self)) }
            }
            var string: String? { if case .s(let s) = self { s } else { nil } }
            var double: Double? { if case .d(let d) = self { d } else { nil } }
        }
        guard let url = Bundle.main.url(forResource: "airports", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.airports.compactMap { row in
            guard row.count >= 8, let icao = row[0].string, let name = row[2].string,
                  let lat = row[5].double, let lon = row[6].double else { return nil }
            return Airport(icao: icao, iata: row[1].string, name: name, city: row[3].string,
                           country: row[4].string, latitude: lat, longitude: lon,
                           elevationFeet: row[7].double.map { Int($0) })
        }
    }
}
