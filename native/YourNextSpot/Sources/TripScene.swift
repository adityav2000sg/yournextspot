import MapKit
import SwiftUI

#if !APPCLIP
// MARK: - A trip on the map: being built, on real maps all the way, and finished, as its country with the route

/// Country outlines from Natural Earth (public domain), simplified: rings of longitude and latitude in thousandths.
enum TripOutline {
    private static let all: [String: [[Int]]] = Bundle.main.url(forResource: "outlines", withExtension: "json").flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONDecoder().decode([String: [[Int]]].self, from: $0) } ?? [:]

    static func inside(_ x: Double, _ y: Double, _ r: [CGPoint]) -> Bool {
        var j = r.count - 1, hit = false
        for i in r.indices { if (r[i].y > y) != (r[j].y > y), x < (r[j].x - r[i].x) * (y - r[i].y) / (r[j].y - r[i].y) + r[i].x { hit.toggle() }; j = i }
        return hit
    }
    /// The mainland, whatever sits close to it, and any island they're going to. Not Guiana for a week in Paris.
    static func rings(_ country: String, cities: [CGPoint]) -> [[CGPoint]] {
        let r = (all[country] ?? []).map { a in stride(from: 0, to: a.count - 1, by: 2).map { CGPoint(x: Double(a[$0]) / 1000, y: Double(a[$0 + 1]) / 1000) } }
        // Singapore, Macau: a handful of points, nothing anyone would recognise. Those open on the city itself instead.
        guard let main = r.first, r.reduce(0, { $0 + $1.count }) >= 20 || r.count > 1 else { return [] }
        func box(_ p: [CGPoint]) -> CGRect { let x = p.map(\.x), y = p.map(\.y); return CGRect(x: x.min()!, y: y.min()!, width: x.max()! - x.min()!, height: y.max()! - y.min()!) }
        let b = box(main), near = b.insetBy(dx: -b.width * 0.35, dy: -b.height * 0.35)
        return r.enumerated().filter { i, p in
            let q = box(p)
            return i == 0 || near.contains(q) || cities.contains { q.insetBy(dx: -0.2, dy: -0.2).contains($0) }
        }.map(\.element)
    }
}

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

    private(set) var country = ""
    private(set) var cities: [TripCity] = []
    private(set) var rings: [[CGPoint]] = []
    private(set) var dots: [Dot] = []
    private(set) var began: Date?
    /// Into a city, and back out.
    private(set) var zoomed: Date?, out: Date?, flat: Date?, ready: Date?
    /// The city whose map is up. A trip to one city stays on it: its outline alone would say less than its streets.
    var mapped: TripCity? { at ?? (rings.isEmpty || (routed && cities.count == 1) ? cities.first : nil) }
    private(set) var faces: [String: Image] = [:]

    func begin(country: String, cities: [TripCity]) {
        self.country = country; self.cities = cities
        rings = TripOutline.rings(country, cities: cities.map { CGPoint(x: $0.lng ?? 0, y: $0.lat ?? 0) })
        dots = []; count = 0; kept = 0; at = nil; zoomed = nil; out = nil; flat = nil; ready = nil; routed = false; leg = nil; flown = 0
        began = .now; running = !still
    }
    /// The cities, once they're all known, on a country that's already being drawn. What has been drawn stays.
    func meet(_ cities: [TripCity]) {
        self.cities = cities
        rings = TripOutline.rings(country, cities: cities.map { CGPoint(x: $0.lng ?? 0, y: $0.lat ?? 0) })
        objectWillChange.send()
    }
    func pause() { running = false }

    func go(to c: TripCity) {
        withAnimation(Weight.fade) { at = c; count = 0; kept = 0 }
        zoomed = .now; out = nil
    }
    /// Out until both cities are in sight, the line from one to the other, and in again.
    func fly(to c: TripCity) async {
        guard let a = at, a != c else { return go(to: c) }
        flown = 0; feel(0.6, 0.4)
        withAnimation(Weight.fade) { leg = Leg(from: a, to: c); count = 0; kept = 0 }
        await rest(0.7)
        let from = Date.now
        while !still, flown < 1, !Task.isCancelled {
            flown = ease(.now, from, 0.9)
            try? await Task.sleep(for: .milliseconds(30))
        }
        flown = 1
        await rest(still ? 0.6 : 0.15)
        guard !Task.isCancelled else { return }
        go(to: c)
        withAnimation(Weight.fade) { leg = nil }
    }
    /// Every city has been seen; only the order of the days is left.
    func wrapUp() { withAnimation(Weight.fade) { routed = true } }
    func drop(_ s: TripSpot, city c: TripCity) {
        guard at == c, leg == nil, !dots.contains(where: { $0.city == c && $0.spot.id == s.id }) else { return }
        dots.append(Dot(spot: s, city: c, born: still ? .now : max(.now, (zoomed ?? .now).addingTimeInterval(0.8))))
        if let n = s.photo { load(s.id, n) }
        withAnimation(Weight.fade) { count += 1 }
        if count % 3 == 1 { feel(0.75, 0.3) }   // one in three: a patter, not a buzz
    }

    /// The ones without the votes go down, the chosen ones stand up.
    func settle(_ c: TripCity, chosen: [TripSpot]) async {
        await rest(max(0.25, min(1, (dots.last?.born ?? .now).timeIntervalSinceNow + 0.35)))
        let ids = Set(chosen.map(\.id)), now = Date.now
        var n = 0
        for i in dots.indices where dots[i].city == c {
            if ids.contains(dots[i].spot.id) {
                dots[i].stood = now.addingTimeInterval(still ? 0 : 0.2 + Double(n) * 0.05)
                n += 1
            } else { dots[i].sunk = now.addingTimeInterval(still ? 0 : Double(i % 7) * 0.05) }
        }
        withAnimation(Weight.settle) { kept = n }
        if n > 0 { feel(0.45, 0.8) }
        await rest(1.1 + Double(min(n, 12)) * 0.05)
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
        begin(country: t.country, cities: t.cities)
        let past = Date.now.addingTimeInterval(-30)
        if rings.isEmpty || cities.count == 1 { stand(t); zoomed = past } else { out = past }
        began = past; flat = past; routed = true; running = false
        objectWillChange.send()
    }
    private func feel(_ after: Double, _ strength: Double) {
        guard !still else { return }
        Task { try? await Task.sleep(for: .seconds(after)); if running { Haptics.impact(strength > 0.6 ? .heavy : .soft, strength) } }
    }
    private func rest(_ s: Double) async { try? await Task.sleep(for: .seconds(still ? min(s, 0.6) : s)) }

    /// Decoded before it's drawn, so nothing hitches as it moves.
    private func load(_ id: String, _ file: String) { if let i = TripFaces.shared.ready(id) { faces[id] = Image(uiImage: i) } else { Task { if let i = await TripFaces.shared.image(id, file) { faces[id] = Image(uiImage: i) } } } }

    func ease(_ t: Date, _ from: Date?, _ d: Double) -> Double {
        guard let from else { return 0 }
        let x = max(0, min(1, t.timeIntervalSince(from) / d))
        if still { return t >= from ? 1 : 0 }
        return x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2
    }

    /// Where a point of the country sits on screen.
    struct Fit { let centre: CGPoint, k: Double, scale: Double, size: CGSize, tilt: Double
        func callAsFunction(_ lng: Double, _ lat: Double) -> CGPoint {
            CGPoint(x: size.width / 2 + (lng - centre.x) * k * scale, y: size.height / 2 - (lat - centre.y) * scale * tilt)
        }
    }
    func fit(_ size: CGSize, tilt: Double) -> Fit {
        let all = rings.flatMap { $0 } + cities.map { CGPoint(x: $0.lng ?? 0, y: $0.lat ?? 0) }
        guard let x0 = all.map(\.x).min(), let x1 = all.map(\.x).max(), let y0 = all.map(\.y).min(), let y1 = all.map(\.y).max() else { return Fit(centre: .zero, k: 1, scale: 1, size: size, tilt: tilt) }
        let k = cos((y0 + y1) / 2 * .pi / 180)
        return Fit(centre: CGPoint(x: (x0 + x1) / 2, y: (y0 + y1) / 2), k: k, scale: min(size.width * 0.8 / max(0.02, (x1 - x0) * k), size.height * 0.78 / max(0.02, y1 - y0)), size: size, tilt: tilt)
    }
    func point(_ c: TripCity, _ size: CGSize) -> CGPoint { fit(size, tilt: 1)(c.lng ?? 0, c.lat ?? 0) }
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

/// A spot as a round picture: theirs, the one the rest of the app shows for it, or its kind on a flat colour.
struct TripFace: View {
    let spot: TripSpot
    var size: CGFloat = 52
    @State private var image: UIImage?
    private var place: Place { Place(id: spot.id, name: spot.name, experience: Experience(rawValue: spot.kind) ?? .restaurant, cuisine: "", area: "", lat: spot.lat, lng: spot.lng) }
    var body: some View {
        Group {
            if let i = image ?? TripFaces.shared.ready(spot.id) { Image(uiImage: i).resizable().scaledToFill().clipShape(Circle()) } else { TripKind(kind: spot.kind) }
        }
        .frame(width: size, height: size)
        .task(id: spot.id) {
            guard TripFaces.shared.ready(spot.id) == nil else { return }
            if let f = spot.photo { image = await TripFaces.shared.image(spot.id, f) }
            #if !APPCLIP
            if image == nil { image = await PlaceImages.shared.image(for: place, size: CGSize(width: 168, height: 168)) }
            #endif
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
    /// On a card, the city's map runs to its edges; on a page it's a card of its own.
    var onCard = false
    var body: some View {
        GeometryReader { g in
            drawing
            if let c = model.mapped, c.lat != nil {
                TripCityMap(model: model, city: c)
                    .clipShape(onCard ? AnyShape(UnevenRoundedRectangle(topLeadingRadius: Corner.hero, topTrailingRadius: Corner.hero, style: .continuous)) : AnyShape(Corner.shape(Corner.card)))
                    .padding(.horizontal, onCard ? 0 : Theme.margin)
                    .padding(.bottom, onCard || model.flat != nil ? 0 : 20)   // the city's name comes right under it
                    .frame(height: g.size.height)
                    .animation(model.still ? nil : .easeInOut(duration: 0.8), value: model.flat)
                    .id(c.key)
                    .transition(.opacity.animation(.easeInOut(duration: model.still ? 0.2 : 0.8)))
            }
        }
        .accessibilityHidden(true)
    }
    private var drawing: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !model.running)) { t in
            Canvas(opaque: false, rendersAsynchronously: false) { g, size in
                draw(&g, size, t.date)
            } symbols: {
                ForEach(["restaurant", "coffee", "bar"], id: \.self) { TripKind(kind: $0).frame(width: 40, height: 40).tag($0) }
            }
        }
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ clock: Date) {
        guard let began = model.began, size.width > 1 else { return }
        // Paused, the clock stops with it: everything that has begun is finished.
        let t = model.running ? clock : Date.now.addingTimeInterval(60)
        let up = model.ease(t, began.addingTimeInterval(1.15), 1.1) * (1 - model.ease(t, model.flat, 0.8))
        let zoom = model.rings.isEmpty ? model.ease(t, began, 1.1) : model.ease(t, model.zoomed, 0.9) * (1 - model.ease(t, model.out, 0.9))
        let tilt = 1 - 0.42 * up
        if zoom < 1 { country(g, size, t, began, up: up, tilt: tilt, zoom: zoom) }
    }

    private func country(_ g: GraphicsContext, _ size: CGSize, _ t: Date, _ began: Date, up: Double, tilt: Double, zoom: Double) {
        var g = g
        let fit = model.fit(size, tilt: tilt)
        // Moving in: the country grows from the city they're going to, and clears.
        if zoom > 0 {
            let c = model.cities.first { $0 == model.at } ?? model.cities.last
            let p = c.map { fit($0.lng ?? 0, $0.lat ?? 0) } ?? CGPoint(x: size.width / 2, y: size.height / 2)
            let z = 1 + zoom * 2.6
            g.translateBy(x: p.x + (size.width / 2 - p.x) * zoom, y: p.y + (size.height / 2 - p.y) * zoom); g.scaleBy(x: z, y: z); g.translateBy(x: -p.x, y: -p.y)
            g.opacity = max(0, 1 - zoom * 1.5)
        }
        var shape = Path()
        for r in model.rings { shape.addLines(r.map { fit($0.x, $0.y) }); shape.closeSubpath() }
        let thick = 15 * up
        if thick > 0.5 {
            for d in stride(from: thick, through: 1, by: -1.5) { g.fill(shape.applying(.init(translationX: 0, y: d)), with: .color(Ember.wine)) }
        }
        let line = model.ease(t, began, 1.15)
        g.fill(shape, with: .color(Ember.deckB.opacity(model.ease(t, began.addingTimeInterval(0.8), 0.6))))
        g.stroke(line < 1 ? shape.trimmedPath(from: 0, to: line) : shape, with: .color(Ember.ember), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

        guard model.out != nil else { return }
        let pts = model.cities.map { fit($0.lng ?? 0, $0.lat ?? 0) }
        for i in pts.indices.dropFirst() {
            let a = pts[i - 1], b = pts[i], p = model.ease(t, model.out!.addingTimeInterval(0.75 + 0.7 * Double(i - 1)), 0.7)
            guard p > 0 else { continue }
            let d = hypot(b.x - a.x, b.y - a.y)
            var way = Path(); way.move(to: a)
            way.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2 + (b.y - a.y) * 0.16, y: (a.y + b.y) / 2 - abs(b.x - a.x) * 0.16 - d * 0.1 * up))
            g.stroke(way.trimmedPath(from: 0, to: p), with: .color(Ember.ink), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
        for (i, c) in model.cities.enumerated() {
            let p = model.ease(t, model.out!.addingTimeInterval(0.55 + 0.7 * Double(max(0, i - 1)) + (i > 0 ? 0.6 : 0)), 0.4)
            guard p > 0 else { continue }
            var h = g; h.opacity *= p
            // A few of the chosen places, standing on the city they're in.
            let up3 = model.dots.filter { $0.city == c && $0.stood != nil }.prefix(3), gone = model.ease(t, model.flat, 0.35)
            for (n, x) in up3.enumerated() where gone < 1 {
                var f = h; f.opacity *= 1 - gone
                let head = CGPoint(x: pts[i].x + CGFloat(n - 1) * 23, y: pts[i].y - 42 * p - (n == 1 ? 12 : 0))
                stem(f, pts[i], head); face(f, x.spot, head, 26)
            }
            h.fill(Path(ellipseIn: CGRect(x: pts[i].x - 5, y: pts[i].y - 5, width: 10, height: 10)), with: .color(Ember.ink))
            let name = h.resolve(Text(c.shown).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ember.ink)), s = name.measure(in: size)
            // On the side the line doesn't leave from.
            let pull = [i - 1, i + 1].filter(pts.indices.contains).map { pts[$0].x - pts[i].x }.reduce(0, +)
            let side: CGFloat = pull > 0 ? -1 : 1, want = pts[i].x + side * (s.width / 2 + 12)
            let at = CGPoint(x: min(max(want, s.width / 2 + 10), size.width - s.width / 2 - 10), y: pts[i].y)
            // The coastline doesn't run through a name.
            h.fill(Path(roundedRect: CGRect(x: at.x - s.width / 2 - 5, y: at.y - s.height / 2 - 1, width: s.width + 10, height: s.height + 2), cornerRadius: 7), with: .color(Ember.deckB))
            h.draw(name, at: at)
        }
    }

    private func stem(_ g: GraphicsContext, _ a: CGPoint, _ b: CGPoint) {
        var p = Path(); p.move(to: a); p.addLine(to: b)
        g.stroke(p, with: .color(Ember.ink), lineWidth: 1.5)
        g.fill(Path(ellipseIn: CGRect(x: a.x - 2.5, y: a.y - 2.5, width: 5, height: 5)), with: .color(Ember.ink))
    }
    private func face(_ g: GraphicsContext, _ s: TripSpot, _ p: CGPoint, _ size: CGFloat) {
        let box = CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size)
        g.fill(Path(ellipseIn: box.insetBy(dx: -2, dy: -2)), with: .color(Ember.ink))
        if let i = model.faces[s.id] { g.draw(i, in: box) } else if let k = g.resolveSymbol(id: s.kind) ?? g.resolveSymbol(id: "restaurant") { g.draw(k, in: box) }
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
            if taken.contains(where: { hypot($0.x - p.x, $0.y - p.y) < pin * 0.8 * k }) { continue }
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
    /// The map between two cities, as a picture: ready before it's needed, so flying never waits for Apple's map.
    private struct Shot { let whole: UIImage, upper: UIImage, rect: MKMapRect, scale: Double }
    @State private var shots: [String: Shot] = [:]
    /// The one on screen, kept while it fades.
    private func shot(_ l: TripSceneModel.Leg?) -> Shot? { l.flatMap { shots[$0.from.key + $0.to.key] } }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var display

    private struct Look: Equatable { var size: CGSize; var foot: CGFloat; var at: String?; var leg: TripSceneModel.Leg?; var found: Int; var chosen: Int }
    private let pin: CGFloat = 40

    var body: some View {
        GeometryReader { g in
            let clear = CGSize(width: g.size.width, height: max(200, g.size.height - foot - top))
            let city = model.leg == nil ? model.at : nil
            let here = model.dots.filter { $0.city == city }, chosen = here.filter { $0.stood != nil }
            let rect = frame(city, chosen.isEmpty ? here : chosen, clear), heads = pictured(chosen, rect, clear)
            Map(position: $camera, interactionModes: []) {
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
                    MapPolyline(points: Array(way.prefix(done))).stroke(Ember.ink, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [0.1, 12]))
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
                if let l = model.leg, let s = shot(l), let a = l.from.point, let b = l.to.point {
                    flight(l, s, a, b, g.size)
                        .transition(model.still ? .opacity : .asymmetric(insertion: .scale(scale: 2.4, anchor: unit(a, s, g.size)).combined(with: .opacity.animation(.easeOut(duration: 0.3))), removal: .scale(scale: 2.4, anchor: unit(b, s, g.size)).combined(with: .opacity.animation(.easeIn(duration: 0.3)))))
                }
            }
            .clipped()
            .animation(.smooth(duration: model.still ? 0.25 : 0.65), value: model.leg)
            .allowsHitTesting(false)
            .task(id: model.cities.map(\.key).joined() + "\(Int(g.size.width))") { await fetch(g.size, clear) }
            .onChange(of: Look(size: g.size, foot: foot, at: model.at?.key, leg: model.leg, found: here.count, chosen: chosen.count), initial: true) { was, now in
                guard now.size.width > 0 else { return }
                if let l = now.leg, let a = l.from.point, let b = l.to.point {
                    let r = between(a, b, clear)
                    guard was.leg != now.leg || was.size != now.size else { return }
                    guard shot(l) != nil else { return move(to: r, 0.75) }
                    // Behind the picture the next city gets ready.
                    let there = frame(l.to, [], clear)
                    Task { try? await Task.sleep(for: .seconds(0.65)); if model.leg == l { held = there; camera = .rect(there) } }
                    return
                }
                if held == nil {
                    // Coming in: from a little further out.
                    if !opened { opened = true; camera = .rect(now.at == nil || model.still ? rect : rect.insetBy(dx: -rect.width * 0.6, dy: -rect.height * 0.6)) }
                    if now.at != nil { move(to: rect, 1.0) }
                } else if was.at == now.at, was.leg == nil, was.size == now.size, now.chosen == 0, let h = held, here.allSatisfy({ h.contains(MKMapPoint($0.spot.at)) }) {
                    return   // While places arrive, the map only moves for one that's off it.
                } else { move(to: rect, was.at == now.at && was.leg == nil ? 0.7 : 0.9) }
            }
        }
        .accessibilityHidden(true)
    }

    /// The maps still to come are fetched while this city is on: flying out never shows an empty grid.
    private func fetch(_ size: CGSize, _ clear: CGSize) async {
        guard size.width > 0, model.cities.count > 1 else { return }
        var rects: [MKMapRect] = []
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
    private func unit(_ p: MKMapPoint, _ s: Shot, _ size: CGSize) -> UnitPoint { UnitPoint(x: (p.x - s.rect.minX) / s.rect.width, y: (p.y - s.rect.minY) / s.rect.height) }
    /// The picture, the two cities and the dotted line between them.
    private func flight(_ l: TripSceneModel.Leg, _ s: Shot, _ a: MKMapPoint, _ b: MKMapPoint, _ size: CGSize) -> some View {
        func on(_ p: MKMapPoint) -> CGPoint { CGPoint(x: (p.x - s.rect.minX) / s.scale, y: (p.y - s.rect.minY) / s.scale) }
        let way = Self.way(a, b), done = max(2, Int(Double(way.count) * model.flown))
        return ZStack(alignment: .topLeading) {
            Image(uiImage: s.whole).resizable().frame(width: size.width, height: size.height)
            Image(uiImage: s.upper).resizable().frame(width: size.width, height: s.upper.size.height)
            Path { p in p.addLines(way.prefix(done).map(on)) }.stroke(Ember.ink, style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round, dash: [0.1, 12]))
            stop(l.from.shown, there: true).position(on(a))
            stop(l.to.shown, there: model.flown >= 1).position(on(b))
            if model.flown > 0, model.flown < 1 { traveller(a, b, way, done).position(on(way[done - 1])) }
        }
        .frame(width: size.width, height: size.height)
    }
    private func move(to r: MKMapRect, _ s: Double) {
        held = r
        if model.still { camera = .rect(r) } else { withAnimation(.smooth(duration: s)) { camera = .rect(r) } }
    }
    private func stop(_ name: String?, there: Bool) -> some View {
        Circle().fill(there ? Ember.ember : .white).overlay(Circle().strokeBorder(there ? .white : Ember.ember, lineWidth: 2.5)).frame(width: 16, height: 16)
            .overlay(alignment: .top) {
                if let name {
                    Text(name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize()
                        .padding(.horizontal, 12).padding(.vertical, 4).background(Theme.ground, in: Capsule()).offset(y: 22)
                }
            }
    }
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
    private static func way(_ a: MKMapPoint, _ b: MKMapPoint) -> [MKMapPoint] {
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
        // Only the country is known yet: all of it.
        if dots.isEmpty, c?.lat == nil, let main = model.rings.first {
            return PinFrame.rect(main.map { .init(latitude: $0.y, longitude: $0.x) }, in: size, clear: CGRect(x: 24, y: 24, width: max(80, size.width - 48), height: max(80, size.height - 48)))
        }
        guard !dots.isEmpty else {
            let r = PinFrame.rect(.init(center: .init(latitude: c?.lat ?? 0, longitude: c?.lng ?? 0), latitudinalMeters: 11_000, longitudinalMeters: 11_000))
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
            if taken.contains(where: { hypot($0.x - p.x, $0.y - p.y) < pin * 0.8 * k }) { continue }
            taken.append(p); ids.insert(d.spot.id)
        }
        return ids
    }
}
private extension TripCity { var point: MKMapPoint? { lat.flatMap { a in lng.map { MKMapPoint(.init(latitude: a, longitude: $0)) } } } }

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
private struct TripPin: View {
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
private extension TripSpot { var at: CLLocationCoordinate2D { .init(latitude: lat, longitude: lng) } }
#endif
