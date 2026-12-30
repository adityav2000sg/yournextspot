import CoreLocation
import MapKit
import SwiftUI

extension Locale {
    /// Their first language, for names asked of Apple. Left to itself, Apple answers in any language on the phone's list:
    /// with English first and Chinese second, Kuala Lumpur came back as 吉隆坡.
    static var theirs: Locale { preferredLanguages.first.map(Locale.init(identifier:)) ?? .current }
}

// MARK: - What the map is showing, by name
//
// Home and the full map say where you are by how far in you are: Worldwide, Americas, United States, then the country with
// its city (United States, New York), then the city with its neighbourhood (New York, Brooklyn).
// Plain words, nothing to tap: you get around by moving the map. The big names come from the outlines on the phone, so they
// change under your fingers and need no signal. A city or a neighbourhood is looked up once the map comes to rest.

enum MapLevel: Equatable {
    case world, continent(String), country(String), city, area

    /// How far off the camera is, in km, where each one ends. A phone shows about a quarter of that from side to side.
    static let areaTo = 45.0, cityTo = 350.0, wideCityTo = 1_400.0, countryTo = 18_500.0, continentTo = 26_000.0

    /// Where a screen a few hundred km wide is still a small corner of the country, so its name alone says too little: the city stays longer.
    static let wide: Set<String> = ["US", "CA", "BR", "AU", "CN", "IN", "RU", "MX", "AR", "ID", "KZ", "SA"]

    /// `seen` is the country under each of a few points on the screen, middle first, nil over water. A country names the map for
    /// as long as it fills most of the land in sight, so a big one keeps its name further out than a small one. `was` is held a
    /// little past each line, so a small pinch never flips it back and forth. Nil: only water, so the last name stays.
    static func of(km: Double, seen: [String?], was: MapLevel? = nil, continent: (String) -> String?) -> MapLevel? {
        func under(_ end: Double, _ held: Bool) -> Bool { km < end * (held ? 1.08 : 1) }
        let land = seen.compactMap { $0 }
        func most(_ all: [String]) -> (name: String, share: Double)? {
            var n: [String: Int] = [:]
            for a in all { n[a, default: 0] += 1 }
            // A tie goes to the one nearest the middle.
            guard let top = n.values.max(), let first = all.first(where: { n[$0] == top }) else { return nil }
            return (first, Double(top) / Double(all.count))
        }
        if under(areaTo, was == .area) { return .area }
        let isWide = most(land).map { wide.contains($0.name) && $0.share >= 0.6 } ?? false
        if under(isWide ? wideCityTo : cityTo, was == .area || was == .city) { return .city }
        var isFar = false
        if case .continent = was { isFar = true }
        if was == .world { isFar = true }
        if under(countryTo, !isFar && was != nil) {
            guard let c = most(land) else { return nil }
            if c.share >= (was == .country(c.name) ? 0.5 : 0.6) { return .country(c.name) }
        }
        if under(continentTo, was != .world && was != nil) {
            guard let c = most(land.compactMap(continent)) else { return nil }
            if c.share >= 0.6 { return .continent(c.name) }
        }
        return .world
    }

    /// The points looked at, as steps of half the screen's height: a band as wide as a phone and no taller, because a country
    /// fills the width long before the height.
    static let points: [(x: Double, y: Double)] = [(0, 0), (0.18, 0), (-0.18, 0), (0, 0.13), (0, -0.13), (0.18, 0.13), (-0.18, 0.13), (0.18, -0.13), (-0.18, -0.13), (0.34, 0), (-0.34, 0)]

    /// Where they are on the ground, for a camera this far off. It sees 30 degrees from top to bottom.
    static func spread(lat: Double, lng: Double, km: Double) -> [(lat: Double, lng: Double)] {
        let half = km * tan(15 * .pi / 180) / 111.2
        return points.map { p in
            let la = min(85, max(-85, lat + p.y * half)), lo = lng + p.x * half / max(0.2, cos(la * .pi / 180))
            return (la, lo > 180 ? lo - 360 : lo < -180 ? lo + 360 : lo)
        }
    }

    /// Its name in the app's language. Nil for a city or an area, which have to be looked up.
    func name(_ locale: Locale = .current) -> String? {
        switch self {
        case .world: String(localized: "Worldwide")
        case .continent(let c), .country(let c): locale.localizedString(forRegionCode: c).map { $0.prefix(1).uppercased(with: locale) + $0.dropFirst() }
        case .city, .area: nil
        }
    }
}

/// Which country a point is in, from the outlines on the phone.
struct Outlines: Sendable {
    private struct Shape: Sendable { let code: String; let ring: [Int]; let west, east, south, north: Int }
    private let shapes: [Shape]
    init(_ all: [String: [[Int]]]) {
        shapes = all.flatMap { code, rings in
            rings.compactMap { r in
                guard r.count >= 6 else { return nil }
                let x = stride(from: 0, to: r.count - 1, by: 2).map { r[$0] }, y = stride(from: 1, to: r.count, by: 2).map { r[$0] }
                return Shape(code: code, ring: r, west: x.min()!, east: x.max()!, south: y.min()!, north: y.max()!)
            }
        }
    }
    init(data: Data?) { self.init(data.flatMap { try? JSONDecoder().decode([String: [[Int]]].self, from: $0) } ?? [:]) }

    func country(lat: Double, lng: Double) -> String? {
        let x = lng * 1000, y = lat * 1000
        return shapes.first { s in
            guard x >= Double(s.west), x <= Double(s.east), y >= Double(s.south), y <= Double(s.north) else { return false }
            let r = s.ring, n = r.count / 2
            var hit = false, j = n - 1
            for i in 0..<n {
                let xi = Double(r[i * 2]), yi = Double(r[i * 2 + 1]), xj = Double(r[j * 2]), yj = Double(r[j * 2 + 1])
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { hit.toggle() }
                j = i
            }
            return hit
        }?.code
    }
    static func continent(_ country: String) -> String? { Locale.Region(country).continent?.identifier }
}

@MainActor
final class MapName: ObservableObject {
    @Published private(set) var name: String?
    private static let outlines = Task.detached(priority: .userInitiated) { Outlines(data: Bundle.main.url(forResource: "outlines", withExtension: "json").flatMap { try? Data(contentsOf: $0) }) }
    private typealias View = (at: CLLocationCoordinate2D, km: Double)
    private var level: MapLevel?
    private var latest: View?
    private var following: Task<Void, Never>?, looking: Task<Void, Never>?
    private var kept: [String: CLPlacemark] = [:]

    /// The map is moving. Said on every frame, so it only notes where, and answers a few times a second off the main thread.
    func moving(_ c: MapCamera) {
        looking?.cancel()
        latest = (c.centerCoordinate, c.distance / 1000)
        guard following == nil else { return }
        following = Task {
            while let v = latest {
                latest = nil
                // A city or an area waits for the map to stop: until then the name stays as it was.
                if let l = await Self.level(v, was: level) { level = l; if let n = l.name() { say(n) } }
                try? await Task.sleep(for: .milliseconds(120))
            }
            following = nil
        }
    }

    /// The map came to rest here.
    func rest(_ c: MapCamera) {
        moving(c)
        looking = Task {
            await following?.value
            let at = c.centerCoordinate, was = level
            // Nothing but water in sight: the sea's own name, so mid-ocean never says the city they came from.
            let isSea = await Self.level((at, c.distance / 1000), was: was) == nil
            guard !Task.isCancelled else { return }
            if isSea { await sea(at); return }
            guard let level, level == .city || level == .area else { return }
            // About a kilometre for a neighbourhood, five for a city: a nudge is the same place.
            let step = level == .area ? 100.0 : 20.0
            let key = "\(level == .area)|\((at.latitude * step).rounded())|\((at.longitude * step).rounded())"
            if let p = kept[key] { say(Self.words(p, level)); return }
            // Apple allows about one look-up a second: only where you stop.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let found = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: at.latitude, longitude: at.longitude),
                                                                       preferredLocale: .theirs).first
            guard !Task.isCancelled else { return }
            if let found, found.isoCountryCode != nil { kept[key] = found; say(Self.words(found, level)); return }
            // No signal: the country, which the phone knows by itself. Just off a coast: the last name stays.
            if let cc = await Self.outlines.value.country(lat: at.latitude, lng: at.longitude), !Task.isCancelled { say(MapLevel.country(cc).name()); return }
            guard !Task.isCancelled, level == .city else { return }
            await sea(at)
        }
    }

    /// Named by Apple, in their language. The Gulf has two names, so there the last one stays.
    private func sea(_ at: CLLocationCoordinate2D) async {
        guard !((23.5...30.5).contains(at.latitude) && (47.5...57).contains(at.longitude)) else { return }
        let key = "sea|\(at.latitude.rounded())|\(at.longitude.rounded())"
        if let p = kept[key] { say(p.ocean ?? p.inlandWater); return }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: at.latitude, longitude: at.longitude), preferredLocale: .theirs).first
        guard !Task.isCancelled, let p else { return }
        kept[key] = p; say(p.ocean ?? p.inlandWater)
    }

    private static func level(_ v: View, was: MapLevel?) async -> MapLevel? {
        let o = await outlines.value
        return await Task.detached(priority: .userInitiated) {
            MapLevel.of(km: v.km, seen: MapLevel.spread(lat: v.at.latitude, lng: v.at.longitude, km: v.km).map { o.country(lat: $0.lat, lng: $0.lng) }, was: was, continent: Outlines.continent)
        }.value
    }
    /// Only a new name is published, so a pinch inside one country draws nothing again.
    private func say(_ n: String?) { if let n, !n.isEmpty, n != name { name = n } }

    static func words(_ p: CLPlacemark, _ l: MapLevel) -> String? {
        let cc = p.isoCountryCode ?? "", at = p.location?.coordinate
        let city = Place.cityState(country: cc, lat: at?.latitude ?? 0, lng: at?.longitude ?? 0) ?? p.locality ?? p.subAdministrativeArea ?? p.administrativeArea ?? p.country
        let country = MapLevel.country(cc).name() ?? p.country
        guard l == .area else { return pair(country, city) }
        // As places are named everywhere else: "Dempsey", and never "Sector", which is all Apple has for most of Dubai: there the names people use stand in.
        let area = at.flatMap { Precinct.name(at: $0, street: nil) } ?? Place.cleanArea(p.subLocality, country: cc).map { $0 == "City of Westminster" ? "Westminster" : $0 } ?? at.flatMap { DubaiArea.name(at: $0) }
        return area.map { pair(city, $0) } ?? pair(country, city)
    }
    /// "New York, Brooklyn". One name when both are the same: Singapore is its own country.
    static func pair(_ around: String?, _ here: String?) -> String? {
        guard let here, !here.isEmpty else { return around }
        guard let around, !around.isEmpty, around.compare(here, options: [.caseInsensitive, .diacriticInsensitive]) != .orderedSame else { return here }
        return String(localized: "\(around), \(here)")
    }
}

/// Where Apple only has "Sector": the parts of Dubai everyone calls by name, well inside their edges. Between them it's just Dubai.
private enum DubaiArea {
    private static let all: [(name: String, lat: Double, lng: Double, radius: Double)] = [
        ("Downtown Dubai", 25.1950, 55.2755, 1000), ("Business Bay", 25.1845, 55.2650, 900), ("DIFC", 25.2115, 55.2800, 600),
        ("City Walk", 25.2075, 55.2625, 500), ("Al Satwa", 25.2215, 55.2745, 800), ("Jumeirah", 25.2090, 55.2440, 1300), ("Jumeirah", 25.1870, 55.2290, 1300),
        ("Umm Suqeim", 25.1560, 55.2060, 1300), ("Umm Suqeim", 25.1390, 55.1900, 900), ("Al Quoz", 25.1400, 55.2300, 1900),
        ("Al Barsha", 25.1080, 55.2010, 1500), ("Barsha Heights", 25.0975, 55.1765, 600), ("Al Sufouh", 25.1120, 55.1650, 800),
        ("Palm Jumeirah", 25.1180, 55.1350, 2200), ("Dubai Marina", 25.0800, 55.1410, 900), ("JBR", 25.0780, 55.1320, 500), ("JLT", 25.0700, 55.1430, 800),
        ("Jumeirah Village Circle", 25.0590, 55.2090, 1500), ("Dubai Hills", 25.1080, 55.2450, 1400),
        ("Deira", 25.2700, 55.3150, 1400), ("Bur Dubai", 25.2580, 55.2970, 900), ("Al Karama", 25.2460, 55.3030, 700), ("Oud Metha", 25.2370, 55.3110, 700),
        ("Al Jaddaf", 25.2200, 55.3300, 1000), ("Dubai Creek Harbour", 25.2020, 55.3480, 1100), ("Mirdif", 25.2190, 55.4190, 1600),
        ("Dubai Silicon Oasis", 25.1210, 55.3790, 1500), ("International City", 25.1650, 55.4090, 1200), ("Dubai Sports City", 25.0400, 55.2190, 1100), ("Motor City", 25.0460, 55.2400, 800),
    ]
    static func name(at c: CLLocationCoordinate2D) -> String? {
        guard (24.95...25.35).contains(c.latitude), (55.0...55.6).contains(c.longitude) else { return nil }
        let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
        // The one you're deepest inside of, by its own size.
        return all.map { ($0.name, here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) / $0.radius) }.filter { $0.1 <= 1 }.min { $0.1 < $1.1 }?.0
    }
}

/// The name on its own, so a new one draws these words again and never the map or its pins.
struct MapTitle: View {
    @ObservedObject var named: MapName
    /// Until the map has settled once.
    let before: String
    var body: some View {
        Text(named.name ?? before)
            .typo(.group).foregroundStyle(Ember.ink).lineLimit(3).minimumScaleFactor(0.6).multilineTextAlignment(.center)
            .contentTransition(.opacity).animation(Weight.fade, value: named.name)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("map.name")
    }
}

/// Over Home's map, top left: what the map under it is showing. Words only, nothing to tap: the map itself opens the full one.
struct HomePlaceName: View {
    @ObservedObject var named: MapName
    /// Until the map has settled once.
    let before: String
    var body: some View {
        Text(named.name ?? before)
            .typo(.group).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
            // Read over streets and other names: a soft edge of the page's own colour.
            .shadow(color: Theme.ground, radius: 3).shadow(color: Theme.ground, radius: 8)
            .frame(maxWidth: .infinity, minHeight: HomeHero.nameHeight, alignment: .leading)
            .contentTransition(.opacity).animation(Weight.fade, value: named.name)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("home.place")
            .allowsHitTesting(false)
    }
}
