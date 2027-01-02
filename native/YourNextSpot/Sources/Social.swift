import SwiftUI
import CoreLocation
import UserNotifications

// MARK: - Friend matches and travel lists

/// "You and Priya both want to try Burnt Ends", "You've both been to Candlenut", and friends' favourites in the
/// city you've just landed in. All from the server, which only uses friends who share their visits.
@MainActor
final class Social: ObservableObject {
    static let shared = Social()

    struct Person: Codable, Hashable {
        let id: String
        let name: String
        let avatarVersion: Int64?
        var verdict: Int?
        var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
        var first: String { FirstName.of(name) }
        var rating: Rating? { verdict.flatMap(Rating.init(rawValue:)) }
    }
    struct Want: Decodable, Identifiable {
        let place: PlaceDTO
        let friends: [Person]
        let list: String
        var id: String { place.applePlaceId ?? place.key }
    }
    struct Been: Decodable, Identifiable {
        let place: PlaceDTO
        let mine: Int
        let friends: [Person]
        var id: String { place.applePlaceId ?? place.key }
        var bothLoved: Bool { mine >= 4 && friends.contains { ($0.verdict ?? 0) >= 4 } }
    }
    struct CityPlace: Codable, Identifiable {
        let place: PlaceDTO
        let friends: [Person]
        let best: Int
        let note: String?
        var id: String { place.applePlaceId ?? place.key }
    }
    struct Trip: Decodable {
        let city: String
        let friends: Int
        let places: [CityPlace]
    }

    @Published private(set) var bothWant: [Want] = sample
    /// -demo -bothWant: Mei wants to try Odette too. Without the flag the demo has no match, as on the store's pictures.
    private static var sample: [Want] {
        guard AppConfig.demo, Launch.has("-bothWant") else { return [] }
        return [Want(place: PlaceDTO(DemoSpots.place("odette")), friends: [Person(id: "f-mei", name: "Mei", avatarVersion: nil)], list: "want")]
    }
    @Published private(set) var bothBeen: [Been] = []
    /// Friends' favourites where you are right now, when that isn't your home city.
    @Published private(set) var trip: Trip?
    @Published var showTrip = false

    /// Sign-out: nothing about the last person's friends stays on screen for the next one.
    func reset() { bothWant = []; bothBeen = []; trip = nil; showTrip = false }

    /// Blocked or removed: out of what you both want and love, and off the city you're in, straight away.
    func drop(_ id: String) {
        func others(_ p: [Person]) -> [Person] { p.filter { $0.id != id } }
        bothWant = bothWant.map { Want(place: $0.place, friends: others($0.friends), list: $0.list) }.filter { !$0.friends.isEmpty }
        bothBeen = bothBeen.map { Been(place: $0.place, mine: $0.mine, friends: others($0.friends)) }.filter { !$0.friends.isEmpty }
        if let t = trip, t.places.contains(where: { $0.friends.contains { $0.id == id } }) {
            // A note or a best rating may be theirs, so any place they were part of goes until the next look.
            let left = t.places.filter { !$0.friends.contains { $0.id == id } }
            trip = left.isEmpty ? nil : Trip(city: t.city, friends: max(1, t.friends - 1), places: left)
        }
    }

    func refresh() async {
        guard !AppConfig.demo, API.token != nil else { return }
        struct R: Decodable { let bothWant: [Want]; let bothBeen: [Been] }
        let who = Store.shared.owner
        if let r: R = try? await API.call("GET", "/friends/matches"), Store.shared.owner == who, API.token != nil {
            // No animation: these sections arriving shouldn't slide the Friends cards around under you.
            bothWant = r.bothWant; bothBeen = r.bothBeen
            Store.shared.hiddenPeople.forEach(drop)
        }
    }

    /// "Plan it" message for a match.
    static func planMessage(_ m: Want) -> String {
        String(localized: "We both want to try \(m.place.name). When are you free?")
    }

    // MARK: Travel mode

    /// Your home city: the one you've logged most in.
    static func home(_ store: Store) -> City? {
        guard let c = store.cities.first, !c.id.isEmpty else { return nil }
        return c
    }

    private var lastCheck: Date = .distantPast
    private var lastCity: String?

    /// Called when the app opens and when the phone moves a long way (switching on after a flight). Looks the
    /// city up on the phone, then asks the server for friends' favourites there by the city's name only.
    /// More than 50 km from home and a different city counts as travelling.
    func checkCity(_ location: CLLocation?, notify: Bool) async {
        guard !AppConfig.demo, let location else { return }
        let store = Store.shared
        guard let home = Self.home(store) else { return }
        if Date.now.timeIntervalSince(lastCheck) < 15 * 60, lastCity != nil, !notify { return }
        lastCheck = .now
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location, preferredLocale: .theirs).first, let city = mark.locality else { return }
        lastCity = city
        let away = location.distance(from: CLLocation(latitude: home.lat, longitude: home.lng)) > 50_000
        guard away, city.caseInsensitiveCompare(home.id) != .orderedSame else {
            if trip != nil { withAnimation(Weight.settle) { trip = nil } }
            return
        }
        var found: Trip?
        if API.token != nil {
            var q = ["city": city]
            if let c = mark.isoCountryCode { q["country"] = c }
            if let t: Trip = try? await API.call("GET", "/friends/city", query: q), !t.places.isEmpty { found = t }
        }
        withAnimation(Weight.settle) { trip = found }

        guard notify, await Notify.allowed else { return }
        let key = "trip-notified-" + city.lowercased()
        if let last = UserDefaults.standard.object(forKey: key) as? Date, Date.now.timeIntervalSince(last) < 10 * 86400 { return }
        // Landed at 5am? Say hello at 8.
        let when: Date? = Notify.quiet() ? Notify.nextMorning() : nil
        guard Notify.mayPost(.arrival, at: when ?? .now) else { return }
        let mine = store.visits.filter { $0.place.cityKey.caseInsensitiveCompare(city) == .orderedSame || $0.place.city.caseInsensitiveCompare(city) == .orderedSame }
        guard await NotificationArt.postArrival(city: city, trip: found, mine: mine, here: location, at: when) else { return }
        UserDefaults.standard.set(Date.now, forKey: key)
        Notify.didPost(.arrival, at: when ?? .now)
    }

    /// Keeps the whole trip as one of your lists: "London, from friends".
    func saveTrip(_ t: Trip, into store: Store) {
        let places = t.places.map(\.place.place)
        guard let first = places.first else { return }
        let name = "\(t.city), from friends"
        store.undoable(String(localized: "Saved \(places.count) spots to \(name)")) {
        if let existing = store.lists.first(where: { $0.name == name }) {
            for p in places where !existing.places.contains(p) { store.toggle(p, in: existing) }
        } else {
            store.addList(name, emoji: "✨", with: first)
            if let l = store.lists.first(where: { $0.name == name }) {
                for p in places.dropFirst() { store.toggle(p, in: l) }
            }
        }
        }
    }
}

// MARK: - Hooks on the root view

/// Keeps matches fresh, the walk-past watch list in step with your saves, and checks for travel when the app opens.
struct SocialHooks: ViewModifier {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var social = Social.shared
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .task { await ChatCountry.follow() }
            .task { await ChatCountry.followClock() }
            .task {
                try? await Task.sleep(for: .seconds(2))   // after the first sync
                WalkPast.shared.sync(store)
                Push.register()
                await SignOutQueue.flush()
                await store.pullFriends()
                await Chats.shared.load()
                await social.refresh()
                FriendWatch.announce(store: store)
                FriendWatch.markSeen(store: store, social: social)
                await social.checkCity(await Here.shared.coordinate(ask: false).map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
                // Tidied on the server's copy, never on an old one: a list goes up whole.
                guard await store.caughtUp() else { return }
                KindRepair.run(store)
                await AreaRepair.run(store)
            }
            .onChange(of: session.user?.id) { _, id in if id != nil { Task { await Push.upload() } } }
            .onChange(of: store.wantToGo) { _, _ in WalkPast.shared.sync(store) }
            .onChange(of: store.visits.count) { _, _ in WalkPast.shared.sync(store) }
            .onChange(of: phase) { _, p in
                if p == .background {
                    FriendWatch.markSeen(store: store, social: social)
                    FriendWatch.schedule()
                    MonthRecap.schedule(visits: store.visits)
                    WeekNotes.schedule(store: store)
                    TableTonight.refresh()
                    NudgeBook.settle()
                }
                guard p == .active else { return }
                NudgeBook.settle()
                Push.register()
                Task {
                    await store.pullIfStale()
                    await store.pullFriends()
                    await social.refresh()
                    FriendWatch.announce(store: store)
                    FriendWatch.markSeen(store: store, social: social)
                    await social.checkCity(await Here.shared.coordinate(ask: false).map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
                }
            }
            .sheet(isPresented: Binding(get: { social.showTrip && social.trip != nil }, set: { social.showTrip = $0 })) {
                if let t = social.trip { TripListView(trip: t).environmentObject(store).environmentObject(session) }
            }
    }
}

// MARK: - Cards

/// Little stack of friend faces.
struct FaceStack: View {
    let people: [Friend]
    var size: CGFloat = 28
    var body: some View {
        HStack(spacing: -size * 0.32) {
            ForEach(people.prefix(3), id: \.id) { f in
                Avatar(friend: f, size: size).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
            }
        }
    }
}

/// Asked once, where the matches would be: lists are private until you say yes. The answer can be changed in Privacy.
struct TellMatchesQuestion: View {
    @ObservedObject private var session = Session.shared
    @EnvironmentObject private var store: Store
    static var title: String { String(localized: "Tell friends when you both want to try a place?") }
    static var detail: String { String(localized: "Chili looks at your hit list and your own lists. It only works for a place you've both saved, and only if you've both said yes.") }
    private var due: Bool {
        if AppConfig.demo { return Launch.has("-askMatches") && session.user?.tellMatches == nil }
        guard let me = session.user else { return false }
        // Nothing saved yet, nothing to ask about.
        return me.asksMatches == true && me.tellMatches == nil && me.shareVisits && (!store.wantToGo.isEmpty || store.lists.contains { !$0.places.isEmpty })
    }
    var body: some View {
        if due {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Self.title).font(Typo.headline).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Text(Self.detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 24) { answers }
                    VStack(alignment: .leading, spacing: 4) { answers }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
            .transition(.opacity)
        }
    }
    @ViewBuilder private var answers: some View {
        TextLink(title: String(localized: "Yes, tell them"), chevron: false) { answer(true) }.tapTarget().accessibilityIdentifier("matches.yes")
        TextLink(title: String(localized: "Keep private"), chevron: false) { answer(false) }.tapTarget().accessibilityIdentifier("matches.no")
    }
    private func answer(_ yes: Bool) {
        Task {
            await session.update(tellMatches: yes)
            if yes { await Social.shared.refresh() }
        }
    }
}

/// "You and Priya both want to try": a row of picture cards with a Plan it button.
struct BothWantSection: View {
    @ObservedObject private var social = Social.shared
    var body: some View {
        // Only spots a friend wants too: a match with nobody else on it isn't "both".
        let shared = social.bothWant.filter { !$0.friends.isEmpty }
        if !shared.isEmpty {
            VStack(spacing: 24) {
                ForEach(shared.prefix(3)) { m in BothWantBand(match: m) }
            }
        }
    }
}

/// "You and Priya both want to try": a full-bleed photo band, the spot in big type, and an ember Make a plan.
struct BothWantBand: View {
    let match: Social.Want
    @ObservedObject private var chats = Chats.shared
    /// The ones whose Chili has chats.
    private var reachable: [Friend] { Chats.isOn ? match.friends.map(\.friend).filter { f in chats.canChat.map { $0.contains(f.id) } ?? true } : [] }
    /// Your chat with them, with the place ready to send. With several, you say who. Nobody with chats: the share sheet, as before.
    @ViewBuilder private var plan: some View {
        if reachable.isEmpty {
            ShareLink(item: Social.planMessage(match)) { Text("Make a plan") }.buttonStyle(CreamButtonStyle())
        } else if reachable.count == 1 {
            Button("Make a plan") { Chats.shared.plan(match.place.place, with: reachable[0]) }.buttonStyle(CreamButtonStyle())
        } else {
            Menu {
                MenuItems { ForEach(reachable) { f in Button(f.name, systemImage: "bubble.left") { Chats.shared.plan(match.place.place, with: f) } } }
            } label: { Text("Make a plan") }
            .menuStyle(.button).buttonStyle(CreamButtonStyle())
        }
    }
    private var who: String {
        let names = match.friends.map(\.first)
        switch names.count {
        case 0: return String(localized: "You")
        case 1: return String(localized: "You and \(names[0])")
        case 2: return String(localized: "You, \(names[0]) and \(names[1])")
        default: return String(localized: "You, \(names[0]) and \(names.count - 1) others")
        }
    }
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZoomLink(value: Route.place(match.place.place)) {
                Color.clear.overlay(PlaceThumb(place: match.place.place, size: CGSize(width: 780, height: 640), corner: 0, hero: true, words: 0.45, credited: true))
                    .frame(height: 320).clipped()
            }
            .buttonStyle(.plain).accessibilityLabel(match.place.name)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    FaceStack(people: match.friends.map(\.friend))
                    Text(match.friends.count > 1 ? "\(who) all want to try" : "\(who) both want to try").font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.paper).lineLimit(2)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        FullName(match.place.name, step: .large).foregroundStyle(Ember.paper)
                        Text(match.place.place.kindLine).scaledFont(15, cap: 1.5).foregroundStyle(match.place.place.experience.lightText).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    plan
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 20)
        }
    }
}

/// The ready-made list for a city: friends' favourites, most-loved first, with who loved it.
struct TripListView: View {
    let trip: Social.Trip
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your friends' \(trip.city)").typo(.title)
                        Text(trip.friends == 1 ? "\(trip.places.count) spots a friend would go back to. Already sorted, best first."
                             : "\(trip.places.count) spots \(String(localized: "\(trip.friends) friends")) would go back to. Already sorted, best first.")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    Button { Social.shared.saveTrip(trip, into: store); dismiss() } label: {
                        Label("Save them all as a list", systemImage: "bookmark.fill")
                            .font(Typo.headline).foregroundStyle(Theme.onPrimary)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .emberFill(Capsule())
                    }
                    .buttonStyle(.pressable)
                    VStack(spacing: 12) {
                        ForEach(trip.places) { p in
                            ZoomLink(value: Route.place(p.place.place)) { row(p) }.buttonStyle(.pressable)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .background(Theme.ground)
            .appDestinations()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
        }
    }

    private func row(_ p: Social.CityPlace) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PlaceThumb(place: p.place.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(p.place.name).font(Typo.headline).foregroundStyle(.primary).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if store.visited(p.place.place) {
                        Text("Been").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                    }
                }
                Text(p.place.place.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(1)
                HStack(spacing: 8) {
                    FaceStack(people: p.friends.map(\.friend), size: 20)
                    Text(lovedBy(p)).font(Typo.caption.weight(.medium)).foregroundStyle(Theme.primaryText).lineLimit(1)
                }
                if let n = p.note { Text("“\(n)”").font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(2) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
    }

    private func lovedBy(_ p: Social.CityPlace) -> String {
        let names = p.friends.map(\.first)
        let word = Rating(rawValue: p.best)?.word ?? ""
        switch names.count {
        case 0: return word
        case 1: return "\(names[0]): \(word)"
        case 2: return String(localized: "\(names[0]) and \(names[1])")
        default: return String(localized: "\(names[0]) and \(names.count - 1) more")
        }
    }
}
