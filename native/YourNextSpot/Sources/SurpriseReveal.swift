import SwiftUI
import MapKit
import CoreLocation
import CoreHaptics

// MARK: - Surprise me, as a total surprise
//
// One tap, no questions. The pick always has a vote behind it (a friend's Obsessed or Go back, your own hit list,
// or a best-of list), is somewhere you haven't logged, and is near you or in the city you're in. The server ranks
// the vouched ones the same way Recommend me's are ranked (`/recs/rank`); without it, a local score does.
// Then a reveal: a shut door with somebody walking past behind it, which opens onto the spot (SurpriseDoor.swift), and its
// page (SurprisePage.swift).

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

    /// Whether you or your friends already have a place, from what's on the phone. For Find a spot's own pick.
    static func circle(_ store: Store) -> (Place) -> Bool { let c = Circle(store); return { c.has($0) } }

    /// Whether a friend has logged this place, whenever that was: the feed on the phone only goes back so far. Nil when there's
    /// no telling, or nobody to ask about.
    static func friendsBeen(_ p: Place, _ store: Store) async -> Bool? {
        guard !store.friends.isEmpty else { return nil }
        if AppConfig.demo { return Circle(store).has(p) }
        struct Near: Decodable { let places: [BeenThere.Spot] }
        guard API.token != nil, let r: Near = try? await API.call("GET", "/friends/nearby", query: ["lat": String(p.lat), "lng": String(p.lng), "km": "0.2"]) else { return nil }
        return r.places.contains { let q = $0.place.place; return q.id == p.id || Outlet.key(q) == Outlet.key(p) }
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
    static func capped<T>(_ seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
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
        /// The server was asked about this very place, and no friend has shared a visit there.
        var unseen = false, asked = 0
        for r in ranked ?? [] {
            guard let c = byID[r.key], !store.visited(c.place), r.vouch != nil || !c.votes.isEmpty else { continue }
            // The server knows more of what your friends have logged than the feed here does.
            if !familiar, ["friend", "favourite"].contains(r.vouch?.kind) { continue }
            // Asked however late it is: the door can wait a second longer, and saying it wrongly, or not at all, is worse.
            if !familiar, asked == 0 || (asked == 1 && left() > 0.5) {
                asked += 1
                let been = await capped(max(1, min(1.2, left()))) { await friendsBeen(c.place, store) }
                if been == true { continue }
                unseen = been == false
            }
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
        if !pick.familiar, !unseen, asked == 0 {
            let been = await capped(max(1, min(1.2, left()))) { await friendsBeen(c.place, store) }
            unseen = been == false
            pick.familiar = been == true
        }
        pick.unseen = unseen && !pick.familiar
        return .found(pick, votes)
    }

    /// One line for why: a friend's verdict leads, then where it's listed, then any other vote in its own words
    /// (Google's crowd, people on Chili). "Priya is Obsessed, and it's on Asia's 50 Best Bars"; "On your hit list,
    /// and in the MICHELIN Guide"; "4.7 on Google from 2,300 people".
    static func reason(_ votes: [Vote]) -> String {
        let friends = votes.filter { $0.kind == .friend }.sorted { ($0.rating?.rawValue ?? 0) > ($1.rating?.rawValue ?? 0) }
        var lead: String?
        if let f = friends.first, let who = f.who {
            if friends.count > 1, let other = friends[1].who {
                lead = friends.prefix(2).allSatisfy({ $0.rating == .obsessed }) ? String(localized: "\(who) and \(other) are Obsessed") : String(localized: "\(who) and \(other) would go back")
            } else {
                lead = f.rating == .obsessed ? String(localized: "\(who) is Obsessed") : String(localized: "\(who) would go back")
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
    /// Find a spot, once something was chosen there: the pick comes out of that. Without it, from everywhere near you.
    var among: (@MainActor (Set<String>) async -> TotalSurprise.Outcome)? = nil

    #if DEBUG
    /// `-surpriseReveal` opens the reveal on launch; `-surpriseResult` goes straight to the card (screenshots).
    static var launchFlag: Bool { Launch.has("-surpriseReveal") || Launch.has("-surpriseResult") }
    #else
    static var launchFlag: Bool { false }
    #endif

    private enum Stage: Equatable { case shut, opening, result, nothing }
    @State private var stage: Stage = .shut
    @State private var pick: Surprise.Pick?
    /// With nothing in reach: the nearest vouched place, to go to anyway.
    @State private var nearest: Surprise.Nearest?
    @State private var outcome: TotalSurprise.Outcome?
    @State private var names: [String] = []
    @State private var started = Date.now
    @State private var length = 1.0
    /// The door is on screen: until it has faded away over the page.
    @State private var door = true
    /// The page is taking over from the door, so its picture starts as big as the screen.
    @State private var through = false
    /// The page is being made ready behind the shut door, and whether it is.
    @State private var behind = false
    @State private var ready = false
    @State private var exitStart: Date?
    @State private var exitLength = DoorMoment.natural
    @State private var snapshot: UIImage?
    @State private var minimumDone = false
    @State private var skipped: Set<String> = []
    @State private var run = 0
    @State private var haptics = DoorHaptics()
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
            if stage == .result || behind, let pick {
                SurprisePage(pick: pick, through: through, open: stage == .result, onReady: { ready = true },
                             onGo: { go(pick.place) }, onOpen: { open(pick.place) }, onAnother: { another(after: pick) })
                    .id(pick.place.id)
                    .allowsHitTesting(stage == .result).accessibilityHidden(stage != .result)
                    .transition(.asymmetric(insertion: behind ? .identity : .opacity, removal: .opacity))
            }
            // Tap anywhere during the reveal to skip to the spot. A layer of its own: on the whole page, VoiceOver took the X
            // to be as big as the screen.
            if stage == .shut {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { skip() }
                    .accessibilityElement().accessibilityLabel("Skip").accessibilityAddTraits(.isButton)
                    .accessibilityAction { skip() }
            }
            if stage == .nothing { nothing.transition(.opacity) }
            if door, !reduceMotion, length > 0 {
                SurpriseDoor(start: started, exitStart: exitStart, exitLength: exitLength, snapshot: snapshot)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay { GeometryReader { g in
            Button { close() } label: {
                Image(systemName: "xmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Self.cream)
                    .frame(width: 44, height: 44)
                    .background(stage == .result ? Color.black.opacity(0.45) : Color.white.opacity(0.1), in: Circle()).contentShape(Rectangle())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityLabel("Close")
            .padding(.horizontal, Theme.margin).padding(.top, 8)
            // The clock is away while the door is up. On an iPhone with a flat top that frees its 20 points: the X stays where it is.
            .offset(y: max(0, 20 - g.safeAreaInsets.top))
        } }
        .opacity(shown ? 1 : 0)
        .presentationBackground(.clear)
        .alwaysDarkScreen()
        .statusBarHidden(stage == .shut || stage == .opening)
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
        .onDisappear { haptics.stop(); DoorArt.forget() }
    }

    private func appear() {
        // It starts from exactly what was on screen, so the cover can appear at once without a seam.
        if !reduceMotion { snapshot = SurpriseDoor.screen() }
        if snapshot != nil { shown = true } else { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
        #if DEBUG
        if Launch.has("-surpriseResult") { snapshot = nil; start(length: 0); return }
        #endif
        start(length: 1.0)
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
        // The open door fades off the page a moment later.
        let id = run
        Task {
            guard id == run else { return }
            withAnimation(.easeOut(duration: 0.35)) { door = false }
        }
    }

    // MARK: Running the reveal

    /// Whether the spot has a photo: nil until it's been looked for. Never waited on, so a slow one can't hold the door.
    @MainActor private final class Looked { var found: Bool? }

    private func start(length: Double) {
        run += 1
        let id = run
        var length = length
        #if DEBUG
        // -surpriseHold 4: the door stays shut at least that long, for a look at it and for the tests.
        if length > 0, let hold = Launch.value("-surpriseHold").flatMap(Double.init) { length = max(length, hold) }
        #endif
        let d = reduceMotion ? min(length, 0.6) : length
        self.length = d
        started = .now
        exitStart = nil
        exitLength = DoorMoment.natural
        minimumDone = d == 0
        outcome = nil
        names = []
        withAnimation(.easeOut(duration: 0.3)) { stage = .shut; door = d > 0 }
        if d > 0, !reduceMotion { haptics.waiting() }
        let skipping = skipped
        Task {
            let o: TotalSurprise.Outcome
            if let among { o = await among(skipping) }
            else { o = await TotalSurprise.find(store: store, skipping: skipping) { n in if id == run { names = n } } }
            guard id == run else { return }
            // The spot's picture, for the door to open onto: a moment for it at most, then it fades in when it comes.
            if case .found(let p, _) = o {
                let picture = Looked()
                Task { picture.found = await PlaceImages.shared.image(for: p.place, size: RoomPicture.size, open: true, credited: true) != nil }
                let photoBy = Date.now + 1
                while picture.found == nil, Date.now < photoBy { try? await Task.sleep(for: .milliseconds(30)) }
                guard id == run else { return }
                if d > 0, !reduceMotion {
                    // On Another the last spot stays up until the door has covered it.
                    try? await Task.sleep(for: .seconds(max(0, 0.7 - Date.now.timeIntervalSince(started))))
                    guard id == run else { return }
                    ready = false; through = picture.found == true; behind = true; pick = p
                    // The page is finished behind the door before it opens. Not in time, and it opens on the calm ground the map fades in on.
                    let by = Date.now + 1.8
                    while !ready, Date.now < by { try? await Task.sleep(for: .milliseconds(50)); guard id == run else { return } }
                } else { through = false; behind = false }
            }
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
        guard id == run, stage == .shut, let outcome else { return }
        switch outcome {
        case .found(let p, _):
            guard minimumDone else { return }
            pick = p
            _ = RecentPick.remember(p)
            SurpriseMix.remember(familiar: p.familiar)
            guard !reduceMotion, length > 0 else {
                haptics.thud()
                landed(p)
                return
            }
            // The handle goes down and it opens onto the spot, with the thud as it stops.
            exitStart = .now
            stage = .opening
            haptics.opening(over: exitLength)
            Task {
                try? await Task.sleep(for: .seconds(exitLength))
                guard id == run, stage == .opening else { return }
                haptics.thud()
                snapshot = nil
                landed(p)
            }
        case .nothing(let n):
            nearest = n
            haptics.stop()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(settle) { stage = .nothing; door = false; behind = false }
        }
    }

    private func skip() {
        exitLength = 0.9
        minimumDone = true
        land(run)
    }

    private func another(after p: Surprise.Pick) {
        guard Pro.shared.canPick else { offer { another(after: p) }; return }
        skipped.insert(p.place.id)
        snapshot = nil
        start(length: 0.9)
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

    /// It doesn't know where you are because it may not: that's the reason, and Settings is the way on.
    private var lost: Bool {
        nearest == nil && skipped.isEmpty && among == nil && [.denied, .restricted].contains(CLLocationManager().authorizationStatus)
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer()
            // Seen some already: they can come round again. Never a dead end.
            Text(lost ? "Location is off for Chili. Turn it on in Settings to find spots near you." : skipped.isEmpty ? (among == nil ? "Nothing new near you right now" : "Nothing new recommended for what you chose") : "You've seen every recommended place around here")
                .typo(.title).foregroundStyle(Self.cream)
                .fixedSize(horizontal: false, vertical: true)
            if let n = nearest {
                Text(n.metres > 1500 ? "Nearest recommended place: \(n.pick.place.name), \(n.minutes) min by car."
                     : "Nearest recommended place: \(n.pick.place.name), \(n.minutes) min on foot.")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            } else if !lost {
                Text(!net.online ? "You're offline, and picks need a signal." : among != nil ? "Try a wider area or another kind." : store.friends.isEmpty ? "Save a spot you want to try, and it can turn up here."
                     : "When a friend rates somewhere Obsessed or Go back, or you save a spot to your hit list, it can turn up here.")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if !skipped.isEmpty {
                Button { skipped = []; start(length: 0.6) } label: {
                    Label("Go round again", systemImage: "arrow.clockwise").font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50).background(Color.white.opacity(0.1), in: Capsule())
                }
                .buttonStyle(HeavyPressStyle())
            }
            Button {
                if lost {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                } else if let n = nearest {
                    // That one, as the pick.
                    haptics.thud()
                    var p = n.pick
                    p.familiar = ["friend", "favourite"].contains(p.vouch?.kind)
                    pick = p
                    _ = RecentPick.remember(p)
                    landed(p)
                } else {
                    close { onSearch?() }
                }
            } label: {
                Label(lost ? "Open Settings" : nearest == nil ? "Search" : "Show me", systemImage: lost ? "location" : nearest == nil ? "magnifyingglass" : "arrow.right")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
        }
        .padding(Theme.margin)
    }
}
