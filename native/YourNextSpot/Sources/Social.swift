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
        var first: String { name.split(separator: " ").first.map(String.init) ?? name }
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

    @Published private(set) var bothWant: [Want] = []
    @Published private(set) var bothBeen: [Been] = []
    /// Friends' favourites where you are right now, when that isn't your home city.
    @Published private(set) var trip: Trip?
    @Published var showTrip = false

    /// Sign-out: nothing about the last person's friends stays on screen for the next one.
    func reset() { bothWant = []; bothBeen = []; trip = nil; showTrip = false }

    func refresh() async {
        guard !AppConfig.demo, API.token != nil else { return }
        struct R: Decodable { let bothWant: [Want]; let bothBeen: [Been] }
        let who = Store.shared.owner
        if let r: R = try? await API.call("GET", "/friends/matches"), Store.shared.owner == who, API.token != nil {
            // No animation: these sections arriving shouldn't slide the Friends cards around under you.
            bothWant = r.bothWant; bothBeen = r.bothBeen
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
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first, let city = mark.locality else { return }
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
        UserDefaults.standard.set(Date.now, forKey: key)
        let mine = store.visits.filter { $0.place.cityKey.caseInsensitiveCompare(city) == .orderedSame || $0.place.city.caseInsensitiveCompare(city) == .orderedSame }
        await NotificationArt.postArrival(city: city, trip: found, mine: mine, here: location, at: when)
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
            .task {
                try? await Task.sleep(for: .seconds(2))   // after the first sync
                WalkPast.shared.sync(store)
                Push.register()
                await SignOutQueue.flush()
                await store.pullFriends()
                await social.refresh()
                FriendWatch.announce(store: store)
                FriendWatch.markSeen(store: store, social: social)
                await social.checkCity(await Here.shared.coordinate().map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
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
                }
                guard p == .active else { return }
                Push.register()
                Task {
                    await store.pullFriends()
                    await social.refresh()
                    FriendWatch.announce(store: store)
                    FriendWatch.markSeen(store: store, social: social)
                    await social.checkCity(await Here.shared.coordinate().map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }, notify: false)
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

/// "You and Priya both want to try": a row of picture cards with a Plan it button.
struct BothWantSection: View {
    @ObservedObject private var social = Social.shared
    var body: some View {
        // Only spots a friend wants too: a match with nobody else on it isn't "both".
        let shared = social.bothWant.filter { !$0.friends.isEmpty }
        if !shared.isEmpty {
            VStack(spacing: 28) {
                ForEach(shared.prefix(3)) { m in BothWantBand(match: m) }
            }
        }
    }
}

/// "You and Priya both want to try": a full-bleed photo band, the spot in big type, and an ember Make a plan.
struct BothWantBand: View {
    let match: Social.Want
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
                Color.clear.overlay(PlaceThumb(place: match.place.place, size: CGSize(width: 780, height: 640), corner: 0, hero: true))
                    .frame(height: 320).clipped()
                    .overlay(LinearGradient(stops: [.init(color: Theme.ground, location: 0), .init(color: .clear, location: 0.22),
                                                    .init(color: .clear, location: 0.4), .init(color: Theme.ground.opacity(0.85), location: 0.78),
                                                    .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom))
            }
            .buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    FaceStack(people: match.friends.map(\.friend))
                    Text("\(who) both want to try").font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).lineLimit(1)
                }
                HStack(alignment: .bottom, spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(match.place.name).font(Typo.display(42)).tracking(-1.3).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.6)
                        Text(match.place.place.subtitle).scaledFont(13.5, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                    Spacer(minLength: 8)
                    ShareLink(item: Social.planMessage(match)) { Text("Make a plan") }
                        .buttonStyle(EmberButtonStyle(height: 46, wide: false))
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 4)
        }
    }
}

struct BothWantCard: View {
    let match: Social.Want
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
        VStack(alignment: .leading, spacing: 0) {
            ZoomLink(value: Route.place(match.place.place)) {
                VStack(alignment: .leading, spacing: 0) {
                    PlaceThumb(place: match.place.place, size: CGSize(width: 300, height: 200), corner: 0)
                        .frame(width: 260, height: 140).clipped()
                        .overlay(alignment: .bottomLeading) { FaceStack(people: match.friends.map(\.friend)).padding(10) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(who) both want to try").font(Typo.caption.weight(.medium)).foregroundStyle(Theme.primaryText).lineLimit(1)
                        Text(match.place.name).font(Typo.display(20)).foregroundStyle(.primary).lineLimit(1)
                        Text(match.place.place.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                    }
                    .padding(.horizontal, 14).padding(.top, 12)
                }
            }
            .buttonStyle(.plain)
            ShareLink(item: Social.planMessage(match)) {
                Label("Plan it", systemImage: "paperplane.fill")
                    .font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                    .frame(maxWidth: .infinity, minHeight: 38)
                    .emberFill(Capsule())
            }
            .padding(14)
        }
        .frame(width: 260)
        .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// "You've both been": the places you and friends have both logged, with both verdicts side by side.
struct BothBeenSection: View {
    @ObservedObject private var social = Social.shared
    var body: some View {
        if !social.bothBeen.isEmpty {
            VStack(alignment: .leading, spacing: Theme.inside) {
                SectionHeader(title: String(localized: "You've both been"), action: social.bothBeen.filter(\.bothLoved).count > 1 ? String(localized: "\(social.bothBeen.filter(\.bothLoved).count) shared loves") : nil)
                VStack(spacing: 0) {
                    ForEach(Array(social.bothBeen.prefix(6).enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Hairline().padding(.leading, 66) }
                        ZoomLink(value: Route.place(m.place.place)) { row(m) }.buttonStyle(.plain)
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            }
        }
    }

    private func row(_ m: Social.Been) -> some View {
        HStack(spacing: 12) {
            PlaceThumb(place: m.place.place, size: CGSize(width: 104, height: 104), corner: 12).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(m.place.name).font(Typo.headline).lineLimit(1)
                Text(verdicts(m)).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            Spacer(minLength: 0)
            FaceStack(people: m.friends.map(\.friend), size: 24)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private func verdicts(_ m: Social.Been) -> String {
        let mine = Rating(rawValue: m.mine)?.word ?? ""
        let theirs = m.friends.prefix(2).map { "\($0.first): \($0.rating?.word ?? "")" }.joined(separator: " · ")
        return String(localized: "You: \(mine) · \(theirs)")
    }
}

/// On Home: the best match, and the travel list when you're away.
struct SocialHomeCards: View {
    @ObservedObject private var social = Social.shared
    var body: some View {
        // Nothing at all when there's nothing to say, so Home doesn't keep an empty slot for it.
        if social.trip != nil || !social.bothWant.isEmpty {
            VStack(spacing: 12) {
                if let t = social.trip { TripBanner(trip: t) }
                if let m = social.bothWant.first { MatchBanner(match: m) }
            }
        }
    }
}

struct MatchBanner: View {
    let match: Social.Want
    var body: some View {
        ZoomLink(value: Route.place(match.place.place)) {
            HStack(spacing: 14) {
                ZStack(alignment: .bottomTrailing) {
                    PlaceThumb(place: match.place.place, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 56, height: 56)
                    if let f = match.friends.first { Avatar(friend: f.friend, size: 24).overlay(Circle().strokeBorder(Theme.card, lineWidth: 2)).offset(x: 6, y: 6) }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(match.friends.first.map { String(localized: "You and \($0.first) both want to try") } ?? String(localized: "You and a friend both want to try")).font(Typo.caption.weight(.medium)).foregroundStyle(Theme.primaryText)
                    Text(match.place.name).font(Typo.display(19)).lineLimit(1)
                }
                Spacer(minLength: 0)
                ShareLink(item: Social.planMessage(match)) {
                    Text("Plan it").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                        .padding(.horizontal, 14).frame(height: 34).emberFill(Capsule())
                }
            }
            .padding(14)
            .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

struct TripBanner: View {
    let trip: Social.Trip
    var body: some View {
        Button { Social.shared.showTrip = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "airplane.arrival").scaledFont(20, .semibold, cap: 1.35).foregroundStyle(.white)
                    .frame(width: 48, height: 48).emberFill(RoundedRectangle(cornerRadius: Corner.small, style: .continuous), glow: false)
                VStack(alignment: .leading, spacing: 3) {
                    Text("In \(trip.city)?").font(Typo.display(19)).foregroundStyle(.primary)
                    Text("\(trip.places.count) spots your friends love here").font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
            }
            .padding(14)
            .glass(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        }
        .buttonStyle(.pressable)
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
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Your friends' \(trip.city)").font(Typo.display(32))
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
                .padding(16)
            }
            .background(Theme.ground)
            .appDestinations()
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
    }

    private func row(_ p: Social.CityPlace) -> some View {
        HStack(alignment: .top, spacing: 12) {
            PlaceThumb(place: p.place.place, size: CGSize(width: 150, height: 150), corner: 14).frame(width: 64, height: 64)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(p.place.name).font(Typo.headline).foregroundStyle(.primary).lineLimit(1)
                    Spacer(minLength: 4)
                    if store.visited(p.place.place) {
                        Text("Been").font(Typo.caption.weight(.semibold)).foregroundStyle(Ember.ink2)
                    }
                }
                Text(p.place.place.subtitle).font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                HStack(spacing: 6) {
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
