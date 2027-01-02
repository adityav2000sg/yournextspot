import SwiftUI
import MapKit
import EventKit
import EventKitUI

// MARK: - The chat: you and one friend, or you and a crew, about places

struct ChatView: View {
    let friend: Friend
    /// A place's card to open at, instead of the newest.
    var at: String?
    @EnvironmentObject var store: Store
    /// The room between the bar and the box, so a chat with one thing in it fills the page.
    @State private var tall: CGFloat = 0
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
    /// A crew's chat only.
    @State private var asking = false
    @State private var showingPeople = false
    @State private var leaving = false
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
    @State private var openedAt = false
    @State private var sentToEnd = Date.distantPast
    private static let bottom = "chat.bottom"
    @FocusState private var typing: Bool

    private var isCrew: Bool { friend.crewId != nil }
    private var crew: CrewChat? { chats.crews[friend.id] }
    /// A crew whose chat you haven't come into: nothing of it shows, and there's no box.
    private var outside: Bool { isCrew && crew?.joined == false }
    private var first: String { isCrew ? person.name : FirstName.of(friend.name) }
    /// The friends list knows their newest name and photo; what opened this page may be older.
    private var person: Friend { isCrew ? Friend(id: friend.id, name: crew?.name ?? friend.name) : store.friends.first { $0.id == friend.id } ?? friend }
    /// Whoever wrote it, by first name.
    private func name(_ id: String?) -> String {
        guard isCrew else { return first }
        return id.flatMap { chats.face($0, in: person) }.map { FirstName.of($0.name) } ?? String(localized: "Someone")
    }
    private var room: Chats.Room? { chats.rooms[friend.id] }
    private var waiting: [ChatOutgoing] { chats.outbox.filter { $0.friendId == friend.id } }
    private var fromTheTop: Bool { !started && (room != nil || outside) }
    private var started: Bool { !(room?.messages.isEmpty ?? true) || !waiting.isEmpty }
    /// The box is there as soon as we know they can read it, or once loading failed: with no signal the words wait and go later.
    private var canWrite: Bool { isCrew ? crew?.joined == true : room != nil || started || chats.canChat != nil || chats.failed.contains(friend.id) }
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
            .task { if let at, !openedAt { openedAt = true; await open(at: at) } }
            .modifier(GoesWithTheAccount())
            .onChange(of: waiting.count) { _, _ in toEnd() }
            // Blocked here or on their profile, opened from here: nobody is left in the chat with them.
            .onChange(of: !isCrew && store.blocked.contains { $0.id == friend.id }) { _, gone in if gone { dismiss() } }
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
            .modifier(CrewChatSheets(chat: person, asking: $asking, people: $showingPeople, leaving: $leaving))
            .sheet(item: $dating) { c in
                DayChooser(card: c) { at, timed in Task { await chats.pick(c, at: at, timed: timed, with: person) } }
            }
            .sheet(item: $booking) { c in TableChooser(place: c.place) { url in web = WebPage(url: url) } }
            .sheet(item: $adding) { c in CalendarEntry(card: c, friend: isCrew ? Outing.list(ChatPlans.company(c, person).map { FirstName.of($0.name) }) : FirstName.of(person.name)).ignoresSafeArea() }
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

    /// Nothing written yet has no newest: that page is read from its top.
    private func toEnd(gliding: Bool = true) { guard started else { return }; below = 0; going = false; following = true; sentToEnd = .now; self.gliding = gliding; ends += 1 }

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
    /// Opened for one place: its card, wherever it is in the chat. Not there any more: the newest, as always.
    private func open(at card: String) async {
        going = true; following = false
        // The chat itself may still be on its way.
        for _ in 0..<40 where room == nil { try? await Task.sleep(for: .milliseconds(250)) }
        func here() -> Bool { entries.contains { $0.id == "card-" + card } }
        for _ in 0..<40 where !here() { guard await chats.older(friend.id) else { break } }
        guard here() else { going = false; toEnd(gliding: false); return }
        for wait in [150, 450] {
            try? await Task.sleep(for: .milliseconds(wait))
            guard going else { return }
            jump = "card-" + card
        }
        try? await Task.sleep(for: .milliseconds(600))
        going = false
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
                if outside {
                    CrewChatDoor(chat: person)
                } else if started {
                    if room?.more == true {
                        Button("Earlier") { Task { await chats.older(friend.id) } }.buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                    } else {
                        // The whole chat is here: it opens with who it's with, and what's said sits by the box however little it is.
                        ChatStart(chat: person)
                        Spacer(minLength: 12)
                    }
                    ForEach(entries) { e in entry(e).id(e.id) }
                    howFar
                    ForEach(waiting) { o in outgoing(o) }
                    if let who = writing { TypingBubble(first: who).transition(.opacity) }
                    ForEach(asks) { c in
                        HowWasIt(card: c, friend: person) { Task {
                            // In a crew the others may well have gone: only you're out of it.
                            if isCrew { await chats.want(c, false, with: person) } else { await chats.pick(c, at: nil, timed: false, with: person) }
                        } }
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
            .frame(minHeight: tall, alignment: .top)
            .readableColumn()
            .id(Self.bottom)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY.rounded() } action: { endMoved($0) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.down) } action: { tall = $0 }
        .defaultScrollAnchor(fromTheTop ? .top : .bottom, for: .initialOffset)
        .defaultScrollAnchor(fromTheTop ? .top : .bottom, for: .sizeChanges)
        .scrollDismissesKeyboard(.interactively)
        .modifier(KeepsToTheEnd(changed: keepUp,
                                touched: { following = false; going = false },
                                settled: cameToRest))
        .overlay(alignment: .bottomTrailing) { if started, !atEnd { downButton } }
        .background(Theme.ground)
        #if !APPCLIP
        .safeAreaInset(edge: .top, spacing: 0) { if !isCrew { ChatTabLine(friend: person) } }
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
            NavigationLink(value: friend.crewId.map(Route.crew) ?? Route.friend(person)) {
                HStack(spacing: 8) {
                    ChatFace(chat: person, size: 32)
                    Text(person.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                    EmberChevron()
                }
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isCrew ? Text("Opens the crew") : Text("Opens \(first)'s Passport"))
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                MenuItems {
                    if started { Button("Search", systemImage: "magnifyingglass") { searching = true } }
                    if !isCrew {
                        MuteButton(friend: person)
                    } else if crew?.joined == true {
                        Button("Who's in the chat", systemImage: "person.2") { showingPeople = true }
                        Button(crew?.muted == true ? "Unmute" : "Mute", systemImage: crew?.muted == true ? "bell" : "bell.slash") { Task { await chats.mute(person, crew?.muted != true) } }
                    }
                    if !isCrew {
                        Menu("Report or block", systemImage: "flag") {
                            MenuItems {
                                Button("Report", systemImage: "flag") { reporting = true }
                                Button("Block", systemImage: "hand.raised", role: .destructive) { blocking = true }.tint(.red)
                            }
                        }
                    } else {
                        Button("Report crew", systemImage: "flag") { reporting = true }
                    }
                    if isCrew, crew?.joined == true {
                        Button("Leave the chat", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { leaving = true }.tint(.red)
                    }
                }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
            .accessibilityLabel("More for \(person.name)")
            .confirmationDialog(isCrew ? Text("What's wrong with this crew?") : Text("What's wrong with \(person.name)'s account?"), isPresented: $reporting, titleVisibility: .visible) {
                ForEach(ReportReason.all, id: \.1) { label, reason in
                    Button(label) { Task { if let id = friend.crewId { await chats.report(crew: id, reason: reason) } else { await store.report(visit: nil, user: person, reason: reason) } } }
                }
            }
            .confirmationDialog("Block \(person.name)? You'll stop being friends and won't see each other's visits.", isPresented: $blocking, titleVisibility: .visible) {
                Button("Block", role: .destructive) { Task { await store.block(person) } }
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
            quiet = await chats.refresh(friend.id) || writing != nil ? 0 : quiet + 1
            looks += 1
            #if !APPCLIP
            // A share ticked off on the other phone turns up here too.
            if looks % 8 == 0 || !tab.loaded { await tab.load() }
            #endif
        }
    }

    /// Who's writing now, by first name.
    private var writing: String? {
        guard let s = chats.seen[friend.id] else { return nil }
        if isCrew { return s.typers.isEmpty ? nil : Outing.list(s.typers.map { name($0) }) }
        return s.typing ? first : nil
    }

    // MARK: What's said, in order

    private struct Entry: Identifiable {
        enum What { case day(Date), card(ChatCard), note(String), bubble(ChatMessage), vote(ChatVote, ChatMessage), trip(ChatTrip, ChatMessage)
            #if !APPCLIP
            case bill(TabPerson.Bill), crewBill(Outing)
            #endif
        }
        let id: String
        let what: What
        /// In a crew: whose face and name go above it, when it isn't the same person going on.
        var from: Friend?
    }

    /// Each place shows once, whole, at the last thing that moved it on; before that it's a line saying what happened.
    private var entries: [Entry] {
        guard let room else { return [] }
        var latest: [String: String] = [:], tripAt: [String: String] = [:]
        for m in room.messages where m.what == .place || m.what == .day || m.what == .off { if let c = m.cardId, room.cards[c] != nil { latest[c] = m.id } }
        for m in room.messages where m.what == .trip || m.what == .tripnew { if let t = m.tripId, room.trips[t] != nil { tripAt[t] = m.id } }
        // Whose words or card came last, so a name isn't said twice in a row.
        var before: String?
        func from(_ m: ChatMessage) -> Friend? {
            defer { before = m.mine ? Chats.myId : m.by }
            guard isCrew, !m.mine, let by = m.by, by != before else { return nil }
            return chats.face(by, in: person) ?? Friend(id: by, name: String(localized: "Someone"))
        }
        var out: [Entry] = [], last: Date?, stops: [ChatMessage] = []
        #if !APPCLIP
        var bills = (isCrew ? [] : ChatBills.loose(friend.id, cards: Array(room.cards.values), since: room.messages.first?.createdAt))[...]
        var shared = (isCrew ? ChatBills.crew(crew, cards: Array(room.cards.values), since: room.messages.first?.createdAt) : [])[...]
        #endif
        for m in room.messages {
            #if !APPCLIP
            while let b = bills.first, b.visitDate < m.createdAt { out.append(Entry(id: "bill-" + b.id, what: .bill(b))); bills.removeFirst() }
            while let o = shared.first, o.visitDate < m.createdAt { out.append(Entry(id: "bill-" + o.id, what: .crewBill(o))); shared.removeFirst(); before = nil }
            #endif
            // When it was: at the start of a day, and after an hour's quiet.
            if last.map({ !Calendar.current.isDate($0, inSameDayAs: m.createdAt) || m.createdAt.timeIntervalSince($0) > 3600 }) ?? true {
                out.append(Entry(id: "day-\(m.id)", what: .day(m.createdAt)))
                before = nil
            }
            last = m.createdAt
            let card = m.cardId.flatMap { room.cards[$0] }
            switch m.what {
            case .text: out.append(Entry(id: m.id, what: .bubble(m), from: from(m)))
            case .place, .day, .off:
                guard let card else { continue }
                if m.what != .place || latest[card.id] != m.id { out.append(Entry(id: "note-" + m.id, what: .note(note(m, card.place.name)))); before = nil }
                if latest[card.id] == m.id { out.append(Entry(id: "card-" + card.id, what: .card(card), from: m.what == .place ? from(m) : nil)) }
            case .want:
                if let card { out.append(Entry(id: m.id, what: .note(note(m, card.place.name)))); before = nil }
            case .vote:
                if let v = m.voteId.flatMap({ room.votes[$0] }) { out.append(Entry(id: m.id, what: .vote(v, m), from: from(m))) }
            case .trip, .tripnew:
                guard let t = m.tripId.flatMap({ room.trips[$0] }) else { continue }
                if m.what == .tripnew || tripAt[t.id] != m.id { out.append(Entry(id: "note-" + m.id, what: .note(note(m, t.trip.title)))); before = nil }
                if tripAt[t.id] == m.id { out.append(Entry(id: "trip-" + t.id, what: .trip(t, m), from: m.what == .trip ? from(m) : nil)) }
            case .stop:
                before = nil
                // "Dan added Pavilhão and Red Frog": several in a row are one line.
                if let last = out.last, last.id.hasPrefix("stops-"), let lead = stops.last, lead.by == m.by, lead.mine == m.mine, lead.tripId == m.tripId {
                    stops.append(m)
                    out[out.count - 1] = Entry(id: last.id, what: .note(note(m, Outing.list(stops.compactMap(\.text)))))
                } else {
                    stops = [m]
                    out.append(Entry(id: "stops-" + m.id, what: .note(note(m, m.text ?? String(localized: "a place")))))
                }
            case .list, .in: out.append(Entry(id: m.id, what: .note(note(m, m.text ?? String(localized: "a place"))))); before = nil
            case nil: continue
            }
        }
        #if !APPCLIP
        out += bills.map { Entry(id: "bill-" + $0.id, what: .bill($0)) }
        out += shared.map { Entry(id: "bill-" + $0.id, what: .crewBill($0)) }
        #endif
        return out
    }

    private func note(_ m: ChatMessage, _ at: String) -> String { m.what.map { Chats.happened($0, mine: m.mine, who: name(m.by), at: at, coming: coming(m)) } ?? "" }
    /// A yes to a day that stood already. A day picked after it has its line further down.
    private func coming(_ m: ChatMessage) -> Bool {
        guard m.what == .want, let c = m.cardId, room?.cards[c]?.day != nil else { return false }
        return room?.messages.contains { $0.what == .day && $0.cardId == c && $0.createdAt > m.createdAt } == false
    }

    /// Nights that have been and gone, still waiting for your verdict.
    private var asks: [ChatCard] {
        (room?.cards.values.filter { ChatDay.over($0) && ChatPlans.visit($0) == nil && (!isCrew || $0.wants.contains(Chats.myId)) } ?? []).sorted { ($0.day ?? "") < ($1.day ?? "") }
    }

    @ViewBuilder private func entry(_ e: Entry) -> some View {
        if let f = e.from {
            VStack(alignment: .leading, spacing: 8) { ChatNameLine(friend: f); shown(e) }.padding(.top, 4)
        } else {
            shown(e)
        }
    }

    @ViewBuilder private func shown(_ e: Entry) -> some View {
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
        case .vote(let v, let m):
            ChatVoteCard(vote: v, chat: person, onUnsend: m.mine && v.winner == nil ? { takeBack(m) } : nil)
        case .trip(let t, let m):
            ChatTripCard(trip: t, chat: person, onUnsend: t.mine ? { takeBack(room?.messages.last { $0.tripId == t.id && $0.what == .trip } ?? m) } : nil)
        #if !APPCLIP
        case .bill(let b):
            ChatBillCard(bill: b, friend: person)
        case .crewBill(let o):
            CrewBillCard(outing: o)
        #endif
        }
    }

    private func takeBack(_ m: ChatMessage) { Task { await chats.unsend(m, friendId: friend.id) } }

    // MARK: One message

    @ViewBuilder private func said(_ m: ChatMessage) -> some View {
        let marks = (m.reactions ?? []).filter { ChatFeeling(rawValue: $0.kind) != nil }
        VStack(alignment: m.mine ? .trailing : .leading, spacing: 4) {
            bubble(m.text ?? "", mine: m.mine, by: name(m.by), quoting: m.replyTo, edited: m.edited == true, lit: lit == m.id)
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
                ReactionMarks(all: marks, name: { name($0) }) { f in Task { await chats.react(m, f, friendId: friend.id) } }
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
        return (m.mine ? String(localized: "You") : name(m.by), m.text ?? m.cardId.flatMap { room?.cards[$0]?.place.name } ?? "")
    }

    /// Under the last thing you said: how far it's got.
    @ViewBuilder private var howFar: some View {
        if waiting.isEmpty, let m = room?.messages.last(where: { $0.what == .text || $0.what == .place }), m.mine {
            Text(reach(m))
                .font(.system(.footnote)).foregroundStyle(Ember.ink2)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.top, -4)
                .accessibilityIdentifier("chat.howfar")
        }
    }

    private func reach(_ m: ChatMessage) -> String {
        let s = chats.seen[friend.id]
        let sent = s?.got.map { $0 >= m.createdAt } == true ? String(localized: "Delivered") : String(localized: "Sent")
        guard let crew else { return s?.read.map { $0 >= m.createdAt } == true ? String(localized: "Seen") : sent }
        let saw = crew.inIt.filter { p in s?.reads[p.id].map { $0 >= m.createdAt } == true }
        if saw.isEmpty { return sent }
        if saw.count == crew.inIt.count, saw.count > 1 { return String(localized: "Seen by everyone") }
        return String(localized: "Seen by \(Outing.list(saw.map(\.first)))")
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

    private func bubble(_ text: String, mine: Bool, by who: String? = nil, quoting: String? = nil, edited: Bool = false, lit: Bool = false) -> some View {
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
            // Held, it's lifted off the page: without the page's colour under it, the chat behind shows through the words.
            .background(Theme.ground, in: Corner.shape(Corner.tile))
            .overlay { Corner.shape(Corner.tile).strokeBorder(Ember.mark, lineWidth: 2).opacity(lit ? 1 : 0) }
            .contentShape(.contextMenuPreview, Corner.shape(Corner.tile))
            if !mine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(mine ? String(localized: "You: \(text)") : "\(who ?? first): \(text)")
        .accessibilityValue(about.joined(separator: ", "))
    }

    /// On its way, or not through yet.
    @ViewBuilder private func outgoing(_ o: ChatOutgoing) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            bubble(o.words, mine: true, quoting: o.replyTo).opacity(o.failed ? 0.6 : 1)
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
        VStack(alignment: .leading, spacing: 20) {
            if canChat {
                ChatStart(chat: person)
                ChatFirstPlaces(chat: person) { picking = true }
            } else {
                ReachThem(friend: person).padding(.top, 8)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
                ChatStrip(title: m.mine ? String(localized: "Answering yourself") : String(localized: "Answering \(name(m.by))"), words: quoted(m.id)?.words ?? "") { withAnimation(Weight.fade) { answering = nil } }
                    .transition(.opacity)
            }
            if editing == nil, answering == nil, let p = chats.ready[friend.id] {
                ReadyPlace(place: p, first: first) {
                    chats.ready[friend.id] = nil
                    chats.send(p, link: nil, to: person)
                } close: { withAnimation(Weight.fade) { chats.ready[friend.id] = nil } }
                .transition(.opacity)
            }
            HStack(alignment: .bottom, spacing: 12) {
                if isCrew {
                    Menu {
                        MenuItems {
                            Button("Send a place", systemImage: "mappin.and.ellipse") { picking = true }
                            Button("Ask where to go", systemImage: "chart.bar") { asking = true }
                        }
                    } label: { Image(systemName: "mappin.and.ellipse").scaledFont(17, .semibold, cap: 1.3).foregroundStyle(Ember.ink).frame(width: 44, height: 44).background(Ember.wash, in: Circle()).contentShape(Circle()) }
                    .accessibilityLabel("Send a place or ask where to go").accessibilityIdentifier("chat.more")
                } else {
                    IconCircle(icon: "mappin.and.ellipse", label: String(localized: "Send a place"), size: 44) { picking = true }
                }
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
    @ObservedObject private var social = Social.shared
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var callingOff = false

    private var me: String { session.user?.id ?? "me" }
    private var iWant: Bool { card.wants.contains(me) }
    private var isCrew: Bool { friend.crewId != nil }
    /// Everyone else who wants to go.
    private var others: [Friend] { ChatPlans.company(card, friend).filter { card.wants.contains($0.id) } }
    /// They've said so here, or Friends says already that you both want to: nobody has to say it twice before there's a day.
    private var theyWant: Bool { !others.isEmpty || (!isCrew && iWant && social.bothWant.contains { $0.place.place.id == card.place.id && $0.friends.contains { $0.id == friend.id } }) }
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
                if card.day != nil, !over { changes }
                if iWant, card.day == nil { Button("I don't want to go", systemImage: "minus.circle") { Task { await Chats.shared.want(card, false, with: friend) } } }
                // With a day picked it's a plan, and that's called off, so that the other one hears about it.
                if let onUnsend, card.day == nil || over { Button("Take it back", systemImage: "arrow.uturn.backward", role: .destructive, action: onUnsend).tint(.red) }
            }
        }
        .confirmationDialog(Text("Call off \(card.place.name)?"), isPresented: $callingOff, titleVisibility: .visible) {
            Button("Call it off", role: .destructive) { Task { await Chats.shared.pick(card, at: nil, timed: false, with: friend) } }
            Button("Keep it", role: .cancel) {}
        } message: {
            Text(isCrew ? "Everyone who's going will be told." : "\(FirstName.of(friend.name)) will be told.")
        }
    }

    /// What either of you can do to a day that's been picked.
    @ViewBuilder private var changes: some View {
        Button("Change the day", systemImage: "calendar", action: onDay)
        Button("Call it off", systemImage: "xmark.circle", role: .destructive) { callingOff = true }.tint(.red)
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
                if isCrew { faces(going) } else if iWant, others.isEmpty {
                    Text("\(FirstName.of(friend.name)) hasn't answered yet").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                // Also between two: the day can be picked before you've said yes here, and only a yes puts it on your Trips.
                if !iWant { EmberButton(title: String(localized: "I'll come")) { Task { await Chats.shared.want(card, true, with: friend) } } }
                pair {
                    if card.place.experience != .coffee { Button(action: onBook) { Text("Book a table").frame(maxWidth: .infinity) }.buttonStyle(CreamButtonStyle(height: 52)) }
                    Button("Add to calendar", action: onCalendar).buttonStyle(.quiet)
                }
                Menu { MenuItems { changes } } label: { Text("Change or call off") }
                    .menuStyle(.button).buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("chat.plan.change")
            }
        } else if iWant, theyWant {
            VStack(alignment: .leading, spacing: 16) {
                faces(isCrew ? everyone : "You both want to go")
                CreamButton(title: String(localized: "Pick a day"), action: onDay)
            }
        } else if iWant {
            faces(isCrew ? "You want to go. Waiting for the others." : "Waiting for \(FirstName.of(friend.name))")
        } else {
            VStack(alignment: .leading, spacing: 16) {
                faces(wanted)
                EmberButton(title: String(localized: "I want to go")) { Task { await Chats.shared.want(card, true, with: friend) } }
            }
        }
    }

    private var everyone: LocalizedStringKey {
        let names = Outing.list(others.map { FirstName.of($0.name) })
        return others.count == 1 ? "You and \(names) want to go" : "You, \(names) want to go"
    }
    private var wanted: LocalizedStringKey {
        let names = Outing.list(others.map { FirstName.of($0.name) })
        if others.count > 1 { return "\(names) want to go" }
        if others.count == 1 { return "\(names) wants to go" }
        return isCrew ? "Who's in?" : "\(FirstName.of(friend.name)) says go"
    }
    private var going: LocalizedStringKey {
        let names = (iWant ? [String(localized: "you")] : []) + others.map { FirstName.of($0.name) }
        return names.isEmpty ? "Nobody has said they're coming yet" : names.count == 1 && !iWant ? "\(names[0]) is going" : "Going: \(Outing.list(names))"
    }

    /// Side by side when both labels fit on one line each, otherwise one above the other.
    @ViewBuilder private func pair(@ViewBuilder _ buttons: () -> some View) -> some View {
        let both = buttons()
        if typeSize >= .xxLarge {
            VStack(spacing: 12) { both }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { both }
                VStack(spacing: 12) { both }
            }
        }
    }

    private func faces(_ words: LocalizedStringKey) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: -8) {
                if isCrew { ForEach(others.prefix(4)) { Avatar(friend: $0, size: 30) } } else if theyWant || !iWant { Avatar(friend: friend, size: 30) }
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
                ForEach(ChatPlans.company(card, friend)) { f in verdict(FirstName.of(f.name), ChatPlans.theirs(card, f)) { Avatar(friend: f, size: 30) } }
                #if !APPCLIP
                if isCrew { CrewPlaceBill(card: card) } else { ChatPlaceBill(card: card, friend: friend) }
                #endif
            }
        } else if let day = card.day {
            Text(ChatDay.words(day, card.time, kind: card.place.experience)).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            if isCrew, theyWant { faces("Went: \(Outing.list(others.map { FirstName.of($0.name) }))") }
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
        let first = FirstName.of(friend.name), with = ChatPlans.company(card, friend), isCrew = friend.crewId != nil, answered = ChatPlans.invite(card, with) != nil
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("How was \(card.place.name)?").typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(isCrew ? (answered ? "Someone has answered. You'll see theirs once you have too." : "The others only see yours after giving theirs.") : answered ? "\(first) has answered. You'll both see once you have too." : "\(first) only sees yours after giving theirs.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            VerdictButtons(picked: picked) { r in
                picked = r
                Haptics.verdictSaved()
                Task {
                    try? await Task.sleep(for: .seconds(0.45))
                    withAnimation(Weight.settle) { ChatPlans.rate(card, r, with: with) }
                }
            }
            Button(isCrew ? "I didn't go" : "We didn't go", action: didntGo).buttonStyle(.textLink).frame(maxWidth: .infinity, minHeight: 44)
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
        e.title = friend.isEmpty ? p.name : String(localized: "\(p.name) with \(friend)")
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
    /// Said by VoiceOver before the place's name, when a tap does something other than sending it.
    var action: String?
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
                    Text(p.searchLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .listRowBackground(emberRow)
        .accessibilityLabel(action.map { "\($0): \(p.name)" } ?? String(localized: "Send \(p.name) to \(first)"))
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

/// In a crew: whose words come next.
private struct ChatNameLine: View {
    let friend: Friend
    var body: some View {
        HStack(spacing: 8) {
            Avatar(friend: friend, size: 24)
            Text(FirstName.of(friend.name)).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink2)
        }
        .accessibilityHidden(true)   // each message says who wrote it
    }
}

/// What only a crew's chat opens. Its own piece: the chat's page is as long as the compiler takes.
private struct CrewChatSheets: ViewModifier {
    let chat: Friend
    @Binding var asking: Bool
    @Binding var people: Bool
    @Binding var leaving: Bool
    @EnvironmentObject var store: Store

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $asking) { VoteMaker(chat: chat) { places, day in Chats.shared.ask(places, day: day, in: chat) }.environmentObject(store) }
            .sheet(isPresented: $people) { CrewChatPeople(chat: chat) }
            .confirmationDialog("Leave the chat?", isPresented: $leaving, titleVisibility: .visible) {
                Button("Leave the chat", role: .destructive) { Task { _ = await Chats.shared.leaveChat(chat) } }
            } message: { Text("You're still in the crew, and you can join the chat again. You won't see what's said while you're out.") }
    }
}
