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
// Home and the full map say where you are: the place, and what it's in beside it, always that way round. "Al Wasl, Dubai",
// then "Dubai, United Arab Emirates", "United Arab Emirates", "Middle East", "Asia", "Worldwide". Plain words, nothing to tap.
// Which one it is comes from what fills the screen (MapSense), on the phone, so it changes under your fingers and needs no
// signal. Only a neighbourhood, or a town too small to be on the phone, is looked up, once the map comes to rest (MapArea).

struct MapWords: Equatable {
    let title: String
    var under: String?
    var said: String { under.map { String(localized: "\(title), \($0)") } ?? title }

    init?(_ title: String?, in under: String? = nil) {
        guard let title, !title.isEmpty else { return nil }
        self.title = title
        // One name when both are the same: Singapore is its own country.
        self.under = under.flatMap { $0.isEmpty || $0.compare(title, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame ? nil : $0 }
    }

    init?(_ s: MapSpot) {
        switch s {
        case .world: self.init(String(localized: "Worldwide"))
        case .region(let r): self.init(Self.region(r))
        case .regions(let a, let b): self.init(Self.region(a).flatMap { a in Self.region(b).map { String(localized: "\(a) and \($0)") } })
        case .country(let c): self.init(Self.country(c))
        case .city(let t): self.init(Self.city(t), in: Self.country(t.country))
        case .near(let t): guard let t else { return nil }; self.init(.city(t))
        }
    }
    private static func region(_ r: String) -> String? { r == "ME" ? String(localized: "Middle East") : capital(Locale.current.localizedString(forRegionCode: r)) }
    static func country(_ c: String) -> String? { Place.cityStates[c].map(locCity) ?? capital(Locale.current.localizedString(forRegionCode: c)) }
    /// Our own word for it where we have one, as on the rest of the app: "Nova York" in Brazil, "Nova Iorque" in Portugal.
    static func city(_ t: Town) -> String {
        if let state = Place.cityStates[t.country] { return locCity(state) }
        let ours = locCity(t.names[0])
        return ours != t.names[0] ? ours : t.name(Bundle.main.preferredLocalizations.first ?? "en")
    }
    private static func capital(_ s: String?) -> String? { s.map { $0.prefix(1).uppercased() + $0.dropFirst() } }
}

@MainActor
final class MapName: ObservableObject {
    @Published private(set) var name: MapWords?
    private static func file(_ n: String) -> Data? { Bundle.main.url(forResource: n, withExtension: "json").flatMap { try? Data(contentsOf: $0) } }
    private static let sense = Task.detached(priority: .userInitiated) {
        MapSense(outlines: Outlines(data: await file("outlines")), towns: Town.read(await file("map-towns")), shapes: CityShape.read(await file("city-outlines") ?? Data()))
    }
    private var spot: MapSpot?
    private var latest: MapView2D?
    /// Width over height of the screen, from when the map was last straight.
    private var shape = 0.46
    private var following: Task<Void, Never>?, looking: Task<Void, Never>?
    private var seas: [String: CLPlacemark] = [:]

    /// The map is moving. Said on every frame, so it only notes where, and answers a few times a second off the main thread.
    func moving(_ c: MapCameraUpdateContext, lower: Double = 0) {
        looking?.cancel()
        latest = view(c, lower)
        guard following == nil else { return }
        following = Task {
            while let v = latest {
                latest = nil
                if let s = await Self.spot(v, was: spot) {
                    // Close in, the neighbourhood waits for the map to stop. Until then: the city, unless its name is there already.
                    var stays = false
                    if case .near(let t) = s { stays = t == nil || t.map(MapWords.city) == name?.title || t.map(MapWords.city) == name?.under }
                    spot = s
                    if !stays { say(MapWords(s)) }
                }
                try? await Task.sleep(for: .milliseconds(120))
            }
            following = nil
        }
    }

    /// The map came to rest here.
    /// `lower`: how far under the middle of the map the middle of its clear part is, as a share of its height. Home's top is under the
    /// title and the filters, and close in that's another neighbourhood.
    func rest(_ c: MapCameraUpdateContext, lower: Double = 0) {
        moving(c, lower: lower)
        let v = view(c, lower), at = CLLocationCoordinate2D(latitude: v.lat, longitude: v.lng)
        looking = Task {
            await following?.value
            guard !Task.isCancelled else { return }
            let here = await Self.spot(v, was: spot)
            guard !Task.isCancelled else { return }
            // Nothing but water in sight: the sea's own name, so mid-ocean never says the city they came from.
            guard let here else { await sea(at); return }
            guard case .near(let town) = here else { return }
            // Apple allows about one look-up a second: only where you stop.
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let found = await MapArea.look(at: at)
            guard !Task.isCancelled else { return }
            let cc = await Self.sense.value.outlines.country(lat: at.latitude, lng: at.longitude) ?? town?.country
            guard !Task.isCancelled else { return }
            if found == nil, town == nil, cc == nil { await sea(at); return }
            let country = cc.flatMap(MapWords.country), city = found?.city ?? town.map(MapWords.city)
            // A neighbourhood in its city; no neighbourhood, or one called the same: the city in its country.
            if let n = MapWords(found?.area, in: city), n.under != nil { say(n) } else { say(MapWords(city ?? found?.area, in: country) ?? MapWords(country)) }
        }
    }

    private func view(_ c: MapCameraUpdateContext, _ lower: Double) -> MapView2D {
        var v = view(c)
        if lower != 0 { let d = v.dot(0, -2 * lower); v.lat = d.lat; v.lng = d.lng }
        return v
    }

    /// The screen in kilometres. A turned map is given as the box round it, so the screen is worked back out of that. A leaning one
    /// is given as far as its horizon, and from far out the earth is a ball: there it's how far off the camera is, which sees
    /// 30 degrees from top to bottom.
    private func view(_ c: MapCameraUpdateContext) -> MapView2D {
        guard c.camera.pitch < 3, c.camera.distance < 3_000_000 else {
            let tall = 2 * tan(15 * Double.pi / 180) * c.camera.distance / 1000
            return MapView2D(lat: c.camera.centerCoordinate.latitude, lng: c.camera.centerCoordinate.longitude, width: tall * shape, height: tall, heading: c.camera.heading)
        }
        let at = c.camera.centerCoordinate, km = MKMetersPerMapPointAtLatitude(at.latitude) / 1000
        let w = c.rect.width * km, h = c.rect.height * km, a = c.camera.heading * .pi / 180
        let s = abs(sin(a)), k = abs(cos(a))
        if s < 0.02 { if h > 0, w > 0 { shape = min(2.5, max(0.3, w / h)) }; return MapView2D(lat: at.latitude, lng: at.longitude, width: w, height: h) }
        let tall = h / (shape * s + k)
        return MapView2D(lat: at.latitude, lng: at.longitude, width: tall * shape, height: tall, heading: c.camera.heading)
    }

    /// Named by Apple, in their language. The Gulf has two names, so there the last one stays.
    private func sea(_ at: CLLocationCoordinate2D) async {
        guard !((23.5...30.5).contains(at.latitude) && (47.5...57).contains(at.longitude)) else { return }
        let key = "\(at.latitude.rounded())|\(at.longitude.rounded())"
        if let p = seas[key] { say(MapWords(p.ocean ?? p.inlandWater)); return }
        try? await Task.sleep(for: .milliseconds(180))
        guard !Task.isCancelled else { return }
        let p = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: at.latitude, longitude: at.longitude), preferredLocale: .theirs).first
        guard !Task.isCancelled, let p else { return }
        seas[key] = p; say(MapWords(p.ocean ?? p.inlandWater))
    }

    private static func spot(_ v: MapView2D, was: MapSpot?) async -> MapSpot? {
        let s = await sense.value
        return await Task.detached(priority: .userInitiated) { s.spot(v, was: was) }.value
    }
    /// Only a new name is published, so a pinch inside one country draws nothing again.
    private func say(_ n: MapWords?) { if let n, n != name { name = n } }
}

/// The name over a map: a title, never a control. Plain words on the page's own colour (`MapHead`), the place first and what it's in
/// smaller on the same line, or under it when there's no room. No glass, plate or outline: those are for what you can tap.
/// Observed in here, so a new name draws these words again and never the map or its pins.
struct MapTitle: View {
    @ObservedObject var named: MapName
    /// Until the map has settled once.
    let before: String
    /// Home: a page's title, from the left. The full map: between its two buttons.
    var page = false
    var body: some View {
        if let n = named.name ?? MapWords(before) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) { title(n); under(n) }.fixedSize()
                VStack(alignment: page ? .leading : .center, spacing: 0) { title(n).minimumScaleFactor(0.7); under(n).minimumScaleFactor(0.87) }
            }
            .lineLimit(1)
            .contentTransition(.opacity).animation(Weight.fade, value: n)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(n.said).accessibilityAddTraits([.isHeader, .isStaticText]).accessibilityIdentifier(page ? "home.place" : "map.name")
        }
    }
    private func title(_ n: MapWords) -> some View { Text(n.title).typo(page ? .title : .group).foregroundStyle(Ember.ink) }
    @ViewBuilder private func under(_ n: MapWords) -> some View {
        if let u = n.under { Text(u).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
    }
}

/// The page's own colour over the top of a map, solid behind the status bar and the title and gone by the buttons under them, from
/// side to side: the title sits on the page, and the map comes out from under it.
struct MapHead: View {
    /// Down to the foot of the title.
    let solid: CGFloat
    private static let melt: CGFloat = 44
    var body: some View {
        VStack(spacing: 0) {
            Theme.ground.frame(height: solid)
            LinearGradient(colors: [Theme.ground, Theme.ground.opacity(0.72), Theme.ground.opacity(0)], startPoint: .top, endPoint: .bottom).frame(height: Self.melt)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
