import SwiftUI

// MARK: - Shared visits
//
// Log a spot with friends and they're tagged: each gets one notification, and it goes into their Passport once they
// add their own rating. Shared by everyone who was there: the place, the day, who came, the ratings and the bill. Photos
// go only to whoever sees that person's photos anywhere else.
// Each person's own: their rating, rank, vibes, what they had and their note. Deleting yours leaves theirs alone.
// Server: server/src/routes/outings.ts.

/// The table's bill and how it's split. The same shape the server checks.
struct OutingBill: Codable, Hashable {
    enum Mode: String, Codable, CaseIterable, Hashable {
        case even, percent, amount
        var label: String {
            switch self { case .even: String(localized: "Evenly"); case .percent: String(localized: "By %"); case .amount: String(localized: "By amount") }
        }
    }
    /// One person's part: someone on Chili (userId) or a name. `value` is a % or an amount, by the mode.
    struct Part: Codable, Hashable {
        var userId: String? = nil
        var name: String? = nil
        var value: Double? = nil
    }
    var currency: String
    var total: Double
    var mode: Mode
    var parts: [Part]

    /// Why it doesn't add up, in the app's voice, or nil when it's fine. Mirrors the server's check.
    var problem: String? {
        if mode == .even { return nil }
        if parts.contains(where: { $0.value == nil }) { return String(localized: "Every share needs a number.") }
        let sum = parts.reduce(0) { $0 + ($1.value ?? 0) }
        if mode == .percent {
            return abs(sum - 100) <= 0.5 ? nil : String(localized: "The shares come to \(Self.number((sum * 10).rounded() / 10))%, not 100%.")
        }
        return abs(sum - total) <= 0.01 * Double(parts.count) ? nil
            : String(localized: "The shares come to \(Money.exact(currency, sum)), not \(Money.exact(currency, total)).")
    }

    /// What each person pays, to the cent (or to the yen). The last person takes the leftover cent, as on the server.
    func amounts(digits: Int = 2) -> [Double] {
        let unit = digits == 0 && total == total.rounded() ? 1.0 : 100
        let r = { (x: Double) in (x * unit).rounded() / unit }
        if mode == .amount { return parts.map { r($0.value ?? 0) } }
        var each = parts.map { r(mode == .even ? total / Double(max(1, parts.count)) : total * ($0.value ?? 0) / 100) }
        if !each.isEmpty { each[each.count - 1] = r(each[each.count - 1] + total - each.reduce(0, +)) }
        return each
    }

    /// Keeps a split adding up while it's typed: the shares you've set stay, and whoever you haven't set splits what's
    /// left, so 30% for you makes it 70% for the other person. `typed` is who has been set, oldest first; when
    /// everyone has been, the one set longest ago gives way. `whole` is 100 for a percentage, or the bill's total.
    static func settle(_ ids: [String], values: [String: String], typed: [String], editing: String?, whole: Double,
                       mode: Mode, digits: Int = 2) -> (values: [String: String], typed: [String]) {
        var typed = typed.filter { ids.contains($0) && $0 != editing }
        if let editing, ids.contains(editing) { typed.append(editing) }
        var free = ids.filter { !typed.contains($0) }
        if free.isEmpty, ids.count > 1, let oldest = typed.first(where: { $0 != editing }) {
            typed.removeAll { $0 == oldest }
            free = [oldest]
        }
        var out = values.filter { ids.contains($0.key) }
        guard !free.isEmpty else { return (tidy(out, mode: mode, digits: digits, typing: editing), typed) }
        let set = typed.reduce(0.0) { $0 + (share(out[$1]) ?? 0) }
        let rest = max(0, whole - set)
        let unit: Double = mode == .percent ? 10 : digits == 0 ? 1 : 100
        let each = (rest / Double(free.count) * unit + 0.000_001).rounded(.down) / unit
        for (i, id) in free.enumerated() {
            // The last one takes the leftover cent.
            let v = i == free.count - 1 ? rest - each * Double(free.count - 1) : each
            out[id] = String(format: "%.2f", v)
        }
        return (tidy(out, mode: mode, digits: digits, typing: editing), typed)
    }

    /// Every share written the same way: amounts with the currency's decimals (30.00 over 50.63), percentages with one
    /// if any of them needs it. The one being typed is left alone until you're done with it.
    static func tidy(_ values: [String: String], mode: Mode, digits: Int, typing: String? = nil) -> [String: String] {
        let nums = values.mapValues { share($0) ?? 0 }
        let places = mode == .amount ? digits : nums.values.contains { abs($0 - $0.rounded()) > 0.04 } ? 1 : 0
        return values.reduce(into: [:]) { out, v in
            out[v.key] = v.key == typing ? v.value : String(format: "%.\(places)f", nums[v.key] ?? 0)
        }
    }

    /// A share as typed: "30", "12.5" or "12,5". Nil when it's blank.
    static func share(_ s: String?) -> Double? {
        Double((s ?? "").trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: "."))
    }

    static func number(_ x: Double) -> String {
        x.rounded() == x ? String(Int(x)) : String(format: "%.1f", x)
    }
}

struct OutingTagBody: Encodable {
    let friendIds: [String]
    let guests: [String]
    let bill: OutingBill?
    /// The bill comes off for everyone: "Just mine" while nobody else has rated it, or Undo of adding one.
    let clearBill: Bool?
    /// There was no bill on it when this one was typed: if there is one by now, that one stays.
    let newBill: Bool?
    /// Who was taken off, by id and by typed name. Only they go; anyone else left out stays.
    let takenOff: [String]
    let namesOff: [String]
}

/// One shared visit, as the server shows it to you.
struct Outing: Decodable, Identifiable {
    struct You: Decodable {
        let status: String
        let clientKey: String?
        /// Said yes, they were there. Left out by an older server.
        var accepted: Bool? = nil
    }
    struct Member: Decodable, Identifiable {
        let id: String
        let name: String
        let avatarVersion: Int64?
        let status: String
        let visitId: String?
        let verdict: Int?
        /// The name they were typed in under, when they came through a link: "Zed", who turned out to be Cleo.
        var was: String? = nil
        /// A name typed on the visit that means them.
        func answers(to typed: String) -> Bool {
            PastVisits.sameName(typed, name) || was?.caseInsensitiveCompare(typed.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
        }
        var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
        var first: String { FirstName.of(name) }
        var rating: Rating? { verdict.flatMap(Rating.init(rawValue:)) }
        var joined: Bool { status == "joined" }
        /// They've rated it.
        var rated: Bool? = nil
        /// What they had and wrote down, when their visit is open to everyone on it.
        struct Dish: Decodable { let name: String; let qty: Int? }
        var dishes: [Dish]? = nil
        var ordered: String? = nil
        var note: String? = nil
        /// "Burrata, 2 Negroni"
        var had: String? {
            let d = (dishes ?? []).map { ($0.qty ?? 1) > 1 ? "\($0.qty ?? 1) \($0.name)" : $0.name }.joined(separator: ", ")
            return d.isEmpty ? ordered.flatMap { $0.isEmpty ? nil : $0 } : d
        }
        var wrote: String? { note.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }
    }
    /// Somebody who rated it on the web page their link opens, without Chili. `name` is as it was typed in.
    struct GuestVerdict: Decodable { let name: String; let verdict: Int }
    struct Media: Decodable, Identifiable {
        let id: String
        let userId: String
        let kind: String
        let url: String
        let mine: Bool?
    }
    struct Share: Decodable { let userId: String?; let name: String?; let amount: Double }
    struct Edited: Decodable {
        let by: Friend
        let at: Date
        /// What changed: "place", "date", "time", "bill", "who". Empty on older ones.
        let what: [String]?
        /// "the date", "the date and the bill"; "the shared details" when the server didn't say.
        var words: String {
            let w = (what ?? []).compactMap { k -> String? in
                switch k {
                case "place": String(localized: "the place")
                case "date": String(localized: "the date")
                case "time": String(localized: "the time of day")
                case "bill": String(localized: "the bill")
                case "who": String(localized: "who came")
                default: nil
                }
            }
            switch w.count {
            case 0: return String(localized: "the shared details")
            default: return Outing.list(w)
            }
        }
    }

    let id: String
    let place: PlaceDTO
    let visitDate: Date
    let moment: String?
    let guests: [String]?
    let you: You
    let invitedBy: Friend?
    let people: [Member]
    let media: [Media]?
    let bill: OutingBill?
    let shares: [Share]?
    let yourShare: Double?
    let yourMatch: String?
    let edited: Edited?
    var updatedAt: Date? = nil
    var guestVerdicts: [GuestVerdict]? = nil
    /// Who paid the bill, who has paid them back, and who says they have (TheTab.swift keys). Nil: nobody has said, or an older server.
    var paidBy: String? = nil
    var paid: [String]? = nil
    var claimed: [String]? = nil
    /// What you said on the web page before you had Chili: where your rating starts.
    var yourVerdict: Int? = nil

    var youSaid: Rating? { yourVerdict.flatMap(Rating.init(rawValue:)) }
    func rating(ofGuest name: String) -> Rating? {
        guestVerdicts?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }.flatMap { Rating(rawValue: $0.verdict) }
    }

    /// Everyone's verdict, you first, then people on Chili, then the names typed in.
    @MainActor var takes: [TableTake] {
        let me = Session.shared.user
        let mine = Store.shared.visits.first { $0.outingId == id }?.rating
        return [TableTake(friend: Friend(id: me?.id ?? "me", name: me?.displayName ?? String(localized: "You"), avatarVersion: me?.avatarVersion),
                          name: String(localized: "You"), rating: mine, isMe: true)]
            + people.filter { $0.id != me?.id }.map { TableTake(friend: $0.friend, name: $0.first, rating: $0.joined ? $0.rating : nil) }
            + guestNames.map { TableTake(friend: Friend(id: "contact-" + $0, name: $0), name: $0, rating: rating(ofGuest: $0)) }
    }

    var invited: Bool { you.status == "invited" }
    /// You've said you were there: all that's left is your rating, if you want to give one.
    @MainActor var accepted: Bool { !invited || you.accepted == true || OutingStore.shared.saidYes(id) }
    /// Everyone who came, by first name: Chili friends, then the names typed in.
    @MainActor var names: [String] { people.map(\.first) + guestNames }
    /// The typed-in names that aren't someone already here. An app that saved "Anousha" as a name next to Anousha
    /// the friend (or a friend's app that saved your own first name) showed the same person twice, once as
    /// someone still to invite; the person wins.
    @MainActor var guestNames: [String] {
        let me = Session.shared.user?.displayName
        var out: [String] = []
        for g in guests ?? [] {
            if people.contains(where: { $0.answers(to: g) }) { continue }
            if let me, PastVisits.sameName(g, me) { continue }
            if out.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { continue }
            out.append(g)
        }
        return out
    }
    /// Everyone but you, as faces: people on Chili, then the names typed in.
    @MainActor var faces: [Friend] { people.map(\.friend) + guestNames.map { Friend(id: "contact-" + $0, name: $0) } }
    /// Whose share it is, by first name.
    @MainActor func seat(_ s: Share) -> String { s.userId.flatMap { id in people.first { $0.id == id }?.first } ?? s.name.map(OutingBillCard.shown) ?? String(localized: "Someone") }
    var inviterName: String { invitedBy.map { FirstName.of($0.name) } ?? String(localized: "A friend") }
}

extension Outing {
    /// "Priya and Arjun", "Priya, Arjun and Mei".
    static func list(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return names[0]
        default: return String(localized: "\(names.dropLast().joined(separator: ", ")) and \(names.last!)")
        }
    }

    /// A friend's own list of who came, once each: "Ben" typed beside "Ben Tan" is Ben Tan.
    static func once(_ names: [String]) -> [String] {
        var out: [String] = []
        for n in names where !out.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) {
            if !n.contains(" "), names.filter({ $0.contains(" ") && PastVisits.sameName(n, $0) }).count == 1 { continue }
            out.append(n)
        }
        return out
    }

    /// Asked before deleting your visit to a shared one: yours goes, theirs stay.
    @MainActor static func deleteQuestion(_ v: Visit) -> String {
        let plain = String(localized: "Delete this visit and its photos?")
        guard let id = v.outingId else { return plain }
        // Not loaded yet: who else has it isn't known, so nobody is named.
        guard let o = OutingStore.shared.byId[id] else { return String(localized: "Delete your visit? Everyone else keeps theirs.") }
        // Only invited so far: they have nothing to keep, and the invitation goes with your visit.
        let others = o.people.filter(\.joined).map(\.first)
        if others.isEmpty { return plain }
        let q = others.count == 1 ? String(localized: "Delete your visit? \(others[0]) keeps theirs.")
            : String(localized: "Delete your visit? \(list(others)) keep theirs.")
        // The server keeps a bill somebody paid on both tabs until it's settled, whoever deletes their visit.
        return o.bill != nil && o.paidBy != nil ? q + " " + String(localized: "The bill stays on your tab until it's settled.") : q
    }
}

/// "Is Meera Shah “mshah99”?": a name you typed on a visit, and the friend whose username it is (the server only asks then). Chili never guesses, because the
/// bill and the photos are on that visit: only you can say.
struct WhoQuestion: Decodable, Identifiable, Equatable {
    let clientKey: String
    let place: String
    let visitDate: Date
    let name: String
    let person: Friend
    var id: String { "\(clientKey)|\(name)|\(person.id)" }
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
    /// Their first name, or all of it when that's the name you typed: "Is Meera Shah “Meera”?"
    var who: String {
        let typed = name.split(separator: " ").first?.lowercased(), first = person.name.split(separator: " ").first?.lowercased()
        return typed == first ? person.name : FirstName.of(person.name)
    }
}

/// Asks the server every few seconds, while Chili is open, whether anything about your people changed: a new friend, a
/// request, a tag, a friend's visit. One short answer, and only a change fetches the rest, so two people at the same
/// table see each other within seconds, notifications on or off.
@MainActor
enum Pulse {
    private static var stamp: String?
    private static var whose: String?
    /// Whether something changed since the last ask, whether this is the first answer for this person, and how long to
    /// wait before the next. The first counts as a change: what happened while Chili was starting or you were signing in
    /// is in the stamp already, and maybe in nothing that was fetched.
    static func beat() async -> (changed: Bool, first: Bool, wait: Double) {
        guard !AppConfig.demo, API.token != nil, Connectivity.shared.online else { return (false, false, 6) }
        struct R: Decodable { let stamp: String; let every: Double? }
        let who = Store.shared.owner
        guard let r: R = try? await API.call("GET", "/pulse", timeout: 8) else { return (false, false, 8) }
        guard Store.shared.owner == who else { return (false, false, 1) }   // signed in meanwhile: asked again as them
        let first = stamp == nil || whose != who
        let changed = first || stamp != r.stamp
        stamp = r.stamp; whose = who
        return (changed, first, min(max(r.every ?? 6, 3), 120))
    }
}

/// The shared visits you're in and the ones waiting on you.
@MainActor
final class OutingStore: ObservableObject {
    static let shared = OutingStore()
    /// Tagged by a friend, not rated yet: "were you there?" first, and after a yes (`accepted`) your rating.
    @Published var invites: [Outing] = []
    /// The ones you've said yes to on this phone, and the ones you don't want to rate, each with whose account it was.
    @Published private var yes = Set(UserDefaults.standard.stringArray(forKey: "outing.invites.yes") ?? [])
    @Published private var skipped = Set(UserDefaults.standard.stringArray(forKey: "outing.invites.skipped") ?? [])
    @Published private(set) var byId: [String: Outing] = [:]
    /// Names you typed that may be a new friend: yours to say.
    @Published private(set) var who: [WhoQuestion] = []
    /// Answered here, the answer still on its way.
    private var whoSent: Set<String> = []

    /// Sign-out: visits the last person was tagged on. What they answered stays, under their own account.
    func reset() { invites = []; byId = [:]; who = []; whoSent = [] }

    func load() async {
        if AppConfig.demo { loadDemo(); return }
        guard API.token != nil else { return }
        struct R: Decodable { let invites: Lossy<Outing>; let outings: Lossy<Outing>; let who: Lossy<WhoQuestion>? }
        let asked = Store.shared.changeMark, who = Store.shared.owner
        guard let r: R = try? await API.call("GET", "/outings"), Store.shared.owner == who else { return }
        // Answered here and still on its way up: done, whatever the server's copy says.
        let answered = Set(Store.shared.visits.compactMap(\.outingId))
        invites = r.invites.items.filter { !skipped.contains(mine($0.id)) && !answered.contains($0.id) }
        take(r.who)
        // A yes the server missed (you were offline) goes up again.
        for o in r.invites.items where o.you.accepted == false && yes.contains(mine(o.id)) { sendYes(o.id) }
        FirstName.meet((r.invites.items + r.outings.items).flatMap { $0.faces })
        for o in r.invites.items + r.outings.items { byId[o.id] = o; Store.shared.nameGuests(from: o); Store.shared.takeShare(from: o, asked: asked) }
    }

    /// Shown at once; the server's copy follows.
    func patch(_ id: String, _ change: (inout Outing) -> Void) { if var o = byId[id] { change(&o); byId[id] = o } }

    func get(_ id: String) async -> Outing? {
        if AppConfig.demo { loadDemo(); return byId[id] }
        struct R: Decodable { let outing: Outing }
        let asked = Store.shared.changeMark, who = Store.shared.owner
        guard let r: R = try? await API.call("GET", "/outings/\(id)"), Store.shared.owner == who else { return byId[id] }
        FirstName.meet(r.outing.faces)
        byId[id] = r.outing
        Store.shared.nameGuests(from: r.outing)
        Store.shared.takeShare(from: r.outing, asked: asked)
        if !r.outing.invited { invites.removeAll { $0.id == id } }
        return r.outing
    }

    private func mine(_ id: String) -> String { (Session.shared.user?.id ?? "") + "|" + id }
    func saidYes(_ id: String) -> Bool { yes.contains(mine(id)) }

    /// The bill on a visit you've said yes to, for the form. The yes goes along again: the first may still be on its way,
    /// and until it's there the bill isn't shown.
    func billAfterYes(_ id: String) async -> OutingBill? { await afterYes(id)?.bill }
    /// The visit as the server shows it once you've said yes.
    func afterYes(_ id: String) async -> Outing? {
        guard !AppConfig.demo else { return byId[id] }
        struct R: Decodable { let outing: Outing }
        let who = Store.shared.owner
        guard let r: R = try? await API.call("POST", "/outings/\(id)/accept"), Store.shared.owner == who else { return nil }
        return r.outing
    }

    private func sendYes(_ id: String) {
        guard !AppConfig.demo else { return }
        Task { _ = try? await API.send("POST", "/outings/\(id)/accept") }
    }

    /// What a yes leads to: your own visit linked, so there's nothing more to do, or a rating to add if you like.
    enum Answer { case linked, rate }

    /// "Yes, I was there." Logged it yourself that day already: yours is linked and keeps its rating. Otherwise it
    /// stays in `invites`, now `accepted`, until you rate it or skip that.
    @discardableResult
    func accept(_ o: Outing) -> Answer {
        let store = Store.shared
        if let own = o.yourMatch.flatMap({ m in store.visits.first { $0.id == m && $0.outingId == nil } }) {
            store.link(own.id, to: o)
            joined(o.id)
            store.banner = String(localized: "Linked with \(o.inviterName)'s visit.")
            return .linked
        }
        yes.insert(mine(o.id))
        UserDefaults.standard.set(Array(yes), forKey: "outing.invites.yes")
        sendYes(o.id)
        return .rate
    }

    /// Your verdict and nothing else: the place, the day, the time of day and who came are already known.
    func rate(_ o: Outing, _ r: Rating) {
        let store = Store.shared
        // Rated twice (a second tap, or the form saved it first): one visit is enough.
        guard !store.visits.contains(where: { $0.outingId == o.id }) else { joined(o.id); return }
        // Friends by the name you know them by, as the form saves them.
        let names = o.people.map { m in store.friends.first { $0.id == m.id }?.name ?? m.name } + o.guestNames
        let place = o.place.place
        var v = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: o.visitDate,
                      moment: o.moment.flatMap { $0.isEmpty ? nil : $0 } ?? place.experience.moment(at: o.visitDate),
                      rating: r, rank: nil, vibes: [], answers: [:], note: "", with: names, outingId: o.id, withIds: o.people.map(\.id))
        v.openTable = true   // the page they rate it on says so
        _ = store.log(v, rankPosition: nil)
        joined(o.id)
    }

    private func take(_ questions: Lossy<WhoQuestion>?) {
        who = (questions?.items ?? []).filter { !whoSent.contains($0.id) }
        FirstName.meet(who.map(\.person))
    }

    /// Yes: they take that name's place on your visit, with its part of the bill, and are asked if they were there.
    /// No: it isn't asked again. Said on another phone meanwhile, that answer stands.
    func answer(_ q: WhoQuestion, _ yes: Bool) async {
        who.removeAll { $0 == q }
        guard !AppConfig.demo else { return }
        struct B: Encodable { let clientKey: String, name: String, personId: String, yes: Bool }
        struct R: Decodable { let outing: Outing?; let who: Lossy<WhoQuestion>? }
        whoSent.insert(q.id)
        let store = Store.shared, account = store.owner
        await store.saving {
            let (status, data) = try await API.sendReading("POST", "/outings/who", body: B(clientKey: q.clientKey, name: q.name, personId: q.person.id, yes: yes))
            guard store.owner == account else { return }
            guard (200..<300).contains(status) || status == 409 else { throw APIError.offline }
            self.whoSent.remove(q.id)
            guard let r = try? JSONDecoder.api.decode(R.self, from: data) else { return }
            self.take(r.who)
            guard let o = r.outing else { return }
            self.byId[o.id] = o
            store.nowShared(q.clientKey, o)
            store.banner = String(localized: "\(q.who) will be asked if they were there.")
        }
    }

    /// You were there but don't want to rate it: it stops waiting on you. Your yes stands.
    func skip(_ id: String) {
        skipped.insert(mine(id))
        UserDefaults.standard.set(Array(skipped), forKey: "outing.invites.skipped")
        invites.removeAll { $0.id == id }
    }

    /// "Wasn't me": the tag goes, and nobody can tag you on this one again.
    func decline(_ id: String) async {
        invites.removeAll { $0.id == id }
        byId[id] = nil
        if AppConfig.demo { return }
        await Store.shared.saving {
            let status = try await API.send("POST", "/outings/\(id)/decline")
            if status >= 500 || status == 429 { throw APIError.offline }
        }
    }

    /// You added your rating (or linked your own visit): it's yours now, no longer waiting.
    func joined(_ id: String) {
        invites.removeAll { $0.id == id }
        byId[id] = nil
        guard !AppConfig.demo else { return }
        // Once yours is sent, the page and the feed have the two of you on it.
        Task { @MainActor in
            let store = Store.shared
            for _ in 0..<16 {
                guard let v = store.visits.first(where: { $0.outingId == id }) else { return }
                if !store.visitWaiting(v.id) { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
            _ = await get(id)
            await store.pullFriends()
        }
    }

    func forget(_ id: String) { byId[id] = nil }

    /// The server's own sentence from an error answer, written for people.
    private static func message(_ data: Data, or fallback: String) -> String {
        struct E: Decodable { let error: String? }
        return (try? JSONDecoder().decode(E.self, from: data))?.error.map(loc) ?? fallback
    }

    /// A link that puts someone who isn't one of your friends yet on the visit, on Chili already or not. It can be made
    /// before the visit is saved: it waits, and joins it then. Returns the message to send, or why not.
    func guestLink(visitID: String, name: String, place: String) async -> (text: String?, url: URL?, error: String?) {
        if AppConfig.demo {
            let url = URL(string: "https://server-production-86e3bd3e.up.railway.app/o/demoGuestLink0001")
            return ("I logged this with you on Chili. Add your own rating here: \(url?.absoluteString ?? "")", url, nil)
        }
        struct B: Encodable { struct P: Encodable { let name: String }; let name: String; let place: P }
        struct R: Decodable { let text: String; let url: String; struct O: Decodable { let id: String; let bill: OutingBill? }; let outing: O? }
        guard let (status, data) = try? await API.sendReading("POST", "/outings/by-visit/\(visitID)/guest-link", body: B(name: name, place: .init(name: place))) else {
            return (nil, nil, String(localized: "Couldn't make the link. Check your connection and try again."))
        }
        guard (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data) else {
            return (nil, nil, Self.message(data, or: String(localized: "Couldn't make the link. Try again in a moment.")))
        }
        if let o = r.outing {
            forget(o.id)
            if let i = Store.shared.visits.firstIndex(where: { $0.id == visitID }), Store.shared.visits[i].outingId == nil {
                Store.shared.link(visitID, toOuting: o.id)
                // Shared by this link, and until now the split was only on this phone: it goes along.
                if o.bill == nil, Store.shared.visits[i].bill != nil { Store.shared.shareOuting(visitID) }
            }
        }
        return (r.text, URL(string: r.url), nil)
    }

    /// The guest link in a message or on the clipboard: https://…/o/TOKEN.
    nonisolated static func guestLink(in text: String) -> URL? {
        text.range(of: #"https?://[^\s/]+/o/[A-Za-z0-9_-]{16}(?![A-Za-z0-9_-])"#, options: .regularExpression).flatMap { URL(string: String(text[$0])) }
    }

    /// A guest link opened in Chili, signed in: you're friends with whoever sent it and tagged on the visit.
    /// Returns the shared visit to open, or the server's sentence for why not.
    /// `unsent`: no signal, so the link is still good and goes up again later.
    func claim(_ token: String) async -> (outingId: String?, error: String?, unsent: Bool) {
        if AppConfig.demo { loadDemo(); return ("demo-invite", nil, false) }
        struct R: Decodable { struct O: Decodable { let id: String }; let outing: O }
        struct Early: Decodable { let pending: Bool; let friend: Friend }
        guard let (status, data) = try? await API.sendReading("POST", "/outings/claim/\(token)") else {
            return (nil, String(localized: "Couldn't open the invite. Check your connection and try again."), true)
        }
        if status >= 500 || status == 429 { return (nil, String(localized: "Couldn't open the invite. Check your connection and try again."), true) }
        // Opened before they'd saved the visit: friends already, and it turns up here by itself.
        if let e = try? JSONDecoder.api.decode(Early.self, from: data), e.pending {
            await Store.shared.pullFriends()
            let first = FirstName.of(e.friend.name)
            Store.shared.banner = String(localized: "You and \(first) are friends now. Their visit shows up here once they've saved it.")
            return (nil, nil, false)
        }
        guard (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data) else {
            return (nil, Self.message(data, or: String(localized: "Couldn't open that invite.")), false)
        }
        byId[r.outing.id] = nil
        await load()
        return (r.outing.id, nil, false)
    }

    private func loadDemo() {
        guard byId.isEmpty, !Launch.early else { return }
        let dec = JSONDecoder.api
        let day = ISO8601DateFormatter().string(from: Calendar.current.date(byAdding: .day, value: -1, to: .now)!)
        let two = ISO8601DateFormatter().string(from: Calendar.current.date(byAdding: .day, value: -2, to: .now)!)
        func place(_ id: String) -> String {
            let p = DemoSpots.place(id)
            // A name with the tallest and deepest Arabic letters in it, to see that it keeps to its line.
            let name = Launch.has("-arabicName") ? "محمخة شاي" : p.name
            return """
            {"key":"\(p.id)","name":"\(name)","experience":"\(p.experience.rawValue)","cuisine":"\(p.cuisine)","area":"\(p.area)","city":"\(p.city)","country":"\(p.country)","lat":\(p.lat),"lng":\(p.lng)}
            """
        }
        let invite = """
        {"id":"demo-invite","place":\(place("burnt-ends")),
         "visitDate":"\(day)","moment":"Dinner","guests":["Sam"],"you":{"status":"invited"},
         "invitedBy":{"id":"f-arjun","name":"Arjun"},
         "people":[{"id":"f-arjun","name":"Arjun","status":"joined"},{"id":"f-mei","name":"Mei","status":"invited"}],
         \(Launch.has("-inviteBill") ? "\"bill\":{\"currency\":\"\(DemoSpots.money)\",\"total\":90,\"mode\":\"even\",\"parts\":[{\"userId\":\"me\"},{\"userId\":\"f-arjun\"}]},\"yourShare\":45,\"paidBy\":\"u:f-arjun\"," : "")
         "yourMatch":null,"edited":null}
        """
        let shared = """
        {"id":"demo-outing","place":\(place("cicheti")),
         "visitDate":"\(two)","moment":"Dinner","guests":["Sam"],"you":{"status":"joined","clientKey":"demo-cicheti-2"},
         "invitedBy":null,
         "people":[{"id":"f-priya","name":"Priya","status":"joined","visitId":"fv-priya","verdict":5,"dishes":[{"name":"Burrata","qty":1},{"name":"Negroni","qty":2}],"note":"Ask for the table by the window."},
                   {"id":"f-arjun","name":"Arjun","status":"joined","visitId":"fv-arjun","verdict":4}],
         "media":[],
         "bill":{"currency":"\(DemoSpots.money)","total":186,"mode":"percent","parts":[{"userId":"me","value":40},{"userId":"f-priya","value":30},{"userId":"f-arjun","value":30}]},
         "shares":[{"userId":"me","amount":74.4},{"userId":"f-priya","amount":55.8},{"userId":"f-arjun","amount":55.8}],
         "yourShare":74.4,
         "edited":{"by":{"id":"f-priya","name":"Priya"},"at":"\(day)","what":["date"]}}
        """
        if let i = try? dec.decode(Outing.self, from: Data(invite.utf8)) { invites = [i]; byId[i.id] = i }
        if let o = try? dec.decode(Outing.self, from: Data(shared.utf8)) { byId[o.id] = o }
    }
}

// MARK: - The invite

/// "Priya added you at Bar Cicheti": were you there? Yes or no first. After a yes the five verdicts, and the full form for
/// photos, dishes and notes. If you'd logged it yourself already, a yes joins the two and that's it.
struct OutingInviteSheet: View {
    let outingId: String
    @EnvironmentObject var store: Store
    @ObservedObject private var outings = OutingStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var outing: Outing?
    @State private var loaded = false
    @State private var saidYes = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var picked: Rating?
    /// In the largest text the answers stay at the bottom, and the sheet is as tall as what's in it.
    @State private var words: CGFloat = 0
    @State private var answers: CGFloat = 0
    /// The shared visit whose full form is open. Held here, so the form always saves to the visit it was opened for.
    @State private var form: OutingRef?

    /// "Priya paid the bill. Your part is S$45.00."
    @State private var owed: String?
    private static func owed(_ o: Outing) -> String? {
        guard let bill = o.bill, let part = o.yourShare, part > 0 else { return nil }
        let mine = Money.exact(bill.currency, part, country: o.place.country ?? "")
        guard let by = o.paidBy, by != TabKey.me else { return String(localized: "Your part of the bill is \(mine).") }
        let who = o.people.first { TabKey.of(userId: $0.id, name: nil) == by }?.first ?? o.guestNames.first { TabKey.of(userId: nil, name: $0) == by }
        return who.map { String(localized: "\($0) paid the bill. Your part is \(mine).") } ?? String(localized: "Your part of the bill is \(mine).")
    }

    /// Never the one before it: the sheet can be handed another visit while it's open.
    private var current: Outing? { outings.byId[outingId] ?? (outing?.id == outingId ? outing : nil) }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let o = current {
                    content(o).frame(maxWidth: .infinity, alignment: .leading).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
                } else if loaded {
                    Text("That shared visit isn't there any more.")
                        .font(Typo.body).foregroundStyle(Ember.ink2)
                        .frame(maxWidth: .infinity).padding(.top, 48)
                } else {
                    // A steady stand-in while the shared visit loads: no spinner.
                    VStack(alignment: .leading, spacing: 16) {
                        Corner.shape(Corner.hero).fill(Ember.wash).frame(height: 260)
                        PlaceholderLines(lines: 3)
                    }
                    .padding(Theme.margin)
                    .accessibilityElement()
                    .accessibilityLabel("Loading")
                }
            }
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if typeSize.isAccessibilitySize, let o = current, asking(o) {
                    buttons(o).padding(.horizontal, Theme.margin).padding(.vertical, 12)
                        .frame(maxWidth: .infinity).background(Theme.ground)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { answers = $0 }
                }
            }
            .navigationTitle("Added by a friend")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sheet(item: $form) { ref in
                if let o = outings.byId[ref.id] ?? outing {
                    LogVisitView(place: o.place.place, joining: o).environmentObject(store)
                        // Saved your rating: it's in your Passport now, so this is done too.
                        .onDisappear {
                            if store.visits.contains(where: { $0.outingId == ref.id }) { outings.joined(ref.id); dismiss() }
                        }
                }
            }
        }
        .presentationBackground(Theme.ground)
        // As tall as what it's asking, so the answer is never followed by an empty half screen.
        .presentationDetents([typeSize.isAccessibilitySize ? largeText : current?.media?.isEmpty == false || current?.people.contains { $0.rating != nil } == true ? .large : saidYes || current?.accepted == true ? (typeSize > .large || UIScreen.main.bounds.height < 750 ? .large : .fraction(0.9)) : .custom(AskHeight.self)])   // design-ok: a sheet height, not a font
        // A server from before 2 January sends the bill only with the yes.
        .task(id: saidYes || current?.accepted == true) {
            guard let o = current, o.invited, saidYes || o.accepted, let now = await outings.afterYes(outingId), !Task.isCancelled else { return }
            withAnimation(Weight.fade) { owed = Self.owed(now) }
        }
        .task(id: outingId) {
            outing = nil; loaded = false; saidYes = false; picked = nil; owed = nil
            let o = await outings.get(outingId)
            guard !Task.isCancelled else { return }
            outing = o
            loaded = true
        }
    }

    /// Still "Were you there?".
    private func asking(_ o: Outing) -> Bool { !(!o.invited && picked == nil) && !(saidYes || o.accepted) }

    private var largeText: PresentationDetent {
        guard let o = current, asking(o), words > 0, answers > 0 else { return .large }
        return .height(words + answers + 64)   // the bar with Close above them
    }

    @ViewBuilder private func content(_ o: Outing) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            PlaceHero(place: o.place.place, title: o.place.name, subtitle: when(o), height: typeSize.isAccessibilitySize ? 180 : 260) {
                if !o.faces.isEmpty { PeopleFaces(people: o.faces, size: 36) }
            }
            .background(Theme.card)   // not on a plate here, so it brings its own ground
            .clipShape(Corner.shape(Corner.hero))
            // Not for the moment it takes to close after you've picked.
            if !o.invited, picked == nil {
                Text("It's in your Passport already.").font(Typo.body).foregroundStyle(Ember.ink2)
                #if !APPCLIP
                if let v = store.visits.first(where: { $0.outingId == o.id }) {
                    Button("Open the visit") {
                        // Its page opens over the app, so this has to be gone first.
                        NextSheet.once {
                            AppRouter.shared.ownVisitToOpen = v.id
                            Trips.shared.showPlace = v.place
                        }
                        dismiss()
                    }
                    .buttonStyle(QuietButtonStyle())
                }
                #endif
            } else if saidYes || o.accepted {
                rate(o).transition(.opacity)
            } else {
                ask(o).transition(.opacity)
            }
        }
        .animation(Weight.settle, value: saidYes || o.accepted)
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
    }

    @ViewBuilder private func ask(_ o: Outing) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Were you there?").typo(.title).foregroundStyle(Ember.ink)
            Text(o.names.count > 1 ? String(localized: "\(o.inviterName) added you, with \(others(o)).") : String(localized: "\(o.inviterName) added you."))
                .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        if !typeSize.isAccessibilitySize { buttons(o) }
        everything(o)
    }

    private func buttons(_ o: Outing) -> some View {
        HStack(spacing: 12) {
            Button("Wasn't me") {
                Task { await outings.decline(o.id); dismiss() }
            }
            .buttonStyle(.quiet)
            Button("I was there") { yes(o) }.buttonStyle(.ember)
        }
    }

    @ViewBuilder private func rate(_ o: Outing) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("How was it?").typo(.title).foregroundStyle(Ember.ink)
                if let said = o.youSaid {
                    Text("You said \(said.word) on the web. Tap it to keep it, or change your mind.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
            VerdictButtons(picked: picked, said: o.youSaid) { r in
                picked = r
                Haptics.verdictSaved()
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(420))
                    outings.rate(o, r)
                    store.banner = String(localized: "\(o.place.name): \(r.word). Add photos and dishes any time.")
                    dismiss()
                }
            }
            Text("Tap one and it's saved. You can add photos and dishes after.")
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        VStack(spacing: 4) {
            Button("Add photos, dishes and the bill") { form = OutingRef(id: o.id) }.buttonStyle(.quiet)
            Button("Ask me later") { dismiss() }
                .font(Typo.headline).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 48).buttonStyle(.pressable)
        }
        .disabled(picked != nil)
        Text("Everyone on this visit sees all of it: ratings, photos, what you ordered, notes and the bill.")
            .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        everything(o)
    }

    /// Everything the others have added, as soon as they have, answered or not (Boss, 1 Jan 2027): your part of the bill,
    /// what each of them thought and had, and the photos.
    @ViewBuilder private func everything(_ o: Outing) -> some View {
        if let owed = owed ?? Self.owed(o) {
            Text(owed).font(Typo.headline).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("invite.owed")
        }
        let said = o.people.filter { $0.joined && ($0.rating != nil || $0.had != nil || $0.wrote != nil) }
        if !said.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(said) { m in
                    HStack(alignment: .top, spacing: 12) {
                        Avatar(friend: m.friend, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.first).font(Typo.headline).foregroundStyle(Ember.ink)
                            MemberSaid(member: m)
                        }
                        Spacer(minLength: 8)
                        if let r = m.rating { RatingMark(rating: r, size: 26) }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(m.saidAloud)
                }
            }
            .accessibilityIdentifier("invite.said")
        }
        TablePhotos(outing: o)
    }

    private func yes(_ o: Outing) {
        WaitingAnswers.shared.keep("invite|" + o.id)
        switch outings.accept(o) {
        // Joined up with the visit you'd logged yourself: nothing left to do here.
        case .linked: dismiss()
        case .rate: saidYes = true
        }
    }

    /// Everyone on it besides whoever added you.
    private func others(_ o: Outing) -> String { Outing.list(o.names.filter { $0 != o.inviterName }) }

    private func when(_ o: Outing) -> String {
        let d = o.visitDate.dayWords
        return [d, o.moment.map(loc)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
    }
}

struct OutingRef: Identifiable, Equatable { let id: String }

/// Tall enough for "Were you there?" and both its answers without scrolling, on the smallest iPhone too.
private struct AskHeight: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        min(context.maxDetentValue, max(context.maxDetentValue * 0.68, context.dynamicTypeSize > .large ? 640 : 590))
    }
}

/// One person's verdict on a shared visit.
struct TableTake: Identifiable {
    let friend: Friend
    let name: String
    let rating: Rating?
    var isMe = false
    var id: String { friend.id }

    /// "You both said Would go back." / "Split decision." Nothing until you and somebody else have rated.
    static func agreement(_ all: [TableTake]) -> String? {
        let rated = all.compactMap(\.rating)
        guard rated.count >= 2, let first = rated.first, all.contains(where: { $0.isMe && $0.rating != nil }) else { return nil }
        if rated.allSatisfy({ $0 == first }) { return rated.count == 2 ? String(localized: "You both said \(first.word).") : String(localized: "You all said \(first.word).") }
        return String(localized: "You rated it differently.")
    }
}

/// The table's verdicts side by side.
struct TakeGrid: View {
    let takes: [TableTake]
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: 12) { ForEach(takes) { card($0) } }
    }

    private func card(_ t: TableTake) -> some View {
        let waiting = t.isMe ? String(localized: "You haven't rated it") : String(localized: "Hasn't rated it yet")
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Avatar(friend: t.friend, size: 26)
                Text(t.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if let r = t.rating {
                RatingMark(rating: r, size: 30)
                Text(r.word).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(waiting).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 138, alignment: .topLeading)
        .background(Ember.wash, in: RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(t.name): \(t.rating?.word ?? String(localized: "not rated yet"))")
    }
}

/// What the full logging card opens on.
enum FullCard: Identifiable {
    case joining(Outing), editing(Visit), logging(Place, Date?)
    var id: String {
        switch self { case .joining(let o): "joining-" + o.id; case .editing(let v): "editing-" + v.id; case .logging(let p, _): "logging-" + p.id }
    }
}

/// Shared-visit tags that have already opened by themselves, so each one does it only once.
enum OutingInviteNudge {
    private static let key = "outing.invites.opened"
    private static var seen: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }

    /// The newest tag from the last week that hasn't opened yet. Older ones (past visits linked after the update)
    /// wait quietly in Waiting on you.
    @MainActor static func next(_ invites: [Outing]) -> Outing? {
        let done = Set(seen)
        let weekAgo = Date.now.addingTimeInterval(-7 * 86400)
        return invites.filter { !done.contains($0.id) && !$0.accepted && $0.visitDate > weekAgo }.max { $0.visitDate < $1.visitDate }
    }

    static func opened(_ id: String) {
        UserDefaults.standard.set(Array((seen + [id]).suffix(200)), forKey: key)
    }

    /// Already said, in the app or by a notification.
    static func wasOpened(_ id: String) -> Bool { seen.contains(id) }
}

// MARK: - Who came, on a visit's card

/// Overlapping faces: up to three, then "+2" for the rest.
struct PeopleFaces: View {
    let people: [Friend]
    var size: CGFloat = 26
    /// The gap between faces: the page's colour on a page, white over a photo.
    var ring: Color = .white
    private static let most = 3
    var body: some View {
        HStack(spacing: -size * 0.3) {
            ForEach(people.prefix(Self.most), id: \.id) { f in
                Avatar(friend: f, size: size).overlay(Circle().strokeBorder(ring, lineWidth: 1.5))
            }
            if people.count > Self.most {
                // Solid, so the number reads over any photo.
                Text("+\(people.count - Self.most)").font(.system(size: size * 0.4, weight: .bold)).monospacedDigit()
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: size, height: size)
                    .background(Theme.inkOnLight, in: Circle())
                    .overlay(Circle().strokeBorder(ring, lineWidth: 1.5))
            }
        }
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("With \(Outing.list(people.map(\.name)))")
    }
}

/// The people you were with, in the corner of a visit's card. Nothing at all when it was just you.
struct VisitFaces: View {
    let visit: Visit
    var size: CGFloat = 26
    var ring: Color = .white
    @ObservedObject private var store = Store.shared
    @ObservedObject private var outings = OutingStore.shared
    var body: some View {
        let people = store.companyFaces(visit, on: visit.outingId.flatMap { outings.byId[$0] })
        if !people.isEmpty { PeopleFaces(people: people, size: size, ring: ring) }
    }
}

extension Store {
    /// Everyone on a visit but you, once each, with their photo when we have it. A shared visit can have people your
    /// own copy doesn't name yet (a friend tagged them later), so those come from the shared visit.
    func companyFaces(_ v: Visit, on outing: Outing?) -> [Friend] {
        let members = outing?.people ?? []
        var out: [Friend] = []
        func add(_ f: Friend) { if !out.contains(where: { $0.id == f.id }) { out.append(f) } }
        for c in company(v) {
            if c.key.hasPrefix("u:"), let f = friends.first(where: { "u:" + $0.id == c.key }) { add(f) }
            else if let m = members.first(where: { $0.answers(to: c.name) }) { add(m.friend) }
            else { add(Friend(id: "contact-" + c.name, name: c.name)) }
        }
        for m in members { add(m.friend) }
        // A guest a friend added. Not while yours is on its way up: you may have just taken them off.
        // Somebody who has left the shared visit since is still who you went with.
        if let o = outing, !v.isJustMe, !sharedPartWaiting(v.id) {
            for g in o.guestNames where !out.contains(where: { $0.name.caseInsensitiveCompare(g) == .orderedSame }) {
                add(friend(named: g) ?? Friend(id: "contact-" + g, name: g))
            }
        }
        return out
    }
}

// MARK: - Together, on a shared visit

/// On your visit to a shared one: who came and how they rated it, everyone's photos, and the split.
struct TogetherSection: View {
    let visit: Visit
    @EnvironmentObject var store: Store
    @ObservedObject private var outings = OutingStore.shared

    private var outing: Outing? { visit.outingId.flatMap { outings.byId[$0] } }

    var body: some View {
        // A stack, not a Group: an empty Group has nothing for the loading task to hang on.
        VStack(alignment: .leading, spacing: 0) {
            // Everyone else has deleted theirs: nobody to show, so no heading over nothing.
            if let o = outing, !o.people.isEmpty || !o.guestNames.isEmpty || !(o.media ?? []).isEmpty || o.bill != nil {
                VStack(alignment: .leading, spacing: 32) {
                    if !o.people.isEmpty || !o.guestNames.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Together").typo(.group).foregroundStyle(Ember.ink)
                                .accessibilityAddTraits(.isHeader)
                            people(o)
                        }
                    }
                    TablePhotos(outing: o)
                    if let bill = o.bill { split(o, bill) }
                }
                .transition(.opacity)
            }
        }
        .task(id: visit.outingId) {
            if let id = visit.outingId { await AskAgain.until { await outings.get(id) != nil } }
        }
    }

    private func people(_ o: Outing) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(o.people.enumerated()), id: \.element.id) { i, m in
                // The name opens the person, the verdict what they said about it.
                HStack(spacing: 0) {
                  NavigationLink(value: Route.friend(store.friends.first { $0.id == m.id } ?? m.friend)) {
                    HStack(spacing: 12) {
                        Avatar(friend: m.friend, size: 40)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(m.first).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            if m.joined, m.rating != nil { MemberSaid(member: m) }
                            else { Text("Hasn't rated it yet").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 8)
                    }
                    .padding(.leading, 16).padding(.vertical, 12)
                    .contentShape(Rectangle())
                  }
                  .buttonStyle(.row)
                  .accessibilityLabel(m.joined ? Text([m.first, m.had.map { String(localized: "Had \($0)") }, m.wrote].compactMap { $0 }.joined(separator: ". ")) : Text("\(m.first) hasn't rated it yet"))
                  .accessibilityHint("Opens their page")
                  if m.joined, let vid = m.visitId {
                    NavigationLink(value: Route.friendVisit(FriendVisit(id: vid, friend: m.friend, place: o.place.place, visitDate: o.visitDate, createdAt: o.visitDate,
                                                                        rating: m.rating ?? .solid, note: ""))) {
                        HStack(spacing: 8) {
                            if let r = m.rating { RatingMark(rating: r, size: 26) }
                            EmberChevron()
                        }
                        .padding(.horizontal, 16).frame(minHeight: 64)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("\(m.first): \(m.rating?.word ?? String(localized: "rated")). See their visit")
                  }
                }
                if i < o.people.count - 1 { Hairline().padding(.horizontal, 16) }
            }
            ForEach(o.guestNames, id: \.self) { g in
                if !o.people.isEmpty || g != o.guestNames.first { Hairline().padding(.horizontal, 16) }
                // The mark goes first, then the button moves underneath: the name and what's said about it are never squeezed.
                ViewThatFits(in: .horizontal) {
                    guestRow(g, o, mark: true)
                    guestRow(g, o, mark: false)
                    guestRow(g, o, mark: true, under: true)
                }
            }
        }
        .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
    }

    private func guestRow(_ g: String, _ o: Outing, mark: Bool, under: Bool = false) -> some View {
        // Typed as a name by somebody else, and a friend of yours: not a stranger to send a link to.
        let known = store.friend(named: g)
        return VStack(alignment: .leading, spacing: 12) {
          HStack(spacing: 12) {
            if let known { Avatar(friend: known, size: 40) } else {
                Text(String(g.prefix(1)).uppercased()).font(.system(.headline)).foregroundStyle(Ember.ink2)
                    .frame(width: 40, height: 40).background(Ember.ink.opacity(0.07), in: Circle())
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(g).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                // Rated it on the web page their link opens: that says more than who they aren't.
                Text(o.rating(ofGuest: g)?.word ?? (known == nil ? String(localized: "Not in your friends yet") : String(localized: "Hasn't rated it yet"))).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            Spacer()
            if mark, let r = o.rating(ofGuest: g) { RatingMark(rating: r, size: 26) }
            if known == nil, !under { GuestLinkButton(visitID: visit.id, name: g, place: visit.place.name) }
          }
          if known == nil, under { GuestLinkButton(visitID: visit.id, name: g, place: visit.place.name, wide: true) }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private func split(_ o: Outing, _ bill: OutingBill) -> some View { OutingBillCard(outing: o, bill: bill) }
}

/// What one person on a shared visit thought, had and wrote.
struct MemberSaid: View {
    let member: Outing.Member
    var body: some View {
        if let r = member.rating { Text(r.word).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
        if let h = member.had { Text("Had \(h)").font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(3).fixedSize(horizontal: false, vertical: true) }
        if let w = member.wrote { Text("“\(w)”").font(.system(.subheadline)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true) }
    }
}
extension Outing.Member {
    /// The same for VoiceOver: "Ana: Obsessed. Had Burrata. Sit by the window"
    var saidAloud: String { [rating.map { "\(first): \($0.word)" } ?? first, had.map { String(localized: "Had \($0)") }, wrote].compactMap { $0 }.joined(separator: ". ") }
}

/// Everyone's photos from a shared visit, in one row: yours and theirs.
struct TablePhotos: View {
    let outing: Outing
    @EnvironmentObject var store: Store
    @State private var opening: Int?
    @State private var reporting: Outing.Media?

    var body: some View {
        if !(outing.media ?? []).isEmpty {
            photos(outing)
                .fullScreenCover(item: Binding(get: { opening.map(Opening.init) }, set: { opening = $0?.index })) { o in
                    MediaViewer(items: media(outing), start: o.index)
                }
                .confirmationDialog("Report this photo?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
                    Button("Shows me without my permission") { report(ReportReason.showsMe) }
                    Button("Report", role: .destructive) { report("inappropriate") }
                }
                .sensoryFeedback(.selection, trigger: opening)
        }
    }

    private func report(_ reason: String) {
        let o = outing
        if let m = reporting, let who = o.people.first(where: { $0.id == m.userId }), let vid = who.visitId {
            let fv = FriendVisit(id: vid, friend: who.friend, place: o.place.place, visitDate: o.visitDate, createdAt: o.visitDate,
                                 rating: who.rating ?? .solid, note: "")
            Task { await store.report(visit: fv, user: nil, reason: reason) }
        }
    }

    private struct Opening: Identifiable { let index: Int; var id: Int { index } }

    private func media(_ o: Outing) -> [MediaItem] {
        (o.media ?? []).compactMap(MediaItem.of)
    }

    private func photos(_ o: Outing) -> some View {
        let items = media(o)
        let all = o.media ?? []
        return VStack(alignment: .leading, spacing: 12) {
            Text("Everyone's photos").typo(.group).foregroundStyle(Ember.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 12) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        let m = all.first { $0.id == item.id }
                        let who = m?.mine == true ? String(localized: "You") : (o.people.first { $0.id == m?.userId }?.first ?? "")
                        let film = item.kind == .video
                        let said: String = m?.mine == true ? (film ? String(localized: "Your video") : String(localized: "Your photo"))
                            : who.isEmpty ? String(localized: "Photo") : film ? String(localized: "\(who)'s video") : String(localized: "\(who)'s photo")
                        Button { opening = i } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                Color.clear.frame(width: 120, height: 150)
                                    .overlay { MediaPicture(item: item, maxSide: 600) }
                                    .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        if item.kind == .video {
                                            Image(systemName: "play.fill").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.white)
                                                .frame(width: 26, height: 26).background(.black.opacity(0.45), in: Circle()).padding(8)
                                        }
                                    }
                                Text(who).font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ink2)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            MenuItems {
                                if m?.mine != true, let m {
                                    Button("Report", systemImage: "flag") { reporting = m }
                                }
                            }
                        }
                        .accessibilityLabel(said)
                    }
                }
            }
        }
    }
}

/// The bill on a shared visit: the total, how it was split, and everyone's part (yours in bold).
struct OutingBillCard: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let outing: Outing
    let bill: OutingBill
    @ObservedObject private var outings = OutingStore.shared
    /// As it is now: a tick shows before the page around it has loaded again.
    private var now: Outing { outings.byId[outing.id] ?? outing }
    var body: some View { split(now, now.bill ?? bill) }

    /// Anyone not named is saved as "Someone else" or "Someone else 2", in English: translated as it's drawn.
    static func shown(_ name: String) -> String {
        if name == "You" || name == "Someone else" { return loc(name) }
        if name.hasPrefix("Someone else "), let n = Int(name.dropFirst(13)) { return String(localized: "Someone else \(n)") }
        return name
    }

    private func split(_ o: Outing, _ bill: OutingBill) -> some View {
        let me = Session.shared.user?.id
        let rows: [(String, Double, String)] = (o.shares ?? []).map { s in
            let who = s.userId == me || (AppConfig.demo && s.userId == "me") ? String(localized: "You") : o.seat(s)
            return (who, s.amount, TabKey.of(userId: s.userId, name: s.name))
        }
        return VStack(alignment: .leading, spacing: 12) {
            let head = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
            head {
                Text("The bill").typo(.group).foregroundStyle(Ember.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Text(Money.exact(bill.currency, bill.total, country: o.place.country ?? "") + (rows.count == 1 ? "" : ", ") + (rows.count == 1 ? "" : bill.mode == .even ? String(localized: "split evenly")
                     : bill.mode == .percent ? String(localized: "split by share") : String(localized: "split by amount")))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    let mine = r.0 == String(localized: "You")
                    let who = Text(r.0).font(.system(.body, weight: mine ? .semibold : .regular)).foregroundStyle(Ember.ink)
                    let part = Text(Money.exact(bill.currency, r.1, country: o.place.country ?? ""))
                        .font(.system(.body, weight: mine ? .semibold : .regular).monospacedDigit()).foregroundStyle(Ember.ink).lineLimit(1)
                    // An amount never breaks in two: when both don't fit on a line, it goes under the name.
                    let line = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
                    line {
                        VStack(alignment: .leading, spacing: 4) {
                            ViewThatFits(in: .horizontal) {
                                HStack { who.lineLimit(1); Spacer(minLength: 8); part }
                                VStack(alignment: .leading, spacing: 4) { who; part.minimumScaleFactor(0.6) }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let t = Self.state(o, r.2) { Text(t).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
                        }
                        #if !APPCLIP
                        if let by = o.paidBy, by != r.2, r.1 > 0 { PaidTick(outing: o, key: r.2, name: r.0) }
                        #endif
                    }
                    .padding(.horizontal, 16).padding(.vertical, o.paidBy == nil || o.paidBy == r.2 || r.1 <= 0 ? 12 : Self.state(o, r.2) == nil ? 4 : 8).frame(minHeight: 48)
                    if i < rows.count - 1 { Hairline().padding(.horizontal, 16) }
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            #if !APPCLIP
            if rows.count > 1 { BillTabRows(outing: o) }
            #endif
        }
    }

    /// Under a name: how their share stands, once somebody's down as paying.
    private static func state(_ o: Outing, _ key: String) -> String? {
        guard let by = o.paidBy else { return nil }
        if by == key { return String(localized: "Paid the bill") }
        // Whoever can change it has "Paid" on the button beside it.
        if o.paid?.contains(key) == true { return by == TabKey.me || by.hasPrefix("n:") ? nil : String(localized: "Paid back") }
        guard o.claimed?.contains(key) == true else { return nil }
        return key == TabKey.me ? String(localized: "You've said you've paid") : String(localized: "Says it's paid")
    }
}

// MARK: - Splitting the bill

/// Under "Whole table": evenly, by percentage or by amount, a row per person, and whether it adds up.
struct BillSplitEditor: View {
    struct Person: Identifiable, Hashable, Codable {
        let id: String        // "me", "u:<friend id>", "n:<name>" or "x:<n>" for someone not named
        let label: String
        /// Named, but not one of your friends (they may well be on Chili): offered a link to the visit.
        var stranger = false
    }
    let people: [Person]
    let currency: String
    /// The spot's, which settles what "¥" means.
    let country: String
    let total: Double?
    let mode: OutingBill.Mode
    let values: [String: String]
    var problem: String?
    /// The visit a link for someone who isn't a friend yet leads to. Nil when it's just for you.
    var invite: GuestInvite?
    var onMode: (OutingBill.Mode) -> Void
    var onEdit: (_ person: String, _ share: String) -> Void
    /// Done typing: every share is written the same way.
    var onDone: () -> Void
    /// A name for someone who didn't have one.
    var onName: (_ person: String, _ name: String) -> Void
    var onAdd: () -> Void
    @State private var taps = 0
    /// Names being typed for people who don't have one yet. The form holds them, so saving mid-word still counts them.
    @Binding var names: [String: String]
    /// Told when the line saying whether it adds up comes on and off the screen.
    var onSeen: (Bool) -> Void = { _ in }
    @FocusState private var naming: String?
    @FocusState private var typing: String?
    /// Goes up with every figure typed into a share.
    @State private var keyed = 0
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Room for "100.00" and more, growing with the text: at a fixed width large text read "3…".
    @ScaledMetric(relativeTo: .body) private var box: CGFloat = 84
    /// As wide as the longest share asks for ("1,250,000" in rupiah), the same on every line so the figures stay in one column.
    private var wide: CGFloat { box * min(1.75, max(1, CGFloat(people.map { (values[$0.id] ?? "").count }.max() ?? 0) / 8)) }

    /// In the largest text each thing gets a line of its own.
    private func line(_ spacing: CGFloat) -> AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: spacing))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            line(8).callAsFunction {
                ForEach(OutingBill.Mode.allCases, id: \.self) { m in
                    Button {
                        taps += 1
                        if m != mode { withAnimation(Weight.settle) { onMode(m) } }
                    } label: {
                        Text(m.label).font(.system(.subheadline, weight: .semibold))
                            .foregroundStyle(mode == m ? Ember.selectedText : Ember.ink)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background {
                                if mode == m { Capsule().fill(Ember.selectedFill) } else { Capsule().fill(Ember.ink.opacity(0.06)) }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(mode == m ? .isSelected : [])
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(people.enumerated()), id: \.element.id) { i, p in
                    line(12).callAsFunction {
                        who(p)
                        if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                        if mode == .even {
                            Text(even.map { i < $0.count ? Money.exact(currency, $0[i], country: country) : "" } ?? "1/\(people.count)")
                                .font(.system(.body).monospacedDigit()).foregroundStyle(Ember.ink2)
                        } else {
                            HStack(spacing: 4) {
                                if mode == .amount { Text(currency).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize() }
                                TextField(mode == .amount && Currency.digits(currency, country: country) > 0 ? "0.00" : "0", text: Binding(get: { values[p.id] ?? "" }, set: { if $0 != values[p.id] ?? "" { keyed += 1; onEdit(p.id, $0) } }))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(.body, weight: .medium).monospacedDigit())
                                    .frame(minWidth: typeSize.isAccessibilitySize ? 0 : wide, maxWidth: typeSize.isAccessibilitySize ? .infinity : wide)
                                    .focused($typing, equals: p.id)
                                    .accessibilityIdentifier("share." + p.label)
                                if mode == .percent { Text("%").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize() }
                            }
                            .padding(.horizontal, 12).frame(minHeight: 36)
                            .background(Ember.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityLabel(p.id == "me" ? String(localized: "Your share") : String(localized: "\(p.label)'s share"))
                        }
                    }
                    .padding(.horizontal, 16).padding(.vertical, typeSize.isAccessibilitySize ? 12 : 0)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    if i < people.count - 1 { Hairline().padding(.horizontal, 16) }
                }
                if people.count < 20 {
                    Hairline().padding(.horizontal, 16)
                    Button { taps += 1; withAnimation(Weight.settle) { onAdd() } } label: {
                        Label("Add someone", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.textLink)
                    .padding(.horizontal, 16)
                }
            }
            .onChange(of: naming) { old, _ in if let old { commit(old) } }
            // There's always a number in a share: what you type replaces it, never adds to it (30 typed on 50 was 5030).
            .onChange(of: typing) { old, now in
                if old != nil, old != now { onDone() }
                guard now != nil else { return }
                let was = keyed
                Task { @MainActor in
                    // Asked too early, it's the field you came from that gets selected, or none: 40.25 typed on 60.25 was
                    // 6040.25, and everybody else's share nothing. So it's asked again, until a number is typed.
                    for wait in [0, 60, 150] {
                        if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
                        guard typing == now, keyed == was else { return }
                        UIApplication.shared.sendAction(#selector(UIResponder.selectAll(_:)), to: nil, from: nil, for: nil)
                    }
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            if mode != .even {
                HStack(spacing: 8) {
                    Image(systemName: problem == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    Text(problem ?? (mode == .amount ? String(localized: "Comes to \(Money.exact(currency, total ?? 0, country: country)).") : String(localized: "Adds up to 100%")))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(problem == nil ? Ember.good : Ember.ember)
                .animation(Weight.settle, value: problem)
                .onScrollVisibilityChange(threshold: 0.9) { onSeen($0) }
                .onDisappear { onSeen(false) }
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
        .preference(key: NumberPadUp.self, value: typing != nil)
    }

    /// An even split, to the cent: the last one takes what's left over.
    private var even: [Double]? {
        total.map { OutingBill(currency: currency, total: $0, mode: .even, parts: people.map { .init(name: $0.label) })
            .amounts(digits: Currency.digits(currency, country: country)) }
    }

    /// The person's name. Someone not named yet is a field to type it in; someone who isn't a friend yet gets a link.
    @ViewBuilder private func who(_ p: Person) -> some View {
        if p.id.hasPrefix("x:") {
            TextField("Add their name", text: Binding(get: { names[p.id] ?? "" }, set: { names[p.id] = $0 }))
                .font(.system(.body)).foregroundStyle(Ember.ink)
                .textInputAutocapitalization(.words).autocorrectionDisabled()
                .submitLabel(.done)
                .focused($naming, equals: p.id)
                .onSubmit { commit(p.id) }
                .frame(minHeight: 44)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.label).font(.system(.body, weight: p.id == "me" ? .semibold : .regular)).foregroundStyle(Ember.ink)
                    .lineLimit(1)
                if p.stranger, let invite {
                    GuestLinkMenu(visitID: invite.visitID, name: p.label, place: invite.place, onMade: invite.onMade) { _ in
                        // Beside a share there isn't always room for both on a small iPhone, and it was Invite that got cut.
                        ViewThatFits(in: .horizontal) {
                            Text("Not in your friends yet").foregroundStyle(Ember.ink2) + Text(verbatim: ", ").foregroundStyle(Ember.ink2)
                                + Text("Invite").fontWeight(.semibold).foregroundStyle(Ember.link)
                            Text("Invite").fontWeight(.semibold).foregroundStyle(Ember.link)
                        }
                        .font(.system(.footnote)).lineLimit(1)
                        .frame(minHeight: 28).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Invite \(p.label)")
                }
            }
            .padding(.vertical, p.stranger ? 8 : 0)
        }
    }

    private func commit(_ id: String) {
        guard let name = names[id] else { return }
        withAnimation(Weight.settle) { onName(id, name) }
    }
}

// MARK: - Guest links: for whoever was there and isn't one of your friends yet

/// Where a link made on the log form leads: the visit being logged, saved or not.
struct GuestInvite {
    let visitID: String
    let place: String
    /// A link was made for this name: the visit has to be shared when it's saved, even with nobody tagged.
    var onMade: (String) -> Void = { _ in }
}

/// Makes someone's link, to copy or to send from the share sheet with a ready message. `label` is told while it's busy.
struct GuestLinkMenu<Label: View>: View {
    let visitID: String
    let name: String
    let place: String
    var onMade: (String) -> Void = { _ in }
    @ViewBuilder var label: (_ busy: Bool) -> Label
    @State private var busy = false

    var body: some View {
        Menu {
            MenuItems {
                Button("Copy link", systemImage: "doc.on.doc") {
                    make { text, _ in
                        UIPasteboard.general.string = text
                        Store.shared.banner = String(localized: "Invite copied. Paste it in WhatsApp or a text.")
                    }
                }
                Button("Send link", systemImage: "paperplane") {
                    make { text, url in RichShare.present(image: nil, url: url, text: text, title: String(localized: "Add your rating on Chili")) }
                }
            }
        } label: { label(busy) }
    }

    private func make(_ then: @escaping @MainActor (String, URL?) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let r = await OutingStore.shared.guestLink(visitID: visitID, name: name, place: place)
            busy = false
            if let e = r.error { Store.shared.fail(e); return }
            onMade(name)
            then(r.text ?? r.url?.absoluteString ?? "", r.url)
        }
    }
}

/// "Send link" next to a name.
struct GuestLinkButton: View {
    let visitID: String
    let name: String
    let place: String
    /// Under the name instead of beside it: as wide as the row.
    var wide = false

    var body: some View {
        GuestLinkMenu(visitID: visitID, name: name, place: place) { busy in
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small) } else { Image(systemName: "paperplane") }
                Text("Send link")
            }
            .frame(maxWidth: wide ? .infinity : nil)
        }
        .menuStyle(.button)
        .buttonStyle(QuietButtonStyle(height: 44))
        .lineLimit(1).fixedSize(horizontal: !wide, vertical: true)   // the name gives way, never the button
        .accessibilityHint("Sends \(name) a link to add their own rating")
    }
}

/// On a visit that isn't shared yet: the people you named who aren't your friends yet, each with a link to send.
struct GuestLinksSection: View {
    let visit: Visit
    @EnvironmentObject var store: Store

    private var guests: [String] {
        store.guestNames(visit.with, tagged: visit.withIds)
    }
    private func who(_ g: String) -> some View {
        HStack(spacing: 12) {
            Text(String(g.prefix(1)).uppercased()).font(.system(.headline)).foregroundStyle(Ember.ink2)
                .frame(width: 40, height: 40).background(Ember.ink.opacity(0.07), in: Circle())
            Text(g).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
        }
    }

    var body: some View {
        if visit.outingId == nil, !guests.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text("Not in your friends yet").font(.system(.headline)).foregroundStyle(Ember.ink)
                Text("Send them a link to add their own rating. They'll see your visit when they open it.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(guests.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Hairline().padding(.horizontal, 16) }
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                who(g)
                                Spacer()
                                GuestLinkButton(visitID: visit.id, name: g, place: visit.place.name)
                            }
                            VStack(alignment: .leading, spacing: 12) {
                                who(g)
                                GuestLinkButton(visitID: visit.id, name: g, place: visit.place.name, wide: true)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 12)
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            }
        }
    }
}
