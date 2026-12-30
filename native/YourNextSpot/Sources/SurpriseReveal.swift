import SwiftUI
import MapKit
import CoreLocation
import CoreHaptics

// MARK: - Surprise me, as a total surprise
//
// One tap, no questions. The pick always has a vote behind it (a friend's Obsessed or Go back, your own hit list,
// or a best-of list), is somewhere you haven't logged, and is near you or in the city you're in. The server ranks
// the vouched ones the same way Recommend me's are ranked (`/recs/rank`); without it, a local score does.
// Then a reveal: the screen drops to coal, rings of ember light stream out of the centre while a rumble builds,
// and on one hard thud the rings stop and the spot fades in.

@MainActor
enum TotalSurprise {
    /// One reason someone vouches for a place.
    struct Vote: Hashable {
        enum Kind: Int { case friend, mine, guide, other }
        let kind: Kind
        var who: String? = nil
        var rating: Rating? = nil
        var source: String? = nil
        var line: String = ""
        var url: String? = nil
    }
    struct Candidate {
        let place: Place
        var votes: [Vote]
        let metres: Double
    }
    enum Outcome {
        case found(Surprise.Pick, [Vote])
        /// Nothing vouched in reach: the nearest vouched place anywhere, when there is one.
        case nothing(Surprise.Nearest?)
    }

    /// Demo builds have no server, so no guide lists: the demo city's best-of lists, for a real-looking reason.
    private static let demoGuides: [String: String] = [
        "odette": "Asia's 50 Best Restaurants", "burnt-ends": "Asia's 50 Best Restaurants",
        "tippling": "Asia's 50 Best Bars", "candlenut": "the MICHELIN Guide", "chye-seng": "the city's best coffee lists",
    ]

    /// Where to start from: you, when you're in the city Home is showing, else its centre.
    static func here(_ store: Store) async -> CLLocation {
        #if DEBUG
        // The made-up new person is in Singapore, wherever the simulator thinks it is.
        if AppConfig.demo, Launch.early { let p = DemoSpots.place("odette"); return CLLocation(latitude: p.lat, longitude: p.lng) }
        #endif
        let c = await CityClock.focus(store.city, ask: true)
        return CLLocation(latitude: c.latitude, longitude: c.longitude)
    }

    /// Every vouched place you haven't been to, in reach of `here`, with all its votes merged.
    static func candidates(store: Store, here: CLLocation, skipping: Set<String>) -> [Candidate] {
        var votes: [String: (Place, [Vote])] = [:]
        func add(_ p: Place, _ v: Vote) {
            guard !store.visited(p) else { return }
            var e = votes[p.id] ?? (p, [])
            if !e.1.contains(v) { e.1.append(v) }
            votes[p.id] = e
        }
        for p in store.wantToGo { add(p, Vote(kind: .mine, line: "On your hit list")) }
        for v in FriendVisit.stillLoved(store.friendVisits) {
            add(v.place, Vote(kind: .friend, who: v.friend.name, rating: v.rating, line: "\(v.friend.name): \(v.rating.short)"))
        }
        for k in Experience.allCases {
            for f in GuidePicks.shared.places(in: store.city, kind: k) {
                add(f.place, Vote(kind: .guide, source: f.source, line: f.line, url: f.url))
            }
        }
        // What people on Chili are logging here lately, what the city's press is on about, and friends' favourites in this
        // city from before the feed began: fewer, quieter votes, but they keep the surprises coming.
        for s in HotRightNow.shared.spots(in: store.city) {
            add(s.place.place, Vote(kind: .other, line: String(localized: "\(s.count) people on Chili logged it lately")))
        }
        for f in TalkedAbout.shared.places(in: store.city) {
            add(f.place, Vote(kind: .other, source: f.item.top?.source, line: f.item.top.map { String(localized: "\($0.source) wrote about it") } ?? String(localized: "People are talking about it"), url: f.item.top?.url))
        }
        for c in cityFavourites where c.city == store.city.id {
            for p in c.places where p.place.place.lat != 0 {
                for f in p.friends.map(\.friend) where !store.friendVisits.contains(where: { $0.friend.id == f.id && $0.place.id == p.place.place.id }) {
                    add(p.place.place, Vote(kind: .friend, who: f.name, rating: Rating(rawValue: p.best) ?? .goBack, line: ExploreVouch.says(f.name, Rating(rawValue: p.best) ?? .goBack)))
                }
            }
        }
        // Nothing else in reach: Home's three for somebody new, each vouched for, so a first tap still finds something.
        #if !APPCLIP
        let inReach = votes.values.contains { p, _ in !skipping.contains(p.id) && here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) <= 40_000 }
        if !inReach { for f in FirstPicks.shared.open(store) { add(f.place, Vote(kind: .other, line: f.why)) } }
        #endif
        if AppConfig.demo {
            // The demo has no lists, and its friends have been everywhere else: two finds.
            if !Launch.early { for id in ["find-one", "find-two"] { add(DemoSpots.place(id), Vote(kind: .other, line: String(localized: "\(6) people on Chili logged it lately"))) } }
            for (id, e) in votes { if let g = demoGuides[id] { votes[id] = (e.0, e.1 + [Vote(kind: .guide, source: g, line: "On \(g)")]) } }
        }
        let t = TastePrefs.shared
        return votes.values.compactMap { p, v in
            let metres = here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
            guard metres <= 40_000, !skipping.contains(p.id), !t.rejected.contains(p.id), !t.rejectedNames.contains(p.name),
                  RightNow.today(p) != .shut else { return nil }
            return Candidate(place: p, votes: v, metres: metres)
        }
    }

    /// Everywhere you or your friends already have: where a friend has been (whatever they thought of it), and your own hit
    /// list. Any outlet counts. A find is somewhere outside all of it.
    private struct Circle {
        private var ids = Set<String>(), brands = Set<String>()
        @MainActor init(_ store: Store) {
            for p in store.wantToGo { add(p) }
            for v in store.friendVisits { add(v.place) }
            for c in TotalSurprise.cityFavourites { for p in c.places { add(p.place.place) } }
            for s in HotRightNow.shared.spots(in: store.city) where s.friends?.isEmpty == false { add(s.place.place) }
        }
        private mutating func add(_ p: Place) { ids.insert(p.id); brands.insert(Outlet.key(p)) }
        func has(_ p: Place) -> Bool { ids.contains(p.id) || brands.contains(Outlet.key(p)) }
    }

    /// Friends' favourites per city, from the server: asked once, kept while the app runs.
    private static var cityFavourites: [(city: String, places: [Social.CityPlace])] = []
    private static func loadFavourites(_ city: City) async {
        guard !AppConfig.demo, API.token != nil, !city.id.isEmpty, !cityFavourites.contains(where: { $0.city == city.id }) else { return }
        if let t: Social.Trip = try? await API.call("GET", "/friends/city", query: ["city": city.name]) { cityFavourites.append((city.id, t.places)) }
    }
    /// Sign-out: these were the last person's friends.
    static func reset() { cityFavourites = [] }

    /// Races `work` against a deadline; nil when the deadline wins.
    private static func capped<T>(_ seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        guard seconds > 0.05 else { return nil }
        return await withTaskGroup(of: T?.self) { g in
            g.addTask { @MainActor in await work() }
            g.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    /// Spots Apple Maps lists nearby (real venues, no chains or junk, new to you), for the server to find votes for:
    /// Google's crowd, people on Chili, the press. Only the ones it vouches for ever come back.
    private static func nearby(_ here: CLLocation, radius: Double, store: Store) async -> [Place] {
        var items: [MKMapItem] = []
        await withTaskGroup(of: [MKMapItem].self) { g in
            for cats in [[MKPointOfInterestCategory.restaurant], [.cafe, .bakery], [.nightlife, .brewery, .winery]] {
                g.addTask {
                    let r = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: min(radius, 8000))
                    r.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
                    return (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                }
            }
            for await batch in g { items += batch }
        }
        var seen = Set<String>()
        return items.compactMap { item -> Place? in
            let name = item.name ?? ""
            guard !name.isEmpty, !Surprise.isJunk(name), !Surprise.isChain(name), !Surprise.isMallUnit(item) else { return nil }
            let p = Place(item: item)
            guard seen.insert(p.id).inserted, !store.visited(p) else { return nil }
            return p
        }
    }

    /// Whether every list has been asked for.
    @MainActor private final class Lists { var ready = false }
    private static func loadGuides(_ city: City, first: [Experience], then: [Experience]) async {
        async let one: Void = GuidePicks.shared.load(city: city, kinds: Array(first.prefix(1)))
        async let two: Void = GuidePicks.shared.load(city: city, kinds: Array(first.dropFirst()))
        _ = await (one, two)
        await GuidePicks.shared.load(city: city, kinds: then)
    }

    /// Gather, rank, pick. `names` gets the real candidate names straight away, for the scan during the reveal.
    /// Answers within about 6 s of the tap: past that, the best of what's vouched on the phone.
    static func find(store: Store, skipping: Set<String>, names: @escaping ([String]) -> Void) async -> Outcome {
        let began = Date.now
        func left() -> Double { 6 - Date.now.timeIntervalSince(began) }
        // Best-of lists resolve in the background; give them a moment, then use whatever's ready.
        let hour = RightNow.hour
        let city = store.city
        // The kinds that suit the hour side by side, then the rest: one after another, bars waited for sixty restaurants.
        let now = Array(RightNow.order(hour).prefix(2)), later = Experience.allCases.filter { !now.contains($0) }
        let lists = Lists()
        let loader = Task {
            async let guides: Void = loadGuides(city, first: now, then: later)
            async let hot: Void = HotRightNow.shared.load(city)
            async let talked: Void = TalkedAbout.shared.load(city: city, store: store)
            async let loved: Void = loadFavourites(city)
            #if !APPCLIP
            // Somebody new may get here before Home has its three.
            if store.justStarted, store.friends.isEmpty, FirstPicks.shared.picks.isEmpty { await FirstPicks.shared.load(store) }
            #endif
            _ = await (guides, hot, talked, loved)
            lists.ready = true
        }
        _ = await capped(1.0) { await loader.value; return true }
        let here = await here(store)
        // Places you were shown in the last few days sit out, unless that leaves nothing.
        let recent = Set(RecentPick.load().filter { ($0.at ?? .distantPast) > Date.now.addingTimeInterval(-4 * 86_400) }.map(\.place.id))
        // Somewhere nobody you know has been, four times in five; a friend's favourite or one off your hit list otherwise.
        let familiar = SurpriseMix.familiar(history: SurpriseMix.history, roll: .random(in: 0..<1))
        func gather() -> [Candidate] {
            let circle = Circle(store)
            return candidates(store: store, here: here, skipping: skipping.union(recent)).filter { circle.has($0.place) == familiar }
        }
        // Asked for now, while the lists come in: there's a second or two to spare here and none later.
        let around = Task { await capped(4) { await nearby(here, radius: 8_000, store: store) } ?? [] }
        var all = gather()
        // Friends' visits are on the phone already and the lists aren't, so whatever was ready first used to be a friend's.
        // Wait for a handful of finds, while the lists are still coming in.
        while all.count < (familiar ? 1 : 5), !lists.ready, left() > 3.6 {
            try? await Task.sleep(for: .milliseconds(200))
            all = gather()
        }
        let circle = Circle(store)
        names(all.map(\.place.name).shuffled())

        // The kinds of place that suit the hour first (coffee by day, bars from 5 pm); anything if none do.
        let suits = RightNow.order(hour)
        let timely = all.filter { suits.contains($0.place.experience) }
        let pool0 = (timely.isEmpty ? all : timely).sorted { $0.metres < $1.metres }
        // Near you first, but with a real choice: wide enough to hold a handful, not the first ring with one place in it.
        // One place nearby used to be the whole pool, so a second tap had nothing left.
        var radius = 40_000.0
        for r in [3_000.0, 8_000, 20_000] where pool0.filter({ $0.metres <= r }).count >= 6 { radius = r; break }
        // Few votes anywhere: ask the server about what's around you rather than the far side of the island.
        if pool0.count < 6 { radius = max(8_000, min(40_000, (pool0.last?.metres ?? 0) * 1.1)) }
        let pool = Array(pool0.filter { $0.metres <= radius }.prefix(28))

        // The same ranking Recommend me uses, in surprise mode: every pick has a vote behind it, never one you've
        // logged, and any of the best five can win. Apple's nearby spots go along so Google's crowd and people on
        // Chili can vouch for them too.
        let t = TastePrefs.shared
        let out = t.rejected.union(skipping).union(recent)
        let found = await capped(min(2, left())) { await around.value } ?? []
        let extras = found.filter { p in !out.contains(p.id) && !t.rejectedNames.contains(p.name) && suits.contains(p.experience)
            && !pool.contains { $0.place.id == p.id } && !circle.has(p)
            && here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) <= radius }
        if all.count < 6, !extras.isEmpty { names((all.map(\.place.name) + extras.prefix(8).map(\.name)).shuffled()) }
        let sent = pool.map { ($0.place, false) } + (familiar && !pool.isEmpty ? [] : extras.prefix(max(0, 40 - pool.count)).map { ($0, false) })
        var ranked: [SmartPicks.Ranked]?
        if !sent.isEmpty {
            ranked = await capped(left()) {
                await SmartPicks.rank(sent, store: store, openNow: true, alsoSkip: Array(skipping), here: here, radius: radius, surprise: true)
            }
        }

        var byID = Dictionary(pool.map { ($0.place.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in extras where byID[p.id] == nil {
            byID[p.id] = Candidate(place: p, votes: [], metres: here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)))
        }
        // The server's order (it already chose its lead from the best five); only ones with a vote, from it or us.
        var chosen: (Candidate, SmartPicks.Ranked?)?
        for r in ranked ?? [] {
            guard let c = byID[r.key], !store.visited(c.place), r.vouch != nil || !c.votes.isEmpty else { continue }
            // The server knows more of what your friends have logged than the feed here does.
            if !familiar, ["friend", "favourite"].contains(r.vouch?.kind) { continue }
            chosen = (c, r); break
        }
        // No answer in time (or no server, as in demo): the best of the phone's own vouched places. Nothing for this
        // hour in reach? Any hour, anywhere in the city, then ones you were shown this week: all before saying there's none.
        if chosen == nil {
            // No finds left: a friend's favourite after all, then the ones you were shown lately, finds first.
            let others = candidates(store: store, here: here, skipping: skipping.union(recent))
            let seen = candidates(store: store, here: here, skipping: skipping)
            let pool = [pool, pool0, all, others, seen.filter { !circle.has($0.place) }, seen].first { !$0.isEmpty } ?? []
            let radius = max(radius, pool.map(\.metres).max() ?? 0)
            let taste = Surprise.Taste(store)
            let local = pool.map { c -> (Candidate, Double) in
                var s = 0.0
                for v in c.votes {
                    switch v.kind {
                    case .friend: s += v.rating == .obsessed ? 3 : 2
                    case .mine: s += 2.5
                    case .guide: s += 2
                    case .other: s += 1
                    }
                }
                if let cz = c.place.realCuisine?.lowercased(), taste.lovedCuisines.contains(cz) { s += 1 }
                if let w = taste.experience[c.place.experience], w > 0 { s += w }
                s -= c.metres / radius * 1.5
                s += Dietary.shared.fit(c.place)
                return (c, s)
            }
            .sorted { $0.1 > $1.1 }
            // Any of the best five, as the server does.
            if let c = local.prefix(5).randomElement()?.0 { chosen = (c, nil) }
        }
        guard let chosen else {
            return .nothing(await capped(4) { await Surprise.nearestVouched(from: here, store: store, filter: nil, beyond: 0, skipping: skipping) })
        }
        let (c, r) = chosen
        var votes = c.votes
        // What the server knows about who vouched, when it's a vote we didn't already have: a guide, Google's
        // crowd, people on Chili, the press. Unknown kinds count as "other", in their own words.
        if let v = r?.vouch {
            let kind: Vote.Kind = switch v.kind { case "friend": .friend; case "favourite": .mine; case "guide": .guide; default: .other }
            if kind == .guide || kind == .other, !votes.contains(where: { $0.kind == kind }) {
                votes.append(Vote(kind: kind, source: v.source, line: v.line, url: v.url))
            }
        }
        guard !votes.isEmpty else { return .nothing(nil) }
        let line = reason(votes)
        let lead = votes.min { $0.kind.rawValue < $1.kind.rawValue }
        let vouch = lead.map {
            SmartPicks.Vouch(kind: r?.vouch?.kind ?? ($0.kind == .friend ? "friend" : $0.kind == .mine ? "favourite" : $0.kind == .other ? "chili" : "guide"),
                             line: line, source: $0.source, url: $0.url)
        }
        var pick = Surprise.Pick(place: c.place, reason: line, rating: r?.rating, ratingCount: r?.ratingCount, tags: r?.tags,
                                 signature: r?.signature, buzz: r?.buzz, mapsUri: r?.google?.mapsUri, priceLevel: r?.google?.priceLevel, vouch: vouch)
        pick.familiar = circle.has(c.place)
        return .found(pick, votes)
    }

    /// One line for why: a friend's verdict leads, then where it's listed, then any other vote in its own words
    /// (Google's crowd, people on Chili). "Priya's Obsessed, and it's on Asia's 50 Best Bars"; "On your hit list,
    /// and in the MICHELIN Guide"; "4.7 on Google from 2,300 people".
    static func reason(_ votes: [Vote]) -> String {
        let friends = votes.filter { $0.kind == .friend }.sorted { ($0.rating?.rawValue ?? 0) > ($1.rating?.rawValue ?? 0) }
        var lead: String?
        if let f = friends.first, let who = f.who {
            if friends.count > 1, let other = friends[1].who {
                lead = friends.prefix(2).allSatisfy({ $0.rating == .obsessed }) ? String(localized: "\(who) and \(other) are Obsessed") : String(localized: "\(who) and \(other) would go back")
            } else {
                lead = f.rating == .obsessed ? String(localized: "\(who)'s Obsessed") : String(localized: "\(who) would go back")
            }
        }
        // Where it's listed: a best-of list, then your own hit list.
        let guide = votes.first { $0.kind == .guide }
        let list = (guide?.source).flatMap { $0.isEmpty ? nil : $0 }
        let inGuide = list?.localizedCaseInsensitiveContains("guide") == true
        let mine = votes.contains { $0.kind == .mine }
        // A vote in its own words: a guide with no list name, Google's crowd, people on Chili, the press.
        let own = ((guide?.source ?? "").isEmpty ? guide?.line : nil) ?? votes.first { $0.kind == .other }?.line
        func lower(_ s: String) -> String {
            guard let c = s.first, c.isUppercase, !s.hasPrefix("Chili"), s.dropFirst().first?.isUppercase != true else { return s }
            return c.lowercased() + s.dropFirst()
        }
        if let lead {
            if let list { return inGuide ? String(localized: "\(lead), and it's in \(list)") : String(localized: "\(lead), and it's on \(list)") }
            if mine { return String(localized: "\(lead), and it's on your hit list") }
            if let own { return String(localized: "\(lead), and \(lower(own))") }
            return lead
        }
        if let list {
            if mine { return inGuide ? String(localized: "In \(list), and on your hit list") : String(localized: "On \(list), and on your hit list") }
            return inGuide ? String(localized: "In \(list)") : String(localized: "On \(list)")
        }
        return mine ? String(localized: "On your hit list") : own ?? String(localized: "Someone you trust vouches for it")
    }
}

// MARK: - The rumble and the thud

/// A continuous rumble that rises in strength and sharpness, then one hard transient when the spot lands.
/// Without Core Haptics, a run of impacts that quicken and harden, then a heavy one.
@MainActor
final class RevealHaptics {
    private var player: CHHapticAdvancedPatternPlayer?
    private var ticks: Task<Void, Never>?

    /// The app's one haptic engine (Weight.swift).
    private func ready() -> CHHapticEngine? { Haptics.engine() }

    func rumble(over seconds: Double) {
        stop()
        guard let e = ready() else { fallback(over: seconds); return }
        let s = max(0.4, seconds)
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12),
        ], relativeTime: 0, duration: 30)
        let intensity = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.12), .init(relativeTime: s * 0.45, value: 0.35),
            .init(relativeTime: s * 0.8, value: 0.7), .init(relativeTime: s, value: 1),
        ], relativeTime: 0)
        let sharp = CHHapticParameterCurve(parameterID: .hapticSharpnessControl, controlPoints: [
            .init(relativeTime: 0, value: 0), .init(relativeTime: s * 0.6, value: 0.2), .init(relativeTime: s, value: 0.55),
        ], relativeTime: 0)
        do {
            let p = try e.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameterCurves: [intensity, sharp]))
            try p.start(atTime: CHHapticTimeImmediate)
            player = p
        } catch {
            fallback(over: seconds)
        }
    }

    /// The landing: one hard hit, with a short low tail so it has weight.
    func thud() {
        stop()
        if let e = ready() {
            let hit = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.75),
            ], relativeTime: 0)
            let tail = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.45),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.05),
            ], relativeTime: 0.01, duration: 0.14)
            if let p = try? e.makePlayer(with: CHHapticPattern(events: [hit, tail], parameters: [])), (try? p.start(atTime: CHHapticTimeImmediate)) != nil { return }
        }
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred(intensity: 1)
    }

    func stop() {
        ticks?.cancel(); ticks = nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    private func fallback(over seconds: Double) {
        ticks = Task { @MainActor in
            let soft = UIImpactFeedbackGenerator(style: .soft), rigid = UIImpactFeedbackGenerator(style: .rigid)
            soft.prepare(); rigid.prepare()
            let start = Date.now
            while !Task.isCancelled {
                let q = min(1, Date.now.timeIntervalSince(start) / max(0.4, seconds))
                (q < 0.6 ? soft : rigid).impactOccurred(intensity: 0.3 + 0.6 * q)
                try? await Task.sleep(for: .milliseconds(Int(150 - 90 * q)))
            }
        }
    }
}

// MARK: - The wormhole

/// The reveal: the screen you were on is pulled into a lens at the centre, then a tunnel of ember light rushes
/// past (Wormhole.metal), then an aperture opens at the far end onto the spot and floods the screen.
struct WormholeView: View {
    let start: Date
    /// When the build-up has run its course: from here the tunnel cruises until the answer is in.
    let build: Double
    /// Set when the answer is in and the exit begins.
    let exitStart: Date?
    let exitLength: Double
    /// The screen underneath at the moment you tapped, for the pull-in. Nil on Another.
    let snapshot: UIImage?
    let place: Place?
    var paused = false

    var body: some View {
        GeometryReader { g in
            let size = g.size
            TimelineView(.animation(minimumInterval: nil, paused: paused)) { tl in
                let f = Frame(now: tl.date, start: start, build: build, exitStart: exitStart, exitLength: exitLength,
                              pulling: snapshot != nil)
                ZStack {
                    if let place, exitStart != nil {
                        ExitView(place: place, size: size)
                    }
                    if let snapshot, f.pull < 1 {
                        Image(uiImage: snapshot).resizable().frame(width: size.width, height: size.height)
                            .layerEffect(ShaderLibrary.wormLens(.float2(size), .float(f.pull)), maxSampleOffset: .zero)
                    }
                    Rectangle().fill(.black)
                        .colorEffect(ShaderLibrary.wormhole(.float2(size), .float(f.t), .float(f.travel), .float(f.speed),
                                                            .float(f.open), .float(f.hole), .float(f.flash)))
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Everything the shaders need at one moment.
    struct Frame {
        var t = 0.0, pull = 1.0, open = 2.0, travel = 0.0, speed = 0.0, hole = 0.0, flash = 0.0

        init(now: Date, start: Date, build: Double, exitStart: Date?, exitLength: Double, pulling: Bool) {
            t = max(0, now.timeIntervalSince(start))
            let lead = pulling ? 0.5 : 0.25
            pull = min(1, t / lead)
            let o = min(1, max(0, (t - lead * 0.3) / (lead * 0.9)))
            open = 2.2 * o * o
            // Speed builds with the square of time, then cruises: travel is its integral, so the flow never jumps.
            let T = max(build, 0.5), tt = min(t, T)
            speed = 0.25 + 0.75 * (tt / T) * (tt / T)
            travel = 0.25 * tt + 0.75 * tt * tt * tt / (3 * T * T) + max(0, t - T)
            if let exitStart {
                let x = max(0, now.timeIntervalSince(exitStart)), L = max(exitLength, 0.2)
                let e = min(1, x / L)
                speed += 1.4 * e
                travel += 0.7 * x * x / L
                hole = 1.7 * pow(e, 2.4)
                flash = e < 0.75 ? 0 : sin((e - 0.75) / 0.25 * .pi) * 0.9
            }
        }
    }

    /// What the aperture opens onto: the spot's real photo, full-bleed, or (with none) its colour as warm light.
    /// Never a giant icon or a street view.
    private struct ExitView: View {
        let place: Place
        let size: CGSize
        @State private var photo: UIImage?
        var body: some View {
            ZStack {
                // With no photo, the aperture opens onto the light of its kind.
                KindLight(kind: place.experience)
                if let photo {
                    Image(uiImage: photo).resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
                }
            }
            .frame(width: size.width, height: size.height)
            .task(id: place.id) {
                // The same picture the card shows, started as soon as the pick came in.
                photo = await PlaceImages.shared.image(for: place, size: CGSize(width: 900, height: 700), open: true)
            }
        }
    }

    /// What is on screen right now, under the reveal (which is still invisible when this runs).
    @MainActor static func screen() -> UIImage? {
        guard let w = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first else { return nil }
        return UIGraphicsImageRenderer(bounds: w.bounds).image { _ in _ = w.drawHierarchy(in: w.bounds, afterScreenUpdates: false) }
    }
}

// MARK: - The screen

/// Full screen: the reveal, then the spot. Home's Surprise and Find a spot's Surprise me both open this.
struct SurpriseReveal: View {
    @ObservedObject private var net = Connectivity.shared
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Open the place page (after this closes).
    var onOpen: (Place) -> Void
    /// "Nothing new with a vote behind it": the one way on, to find a spot.
    var onSearch: (() -> Void)? = nil

    #if DEBUG
    /// `-surpriseReveal` opens the reveal on launch; `-surpriseResult` goes straight to the card (screenshots).
    static var launchFlag: Bool { Launch.has("-surpriseReveal") || Launch.has("-surpriseResult") }
    #else
    static var launchFlag: Bool { false }
    #endif

    private enum Stage: Equatable { case tunnel, exit, result, nothing }
    @State private var stage: Stage = .tunnel
    @State private var pick: Surprise.Pick?
    @State private var votes: [TotalSurprise.Vote] = []
    /// With nothing in reach: the nearest vouched place, to go to anyway.
    @State private var nearest: Surprise.Nearest?
    @State private var outcome: TotalSurprise.Outcome?
    @State private var names: [String] = []
    @State private var started = Date.now
    @State private var length = 1.9
    @State private var exitStart: Date?
    @State private var exitLength = 0.7
    @State private var snapshot: UIImage?
    @State private var minimumDone = false
    @State private var skipped: Set<String> = []
    @State private var run = 0
    @State private var haptics = RevealHaptics()
    /// Out of free picks: the offer first, and once bought, straight on to what was asked for.
    @State private var offering = false
    @State private var then: (() -> Void)?
    /// The whole screen fades in over what's under it, and out again: never a slide.
    @State private var shown = false

    private static let coal = Ember.night
    private static let cream = Ember.cream
    private let settle = Animation.spring(response: 0.5, dampingFraction: 0.85)

    var body: some View {
        ZStack {
            Self.coal.ignoresSafeArea()
            if !reduceMotion, length > 0 {
                WormholeView(start: started, build: length, exitStart: exitStart, exitLength: exitLength,
                             snapshot: snapshot, place: stage == .exit || stage == .result ? pick?.place : nil,
                             paused: stage != .tunnel && stage != .exit)
                    .opacity(stage == .tunnel || stage == .exit ? 1 : 0)
                    .animation(.easeOut(duration: 0.45), value: stage)
            }
            // Tap anywhere during the reveal to skip to the spot. A layer of its own: on the whole page, VoiceOver took the X
            // to be as big as the screen.
            if stage == .tunnel {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { skip() }
                    .accessibilityElement().accessibilityLabel("Skip").accessibilityAddTraits(.isButton)
                    .accessibilityAction { skip() }
            }
            if stage == .result, let pick {
                ResultCard(pick: pick, votes: votes, onGo: { go(pick.place) }, onOpen: { open(pick.place) },
                           onAnother: { another(after: pick) })
                    .transition(.opacity)
            }
            if stage == .nothing { nothing.transition(.opacity) }
        }
        .overlay(alignment: .topLeading) {
            Button { close() } label: {
                Image(systemName: "xmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Self.cream)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.1), in: Circle()).contentShape(Rectangle())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityLabel("Close")
            .padding(.horizontal, Theme.margin).padding(.top, 8)
        }
        .opacity(shown ? 1 : 0)
        .presentationBackground(.clear)
        .alwaysDarkScreen()
        .statusBarHidden(stage == .tunnel || stage == .exit)
        .onAppear {
            guard run == 0 else { return }
            Task {
                // At most a moment for the prices; after that the pick goes ahead.
                for _ in 0..<15 where Pro.shared.worthWaiting { try? await Task.sleep(for: .milliseconds(100)) }
                guard run == 0, !offering else { return }
                guard Pro.shared.canPick else { offer { appear() }; return }
                appear()
            }
        }
        #if !APPCLIP
        .fullScreenCover(isPresented: $offering, onDismiss: offered) { ChiliProView(carriesOn: true, from: .picks) }
        #endif
        .onDisappear { haptics.stop() }
    }

    private func appear() {
        // The pull-in starts from exactly what was on screen, so the cover can appear at once without a seam.
        if !reduceMotion { snapshot = WormholeView.screen() }
        if snapshot != nil { shown = true } else { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
        #if DEBUG
        if Launch.has("-surpriseResult") { snapshot = nil; start(length: 0); return }
        #endif
        start(length: 1.9)
    }

    private func offer(_ next: @escaping () -> Void) { then = next; offering = true }
    private func offered() {
        let next = then
        then = nil
        if Pro.shared.active { next?() } else if !shown { close() }
    }

    /// On screen, with its vote: that's a pick.
    private func landed(_ p: Surprise.Pick) {
        Pro.shared.usedPick(p.place)
        withAnimation(settle) { stage = .result }
    }

    // MARK: Running the reveal

    private func start(length: Double) {
        run += 1
        let id = run
        let d = reduceMotion ? min(length, 0.6) : length
        self.length = d
        started = .now
        exitStart = nil
        exitLength = 0.7
        minimumDone = d == 0
        outcome = nil
        names = []
        withAnimation(.easeOut(duration: 0.3)) { stage = .tunnel }
        if d > 0, !reduceMotion { haptics.rumble(over: d) }
        let skipping = skipped
        Task {
            let o = await TotalSurprise.find(store: store, skipping: skipping) { n in if id == run { names = n } }
            guard id == run else { return }
            // Start the spot's picture now, so the aperture opens onto it.
            if case .found(let p, _) = o { Task { _ = await PlaceImages.shared.image(for: p.place, size: CGSize(width: 900, height: 700), open: true, credited: true) } }
            outcome = o
            land(id)
        }
        if d > 0 {
            Task {
                try? await Task.sleep(for: .seconds(d))
                guard id == run else { return }
                minimumDone = true
                land(id)
            }
        }
    }

    /// The thud: when the pick is in and the build-up has run (or you tapped to skip). Nothing to show lands at once.
    private func land(_ id: Int) {
        guard id == run, stage == .tunnel, let outcome else { return }
        switch outcome {
        case .found(let p, let v):
            guard minimumDone else { return }
            pick = p; votes = v
            _ = RecentPick.remember(p)
            SurpriseMix.remember(familiar: p.familiar)
            guard !reduceMotion, length > 0 else {
                haptics.thud()
                landed(p)
                return
            }
            // Out through the aperture onto the spot, then the thud as it fills the screen.
            exitStart = .now
            stage = .exit
            Task {
                try? await Task.sleep(for: .seconds(exitLength))
                guard id == run, stage == .exit else { return }
                haptics.thud()
                snapshot = nil
                landed(p)
            }
        case .nothing(let n):
            nearest = n
            haptics.stop()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(settle) { stage = .nothing }
        }
    }

    private func skip() {
        exitLength = 0.4
        minimumDone = true
        land(run)
    }

    private func another(after p: Surprise.Pick) {
        guard Pro.shared.canPick else { offer { another(after: p) }; return }
        skipped.insert(p.place.id)
        snapshot = nil
        exitLength = 0.7
        start(length: 1.0)
    }

    private func go(_ p: Place) {
        let m = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
        m.name = p.name
        m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    /// Fade out, then leave without the cover's slide.
    private func close(then next: (() -> Void)? = nil) {
        haptics.stop()
        run += 1
        withAnimation(.easeOut(duration: 0.25)) { shown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { dismiss() }
            next?()
        }
    }

    private func open(_ p: Place) {
        close { onOpen(p) }
    }

    // MARK: Nothing to show

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            // Seen some already: they can come round again. Never a dead end.
            Text(skipped.isEmpty ? "Nothing new with a vote behind it near you yet" : "You've seen every spot with a vote around here")
                .typo(.title).foregroundStyle(Self.cream)
                .fixedSize(horizontal: false, vertical: true)
            if let n = nearest {
                Text(n.metres > 1500 ? "Nearest with a vote: \(n.pick.place.name), \(n.minutes) min by car."
                     : "Nearest with a vote: \(n.pick.place.name), \(n.minutes) min on foot.")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(!net.online ? "You're offline, and picks need a signal." : store.friends.isEmpty ? "Save a spot you want to try, and it can turn up here."
                     : "When a friend rates somewhere Obsessed or Go back, or you save a spot to your hit list, it can turn up here.")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !skipped.isEmpty {
                Button { skipped = []; started = .now; start(length: 1.0) } label: {
                    Label("Go round again", systemImage: "arrow.clockwise").font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50).background(Color.white.opacity(0.1), in: Capsule())
                }
                .buttonStyle(HeavyPressStyle())
            }
            Button {
                if let n = nearest {
                    // That one, as the pick.
                    haptics.thud()
                    pick = n.pick; votes = []
                    _ = RecentPick.remember(n.pick)
                    landed(n.pick)
                } else {
                    close { onSearch?() }
                }
            } label: {
                Label(nearest == nil ? "Find a spot" : "Show me", systemImage: nearest == nil ? "magnifyingglass" : "arrow.right")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
        }
        .padding(Theme.margin)
    }
}

private struct ResultCard: View {
    let pick: Surprise.Pick
    let votes: [TotalSurprise.Vote]
    var onGo: () -> Void
    var onOpen: () -> Void
    var onAnother: () -> Void
    @EnvironmentObject var store: Store

    private var place: Place { pick.place }
    private static let cream = Ember.cream
    private static let card = Ember.nightCard
    @State private var room: CGFloat = 0
    @State private var bar: CGFloat = 0
    @State private var words: CGFloat = 0
    /// The picture takes the room that's left, so the card ends just above the buttons; the words come first when it's tight.
    private var photo: CGFloat {
        guard room > 0, words > 0 else { return UIScreen.main.bounds.height < 700 ? 280 : 420 }
        return max(200, room - bar - 68 - 24 - 40 - words)
    }

    private var icon: String {
        switch votes.map(\.kind).min(by: { $0.rawValue < $1.rawValue }) {
        case .friend: "person.2.fill"
        case .mine: "bookmark.fill"
        case .guide: "book.closed.fill"
        case .other: pick.vouch?.kind == "crowd" ? "chart.line.uptrend.xyaxis" : pick.vouch?.kind == "chili" ? "flame.fill" : "checkmark.seal.fill"
        case nil: "checkmark.seal.fill"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onOpen) {
                    SpotHero(place: place, size: CGSize(width: 900, height: 700), detail: place.kindLine, credited: true)
                        // A small iPhone: the reason and what follows it stay above the buttons.
                        .frame(height: photo)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(HeavyPressStyle(shrink: false))
                .accessibilityHint("Opens the full page")

                VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Image(systemName: icon).scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.emberHi)
                    Text(pick.reason).font(Typo.body).foregroundStyle(Self.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 8)
                .padding(.top, 16)
                if Pro.shared.wasLastFree(place) {
                    Text("That was your last free pick this month.").font(Typo.secondary).foregroundStyle(Self.cream.opacity(0.65))
                        .fixedSize(horizontal: false, vertical: true).padding(.horizontal, 8).padding(.top, 12)
                }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .padding(.bottom, 8)
            .background(Self.card, in: RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous).strokeBorder(Ember.ember.opacity(0.22), lineWidth: 1))
            .padding(.horizontal, Theme.margin)
            // The X, then 16; and 24 above the buttons.
            .padding(.top, 68).padding(.bottom, 24)   // design-ok: 8 and 44 of the X, and 16
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
        .safeAreaInset(edge: .bottom) { actions.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bar = $0 } }
    }

    private var actions: some View {
        let saved = store.wantToGo.contains(place)
        return VStack(spacing: 12) {
            Button(action: onGo) {
                Label("Go", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityHint("Directions in Maps")
            HStack(spacing: 12) {
                Button { store.setHitList(place, on: !saved) } label: {
                    Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(Typo.headline).foregroundStyle(saved ? Ember.emberHi : Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .contentTransition(.opacity)
                }
                .buttonStyle(HeavyPressStyle())
                .accessibilityValue(saved ? "On your hit list" : "")
                Button(action: onAnother) {
                    Label("Another", systemImage: "arrow.clockwise")
                        .font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(HeavyPressStyle())
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 12).padding(.bottom, 8)
        .background(Ember.night)
    }
}
