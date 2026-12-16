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

    private struct Out: Decodable {
        struct Item: Decodable { let name: String; let kind: String?; let area: String?; let why: String? }
        let city: String?
        let places: [Item]
    }

    /// The city: where the phone already knows you are (never asks), else the one Home shows, else the time zone's.
    private func whereabouts(_ store: Store) async -> (name: String, centre: CLLocationCoordinate2D?) {
        if let here = Here.shared.last,
           let pm = try? await CLGeocoder().reverseGeocodeLocation(CLLocation(latitude: here.latitude, longitude: here.longitude)).first,
           let name = Place.cityState(country: pm.isoCountryCode ?? "", lat: here.latitude, lng: here.longitude) ?? pm.locality {
            return (name, here)
        }
        if !store.city.id.isEmpty, !store.city.name.isEmpty { return (store.city.name, store.city.center) }
        let zone = TimeZone.current.identifier.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? ""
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
            // Only the demo city's spots: the demo data has a London trip too.
            tiles = mine.filter { $0.city == city }.prefix(12).map { Tile(place: $0, why: nil) }
            return
        }
        #endif
        let (name, centre0) = await whereabouts(store)
        city = name
        guard !name.isEmpty else { return }
        var centre = centre0
        if centre == nil { centre = try? await CLGeocoder().geocodeAddressString(name).first?.location?.coordinate }
        let region = centre.map { MKCoordinateRegion(center: $0, latitudinalMeters: 25_000, longitudinalMeters: 25_000) }

        // 1. The server's starter grid.
        var query = ["city": name]
        if let c = centre { query["lat"] = String(format: "%.2f", c.latitude); query["lng"] = String(format: "%.2f", c.longitude) }
        if API.token != nil, let out: Out = try? await API.call("GET", "/starter", query: query, timeout: 12), !out.places.isEmpty {
            await resolve(out.places.map { ($0.name, $0.kind, $0.why) }, in: region)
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
                for m in items.prefix(8) where !Surprise.isJunk(m.name ?? "") {
                    let p = Place(item: m)
                    if !tiles.contains(where: { $0.id == p.id }) { tiles.append(Tile(place: p, why: nil)) }
                }
            }
        }
        tiles = Array(tiles.prefix(24))
    }

    /// Names to places on Apple Maps, four at a time, shown as they land.
    private func resolve(_ items: [(String, String?, String?)], in region: MKCoordinateRegion?) async {
        for start in stride(from: 0, to: min(items.count, 24), by: 4) {
            let chunk = Array(items[start..<min(start + 4, items.count)])
            let found = await withTaskGroup(of: (Int, MKMapItem?, String?, String?).self) { g in
                for (i, it) in chunk.enumerated() { g.addTask { (i, await Self.find(it.0, in: region), it.1, it.2) } }
                var r: [(Int, MKMapItem?, String?, String?)] = []
                for await x in g { r.append(x) }
                return r.sorted { $0.0 < $1.0 }
            }
            for (_, m, kind, why) in found {
                guard let m else { continue }
                var p = Place(item: m)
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

/// The grid, then the quick verdict pass. `done` gets the spots you've been to with any verdicts you gave; an empty
/// answer means skipped.
struct StarterFlow: View {
    var done: (_ been: [Place], _ verdicts: [String: Rating]) -> Void
    @EnvironmentObject var store: Store
    @StateObject private var model = StarterModel()
    @State private var picked: [Place] = []
    @State private var rating = false
    @State private var at = 0
    @State private var verdicts: [String: Rating] = [:]

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Two tiles across on a phone, three in the wider iPad column.
    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 10), count: Pad.isPad && sizeClass == .regular ? 3 : 2)
    }

    var body: some View {
        Group {
            if rating, picked.indices.contains(at) { pass(picked[at]).id(at).transition(.opacity) } else { grid.transition(.opacity) }
        }
        .animation(.easeInOut(duration: 0.3), value: rating)
        .animation(.easeInOut(duration: 0.3), value: at)
        .task { await model.load(store) }
    }

    // MARK: The grid

    private var grid: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("A head start").kicker()
                        Text(model.city.isEmpty ? "Been to any of these?" : "Been to any of these in \(model.city)?")
                            .font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        Text("Tap the ones you've been to. A minute here and your map has something on it.")
                            .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    if model.tiles.isEmpty {
                        if model.loading {
                            ProgressView().tint(Ember.ink).frame(maxWidth: .infinity, minHeight: 160)
                        } else {
                            Text("Couldn't find this city's spots just now. Skip ahead and add your own.")
                                .font(Typo.body).foregroundStyle(Ember.ink2).padding(.horizontal, 4)
                        }
                    } else {
                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(model.tiles) { t in tile(t).transition(.opacity) }
                        }
                        .animation(.easeOut(duration: 0.25), value: model.tiles)
                        .sensoryFeedback(.selection, trigger: picked.count)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            VStack(spacing: 4) {
                if picked.isEmpty {
                    Text("Pick one to start").font(Typo.headline).frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(Ember.ink3).glass(Capsule(), shadow: false)
                        .accessibilityAddTraits(.isButton).accessibilityHint("Tap a spot you've been to first")
                } else {
                    EmberButton(title: String(localized: "I've been to \(picked.count)")) { at = 0; rating = true }
                }
                TextLink(title: String(localized: "Skip for now")) { done([], [:]) }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
    }

    private func tile(_ t: StarterModel.Tile) -> some View {
        let on = picked.contains(t.place)
        let p = t.place
        return Button {
            if on { picked.removeAll { $0 == p } } else { picked.append(p) }
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Image(systemName: p.experience.icon).font(.subheadline.weight(.semibold))
                        .foregroundStyle(on ? .white : p.experience.textColor)
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3)
                        .foregroundStyle(on ? .white : Ember.ink3)
                }
                Spacer(minLength: 4)
                Text(p.name).font(.headline).foregroundStyle(on ? .white : Ember.ink).lineLimit(2)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Text((p.areaName ?? p.area).ifEmpty(loc(p.experience.single))).font(.caption).lineLimit(1)
                    .foregroundStyle(on ? .white.opacity(0.85) : Ember.ink2)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
                if on { EmberFill(shape: shape, glow: false) } else { shape.fill(Ember.ink.opacity(0.045)).overlay(shape.strokeBorder(Ember.line, lineWidth: 1)) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(HeavyPressStyle())
        .accessibilityLabel("\(p.name), \(loc(p.experience.single))")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: The quick pass: one spot a screen, the five verdicts

    private func pass(_ p: Place) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(at + 1) of \(picked.count)").kicker()
                Text(p.name).font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink).lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
                Text("How was it?").font(Typo.body).foregroundStyle(Ember.ink2)
            }
            .padding(.horizontal, 4)
            .padding(.top, 20)
            Spacer(minLength: 24)
            VerdictButtons(picked: verdicts[p.id]) { r in
                verdicts[p.id] = r
                Task { try? await Task.sleep(for: .milliseconds(350)); advance() }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: verdicts[p.id])
            Spacer(minLength: 24)
            TextLink(title: at == picked.count - 1 ? String(localized: "Skip and finish") : String(localized: "Skip this one")) { advance() }
                .frame(maxWidth: .infinity, minHeight: 44)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, Theme.margin)
    }

    private func advance() {
        if at < picked.count - 1 { at += 1 } else { done(picked, verdicts) }
    }
}
