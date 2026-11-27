import Foundation
import CoreLocation

/// A simple codable coordinate (CLLocationCoordinate2D isn't Codable).
struct GeoPoint: Codable, Hashable, Sendable {
    var latitude: Double
    var longitude: Double

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ coordinate: CLLocationCoordinate2D) {
        self.latitude = coordinate.latitude
        self.longitude = coordinate.longitude
    }

    /// Great-circle distance in nautical miles.
    func distanceNM(to other: GeoPoint) -> Double {
        let r = 3440.065 // Earth radius in NM
        let φ1 = latitude * .pi / 180, φ2 = other.latitude * .pi / 180
        let dφ = (other.latitude - latitude) * .pi / 180
        let dλ = (other.longitude - longitude) * .pi / 180
        let a = sin(dφ / 2) * sin(dφ / 2) + cos(φ1) * cos(φ2) * sin(dλ / 2) * sin(dλ / 2)
        return 2 * r * atan2(sqrt(a), sqrt(1 - a))
    }

    /// Points along the great circle between two points (for drawing the planned route).
    func greatCircle(to other: GeoPoint, segments: Int = 64) -> [GeoPoint] {
        let φ1 = latitude * .pi / 180, λ1 = longitude * .pi / 180
        let φ2 = other.latitude * .pi / 180, λ2 = other.longitude * .pi / 180
        let d = 2 * asin(sqrt(pow(sin((φ2 - φ1) / 2), 2) + cos(φ1) * cos(φ2) * pow(sin((λ2 - λ1) / 2), 2)))
        guard d > 0 else { return [self, other] }
        return (0...segments).map { i in
            let f = Double(i) / Double(segments)
            let a = sin((1 - f) * d) / sin(d)
            let b = sin(f * d) / sin(d)
            let x = a * cos(φ1) * cos(λ1) + b * cos(φ2) * cos(λ2)
            let y = a * cos(φ1) * sin(λ1) + b * cos(φ2) * sin(λ2)
            let z = a * sin(φ1) + b * sin(φ2)
            return GeoPoint(latitude: atan2(z, sqrt(x * x + y * y)) * 180 / .pi,
                            longitude: atan2(y, x) * 180 / .pi)
        }
    }
}
