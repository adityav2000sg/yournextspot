import SwiftUI
import MapKit

// MARK: - What the map is showing, by name
//
// The full map says where you are by how far in you are: World, Asia, United Arab Emirates, Dubai, Dubai Marina.
// Plain words, nothing to tap: you get around by moving the map.

@MainActor
final class MapName: ObservableObject {
    @Published private(set) var name: String?

    enum Level: Int { case world, continent, country, city, area }
    /// How much of the ground is on screen, side to side, in metres.
    static func across(_ r: MKCoordinateRegion) -> Double {
        min(r.span.longitudeDelta, 360) * 111_320 * max(0.05, cos(r.center.latitude * .pi / 180))
    }
    /// The widest each level goes, the far one first.
    private static let widest: [(Level, Double)] = [(.continent, 9_000_000), (.country, 4_200_000), (.city, 120_000), (.area, 7_000)]
    /// A little past the line before it changes, so a small pinch never flips it back and forth.
    static func level(_ metres: Double, was: Level?) -> Level {
        func at(_ m: Double) -> Level { widest.last { m <= $0.1 }?.0 ?? .world }
        let now = at(metres)
        guard let was, was != now else { return now }
        return at(metres * 1.12) == was || at(metres / 1.12) == was ? was : now
    }

    private var level: Level?
    private var spot: CLPlacemark?
    private var kept: [String: CLPlacemark] = [:]
    private var looking: Task<Void, Never>?

    /// The map came to rest here.
    func rest(_ r: MKCoordinateRegion) {
        let metres = Self.across(r), l = Self.level(metres, was: level)
        level = l
        looking?.cancel()
        if l == .world { name = String(localized: "World"); return }
        // A nudge is the same place: one look-up for each tenth of a screen or so.
        let step = max(metres / 111_320 / 8, 0.002), c = r.center
        let key = "\(l.rawValue)|\((c.latitude / step).rounded())|\((c.longitude / step).rounded())|\(Int(log2(step)))"
        if let p = kept[key] { spot = p; say(p, l); return }
        looking = Task {
            // Apple allows about one look-up a second: only where you stop.
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            let found = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: c.latitude, longitude: c.longitude),
                                                                       preferredLocale: Locale.preferredLanguages.first.map(Locale.init(identifier:))).first
            guard !Task.isCancelled else { return }
            // Out at sea, or no signal: the last place it knew, at this level.
            if let found, found.isoCountryCode != nil { kept[key] = found; spot = found }
            if let spot { say(spot, l) }
        }
    }

    private func say(_ p: CLPlacemark, _ l: Level) {
        if let n = Self.words(p, l), n != name { name = n }
    }

    static func words(_ p: CLPlacemark, _ l: Level) -> String? {
        let cc = p.isoCountryCode ?? "", country = p.country ?? Locale.current.localizedString(forRegionCode: cc)
        let at = p.location?.coordinate
        let city = Place.cityState(country: cc, lat: at?.latitude ?? 0, lng: at?.longitude ?? 0) ?? p.locality ?? p.subAdministrativeArea ?? p.administrativeArea ?? country
        switch l {
        case .world: return String(localized: "World")
        case .continent: return Locale.Region(cc).continent.flatMap { Locale.current.localizedString(forRegionCode: $0.identifier) } ?? country
        case .country: return country
        case .city: return city
        case .area: return p.subLocality ?? city
        }
    }
}
