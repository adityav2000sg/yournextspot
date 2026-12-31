import Foundation

// MARK: - What a map shows, worked out on the phone
//
// The rule: the name is the smallest place that fills the screen, never the point under its middle. Every part of the screen
// has a say, the middle more than the edges. Up close it's a neighbourhood, then the city, the country, the part of the world
// ("Middle East"), the continent, and Worldwide. When several places share the screen, the name goes up one.
// Countries come from the outlines on the phone, cities from map-towns.json (scripts/map-towns.py) and the city outlines.
// No views and no look-ups in here, so it runs without an iPhone: scripts/map-name-test.sh.

/// The part of the earth on screen, turned or not. Distances in kilometres.
struct MapView2D: Equatable, Sendable {
    var lat: Double, lng: Double
    /// Side to side and top to bottom of the screen, at its middle.
    var width: Double, height: Double
    /// Degrees the map is turned.
    var heading = 0.0

    struct Dot: Sendable { let lat: Double, lng: Double, x: Double, y: Double }
    private static func up(_ lat: Double) -> Double { log(tan(.pi / 4 + min(85, max(-85, lat)) * .pi / 360)) * 180 / .pi }
    private static func down(_ y: Double) -> Double { atan(exp(y * .pi / 180)) * 360 / .pi - 90 }
    private var perDegree: Double { 111.32 * max(0.05, cos(lat * .pi / 180)) }

    /// A point `x`, `y` of the way from the middle to the edge (1 is the edge), as a place on earth. The map is flat, as Apple draws it.
    func dot(_ x: Double, _ y: Double) -> Dot {
        let a = heading * .pi / 180, px = x * width / 2, py = y * height / 2
        let east = px * cos(a) + py * sin(a), north = -px * sin(a) + py * cos(a)
        var lo = lng + east / perDegree
        lo = lo > 180 ? lo - 360 : lo < -180 ? lo + 360 : lo
        return Dot(lat: Self.down(Self.up(lat) + north / perDegree), lng: lo, x: x, y: y)
    }
    /// Where a place is on the screen, by the same measure.
    func place(_ la: Double, _ lo: Double) -> (x: Double, y: Double) {
        var d = lo - lng; d = d > 180 ? d - 360 : d < -180 ? d + 360 : d
        let east = d * perDegree, north = (Self.up(la) - Self.up(lat)) * perDegree, a = heading * .pi / 180
        return ((east * cos(a) - north * sin(a)) / (width / 2), (east * sin(a) + north * cos(a)) / (height / 2))
    }
    /// How far from the middle a point feels: the screen is tall, so its height counts for less.
    static func off(_ x: Double, _ y: Double) -> Double { (x * x + y * y * 0.8).squareRoot() }
    var dots: [Dot] { stride(from: -6, through: 6, by: 1).flatMap { j in stride(from: -4, through: 4, by: 1).map { i in dot(Double(i) / 4.4, Double(j) / 6.6) } } }
}

/// What the map is called: a place, and what it's in.
enum MapSpot: Equatable, Sendable {
    case world
    /// "145" the Middle East, "035" Southeast Asia, "150" Europe: the numbers Apple's own names go by.
    case region(String)
    /// Two of them that fill the screen together.
    case regions(String, String)
    case country(String)
    case city(Town)
    /// Too close for a city's name alone: its neighbourhood, or a town that isn't on the phone. Looked up when the map stops.
    case near(Town?)

    static func == (a: MapSpot, b: MapSpot) -> Bool {
        switch (a, b) {
        case (.world, .world): true
        case let (.region(x), .region(y)), let (.country(x), .country(y)): x == y
        case let (.regions(x, z), .regions(y, w)): x == y && z == w
        case let (.city(x), .city(y)): x.id == y.id
        case let (.near(x), .near(y)): x?.id == y?.id
        default: false
        }
    }
}

struct Town: Identifiable, Sendable {
    let id: Int
    /// English, Spanish, Portuguese, Polish.
    let names: [String]
    let country: String
    let lat: Double, lng: Double
    /// In thousands.
    let people: Double
    let outline: String

    /// How far its streets reach when we have no outline, and how wide a screen it can still give its name to, in km.
    var reach: Double { min(18, max(1.5, 0.14 * people.squareRoot())) }
    var upTo: Double { min(260, max(24, 3.2 * people.squareRoot())) }

    func name(_ language: String) -> String {
        let i = language.hasPrefix("es") ? 1 : language.hasPrefix("pt") ? 2 : language.hasPrefix("pl") ? 3 : 0
        return names[i].isEmpty ? names[0] : names[i]
    }
    private struct Row: Decodable {
        let town: (Int) -> Town
        init(from d: Decoder) throws {
            var c = try d.unkeyedContainer()
            let n = [try c.decode(String.self), try c.decode(String.self), try c.decode(String.self), try c.decode(String.self)]
            let cc = try c.decode(String.self), la = try c.decode(Double.self), lo = try c.decode(Double.self), p = try c.decode(Double.self), o = try c.decode(String.self)
            town = { Town(id: $0, names: n, country: cc, lat: la, lng: lo, people: p, outline: o) }
        }
    }
    static func read(_ data: Data?) -> [Town] {
        guard let data, let rows = try? JSONDecoder().decode([Row].self, from: data) else { return [] }
        return rows.enumerated().map { $1.town($0) }
    }
}

/// Which country a point is in, from the outlines on the phone.
struct Outlines: Sendable {
    private struct Shape: Sendable { let code: String; let ring: [Int]; let west, east, south, north: Int }
    private let shapes: [Shape]
    /// The box round each country's largest piece: south, north, west, east.
    let boxes: [String: (south: Double, north: Double, west: Double, east: Double)]
    init(_ all: [String: [[Int]]]) {
        shapes = all.flatMap { code, rings in
            rings.compactMap { r in
                guard r.count >= 6 else { return nil }
                let x = stride(from: 0, to: r.count - 1, by: 2).map { r[$0] }, y = stride(from: 1, to: r.count, by: 2).map { r[$0] }
                return Shape(code: code, ring: r, west: x.min()!, east: x.max()!, south: y.min()!, north: y.max()!)
            }
        }
        var big: [String: Shape] = [:]
        func size(_ s: Shape) -> Int { (s.east - s.west) / 100 * ((s.north - s.south) / 100) }
        for s in shapes where big[s.code].map({ size($0) < size(s) }) ?? true { big[s.code] = s }
        boxes = big.mapValues { (Double($0.south) / 1000, Double($0.north) / 1000, Double($0.west) / 1000, Double($0.east) / 1000) }
    }
    init(data: Data?) { self.init(data.flatMap { try? JSONDecoder().decode([String: [[Int]]].self, from: $0) } ?? [:]) }

    func country(lat: Double, lng: Double) -> String? {
        let x = lng * 1000, y = lat * 1000
        return shapes.first { s in
            guard x >= Double(s.west), x <= Double(s.east), y >= Double(s.south), y <= Double(s.north) else { return false }
            let r = s.ring, n = r.count / 2
            var hit = false, j = n - 1
            for i in 0..<n {
                let xi = Double(r[i * 2]), yi = Double(r[i * 2 + 1]), xj = Double(r[j * 2]), yj = Double(r[j * 2 + 1])
                if (yi > y) != (yj > y), x < (xj - xi) * (y - yi) / (yj - yi) + xi { hit.toggle() }
                j = i
            }
            return hit
        }?.code
    }
}

struct MapSense: Sendable {
    let outlines: Outlines, towns: [Town], shapes: [String: CityShape]

    /// Side to side, in km: where a neighbourhood ends.
    static let nearTo = 5.0

    // MARK: Parts of the world

    /// The parts people have a name for. The rest go straight from a country to its continent.
    private static let parts: [String: String] = {
        var out: [String: String] = [:]
        for (part, all) in [("ME", "AE SA QA BH KW OM YE IQ IR JO LB SY PS IL TR EG CY"), ("035", "VN TL TH SG PH MY LA ID KH MM BN"), ("030", "TW KR KP MN JP CN MO HK"),
                            ("034", "LK PK NP IN BT BD MV"), ("013", "PA NI HN GT SV CR BZ"),
                            ("029", "VI PR AI KY VG TC MS TT VC LC KN AW CW JM HT GD MF BL DO DM CU BB BS AG SX")] {
            for c in all.split(separator: " ") { out[String(c)] = part }
        }
        return out
    }()
    private static let continents: [String: String] = {
        var out: [String: String] = [:]
        for (part, all) in [
            ("002", "ZW ZM UG TZ SS SO RW MZ MW MG KE ET ER DJ KM BI TN SD MA EH LY EG DZ TG SL SN NG NE MR ML LR GW GN GH GM CI CV BF BJ SZ ZA NA LS BW ST GA GQ CD CG TD CF CM AO SC MU SH"),
            ("142", "YE AE TR SY SA QA OM LB KW JO IL PS IQ GE CY BH AZ AM VN TL TH SG PH MY LA ID KH MM BN UZ TM TJ KG KZ TW KR KP MN JP CN MO HK LK PK NP IR IN BT BD AF MV IO"),
            ("005", "VE UY FK SR PE PY GY EC CO CL BR BO AR"),
            ("150", "VA ES SI RS SM PT ME MT MK XK IT GR HR BA AD AL JE GG IM GB SE NO LT LV IE IS AX FI EE FO DK UA SK RU RO PL MD HU CZ BG BY CH NL MC LU LI DE FR BE AT GI SJ"),
            ("009", "VU SB PG NC FJ FM MH MP GU PW NR KI AS PN TO WS NU CK WF PF TV NZ AU NF"),
            ("003", "VI PR AI KY VG TC MS TT VC LC KN AW CW JM HT GD MF BL DO DM CU BB BS AG SX US BM PM GL CA PA NI MX HN GT SV CR BZ"),
            ("AQ", "AQ")] {
            for c in all.split(separator: " ") { out[String(c)] = part }
        }
        return out
    }()
    static func continent(_ cc: String, lng: Double = 0) -> String? { cc == "RU" && (lng > 60 || lng < -160) ? "142" : continents[cc] }

    // MARK: The name

    /// `was` is the name now: it keeps a small lead, so a tiny pinch never flips it back and forth. Nil: only water in sight.
    func spot(_ v: MapView2D, was: MapSpot? = nil) -> MapSpot? {
        let dots = v.dots.map { d in (d: d, cc: outlines.country(lat: d.lat, lng: d.lng), w: exp(-1.8 * pow(MapView2D.off(d.x, d.y), 2))) }
        var isNear = false
        if case .near = was { isNear = true }
        let town = town(v, was: was)
        if v.width < Self.nearTo * (isNear ? 1.08 : 1) { return .near(town) }
        if let town { return .city(town) }
        // Hong Kong and Macau are places of their own until China fills the screen round them.
        let land = dots.compactMap { x in x.cc.map { (cc: v.width > 250 && ($0 == "HK" || $0 == "MO") ? "CN" : $0, d: x.d, w: x.w) } }
        guard !land.isEmpty else { return nil }
        // Close enough for a town, and none of the ones on the phone: asked for once the map stops.
        if v.width < 24, land.contains(where: { MapView2D.off($0.d.x, $0.d.y) < 0.4 }) { return .near(nil) }

        // A whole side of the earth, whatever is in it: a phone this wide shows it from nearly pole to pole.
        if v.width / max(0.3, cos(v.lat * .pi / 180)) > 6_800 * (was == .world ? 0.92 : 1) { return .world }

        let all = land.reduce(0) { $0 + $1.w }
        var by: [String: Double] = [:]
        for l in land { by[l.cc, default: 0] += l.w / all }
        // Whatever it's called has to be under the middle too, so going straight out never says Oman over Dubai, or Spain over Porto.
        // A country that's all on the screen is what you're looking at, more than a bigger one that runs off it.
        let middle = underMiddle(v) ?? { ($0.cc, $0.d.lng) }(land.min { MapView2D.off($0.d.x, $0.d.y) < MapView2D.off($1.d.x, $1.d.y) }!)
        var score = by.map { cc, share in (cc: cc, n: share * (1 + 2.5 * inView(cc, v)) * (cc == middle.cc ? 1.8 : 1) * (was == .country(cc) ? 1.15 : 1)) }
        score.sort { ($0.n, $1.cc) > ($1.n, $0.cc) }
        let sum = score.reduce(0) { $0 + $1.n }
        let own = (score.first { $0.cc == middle.cc }?.n ?? 0) / sum
        if v.width < 350 || own >= (v.width < 1_000 ? 0.35 : 0.55) { return .country(middle.cc) }
        // Over a border, close enough that the part of the world says too little: Geneva, with France all round it.
        if v.width < 700, Self.parts[middle.cc] == nil, score[0].n / sum >= 0.5 { return .country(score[0].cc) }

        func share(_ part: @escaping (String, Double) -> String?) -> [(id: String, n: Double)] {
            var n: [String: Double] = [:]
            for l in land { if let p = part(l.cc, l.d.lng) { n[p, default: 0] += l.w / all } }
            return n.map { (id: $0.key, n: $0.value) }.filter { $0.id == part(middle.cc, middle.lng) }.sorted { ($0.n, $1.id) > ($1.n, $0.id) }
        }
        let parts = share { c, _ in Self.parts[c] }, wide = share { Self.continent($0, lng: $1) }
        func holds(_ s: (id: String, n: Double)?, _ line: Double) -> Bool { s.map { $0.n >= (was == .region($0.id) ? line - 0.06 : line) } ?? false }
        if holds(parts.first, 0.6) { return .region(parts[0].id) }
        if holds(wide.first, 0.68) { return .region(wide[0].id) }
        // North and South America are one name together.
        let americas = wide.filter { $0.id == "003" || $0.id == "005" }.reduce(0) { $0 + $1.n }
        if holds(("019", americas), 0.68) { return .region("019") }
        // Two that share the screen between them, each a real part of it: "Africa and Middle East".
        func half(_ c: String, _ lng: Double) -> String? { Self.parts[c] == "ME" ? "ME" : Self.continent(c, lng: lng) }
        var halves: [String: Double] = [:]
        for l in land { if let h = half(l.cc, l.d.lng), h != "AQ" { halves[h, default: 0] += l.w / all } }
        if let one = share(half).first, let two = halves.filter({ $0.key != one.id }).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }), two.value >= 0.2 {
            let a = min(one.id, two.key), b = max(one.id, two.key)
            if one.n + two.value >= (was == .regions(a, b) ? 0.64 : 0.7) { return .regions(a, b) }
        }
        // Nothing fills it, but it's far from the whole world: the part under the middle.
        if let most = share(half).first { return .region(most.id) }
        return .world
    }

    /// The country in the middle, or just off it when that's a harbour or a river mouth: Manhattan, Istanbul.
    private func underMiddle(_ v: MapView2D) -> (cc: String, lng: Double)? {
        for km in [0.0, 8, 25, 60] where km < v.width / 2 {
            for i in 0..<(km == 0 ? 1 : 8) {
                let a = Double(i) * .pi / 4, d = v.dot(km * cos(a) / (v.width / 2), km * sin(a) / (v.height / 2))
                if let cc = outlines.country(lat: d.lat, lng: d.lng) { return (v.width > 250 && (cc == "HK" || cc == "MO") ? "CN" : cc, d.lng) }
            }
        }
        return nil
    }

    /// How much of a country's box is on the screen, 0 to 1.
    private func inView(_ cc: String, _ v: MapView2D) -> Double {
        guard let b = outlines.boxes[cc] else { return 0 }
        var n = 0.0
        for i in 0..<5 { for j in 0..<5 {
            let p = v.place(b.south + (b.north - b.south) * (Double(i) + 0.5) / 5, b.west + (b.east - b.west) * (Double(j) + 0.5) / 5)
            if abs(p.x) <= 1, abs(p.y) <= 1 { n += 1 }
        } }
        return n / 25
    }

    /// The city on the screen: big ones win from further off the middle, small ones only when you're close to them.
    private func town(_ v: MapView2D, was: MapSpot?) -> Town? {
        guard v.width < 420 else { return nil }
        let held: Int? = { switch was { case .city(let t): t.id; case .near(let t): t?.id; default: nil } }()
        let dots = v.dots, under = v.width < 25 ? underMiddle(v)?.cc : nil
        var best: (Town, Double)?
        for t in towns {
            guard abs(t.lat - v.lat) < 6 else { continue }
            let p = v.place(t.lat, t.lng)
            let shape = t.outline.isEmpty ? nil : shapes[t.outline]
            let km = max(abs(p.x) * v.width, abs(p.y) * v.height) / 2
            guard km < v.height + (shape == nil ? t.reach : 120) else { continue }
            let lead = t.id == held ? 1.1 : 1
            // An outline can be far wider than its number of people says: Dubai, Bali.
            let across = shape.map { max(($0.east - $0.west) * 111.32 * cos(t.lat * .pi / 180), ($0.north - $0.south) * 111.32) } ?? 0
            guard v.width <= max(t.upTo, min(260, across * 1.7)) * lead else { continue }
            // How far its nearest edge is from the middle of the screen, 0 when the middle is in it.
            let away = v.width * 0.5, d = hypot(p.x * v.width, p.y * v.height * 0.8) / 2
            var off = max(0, d - t.reach) / away
            if let shape {
                off = shape.holds(.init(lat: v.lat, lng: v.lng)) ? 0 : off
                if off > 0 { for q in dots where shape.holds(.init(lat: q.lat, lng: q.lng)) { off = min(off, MapView2D.off(q.x, q.y)) } }
            }
            // Far out, a city has to be near the middle to name it: Birmingham isn't what a map of Bath and Bristol shows.
            guard off < (v.width > 60 ? 0.7 : 1) else { continue }
            // Close in, the town you're over is the one, however big its neighbour is.
            let score = t.people.squareRoot() * exp(-3.2 * off * off) * lead * (off == 0 && v.width < 25 ? 1.6 : 1)
                // Nor does the one across the border: Johor Bahru, with Singapore over the water.
                * (off > 0 && under.map { $0 != t.country } ?? false ? 0.4 : 1)
            if score > best?.1 ?? 0 { best = (t, score) }
        }
        return best?.0
    }
}
