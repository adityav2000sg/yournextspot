import SwiftUI

// MARK: - Past visits with friends
//
// Visits logged before shared visits existed (or before a friend joined) that look like times you were out together:
// a friend you typed into "who with", or a friend who logged the same place within a day and a half. Linking one tags
// them on it the usual way (PUT /outings/by-visit/:clientKey), so it shows up for both of you. Offered once, the first
// time 1.3.3 opens with something to link; after that from a row in Friends and a line on the visit itself.
// Server: GET /outings/suggestions in server/src/routes/outings.ts.

/// One of your past visits, and the friends who look like they were there.
struct PastVisitSuggestion: Decodable, Identifiable, Equatable {
    struct Person: Decodable, Identifiable, Equatable {
        let id: String
        let name: String
        let avatarVersion: Int64?
        /// "named": you typed their name on the visit. "same-day": they logged the same place within a day and a half.
        let why: String?
        var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
        var first: String { FirstName.of(name) }
    }
    let clientKey: String
    let place: String
    let visitDate: Date
    var friends: [Person]
    var id: String { clientKey }
    var firsts: String { Outing.list(friends.map(\.first)) }
}

@MainActor
final class PastVisits: ObservableObject {
    static let shared = PastVisits()

    /// Everything the server suggested, before anything you've linked or skipped is taken out.
    @Published private(set) var all: [PastVisitSuggestion] = []
    @Published private(set) var loaded = false
    /// The sheet, shown from the root so Friends and the first-launch offer open the same one.
    @Published var presented = false
    /// "clientKey|friendId" for every row linked or skipped on this phone: none of them comes back.
    @Published private var done: Set<String>
    private var loadedAt: Date?

    private static let doneKey = "pastVisits.done"
    /// The one-time offer, the first time this version opens with something to link.
    private static let offeredKey = "pastVisits.offered.1.3.3"

    private init() {
        done = Set(UserDefaults.standard.stringArray(forKey: Self.doneKey) ?? [])
    }

    /// What's still there to link: skipped and linked people taken out, and visits that are shared already.
    var open: [PastVisitSuggestion] {
        let shared = Set(Store.shared.visits.filter { $0.outingId != nil || $0.isJustMe }.map(\.id))
        return all.compactMap { s in
            guard !shared.contains(s.clientKey) else { return nil }
            var s = s
            let visit = s.clientKey
            s.friends.removeAll { done.contains(Self.key(visit, $0.id)) }
            return s.friends.isEmpty ? nil : s
        }
    }

    func suggestion(for visitID: String) -> PastVisitSuggestion? { open.first { $0.clientKey == visitID } }

    var offered: Bool { UserDefaults.standard.bool(forKey: Self.offeredKey) }

    /// Still to be offered, to someone it's for. (-pastOffer: in the demo too, every time.)
    var mayOffer: Bool {
        #if DEBUG
        if AppConfig.demo { return Launch.has("-pastOffer") }
        #endif
        return !AppConfig.demo && API.token != nil && Session.shared.user != nil && !offered
    }

    /// The one-time sheet: shown, and remembered as shown, however it's closed.
    func offer() {
        UserDefaults.standard.set(true, forKey: Self.offeredKey)
        // Everyone on it has been asked about: tagging one of them a minute later doesn't bring the same list up again.
        let asked = Set(UserDefaults.standard.stringArray(forKey: Self.askedKey) ?? []).union(open.flatMap { $0.friends.map(\.id) })
        UserDefaults.standard.set(Array(asked), forKey: Self.askedKey)
        presented = true
    }

    /// Sign-out: these are the last person's visits and friends.
    func reset() { all = []; loaded = false; loadedAt = nil; presented = false; offerReady = false; logClosed = false }

    func load(force: Bool = false) async {
        if !force, let t = loadedAt, Date.now.timeIntervalSince(t) < 300 { return }
        if AppConfig.demo { all = demo(); loaded = true; loadedAt = .now; return }
        guard API.token != nil else { all = []; loaded = true; return }
        struct R: Decodable { let suggestions: Lossy<PastVisitSuggestion> }
        let who = Store.shared.owner
        let r: R? = try? await API.call("GET", "/outings/suggestions")
        guard Store.shared.owner == who else { return }
        guard let r else { loaded = true; return }
        // This can come before your friends do, and then two Bens were both just "Ben".
        FirstName.meet(r.suggestions.items.flatMap { $0.friends.map(\.friend) })
        all = r.suggestions.items
        loaded = true
        loadedAt = .now
    }

    /// Tags everyone still suggested on this visit. Their typed name comes off it, so nobody shows twice.
    func link(_ s: PastVisitSuggestion, haptic: Bool = true) {
        let people = suggestion(for: s.clientKey)?.friends ?? s.friends
        guard !people.isEmpty else { return }
        let keys = people.map { Self.key(s.clientKey, $0.id) }
        mark(keys)
        if haptic { Haptics.verdictSaved() }
        let friends = people.map(\.friend)
        let ids = Set(people.map(\.id))
        // One of them tagged you on this same visit already: yours joins theirs, rather than a second shared visit.
        let invite = OutingStore.shared.invites.first { o in o.yourMatch == s.clientKey && o.invitedBy.map { ids.contains($0.id) } == true }
        if Store.shared.tagPastFriends(s.clientKey, friends: friends, joining: invite) {
            if let invite { OutingStore.shared.joined(invite.id) }
            return
        }
        // Not on this phone yet (still syncing down): tag them straight on the server.
        guard !AppConfig.demo, API.token != nil else { return }
        Task {
            struct B: Encodable { let friendIds: [String] }
            let ok = await Store.shared.saving {
                let status = try await API.send("PUT", "/outings/by-visit/\(s.clientKey)", body: B(friendIds: friends.map(\.id)))
                guard (200..<300).contains(status) else { throw APIError.offline }
            }
            if !ok { unmark(keys) }
        }
    }

    // MARK: Offered right after tagging

    /// Friends this phone has already offered "link your past visits" for after a tag: once each, never a nag.
    private static let askedKey = "pastVisits.askedAfterTag"
    /// Suggestions came back for the friends just tagged; the sheet waits for the log screen to close.
    private var offerReady = false
    /// The log screen closed before the suggestions came back: show as soon as they do.
    private var logClosed = false

    /// Just tagged friends on a visit: look (after the tag has synced) for older visits with them that aren't
    /// linked yet, so the moment you tag Anousha once, the other four nights with her can come along too.
    func offerAfterTagging(_ ids: [String]) {
        var asked = Set(UserDefaults.standard.stringArray(forKey: Self.askedKey) ?? [])
        let fresh = ids.filter { !asked.contains($0) }
        guard !fresh.isEmpty, !AppConfig.demo, API.token != nil else { return }
        asked.formUnion(fresh)
        UserDefaults.standard.set(Array(asked), forKey: Self.askedKey)
        offerReady = false; logClosed = false
        Task {
            try? await Task.sleep(for: .seconds(3))
            await load(force: true)
            guard open.contains(where: { s in s.friends.contains { fresh.contains($0.id) } }) else { return }
            if logClosed { logClosed = false; show() } else { offerReady = true }
        }
    }

    /// The log screen (and its moment) has closed: the offer, if one is waiting, slides up now.
    func logScreenClosed() {
        if offerReady {
            offerReady = false
            show()
        } else {
            logClosed = true
        }
    }

    /// Once nothing is open and the message about the log, with its Undo, has gone: it sits over this sheet's "Not now".
    /// If you've moved on to something else by then, the list is still there from Friends.
    private func show() {
        Task {
            try? await Task.sleep(for: .milliseconds(700))
            for _ in 0..<40 {
                if Store.shared.undoOffer == nil, Store.shared.banner == nil, Reveal.free,
                   await ByItself.open(if: { Reveal.free }, { self.presented = true }) { return }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    /// Links every row still there. Returns how many visits.
    @discardableResult
    func linkAll() -> Int {
        let rows = open
        for s in rows { link(s, haptic: false) }
        if !rows.isEmpty { Haptics.verdictSaved() }
        return rows.count
    }

    /// Not this one: it never comes back on this phone.
    func skip(_ s: PastVisitSuggestion) {
        mark((suggestion(for: s.clientKey)?.friends ?? s.friends).map { Self.key(s.clientKey, $0.id) })
    }

    /// "Priya", "priya s" and "Priya Shah" are the same person. "Priya Kumar" isn't, though she shares the first name:
    /// taken for her, a friend was told about a visit they weren't on, and whoever was there was left off.
    /// The server's rule is the same (friendForName in server/src/lib/outings.ts).
    nonisolated static func sameName(_ typed: String, _ full: String) -> Bool {
        let t = typed.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let f = full.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !t.isEmpty, !f.isEmpty else { return false }
        if t == f { return true }
        let a = t.split(separator: " ").map(String.init), b = f.split(separator: " ").map(String.init)
        guard a.first == b.first else { return false }
        if a.count > 1, b.count > 1, a.last == b.last { return true }   // a middle name only one of them has
        // Word by word as far as the shorter one goes, "S" and "S." standing for "Shah".
        return zip(a, b).dropFirst().allSatisfy { x, y in
            let x = x.hasSuffix(".") ? String(x.dropLast()) : x, y = y.hasSuffix(".") ? String(y.dropLast()) : y
            return x.hasPrefix(y) || y.hasPrefix(x)
        }
    }

    private static func key(_ visit: String, _ friend: String) -> String { visit + "|" + friend }

    private func mark(_ keys: [String]) {
        withAnimation(Weight.settle) { done.formUnion(keys) }
        UserDefaults.standard.set(Array(done), forKey: Self.doneKey)
    }

    private func unmark(_ keys: [String]) {
        withAnimation(Weight.settle) { done.subtract(keys) }
        UserDefaults.standard.set(Array(done), forKey: Self.doneKey)
    }

    /// Demo mode: three from the demo visits and friends, the named ones first, so screenshots have something to show.
    private func demo() -> [PastVisitSuggestion] {
        let store = Store.shared
        let friends = store.friends
        guard !friends.isEmpty else { return [] }
        let unshared = store.visits.filter { $0.outingId == nil }
        var out: [PastVisitSuggestion] = []
        for v in unshared where out.count < 3 {
            let named = friends.filter { f in v.with.contains { Self.sameName($0, f.name) } }
            guard !named.isEmpty else { continue }
            out.append(.init(clientKey: v.id, place: v.place.name, visitDate: v.visitDate,
                             friends: named.map { .init(id: $0.id, name: $0.name, avatarVersion: $0.avatarVersion, why: "named") }))
        }
        var turn = 0
        for v in unshared where out.count < 3 && !out.contains(where: { $0.clientKey == v.id }) {
            let f = friends[(friends.count - 1 - turn % friends.count)]
            turn += 1
            out.append(.init(clientKey: v.id, place: v.place.name, visitDate: v.visitDate,
                             friends: [.init(id: f.id, name: f.name, avatarVersion: f.avatarVersion, why: "same-day")]))
        }
        return out.sorted { $0.visitDate > $1.visitDate }
    }
}

// MARK: - The sheet

/// "Been out with friends before?": one grouped list of past visits, a Link on each, and Link all at the bottom.
struct PastVisitsSheet: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var past = PastVisits.shared
    @Environment(\.dismiss) private var dismiss
    @State private var linked = 0
    @State private var taps = 0

    var body: some View {
        let rows = past.open
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Been out with friends before?")
                            .typo(.title).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text("These look like times you were together. Link them and they show up for both of you.")
                            .font(Typo.body).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    list(rows)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 24)
            }
            .background(Theme.ground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(rows.isEmpty && past.loaded ? "Done" : "Not now") { taps += 1; dismiss() }
                        .tint(Ember.ink)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { bar(rows) }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
        }
        .presentationBackground(Theme.ground)
        .task { await past.load() }
    }

    @ViewBuilder private func list(_ rows: [PastVisitSuggestion]) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
        if !past.loaded {
            // Steady stand-ins at the rows' own height while the list loads: no spinner.
            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    if i > 0 { Hairline() }
                    PlaceholderRow(height: 84).padding(.horizontal, 16)
                }
            }
            .emberSurface(shape)
            .accessibilityElement()
            .accessibilityLabel("Loading")
        } else if rows.isEmpty {
            Text(linked > 0 ? "All linked. They'll see them in their Passports to rate." : "Nothing to link right now.")
                .font(Typo.body).foregroundStyle(Ember.ink2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 84)
                .padding(.horizontal, 16)
                .emberSurface(shape)
                .transition(.opacity)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Hairline() }
                    PastVisitRow(suggestion: s, place: store.visits.first { $0.id == s.clientKey }?.place) {
                        past.link(s)
                        linked += 1
                    } onSkip: {
                        past.skip(s)
                    }
                    .transition(.opacity)
                }
            }
            .emberSurface(shape)
            .animation(Weight.settle, value: rows.map(\.id))
        }
    }

    /// A solid bar with the one main action and nothing beside it.
    private func bar(_ rows: [PastVisitSuggestion]) -> some View {
        VStack(spacing: 0) {
            Group {
                if past.loaded && rows.isEmpty {
                    EmberButton(title: String(localized: "Done"), icon: "checkmark") { dismiss() }
                } else {
                    EmberButton(title: rows.count == 1 ? String(localized: "Link this visit") : String(localized: "Link all"), icon: "link") {
                        let n = past.linkAll()
                        linked += n
                        if n > 0 { store.banner = n == 1 ? String(localized: "Linked. They'll see it too.") : String(localized: "Linked \(n) visits. They'll see them too.") }
                        dismiss()
                    }
                    .disabled(!past.loaded)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 12)
        }
        .bottomGround()
    }
}

/// One past visit: the place, the day, who looks like they were there, and Link (or Skip).
private struct PastVisitRow: View {
    let suggestion: PastVisitSuggestion
    let place: Place?
    var onLink: () -> Void
    var onSkip: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    private var date: String {
        let d = suggestion.visitDate
        return Calendar.current.isDate(d, equalTo: .now, toGranularity: .year)
            ? d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
            : d.formatted(.dateTime.day().month(.abbreviated).year())
    }

    /// Why we think so, in a few words.
    private var why: String? {
        let w = Set(suggestion.friends.compactMap(\.why))
        if w == ["same-day"] { return suggestion.friends.count == 1 ? String(localized: "logged it the same day") : String(localized: "they logged it the same day") }
        if w == ["named"] { return String(localized: "you named them on it") }
        return nil
    }

    var body: some View {
        let stacked = type.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        layout {
            HStack(alignment: .top, spacing: 12) {
                thumb
                VStack(alignment: .leading, spacing: 4) {
                    Text(suggestion.place.isEmpty ? place?.name ?? String(localized: "A past visit") : suggestion.place)
                        .font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(2)
                    Text([date, why].compactMap { $0 }.joined(separator: ", "))
                        .font(Typo.secondary).foregroundStyle(Ember.ink2)
                    FlowLayout(spacing: 12) {
                        ForEach(suggestion.friends) { p in
                            HStack(spacing: 8) {
                                Avatar(friend: p.friend, size: 24)
                                Text(p.first).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).lineLimit(1)
                            }
                        }
                    }
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            VStack(spacing: 0) {
                Button(action: onLink) {
                    Text("Link").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link)
                        .padding(.horizontal, 16).frame(minHeight: 36)
                        .background(Ember.ink.opacity(0.07), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(HeavyPressStyle())
                .accessibilityLabel("Link \(suggestion.place) with \(suggestion.firsts)")
                Button(action: onSkip) {
                    Text("Skip").font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.ink2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Skip \(suggestion.place)")
            }
            .frame(maxWidth: stacked ? .infinity : nil, alignment: .trailing)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var thumb: some View {
        if let place {
            PlaceThumb(place: place, size: CGSize(width: 96, height: 96), corner: 10).frame(width: 44, height: 44).clipped()
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
        } else {
            Image(systemName: "fork.knife").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                .frame(width: 44, height: 44)
                .background(Ember.ink.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Quiet ways back in

/// In Friends, while there's something to link: opens the same list.
struct PastVisitsRow: View {
    @ObservedObject private var past = PastVisits.shared
    var body: some View {
        let n = past.open.count
        Button { past.presented = true } label: {
            PlainRowLabel(title: String(localized: "Add friends to past visits"),
                          subtitle: n == 1 ? String(localized: "One time you were out together") : String(localized: "\(n) times you were out together"))
        }
        .buttonStyle(.row)
        .accessibilityHint("Shows past visits you could share with friends who were there")
    }
}

/// On your own visit, when a friend looks like they were there: "Priya was here that day too. Link?" One tap links.
struct PastVisitLine: View {
    let visitID: String
    @ObservedObject private var past = PastVisits.shared

    var body: some View {
        if let s = past.suggestion(for: visitID) {
            Button {
                past.link(s)
                Store.shared.banner = String(localized: "Linked with \(s.firsts). They'll see it too.")
            } label: {
                HStack(spacing: 12) {
                    HStack(spacing: -8) {
                        ForEach(s.friends.prefix(3)) { p in
                            Avatar(friend: p.friend, size: 28)
                                .overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
                        }
                    }
                    .accessibilityHidden(true)
                    Text(line(s)).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "link").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Ember.link)
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 12).padding(.vertical, 12)
                .frame(minHeight: 48)
                .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityHint("Links this visit with them, so it shows up for both of you")
            .transition(.opacity)
        }
    }

    private func line(_ s: PastVisitSuggestion) -> String {
        let names = s.firsts
        let named = s.friends.allSatisfy { $0.why == "named" }
        if named { return String(localized: "You came here with \(names). Link?") }
        return s.friends.count == 1 ? String(localized: "\(names) was here that day too. Link?") : String(localized: "\(names) were here that day too. Link?")
    }
}
