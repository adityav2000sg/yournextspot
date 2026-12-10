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
    }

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

    static func isChain(_ name: String) -> Bool {
        let n = name.lowercased()
        return chains.contains { n.contains($0) }
    }

    static func isJunk(_ name: String) -> Bool {
        let n = " " + name.lowercased() + " "
        return junk.contains { n.contains($0) }
    }

    /// Real travel time from Apple Maps (walking or driving), for "a short walk" or "a quick ride" to mean what it says.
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
                     within limit: (minutes: Double, transport: MKDirectionsTransportType)? = nil, skipHitList: Bool = false, alsoSkip: Set<String> = []) async -> Pick? {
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
            return Pick(place: v.place, reason: weeks > 3 ? "You loved it, and it's been \(weeks) weeks" : "One of your favourites, close by")
        }
        // Hit list first: you already said you want to go.
        let saved = store.wantToGo.filter { !store.visited($0) && suits($0) }
            .filter { CLLocation(latitude: $0.lat, longitude: $0.lng).distance(from: here) < min(radius, 2500) }
        let rejected = TastePrefs.shared.rejected.union(alsoSkip)
        if !skipHitList, let p = saved.filter({ !rejected.contains($0.id) }).randomElement() { return Pick(place: p, reason: "It's on your hit list, and it's close") }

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
                    r.region = MKCoordinateRegion(center: here.coordinate, latitudinalMeters: min(radius, 8000) * 2, longitudinalMeters: min(radius, 8000) * 2)
                    let found = (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                    return found.filter { ($0.placemark.location?.distance(from: here) ?? .infinity) < min(radius, 8000) * 1.1 }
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
            var score = 0.0, reason = "Highly specific, close by, and new to you"
            if item.url != nil { score += 2 }            // a real venue usually has its own site
            if item.phoneNumber != nil { score += 0.5 }
            if chain { score -= 6 }
            // Like the places you love: same cuisine as one you'd go back to, or the same kind of spot.
            if let cz = place.realCuisine?.lowercased(), taste.lovedCuisines.contains(cz) {
                score += 2.5; reason = "Like the \(cz) spots you keep going back to"
            }
            if taste.lovedAreas.contains(place.area.lowercased()), !place.area.isEmpty { score += 0.75 }
            score += d < 150 ? -1 : (d < radius * 0.8 ? 1 : 0)   // not the place downstairs, not at the very edge
            if let w = taste.experience[place.experience], w > 0 { score += w; reason = "You rate \(place.experience.name.lowercased()) spots highly" }
            if let w = taste.cuisine[place.cuisine.lowercased()], w > 0 { score += w * 1.5; reason = "You keep rating \(place.cuisine.lowercased()) well" }
            if friendIDs.contains(place.id) { score += 3; reason = "A friend would go back" }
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
            talked.append((f.mapItem, p, 1, f.item.why ?? "People in \(store.city.name) are talking about it"))
        }
        let candidates = Array(scored.prefix(40 - talked.count)) + talked
        guard !candidates.isEmpty else { return nil }

        // The smart way: our server knows what each place really is (food court, mall unit, aesthetic café...),
        // weighs it against your taste and people like you, and checks Google's rating on the final few.
        let want = filter.map { $0 == .coffee ? "coffee" : $0 == .bar ? "bar" : "restaurant" } ?? ""
        if let smart = await SmartPicks.rank(candidates.map { ($0.place, $0.item.url != nil) }, store: store, want: want, openNow: true, alsoSkip: Array(alsoSkip)) {
            let byID = Dictionary(candidates.map { ($0.place.id, $0) }, uniquingKeysWith: { a, _ in a })
            // Well reviewed only: 4.2 stars from at least 40 reviews where Google knows the place. Unrated ones
            // stay in the server's order behind the proven ones, never in front.
            let proven = smart.filter { ($0.rating ?? 0) >= 4.2 && ($0.ratingCount ?? 0) >= 40 }
            let unknown = smart.filter { $0.rating == nil }
            for r in proven + unknown {
                guard let c = byID[r.key] else { continue }
                if let limit { guard let m = await minutes(from: here, to: c.place, by: limit.transport), m <= limit.minutes else { continue } }
                // Within the distance you chose, as the crow flies.
                guard CLLocation(latitude: c.place.lat, longitude: c.place.lng).distance(from: here) <= radius else { continue }
                return Pick(place: c.place, reason: r.reason.isEmpty ? c.reason : r.reason, rating: r.rating, ratingCount: r.ratingCount, tags: r.tags,
                            signature: r.signature, buzz: r.buzz, mapsUri: r.google?.mapsUri, priceLevel: r.google?.priceLevel)
            }
        }

        // No server ranking: fall back to our own scores. The press picks go first (someone reviewed them),
        // and only places with a real signal behind them (own website, like what you love, a friend's) after.
        scored = (talked + scored.filter { $0.score >= 2 })
            .filter { CLLocation(latitude: $0.place.lat, longitude: $0.place.lng).distance(from: here) <= radius }
        guard !scored.isEmpty else { return nil }
        // Keep only what's really within reach by Apple Maps travel time (checked for the best few, best first).
        if let limit {
            var kept: [(item: MKMapItem, place: Place, score: Double, reason: String)] = []
            for c in scored.prefix(10) {
                guard let m = await minutes(from: here, to: c.place, by: limit.transport), m <= limit.minutes else { continue }
                kept.append(c)
                if kept.count == 6 { break }
            }
            scored = kept
            guard !scored.isEmpty else { return nil }
        }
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
    @State private var recent: [RecentPick] = RecentPick.load()
    @State private var kind: Experience? = nil
    @State private var familiar = false
    @State private var working = false
    @State private var note: String?
    @State private var pick: Surprise.Pick?
    @State private var article: WebPage?
    @ObservedObject private var taste = TastePrefs.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(instant ? "Choose how far and what you're after, then press Pick for me." : "Three quick taps and we'll pick for you.")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                    group("How far will you go?") { distance }
                    group("What are you after?") {
                        HStack(spacing: 8) {
                            chip("Anything", on: kind == nil) { kind = nil }
                            ForEach(Experience.allCases, id: \.self) { e in chip(e.name, on: kind == e) { kind = e } }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    group("New or familiar?") {
                        option("Somewhere new", "A spot you haven't tried", "sparkles", on: !familiar) { familiar = false }
                        option("An old favourite", "One you said you'd go back to", "heart.fill", on: familiar) { familiar = true }
                    }
                    if !familiar {
                        group("Your taste") {
                            HStack(spacing: 8) {
                                ForEach(TastePrefs.Budget.allCases, id: \.self) { b in chip(b.title, on: taste.budget == b) { taste.budget = b } }
                            }
                            HStack(spacing: 8) {
                                ForEach(TastePrefs.Style.allCases, id: \.self) { st in chip(st.title, on: taste.style == st) { taste.style = st } }
                            }
                            Toggle(isOn: $taste.newcomer) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("New in town").font(Typo.headline)
                                    Text("Places worth travelling for first").font(Typo.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tint(Theme.primary)
                            .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            Toggle(isOn: $taste.looks) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Good-looking places matter").font(Typo.headline)
                                    Text("Lean towards spots with a look, not just the food").font(Typo.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tint(Theme.primary)
                            .padding(12).background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    if let note { Text(note).font(Typo.secondary).foregroundStyle(Theme.primaryText) }
                    if !recent.isEmpty { recentRow }
                }
                .padding(Theme.margin)
            }
            .background(Theme.ground)
            .navigationTitle(instant ? "Recommend me" : "Surprise me")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: working ? "Picking…" : "Pick for me", icon: "dice.fill") { go() }
                    .disabled(working)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .overlay { if let pick { reveal(pick).transition(.opacity) } }
            .animation(.easeOut(duration: 0.3), value: pick?.place.id)
            .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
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
                .tint(Theme.primary)
                .accessibilityValue(anywhere ? "Anywhere in \(store.city.name)" : Self.label(metres))
            if !anywhere {
                let walk = Int((metres / 80).rounded()), car = Int((metres / 350).rounded()) + 3
                Text(walk <= 60 ? "About \(walk) min on foot · \(car) min by car" : "About \(car) min by car")
                    .font(Typo.caption).foregroundStyle(.secondary)
            } else {
                Text("Wherever the best pick is, across town if need be.").font(Typo.caption).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .sensoryFeedback(.selection, trigger: stop)
    }

    /// The last few picks, so closing the card never loses a spot.
    private var recentRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent picks").font(Typo.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(recent) { r in
                        Button { pick = Surprise.Pick(place: r.place, reason: r.reason) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                PlaceThumb(place: r.place, size: CGSize(width: 260, height: 180), corner: 12, hero: true).frame(width: 130, height: 90)
                                Text(r.place.name).font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(r.place.subtitle).font(Typo.caption).foregroundStyle(.secondary).lineLimit(1)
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
        PickCard(pick: p, onOpen: { dismiss(); onPick(p.place) }, onAnother: {
            skipped.insert(p.place.id); pick = nil; go()
        }, onNotForMe: { why in
            taste.notForMe(p.place, because: why)
            if why == .far { stop = max(0, min(stop, Self.stops.count - 1) - 1) }
            // Back to the form, not straight to another pick: change anything, then press the button.
            pick = nil
            note = "Got it, we'll skip places like that. Change anything, then pick again."
        }, onClose: { pick = nil }, article: $article)
    }

    private func go() {
        working = true; note = nil
        Task {
            defer { working = false }
            // Demo builds have no real location (on a phone this is live GPS), so they start from the city centre.
            guard let c = await Here.shared.coordinate() ?? (AppConfig.demo ? store.city.center : nil) else {
                note = "Turn on location in Settings so we know where you're starting from."; return
            }
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let radius = Self.stops[min(max(stop, 0), Self.stops.count - 1)]
            let (filter, favourite, skip, also) = (kind, familiar, !taste.rejected.isEmpty, skipped)
            // However slow the network or Apple Maps is, the button never sits on "Picking…" for more than 40 s.
            enum Outcome { case found(Surprise.Pick), none, slow }
            let outcome: Outcome = await withTaskGroup(of: Outcome.self) { g in
                g.addTask { @MainActor in
                    await TalkedAbout.shared.load(city: store.city, store: store)
                    return await Surprise.pick(near: here, store: store, filter: filter, radius: radius, favourite: favourite,
                                               within: nil, skipHitList: skip, alsoSkip: also).map(Outcome.found) ?? .none
                }
                g.addTask { try? await Task.sleep(for: .seconds(40)); return .slow }
                let first = await g.next() ?? .none
                g.cancelAll()
                return first
            }
            if case .found(let found) = outcome {
                pick = found
                recent = RecentPick.remember(found)
            } else if case .slow = outcome {
                note = "That took too long. Check your connection and try again."
            } else {
                note = familiar ? "None of your favourites are that close. Slide the distance out a bit." : "Nothing new worth it in that range. Slide the distance out a bit."
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(Typo.headline); c() }
    }
    private func option(_ t: String, _ sub: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35).foregroundStyle(on ? Theme.onPrimary : Theme.primary)
                    .frame(width: 38, height: 38).background(on ? Theme.primary : Theme.primary.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(sub).font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if on { Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Theme.primaryText) }
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(on ? Theme.primary : .clear, lineWidth: 2))
        }
        .buttonStyle(.pressable)
    }
    private func chip(_ t: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            Text(t).font(.system(.subheadline, weight: .semibold))
                .lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? Theme.onPrimary : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(on ? Theme.primary : Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                        .background(Theme.card, in: Capsule())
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
    var id: String { place.id }
    private static let key = "surprise.recent"

    static func load() -> [RecentPick] {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode([RecentPick].self, from: $0) } ?? []
    }

    /// Newest first, ten at most, each spot once.
    static func remember(_ p: Surprise.Pick) -> [RecentPick] {
        let list = Array(([RecentPick(place: p.place, reason: p.reason)] + load().filter { $0.place.id != p.place.id }).prefix(10))
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        return list
    }
}

// MARK: - The pick, as a card worth acting on

struct PickCard: View {
    let pick: Surprise.Pick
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                facts
                Text(pick.reason).font(Typo.body).foregroundStyle(Theme.ink)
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
                        .background(Theme.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                }
                actions
                save
                if askWhy {
                    Text("What was off?").font(Typo.headline)
                    FlowChips(items: TastePrefs.NotForMe.allCases.map { ($0.id, $0.title) }) { id in
                        if let why = TastePrefs.NotForMe(rawValue: id) { onNotForMe(why) }
                    }
                }
            }
            .padding(Theme.margin)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                PrimaryButton(title: "Open full page", icon: "arrow.right", action: onOpen)
                HStack {
                    Button("Pick another", action: onAnother)
                    Spacer()
                    Button(askWhy ? "Never mind" : "Not for me") { withAnimation(.easeOut(duration: 0.2)) { askWhy.toggle() } }
                }
                .font(Typo.headline).foregroundStyle(Theme.primaryText).frame(minHeight: 44)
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
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .allowsHitTesting(false)
            Text(place.name).font(Typo.display(30)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                .padding(18).padding(.bottom, 4)
        }
        .frame(height: 230)
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) {
                Image(systemName: "xmark").scaledFont(13, .bold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 32, height: 32).background(.black.opacity(0.35), in: Circle())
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
                Text(place.experience.single.capitalized).font(Typo.caption.weight(.semibold)).foregroundStyle(place.experience.color)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(place.experience.color.opacity(0.14), in: Capsule())
                let bits = [place.realCuisine, price].compactMap { $0 }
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
                Label(address, systemImage: "mappin.and.ellipse").font(Typo.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if !line.isEmpty { Text(line).font(Typo.caption).foregroundStyle(.secondary) }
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
            round("Directions", "arrow.triangle.turn.up.right.diamond.fill") {
                let m = item ?? { let i = MKMapItem(placemark: MKPlacemark(coordinate: place.coordinate)); i.name = place.name; return i }()
                m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
            }
            if let phone { round("Call", "phone.fill") { UIApplication.shared.open(phone) } }
            if let book { round("Book", "calendar.badge.plus") { article = WebPage(url: book.url) } }
            if let site { round("Website", "safari.fill") { article = WebPage(url: site) } }
            Spacer(minLength: 0)
        }
    }

    private func round(_ title: String, _ icon: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            VStack(spacing: 6) {
                Image(systemName: icon).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Theme.onPrimary)
                    .frame(width: 48, height: 48).background(Theme.primary, in: Circle())
                Text(title).font(Typo.caption).foregroundStyle(Theme.ink)
            }
        }
        .buttonStyle(.pressable)
    }

    private var save: some View {
        let saved = store.isSaved(place)
        return HStack(spacing: 10) {
            Button { if !saved { store.setHitList(place, on: true) } } label: {
                Label(saved ? "On your hit list" : "Save for later", systemImage: saved ? "bookmark.fill" : "bookmark")
                    .font(Typo.secondary.weight(.semibold)).foregroundStyle(saved ? Theme.primaryText : Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.pressable)
            Button { listing = true } label: {
                Label("Add to a list", systemImage: "list.bullet").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.pressable)
        }
    }

    private func load() async {
        if let id = MKMapItem.Identifier(rawValue: place.id) { item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem }
        info = await PlaceInfoStore.shared.info(for: place)
        if let c = await Here.shared.coordinate() {
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            let metres = here.distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
            let dist = metres >= 1000 ? String(format: "%.1f km", metres / 1000) : "\(Int(metres / 10) * 10) m"
            async let walk = Surprise.minutes(from: here, to: place, by: .walking)
            async let car = Surprise.minutes(from: here, to: place, by: .automobile)
            let (w, d) = await (walk, car)
            var bits = [dist]
            if let w, w <= 45 { bits.append("\(max(1, Int(w.rounded()))) min walk") }
            if let d { bits.append("\(max(1, Int(d.rounded()))) min drive") }
            away = bits.joined(separator: " · ")
        }
        if place.experience != .coffee { book = await TableBooking.find(place, site: site) }
    }
}
