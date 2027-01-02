import SwiftUI
import AVKit

// MARK: - A friend's take, as its own page: their photos and videos, verdict, what it was, the dishes, what they said.

/// GET /friends/:friendId/visits/:visitId.
struct FriendVisitDetail: Decodable {
    struct Who: Decodable { let id: String; let name: String; let avatarVersion: Int64? }
    struct Media: Decodable { let id: String; let kind: String; let contentType: String?; let url: String }
    struct Dish: Decodable { let name: String; let qty: Int? }
    struct Body: Decodable {
        let visitId: String
        let place: PlaceDTO?
        let verdict: Int?
        let visitDate: Date?
        /// In place of the date for anyone who isn't a friend.
        var month: String? = nil
        let moment: String?
        let vibes: [String]?
        let dishes: [Dish]?
        let ordered: String?
        let note: String?
        let withNames: [String]?
        let spend: String?
        let media: [Media]?
        let photosShared: Bool?
        /// A shared visit you were at too (newer servers).
        var outingId: String? = nil
        /// You were there too and haven't rated it: what they thought waits for yours.
        var sealed: Bool? = nil
        var chilis: Int? = nil
        var chilied: Bool? = nil
        var comments: Int? = nil
        var social: VisitSocial? {
            chilis == nil && comments == nil ? nil : VisitSocial(chilis: chilis ?? 0, chilied: chilied ?? false, comments: comments ?? 0)
        }
    }
    let visit: Body

    /// A friend's from the friends' route, anyone else's from the one that says only the month.
    @MainActor static func load(_ id: String, owner: String) async throws -> FriendVisitDetail {
        let friend = !Follows.on || Store.shared.friends.contains { $0.id == owner }
        return try await API.call("GET", "/\(friend ? "friends" : "people")/\(owner)/visits/\(id)")
    }
}

extension FriendVisit: Hashable {
    static func == (a: FriendVisit, b: FriendVisit) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

/// Media from our server needs the sign-in; a signed link from storage doesn't.
enum MediaFetch {
    static func resolve(_ s: String) -> URL? {
        if s.hasPrefix("/") { return URL(string: s, relativeTo: AppConfig.apiBase)?.absoluteURL }
        return URL(string: s)
    }
    static func needsAuth(_ url: URL) -> Bool { url.host == AppConfig.apiBase.host }
    static func data(_ url: URL) async -> Data? {
        // A photo kept on this phone (your own of a menu).
        if url.isFileURL { return await Task.detached { try? Data(contentsOf: url) }.value }
        var req = URLRequest(url: url, timeoutInterval: 30)
        if needsAuth(url), let t = API.token { req.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        guard let (data, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
    static func asset(_ url: URL) -> AVURLAsset {
        guard needsAuth(url), let t = API.token else { return AVURLAsset(url: url) }
        return AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["Authorization": "Bearer \(t)"]])
    }
}

struct FriendVisitView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let visit: FriendVisit
    /// In a sheet the clock sits over the page behind it, not over this picture.
    var inSheet = false
    @EnvironmentObject var store: Store
    @State private var detail: FriendVisitDetail.Body?
    @State private var failed = false
    @State private var opening: Int?
    /// The place has a real photo at the top, when the visit has none.
    @State private var heroPhoto = false
    /// No photo at all: the top of the page is the map of its street.
    private var onStreet: Bool { media.isEmpty && !heroPhoto && visit.place.hasStreet }
    @State private var scrolled = false
    @Environment(\.dismiss) private var dismiss
    /// Bumped by the comment count up top: scrolls down to the conversation.
    @State private var jump = 0
    @ObservedObject private var outings = OutingStore.shared

    // A shared visit you were at too: the page is about the two (or more) of you, not only their take.
    private var outingId: String? { visit.outingId ?? detail?.outingId }
    private var outing: Outing? { outingId.flatMap { outings.byId[$0] } }
    private var together: Bool { outingId != nil }
    private var myId: String? { Session.shared.user?.id }

    private var name: String { FirstName.of(visit.friend.name) }
    private var media: [MediaItem] {
        // Together: everyone's photos from the table (theirs and yours), when the server has them for you.
        if together, let all = outing?.media, !all.isEmpty {
            return all.compactMap { m in MediaFetch.resolve(m.url).map { MediaItem(id: m.id, kind: m.kind == "video" ? .video : .photo, url: $0) } }
        }
        return (detail?.media ?? []).compactMap { m in
            MediaFetch.resolve(m.url).map { MediaItem(id: m.id, kind: m.kind == "video" ? .video : .photo, url: $0) }
        }
    }
    private var rating: Rating { detail?.verdict.flatMap(Rating.init(rawValue:)) ?? visit.rating }
    private var date: Date { detail?.visitDate ?? visit.visitDate }
    /// Their verdict waits for yours. Once you've rated it, it doesn't, whatever this page loaded before.
    private var sealed: Bool {
        (detail?.sealed ?? visit.sealed) == true && !store.visits.contains { $0.outingId != nil && $0.outingId == outingId }
    }
    private var vibes: [String] { sealed ? [] : detail?.vibes ?? [] }
    /// "With friends" says nothing on a page that's already about who came.
    private var occasions: [String] { vibes.filter { VibeWords.isOccasion($0) && !(together && $0.lowercased() == "with friends") } }
    private var otherVibes: [String] { vibes.filter { !VibeWords.isOccasion($0) } }
    private var dishes: [OrderItem] {
        if let d = detail?.dishes, !d.isEmpty { return d.map { OrderItem(name: $0.name, qty: max(1, $0.qty ?? 1)) } }
        return []
    }
    private var note: String { sealed ? "" : detail?.note ?? visit.note }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !media.isEmpty {
                    MediaCarousel(items: media, height: 420) { opening = $0 }
                } else {
                    // No photos of their own: the place's picture, with its name on it.
                    ZoomLink(value: Route.place(visit.place)) {
                        SpotHero(place: visit.place, size: CGSize(width: 800, height: 600), detail: visit.place.kindLine, topInset: 80, credited: true, hasPhoto: $heroPhoto)
                            // Room for the name and the line under it at the largest text.
                            .frame(height: typeSize.isAccessibilitySize ? 460 : 300).clipped()
                    }
                    .buttonStyle(HeavyPressStyle(shrink: false))
                    .accessibilityHint("Opens \(visit.place.name)")
                }
                VStack(alignment: .leading, spacing: 24) {
                    if together || sealed { togetherHeading } else { heading }
                    if together, let o = outing { takes(o) } else if together, !sealed { verdictPill }
                    // Their take on its way: a steady stand-in, not a spinner, so nothing jumps when it lands.
                    if detail == nil && !failed {
                        PlaceholderLines(lines: 3).frame(height: 56, alignment: .top).transition(.opacity)
                    }
                    // What it was and the vibe, as one quiet row of words rather than two headed sections.
                    if !(occasions + otherVibes).isEmpty { vibeRow(occasions + otherVibes) }
                    if !dishes.isEmpty {
                        VisitDishes(items: dishes, title: String(localized: "What \(name) had"))
                    } else if let o = detail?.ordered?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("What \(name) had").font(.system(.headline)).foregroundStyle(Ember.ink)
                            Text(o).font(.system(.body)).foregroundStyle(Ember.ink)
                                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                        }
                    }
                    if !note.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            // Together, whose words they are isn't obvious any more.
                            if together { Text("\(name) said").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2) }
                            Text("\u{201C}\(note)\u{201D}").font(.system(.body)).foregroundStyle(Ember.ink)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    if !together { facts }
                    if together, let o = outing, let bill = o.bill { OutingBillCard(outing: o, bill: bill) }
                    if failed {
                        LoadFailedRow(title: String(localized: "Couldn't load the rest of \(name)'s visit.")) { await load() }
                            .transition(.opacity)
                    }
                    // Chilis and the conversation: one card, the box at the bottom of it.
                    VisitConversation(visitId: visit.id, fallback: detail?.social ?? visit.social).id("comments")
                    links
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 20)
                .padding(.bottom, Theme.clearTabBar)   // clear of the tab bar
            }
            .readableColumn()
            .staysPut()
        }
        .onChange(of: jump) { _, j in
            guard j > 0 else { return }
            withAnimation(Weight.fade) { proxy.scrollTo("comments", anchor: .top) }
        }
        }
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > (media.isEmpty ? 200 : 240) } action: { _, s in
            withAnimation(Weight.fade) { scrolled = s }
        }
        .background(Theme.ground)
        // At rest the photo runs to the top; once you scroll, a solid bar so the take isn't cut in half under the back button.
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
        .solidTopEdge(scrolled)
        // Over the picture the clock and the buttons are light on dark, whatever the mode, as on a place's page.
        .toolbarColorScheme(scrolled || onStreet ? nil : .dark, for: .navigationBar)
        .lightClock(!scrolled && !inSheet && !onStreet, shade: !media.isEmpty || heroPhoto)
        // The same back button as on a place's page: the system's was hard to see over a pale photo.
        .navigationBarBackButtonHidden(!inSheet)
        .background { if !inSheet { SwipeBack() } }
        .toolbar {
            HeroBarItem(placement: .topBarLeading) {
                Button { dismiss() } label: { HeroBarLabel(icon: inSheet ? "xmark" : "chevron.left", quiet: media.isEmpty && !heroPhoto && !scrolled, past: scrolled, street: onStreet) }
                    .accessibilityLabel(inSheet ? Text("Close") : Text("Back"))
                    .offset(x: -HeroBarLabel.inset)
            }
            // Once the picture is gone, the bar says where you are, as on a place's page.
            ToolbarItem(placement: .principal) {
                Text(visit.place.name).font(.system(.subheadline, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.87)
                    .frame(width: min(UIScreen.main.bounds.width - 160, 320))
                    .foregroundStyle(Ember.ink).multilineTextAlignment(.center).opacity(scrolled ? 1 : 0)
            }
        }
        .fullScreenCover(item: Binding(get: { opening.map(Opening.init) }, set: { opening = $0?.index })) { o in
            MediaViewer(items: media, start: o.index)
        }
        .sensoryFeedback(.selection, trigger: opening)
        .task { await load() }
        .task(id: outingId) { if let id = outingId { await AskAgain.until { await outings.get(id) != nil } } }
    }

    private struct Opening: Identifiable { let index: Int; var id: Int { index } }

    private func toComments() { jump += 1 }

    private func load() async {
        if AppConfig.demo { detail = Self.demo(visit); return }
        do {
            let d = try await FriendVisitDetail.load(visit.id, owner: visit.friend.id)
            if let s = d.visit.social { Reactions.shared.seed(visit.id, s) }
            withAnimation(Weight.fade) { detail = d.visit; failed = false }
        } catch {
            withAnimation(Weight.fade) { failed = true }
        }
    }

    /// Whose take, the place large, then their verdict as the page's headline: a card in the verdict's own colour.
    private var heading: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Avatar(friend: visit.friend, size: 36)
                    .overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2.5))
                Text("\(name)'s visit").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                Spacer(minLength: 8)
                socialButtons
            }
            if !media.isEmpty {
            ZoomLink(value: Route.place(visit.place)) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(visit.place.name).typo(.title).foregroundStyle(Ember.ink)
                            .lineLimit(3).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                        Text(visit.place.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 8)
                    EmberChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Opens \(visit.place.name)")
            }
            verdictCard
        }
    }

    private var verdictCard: some View {
        HStack(spacing: 16) {
            RatingMark(rating: rating, size: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(rating.word).typo(.section).foregroundStyle(Ember.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(dateLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    // One line where it nearly fits; larger text takes the lines it needs.
                    .lineLimit(typeSize > .large ? nil : 1).minimumScaleFactor(typeSize > .large ? 1 : 0.8).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(rating.color.opacity(0.13), in: RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name)'s verdict: \(rating.word), \(dateLine)")
    }

    private func vibeRow(_ words: [String]) -> some View {
        FlowLayout(spacing: 8) {
            ForEach(words, id: \.self) { w in
                Text(loc(w)).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .quiet(Capsule())
            }
        }
    }

    private var placeRow: some View {
        ZoomLink(value: Route.place(visit.place)) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(visit.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(visit.place.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                Spacer(minLength: 8)
                EmberChevron()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityHint("Opens \(visit.place.name)")
    }

    private var verdictPill: some View {
        HStack(spacing: 8) {
            RatingMark(rating: rating, size: 18)
            Text(rating.word).font(.system(.subheadline, weight: .semibold))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(rating.color.opacity(0.14), in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(name)'s verdict: \(rating.word)")
    }

    /// Quiet: a chili to give, and how many comments (tap to jump to them).
    private var socialButtons: some View {
        HStack(spacing: 4) {
            ChiliToggle(visitId: visit.id, fallback: detail?.social ?? visit.social, whose: "\(name)'s")
            Button { toComments() } label: { CommentCount(visitId: visit.id, fallback: detail?.social ?? visit.social) }
                .buttonStyle(.circle(.light))
                .accessibilityHint("Goes to the comments")
        }
    }

    // MARK: Together

    /// Everyone else at the table, by first name: Chili friends, then names typed in. Just them until it loads.
    private var others: [String] {
        guard let o = outing else { return [name] }
        let names = o.people.filter { $0.id != myId }.map(\.first) + o.guestNames
        return names.isEmpty ? [name] : names
    }

    private var togetherTitle: String {
        let n = others
        if n.count > 3 { return String(localized: "You and \(n.count) others") }
        // "You, Hana and Owen", never "You and Hana and Owen".
        if n.count > 1 { return Outing.list([String(localized: "You")] + n) }
        return String(localized: "You and \(Outing.list(n))")
    }

    /// Your face over theirs, overlapping: whose night it was, at a glance.
    private var faces: some View {
        let me: Friend? = Session.shared.user.map { Friend(id: $0.id, name: $0.displayName ?? String(localized: "You"), avatarVersion: $0.avatarVersion) }
        let them = (outing?.people.filter { $0.id != myId }.map(\.friend) ?? [visit.friend]).prefix(3)
        let all = (me.map { [$0] } ?? []) + Array(them)
        return HStack(spacing: -16) {
            ForEach(Array(all.enumerated()), id: \.offset) { i, f in
                Avatar(friend: f, size: 44)
                    .overlay(Circle().strokeBorder(Theme.ground, lineWidth: 3))
                    .zIndex(Double(all.count - i))
            }
        }
        .accessibilityHidden(true)
    }

    private var togetherHeading: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                faces
                Spacer(minLength: 8)
                socialButtons
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(togetherTitle).typo(.title).foregroundStyle(Ember.ink)
                    .lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(dateLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            placeRow
        }
    }

    /// Everyone's verdict side by side, you first, then one line on whether you agree.
    private func takes(_ o: Outing) -> some View {
        let all = o.takes
        return VStack(alignment: .leading, spacing: 12) {
            TakeGrid(takes: all)
            if let line = TableTake.agreement(all) {
                Text(line).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink2)
            }
            if o.invited {
                // You were tagged and haven't rated it: the page's one job is to get your take in.
                CreamButton(title: String(localized: "Add your rating"), icon: "plus") { AppRouter.shared.openOuting = OutingRef(id: o.id) }
                    .frame(maxWidth: .infinity)
                    .accessibilityHint("Rate it and it goes in your Passport too")
            }
        }
        .transition(.opacity)
    }

    private var dateLine: String {
        if let m = detail?.month ?? visit.month, let t = VisitMonth.text(m) {
            if let when = detail?.moment, !when.isEmpty { return "\(t), \(loc(when))" }
            return t
        }
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        let d = sameYear ? date.formatted(.dateTime.weekday(.wide).day().month(.wide)) : date.formatted(.dateTime.day().month(.wide).year())
        if let m = detail?.moment, !m.isEmpty { return "\(d), \(loc(m))" }
        return d
    }

    private func chips(_ title: String, _ words: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(.headline)).foregroundStyle(Ember.ink)
            FlowLayout(spacing: 8) {
                ForEach(words, id: \.self) { w in
                    Text(loc(w)).font(.system(.subheadline, weight: .medium))
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .quiet(Capsule())
                }
            }
        }
    }

    /// Went with and Paid, only when they share them.
    @ViewBuilder private var facts: some View {
        let rows: [(String, String, String)] = [
            (detail?.withNames ?? []).isEmpty ? nil : ("person.2.fill", String(localized: "Went with"), Outing.list(Outing.once(detail?.withNames ?? []))),
            (detail?.spend ?? "").isEmpty ? nil : ("creditcard.fill", String(localized: "Paid"), detail?.spend ?? ""),
        ].compactMap { $0 }
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: r.0).font(.system(.subheadline)).foregroundStyle(Ember.ink2).frame(width: 22)
                        Text(r.1).font(.system(.subheadline)).foregroundStyle(Ember.ink2).words()
                        Spacer(minLength: 12)
                        Text(r.2).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .lineBelow(i < rows.count - 1)
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Their take sold you: one tap puts the place on your Hit list.
            if !store.visited(visit.place) {
                let on = store.wantToGo.contains(visit.place)
                CreamButton(title: on ? String(localized: "On your Hit list") : String(localized: "Add to Hit list"), icon: on ? "checkmark" : "plus") {
                    // Saved as from them: the Hit list row says "From Priya".
                    store.wantFrom(visit)
                }
                .sensoryFeedback(.selection, trigger: on)
                .accessibilityHint(on ? "Takes it off your Hit list" : "Saves \(visit.place.name) to your Hit list")
            }
            passportLink
        }
    }

    private var passportLink: some View {
        ZoomLink(value: Route.friend(visit.friend)) {
            HStack(spacing: 12) {
                Avatar(friend: visit.friend, size: 32)
                Text("See \(name)'s profile").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Spacer(minLength: 8)
                EmberChevron()
            }
            .padding(16)
            .contentShape(Rectangle())
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
        .buttonStyle(.row)
        .padding(.top, 8)
    }

    /// Demo mode has no server: a believable visit from what the feed already has.
    static func demo(_ v: FriendVisit) -> FriendVisitDetail.Body {
        FriendVisitDetail.Body(visitId: v.id, place: nil, verdict: v.rating.rawValue, visitDate: v.visitDate, moment: "Dinner",
                               vibes: ["With friends", "Worth the wait"],
                               dishes: v.place.id == "cicheti" ? [.init(name: "Tiramisu", qty: 1), .init(name: "Ricotta Gnocchi", qty: 1), .init(name: "Negroni", qty: 2)] : DemoSpots.singapore
                                   ? [.init(name: "Buah keluak fried rice", qty: 1), .init(name: "Beef rendang", qty: 1), .init(name: "Kueh salat", qty: 2)]
                                   : [.init(name: "Fried chicken", qty: 1), .init(name: "Den salad", qty: 1), .init(name: "Foie gras monaka", qty: 2)],
                               ordered: nil, note: v.note, withNames: ["Arjun"], spend: nil, media: [], photosShared: false)
    }
}
