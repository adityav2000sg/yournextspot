#if !APPCLIP
import SwiftUI

/// A made-up city, for the film after an update: about 655 across and 1,036 down, around the middle.
final class NewsCity: Sendable {
    struct Piece: Sendable { let path: Path; let box: CGRect }
    let blocks: [Piece], parks: [Piece], houses: [Piece]
    let river: Path
    let dark: Bool
    /// The whole city as one picture: from far out, drawing a thousand blocks a frame is a waste.
    let picture: UIImage
    static let box = CGRect(x: -328, y: -518, width: 656, height: 1036)

    /// Kept only while something shows it.
    @MainActor private static weak var kept: NewsCity?
    @MainActor private static var making: (dark: Bool, task: Task<NewsCity?, Never>)?
    @MainActor static func load(dark: Bool) async -> NewsCity? {
        if let kept, kept.dark == dark { return kept }
        // The film and the list's pictures ask at the same moment: it's made once.
        if let making, making.dark == dark { return await making.task.value }
        let task = Task.detached(priority: .userInitiated) { NewsCity(dark: dark) }
        making = (dark, task)
        let made = await task.value
        kept = made
        if making?.dark == dark { making = nil }
        return made
    }

    private init?(dark: Bool) {
        struct File: Decodable { let blocks, parks, houses: [[[Double]]]; let river: [[Double]] }
        guard let url = Bundle.main.url(forResource: "news-city", withExtension: "json"), let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return nil }
        func line(_ points: [[Double]]) -> Path { Path { $0.addLines(points.map { CGPoint(x: $0[0], y: $0[1]) }) } }
        func pieces(_ all: [[[Double]]]) -> [Piece] {
            all.map { points in
                var p = line(points)
                p.closeSubpath()
                return Piece(path: p, box: p.boundingRect)
            }
        }
        let blocks = pieces(file.blocks), parks = pieces(file.parks), river = line(file.river)
        self.blocks = blocks; self.parks = parks; self.houses = pieces(file.houses); self.river = river
        self.dark = dark
        let c: NewsInk = dark ? .night : .day, f = UIGraphicsImageRendererFormat()
        f.scale = 2.6; f.opaque = true
        picture = UIGraphicsImageRenderer(size: Self.box.size, format: f).image { r in
            let g = r.cgContext
            g.setFillColor(UIColor(hex: c.ground).cgColor); g.fill(CGRect(origin: .zero, size: Self.box.size))
            g.translateBy(x: -Self.box.minX, y: -Self.box.minY)
            g.setFillColor(UIColor(hex: c.block).cgColor); blocks.forEach { g.addPath($0.path.cgPath) }; g.fillPath()
            g.setFillColor(UIColor(hex: c.park).cgColor); parks.forEach { g.addPath($0.path.cgPath) }; g.fillPath()
            g.setStrokeColor(UIColor(hex: c.water).cgColor); g.setLineWidth(27); g.addPath(river.cgPath); g.strokePath()
        }
    }
}

/// The map's own colours, by day and by night.
struct NewsInk {
    let ground, block, house, water, park: UInt32
    static let day = NewsInk(ground: 0xFFFBF5, block: 0xF1E5D8, house: 0xE9DACA, water: 0xD3E2E2, park: 0xDDE5C8)   // design-ok: the map's own colours
    static let night = NewsInk(ground: 0x0D0A09, block: 0x251B18, house: 0x30231F, water: 0x101A1C, park: 0x1C2416)   // design-ok: the map's own colours
}

/// Draws the city, the three days and the crowded street. The film moves it; the list's small pictures are where it stops.
struct NewsStreet {
    let city: NewsCity
    private var dark: Bool { city.dark }

    static let days = [CGPoint(x: -12, y: -142), CGPoint(x: 60, y: 6), CGPoint(x: 4, y: 128)]
    private static let route = Path { p in
        p.move(to: days[0])
        p.addCurve(to: days[1], control1: CGPoint(x: 40, y: -110), control2: CGPoint(x: 78, y: -70))
        p.addCurve(to: days[2], control1: CGPoint(x: 42, y: 82), control2: CGPoint(x: 50, y: 104))
    }
    struct Spot { let x, y: Double; let kind: Experience; let far: Double }
    /// The same street every time: spread out, clear of the door in the middle, the nearest ones first to pop up.
    static let spots: [Spot] = {
        var seed = 5, out: [Spot] = []
        func next() -> Double { seed = (seed * 48271) % 2147483647; return Double(seed) / 2147483647 }
        for _ in 0..<4000 where out.count < 44 {
            let x = (next() - 0.5) * 366, y = (next() - 0.5) * 470 - 6
            if hypot(x, y) < 46 || out.contains(where: { hypot($0.x - x, $0.y - y) < 43 }) { continue }
            out.append(Spot(x: x, y: y, kind: [.restaurant, .restaurant, .coffee, .restaurant, .bar, .coffee, .restaurant, .bar][out.count % 8], far: hypot(x, y)))
        }
        return out.sorted { $0.y < $1.y }
    }()
    /// How big the picture in the list is, next to the film.
    static let small = (zoom: 8.6 * 0.42, spread: 0.235, pin: 0.42)

    private var ink: NewsInk { dark ? .night : .day }

    /// The ground, with the point `focus` of the city at `at`.
    func ground(_ c: GraphicsContext, _ size: CGSize, at: CGPoint, zoom z: Double, focus f: CGPoint, houses: Double = 0) {
        c.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Ember.c(ink.ground)))
        guard z > 1.9 else {
            let b = NewsCity.box
            c.draw(Image(uiImage: city.picture), in: CGRect(x: at.x + (b.minX - f.x) * z, y: at.y + (b.minY - f.y) * z, width: b.width * z, height: b.height * z))
            return
        }
        // Close in, only what's in sight.
        let sight = CGRect(x: f.x - at.x / z, y: f.y - at.y / z, width: size.width / z, height: size.height / z)
        var g = c
        g.translateBy(x: at.x, y: at.y); g.scaleBy(x: z, y: z); g.translateBy(x: -f.x, y: -f.y)
        for p in city.blocks where p.box.intersects(sight) { g.fill(p.path, with: .color(Ember.c(ink.block))) }
        for p in city.parks where p.box.intersects(sight) { g.fill(p.path, with: .color(Ember.c(ink.park))) }
        g.stroke(city.river, with: .color(Ember.c(ink.water)), lineWidth: 27)
        guard houses > 0 else { return }
        g.opacity = houses
        for p in city.houses where p.box.intersects(sight) {
            g.stroke(p.path, with: .color(Ember.c(ink.ground)), lineWidth: 0.5)
            g.fill(p.path, with: .color(Ember.c(ink.house)))
        }
    }

    func route(_ c: GraphicsContext, at: CGPoint, zoom z: Double, focus f: CGPoint, drawn: Double, width: Double) {
        guard drawn > 0 else { return }
        var g = c
        g.translateBy(x: at.x, y: at.y); g.scaleBy(x: z, y: z); g.translateBy(x: -f.x, y: -f.y)
        g.stroke(Self.route.trimmedPath(from: 0, to: drawn), with: .color(dark ? Ember.c(0xE5403F) : Ember.c(0xB3202F)), style: .init(lineWidth: width / z, lineCap: .round))   // design-ok: the map's own colours
    }

    /// `pop` is how far up a spot has come, 0 to 1 and a little over.
    @MainActor func pins(_ c: GraphicsContext, at: CGPoint, across: Double, down: Double, scale: Double, pop: (Int, Spot) -> Double) {
        for (i, s) in Self.spots.enumerated() {
            let q = pop(i, s)
            if q > 0 { NewsPins.draw(c, .kind(s.kind), dark, at: CGPoint(x: at.x + s.x * across, y: at.y + s.y * down), scale: q * scale) }
        }
    }

    // MARK: Where it stops, for the list

    @MainActor func trip(_ c: GraphicsContext, _ size: CGSize) {
        let at = CGPoint(x: size.width / 2, y: size.height / 2), f = CGPoint(x: 18, y: -6), z = 0.27 * size.width / 60
        ground(c, size, at: at, zoom: z, focus: f)
        route(c, at: at, zoom: z, focus: f, drawn: 1, width: 2.6 * size.width / 60)
        let r = 4.4 * size.width / 60
        for d in Self.days {
            c.fill(Path(ellipseIn: CGRect(x: at.x + (d.x - f.x) * z - r, y: at.y + (d.y - f.y) * z - r, width: r * 2, height: r * 2)), with: .color(Ember.ink))
        }
    }

    @MainActor func street(_ c: GraphicsContext, _ size: CGSize) {
        let at = CGPoint(x: size.width / 2, y: size.height / 2), k = size.width / 60
        ground(c, size, at: at, zoom: Self.small.zoom * k, focus: Self.days[1], houses: 1)
        pins(c, at: at, across: Self.small.spread * k, down: Self.small.spread * k, scale: Self.small.pin * k) { _, _ in 1 }
        NewsPins.draw(c, .many, dark, at: at, scale: Self.small.pin * k)
    }
}

/// The map in the film: it opens where the suitcase burst, gets its three days, dives into the street, and shrinks into the
/// last row of the list.
struct NewsMap: View {
    let map: NewsStreet
    let t: Double
    let middle: CGPoint
    let k: Double
    /// Where the words begin: the map fades into the page before them.
    let fade: Double
    let thumb: CGRect?
    let size: CGSize
    /// Where Skip is: no pin comes up behind it.
    let clear: CGRect

    /// How far the circle has opened, from the middle.
    static func opening(_ t: Double, _ size: CGSize) -> Double { Ease.out(t, NewsFilm.hit, NewsFilm.hit + 0.7) * hypot(size.width, size.height) * 0.68 }

    var body: some View {
        let shrink = Ease.inOut(t, NewsFilm.list, NewsFilm.list + 0.75), gone = Ease.part(t, NewsFilm.list + 0.85, NewsFilm.list + 1.25)
        let whole = CGRect(origin: .zero, size: size), box = Ease.rect(whole, thumb ?? whole, thumb == nil ? 0 : shrink)
        let r = Self.opening(t, size)
        Canvas { c, _ in
            c.translateBy(x: box.minX, y: box.minY)
            draw(c, box.size, CGPoint(x: Ease.mix(middle.x, box.width / 2, shrink), y: Ease.mix(middle.y, box.height / 2, shrink)), shrink)
        }
        .mask {
            if shrink > 0 {
                RoundedRectangle(cornerRadius: Ease.mix(40, NewsList.thumbCorner, shrink), style: .continuous)
                    .frame(width: box.width, height: box.height).position(x: box.midX, y: box.midY)
            } else { Circle().frame(width: r * 2, height: r * 2).position(middle) }
        }
        .opacity(thumb == nil ? 1 - shrink : 1 - gone)
    }

    @MainActor private func draw(_ c: GraphicsContext, _ box: CGSize, _ at: CGPoint, _ shrink: Double) {
        let hit = NewsFilm.hit, down = NewsFilm.street, dive = Ease.inOut(t, down - 0.05, down + 0.95)
        // On an iPad the city has to reach both sides.
        let km = max(k, size.width / 560), wide = max(k, size.width / 390), tall = size.width > 500 ? wide : k
        let near = Ease.mix(Ease.mix(log(0.9), log(0.98), Ease.out(t, hit, hit + 1.2)), log(8.6), dive)
        let z = exp(near) * Ease.mix(km, 1, shrink) * Ease.mix(1, 0.42, shrink)
        let f = CGPoint(x: Ease.mix(8, NewsStreet.days[1].x, Ease.soft(t, down - 0.2, down + 0.7)), y: Ease.mix(-6, NewsStreet.days[1].y, Ease.soft(t, down - 0.2, down + 0.7)))
        map.ground(c, box, at: at, zoom: z, focus: f, houses: Ease.part(dive, 0.5, 0.95))
        var line = c
        line.opacity = 1 - Ease.part(t, down + 0.05, down + 0.45)
        if line.opacity > 0 { map.route(line, at: at, zoom: z, focus: f, drawn: Ease.inOut(t, hit + 0.45, hit + 1.35), width: 3.5) }
        for i in 0..<3 { day(c, i, at, z, f) }

        // The street fills from the middle.
        let small = NewsStreet.small, scale = Ease.mix(1, small.pin, shrink)
        if t > down + 0.4 {
            map.pins(c, at: at, across: Ease.mix(wide, small.spread, shrink), down: Ease.mix(tall, small.spread, shrink), scale: scale) { i, s in
                clear.contains(CGPoint(x: middle.x + s.x * wide, y: middle.y + s.y * tall)) ? 0 : Ease.pop(t, down + 0.42 + min(s.far, 260) * 0.0026 + Double(i % 3) * 0.03, 0.5)
            }
            let q = Ease.pop(t, down + 0.62, 0.6) * (1 - Ease.part(t, down + 1.7, down + 1.78) + Ease.part(t, NewsFilm.list, NewsFilm.list + 0.15))
            if q > 0 { NewsPins.draw(c, .many, map.city.dark, at: at, scale: q * scale) }
        }
        if shrink < 1 {
            let top = fade - 96 * k, end = fade - 14
            c.fill(Path(CGRect(x: 0, y: top, width: box.width, height: max(0, box.height - top))),
                   with: .linearGradient(Gradient(colors: [Ember.char.opacity(0), Ember.char.opacity(1 - shrink)]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: end)))
        }
    }

    /// A drop of the metal lands and says which day it is.
    private func day(_ c: GraphicsContext, _ i: Int, _ at: CGPoint, _ z: Double, _ f: CGPoint) {
        let d = NewsStreet.days[i], hit = NewsFilm.hit, lands = hit + 0.28 + Double(i) * 0.2
        let fly = Ease.part(t, hit - 0.02 + Double(i) * 0.03, lands), q = Ease.pop(t, lands, 0.55)
        let out = i == 1 ? 1 - Ease.part(t, NewsFilm.street + 0.45, NewsFilm.street + 0.7) : 1 - Ease.part(t, NewsFilm.street + 0.1, NewsFilm.street + 0.4)
        guard fly > 0, out > 0 else { return }
        let e = 1 - pow(1 - fly, 3)
        let x = Ease.mix(at.x, at.x + (d.x - f.x) * z, e), y = Ease.mix(at.y, at.y + (d.y - f.y) * z, e) - (fly < 1 ? 60 * k * sin(.pi * fly) : 0)
        var c = c
        c.opacity = out
        guard q > 0.02 else {
            let side = Ease.mix(34, 22, e)
            return c.draw(Image("News-drop"), in: CGRect(x: x - side / 2, y: y - side / 2, width: side, height: side))
        }
        let word = c.resolve(Text("Day \(i + 1)").font(.system(size: 15, weight: .semibold)).foregroundStyle(Ember.char))
        let wide = max(68, word.measure(in: size).width + 28), grown = min(q, 1.2)
        let w = Ease.mix(20, wide, grown), h = Ease.mix(20, 32, grown)
        c.drawLayer { l in
            l.addFilter(.shadow(color: Ember.shadow.opacity(0.3), radius: 7, y: 5))
            l.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: h / 2, style: .continuous), with: .color(Ember.ink))
        }
        c.opacity = out * Ease.part(q, 0.6, 1)
        c.draw(word, at: CGPoint(x: x, y: y))
    }
}

/// The street's pins: a round head on a pointed foot, as on Chili's own maps. Each is drawn once and kept as a flat
/// picture, so forty of them cost next to nothing. `at` is the middle of the head.
@MainActor
enum NewsPins {
    enum Face: Hashable { case kind(Experience), many }
    private struct Key: Hashable { let face: Face; let dark: Bool }
    private static var kept: [Key: UIImage] = [:]
    private static let room = 8.0

    static func draw(_ c: GraphicsContext, _ face: Face, _ dark: Bool, at p: CGPoint, scale: Double) {
        let key = Key(face: face, dark: dark), head = side(face), art = kept[key] ?? make(face, dark)
        kept[key] = art
        let w = art.size.width * scale, h = art.size.height * scale
        c.draw(Image(uiImage: art), in: CGRect(x: p.x - (room + head / 2) * scale, y: p.y - (room + head / 2) * scale, width: w, height: h))
    }
    private static func side(_ f: Face) -> Double { f == .many ? 44 : 30 }

    private static func make(_ face: Face, _ dark: Bool) -> UIImage {
        let s = side(face), r = s / 2, h = s * 1.24
        let paper = UIColor(Ember.paper), ink = UIColor(Theme.inkOnLight)
        let body: UIColor, mark: UIColor, line: UIColor
        switch face {
        case .kind(let e): body = UIColor(e.flat); mark = paper; line = paper
        case .many: body = dark ? paper : ink; mark = dark ? ink : paper; line = mark
        }
        let f = UIGraphicsImageRendererFormat.preferred()
        f.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: s * 2 + room, height: h + room * 2), format: f).image { r0 in
            let g = r0.cgContext
            g.translateBy(x: room, y: room)
            // Its shadow lies on the ground behind it.
            g.saveGState()
            g.translateBy(x: r + s * 0.16, y: h - s * 0.03); g.rotate(by: -0.24); g.scaleBy(x: 1, y: 0.3)
            if let shade = CGGradient(colorsSpace: nil, colors: [UIColor.black.withAlphaComponent(dark ? 0.6 : 0.38).cgColor, UIColor.black.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) {
                g.drawRadialGradient(shade, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: s * 0.46, options: [])
            }
            g.restoreGState()
            let p = UIBezierPath(), tip = CGPoint(x: r, y: h), turn = acos(0.4)
            func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: r + x * r, y: y * r) }
            p.move(to: tip)
            p.addCurve(to: at(-0.4, 1 + sin(turn)), controlPoint1: at(-0.12, 2.34), controlPoint2: at(-0.29, 1.965))
            p.addArc(withCenter: CGPoint(x: r, y: r), radius: r, startAngle: .pi - turn, endAngle: 2 * .pi + turn, clockwise: true)
            p.addCurve(to: tip, controlPoint1: at(0.29, 1.965), controlPoint2: at(0.12, 2.34))
            p.close()
            p.lineJoinStyle = .round; p.lineWidth = 1.5
            body.setFill(); p.fill(); line.setStroke(); p.stroke()
            switch face {
            case .kind(let e):
                let side = s * 0.5
                guard let icon = UIImage(systemName: e.icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: side))?.withTintColor(mark, renderingMode: .alwaysOriginal) else { return }
                let k = min(side / icon.size.width, side / icon.size.height), w = icon.size.width * k, t = icon.size.height * k
                icon.draw(in: CGRect(x: r - w / 2, y: r - t / 2, width: w, height: t))
            case .many:
                let look: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: s * 0.45, weight: .bold), .foregroundColor: mark]
                let word = 7.formatted() as NSString, box = word.size(withAttributes: look)
                word.draw(at: CGPoint(x: r - box.width / 2, y: r - box.height / 2), withAttributes: look)
            }
        }
    }
}
#endif
