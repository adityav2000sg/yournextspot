import MapKit
import SwiftUI

#if !APPCLIP
// MARK: - A trip on the map: being built and finished, on real maps all the way

/// Everything the drawing needs. Times are absolute, so a frame is worked out from the clock and nothing can stall halfway:
/// when a city is slow, the last thing that happened simply stays on screen.
@MainActor
final class TripSceneModel: ObservableObject {
    struct Dot { let spot: TripSpot; let city: TripCity; let born: Date; var sunk: Date?; var stood: Date? }
    let still = UIAccessibility.isReduceMotionEnabled
    @Published private(set) var running = false
    /// The city being looked at, how many places so far, and how many made it.
    @Published private(set) var at: TripCity?
    @Published private(set) var count = 0
    @Published private(set) var kept = 0
    @Published private(set) var routed = false
    /// On the way from one city to the next, and how much of the line is there, 0 to 1.
    struct Leg: Equatable { let from: TripCity, to: TripCity }
    @Published private(set) var leg: Leg?
    @Published private(set) var flown = 0.0
    /// A still picture of the city lies over its map until the map has drawn. Nothing lands before it's gone.
    var covered = false
    /// The city's own outline on the map: how far the line has run (to 1), and how much of it shows.
    struct Drawn { let shape: CityShape; var run = 0.0; var strength = 1.0 }
    @Published private(set) var outline: Drawn?
    @Published private(set) var shapes: [String: CityShape] = [:]
    /// Cities whose places turned out to lie elsewhere: their plain street map, for good.
    private var misfits: Set<String> = []
    private var tracing: Task<Void, Never>?
    /// The map can be seen: before that the line would run where nobody sees it.
    var visible = false

    private(set) var country = ""
    private(set) var cities: [TripCity] = []
    private(set) var dots: [Dot] = []
    private(set) var began: Date?
    /// Into a city.
    private(set) var zoomed: Date?
    func begin(country: String, cities: [TripCity], outlines: Bool = true) {
        self.country = country; self.cities = cities
        tracing?.cancel(); outline = nil; misfits = []
        dots = []; count = 0; kept = 0; at = nil; zoomed = nil; routed = false; leg = nil; flown = 0; covered = false
        began = .now; running = !still
        if outlines { Task { await load() } }
    }
    /// The outlines of the cities whose place is known. Kept on the phone, so it's a moment.
    func load() async {
        for c in cities where shapes[c.key] == nil {
            guard let la = c.lat, let lo = c.lng, let s = await CityShape.of(c.key, at: .init(lat: la, lng: lo)), cities.contains(c) else { continue }
            if shapes[c.key] == nil { shapes[c.key] = s; if at == c, leg == nil { trace(c) } }
        }
    }
    func shape(_ c: TripCity?) -> CityShape? { c.flatMap { misfits.contains($0.key) ? nil : shapes[$0.key] } }
    /// Once around the city, then softly filled. Nothing waits for it.
    private func trace(_ c: TripCity) {
        tracing?.cancel(); outline = nil
        guard let s = shape(c), kept == 0 else { return }
        outline = Drawn(shape: s)
        tracing = Task {
            if !still { try? await Task.sleep(for: .seconds(0.25)) }
            for _ in 0..<50 where !visible && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(30)) }
            let from = Date.now
            var closed = still
            while !Task.isCancelled, outline != nil {
                let t = Date.now.timeIntervalSince(from), run = still ? min(1.3, t / 0.25 * 1.3) : t < 0.9 ? t / 0.9 : min(1.3, 1 + (t - 0.9))
                outline?.run = run
                if run >= 1, !closed { closed = true; if count < 3 { feel(0, 0.3) } }
                if run >= 1.3 { return }
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }
    private func fadeOutline() {
        tracing?.cancel()
        guard outline != nil else { return }
        tracing = Task {
            let from = Date.now
            while !Task.isCancelled {
                let left = 1 - Date.now.timeIntervalSince(from) / 0.3
                guard left > 0 else { outline = nil; return }
                outline?.strength = left
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }
    /// The cities, once they're all known. What's on the map stays.
    func meet(_ cities: [TripCity]) {
        self.cities = cities
        objectWillChange.send()
        Task { await load() }
    }
    func pause() { running = false }

    func go(to c: TripCity) {
        withAnimation(Weight.fade) { at = c; count = 0; kept = 0 }
        zoomed = .now
        trace(c)
    }
    /// Out until both cities are in sight, the line from one to the other, and in again.
    func fly(to c: TripCity) async {
        guard let a = at, a != c else { return go(to: c) }
        flown = 0; feel(0.4, 0.4); fadeOutline()
        withAnimation(Weight.fade) { leg = Leg(from: a, to: c); count = 0; kept = 0 }
        await rest(0.5)
        let from = Date.now
        while !still, flown < 1, !Task.isCancelled {
            flown = ease(.now, from, 0.75)
            try? await Task.sleep(for: .milliseconds(30))
        }
        flown = 1
        await rest(still ? 0.5 : 0.05)
        guard !Task.isCancelled else { return }
        go(to: c)
        withAnimation(Weight.fade) { leg = nil }
    }
    /// Every city has been seen; only the order of the days is left.
    func wrapUp() { withAnimation(Weight.fade) { routed = true } }
    func drop(_ s: TripSpot, city c: TripCity) {
        guard at == c, leg == nil, !dots.contains(where: { $0.city == c && $0.spot.id == s.id }) else { return }
        dots.append(Dot(spot: s, city: c, born: still ? .now : max(.now, (zoomed ?? .now).addingTimeInterval(covered ? 0.9 : 0.4))))
        if let n = s.photo { Task { _ = await TripFaces.shared.image(s.id, n) } }
        withAnimation(Weight.fade) { count += 1 }
        if count % 3 == 1 { feel(0.75, 0.3) }   // one in three: a patter, not a buzz
        if let o = shape(c), !Self.fits(o, dots.filter { $0.city == c }.map(\.spot)) { misfits.insert(c.key); fadeOutline() }
    }
    private static func fits(_ o: CityShape, _ s: [TripSpot]) -> Bool {
        #if DEBUG
        if Launch.has("-tripOutside"), s.count >= 4 { return false }   // tests: as if the places lay elsewhere
        #endif
        return o.fits(s.map { .init(lat: $0.lat, lng: $0.lng) })
    }

    /// The ones without the votes go down, the chosen ones stand up.
    func settle(_ c: TripCity, chosen: [TripSpot]) async {
        if outline != nil, shape(c) != nil { tracing?.cancel(); outline?.run = 1.3 }   // already done here: the whole line at once
        await rest(max(0.1, min(0.8, (dots.last?.born ?? .now).timeIntervalSinceNow + 0.45)))
        let ids = Set(chosen.map(\.id)), now = Date.now
        var n = 0
        for i in dots.indices where dots[i].city == c {
            if ids.contains(dots[i].spot.id) {
                dots[i].stood = now.addingTimeInterval(still ? 0 : 0.1 + Double(n) * 0.03)
                n += 1
            } else { dots[i].sunk = now.addingTimeInterval(still ? 0 : Double(i % 7) * 0.03) }
        }
        withAnimation(Weight.settle) { kept = n }
        if n > 0 { feel(0.45, 0.8) }
        await rest(0.75 + Double(min(n, 12)) * 0.03)
        dots.removeAll { $0.city == c && $0.sunk != nil }
        objectWillChange.send()
    }
    /// The chosen places where they are, for a trip shown on its city's map.
    private func stand(_ t: BuiltTrip) {
        guard let c = cities.first else { return }
        for s in t.days.flatMap(\.meals).filter({ $0.city == c }).compactMap(\.spot) where !dots.contains(where: { $0.spot.id == s.id }) {
            dots.append(Dot(spot: s, city: c, born: .distantPast, stood: .distantPast))
        }
    }
    /// A trip opened again: the map as it was left, already flat.
    func show(_ t: BuiltTrip) {
        begin(country: t.country, cities: t.cities, outlines: false)
        let past = Date.now.addingTimeInterval(-30)
        if cities.count == 1 { stand(t); zoomed = past }
        began = past; routed = true; running = false
        objectWillChange.send()
    }
    private func feel(_ after: Double, _ strength: Double) {
        guard !still else { return }
        Task { try? await Task.sleep(for: .seconds(after)); if running { Haptics.impact(strength > 0.6 ? .heavy : .soft, strength) } }
    }
    private func rest(_ s: Double) async { try? await Task.sleep(for: .seconds(still ? min(s, 0.6) : s)) }

    func ease(_ t: Date, _ from: Date?, _ d: Double) -> Double {
        guard let from else { return 0 }
        let x = max(0, min(1, t.timeIntervalSince(from) / d))
        if still { return t >= from ? 1 : 0 }
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

}

/// Round pictures for the trip, cut and decoded once, then shared by the build and the day cards so neither loads twice.
@MainActor
final class TripFaces {
    static let shared = TripFaces()
    private var done: [String: UIImage] = [:]
    func ready(_ id: String) -> UIImage? { done[id] }
    func image(_ id: String, _ file: String) async -> UIImage? {
        if let i = done[id] { return i }
        guard let i = await Task.detached(priority: .userInitiated, operation: { () -> UIImage? in
            guard let src = Photos.load(file) else { return nil }
            let s: CGFloat = 56, z = max(s / src.size.width, s / src.size.height), w = src.size.width * z, h = src.size.height * z
            return UIGraphicsImageRenderer(size: CGSize(width: s, height: s)).image { _ in
                UIBezierPath(ovalIn: CGRect(x: 0, y: 0, width: s, height: s)).addClip()
                src.draw(in: CGRect(x: (s - w) / 2, y: (s - h) / 2, width: w, height: h))
            }.preparingForDisplay()
        }).value else { return nil }
        done[id] = i
        return i
    }
}

/// A spot in a row: its photo, or its kind's colour, in the square every row in the app uses.
struct TripFace: View {
    let spot: TripSpot
    var size: CGFloat = 52
    @State private var image: UIImage?
    private var place: Place { Place(id: spot.id, name: spot.name, experience: Experience(rawValue: spot.kind) ?? .restaurant, cuisine: "", area: "", lat: spot.lat, lng: spot.lng) }
    var body: some View {
        Group {
            if let i = image ?? TripFaces.shared.ready(spot.id) { Color.clear.overlay(Image(uiImage: i).resizable().scaledToFill()).clipShape(Corner.shape(Corner.small)) }
            else { PlaceThumb(place: place, corner: Corner.small) }
        }
        .frame(width: size, height: size)
        .task(id: spot.id) {
            guard TripFaces.shared.ready(spot.id) == nil else { return }
            if let f = spot.photo { image = await TripFaces.shared.image(spot.id, f) }
        }
        .accessibilityHidden(true)
    }
}
struct TripKind: View {
    let kind: String
    var body: some View {
        GeometryReader { g in
            ZStack {
                Circle().fill(Ember.deckB)
                ExperienceIcon(experience: Experience(rawValue: kind) ?? .restaurant, color: Ember.ink).frame(width: g.size.width * 0.4, height: g.size.width * 0.4)
            }
        }
    }
}

struct TripScene: View {
    @ObservedObject var model: TripSceneModel
    /// On a card, the map runs to its edges; on a page it's a card of its own.
    var onCard = false
    var body: some View {
        GeometryReader { g in
            Group {
                if model.cities.count == 1, let c = model.cities.first, c.lat != nil { TripCityMap(model: model, city: c).id(c.key) }
                else if model.cities.contains(where: { $0.lat != nil }) { TripRouteMap(cities: model.cities, onCard: onCard).id(model.cities.map(\.key)) }
            }
            .clipShape(onCard ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: Corner.hero, topTrailingRadius: Corner.hero, style: .continuous)) : AnyShape(Corner.shape(Corner.card)))
            .padding(.horizontal, onCard ? 0 : Theme.margin)
            .frame(height: g.size.height)
            .transition(.opacity.animation(.easeInOut(duration: 0.2)))
        }
        .accessibilityHidden(true)
    }
}

/// A trip to several cities, on the real map: the same dotted line that was flown while it was made.
private struct TripRouteMap: View {
    let cities: [TripCity]
    /// On a small card Apple's map blows the dots up to blobs as big as the cities, so there it's one line.
    var onCard = false
    var body: some View {
        GeometryReader { g in
            let stops = cities.compactMap { c in c.point.map { (c, $0) } }
            let ways = zip(stops, stops.dropFirst()).map { TripBuildMap.way($0.1, $1.1) }
            let all = ways.isEmpty ? stops.map(\.1.coordinate) : ways.flatMap { $0 }.map(\.coordinate)
            // The names hang under the cities, clear of Apple's mark.
            let rect = PinFrame.rect(all, in: g.size, clear: CGRect(x: 60, y: 28, width: max(80, g.size.width - 120), height: max(40, g.size.height - 28 - 64)))
            Map(initialPosition: .rect(rect), interactionModes: []) {
                ForEach(Array(ways.enumerated()), id: \.offset) { _, w in MapPolyline(points: w).stroke(Ember.ink, style: onCard ? StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round) : TripBuildMap.dotted) }
                ForEach(stops, id: \.0.key) { c, p in Annotation("", coordinate: p.coordinate, anchor: .center) { TripStop(name: c.shown) } }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
        }
    }
}

/// A city on the way: a dot, with its name under it.
struct TripStop: View {
    var name: String?
    var there = true
    var body: some View {
        Circle().fill(there ? Ember.ember : .white).overlay(Circle().strokeBorder(there ? .white : Ember.ember, lineWidth: 2.5)).frame(width: 16, height: 16)
            .overlay(alignment: .top) {
                if let name {
                    Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 4).background(Theme.ground, in: Capsule()).offset(y: 22)
                }
            }
    }
}

/// A city on its real map, the same one Home has: every place found is a dot where it is, and the chosen ones stand up as pins.
private struct TripCityMap: View {
    @ObservedObject var model: TripSceneModel
    let city: TripCity
    @State private var camera: MapCameraPosition = .automatic
    @State private var held: MKMapRect?

    private struct Look: Equatable { var size: CGSize; var found: Int; var chosen: Int }
    private var here: [TripSceneModel.Dot] { model.dots.filter { $0.city == city } }

    var body: some View {
        GeometryReader { g in
            let all = here, chosen = all.filter { $0.stood != nil }
            let pin: CGFloat = g.size.height < 180 ? 32 : 40, rect = frame(chosen.isEmpty ? all : chosen, g.size, pin)
            let heads = pictured(chosen, rect, g.size, pin)
            Map(position: $camera, interactionModes: []) {
                ForEach(all, id: \.spot.id) { d in
                    Annotation("", coordinate: d.spot.at, anchor: .center) {
                        // One the pins have no room for stays a dot.
                        let gone = d.sunk != nil || heads.contains(d.spot.id)
                        TripLanding(when: d.born, still: model.still) {
                            Circle().fill(Ember.ember).overlay(Circle().strokeBorder(.white, lineWidth: 1.5)).frame(width: 12, height: 12)
                        }
                        .opacity(gone ? 0 : 1).animation(Weight.fade, value: gone)
                    }
                }
                // Back to front, so a nearer head sits over a further one.
                ForEach(chosen.filter { heads.contains($0.spot.id) }.sorted { $0.spot.lat > $1.spot.lat }, id: \.spot.id) { d in
                    Annotation("", coordinate: d.spot.at, anchor: .bottom) {
                        TripLanding(when: d.stood ?? .distantPast, still: model.still) { TripPin(spot: d.spot, size: pin) }
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            .onChange(of: Look(size: g.size, found: all.count, chosen: chosen.count), initial: true) { was, now in
                guard now.size.width > 0, now.size.height > 0 else { return }
                let moves = model.running && !model.still
                if held == nil, moves {
                    // Coming in from the country: from further out, down to the city.
                    camera = .rect(rect.insetBy(dx: -rect.width * 1.5, dy: -rect.height * 1.5))
                    withAnimation(.smooth(duration: 1.1)) { camera = .rect(rect) }
                } else if moves, was.size == now.size, now.chosen == 0, let h = held, all.allSatisfy({ h.contains(MKMapPoint($0.spot.at)) }) {
                    return   // While places arrive, the map only moves for one that's off it.
                } else if moves, was.size == now.size {
                    withAnimation(.smooth(duration: 0.9)) { camera = .rect(rect) }
                } else { camera = .rect(rect) }
                held = rect
            }
        }
    }

    private func frame(_ dots: [TripSceneModel.Dot], _ size: CGSize, _ pin: CGFloat) -> MKMapRect {
        guard !dots.isEmpty else {
            let r = PinFrame.rect(.init(center: .init(latitude: city.lat ?? 0, longitude: city.lng ?? 0), latitudinalMeters: 9_000, longitudinalMeters: 9_000))
            let k = max(r.width / max(1, size.width), r.height / max(1, size.height))
            return MKMapRect(x: r.midX - size.width * k / 2, y: r.midY - size.height * k / 2, width: size.width * k, height: size.height * k)
        }
        // A pin's head needs room above it, and Apple's mark stays in sight below.
        let top = StandingPin.height(pin) + 8, side = pin / 2 + 12
        return PinFrame.rect(dots.map(\.spot.at), in: size, clear: CGRect(x: side, y: top, width: max(40, size.width - side * 2), height: max(30, size.height - top - 24)))
    }
    /// The ones with room for their picture, in the order of the trip.
    private func pictured(_ dots: [TripSceneModel.Dot], _ rect: MKMapRect, _ size: CGSize, _ pin: CGFloat) -> Set<String> {
        guard size.width > 0 else { return [] }
        let k = rect.width / size.width
        var taken: [MKMapPoint] = [], ids: Set<String> = []
        for d in dots {
            let p = MKMapPoint(d.spot.at)
            if taken.contains(where: { abs($0.x - p.x) < pin * k && abs($0.y - p.y) < StandingPin.height(pin) * 0.9 * k }) { continue }   // No head over another: the rest stay dots.
            taken.append(p); ids.insert(d.spot.id)
        }
        return ids
    }
}

/// The build: one real map over the whole page. A city, its places falling in, the ones that made it standing up, and a line
/// to the next city. `foot`: how much of the bottom the words take, kept clear of pins.
struct TripBuildMap: View {
    @ObservedObject var model: TripSceneModel
    let foot: CGFloat
    /// What's under the status bar and the back button.
    let top: CGFloat
    @State private var camera: MapCameraPosition = .automatic
    @State private var held: MKMapRect?
    @State private var opened = false
    /// The first city's streets are here. Until then Apple's map is an empty grey grid.
    @State private var drawn = false
    /// The map between two cities, as a picture: ready before it's needed, so flying never waits for Apple's map.
    private struct Shot { let whole: UIImage, upper: UIImage, rect: MKMapRect, scale: Double }
    @State private var shots: [String: Shot] = [:]
    /// Each next city as its map will first show it. It's under the flight when that fades, and goes once the real one has
    /// drawn, which looks the same: Apple's empty grid is never seen in between.
    private struct Cover { let image: UIImage, rect: MKMapRect }
    @State private var covers: [String: Cover] = [:]
    @State private var cover: String?
    /// The one on screen, kept while it fades.
    private func shot(_ l: TripSceneModel.Leg?) -> Shot? { l.flatMap { shots[$0.from.key + $0.to.key] } }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var display

    private struct Look: Equatable { var size: CGSize; var foot: CGFloat; var at: String?; var leg: TripSceneModel.Leg?; var found: Int; var chosen: Int; var shaped: Bool; var close: Bool; var covered: Bool }
    private let pin: CGFloat = 40
    /// Tests: always hold the whole city until the places are chosen.
    private var closer: Bool? {
        #if DEBUG
        if Launch.has("-tripWide") { return false }
        #endif
        return nil
    }

    var body: some View {
        GeometryReader { g in
            let clear = CGSize(width: g.size.width, height: max(200, g.size.height - foot - top))
            let city = model.leg == nil ? model.at : nil
            let here = model.dots.filter { $0.city == city }, chosen = here.filter { $0.stood != nil }
            // With its outline the city is framed whole, until the chosen ones stand up.
            let shaped = model.shape(city) != nil
            // Places close together in a big city: once the line is round it, in to where they are. The outline stays drawn.
            let close = shaped && (model.outline?.run ?? 0) >= 1 && here.count >= 3 && (closer ?? (frame(city, here, clear).width < frame(city, [], clear).width * 0.5))
            let rect = frame(city, chosen.isEmpty ? (shaped && !close ? [] : here) : chosen, clear), heads = pictured(chosen, rect, clear)
            Map(position: $camera, interactionModes: []) {
                if let o = model.outline { outline(o) }
                // The city itself, until its own places stand there.
                if let c = city ?? (model.leg == nil ? model.cities.first : nil), chosen.isEmpty, let at = c.point {
                    Annotation("", coordinate: at.coordinate, anchor: .center) {
                        // Apple Maps can take its time: something on the page always moves.
                        stop(nil, there: true).phaseAnimator([1, 1.35]) { v, k in v.scaleEffect(model.still ? 1 : k) } animation: { _ in .easeInOut(duration: 0.8) }
                    }
                }
                ForEach(here, id: \.spot.id) { d in
                    Annotation("", coordinate: d.spot.at, anchor: .center) {
                        let gone = d.sunk != nil || heads.contains(d.spot.id)
                        TripLanding(when: d.born, still: model.still) {
                            Circle().fill(Ember.ember).overlay(Circle().strokeBorder(.white, lineWidth: 1.5)).frame(width: 12, height: 12)
                        }
                        .opacity(gone ? 0 : 1).animation(Weight.fade, value: gone)
                    }
                }
                ForEach(chosen.filter { heads.contains($0.spot.id) }.sorted { $0.spot.lat > $1.spot.lat }, id: \.spot.id) { d in
                    Annotation("", coordinate: d.spot.at, anchor: .bottom) {
                        TripLanding(when: d.stood ?? .distantPast, still: model.still) { TripPin(spot: d.spot, size: pin) }
                    }
                }
                // Only when there's no picture of it: drawn twice, the two are seen through each other.
                if let l = model.leg, shot(l) == nil, let a = l.from.point, let b = l.to.point {
                    let way = Self.way(a, b), done = max(2, Int(Double(way.count) * model.flown))
                    MapPolyline(points: Array(way.prefix(done))).stroke(Ember.ink, style: Self.dotted)
                    Annotation("", coordinate: a.coordinate, anchor: .center) { stop(l.from.shown, there: true) }
                    Annotation("", coordinate: b.coordinate, anchor: .center) { stop(l.to.shown, there: model.flown >= 1) }
                    if model.flown > 0, model.flown < 1 {
                        Annotation("", coordinate: way[done - 1].coordinate, anchor: .center) { traveller(a, b, way, done) }
                    }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .safeAreaPadding(.init(top: top, leading: 0, bottom: foot, trailing: 0))   // Apple's mark stays in sight above the words.
            .overlay {
                if let c = cover.flatMap({ covers[$0] }) { Image(uiImage: c.image).resizable().frame(width: g.size.width, height: g.size.height).transition(.opacity) }
                if let l = model.leg, let s = shot(l), let a = l.from.point, let b = l.to.point {
                    flight(l, s, a, b, g.size)
                        .transition(model.still ? .opacity : .asymmetric(insertion: .scale(scale: 1.2, anchor: unit(a, s, g.size)).combined(with: .opacity), removal: .scale(scale: 1.2, anchor: unit(b, s, g.size)).combined(with: .opacity)))
                }
            }
            .clipped()
            // Before the first city is known there's nothing to look at yet, least of all the wrong place.
            .onChange(of: drawn, initial: true) { model.visible = $1 }
            .opacity(model.cities.first?.lat == nil || !drawn ? 0 : 1).animation(.easeOut(duration: 0.3), value: drawn)
            .task(id: "\(model.cities.first?.key ?? "")\(model.cities.first?.lat != nil)\(Int(g.size.width))") { await draw(clear) }
            .animation(.easeInOut(duration: model.still ? 0.25 : 0.5), value: model.leg)
            .allowsHitTesting(false)
            .task(id: model.cities.map(\.key).joined() + "\(Int(g.size.width))") { await fetch(g.size, clear) }
            .task(id: model.cities.map(\.key).joined() + "\(model.shapes.count) \(Int(g.size.width)) \(Int(foot))") { await paint(g.size, clear) }
            .onChange(of: Look(size: g.size, foot: foot, at: model.at?.key, leg: model.leg, found: here.count, chosen: chosen.count, shaped: shaped, close: close, covered: cover != nil), initial: true) { was, now in
                guard now.size.width > 0 else { return }
                if let l = now.leg, let a = l.from.point, let b = l.to.point {
                    let r = between(a, b, clear)
                    guard was.leg != now.leg || was.size != now.size else { return }
                    guard shot(l) != nil else { return move(to: r, 0.75) }
                    // Behind the picture the next city gets ready.
                    let there = frame(l.to, [], clear)
                    Task {
                        try? await Task.sleep(for: .seconds(0.55))
                        guard model.leg == l else { return }
                        held = there; camera = .rect(there)
                        if let c = covers[l.to.key], same(c.rect, there) { cover = l.to.key; model.covered = true; model.visible = false }
                    }
                    return
                }
                if was.leg != nil, cover != nil {
                    // The flight fades first, then the picture: by then the map has had well over a second.
                    Task {
                        try? await Task.sleep(for: .seconds(0.55))
                        withAnimation(.easeInOut(duration: 0.3)) { cover = nil }
                        model.visible = drawn
                        try? await Task.sleep(for: .seconds(0.3))
                        model.covered = false
                    }
                    return
                }
                if now.covered { return }
                if held == nil {
                    // Coming in: from a little further out.
                    if !opened { opened = true; camera = .rect(now.at == nil || model.still ? rect : rect.insetBy(dx: -rect.width * 0.6, dy: -rect.height * 0.6)) }
                    if now.at != nil { move(to: rect, 1.0) }
                } else if was.at == now.at, was.leg == nil, was.size == now.size, was.shaped == now.shaped, was.close == now.close, now.chosen == 0, let h = held, (shaped && !close) || here.count(where: { !h.contains(MKMapPoint($0.spot.at)) }) * 3 <= here.count {
                    return   // While places arrive, the map holds still, unless a good part of them is off it.
                } else { move(to: rect, was.at == now.at && was.leg == nil ? 0.7 : 0.9) }
            }
        }
        .accessibilityHidden(true)
    }

    /// Shown once its streets are in the phone's own store of maps, and within a second whatever happens.
    private func draw(_ clear: CGSize) async {
        guard !drawn, clear.width > 0, let c = model.cities.first, c.lat != nil else { return }
        await model.load()
        let o = MKMapSnapshotter.Options()
        o.mapRect = frame(c, [], clear); o.size = clear
        o.traitCollection = UITraitCollection { $0.userInterfaceStyle = scheme == .dark ? .dark : .light; $0.displayScale = display }
        let m = MKStandardMapConfiguration(); m.pointOfInterestFilter = .excludingAll; o.preferredConfiguration = m
        Task { _ = try? await MKMapSnapshotter(options: o).start(); drawn = true }
        try? await Task.sleep(for: .seconds(0.8))
        drawn = true
    }
    /// The maps still to come are fetched while this city is on: flying out never shows an empty grid.
    private func fetch(_ size: CGSize, _ clear: CGSize) async {
        guard size.width > 0 else { return }
        await model.load()
        // Each city with what lies around it, as near as it's shown and from further out, so moving or widening the map for its places
        // finds the streets already there. Only the phone's own store of maps needs it.
        for c in model.cities where c.lat != nil { for near in [true, false] {
            let r = frame(c, [], clear), o = MKMapSnapshotter.Options()
            o.mapRect = r.insetBy(dx: -r.width * 0.5, dy: -r.height * 0.5); o.size = near ? CGSize(width: clear.width * 2, height: clear.height * 2) : clear
            o.traitCollection = UITraitCollection { $0.userInterfaceStyle = scheme == .dark ? .dark : .light; $0.displayScale = near ? 1 : display }
            let m = MKStandardMapConfiguration(); m.pointOfInterestFilter = .excludingAll; o.preferredConfiguration = m
            Task { _ = try? await MKMapSnapshotter(options: o).start() }
        } }
        for (a, b) in zip(model.cities, model.cities.dropFirst()) {
            guard let p = a.point, let q = b.point else { continue }
            let r = between(p, q, clear), k = r.width / clear.width, high = top + clear.height
            func picture(_ height: CGFloat) async -> UIImage? {
                let o = MKMapSnapshotter.Options()
                o.mapRect = MKMapRect(x: r.minX, y: r.minY - top * k, width: r.width, height: height * k)
                o.size = CGSize(width: size.width, height: height)
                o.traitCollection = UITraitCollection { $0.userInterfaceStyle = scheme == .dark ? .dark : .light; $0.displayScale = display }
                let c = MKStandardMapConfiguration(); c.pointOfInterestFilter = .excludingAll; o.preferredConfiguration = c
                return try? await MKMapSnapshotter(options: o).start().image
            }
            // The upper one again, ending where the words begin: that's where Apple's mark has to be seen.
            // Too late for this one: it doesn't change halfway.
            guard let whole = await picture(size.height), let upper = await picture(high), !Task.isCancelled, model.leg?.from != a else { continue }
            shots[a.key + b.key] = Shot(whole: whole, upper: upper, rect: MKMapRect(x: r.minX, y: r.minY - top * k, width: r.width, height: size.height * k), scale: k)
        }
    }
    private func same(_ a: MKMapRect, _ b: MKMapRect) -> Bool { let e = b.width * 0.002; return abs(a.minX - b.minX) < e && abs(a.minY - b.minY) < e && abs(a.width - b.width) < e }
    /// The next cities, each exactly as big and where the live map puts it.
    private func paint(_ size: CGSize, _ clear: CGSize) async {
        guard size.width > 0 else { return }
        await model.load()
        for c in model.cities.dropFirst() where c.lat != nil {
            let r = frame(c, [], clear), k = r.width / clear.width, o = MKMapSnapshotter.Options()
            if let had = covers[c.key], same(had.rect, r) { continue }
            o.mapRect = MKMapRect(x: r.minX, y: r.minY - top * k, width: r.width, height: size.height * k); o.size = size
            o.traitCollection = UITraitCollection { $0.userInterfaceStyle = scheme == .dark ? .dark : .light; $0.displayScale = display }
            let m = MKStandardMapConfiguration(); m.pointOfInterestFilter = .excludingAll; o.preferredConfiguration = m
            guard let i = try? await MKMapSnapshotter(options: o).start().image, !Task.isCancelled else { continue }
            covers[c.key] = Cover(image: i, rect: r)
        }
    }
    private func unit(_ p: MKMapPoint, _ s: Shot, _ size: CGSize) -> UnitPoint { UnitPoint(x: (p.x - s.rect.minX) / s.rect.width, y: (p.y - s.rect.minY) / s.rect.height) }
    /// The picture, the two cities and the dotted line between them.
    private func flight(_ l: TripSceneModel.Leg, _ s: Shot, _ a: MKMapPoint, _ b: MKMapPoint, _ size: CGSize) -> some View {
        func on(_ p: MKMapPoint) -> CGPoint { CGPoint(x: (p.x - s.rect.minX) / s.scale, y: (p.y - s.rect.minY) / s.scale) }
        let way = Self.way(a, b), done = max(2, Int(Double(way.count) * model.flown))
        return ZStack(alignment: .topLeading) {
            Image(uiImage: s.whole).resizable().frame(width: size.width, height: size.height)
            Image(uiImage: s.upper).resizable().frame(width: size.width, height: s.upper.size.height)
            Path { p in p.addLines(way.prefix(done).map(on)) }.stroke(Ember.ink, style: Self.dotted)
            stop(l.from.shown, there: true).position(on(a))
            stop(l.to.shown, there: model.flown >= 1).position(on(b))
            if model.flown > 0, model.flown < 1 { traveller(a, b, way, done).position(on(way[done - 1])) }
        }
        .frame(width: size.width, height: size.height)
    }
    /// The largest piece is drawn and islands fade in with it. The soft fill is there from the start and never changes:
    /// Apple's map goes blank for a moment when a filled shape is added to it, so that happens before the city is on screen.
    @MapContentBuilder private func outline(_ o: TripSceneModel.Drawn) -> some MapContent {
        let run = model.still ? 1 : min(1, o.run), seen = o.strength * (model.still ? o.run / 1.3 : 1)
        let line = StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round)
        ForEach(Array(o.shape.rings.enumerated()), id: \.offset) { i, r in
            let way = r.map { MKMapPoint(.init(latitude: $0.lat, longitude: $0.lng)) }, whole = way + way.prefix(1)
            MapPolygon(points: way).foregroundStyle(Ember.ember.opacity(0.1))
            MapPolyline(points: i == 0 ? Array(whole.prefix(max(2, Int(Double(whole.count) * run)))) : whole)
                .stroke(Ember.ember.opacity(i == 0 ? seen : seen * run), style: line)
        }
    }
    private func move(to r: MKMapRect, _ s: Double) {
        held = r
        if model.still { camera = .rect(r) } else { withAnimation(.smooth(duration: s)) { camera = .rect(r) } }
    }
    private func stop(_ name: String?, there: Bool) -> some View { TripStop(name: name, there: there) }
    /// A plane when it's far, a dot when it's a train ride.
    @ViewBuilder private func traveller(_ a: MKMapPoint, _ b: MKMapPoint, _ way: [MKMapPoint], _ done: Int) -> some View {
        if a.distance(to: b) > 400_000 {
            let p = way[max(0, done - 2)], q = way[done - 1]
            Image(systemName: "airplane").font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .rotationEffect(.radians(atan2(q.y - p.y, q.x - p.x)))
                .frame(width: 34, height: 34).background(Ember.ember, in: Circle()).overlay(Circle().strokeBorder(.white, lineWidth: 2))
        } else { Circle().fill(Ember.ember).overlay(Circle().strokeBorder(.white, lineWidth: 2)).frame(width: 14, height: 14) }
    }
    /// A gentle bow, not a ruler's line.
    static let dotted = StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [0.1, 12])
    static func way(_ a: MKMapPoint, _ b: MKMapPoint) -> [MKMapPoint] {
        let c = MKMapPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.18, y: (a.y + b.y) / 2 - (b.x - a.x) * 0.18)
        return (0...48).map { i in
            let t = Double(i) / 48, u = 1 - t
            return MKMapPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        }
    }
    private func between(_ a: MKMapPoint, _ b: MKMapPoint, _ size: CGSize) -> MKMapRect {
        PinFrame.rect(Self.way(a, b).map(\.coordinate), in: size, clear: CGRect(x: 64, y: 72, width: max(80, size.width - 128), height: max(80, size.height - 160)))
    }
    private func frame(_ city: TripCity?, _ dots: [TripSceneModel.Dot], _ size: CGSize) -> MKMapRect {
        let c = city ?? model.cities.first
        guard !dots.isEmpty else {
            if let o = model.shape(c) {
                return PinFrame.rect([.init(latitude: o.south, longitude: o.west), .init(latitude: o.north, longitude: o.east)], in: size, clear: CGRect(x: 24, y: 24, width: max(80, size.width - 48), height: max(80, size.height - 48)))
            }
            let r = PinFrame.rect(.init(center: .init(latitude: c?.lat ?? 0, longitude: c?.lng ?? 0), latitudinalMeters: 16_000, longitudinalMeters: 16_000))
            let k = max(r.width / max(1, size.width), r.height / max(1, size.height))
            return MKMapRect(x: r.midX - size.width * k / 2, y: r.midY - size.height * k / 2, width: size.width * k, height: size.height * k)
        }
        let top = StandingPin.height(pin) + 16, side = pin / 2 + 16
        return PinFrame.rect(dots.map(\.spot.at), in: size, clear: CGRect(x: side, y: top, width: max(40, size.width - side * 2), height: max(60, size.height - top - 36)))
    }
    private func pictured(_ dots: [TripSceneModel.Dot], _ rect: MKMapRect, _ size: CGSize) -> Set<String> {
        guard size.width > 0 else { return [] }
        let k = rect.width / size.width
        var taken: [MKMapPoint] = [], ids: Set<String> = []
        for d in dots {
            let p = MKMapPoint(d.spot.at)
            if taken.contains(where: { abs($0.x - p.x) < pin * k && abs($0.y - p.y) < StandingPin.height(pin) * 0.9 * k }) { continue }   // No head over another: the rest stay dots.
            taken.append(p); ids.insert(d.spot.id)
        }
        return ids
    }
}
extension TripCity { var point: MKMapPoint? { lat.flatMap { a in lng.map { MKMapPoint(.init(latitude: a, longitude: $0)) } } } }

/// Comes down onto its spot once, when its time comes. One that landed before this map opened is simply there.
private struct TripLanding<Content: View>: View {
    let when: Date
    let still: Bool
    @ViewBuilder var content: Content
    @State private var shown = false
    var body: some View {
        let up = shown || still || when < .now.addingTimeInterval(-1)
        content
            .scaleEffect(up ? 1 : 0.2, anchor: .bottom).offset(y: up ? 0 : -18).opacity(up ? 1 : 0)
            .onAppear { if !up { withAnimation(Weight.settle.delay(max(0, when.timeIntervalSinceNow))) { shown = true } } }
    }
}

/// A chosen place standing on its spot, with the picture the rest of the trip shows for it once there is one.
struct TripPin: View {
    let spot: TripSpot
    let size: CGFloat
    @State private var image: UIImage?
    var body: some View {
        let kind = Experience(rawValue: spot.kind) ?? .restaurant
        StandingPin(face: .want(kind), size: size, photo: image ?? TripFaces.shared.ready(spot.id), photoKey: spot.id)
            .task(id: spot.id) {
                guard TripFaces.shared.ready(spot.id) == nil else { return }
                if let f = spot.photo { image = await TripFaces.shared.image(spot.id, f) }
                if image == nil {
                    let p = Place(id: spot.id, name: spot.name, experience: kind, cuisine: "", area: "", lat: spot.lat, lng: spot.lng)
                    image = await PlaceImages.shared.image(for: p, size: CGSize(width: 168, height: 168))
                }
            }
    }
}
extension TripSpot { var at: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) } }
#endif
