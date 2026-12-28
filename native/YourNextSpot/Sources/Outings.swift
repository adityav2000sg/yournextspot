import SwiftUI

// MARK: - Shared visits
//
// Log a spot with friends and they're tagged: each gets one notification, and it goes into their Passport once they
// add their own rating. Shared by everyone who was there: the place, the day, who came, the photos and the bill.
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
            return abs(sum - 100) <= 0.5 ? nil : String(localized: "The shares come to \(Self.number(sum))%, not 100%.")
        }
        return abs(sum - total) <= 0.01 * Double(parts.count) ? nil
            : String(localized: "The shares come to \(Money.format(currency, sum)), not \(Money.format(currency, total)).")
    }

    /// What each person pays, to the cent. The last person takes the leftover cent, as on the server.
    var amounts: [Double] {
        let r = { (x: Double) in (x * 100).rounded() / 100 }
        if mode == .amount { return parts.map { r($0.value ?? 0) } }
        var each = parts.map { r(mode == .even ? total / Double(max(1, parts.count)) : total * ($0.value ?? 0) / 100) }
        if !each.isEmpty { each[each.count - 1] = r(each[each.count - 1] + total - each.reduce(0, +)) }
        return each
    }

    /// Keeps a split adding up while it's typed: the shares you've set stay, and whoever you haven't set splits what's
    /// left, so 30% for you makes it 70% for the other person. `typed` is who has been set, oldest first; when
    /// everyone has been, the one set longest ago gives way. `whole` is 100 for a percentage, or the bill's total.
    static func settle(_ ids: [String], values: [String: String], typed: [String], editing: String?, whole: Double,
                       mode: Mode) -> (values: [String: String], typed: [String]) {
        var typed = typed.filter { ids.contains($0) && $0 != editing }
        if let editing, ids.contains(editing) { typed.append(editing) }
        var free = ids.filter { !typed.contains($0) }
        if free.isEmpty, ids.count > 1, let oldest = typed.first(where: { $0 != editing }) {
            typed.removeAll { $0 == oldest }
            free = [oldest]
        }
        var out = values.filter { ids.contains($0.key) }
        guard !free.isEmpty else { return (out, typed) }
        let set = typed.reduce(0.0) { $0 + (share(out[$1]) ?? 0) }
        let rest = max(0, whole - set)
        let unit: Double = mode == .percent ? 10 : 100
        let each = (rest / Double(free.count) * unit + 0.000_001).rounded(.down) / unit
        for (i, id) in free.enumerated() {
            // The last one takes the leftover cent.
            let v = i == free.count - 1 ? rest - each * Double(free.count - 1) : each
            out[id] = mode == .percent ? number((v * 10).rounded() / 10) : String(format: "%.2f", v)
        }
        return (out, typed)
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
    /// Back to "Just mine" on a shared visit: the bill comes off for everyone.
    let clearBill: Bool?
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
        var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
        var first: String { name.split(separator: " ").first.map(String.init) ?? name }
        var rating: Rating? { verdict.flatMap(Rating.init(rawValue:)) }
        var joined: Bool { status == "joined" }
    }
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

    var invited: Bool { you.status == "invited" }
    /// You've said you were there: all that's left is your rating, if you want to give one.
    @MainActor var accepted: Bool { !invited || you.accepted == true || OutingStore.shared.saidYes(id) }
    /// Everyone who came, by first name: Chili friends, then the names typed in.
    @MainActor var names: [String] { people.map(\.first) + guestNames }
    /// The typed-in names that aren't someone already here. An app that saved "Anousha" as a name next to Anousha
    /// the friend (or a friend's app that saved your own first name) showed the same person twice, once as
    /// "Not on Chili yet"; the person wins.
    @MainActor var guestNames: [String] {
        let me = Session.shared.user?.displayName
        var out: [String] = []
        for g in guests ?? [] {
            if people.contains(where: { PastVisits.sameName(g, $0.name) }) { continue }
            if let me, PastVisits.sameName(g, me) { continue }
            if out.contains(where: { $0.caseInsensitiveCompare(g) == .orderedSame }) { continue }
            out.append(g)
        }
        return out
    }
    /// Everyone but you, as faces: people on Chili, then the names typed in.
    @MainActor var faces: [Friend] { people.map(\.friend) + guestNames.map { Friend(id: "contact-" + $0, name: $0) } }
    var inviterName: String { invitedBy.map { $0.name.split(separator: " ").first.map(String.init) ?? $0.name } ?? String(localized: "A friend") }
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

    /// Asked before deleting your visit to a shared one: yours goes, theirs stay.
    @MainActor static func deleteQuestion(_ v: Visit) -> String {
        guard v.outingId != nil else { return String(localized: "Delete this visit and its photos?") }
        let joined = OutingStore.shared.byId[v.outingId ?? ""]?.people.filter(\.joined).map(\.first) ?? []
        let others = joined.isEmpty ? v.with : joined
        if others.isEmpty { return String(localized: "Delete your visit? Everyone else keeps theirs.") }
        return others.count == 1 ? String(localized: "Delete your visit? \(others[0]) keeps theirs.")
            : String(localized: "Delete your visit? \(list(others)) keep theirs.")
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

    func load() async {
        if AppConfig.demo { loadDemo(); return }
        guard API.token != nil else { return }
        struct R: Decodable { let invites: Lossy<Outing>; let outings: Lossy<Outing> }
        guard let r: R = try? await API.call("GET", "/outings") else { return }
        // Answered here and still on its way up: done, whatever the server's copy says.
        let answered = Set(Store.shared.visits.compactMap(\.outingId))
        invites = r.invites.items.filter { !skipped.contains(mine($0.id)) && !answered.contains($0.id) }
        // A yes the server missed (you were offline) goes up again.
        for o in r.invites.items where o.you.accepted == false && yes.contains(mine(o.id)) { sendYes(o.id) }
        for o in r.invites.items + r.outings.items { byId[o.id] = o }
    }

    func get(_ id: String) async -> Outing? {
        if AppConfig.demo { loadDemo(); return byId[id] }
        struct R: Decodable { let outing: Outing }
        guard let r: R = try? await API.call("GET", "/outings/\(id)") else { return byId[id] }
        byId[id] = r.outing
        if !r.outing.invited { invites.removeAll { $0.id == id } }
        return r.outing
    }

    private func mine(_ id: String) -> String { (Session.shared.user?.id ?? "") + "|" + id }
    func saidYes(_ id: String) -> Bool { yes.contains(mine(id)) }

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
        let v = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: o.visitDate,
                      moment: o.moment.flatMap { $0.isEmpty ? nil : $0 } ?? place.experience.moment(at: o.visitDate),
                      rating: r, rank: nil, vibes: [], answers: [:], note: "", with: names, outingId: o.id, withIds: o.people.map(\.id))
        _ = store.log(v, rankPosition: nil)
        joined(o.id)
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
    }

    func forget(_ id: String) { byId[id] = nil }

    /// The server's own sentence from an error answer, written for people.
    private static func message(_ data: Data, or fallback: String) -> String {
        struct E: Decodable { let error: String? }
        return (try? JSONDecoder().decode(E.self, from: data))?.error ?? fallback
    }

    /// A link for someone who was there but isn't on Chili. Returns the message to send, or why not.
    func guestLink(visitID: String, name: String) async -> (text: String?, url: URL?, error: String?) {
        if AppConfig.demo {
            let url = URL(string: "https://server-production-86e3bd3e.up.railway.app/o/demoGuestLink0001")
            return ("I logged this with you on Chili. Add your own rating here: \(url?.absoluteString ?? "")", url, nil)
        }
        struct B: Encodable { let name: String }
        struct R: Decodable { let text: String; let url: String; struct O: Decodable { let id: String }; let outing: O? }
        guard let (status, data) = try? await API.sendReading("POST", "/outings/by-visit/\(visitID)/guest-link", body: B(name: name)) else {
            return (nil, nil, String(localized: "Couldn't make the link. Check your connection and try again."))
        }
        guard (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data) else {
            return (nil, nil, Self.message(data, or: String(localized: "Couldn't make the link. Try again in a moment.")))
        }
        if let o = r.outing {
            forget(o.id)
            if let i = Store.shared.visits.firstIndex(where: { $0.id == visitID }), Store.shared.visits[i].outingId == nil {
                Store.shared.link(visitID, toOuting: o.id)
            }
        }
        return (r.text, URL(string: r.url), nil)
    }

    /// A guest link opened in Chili, signed in: you're friends with whoever sent it and tagged on the visit.
    /// Returns the shared visit to open, or the server's sentence for why not.
    func claim(_ token: String) async -> (outingId: String?, error: String?) {
        if AppConfig.demo { loadDemo(); return ("demo-invite", nil) }
        struct R: Decodable { struct O: Decodable { let id: String }; let outing: O }
        guard let (status, data) = try? await API.sendReading("POST", "/outings/claim/\(token)") else {
            return (nil, String(localized: "Couldn't open the invite. Check your connection and try again."))
        }
        guard (200..<300).contains(status), let r = try? JSONDecoder.api.decode(R.self, from: data) else {
            return (nil, Self.message(data, or: String(localized: "Couldn't open that invite.")))
        }
        byId[r.outing.id] = nil
        await load()
        return (r.outing.id, nil)
    }

    private func loadDemo() {
        guard byId.isEmpty else { return }
        let dec = JSONDecoder.api
        let day = ISO8601DateFormatter().string(from: Calendar.current.date(byAdding: .day, value: -1, to: .now)!)
        let two = ISO8601DateFormatter().string(from: Calendar.current.date(byAdding: .day, value: -2, to: .now)!)
        func place(_ id: String) -> String {
            let p = DemoSpots.place(id)
            return """
            {"key":"\(p.id)","name":"\(p.name)","experience":"\(p.experience.rawValue)","cuisine":"\(p.cuisine)","area":"\(p.area)","city":"\(p.city)","country":"\(p.country)","lat":\(p.lat),"lng":\(p.lng)}
            """
        }
        let invite = """
        {"id":"demo-invite","place":\(place("burnt-ends")),
         "visitDate":"\(day)","moment":"Dinner","guests":["Sam"],"you":{"status":"invited"},
         "invitedBy":{"id":"f-arjun","name":"Arjun"},
         "people":[{"id":"f-arjun","name":"Arjun","status":"joined"},{"id":"f-mei","name":"Mei","status":"invited"}],
         "yourMatch":null,"edited":null}
        """
        let shared = """
        {"id":"demo-outing","place":\(place("cicheti")),
         "visitDate":"\(two)","moment":"Dinner","guests":["Sam"],"you":{"status":"joined","clientKey":"demo-cicheti-2"},
         "invitedBy":null,
         "people":[{"id":"f-priya","name":"Priya","status":"joined","visitId":"fv-priya","verdict":5},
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

/// "Priya logged Bar Cicheti with you": add your own rating, link the visit you logged yourself, or say it wasn't you.
struct OutingInviteSheet: View {
    let outingId: String
    @EnvironmentObject var store: Store
    @ObservedObject private var outings = OutingStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var outing: Outing?
    @State private var loaded = false
    @State private var rating = false
    @State private var taps = 0

    var body: some View {
        NavigationStack {
            ScrollView {
                if let o = outing ?? outings.byId[outingId] {
                    content(o)
                } else if loaded {
                    Text("That shared visit isn't there any more.")
                        .font(Typo.body).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity).padding(.top, 80)
                } else {
                    // A steady stand-in while the shared visit loads: no spinner.
                    VStack(alignment: .leading, spacing: 18) {
                        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Ember.wash).frame(height: 220)
                        PlaceholderLines(lines: 3)
                    }
                    .padding(Theme.margin)
                    .accessibilityElement()
                    .accessibilityLabel("Loading")
                }
            }
            .background(Theme.ground)
            .navigationTitle("Logged with you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sheet(isPresented: $rating, onDismiss: {
                // Saved your rating: it's in your Passport now, so this is done too.
                if store.visits.contains(where: { $0.outingId == outingId }) { outings.joined(outingId); dismiss() }
            }) {
                if let o = outing ?? outings.byId[outingId] {
                    LogVisitView(place: o.place.place, joining: o).environmentObject(store)
                }
            }
            .sensoryFeedback(.selection, trigger: taps)
        }
        .presentationBackground(Theme.ground)
        .task {
            outing = await outings.get(outingId)
            loaded = true
        }
    }

    @ViewBuilder private func content(_ o: Outing) -> some View {
        let place = o.place.place
        VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                PlaceThumb(place: place, size: CGSize(width: 180, height: 180), corner: 16).frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(place.name).font(Typo.title).foregroundStyle(Ember.ink)
                    Text(place.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("\(o.inviterName) logged \(place.name) with you")
                    .font(Typo.display(28)).tracking(-0.6).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(when(o)).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink2)
            }
            if !o.names.isEmpty { whoCame(o) }
            if o.invited {
                // Logged it yourself already (often a past visit a friend has just linked): link yours rather than
                // logging it twice. Your rating, rank and notes stay as they are; only the shared details join up.
                let mine = o.yourMatch.flatMap { m in store.visits.first { $0.id == m && $0.outingId == nil } }
                VStack(spacing: 10) {
                    if let mine {
                        Text("You logged \(place.name) that day too. Link it and your rating stays yours.")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                        PrimaryButton(title: String(localized: "Link my visit")) {
                            taps += 1
                            Haptics.verdictSaved()
                            store.link(mine.id, toOuting: o.id)
                            outings.joined(o.id)
                            store.banner = String(localized: "Linked with \(o.inviterName)'s visit.")
                            dismiss()
                        }
                    } else {
                        PrimaryButton(title: String(localized: "Add your rating")) { taps += 1; rating = true }
                    }
                    Button("Wasn't me") {
                        taps += 1
                        Task { await outings.decline(o.id); dismiss() }
                    }
                    .font(Typo.headline).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 44)
                }
                Text("Your rating, what you had and your notes stay yours. The day, the photos and the bill are shared with everyone who was there.")
                    .font(Typo.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                Text("It's in your Passport already.").font(Typo.body).foregroundStyle(Ember.ink2)
            }
        }
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 32)
    }

    private func when(_ o: Outing) -> String {
        let d = o.visitDate.formatted(.dateTime.weekday(.wide).day().month(.wide))
        return [d, o.moment.map(loc)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " · ")
    }

    private func whoCame(_ o: Outing) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Who came").font(.system(.headline)).foregroundStyle(Ember.ink)
            FlowLayout(spacing: 10) {
                ForEach(o.people) { m in
                    HStack(spacing: 8) {
                        Avatar(friend: m.friend, size: 28)
                        Text(m.first).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink)
                    }
                    .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                    .emberSurface(Capsule())
                }
                ForEach(o.guestNames, id: \.self) { g in
                    Text(g).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .emberSurface(Capsule())
                }
            }
        }
    }
}

/// Home, under Waiting on you: friends who logged somewhere with you, until you answer.
struct OutingInviteRows: View {
    @ObservedObject private var outings = OutingStore.shared
    var body: some View {
        ForEach(outings.invites) { o in
            Button { AppRouter.shared.openOuting = OutingRef(id: o.id) } label: {
                HStack(spacing: 12) {
                    if let f = o.invitedBy { Avatar(friend: f, size: 42) }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(o.inviterName) logged \(o.place.name) with you").font(Typo.headline).foregroundStyle(Theme.ink)
                            .lineLimit(2).multilineTextAlignment(.leading)
                        Text(o.yourMatch.map { m in Store.shared.visits.contains { $0.id == m && $0.outingId == nil } } == true
                             ? "You logged it too. Link yours, your rating stays" : "Add your rating and it's in your Passport too")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(.tertiary)
                }
                .padding(12)
                .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
            }
            .buttonStyle(.pressable)
        }
    }
}

struct OutingRef: Identifiable, Equatable { let id: String }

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
                    .background(Color(uiColor: UIColor(hex: 0x1E1A16)), in: Circle())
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
            else if let m = members.first(where: { PastVisits.sameName(c.name, $0.name) }) { add(m.friend) }
            else { add(Friend(id: "contact-" + c.name, name: c.name)) }
        }
        for m in members { add(m.friend) }
        return out
    }
}

// MARK: - Together, on a shared visit

/// On your visit to a shared one: who came and how they rated it, everyone's photos, and the split.
struct TogetherSection: View {
    let visit: Visit
    @EnvironmentObject var store: Store
    @ObservedObject private var outings = OutingStore.shared
    @State private var take: FriendVisit?
    @State private var opening: Int?
    @State private var reporting: Outing.Media?

    private var outing: Outing? { visit.outingId.flatMap { outings.byId[$0] } }

    var body: some View {
        // A stack, not a Group: an empty Group has nothing for the loading task to hang on.
        VStack(alignment: .leading, spacing: 0) {
            if let o = outing {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Together").font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink)
                        .accessibilityAddTraits(.isHeader)
                    people(o)
                    if !(o.media ?? []).isEmpty { photos(o) }
                    if let bill = o.bill { split(o, bill) }
                    if let e = o.edited, e.by.id != Session.shared.user?.id {
                        let who = e.by.name.split(separator: " ").first.map(String.init) ?? e.by.name
                        Text("\(who) changed \(e.words) \(e.at.formatted(.relative(presentation: .named))).")
                            .font(Typo.caption).foregroundStyle(.secondary)
                    }
                }
                .transition(.opacity)
            }
        }
        .task(id: visit.outingId) {
            if let id = visit.outingId { _ = await outings.get(id) }
        }
        .sheet(item: $take) { fv in
            NavigationStack { FriendVisitView(visit: fv).appDestinations() }.environmentObject(store)
        }
        .fullScreenCover(item: Binding(get: { opening.map(Opening.init) }, set: { opening = $0?.index })) { o in
            MediaViewer(items: media(outing), start: o.index)
        }
        .confirmationDialog("Report this photo?", isPresented: Binding(get: { reporting != nil }, set: { if !$0 { reporting = nil } }), titleVisibility: .visible) {
            Button("Report", role: .destructive) {
                if let m = reporting, let o = outing, let who = o.people.first(where: { $0.id == m.userId }), let vid = who.visitId {
                    let fv = FriendVisit(id: vid, friend: who.friend, place: o.place.place, visitDate: o.visitDate, createdAt: o.visitDate,
                                         rating: who.rating ?? .solid, note: "")
                    Task { await store.report(visit: fv, user: nil, reason: "inappropriate") }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: opening)
    }

    private struct Opening: Identifiable { let index: Int; var id: Int { index } }

    private func media(_ o: Outing?) -> [MediaItem] {
        (o?.media ?? []).compactMap { m in MediaFetch.resolve(m.url).map { MediaItem(id: m.id, kind: m.kind == "video" ? .video : .photo, url: $0) } }
    }

    private func people(_ o: Outing) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(o.people.enumerated()), id: \.element.id) { i, m in
                Button {
                    guard m.joined, let vid = m.visitId else { return }
                    take = FriendVisit(id: vid, friend: m.friend, place: o.place.place, visitDate: o.visitDate, createdAt: o.visitDate,
                                       rating: m.rating ?? .solid, note: "")
                } label: {
                    HStack(spacing: 12) {
                        Avatar(friend: m.friend, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.first).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            if m.joined, let r = m.rating {
                                Text(r.word).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            } else {
                                Text("Hasn't rated it yet").font(.system(.subheadline)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer(minLength: 8)
                        if m.joined, let r = m.rating { RatingMark(rating: r, size: 26) }
                        if m.joined, m.visitId != nil { EmberChevron() }
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
                .disabled(!m.joined || m.visitId == nil)
                .accessibilityLabel(m.joined ? "\(m.first): \(m.rating?.word ?? String(localized: "rated")). See their take" : "\(m.first) hasn't rated it yet")
                if i < o.people.count - 1 { Divider().padding(.leading, 66) }
            }
            ForEach(o.guestNames, id: \.self) { g in
                Divider().padding(.leading, 66)
                HStack(spacing: 12) {
                    Text(String(g.prefix(1)).uppercased()).font(.system(.headline)).foregroundStyle(Ember.ink2)
                        .frame(width: 40, height: 40).background(Ember.ink.opacity(0.07), in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(g).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text("Not on Chili yet").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer()
                    GuestLinkButton(visitID: visit.id, name: g)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func photos(_ o: Outing) -> some View {
        let items = media(o)
        let all = o.media ?? []
        return VStack(alignment: .leading, spacing: 10) {
            Text("Everyone's photos").font(.system(.headline)).foregroundStyle(Ember.ink)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                        let m = all.first { $0.id == item.id }
                        let who = m?.mine == true ? String(localized: "You") : (o.people.first { $0.id == m?.userId }?.first ?? "")
                        Button { opening = i } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Color.clear.frame(width: 120, height: 150)
                                    .overlay { MediaPicture(item: item, maxSide: 600) }
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(alignment: .bottomTrailing) {
                                        if item.kind == .video {
                                            Image(systemName: "play.fill").scaledFont(12, .bold, cap: 1.35).foregroundStyle(.white)
                                                .frame(width: 26, height: 26).background(.black.opacity(0.45), in: Circle()).padding(8)
                                        }
                                    }
                                Text(who).font(.system(.caption, weight: .medium)).foregroundStyle(Ember.ink2)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if m?.mine != true, let m {
                                Button("Report", systemImage: "flag") { reporting = m }
                            }
                        }
                        .accessibilityLabel(who.isEmpty ? "Photo" : item.kind == .video ? "\(who)'s video" : "\(who)'s photo")
                    }
                }
            }
        }
    }

    private func split(_ o: Outing, _ bill: OutingBill) -> some View { OutingBillCard(outing: o, bill: bill) }
}

/// The bill on a shared visit: the total, how it was split, and everyone's part (yours in bold).
struct OutingBillCard: View {
    let outing: Outing
    let bill: OutingBill
    var body: some View { split(outing, bill) }

    /// Anyone not named is saved as "Someone else" or "Someone else 2", in English: translated as it's drawn.
    private static func shown(_ name: String) -> String {
        if name == "You" || name == "Someone else" { return loc(name) }
        if name.hasPrefix("Someone else "), let n = Int(name.dropFirst(13)) { return String(localized: "Someone else \(n)") }
        return name
    }

    private func split(_ o: Outing, _ bill: OutingBill) -> some View {
        let me = Session.shared.user?.id
        let rows: [(String, Double)] = (o.shares ?? []).map { s in
            let who = s.userId == me || (AppConfig.demo && s.userId == "me") ? String(localized: "You")
                : (s.userId.flatMap { id in o.people.first { $0.id == id }?.first } ?? s.name.map(Self.shown) ?? String(localized: "Someone"))
            return (who, s.amount)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("The bill").font(.system(.headline)).foregroundStyle(Ember.ink)
                Spacer()
                Text(Money.format(bill.currency, bill.total) + " · " + (bill.mode == .even ? String(localized: "split evenly")
                     : bill.mode == .percent ? String(localized: "split by %") : String(localized: "split by amount")))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack {
                        Text(r.0).font(.system(.body, weight: r.0 == String(localized: "You") ? .semibold : .regular)).foregroundStyle(Ember.ink)
                        Spacer()
                        Text(Money.format(bill.currency, r.1)).font(.system(.body, weight: r.0 == String(localized: "You") ? .semibold : .regular).monospacedDigit())
                            .foregroundStyle(Ember.ink)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 12)
                    if i < rows.count - 1 { Divider().padding(.leading, 14) }
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

}

// MARK: - Splitting the bill

/// Under "Whole table": evenly, by percentage or by amount, a row per person, and whether it adds up.
struct BillSplitEditor: View {
    struct Person: Identifiable, Hashable {
        let id: String        // "me", "u:<friend id>", "n:<name>" or "x:<n>" for someone not named
        let label: String
        /// Named, but not on Chili: offered an invite.
        var stranger = false
    }
    let people: [Person]
    let currency: String
    let total: Double?
    let mode: OutingBill.Mode
    let values: [String: String]
    var problem: String?
    /// What to send someone who isn't on Chili, and the link in it.
    var invite: (text: String, url: URL)?
    var onMode: (OutingBill.Mode) -> Void
    var onEdit: (_ person: String, _ share: String) -> Void
    /// A name for someone who didn't have one.
    var onName: (_ person: String, _ name: String) -> Void
    var onAdd: () -> Void
    @State private var taps = 0
    /// Names being typed for people who don't have one yet. The form holds them, so saving mid-word still counts them.
    @Binding var names: [String: String]
    @FocusState private var naming: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                ForEach(OutingBill.Mode.allCases, id: \.self) { m in
                    Button {
                        taps += 1
                        if m != mode { withAnimation(.snappy) { onMode(m) } }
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
                    HStack(spacing: 10) {
                        who(p)
                        Spacer(minLength: 8)
                        if mode == .even {
                            Text(total.map { Money.format(currency, $0 / Double(max(1, people.count))) } ?? "1/\(people.count)")
                                .font(.system(.body).monospacedDigit()).foregroundStyle(Ember.ink2)
                        } else {
                            HStack(spacing: 4) {
                                if mode == .amount { Text(currency).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                                TextField("0", text: Binding(get: { values[p.id] ?? "" }, set: { if $0 != values[p.id] ?? "" { onEdit(p.id, $0) } }))
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .font(.system(.body, weight: .medium).monospacedDigit())
                                    .frame(width: 84)
                                if mode == .percent { Text("%").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                            }
                            .padding(.horizontal, 10).frame(minHeight: 36)
                            .background(Ember.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .accessibilityLabel("\(p.label)'s share")
                        }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 52)
                    if i < people.count - 1 { Divider().padding(.leading, 14) }
                }
                if people.count < 20 {
                    Divider().padding(.leading, 14)
                    Button { taps += 1; withAnimation(.snappy) { onAdd() } } label: {
                        Label("Add someone", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.textLink)
                    .padding(.horizontal, 14)
                }
            }
            .onChange(of: naming) { old, _ in if let old { commit(old) } }
            .emberSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if mode != .even {
                HStack(spacing: 6) {
                    Image(systemName: problem == nil ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    Text(problem ?? (mode == .amount ? String(localized: "Comes to \(Money.format(currency, total ?? 0)). The total follows your shares.") : String(localized: "Adds up to 100%")))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(.subheadline, weight: .medium))
                .foregroundStyle(problem == nil ? Color(red: 0.24, green: 0.55, blue: 0.3) : Ember.ember)
                .animation(.snappy, value: problem)
            }
        }
        .sensoryFeedback(.selection, trigger: taps)
    }

    /// The person's name. Someone not named yet is a field to type it in; someone who isn't on Chili can be invited.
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
            VStack(alignment: .leading, spacing: 2) {
                Text(p.label).font(.system(.body, weight: p.id == "me" ? .semibold : .regular)).foregroundStyle(Ember.ink)
                    .lineLimit(1)
                if p.stranger, let invite {
                    Menu {
                        Button("Copy link", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = invite.text
                            Store.shared.banner = String(localized: "Invite copied. Paste it in WhatsApp or a text.")
                        }
                        ShareLink(item: invite.text) { Label("Send link", systemImage: "paperplane") }
                    } label: {
                        (Text("Not on Chili yet").foregroundStyle(Ember.ink2) + Text(verbatim: " · ").foregroundStyle(Ember.ink2)
                         + Text("Invite").fontWeight(.semibold).foregroundStyle(Ember.link))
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
        withAnimation(.snappy) { onName(id, name) }
    }
}

// MARK: - Guest links: for whoever was there and isn't on Chili

/// "Send link" next to a name: makes their link, to copy or to send from the share sheet with a ready message.
struct GuestLinkButton: View {
    let visitID: String
    let name: String
    @State private var busy = false

    var body: some View {
        Menu {
            Button("Copy link", systemImage: "doc.on.doc") {
                make { text, _ in
                    UIPasteboard.general.string = text
                    Store.shared.banner = String(localized: "Invite copied. Paste it in WhatsApp or a text.")
                }
            }
            Button("Send link", systemImage: "paperplane") {
                make { text, url in RichShare.present(image: nil, url: url, text: text, title: String(localized: "Add your rating on Chili")) }
            }
        } label: {
            HStack(spacing: 6) {
                if busy { ProgressView().controlSize(.small) } else { Image(systemName: "paperplane") }
                Text("Send link")
            }
        }
        .menuStyle(.button)
        .buttonStyle(CreamButtonStyle(height: 36))
        .accessibilityHint("Sends \(name) a link to add their own rating")
    }

    private func make(_ then: @escaping @MainActor (String, URL?) -> Void) {
        guard !busy else { return }
        busy = true
        Task { @MainActor in
            let r = await OutingStore.shared.guestLink(visitID: visitID, name: name)
            busy = false
            if let e = r.error { Store.shared.fail(e); return }
            then(r.text ?? r.url?.absoluteString ?? "", r.url)
        }
    }
}

/// On a visit that isn't shared yet: the people you named who aren't on Chili, each with a link to send.
struct GuestLinksSection: View {
    let visit: Visit
    @EnvironmentObject var store: Store

    private var guests: [String] {
        store.guestNames(visit.with, tagged: visit.withIds)
    }

    var body: some View {
        if visit.outingId == nil, !guests.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Not on Chili yet").font(.system(.headline)).foregroundStyle(Ember.ink)
                Text("Send them a link to add their own rating. They'll see your visit when they open it.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(Array(guests.enumerated()), id: \.offset) { i, g in
                        if i > 0 { Divider().padding(.leading, 66) }
                        HStack(spacing: 12) {
                            Text(String(g.prefix(1)).uppercased()).font(.system(.headline)).foregroundStyle(Ember.ink2)
                                .frame(width: 40, height: 40).background(Ember.ink.opacity(0.07), in: Circle())
                            Text(g).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                            Spacer()
                            GuestLinkButton(visitID: visit.id, name: g)
                        }
                        .padding(.horizontal, 14).padding(.vertical, 12)
                    }
                }
                .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }
}
