import SwiftUI
import MapKit

/// Apple's own food and drink spots on Chili's maps, so any place you can see when you zoom in can be tapped and logged,
/// whatever alphabet its name is in.
@MainActor
enum MapSpots {
    /// Zoomed in to a few streets (about 3 km top to bottom). Further out it's only Chili's pins.
    static func level(_ r: MKCoordinateRegion) -> Level {
        r.span.latitudeDelta < 0.0009 ? .closest : r.span.latitudeDelta < 0.03 ? .close : .far
    }
    enum Level { case far, close, closest }

    /// Food and drink has the map to itself until you're down to a street corner: further out, shops and hotels would push
    /// cafés' names off it (seven of them on one square in Naples).
    /// Right up close there's room for everything, so nothing Apple has is held back: a café it files as a shop, a hotel
    /// or nothing at all shows as well. Only what is never somewhere to eat or drink stays out.
    /// `drawn`: Chili's own pins stand for the food and drink here, so Apple's would show each place twice.
    static func points(_ level: Level, _ kind: Experience?, drawn: Bool = false) -> PointOfInterestCategories {
        if drawn { return level == .closest && kind == nil ? .excluding(PlaceSearch.neverFood + food) : .excludingAll }
        return switch level {
        case .far: .excludingAll
        case .close: shown(kind)
        case .closest: kind == nil ? .excluding(PlaceSearch.neverFood) : shown(kind)
        }
    }

    /// Where Apple's map leaves out the places its own search has. Seoul's is all but empty: 28 places to eat within
    /// 150 m, one label or none.
    static func unlabelled(_ c: CLLocationCoordinate2D) -> Bool {
        (33.0...38.6).contains(c.latitude) && (124.5...131.0).contains(c.longitude) && !(c.latitude < 34.8 && c.longitude > 129.1)
    }

    private static let food: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife, .foodMarket]
    /// Food markets too: Apple files some cafés there.
    static func shown(_ kind: Experience?) -> PointOfInterestCategories {
        switch kind {
        case nil: .including([.restaurant, .cafe, .bakery, .brewery, .winery, .distillery, .nightlife, .foodMarket])
        case .restaurant: .including([.restaurant, .foodMarket])
        case .coffee: .including([.cafe, .bakery, .foodMarket])
        case .bar: .including([.nightlife, .brewery, .winery, .distillery])
        }
    }

    /// The place behind a tapped label: your own copy when you have it, else Apple's entry.
    static func place(_ f: MapFeature, store: Store) async -> Place? {
        guard f.kind == .pointOfInterest else { return nil }
        if let item = try? await MKMapItemRequest(feature: f).mapItem {
            return store.places.first { SearchAddView.isSame($0, item) } ?? Place(item: item)
        }
        // Offline or refused: the label still knows its name, kind and spot.
        guard let name = f.title, !name.isEmpty else { return nil }
        let item = MKMapItem(placemark: MKPlacemark(coordinate: f.coordinate))
        item.name = name
        item.pointOfInterestCategory = f.pointOfInterestCategory
        return store.places.first { SearchAddView.isSame($0, item) } ?? Place(item: item)
    }
}

/// One of Chili's own pins, as the map's selection. The map takes the tap, not the pin: a button or a gesture on a pin
/// keeps the finger to itself, and a pinch that starts on one did nothing.
enum MapPick: Hashable {
    case place(Place)
    case street(Place)
    case zoom(lat: Double, lng: Double, span: Double)

    static func zoom(_ r: MKCoordinateRegion) -> MapPick { .zoom(lat: r.center.latitude, lng: r.center.longitude, span: r.span.latitudeDelta) }
    /// Where a numbered circle goes.
    var region: MKCoordinateRegion? {
        guard case .zoom(let lat, let lng, let span) = self else { return nil }
        return .init(center: .init(latitude: lat, longitude: lng), span: .init(latitudeDelta: span, longitudeDelta: span))
    }
}

extension View {
    /// What VoiceOver reads and does on a pin. It adds no touch of its own.
    func pinVoice(_ label: String, _ act: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityAddTraits(.isButton).accessibilityAction { act() }
    }
}

/// Chili's own marks for the places Apple has but doesn't write on its map, so that zooming in finds them there too,
/// whatever alphabet their name is in.
@MainActor
final class StreetPins: ObservableObject {
    struct Mark: Identifiable {
        let place: Place
        let at: CLLocationCoordinate2D
        var id: String { place.id }
    }

    @Published private var places: [Place] = []
    /// Chili's pins are up, close in: Apple's own can step aside.
    @Published private(set) var drawn = false
    /// Where the word searches have been: a small move needn't ask again.
    private static var asked: [(at: CLLocation, radius: Double)] = []
    private var region = MKCoordinateRegion()
    private var task: Task<Void, Never>?

    /// The map in squares of about 440 m, each asked for once: Apple's answer is cut short, so one wide question leaves
    /// whole streets out.
    private static var squares: [String: [Place]] = [:]
    /// What the word searches added, by the square it's in.
    private static var extras: [String: [Place]] = [:]
    private static func square(_ p: Place) -> String { "\(Int((p.lat / high).rounded(.down))),\(Int((p.lng / wide).rounded(.down)))" }
    /// Grocers and corner shops: they wait until you're right up close, so they never take a café's room.
    private static var grocers: Set<String> = []
    private static let high = 0.004, wide = 0.005

    /// The ones to draw, without those already on the map as one of yours. Further out, one for every patch of the
    /// screen; right up close, all of them, with places in one building set side by side so each can be tapped, clear
    /// of the pins already drawn too (`pins`: where yours are, and the circles with a number in).
    func marks(beside mine: [Place], pins: [CLLocationCoordinate2D], _ kind: Experience? = nil) -> [Mark] {
        let span = region.span
        guard !places.isEmpty, span.latitudeDelta > 0, span.longitudeDelta > 0 else { return [] }
        // Degrees to a point of screen, by the map's width: a card opening at the foot changes only its height.
        let narrow = Self.narrow(region), point = Self.point(region)
        let close = point < 0.0000038
        let cell = point * (close ? 28 : 50), across = cell / narrow
        func near(_ p: CLLocationCoordinate2D) -> Bool {
            abs(p.latitude - region.center.latitude) < span.latitudeDelta * 0.7 && abs(p.longitude - region.center.longitude) < span.longitudeDelta * 0.8
        }
        // Where a pin already is, counted in pins from the middle.
        func at(_ p: CLLocationCoordinate2D) -> CGPoint { CGPoint(x: (p.longitude - region.center.longitude) / across, y: (p.latitude - region.center.latitude) / cell) }
        let yours = pins.filter(near).map(at)
        var drawn: [CGPoint] = [], out: [Mark] = []
        func free(_ c: CGPoint) -> Bool {
            !drawn.contains { hypot($0.x - c.x, $0.y - c.y) < 0.95 } && !yours.contains { hypot($0.x - c.x, $0.y - c.y) < (close ? 1.25 : 0.7) }
        }
        for p in places where (kind == nil || p.experience == kind) && near(p.coordinate) && (close || !Self.grocers.contains(p.id)) {
            let same = mine.contains { m in
                m.id == p.id || (abs(m.lat - p.lat) < 0.0018 && abs(m.lng - p.lng) < 0.0022 && PlaceSearch.sameName(m.name, p.name))
            }
            if same { continue }
            let c = at(p.coordinate)
            var spot: CGPoint? = free(c) ? c : nil
            if spot == nil {
                guard close else { continue }
                // The nearest free place around it.
                rings: for ring in 1...5 {
                    for step in 0..<(8 * ring) {
                        let turn = Double(step) * .pi / Double(4 * ring), away = Double(ring) * 0.7
                        let t = CGPoint(x: c.x + cos(turn) * away, y: c.y + sin(turn) * away)
                        if free(t) { spot = t; break rings }
                    }
                }
            }
            let to = spot ?? c
            drawn.append(to)
            out.append(Mark(place: p, at: to == c ? p.coordinate : .init(latitude: region.center.latitude + to.y * cell, longitude: region.center.longitude + to.x * across)))
        }
        return out
    }

    /// Degrees of latitude to a point of screen, by the map's width.
    private static func point(_ r: MKCoordinateRegion) -> Double { r.span.longitudeDelta * narrow(r) / max(320, UIScreen.main.bounds.width) }
    private static func narrow(_ r: MKCoordinateRegion) -> Double { max(0.2, cos(r.center.latitude * .pi / 180)) }

    /// The map came to rest here. `height`: how tall the map is, where a sheet covers part of it, because Apple only
    /// counts the part it was told is clear.
    func look(at r: MKCoordinateRegion, height: CGFloat? = nil) {
        var r = r
        if let height {
            let top = r.center.latitude + r.span.latitudeDelta / 2, tall = max(r.span.latitudeDelta, Self.point(r) * height)
            r = .init(center: .init(latitude: top - tall / 2, longitude: r.center.longitude), span: .init(latitudeDelta: tall, longitudeDelta: r.span.longitudeDelta))
        }
        task?.cancel()
        region = r
        // Everywhere else Apple writes most places on its map, but not all: 14 in one spot in Istanbul, three with a
        // name. So the last of the zoom has Chili's pins in every city.
        guard Self.point(r) < (MapSpots.unlabelled(r.center) ? 0.000018 : 0.000003) else {
            if !places.isEmpty { places = [] }
            if drawn { drawn = false }
            return
        }
        task = Task {
            let squares = inSight(r)
            show(squares)
            try? await Task.sleep(for: .milliseconds(400))
            // Nearest the middle first, a few at a time: Apple limits how often a phone can ask.
            let missing = Array(squares.filter { Self.squares[$0.key] == nil }.prefix(16))
            for start in stride(from: 0, to: missing.count, by: 4) {
                guard !Task.isCancelled else { return }
                await withTaskGroup(of: Void.self) { g in
                    for q in missing[start..<min(start + 4, missing.count)] {
                        g.addTask { @MainActor in
                            let found = await PlaceSearch.listed(q.centre, radius: 330)
                            if !found.isEmpty { Self.squares[q.key] = Self.kept(found) }
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                show(squares)
            }
            // Up close, the word searches too: they know places the list leaves out.
            guard Self.point(r) < 0.000011, !Task.isCancelled else { return }
            let radius = max(150, (r.span.latitudeDelta * 111_000 / 2 / 50).rounded(.up) * 50)
            let centre = CLLocation(latitude: r.center.latitude, longitude: r.center.longitude)
            if Self.asked.contains(where: { $0.at.distance(from: centre) < radius / 3 && abs($0.radius - radius) < 60 }) { settle(); return }
            let more = await PlaceSearch.around(r.center, radius: radius)
            guard !Task.isCancelled else { return }
            if !more.isEmpty { Self.asked.append((centre, radius)) }
            // Kept by square, so they stay when you zoom back out.
            for p in Self.kept(more) {
                let key = Self.square(p)
                if Self.extras[key, default: []].contains(where: { $0.id == p.id }) { continue }
                Self.extras[key, default: []].append(p)
            }
            show(squares)
            settle()
        }
    }

    private func settle() {
        #if DEBUG
        let hides = Launch.has("-pinsAlone")
        #else
        let hides = false
        #endif
        let on = hides && Self.point(region) < 0.000003 && !places.isEmpty
        if drawn != on { drawn = on }
    }

    private static func kept(_ items: [MKMapItem]) -> [Place] {
        items.map { i in
            let p = Place(item: i)
            if PlaceSearch.isGrocer(i) { grocers.insert(p.id) }
            return p
        }
    }

    private func show(_ squares: [(key: String, centre: CLLocationCoordinate2D)]) {
        var seen = Set<String>()
        let all = (squares.flatMap { Self.squares[$0.key] ?? [] } + squares.flatMap { Self.extras[$0.key] ?? [] }).filter { seen.insert($0.id).inserted }
        if all.map(\.id) != places.map(\.id) || all.isEmpty != places.isEmpty { places = all } else { objectWillChange.send() }
    }

    private func inSight(_ r: MKCoordinateRegion) -> [(key: String, centre: CLLocationCoordinate2D)] {
        func range(_ mid: Double, _ span: Double, _ size: Double) -> ClosedRange<Int> { Int(((mid - span / 2) / size).rounded(.down))...Int(((mid + span / 2) / size).rounded(.down)) }
        var out: [(key: String, centre: CLLocationCoordinate2D)] = []
        for y in range(r.center.latitude, r.span.latitudeDelta, Self.high) {
            for x in range(r.center.longitude, r.span.longitudeDelta, Self.wide) {
                out.append(("\(y),\(x)", .init(latitude: (Double(y) + 0.5) * Self.high, longitude: (Double(x) + 0.5) * Self.wide)))
            }
        }
        func off(_ c: CLLocationCoordinate2D) -> Double { abs(c.latitude - r.center.latitude) + abs(c.longitude - r.center.longitude) }
        return out.sorted { off($0.centre) < off($1.centre) }
    }
}

/// Quieter than a place you've been to or saved: dark ink on cream, no colour, the same by day and at night.
struct StreetPin: View {
    let place: Place
    var body: some View {
        ExperienceIcon(experience: place.experience, color: Theme.inkOnLight.opacity(0.75))
            .frame(width: 12, height: 12)
            .frame(width: 24, height: 24)
            .background(Circle().fill(Ember.paper))
            .overlay(Circle().strokeBorder(Theme.inkOnLight.opacity(0.2), lineWidth: 1))
            .tapTarget(32)   // close together in a busy street, so no wider than the pin needs
    }
}
