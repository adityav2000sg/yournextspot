import SwiftUI
import MapKit

// MARK: - Crews (R1): small groups of friends who eat out together. A shared list, a map of where the crew has been,
// a group taste match, and whose turn it is to pick.

struct CrewRef: Identifiable, Equatable { let id: String }

/// A place as the server sends it back: every field may be missing, so one odd row never sinks the whole crew.
struct LoosePlace: Decodable {
    var key: String?, name: String?, experience: String?, cuisine: String?, area: String?
    var city: String?, country: String?, lat: Double?, lng: Double?, applePlaceId: String?
    var place: Place? {
        guard let name, !name.isEmpty else { return nil }
        let e = experience.flatMap(Experience.init(rawValue:)) ?? .restaurant
        return Place(id: applePlaceId ?? key ?? name, name: name, experience: e, cuisine: cuisine ?? e.single, area: area ?? "",
                     lat: lat ?? 0, lng: lng ?? 0, city: city ?? "", country: country ?? "")
    }
}

struct CrewSummary: Decodable, Identifiable, Equatable {
    let id: String
    var name: String
    var members: [Friend]
    var places: Int
    var nextPicker: Friend?
}

struct CrewDetail: Decodable {
    struct Item: Decodable, Identifiable {
        let placeKey: String
        let place: Place
        let addedBy: String?
        var id: String { placeKey }
        private enum K: String, CodingKey { case placeKey, place, addedBy }
        init(placeKey: String, place: Place, addedBy: String?) { self.placeKey = placeKey; self.place = place; self.addedBy = addedBy }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            placeKey = try c.decode(String.self, forKey: .placeKey)
            let loose = try? c.decode(LoosePlace.self, forKey: .place)
            guard let p = loose?.place else { throw DecodingError.dataCorruptedError(forKey: .place, in: c, debugDescription: "No place") }
            place = p
            addedBy = try? c.decodeIfPresent(String.self, forKey: .addedBy)
        }
    }
    struct Pin: Decodable {
        let by: String
        let place: Place
        private enum K: String, CodingKey { case by, place }
        init(by: String, place: Place) { self.by = by; self.place = place }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            by = try c.decode(String.self, forKey: .by)
            guard let p = (try? c.decode(LoosePlace.self, forKey: .place))?.place, p.lat != 0 || p.lng != 0 else {
                throw DecodingError.dataCorruptedError(forKey: .place, in: c, debugDescription: "No place")
            }
            place = p
        }
    }
    struct Match: Decodable { let agreement: Int; let pairs: Int }

    let id: String
    var name: String
    var members: [Friend]
    var nextPicker: Friend?
    var list: [Item]
    var map: [Pin]
    var match: Match?
    /// You started it, so you may take somebody out.
    var yours: Bool?

    private enum K: String, CodingKey { case id, name, members, nextPicker, list, map, match, yours }
    init(id: String, name: String, members: [Friend], nextPicker: Friend?, list: [Item], map: [Pin], match: Match?) {
        self.id = id; self.name = name; self.members = members; self.nextPicker = nextPicker; self.list = list; self.map = map; self.match = match
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: K.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        members = (try? c.decode([Friend].self, forKey: .members)) ?? []
        nextPicker = try? c.decodeIfPresent(Friend.self, forKey: .nextPicker)
        list = (try? c.decode([Lossy<Item>].self, forKey: .list))?.compactMap(\.value) ?? []
        map = (try? c.decode([Lossy<Pin>].self, forKey: .map))?.compactMap(\.value) ?? []
        match = try? c.decodeIfPresent(Match.self, forKey: .match)
        yours = try? c.decodeIfPresent(Bool.self, forKey: .yours)
    }
    private struct Lossy<T: Decodable>: Decodable {
        let value: T?
        init(from d: Decoder) throws { value = try? T(from: d) }
    }
}

@MainActor
final class Crews: ObservableObject {
    static let shared = Crews()
    @Published private(set) var all: [CrewSummary] = []
    @Published private(set) var loadFailed = false
    @Published private(set) var details: [String: CrewDetail] = [:]
    @Published private(set) var detailFailed: Set<String> = []

    static let maxMembers = 20
    /// A crew just started with nobody picked: its page opens the share sheet with its link, once.
    var shareOnOpen: String?

    /// You, as a crew member.
    var me: Friend {
        if let u = Session.shared.user { return Friend(id: u.id, name: u.displayName ?? String(localized: "You"), avatarVersion: u.avatarVersion) }
        return Friend(id: "me", name: String(localized: "You"))
    }
    func isMe(_ f: Friend?) -> Bool { f?.id == me.id }

    /// Sign-out: the next person on this phone never sees the last one's crews.
    func reset() { all = []; details = [:]; loadFailed = false; detailFailed = []; shareOnOpen = nil }

    // MARK: Reads

    func load() async {
        if AppConfig.demo { seedDemo(); return }
        guard Session.shared.user != nil else { return }
        let who = Store.shared.owner
        struct Out: Decodable { let crews: [CrewSummary] }
        do {
            let r: Out = try await API.call("GET", "/crews")
            guard Store.shared.owner == who else { return }
            all = r.crews
            loadFailed = false
        } catch {
            // Called off because the page went away isn't a bad connection.
            if Store.shared.owner == who, !Task.isCancelled { loadFailed = true }
        }
    }

    func loadDetail(_ id: String) async {
        if AppConfig.demo { seedDemo(); return }
        let who = Store.shared.owner
        do {
            let d: CrewDetail = try await API.call("GET", "/crews/\(id)")
            guard Store.shared.owner == who else { return }
            details[id] = d
            detailFailed.remove(id)
            if let i = all.firstIndex(where: { $0.id == id }) {
                all[i].name = d.name; all[i].members = d.members; all[i].places = d.list.count; all[i].nextPicker = d.nextPicker
            }
        } catch {
            if Store.shared.owner == who, !Task.isCancelled { detailFailed.insert(id) }
        }
    }

    // MARK: Writes (each one says "Couldn't save. Retry" when it doesn't land)

    /// Returns the new crew's id.
    func create(name: String, memberIds: [String]) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if AppConfig.demo {
            let id = "demo-crew-\(UUID().uuidString.prefix(6))"
            let members = [me] + Store.shared.friends.filter { memberIds.contains($0.id) }
            details[id] = CrewDetail(id: id, name: name, members: members, nextPicker: me, list: [], map: [], match: nil)
            all.insert(CrewSummary(id: id, name: name, members: members, places: 0, nextPicker: me), at: 0)
            return id
        }
        struct Body: Encodable { let name: String; let memberIds: [String]; let link: Bool? }
        struct Out: Decodable { let id: String }
        var made: String?
        let ok = await Store.shared.saving(String(localized: "Couldn't start the crew.")) { [weak self] in
            let r: Out = try await API.call("POST", "/crews", body: Body(name: name, memberIds: memberIds, link: memberIds.isEmpty ? true : nil))
            made = r.id
            await self?.load()
        }
        return ok ? made : nil
    }

    func rename(_ id: String, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if AppConfig.demo { patch(id) { $0.name = name }; return }
        struct Body: Encodable { let name: String }
        await Store.shared.saving(String(localized: "Couldn't rename the crew.")) { [weak self] in
            let _: API.Empty = try await API.call("PUT", "/crews/\(id)", body: Body(name: name))
            await self?.loadDetail(id)
        }
    }

    func add(_ id: String, people: [String]) async {
        guard !people.isEmpty else { return }
        if AppConfig.demo {
            let more = Store.shared.friends.filter { people.contains($0.id) }
            patch(id) { d in d.members += more.filter { f in !d.members.contains(where: { $0.id == f.id }) } }
            return
        }
        struct Body: Encodable { let addIds: [String] }
        await Store.shared.saving(String(localized: "Couldn't add them to the crew.")) { [weak self] in
            let _: API.Empty = try await API.call("PUT", "/crews/\(id)", body: Body(addIds: people))
            await self?.loadDetail(id)
        }
    }

    func addPlace(_ id: String, _ place: Place) async {
        guard details[id]?.list.contains(where: { $0.placeKey == place.id }) != true else { return }
        let before = details[id]
        patch(id) { $0.list.insert(.init(placeKey: place.id, place: place, addedBy: self.me.id), at: 0) }
        if AppConfig.demo { return }
        struct Body: Encodable { let placeKey: String; let place: PlaceDTO }
        let ok = await Store.shared.saving(String(localized: "Couldn't add \(place.name) to the crew list.")) { [weak self] in
            let _: API.Empty = try await API.call("POST", "/crews/\(id)/list", body: Body(placeKey: place.id, place: PlaceDTO(place)))
            await self?.loadDetail(id)
        }
        if !ok, let before { details[id] = before }
    }

    func removePlace(_ id: String, _ item: CrewDetail.Item) async {
        let before = details[id]
        patch(id) { $0.list.removeAll { $0.placeKey == item.placeKey } }
        if AppConfig.demo { return }
        let ok = await Store.shared.saving(String(localized: "Couldn't take \(item.place.name) off the list.")) { [weak self] in
            let _: API.Empty = try await API.call("DELETE", "/crews/\(id)/list/\(item.placeKey)")
            await self?.loadDetail(id)
        }
        if !ok, let before { details[id] = before }
    }

    /// Whoever's turn it was has picked: the turn moves on.
    func picked(_ id: String) async {
        if AppConfig.demo {
            patch(id) { d in
                let i = d.members.firstIndex { $0.id == d.nextPicker?.id } ?? -1
                d.nextPicker = d.members.isEmpty ? nil : d.members[(i + 1) % d.members.count]
            }
            return
        }
        struct Out: Decodable { let nextPicker: Friend? }
        // Whose turn it says here: if somebody else at the table tapped it first, that turn is over and nobody is skipped.
        let was: [String: String] = details[id]?.nextPicker.map { ["was": $0.id] } ?? [:]
        await Store.shared.saving(String(localized: "Couldn't pass the turn on.")) { [weak self] in
            let r: Out = try await API.call("POST", "/crews/\(id)/picked", body: was)
            self?.patch(id) { $0.nextPicker = r.nextPicker }
        }
    }

    /// Returns whether you're out.
    func leave(_ id: String) async -> Bool {
        if AppConfig.demo { drop(id); return true }
        return await Store.shared.saving(String(localized: "Couldn't leave the crew.")) { [weak self] in
            let _: API.Empty = try await API.call("POST", "/crews/\(id)/leave", body: [String: String]())
            self?.drop(id)
        }
    }

    /// Somebody else out of it, by whoever started it.
    func takeOut(_ id: String, _ who: String) async {
        if AppConfig.demo { patch(id) { $0.members.removeAll { $0.id == who } }; return }
        struct Body: Encodable { let removeIds: [String] }
        await Store.shared.saving { [weak self] in
            let _: API.Empty = try await API.call("PUT", "/crews/\(id)", body: Body(removeIds: [who]))
            await self?.loadDetail(id)
        }
    }

    private func drop(_ id: String) {
        Chats.shared.drop("crew:" + id)
        all.removeAll { $0.id == id }
        details[id] = nil
    }

    /// Changes the crew here, and its row in Friends to match.
    private func patch(_ id: String, _ change: (inout CrewDetail) -> Void) {
        guard var d = details[id] else { return }
        change(&d)
        details[id] = d
        if let i = all.firstIndex(where: { $0.id == id }) {
            all[i].name = d.name; all[i].members = d.members; all[i].places = d.list.count; all[i].nextPicker = d.nextPicker
        }
    }

    // MARK: Demo (-demo): one crew of you and three friends, four places on its list, Priya to pick

    private var seeded = false
    private func seedDemo() {
        guard !seeded else { return }
        seeded = true
        let store = Store.shared
        let friends = store.friends
        guard !friends.isEmpty else { seeded = false; return }
        let members = [me] + friends.prefix(3)
        let picks = ["odette", "burnt-ends", "candlenut", "tippling"].map { DemoSpots.place($0) }
        let adders = members.map(\.id)
        let list = picks.enumerated().map { i, p in CrewDetail.Item(placeKey: p.id, place: p, addedBy: adders[i % adders.count]) }
        var pins: [CrewDetail.Pin] = store.visits.map { .init(by: me.id, place: $0.place) }
        pins += store.friendVisits.map { .init(by: $0.friend.id, place: $0.place) }
        let id = "demo-crew"
        let d = CrewDetail(id: id, name: "Thursday dinner lot", members: members, nextPicker: members.count > 1 ? members[1] : me,
                           list: list, map: pins, match: .init(agreement: 78, pairs: 6))
        details[id] = d
        details[id]?.yours = true
        all = [CrewSummary(id: id, name: d.name, members: d.members, places: d.list.count, nextPicker: d.nextPicker)]
    }
}

// MARK: - Friends: the Crews section (one card, a row per crew, and Start a crew)

struct CrewsSection: View {
    @ObservedObject private var crews = Crews.shared
    @ObservedObject private var chats = Chats.shared
    @EnvironmentObject var store: Store
    /// The page's own state: this section moves when your first friend turns up, and an open sheet mustn't close with it.
    @Binding var creating: Bool
    var onOpen: (String) -> Void
    private var pitch: String {
        store.friends.isEmpty ? String(localized: "Name it, drop one link in the group chat, and everyone's in. No friends needed yet.")
                              : String(localized: "The people you always eat with: a shared list, a group taste match and whose turn it is to pick")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Crews").typo(.section).foregroundStyle(Ember.ink)
                .accessibilityAddTraits(.isHeader)
            if crews.all.isEmpty && crews.loadFailed {
                LoadFailedRow(title: String(localized: "Couldn't load your crews.")) { await crews.load() }
            } else {
                EmberRowGroup {
                    ForEach(crews.all) { c in row(c) }
                    Button { creating = true } label: {
                        EmberRowLabel(icon: "person.3.fill", title: crews.all.isEmpty ? String(localized: "Start a crew") : String(localized: "Start another crew"),
                                      subtitle: crews.all.isEmpty ? pitch : nil, iconWidth: crews.all.isEmpty ? nil : 38)
                    }
                    .buttonStyle(.row)
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .plate(Corner.shape(Corner.card))
            }
        }
        .task { await crews.load() }
    }

    private func row(_ c: CrewSummary) -> some View {
        Button { onOpen(c.id) } label: {
            HStack(spacing: 16) {
                CrewPair(people: c.members)
                VStack(alignment: .leading, spacing: 4) {
                    Text(c.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2)
                    let said = Chats.isOn ? chats.line("crew:" + c.id, since: nil) : nil
                    Text(said?.words ?? subtitle(c)).font(.system(.subheadline, weight: said?.new == true ? .semibold : .regular)).foregroundStyle(said?.new == true ? Ember.ink : Ember.ink2)
                        .lineLimit(said == nil ? nil : 2).fixedSize(horizontal: false, vertical: true)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading).words()
                if chats.unread("crew:" + c.id) { Circle().fill(Ember.ember).frame(width: 10, height: 10).accessibilityLabel("New message") }
                EmberChevron()
            }
            .padding(.vertical, 12)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens the crew")
    }

    private func subtitle(_ c: CrewSummary) -> String {
        let turn: String? = c.nextPicker.map { crews.isMe($0) ? String(localized: "Your turn to pick") : String(localized: "\(TasteMatch.first($0.name))'s turn to pick") }
        let places = c.places == 0 ? nil : String(localized: "\(c.places) places on the list")
        return [turn, places].compactMap { $0 }.joined(separator: ", ").ifEmpty(String(localized: "\(c.members.count) of you"))
    }
}

/// The first two faces in the space of a row's icon, so a crew's name starts where every other row's words do.
struct CrewPair: View {
    let people: [Friend]
    var size: CGFloat = 38
    var ring = Theme.card
    var body: some View {
        ZStack {
            if people.count > 1 {
                Avatar(friend: people[0], size: size * 0.68).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                Avatar(friend: people[1], size: size * 0.68).padding(2).background(ring, in: Circle()).padding(-2)   // design-ok: a ring round a face
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            } else if let p = people.first {
                Avatar(friend: p, size: size)
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(people.map(\.name).joined(separator: ", "))
    }
}

/// Overlapping faces, with "+3" when there are more.
struct CrewFaces: View {
    let people: [Friend]
    var size: CGFloat = 30
    var ring: Color = Theme.ground
    var max = 4
    var body: some View {
        HStack(spacing: -size * 0.32) {
            ForEach(people.prefix(max), id: \.id) { f in
                Avatar(friend: f, size: size).overlay(Circle().strokeBorder(ring, lineWidth: 2))
            }
            if people.count > max {
                Text("+\(people.count - max)").font(.system(size: size * 0.36, weight: .bold)).foregroundStyle(Ember.ink)
                    .frame(width: size, height: size)
                    .background(Circle().fill(Ember.wash))
                    .overlay(Circle().strokeBorder(ring, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(people.map(\.name).joined(separator: ", "))
    }
}

// MARK: - Picking friends for a crew: a grid of faces

struct CrewPeopleGrid: View {
    let friends: [Friend]
    @Binding var chosen: Set<String>
    var limit: Int
    @State private var taps = 0
    var body: some View {
        // Each face sits 6 in from its column's edge: the first one lands on the page's margin.
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 70), spacing: 12, alignment: .leading)], alignment: .leading, spacing: 16) {
            ForEach(friends) { f in
                FriendPickFace(friend: f, on: chosen.contains(f.id)) {
                    taps += 1
                    withAnimation(Weight.fade) {
                        if chosen.contains(f.id) { chosen.remove(f.id) } else if chosen.count < limit { chosen.insert(f.id) }
                    }
                }
            }
        }
        .padding(.leading, -6)   // design-ok: takes back the 6 each face sits in
        .sensoryFeedback(.selection, trigger: taps)
    }
}

// MARK: - Start a crew: name it, pick friends, Start the crew

struct CrewCreateSheet: View {
    var onCreated: (String) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var crews = Crews.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var chosen: Set<String> = []
    @State private var saving = false
    @FocusState private var naming: Bool

    private var ready: Bool { !name.trimmingCharacters(in: .whitespaces).isEmpty && !saving }
    private var friends: [Friend] { Launch.has("-noFriends") && AppConfig.demo ? [] : store.friends }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    Text("The people you always end up eating with. You get a shared list, a map of where you've all been, and a fair rotation of who picks.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Name it")).accessibilityAddTraits(.isHeader)
                        TextField("Thursday dinner lot", text: $name)
                            .font(.system(.body, weight: .semibold))
                            .focused($naming)
                            .submitLabel(.done)
                            .onChange(of: name) { _, n in if n.count > 40 { name = String(n.prefix(40)) } }
                            .padding(.horizontal, 16).frame(minHeight: 52)
                            .quiet(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        EmberTitle(title: String(localized: "Who's in"), count: chosen.isEmpty ? nil : "\(chosen.count)").accessibilityAddTraits(.isHeader)
                        if friends.isEmpty {
                            Text("Name it, then drop the link in your group chat.")
                                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        } else {
                            Text("Pick friends now, or skip it and drop the link in your group chat.")
                                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                            CrewPeopleGrid(friends: friends, chosen: $chosen, limit: Crews.maxMembers - 1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle("Start a crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    EmberButton(title: saving ? String(localized: "Starting…") : String(localized: "Start the crew"), icon: "person.3.fill") { Task { await create() } }
                        .disabled(!ready)
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                }
                .bottomGround()
            }
        }
        .presentationBackground(Theme.ground)
        .onAppear { naming = true }
    }

    private func create() async {
        saving = true
        defer { saving = false }
        guard let id = await crews.create(name: name, memberIds: Array(chosen)) else { return }
        if chosen.isEmpty { crews.shareOnOpen = id }
        dismiss()
        onCreated(id)
    }
}

// MARK: - The crew page

struct CrewView: View {
    let crewId: String
    @EnvironmentObject var store: Store
    @ObservedObject private var crews = Crews.shared
    @Environment(\.dismiss) private var dismiss
    @State private var adding = false
    @State private var renaming = false
    @State private var addingPeople = false
    @State private var takingOut = false
    @State private var reporting = false
    @State private var confirmingLeave = false
    @State private var confirmingLinkOff = false
    @State private var leaving = false
    @State private var passing = false
    @State private var turns = 0
    /// Map points per point on screen, so faces that would land on each other become a count.
    @State private var mapScale: Double = 0
    @State private var mapWidth: CGFloat = 0

    private var crew: CrewDetail? { crews.details[crewId] }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let c = crew {
                    content(c, proxy: proxy).readableColumn()
                } else if crews.detailFailed.contains(crewId) {
                    LoadFailedRow(title: String(localized: "Couldn't load the crew.")) { await crews.loadDetail(crewId) }
                        .padding(.horizontal, Theme.margin).padding(.top, 20)
                } else {
                    ProgressView().tint(Ember.ink3).frame(maxWidth: .infinity).padding(.top, 48)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .background(Theme.ground)
        .navigationTitle(crew?.name ?? String(localized: "Crew"))
        .toolbar(.hidden, for: .tabBar)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .solidTopEdge()
        .toolbar {
            if let c = crew {
                ToolbarItem(placement: .topBarTrailing) { menu(c) }
            }
        }
        .task { await crews.loadDetail(crewId) }
        .task {
            guard crews.shareOnOpen == crewId else { return }
            crews.shareOnOpen = nil
            // Once the Start a crew sheet has gone: a share sheet can't open over one that's closing.
            try? await Task.sleep(for: .milliseconds(700))
            await crews.share(crewId)
        }
        .pullToRefresh { await crews.loadDetail(crewId) }
        .sheet(isPresented: $adding) { CrewAddPlaceSheet(crewId: crewId).environmentObject(store) }
        .sheet(isPresented: $renaming) { CrewRenameSheet(crewId: crewId, name: crew?.name ?? "") }
        .sheet(isPresented: $addingPeople) { CrewAddPeopleSheet(crewId: crewId).environmentObject(store) }
        .sheet(isPresented: $takingOut) { CrewTakeOutSheet(crewId: crewId) }
        .confirmationDialog("What's wrong with this crew?", isPresented: $reporting, titleVisibility: .visible) {
            ForEach(ReportReason.all, id: \.1) { label, reason in Button(label) { Task { await Chats.shared.report(crew: crewId, reason: reason) } } }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: turns)
    }

    @ViewBuilder private func content(_ c: CrewDetail, proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if confirmingLeave {
                leaveConfirm(c).padding(.bottom, 20).transition(.opacity).id("leave")
            }
            header(c)
            if c.members.count > 1 { CrewChatRow(crewId: crewId, name: c.name).padding(.top, 20) }
            // A crew that's still filling up: the link is the next thing to do.
            if c.members.count < 4 { CrewLinkButton(crewId: crewId).padding(.top, 20) }
            whoseTurn(c).padding(.top, 32)
            theList(c).padding(.top, 48)
            if !pins(c).isEmpty { theMap(c).padding(.top, 48) }
        }
        .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
        .animation(Weight.fade, value: confirmingLeave)
        .onChange(of: confirmingLeave) { _, on in if on { withAnimation(Weight.fade) { proxy.scrollTo("leave", anchor: .top) } } }
    }

    // MARK: Header: name, faces, group taste match (the taste match band, for the whole crew)

    private func header(_ c: CrewDetail) -> some View {
        let cream = Ember.cream
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 12) {
                CrewFaces(people: c.members, size: 44, ring: Ember.cream, max: 5)
                Text(c.members.count == 1 ? "Just you so far" : "\(c.members.count) of you")
                    .font(.system(.subheadline, weight: .semibold)).foregroundStyle(cream.opacity(0.78))
                Spacer(minLength: 0)
            }
            Text(c.name).typo(.large).foregroundStyle(cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 8) {
                Text("Group taste match").font(.system(.subheadline, weight: .semibold)).foregroundStyle(cream.opacity(0.78))
                if let m = c.match {
                    let v = TasteMatch.verdict(m.agreement)
                    Text("\(m.agreement)%").typo(.poster).monospacedDigit().foregroundStyle(cream)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(v.name).typo(.section).foregroundStyle(cream).fixedSize(horizontal: false, vertical: true)
                    Text("Based on places two or more of you have been.")
                        .font(.system(.footnote)).foregroundStyle(.white.opacity(0.62)).fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("Not enough places in common yet. Eat out together and it turns up.")
                        .typo(.group).foregroundStyle(cream).fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .background(Ember.yes, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }

    // MARK: Whose turn

    private func whoseTurn(_ c: CrewDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            EmberTitle(title: String(localized: "Whose turn")).accessibilityAddTraits(.isHeader)
            if let p = c.nextPicker {
                HStack(spacing: 16) {
                    Avatar(friend: p, size: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(crews.isMe(p) ? "Your turn to pick" : "\(TasteMatch.first(p.name))'s turn to pick")
                            .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(after(c).map { crews.isMe($0) ? String(localized: "Then you") : String(localized: "Then \(TasteMatch.first($0.name))") }
                             ?? String(localized: "Pick somewhere, then tap Picked"))
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    EmberButton(title: passing ? "…" : String(localized: "Picked"), height: 44, wide: false) {
                        turns += 1
                        Task { passing = true; await crews.picked(crewId); passing = false }
                    }
                    .disabled(passing)
                    .accessibilityHint("Passes the turn to the next person")
                }
                .padding(16)
                .plate(Corner.shape(Corner.card))
                .animation(Weight.fade, value: p.id)
            }
        }
    }

    private func after(_ c: CrewDetail) -> Friend? {
        guard c.members.count > 1, let i = c.members.firstIndex(where: { $0.id == c.nextPicker?.id }) else { return nil }
        return c.members[(i + 1) % c.members.count]
    }

    // MARK: The crew list

    private func theList(_ c: CrewDetail) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            EmberTitle(title: String(localized: "The list"), count: c.list.isEmpty ? nil : "\(c.list.count)").accessibilityAddTraits(.isHeader)
            EmberRowGroup {
                ForEach(c.list) { item in listRow(item, c) }
                Button { adding = true } label: {
                    HStack(spacing: 16) {
                        IconTile(icon: "plus").frame(width: c.list.isEmpty ? nil : 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Add a spot").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            if c.list.isEmpty {
                                Text("From your hit list, or search for any restaurant, café or bar").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            }
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading).words()
                        EmberChevron()
                    }
                    .padding(.vertical, 12).frame(minHeight: 60).contentShape(Rectangle())
                }
                .buttonStyle(.row)
            }
            .padding(.horizontal, 16).padding(.vertical, 4)
            .plate(Corner.shape(Corner.card))
        }
    }

    private func listRow(_ item: CrewDetail.Item, _ c: CrewDetail) -> some View {
        HStack(spacing: 12) {
            NavigationLink(value: Route.place(item.place)) {
                HStack(spacing: 16) {
                    PlaceThumb(place: item.place, size: CGSize(width: 120, height: 120), corner: 16).frame(width: 56, height: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                        if !item.place.subtitle.isEmpty { Text(item.place.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
                        if let by = addedBy(item, c) { Text(by).font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading).words()
                }
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            Menu {
                MenuItems {
                    Button(role: .destructive) { Task { await crews.removePlace(crewId, item) } } label: {
                        Label("Take off the list", systemImage: "minus.circle")
                    }
                    .tint(.red)
                }
            } label: {
                Image(systemName: "ellipsis").scaledFont(15, .bold, cap: 1.3).foregroundStyle(Ember.ink3)
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("More for \(item.place.name)")
        }
        .accessibilityAction(named: "Take off the list") { Task { await crews.removePlace(crewId, item) } }
    }

    private func addedBy(_ item: CrewDetail.Item, _ c: CrewDetail) -> String? {
        let by = item.addedBy.flatMap { id in c.members.first { $0.id == id } }
        return by.map { crews.isMe($0) ? String(localized: "Added by you") : String(localized: "Added by \(TasteMatch.first($0.name))") }
    }

    // MARK: The map: where the crew has been (members who share their spots)

    private struct MapPin: Identifiable { let id: String; let place: Place; let who: Friend }

    private func pins(_ c: CrewDetail) -> [MapPin] {
        var seen = Set<String>()
        var out: [MapPin] = []
        for p in c.map where out.count < 150 {
            guard seen.insert(p.place.id).inserted, let who = c.members.first(where: { $0.id == p.by }) else { continue }
            out.append(MapPin(id: p.place.id, place: p.place, who: who))
        }
        return out
    }

    /// Framed on the crew's busiest city, so one trip abroad doesn't zoom out to the planet.
    private func framing(_ all: [MapPin]) -> MapCameraPosition {
        let main = Dictionary(grouping: all, by: { $0.place.city }).max { $0.value.count < $1.value.count }?.value ?? all
        let lats = main.map(\.place.lat), lngs = main.map(\.place.lng)
        let span = max(0.04, min(40, max((lats.max() ?? 0) - (lats.min() ?? 0), (lngs.max() ?? 0) - (lngs.min() ?? 0)) * 1.4))
        let centre = CLLocationCoordinate2D(latitude: ((lats.max() ?? 0) + (lats.min() ?? 0)) / 2, longitude: ((lngs.max() ?? 0) + (lngs.min() ?? 0)) / 2)
        return .region(MKCoordinateRegion(center: centre, span: .init(latitudeDelta: span, longitudeDelta: span)))
    }

    private func theMap(_ c: CrewDetail) -> some View {
        let all = pins(c)
        return VStack(alignment: .leading, spacing: 12) {
            EmberTitle(title: String(localized: "Where you've been"), count: "\(all.count)").accessibilityAddTraits(.isHeader)
            Map(initialPosition: framing(all)) {
                ForEach(PinBunch.make(all.map(\.place), scale: mapScale) { _ in 32 }) { b in
                    Annotation(b.only?.name ?? "", coordinate: b.centre, anchor: .bottom) {
                        if let p = b.only, let who = all.first(where: { $0.id == p.id })?.who {
                            StandingPin(face: .paper, size: 32).overlay(alignment: .top) { Avatar(friend: who, size: 28).padding(.top, 2) }   // design-ok: a ring round a face
                        } else { StandingPin(face: .count(b.places.count)) }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { mapWidth = $0 }
            .onMapCameraChange { c in if mapWidth > 0 { mapScale = c.rect.width / mapWidth } }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .allowsHitTesting(false)
            .safeAreaPadding(.top, 16)   // a pin's head stands above its place
            .frame(height: 240)
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .accessibilityLabel("Map of \(all.count) places the crew has been")
            Text("Each face is who went. Only people who share their spots show up here.")
                .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: ••• and leaving

    private func menu(_ c: CrewDetail) -> some View {
        Menu {
            MenuItems {
                Button { Task { await crews.share(crewId) } } label: { Label("Send the link to the group chat", systemImage: "square.and.arrow.up") }
                    .disabled(c.members.count >= Crews.maxMembers)
                Button { renaming = true } label: { Label("Rename", systemImage: "pencil") }
                Button { addingPeople = true } label: { Label("Add people", systemImage: "person.badge.plus") }
                    .disabled(c.members.count >= Crews.maxMembers)
                if c.yours == true, c.members.count > 1 { Button { takingOut = true } label: { Label("Take someone out", systemImage: "person.badge.minus") } }
                Button { reporting = true } label: { Label("Report crew", systemImage: "flag") }
                Divider()
                Button(role: .destructive) { confirmingLinkOff = true } label: { Label("Turn off the link", systemImage: "link.badge.minus") }.tint(.red)
                Button(role: .destructive) { confirmingLeave = true } label: { Label("Leave crew", systemImage: "rectangle.portrait.and.arrow.right") }.tint(.red)
            }
        } label: {
            Image(systemName: "ellipsis").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel("Crew options")
        .confirmationDialog("Turn off the crew's link?", isPresented: $confirmingLinkOff, titleVisibility: .visible) {
            Button("Turn off the link", role: .destructive) { Task { await crews.turnOffLink(crewId) } }
            Button("Keep it on", role: .cancel) {}
        } message: { Text("Links already sent stop working. Everyone in the crew stays in, and you can send a new link any time.") }
    }

    private func leaveConfirm(_ c: CrewDetail) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Leave \(c.name)?").typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            Text(c.members.count <= 1 ? "You're the last one in, so the crew and its list go with you."
                                      : "The crew carries on without you. Someone can add you back later.")
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 16) {
                EmberButton(title: leaving ? String(localized: "Leaving…") : String(localized: "Leave crew"), height: 44, wide: false) {
                    Task {
                        leaving = true
                        let out = await crews.leave(crewId)
                        leaving = false
                        if out { dismiss() }
                    }
                }
                .disabled(leaving)
                TextLink(title: String(localized: "Stay"), chevron: false) { confirmingLeave = false }
                    .frame(minHeight: 44)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Ember.ember.opacity(0.5), lineWidth: 1))
    }
}

// MARK: - Add a place to the crew list: from your hit list, or any search

struct CrewAddPlaceSheet: View {
    let crewId: String
    @EnvironmentObject var store: Store
    @ObservedObject private var crews = Crews.shared
    @StateObject private var search = PlaceSearch()
    @Environment(\.dismiss) private var dismiss
    @State private var taps = 0

    private var onList: Set<String> { Set(crews.details[crewId]?.list.map(\.placeKey) ?? []) }

    var body: some View {
        NavigationStack {
            List {
                if search.query.trimmingCharacters(in: .whitespaces).count < 2 {
                    Section {
                        if store.wantToGo.isEmpty {
                            Text("Nothing on your hit list yet. Search for a place instead.")
                                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).listRowBackground(emberRow)
                        }
                        ForEach(store.wantToGo) { p in row(p) }
                    } header: { Text("From your hit list") }
                } else {
                    Section {
                        if search.items.isEmpty && !search.loading {
                            Text("No restaurants, cafés or bars by that name. Try fewer words.")
                                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).listRowBackground(emberRow)
                        }
                        ForEach(search.items, id: \.self) { item in row(Place(item: item)) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search restaurants, cafés and bars")
            .navigationTitle("Add to the crew list")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .sensoryFeedback(.selection, trigger: taps)
        }
        .presentationBackground(Theme.ground)
    }

    private func row(_ p: Place) -> some View {
        let on = onList.contains(p.id)
        return Button {
            taps += 1
            guard !on else { return }
            Task { await crews.addPlace(crewId, p) }
        } label: {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 88, height: 88), corner: 10).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                    Text(p.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2)
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").scaledFont(22, cap: 1.3)
                    .foregroundStyle(on ? Ember.ember : Ember.ink3)
                    .contentTransition(.symbolEffect(.replace))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(emberRow)
        .accessibilityLabel(on ? "\(p.name), on the crew list" : "Add \(p.name)")
    }
}

// MARK: - Rename

struct CrewRenameSheet: View {
    let crewId: String
    @State var name: String
    @ObservedObject private var crews = Crews.shared
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool

    var body: some View {
        let ready = !name.trimmingCharacters(in: .whitespaces).isEmpty
        NavigationStack {
            VStack(alignment: .leading, spacing: 20) {
                TextField("Crew name", text: $name)
                    .font(.system(.body, weight: .semibold))
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit { if ready { save() } }
                    .onChange(of: name) { _, n in if n.count > 40 { name = String(n.prefix(40)) } }
                    .padding(.horizontal, 16).frame(minHeight: 52)
                    .quiet(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                EmberButton(title: String(localized: "Save")) { save() }
                    .disabled(!ready)
                Spacer()
            }
            .padding(.horizontal, Theme.margin).padding(.top, 12)
            .background(Theme.ground)
            .navigationTitle("Rename the crew")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationDetents([.height(240)])
        .presentationBackground(Theme.ground)
        .onAppear { focused = true }
    }

    private func save() {
        let n = name
        dismiss()
        Task { await crews.rename(crewId, to: n) }
    }
}

// MARK: - Add people

struct CrewAddPeopleSheet: View {
    let crewId: String
    @EnvironmentObject var store: Store
    @ObservedObject private var crews = Crews.shared
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<String> = []

    var body: some View {
        let inCrew = Set(crews.details[crewId]?.members.map(\.id) ?? [])
        let free = store.friends.filter { !inCrew.contains($0.id) }
        let room = max(0, Crews.maxMembers - inCrew.count)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if room > 0 { CrewLinkButton(crewId: crewId) }
                    if free.isEmpty {
                        Text("Anyone who opens the link is in, friend or not. Every friend you've got is in already.")
                            .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text("Anyone who opens the link is in. Or add friends yourself: they get a notification that they're in.")
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        CrewPeopleGrid(friends: free, chosen: $chosen, limit: room)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
            }
            .background(Theme.ground)
            .navigationTitle("Add people")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !free.isEmpty {
                    VStack(spacing: 0) {
                        EmberButton(title: chosen.isEmpty ? String(localized: "Pick who to add") : String(localized: "Add \(chosen.count)"), icon: "person.badge.plus") {
                            let ids = Array(chosen)
                            dismiss()
                            Task { await crews.add(crewId, people: ids) }
                        }
                        .disabled(chosen.isEmpty).opacity(chosen.isEmpty ? 0.5 : 1)
                        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                    }
                    .bottomGround()
                }
            }
        }
        .presentationBackground(Theme.ground)
    }
}
