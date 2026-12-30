import StoreKit
import SwiftUI
import UserNotifications

// MARK: - Chats about places: you and one friend, always starting from a place (server/src/routes/chats.ts)

struct ChatMessage: Decodable, Identifiable, Equatable {
    enum Kind: String { case text, place, want, day }
    let id: String
    let mine: Bool
    let kind: String
    var text: String?
    let cardId: String?
    let createdAt: Date
    /// The message this answers, by id. It may have been taken back since.
    var replyTo: String?
    var edited: Bool?
    var reactions: [ChatReaction]?
    /// nil for something this version doesn't know yet: left out.
    var what: Kind? { Kind(rawValue: kind) }
}

struct ChatReaction: Decodable, Equatable {
    let mine: Bool
    /// ChatFeeling's raw value. One this version doesn't know is left out.
    let kind: String
}

/// How far your friend has got with what you've said.
struct ChatSeen: Equatable {
    var typing = false
    var got: Date?
    /// nil when either of you keeps it to yourself.
    var read: Date?
}

/// A place in a chat, and how far the two of you have got with it.
struct ChatCard: Decodable, Identifiable, Equatable {
    let id: String
    let placeKey: String
    let place: Place
    let link: URL?
    /// "2027-01-08", the same day wherever either of you is. `time` is "20:00", or nil when only the day is picked.
    var day: String?
    var time: String?
    /// Who wants to go, by id.
    var wants: [String]

    init(id: String, placeKey: String, place: Place, link: URL?, day: String? = nil, time: String? = nil, wants: [String]) {
        self.id = id; self.placeKey = placeKey; self.place = place; self.link = link; self.day = day; self.time = time; self.wants = wants
    }
    private enum K: String, CodingKey { case id, placeKey, place, link, day, time, wants }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        placeKey = try c.decode(String.self, forKey: .placeKey)
        guard let p = try c.decode(LoosePlace.self, forKey: .place).place else {
            throw DecodingError.dataCorruptedError(forKey: .place, in: c, debugDescription: "No place")
        }
        place = p
        // Only ever a web page: nothing a friend sends can open anything else on this phone.
        link = ((try? c.decodeIfPresent(String.self, forKey: .link)) ?? nil).flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
        day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil
        time = (try? c.decodeIfPresent(String.self, forKey: .time)) ?? nil
        wants = (try? c.decode([String].self, forKey: .wants)) ?? []
    }
}

/// A plan's day and time, as they're kept: plain words with no time zone, always in the everyday calendar.
enum ChatDay {
    private static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }

    static func key(_ d: Date) -> String {
        let p = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", p.year ?? 0, p.month ?? 0, p.day ?? 0)
    }
    static func time(_ d: Date) -> String {
        let p = calendar.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", p.hour ?? 0, p.minute ?? 0)
    }
    /// The plan as a moment here. With no time picked, when people usually go to a place like that.
    static func date(_ day: String, _ time: String?, kind: Experience) -> Date? {
        let d = day.split(separator: "-").compactMap { Int($0) }, t = (time ?? "").split(separator: ":").compactMap { Int($0) }
        guard d.count == 3 else { return nil }
        let hour = t.count == 2 ? t[0] : kind == .coffee ? 11 : kind == .bar ? 20 : 19
        return calendar.date(from: DateComponents(year: d[0], month: d[1], day: d[2], hour: hour, minute: t.count == 2 ? t[1] : 0))
    }
    /// "Friday, 8 January, 8 pm", in the phone's own way of writing it.
    static func words(_ day: String, _ time: String?, kind: Experience) -> String {
        guard let d = date(day, time, kind: kind) else { return day }
        let on = d.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return time == nil ? on : "\(on), \(d.formatted(date: .omitted, time: .shortened))"
    }
    /// Time to ask how it was: an hour and a half after it started, or the next morning when no time was picked.
    static func over(_ c: ChatCard, now: Date = .now) -> Bool {
        guard let day = c.day, let at = date(day, c.time, kind: c.place.experience) else { return false }
        return c.time != nil ? now.timeIntervalSince(at) > 90 * 60 : key(now) > day
    }
}

/// Something you've said that the server hasn't answered yet. Kept on the phone, so closing Chili with no signal loses nothing.
struct ChatOutgoing: Codable, Identifiable, Equatable {
    let id: String
    let friendId: String
    /// Whose it is: someone else signing in here never sends it.
    let owner: String
    var text: String?
    var place: PlaceDTO?
    var link: String?
    var want = true
    var replyTo: String?
    let at: Date
    /// Tried and didn't get through. Tap to try again; it also goes by itself once there's a connection.
    var failed = false
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.failed == b.failed }
}

/// The country of the App Store account on this phone, as Apple gives it (GBR, ARE, SGP). It goes with what's asked of the server
/// for one reason: whether chats are open there.
enum ChatCountry {
    /// The App Stores with no chats. Jersey, Guernsey and the Isle of Man use the UK's.
    static let closed: Set<String> = ["GBR"]
    private static let key = "store.country"
    /// Nil until Apple has said. Kept, so it's there with no signal.
    static var known: String? {
        #if DEBUG
        // Tests: -store GBR, or -store none for a phone that hasn't heard yet.
        if let v = Launch.value("-store") { return v == "none" ? nil : v }
        if AppConfig.demo { return "SGP" }
        #endif
        return UserDefaults.standard.string(forKey: key)
    }
    private static func keep(_ code: String) async {
        guard UserDefaults.standard.string(forKey: key) != code else { return }
        UserDefaults.standard.set(code, forKey: key)
        await Chats.shared.countryChanged()
    }
    /// For as long as Chili is open: now, and whenever the account's country changes.
    static func follow() async {
        if let s = await Storefront.current { await keep(s.countryCode) }
        for await s in Storefront.updates { await keep(s.countryCode) }
    }
}

@MainActor
final class Chats: ObservableObject {
    /// The one switch for chats: false, and nobody finds a way into one, nothing is asked of the server, and friends' phones
    /// send them a link instead, as in 1.3.5. Off in the UK (Boss, 30 Dec 2026), and until Apple has said which country's
    /// App Store this phone uses.
    nonisolated static var isOn: Bool { !Launch.has("-noChats") && ChatCountry.known.map { !ChatCountry.closed.contains($0) } ?? false }
    static let shared = Chats()

    struct Row: Decodable {
        struct Last: Decodable { let mine: Bool; let kind: String; let text: String?; let createdAt: Date; let placeName: String? }
        let friend: Friend
        var unread: Int
        var last: Last
    }
    struct Room {
        var rev: Int
        var canChat: Bool
        var messages: [ChatMessage]
        var cards: [String: ChatCard]
        var more: Bool
    }

    /// The newest thing in each chat, by friend.
    @Published private(set) var rows: [String: Row] = [:]
    /// Friends whose Chili can show a chat. nil until the server has said.
    @Published private(set) var canChat: Set<String>?
    @Published private(set) var rooms: [String: Room] = [:]
    /// Typing, delivered and read, by friend.
    @Published private(set) var seen: [String: ChatSeen] = [:]
    /// You both see when a message has been read. Off, and neither of you does.
    @Published private(set) var receipts = true
    @Published private(set) var failed: Set<String> = []
    @Published private(set) var outbox: [ChatOutgoing] = []
    /// Words the server wouldn't take: they go back in the box, with why.
    @Published var refused: Refused?
    struct Refused: Equatable { let friendId: String; let text: String; let why: String }

    /// The friend whose chat is on screen: their alerts stay quiet, because you're reading them.
    var onScreen: String?

    private static let boxKey = "chats.outbox", draftKey = "chats.drafts"
    /// Typed and not sent, by friend: still there after a swipe back, a call or a restart.
    private var drafts: [String: String] = UserDefaults.standard.dictionary(forKey: "chats.drafts") as? [String: String] ?? [:]
    func draft(_ friendId: String) -> String { drafts[friendId] ?? "" }
    func keepDraft(_ text: String, for friendId: String) {
        guard draft(friendId) != text else { return }
        drafts[friendId] = text.isEmpty ? nil : text
        if !AppConfig.demo { UserDefaults.standard.set(drafts, forKey: Self.draftKey) }
    }
    private var sending: Set<String> = []
    /// The last message the server knows you've read, by friend, so it's said once.
    private var readUpTo: [String: String] = [:]
    private var typedAt: [String: Date] = [:]
    private var loadedAt: Date?
    private var me: String { Session.shared.user?.id ?? "me" }

    private init() {
        outbox = UserDefaults.standard.data(forKey: Self.boxKey).flatMap { try? JSONDecoder().decode([ChatOutgoing].self, from: $0) } ?? []
        // Whatever was on its way when Chili closed.
        outbox = outbox.map { var o = $0; o.failed = true; return o }
    }

    /// Sign-out: nothing said on the last account stays here. What you'd written and not sent is put aside for you.
    func reset(parkFor id: String? = nil) {
        if let id {
            let mine = outbox.filter { $0.owner == id }
            if !mine.isEmpty { Parked.putBit(mine, "chat.outbox", for: id) }
            if !drafts.isEmpty { Parked.putBit(drafts, "chat.drafts", for: id) }
        }
        rows = [:]; canChat = nil; rooms = [:]; failed = []; outbox = []; refused = nil; onScreen = nil; loadedAt = nil; sending = []
        seen = [:]; receipts = true; readUpTo = [:]; typedAt = [:]
        drafts = [:]
        UserDefaults.standard.removeObject(forKey: Self.boxKey)
        UserDefaults.standard.removeObject(forKey: Self.draftKey)
        Store.shared.chatsWaiting = 0
        ShareRowFaces.forgetAll()
    }

    /// Signed in again: half-written words are in their chats, and unsent messages wait to go, as after a restart.
    func back(for id: String) {
        if let d = Parked.takeBit([String: String].self, "chat.drafts", for: id) {
            drafts.merge(d) { now, _ in now }
            UserDefaults.standard.set(drafts, forKey: Self.draftKey)
        }
        if let o = Parked.takeBit([ChatOutgoing].self, "chat.outbox", for: id) {
            keep(o.filter { p in !outbox.contains { $0.id == p.id } }.map { var x = $0; x.failed = true; return x } + outbox)
        }
    }

    /// Blocked or removed: gone from here straight away. The server hides it from both sides too.
    func drop(_ id: String) {
        rows[id] = nil; rooms[id] = nil; seen[id] = nil; canChat?.remove(id)
        keepDraft("", for: id)
        keep(outbox.filter { $0.friendId != id })
        count()
        ShareRowFaces.forget(id)
    }

    private func keep(_ all: [ChatOutgoing]) {
        outbox = all
        guard !AppConfig.demo else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(all), forKey: Self.boxKey)
    }

    private func count() {
        // Who's muted is on the friends list, not in the chat.
        let quiet = Set(Store.shared.friends.filter { $0.muted == true }.map(\.id))
        Store.shared.chatsWaiting = rows.values.filter { $0.unread > 0 && !quiet.contains($0.friend.id) }.count
    }

    // MARK: Where there are no chats

    private static let outKey = "chats.closedFor"
    /// Apple has said which country this is, or it has changed.
    func countryChanged() async {
        objectWillChange.send()
        await load(force: true)
    }
    /// Nothing of a chat is left on this phone, and the server hears once that this person can't get one, so friends send a link.
    /// Their chats stay on the server, and come back if they do.
    private func stayOut() async {
        if ChatCountry.known != nil, !rows.isEmpty || !rooms.isEmpty || !outbox.isEmpty || !drafts.isEmpty { reset() }
        if canChat != [] { canChat = [] }
        guard !AppConfig.demo, ChatCountry.known != nil, API.token != nil, let id = Session.shared.user?.id,
              UserDefaults.standard.string(forKey: Self.outKey) != id else { return }
        #if !APPCLIP
        ShareCard.refresh()
        #endif
        struct R: Decodable { let closed: Bool? }
        if let r: R = try? await API.call("GET", "/chats"), r.closed == true { UserDefaults.standard.set(id, forKey: Self.outKey) }
    }

    // MARK: Reading

    /// Friends is on screen, or Chili has just come forward.
    func load(force: Bool = false) async {
        guard Self.isOn else { await stayOut(); return }
        UserDefaults.standard.removeObject(forKey: Self.outKey)
        if AppConfig.demo { seedDemo(); return }
        guard API.token != nil, force || loadedAt.map({ Date.now.timeIntervalSince($0) > 10 }) ?? true else { return }
        struct R: Decodable { let chats: Lossy<Row>; let canChat: [String]?; let receipts: Bool? }
        let who = Store.shared.owner
        guard let r: R = try? await API.call("GET", "/chats"), Store.shared.owner == who, API.token != nil else { return }
        loadedAt = .now
        let hidden = Store.shared.hiddenPeople
        rows = Dictionary(r.chats.items.filter { !hidden.contains($0.friend.id) }.map { ($0.friend.id, $0) }, uniquingKeysWith: { a, _ in a })
        // The one being read isn't waiting on you.
        if let on = onScreen { rows[on]?.unread = 0 }
        canChat = Set(r.canChat ?? [])
        if let on = r.receipts, on != receipts { receipts = on }
        count()
        #if !APPCLIP
        ShareCard.refresh()
        #endif
        await flush()
    }

    private struct Page: Decodable {
        let same: Bool?; let rev: Int; let canChat: Bool?
        let messages: Lossy<ChatMessage>?; let places: Lossy<ChatCard>?; let more: Bool?
        let typing: Bool?; let got: Date?; let read: Date?
    }

    /// One chat, brought up to date. Asks with the last number it saw, so nothing new costs next to nothing.
    /// Returns true when something changed.
    @discardableResult
    func refresh(_ friendId: String) async -> Bool {
        guard Self.isOn else { return false }
        if AppConfig.demo { seedDemo(); return false }
        guard API.token != nil else { return false }
        let who = Store.shared.owner
        do {
            let p: Page = try await API.call("GET", "/chats/with/\(friendId)", query: rooms[friendId].map { ["rev": String($0.rev)] } ?? [:])
            guard Store.shared.owner == who, API.token != nil else { return false }
            failed.remove(friendId)
            let now = ChatSeen(typing: p.typing ?? false, got: p.got, read: p.read)
            if seen[friendId] != now { withAnimation(Weight.fade) { seen[friendId] = now } }
            guard p.same != true else { return false }
            let new = (p.messages?.items ?? []).filter { $0.what != nil }
            var room = rooms[friendId] ?? Room(rev: 0, canChat: true, messages: [], cards: [:], more: p.more ?? false)
            // The newest page replaces what was there; anything older that was scrolled to stays above it.
            let older = p.more == true ? room.messages.filter { m in new.first.map { m.createdAt < $0.createdAt } ?? false } : []
            if older.isEmpty { room.more = p.more ?? false }
            room.rev = p.rev
            room.canChat = p.canChat ?? true
            room.messages = older + new
            for c in p.places?.items ?? [] { room.cards[c.id] = c }
            rooms[friendId] = room
            for c in room.cards.values { ChatPlans.remind(c) }
            if onScreen == friendId { await read(friendId) }
            return true
        } catch {
            if Store.shared.owner == who, !Task.isCancelled { failed.insert(friendId) }
            return false
        }
    }

    /// False when nothing older could be brought in.
    @discardableResult
    func older(_ friendId: String) async -> Bool {
        guard let room = rooms[friendId], room.more, let first = room.messages.first, !AppConfig.demo else { return false }
        let who = Store.shared.owner
        guard let p: Page = try? await API.call("GET", "/chats/with/\(friendId)", query: ["before": first.id]),
              Store.shared.owner == who, var now = rooms[friendId] else { return false }
        let have = Set(now.messages.map(\.id))
        now.messages = (p.messages?.items ?? []).filter { $0.what != nil && !have.contains($0.id) } + now.messages
        for c in p.places?.items ?? [] where now.cards[c.id] == nil { now.cards[c.id] = c }
        now.more = p.more ?? false
        rooms[friendId] = now
        return true
    }

    /// Goes back through the chat until that message is here. False when it isn't in it any more.
    func reach(_ id: String, with friendId: String) async -> Bool {
        for _ in 0..<40 {
            if rooms[friendId]?.messages.contains(where: { $0.id == id }) == true { return true }
            guard !Task.isCancelled, await older(friendId) else { return false }
        }
        return false
    }

    /// Seen, up to the newest thing on screen: something that lands this second is still new. Your friend sees "Seen"
    /// unless one of you has turned that off.
    func read(_ friendId: String) async {
        guard let last = rooms[friendId]?.messages.last else { return }
        rows[friendId]?.unread = 0
        count()
        guard !AppConfig.demo, readUpTo[friendId] != last.id else { return }
        AlertLine.clearChat(friendId)
        await told(friendId, last.id)
    }
    private func told(_ friendId: String, _ id: String) async {
        struct Body: Encodable { let upTo: String }
        if let s = try? await API.send("POST", "/chats/with/\(friendId)/read", body: Body(upTo: id)), s < 300 { readUpTo[friendId] = id }
    }

    /// Your friend sees the dots for a few seconds. Said at most every four, and never worth an error.
    func typing(_ friendId: String) {
        guard !AppConfig.demo, API.token != nil, typedAt[friendId].map({ Date.now.timeIntervalSince($0) > 4 }) ?? true else { return }
        typedAt[friendId] = .now
        Task { _ = try? await API.send("POST", "/chats/with/\(friendId)/typing") }
    }

    func setReceipts(_ on: Bool) async {
        let was = receipts
        receipts = on
        guard !AppConfig.demo else { return }
        struct Body: Encodable { let receipts: Bool }
        let kept = await Store.shared.saving { let _: API.Empty = try await API.call("PUT", "/chats/settings", body: Body(receipts: on)) }
        if !kept { receipts = was }
    }

    /// Your words and theirs, newest first. nil when it couldn't look.
    func search(_ words: String, with friendId: String) async -> [ChatMessage]? {
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count > 1 else { return [] }
        if AppConfig.demo { return (rooms[friendId]?.messages ?? []).filter { $0.text?.localizedCaseInsensitiveContains(q) == true }.reversed() }
        struct R: Decodable { let messages: Lossy<ChatMessage> }
        let r: R? = try? await API.call("GET", "/chats/with/\(friendId)/search", query: ["q": String(q.prefix(80))])
        return r?.messages.items
    }

    // MARK: Saying things

    func say(_ text: String, to friendId: String, replyTo: String? = nil) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        typedAt[friendId] = nil
        put(ChatOutgoing(id: UUID().uuidString.lowercased(), friendId: friendId, owner: me, text: t, replyTo: replyTo, at: .now))
    }

    /// Written on the alert itself, with Chili closed: iOS gives it a few seconds, so this waits until the words are gone.
    /// If they didn't get through they stay in the chat, and an alert says so.
    func answer(_ text: String, to friendId: String, name: String, after messageId: String?) async {
        let t = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(1000))
        guard Self.isOn, !t.isEmpty, API.token != nil else { return }
        let o = ChatOutgoing(id: UUID().uuidString.lowercased(), friendId: friendId, owner: me, text: t, at: .now)
        keep(outbox.map { var x = $0; if x.friendId == friendId { x.failed = false }; return x } + [o])
        if let messageId { await told(friendId, messageId) }
        await pump(friendId)
        // Something else was sending already: that one takes this along.
        for _ in 0..<40 where sending.contains(friendId) { try? await Task.sleep(for: .milliseconds(250)) }
        guard outbox.contains(where: { $0.id == o.id }) || refused?.friendId == friendId else { return }
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Your answer to \(name) didn't go")
        c.body = refused?.friendId == friendId ? refused?.why ?? "" : String(localized: "It's in your chat, ready to send again.")
        c.userInfo = ["kind": "chat", "friendId": friendId]
        c.threadIdentifier = "chat-" + friendId
        AlertLine.add(UNNotificationRequest(identifier: "chat-unsent-" + friendId, content: c, trigger: nil))
    }

    /// Sends a place, with the Reel or page it came from. You want to go too, unless you've been: then it's a tip, and
    /// it isn't put on your Hit list.
    func send(_ place: Place, link: URL?, to friend: Friend) {
        let store = Store.shared, been = store.visited(place)
        ShareRowFaces.offer(friend)
        put(ChatOutgoing(id: UUID().uuidString.lowercased(), friendId: friend.id, owner: me, place: PlaceDTO(place), link: link?.absoluteString, want: !been, at: .now))
        if !been, !store.wantToGo.contains(place) { store.setHitList(place, on: true) }
    }

    /// Chosen on the share card, which couldn't reach the server: it goes now, under the id the card gave it.
    func finish(_ id: String, _ place: Place, link: String?, to friendId: String) {
        guard !outbox.contains(where: { $0.id == id }) else { return }
        put(ChatOutgoing(id: id, friendId: friendId, owner: me, place: PlaceDTO(place), link: link, want: !Store.shared.visited(place), at: .now))
    }

    func retry(_ friendId: String) {
        keep(outbox.map { var o = $0; if o.friendId == friendId { o.failed = false }; return o })
        Task { await pump(friendId) }
    }

    func discard(_ id: String) { keep(outbox.filter { $0.id != id }) }

    private func put(_ o: ChatOutgoing) {
        refused = nil
        // Anything stuck before it goes again first, so nothing arrives out of order.
        keep(outbox.map { var x = $0; if x.friendId == o.friendId { x.failed = false }; return x } + [o])
        Task { await pump(o.friendId) }
    }

    /// Back online, or Chili has just opened: anything that didn't get through goes again.
    func flush() async {
        guard Self.isOn else { return }
        for id in Set(outbox.filter { $0.owner == me }.map(\.friendId)) {
            keep(outbox.map { var o = $0; if o.friendId == id { o.failed = false }; return o })
            await pump(id)
        }
    }

    /// One at a time and in order, so a chat never arrives jumbled.
    private func pump(_ friendId: String) async {
        guard sending.insert(friendId).inserted else { return }
        defer { sending.remove(friendId) }
        while let o = outbox.first(where: { $0.friendId == friendId && $0.owner == me }) {
            if o.failed { return }
            switch await post(o) {
            case .sent:
                keep(outbox.filter { $0.id != o.id })
                await load(force: true)
            case .refused(let why):
                keep(outbox.filter { $0.id != o.id })
                if let t = o.text { refused = Refused(friendId: friendId, text: t, why: why) } else { Store.shared.fail(why) }
            case .later:
                keep(outbox.map { var x = $0; if x.friendId == friendId { x.failed = true }; return x })
                return
            }
        }
    }

    private enum Answer { case sent, refused(String), later }
    private func post(_ o: ChatOutgoing) async -> Answer {
        if AppConfig.demo { demoPost(o); return .sent }
        #if DEBUG
        // Tests: "none" never reaches the server. "lost" does, but its answer never comes back, the first time.
        if Launch.value("-chatPost") == "none" { return .later }
        if Launch.value("-chatPost") == "lost", !lost.contains(o.id) { lost.insert(o.id); _ = await really(o); return .later }
        #endif
        return await really(o)
    }
    #if DEBUG
    private var lost: Set<String> = []
    #endif

    private func really(_ o: ChatOutgoing) async -> Answer {
        struct Say: Encodable { let id: String; let text: String; let replyTo: String? }
        struct Send: Encodable { let id: String; let placeKey: String; let place: PlaceDTO; let link: String?; let want: Bool }
        struct R: Decodable { let message: ChatMessage?; let place: ChatCard?; let error: String? }
        do {
            let answer: (Int, Data)
            if let p = o.place {
                answer = try await API.sendReading("POST", "/chats/with/\(o.friendId)/places", body: Send(id: o.id, placeKey: p.key, place: p, link: o.link, want: o.want))
            } else {
                answer = try await API.sendReading("POST", "/chats/with/\(o.friendId)/messages", body: Say(id: o.id, text: o.text ?? "", replyTo: o.replyTo))
            }
            let (status, data) = answer
            let r = try? JSONDecoder.api.decode(R.self, from: data)
            // Too fast or the server busy: it waits and goes again. Anything else is a no, with a reason.
            if status >= 500 || status == 429 { return .later }
            guard (200..<300).contains(status) else { return .refused(r?.error.map(loc) ?? String(localized: "That didn't work. Try again.")) }
            // On screen the moment it lands. The number stays as it was, so the next look still brings whatever they said meanwhile.
            if let m = r?.message, m.what != nil {
                var room = rooms[o.friendId] ?? Room(rev: -1, canChat: true, messages: [], cards: [:], more: false)
                if !room.messages.contains(where: { $0.id == m.id }) { room.messages.append(m) }
                if let c = r?.place { room.cards[c.id] = c }
                rooms[o.friendId] = room
            }
            return .sent
        } catch { return .later }
    }

    // MARK: The place's own state

    func want(_ card: ChatCard, _ on: Bool, with friend: Friend) async {
        let store = Store.shared
        if on, !store.wantToGo.contains(card.place) {
            WantReasons.shared.set(card.place.id, friend: FirstName.of(friend.name))
            store.setHitList(card.place, on: true)
        }
        var new = card
        new.wants.removeAll { $0 == me }
        if on { new.wants.append(me) }
        struct Body: Encodable { let want: Bool }
        await change(card, to: new, friend: friend, note: on ? .want : nil) { let _: API.Empty = try await API.call("PUT", "/chats/places/\(card.id)/want", body: Body(want: on)) }
    }

    /// `at` nil takes the day off again.
    func pick(_ card: ChatCard, at: Date?, timed: Bool, with friend: Friend) async {
        var new = card
        new.day = at.map(ChatDay.key)
        new.time = timed ? at.map(ChatDay.time) : nil
        if at != nil, !new.wants.contains(me) { new.wants.append(me) }
        struct Body: Encodable {
            let day: String?, time: String?
            enum K: String, CodingKey { case day, time }
            func encode(to e: Encoder) throws {   // null, not left out: that's what takes a day off
                var c = e.container(keyedBy: K.self); try c.encode(day, forKey: .day); try c.encode(time, forKey: .time)
            }
        }
        let body = Body(day: new.day, time: new.time)
        ChatPlans.forget(card)
        await change(card, to: new, friend: friend, note: at == nil ? nil : .day) { let _: API.Empty = try await API.call("PUT", "/chats/places/\(card.id)/day", body: body) }
        // What's kept, not what was asked for: if it didn't save, the old day stands.
        if let c = rooms[friend.id]?.cards[card.id] { ChatPlans.remind(c) }
    }

    private func change(_ old: ChatCard, to new: ChatCard, friend: Friend, note: ChatMessage.Kind?, _ work: @escaping @MainActor () async throws -> Void) async {
        withAnimation(Weight.fade) { rooms[friend.id]?.cards[old.id] = new }
        if AppConfig.demo {
            if let note { rooms[friend.id]?.messages.append(ChatMessage(id: UUID().uuidString, mine: true, kind: note.rawValue, text: nil, cardId: old.id, createdAt: .now)) }
            return
        }
        let kept = await Store.shared.saving { try await work() }
        if !kept { withAnimation(Weight.fade) { rooms[friend.id]?.cards[old.id] = old } }
        await refresh(friend.id)
    }

    /// Yours, and written in the last quarter of an hour.
    static func canEdit(_ m: ChatMessage) -> Bool { m.mine && m.what == .text && Date.now.timeIntervalSince(m.createdAt) < 15 * 60 }

    /// New words for something you said. Returns why not, when the server says no.
    func edit(_ m: ChatMessage, to text: String, friendId: String) async -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, t != m.text else { return nil }
        replace(m.id, friendId) { $0.text = t; $0.edited = true }
        guard !AppConfig.demo else { return nil }
        struct Body: Encodable { let text: String }
        do {
            let _: API.Empty = try await API.call("PUT", "/chats/messages/\(m.id)", body: Body(text: t))
            await refresh(friendId)
            return nil
        } catch {
            replace(m.id, friendId) { $0.text = m.text; $0.edited = m.edited }
            return error.localizedDescription
        }
    }

    /// One each. The same one again takes it off.
    func react(_ m: ChatMessage, _ feeling: ChatFeeling, friendId: String) async {
        let had = m.reactions?.first { $0.mine }?.kind
        let new = had == feeling.rawValue ? nil : feeling.rawValue
        replace(m.id, friendId) { x in
            x.reactions = (x.reactions ?? []).filter { !$0.mine } + (new.map { [ChatReaction(mine: true, kind: $0)] } ?? [])
        }
        guard !AppConfig.demo else { return }
        struct Body: Encodable {
            let kind: String?
            enum K: String, CodingKey { case kind }
            func encode(to e: Encoder) throws { var c = e.container(keyedBy: K.self); try c.encode(kind, forKey: .kind) }   // null takes it off
        }
        let kept = await Store.shared.saving { let _: API.Empty = try await API.call("PUT", "/chats/messages/\(m.id)/reaction", body: Body(kind: new)) }
        if !kept { replace(m.id, friendId) { $0.reactions = m.reactions } }
        await refresh(friendId)
    }

    private func replace(_ id: String, _ friendId: String, _ change: (inout ChatMessage) -> Void) {
        guard let i = rooms[friendId]?.messages.firstIndex(where: { $0.id == id }), var m = rooms[friendId]?.messages[i] else { return }
        change(&m)
        withAnimation(Weight.fade) { rooms[friendId]?.messages[i] = m }
    }

    /// Takes back something you said, for both of you.
    func unsend(_ m: ChatMessage, friendId: String) async {
        let before = rooms[friendId]?.messages
        withAnimation(Weight.fade) { rooms[friendId]?.messages.removeAll { $0.id == m.id } }
        guard !AppConfig.demo else { return }
        let ok = await Store.shared.saving(String(localized: "Couldn't take that back.")) {
            let _: API.Empty = try await API.call("DELETE", "/chats/messages/\(m.id)")
        }
        if !ok, let before { rooms[friendId]?.messages = before }
        await refresh(friendId); await load(force: true)
    }

    func report(_ m: ChatMessage, reason: String) async {
        struct Body: Encodable { let messageId: String; let reason: String }
        let ok = AppConfig.demo ? true : await Store.shared.saving(String(localized: "Couldn't send your report.")) {
            let _: API.Empty = try await API.call("POST", "/reports", body: Body(messageId: m.id, reason: reason))
        }
        if ok { Store.shared.banner = String(localized: "Thanks. We'll look at it within 24 to 48 hours.") }
    }

    // MARK: On Friends

    /// What their row says when the chat is the newest thing about them; nil when it isn't. `since` is their last visit.
    func line(_ friendId: String, since: Date?) -> (words: String, new: Bool)? {
        guard let r = rows[friendId] else { return nil }
        let new = r.unread > 0
        // Read already: it stays for a week, unless they've been somewhere since.
        guard new || (Date.now.timeIntervalSince(r.last.createdAt) < 7 * 86_400 && since.map { r.last.createdAt > $0 } ?? true) else { return nil }
        let at = r.last.placeName ?? String(localized: "a place")
        let words: String
        switch (ChatMessage.Kind(rawValue: r.last.kind), r.last.mine) {
        case (.text, true): words = String(localized: "You: \(r.last.text ?? "")")
        case (.text, false): words = "\u{201C}\(r.last.text ?? "")\u{201D}"
        case (.place, true): words = String(localized: "You sent \(at)")
        case (.place, false): words = String(localized: "Sent you \(at)")
        case (.want, true): words = String(localized: "You want to go to \(at) too")
        case (.want, false): words = String(localized: "Wants to go to \(at) too")
        case (.day, true): words = String(localized: "You picked a day for \(at)")
        case (.day, false): words = String(localized: "Picked a day for \(at)")
        case (nil, _): return nil
        }
        return (words, new)
    }

    // MARK: Demo (-demo): Priya has sent somewhere, and the two of you are on it. -chatPlan: a day is picked; -chatAfter: it was last night.

    private func seedDemo() {
        guard rooms.isEmpty, !Launch.early else { return }
        canChat = ["f-priya", "f-arjun", "f-mei"]
        let place = DemoSpots.place("atlas-bar"), after = Launch.has("-chatAfter")
        let night = Calendar.current.date(byAdding: .day, value: after ? -1 : 2, to: .now) ?? .now
        let planned = after || Launch.has("-chatPlan")
        let card = ChatCard(id: "demo-card", placeKey: place.id, place: place, link: URL(string: "https://www.instagram.com/reel/abc/"),
                            day: planned ? ChatDay.key(night) : nil, time: planned ? "20:00" : nil, wants: planned ? ["f-priya", me] : ["f-priya"])
        func m(_ id: String, _ mine: Bool, _ kind: ChatMessage.Kind, _ text: String? = nil, _ ago: Double) -> ChatMessage {
            ChatMessage(id: id, mine: mine, kind: kind.rawValue, text: text, cardId: kind == .text ? nil : card.id, createdAt: Date.now.addingTimeInterval(-ago * 60))
        }
        var said = [m("d1", false, .place, nil, 50), m("d2", false, .text, "We're going. I'm not asking.", 49)]
        if planned { said += [m("d3", true, .want, nil, 40), m("d4", true, .text, "Only if you're buying the first round", 39), m("d5", false, .day, nil, 30)] }
        rooms = ["f-priya": Room(rev: 1, canChat: true, messages: said, cards: [card.id: card], more: false)]
        // Nobody has written to these two yet: an empty chat, as the server would answer.
        for id in ["f-arjun", "f-mei"] { rooms[id] = Room(rev: 1, canChat: true, messages: [], cards: [:], more: false) }
        let last = said.last!
        rows = ["f-priya": Row(friend: Friend(id: "f-priya", name: "Priya"), unread: planned ? 0 : 2,
                               last: .init(mine: last.mine, kind: last.kind, text: last.text, createdAt: last.createdAt, placeName: place.name))]
        seen["f-priya"] = ChatSeen(typing: Launch.has("-chatTyping"), got: .now, read: planned ? .now : nil)
        count()
    }

    private func demoPost(_ o: ChatOutgoing) {
        var room = rooms[o.friendId] ?? Room(rev: 1, canChat: true, messages: [], cards: [:], more: false)
        var card: ChatCard?
        if let p = o.place {
            card = room.cards.values.first { $0.placeKey == p.key }
                ?? ChatCard(id: "demo-" + o.id, placeKey: p.key, place: p.place, link: o.link.flatMap(URL.init(string:)), wants: o.want ? [me] : [])
            room.cards[card!.id] = card
        }
        room.messages.append(ChatMessage(id: o.id, mine: true, kind: o.place == nil ? "text" : "place", text: o.text, cardId: card?.id, createdAt: o.at, replyTo: o.replyTo))
        rooms[o.friendId] = room
        if let f = Store.shared.friends.first(where: { $0.id == o.friendId }) {
            rows[f.id] = Row(friend: f, unread: 0, last: .init(mine: true, kind: o.place == nil ? "text" : "place", text: o.text, createdAt: o.at, placeName: card?.place.name))
        }
    }
}

// MARK: - A picked day: the reminder the morning after, and what each of you made of it

@MainActor
enum ChatPlans {
    /// "How was X last night?" the next morning, the same alert a calendar booking gets. Logging the place takes it back.
    static func remind(_ c: ChatCard) {
        guard !AppConfig.demo, let day = c.day, let at = ChatDay.date(day, c.time, kind: c.place.experience), at > .now, visit(c) == nil,
              let json = try? JSONEncoder().encode(c.place) else { return }
        MorningAfter.schedule(place: c.place, json: json, booked: at, ended: at, booking: "chat-" + c.id)
    }
    static func forget(_ c: ChatCard) {
        guard c.day != nil, !AppConfig.demo else { return }
        MorningAfter.cancel(placeID: c.place.id)
    }

    /// The day itself or the two after it: dinner runs past midnight, and some people log on Sunday.
    private static func fits(_ d: Date, _ c: ChatCard) -> Bool {
        guard let day = c.day, let at = ChatDay.date(day, nil, kind: c.place.experience) else { return false }
        let k = ChatDay.key(d)
        return k >= day && k <= ChatDay.key(at.addingTimeInterval(2 * 86_400))
    }
    /// Your visit from that plan.
    static func visit(_ c: ChatCard) -> Visit? { Store.shared.visits(at: c.place).first { fits($0.visitDate, c) } }
    /// Theirs, once you may see it.
    static func theirs(_ c: ChatCard, _ friend: Friend) -> Rating? {
        if let o = visit(c)?.outingId.flatMap({ OutingStore.shared.byId[$0] }), let r = o.people.first(where: { $0.id == friend.id })?.rating { return r }
        return Store.shared.friendVisits.first { $0.friend.id == friend.id && $0.place.id == c.place.id && fits($0.visitDate, c) }?.rating
    }
    /// They logged it with you first: their visit, waiting for your verdict.
    static func invite(_ c: ChatCard, _ friend: Friend) -> Outing? {
        OutingStore.shared.invites.first { $0.place.place.id == c.place.id && fits($0.visitDate, c) && ($0.invitedBy?.id == friend.id || $0.people.contains { $0.id == friend.id }) }
    }

    /// Your verdict: one shared visit, so theirs and yours turn over together once both are in.
    static func rate(_ c: ChatCard, _ r: Rating, with friend: Friend) {
        if let o = invite(c, friend) { OutingStore.shared.rate(o, r); return }
        let store = Store.shared
        guard visit(c) == nil, let day = c.day, let at = ChatDay.date(day, c.time, kind: c.place.experience) else { return }
        let v = Visit(id: UUID().uuidString.lowercased(), place: c.place, visitDate: min(at, .now), moment: c.place.experience.moment(at: at),
                      rating: r, vibes: [], answers: [:], note: "", with: [friend.name], withIds: [friend.id])
        store.undoable(String(localized: "Logged \(c.place.name)")) { _ = store.log(v, rankPosition: nil) }
        store.shareOuting(v.id)
    }
}
