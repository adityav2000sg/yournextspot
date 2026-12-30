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
    static func points(_ level: Level, _ kind: Experience?) -> PointOfInterestCategories {
        switch level {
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
    /// Places that share a spot on the screen: a mall, a tower, a busy corner.
    case several([Place])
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
    func pinVoice(_ label: String, _ more: String = "", _ act: @escaping () -> Void) -> some View {
        accessibilityElement(children: .ignore).accessibilityLabel(label).accessibilityValue(more).accessibilityAddTraits(.isButton).accessibilityAction { act() }
    }
}

/// Chili's own marks for the places Apple has but doesn't write on its map, so that zooming in finds them there too,
/// whatever alphabet their name is in.
@MainActor
final class StreetPins: ObservableObject {
    /// A pin: one place, or everything that shares its spot on the screen, under a number.
    struct Mark: Identifiable {
        let places: [Place]
        let at: CLLocationCoordinate2D
        /// Its name beside it, where there's room for one.
        var label: StreetName? = nil
        var id: String { places[0].id }
        var only: Place? { places.count == 1 ? places[0] : nil }
        var name: String { places[0].name }
        /// Where the pin itself is, in the pin and its name together.
        var anchor: UnitPoint {
            guard let label else { return .center }
            let w = label.size.width, h = label.size.height, half = StreetName.pin / 2
            switch label.side {
            case .below: return .init(x: 0.5, y: half / (2 * half + h))
            case .above: return .init(x: 0.5, y: 1 - half / (2 * half + h))
            case .right: return .init(x: half / (2 * half + w), y: 0.5)
            case .left: return .init(x: 1 - half / (2 * half + w), y: 0.5)
            }
        }
        var voice: String { only?.name ?? String(localized: "\(places.count) places") }
        /// The first few names, for VoiceOver.
        var more: String { only == nil ? places.prefix(4).map(\.name).joined(separator: ", ") : "" }
        var pick: MapPick { only.map { .street($0) } ?? .several(places) }
    }

    @Published private var places: [Place] = []
    private var region = MKCoordinateRegion()
    private var task: Task<Void, Never>?
    /// The size of the steps the pins were last laid out by.
    private var shown = (cell: 0.0, across: 0.0, close: false)
    private static func steps(_ r: MKCoordinateRegion) -> (cell: Double, across: Double, close: Bool) {
        let point = point(r), close = point < 0.0000038
        let cell = pow(2, (log2(point) * 2).rounded() / 2) * steps(close)
        return (cell, cell / max(0.2, cos((r.center.latitude * 10).rounded() / 10 * .pi / 180)), close)
    }
    /// Points on screen. Right up close, wide enough apart for most pins to have a name.
    private static func steps(_ close: Bool) -> Double { close ? 40 : 50 }
    /// The last answer, kept: the maps ask on every redraw.
    private var kept: (key: Int, marks: [Mark])?

    /// A piece of the map, about 440 m across at the first size and half that at each one after. Apple's answer is cut
    /// short at about 50 places, so a piece that comes back full is asked again in quarters (Shibuya: 47, then 619).
    private struct Piece: Hashable {
        let size: Int, y: Int, x: Int
        static let smallest = 5
        var high: Double { 0.004 / Double(1 << size) }
        var wide: Double { 0.005 / Double(1 << size) }
        var centre: CLLocationCoordinate2D { .init(latitude: (Double(y) + 0.5) * high, longitude: (Double(x) + 0.5) * wide) }
        /// To its corners, and a little over.
        var radius: Double { 360 / Double(1 << size) }
        /// What to ask next: a big square goes straight to its sixteenths, about 110 m across.
        var smaller: [Piece] { size == 0 ? quarters.flatMap(\.quarters) : quarters }
        private var quarters: [Piece] { [0, 1].flatMap { a in [0, 1].map { b in Piece(size: size + 1, y: y * 2 + a, x: x * 2 + b) } } }
        static func holding(_ p: Place) -> Piece { Piece(size: 0, y: Int((p.lat / 0.004).rounded(.down)), x: Int((p.lng / 0.005).rounded(.down))) }
        func touches(_ r: MKCoordinateRegion) -> Bool {
            abs(centre.latitude - r.center.latitude) < (high + r.span.latitudeDelta) / 2 && abs(centre.longitude - r.center.longitude) < (wide + r.span.longitudeDelta) / 2
        }
    }
    private static var pieces: [Piece: (places: [Place], full: Bool)] = [:]
    /// What the word searches added, by the piece it's in, and where they've been: a small move needn't ask again.
    private static var extras: [Piece: [Place]] = [:]
    private static var asked: [(at: CLLocation, radius: Double)] = []
    /// Grocers and corner shops: they wait until you're right up close, so they never take a café's room.
    private static var grocers: Set<String> = []
    /// Which came first, the doubtful ones after the rest: pins keep their places while more arrive and while you pan.
    private static var turns: [String: Int] = [:]
    /// Names without accents, worked out once.
    private static var plain: [String: String] = [:]
    private static func whole(_ p: Place) -> String {
        let key = p.id + p.name
        if let n = plain[key] { return n }
        if plain.count > 8000 { plain = [:] }
        let n = PlaceSearch.fold(p.name)
        plain[key] = n
        return n
    }

    /// The ones to draw, without those already on the map as one of yours. Further out, one for every patch of the
    /// screen. Right up close, all of them: each stands where it really is, and those too close to tap apart share one
    /// numbered pin that lists them. Kept clear of the pins already drawn (`pins`: yours, and the circles with a number in).
    func marks(beside mine: [Place], pins: [CLLocationCoordinate2D], _ kind: Experience? = nil) -> [Mark] {
        let span = region.span
        guard !places.isEmpty, span.latitudeDelta > 0, span.longitudeDelta > 0 else { return [] }
        // Measured in steps, and from the globe and not the screen, so moving the map a little leaves every pin as it was.
        let (cell, across, close) = Self.steps(region)
        func at(_ p: CLLocationCoordinate2D) -> CGPoint { CGPoint(x: p.longitude / across, y: p.latitude / cell) }
        var h = Hasher()
        h.combine(cell); h.combine(across); h.combine(kind)
        for p in places { h.combine(p.id) }
        for p in mine { h.combine(p.id) }
        for p in pins { h.combine(p.latitude); h.combine(p.longitude) }
        let key = h.finalize()
        if let kept, kept.key == key { return inTurn(kept.marks) }

        struct Square: Hashable { let x: Int, y: Int }
        func square(_ c: CGPoint) -> Square { Square(x: Int((c.x / 1.3).rounded(.down)), y: Int((c.y / 1.3).rounded(.down))) }
        func round(_ c: CGPoint) -> [Square] {
            let s = square(c)
            return [-1, 0, 1].flatMap { x in [-1, 0, 1].map { y in Square(x: s.x + x, y: s.y + y) } }
        }
        var yours: [Square: [CGPoint]] = [:]
        for c in pins.map(at) { yours[square(c), default: []].append(c) }
        // Each group by where its first place really is, and by where it's drawn.
        var groups: [(real: CGPoint, drawn: CGPoint, places: [Place])] = []
        var real: [Square: [Int]] = [:], drawn: [Square: [Int]] = [:]
        let room = close ? 1.1 : 0.7
        func taken(_ c: CGPoint) -> Int? { round(c).lazy.flatMap { drawn[$0] ?? [] }.first { hypot(groups[$0].drawn.x - c.x, groups[$0].drawn.y - c.y) < 0.9 } }
        func clear(_ c: CGPoint) -> Bool { !round(c).contains { (yours[$0] ?? []).contains { hypot($0.x - c.x, $0.y - c.y) < room } } }

        // Yours by name. Close by only: the same café's next branch is another place. A spot that didn't come from Apple can
        // sit a little off, so it's given more room.
        let ids = Set(mine.map(\.id))
        var yoursByName: [String: [(lat: Double, lng: Double, near: Double)]] = [:]
        for m in mine { yoursByName[Self.whole(m), default: []].append((m.lat, m.lng, PlaceSearch.fromApple(m.id) ? 0.0005 : 0.0018)) }
        yoursByName[""] = nil

        for p in places where (kind == nil || p.experience == kind) && (close || !Self.grocers.contains(p.id)) {
            let same = ids.contains(p.id) || (yoursByName[Self.whole(p)] ?? []).contains { abs($0.lat - p.lat) < $0.near && abs($0.lng - p.lng) < $0.near * 1.2 }
            if same { continue }
            let c = at(p.coordinate)
            func off(_ i: Int) -> Double { hypot(groups[i].real.x - c.x, groups[i].real.y - c.y) }
            if let i = round(c).flatMap({ real[$0] ?? [] }).filter({ off($0) < 1 }).min(by: { off($0) < off($1) }) {
                if close { groups[i].places.append(p) }
                continue
            }
            // Never under a pin that had to stand aside: they share its number.
            if close, clear(c), let i = taken(c) { groups[i].places.append(p); continue }
            var to = c
            if !clear(c) {
                guard close else { continue }
                // Next to yours, in the nearest free place around it.
                rings: for ring in 1...6 {
                    for step in 0..<(8 * ring) {
                        let turn = Double(step) * .pi / Double(4 * ring), away = Double(ring) * 0.6
                        let t = CGPoint(x: c.x + cos(turn) * away, y: c.y + sin(turn) * away)
                        if clear(t), taken(t) == nil { to = t; break rings }
                    }
                }
            }
            real[square(c), default: []].append(groups.count)
            drawn[square(to), default: []].append(groups.count)
            groups.append((c, to, [p]))
        }
        // Our pins push the names Apple had there off its map, so they give names back: below, or on whichever side is free.
        // In points as they are at the tightest this step gets, so nothing touches at any zoom in it.
        let point = Self.steps(close) * 0.84
        func screen(_ c: CGPoint) -> CGPoint { CGPoint(x: c.x * point, y: -c.y * point) }
        var boxes = Boxes()
        for c in pins.map(at).map(screen) {
            boxes.add(CGRect(x: c.x - 20, y: c.y - 50, width: 40, height: 50))   // it stands up from its place (StandingPin),
            boxes.add(CGRect(x: c.x - 42, y: c.y, width: 84, height: 16))        // with its name underneath
        }
        for g in groups { let c = screen(g.drawn); boxes.add(CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28)) }
        var labels: [StreetName?] = Array(repeating: nil, count: groups.count)
        // The malls first, then in the order they came. A narrower one, a little shortened, where there's no more room.
        func rank(_ i: Int) -> Int { groups[i].places.count >= 10 ? -groups[i].places.count : i }
        for i in groups.indices.sorted(by: { rank($0) < rank($1) }) {
            let g = groups[i], c = screen(g.drawn), more = g.places.count - 1
            sizes: for width in [88.0, 58] where width > 60 || StreetName.whole(g.places[0].name, width) {
                let size = StreetName.size(g.places[0].name, more, width)
                for side in [StreetName.Side.below, .right, .left, .above] {
                    let box = StreetName.box(side, size, c)
                    if boxes.free(box) { boxes.add(box); labels[i] = StreetName(text: g.places[0].name, more: more, side: side, size: size, width: width); break sizes }
                }
            }
        }
        let out = zip(groups, labels).map { g, label in
            Mark(places: g.places, at: g.drawn == g.real ? g.places[0].coordinate : .init(latitude: g.drawn.y * cell, longitude: g.drawn.x * across), label: label)
        }
        kept = (key, out)
        #if DEBUG
        // Tests: what's drawn, and every name that can be reached from it.
        if let to = Launch.value("-streetLogTo") {
            let seen = out.filter { abs($0.at.latitude - region.center.latitude) < span.latitudeDelta / 2 && abs($0.at.longitude - region.center.longitude) < span.longitudeDelta / 2 }
            let words = ["\(seen.count)", "\(seen.reduce(0) { $0 + $1.places.count })", "\(seen.map(\.places.count).max() ?? 0)"] + seen.flatMap { $0.places.map(\.name) }
            try? words.joined(separator: "\n").write(toFile: to, atomically: true, encoding: .utf8)
        }
        #endif
        return inTurn(out)
    }

    /// New pins come a few at a time: thirty in one go made the map miss a beat.
    private var drawn: Set<String> = []
    private var adding: Task<Void, Never>?
    private func inTurn(_ laidOut: [Mark]) -> [Mark] {
        // Laid out for the streets around as well, so nothing shifts as you go, but only those within half a screen are drawn.
        let all = inView(laidOut)
        let there = all.filter { drawn.contains($0.id) }
        if there.count < all.count, adding == nil {
            adding = Task {
                while !places.isEmpty {
                    await still()
                    // From the middle out.
                    let c = region.center
                    let next = inView(kept?.marks ?? []).filter { !drawn.contains($0.id) }
                        .sorted { hypot($0.at.latitude - c.latitude, $0.at.longitude - c.longitude) < hypot($1.at.latitude - c.latitude, $1.at.longitude - c.longitude) }
                        .prefix(10).map(\.id)
                    if next.isEmpty { break }
                    objectWillChange.send()
                    drawn.formUnion(next)
                    try? await Task.sleep(for: .milliseconds(100))
                }
                if let kept { drawn.formIntersection(kept.marks.map(\.id)) }
                adding = nil
            }
        }
        return there
    }
    private func inView(_ all: [Mark]) -> [Mark] {
        let c = region.center, s = region.span
        return all.filter { abs($0.at.latitude - c.latitude) < s.latitudeDelta && abs($0.at.longitude - c.longitude) < s.longitudeDelta }
    }

    /// Degrees of latitude to a point of screen, by the map's width.
    private static func point(_ r: MKCoordinateRegion) -> Double { r.span.longitudeDelta * narrow(r) / max(320, UIScreen.main.bounds.width) }
    private static func narrow(_ r: MKCoordinateRegion) -> Double { max(0.2, cos(r.center.latitude * .pi / 180)) }

    /// New pins wait until the map lies still, so they never get in the way of a finger.
    private var moved = Date.distantPast
    private func still() async { while moved.timeIntervalSinceNow > -0.15, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) } }

    /// Still under the fingers: pins and names are laid out again at each step of the zoom, so they never pile up on the way out.
    func moving(_ r: MKCoordinateRegion) {
        moved = .now
        guard !places.isEmpty, r.span.longitudeDelta > 0 else { return }
        let size = Self.steps(r)
        guard size.cell != shown.cell || size.close != shown.close else { return }
        guard Self.inReach(r) else { places = []; drawn = []; return }
        shown = size; region = r; objectWillChange.send()
    }

    /// Close enough in for pins. Everywhere else Apple writes most places on its map, but not all: 14 in one spot in
    /// Istanbul, three with a name. So the last of the zoom has Chili's pins in every city.
    private static func inReach(_ r: MKCoordinateRegion) -> Bool { point(r) < (MapSpots.unlabelled(r.center) ? 0.000018 : 0.000003) }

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
        #if DEBUG
        if Launch.has("-noStreet") { return }   // to compare with
        #endif
        guard Self.inReach(r) else {
            if !places.isEmpty { places = []; drawn = [] }
            return
        }
        // Kept while you're around here. Far more than a screenful, the rest can go.
        if Self.pieces.count > 600 {
            Self.pieces = Self.pieces.filter { $0.key.touches(r) }
            Self.extras = Self.extras.filter { $0.key.touches(r) }
            Self.asked = []
        }
        task = Task {
            if !places.isEmpty { await still() }
            guard !Task.isCancelled else { return }
            show(r)
            try? await Task.sleep(for: .milliseconds(400))
            // Offline, or turned away: a while later, again.
            for wait in [10.0, 20, 40, 60, 60, 60, 0] {
                if await all(r) || Task.isCancelled { return }
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
            }
        }
    }

    /// Everything there is in view. False when Apple left some of it unanswered.
    private func all(_ r: MKCoordinateRegion) async -> Bool {
        var whole = await fill(r, deep: false)
        // Up close, the word searches too: they know places the list leaves out.
        guard Self.point(r) < 0.000011, !Task.isCancelled else { return whole }
        let view = max(120, r.span.latitudeDelta * 111_000 / 2), radius = (view * 1.35 / 50).rounded(.up) * 50
        let centre = CLLocation(latitude: r.center.latitude, longitude: r.center.longitude)
        // Again only when the last one didn't reach all of what's in view (or was asked from much further out, where answers are cut short).
        if !Self.asked.contains(where: { $0.at.distance(from: centre) + view <= $0.radius && $0.radius < view * 2.2 }) {
            let more = await PlaceSearch.everything(around: r.center, radius: radius, forMap: true)
            if more.whole { Self.asked.append((centre, radius)) } else { whole = false }
            // Kept by piece, so they stay when you zoom back out.
            for p in await Self.sorted(more.items) {
                let piece = Piece.holding(p)
                if Self.extras[piece, default: []].contains(where: { $0.id == p.id }) { continue }
                Self.extras[piece, default: []].append(p)
            }
            await still()
            guard !Task.isCancelled else { return false }   // the map is elsewhere by now
            show(r)
        }
        // The last of the zoom: nothing left out.
        if Self.point(r) < 0.0000038, await !fill(r, deep: true) { whole = false }
        return whole
    }

    /// Asks for the pieces in view that haven't been, nearest the middle first and a few at a time: Apple limits how often a
    /// phone can ask. False when some went unanswered.
    private func fill(_ r: MKCoordinateRegion, deep: Bool) async -> Bool {
        var refused = Set<Piece>(), left = deep ? Int.max : 16
        while left > 0, !Task.isCancelled {
            let next = Array(inSight(r, deep: deep).filter { Self.pieces[$0] == nil && !refused.contains($0) }.prefix(min(4, left)))
            guard !next.isEmpty else { break }
            left -= next.count
            await withTaskGroup(of: Void.self) { g in
                for q in next {
                    g.addTask { @MainActor in
                        if let found = await PlaceSearch.listed(q.centre, radius: q.radius, last: q.size == Piece.smallest) {
                            // Apple can stop short well before it's full: 34 places for a square, 50 for one quarter of it. So up close
                            // the big squares are always cut up, and the small ones as soon as they look busy.
                            let busy = q.size == 0 || (q.size < 3 && found.items.count >= 18)
                            Self.pieces[q] = (await Self.sorted(found.items), found.full || busy)
                        }
                    }
                }
            }
            await still()
            guard !Task.isCancelled else { return false }
            show(r)
            for q in next where Self.pieces[q] == nil { refused.insert(q) }
            if refused.count >= 4 { return false }   // no use going on now
        }
        // Wider than one go takes: the rest a little later.
        return refused.isEmpty && !inSight(r, deep: deep).contains { Self.pieces[$0] == nil }
    }

    /// A few at a time, with a breath between: the map may be moving under a finger.
    private static func sorted(_ items: [MKMapItem]) async -> [Place] {
        var out: [Place] = [], new = 0
        for i in items {
            if let id = i.identifier?.rawValue, let p = made[id] { out.append(p); continue }
            new += 1
            if new % 5 == 0 { try? await Task.sleep(for: .milliseconds(4)) }
            let p = Place(item: i)
            if PlaceSearch.grocer(i) { grocers.insert(p.id) }
            if turns[p.id] == nil { turns[p.id] = turns.count + (PlaceSearch.doubtful(i) ? 1_000_000 : 0) }
            if let id = i.identifier?.rawValue {
                if made.count > 5000 { made = [:] }
                made[id] = p
            }
            out.append(p)
        }
        return out
    }
    /// By Apple's name for it. The same places come back in one answer after another.
    private static var made: [String: Place] = [:]

    /// Which pins are near enough to draw from here.
    private var lastSeen: [String] = []
    private func nearby() -> [String] { inView(kept?.marks ?? []).map(\.id) }

    private func show(_ r: MKCoordinateRegion) {
        let here = inSight(r, deep: true)
        var met = Set<String>()
        // Two answers can each have their own entry for one place.
        var names: [String: [Place]] = [:]
        func again(_ p: Place) -> Bool {
            // Two that Apple tells apart are two, also on two floors under one name.
            if PlaceSearch.fromApple(p.id) { return false }
            let n = Self.whole(p)
            if n.isEmpty { return false }
            if names[n, default: []].contains(where: { abs($0.lat - p.lat) < 0.0003 && abs($0.lng - p.lng) < 0.0003 }) { return true }
            names[n, default: []].append(p)
            return false
        }
        let all = (here.flatMap { Self.pieces[$0]?.places ?? [] } + here.flatMap { Self.extras[$0] ?? [] }).filter { met.insert($0.id).inserted }
            .sorted { Self.turns[$0.id, default: 0] < Self.turns[$1.id, default: 0] }.filter { !again($0) }
        // Only when something would look different: every word of this draws the map's pins again.
        let size = Self.steps(r)
        if all.map(\.id) != places.map(\.id) { shown = size; places = all } else if shown != size || nearby() != lastSeen { shown = size; objectWillChange.send() }
        lastSeen = nearby()
    }

    /// The pieces that make up what's on screen, big ones first. `deep`: with the quarters of any that came back full.
    private func inSight(_ r: MKCoordinateRegion, deep: Bool) -> [Piece] {
        func range(_ mid: Double, _ span: Double, _ size: Double) -> ClosedRange<Int> { Int(((mid - span / 2) / size).rounded(.down))...Int(((mid + span / 2) / size).rounded(.down)) }
        func off(_ p: Piece) -> Double { abs(p.centre.latitude - r.center.latitude) + abs(p.centre.longitude - r.center.longitude) }
        var now: [Piece] = [], out: [Piece] = []
        for y in range(r.center.latitude, r.span.latitudeDelta, 0.004) {
            for x in range(r.center.longitude, r.span.longitudeDelta, 0.005) { now.append(Piece(size: 0, y: y, x: x)) }
        }
        while !now.isEmpty {
            out += now.sorted { off($0) < off($1) }
            guard deep else { break }
            // Down to about 14 m across: a mall has that many.
            now = now.filter { $0.size < Piece.smallest && Self.pieces[$0]?.full == true }.flatMap(\.smaller).filter { $0.touches(r) }
        }
        return out
    }
}

/// What's taken on the map, looked up by square.
private struct Boxes {
    private struct Square: Hashable { let x: Int, y: Int }
    private var at: [Square: [CGRect]] = [:]
    private func squares(_ r: CGRect) -> [Square] {
        let x = Int((r.minX / 64).rounded(.down))...Int((r.maxX / 64).rounded(.down)), y = Int((r.minY / 64).rounded(.down))...Int((r.maxY / 64).rounded(.down))
        return x.flatMap { x in y.map { Square(x: x, y: $0) } }
    }
    func free(_ r: CGRect) -> Bool { !squares(r).contains { (at[$0] ?? []).contains { $0.intersects(r) } } }
    mutating func add(_ r: CGRect) { for s in squares(r) { at[s, default: []].append(r) } }
}

/// A name written on the map beside its pin, with a halo as Apple's are: "Yoshinoya +2". Drawn once and kept as a picture.
@MainActor
struct StreetName {
    enum Side { case below, right, left, above }
    let text: String, more: Int, side: Side, size: CGSize, width: CGFloat
    static let pin: CGFloat = 32

    static func box(_ side: Side, _ s: CGSize, _ c: CGPoint) -> CGRect {
        switch side {
        case .below: return CGRect(x: c.x - s.width / 2, y: c.y + pin / 2, width: s.width, height: s.height)
        case .above: return CGRect(x: c.x - s.width / 2, y: c.y - pin / 2 - s.height, width: s.width, height: s.height)
        case .right: return CGRect(x: c.x + pin / 2, y: c.y - s.height / 2, width: s.width, height: s.height)
        case .left: return CGRect(x: c.x - pin / 2 - s.width, y: c.y - s.height / 2, width: s.width, height: s.height)
        }
    }

    private static var kept: (size: UIContentSizeCategory, font: UIFont)?
    private static var font: UIFont {
        let size = UIApplication.shared.preferredContentSizeCategory
        if let kept, kept.size == size { return kept.font }
        let f = UIFontMetrics(forTextStyle: .caption2).scaledFont(for: .systemFont(ofSize: 11, weight: .semibold), maximumPointSize: 15)
        kept = (size, f)
        return f
    }
    /// Each letter's width, measured once: names are fitted by adding up. Measuring every name whole, at every new pin, held the map up.
    private static var letters: [Character: CGFloat] = [:]
    private static var lettersFor: CGFloat = 0
    private static func wide(_ s: some StringProtocol) -> CGFloat {
        let font = Self.font
        if lettersFor != font.pointSize { letters = [:]; fits = [:]; lettersFor = font.pointSize }
        return s.reduce(0) { sum, c in
            if let w = letters[c] { return sum + w }
            let w = (String(c) as NSString).size(withAttributes: [.font: font]).width
            letters[c] = w
            return sum + w
        }
    }
    private static var tall: CGFloat { (font.pointSize * 1.25).rounded(.up) }

    /// "TAMAGO-" and "KEN".
    private static func hyphens(_ word: Substring) -> [String] {
        word.reduce(into: [""]) { parts, c in
            if parts[parts.count - 1].last == "-", c != "-" { parts.append("") }
            parts[parts.count - 1].append(c)
        }
    }
    private static var fits: [String: (words: String, size: CGSize)] = [:]
    /// Two lines at most, the count always in full. Broken between words, and anywhere in Chinese, Japanese and Korean.
    private static func fitted(_ name: String, _ more: Int, _ widest: CGFloat) -> (words: String, size: CGSize) {
        let end = more > 0 ? "+\(more)" : "", space = wide(" ")
        let key = "\(name)|\(more)|\(widest)"
        if let k = fits[key] { return k }
        var lines = [""], cut = false
        parts: for (n, word) in name.split(separator: " ").enumerated() {
            let loose = word.unicodeScalars.contains { $0.value >= 0x2E80 }
            for (m, part) in (loose ? word.map { String($0) } : hyphens(word)).enumerated() {
                let gap = n > 0 && m == 0 && !lines[lines.count - 1].isEmpty
                if wide(lines[lines.count - 1]) + (gap ? space : 0) + wide(part) <= widest { lines[lines.count - 1] += (gap ? " " : "") + part }
                else if lines[0].isEmpty { lines[0] = part; cut = true; break parts }   // one word wider than there's room for
                else if lines.count == 1, wide(part) <= widest { lines.append(part) }
                else { if lines.count == 1 { lines.append(part) } else { lines[1] += (gap ? " " : "") + part }; cut = true; break parts }
            }
        }
        // The count, on a line of its own where the first is full.
        if !cut, lines.count == 1, !end.isEmpty, wide(lines[0]) + space + wide(end) > widest { lines.append(end) } else {
            var last = lines.removeLast()
            func whole() -> String { last + (cut ? "\u{2026}" : "") + (end.isEmpty ? "" : " " + end) }
            while wide(whole()) > widest, last.count > 1 { last.removeLast(); cut = true; while last.last == " " { last.removeLast() } }
            lines.append(whole())
        }
        let made = (lines.joined(separator: "\n"), CGSize(width: (lines.map { wide($0) }.max() ?? 0).rounded(.up) + 4, height: CGFloat(lines.count) * tall + 4))
        if fits.count > 4000 { fits = [:] }
        fits[key] = made
        return made
    }
    /// No word has to be broken in the middle.
    static func whole(_ name: String, _ width: CGFloat) -> Bool {
        !name.split(separator: " ").contains { w in
            w.unicodeScalars.allSatisfy { $0.value < 0x2E80 } && wide(w) > width
        }
    }
    static func size(_ name: String, _ more: Int, _ width: CGFloat) -> CGSize { fitted(name, more, width).size }

    /// Written into a picture, in its box there.
    func draw(in place: CGRect, dark: Bool) {
        let words = Self.fitted(text, more, width).words
        let ink = UIColor(Theme.inkOnLight), cream = UIColor(Ember.paper)
        let line = NSMutableParagraphStyle()
        line.alignment = side == .right ? .left : side == .left ? .right : .center
        line.minimumLineHeight = Self.tall; line.maximumLineHeight = Self.tall
        // The lines are broken already, so with room to spare none breaks again.
        let spare: CGFloat = 12, x = side == .right ? 2 : side == .left ? -2 - spare : -spare / 2
        let box = CGRect(x: place.minX + x, y: place.minY + 2, width: size.width + spare, height: size.height)
        let base: [NSAttributedString.Key: Any] = [.font: Self.font, .paragraphStyle: line]
        // The halo is the words themselves, moved a little all the way round: a drawn outline shoots out at sharp corners.
        let halo = base.merging([.foregroundColor: dark ? ink : cream]) { $1 }
        for turn in 0..<12 {
            let a = Double(turn) * .pi / 6
            (words as NSString).draw(with: box.offsetBy(dx: cos(a) * 1.4, dy: sin(a) * 1.4), options: .usesLineFragmentOrigin, attributes: halo, context: nil)
        }
        (words as NSString).draw(with: box, options: .usesLineFragmentOrigin, attributes: base.merging([.foregroundColor: dark ? cream : ink]) { $1 }, context: nil)
    }
    var key: String { "\(text)|\(more)|\(width)|\(side)|\(Self.font.pointSize)" }
}

/// What shares one spot on the map, by name, to pick from.
struct StreetList: Identifiable, Hashable {
    let places: [Place]
    var id: String { places[0].id }
}

struct StreetListSheet: View {
    let list: StreetList
    var pick: (Place) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    // A long one is easier by kind.
                    let kinds = Experience.allCases.filter { k in list.places.contains { $0.experience == k } }
                    if list.places.count > 8, kinds.count > 1 {
                        ForEach(kinds) { k in
                            EmberTitle(title: k.name).accessibilityAddTraits(.isHeader).padding(.top, 16).padding(.bottom, 4)
                            rows(list.places.filter { $0.experience == k })
                        }
                    } else { rows(list.places) }
                }
                .padding(.horizontal, Theme.margin).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground)
            .navigationTitle(String(localized: "\(list.places.count) places"))
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }

    private func rows(_ places: [Place]) -> some View {
        ForEach(places.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { p in
            Button { dismiss(); pick(p) } label: {
                HStack(spacing: 16) {
                    StreetPin(place: p)
                    Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                }
                .padding(.vertical, 12).contentShape(Rectangle())
            }
            .buttonStyle(.row)
            Hairline()
        }
    }
}

/// One place, or how many share the spot, and the name beside it. One picture, drawn once and kept: a map with sixty of
/// them moves as if they weren't there.
struct StreetMark: View {
    let mark: StreetPins.Mark
    var picked = false
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Image(uiImage: mark.picture(dark: scheme == .dark))
            .contentShape(Rectangle())
            .scaleEffect(picked ? 1.4 : 1, anchor: mark.anchor)
    }
}

extension StreetPins.Mark {
    @MainActor private static let pictures: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 500; return c }()

    @MainActor func picture(dark: Bool) -> UIImage {
        let key = "\(only?.experience.rawValue ?? "\(places.count)")|\(label.map { "\($0.key)|\(dark)" } ?? "")" as NSString
        if let k = Self.pictures.object(forKey: key) { return k }
        let pin = StreetName.pin, name = label?.size ?? .zero, ink = UIColor(Theme.inkOnLight)
        let beside = label?.side == .right || label?.side == .left
        let size = label == nil ? CGSize(width: pin, height: pin)
            : beside ? CGSize(width: pin + name.width, height: max(pin, name.height)) : CGSize(width: max(pin, name.width), height: pin + name.height)
        let c = CGPoint(x: size.width * anchor.x, y: size.height * anchor.y)
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            let wide: CGFloat = only == nil ? 28 : 24, edge: CGFloat = only == nil ? 1.5 : 1
            let disc = CGRect(x: c.x - wide / 2, y: c.y - wide / 2, width: wide, height: wide)
            UIColor(Ember.paper).setFill()
            UIBezierPath(ovalIn: disc).fill()
            ink.withAlphaComponent(only == nil ? 0.75 : 0.2).setStroke()
            let ring = UIBezierPath(ovalIn: disc.insetBy(dx: edge / 2, dy: edge / 2))
            ring.lineWidth = edge
            ring.stroke()
            if let only {
                // Quieter than a place you've been to or saved, the same as StreetPin.
                if let icon = UIImage(systemName: only.experience.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 24))?.withTintColor(ink.withAlphaComponent(0.75), renderingMode: .alwaysOriginal) {
                    let k = min(12 / icon.size.width, 12 / icon.size.height), s = CGSize(width: icon.size.width * k, height: icon.size.height * k)
                    icon.draw(in: CGRect(x: c.x - s.width / 2, y: c.y - s.height / 2, width: s.width, height: s.height))
                }
            } else {
                let words = NSAttributedString(string: "\(places.count)", attributes: [.font: UIFont.systemFont(ofSize: 12, weight: .bold), .foregroundColor: ink]), s = words.size()
                words.draw(at: CGPoint(x: c.x - s.width / 2, y: c.y - s.height / 2))
            }
            if let label { label.draw(in: StreetName.box(label.side, label.size, c), dark: dark) }
        }
        Self.pictures.setObject(image, forKey: key)
        return image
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
    }
}
