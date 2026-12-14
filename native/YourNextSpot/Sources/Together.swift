import SwiftUI
import CoreLocation

// MARK: - Where should we go: pick friends, get a few places that suit all of you (POST /friends/together).
// Only friends who share their visits count. Nothing is stored and nothing is sent to them.

@MainActor
final class Together: ObservableObject {
    static let shared = Together()

    struct Love: Decodable, Hashable {
        let id: String
        let verdict: Int?
        init(id: String, verdict: Int?) { self.id = id; self.verdict = verdict }
        private enum K: String, CodingKey { case id, verdict }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            id = Together.idString(c, .id) ?? ""
            verdict = try? c.decodeIfPresent(Int.self, forKey: .verdict)
        }
    }

    struct Pick: Decodable, Identifiable {
        let place: Place
        let why: String
        /// Friend ids, or "me".
        let wants: [String]
        let loved: [Love]
        let been: Bool
        var id: String { place.id }

        init(place: Place, why: String, wants: [String] = [], loved: [Love] = [], been: Bool = false) {
            self.place = place; self.why = why; self.wants = wants; self.loved = loved; self.been = been
        }
        private enum K: String, CodingKey { case place, why, wants, loved, been }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            place = try c.decode(PlaceDTO.self, forKey: .place).place
            why = (try? c.decodeIfPresent(String.self, forKey: .why)) ?? ""
            wants = ((try? c.decodeIfPresent([Lossy<IDish>].self, forKey: .wants)) ?? []).compactMap(\.value?.id)
            loved = ((try? c.decodeIfPresent([Lossy<Love>].self, forKey: .loved)) ?? []).compactMap(\.value).filter { !$0.id.isEmpty }
            been = (try? c.decodeIfPresent(Bool.self, forKey: .been)) ?? false
        }
        /// Everyone this pick is about, wants first, without repeats.
        var people: [String] {
            var seen = Set<String>()
            return (wants + loved.map(\.id)).filter { seen.insert($0).inserted }
        }
    }

    /// A string or a number, as an id.
    private struct IDish: Decodable {
        let id: String
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let s = try? c.decode(String.self) { id = s } else { id = String(try c.decode(Int.self)) }
        }
    }
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }
    fileprivate nonisolated static func idString<K: CodingKey>(_ c: KeyedDecodingContainer<K>, _ k: K) -> String? {
        if let s = try? c.decodeIfPresent(String.self, forKey: k) { return s }
        if let n = try? c.decodeIfPresent(Int.self, forKey: k) { return String(n) }
        return nil
    }

    private struct Out: Decodable {
        let picks: [Pick]
        private enum K: String, CodingKey { case picks }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: K.self)
            picks = ((try? c.decodeIfPresent([Lossy<Pick>].self, forKey: .picks)) ?? []).compactMap(\.value)
        }
    }
    private struct Body: Encodable {
        let friendIds: [String]
        let kind: String?
        let lat: Double?
        let lng: Double?
        let city: String?
    }

    /// Kept between openings, so the picks are still there after looking at one.
    @Published var chosen: Set<String> = []
    @Published var kind: Experience?
    @Published private(set) var picks: [Pick]?
    @Published private(set) var busy = false
    @Published private(set) var error: String?
    /// Who the picks above were for.
    @Published private(set) var askedFor: [String] = []

    /// Sign-out: these were the last person's friends.
    func reset() { chosen = []; kind = nil; picks = nil; error = nil; askedFor = [] }

    func find(store: Store) async {
        let ids = store.friends.map(\.id).filter { chosen.contains($0) }
        guard !ids.isEmpty, !busy else { return }
        busy = true; defer { busy = false }
        error = nil
        if AppConfig.demo {
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.25)) { picks = Self.demo(ids, kind: kind); askedFor = ids }
            return
        }
        let here = await Here.shared.coordinate()
        let body = Body(friendIds: Array(ids.prefix(8)), kind: kind?.rawValue, lat: here?.latitude, lng: here?.longitude,
                        city: here == nil && !store.city.id.isEmpty ? store.city.name : nil)
        do {
            let out: Out = try await API.call("POST", "/friends/together", body: body, timeout: 30)
            withAnimation(.easeOut(duration: 0.25)) { picks = out.picks; askedFor = ids }
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Demo

    private static func demo(_ ids: [String], kind: Experience?) -> [Pick] {
        func p(_ id: String, _ name: String, _ e: Experience, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double) -> Place {
            Place(id: id, name: name, experience: e, cuisine: cuisine, area: area, lat: lat, lng: lng, city: "Singapore", country: "SG")
        }
        let has = { (id: String) in ids.contains(id) }
        let one = ids.first ?? "f-priya"
        let names = ["f-priya": "Priya", "f-arjun": "Arjun", "f-mei": "Mei"]
        let name = names[one] ?? "your friend"
        var all: [Pick] = [
            Pick(place: p("burnt-ends", "Burnt Ends", .restaurant, "Modern BBQ", "Dempsey", 1.3050, 103.8100),
                 why: has("f-priya") ? "On your hit list and Priya's" : "On your hit list, and \(name) hasn't been either",
                 wants: has("f-priya") ? ["me", "f-priya"] : ["me"]),
            Pick(place: p("candlenut", "Candlenut", .restaurant, "Peranakan", "Dempsey", 1.3045, 103.8115),
                 why: has("f-mei") ? "Mei loved it, and it's new to you" : "Friends rave about it, and it's new to you",
                 wants: ["me"], loved: has("f-mei") ? [Love(id: "f-mei", verdict: 5)] : []),
            Pick(place: p("atlas-bar", "Atlas", .bar, "Gin and champagne", "Bugis", 1.2995, 103.8576),
                 why: has("f-priya") ? "You and Priya both loved it" : "You loved it, and \(name) hasn't been",
                 loved: has("f-priya") ? [Love(id: "me", verdict: 5), Love(id: "f-priya", verdict: 5)] : [Love(id: "me", verdict: 5)], been: true),
            Pick(place: p("tippling", "The Tippling Club", .bar, "Cocktails", "Tanjong Pagar", 1.2790, 103.8415),
                 why: has("f-arjun") ? "On your hit list and Arjun's, a short walk away" : "On your hit list, a short walk away",
                 wants: has("f-arjun") ? ["me", "f-arjun"] : ["me"]),
            Pick(place: p("chye-seng", "Chye Seng Huat Hardware", .coffee, "Roastery", "Jalan Besar", 1.3112, 103.8608),
                 why: "On your hit list, and none of you have been", wants: ["me"]),
            Pick(place: p("tiong-bahru", "Tiong Bahru Bakery", .coffee, "Bakery café", "Tiong Bahru", 1.2846, 103.8300),
                 why: has("f-priya") ? "Priya would go back, and it's new to you" : "A friend would go back, and it's new to you",
                 loved: has("f-priya") ? [Love(id: "f-priya", verdict: 4)] : []),
            Pick(place: p("odette", "Odette", .restaurant, "Modern French", "Civic District", 1.2903, 103.8515),
                 why: has("f-arjun") ? "On your hit list and Arjun's, for a big night" : "On your hit list, for a big night",
                 wants: has("f-arjun") ? ["me", "f-arjun"] : ["me"]),
        ]
        if let kind { all = all.filter { $0.place.experience == kind } }
        return all
    }
}

// MARK: - The entry: a row on Home and Friends

struct WhereShouldWeGoRow: View {
    var action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; action() } label: {
            EmberRowLabel(icon: "person.2.fill", title: "Where should we go?",
                          subtitle: "Pick who's coming and get spots you'll all like")
                .padding(.horizontal, 14)
                .emberSurface(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.impact(weight: .light), trigger: taps)
        .accessibilityHint("Pick friends, then get a few places that suit all of you")
    }
}

// MARK: - The sheet

struct WhereShouldWeGoSheet: View {
    /// Friends already picked when the sheet opens (a friend's profile opens it with them in).
    var preselected: [String] = []
    var onOpen: (Place) -> Void
    init(preselected: [String] = [], onOpen: @escaping (Place) -> Void) {
        self.preselected = preselected; self.onOpen = onOpen
    }
    @EnvironmentObject var store: Store
    @ObservedObject private var together = Together.shared
    @ObservedObject private var profiles = FriendProfiles.shared
    @Environment(\.dismiss) private var dismiss
    @State private var taps = 0

    /// Friends who share their visits: only they can be matched.
    private var sharing: [Friend] { store.friends.filter { profiles.summary($0, store: store).sharing } }
    private var hidden: Int { store.friends.count - sharing.count }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    Text("Pick who's coming. We'll find places on your hit lists, and ones your friends loved that are new to the rest of you.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    who
                    kinds
                    VStack(alignment: .leading, spacing: 8) {
                        EmberButton(title: together.busy ? "Finding…" : "Find a place", icon: "sparkle.magnifyingglass") {
                            taps += 1
                            Task { await together.find(store: store) }
                        }
                        .disabled(together.chosen.isEmpty || together.busy)
                        if let e = together.error {
                            Text(e).font(.system(.footnote)).foregroundStyle(Ember.ink2)
                        }
                    }
                    results
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 8)
                .padding(.bottom, 40)
            }
            .background(Theme.ground)
            .navigationTitle("Where should we go?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .sensoryFeedback(.selection, trigger: taps)
        }
        .presentationBackground(Theme.ground)
        .task { await profiles.loadAll(store.friends) }
        .onAppear {
            if !preselected.isEmpty { together.chosen = Set(preselected.prefix(8)) }
            // Someone who stopped sharing (or isn't a friend any more) drops out of the picks.
            together.chosen = together.chosen.intersection(sharing.map(\.id))
        }
    }

    // MARK: Who's coming

    private var who: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                EmberTitle(title: "Who's coming", count: together.chosen.isEmpty ? nil : "\(together.chosen.count) of 8")
                    .accessibilityAddTraits(.isHeader)
            }
            if sharing.isEmpty {
                Text(store.friends.isEmpty ? "Add friends first. Their spots are what we match on."
                                           : "None of your friends share their spots yet. Once they do, you can pick them here.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(sharing) { f in person(f) }
                    }
                    .padding(.vertical, 4)
                }
                .scrollClipDisabled()
                if hidden > 0 {
                    Text("\(hidden) \(hidden == 1 ? "friend keeps" : "friends keep") their spots private, so \(hidden == 1 ? "isn't" : "aren't") here.")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink3)
                }
            }
        }
    }

    private func person(_ f: Friend) -> some View {
        let on = together.chosen.contains(f.id)
        return Button {
            taps += 1
            withAnimation(.easeOut(duration: 0.18)) {
                if on { together.chosen.remove(f.id) } else if together.chosen.count < 8 { together.chosen.insert(f.id) }
            }
        } label: {
            VStack(spacing: 8) {
                Avatar(friend: f, size: 58)
                    .overlay(Circle().strokeBorder(on ? Ember.ember : Color.clear, lineWidth: 3).padding(-5))
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 20, weight: .semibold))
                            .foregroundStyle(.white, Ember.ember)
                            .background(Circle().fill(Theme.ground).padding(2))
                            .offset(x: 4, y: 4)
                            .opacity(on ? 1 : 0)
                    }
                    .padding(5)
                Text(f.name.split(separator: " ").first.map(String.init) ?? f.name)
                    .font(.system(.footnote, weight: on ? .semibold : .regular))
                    .foregroundStyle(on ? Ember.ink : Ember.ink2)
                    .lineLimit(1)
            }
            .frame(minWidth: 70)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(f.name)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    // MARK: Kind

    private var kinds: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                kindChip(nil, "Any")
                ForEach(Experience.allCases) { e in kindChip(e, e.name) }
            }
        }
        .scrollClipDisabled()
    }

    private func kindChip(_ e: Experience?, _ label: String) -> some View {
        Button {
            taps += 1
            together.kind = e
            if together.picks != nil { Task { await together.find(store: store) } }
        } label: { Chip(text: label, selected: together.kind == e) }
            .buttonStyle(.plain)
            .accessibilityAddTraits(together.kind == e ? .isSelected : [])
    }

    // MARK: Results

    @ViewBuilder private var results: some View {
        if let picks = together.picks {
            VStack(alignment: .leading, spacing: 8) {
                EmberTitle(title: picks.isEmpty ? "Nothing yet" : "Try these", count: picks.isEmpty ? nil : "\(picks.count)")
                    .accessibilityAddTraits(.isHeader)
                if picks.isEmpty {
                    Text("No spot suits everyone yet. Try another kind, fewer people, or add a few places to your hit lists.")
                        .font(.system(.body)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    EmberRowGroup {
                        ForEach(picks) { p in pickRow(p) }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    private func pickRow(_ p: Together.Pick) -> some View {
        Button {
            dismiss()
            onOpen(p.place)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                PlaceThumb(place: p.place, size: CGSize(width: 64, height: 64), corner: 14)
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                    if !p.why.isEmpty {
                        Text(p.why).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    faces(p)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                EmberChevron()
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the spot")
    }

    /// Small overlapping avatars of who wants it or loved it.
    @ViewBuilder private func faces(_ p: Together.Pick) -> some View {
        let people = p.people.compactMap(friend)
        if !people.isEmpty {
            HStack(spacing: -6) {
                ForEach(people.prefix(6)) { f in
                    Avatar(friend: f, size: 22).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 2))
                }
            }
            .padding(.top, 2)
            .accessibilityLabel(people.map(\.name).joined(separator: ", "))
        }
    }

    private func friend(_ id: String) -> Friend? {
        if id == "me" {
            let u = Session.shared.user
            return Friend(id: u?.id ?? "me", name: u?.displayName ?? "You", avatarVersion: u?.avatarVersion)
        }
        return store.friends.first { $0.id == id }
    }
}
