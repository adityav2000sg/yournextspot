import SwiftUI

#if !APPCLIP
// MARK: - The build, drawn from the real thing: the country's outline, each place where it is, and the route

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
    struct Dot { let spot: TripSpot; let city: TripCity; let east: Double; let north: Double; let born: Date; var sunk: Date?; var stood: Date?; var lift: CGFloat = 0 }
    let still = UIAccessibility.isReduceMotionEnabled
    @Published private(set) var running = false
    /// The city being looked at, how many places so far, and how many made it.
    @Published private(set) var at: TripCity?
    @Published private(set) var count = 0
    @Published private(set) var kept = 0
    @Published private(set) var routed = false

    private(set) var country = ""
    private(set) var cities: [TripCity] = []
    private(set) var rings: [[CGPoint]] = []
    private(set) var dots: [Dot] = []
    private(set) var began: Date?
    /// Into a city, and back out.
    private(set) var zoomed: Date?, out: Date?, flat: Date?, ready: Date?
    /// The plate: how far it reaches, and what it's centred on, both in km from the city's middle. They ease as places arrive.
    struct View { var reach = 4.0, east = 0.0, north = 0.0 }
    private(set) var view: (from: View, to: View, at: Date) = (View(), View(), .distantPast)
    #if DEBUG
    /// -tripFrames <file>: how evenly the frames came, for checking on a simulator.
    private var ticks: [Double] = [], lastTick: Date?
    func tick(_ t: Date) { guard Launch.has("-tripFrames") else { return }; if let l = lastTick { ticks.append(t.timeIntervalSince(l) * 1000) }; lastTick = t }
    private func report() {
        guard let f = Launch.value("-tripFrames"), !ticks.isEmpty else { return }
        let s = ticks.sorted(), n = s.count
        try? "frames \(n), median \(String(format: "%.1f", s[n / 2])) ms, 95% under \(String(format: "%.1f", s[n * 95 / 100])) ms, over 34 ms: \(s.filter { $0 > 34 }.count), longest \(String(format: "%.0f", s[n - 1])) ms\n".write(toFile: f, atomically: true, encoding: .utf8)
    }
    #endif
    private(set) var faces: [String: Image] = [:]

    func begin(country: String, cities: [TripCity]) {
        self.country = country; self.cities = cities
        rings = TripOutline.rings(country, cities: cities.map { CGPoint(x: $0.lng ?? 0, y: $0.lat ?? 0) })
        dots = []; count = 0; kept = 0; at = nil; zoomed = nil; out = nil; flat = nil; ready = nil; routed = false
        began = .now; running = !still
        feel(1.9, 1)   // the slab comes to rest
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
        view = (View(), View(), .distantPast)
        zoomed = .now; out = nil
    }
    func drop(_ s: TripSpot, city c: TripCity) {
        guard at == c, let la = c.lat, let lo = c.lng else { return }
        let north = (s.lat - la) * 111.2, east = (s.lng - lo) * 111.2 * cos(la * .pi / 180)
        dots.append(Dot(spot: s, city: c, east: east, north: north, born: max(.now, (zoomed ?? .now).addingTimeInterval(still ? 0 : 0.7))))
        // The plate is centred on the places and reaches the furthest one, so each is on it at its real distance from the others.
        frame(dots.filter { $0.city == c })
        if let n = s.photo { load(s.id, n) }
        withAnimation(Weight.fade) { count += 1 }
        if count % 3 == 1 { feel(0.75, 0.3) }   // one in three: a patter, not a buzz
    }
    private func frame(_ all: [Dot]) {
        guard !all.isEmpty else { return }
        let e = all.map(\.east), n = all.map(\.north)
        var v = View(); v.east = (e.min()! + e.max()!) / 2; v.north = (n.min()! + n.max()!) / 2
        v.reach = max(1.5, all.map { hypot($0.east - v.east, $0.north - v.north) }.max()! * 1.15)
        if abs(v.reach - view.to.reach) + abs(v.east - view.to.east) + abs(v.north - view.to.north) > 0.05 { view = (viewNow(.now), v, .now) }
    }
    func viewNow(_ t: Date) -> View {
        let p = ease(t, view.at, 0.7), a = view.from, b = view.to
        return View(reach: a.reach + (b.reach - a.reach) * p, east: a.east + (b.east - a.east) * p, north: a.north + (b.north - a.north) * p)
    }

    /// The ones without the votes go down, the chosen ones stand up.
    func settle(_ c: TripCity, chosen: [TripSpot]) async {
        await rest(0.8)
        let ids = Set(chosen.map(\.id)), now = Date.now
        var n = 0
        for i in dots.indices where dots[i].city == c {
            if ids.contains(dots[i].spot.id) {
                dots[i].stood = now.addingTimeInterval(still ? 0 : 0.45 + Double(n) * 0.06)
                dots[i].lift = [38, 62, 48, 74][n % 4]; n += 1
            } else { dots[i].sunk = now.addingTimeInterval(still ? 0 : Double(i % 7) * 0.05) }
        }
        withAnimation(Weight.settle) { kept = n }
        if n > 0 { feel(0.45, 0.8) }
        await rest(0.5)
        // Closer in on the ones that made it.
        frame(dots.filter { $0.city == c && $0.stood != nil })
        await rest(1.4 + Double(min(n, 12)) * 0.06)
        dots.removeAll { $0.city == c && $0.sunk != nil }
    }
    /// Back out to the country, and the line from city to city.
    func route(_ t: BuiltTrip) async {
        out = .now
        withAnimation(Weight.fade) { at = nil; routed = true }
        await rest(0.8 + 0.7 * Double(max(0, cities.count - 1)) + 0.7)
    }
    /// The chosen places where they are, for a country shown as its city.
    func stand(_ t: BuiltTrip) {
        guard rings.isEmpty, let c = t.cities.first else { return }
        at = c
        for s in t.days.flatMap(\.meals).compactMap(\.spot) { drop(s, city: c) }
        for i in dots.indices { dots[i].stood = .distantPast; dots[i].lift = [38, 62, 48, 74][i % 4] }
        view = (view.to, view.to, .distantPast); at = nil
    }
    func settleFlat() { let past = Date.now.addingTimeInterval(-30); began = past; out = past; flat = past; routed = true; running = false; objectWillChange.send() }
    func flatten() {
        flat = .now
        #if DEBUG
        report()
        #endif
        Task { try? await Task.sleep(for: .seconds(1.2)); running = false }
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
    /// Falls, and settles with one small give. No bounce.
    func land(_ t: Date, _ from: Date, _ d: Double) -> Double {
        let x = max(0, min(1, t.timeIntervalSince(from) / d))
        return still ? (t >= from ? 1 : 0) : 1 - exp(-6.5 * x) * cos(5 * x) * (1 - x)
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
    /// While building, the drawing is this much taller than it ends up, and shrinks to here as it flattens.
    var ends: CGFloat?
    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !model.running)) { t in
            Canvas(opaque: false, rendersAsynchronously: false) { g, size in
                #if DEBUG
                model.tick(.now)
                #endif
                draw(&g, CGSize(width: size.width, height: ends.map { size.height + ($0 - size.height) * (model.running || model.flat == nil ? model.ease(t.date, model.flat, 0.8) : 1) } ?? size.height), t.date)
            } symbols: {
                ForEach(["restaurant", "coffee", "bar"], id: \.self) { TripKind(kind: $0).frame(width: 40, height: 40).tag($0) }
            }
        }
        .animation(model.still ? Weight.fade : nil, value: model.count)
        .accessibilityHidden(true)
    }

    private func draw(_ g: inout GraphicsContext, _ size: CGSize, _ clock: Date) {
        guard let began = model.began, size.width > 1 else { return }
        // Paused, the clock stops with it: everything that has begun is finished.
        let t = model.running ? clock : Date.now.addingTimeInterval(60)
        let up = model.ease(t, began.addingTimeInterval(1.15), 1.1) * (1 - model.ease(t, model.flat, 0.8))
        let zoom = model.rings.isEmpty ? model.ease(t, began, 1.1) : model.ease(t, model.zoomed, 0.9) * (1 - model.ease(t, model.out, 0.9))
        let tilt = 1 - 0.42 * up
        if zoom < 1 { country(g, size, t, began, up: up, tilt: tilt, zoom: zoom) }
        if zoom > 0, let c = model.cities.first(where: { $0 == model.at }) ?? model.cities.last { plate(g, size, t, c, tilt: 0.62, zoom: zoom) }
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

    /// A city as a round plate, with each place at its real distance and direction from the middle.
    private func plate(_ g: GraphicsContext, _ size: CGSize, _ t: Date, _ c: TripCity, tilt: Double, zoom: Double) {
        var g = g
        g.opacity = min(1, zoom * 1.6)
        let r = min(size.width * 0.44, size.height * 0.5) * (0.35 + 0.65 * zoom), mid = CGPoint(x: size.width / 2, y: size.height * 0.56)
        let disc = Path(ellipseIn: CGRect(x: mid.x - r, y: mid.y - r * tilt, width: r * 2, height: r * 2 * tilt))
        for d in stride(from: 15.0, through: 1, by: -1.5) { g.fill(disc.applying(.init(translationX: 0, y: d)), with: .color(Ember.wine)) }
        g.fill(disc, with: .color(Ember.deckB))
        // Two quiet rings, so the plate reads as a surface with distance on it.
        for k in [0.36, 0.7] { g.stroke(Path(ellipseIn: CGRect(x: mid.x - r * k, y: mid.y - r * k * tilt, width: r * 2 * k, height: r * 2 * k * tilt)), with: .color(Ember.ink.opacity(0.06)), lineWidth: 1) }
        g.stroke(disc, with: .color(Ember.ember), lineWidth: 1.6)
        let v = model.viewNow(t), z = r / v.reach
        func on(_ d: TripSceneModel.Dot) -> CGPoint { CGPoint(x: mid.x + (d.east - v.east) * z, y: mid.y - (d.north - v.north) * z * tilt) }
        let here = model.dots.filter { $0.city == c }
        /// Nothing is drawn off the plate: while it widens, a far one waits until its spot is on it.
        func shown(_ d: TripSceneModel.Dot) -> Double { max(0, min(1, (1 - hypot(d.east - v.east, d.north - v.north) / v.reach) / 0.08)) }
        for d in here where t >= d.born && d.stood.map({ t < $0 }) ?? true {
            let fall = model.land(t, d.born, 0.7), p = on(d), gone = model.ease(t, d.sunk, 0.5)
            guard gone < 1 else { continue }
            var h = g; h.opacity *= min(1, fall * 2) * (1 - gone) * shown(d)
            let s = 9 * (1 - 0.5 * gone)
            if !model.still, gone == 0 {
                // Its shadow draws in as it nears the plate, and a ring runs out from where it lands.
                let far = 1 - fall, w = 9 + far * 16
                h.fill(Path(ellipseIn: CGRect(x: p.x - w / 2, y: p.y - w * tilt / 2 + 2, width: w, height: w * tilt)), with: .color(Color.black.opacity(0.4 * (1 - far * 0.7))))
                let ring = max(0, min(1, (t.timeIntervalSince(d.born) - 0.3) / 0.7))
                if ring > 0, ring < 1 {
                    let q = 9 + ring * 24
                    h.stroke(Path(ellipseIn: CGRect(x: p.x - q / 2, y: p.y - q * tilt / 2, width: q, height: q * tilt)), with: .color(Ember.ember.opacity(0.55 * (1 - ring))), lineWidth: 1.2)
                }
            }
            h.fill(Path(ellipseIn: CGRect(x: p.x - s / 2, y: p.y - s / 2 - (1 - fall) * 130 + gone * 14, width: s, height: s)), with: .color(Ember.ember))
        }
        // Back to front, so nearer heads sit over further ones.
        // Where two would sit on each other, one keeps its pin and leaves the picture to its neighbour.
        var taken: [CGPoint] = []
        for d in here.filter({ $0.stood != nil }).sorted(by: { $0.north > $1.north }) where t >= d.stood! {
            let p = on(d), rise = model.land(t, d.stood!, 0.75), h = min(1, r / 150)
            var f = g; f.opacity *= shown(d)
            let up = [d.lift, 38, 62, 86].first { l in !taken.contains { hypot($0.x - p.x, $0.y - (p.y - l * h)) < 35 } }
            guard let up else { f.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Ember.ink)); continue }
            taken.append(CGPoint(x: p.x, y: p.y - up * h))
            let head = CGPoint(x: p.x, y: p.y - up * rise * h)
            stem(f, p, head); face(f, d.spot, head, 34 * min(1, 0.3 + rise * 0.7))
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
#endif
