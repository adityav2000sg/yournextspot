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
    struct Pick { let place: Place; let reason: String }

    private static let junk = ["mart", "minimart", "mini mart", "supermarket", "grocer", "provision", "convenience", "7-eleven", "7 eleven",
                               "cheers", "fairprice", "giant", "cold storage", "sheng siong", "petrol", "shell ", "esso", "caltex", "spc ",
                               "food court", "foodcourt", "kopitiam", "koufu", "food republic", "canteen", "hawker centre", "market",
                               "vending", "kiosk", "pharmacy", "hotel lobby", "catering", "wholesale", "carrefour", "spinneys", "lulu",
                               "waitrose", "tesco", "sainsbury", "co-op", "spar ", "family mart", "familymart", "lawson", "circle k"]
    private static let chains = ["mcdonald", "kfc", "subway", "burger king", "starbucks", "pizza hut", "domino", "jollibee", "popeyes",
                                 "texas chicken", "dunkin", "tim hortons", "costa coffee", "the coffee bean", "long john", "a&w",
                                 "mos burger", "4fingers", "carl's jr", "wendy", "taco bell", "papa john", "nando", "five guys",
                                 "shake shack", "gong cha", "koi th", "llao llao", "old chang kee", "toast box", "ya kun", "killiney",
                                 "pret a manger", "greggs", "caffe nero", "itsu", "wagamama", "hardee", "baskin", "krispy kreme"]
    private static let allowed: Set<MKPointOfInterestCategory> = [.restaurant, .cafe, .bakery, .brewery, .winery, .nightlife]

    static func isJunk(_ name: String) -> Bool {
        let n = " " + name.lowercased() + " "
        return junk.contains { n.contains($0) }
    }

    static func pick(near here: CLLocation, store: Store, filter: Experience?) async -> Pick? {
        // Hit list first: you already said you want to go.
        let saved = store.wantToGo.filter { !store.visited($0) && (filter == nil || $0.experience == filter) }
            .filter { CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: here) < 2500 }
        if let p = saved.randomElement() { return Pick(place: p, reason: "It's on your hit list, and it's close") }

        // Candidates: a wider net than "next door", one request per kind so restaurants don't crowd out bars.
        var items: [MKMapItem] = []
        await withTaskGroup(of: [MKMapItem].self) { g in
            for cats in [[MKPointOfInterestCategory.restaurant], [.cafe, .bakery], [.nightlife, .brewery, .winery]] {
                g.addTask {
                    let r = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: 1500)
                    r.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
                    return (try? await MKLocalSearch(request: r).start().mapItems) ?? []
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
            guard seen.insert(place.id).inserted, !store.visited(place), filter == nil || place.experience == filter else { continue }
            let lower = name.lowercased()
            let chain = chains.contains { lower.contains($0) }
            let d = item.placemark.location?.distance(from: here) ?? 2000
            var score = 0.0, reason = "Highly specific, close by, and new to you"
            if item.url != nil { score += 2 }            // a real venue usually has its own site
            if item.phoneNumber != nil { score += 0.5 }
            if chain { score -= 4 }
            score += d < 150 ? -1 : (d < 1200 ? 1 : 0)   // not the place downstairs, not across town
            if let w = taste.experience[place.experience], w > 0 { score += w; reason = "You rate \(place.experience.name.lowercased()) spots highly" }
            if let w = taste.cuisine[place.cuisine.lowercased()], w > 0 { score += w * 1.5; reason = "You keep rating \(place.cuisine.lowercased()) well" }
            if friendIDs.contains(place.id) { score += 3; reason = "A friend would go back" }
            scored.append((item, place, score, reason))
        }
        guard !scored.isEmpty else { return nil }
        scored.sort { $0.score > $1.score }

        // Of the best few, prefer one we can show a real photo of (its website or Wikimedia), not just a street view.
        let top = Array(scored.prefix(6))
        var withPhoto: [Int] = []
        await withTaskGroup(of: (Int, Bool).self) { g in
            for (i, c) in top.enumerated() {
                g.addTask { @MainActor in
                    let size = CGSize(width: 560, height: 380)   // under the Google threshold: no paid photos just to choose
                    _ = await PlaceImages.shared.image(for: c.place, item: c.item, size: size)
                    let s = PlaceImages.shared.source(c.place, size: size)
                    return (i, s == .website || s == .wikimedia)
                }
            }
            for await (i, ok) in g where ok { withPhoto.append(i) }
        }
        let pool = withPhoto.isEmpty ? Array(top.indices.prefix(3)) : withPhoto.sorted().prefix(3).map { $0 }
        guard let i = pool.randomElement() else { return nil }
        return Pick(place: top[i].place, reason: top[i].reason)
    }

    /// What you like, from your own verdicts: positive for things you rate well, negative for things you don't.
    private struct Taste {
        var experience: [Experience: Double] = [:]
        var cuisine: [String: Double] = [:]
        @MainActor init(_ store: Store) {
            for v in store.visits {
                let w = Double(v.rating.rawValue) - 3   // never -2 … obsessed +2
                experience[v.place.experience, default: 0] += w * 0.25
                cuisine[v.place.cuisine.lowercased(), default: 0] += w * 0.5
            }
            experience = experience.mapValues { min(2, $0) }
            cuisine = cuisine.mapValues { min(2, $0) }
        }
    }
}
