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
        /// Somewhere a friend has been or you'd saved, rather than a find (Surprise me's mix counts these).
        var familiar = false
        /// Asked about, and none of your friends has logged it.
        var unseen = false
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
        for v in FriendVisit.stillLoved(store.friendVisits) where !store.visited(v.place) {
            others.append((v.place, SmartPicks.Vouch(kind: "friend", line: ExploreVouch.says(v.friend.name, v.rating)), String(localized: "\(v.friend.name) would go back")))
        }
        for f in TalkedAbout.shared.places(in: store.city) where !store.visited(f.place) {
            let why = f.item.why ?? String(localized: "People in \(locCity(store.city.name)) are talking about it")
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
            let mine = store.visits.filter { store.verdictOrNever($0.place).rawValue >= Rating.goBack.rawValue && suits($0.place) && !alsoSkip.contains($0.place.id)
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
            let reason = tiers.tier(p.id).map { String(localized: "From your list, \($0.label)") } ?? (close ? String(localized: "It's on your hit list, and it's close") : String(localized: "It's on your hit list"))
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
        let friendIDs = Set(FriendVisit.stillLoved(store.friendVisits).map(\.place.id))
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
            talked.append((f.mapItem, p, 1, f.item.why ?? String(localized: "People in \(locCity(store.city.name)) are talking about it")))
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
                if store.verdictOrNever(v.place).rawValue >= Rating.goBack.rawValue {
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

