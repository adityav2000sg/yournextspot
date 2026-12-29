import SwiftUI
import MapKit

// MARK: - Trip mode: pick a city, get your friends' spots, your hit list and the big lists there. Kept on the phone.

struct TripPlan: Codable, Identifiable {
    struct Guide: Codable, Hashable { let name: String; var kind: String?; var line: String?; var source: String?; var url: String? }
    var city: HereCity
    var friendCount = 0
    var friends: [Social.CityPlace] = []
    var guides: [Guide] = []
    var fetched: Date?
    var id: String { Self.id(city.name, city.country) }
    static func id(_ name: String, _ country: String) -> String { "\(name.lowercased())|\(country.lowercased())" }
}

@MainActor
final class TripPlans: ObservableObject {
    static let shared = TripPlans()
    /// Newest first.
    @Published private(set) var plans: [TripPlan] = []
    @Published private(set) var loading = Set<String>()
    @Published private(set) var failed = Set<String>()
    private static let file = URL.applicationSupportDirectory.appending(path: "trip-plans.json")

    private init() {
        guard !AppConfig.demo else { return }
        if let d = try? Data(contentsOf: Self.file), let p = try? JSONDecoder().decode([TripPlan].self, from: d) { plans = p }
    }
    private func save() {
        guard !AppConfig.demo, let d = try? JSONEncoder().encode(plans) else { return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        try? d.write(to: Self.file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    /// Sign-out: these were the last person's trips and friends.
    func reset() { plans = []; loading = []; failed = []; try? FileManager.default.removeItem(at: Self.file) }

    func plan(_ id: String) -> TripPlan? { plans.first { $0.id == id } }
    func add(_ c: HereCity) -> String {
        let id = TripPlan.id(c.name, c.country)
        if let i = plans.firstIndex(where: { $0.id == id }) { plans.insert(plans.remove(at: i), at: 0) }
        else { plans.insert(TripPlan(city: c), at: 0) }
        save()
        return id
    }
    func remove(_ id: String) { plans.removeAll { $0.id == id }; save() }

    /// Brings it up to date, at most every ten minutes. Without a connection, what was saved stays.
    func refresh(_ id: String, force: Bool = false) async {
        guard let p = plan(id), !loading.contains(id) else { return }
        if !force, let f = p.fetched, Date.now.timeIntervalSince(f) < 600 { return }
        if AppConfig.demo {
            let here = Store.shared.friendVisits.filter { $0.place.cityKey.caseInsensitiveCompare(p.city.name) == .orderedSame && $0.rating.rawValue >= 4 }
            var seen = Set<String>()
            let spots = here.filter { seen.insert($0.place.id).inserted }.map { v in
                Social.CityPlace(place: PlaceDTO(v.place), friends: [Social.Person(id: v.friend.id, name: v.friend.name, avatarVersion: v.friend.avatarVersion, verdict: v.rating.rawValue)],
                                 best: v.rating.rawValue, note: v.note.isEmpty ? nil : v.note)
            }
            put(id) { $0.friends = spots; $0.friendCount = Set(here.map(\.friend.id)).count; $0.fetched = .now }
            return
        }
        guard API.token != nil else { return }
        struct Full: Decodable { let friendCount: Int; let friends: [Social.CityPlace]; let guides: [TripPlan.Guide] }
        loading.insert(id)
        defer { loading.remove(id) }
        let who = Store.shared.owner
        var q = ["city": p.city.name]
        if !p.city.country.isEmpty { q["country"] = p.city.country }
        if let r: Full = try? await API.call("GET", "/trip", query: q) {
            guard Store.shared.owner == who, API.token != nil else { return }
            put(id) { $0.friends = r.friends; $0.friendCount = r.friendCount; $0.guides = r.guides; $0.fetched = .now }
        } else if let t: Social.Trip = try? await API.call("GET", "/friends/city", query: q) {
            guard Store.shared.owner == who, API.token != nil else { return }
            put(id) { $0.friends = t.places; $0.friendCount = t.friends; $0.fetched = .now }
        } else {
            failed.insert(id)
            return
        }
        failed.remove(id)
    }
    private func put(_ id: String, _ change: (inout TripPlan) -> Void) {
        guard let i = plans.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(Weight.fade) { change(&plans[i]) }
        save()
    }
}

/// Your trips, and a way to start one.
struct TripsView: View {
    @ObservedObject private var trips = TripPlans.shared
    @State private var picking = false
    @State private var opened: String?
    #if !APPCLIP
    @ObservedObject private var built = BuiltTrips.shared
    @State private var sentence = ""
    @State private var making: String?
    @FocusState private var typing: Bool
    #endif
    @ObservedObject private var pro = Pro.shared
    @State private var offering = false
    /// One trip is free. Every trip you already have stays and opens; only adding another asks for Pro.
    private var full: Bool {
        #if APPCLIP
        !pro.active && !trips.plans.isEmpty
        #else
        !pro.active && !(trips.plans.isEmpty && built.all.isEmpty)
        #endif
    }
    #if !APPCLIP
    private func make() {
        let s = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { typing = true; return }
        typing = false
        if full { offering = true } else { making = s }
    }
    private func days(_ t: BuiltTrip) -> String { "\(t.first.short) – \(t.last.short)" }
    #endif
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Going somewhere?").typo(.title).foregroundStyle(Ember.ink)
                    #if APPCLIP
                    Text("Pick a city. We'll gather the spots your friends love there, your hit list and the big lists, and keep them on your phone for when there's no signal.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                    #else
                    Text("Say where and when. Chili plans where to eat and drink each day, with a vote behind every place.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                    #endif
                }
                #if APPCLIP
                EmberButton(title: String(localized: "Pick a city"), icon: "airplane") { picking = true }
                #else
                VStack(spacing: 12) {
                    ZStack(alignment: .topLeading) {
                        // The field's own placeholder cuts itself short at big text sizes. This one wraps.
                        if sentence.isEmpty { Text("I'm going to Italy next week. Make me a food trip.").font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).accessibilityHidden(true) }
                        TextField("", text: $sentence, axis: .vertical)
                            .font(Typo.body).foregroundStyle(Ember.ink).lineLimit(1...5).focused($typing)
                            .submitLabel(.go).accessibilityLabel("I'm going to Italy next week. Make me a food trip.")
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                        .onChange(of: sentence) { _, s in if s.contains("\n") { sentence = s.replacingOccurrences(of: "\n", with: ""); make() } }
                        .padding(16).frame(minHeight: 84, alignment: .topLeading)
                        .glass(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                        .contentShape(Rectangle()).onTapGesture { typing = true }
                        .accessibilityIdentifier("tripSentence")
                    EmberButton(title: String(localized: "Plan my trip")) { make() }
                }
                #endif
                if hasTrips {
                    VStack(alignment: .leading, spacing: 4) {
                        EmberTitle(title: String(localized: "Your trips"))
                        #if !APPCLIP
                        ForEach(built.all) { t in
                            NavigationLink(value: Route.built(t.id)) {
                                VStack(spacing: 0) {
                                    HStack(spacing: 16) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(t.title).font(Typo.headline).foregroundStyle(Ember.ink)
                                            Text(days(t)).font(Typo.secondary).foregroundStyle(Ember.ink2)
                                        }
                                        .multilineTextAlignment(.leading)
                                        Spacer(minLength: 8)
                                        EmberChevron()
                                    }
                                    .frame(minHeight: 64)
                                    Hairline()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Remove trip", systemImage: "trash", role: .destructive) { withAnimation { built.remove(t.id) } } }
                        }
                        #endif
                        ForEach(trips.plans) { p in
                            NavigationLink(value: Route.trip(p.id)) {
                                VStack(spacing: 0) {
                                    HStack(spacing: 16) {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(p.city.label).font(Typo.headline).foregroundStyle(Ember.ink)
                                            Text(Self.line(p)).font(Typo.secondary).foregroundStyle(Ember.ink2)
                                        }
                                        Spacer(minLength: 8)
                                        EmberChevron()
                                    }
                                    .frame(minHeight: 64)
                                    Hairline()
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .contextMenu { Button("Remove trip", systemImage: "trash", role: .destructive) { withAnimation { trips.remove(p.id) } } }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Trips")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        .navigationDestination(item: $opened) { TripPlanView(id: $0) }
        #if !APPCLIP
        .fullScreenCover(isPresented: $offering, onDismiss: { if pro.active { make() } }) { ChiliProView(carriesOn: true, from: .trip) }
        .navigationDestination(item: $making) { TripMakeView(sentence: $0) }
        #endif
        .sheet(isPresented: $picking) { CityPicker(title: String(localized: "Where to?"), current: nil) { c in opened = trips.add(c) } }
    }
    private var hasTrips: Bool {
        #if APPCLIP
        !trips.plans.isEmpty
        #else
        !(trips.plans.isEmpty && built.all.isEmpty)
        #endif
    }
    static func line(_ p: TripPlan) -> String {
        let n = p.friends.count
        if n > 0 { return String(localized: "\(n) spots friends love") }
        return p.guides.isEmpty ? String(localized: "Your hit list there") : String(localized: "\(p.guides.count) from the big lists")
    }
}

struct TripPlanView: View {
    let id: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var trips = TripPlans.shared
    @State private var finding: String?
    @State private var found: Place?
    @State private var article: WebPage?
    @State private var allGuides = false
    @State private var allFriends = false

    var body: some View {
        ScrollView {
            if let p = trips.plan(id) {
                let hits = store.wantToGo.filter { matches($0, p.city) }
                VStack(alignment: .leading, spacing: 32) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(p.city.label).typo(.large).foregroundStyle(Ember.ink)
                        Text(p.friendCount > 0 ? "\(p.friendCount) friends have favourites here." : "None of your friends have a favourite here yet.")
                            .font(Typo.body).foregroundStyle(Ember.ink2)
                        if trips.failed.contains(id) {
                            Text(p.fetched == nil ? "No connection. We'll fill this in when you're back online." : "No connection. Showing what's saved on your phone.")
                                .font(Typo.secondary).foregroundStyle(Ember.kicker)
                        }
                    }
                    if trips.loading.contains(id), p.fetched == nil { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24) }
                    if !p.friends.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            EmberTitle(title: String(localized: "Friends love"), count: "\(p.friends.count)")
                            ForEach(p.friends.prefix(allFriends ? p.friends.count : 6)) { c in friendRow(c) }
                            if p.friends.count > 6, !allFriends { more(String(localized: "See all \(p.friends.count)")) { allFriends = true } }
                            GlassButton(title: String(localized: "Save them as a list"), icon: "bookmark", height: 52, wide: true) {
                                Social.shared.saveTrip(.init(city: p.city.name, friends: p.friendCount, places: p.friends), into: store)
                            }
                            .padding(.top, 12)
                        }
                    }
                    if !hits.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            EmberTitle(title: String(localized: "On your hit list"), count: "\(hits.count)")
                            ForEach(hits) { h in row(h, h.subtitle) }
                        }
                    }
                    if !p.guides.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            EmberTitle(title: String(localized: "From the big lists"), count: "\(p.guides.count)")
                            ForEach(p.guides.prefix(allGuides ? p.guides.count : 8), id: \.self) { g in guideRow(g, p.city) }
                            if p.guides.count > 8, !allGuides { more(String(localized: "See all \(p.guides.count)")) { allGuides = true } }
                        }
                    }
                    if p.friends.isEmpty, hits.isEmpty, p.guides.isEmpty, p.fetched != nil {
                        Text("Nothing here yet. Save spots to your hit list as you hear about them and they'll show up on this page.")
                            .font(Typo.body).foregroundStyle(Ember.ink2)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
                .readableColumn()
            }
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu { Button("Remove trip", systemImage: "trash", role: .destructive) { trips.remove(id); dismiss() } } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
                    .accessibilityLabel("More")
            }
        }
        .navigationDestination(item: $found) { PlacePage(place: $0) }
        .sheet(item: $article) { SafariView(url: $0.url).ignoresSafeArea() }
        .refreshable { await trips.refresh(id, force: true) }
        .task { await trips.refresh(id) }
    }

    private func matches(_ p: Place, _ c: HereCity) -> Bool {
        p.cityKey.caseInsensitiveCompare(c.name) == .orderedSame || p.city.caseInsensitiveCompare(c.name) == .orderedSame
            || (p.lat != 0 && CLLocation(latitude: p.lat, longitude: p.lng).distance(from: CLLocation(latitude: c.lat, longitude: c.lng)) < 25_000)
    }

    private func friendRow(_ c: Social.CityPlace) -> some View {
        row(c.place.place, c.place.place.subtitle) {
            HStack(spacing: 8) {
                FaceStack(people: c.friends.map(\.friend), size: 22)
                Text(c.friends.count == 1 ? "\(c.friends[0].first): \((c.friends[0].rating ?? .goBack).word)" : "\(c.friends.count) friends love it")
                    .font(Typo.caption).foregroundStyle(Ember.kicker).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    private func row(_ p: Place, _ sub: String) -> some View { row(p, sub) { EmptyView() } }
    private func row<V: View>(_ p: Place, _ sub: String, @ViewBuilder extra: @escaping () -> V) -> some View {
        ZoomLink(value: Route.place(p)) {
            // The row every other list of spots uses: 56 picture, name, one line, chevron, and a line from where the words start.
            HStack(spacing: 16) {
                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).typo(.group).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Text(sub).font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    extra()
                }
                .frame(maxWidth: .infinity, alignment: .leading).words()
                EmberChevron()
            }
            .padding(.vertical, 12)
            .lineBelow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    /// The lists give a name and who vouched for it: tapping finds the place itself on Apple Maps.
    private func guideRow(_ g: TripPlan.Guide, _ c: HereCity) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button { Task { await find(g, c) } } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(g.name).font(Typo.headline).foregroundStyle(Ember.ink)
                        Text([g.source, g.line].compactMap { $0 }.joined(separator: ", ")).font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if finding == g.name { ProgressView() }
                else if let u = g.url.flatMap(URL.init(string:)), u.scheme?.hasPrefix("http") == true {
                    Button { article = WebPage(url: u) } label: { IconCircleLabel(icon: "doc.text", size: 44) }
                        .buttonStyle(.circle)
                        .accessibilityLabel("Read about \(g.name)")
                }
            }
            .frame(minHeight: 60).padding(.vertical, 4)
            Hairline()
        }
    }
    private func find(_ g: TripPlan.Guide, _ c: HereCity) async {
        guard finding == nil else { return }
        finding = g.name
        defer { finding = nil }
        let r = MKLocalSearch.Request()
        r.naturalLanguageQuery = "\(g.name) \(c.name)"
        r.region = MKCoordinateRegion(center: c.centre, latitudinalMeters: 50_000, longitudinalMeters: 50_000)
        r.resultTypes = .pointOfInterest
        if let i = try? await MKLocalSearch(request: r).start().mapItems.first {
            var p = Place(item: i)
            if let e = g.kind.flatMap(Experience.init(rawValue:)) { p.experience = e }
            found = p
        } else if let u = g.url.flatMap(URL.init(string:)), u.scheme?.hasPrefix("http") == true { article = WebPage(url: u) }
        else { store.banner = String(localized: "Couldn't find \(g.name) on the map. Try again with a connection.") }
    }
    private func more(_ t: String, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Weight.fade) { tap() } } label: {
            Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.kicker).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
