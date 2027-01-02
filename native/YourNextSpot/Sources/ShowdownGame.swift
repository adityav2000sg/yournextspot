import SwiftUI
import MapKit
import CoreLocation
import MultipeerConnectivity
import GroupActivities
import ActivityKit

// MARK: - Chili Showdown: the group picks where to eat in about two minutes
//
// Lobby (everyone drops in hit-list spots, the host picks a vibe and we top up with nearby places)
// → 30-second swipe round, everyone at once → top 4 go head to head (two semis and a final, live votes)
// → winner. The server keeps the room; phones long-poll for changes. With -demo the whole game runs
// on this phone against three friendly bots, for screenshots and App Review.

struct SDCard: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var experience: Experience
    var cuisine: String?
    var area: String?
    var city: String?
    var country: String?
    var lat: Double
    var lng: Double
    var from: [String]
    var rating: Int?
    /// What someone in the group had there, from their own log ("Priya had the laksa").
    var had: String?

    @MainActor init(place: Place, from: [String] = [], rating: Rating? = nil) {
        id = place.id; name = place.name; experience = place.experience; cuisine = place.realCuisine
        area = place.area.isEmpty ? nil : place.area; city = place.city.isEmpty ? nil : place.city
        country = place.country.isEmpty ? nil : place.country
        lat = place.lat; lng = place.lng; self.from = from; self.rating = rating?.rawValue
        // A Just me visit stays yours: anyone with the code sees this card.
        if let o = Usual(Store.shared.visits(at: place).filter { !$0.isJustMe }).topOrder { let dish = o.lowercased(); had = from.first.map { String(localized: "\($0) had \(dish)") } ?? String(localized: "Had \(dish)") }
    }

    var place: Place {
        Place(id: id, name: name, experience: experience, cuisine: cuisine ?? experience.single, area: area ?? "",
              lat: lat, lng: lng, city: city ?? "", country: country ?? "")
    }
    var verdict: Rating? { rating.flatMap(Rating.init(rawValue:)) }
    /// The colour a win is celebrated in: the best verdict anyone gave it, else chilli.
    var colour: Color { verdict?.color ?? Theme.primary }
    var line: String { [cuisine.map(loc), area].compactMap { $0 }.joined(separator: ", ").ifEmpty(city ?? loc(experience.single)) }
}

struct SDPlayer: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var swiped: Bool
    var offered: Int
    /// Where their phone is, and whether that's somewhere other than the game's city.
    var city: String? = nil
    var away: Bool? = nil
    var initial: String { String(name.prefix(1)).uppercased() }
    /// A steady colour per name (hashValue changes every launch, so it can't be used).
    var hue: Double { Double(name.unicodeScalars.reduce(7) { ($0 &* 31 &+ Int($1.value)) % 997 }) / 997 }
}

struct SDMatch: Codable, Hashable {
    var a: String
    var b: String
    var startsAt: Double
    var endsAt: Double
    var winner: String?
    var coinFlip: Bool
    var votesA: Int
    var votesB: Int
    var voters: [String]
    var myVote: String?
}

enum SDPhase: String, Codable { case lobby, swipe, finals, done }

/// The city a Showdown is for.
struct SDCity: Codable, Equatable { var name: String; var country: String? = nil }

struct SDRoom: Codable, Equatable {
    var code: String
    var version: Int
    var phase: SDPhase
    var hostId: String
    var vibe: String
    var serverNow: Double
    var players: [SDPlayer]
    var nearbyCount: Int
    var deck: [SDCard]
    var swipeEndsAt: Double?
    var tally: [String: Int]
    var finalists: [String]
    var matches: [SDMatch]
    var winner: String?
    /// What the game is for: the host's city, unless the host picked another (cityByHost).
    var city: SDCity? = nil
    var cityByHost: Bool? = nil
    var allHere: Bool? = nil

    func card(_ id: String?) -> SDCard? { deck.first { $0.id == id } }
    var currentMatchIndex: Int? { matches.firstIndex { $0.winner == nil } }
}

/// The vibes a host can pick. Each turns into an Apple Maps search near the group.
struct SDVibe: Identifiable, Hashable {
    let id: String
    let query: String
    let experience: Experience
    static let all: [SDVibe] = [
        .init(id: "Anything good", query: "restaurant", experience: .restaurant),
        .init(id: "Comfort food", query: "comfort food", experience: .restaurant),
        .init(id: "Something spicy", query: "spicy food", experience: .restaurant),
        .init(id: "Noodles", query: "noodles", experience: .restaurant),
        .init(id: "Pizza", query: "pizza", experience: .restaurant),
        .init(id: "Sushi", query: "sushi", experience: .restaurant),
        .init(id: "Healthy", query: "healthy food", experience: .restaurant),
        .init(id: "Late night", query: "late night food", experience: .restaurant),
        .init(id: "Cafés", query: "cafe", experience: .coffee),
        .init(id: "Dessert", query: "dessert", experience: .coffee),
        .init(id: "Drinks", query: "cocktail bar", experience: .bar),
    ]
}

@MainActor
final class Showdown: ObservableObject {
    static let shared = Showdown()
    /// Room codes are six characters (the server's length), typed into six boxes.
    static let codeLength = 6

    @Published var presented = false
    @Published private(set) var room: SDRoom?
    @Published private(set) var meID: String?
    @Published var error: String?
    @Published var busy = false
    /// Local idea of what I've swiped so far this round (sent in one go).
    @Published var myLikes: Set<String> = []
    @Published var swipedIDs: [String] = []
    @Published var vibe: SDVibe = SDVibe.all[0]
    @Published var myPicks: Set<String> = []
    @Published private(set) var nearbyPicks: [SDCard] = []
    @Published private(set) var findingNearby = false
    /// "Play for Singapore anyway": asked once per city, until someone else turns out to be away.
    @Published var awayAccepted: Set<String> = []
    /// The middle of the game's city, for nearby places and for which of your spots belong in this deck.
    @Published private(set) var cityCentre: CLLocationCoordinate2D?
    private var centreFor: SDCity?
    private var sentHere: HereCity?
    /// Opening the lobby on my own code.
    @Published private(set) var opening = false
    /// My own code: the same every time, so friends can keep it. Remembered so it shows before the server answers.
    @AppStorage("showdown-my-code") var myCode = ""

    private var secret: String?
    private var clockOffset: Double = 0     // server ms minus local ms
    private var poller: Task<Void, Never>?
    private var bots: Task<Void, Never>?
    private let demo = AppConfig.demo
    private var groupSession: GroupSession<ShowdownActivity>?

    var isHost: Bool { room != nil && room?.hostId == meID }
    /// True while I'm in the game on my own code.
    var onMyCode: Bool { room != nil && !myCode.isEmpty && room?.code == myCode }
    var me: SDPlayer? { room?.players.first { $0.id == meID } }
    /// "Your game" when it's yours; the host's name when they've set one.
    var gameName: String {
        if isHost { return String(localized: "Your game") }
        guard let name = host?.name, !name.isEmpty, name != String(localized: "Me"), name != "Me" else { return String(localized: "This game") }
        return String(localized: "\(name)'s game")
    }
    var host: SDPlayer? { room?.players.first { $0.id == room?.hostId } }
    /// Server time now, in ms.
    var now: Double { Date.now.timeIntervalSince1970 * 1000 + clockOffset }
    var shareURL: URL? { room.map { AppConfig.apiBase.appendingPathComponent("showdown/\($0.code)") } }

    @AppStorage("showdown-name") var savedName = ""
    var myName: String {
        let n = Session.shared.user?.displayName?.split(separator: " ").first.map(String.init) ?? savedName
        return n.isEmpty ? "Me" : n
    }

    // MARK: Lifecycle

    /// Opening Showdown puts you straight into the lobby on your own code, so there's always a code to give.
    /// Asks friends in Chili to join this game. Always "Invite sent": the server pushes to whoever it can.
    func invite(_ friendIDs: [String]) async throws {
        guard let room, let secret, !friendIDs.isEmpty else { return }
        struct Body: Encodable { let friendIds: [String] }
        let _: API.Empty = try await Self.post(path: "/\(room.code)/invite", body: Body(friendIds: friendIDs), secret: secret, signedIn: true)
    }

    func open(code: String? = nil) {
        presented = true
        if let code { Task { await join(code) } }
        else if room == nil { Task { await openMine() } }
    }

    /// The lobby on my own code (signed in only; otherwise the start screen offers a one-off game).
    func openMine() async {
        guard !demo, API.token != nil, !opening else { return }
        opening = true; defer { opening = false }
        error = nil
        struct Body: Encodable { let name: String; let vibe: String; let here: HereCity? }
        let here = await Whereabouts.shared.current()
        sentHere = here
        do {
            let r: Joined = try await Self.post(path: "/mine", body: Body(name: myName, vibe: vibe.id, here: here), secret: onMyCode ? secret : nil, signedIn: true)
            myCode = r.myCode ?? r.room.code
            adopt(r)
            Nearby.shared.advertise(code: r.room.code, host: myName)
            await preparePicks()
        } catch {
            // The start screen still works (Start a game, Got a code), so only say something if it's not a sign-in hiccup.
            if case APIError.server(let m) = error, m.contains("signed in") { return }
            self.error = error.localizedDescription
        }
    }

    func close() {
        if let room, let secret, !demo {
            let code = room.code
            Task { let _: API.Empty? = try? await Self.post(code: code, "leave", body: [String: String](), secret: secret) }
        }
        reset()
        presented = false
    }

    private func reset() {
        poller?.cancel(); bots?.cancel()
        room = nil; meID = nil; secret = nil; error = nil
        myLikes = []; swipedIDs = []; myPicks = []; nearbyPicks = []
        awayAccepted = []; cityCentre = nil; centreFor = nil; sentHere = nil
        groupSession?.leave(); groupSession = nil
        Nearby.shared.stop()
        endActivity()
    }

    // MARK: Actions

    func create() async {
        busy = true; defer { busy = false }
        error = nil
        if demo { startDemo(); return }
        struct Body: Encodable { let name: String; let vibe: String; let here: HereCity? }
        let here = await Whereabouts.shared.current()
        sentHere = here
        do {
            let r: Joined = try await Self.post(path: "", body: Body(name: myName, vibe: vibe.id, here: here))
            adopt(r)
            Nearby.shared.advertise(code: r.room.code, host: myName)
            await preparePicks()
        } catch { self.error = error.localizedDescription }
    }

    func join(_ raw: String) async {
        let code = raw.uppercased().filter { $0.isLetter || $0.isNumber }
        guard code.count >= 4 else { error = String(localized: "Codes are six characters."); return }
        if room?.code == code || busy { return }
        if code == myCode, !demo { error = String(localized: "That's your own code. Give it to friends and they'll land in your game."); return }
        busy = true; defer { busy = false }
        error = nil
        if demo { startDemo(); return }
        // Leaving my lobby for theirs: take my seat out so I don't show as waiting in two games.
        if let room, let secret {
            let old = room.code
            Task { let _: API.Empty? = try? await Self.post(code: old, "leave", body: [String: String](), secret: secret) }
        }
        reset()
        struct Body: Encodable { let name: String; let here: HereCity? }
        let here = await Whereabouts.shared.current()
        sentHere = here
        do {
            let r: Joined = try await Self.post(code: code, "join", body: Body(name: myName, here: here))
            adopt(r)
            await preparePicks()
        } catch { self.error = error.localizedDescription }
    }

    // MARK: The city this game is for

    /// Tells the game where this phone is, when that's news (the lobby opening, or coming back to it).
    func updateHere() async {
        guard !demo, room?.phase == .lobby, let here = await Whereabouts.shared.current(), here != sentHere, let room, let secret else { return }
        sentHere = here
        struct Body: Encodable { let here: HereCity }
        if let r: Wrapped = try? await Self.post(code: room.code, "here", body: Body(here: here), secret: secret) { apply(r.room) }
    }

    /// The host's choice: everyone's spread out, but this one's for somewhere in particular.
    func setCity(_ c: HereCity) async {
        guard isHost, let room else { return }
        if demo {
            mutate { $0.city = SDCity(name: c.name, country: c.country); $0.cityByHost = true }
            return
        }
        guard let secret else { return }
        struct Body: Encodable { let city: HereCity }
        do {
            let r: Wrapped = try await Self.post(code: room.code, "city", body: Body(city: c), secret: secret)
            centreFor = r.room.city; cityCentre = c.centre
            apply(r.room)
            await preparePicks()
        } catch { self.error = error.localizedDescription }
    }

    /// The middle of the game's city: where the phone is when that's the city, else looked up by name.
    private func locateCity() async {
        guard let city = room?.city else { cityCentre = nil; centreFor = nil; return }
        if centreFor == city, cityCentre != nil { return }
        centreFor = city
        cityCentre = nil
        if let here = Whereabouts.shared.city, here.name == city.name, city.country == nil || here.country == city.country {
            cityCentre = Whereabouts.shared.here ?? here.centre
            return
        }
        let country = city.country.flatMap { Locale(identifier: "en").localizedString(forRegionCode: $0) }
        let found = try? await CLGeocoder().geocodeAddressString([city.name, country].compactMap { $0 }.joined(separator: ", ")).first?.location?.coordinate
        if centreFor == city { cityCentre = found }
    }

    /// Whether a spot belongs in this game: in its city, or within 60 km of it (the server's rule too).
    private func inCity(_ p: Place) -> Bool {
        guard let city = room?.city else { return true }
        if let c = cityCentre { return CLLocation(latitude: c.latitude, longitude: c.longitude).distance(from: CLLocation(latitude: p.lat, longitude: p.lng)) <= 60_000 }
        return p.cityKey.caseInsensitiveCompare(city.name) == .orderedSame
    }

    /// Your hit list in the game's city; without one, in the city Home shows.
    private var wants: [Place] {
        let store = Store.shared
        if room?.city != nil { return store.wantToGo.filter(inCity) }
        return store.cityWants.isEmpty ? store.wantToGo : store.cityWants
    }

    /// Preselects up to five hit-list spots in the game's city.
    private func preparePicks() async {
        await locateCity()
        myPicks = Set(wants.prefix(5).map(\.id))
        if isHost { await findNearby() }
        await sendPicks()
    }

    var pickable: [Place] {
        let store = Store.shared
        var all: [Place] = wants
        // A place you've only been to on Just me visits isn't offered: the whole game would see it as yours.
        let open = Set(store.openVisits.map { Outlet.key($0.place) })
        all += Array(ranked(.restaurant).prefix(4))
        all += Array(ranked(.bar).prefix(2))
        all += Array(ranked(.coffee).prefix(2))
        func ranked(_ e: Experience) -> [Place] {
            room?.city == nil ? store.ranked(e).filter { open.contains(Outlet.key($0)) }
                : (store.openVisits.map(\.place).filter { $0.experience == e && inCity($0) && store.verdictOrNever($0) != .never })
                .sorted { store.verdictOrNever($0).rawValue > store.verdictOrNever($1).rawValue }
        }
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }
    }

    func togglePick(_ p: Place) {
        if myPicks.contains(p.id) { myPicks.remove(p.id) } else if myPicks.count < 8 { myPicks.insert(p.id) }
        Task { await sendPicks() }
    }

    func setVibe(_ v: SDVibe) {
        vibe = v
        Task { await findNearby(); await sendPicks() }
    }

    private func myCards() -> [SDCard] {
        let store = Store.shared
        return pickable.filter { myPicks.contains($0.id) }.map { p in
            SDCard(place: p, from: [myName], rating: store.openVerdict(p))
        }
    }

    func sendPicks() async {
        guard let room, let secret else { return }
        if demo { demoOffer(); return }
        struct Body: Encodable { let cards: [SDCard]; let nearby: [SDCard]?; let vibe: String? }
        let body = Body(cards: myCards(), nearby: isHost ? nearbyPicks : nil, vibe: isHost ? vibe.id : nil)
        await Store.shared.saving {
            let r: Wrapped = try await Self.post(code: room.code, "cards", body: body, secret: secret)
            self.apply(r.room)
        }
    }

    /// Up to ten places near the group that match the vibe, from Apple Maps (free).
    func findNearby() async {
        findingNearby = true; defer { findingNearby = false }
        await locateCity()
        // In the game's city: right where you are when that's the city, else its middle (and a wider look).
        let phone = await Here.shared.coordinate()
        let local = cityCentre.flatMap { c in phone.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude)) <= 60_000 } } ?? (room?.city == nil)
        guard let centre = local ? phone ?? cityCentre ?? Store.shared.city.center : cityCentre else { nearbyPicks = []; return }
        let reach = local ? 3000.0 : 8000
        let req = MKLocalSearch.Request()
        req.naturalLanguageQuery = vibe.query
        req.resultTypes = .pointOfInterest
        req.region = MKCoordinateRegion(center: centre, latitudinalMeters: reach, longitudinalMeters: reach)
        let food: [MKPointOfInterestCategory] = [.restaurant, .cafe, .bakery, .nightlife, .brewery, .winery]
        req.pointOfInterestFilter = MKPointOfInterestFilter(including: food)
        guard let items = try? await MKLocalSearch(request: req).start().mapItems else { return }
        let here = CLLocation(latitude: centre.latitude, longitude: centre.longitude)
        // Real, characterful venues first: their own website and phone, no chains, no mini marts or food courts,
        // a pleasant distance (not the shop downstairs, not across town).
        func score(_ i: MKMapItem) -> Double {
            let d = i.placemark.location?.distance(from: here) ?? 3000
            var s = (i.url != nil ? 2 : 0) + (i.phoneNumber != nil ? 0.5 : 0)
            if Surprise.isChain(i.name ?? "") { s -= 4 }
            s += d < 120 ? -0.5 : (d < 1800 ? 1 : 0)
            return s
        }
        nearbyPicks = items
            .filter { !Surprise.isJunk($0.name ?? "") }
            .sorted { score($0) > score($1) }
            .prefix(10)
            .map { item in
                var p = Place(item: item)
                if vibe.experience != .restaurant { p.experience = vibe.experience }
                return SDCard(place: p)
            }
    }

    func start() async {
        guard let room, let secret else { return }
        busy = true; defer { busy = false }
        if demo { demoStart(); return }
        do {
            let r: Wrapped = try await Self.post(code: room.code, "start", body: [String: String](), secret: secret)
            apply(r.room)
        } catch { self.error = error.localizedDescription }
    }

    func swipe(_ card: SDCard, yes: Bool) {
        guard !swipedIDs.contains(card.id) else { return }
        swipedIDs.append(card.id)
        if yes { myLikes.insert(card.id) }
        if let room, swipedIDs.count >= room.deck.count { Task { await sendSwipes() } }
    }

    func sendSwipes() async {
        guard let room, let secret, room.phase == .swipe, me?.swiped != true else { return }
        if demo { demoSwiped(); return }
        struct Body: Encodable { let likes: [String] }
        let likes = Body(likes: Array(myLikes))
        await Store.shared.saving {
            let r: Wrapped = try await Self.post(code: room.code, "swipes", body: likes, secret: secret)
            self.apply(r.room)
        }
    }

    func vote(_ pick: String) {
        guard let room, let i = room.currentMatchIndex, room.matches[i].myVote == nil, now >= room.matches[i].startsAt - 400 else { return }
        // Show my vote straight away; the server's copy follows.
        var local = room
        local.matches[i].myVote = pick
        if pick == local.matches[i].a { local.matches[i].votesA += 1 } else { local.matches[i].votesB += 1 }
        if let meID { local.matches[i].voters.append(meID) }
        self.room = local
        if demo { return }
        guard let secret else { return }
        struct Body: Encodable { let match: Int; let pick: String }
        Task {
            // One retry; if the vote still doesn't land, put the buttons back so you can vote again.
            for attempt in 0..<2 {
                if let r: Wrapped = try? await Self.post(code: room.code, "vote", body: Body(match: i, pick: pick), secret: secret) { apply(r.room); return }
                if attempt == 0 { try? await Task.sleep(for: .seconds(1)) }
            }
            if var back = self.room, back.matches.indices.contains(i), back.matches[i].myVote == pick {
                back.matches[i].myVote = nil
                if pick == back.matches[i].a { back.matches[i].votesA = max(0, back.matches[i].votesA - 1) } else { back.matches[i].votesB = max(0, back.matches[i].votesB - 1) }
                if let meID { back.matches[i].voters.removeAll { $0 == meID } }
                self.room = back
            }
            self.error = String(localized: "Your vote didn't go through. Try again.")
        }
    }

    func playAgain() async {
        guard let room, let secret, !busy else { return }
        busy = true; defer { busy = false }
        myLikes = []; swipedIDs = []
        if demo { demoAgain(); return }
        let again = await Store.shared.saving {
            let r: Wrapped = try await Self.post(code: room.code, "again", body: [String: String](), secret: secret)
            self.apply(r.room)
        }
        if again { await sendPicks() }
    }

    // MARK: SharePlay: start in FaceTime and everyone on the call is pulled into the room

    func shareOnFaceTime() async {
        guard let room else { return }
        _ = try? await ShowdownActivity(code: room.code, host: myName).activate()
    }

    func listenForSharePlay() async {
        for await session in ShowdownActivity.sessions() {
            groupSession = session
            session.join()
            if room?.code != session.activity.code {
                presented = true
                await join(session.activity.code)
            }
        }
    }

    // MARK: Networking

    /// myCode comes back from /mine: my own code, even on the rare day the game had to use a one-off one.
    private struct Joined: Decodable { let room: SDRoom; let me: Me; var myCode: String? = nil }
    private struct Me: Decodable { let id: String; let secret: String }
    private struct Wrapped: Decodable { let room: SDRoom }

    private func adopt(_ r: Joined) {
        meID = r.me.id; secret = r.me.secret
        myLikes = []; swipedIDs = []
        apply(r.room)
        poll()
    }

    private func apply(_ r: SDRoom) {
        clockOffset = r.serverNow - Date.now.timeIntervalSince1970 * 1000
        if let old = room, old.version > r.version, old.code == r.code { return }
        if room?.phase != r.phase, r.phase == .lobby || r.phase == .swipe { myLikes = []; swipedIDs = [] }
        // Keep my optimistic vote until the server has it.
        var next = r
        if let old = room, let i = next.currentMatchIndex, i < old.matches.count, next.matches[i].myVote == nil, let mine = old.matches[i].myVote {
            next.matches[i].myVote = mine
        }
        let cityMoved = room != nil && room?.code == next.code && room?.city != next.city && next.phase == .lobby
        withAnimation(.snappy) { room = next }
        updateActivity(next)
        // The host changed the city: your spots for the new one go in instead.
        if cityMoved, centreFor != next.city { Task { await preparePicks() } }
    }

    // MARK: Live Activity: the clock on the Lock Screen, so nobody misses their turn

    private var activity: Activity<ShowdownAttributes>?

    private func updateActivity(_ r: SDRoom) {
        guard !demo, ActivityAuthorizationInfo().areActivitiesEnabled, r.phase != .lobby else { return }
        let toDate = { (ms: Double?) in ms.map { Date(timeIntervalSince1970: ($0 - self.clockOffset) / 1000) } }
        var state = ShowdownAttributes.ContentState(stage: String(localized: "Swipe round"), endsAt: toDate(r.swipeEndsAt), winner: nil, players: r.players.count)
        if r.phase == .finals, let i = r.currentMatchIndex {
            state.stage = (r.matches.count == 1 || i == 2) ? String(localized: "The final") : String(localized: "Semi-final \(i + 1)")
            state.endsAt = toDate(r.matches[i].endsAt)
        }
        if r.phase == .done { state.winner = r.card(r.winner)?.name; state.endsAt = nil }
        let content = ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(15 * 60))
        if let activity, activity.attributes.code == r.code {
            Task { if r.phase == .done { await activity.end(content, dismissalPolicy: .after(.now + 15 * 60)) } else { await activity.update(content) } }
        } else if r.phase == .swipe {
            activity = try? Activity.request(attributes: ShowdownAttributes(code: r.code), content: content, pushType: nil)
        }
    }

    private func endActivity() {
        guard let a = activity else { return }
        activity = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }

    /// From iMessage: the extension made the room, so take over as its host.
    func adoptHost(code: String, id: String, secret: String) async {
        reset()
        presented = true
        meID = id; self.secret = secret
        do {
            let r: Wrapped = try await Self.get(code: code, since: -1, secret: secret)
            apply(r.room)
            poll()
            Nearby.shared.advertise(code: code, host: myName)
            await preparePicks()
        } catch { self.error = error.localizedDescription }
    }

    private func poll() {
        poller?.cancel()
        poller = Task { [weak self] in
            var failures = 0
            while !Task.isCancelled {
                guard let self, let room = self.room else { return }
                // In the background, wait to come back rather than polling a room nobody is looking at.
                while UIApplication.shared.applicationState == .background && !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1))
                }
                let started = Date.now
                do {
                    let r: Wrapped = try await Self.get(code: room.code, since: room.version, secret: self.secret)
                    failures = 0
                    let changed = r.room.version != self.room?.version
                    self.apply(r.room)
                    // Never hammer the server: at least 300 ms between polls, a full second when nothing moved.
                    let gap = (changed ? 0.3 : 1.0) - Date.now.timeIntervalSince(started)
                    if gap > 0 { try? await Task.sleep(for: .seconds(gap)) }
                } catch is Ended {
                    self.error = String(localized: "That game has ended.")
                    return
                } catch {
                    failures += 1
                    try? await Task.sleep(for: .seconds(min(5, Double(failures))))
                }
            }
        }
    }

    /// The server says no in English: here in the phone's own language, where we have it.
    private static func said(_ m: String) -> String {
        loc(m.hasPrefix("Need at least two spots") ? "Need at least two spots to play. Add some from your hit list or pick a vibe." : m)
    }

    /// The game isn't there any more.
    private struct Ended: LocalizedError { var errorDescription: String? { String(localized: "That game has ended.") } }

    private static func url(_ path: String) -> URL {
        AppConfig.apiBase.appendingPathComponent("api/native/showdown" + path)
    }

    static func post<T: Decodable>(path: String, body: some Encodable, secret: String? = nil, signedIn: Bool = false) async throws -> T {
        var req = URLRequest(url: url(path), timeoutInterval: 15)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let secret { req.setValue(secret, forHTTPHeaderField: "X-Showdown-Secret") }
        // Joining with a sign-in lets the server tidy up your old seat; My code needs it.
        if signedIn || path.hasSuffix("/join"), let token = API.token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        req.httpBody = try JSONEncoder.api.encode(body)
        return try await send(req)
    }

    static func post<T: Decodable>(code: String, _ action: String, body: some Encodable, secret: String? = nil) async throws -> T {
        try await post(path: "/\(code)/\(action)", body: body, secret: secret)
    }

    private static func get<T: Decodable>(code: String, since: Int, secret: String?) async throws -> T {
        var c = URLComponents(url: url("/\(code)"), resolvingAgainstBaseURL: false)!
        c.queryItems = [URLQueryItem(name: "v", value: String(since))]
        var req = URLRequest(url: c.url!, timeoutInterval: 35)
        if let secret { req.setValue(secret, forHTTPHeaderField: "X-Showdown-Secret") }
        return try await send(req)
    }

    private static func send<T: Decodable>(_ req: URLRequest) async throws -> T {
        let data: Data, resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) } catch { throw APIError.offline }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let msg = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            // Only a 404 means there's no such game. A server having a moment never ends one that's being played.
            if req.httpMethod == "GET", status == 404 { throw Ended() }
            throw APIError.server(status >= 500 ? APIError.busy : msg.map(said) ?? APIError.busy)
        }
        if T.self == API.Empty.self { return API.Empty() as! T }
        do { return try JSONDecoder.api.decode(T.self, from: data) } catch { throw APIError.decoding }
    }

    // MARK: Demo: the same game on this phone, with Priya, Arjun and Mei

    private static let botNames = ["Priya", "Arjun", "Mei"]

    private func demoRoom() -> SDRoom {
        SDRoom(code: "K7MXQ4", version: 1, phase: .lobby, hostId: "me", vibe: vibe.id, serverNow: now,
               players: [SDPlayer(id: "me", name: myName, swiped: false, offered: 0)], nearbyCount: 0, deck: [],
               swipeEndsAt: nil, tally: [:], finalists: [], matches: [], winner: nil, city: SDCity(name: "Singapore", country: "SG"))
    }

    private func startDemo() {
        reset()
        meID = "me"; secret = "demo"; clockOffset = 0
        room = demoRoom()
        let stage = Launch.value("-showdown") ?? "lobby"
        myPicks = Set(pickable.prefix(4).map(\.id))
        nearbyPicks = Self.demoNearby
        bots = Task { [weak self] in
            guard let self else { return }
            if stage == "lobby" {
                for (i, n) in Self.botNames.enumerated() {
                    try? await Task.sleep(for: .milliseconds(i == 0 ? 600 : 900))
                    self.mutate { $0.players.append(SDPlayer(id: n, name: n, swiped: false, offered: 3, city: n == "Mei" && Launch.has("-away") ? "Dubai" : nil, away: n == "Mei" && Launch.has("-away"))); $0.allHere = !$0.players.contains { $0.away == true } }
                }
                return
            }
            self.mutate { r in Self.botNames.forEach { r.players.append(SDPlayer(id: $0, name: $0, swiped: false, offered: 3)) } }
            self.demoOffer()
            self.demoStart()
            if stage == "swipe" { return }
            self.swipedIDs = self.room?.deck.map(\.id) ?? []
            self.myLikes = Set(self.room?.deck.prefix(5).map(\.id) ?? [])
            self.demoSwiped(instant: true)
            if stage == "finals" { return }
            // Jump to the end: everyone has voted, Bar Cicheti took it.
            self.mutate { r in
                let fin = r.finalists
                guard fin.count == 4 else { return }
                r.matches = [
                    SDMatch(a: fin[0], b: fin[3], startsAt: 0, endsAt: 0, winner: fin[0], coinFlip: false, votesA: 3, votesB: 1, voters: [], myVote: fin[0]),
                    SDMatch(a: fin[1], b: fin[2], startsAt: 0, endsAt: 0, winner: fin[2], coinFlip: false, votesA: 1, votesB: 3, voters: [], myVote: fin[2]),
                    SDMatch(a: fin[0], b: fin[2], startsAt: 0, endsAt: 0, winner: fin[0], coinFlip: false, votesA: 3, votesB: 1, voters: [], myVote: fin[0]),
                ]
                r.winner = fin[0]; r.phase = .done
            }
        }
    }

    private func mutate(_ f: (inout SDRoom) -> Void) {
        guard var r = room else { return }
        f(&r)
        r.version += 1
        r.serverNow = now
        withAnimation(.snappy) { room = r }
    }

    private func demoOffer() {
        let mine = myCards()
        mutate { r in
            if let i = r.players.firstIndex(where: { $0.id == "me" }) { r.players[i].offered = mine.count }
            r.nearbyCount = nearbyPicks.count
            r.vibe = vibe.id
        }
    }

    private static var demoNearby: [SDCard] {
        let s = Store.shared
        let all = s.places.filter { $0.city == DemoSpots.place("cicheti").city }
        return all.prefix(10).map { p in SDCard(place: p, from: [], rating: s.verdict(p)) }
    }

    private func demoStart() {
        var deck: [SDCard] = []
        for c in myCards() + Self.demoNearby where !deck.contains(where: { $0.id == c.id }) { deck.append(c) }
        deck = Array(deck.prefix(10))
        // Friends saved a couple of the same places.
        for i in deck.indices where i % 3 == 1 { deck[i].from.append(Self.botNames[i % 3]) }
        // Bar Cicheti leads the deck in demo screenshots.
        if let i = deck.firstIndex(where: { $0.id == "cicheti" }) { deck.swapAt(0, i) }
        myLikes = []; swipedIDs = []
        mutate { r in
            r.deck = deck; r.phase = .swipe; r.swipeEndsAt = now + 15_000
            r.finalists = []; r.matches = []; r.winner = nil; r.tally = [:]
            for i in r.players.indices { r.players[i].swiped = false }
        }
        bots?.cancel()
        bots = Task { [weak self] in
            for (i, n) in Self.botNames.enumerated() {
                try? await Task.sleep(for: .seconds(4 + Double(i) * 3))
                self?.mutate { r in if let j = r.players.firstIndex(where: { $0.id == n }) { r.players[j].swiped = true } }
            }
            try? await Task.sleep(for: .seconds(18))
            self?.demoSwiped()
        }
    }

    private func demoSwiped(instant: Bool = false) {
        guard let room, room.phase == .swipe else { return }
        var tally: [String: Int] = [:]
        for (i, c) in room.deck.enumerated() {
            let bots = [0, 1, 2].filter { (i * 7 + $0 * 3) % 4 != 0 }.count
            tally[c.id] = bots + (myLikes.contains(c.id) ? 1 : 0) + (c.id == "cicheti" ? 1 : 0)
        }
        let order = room.deck.map(\.id).sorted { (tally[$0] ?? 0) > (tally[$1] ?? 0) }
        let fin = Array(order.prefix(room.deck.count >= 4 ? 4 : 2))
        // One spot (or none) in the deck: no face-off to run, it simply wins.
        guard fin.count >= 2 else {
            mutate { r in r.tally = tally; r.finalists = fin; r.winner = fin.first; r.phase = .done }
            return
        }
        let start = now + (instant ? 0 : 2600)
        mutate { r in
            for i in r.players.indices { r.players[i].swiped = true }
            r.tally = tally; r.finalists = fin; r.phase = .finals
            if fin.count == 4 {
                r.matches = [Self.m(fin[0], fin[3], start), Self.m(fin[1], fin[2], start + 12_600)]
            } else { r.matches = [Self.m(fin[0], fin[1], start)] }
        }
        runDemoFinals()
    }

    private static func m(_ a: String, _ b: String, _ s: Double) -> SDMatch {
        SDMatch(a: a, b: b, startsAt: s, endsAt: s + 10_000, winner: nil, coinFlip: false, votesA: 0, votesB: 0, voters: [], myVote: nil)
    }

    private func runDemoFinals() {
        bots?.cancel()
        bots = Task { [weak self] in
            guard let self else { return }
            while let r = self.room, r.phase == .finals, let i = r.currentMatchIndex, !Task.isCancelled {
                let m = r.matches[i]
                try? await Task.sleep(for: .milliseconds(max(0, Int(m.startsAt - self.now))))
                for (k, n) in Self.botNames.enumerated() {
                    try? await Task.sleep(for: .milliseconds(700 + k * 900))
                    self.mutate { r in
                        let pickA = (k + i) % 3 != 2
                        r.matches[i].voters.append(n)
                        if pickA { r.matches[i].votesA += 1 } else { r.matches[i].votesB += 1 }
                    }
                }
                let wait = (self.room?.matches[i].myVote != nil) ? 600.0 : max(0, (self.room?.matches[i].endsAt ?? 0) - self.now)
                try? await Task.sleep(for: .milliseconds(Int(wait)))
                if Launch.has("-hold") { return }
                self.mutate { r in
                    var m = r.matches[i]
                    if m.votesA == m.votesB { m.coinFlip = true; m.winner = Bool.random() ? m.a : m.b } else { m.winner = m.votesA > m.votesB ? m.a : m.b }
                    m.endsAt = self.now
                    r.matches[i] = m
                    if r.finalists.count == 4 && r.matches.count == 2 && r.matches.allSatisfy({ $0.winner != nil }) {
                        r.matches.append(Self.m(r.matches[0].winner!, r.matches[1].winner!, self.now + 2600))
                    } else if r.currentMatchIndex == nil {
                        r.winner = m.winner; r.phase = .done
                    } else if let n = r.currentMatchIndex {
                        r.matches[n].startsAt = self.now + 2600; r.matches[n].endsAt = self.now + 12_600
                    }
                }
            }
        }
    }

    private func demoAgain() {
        bots?.cancel()
        mutate { r in
            r.phase = .lobby; r.deck = []; r.finalists = []; r.matches = []; r.winner = nil; r.tally = [:]
            for i in r.players.indices { r.players[i].swiped = false }
        }
    }
}

// MARK: - SharePlay

struct ShowdownActivity: GroupActivity {
    let code: String
    let host: String
    var metadata: GroupActivityMetadata {
        var m = GroupActivityMetadata()
        m.title = String(localized: "Pick with friends")
        m.subtitle = String(localized: "\(host) wants to pick where to go")
        m.type = .generic
        m.previewImage = UIImage(named: "Logo")?.cgImage
        return m
    }
}

// MARK: - Nearby: phones in the same room see each other's games, no typing needed

@MainActor
final class Nearby: NSObject, ObservableObject {
    static let shared = Nearby()
    struct Game: Identifiable, Hashable { let code: String; let host: String; var id: String { code } }
    @Published private(set) var games: [Game] = []

    private static let service = "chili-sd"
    private let peer = MCPeerID(displayName: UIDevice.current.name.isEmpty ? "Chili" : String(UIDevice.current.name.prefix(40)))
    private var advertiser: MCNearbyServiceAdvertiser?
    private var browser: MCNearbyServiceBrowser?
    private var found: [MCPeerID: Game] = [:]

    func advertise(code: String, host: String) {
        guard !AppConfig.demo else { return }
        advertiser?.stopAdvertisingPeer()
        let a = MCNearbyServiceAdvertiser(peer: peer, discoveryInfo: ["code": code, "host": String(host.prefix(24))], serviceType: Self.service)
        a.delegate = self
        a.startAdvertisingPeer()
        advertiser = a
    }

    func browse() {
        if AppConfig.demo { games = [Game(code: "K7MXQ4", host: "Priya")]; return }
        guard browser == nil else { return }
        let b = MCNearbyServiceBrowser(peer: peer, serviceType: Self.service)
        b.delegate = self
        b.startBrowsingForPeers()
        browser = b
    }

    func stop() {
        advertiser?.stopAdvertisingPeer(); advertiser = nil
        browser?.stopBrowsingForPeers(); browser = nil
        found = [:]; games = []
    }
}

extension Nearby: MCNearbyServiceBrowserDelegate, MCNearbyServiceAdvertiserDelegate {
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, foundPeer peerID: MCPeerID, withDiscoveryInfo info: [String: String]?) {
        guard let code = info?["code"] else { return }
        let host = info?["host"] ?? String(localized: "Someone")
        Task { @MainActor in
            self.found[peerID] = Game(code: code, host: host)
            self.games = Array(Set(self.found.values)).sorted { $0.host < $1.host }
        }
    }
    nonisolated func browser(_ browser: MCNearbyServiceBrowser, lostPeer peerID: MCPeerID) {
        Task { @MainActor in
            self.found[peerID] = nil
            self.games = Array(Set(self.found.values)).sorted { $0.host < $1.host }
        }
    }
    /// We only use discovery; nobody connects peer to peer.
    nonisolated func advertiser(_ advertiser: MCNearbyServiceAdvertiser, didReceiveInvitationFromPeer peerID: MCPeerID,
                                withContext context: Data?, invitationHandler: @escaping (Bool, MCSession?) -> Void) {
        invitationHandler(false, nil)
    }
}

// MARK: - Where am I (one fix, when-in-use only)

@MainActor
final class Here: NSObject, CLLocationManagerDelegate {
    static let shared = Here()
    private let manager = CLLocationManager()
    private var waiting: [CheckedContinuation<CLLocationCoordinate2D?, Never>] = []

    /// The last fix the phone has, without asking for a new one or prompting for permission.
    var last: CLLocationCoordinate2D? { AppConfig.demo ? nil : manager.location?.coordinate }

    /// `ask` false: use where the phone already lets us look, and never put the system's question up. Anything that runs
    /// by itself passes that, so the question only comes from something you tapped (Recommend, Surprise, near me).
    func coordinate(ask: Bool = true, within seconds: Double = 600) async -> CLLocationCoordinate2D? {
        if AppConfig.demo { return nil }
        if let l = manager.location, l.timestamp.timeIntervalSinceNow > -seconds { return l.coordinate }
        switch manager.authorizationStatus {
        case .denied, .restricted: return nil
        // Never ask during the first open, nor on landing on Home: a system question there blocks the very first tap.
        case .notDetermined where !ask || !UserDefaults.standard.bool(forKey: "onboarded"): return nil
        default: break
        }
        manager.delegate = self
        // The first time, iOS asks: the six seconds start once they've answered, not while they read the question.
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            for _ in 0..<240 where manager.authorizationStatus == .notDetermined && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)) }
            guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else { return nil }
        }
        return await withCheckedContinuation { c in
            waiting.append(c)
            manager.requestLocation()
            Task { try? await Task.sleep(for: .seconds(6)); self.finish(nil) }
        }
    }

    /// Where you are this minute, and how far off that may be. For naming the place you're in, where ten minutes ago won't do.
    func fix() async -> CLLocation? {
        if AppConfig.demo { return nil }
        func fresh(_ seconds: Double) -> CLLocation? { manager.location.flatMap { $0.timestamp.timeIntervalSinceNow > -seconds ? $0 : nil } }
        if let l = fresh(45), l.horizontalAccuracy <= 65 { return l }
        // The first time, iOS asks. Wait for the answer rather than giving up behind the question.
        if manager.authorizationStatus == .notDetermined {
            guard UserDefaults.standard.bool(forKey: "onboarded") else { return nil }
            manager.delegate = self
            manager.requestWhenInUseAuthorization()
            for _ in 0..<240 where manager.authorizationStatus == .notDetermined && !Task.isCancelled { try? await Task.sleep(for: .milliseconds(250)) }
        }
        guard [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) else { return nil }
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        _ = await coordinate(within: 0)
        return fresh(180)
    }

    private func finish(_ c: CLLocationCoordinate2D?) {
        let w = waiting; waiting = []
        w.forEach { $0.resume(returning: c) }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let c = locations.last?.coordinate
        Task { @MainActor in self.finish(c) }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in self.finish(nil) }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor in
            if manager.authorizationStatus == .denied { self.finish(nil) }
            else if manager.authorizationStatus != .notDetermined && !self.waiting.isEmpty { manager.requestLocation() }
        }
    }
}
