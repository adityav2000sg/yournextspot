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
        guard let eta = try? await MKDirections(request: req).calculateETA() else { return nil }
        return eta.expectedTravelTime / 60
    }

    /// A cautious guess from the straight-line distance, for when Apple Maps doesn't answer (offline, or too many asks).
    static func estimate(from here: CLLocation, to p: Place, by transport: MKDirectionsTransportType) -> Double {
        let d = CLLocation(latitude: p.lat, longitude: p.lng).distance(from: here)
        return transport == .walking ? d * 1.3 / 80 : d * 1.5 / 400 + 3
    }

    /// Minutes to each place, all asked at once. Apple Maps' answer when it comes within a few seconds, else the
    /// estimate, so a slow or refused lookup never throws a good place away.
    static func travel(from here: CLLocation, to places: [Place], by transport: MKDirectionsTransportType) async -> [String: Double] {
        var out: [String: Double] = [:]
        await withTaskGroup(of: (String, Double?).self) { g in
            for p in places {
                g.addTask { @MainActor in
                    let m = await Surprise.within(4) { await Surprise.minutes(from: here, to: p, by: transport) }
                    return (p.id, m)
                }
            }
            for await (id, m) in g { if let m { out[id] = m } }
        }
        for p in places where out[p.id] == nil { out[p.id] = Surprise.estimate(from: here, to: p, by: transport) }
        return out
    }

    /// The answer, or nil if it takes longer than `seconds`. The slow work is left to finish on its own.
    static func within<T>(_ seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        await withCheckedContinuation { (c: CheckedContinuation<T?, Never>) in
            let once = Once(c)
            Task { @MainActor in once.resume(await work()) }
            Task { try? await Task.sleep(for: .seconds(seconds)); once.resume(nil) }
        }
    }

    /// `best`: the top pick every time (Recommend me). Otherwise one of the best few, so it stays a surprise.
    static func pick(near here: CLLocation, store: Store, filter: Experience?, radius: Double = 1500, favourite: Bool = false,
                     within limit: (minutes: Double, transport: MKDirectionsTransportType)? = nil, skipHitList: Bool = false, alsoSkip: Set<String> = [],
                     best: Bool = false) async -> Pick? {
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
            let near = Array(latest.values.sorted(by: { $0.visitDate < $1.visitDate }).prefix(8))
            var times: [String: Double] = [:]
            if let limit { times = await travel(from: here, to: near.map { $0.place }, by: limit.transport) }
            var pool: [Visit] = []
            for v in near {
                if let limit, (times[v.place.id] ?? .infinity) > limit.minutes { continue }
                pool.append(v)
                if pool.count == 4 { break }
            }
            guard let v = best ? pool.first : pool.randomElement() else { return nil }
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
            if chain { score -= 4 }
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
            // The server's best dozen, in its order, then the first one really within reach.
            let ranked = Array(smart.compactMap { r in byID[r.key].map { (r, $0) } }.prefix(12))
            var times: [String: Double] = [:]
            if let limit { times = await travel(from: here, to: ranked.map { $0.1.place }, by: limit.transport) }
            let most = limit?.minutes ?? .infinity
            if let hit = ranked.first(where: { limit == nil || (times[$0.1.place.id] ?? .infinity) <= most }) {
                let (r, c) = hit
                return Pick(place: c.place, reason: r.reason.isEmpty ? c.reason : r.reason, rating: r.rating, ratingCount: r.ratingCount, tags: r.tags,
                            signature: r.signature, buzz: r.buzz, mapsUri: r.google?.mapsUri)
            }
        }

        // No server ranking: fall back to our own scores, with the press picks after them.
        scored += talked
        guard !scored.isEmpty else { return nil }
        // Keep only what's really within reach by Apple Maps travel time (checked for the best few, best first).
        if let limit {
            let top = Array(scored.prefix(10))
            let times = await travel(from: here, to: top.map { $0.place }, by: limit.transport)
            scored = Array(top.filter { (times[$0.place.id] ?? .infinity) <= limit.minutes }.prefix(6))
            guard !scored.isEmpty else { return nil }
        }
        // Of the best few, prefer one we can show a real photo of (its website or Wikimedia), not just a street view.
        let top = Array(scored.prefix(6))
        var withPhoto: [Int] = []
        await withTaskGroup(of: (Int, Bool).self) { g in
            for (i, c) in top.enumerated() {
                g.addTask { @MainActor in
                    let size = CGSize(width: 560, height: 380)   // under the Google threshold: no paid photos just to choose
                    // A few seconds at most: a slow website shouldn't hold the pick up.
                    _ = await Surprise.within(5) { await PlaceImages.shared.image(for: c.place, item: c.item, size: size) }
                    let s = PlaceImages.shared.source(c.place, size: size)
                    return (i, s == .website || s == .wikimedia)
                }
            }
            for await (i, ok) in g where ok { withPhoto.append(i) }
        }
        let pool = withPhoto.isEmpty ? Array(top.indices.prefix(3)) : withPhoto.sorted().prefix(3).map { $0 }
        guard let i = best ? pool.first : pool.randomElement() else { return nil }
        return Pick(place: top[i].place, reason: top[i].reason)
    }

    /// What you like, from your own verdicts: positive for things you rate well, negative for things you don't.
    struct Taste {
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

/// Hands back the first answer to a continuation and ignores the rest (the work or the clock, whichever is first).
private final class Once<T>: @unchecked Sendable {
    private var c: CheckedContinuation<T?, Never>?
    private let lock = NSLock()
    init(_ c: CheckedContinuation<T?, Never>) { self.c = c }
    func resume(_ v: T?) {
        lock.lock(); let k = c; c = nil; lock.unlock()
        k?.resume(returning: v)
    }
}

import SwiftUI

/// Home's Surprise me (unlocks at 10 spots): say how far you'll go, what you're after and new or familiar, then reveal.
struct SurpriseSheet: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    /// Recommend me: the same questions, starting from a quick ride, and the best fit rather than a surprise.
    /// Nothing is picked until you press the button.
    var instant = false
    var onPick: (Place) -> Void

    init(instant: Bool = false, onPick: @escaping (Place) -> Void) {
        self.instant = instant
        self.onPick = onPick
        _reach = State(initialValue: instant ? .ride : .walk)
    }

    enum Reach: Double, CaseIterable { case walk = 1500, ride = 6000, trip = 15000
        var title: String { switch self { case .walk: "A short walk"; case .ride: "A quick ride"; case .trip: "Worth the trip" } }
        var sub: String { switch self { case .walk: "Up to 15 minutes on foot"; case .ride: "Up to 15 minutes by car"; case .trip: "Up to 35 minutes by car" } }
        /// Checked against Apple Maps travel times from where you are, not a straight line.
        var limit: (minutes: Double, transport: MKDirectionsTransportType) {
            switch self { case .walk: (15, .walking); case .ride: (15, .automobile); case .trip: (35, .automobile) }
        }
        var icon: String { switch self { case .walk: "figure.walk"; case .ride: "car.fill"; case .trip: "map.fill" } }
    }
    @State private var reach: Reach
    @State private var kind: Experience? = nil
    @State private var familiar = false
    @State private var working = false
    @State private var note: String?
    @State private var pick: Surprise.Pick?
    @State private var askWhy = false
    @State private var article: WebPage?
    @ObservedObject private var taste = TastePrefs.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text(instant ? "Say what you're after and we'll find the best fit near you." : "Three quick taps and we'll pick for you.")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                    group("How far will you go?") {
                        ForEach(Reach.allCases, id: \.self) { r in
                            option(r.title, r.sub, r.icon, on: reach == r) { reach = r }
                        }
                    }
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
                }
                .padding(Theme.margin)
            }
            .background(Theme.ground)
            .navigationTitle(instant ? "Recommend me" : "Surprise me")
            // What the food press is talking about loads while you choose, so the pick doesn't wait for it.
            .task { await TalkedAbout.shared.load(city: store.city, store: store) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                PrimaryButton(title: working ? "Picking…" : instant ? "Recommend a spot" : "Pick for me", icon: instant ? "sparkles" : "dice.fill") { go() }
                    .disabled(working)
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .overlay { if let pick { reveal(pick).transition(.opacity.combined(with: .scale(scale: 0.96))) } }
            .animation(.spring(duration: 0.4), value: pick?.place.id)
            .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
        }
    }

    /// The pick, with why we chose it, and a one-tap way to say it's wrong (which teaches the next pick).
    private func reveal(_ p: Surprise.Pick) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 10) {
                Text(p.place.name).font(Typo.display(30)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                Text(p.place.subtitle).font(Typo.secondary).foregroundStyle(.secondary)
                if let r = p.rating {
                    let label = Label("\(String(format: "%.1f", r)) on Google\(p.ratingCount.map { " (\($0.formatted()))" } ?? "")", systemImage: "star.fill")
                        .font(Typo.secondary).foregroundStyle(Theme.ink)
                    if let s = p.mapsUri, let u = URL(string: s) {
                        Link(destination: u) { HStack(spacing: 4) { label; Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary) } }
                    } else { label }
                }
                if let sig = p.signature, !sig.isEmpty {
                    Label("Get the \(sig)", systemImage: "fork.knife").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.primaryText)
                }
                if let tags = p.tags {
                    Text(([String(repeating: "$", count: tags.priceTier)] + tags.vibes.map { $0.replacingOccurrences(of: "-", with: " ").capitalized }).joined(separator: " · "))
                        .font(Typo.caption).foregroundStyle(.secondary)
                }
                Text(p.reason).font(Typo.body).foregroundStyle(Theme.ink).padding(.top, 4)
                if let b = p.buzz, let u = URL(string: b.url) {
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
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            if askWhy {
                Text("What was off?").font(Typo.headline)
                FlowChips(items: TastePrefs.NotForMe.allCases.map { ($0.id, $0.title) }) { id in
                    guard let why = TastePrefs.NotForMe(rawValue: id) else { return }
                    taste.notForMe(p.place, because: why)
                    if why == .far, let r = Reach(rawValue: reach.rawValue), r != .walk { reach = r == .trip ? .ride : .walk }
                    askWhy = false; pick = nil; go()
                }
            }
            Spacer(minLength: 0)
            VStack(spacing: 10) {
                PrimaryButton(title: "Let's go", icon: "arrow.right") { dismiss(); onPick(p.place) }
                Button(askWhy ? "Never mind" : "Not for me") { withAnimation(.snappy) { askWhy.toggle() } }
                    .font(Typo.headline).foregroundStyle(Theme.primaryText).frame(height: 44)
            }
        }
        .padding(Theme.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
    }

    private func go() {
        working = true; note = nil
        Task {
            defer { working = false }
            // Demo builds have no real location (on a phone this is live GPS), so they start from the city centre.
            guard let c = await Here.shared.coordinate() ?? (AppConfig.demo ? store.city.center : nil) else {
                note = Here.shared.denied ? "Turn on location in Settings so we know where you're starting from."
                    : "We couldn't find where you are just now. Try again in a moment."
                return
            }
            let here = CLLocation(latitude: c.latitude, longitude: c.longitude)
            if let found = await Surprise.pick(near: here, store: store, filter: kind, radius: reach.rawValue, favourite: familiar,
                                               within: reach.limit, skipHitList: !taste.rejected.isEmpty, best: instant) {
                pick = found
            } else {
                note = familiar ? "None of your favourites are that close. Try a longer reach." : "Nothing new worth it in that range. Try a longer reach."
            }
        }
    }

    private func group<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { Text(title).font(Typo.headline); c() }
    }
    private func option(_ t: String, _ sub: String, _ icon: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            HStack(spacing: 12) {
                Image(systemName: icon).font(.system(size: 16, weight: .semibold)).foregroundStyle(on ? Theme.onPrimary : Theme.primary)
                    .frame(width: 38, height: 38).background(on ? Theme.primary : Theme.primary.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text(t).font(Typo.headline).foregroundStyle(Theme.ink)
                    Text(sub).font(Typo.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.primaryText) }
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

