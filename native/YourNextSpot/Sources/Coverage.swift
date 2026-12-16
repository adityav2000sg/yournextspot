import SwiftUI
import CoreLocation

// MARK: - Where you are: Home is about the city you're standing in

/// The city the phone is in, city-level only: what Home's label and Showdown use.
struct HereCity: Codable, Equatable {
    let name: String
    /// ISO code ("SG").
    let country: String
    let lat: Double, lng: Double
    /// The US state in full ("Texas"), when there is one.
    var state: String? = nil
    private enum CodingKeys: String, CodingKey { case name, country, lat, lng }

    /// "Singapore", "Dubai"; a US city with its state, "Galveston, Texas".
    var label: String { state.map { $0 == name ? name : "\(name), \($0)" } ?? name }
    var centre: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) }

    init(name: String, country: String, lat: Double, lng: Double, state: String? = nil) {
        self.name = name; self.country = country; self.state = state
        // Two decimals is about a kilometre: the city, not the street.
        self.lat = (lat * 100).rounded() / 100; self.lng = (lng * 100).rounded() / 100
    }
    init?(_ m: CLPlacemark, at c: CLLocationCoordinate2D) {
        let cc = m.isoCountryCode ?? ""
        guard let name = Place.cityState(country: cc, lat: c.latitude, lng: c.longitude) ?? m.locality ?? m.subAdministrativeArea ?? m.administrativeArea, !name.isEmpty else { return nil }
        self.init(name: name, country: cc, lat: c.latitude, lng: c.longitude,
                  state: cc == "US" ? m.administrativeArea.map { Self.states[$0] ?? $0 } : nil)
    }

    private static let states: [String: String] = [
        "AL": "Alabama", "AK": "Alaska", "AZ": "Arizona", "AR": "Arkansas", "CA": "California", "CO": "Colorado", "CT": "Connecticut",
        "DE": "Delaware", "DC": "DC", "FL": "Florida", "GA": "Georgia", "HI": "Hawaii", "ID": "Idaho", "IL": "Illinois", "IN": "Indiana",
        "IA": "Iowa", "KS": "Kansas", "KY": "Kentucky", "LA": "Louisiana", "ME": "Maine", "MD": "Maryland", "MA": "Massachusetts",
        "MI": "Michigan", "MN": "Minnesota", "MS": "Mississippi", "MO": "Missouri", "MT": "Montana", "NE": "Nebraska", "NV": "Nevada",
        "NH": "New Hampshire", "NJ": "New Jersey", "NM": "New Mexico", "NY": "New York", "NC": "North Carolina", "ND": "North Dakota",
        "OH": "Ohio", "OK": "Oklahoma", "OR": "Oregon", "PA": "Pennsylvania", "PR": "Puerto Rico", "RI": "Rhode Island", "SC": "South Carolina",
        "SD": "South Dakota", "TN": "Tennessee", "TX": "Texas", "UT": "Utah", "VT": "Vermont", "VA": "Virginia", "WA": "Washington",
        "WV": "West Virginia", "WI": "Wisconsin", "WY": "Wyoming",
    ]
}

/// Which of your cities you're in right now. Home's lists follow it; the map still shows everywhere.
@MainActor
final class Whereabouts: ObservableObject {
    static let shared = Whereabouts()
    /// Nil until we have a fix. False when none of your spots is within 50 km.
    @Published private(set) var nearby: Bool?
    @Published private(set) var here: CLLocationCoordinate2D?
    /// The city you're standing in, yours or not.
    @Published private(set) var city: HereCity?
    /// The town you're in, when it isn't one of yours ("Vienna"), so Home can say so.
    var hereName: String? { nearby == false ? city?.name : nil }
    private var namedAt: CLLocation?

    /// The city the phone is in now. Looked up again only once you've moved a couple of kilometres.
    @discardableResult
    func current() async -> HereCity? {
        guard !AppConfig.demo, let c = await Here.shared.coordinate() else { return city }
        here = c
        let me = CLLocation(latitude: c.latitude, longitude: c.longitude)
        if city != nil, let namedAt, namedAt.distance(from: me) < 2000 { return city }
        if let m = try? await CLGeocoder().reverseGeocodeLocation(me).first, let found = HereCity(m, at: c) {
            city = found; namedAt = me
        } else if let namedAt, namedAt.distance(from: me) > 50_000 {
            city = nil   // moved a long way and can't name it yet: say nothing rather than the last city
        }
        return city
    }

    /// Switch Home to the city of yours you're in: the one whose spot is nearest you, within 50 km.
    /// Nothing that close: Home shows the nearest city you have spots in, and says so.
    func update(store: Store) async {
        guard !AppConfig.demo, let c = await Here.shared.coordinate() else { return }
        here = c
        let me = CLLocation(latitude: c.latitude, longitude: c.longitude)
        var best: (id: String, d: Double)?
        for p in store.visits.map(\.place) + store.wantToGo {
            let d = me.distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
            if d < (best?.d ?? .infinity) { best = (p.cityKey, d) }
        }
        if let best, store.cities.contains(where: { $0.id == best.id }) {
            nearby = best.d < 50_000
            if best.id != store.cityID { store.cityID = best.id }
        } else { nearby = nil }
        await current()
    }
}

/// Home's first line: where you are, big and plain. Your location when we have it; otherwise the city Home is showing.
struct CityLabel: View {
    /// It leads somewhere (trips): show a chevron.
    var opens = false
    @EnvironmentObject var store: Store
    @ObservedObject private var where_ = Whereabouts.shared
    var body: some View {
        let live = where_.city?.label ?? (AppConfig.demo ? store.city.name : nil)
        let name = live ?? (store.city.id.isEmpty ? nil : store.city.name)
        if let name {
            HStack(spacing: 10) {
                Image(systemName: live == nil ? "map.fill" : "location.fill").scaledFont(13, .bold, cap: 1.3).foregroundStyle(.white)
                    .frame(width: 28, height: 28).emberFill(Circle(), glow: false)
                Text(name).font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink)
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .contentTransition(.opacity)
                if opens { Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.3).foregroundStyle(Ember.ink2) }
            }
            .padding(.leading, 8).padding(.trailing, 18).frame(minHeight: 44)
            .glass(Capsule(), dark: false)
            .animation(.easeOut(duration: 0.25), value: name)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(live == nil ? "Showing \(name)" : "You're in \(name)")
            .accessibilityAddTraits(.isHeader)
        }
    }
}

/// Home, when you're somewhere none of your spots are: say so, and what we're showing instead.
struct AwayCard: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var where_ = Whereabouts.shared
    var onSearch: () -> Void
    var body: some View {
        if where_.nearby == false {
            HStack(spacing: 12) {
                Image(systemName: "location.slash.fill").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Theme.primaryText)
                    .frame(width: 38, height: 38).glass(Circle(), shadow: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(where_.hereName.map { "Nothing logged in \($0) yet" } ?? "Nothing logged around here yet").font(Typo.headline)
                    Text("Showing \(store.city.name), your nearest. Found somewhere good? Add it.").font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                Button(action: onSearch) {
                    Image(systemName: "plus").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                        .frame(width: 44, height: 44).emberFill(Circle())
                }
                .accessibilityLabel("Add a spot here")
            }
            .padding(12)
            .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
    }
}

// MARK: - Coverage: how much of each city (and country) you've eaten and drunk your way through

enum Coverage {
    /// "1.4%", "<0.1%" (never 0% when you've been somewhere), "12%" from 10% up.
    static func percent(_ spots: Int, of total: Int) -> String? {
        guard total > 0 else { return nil }
        let p = min(1, Double(spots) / Double(total)) * 100
        if spots > 0 && p < 0.1 { return "<0.1%" }
        return p < 10 ? p.formatted(.number.precision(.fractionLength(1))) + "%" : Int(p.rounded()).formatted() + "%"
    }

    struct CityRow: Identifiable {
        let city: City
        let spots: Int
        let byKind: [Experience: Int]
        let index: CityIndex?
        var id: String { city.id }
    }
    struct CountryRow: Identifiable {
        let code: String
        let flag: String
        let name: String
        let cities: [CityRow]
        var id: String { code }
        var spots: Int { cities.reduce(0) { $0 + $1.spots } }
    }

    @MainActor static func countries(_ store: Store) -> [CountryRow] {
        let rows: [CityRow] = store.cities.filter { !$0.id.isEmpty }.compactMap { c in
            let here = store.visits.filter { $0.place.cityKey == c.id }
            let spots = Set(here.map { Outlet.key($0.place) }).count
            guard spots > 0 else { return nil }
            var kinds: [Experience: Int] = [:]
            for e in Experience.allCases { kinds[e] = Set(here.filter { $0.place.experience == e }.map { Outlet.key($0.place) }).count }
            return CityRow(city: c, spots: spots, byKind: kinds, index: store.indexes[c.id])
        }
        let code: (CityRow) -> String = { r in
            store.visits.first { $0.place.cityKey == r.city.id && !$0.place.country.isEmpty }?.place.country.uppercased() ?? ""
        }
        return Dictionary(grouping: rows, by: code).map { k, v in
            CountryRow(code: k, flag: City.flag(k),
                       name: Locale.current.localizedString(forRegionCode: k) ?? (k.isEmpty ? String(localized: "Elsewhere") : k),
                       cities: v.sorted { $0.spots > $1.spots })
        }
        .sorted { $0.spots != $1.spots ? $0.spots > $1.spots : $0.name < $1.name }
    }
}

/// The words of a counted label ("12 spots" gives "spots"), for a number drawn big with its word underneath: the
/// translation picks the right plural from the whole phrase.
func countLabel(_ phrase: String) -> String { String(phrase.drop { !$0.isLetter }) }

/// The full breakdown: every country, its cities, and how much of each you've done, overall and by kind.
struct CoverageView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let countries = Coverage.countries(store)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 0) {
                    stat("\(store.spotCount)", countLabel(String(localized: "\(store.spotCount) spots overall")))
                    let cityCount = countries.flatMap(\.cities).count, countryCount = countries.filter { !$0.code.isEmpty }.count
                    stat("\(cityCount)", countLabel(String(localized: "\(cityCount) cities")))
                    stat("\(countryCount)", countLabel(String(localized: "\(countryCount) countries")))
                }
                .padding(.vertical, 14)
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))

                ForEach(countries) { c in
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text([c.flag, c.name].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.title)
                            Spacer()
                            Text("\(c.spots) spots").font(Typo.secondary).foregroundStyle(.secondary)
                        }
                        ForEach(c.cities) { r in cityCard(r) }
                    }
                }
            }
            .padding(16)
        }
        .background(Theme.ground)
        .navigationTitle("How much you've covered")
        .navigationBarTitleDisplayMode(.inline)
        .task { for r in countries.flatMap(\.cities) { await store.loadIndex(for: r.city) } }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(Typo.display(24)).foregroundStyle(Theme.ink)
            Text(l).font(Typo.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private func cityCard(_ r: Coverage.CityRow) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(loc(r.city.name)).font(Typo.headline)
                Spacer()
                if let i = r.index, let p = Coverage.percent(r.spots, of: i.total) {
                    Text(p).font(Typo.display(22)).foregroundStyle(Theme.primaryText)
                }
            }
            if let i = r.index, i.total > 0 {
                Text("\(r.spots) of \(i.total.formatted()) spots").font(Typo.caption).foregroundStyle(.secondary)
                GeometryReader { g in
                    Capsule().fill(Theme.ink.opacity(0.08)).overlay(alignment: .leading) {
                        Capsule().fill(Theme.primary).frame(width: g.size.width * min(1, Double(r.spots) / Double(i.total)))
                            .opacity(Double(r.spots) / Double(i.total) < 0.01 ? 0 : 1)   // under 1%: the numbers say it, not a sliver
                    }
                }
                .frame(height: 6)
                HStack(spacing: 8) {
                    ForEach(Experience.allCases) { e in
                        let n = r.byKind[e] ?? 0
                        VStack(alignment: .leading, spacing: 2) {
                            Text(e.name).font(Typo.caption).foregroundStyle(.secondary)
                            Text(Coverage.percent(n, of: i.count(e)) ?? "–").font(Typo.headline).foregroundStyle(n > 0 ? e.textColor : .secondary)
                            Text("\(n) of \(i.count(e).formatted())").font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            } else {
                Text(store.indexUnavailable.contains(r.city.id) ? "\(r.spots) spots." : "\(r.spots) spots. Counting the rest of \(loc(r.city.name))…")
                    .font(Typo.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}
