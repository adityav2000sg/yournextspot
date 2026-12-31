import MapKit
import SwiftUI

// MARK: - Where chats live: a row at the top of Friends, the page behind it, and Message on somebody's profile

struct ChatsPage: Hashable {}

/// At the top of Friends: every chat is behind it, with what was said last and how much of it is new.
struct ChatsRow: View {
    @ObservedObject private var chats = Chats.shared

    var body: some View {
        let latest = chats.talks.first, new = chats.unreadCount
        NavigationLink(value: ChatsPage()) {
            HStack(spacing: 16) {
                if let latest { ChatFace(chat: latest, size: 48).accessibilityHidden(true) } else { IconTile(icon: "bubble.left").frame(width: 48) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chats").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(line(latest)).font(.system(.subheadline, weight: new > 0 ? .medium : .regular)).foregroundStyle(new > 0 ? Ember.ink : Ember.ink2).lineLimit(2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).words()
                if new > 0 { UnreadCount(new) }
                EmberChevron()
            }
            .padding(.vertical, 12).frame(minHeight: 76).contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityValue(new > 0 ? String(localized: "\(new) new") : "")
        .accessibilityIdentifier("chats")
        .lineBelow()
    }

    private func line(_ f: Friend?) -> String {
        guard let f, let words = chats.line(f.id, since: nil, always: true)?.words else { return String(localized: "Message a friend or a crew") }
        // Your own words say "You" already, and a crew's say who.
        return f.crewId != nil || chats.rows[f.id]?.last.mine == true ? words : "\(f.short): \(words)"
    }
}

/// How many you haven't read.
struct UnreadCount: View {
    let n: Int
    init(_ n: Int) { self.n = n }
    var body: some View {
        Text(n > 99 ? "99+" : "\(n)").font(.system(.footnote, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.paper).lineLimit(1).fixedSize()
            .padding(.horizontal, 8).frame(minWidth: 24, minHeight: 24).background(Ember.yes, in: Capsule()).accessibilityHidden(true)
    }
}

extension Chats {
    /// Every chat with something in it, newest first.
    var talks: [Friend] {
        rows.values.sorted { $0.last.createdAt > $1.last.createdAt }.map { r in
            if let c = crews[r.friend.id] { return Friend(id: r.friend.id, name: c.name) }
            return Store.shared.friends.first { $0.id == r.friend.id } ?? r.friend
        }
    }
    /// Chats with something you haven't read, without the ones you've muted: the number the Friends tab and the app icon count too.
    /// How many messages that is stands on each chat's own row.
    var unreadCount: Int {
        let quiet = Set(Store.shared.friends.filter { $0.muted == true }.map(\.id)).union(crews.filter(\.value.muted).map(\.key))
        return rows.values.filter { $0.unread > 0 && !quiet.contains($0.friend.id) }.count
    }
    /// Friends and crews you could write to and haven't.
    var fresh: [Friend] {
        let quiet = crews.filter { rows[$0.key] == nil }.map { Friend(id: $0.key, name: $0.value.name) }
        return (Store.shared.friends.filter { rows[$0.id] == nil && canChat?.contains($0.id) != false } + quiet)
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    /// Friends whose Chili can't show a chat. Nobody until the server has said.
    var without: [Friend] {
        guard let canChat else { return [] }
        return Store.shared.friends.filter { rows[$0.id] == nil && !canChat.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
    /// Whether this friend can be written to. Not known counts as yes: the server has the last word.
    func reaches(_ f: Friend) -> Bool { rooms[f.id]?.canChat ?? canChat?.contains(f.id) ?? true }
}

/// Every chat, then everyone you could start one with, then whoever can't get them yet and how to reach them.
struct ChatsView: View {
    var open: (Route) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var chats = Chats.shared
    @State private var reaching: Friend?

    var body: some View {
        let talks = chats.talks, fresh = chats.fresh, without = chats.without
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if !talks.isEmpty {
                    VStack(spacing: 0) { ForEach(talks) { talk($0).lineBelow($0.id != talks.last?.id) } }
                }
                if !fresh.isEmpty {
                    part(talks.isEmpty ? String(localized: "Start a chat") : String(localized: "Start another chat")) {
                        ForEach(fresh) { f in
                            NavigationLink(value: Route.chat(f)) {
                                row(f, about(f)) { EmberChevron() }
                            }
                            .buttonStyle(.row).lineBelow(f.id != fresh.last?.id)
                            .accessibilityLabel("Message \(f.name)")
                        }
                    }
                }
                if !without.isEmpty {
                    part(String(localized: "Can't get chats yet")) {
                        ForEach(without) { f in
                            Button { reaching = f } label: {
                                row(f, about(f)) { Text("Invite").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link) }
                            }
                            .buttonStyle(.row).lineBelow(f.id != without.last?.id)
                            .accessibilityLabel("Invite \(f.name) to chat")
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle("Chats").navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .pullToRefresh { await chats.load(force: true) }
        .task { await chats.load() }
        .sheet(item: $reaching) { f in ReachSheet(friend: f) }
    }

    private func part(_ title: String, @ViewBuilder _ rows: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { rows() }
        }
    }

    private func talk(_ f: Friend) -> some View {
        let r = chats.rows[f.id], said = chats.line(f.id, since: nil, always: true), new = r?.unread ?? 0
        return NavigationLink(value: Route.chat(f)) {
            row(f, said?.words ?? "", new: new > 0) {
                VStack(alignment: .trailing, spacing: 4) {
                    if let at = r?.last.createdAt { Text(Self.when(at)).font(.system(.footnote)).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize() }
                    if new > 0 { UnreadCount(new) }
                }
            }
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityValue(new > 0 ? String(localized: "\(new) new") : "")
        .accessibilityIdentifier("chats.talk")
        .contextMenu {
            MenuItems {
                Button(f.crewId == nil ? "See profile" : "See the crew", systemImage: f.crewId == nil ? "person.crop.circle" : "person.2") { open(f.crewId.map(Route.crew) ?? Route.friend(f)) }
                if f.crewId == nil {
                    MuteButton(friend: f)
                } else {
                    let quiet = chats.crews[f.id]?.muted == true
                    Button(quiet ? "Unmute" : "Mute", systemImage: quiet ? "bell" : "bell.slash") { Task { await chats.mute(f, !quiet) } }
                }
            }
        }
    }

    private func row(_ f: Friend, _ line: String, new: Bool = false, @ViewBuilder _ end: () -> some View) -> some View {
        HStack(spacing: 12) {
            ChatFace(chat: f, size: 52).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if !line.isEmpty { Text(line).font(.system(.subheadline, weight: new ? .medium : .regular)).foregroundStyle(new ? Ember.ink : Ember.ink2).lineLimit(2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).words()
            end()
        }
        .padding(.vertical, 12).frame(minHeight: 76).contentShape(Rectangle())
    }

    /// Under somebody you haven't written to: something to write about.
    private func about(_ f: Friend) -> String {
        if let c = chats.crews[f.id] {
            if c.joined { return String(localized: "Nothing said yet") }
            return c.inIt.isEmpty ? String(localized: "Nobody has started it yet") : String(localized: "\(Outing.list(c.inIt.map(\.first))) in it. Join when you like.")
        }
        return ChatIdeas.both(f, store)
    }

    /// The time today, the weekday this week, then the date.
    static func when(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return d.formatted(date: .omitted, time: .shortened) }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: .now)).day ?? 0
        if days == 1 { return FriendListRow.agoAlone(d) }
        return days < 7 ? d.formatted(.dateTime.weekday(.wide)) : d.formatted(.dateTime.day().month(.abbreviated))
    }
}

// MARK: - Message, on a profile

/// Opens your chat with them. When their Chili can't show one, it offers a way to reach them instead of an empty page.
/// Nothing where chats are closed for you.
struct MessageButton: View {
    let friend: Friend
    @ObservedObject private var chats = Chats.shared
    @State private var reaching = false

    var body: some View {
        if Chats.isOn {
            Group {
                if chats.reaches(friend) || chats.rows[friend.id] != nil {
                    NavigationLink(value: Route.chat(friend)) { Text("Message") }
                } else {
                    Button("Message") { reaching = true }
                }
            }
            .buttonStyle(EmberButtonStyle(height: 52))
            .accessibilityLabel("Message \(FirstName.of(friend.name))")
            .accessibilityIdentifier("profile.message")
            .task { await chats.load() }
            .sheet(isPresented: $reaching) { ReachSheet(friend: friend) }
        }
    }
}

/// Somebody who can't get chats: why, and what you can do about it.
struct ReachSheet: View {
    let friend: Friend
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SnugSheet {
            VStack(alignment: .leading, spacing: 20) {
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }
                ReachThem(friend: friend)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .chosenAppearance()
    }
}

struct ReachThem: View {
    let friend: Friend
    @State private var picking = false
    @State private var place: Place?

    var body: some View {
        let first = FirstName.of(friend.name)
        VStack(alignment: .leading, spacing: 16) {
            Avatar(friend: friend, size: 72).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text("\(first) can't get chats yet").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                Text("Chats need the newest Chili, and they aren't open in the UK yet. Once \(first) has updated, you can write to each other here.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                ShareLink(item: ShareLinks.appStorePage, message: Text("Update Chili and we can chat in it.")) { Text("Ask \(first) to update") }
                    .buttonStyle(EmberButtonStyle(height: 52))
                    .accessibilityIdentifier("chat.reach")
                if let place {
                    // The place is chosen: its link goes through any app.
                    ShareLink(item: PlaceLink.url(place, nil), subject: Text(place.name), message: Text(PlaceLink.words(place))) { Text("Send \(place.name) as a link").multilineTextAlignment(.center) }
                        .buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                } else {
                    Button("Send a place as a link") { picking = true }.buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $picking) {
            PlaceChooser(title: String(localized: "Send a place"), first: first) { place = $0 }.environmentObject(Store.shared)
        }
    }
}

// MARK: - A chat with little in it

/// Places worth sending to somebody: what you both want first, then your Hit list.
@MainActor enum ChatIdeas {
    struct Idea: Identifiable { let place: Place, why: String; var id: String { place.id } }

    static func places(_ f: Friend, _ store: Store, _ most: Int = 4) -> [Idea] {
        var had = Set<String>(), out: [Idea] = []
        func add(_ p: Place, _ why: String) { if out.count < most, had.insert(p.id).inserted { out.append(Idea(place: p, why: why)) } }
        if f.crewId == nil {
            for w in Social.shared.bothWant where w.friends.contains(where: { $0.id == f.id }) { add(w.place.place, String(localized: "You both want to go")) }
        }
        for p in store.wantToGo { add(p, String(localized: "On your Hit list")) }
        return out
    }
    /// "You've both been to 14 places", or nothing when there are none.
    static func both(_ f: Friend, _ store: Store) -> String {
        let p = FriendProfiles.shared, n = max(p.bothCount(f) ?? 0, p.summary(f, store: store).bothBeen.count)
        return n == 0 ? "" : n == 1 ? String(localized: "You've both been to 1 place") : String(localized: "You've both been to \(n) places")
    }
}

/// The start of a chat: who it's with, and what you have in common.
struct ChatStart: View {
    let chat: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var profiles = FriendProfiles.shared
    @ObservedObject private var chats = Chats.shared

    var body: some View {
        let line = chat.crewId == nil ? ChatIdeas.both(chat, store) : Outing.list((chats.crews[chat.id]?.inIt ?? []).map(\.first))
        NavigationLink(value: chat.crewId.map(Route.crew) ?? Route.friend(chat)) {
            VStack(spacing: 12) {
                ChatFace(chat: chat, size: 88).accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(chat.name).typo(.section).foregroundStyle(Ember.ink)
                    if !line.isEmpty { Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                    Text(chat.crewId == nil ? "See profile" : "See the crew").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link).padding(.top, 4)
                }
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("chat.start")
    }
}

/// Nothing written yet: places to send, each with its own Send.
struct ChatFirstPlaces: View {
    let chat: Friend
    var choose: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var social = Social.shared

    var body: some View {
        let ideas = ChatIdeas.places(chat, store)
        VStack(alignment: .leading, spacing: 12) {
            if ideas.isEmpty {
                EmberButton(title: String(localized: "Send a place"), action: choose)
            } else {
                Text("Send a place").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(ideas) { i in
                        HStack(spacing: 12) {
                            PlaceThumb(place: i.place, size: CGSize(width: 112, height: 112), corner: 12).frame(width: 56, height: 56).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(i.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                Text(i.why).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            }
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).words()
                            Button("Send") { Chats.shared.send(i.place, link: nil, to: chat) }
                                .buttonStyle(.textLink).frame(minWidth: 44, minHeight: 44)
                                .accessibilityLabel("Send \(i.place.name) to \(chat.short)")
                        }
                        .padding(.vertical, 8).lineBelow()
                    }
                    Button(action: choose) { PlainRowLabel(title: String(localized: "Choose another place")) }.buttonStyle(.row)
                }
            }
        }
    }
}

#if !APPCLIP
/// Where a trip goes, on the real map: its cities with a line between them, or one city's places.
struct ChatTripMap: View {
    let stops: [ChatTrip.Stop]

    private var cities: [(name: String, at: CLLocationCoordinate2D)] {
        var order: [String] = [], by: [String: [ChatTrip.Stop]] = [:]
        for s in stops where s.lat != 0 || s.lng != 0 { if by[s.city] == nil { order.append(s.city) }; by[s.city, default: []].append(s) }
        return order.compactMap { c in
            guard let all = by[c], !all.isEmpty else { return nil }
            let n = Double(all.count)
            return (c, CLLocationCoordinate2D(latitude: all.map(\.lat).reduce(0, +) / n, longitude: all.map(\.lng).reduce(0, +) / n))
        }
    }

    var body: some View {
        GeometryReader { g in
            let cities = cities, one = cities.count == 1
            let ways = zip(cities, cities.dropFirst()).map { TripBuildMap.way(MKMapPoint($0.at), MKMapPoint($1.at)) }
            let spots = stops.filter { $0.lat != 0 || $0.lng != 0 }.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lng) }
            let rect = PinFrame.rect(one ? spots : ways.flatMap { $0 }.map(\.coordinate), in: g.size,
                                     clear: CGRect(x: 48, y: 28, width: max(80, g.size.width - 96), height: max(40, g.size.height - 28 - (one ? 36 : 56))))
            Map(initialPosition: .rect(rect), interactionModes: []) {
                ForEach(Array(ways.enumerated()), id: \.offset) { _, w in MapPolyline(points: w).stroke(Ember.ink, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)) }
                if one {
                    ForEach(Array(spots.enumerated()), id: \.offset) { _, p in Annotation("", coordinate: p, anchor: .center) { TripStop() } }
                } else {
                    ForEach(Array(cities.enumerated()), id: \.offset) { _, c in Annotation("", coordinate: c.at, anchor: .center) { TripStop(name: locCity(c.name)) } }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
        }
    }
}
#endif
