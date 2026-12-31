import SwiftUI
import MapKit
import EventKit
import EventKitUI

// MARK: - The chat: you and one friend, about places

struct ChatView: View {
    let friend: Friend
    @EnvironmentObject var store: Store
    @ObservedObject private var chats = Chats.shared
    #if !APPCLIP
    @ObservedObject private var tab = TabStore.shared
    #endif
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var why: String?
    /// What the server turned down: the reason stays until you change it.
    @State private var turnedDown: String?
    @State private var picking = false
    @State private var dating: ChatCard?
    @State private var booking: ChatCard?
    @State private var adding: ChatCard?
    @State private var web: WebPage?
    @State private var reporting = false
    @State private var blocking = false
    @State private var searching = false
    /// What your next words answer, or the message of yours you're changing. Never both.
    @State private var answering: ChatMessage?
    @State private var editing: ChatMessage?
    /// Going to one message: it's brought to the middle and lights up for a moment.
    @State private var jump: String?
    @State private var lit: String?
    @State private var atEnd = true
    /// Things they said while you were reading further up.
    @State private var below = 0
    /// Counts each time the page has to go to the newest. A scroll position set to "bottom" twice is the same value, so the
    /// second time nothing moved and what you'd just sent stayed behind the keyboard.
    @State private var ends = 0
    @State private var gliding = false
    /// You're at the newest and haven't scrolled away. Whatever arrives or changes height, the page stays there: a bill that
    /// loads late, a card that grows, the keyboard. Only your own finger, or going to an older message, lets go of it.
    @State private var following = true
    /// On the way to an older message: nothing else moves the page until it's there, or you do.
    @State private var going = false
    @State private var edges = Edges()
    @State private var opened = Date.now
    @State private var sentToEnd = Date.distantPast
    private static let bottom = "chat.bottom"
    @FocusState private var typing: Bool

    private var first: String { FirstName.of(friend.name) }
    /// The friends list knows their newest name and photo; what opened this page may be older.
    private var person: Friend { store.friends.first { $0.id == friend.id } ?? friend }
    private var room: Chats.Room? { chats.rooms[friend.id] }
    private var waiting: [ChatOutgoing] { chats.outbox.filter { $0.friendId == friend.id } }
    private var started: Bool { !(room?.messages.isEmpty ?? true) || !waiting.isEmpty }
    /// The box is there as soon as we know they can read it, or once loading failed: with no signal the words wait and go later.
    private var canWrite: Bool { room != nil || started || chats.canChat != nil || chats.failed.contains(friend.id) }
    /// Their Chili can show this. Unknown counts as yes: the server has the last word.
    private var canChat: Bool { room?.canChat ?? chats.canChat?.contains(friend.id) ?? true }

    var body: some View {
        page
            .toolbar { header }
            .onAppear {
                chats.onScreen = friend.id
                if draft.isEmpty, editing == nil { draft = chats.draft(friend.id) }
                takeBack(chats.refused)   // turned down after you'd left
            }
            .onDisappear { if chats.onScreen == friend.id { chats.onScreen = nil } }
            .task(id: phase) { await watch() }
            .task { await bills() }
            .modifier(GoesWithTheAccount())
            .onChange(of: waiting.count) { _, _ in toEnd() }
            .onChange(of: room?.messages.last?.id) { old, _ in
                guard let m = room?.messages.last else { return }
                if !going, old == nil || atEnd || following { toEnd(gliding: old != nil) } else if !m.mine { below += 1 }
            }
            .onChange(of: typing) { _, on in if on { CursorToEnd.now(); if !going, atEnd || following { toEnd() } } }
            // Taken back while you were answering it: your words still go, on their own.
            .onChange(of: room?.messages.map(\.id)) { _, ids in
                if let a = answering, ids?.contains(a.id) == false { withAnimation(Weight.fade) { answering = nil } }
            }
            .sheet(isPresented: $searching) { ChatSearch(friend: person) { m in go(to: m.id) } }
            .onChange(of: chats.refused) { _, r in takeBack(r) }
            .sheet(isPresented: $picking) {
                PlaceChooser(title: String(localized: "Send a place"), first: first) { p in chats.send(p, link: nil, to: person) }.environmentObject(store)
            }
            .sheet(item: $dating) { c in
                DayChooser(card: c) { at, timed in Task { await chats.pick(c, at: at, timed: timed, with: person) } }
            }
            .sheet(item: $booking) { c in TableChooser(place: c.place) { url in web = WebPage(url: url) } }
            .sheet(item: $adding) { c in CalendarEntry(card: c, friend: person.name).ignoresSafeArea() }
            .sheet(item: $web) { w in SafariView(url: w.url).ignoresSafeArea() }
    }

    /// Words the server wouldn't take: back in the box with the reason, unless something new is there already.
    private func takeBack(_ r: Chats.Refused?) {
        guard let r, r.friendId == friend.id, editing == nil else { return }
        if draft.isEmpty { draft = r.text }
        turnedDown = draft
        withAnimation(Weight.fade) { why = r.why }
        chats.refused = nil
    }

    private func toEnd(gliding: Bool = true) { below = 0; going = false; following = true; sentToEnd = .now; self.gliding = gliding; ends += 1 }

    private var settledIn: Bool { Date.now.timeIntervalSince(opened) > 2 }

    private func keepUp() { if following, !going { toEnd(gliding: settledIn) } }
    private func endMoved(_ y: CGFloat) { edges.end = y; whereNow() }
    private func boxMoved(_ y: CGFloat) { edges.box = y; whereNow(); keepUp() }
    private func cameToRest(byHand: Bool) { if going { return }; if byHand || Date.now.timeIntervalSince(sentToEnd) > 1 { following = edges.left < 40 } }

    /// The down arrow comes when the end is well under the box. Measured on the screen itself: the scroll view's own numbers
    /// count the bars and the box differently from one iPhone size to the next, and the arrow stayed on a page that was at its end.
    private func whereNow() {
        let now = edges.left < 240
        guard now != atEnd else { return }
        withAnimation(Weight.fade) { atEnd = now; if now { below = 0 } }
    }

    /// To a message that may be further back than what's here.
    private func go(to id: String) {
        // Let go of the end first: the search page and its keyboard closing change the room, and that would pull the page back down.
        going = true; following = false; typing = false
        Task {
            guard await chats.reach(id, with: friend.id) else { going = false; following = atEnd; store.fail(String(localized: "That message isn't there any more.")); return }
            // The older ones have to be on the page before it can go to one. Asked for again while the keyboard finishes
            // closing, because that can stop the first one halfway.
            for wait in [150, 450, 500] {
                try? await Task.sleep(for: .milliseconds(wait))
                guard going else { return }
                jump = spot(id)
            }
            try? await Task.sleep(for: .milliseconds(600))
            going = false
        }
    }
    /// Where a message is on the page: a place's own line, or its card when that's where it shows.
    private func spot(_ id: String) -> String {
        let all = entries
        if all.contains(where: { $0.id == id }) { return id }
        if all.contains(where: { $0.id == "note-" + id }) { return "note-" + id }
        return room?.messages.first { $0.id == id }?.cardId.map { "card-" + $0 } ?? id
    }

    private var page: some View {
        ScrollViewReader { reader in
            scroll
            .onChange(of: ends) { _, _ in
                withAnimation(gliding ? Weight.settle : nil) { reader.scrollTo(Self.bottom, anchor: .bottom) }
                // Once more when the keyboard is up and the new words have their height.
                Task { try? await Task.sleep(for: .milliseconds(400)); if following { withAnimation(gliding ? Weight.settle : nil) { reader.scrollTo(Self.bottom, anchor: .bottom) } } }
            }
            .onChange(of: jump) { _, id in
                guard let id else { return }
                jump = nil; following = false
                withAnimation(Weight.settle) { reader.scrollTo(id, anchor: .center); lit = id }
                Task { try? await Task.sleep(for: .seconds(1.6)); if lit == id { withAnimation(Weight.fade) { lit = nil } } }
            }
        }
    }

    private var scroll: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if started {
                    if room?.more == true {
                        Button("Earlier") { Task { await chats.older(friend.id) } }.buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                    }
                    ForEach(entries) { e in entry(e).id(e.id) }
                    howFar
                    ForEach(waiting) { o in outgoing(o) }
                    if chats.seen[friend.id]?.typing == true { TypingBubble(first: first).transition(.opacity) }
                    ForEach(asks) { c in
                        HowWasIt(card: c, friend: person) { Task { await chats.pick(c, at: nil, timed: false, with: person) } }
                            .padding(.top, 8).transition(.opacity)
                    }
                } else if room == nil, chats.failed.contains(friend.id) {
                    LoadFailedRow(title: String(localized: "Couldn't load this chat.")) { await chats.refresh(friend.id) }.padding(.top, 24)
                } else if room == nil, Chats.isOn {
                    ProgressView().frame(maxWidth: .infinity, minHeight: 200)
                } else {
                    nothingYet
                }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 16)
            .readableColumn()
            .id(Self.bottom)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY.rounded() } action: { endMoved($0) }
        }
        .defaultScrollAnchor(.bottom, for: .initialOffset)
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .modifier(KeepsToTheEnd(changed: keepUp,
                                touched: { following = false; going = false },
                                settled: cameToRest))
        .overlay(alignment: .bottomTrailing) { if started, !atEnd { downButton } }
        .background(Theme.ground)
        #if !APPCLIP
        .safeAreaInset(edge: .top, spacing: 0) { if started { ChatTabLine(friend: person) } }
        #endif
        .safeAreaInset(edge: .bottom, spacing: 0) { if canWrite, canChat {
            composer.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY.rounded() } action: { boxMoved($0) }
        } }
        .navigationTitle(person.name)
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
    }

    @ToolbarContentBuilder private var header: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            NavigationLink(value: Route.friend(person)) {
                HStack(spacing: 8) {
                    Avatar(friend: person, size: 32)
                    Text(person.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens \(first)'s Passport")
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                MenuItems {
                    if started { Button("Search", systemImage: "magnifyingglass") { searching = true } }
                    MuteButton(friend: person)
                    Toggle(isOn: Binding(get: { chats.receipts }, set: { on in Task { await chats.setReceipts(on) } })) {
                        Label("Read receipts", systemImage: "eye")
                        Text("For all your chats. Off, you don't see theirs either.")
                    }
                    Button("Report", systemImage: "flag") { reporting = true }
                    Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = true }.tint(.red)
                }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
            .accessibilityLabel("More for \(person.name)")
            .confirmationDialog("What's wrong with \(person.name)'s account?", isPresented: $reporting, titleVisibility: .visible) {
                ForEach(ReportReason.all, id: \.1) { label, reason in
                    Button(label) { Task { await store.report(visit: nil, user: person, reason: reason) } }
                }
            }
            .confirmationDialog("Block \(person.name)? You'll stop being friends and won't see each other's visits.", isPresented: $blocking, titleVisibility: .visible) {
                Button("Block", role: .destructive) { Task { await store.block(person); dismiss() } }
            }
        }
    }

    /// What's open between you, at the same time as the messages and not after them: a slow answer, or a question from iOS over
    /// the chat, would leave a bill out.
    private func bills() async {
        async let shared: Void = OutingStore.shared.load()
        #if !APPCLIP
        await tab.load()
        #endif
        await shared
    }

    /// New things turn up while you're looking: every few seconds, slower once it's gone quiet.
    private func watch() async {
        guard phase == .active else { return }
        await chats.refresh(friend.id)
        await chats.read(friend.id)
        if settledIn { await bills() }   // back from another app; the first time they come on their own, below
        var quiet = 0, looks = 0
        while !Task.isCancelled, !AppConfig.demo {
            try? await Task.sleep(for: .seconds(quiet < 20 ? 2.5 : quiet < 60 ? 5 : 12))
            if Task.isCancelled { return }
            quiet = await chats.refresh(friend.id) || chats.seen[friend.id]?.typing == true ? 0 : quiet + 1
            looks += 1
            #if !APPCLIP
            // A share ticked off on the other phone turns up here too.
            if looks % 8 == 0 || !tab.loaded { await tab.load() }
            #endif
        }
    }

    // MARK: What's said, in order

    private struct Entry: Identifiable {
        enum What { case day(Date), card(ChatCard), note(String), bubble(ChatMessage)
            #if !APPCLIP
            case bill(TabPerson.Bill)
            #endif
        }
        let id: String
        let what: What
    }

    /// Each place shows once, whole, at the last thing that moved it on; before that it's a line saying what happened.
    private var entries: [Entry] {
        guard let room else { return [] }
        var latest: [String: String] = [:]
        for m in room.messages where m.what == .place || m.what == .day { if let c = m.cardId, room.cards[c] != nil { latest[c] = m.id } }
        var out: [Entry] = [], last: Date?
        #if !APPCLIP
        var bills = ChatBills.loose(friend.id, cards: Array(room.cards.values), since: room.messages.first?.createdAt)[...]
        #endif
        for m in room.messages {
            #if !APPCLIP
            while let b = bills.first, b.visitDate < m.createdAt { out.append(Entry(id: "bill-" + b.id, what: .bill(b))); bills.removeFirst() }
            #endif
            // When it was: at the start of a day, and after an hour's quiet.
            if last.map({ !Calendar.current.isDate($0, inSameDayAs: m.createdAt) || m.createdAt.timeIntervalSince($0) > 3600 }) ?? true {
                out.append(Entry(id: "day-\(m.id)", what: .day(m.createdAt)))
            }
            last = m.createdAt
            let card = m.cardId.flatMap { room.cards[$0] }
            switch m.what {
            case .text: out.append(Entry(id: m.id, what: .bubble(m)))
            case .place, .day:
                guard let card else { continue }
                if m.what == .day || latest[card.id] != m.id { out.append(Entry(id: "note-" + m.id, what: .note(note(m, card)))) }
                if latest[card.id] == m.id { out.append(Entry(id: "card-" + card.id, what: .card(card))) }
            case .want:
                if let card { out.append(Entry(id: m.id, what: .note(note(m, card)))) }
            case nil: continue
            }
        }
        #if !APPCLIP
        out += bills.map { Entry(id: "bill-" + $0.id, what: .bill($0)) }
        #endif
        return out
    }

    private func note(_ m: ChatMessage, _ c: ChatCard) -> String {
        switch m.what {
        case .place: m.mine ? String(localized: "You sent \(c.place.name)") : String(localized: "\(first) sent \(c.place.name)")
        case .want: m.mine ? String(localized: "You want to go to \(c.place.name) too") : String(localized: "\(first) wants to go to \(c.place.name) too")
        default: m.mine ? String(localized: "You picked a day for \(c.place.name)") : String(localized: "\(first) picked a day for \(c.place.name)")
        }
    }

    /// Nights that have been and gone, still waiting for your verdict.
    private var asks: [ChatCard] {
        (room?.cards.values.filter { ChatDay.over($0) && ChatPlans.visit($0) == nil } ?? []).sorted { ($0.day ?? "") < ($1.day ?? "") }
    }

    @ViewBuilder private func entry(_ e: Entry) -> some View {
        switch e.what {
        case .day(let d):
            Text("\(FriendListRow.agoAlone(Calendar.current.startOfDay(for: d))), \(d.formatted(date: .omitted, time: .shortened))").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                .frame(maxWidth: .infinity).padding(.vertical, 4)
        case .note(let t):
            Text(t).font(.system(.footnote)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.vertical, 4)
        case .card(let c):
            ChatPlaceCard(card: c, friend: person, onDay: { dating = c }, onBook: { booking = c }, onCalendar: { adding = c }, onUnsend: mineToTakeBack(c))
                .swipeToAnswer { if let m = room?.messages.last(where: { $0.cardId == c.id && $0.what == .place }) { answer(m) } }
        case .bubble(let m):
            said(m)
        #if !APPCLIP
        case .bill(let b):
            ChatBillCard(bill: b, friend: person)
        #endif
        }
    }

    // MARK: One message

    @ViewBuilder private func said(_ m: ChatMessage) -> some View {
        let marks = (m.reactions ?? []).filter { ChatFeeling(rawValue: $0.kind) != nil }
        VStack(alignment: m.mine ? .trailing : .leading, spacing: 4) {
            bubble(m.text ?? "", mine: m.mine, quoting: m.replyTo, edited: m.edited == true, lit: lit == m.id)
                .contextMenu {
                    MenuItems {
                        // One row of marks, then what else you can do.
                        ControlGroup {
                            ForEach(ChatFeeling.allCases) { f in
                                Button { Task { await chats.react(m, f, friendId: friend.id) } } label: { Label { Text(f.word) } icon: { f.icon } }
                            }
                        }
                        .controlGroupStyle(.compactMenu)
                        Section(m.createdAt.formatted(date: .abbreviated, time: .shortened)) {
                        Button("Reply", systemImage: "arrowshape.turn.up.left") { answer(m) }
                        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = m.text }
                        if Chats.canEdit(m) { Button("Edit", systemImage: "pencil") { change(m) } }
                        if m.mine {
                            Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive) { Task { await chats.unsend(m, friendId: friend.id) } }.tint(.red)
                        } else {
                            Menu {
                                ForEach(ReportReason.forWords, id: \.1) { label, reason in Button(label) { Task { await chats.report(m, reason: reason) } } }
                            } label: { Label("Report message", systemImage: "flag") }
                        }
                        }
                    }
                }
            if !marks.isEmpty {
                ReactionMarks(all: marks, first: first) { f in Task { await chats.react(m, f, friendId: friend.id) } }
                    .padding(.horizontal, 12).padding(.top, -12).transition(.opacity)
            }
            if let url = ChatWords.links(m.text ?? "").first?.url { ChatLinkRow(url: url, mine: m.mine) { open(url) } }
        }
        .frame(maxWidth: .infinity, alignment: m.mine ? .trailing : .leading)
        .swipeToAnswer { answer(m) }
        .accessibilityActions {
            Button("Reply") { answer(m) }
            if Chats.canEdit(m) { Button("Edit") { change(m) } }
        }
    }

    private func answer(_ m: ChatMessage) {
        stopEditing()
        withAnimation(Weight.fade) { answering = m }
        typing = true
    }
    /// The box holds the message; what was half-written there comes back afterwards.
    private func change(_ m: ChatMessage) {
        withAnimation(Weight.fade) { answering = nil; editing = m; why = nil }
        draft = m.text ?? ""
        typing = true
    }
    private func stopEditing() {
        guard editing != nil else { return }
        withAnimation(Weight.fade) { editing = nil; why = nil }
        draft = chats.draft(friend.id)
        takeBack(chats.refused)
    }

    /// A Reel opens where it lives; a page opens here, over the chat.
    private func open(_ url: URL) {
        if LinkTitles.isVideo(url) { UIApplication.shared.open(url) } else { web = WebPage(url: url) }
    }

    /// Whose words, and what they were, for the line above an answer.
    private func quoted(_ id: String) -> (who: String, words: String)? {
        guard let m = room?.messages.first(where: { $0.id == id }) else { return nil }
        return (m.mine ? String(localized: "You") : first, m.text ?? m.cardId.flatMap { room?.cards[$0]?.place.name } ?? "")
    }

    /// Under the last thing you said: how far it's got.
    @ViewBuilder private var howFar: some View {
        if waiting.isEmpty, let m = room?.messages.last(where: { $0.what == .text || $0.what == .place }), m.mine {
            let s = chats.seen[friend.id]
            Text(s?.read.map { $0 >= m.createdAt } == true ? "Seen" : s?.got.map { $0 >= m.createdAt } == true ? "Delivered" : "Sent")
                .font(.system(.footnote)).foregroundStyle(Ember.ink2)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, -4)
                .accessibilityIdentifier("chat.howfar")
        }
    }

    private var downButton: some View {
        IconCircle(icon: "arrow.down", label: below > 0 ? String(localized: "New messages below") : String(localized: "Go to the newest"), size: 44, overImagery: true) { toEnd() }
            .overlay(alignment: .topTrailing) {
                if below > 0 { Circle().fill(Ember.ember).frame(width: 12, height: 12) }
            }
            .padding(.trailing, Theme.margin).padding(.bottom, 12)
            .transition(.opacity)
    }

    /// The place message to take back, when it was yours.
    private func mineToTakeBack(_ c: ChatCard) -> (() -> Void)? {
        guard let m = room?.messages.last(where: { $0.cardId == c.id && $0.what == .place }), m.mine else { return nil }
        return { Task { await chats.unsend(m, friendId: friend.id) } }
    }

    private func bubble(_ text: String, mine: Bool, quoting: String? = nil, edited: Bool = false, lit: Bool = false) -> some View {
        let old: (id: String, words: (who: String, words: String)?)? = quoting.map { ($0, quoted($0)) }
        var about: [String] = []
        if let old {
            if let w = old.words { about.append(String(localized: "Answers \(w.who): \(w.words)")) } else { about.append(String(localized: "An earlier message")) }
        }
        if edited { about.append(String(localized: "Edited")) }
        return HStack(spacing: 0) {
            if mine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 8) {
                if let old {
                    Button { go(to: old.id) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            if let w = old.words {
                                Text(w.who).font(.system(.footnote, weight: .semibold))
                                Text(w.words).font(.system(.footnote)).lineLimit(2).multilineTextAlignment(.leading)
                            } else {
                                Text("An earlier message").font(.system(.footnote))
                            }
                        }
                        .padding(.leading, 12)
                        .overlay(alignment: .leading) { Capsule().frame(width: 4) }
                        .foregroundStyle(mine ? Ember.paper.opacity(0.85) : Ember.ink2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                Text(ChatWords.styled(text)).font(.system(.body)).foregroundStyle(mine ? Ember.paper : Ember.ink).tint(mine ? Ember.paper : Ember.link)
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.openURL, OpenURLAction { u in open(u); return .handled })
                if edited { Text("Edited").font(.system(.footnote)).foregroundStyle(mine ? Ember.paper.opacity(0.85) : Ember.ink2) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(mine ? AnyShapeStyle(Ember.yes) : AnyShapeStyle(Ember.wash), in: Corner.shape(Corner.tile))
            .overlay { Corner.shape(Corner.tile).strokeBorder(Ember.mark, lineWidth: 2).opacity(lit ? 1 : 0) }
            .contentShape(.contextMenuPreview, Corner.shape(Corner.tile))
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mine ? String(localized: "You: \(text)") : "\(first): \(text)")
        .accessibilityValue(about.joined(separator: ", "))
    }

    /// On its way, or not through yet.
    @ViewBuilder private func outgoing(_ o: ChatOutgoing) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            bubble(o.text ?? o.place?.name ?? "", mine: true, quoting: o.replyTo).opacity(o.failed ? 0.6 : 1)
            if o.failed {
                Button { chats.retry(friend.id) } label: {
                    Label("Not sent. Tap to try again.", systemImage: "exclamationmark.circle").font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.link)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu { MenuItems { Button("Don't send it", systemImage: "trash", role: .destructive) { chats.discard(o.id) }.tint(.red) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    // MARK: Nothing in it yet

    private var nothingYet: some View {
        VStack(alignment: .leading, spacing: 16) {
            if canChat {
                Text("Start with a place").typo(.title).foregroundStyle(Ember.ink)
                Text("Send \(first) somewhere you want to go, or just write below. It stays here, between you two.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                EmberButton(title: String(localized: "Choose a place")) { picking = true }.padding(.top, 4)
            } else {
                Text("\(first) can't get chats yet").typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text("Their Chili may need an update, or chats aren't open in their country yet. For now, open any place and send it as a link.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 24)
    }

    // MARK: The box

    private var composer: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let why {
                Label(why, systemImage: "exclamationmark.circle").font(.system(.footnote, weight: .medium)).foregroundStyle(Ember.mark)
                    .fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
            if let m = editing {
                ChatStrip(title: String(localized: "Editing"), words: m.text ?? "") { stopEditing() }.transition(.opacity)
            } else if let m = answering {
                ChatStrip(title: m.mine ? String(localized: "Answering yourself") : String(localized: "Answering \(first)"), words: quoted(m.id)?.words ?? "") { withAnimation(Weight.fade) { answering = nil } }
                    .transition(.opacity)
            }
            HStack(alignment: .bottom, spacing: 12) {
                IconCircle(icon: "mappin.and.ellipse", label: String(localized: "Send a place"), size: 44) { picking = true }
                HStack(alignment: .bottom, spacing: 0) {
                    TextField("", text: $draft, axis: .vertical)
                        .hint("Message", empty: draft.isEmpty)
                        .font(.system(.body)).lineLimit(1...6)
                        .focused($typing)
                        .padding(.vertical, 12)
                        .accessibilityIdentifier("chat.box")
                        .onChange(of: draft) { _, new in
                            if editing == nil {
                                if new != chats.draft(friend.id), !new.isEmpty { chats.typing(friend.id) }
                                chats.keepDraft(new, for: friend.id)
                            }
                            if why != nil, new != turnedDown { withAnimation(Weight.fade) { why = nil } }
                            if new.count > 1000 { draft = String(new.prefix(1000)) }
                        }
                    let empty = draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Button { send() } label: {
                        Image(systemName: editing == nil ? "arrow.up" : "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(empty ? Ember.ink3 : .white)
                            .frame(width: 34, height: 34)
                            .background { if empty { Circle().fill(Ember.wash) } else { EmberFill(shape: Circle(), glow: false) } }
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable).disabled(empty).accessibilityLabel(editing == nil ? Text("Send") : Text("Save"))
                }
                .padding(.leading, 16)
                .quiet(Corner.shape(Corner.card))
            }
        }
        .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 8)
        .readableColumn()
        .background(Theme.ground)
        .overlay(alignment: .top) { Hairline() }
    }

    private func send() {
        let t = draft
        if let m = editing {
            Task {
                // Not changed: the words stay in the box with the reason, so nothing you wrote is lost.
                let no = await chats.edit(m, to: t, friendId: friend.id)
                guard editing?.id == m.id else { return }
                if let no { turnedDown = draft; withAnimation(Weight.fade) { why = no } } else { stopEditing() }
            }
            return
        }
        let to = answering?.id
        draft = ""; why = nil
        withAnimation(Weight.fade) { answering = nil }
        chats.say(t, to: friend.id, replyTo: to)
    }
}

/// What a report can be about, the same everywhere.
enum ReportReason {
    /// A person, or something they posted.
    static var all: [(String, String)] {
        [(String(localized: "Inappropriate"), "inappropriate"), (String(localized: "Spam"), "spam"), (String(localized: "Harassment"), "harassment"),
         (String(localized: "Misleading"), "misleading"), (String(localized: "Shows me without my permission"), showsMe),
         (String(localized: "They're under 16"), "under16"), (String(localized: "This is illegal"), "illegal"),
         (String(localized: "A child is being harmed"), "child"), (String(localized: "Something else"), "other")]
    }
    /// A comment or a message.
    static var forWords: [(String, String)] { all.filter { $0.1 != "misleading" && $0.1 != showsMe } }
    static let showsMe = "shows-me"
    /// Said once it's sent.
    static func thanks(_ reason: String) -> String {
        reason == "child" ? String(localized: "Thank you. We look at these first. If a child is in danger now, call the police.")
            : String(localized: "Thanks. We'll look at it within 24 to 48 hours.")
    }
}

// MARK: - The place, and where the two of you have got to

struct ChatPlaceCard: View {
    let card: ChatCard
    let friend: Friend
    var onDay: () -> Void
    var onBook: () -> Void
    var onCalendar: () -> Void
    var onUnsend: (() -> Void)?
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var outings = OutingStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    private var me: String { session.user?.id ?? "me" }
    private var iWant: Bool { card.wants.contains(me) }
    private var theyWant: Bool { card.wants.contains(friend.id) }
    private var mine: Rating? { ChatPlans.visit(card)?.rating }
    private var over: Bool { ChatDay.over(card) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            picture
            VStack(alignment: .leading, spacing: 16) {
                ZoomLink(value: Route.place(card.place)) {
                    VStack(alignment: .leading, spacing: 4) {
                        FullName(card.place.name, step: .section).foregroundStyle(Ember.ink)
                        Text(card.place.kindLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                state
            }
            .padding(16)
        }
        .clipShape(Corner.shape(Corner.card))
        .plate(Corner.shape(Corner.card))
        .contextMenu {
            MenuItems {
                Button("Open in Maps", systemImage: "map") { UIApplication.shared.open(PlaceLink.url(card.place, nil)) }
                if card.day != nil, !over { Button("Change the day", systemImage: "calendar", action: onDay) }
                if iWant, card.day == nil { Button("I don't want to go", systemImage: "minus.circle") { Task { await Chats.shared.want(card, false, with: friend) } } }
                if let onUnsend { Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive, action: onUnsend).tint(.red) }
            }
        }
    }

    /// Its photo. With a Reel or a TikTok behind it, a play mark opens that.
    private var picture: some View {
        ZoomLink(value: Route.place(card.place)) {
            Color.clear.overlay(PlaceThumb(place: card.place, size: CGSize(width: 780, height: 400), corner: 0, hero: true)).frame(height: 168).clipped()
        }
        .buttonStyle(.plain)
        .accessibilityHidden(true)
        .overlay {
            if let link = card.link {
                Button { UIApplication.shared.open(link) } label: {
                    Image(systemName: Self.isVideo(link) ? "play.fill" : "link").scaledFont(20, .bold, cap: 1.2).foregroundStyle(.white)
                        .frame(width: 56, height: 56).background(GlassFill(shape: Circle(), dark: false))
                        .contentShape(Circle())
                }
                .buttonStyle(.circle)
                .accessibilityLabel(Self.isVideo(link) ? "Watch the video it came from" : "Open the page it came from")
            }
        }
        .sameInBothModes()
    }
    private static func isVideo(_ u: URL) -> Bool {
        let h = u.host()?.lowercased() ?? ""
        return ["instagram.com", "tiktok.com", "youtube.com", "youtu.be"].contains { h == $0 || h.hasSuffix("." + $0) }
    }

    @ViewBuilder private var state: some View {
        if over {
            results
        } else if let day = card.day {
            VStack(alignment: .leading, spacing: 16) {
                Text(ChatDay.words(day, card.time, kind: card.place.experience)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                pair {
                    if card.place.experience != .coffee { Button("Book a table", action: onBook).buttonStyle(.cream) }
                    Button("Add to calendar", action: onCalendar).buttonStyle(.quiet)
                }
            }
        } else if iWant, theyWant {
            VStack(alignment: .leading, spacing: 16) {
                faces("You both want to go")
                CreamButton(title: String(localized: "Pick a day"), action: onDay)
            }
        } else if iWant {
            faces("Waiting for \(FirstName.of(friend.name))")
        } else {
            VStack(alignment: .leading, spacing: 16) {
                faces(theyWant ? "\(FirstName.of(friend.name)) wants to go" : "\(FirstName.of(friend.name)) says go")
                EmberButton(title: String(localized: "I want to go")) { Task { await Chats.shared.want(card, true, with: friend) } }
            }
        }
    }

    private func pair(@ViewBuilder _ buttons: () -> some View) -> some View {
        let layout = typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        return layout { buttons() }
    }

    private func faces(_ words: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: -8) {
                if theyWant || !iWant { Avatar(friend: friend, size: 30) }
                if iWant { MyFace(size: 30) }
            }
            Text(words).font(.system(.body, weight: .medium)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    /// Been: both verdicts, once yours is in. Until then only the question under the chat asks.
    @ViewBuilder private var results: some View {
        if let mine {
            VStack(spacing: 12) {
                verdict(String(localized: "You"), mine) { MyFace(size: 30) }
                verdict(FirstName.of(friend.name), ChatPlans.theirs(card, friend)) { Avatar(friend: friend, size: 30) }
                #if !APPCLIP
                ChatPlaceBill(card: card, friend: friend)
                #endif
            }
        } else if let day = card.day {
            Text(ChatDay.words(day, card.time, kind: card.place.experience)).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func verdict(_ who: String, _ r: Rating?, @ViewBuilder _ face: () -> some View) -> some View {
        HStack(spacing: 12) {
            face()
            Text(who).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
            Spacer(minLength: 8)
            if let r {
                Text(r.word).font(.system(.body)).foregroundStyle(Ember.ink)
                RatingMark(rating: r, size: 24)
            } else {
                Text("Hasn't said yet").font(.system(.body)).foregroundStyle(Ember.ink2)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// The night's been and gone: five verdicts, right there. Theirs stays hidden until yours is in.
struct HowWasIt: View {
    let card: ChatCard
    let friend: Friend
    var didntGo: () -> Void
    @ObservedObject private var outings = OutingStore.shared
    @State private var picked: Rating?

    var body: some View {
        let first = FirstName.of(friend.name)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("How was \(card.place.name)?").typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(ChatPlans.invite(card, friend) != nil ? "\(first) has answered. You'll both see once you have too." : "\(first) only sees yours after giving theirs.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            VerdictButtons(picked: picked) { r in
                picked = r
                Haptics.verdictSaved()
                Task {
                    try? await Task.sleep(for: .seconds(0.45))
                    withAnimation(Weight.settle) { ChatPlans.rate(card, r, with: friend) }
                }
            }
            Button("We didn't go", action: didntGo).buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(16)
        .plate(Corner.shape(Corner.card))
        .accessibilityIdentifier("chat.howwasit")
    }
}

// MARK: - Choosing: a day, a table, a place

struct DayChooser: View {
    let card: ChatCard
    var done: (Date, Bool) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var at: Date
    @State private var timed: Bool

    init(card: ChatCard, done: @escaping (Date, Bool) -> Void) {
        self.card = card; self.done = done
        let kind = card.place.experience, today = ChatDay.key(.now)
        let planned = card.day.flatMap { ChatDay.date($0, card.time, kind: kind) }
        // Opens on tonight while there's still an evening to pick, else tomorrow.
        let tonight = ChatDay.date(today, nil, kind: kind) ?? .now
        _at = State(initialValue: planned ?? (tonight > .now ? tonight : Calendar.current.date(byAdding: .day, value: 1, to: tonight) ?? .now))
        _timed = State(initialValue: card.day == nil || card.time != nil)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    DatePicker("Day", selection: $at, in: Calendar.current.startOfDay(for: .now)..., displayedComponents: .date)
                        .datePickerStyle(.graphical).labelsHidden()
                    Hairline()
                    Toggle("Set a time", isOn: $timed.animation(Weight.fade)).frame(minHeight: 56)
                    if timed {
                        Hairline()
                        DatePicker("Time", selection: $at, displayedComponents: .hourAndMinute).frame(minHeight: 56).transition(.opacity)
                    }
                }
                .frame(maxWidth: .infinity)
                .font(Typo.body).foregroundStyle(Ember.ink).tint(Ember.ember)
                .padding(.horizontal, Theme.margin).padding(.bottom, 16)
            }
            .background(Theme.ground)
            .navigationTitle(card.place.name).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                EmberButton(title: ChatDay.words(ChatDay.key(at), timed ? ChatDay.time(at) : nil, kind: card.place.experience)) { dismiss(); done(at, timed) }
                    .accessibilityIdentifier("chat.day.pick")
                    .padding(.horizontal, Theme.margin).padding(.vertical, 12).bottomGround()
            }
        }
        .presentationDetents([.large]).presentationBackground(Theme.ground)
    }
}

/// The ways to book it, found while you look: their own page, the phone, their site, Google.
struct TableChooser: View {
    let place: Place
    var openWeb: (URL) -> Void
    @State private var item: MKMapItem?
    @State private var link: BookingLink?
    @State private var info: PlaceInfo?
    @State private var looking = true

    private var site: URL? { item?.url ?? info?.website.flatMap { URL(string: $0.hasPrefix("http") ? $0 : "https://" + $0) } }

    var body: some View {
        Group {
            if looking {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                BookSheet(place: place, link: link, phone: item?.phoneNumber ?? info?.phone, site: site, google: TableBooking.google(place, near: place.area.isEmpty ? place.city : place.area), openWeb: openWeb)
            }
        }
        .presentationDetents([.medium]).presentationBackground(Theme.ground)
        .task {
            async let details = PlaceInfoStore.shared.info(for: place)
            if let id = MKMapItem.Identifier(rawValue: place.id) { item = try? await MKMapItemRequest(mapItemIdentifier: id).mapItem }
            info = await details
            link = await TableBooking.find(place, site: site)
            withAnimation(Weight.fade) { looking = false }
        }
    }
}

/// Apple's own "New event" form, filled in. It asks for no access to your calendar: nothing is read, and you save it.
struct CalendarEntry: UIViewControllerRepresentable {
    let card: ChatCard
    let friend: String
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Done { Done { dismiss() } }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore(), e = EKEvent(eventStore: store), p = card.place
        e.title = String(localized: "\(p.name) with \(FirstName.of(friend))")
        let start = card.day.flatMap { ChatDay.date($0, card.time, kind: p.experience) } ?? .now
        e.startDate = start
        e.endDate = start.addingTimeInterval(2 * 3600)
        e.isAllDay = card.time == nil
        let where_ = EKStructuredLocation(title: [p.name, p.area, p.city].filter { !$0.isEmpty }.joined(separator: ", "))
        if p.lat != 0 || p.lng != 0 { where_.geoLocation = CLLocation(latitude: p.lat, longitude: p.lng) }
        e.structuredLocation = where_
        let c = EKEventEditViewController()
        c.eventStore = store; c.event = e; c.editViewDelegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: EKEventEditViewController, context: Context) {}

    final class Done: NSObject, EKEventEditViewDelegate {
        let close: () -> Void
        init(_ close: @escaping () -> Void) { self.close = close }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { close() }
    }
}

/// Your Hit list, or any restaurant, café or bar by name. A tap sends it.
struct PlaceChooser: View {
    let title: String
    let first: String
    var pick: (Place) -> Void
    @EnvironmentObject var store: Store
    @StateObject private var search = PlaceSearch()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if search.query.trimmingCharacters(in: .whitespaces).count < 2 {
                    Section {
                        if store.wantToGo.isEmpty {
                            Text("Nothing on your hit list yet. Search for a place instead.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).listRowBackground(emberRow)
                        }
                        ForEach(store.wantToGo) { p in row(p) }
                    } header: { Text("From your hit list") }
                } else {
                    Section {
                        if search.items.isEmpty && !search.loading {
                            Text("No restaurants, cafés or bars by that name. Try fewer words.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).listRowBackground(emberRow)
                        }
                        ForEach(search.items, id: \.self) { item in row(Place(item: item)) }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $search.query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search restaurants, cafés and bars")
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
        }
        .presentationBackground(Theme.ground)
    }

    private func row(_ p: Place) -> some View {
        Button { dismiss(); pick(p) } label: {
            HStack(spacing: 12) {
                PlaceThumb(place: p, size: CGSize(width: 88, height: 88), corner: 10).frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 4) {
                    Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(p.kindLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(emberRow)
        .accessibilityLabel("Send \(p.name) to \(first)")
    }
}

/// Tells a chat when what's in it, or the room it has, changes height, and when a finger moves the page.
private struct KeepsToTheEnd: ViewModifier {
    struct Heights: Equatable { let content, room: CGFloat }
    let changed: () -> Void
    let touched: () -> Void
    /// The page has come to rest, and whether a finger brought it there.
    let settled: (Bool) -> Void

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Heights.self) { g in
                Heights(content: g.contentSize.height.rounded(), room: (g.containerSize.height - g.contentInsets.top - g.contentInsets.bottom).rounded())
            } action: { _, _ in changed() }
            .onScrollPhaseChange { old, new in
                if new == .interacting { touched() }
                if new == .idle { settled(old == .interacting || old == .decelerating) }
            }
    }
}

/// Where the end of the chat and the top of the box are on the screen. Not published: it changes with every frame of a scroll.
private final class Edges {
    var end: CGFloat = 0
    var box: CGFloat = .infinity
    /// How far the end is under the box. Nothing or less: all of it can be read.
    var left: CGFloat { end - box }
}

/// Going on with words that are already in the box: they're added to the end. A tap on the box could leave the cursor in front of them.
@MainActor
private enum CursorToEnd {
    static func now() {
        Task {
            for wait in [30, 100] {
                try? await Task.sleep(for: .milliseconds(wait))
                UIApplication.shared.sendAction(#selector(UIResponder.chatCursorToEnd(_:)), to: nil, from: nil, for: nil)
            }
        }
    }
}

private extension UIResponder {
    @objc func chatCursorToEnd(_ sender: Any?) {
        guard let words = self as? UITextInput else { return }
        words.selectedTextRange = words.textRange(from: words.endOfDocument, to: words.endOfDocument)
    }
}

/// Signed out with a chat open, by you on another phone or by the server: there's nothing left to load, so the page goes instead
/// of waiting for messages that can't come.
private struct GoesWithTheAccount: ViewModifier {
    @ObservedObject private var session = Session.shared
    @Environment(\.dismiss) private var dismiss
    func body(content: Content) -> some View {
        content.task(id: session.user == nil) {
            guard session.user == nil, !AppConfig.demo else { return }
            // A page still on its way in can't be sent back.
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { dismiss() }
        }
    }
}
