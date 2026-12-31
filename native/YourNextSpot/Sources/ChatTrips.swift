import SwiftUI

// MARK: - A trip in a chat: its days and places, and what your friends add to it
//
// Places and days only. Whose tip a place was, and anything read from the calendar, never leaves the phone it's on.

struct ChatTrip: Decodable, Identifiable, Equatable {
    struct Stop: Codable, Equatable, Identifiable {
        let placeKey: String, name: String, kind: String
        var slot: Int?
        let city: String, country: String
        let lat: Double, lng: Double
        var id: String { placeKey }
        var place: Place {
            let e = Experience(rawValue: kind) ?? .restaurant
            return Place(id: placeKey, name: name, experience: e, cuisine: e.single, area: "", lat: lat, lng: lng, city: city, country: country)
        }
    }
    struct Day: Codable, Equatable, Identifiable { let day: String; var stops: [Stop]; var id: String { day } }
    struct Plan: Codable, Equatable {
        let title: String, first: String, last: String
        var days: [Day]
        var places: Int { Set(days.flatMap(\.stops).map(\.placeKey)).count }
    }
    /// A place a friend put in.
    struct Added: Decodable, Equatable, Identifiable {
        let placeKey: String
        let place: Place
        let day: String?
        let by: String
        /// Only in the answer for the trip's own page, which isn't in a chat.
        let name: String?
        var id: String { placeKey }
        private enum K: String, CodingKey { case placeKey, place, day, by, name }
        init(placeKey: String, place: Place, day: String?, by: String) { self.placeKey = placeKey; self.place = place; self.day = day; self.by = by; name = nil }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            placeKey = try c.decode(String.self, forKey: .placeKey)
            guard let p = try c.decode(LoosePlace.self, forKey: .place).place else { throw DecodingError.dataCorruptedError(forKey: .place, in: c, debugDescription: "No place") }
            place = p
            day = (try? c.decodeIfPresent(String.self, forKey: .day)) ?? nil
            by = try c.decode(String.self, forKey: .by)
            name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? nil
        }
    }
    let id: String
    let by: String
    let mine: Bool
    /// Your own trip's id, on your own card only.
    var tripId: String?
    /// Called off, or deleted by whoever planned it.
    var off: Bool
    var trip: Plan
    var stops: [Added]
    var places: Int { trip.places + stops.count }

    init(id: String, by: String, mine: Bool, tripId: String?, off: Bool, trip: Plan, stops: [Added]) {
        self.id = id; self.by = by; self.mine = mine; self.tripId = tripId; self.off = off; self.trip = trip; self.stops = stops
    }
    private enum K: String, CodingKey { case id, by, mine, tripId, off, trip, stops }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        by = try c.decode(String.self, forKey: .by)
        mine = try c.decode(Bool.self, forKey: .mine)
        tripId = try c.decodeIfPresent(String.self, forKey: .tripId)
        off = try c.decode(Bool.self, forKey: .off)
        trip = try c.decode(Plan.self, forKey: .trip)
        stops = try c.decode(Lossy<Added>.self, forKey: .stops).items
    }

    static func words(_ day: String) -> String {
        ChatDay.date(day, nil, kind: .restaurant)?.formatted(.dateTime.weekday(.wide).day().month(.wide)) ?? day
    }
    /// "4 to 8 March"
    var dates: String {
        guard let a = ChatDay.date(trip.first, nil, kind: .restaurant), let b = ChatDay.date(trip.last, nil, kind: .restaurant) else { return "" }
        return a < b ? (a..<b).formatted(.interval.day().month(.wide)) : a.formatted(.dateTime.day().month(.wide))
    }
}

extension Chats {
    func add(_ p: Place, day: String?, to t: ChatTrip, in chat: Friend) async {
        guard !t.trip.days.contains(where: { $0.stops.contains { $0.placeKey == p.id } }), !t.stops.contains(where: { $0.placeKey == p.id }) else {
            Store.shared.banner = String(localized: "\(p.name) is in it already."); return
        }
        var new = t
        new.stops.append(.init(placeKey: p.id, place: p, day: day, by: Self.myId))
        set(new, in: chat.id)
        if AppConfig.demo { demoStop(p, t.id, chat.id); return }
        struct Body: Encodable { let placeKey: String; let place: PlaceDTO; let day: String? }
        let kept = await Store.shared.saving(String(localized: "Couldn't add \(p.name) to the trip.")) {
            let _: API.Empty = try await API.call("POST", "/chats/trips/\(t.id)/stops", body: Body(placeKey: p.id, place: PlaceDTO(p), day: day))
        }
        if !kept { set(t, in: chat.id) }
        await refresh(chat.id)
    }
    func takeOff(_ s: ChatTrip.Added, from t: ChatTrip, in chat: Friend) async {
        var new = t
        new.stops.removeAll { $0.placeKey == s.placeKey }
        set(new, in: chat.id)
        guard !AppConfig.demo else { return }
        let kept = await Store.shared.saving { let _: API.Empty = try await API.call("DELETE", "/chats/trips/\(t.id)/stops/\(s.placeKey)") }
        if !kept { set(t, in: chat.id) }
        await refresh(chat.id)
    }
}

/// The trip in the chat. Tapping it opens its days.
struct ChatTripCard: View {
    let trip: ChatTrip
    let chat: Friend
    var onUnsend: (() -> Void)?
    @State private var open = false

    private var faces: [Place] { Array((trip.trip.days.flatMap(\.stops).map(\.place) + trip.stops.map(\.place)).prefix(3)) }

    var body: some View {
        Button { open = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                if !faces.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(faces) { p in Color.clear.overlay(PlaceThumb(place: p, size: CGSize(width: 400, height: 400), corner: 0)).clipped() }
                    }
                    .frame(height: 120).accessibilityHidden(true)
                }
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(trip.trip.title).typo(.section).foregroundStyle(Ember.ink)
                        Text(trip.dates).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        Text(trip.off ? String(localized: "This trip is off.") : String(localized: "\(trip.trip.days.count) days") + ", " + String(localized: "\(trip.places) places"))
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    EmberChevron()
                }
                .padding(16)
            }
            .opacity(trip.off ? 0.6 : 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .clipShape(Corner.shape(Corner.card))
        .plate(Corner.shape(Corner.card))
        .contextMenu { if let onUnsend { MenuItems { Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive, action: onUnsend).tint(.red) } } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("chat.trip")
        .sheet(isPresented: $open) { ChatTripPage(cardId: trip.id, chat: chat).environmentObject(Store.shared).chosenAppearance() }
    }
}

/// Its days, with who added what, and a way to add to it.
struct ChatTripPage: View {
    let cardId: String
    let chat: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var chats = Chats.shared
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var picked: Place?

    private var card: ChatTrip? { chats.rooms[chat.id]?.trips[cardId] }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let t = card {
                    VStack(alignment: .leading, spacing: 32) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(t.trip.title).typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                            Text(t.dates).font(.system(.body)).foregroundStyle(Ember.ink2)
                            Text(t.off ? String(localized: "This trip is off.") : t.mine ? String(localized: "Your trip. Changes you make in Trips show here.") : String(localized: "\(name(t.by)) is planning it. Add anywhere you'd go."))
                                .font(.system(.body)).foregroundStyle(Ember.ink2)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        ForEach(t.trip.days) { d in
                            section(ChatTrip.words(d.day), d.stops, t.stops.filter { $0.day == d.day }, t)
                        }
                        let loose = t.stops.filter { s in !t.trip.days.contains { $0.day == s.day } }
                        if !loose.isEmpty { section(String(localized: "Any day"), [], loose, t) }
                    }
                    .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32).readableColumn()
                }
            }
            .background(Theme.ground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let t = card, !t.off {
                    EmberButton(title: String(localized: "Add a place")) { picking = true }.accessibilityIdentifier("chat.trip.add")
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
                }
            }
            .sheet(isPresented: $picking) { PlaceChooser(title: String(localized: "Add a place"), first: "", action: String(localized: "Add")) { p in after { picked = p } }.environmentObject(store) }
            .confirmationDialog(picked.map { String(localized: "Which day for \($0.name)?") } ?? "", isPresented: Binding(get: { picked != nil }, set: { if !$0 { picked = nil } }), titleVisibility: .visible, presenting: picked) { p in
                if let t = card {
                    ForEach(t.trip.days.prefix(10)) { d in Button(ChatTrip.words(d.day)) { add(p, d.day, t) } }
                    Button("Any day") { add(p, nil, t) }
                }
            }
            .appDestinations()
            .onChange(of: card == nil) { _, gone in if gone { dismiss() } }
        }
        .presentationBackground(Theme.ground)
    }

    /// Once the sheet before it has gone: a question can't open over one that's closing.
    private func after(_ go: @escaping () -> Void) { Task { try? await Task.sleep(for: .milliseconds(600)); go() } }
    private func add(_ p: Place, _ day: String?, _ t: ChatTrip) { Task { await chats.add(p, day: day, to: t, in: chat) } }
    private func name(_ id: String) -> String { id == Chats.myId ? String(localized: "You") : chats.face(id, in: chat).map { FirstName.of($0.name) } ?? String(localized: "A friend") }

    private func section(_ title: String, _ stops: [ChatTrip.Stop], _ added: [ChatTrip.Added], _ t: ChatTrip) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
            if stops.isEmpty, added.isEmpty { Text("Nothing yet").font(.system(.body)).foregroundStyle(Ember.ink2).padding(.vertical, 8) }
            ForEach(stops) { s in row(s.place, nil) }
            ForEach(added) { a in
                row(a.place, a.by == Chats.myId ? String(localized: "Added by you") : String(localized: "Added by \(name(a.by))"))
                    .contextMenu {
                        if a.by == Chats.myId || t.mine { MenuItems { Button("Take it off", systemImage: "minus.circle", role: .destructive) { Task { await chats.takeOff(a, from: t, in: chat) } }.tint(.red) } }
                    }
                    .accessibilityAction(named: "Take it off") { if a.by == Chats.myId || t.mine { Task { await chats.takeOff(a, from: t, in: chat) } } }
            }
        }
    }
    private func row(_ p: Place, _ by: String?) -> some View {
        NavigationLink(value: Route.place(p)) {
            HStack(spacing: 16) {
                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(p.kindLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    if let by { Text(by).font(.system(.footnote)).foregroundStyle(Ember.ink2) }
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.row).lineBelow()
    }
}

#if !APPCLIP
extension BuiltTrip {
    /// What a chat gets of it.
    var forChat: ChatTrip.Plan {
        .init(title: String(title.prefix(200)), first: first.description, last: last.description, days: forAccount.days.prefix(60).map { d in
            .init(day: d.day.description, stops: d.meals.compactMap { m in
                guard let s = m.spot else { return nil }
                let p = s.place(in: m.city)
                return .init(placeKey: p.id, name: p.name, kind: p.experience.rawValue, slot: m.slot.rawValue, city: p.city, country: p.country, lat: p.lat, lng: p.lng)
            })
        })
    }
}

/// Trips that changed here and that the chats they're in haven't heard about yet: a trip is told once there's a connection.
@MainActor
enum ChatTrips {
    private static var key: String { "chats.trips." + Chats.myId }
    /// The id the server knows it by, and the one it has now.
    private static var waiting: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: key) as? [String: String] ?? [:] }
        set { if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set(newValue, forKey: key) } }
    }
    private static var sentKey: String { "chats.tripsSent." + Chats.myId }
    /// Those you've sent from this phone, by any id they've had. A trip nobody was sent costs no request.
    private static var sent: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: sentKey) }
    }
    static func wasSent(_ id: String) { if !AppConfig.demo { sent.insert(id) } }
    static func isSent(_ id: String) -> Bool { sent.contains(id) }

    static func changed(_ id: String, now: String? = nil) {
        guard !AppConfig.demo, API.token != nil, sent.contains(id) else { return }
        let new = now ?? id
        sent.insert(new)
        var w = waiting
        if let k = w.first(where: { $0.value == id })?.key { w[k] = new } else { w[id] = new }
        waiting = w
        Task { await flush() }
    }
    private static var busy = false
    static func flush() async {
        guard Chats.isOn, !busy, !waiting.isEmpty, API.token != nil else { return }
        busy = true
        defer { busy = false }
        struct Body: Encodable {
            let trip: ChatTrip.Plan?, tripId: String
            enum K: String, CodingKey { case trip, tripId }
            func encode(to e: Encoder) throws { var c = e.container(keyedBy: K.self); try c.encode(trip, forKey: .trip); try c.encode(tripId, forKey: .tripId) }   // null: it's off
        }
        let me = Chats.myId
        while let (old, new) = waiting.first {
            let t = BuiltTrips.shared.all.first { $0.id == new }
            let plan = t?.cancelled == nil ? t?.forChat : nil
            guard let s = try? await API.send("PUT", "/chats/my-trips/\(old)", body: Body(trip: plan, tripId: new)), s < 500, s != 429, Chats.myId == me else { return }
            // Changed again while it was on its way: once more, under the id it now has there.
            let now = waiting[old]
            waiting[old] = nil
            if let now, now != new || BuiltTrips.shared.all.first(where: { $0.id == now }) != t { waiting[new] = now }
        }
    }

    /// What friends added to a trip of yours, in every chat it's in.
    static func added(_ id: String) async -> [ChatTrip.Added] {
        guard Chats.isOn, sent.contains(id), API.token != nil else { return [] }
        struct R: Decodable { let stops: Lossy<ChatTrip.Added> }
        let r: R? = try? await API.call("GET", "/chats/my-trips/\(id)")
        return r?.stops.items ?? []
    }
}

/// From a trip's share button: which friend it goes to, or out of Chili as words.
struct SendTripSheet: View {
    let trip: BuiltTrip
    @ObservedObject private var chats = Chats.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let to = chats.partners
        SnugSheet {
            VStack(alignment: .leading, spacing: 20) {
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Send the trip").typo(.title).foregroundStyle(Ember.ink)
                    Text("They see the days and the places, and can add their own. Nothing from your calendar goes with it.")
                        .font(.system(.body)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 0) {
                    ForEach(to) { f in
                        Button { chats.send(trip.forChat, tripId: trip.id, to: f); ChatTrips.wasSent(trip.id); Store.shared.banner = String(localized: "Sent to \(f.short)"); dismiss() } label: {
                            HStack(spacing: 16) {
                                ChatFace(chat: f, size: 40)
                                Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                                EmberChevron()
                            }
                            .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
                        }
                        .buttonStyle(.row).lineBelow()
                        .accessibilityLabel("Send it to \(f.name)")
                    }
                    ShareLink(item: trip.words { _ in true }) {
                        HStack(spacing: 16) {
                            Image(systemName: "square.and.arrow.up").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).frame(width: 40, height: 40)
                            Text("Send another way").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                            EmberChevron()
                        }
                        .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
                    }
                    .buttonStyle(.row).accessibilityIdentifier("trip.share.out")
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 20).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await chats.load() }
    }
}

/// On the trip's own page: places friends added in a chat.
struct TripAddedByFriends: View {
    let trip: BuiltTrip
    @State private var added: [ChatTrip.Added] = []

    var body: some View {
        // A stack, not a Group: an empty Group isn't there, so its task never ran and what friends added never came.
        VStack(alignment: .leading, spacing: 0) {
            if !added.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Added by friends").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).padding(.bottom, 8)
                    ForEach(added) { a in
                        NavigationLink(value: Route.place(a.place)) {
                            HStack(spacing: 16) {
                                PlaceThumb(place: a.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(a.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                    Text([a.name.map { FirstName.of($0) }, a.day.map(ChatTrip.words)].compactMap { $0 }.joined(separator: ", ")).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(.vertical, 12).contentShape(Rectangle())
                        }
                        .buttonStyle(.row).lineBelow()
                    }
                }
                .accessibilityIdentifier("trip.added")
            }
        }
        .task(id: trip.id) { added = await ChatTrips.added(trip.id) }
    }
}
#endif

/// Who a chat is with, as a face: theirs, or the crew's first few.
struct ChatFace: View {
    let chat: Friend
    var size: CGFloat = 40
    @ObservedObject private var chats = Chats.shared
    var body: some View {
        let people = chat.crewId == nil ? [] : (chats.crews[chat.id]?.others.map(\.friend) ?? [])
        if people.count > 1 {
            CrewPair(people: people, size: size, ring: Theme.ground)
        } else {
            Avatar(friend: people.first ?? chat, size: size)
        }
    }
}
