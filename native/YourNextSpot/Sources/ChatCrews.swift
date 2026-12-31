import SwiftUI

// MARK: - A crew's chat: something you come into, not something you're put in (server/src/routes/chats.ts)
//
// A chat is known by a friend's id, or by "crew:<id>". A crew's chat is held as a Friend with that id and the crew's name, so
// everything a chat with one person does (drafts, words that wait for a signal, answering from an alert) works for a crew too.

extension Friend {
    static func crew(_ id: String, _ name: String) -> Friend { Friend(id: "crew:" + id, name: name) }
    /// The crew this chat belongs to; nil for a person.
    var crewId: String? { Chats.crewId(id) }
    /// What to call this chat in a line: a first name, or the whole of a crew's.
    var short: String { crewId == nil ? FirstName.of(name) : name }
}

/// Somebody in a crew, and whether they're in its chat.
struct ChatPerson: Decodable, Equatable, Identifiable {
    let id: String
    let name: String
    var avatarVersion: Int64?
    /// In the chat. Not: they haven't joined it, their Chili is older, or chats aren't open where they are.
    var `in`: Bool
    /// Wrote something here and has left the crew.
    var left: Bool?
    var friend: Friend { Friend(id: id, name: name, avatarVersion: avatarVersion) }
    var first: String { FirstName.of(name) }
}

struct CrewChat: Equatable {
    let id: String
    var name: String
    var people: [ChatPerson]
    /// You've come into it.
    var joined: Bool
    /// Its alerts are off for you.
    var muted: Bool
    @MainActor var others: [ChatPerson] { people.filter { $0.id != Chats.myId && $0.left != true } }
    @MainActor var inIt: [ChatPerson] { others.filter(\.in) }
}

extension Chats {
    nonisolated static func crewId(_ key: String) -> String? { key.hasPrefix("crew:") ? String(key.dropFirst(5)) : nil }
    static var myId: String { Session.shared.user?.id ?? "me" }

    /// The other people a place in this chat is about: your friend, or whoever in the crew is in the chat.
    func others(_ chat: Friend) -> [Friend] {
        guard chat.crewId != nil else { return [chat] }
        return (crews[chat.id]?.people ?? []).filter { $0.id != Self.myId }.map(\.friend)
    }
    func face(_ id: String, in chat: Friend) -> Friend? {
        if chat.crewId == nil { return id == chat.id ? chat : nil }
        return crews[chat.id]?.people.first { $0.id == id }?.friend
    }
    /// Whoever a chat is with, by its id: a friend, or a crew whose chat you're in.
    func partner(_ id: String) -> Friend? {
        if let c = crews[id] { return c.joined ? Friend(id: id, name: c.name) : nil }
        return canChat?.contains(id) == true ? Store.shared.friends.first { $0.id == id } : nil
    }
    /// Everyone and every crew a place can go to in Chili: whoever you talk to most lately first, then by name.
    var partners: [Friend] {
        let all = Store.shared.friends.filter { canChat?.contains($0.id) == true } + crews.filter(\.value.joined).map { Friend(id: $0.key, name: $0.value.name) }
        return all.sorted { a, b in
            let x = rows[a.id]?.last.createdAt ?? .distantPast, y = rows[b.id]?.last.createdAt ?? .distantPast
            return x != y ? x > y : a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
    }

    // MARK: In, out, quiet

    func join(_ chat: Friend) async {
        guard let id = chat.crewId else { return }
        if AppConfig.demo { demoJoin(chat.id); return }
        await Store.shared.saving(String(localized: "Couldn't join the chat.")) { [weak self] in
            let _: API.Empty = try await API.call("POST", "/chats/crews/\(id)/join", body: [String: String]())
            await self?.refresh(chat.id)
            await self?.load(force: true)
        }
    }
    /// Out of the chat, still in the crew. Returns whether you are.
    func leaveChat(_ chat: Friend) async -> Bool {
        guard let id = chat.crewId else { return false }
        if AppConfig.demo { demoLeave(chat.id); return true }
        return await Store.shared.saving(String(localized: "Couldn't leave the chat.")) { [weak self] in
            let _: API.Empty = try await API.call("POST", "/chats/crews/\(id)/leave", body: [String: String]())
            self?.drop(chat.id)
            await self?.load(force: true)
        }
    }
    func mute(_ chat: Friend, _ on: Bool) async {
        guard let id = chat.crewId else { return }
        setMuted(chat.id, on)
        guard !AppConfig.demo else { return }
        struct Body: Encodable { let muted: Bool }
        let kept = await Store.shared.saving { let _: API.Empty = try await API.call("PUT", "/chats/crews/\(id)/mute", body: Body(muted: on)) }
        if !kept { setMuted(chat.id, !on) }
    }
    /// The whole crew: its name, who's in it and what's been said lately go to Chili's editors.
    func report(crew id: String, reason: String) async {
        struct Body: Encodable { let crewId: String; let reason: String }
        let ok = AppConfig.demo ? true : await Store.shared.saving(String(localized: "Couldn't send your report.")) {
            let _: API.Empty = try await API.call("POST", "/reports", body: Body(crewId: id, reason: reason))
        }
        if ok { Store.shared.banner = ReportReason.thanks(reason) }
    }
}

/// Before you've joined: who's in it, and what joining means. Nothing of what they say.
struct CrewChatDoor: View {
    let chat: Friend
    @ObservedObject private var chats = Chats.shared
    @State private var busy = false

    var body: some View {
        let inside = chats.crews[chat.id]?.inIt ?? []
        VStack(alignment: .leading, spacing: 16) {
            Text(inside.isEmpty ? "Start the chat" : "Join the chat").typo(.title).foregroundStyle(Ember.ink)
            if inside.isEmpty {
                Text("Nobody in \(chat.name) is in it yet. The others hear that you've started one, and join if they like.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            } else {
                CrewFaces(people: inside.map(\.friend), size: 44, max: 6)
                Text(inside.count == 1 ? "\(inside[0].first) is in it." : "\(Outing.list(inside.map(\.first))) are in it.")
                    .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text("You'll see what's said from now on, not what came before. Leave whenever you like and you're still in the crew.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            EmberButton(title: inside.isEmpty ? String(localized: "Start the chat") : String(localized: "Join the chat")) {
                Task { busy = true; await chats.join(chat); busy = false }
            }
            .disabled(busy).padding(.top, 4)
            .accessibilityIdentifier("chat.join")
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 24)
    }
}

/// Who's in the crew, and which of them read this chat.
struct CrewChatPeople: View {
    let chat: Friend
    @ObservedObject private var chats = Chats.shared
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let all = chats.crews[chat.id]?.others ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(all.filter(\.in) + all.filter { !$0.in }) { p in
                        NavigationLink(value: Route.friend(p.friend)) {
                            HStack(spacing: 16) {
                                Avatar(friend: p.friend, size: 40)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                    if !p.in { Text("Not in the chat").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                                }
                                Spacer(minLength: 0)
                                EmberChevron()
                            }
                            .padding(.vertical, 12).lineBelow().contentShape(Rectangle())
                        }
                        .buttonStyle(.row).accessibilityElement(children: .combine)
                    }
                    if all.contains(where: { !$0.in }) {
                        Text("Someone who isn't in the chat hasn't joined it, or can't: their Chili may need an update, or chats aren't open in their country yet.")
                            .font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 16)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.bottom, 24).readableColumn()
            }
            .background(Theme.ground)
            .navigationTitle("Who's in the chat").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .appDestinations()
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }
}

/// On the crew's page: its chat, with what was said last.
struct CrewChatRow: View {
    let crewId: String
    let name: String
    @ObservedObject private var chats = Chats.shared

    var body: some View {
        if Chats.isOn {
            let chat = Friend.crew(crewId, name), row = chats.rows[chat.id], c = chats.crews[chat.id]
            NavigationLink(value: Route.chat(chat)) {
                HStack(spacing: 16) {
                    IconTile(icon: "bubble.left")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The chat").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text(line(c, chat.id)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(2)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    if (row?.unread ?? 0) > 0 { Circle().fill(Ember.ember).frame(width: 10, height: 10).accessibilityLabel("New message") }
                    EmberChevron()
                }
                .padding(16).frame(minHeight: 60).contentShape(Rectangle())
            }
            .buttonStyle(.row)
            .plate(Corner.shape(Corner.card))
            .accessibilityIdentifier("crew.chat")
            .task { await chats.load() }
        }
    }

    private func line(_ c: CrewChat?, _ key: String) -> String {
        guard let c else { return "" }
        if c.joined { return chats.line(key, since: nil, always: true)?.words ?? String(localized: "Nothing said yet") }
        return c.inIt.isEmpty ? String(localized: "Nobody has started it yet") : String(localized: "\(Outing.list(c.inIt.map(\.first))) in it. Join when you like.")
    }
}

/// Take somebody out of the crew. Only whoever started it can.
struct CrewTakeOutSheet: View {
    let crewId: String
    @ObservedObject private var crews = Crews.shared
    @Environment(\.dismiss) private var dismiss
    @State private var asking: Friend?

    var body: some View {
        let people = (crews.details[crewId]?.members ?? []).filter { !crews.isMe($0) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("They lose the list, the map and the chat, and the crew's link won't let them back in. Only you can add them again. They aren't told.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.bottom, 12)
                    ForEach(people) { p in
                        HStack(spacing: 16) {
                            Avatar(friend: p, size: 40)
                            Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, alignment: .leading)
                            Button("Take out") { asking = p }.buttonStyle(.textLink).frame(minHeight: 44)
                                .accessibilityLabel("Take \(p.name) out")
                        }
                        .padding(.vertical, 12).lineBelow()
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.bottom, 24).readableColumn()
            }
            .background(Theme.ground)
            .navigationTitle("Take someone out").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .confirmationDialog(asking.map { String(localized: "Take \($0.name) out of the crew?") } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { p in
                Button("Take out", role: .destructive) { Task { await crews.takeOut(crewId, p.id) } }
            }
            .onChange(of: people.isEmpty) { _, none in if none { dismiss() } }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }
}
