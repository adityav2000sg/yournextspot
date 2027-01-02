import SwiftUI

// MARK: - "Where on Thursday?": two to five places, one voice each, and the winner becomes the plan

struct ChatVote: Decodable, Identifiable, Equatable {
    struct Option: Decodable, Equatable, Identifiable {
        let placeKey: String
        let place: Place
        var voices: [String]
        var id: String { placeKey }
        private enum K: String, CodingKey { case placeKey, place, voices }
        init(placeKey: String, place: Place, voices: [String]) { self.placeKey = placeKey; self.place = place; self.voices = voices }
        init(from d: Decoder) throws {
            let c = try d.container(keyedBy: K.self)
            placeKey = try c.decode(String.self, forKey: .placeKey)
            guard let p = try c.decode(LoosePlace.self, forKey: .place).place else { throw DecodingError.dataCorruptedError(forKey: .place, in: c, debugDescription: "No place") }
            place = p
            voices = (try? c.decode([String].self, forKey: .voices)) ?? []
        }
    }
    let id: String
    let by: String
    let mine: Bool
    var day: String?
    var time: String?
    var winner: String?
    var options: [Option]

    func mine(_ me: String) -> String? { options.first { $0.voices.contains(me) }?.placeKey }
    /// The ones with the most, when anyone has voted.
    var best: [Option] { let top = options.map(\.voices.count).max() ?? 0; return top == 0 ? [] : options.filter { $0.voices.count == top } }
}

extension Chats {
    func vote(_ v: ChatVote, for key: String?, in chat: Friend) async {
        let me = Self.myId
        var new = v
        for i in new.options.indices { new.options[i].voices.removeAll { $0 == me }; if new.options[i].placeKey == key { new.options[i].voices.append(me) } }
        set(new, in: chat.id)
        guard !AppConfig.demo else { return }
        struct Body: Encodable {
            let placeKey: String?
            enum K: String, CodingKey { case placeKey }
            func encode(to e: Encoder) throws { var c = e.container(keyedBy: K.self); try c.encode(placeKey, forKey: .placeKey) }   // null takes it back
        }
        let kept = await Store.shared.saving { let _: API.Empty = try await API.call("PUT", "/chats/votes/\(v.id)", body: Body(placeKey: key)) }
        if !kept { set(v, in: chat.id) }
        await refresh(chat.id)
    }
    /// The winner becomes the plan. `pick` is only needed for a tie.
    func settle(_ v: ChatVote, pick: String?, in chat: Friend) async {
        if AppConfig.demo { demoSettle(v, pick ?? v.best.first?.placeKey, chat); return }
        struct Body: Encodable { let placeKey: String? }
        await Store.shared.saving { let _: API.Empty = try await API.call("POST", "/chats/votes/\(v.id)/settle", body: Body(placeKey: pick)) }
        await refresh(chat.id)
    }
}

/// The vote in the chat: a bar for each place, tap one to vote for it.
struct ChatVoteCard: View {
    let vote: ChatVote
    let chat: Friend
    var onUnsend: (() -> Void)?
    @ObservedObject private var chats = Chats.shared
    @State private var busy = false
    @State private var breaking = false

    private var me: String { Chats.myId }
    private var people: Int { 1 + (chat.crewId == nil ? 1 : chats.crews[chat.id]?.inIt.count ?? 0) }
    private var voted: Int { Set(vote.options.flatMap(\.voices)).count }
    private var over: Bool { vote.winner != nil }
    /// Whoever asked decides when it's over; anyone can once everybody has voted, or when they've gone.
    private var maySettle: Bool {
        !over && voted > 0 && (vote.mine || voted >= people || chats.crews[chat.id]?.inIt.contains { $0.id == vote.by } == false)
    }

    var body: some View {
        let top = max(1, vote.options.map(\.voices.count).max() ?? 1)
        VStack(alignment: .leading, spacing: 16) {
            Text(vote.day.map { String(localized: "Where on \(ChatDay.words($0, vote.time, kind: vote.options.first?.place.experience ?? .restaurant))?") } ?? String(localized: "Where to?"))
                .typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
            VStack(spacing: 12) { ForEach(vote.options) { o in option(o, top) } }
            if maySettle {
                CreamButton(title: vote.best.count > 1 ? String(localized: "Break the tie") : String(localized: "Go with \(vote.best.first?.place.name ?? "")")) {
                    if vote.best.count > 1 { breaking = true } else { settle(nil) }
                }
                .disabled(busy).accessibilityIdentifier("chat.vote.settle")
            } else if !over {
                Text(voted >= people ? "Everyone has voted" : "\(voted) of \(people) have voted").font(.system(.subheadline)).foregroundStyle(Ember.ink2).monospacedDigit()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .plate(Corner.shape(Corner.card))
        .contextMenu { if let onUnsend { MenuItems { Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive, action: onUnsend).tint(.red) } } }
        .confirmationDialog("It's a tie. Which one?", isPresented: $breaking, titleVisibility: .visible) {
            ForEach(vote.best) { o in Button(o.place.name) { settle(o.placeKey) } }
        }
        .sensoryFeedback(.selection, trigger: vote.mine(me))
        // Its own element, or the name goes to every button inside it.
        .accessibilityElement(children: .contain).accessibilityIdentifier("chat.vote")
    }

    private func settle(_ pick: String?) { Task { busy = true; await chats.settle(vote, pick: pick, in: chat); busy = false } }

    private func option(_ o: ChatVote.Option, _ top: Int) -> some View {
        let mine = o.voices.contains(me), won = vote.winner == o.placeKey
        let faces = o.voices.compactMap { id in id == me ? Crews.shared.me : chats.face(id, in: chat) }
        return Button { Task { await chats.vote(vote, for: mine ? nil : o.placeKey, in: chat) } } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 12) {
                    Text(o.place.name).font(.system(.body, weight: mine || won ? .semibold : .regular)).foregroundStyle(Ember.ink)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    if !faces.isEmpty { CrewFaces(people: faces, size: 24, ring: Theme.card, max: 3) }
                    Text("\(o.voices.count)").font(.system(.body, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink)
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Ember.wash)
                        Capsule().fill(over && !won ? Ember.ink3 : mine || won ? Ember.ember : Ember.ink2).frame(width: g.size.width * CGFloat(o.voices.count) / CGFloat(top))
                    }
                }
                .frame(height: 8)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(over)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(o.place.name)
        .accessibilityValue([String(localized: "\(o.voices.count) votes"), mine ? String(localized: "You voted for this") : nil, won ? String(localized: "The winner") : nil].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(over ? [] : .isButton)
        .accessibilityIdentifier("chat.vote.option")
    }
}

/// Making one: two to five places from the crew's list, your Hit list or a search, and a day if you have one.
struct VoteMaker: View {
    let chat: Friend
    var ask: ([Place], Date?) -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var crews = Crews.shared
    @StateObject private var search = PlaceSearch()
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: [Place] = []
    @State private var dated = false
    @State private var day = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    private static let most = 5

    private var crewList: [Place] { chat.crewId.flatMap { crews.details[$0]?.list.map(\.place) } ?? [] }

    var body: some View {
        let onList = Set(crewList.map(\.id)), typed = search.query.trimmingCharacters(in: .whitespaces).count > 1
        NavigationStack {
            List {
                if !chosen.isEmpty {
                    Section { ForEach(chosen) { p in row(p) } } header: { Text("\(chosen.count) of \(Self.most) picked") }
                }
                if typed {
                    Section { ForEach(search.items.map { Place(item: $0) }.filter { p in !chosen.contains { $0.id == p.id } }) { p in row(p) } }
                } else {
                    Section {
                        Toggle("Ask about a day", isOn: $dated.animation(Weight.fade)).frame(minHeight: 44)
                        if dated { DatePicker("Day", selection: $day, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date).frame(minHeight: 44) }
                    }
                    .listRowBackground(emberRow).tint(Ember.ember)
                    let mine = store.wantToGo.filter { !onList.contains($0.id) && !chosen.contains($0) }, theirs = crewList.filter { p in !chosen.contains { $0.id == p.id } }
                    if !theirs.isEmpty { Section { ForEach(theirs) { p in row(p) } } header: { Text("From the crew's list") } }
                    if !mine.isEmpty { Section { ForEach(mine) { p in row(p) } } header: { Text("From your hit list") } }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search restaurants, cafés and bars")
            .navigationTitle("Ask where to go").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                EmberButton(title: chosen.count < 2 ? String(localized: "Pick two to five places") : String(localized: "Ask the crew")) { dismiss(); ask(chosen, dated ? day : nil) }
                    .disabled(chosen.count < 2).accessibilityIdentifier("chat.vote.ask")
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
            }
            .task { if let id = chat.crewId, crews.details[id] == nil { await crews.loadDetail(id) } }
        }
        .presentationBackground(Theme.ground)
    }

    private func row(_ p: Place) -> some View {
        let on = chosen.contains { $0.id == p.id }
        return Button {
            withAnimation(Weight.fade) { if on { chosen.removeAll { $0.id == p.id } } else if chosen.count < Self.most { chosen.append(p) } }
        } label: {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 88, height: 88), corner: 10).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(p.searchLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: on ? "checkmark.circle.fill" : "circle").scaledFont(22, cap: 1.3).foregroundStyle(on ? Ember.ember : Ember.ink3)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!on && chosen.count >= Self.most)
        .listRowBackground(emberRow)
        .accessibilityLabel("Vote on \(p.name)").accessibilityAddTraits(on ? .isSelected : [])
    }
}
