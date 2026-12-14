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
        let moment: String?
        let vibes: [String]?
        let dishes: [Dish]?
        let ordered: String?
        let note: String?
        let withNames: [String]?
        let spend: String?
        let media: [Media]?
        let photosShared: Bool?
        var chilis: Int? = nil
        var chilied: Bool? = nil
        var comments: Int? = nil
        var social: VisitSocial? {
            chilis == nil && comments == nil ? nil : VisitSocial(chilis: chilis ?? 0, chilied: chilied ?? false, comments: comments ?? 0)
        }
    }
    let friend: Who
    let visit: Body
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
    let visit: FriendVisit
    @EnvironmentObject var store: Store
    @State private var detail: FriendVisitDetail.Body?
    @State private var failed = false
    @State private var opening: Int?
    @State private var scrolled = false
    /// Bumped by the comment count up top: scrolls down to the conversation.
    @State private var jump = 0

    private var name: String { visit.friend.name.split(separator: " ").first.map(String.init) ?? visit.friend.name }
    private var media: [MediaItem] {
        (detail?.media ?? []).compactMap { m in
            MediaFetch.resolve(m.url).map { MediaItem(id: m.id, kind: m.kind == "video" ? .video : .photo, url: $0) }
        }
    }
    private var rating: Rating { detail?.verdict.flatMap(Rating.init(rawValue:)) ?? visit.rating }
    private var date: Date { detail?.visitDate ?? visit.visitDate }
    private var vibes: [String] { detail?.vibes ?? [] }
    private var occasions: [String] { vibes.filter(VibeWords.isOccasion) }
    private var otherVibes: [String] { vibes.filter { !VibeWords.isOccasion($0) } }
    private var dishes: [OrderItem] {
        if let d = detail?.dishes, !d.isEmpty { return d.map { OrderItem(name: $0.name, qty: max(1, $0.qty ?? 1)) } }
        return []
    }
    private var note: String { detail?.note ?? visit.note }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if !media.isEmpty {
                    MediaCarousel(items: media, height: 420) { opening = $0 }
                }
                VStack(alignment: .leading, spacing: 26) {
                    heading
                    // Their take on its way: a steady stand-in, not a spinner, so nothing jumps when it lands.
                    if detail == nil && !failed {
                        PlaceholderLines(lines: 3).frame(height: 56, alignment: .top).transition(.opacity)
                    }
                    if !occasions.isEmpty { chips("What it was", occasions) }
                    if !otherVibes.isEmpty { chips("The vibe", otherVibes) }
                    if !dishes.isEmpty {
                        VisitDishes(items: dishes, title: "What \(name) had")
                    } else if let o = detail?.ordered?.trimmingCharacters(in: .whitespacesAndNewlines), !o.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("What \(name) had").font(.system(.headline)).foregroundStyle(Ember.ink)
                            Text(o).font(.system(.body)).foregroundStyle(Ember.ink)
                                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                                .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                    if !note.isEmpty {
                        Text("\u{201C}\(note)\u{201D}").font(.system(.title3)).italic().foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    facts
                    if failed {
                        LoadFailedRow(title: "Couldn't load the rest of \(name)'s visit.") { await load() }
                            .transition(.opacity)
                    }
                    // Chilis and the conversation: one card, the box at the bottom of it.
                    VisitConversation(visitId: visit.id, fallback: detail?.social ?? visit.social).id("comments")
                    links
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, media.isEmpty ? 64 : 22)
                .padding(.bottom, 130)   // clear of the tab bar
            }
        }
        .onChange(of: jump) { _, j in
            guard j > 0 else { return }
            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo("comments", anchor: .top) }
        }
        }
        .ignoresSafeArea(edges: media.isEmpty ? [] : .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > (media.isEmpty ? 10 : 240) } action: { _, s in
            withAnimation(.easeOut(duration: 0.2)) { scrolled = s }
        }
        .background(Theme.ground)
        // At rest the photo runs to the top; once you scroll, a solid bar so the take isn't cut in half under the back button.
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(scrolled ? .visible : .hidden, for: .navigationBar)
        .solidTopEdge()
        .fullScreenCover(item: Binding(get: { opening.map(Opening.init) }, set: { opening = $0?.index })) { o in
            MediaViewer(items: media, start: o.index)
        }
        .sensoryFeedback(.selection, trigger: opening)
        .task { await load() }
    }

    private struct Opening: Identifiable { let index: Int; var id: Int { index } }

    private func toComments() { jump += 1 }

    private func load() async {
        if AppConfig.demo { detail = Self.demo(visit); return }
        do {
            let d = try await API.call("GET", "/friends/\(visit.friend.id)/visits/\(visit.id)", as: FriendVisitDetail.self)
            if let s = d.visit.social { Reactions.shared.seed(visit.id, s) }
            withAnimation(.easeOut(duration: 0.2)) { detail = d.visit; failed = false }
        } catch {
            withAnimation(.easeOut(duration: 0.2)) { failed = true }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Avatar(friend: visit.friend, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(name)'s take").font(Typo.display(26)).tracking(-0.7).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.8)
                    Text(dateLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
            }
            ZoomLink(value: Route.place(visit.place)) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(visit.place.name).font(.system(.title3, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text(visit.place.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    Spacer(minLength: 8)
                    EmberChevron()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .accessibilityHint("Opens \(visit.place.name)")
            HStack(spacing: 4) {
                HStack(spacing: 6) {
                    RatingMark(rating: rating, size: 18)
                    Text(rating.word).font(.system(.subheadline, weight: .semibold))
                }
                .padding(.horizontal, 11).padding(.vertical, 6)
                .background(rating.color.opacity(0.14), in: Capsule())
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(name)'s verdict: \(rating.word)")
                Spacer(minLength: 8)
                // Quiet: a chili to give, and how many comments (tap to jump to them).
                ChiliToggle(visitId: visit.id, fallback: detail?.social ?? visit.social, whose: "\(name)'s")
                Button { toComments() } label: { CommentCount(visitId: visit.id, fallback: detail?.social ?? visit.social) }
                    .buttonStyle(.circle(.light))
                    .accessibilityHint("Goes to the comments")
            }
        }
    }

    private var dateLine: String {
        let sameYear = Calendar.current.isDate(date, equalTo: .now, toGranularity: .year)
        let d = sameYear ? date.formatted(.dateTime.weekday(.wide).day().month(.wide)) : date.formatted(.dateTime.day().month(.wide).year())
        if let m = detail?.moment, !m.isEmpty { return "\(d) · \(m)" }
        return d
    }

    private func chips(_ title: String, _ words: [String]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(.headline)).foregroundStyle(Ember.ink)
            FlowLayout(spacing: 8) {
                ForEach(words, id: \.self) { w in
                    Text(w).font(.system(.subheadline, weight: .medium))
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .emberSurface(Capsule())
                }
            }
        }
    }

    /// Went with and Paid, only when they share them.
    @ViewBuilder private var facts: some View {
        let rows: [(String, String, String)] = [
            (detail?.withNames ?? []).isEmpty ? nil : ("person.2.fill", "Went with", (detail?.withNames ?? []).joined(separator: ", ")),
            (detail?.spend ?? "").isEmpty ? nil : ("creditcard.fill", "Paid", detail?.spend ?? ""),
        ].compactMap { $0 }
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: r.0).font(.system(.subheadline)).foregroundStyle(Ember.ink2).frame(width: 22)
                        Text(r.1).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        Spacer(minLength: 12)
                        Text(r.2).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 13)
                    if i < rows.count - 1 { Divider().padding(.leading, 48) }
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var links: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Their take sold you: one tap puts the place on your Hit list.
            if !store.visited(visit.place) {
                let on = store.wantToGo.contains(visit.place)
                CreamButton(title: on ? "On your Hit list" : "I want to go", icon: on ? "checkmark" : "plus") {
                    store.undoable(on ? "Took \(visit.place.name) off your Hit list" : "Added \(visit.place.name) to your Hit list") {
                        store.setHitList(visit.place, on: !on)
                    }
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
                Text("See \(name)'s Passport").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Spacer(minLength: 8)
                EmberChevron()
            }
            .padding(14)
            .contentShape(Rectangle())
            .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.row)
        .padding(.top, 6)
    }

    /// Demo mode has no server: a believable visit from what the feed already has.
    private static func demo(_ v: FriendVisit) -> FriendVisitDetail.Body {
        FriendVisitDetail.Body(visitId: v.id, place: nil, verdict: v.rating.rawValue, visitDate: v.visitDate, moment: "Dinner",
                               vibes: ["With friends", "Worth the wait"],
                               dishes: DemoSpots.singapore
                                   ? [.init(name: "Buah keluak fried rice", qty: 1), .init(name: "Beef rendang", qty: 1), .init(name: "Kueh salat", qty: 2)]
                                   : [.init(name: "Fried chicken", qty: 1), .init(name: "Den salad", qty: 1), .init(name: "Foie gras monaka", qty: 2)],
                               ordered: nil, note: v.note, withNames: ["Arjun"], spend: nil, media: [], photosShared: false)
    }
}
