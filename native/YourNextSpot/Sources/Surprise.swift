import MapKit
import CoreLocation

/// "Surprise me", done properly. Apple Maps gives no ratings, so we score what we can know for free:
/// - it's a real restaurant, café or bar (not a mini mart, grocer, petrol station or food court),
/// - it isn't a global chain,
/// - it looks like a real venue (its own website, a phone number) and we can find a real photo of it,
/// - it fits what you rate highly (kind of spot, cuisine), or a friend or your hit list vouches for it,
/// - it's a short walk, not next door and not across town.
/// Then we pick from the top few so it still feels like a surprise.
@MainActor
enum Surprise {
    struct Pick {
        let place: Place
        let reason: String
        var rating: Double? = nil
        var ratingCount: Int? = nil
        var tags: SmartPicks.Tags? = nil
        var signature: String? = nil
        var buzz: SmartPicks.Buzz? = nil
        var mapsUri: String? = nil
        var priceLevel: String? = nil
        var vouch: SmartPicks.Vouch? = nil
    }

    private static let junk = ["mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "provision", "provisions", "convenience", "7-eleven", "7 eleven",
                               "cheers", "fairprice", "giant", "cold storage", "sheng siong", "petrol", "shell", "esso", "caltex", "spc",
                               "food court", "foodcourt", "kopitiam", "koufu", "food republic", "canteen", "hawker centre", "market",
                               "vending", "kiosk", "pharmacy", "hotel lobby", "catering", "wholesale", "carrefour", "spinneys", "lulu",
                               "waitrose", "tesco", "sainsbury", "sainsburys", "co-op", "spar", "family mart", "familymart", "lawson", "circle k",
                               "insta chef", "instachef", "vending machine"]
    private static let chains = ["mcdonald", "kfc", "subway", "burger king", "starbucks", "pizza hut", "domino", "jollibee", "popeyes",
                                 "texas chicken", "dunkin", "tim hortons", "costa coffee", "the coffee bean", "long john", "a&w",
                                 "mos burger", "4fingers", "carl's jr", "wendy", "taco bell", "papa john", "nando", "five guys",
                                 "shake shack", "gong cha", "koi th", "llao llao", "old chang kee", "toast box", "ya kun", "killiney",
                                 "pret a manger", "greggs", "caffe nero", "itsu", "wagamama", "hardee", "baskin", "krispy kreme",
                                 "luckin", "cotti coffee", "flash coffee", "heytea", "hey tea", "chagee", "mixue", "the alley", "liho",
                                 "koi the", "playmade", "boost juice", "paris baguette", "coffee academics", "tim ho wan", "din tai fung",
                                 "crystal jade", "saizeriya", "sushiro", "genki sushi", "pastamania", "swensen", "fish & co", "astons"]
    private static let allowed: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]

    static func isChain(_ name: String) -> Bool {
        let n = name.lowercased()
        return chains.contains { n.contains($0) }
    }

    /// "#B1-46", "#03-12": a unit in a basement or on an upper floor, which in Singapore means a mall.
    static func isMallUnit(_ item: MKMapItem) -> Bool {
        let a = (item.placemark.title ?? "").uppercased()
        return a.range(of: #"#\s?(B\d|0[2-9]|[1-9]\d)-"#, options: .regularExpression) != nil
    }

    static func isJunk(_ name: String) -> Bool {
        PlaceSearch.has(name, junk)   // whole words: "Smart", "Martha's" and "Lulus" aren't marts
    }

    /// Real travel time from Apple Maps (walking or driving), for "a short walk" or "a quick ride" to mean what it says.
    /// Nothing vouched-for in range: the closest place someone does vouch for, past the edge. Your hit list first
    /// (you already chose those), then a guide's or a friend's, then the food press. Rules only: who vouched, then distance.
    struct Nearest { let pick: Pick; let metres: Double; let minutes: Int }
    @MainActor
    static func nearestVouched(from here: CLLocation, store: Store, filter: Experience?, beyond radius: Double,
                               skipping: Set<String>) async -> Nearest? {
        let hour = RightNow.hour
        let suits: (Place) -> Bool = { p in filter == nil ? RightNow.order(hour).contains(p.experience) : p.experience == filter }
        let reach = 40_000.0   // the city, not the next one over
        func dist(_ p: Place) -> Double { here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) }
        func ok(_ p: Place) -> Bool {
            let d = dist(p)
            return d > radius && d <= reach && suits(p) && !skipping.contains(p.id) && RightNow.today(p) != .shut
                && !TastePrefs.shared.rejected.contains(p.id) && !TastePrefs.shared.rejectedNames.contains(p.name)
        }
        func nearest(_ c: [(Place, SmartPicks.Vouch, String)]) -> (Place, SmartPicks.Vouch, String)? {
            c.filter { ok($0.0) }.min { dist($0.0) < dist($1.0) }
        }
        let hitList = store.wantToGo.map { ($0, SmartPicks.Vouch(kind: "favourite", line: String(localized: "On your hit list")), String(localized: "You saved it")) }
        var others: [(Place, SmartPicks.Vouch, String)] = []
        let kinds = filter.map { [$0] } ?? Array(RightNow.order(hour).prefix(2))
        for k in kinds {
            for f in GuidePicks.shared.places(in: store.city, kind: k) where !store.visited(f.place) {
                others.append((f.place, SmartPicks.Vouch(kind: "guide", line: f.line, source: f.source, url: f.url), f.line))
            }
        }
        for v in store.friendVisits where v.rating.rawValue >= Rating.goBack.rawValue && !store.visited(v.place) {
            others.append((v.place, SmartPicks.Vouch(kind: "friend", line: "\(v.friend.name): \(v.rating.word)"), String(localized: "\(v.friend.name) would go back")))
        }
        for f in TalkedAbout.shared.places(in: store.city) where !store.visited(f.place) {
            let why = f.item.why ?? String(localized: "People in \(store.city.name) are talking about it")
            others.append((f.place, SmartPicks.Vouch(kind: "press", line: why), why))
        }
        guard let best = nearest(hitList) ?? nearest(others) else { return nil }
        let place = best.0, vouch = best.1, reason = best.2
        let metres = dist(place)
        // Further than a walk: say it by car, the way most people would get there.
        let mins = await minutes(from: here, to: place, by: metres > 1500 ? .automobile : .walking) ?? metres / 350
        return Nearest(pick: Pick(place: place, reason: reason, vouch: vouch), metres: metres, minutes: max(1, Int(mins.rounded())))
    }

    static func minutes(from here: CLLocation, to p: Place, by transport: MKDirectionsTransportType) async -> Double? {
        let req = MKDirections.Request()
        req.source = MKMapItem(placemark: MKPlacemark(coordinate: here.coordinate))
        req.destination = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
        req.transportType = transport
        // Apple Maps answers in a second, or not at all when it's busy or rate-limited. Wait 3 s at most, then
        // estimate from the straight-line distance (a little longer than the crow flies), so a slow answer never
        // leaves "Picking…" hanging or throws away every candidate.
        let eta: Double? = await withTaskGroup(of: Double?.self) { g in
            g.addTask { (try? await MKDirections(request: req).calculateETA()).map { $0.expectedTravelTime / 60 } }
            g.addTask { try? await Task.sleep(for: .seconds(3)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
        if let eta { return eta }
        let metres = here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) * 1.3
        return metres / (transport == .walking ? 80 : 350)
    }

    static func pick(near here: CLLocation, store: Store, filter: Experience?, radius: Double = 1500, favourite: Bool = false,
                     within limit: (minutes: Double, transport: MKDirectionsTransportType)? = nil, skipHitList: Bool = false, alsoSkip: Set<String> = [], tier: ListTier? = nil) async -> Pick? {
        // When you don't say what you're after, only kinds of place that suit the hour: cafés by day, bars from 5 pm.
        let hour = RightNow.hour
        let suits: (Place) -> Bool = { p in filter == nil ? RightNow.order(hour).contains(p.experience) : p.experience == filter }
        // An old favourite: one of your own would-go-backs within reach, the ones you haven't been to lately first.
        if favourite {
            let mine = store.visits.filter { $0.rating.rawValue >= Rating.goBack.rawValue && suits($0.place) && !alsoSkip.contains($0.place.id)
                && RightNow.today($0.place) != .shut }
                .filter { CLLocation(latitude: $0.place.lat, longitude: $0.place.lng).distance(from: here) < radius }
            var latest: [String: Visit] = [:]
            for v in mine where (latest[v.place.id]?.visitDate ?? .distantPast) < v.visitDate { latest[v.place.id] = v }
            var pool: [Visit] = []
            for v in latest.values.sorted(by: { $0.visitDate < $1.visitDate }).prefix(8) {
                if let limit { guard let m = await minutes(from: here, to: v.place, by: limit.transport), m <= limit.minutes else { continue } }
                pool.append(v)
                if pool.count == 4 { break }
            }
            guard let v = pool.randomElement() else { return nil }
            let weeks = max(1, Int(Date.now.timeIntervalSince(v.visitDate) / 604_800))
            return Pick(place: v.place, reason: weeks > 3 ? String(localized: "You loved it, and it's been \(weeks) weeks") : String(localized: "One of your favourites, close by"))
        }
        // Your own list leads: you already vetted these. Anywhere within the range you chose (Anywhere means the whole
        // city), never one you've turned down or been shown lately, and not one that's shut for the rest of today.
        // Your own picks skip the chain filter: if Din Tai Fung is on your list, it's on your list.
        let rejected = TastePrefs.shared.rejected.union(alsoSkip)
        let tiers = ListTiers.shared
        let saved = store.wantToGo.filter { p in
            !store.visited(p) && suits(p) && !rejected.contains(p.id) && RightNow.today(p) != .shut
                && CLLocation(latitude: p.lat, longitude: p.lng).distance(from: here) < radius
                && (tier == nil || tiers.tier(p.id).map { tier!.covers($0) } == true)
        }
        if !skipHitList, !saved.isEmpty {
            // The tiered ones (from your own sheet) first, nearer ones a little more often.
            let tiered = saved.filter { tiers.tier($0.id) != nil }
            let pool = (tiered.isEmpty ? saved : tiered)
                .sorted { here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) < here.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lng)) }
            let p = pool.prefix(max(6, pool.count / 2)).randomElement()!
            let close = here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) < 1500
            let reason = tiers.tier(p.id).map { String(localized: "From your list · \($0.label)") } ?? (close ? String(localized: "It's on your hit list, and it's close") : String(localized: "It's on your hit list"))
            return Pick(place: p, reason: reason, vouch: tiers.tier(p.id).map { SmartPicks.Vouch(kind: "favourite", line: String(localized: "You did: on your own list as a \($0.label)")) }
                        ?? SmartPicks.Vouch(kind: "favourite", line: reason))
        }
        // Asked for a tier and none of your own fit: say so rather than guess at someone else's idea of a treat.
        if tier != nil { return nil }

        // Candidates: a wider net than "next door", one request per kind so restaurants don't crowd out bars.
        var items: [MKMapItem] = []
        await withTaskGroup(of: [MKMapItem].self) { g in
            for cats in [[MKPointOfInterestCategory.restaurant], [.cafe, .bakery], [.nightlife, .brewery, .winery]] {
                g.addTask {
                    let r = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: min(radius, 8000))
                    r.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
                    return (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                }
            }
            // Searches as well as "whatever's nearby": the kinds of place you rate well, and the well-reviewed,
            // good-looking spots people actually seek out. Apple ranks these by relevance, so they're a far better
            // pool than the nearest units in a mall.
            for q in queries(store: store, filter: filter) {
                g.addTask {
                    let r = MKLocalSearch.Request()
                    r.naturalLanguageQuery = q
                    r.resultTypes = .pointOfInterest
                    // "Anywhere in the city" means it: searches reach as far as you said (up to 25 km), not just 8.
                    let reach = min(radius, 25000)
                    r.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: reach * 2, longitudinalMeters: reach * 2)
                    let found = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                    return found.filter { ($0.placemark.location?.distance(from: here) ?? .infinity) < reach * 1.1 }
                }
            }
            for await batch in g { items += batch }
        }

        let taste = Taste(store)
        let friendIDs = Set(store.friendVisits.filter { $0.rating.rawValue >= Rating.goBack.rawValue }.map(\.place.id))
        var scored: [(item: MKMapItem, place: Place, score: Double, reason: String)] = []
        var seen = Set<String>()
        for item in items {
            let name = item.name ?? ""
            guard let cat = item.pointOfInterestCategory, allowed.contains(cat), !name.isEmpty, !isJunk(name) else { continue }
            let place = Place(item: item)
            guard seen.insert(place.id).inserted, !store.visited(place), suits(place) else { continue }
            let lower = name.lowercased()
            let chain = chains.contains { lower.contains($0) }
            let d = item.placemark.location?.distance(from: here) ?? 2000
            var score = 0.0, reason = String(localized: "Highly specific, close by, and new to you")
            if item.url != nil { score += 2 }            // a real venue usually has its own site
            if item.phoneNumber != nil { score += 0.5 }
            if chain { score -= 6 }
            // A unit in a mall (a basement or upper-floor unit number) rarely makes a sit-down pick. Out entirely
            // once you've said "Mall food" to one.
            if Self.isMallUnit(item) {
                if TastePrefs.shared.counts.mall > 0 { continue }
                score -= 2
            }
            // Like the places you love: same cuisine as one you'd go back to, or the same kind of spot.
            if let cz = place.realCuisine?.lowercased(), taste.lovedCuisines.contains(cz) {
                score += 2.5; reason = String(localized: "Like the \(loc(place.realCuisine ?? cz).lowercased()) spots you keep going back to")
            }
            if taste.lovedAreas.contains(place.area.lowercased()), !place.area.isEmpty { score += 0.75 }
            score += d < 150 ? -1 : (d < radius * 0.8 ? 1 : 0)   // not the place downstairs, not at the very edge
            if let w = taste.experience[place.experience], w > 0 { score += w
                reason = switch place.experience {
                case .restaurant: String(localized: "You rate restaurants highly")
                case .coffee: String(localized: "You rate cafés highly")
                case .bar: String(localized: "You rate bars highly")
                }
            }
            if let w = taste.cuisine[place.cuisine.lowercased()], w > 0 { score += w * 1.5; reason = String(localized: "You keep rating \(loc(place.cuisine).lowercased()) well") }
            if friendIDs.contains(place.id) { score += 3; reason = String(localized: "A friend would go back") }
            score += Dietary.shared.fit(place)   // what you eat, weighed as the server does
            scored.append((item, place, score, reason))
        }
        scored.removeAll { rejected.contains($0.place.id) }
        scored.sort { $0.score > $1.score }

        // What the city's food press is talking about, when it's within reach: up to 10 more for the server to weigh.
        var talked: [(item: MKMapItem, place: Place, score: Double, reason: String)] = []
        for f in TalkedAbout.shared.places(in: store.city) where talked.count < 10 {
            let p = f.place
            guard !seen.contains(p.id), !store.visited(p), suits(p), !rejected.contains(p.id) else { continue }
            guard CLLocation(latitude: p.lat, longitude: p.lng).distance(from: here) < max(radius, 1500) * 1.2 else { continue }
            talked.append((f.mapItem, p, 1, f.item.why ?? String(localized: "People in \(store.city.name) are talking about it")))
        }
        // Places a guide vouches for (the 50 Best lists, MICHELIN, the best coffee lists, Chili's picks), within reach:
        // up to 20, ahead of whatever Apple lists nearby.
        var guide: [(item: MKMapItem, place: Place, score: Double, reason: String)] = []
        var guideVouch: [String: SmartPicks.Vouch] = [:], guideSite: [String: Bool] = [:]
        let guideKinds = filter.map { [$0] } ?? Array(RightNow.order(hour).prefix(2))
        for k in guideKinds {
            for f in GuidePicks.shared.places(in: store.city, kind: k) where guide.count < 20 {
                let p = f.place
                guard !store.visited(p), suits(p), !rejected.contains(p.id), !guide.contains(where: { $0.place.id == p.id }) else { continue }
                guard CLLocation(latitude: p.lat, longitude: p.lng).distance(from: here) <= radius else { continue }
                guide.append((MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate)), p, 5, f.line))
                guideSite[p.id] = f.website
                guideVouch[p.id] = SmartPicks.Vouch(kind: "guide", line: f.line, source: f.source, url: f.url)
            }
        }
        let guideIDs = Set(guide.map(\.place.id))
        scored.removeAll { guideIDs.contains($0.place.id) }
        talked.removeAll { guideIDs.contains($0.place.id) }
        let candidates = guide + Array(scored.prefix(max(0, 40 - talked.count - guide.count))) + talked
        guard !candidates.isEmpty else { return nil }

        // The smart way: our server knows what each place really is (food court, mall unit, aesthetic café...),
        // weighs it against your taste and people like you, and checks Google's rating on the final few.
        let want = filter.map { $0 == .coffee ? "coffee" : $0 == .bar ? "bar" : "restaurant" } ?? ""
        if let smart = await SmartPicks.rank(candidates.map { ($0.place, $0.item.url != nil || guideSite[$0.place.id] == true) }, store: store, want: want, openNow: true, alsoSkip: Array(alsoSkip),
                                             here: here, radius: radius, strict: true) {
            let byID = Dictionary(candidates.map { ($0.place.id, $0) }, uniquingKeysWith: { a, _ in a })
            // Vouched only: a vote from the server (a friend, a guide, the press, Chili, Google's crowd) or a guide's
            // own pick. Never an unknown: a place nobody vouches for is a gamble, not a recommendation.
            var good: [Pick] = []
            for r in smart {
                guard let c = byID[r.key], let vouch = r.vouch ?? guideVouch[c.place.id] else { continue }
                if let limit { guard let m = await minutes(from: here, to: c.place, by: limit.transport), m <= limit.minutes else { continue } }
                // Within the distance you chose, as the crow flies.
                guard CLLocation(latitude: c.place.lat, longitude: c.place.lng).distance(from: here) <= radius else { continue }
                good.append(Pick(place: c.place, reason: vouch.line, rating: r.rating, ratingCount: r.ratingCount, tags: r.tags,
                                 signature: r.signature, buzz: r.buzz, mapsUri: r.google?.mapsUri, priceLevel: r.google?.priceLevel, vouch: vouch))
                if good.count == 3 { break }
            }
            // The best three vouched ones, then one of them at random: the same question shouldn't get the same answer.
            if let p = good.randomElement() { return p }
        }

        // No unvouched fallback: a place only Apple Maps knows about (a vending machine with a website, a mall
        // kiosk) is never a recommendation. Without the server, only a guide's pick within reach may be shown.
        var vouched: [Pick] = []
        for g in guide where !Dietary.shared.clashes(g.place) {
            if let limit { guard let m = await minutes(from: here, to: g.place, by: limit.transport), m <= limit.minutes else { continue } }
            vouched.append(Pick(place: g.place, reason: g.reason, vouch: guideVouch[g.place.id]))
            if vouched.count == 3 { break }
        }
        return vouched.randomElement()
    }

    /// What to search for around you: what you'd go back to, plus the well-reviewed, good-looking places for the
    /// kind of spot you asked for (or that suits the hour).
    @MainActor static func queries(store: Store, filter: Experience?) -> [String] {
        let kinds = filter.map { [$0] } ?? RightNow.order(RightNow.hour)
        var q: [String] = []
        for k in kinds.prefix(2) {
            switch k {
            case .coffee: q += ["specialty coffee", "aesthetic cafe", "brunch cafe"]
            case .bar: q += ["cocktail bar", "rooftop bar", "wine bar"]
            default: q += ["best restaurants", "fine dining", "popular restaurant"]
            }
        }
        // Your favourite cuisines, most loved first.
        let t = Taste(store)
        let top = t.cuisine.filter { $0.value > 0 && !$0.key.isEmpty && t.lovedCuisines.contains($0.key) }.sorted { $0.value > $1.value }.prefix(3)
        if filter == nil || filter == .restaurant { q += top.map { "\($0.key) restaurant" } }
        return Array(q.prefix(8))
    }

    /// What you like, from your own verdicts: positive for things you rate well, negative for things you don't.
    struct Taste {
        var experience: [Experience: Double] = [:]
        var cuisine: [String: Double] = [:]
        /// Cuisines and neighbourhoods of the places you'd go back to.
        var lovedCuisines = Set<String>(), lovedAreas = Set<String>()
        @MainActor init(_ store: Store) {
            for v in store.visits {
                let w = Double(v.rating.rawValue) - 3   // never -2 … obsessed +2
                experience[v.place.experience, default: 0] += w * 0.25
                cuisine[v.place.cuisine.lowercased(), default: 0] += w * 0.5
                if v.rating.rawValue >= Rating.goBack.rawValue {
                    if let cz = v.place.realCuisine?.lowercased() { lovedCuisines.insert(cz) }
                    lovedAreas.insert(v.place.area.lowercased())
                }
            }
            experience = experience.mapValues { min(2, $0) }
            cuisine = cuisine.mapValues { min(2, $0) }
        }
    }
}

import SwiftUI

/// Home's Surprise me (unlocks at 10 spots): say how far you'll go, what you're after and new or familiar, then reveal.
struct SurpriseSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// "Pick for now": skip the questions and pick straight away, for the time of day, within a quick ride.
    var instant = false
    var onPick: (Place) -> Void

    /// How far you'll go, as the crow flies: the slider's stops. The last one is anywhere in the city.
    static let stops: [Double] = [500, 1000, 2000, 3000, 5000, 8000, 12000, 20000, 40000]
    static func label(_ m: Double) -> String { m >= 1000 ? "\(Int(m / 1000)) km" : "\(Int(m)) m" }
    @AppStorage("surprise.reach") private var stop = 2
    @State private var skipped: Set<String> = []
    /// "Pick another" and "Not for me" stay on the kind of place you were just shown, even when you asked for Anything.
    @State private var nextKind: Experience?
    @State private var recent: [RecentPick] = RecentPick.load()
    @State private var kind: Experience? = nil
    @State private var familiar = false
    /// "What's it for?": only your own tiered spots, from the sheet you brought in.
    @State private var forTier: ListTier?
    @State private var working = false
    @State private var note: String?
    /// The closest vouched-for place past the edge, when nothing in range is.
    @State private var nearest: Surprise.Nearest?
    @State private var pick: Surprise.Pick?
    @State private var article: WebPage?
    @ObservedObject private var taste = TastePrefs.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(instant ? "Choose how far and what you're after, then press Pick for me." : "Three quick taps and we'll pick for you.")
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    group(String(localized: "How far will you go?")) { distance }
                    group(String(localized: "What are you after?")) {
                        HStack(spacing: 8) {
                            chip(String(localized: "Anything"), on: kind == nil) { kind = nil }
                            ForEach(Experience.allCases, id: \.self) { e in chip(e.name, on: kind == e) { kind = e } }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    group(String(localized: "New or familiar?")) {
                        option(String(localized: "Somewhere new"), String(localized: "A spot you haven't tried"), "sparkles", on: !familiar) { familiar = false }
                        option(String(localized: "An old favourite"), String(localized: "One you said you'd go back to"), "heart.fill", on: familiar) { familiar = true }
                    }
                    // Only once you've brought in a list with tiers: then "a treat" means your idea of one.
                    if !familiar, !ListTiers.shared.isEmpty {
                        group(String(localized: "What's it for?")) {
                            HStack(spacing: 6) {
                                chip(String(localized: "Any"), on: forTier == nil) { forTier = nil }
                                ForEach([ListTier.everyday, .treat, .occasion, .celebration]) { t in
                                    chip(t.short, on: forTier == t) { forTier = t }
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !familiar {
                        group(String(localized: "Your taste")) {
                            HStack(spacing: 8) {
                                ForEach(TastePrefs.Budget.allCases, id: \.self) { b in chip(b.title, on: taste.budget == b) { taste.budget = b } }
                            }
                            HStack(spacing: 8) {
                                ForEach(TastePrefs.Style.allCases, id: \.self) { st in chip(st.title, on: taste.style == st) { taste.style = st } }
                            }
                            Toggle(isOn: $taste.newcomer) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("New in town").font(Typo.headline)
                                    Text("Places worth travelling for first").font(Typo.caption).foregroundStyle(Ember.ink2)
                                }
                            }
                            .tint(Ember.ember)
                            .padding(12).emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                            Toggle(isOn: $taste.looks) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Good-looking places matter").font(Typo.headline)
                                    Text("Lean towards spots with a look, not just the food").font(Typo.caption).foregroundStyle(Ember.ink2)
                                }
                            }
                            .tint(Ember.ember)
                            .padding(12).emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        }
                    }
                    if !recent.isEmpty { recentRow }
                }
                .padding(Theme.margin)
            }
            .background(Theme.ground)
            .navigationTitle(instant ? "Recommend me" : "Surprise me")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom) { footer }
            .overlay { if let pick { reveal(pick).transition(.opacity) } }
            .animation(.easeOut(duration: 0.3), value: pick?.place.id)
            .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
            .task { await GuidePicks.shared.load(city: store.city, kinds: RightNow.order(RightNow.hour) + Experience.allCases.filter { !RightNow.order(RightNow.hour).contains($0) }) }
        }
    }

    /// Go: the nearest vouched-for place, as the pick.
    private func goTo(_ n: Surprise.Nearest) {
        withAnimation(.easeOut(duration: 0.25)) { pick = n.pick }
        recent = RecentPick.remember(n.pick)
        note = nil
        nearest = nil
    }

    /// Widen: out to where that one is, and look again for anything as close.
    private func widenOut(to n: Surprise.Nearest) {
        let i = Self.stops.firstIndex(where: { $0 >= n.metres * 1.1 })
        stop = i ?? Self.stops.count - 1
        go()
    }

    /// The note when nothing's in range, its Go / Widen, and Pick for me.
    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Nothing vouched-for in range: say so plainly, and one tap to look further.
            if let note, !working {
                Text(note).font(Typo.headline).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if let n = nearest {
                    // Go: that one. Widen: look again out to there, for anything as close.
                    HStack(spacing: 10) {
                        EmberButton(title: String(localized: "Go"), icon: "arrow.turn.up.right") { goTo(n) }
                        CreamButton(title: String(localized: "Widen"), icon: "arrow.up.left.and.arrow.down.right") { widenOut(to: n) }
                    }
                    .sensoryFeedback(.impact(weight: .light), trigger: stop)
                } else if let w = widen {
                    CreamButton(title: w.title, icon: "arrow.up.left.and.arrow.down.right") {
                        stop = w.stop; go()
                    }
                    .sensoryFeedback(.impact(weight: .light), trigger: stop)
                }
            }
            PrimaryButton(title: working ? String(localized: "Picking…") : String(localized: "Pick for me"), icon: "dice.fill") { go() }
                .disabled(working)
        }
        .transition(.opacity)
            .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            // With a note up, the page underneath steps back so the words read cleanly.
            .background {
                if note != nil && !working {
                    LinearGradient(stops: [.init(color: Theme.ground.opacity(0), location: 0), .init(color: Theme.ground, location: 0.12)],
                                   startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea(edges: .bottom)
                        .transition(.opacity)
                }
            }
    }

    /// The distance slider, with what it means in minutes.
    private var distance: some View {
        let metres = Self.stops[min(max(stop, 0), Self.stops.count - 1)]
        let anywhere = stop >= Self.stops.count - 1
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(anywhere ? "Anywhere in \(store.city.name)" : "Within \(Self.label(metres))").font(Typo.headline).foregroundStyle(Theme.ink)
                Spacer()
            }
            Slider(value: Binding(get: { Double(stop) }, set: { stop = Int($0.rounded()) }), in: 0...Double(Self.stops.count - 1), step: 1)
                .tint(Ember.ember)
                .accessibilityValue(anywhere ? String(localized: "Anywhere in \(store.city.name)") : Self.label(metres))
            if !anywhere {
                let walk = Int((metres / 80).rounded()), car = Int((metres / 350).rounded()) + 3
                Text(walk <= 60 ? "About \(walk) min on foot · \(car) min by car" : "About \(car) min by car")
                    .font(Typo.caption).foregroundStyle(Ember.ink2)
            } else {
                Text("Wherever the best pick is, across town if need be.").font(Typo.caption).foregroundStyle(Ember.ink2)
            }
        }
        .padding(14)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .sensoryFeedback(.selection, trigger: stop)
    }

    /// The last few picks, so closing the card never loses a spot.
    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent picks").font(Typo.section).tracking(-0.4)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(recent) { r in
                        Button { pick = Surprise.Pick(place: r.place, reason: r.reason) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PlaceThumb(place: r.place, size: CGSize(width: 260, height: 180), corner: 12, hero: true).frame(width: 130, height: 90)
                                Text(r.place.name).font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(4).minimumScaleFactor(0.75)
                                Text(r.place.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                            }
                            .frame(width: 130, alignment: .leading)
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    /// The pick as a proper card: photo, facts, why, what to order, and everything you'd do next.
    private func reveal(_ p: Surprise.Pick) -> some View {
        PickCard(pick: p, working: working, onOpen: { dismiss(); onPick(p.place) }, onAnother: {
            another(after: p)
        }, onNotForMe: { why in
            taste.notForMe(p.place, because: why)
            if why == .far { stop = max(0, min(stop, Self.stops.count - 1) - 1) }
            // Straight on to the next one: that's what "not for me" means.
            another(after: p)
        }, onClose: { pick = nil }, article: $article)
        // A fresh card for each pick, so nothing (the photo, the hours) carries over from the last one.
        .id(p.place.id)
    }

    /// The next pick, same kind of place as this one, never this one again this session.
    private func another(after p: Surprise.Pick) {
        skipped.insert(p.place.id)
        if kind == nil { nextKind = p.place.experience }
        go(keepCard: true)
    }

    /// `keepCard`: from Pick another or Not for me, the card stays up (its buttons say Picking…) until the next one lands.
    private func go(keepCard: Bool = false) {
        if !keepCard { nextKind = nil }
        working = true; note = nil; nearest = nil
        Task {
            defer { working = false }
            // Demo builds have no real location (on a phone this is live GPS), so they start from the city centre.
            guard let c = await Here.shared.coordinate() ?? (AppConfig.demo ? store.city.center : nil) else {
                note = String(localized: "Turn on location in Settings so we know where you're starting from."); return
            }
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let radius = Self.stops[min(max(stop, 0), Self.stops.count - 1)]
            // Places you were shown in the last few days sit out too, so the same question gets a new answer.
            let recentIDs = Set(RecentPick.load().filter { ($0.at ?? .distantPast) > Date.now.addingTimeInterval(-4 * 86_400) }.map(\.place.id))
            let (filter, favourite, skip, forWhat) = (kind ?? nextKind, familiar, false, forTier)
            var also = skipped.union(recentIDs)
            // However slow the network or Apple Maps is, the button never sits on "Picking…" for more than 40 s.
            enum Outcome { case found(Surprise.Pick), none, slow }
            func attempt(_ skipping: Set<String>) async -> Outcome {
                await withTaskGroup(of: Outcome.self) { g in
                    g.addTask { @MainActor in
                        await TalkedAbout.shared.load(city: store.city, store: store)
                        // The guide's places for this kind, resolving in the background; whatever's ready counts now.
                        let kinds = filter.map { [$0] } ?? Array(RightNow.order(RightNow.hour).prefix(2))
                        Task { await GuidePicks.shared.load(city: store.city, kinds: kinds) }
                        return await Surprise.pick(near: here, store: store, filter: filter, radius: radius, favourite: favourite,
                                                   within: nil, skipHitList: skip, alsoSkip: skipping, tier: forWhat).map(Outcome.found) ?? .none
                    }
                    g.addTask { try? await Task.sleep(for: .seconds(40)); return .slow }
                    let first = await g.next() ?? .none
                    g.cancelAll()
                    return first
                }
            }
            var outcome = await attempt(also)
            // Run out of new ones? Recent picks may come back, but never one you skipped just now.
            if case .none = outcome, !recentIDs.subtracting(skipped).isEmpty {
                also = skipped
                outcome = await attempt(also)
            }
            if case .found(let found) = outcome {
                withAnimation(.easeOut(duration: 0.25)) { pick = found }
                recent = RecentPick.remember(found)
            } else if case .slow = outcome {
                pick = nil
                note = String(localized: "That took too long. Check your connection and try again.")
            } else {
                pick = nil
                let city: String? = stop >= Self.stops.count - 1 ? store.city.name : nil, reach = Self.label(radius)
                // Not when you asked for your own tier or favourites: those are yours to widen.
                if forTier == nil, !familiar, stop < Self.stops.count - 1,
                   let n = await Surprise.nearestVouched(from: here, store: store, filter: filter, beyond: radius, skipping: skipped) {
                    nearest = n
                    note = n.metres > 1500 ? String(localized: "Nothing vouched within \(reach). Nearest: \(n.pick.place.name), \(n.minutes) min by car")
                        : String(localized: "Nothing vouched within \(reach). Nearest: \(n.pick.place.name), \(n.minutes) min on foot")
                    return
                }
                note = if let tier = forTier?.label {
                    city.map { String(localized: "None of your \(tier) spots in \($0). Widen it, or pick Any.") }
                        ?? String(localized: "None of your \(tier) spots within \(reach). Widen it, or pick Any.")
                } else if familiar {
                    city.map { String(localized: "None of your favourites in \($0).") } ?? String(localized: "None of your favourites within \(reach).")
                } else if keepCard {
                    city.map { String(localized: "That's everything worth it in \($0).") } ?? String(localized: "That's everything worth it within \(reach).")
                } else {
                    city.map { String(localized: "Nothing worth it in \($0) right now.") } ?? String(localized: "Nothing worth it within \(reach) right now.")
                }
            }
        }
    }

    /// One step further out than now: a quick ride (8 km), then anywhere in the city.
    private var widen: (title: String, stop: Int)? {
        let last = Self.stops.count - 1, ride = Self.stops.firstIndex(of: 8000) ?? last - 3
        if stop < ride { return (String(localized: "Try a quick ride"), ride) }
        if stop < last { return (String(localized: "Anywhere in \(store.city.name)"), last) }
        return nil
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(Typo.section).tracking(-0.4); c() }
    }
    private func option(_ t: String, _ sub: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35).foregroundStyle(on ? .white : Ember.ink)
                    .frame(width: 38, height: 38)
                    .background { if on { EmberFill(shape: Circle(), glow: false) } else { Circle().fill(Ember.wash) } }
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(sub).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
                Spacer()
                if on { Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ember) }
            }
            .padding(12)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous).strokeBorder(on ? Ember.ember : .clear, lineWidth: 2))
        }
        .buttonStyle(.pressable)
    }
    private func chip(_ t: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            Text(t).font(.system(.subheadline, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? Ember.selectedText : Ember.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? AnyShapeStyle(Ember.selectedFill) : AnyShapeStyle(Ember.solidGlass), in: RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

/// Reason chips that wrap onto as many lines as they need.
struct FlowChips: View {
    let items: [(id: String, title: String)]
    var tap: (String) -> Void
    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(items, id: \.id) { it in
                Button { tap(it.id) } label: {
                    Text(it.title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .glass(Capsule(), shadow: false)
                        .overlay(Capsule().strokeBorder(Theme.ink.opacity(0.12)))
                }
                .buttonStyle(.pressable)
            }
        }
    }
}


// MARK: - Recent picks

struct RecentPick: Codable, Identifiable {
    let place: Place
    let reason: String
    /// When it was shown. Older saves have none.
    var at: Date? = nil
    var id: String { place.id }
    private static let key = "surprise.recent"

    static func load() -> [RecentPick] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentPick].self, from: $0) } ?? []
    }

    /// Newest first, ten at most, each spot once.
    static func remember(_ p: Surprise.Pick) -> [RecentPick] {
        let list = Array(([RecentPick(place: p.place, reason: p.reason, at: .now)] + load().filter { $0.place.id != p.place.id }).prefix(10))
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        return list
    }
}

// MARK: - The pick, as a card worth acting on

struct PickCard: View {
    let pick: Surprise.Pick
    /// The next pick is on its way: the buttons say so and don't take a second tap.
    var working = false
    var onOpen: () -> Void
    var onAnother: () -> Void
    var onNotForMe: (TastePrefs.NotForMe) -> Void
    var onClose: () -> Void
    @Binding var article: WebPage?
    @EnvironmentObject var store: Store
    @State private var askWhy = false
    @State private var info: PlaceInfo?
    @State private var item: MKMapItem?
    @State private var away: String?
    @State private var book: BookingLink?
    @State private var listing = false
    @State private var shown = false

    private var place: Place { pick.place }

    /// Who vouches for this pick, in a line, with the source to check for yourself.
    private func vouchLine(_ v: SmartPicks.Vouch) -> some View {
        let icon = switch v.kind {
        case "favourite": "heart.fill"
        case "friend": "person.2.fill"
        case "guide": "book.closed.fill"
        case "press", "instagram": "newspaper.fill"
        case "chili": "flame.fill"
        case "crowd": "chart.line.uptrend.xyaxis"
        default: "person.3.fill"
        }
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: icon).scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ember)
            VStack(alignment: .leading, spacing: 4) {
                Text("Who vouched").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                Text(v.line).font(Typo.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                if let u = v.url.flatMap(URL.init(string:)) {
                    Button { article = WebPage(url: u) } label: {
                        HStack(spacing: 3) {
                            Text(v.source ?? u.host() ?? String(localized: "Source"))
                            Image(systemName: "arrow.up.right").scaledFont(10, .bold, cap: 1.35)
                        }
                        .font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ember)
                    }
                    .buttonStyle(.plain)
                    .sensoryFeedback(.selection, trigger: article?.url)
                } else if let src = v.source {
                    Text(src).font(Typo.caption).foregroundStyle(Ember.ink2)
                }
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                facts
                if let v = pick.vouch { vouchLine(v) } else { Text(pick.reason).font(Typo.body).foregroundStyle(Theme.ink) }
                if let sig = pick.signature, !sig.isEmpty {
                    Label("Get the \(sig)", systemImage: "star.bubble").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                }
                if let b = pick.buzz, let u = URL(string: b.url) {
                    Button { article = WebPage(url: u) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\u{201C}\(b.line)\u{201D}").font(Typo.secondary).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                            Label(b.source, systemImage: "newspaper").font(Typo.caption.weight(.semibold)).foregroundStyle(Theme.primaryText)
                        }
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .glass(RoundedRectangle(cornerRadius: Corner.small, style: .continuous), shadow: false)
                    }
                    .buttonStyle(.pressable)
                }
                actions
                save
            }
            .padding(Theme.margin)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 8) {
                // Right above the buttons, where your thumb already is: what was off, then straight to the next one.
                if askWhy && !working {
                    Text("What was off? We'll find you another.").font(Typo.headline).foregroundStyle(Theme.ink)
                    FlowChips(items: TastePrefs.NotForMe.allCases.map { ($0.id, $0.title) }) { id in
                        if let why = TastePrefs.NotForMe(rawValue: id) { askWhy = false; onNotForMe(why) }
                    }
                    .transition(.opacity)
                }
                PrimaryButton(title: String(localized: "Open full page"), icon: "arrow.right", action: onOpen)
                HStack {
                    Button(working ? "Picking…" : "Pick another") { askWhy = false; onAnother() }
                    Spacer()
                    Button(askWhy ? "Keep this one" : "Not for me") { withAnimation(.easeOut(duration: 0.2)) { askWhy.toggle() } }
                }
                .font(Typo.headline).foregroundStyle(Theme.primaryText).frame(minHeight: 44)
                .disabled(working)
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 10)
            .background(Theme.ground)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { shown = true } }
        .sheet(isPresented: $listing) { SaveToListSheet(place: place).environmentObject(store) }
        .task(id: place.id) { await load() }
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            PlaceThumb(place: place, item: item, size: CGSize(width: 900, height: 600), corner: 24, hero: true, googleMark: true)
                .frame(height: 230)
            LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .center, endPoint: .bottom)
                .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .allowsHitTesting(false)
            Text(place.name).font(Typo.display(30)).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.7)
                .padding(18).padding(.bottom, 4)
        }
        .frame(height: 230)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark").scaledFont(13, .bold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.35), in: Circle()).tapTarget()
            }
            .accessibilityLabel("Back to the questions")
            .padding(12)
        }
    }

    private var price: String? {
        if let t = pick.tags?.priceTier, t > 0 { return String(repeating: "$", count: min(t, 4)) }
        switch pick.priceLevel {
        case "PRICE_LEVEL_INEXPENSIVE": return "$"
        case "PRICE_LEVEL_MODERATE": return "$$"
        case "PRICE_LEVEL_EXPENSIVE": return "$$$"
        case "PRICE_LEVEL_VERY_EXPENSIVE": return "$$$$"
        default:
            // Apple's own price band, when Google didn't say.
            let p = place.price.filter { "$£€¥₹".contains($0) }
            return p.isEmpty ? nil : String(repeating: "$", count: min(4, p.count))
        }
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(loc(place.experience.single).capitalized).font(Typo.caption.weight(.semibold)).foregroundStyle(place.experience.textColor)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(place.experience.color.opacity(0.14), in: Capsule())
                let bits = [place.realCuisine.map(loc), price].compactMap { $0 }
                if !bits.isEmpty { Text(bits.joined(separator: " · ")).font(Typo.secondary).foregroundStyle(Theme.ink) }
                if let r = pick.rating {
                    let label = Label("\(String(format: "%.1f", r))\(pick.ratingCount.map { " (\($0.formatted()))" } ?? "")", systemImage: "star.fill")
                        .font(Typo.secondary).foregroundStyle(Theme.ink).labelStyle(.titleAndIcon)
                    if let s = pick.mapsUri, let u = URL(string: s) { Link(destination: u) { label } } else { label }
                }
                Spacer(minLength: 0)
            }
            let open = info?.hours.flatMap(OpeningHours.init)?.status(in: item?.timeZone)?.text
            let line = [away, open].compactMap { $0 }.joined(separator: " · ")
            if let address = item?.placemark.title ?? (place.area.isEmpty ? nil : place.area) {
                Label(address, systemImage: "mappin.and.ellipse").font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2)
            }
            if !line.isEmpty { Text(line).font(Typo.caption).foregroundStyle(Ember.ink2) }
        }
    }

    private var phone: URL? {
        let n = (item?.phoneNumber ?? info?.phone)?.filter { $0.isNumber || $0 == "+" }
        return n.flatMap { $0.isEmpty ? nil : URL(string: "tel:\($0)") }
    }
    private var site: URL? {
        item?.url ?? info?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) }
    }

    private var actions: some View {
        HStack(spacing: 18) {
            round(String(localized: "Directions"), "arrow.triangle.turn.up.right.diamond.fill") {
                let m = item ?? { let i = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate)); i.name = place.name; return i }()
                m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            }
            if let phone { round(String(localized: "Call"), "phone.fill") { UIApplication.shared.open(phone) } }
            if let book { round(String(localized: "Book"), "calendar.badge.plus") { article = WebPage(url: book.url) } }
            if let site { round(String(localized: "Website"), "safari.fill") { article = WebPage(url: site) } }
            Spacer(minLength: 0)
        }
    }

    private func round(_ title: String, _ icon: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 6) {
                Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 48, height: 48).emberFill(Circle())
                Text(title).font(Typo.caption).foregroundStyle(Theme.ink)
            }
        }
        .buttonStyle(.pressable)
    }

    private var save: some View {
        let saved = store.isSaved(place)
        return HStack(spacing: 10) {
            Button { if !saved { store.undoable(String(localized: "Added \(place.name) to your Hit list")) { store.setHitList(place, on: true) } } } label: {
                Label(saved ? "On your hit list" : "Save for later", systemImage: saved ? "bookmark.fill" : "bookmark")
                    .font(Typo.secondary.weight(.semibold)).foregroundStyle(saved ? Theme.primaryText : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            }
            .buttonStyle(.pressable)
            Button { listing = true } label: {
                Label("Add to a list", systemImage: "list.bullet").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            }
            .buttonStyle(.pressable)
        }
    }

    private func load() async {
        if let id = MKMapItem.Identifier(rawValue: place.id) { item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem }
        info = await PlaceInfoStore.shared.info(for: place)
        if let c = await Here.shared.coordinate(ask: false) {
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let metres = here.distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
            let dist = metres >= 1000 ? String(format: "%.1f km", metres / 1000) : "\(Int(metres / 10) * 10) m"
            async let walk = Surprise.minutes(from: here, to: place, by: .walking)
            async let car = Surprise.minutes(from: here, to: place, by: .automobile)
            let (w, d) = await (walk, car)
            var bits = [dist]
            if let w, w <= 45 { bits.append(String(localized: "\(max(1, Int(w.rounded()))) min walk")) }
            if let d { bits.append(String(localized: "\(max(1, Int(d.rounded()))) min drive")) }
            away = bits.joined(separator: " · ")
        }
        if place.experience != .coffee { book = await TableBooking.find(place, site: site) }
    }
}
