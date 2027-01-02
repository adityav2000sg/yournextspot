import SwiftUI
import MapKit

// MARK: - R4: the 60-second start. A grid of the city's well-known restaurants, cafés and bars: tap the ones you've
// been to, then one quick verdict each (or skip). From GET /starter (24 places); when that can't answer, the guide
// lists the app already loads; signed out, Apple Maps' own best-known spots in the city.

@MainActor
final class StarterModel: ObservableObject {
    struct Tile: Identifiable, Equatable {
        let place: Place
        let why: String?
        var id: String { place.id }
    }
    @Published private(set) var tiles: [Tile] = []
    @Published private(set) var loading = true
    @Published private(set) var city = ""
    /// The middle of that city: said and typed names look round here first.
    @Published private(set) var centre: CLLocationCoordinate2D?
    /// The city they picked themselves, over where the phone seems to be.
    private var chosen: HereCity?

    /// Another city's places.
    func change(to c: HereCity, _ store: Store) async {
        chosen = c; run += 1
        tiles = []; city = c.name; centre = c.centre
        await load(store)
    }
    private var run = 0

    /// Names only: each one is still looked up on Apple Maps, and any that has closed or isn't found is left out.
    private static let wellKnown: [String: String] = [
        "Dubai": "r:Arabian Tea House|c:% Arabica|b:Barasti|r:Ravi Restaurant|c:Nightjar Coffee|b:Lock Stock & Barrel|r:Zuma|c:RAW Coffee Company|r:Operation Falafel|c:Common Grounds|r:Orfali Bros|b:Mimi Kakushi|r:Bu Qtair|r:Pierchic|r:Al Ustad Special Kabab",
        "Singapore": "r:Burnt Ends|c:Tiong Bahru Bakery|b:Atlas|r:Jumbo Seafood|c:Common Man Coffee Roasters|b:Jigger & Pony|r:Candlenut|c:Chye Seng Huat Hardware|b:Smoke & Mirrors|c:PS.Cafe|r:Keng Eng Kee Seafood|b:28 HongKong Street|r:Lau Pa Sat|c:Ya Kun Kaya Toast|r:Maxwell Food Centre",
        "London": "r:Dishoom|c:Monmouth Coffee|b:Gordon's Wine Bar|r:Padella|c:Prufrock Coffee|b:Bar Termini|r:Flat Iron|c:The Breakfast Club|b:Nightjar|r:Kiln|c:E Pellicci|b:Swift|r:St. John|r:Bao|c:Ottolenghi",
        "New York": "r:Katz's Delicatessen|c:Devoción|b:Attaboy|r:Joe's Pizza|c:Levain Bakery|b:Please Don't Tell|r:Balthazar|c:Russ & Daughters|b:Westlight|r:Via Carota|c:Abraço|b:Death & Co|r:Los Tacos No. 1|r:Lucali",
    ]

    private struct Out: Decodable {
        struct Item: Decodable { let name: String; let kind: String?; let area: String?; let why: String? }
        let city: String?
        let places: [Item]
    }

    /// The city: where the phone already knows you are (never asks), else the one Home shows, else the time zone's.
    static func whereabouts(_ store: Store) async -> (name: String, centre: CLLocationCoordinate2D?) {
        if let here = Here.shared.last,
           let pm = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: here.latitude, longitude: here.longitude), preferredLocale: .theirs).first,
           let name = Place.cityState(country: pm.isoCountryCode ?? "", lat: here.latitude, lng: here.longitude) ?? pm.locality {
            return (name, here)
        }
        if !store.city.id.isEmpty, !store.city.name.isEmpty { return (store.city.name, store.city.center) }
        let zone = TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
        // India has one time zone, named after Kolkata: from Delhi or Mumbai it says nothing about the city. Better none than the wrong one.
        if ["Kolkata", "Calcutta"].contains(zone) { return ("", nil) }
        let centre = zone.isEmpty ? nil : try? await CLGeocoder().geocodeAddressString(zone).first?.location?.coordinate
        return (zone, centre)
    }

    func load(_ store: Store) async {
        guard tiles.isEmpty else { return }
        loading = true
        defer { loading = false }
        #if DEBUG
        if AppConfig.demo {
            var seen = Set<String>()
            let mine = store.visits.map(\.place).filter { seen.insert($0.id).inserted }
            city = mine.first?.city ?? "Singapore"
            centre = mine.first?.coordinate
            // Only the demo city's spots: the demo data has a London trip too.
            tiles = mine.filter { $0.city == city }.prefix(12).map { Tile(place: $0, why: nil) }
            return
        }
        #endif
        let me = run
        var at: (name: String, centre: CLLocationCoordinate2D?) = ("", nil)
        if let chosen { at = (chosen.name, chosen.centre) } else { at = await Self.whereabouts(store) }
        let (name, centre0) = at
        guard me == run else { return }   // they've picked another since
        city = name
        guard !name.isEmpty else { return }
        var centre = centre0
        if centre == nil { centre = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate }
        self.centre = centre
        let region = centre.map { MKCoordinateRegion(center: $0, latitudinalMeters: 25_000, longitudinalMeters: 25_000) }

        // 1. The server's starter grid.
        var query = ["city": name]
        if let c = centre { query["lat"] = String(format: "%.2f", c.latitude); query["lng"] = String(format: "%.2f", c.longitude) }
        if API.token != nil, let out: Out = try? await API.call("GET", "/starter", query: query, timeout: 12), !out.places.isEmpty {
            await resolve(out.places.map { ($0.name, $0.kind, $0.why) }, in: region, me)
        }
        // Signed out, as everyone is on the first open: ones most people there have been to, where we know the city.
        if tiles.isEmpty, let known = Self.wellKnown[name] {
            await resolve(known.split(separator: "|").map { row in
                let kind: Experience = row.hasPrefix("c:") ? .coffee : row.hasPrefix("b:") ? .bar : .restaurant
                return (String(row.dropFirst(2)), kind.rawValue, nil)
            }, in: region, me)
            guard me == run else { return }
        }
        // 2. The guide lists Recommend me already loads.
        if tiles.count < 8, !store.city.id.isEmpty, API.token != nil {
            await GuidePicks.shared.load(city: store.city, kinds: Experience.allCases)
            for e in Experience.allCases {
                for f in GuidePicks.shared.places(in: store.city, kind: e).prefix(8) where !tiles.contains(where: { $0.id == f.place.id }) {
                    tiles.append(Tile(place: f.place, why: f.line))
                }
            }
        }
        // 3. Signed out (or nothing else answered): Apple Maps' best-known restaurants, cafés and bars in the city.
        if tiles.count < 8, let region {
            for (q, cats) in [("restaurant", [MKPointOfInterestCategory.restaurant]), ("cafe", [.cafe, .bakery]), ("bar", [.nightlife, .brewery, .winery])] {
                let r = MKLocalSearch.Request()
                r.naturalLanguageQuery = q
                r.resultTypes = .pointOfInterest
                r.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
                r.region = region
                let items = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                guard me == run else { return }
                for m in items.prefix(8) where !Surprise.isJunk(m.name ?? "") {
                    let p = Place(item: m)
                    if !tiles.contains(where: { $0.id == p.id }) { tiles.append(Tile(place: p, why: nil)) }
                }
            }
        }
        tiles = Array(tiles.prefix(24))
    }

    /// Names to places on Apple Maps, four at a time, shown as they land.
    private func resolve(_ items: [(String, String?, String?)], in region: MKCoordinateRegion?, _ me: Int) async {
        for start in stride(from: 0, to: min(items.count, 24), by: 4) {
            let chunk = Array(items[start..<min(start + 4, items.count)])
            let found = await withTaskGroup(of: (Int, MKMapItem?, String?, String?).self) { g in
                for (i, it) in chunk.enumerated() { g.addTask { (i, await Self.find(it.0, in: region), it.1, it.2) } }
                var r: [(Int, MKMapItem?, String?, String?)] = []
                for await x in g { r.append(x) }
                return r.sorted { $0.0 < $1.0 }
            }
            guard me == run else { return }
            for (_, m, kind, why) in found {
                guard let m else { continue }
                var p = Place(item: m)
                p.name = LongNames.stretch(p.name, p.id)
                if let k = kind.flatMap(Experience.init(rawValue:)) { p.experience = k }
                if !tiles.contains(where: { $0.id == p.id }) { tiles.append(Tile(place: p, why: why)) }
            }
        }
    }

    private nonisolated static func find(_ name: String, in region: MKCoordinateRegion?) async -> MKMapItem? {
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = name
        r.resultTypes = .pointOfInterest
        if let region { r.region = region }
        let items = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
        return items.prefix(5).first { m in
            guard let n = m.name else { return false }
            return HistoryImport.similarity(name, n) >= 0.6 || HistoryImport.similarity(n, name) >= 0.6
        }
    }
}

/// One well-known spot to tap: its kind, its name, its area.
struct StarterTile: View {
    let place: Place
    let on: Bool
    var tap: () -> Void
    var body: some View {
        let p = place
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    ExperienceIcon(experience: p.experience, color: on ? .white : p.experience.color).frame(width: 20, height: 20)
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(on ? .white : Ember.ink3)
                }
                Spacer(minLength: 4)
                FullName(p.name).foregroundStyle(on ? .white : Ember.ink)
                Text((p.areaName ?? p.area).ifEmpty(loc(p.experience.single))).font(.footnote).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(on ? .white.opacity(0.85) : Ember.ink2)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)
                if on { KindLight(kind: p.experience).clipShape(shape) } else { shape.fill(Ember.ink.opacity(0.045)).overlay(shape.strokeBorder(Ember.line, lineWidth: 1)) }
            }
            .contentShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
        .buttonStyle(HeavyPressStyle())
        .accessibilityLabel("\(p.name), \(loc(p.experience.single))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}
