#if !APPCLIP
import SwiftUI
import CoreImage.CIFilterBuiltins

// MARK: - Ask Chili: the screen
//
// A conversation. At rest there's only the living shape and somewhere to type. Once something is said the shape moves up and
// gets smaller, still doing the acting, and what was said runs under it: theirs on the right, Chili's answers on the left,
// newest question at the top of the room with its answer below. The field never leaves the bottom.

/// Ask is dark whatever the phone is set to. The clock and the tab bar belong to the window, so the window is told.
@MainActor
final class AskPage: ObservableObject {
    static let shared = AskPage()
    @Published var isOpen = false
}

struct AskView: View {
    /// Its tab is the one showing.
    var isOn: Bool
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var session: Session
    @StateObject private var talk = AskTalk()
    @ObservedObject private var pro = Pro.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var textSize
    @FocusState private var writing: Bool
    @State private var text = ""
    @State private var typed = 0
    /// Goes up with each message: a fresh box, one line tall. Emptied, the old one kept the height of what was in it.
    @State private var sent = 0
    /// Friends picked from the bubbles for this question.
    @State private var named: [Friend] = []
    @State private var path = NavigationPath()
    /// The suitcase is on its way down into the Trips tab.
    @State private var sinking = false
    /// The words go first, so it never falls through them.
    @State private var hushed = false
    @State private var adding = false
    @State private var signing = false
    @State private var offering: ProFrom?
    /// The offer that comes by itself after a useful answer (AskOffer). `opened`: the answer a place was opened from.
    /// `ready`: the one the account and prices were read for. `limited`: told in this visit that the free ones are gone.
    @State private var thanking = false
    @State private var opened = 0
    @State private var ready = 0
    @State private var limited = false
    @AppStorage("ask.offered") private var offeredAt = 0.0
    @State private var left: Date?
    @Environment(\.scenePhase) private var phase
    /// A pick Apple Maps doesn't have: tapping it says so.
    @State private var unplaced: String?
    /// Lists opened to their full length, by the message they answer.
    @State private var whole: Set<Int> = []
    /// The answer that has been let through. Any other that counts waits behind Chili Pro once the free three are gone.
    @State private var paid = 0
    /// The picture coming up through the metal, and whether the real one lies on it yet.
    @State private var picture: UIImage?
    @State private var landed = false
    /// At rest: where the title ends and where the suggestions begin. Nil until they've been laid out, and nothing is drawn
    /// before that. Starting from zero, the shape slid in from the side every time Ask was opened.
    @State private var top: CGFloat?
    @State private var bottom: CGFloat?
    /// Set a moment after the first real layout: only then does a change of place move instead of being there.
    @State private var placed = false
    /// The room the conversation has, so the newest question can always sit at the top of it.
    @State private var room: CGFloat = 0
    /// When they last asked something.
    @State private var asking = Date.distantPast

    /// Part-way through a friend's name: they're offered above the field, in the place of what to ask next.
    private var naming: Bool { writing && !FriendBubbles.fitting(text, store).isEmpty }
    private var resting: Bool { if case .resting = talk.stage { true } else { false } }
    private var locked: Bool { reply?.counts == true && paid != talk.turn && !mayAsk(talk.question) }
    /// A conversation is one of the free three, however many answers are in it.
    private func mayAsk(_ q: String) -> Bool { talk.isPaid || pro.canAsk(q) }
    /// Nothing is on top of it, so the shape may draw.
    private var isBare: Bool { isOn && path.isEmpty && !adding && offering == nil && !thanking && reply?.table?.web == nil }
    private var reply: AskReply? { if case .answered(let r) = talk.stage { r } else { nil } }

    var body: some View {
        NavigationStack(path: $path) {
            page
                .toolbarVisibility(.hidden, for: .navigationBar)
                .appDestinations()
        }
        .tableHands(reply?.table)
        .fullScreenCover(isPresented: $adding) { SearchAddView().chosenAppearance() }
        .alert("Couldn't find it on Maps", isPresented: Binding(get: { unplaced != nil }, set: { if !$0 { unplaced = nil } })) { Button("OK", role: .cancel) {} } message: {
            Text("\(unplaced ?? "") didn't turn up on Apple Maps. Try searching for it yourself.")
        }
        .fullScreenCover(item: $offering) { ChiliProView(carriesOn: true, from: $0) }
        .background { Color.clear.sheet(isPresented: $signing) { AskSignIn() } }
        // Signed in from here: the question they asked goes again, nothing to type twice.
        .onChange(of: session.signedIn) { _, on in if on, signing { signing = false; send(talk.question) } }
        .background { Color.clear.fullScreenCover(isPresented: $thanking) { ChiliProView(from: .answer) } }
        .onChange(of: path.isEmpty) { _, back in if back { cameBack() } }
        .onChange(of: phase) { _, p in
            if p == .background { left = .now }
            // The same visit for as long as ProNudge says so.
            if p == .active {
                let gone = left.map { Date.now.timeIntervalSince($0) } ?? 0
                left = nil
                if gone >= ProTiming.away { limited = false }
                // Hours later it's another conversation: "tonight" in the old one isn't tonight. A table on its way stays.
                if gone >= 4 * 3600, reply?.table == nil, text.isEmpty { clear() }
            }
        }
        .onChange(of: isOn && path.isEmpty, initial: true) { _, on in AskPage.shared.isOpen = on }
        // A booking page was open when they left: asked about once, when they're back here with nothing else going on.
        .task(id: isOn && phase == .active) { if isOn, phase == .active, text.isEmpty { await talk.resume() } }
        .onChange(of: talk.turn) { landedAnswer() }
        // Someone else signed in: the last person's question goes with them.
        .onChange(of: session.user?.id) { clear() }
        .sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger: talk.turn)
        .task {
            #if DEBUG
            // Tests and pictures: `-ask "that hummus"` asks as soon as the tab is up.
            if isOn, let q = Launch.value("-ask"), Launch.once("-ask") { send(q) }
            #endif
        }
    }

    // MARK: The page

    private var page: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                AskShapeView.ground.ignoresSafeArea()
                // On top of nothing, so its own height never pushes the field down: with the keyboard up it's taller than the page.
                Color.clear.overlay(alignment: .top) { shape(g.size, g.frame(in: .global).minY) }
                VStack(alignment: .leading, spacing: 0) {
                    if resting {
                        title.onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { top = $0 }
                        Spacer(minLength: 0)
                    } else {
                        Color.clear.frame(height: stand(g.size.height)).overlay(alignment: .topTrailing) { new }
                        conversation
                    }
                    Group { if naming && !resting { FriendBubbles(text: $text) { pick($0) }.padding(.vertical, 8) } else { followUps } }
                        .animation(Weight.fade, value: naming)
                        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { if resting { bottom = $0 } }
                    Group { if case .consent = talk.stage { AskConsentButtons { yes in Task { await talk.consent(yes) } } } else { field } }
                        // At rest the names float over the foot of the shape, which stays exactly as it was.
                        .overlay(alignment: .top) {
                            VStack(spacing: 0) { if naming && resting { FriendBubbles(text: $text) { pick($0) }.padding(.vertical, 8) } }
                                .fixedSize(horizontal: false, vertical: true)
                                .animation(Weight.fade, value: naming)
                                .alignmentGuide(.top) { $0[.bottom] }
                        }
                }
                .readableColumn()
                .opacity(hushed ? 0 : 1)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private var title: some View {
        Text("Where to next?").typo(.large).foregroundStyle(Ember.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask.title")
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 4)
            .transition(.opacity)
    }

    private var new: some View {
        Button { withAnimation(Weight.fade) { clear() } } label: { Chip(text: String(localized: "New")) }
            .buttonStyle(.pressable).accessibilityLabel("New question").accessibilityIdentifier("ask.new")
            .padding(.horizontal, Theme.margin).padding(.top, 4)
    }

    // MARK: The conversation

    /// How tall the shape's own room is above the conversation. A photo that is the answer gets more. Very large words get most.
    private func stand(_ page: CGFloat) -> CGFloat {
        if textSize.isAccessibilitySize { return isPhoto ? min(page * 0.24, 190) : 92 }
        return isPhoto ? min(page * 0.36, 290) : min(max(page * 0.24, 92), 170)
    }

    private var conversation: some View {
        ScrollViewReader { to in
            ScrollView {
                VStack(alignment: .leading, spacing: 32) {
                    ForEach(talk.turns.dropLast()) { t in
                        VStack(alignment: .leading, spacing: 16) { bubble(t.question); if let r = t.reply { earlier(r, t) } }
                    }
                    VStack(alignment: .leading, spacing: 16) {
                        bubble(talk.question).accessibilityIdentifier("ask.question")
                        words
                    }
                    // As tall as the room, so the newest question can come to the top of it however short the answer is.
                    .frame(minHeight: max(0, room - 24), alignment: .top)
                    .id("now")
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h in room = h }
            .onChange(of: talk.turns.last?.id) { asking = .now; withAnimation(still ? Weight.fade : Weight.settle) { to.scrollTo("now", anchor: .top) } }
            // The keyboard going away makes the room taller, and what is said last stays in it.
            // Only right after asking: back from a place's page, they're still where they had read to.
            .onChange(of: room) { if -asking.timeIntervalSinceNow < 2 { to.scrollTo("now", anchor: .top) } }
        }
        .transition(.opacity)
    }

    /// What they said.
    private func bubble(_ q: String) -> some View {
        Text(q).font(Typo.body).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Ember.ink.opacity(0.14), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.leading, 48).frame(maxWidth: .infinity, alignment: .trailing)
    }

    /// An answer from before: its words and its places, still there to open. What it asked for or offered to do is over.
    @ViewBuilder private func earlier(_ r: AskReply, _ t: AskTalk.Turn) -> some View {
        if r.counts, !t.isOpen, !mayAsk(t.question) {
            line(String(localized: "You've had your three free ones this month."))
        } else {
            VStack(alignment: .leading, spacing: 12) {
                told(r, isLast: false)
                if !r.picks.isEmpty { picks(r, isLast: false) }
                if !r.rows.isEmpty { rows(r, t.id, isLast: false) }
            }
        }
    }

    // MARK: The shape

    /// A held answer gives nothing away: not the number of cups, not who's bigger.
    private var pose: AskPose {
        switch talk.stage {
        case .resting: return text.isEmpty ? .resting : .typing(AskWords.form(text))
        case .consent: return .resting
        case .looking: return .looking([.pin, AskWords.form(talk.question) ?? .fork])
        case .answered(let r):
            guard locked else { return r.pose }
            switch r.pose {
            case .count(let f, _): return .holding(f)
            case .people, .split: return .holding(.person)
            default: return r.pose
            }
        }
    }
    private var isPhoto: Bool { if case .photo = pose { true } else { false } }

    private func shape(_ page: CGSize, _ origin: CGFloat) -> some View {
        let width = page.width, w = min(width, 520), size = CGSize(width: w, height: w * CGFloat(AskMotion.height / AskMotion.width)), u = AskShapeView.unit(size)
        // It takes the room the words leave it, and gets smaller before a word does.
        // At rest between the title and the suggestions. In a conversation, in its own room at the top.
        let from = resting ? top ?? 0 : origin, to = resting ? bottom ?? 0 : origin + stand(page.height)
        let room = max(0, to - from), k = min(1, room / ((isPhoto ? 318 : 330) * max(u, 0.01)))
        let middle = AskShapeView.frame(of: pose, in: size).map { $0.midY - size.height / 2 } ?? 0
        let there = (from + to) / 2 - origin - size.height / 2 - middle * k
        let seen = room > 84, known = width > 1 && (!resting || top != nil && bottom != nil)
        return ZStack(alignment: .topLeading) {
            AskShapeView(pose: pose, photo: picture, isSmall: store.visits.isEmpty, typed: typed, isShowing: isBare && seen && known && !(landed && picture != nil), spoken: spoken)
                // The real picture is up: nothing of the metal under it shows past its edges.
                .opacity(landed && picture != nil ? 0 : 1)
                // A tap beside the words puts the keyboard away.
                .simultaneousGesture(TapGesture().onEnded { writing = false })
            // Made smaller, the light on the floor would stop in a straight line short of the screen's edge: it fades out sooner.
            if k < 0.98, !isPhoto { sides(size) }
            // Falling, it's alone on the page: a soft pool of light, no edges.
            EllipticalGradient(stops: [.init(color: AskShapeView.ground.opacity(0), location: 0), .init(color: AskShapeView.ground.opacity(0), location: 0.42), .init(color: AskShapeView.ground, location: 0.9)], center: .center)
                .opacity(hushed ? 1 : 0).allowsHitTesting(false).accessibilityHidden(true)
            if landed, let picture, let f = AskShapeView.frame(of: pose, in: size) {
                Image(uiImage: picture).resizable().scaledToFill().frame(width: f.width, height: f.height)
                    .clipShape(RoundedRectangle(cornerRadius: 26 * u, style: .continuous))
                    .offset(x: f.minX, y: f.minY)
                    .transition(.opacity)
                    .accessibilityHidden(true).allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(max(k, 0.2))
        .offset(y: there)
        .opacity(seen && known ? 1 : 0)
        .frame(width: width, alignment: .center)
        .animation(still || !placed ? nil : Weight.settle, value: there)
        .animation(still || !placed ? nil : Weight.settle, value: k)
        .task(id: known) { guard known, !placed else { return }; try? await Task.sleep(for: .seconds(0.3)); placed = true }
        // Down onto the Trips tab, the middle one, getting smaller as it goes. It stays there in sight until Trips opens.
        // A wide window's tabs aren't down there: it fades.
        .scaleEffect(sinking && !still && width < 600 ? 0.5 : 1, anchor: UnitPoint(x: 0.5, y: size.height > 0 ? (there + middle * k + size.height / 2) / size.height : 0.5))
        .offset(y: sinking && !still && width < 600 ? page.height - 26 - (there + middle * k + size.height / 2) : 0)
        .opacity(sinking && (still || width >= 600) ? 0 : 1)
        .task(id: pictureKey) { await bringUp() }
    }

    private func sides(_ size: CGSize) -> some View {
        let g = AskShapeView.ground
        let fade = Gradient(stops: [.init(color: g, location: 0), .init(color: g.opacity(0.86), location: 0.25), .init(color: g.opacity(0.42), location: 0.55), .init(color: g.opacity(0), location: 1)])
        return HStack(spacing: 0) {
            LinearGradient(gradient: fade, startPoint: .leading, endPoint: .trailing).frame(width: size.width * 0.26)
            Spacer(minLength: 0)
            LinearGradient(gradient: fade, startPoint: .trailing, endPoint: .leading).frame(width: size.width * 0.26)
        }
        .frame(width: size.width, height: size.height).allowsHitTesting(false).accessibilityHidden(true)
    }

    private var spoken: LocalizedStringKey {
        switch talk.stage {
        case .resting: "Ready for a question"
        case .consent: "Waiting for your answer"
        case .looking: "Looking"
        case .answered: "The answer is below"
        }
    }

    // MARK: The picture

    private var pictureKey: String { "\(talk.turn)|\(reply?.visit?.id ?? "")|\(locked)" }

    private func bringUp() async {
        landed = false
        guard let v = reply?.visit else { picture = nil; return }
        let hide = locked, plain = await AskPicture.of(v, named: !hide)
        guard !Task.isCancelled else { return }
        picture = hide ? AskPicture.blurred(plain) : plain
        // The metal takes this long to go still; then the real picture lies exactly on it.
        try? await Task.sleep(for: .seconds(still ? 0.4 : 1.25))
        if !Task.isCancelled { withAnimation(Weight.fade) { landed = true } }
    }

    // MARK: The words

    @ViewBuilder private var words: some View {
        Group {
            switch talk.stage {
            case .resting: EmptyView()
            case .consent: AskConsentWords().modifier(Rise())
            case .looking(let steps): AskSteps(steps: steps).id(steps)
            case .answered(let r): Group { if locked { holding(r) } else { answer(r) } }.modifier(Rise()).id(talk.turn)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func answer(_ r: AskReply) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            told(r, isLast: true)
            if !r.picks.isEmpty { picks(r, isLast: true) }
            if !r.rows.isEmpty { rows(r, talk.turns.last?.id ?? 0, isLast: true) }
            if let t = r.table { TableDetails(talk: t) }
            options(r)
            choices(r)
            faces(r)
            if let (what, name) = r.action { EmberButton(title: name) { act(what, r) }.padding(.top, 8).accessibilityIdentifier("ask.action") }
        }
        .transition(.opacity)
    }

    /// The words of an answer, before anything it lists.
    @ViewBuilder private func told(_ r: AskReply, isLast: Bool) -> some View {
        if !r.picks.isEmpty {
            if let b = r.before { said(b).accessibilityIdentifier(isLast ? "ask.before" : "") }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if r.isTalk { said(r.title).accessibilityIdentifier(isLast ? "ask.answer" : "") }
                // With no photo the name is already on the card, big. Never twice.
                else if !isLast || !(r.choices.isEmpty && r.visit.map(AskPicture.isBare) == true) {
                    FullName(r.title, step: .section).foregroundStyle(Ember.ink)
                        .accessibilityAddTraits(.isHeader).accessibilityIdentifier(isLast ? "ask.answer" : "")
                }
                ForEach(r.lines, id: \.self) { line($0) }
            }
        }
    }
    /// Said in a sentence.
    private func said(_ s: String) -> some View {
        Text(s).font(Typo.body).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
    }
    private func line(_ s: String) -> some View {
        Text(s).font(Typo.body).foregroundStyle(Ember.ink.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
    }

    /// Rows you can open, on one surface.
    private func listing<C: View>(@ViewBuilder _ rows: () -> C) -> some View {
        let box = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 0) { rows() }.padding(.horizontal, 16).background(box.fill(Ember.ink.opacity(0.08))).clipShape(box)
    }
    private func row(_ title: String, _ lines: [String], opens: Bool) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                FullName(title).foregroundStyle(Ember.ink)
                ForEach(lines.filter { !$0.isEmpty }, id: \.self) { Text($0).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true) }
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            if opens { Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true) }
        }
        .padding(.vertical, 12).frame(minHeight: 48)
    }

    /// Best first, each with whose word it is.
    private func picks(_ r: AskReply, isLast: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            listing {
                ForEach(Array(r.picks.enumerated()), id: \.element.id) { i, p in
                    if i > 0 { Hairline() }
                    Button { if p.onMaps { path.append(Route.place(p.place)); if isLast { openedPlace() } } else { unplaced = p.place.name } } label: {
                        row(p.place.name, p.onMaps ? [p.place.subtitle, p.spot.vote.line, p.spot.listed ?? "", p.spot.been && p.spot.vote.kind != "own" ? String(localized: "You've been here.") : ""] : [p.spot.vote.line, String(localized: "\(p.place.city). Not found on Apple Maps.")], opens: p.onMaps)
                    }
                    .buttonStyle(RowStyle()).accessibilityIdentifier(isLast ? "ask.pick.\(i)" : "")
                }
            }
            // The first line is the best one's vote, and it's already beside its name.
            ForEach(r.lines.dropFirst(), id: \.self) { line($0) }
        }
    }

    /// Every place behind an answer about their own visits. Five, and the rest a tap away.
    private func rows(_ r: AskReply, _ turn: Int, isLast: Bool) -> some View {
        let few = !whole.contains(turn) && r.rows.count > 6
        return listing {
            ForEach(Array((few ? Array(r.rows.prefix(5)) : r.rows).enumerated()), id: \.element.id) { i, o in
                if i > 0 { Hairline() }
                if let p = o.place {
                    Button {
                        let mine = o.visitId.flatMap { id in store.visits.contains { $0.id == id } ? id : nil }
                        path.append(mine.map(Route.visit) ?? Route.place(p)); if isLast { openedPlace() }
                    } label: { row(o.title, [o.line], opens: true) }
                        .buttonStyle(RowStyle()).accessibilityIdentifier(isLast ? "ask.row.\(i)" : "")
                } else { row(o.title, [o.line], opens: false).accessibilityElement(children: .combine) }
            }
            if few {
                Hairline()
                Button { withAnimation(Weight.settle) { _ = whole.insert(turn) } } label: {
                    Text("Show all \(r.rows.count)").font(Typo.body.weight(.medium)).foregroundStyle(Ember.ink).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                }
                .buttonStyle(RowStyle()).accessibilityIdentifier(isLast ? "ask.rows.all" : "")
            }
        }
    }

    /// Places to book, or tables they have.
    @ViewBuilder private func options(_ r: AskReply) -> some View {
        if !r.options.isEmpty {
            listing {
                ForEach(Array(r.options.enumerated()), id: \.element.id) { i, o in
                    if i > 0 { Hairline() }
                    Button { Task { await talk.choose(o) } } label: {
                        row(o.label, [o.line], opens: true)
                    }
                    .buttonStyle(RowStyle()).accessibilityIdentifier("ask.option.\(i)")
                }
            }
        }
    }

    @ViewBuilder private func choices(_ r: AskReply) -> some View {
        if !r.choices.isEmpty {
            listing {
                ForEach(Array(r.choices.enumerated()), id: \.element.id) { i, c in
                    if i > 0 { Hairline() }
                    Button { withAnimation(Weight.fade) { talk.choose(c.visit) } } label: {
                        row(c.visit.place.name, ["\(c.visit.date). \(c.visit.rating.word)."], opens: true)
                    }
                    .buttonStyle(RowStyle()).accessibilityIdentifier("ask.choice.\(i)")
                }
                if !r.isSure {
                    Hairline()
                    Button { withAnimation(Weight.fade) { talk.neither() } } label: {
                        Text(r.choices.count == 1 ? "No" : "Neither").font(Typo.body).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    }
                    .buttonStyle(RowStyle()).accessibilityIdentifier("ask.neither")
                }
            }
        }
    }

    @ViewBuilder private func faces(_ r: AskReply) -> some View {
        if !r.faces.isEmpty {
            listing {
                ForEach(r.faces) { f in
                    Button { path.append(Route.friend(f.friend)) } label: {
                        HStack(spacing: 12) {
                            Avatar(friend: f.friend, size: 36)
                            Text(f.friend.name).font(Typo.body.weight(.medium)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            Text("\(f.count) places").font(Typo.secondary).monospacedDigit().foregroundStyle(Ember.ink2).fixedSize()
                        }
                        .frame(minHeight: 48)
                    }
                    .buttonStyle(RowStyle())
                }
            }
        }
    }

    /// Found, but the three free ones are spent.
    private func holding(_ r: AskReply) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(r.visit != nil ? "Chili found the visit" : "Chili found an answer").typo(.section).foregroundStyle(Ember.ink)
                .accessibilityAddTraits(.isHeader).accessibilityIdentifier("ask.held")
            line(String(localized: "You've had your three free ones this month."))
            EmberButton(title: String(localized: "Open with Chili Pro")) { offering = .ask }.padding(.top, 20).accessibilityIdentifier("ask.pro")
        }
        .transition(.opacity)
    }

    // MARK: What next, and the field

    private var more: [String] {
        switch talk.stage {
        case .resting: writing || !text.isEmpty ? [] : AskTalk.starters(store)
        case .consent, .looking: []
        case .answered(let r): locked ? [] : r.more
        }
    }

    @ViewBuilder private var followUps: some View {
        if !more.isEmpty {
            Group {
                // At rest, three under each other, each read in full: something you had, where to go now, a whole trip.
                // In a row all but the first were off the screen, and nobody new could tell what to ask.
                if resting {
                    ViewThatFits(in: .horizontal) {
                        VStack(alignment: .leading, spacing: 8) { suggestions(Array(more.prefix(3))) }.padding(.horizontal, Theme.margin).padding(.vertical, 4)
                        sideways
                    }
                } else { sideways }
            }
            .transition(.opacity)
        }
    }
    private var sideways: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) { suggestions(more) }.padding(.horizontal, Theme.margin).padding(.vertical, 4)
        }
    }
    private func suggestions(_ all: [String]) -> some View {
        ForEach(Array(all.enumerated()), id: \.element) { i, q in
            Button { send(q) } label: { AskSuggestion(text: q) }
                .buttonStyle(.pressable).accessibilityIdentifier("ask.more.\(i)")
        }
    }

    private var field: some View {
        let empty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        // A box you can see, with its button always in it, so it's plain that this is where you type.
        // It grows with a long question, so all of it can be read, up to four lines.
        return HStack(alignment: .bottom, spacing: 8) {
            // Named here, before its hint: in very large text the hint answered to the name too.
            TextField("", text: $text, axis: .vertical).id(sent).accessibilityIdentifier("ask.field")
                .hint("Ask Chili a question", empty: text.isEmpty, short: "Ask")
                .scaledFont(17, .medium, cap: 1.6).foregroundStyle(Ember.ink).tint(Ember.ember)
                .lineLimit(1...4).focused($writing).submitLabel(.send)
                .padding(.vertical, 12).frame(minHeight: 52)
                .onChange(of: text) { was, t in
                    if t.contains(where: \.isNewline) { returned(t, was); return }
                    if t.count > 300 { text = String(t.prefix(300)) }
                    guard !t.isEmpty else { return }
                    typed += 1
                }
            Button { send(text) } label: {
                Image(systemName: "arrow.up").font(.system(size: 17, weight: .semibold)).foregroundStyle(empty ? Ember.ink2 : AskShapeView.ground)
                    .frame(width: 36, height: 36).background(empty ? Ember.ink.opacity(0.12) : Ember.ink, in: Circle())
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.pressable).disabled(empty).accessibilityHidden(empty)
            .accessibilityLabel("Send").accessibilityIdentifier("ask.send")
            .animation(Weight.fade, value: empty).padding(.bottom, 4)
        }
        .padding(.leading, 20).padding(.trailing, 4)
        .background {
            let box = RoundedRectangle(cornerRadius: 26, style: .continuous)
            box.fill(Ember.ink.opacity(0.1)).overlay(box.strokeBorder(Ember.ink.opacity(writing ? 0.45 : 0.22), lineWidth: 1))
                // Anywhere on the box starts typing, not only on the words.
                .contentShape(box).onTapGesture { writing = true }.accessibilityHidden(true)
        }
        .animation(Weight.fade, value: writing)
        .padding(.horizontal, Theme.margin).padding(.vertical, 8)
        .background(AskShapeView.ground)
    }

    // MARK: Doing things

    /// The last one picked of a name is the one meant.
    private func pick(_ f: Friend) { named.removeAll { FriendTyping.fold($0.name) == FriendTyping.fold(f.name) }; named.append(f) }

    /// A field of more than one line writes Return as a new line: here it still sends. Lines pasted in become one.
    private func returned(_ t: String, _ was: String) {
        let lines = t.split(whereSeparator: \.isNewline), breaks = t.filter(\.isNewline).count
        text = lines.joined(separator: breaks == 1 && t.count == was.count + 1 ? "" : " ")
        if breaks == 1, t.last?.isNewline == true || t.count == was.count + 1 { send(text) }
    }

    private func send(_ q: String) {
        guard !q.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        // One whose name was typed away again isn't meant any more.
        let who = named.filter { FriendTyping.fold(q).contains(FriendTyping.fold($0.name)) }
        writing = false; text = ""; sent += 1; landed = false; picture = nil; named = []
        Task { await talk.ask(q, who) }
    }

    private func clear() { talk.clear(); picture = nil; landed = false; whole = [] }

    private func landedAnswer() {
        guard let r = reply else { return }
        let held = locked
        if held { limited = true }
        if !held { paid = talk.turn; talk.opened(); if r.counts, pro.active || !talk.isPaid { talk.isPaid = pro.usedAsk(talk.question) || talk.isPaid } }
        let said = held ? [String(localized: "You've had your three free ones this month.")] : r.picks.isEmpty ? [r.title] + r.lines + r.rows.prefix(5).map { "\($0.title). \($0.line)" } : [r.before].compactMap { $0 } + r.picks.map { "\($0.place.name). \($0.spot.vote.line)" }
        AccessibilityNotification.Announcement(said.joined(separator: " ")).post()
        if case .plan(let q)? = r.action?.0 { handOverSoon(q) }
    }

    /// The suitcase falls into the Trips tab, and Trips opens out of it with the trip already on its way.
    private func handOver(_ q: String) {
        guard !sinking else { return }
        let turn = talk.turn
        withAnimation(.easeOut(duration: 0.18)) { hushed = true }
        // All the way down before Trips is called: opening it takes the phone a moment, and that would stop it in mid-air.
        withAnimation(still ? Weight.fade : .timingCurve(0.5, 0, 0.8, 0.6, duration: 0.5).delay(0.1)) { sinking = true } completion: {
            guard talk.turn == turn, isOn else { sinking = false; hushed = false; return }
            TripDesk.shared.take(q)
            Task {
                // Behind the other tab: at rest again for when they come back.
                try? await Task.sleep(for: .seconds(0.7))
                clear(); sinking = false; hushed = false
            }
        }
    }
    /// Asked for plainly, so it isn't asked twice: a moment to read the words, and it goes. The button goes sooner.
    private func handOverSoon(_ q: String) {
        let turn = talk.turn
        Task {
            try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 4 : 1.9))
            guard talk.turn == turn, isBare, !writing, text.isEmpty, phase == .active, reply != nil else { return }
            handOver(q)
        }
    }

    /// Reads what an offer needs while they're on the place's page, so on the way back it's there at once or not at all.
    private func openedPlace() {
        opened = talk.turn
        guard ProNudge.shared.mayOffer, !ProNudge.shared.used else { return }
        let turn = talk.turn
        Task {
            // Pro given to the account since it was last open (First Edition, a free month).
            await session.refresh()
            if !pro.canBuy { await pro.loadPlans() }
            if pro.canBuy { ready = turn }
        }
    }

    private func cameBack() {
        let turn = talk.turn, was = opened
        opened = 0
        guard was == turn, turn > 0 else { return }
        Task {
            // Once the page has slid away.
            try? await Task.sleep(for: .seconds(0.6))
            guard let r = reply else { return }
            let busy = talk.turn != turn || !isBare || writing || !text.isEmpty || phase != .active || !GoingPro.nothingOpen
            let last = offeredAt > 0 ? Date(timeIntervalSinceReferenceDate: offeredAt) : nil
            guard AskOffer.shows(.init(answered: r.counts && !locked, cautious: r.cautious, opened: true, limited: limited, last: last,
                                       allowed: ProNudge.shared.mayOffer && !ProNudge.shared.used, ready: ready == turn, busy: busy), now: .now) else { return }
            offeredAt = Date.now.timeIntervalSinceReferenceDate
            ProNudge.shared.use()
            thanking = true
        }
    }

    private func act(_ what: AskReply.Do, _ r: AskReply) {
        switch what {
        case .openVisit(let id):
            guard store.visits.contains(where: { $0.id == id }) else { return }
            path.append(Route.visit(id))
            openedPlace()
        case .addPlace: adding = true
        case .signIn: signing = true
        case .tryCity(let city, let country): landed = false; picture = nil; Task { await talk.tryCity(city, country) }
        case .plan(let q): handOver(q)
        }
    }
}

extension ProFrom: Identifiable { var id: String { rawValue } }

/// Words arrive the way everything heavy does: a little late, a little from below, then still.
private struct Rise: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var on = false
    func body(content: Content) -> some View {
        content.opacity(on ? 1 : 0).offset(y: on || still ? 0 : 16)
            .onAppear { withAnimation(.smooth(duration: still ? 0.3 : 0.6).delay(0.15)) { on = true } }
    }
}

/// Something to say next, ready to tap: plainly a button, and never mistaken for a sentence.
private struct AskSuggestion: View {
    let text: String
    var body: some View {
        Text(text).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink).fixedSize()
            .padding(.horizontal, 16).frame(minHeight: 40)
            .background { Capsule().fill(Ember.ink.opacity(0.1)).overlay(Capsule().strokeBorder(Ember.ink.opacity(0.22), lineWidth: 1)) }
            .contentShape(Capsule()).tapTarget()
    }
}

/// What it's doing, one true line at a time.
private struct AskSteps: View {
    let steps: [String]
    @State private var at = 0
    var body: some View {
        Text(steps[min(at, steps.count - 1)]).font(Typo.body).foregroundStyle(Ember.ink2)
            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
            .accessibilityIdentifier("ask.looking")
            .task {
                while at < steps.count - 1 {
                    try? await Task.sleep(for: .seconds(0.9))
                    if Task.isCancelled { return }
                    withAnimation(Weight.fade) { at += 1 }
                }
            }
    }
}

// MARK: - The picture on the card

enum AskPicture {
    /// No photo of their own: the card carries the name instead.
    static func isBare(_ v: Visit) -> Bool { v.photoFiles.isEmpty && !sample }
    #if DEBUG
    private static let sample = Launch.has("-askPhoto")
    #else
    private static let sample = false
    #endif

    /// Their own photo from that visit, or the place's name on its kind's colour. Never anyone else's picture.
    @MainActor static func of(_ v: Visit, named: Bool) async -> UIImage? {
        // Read from the disk off the main thread: the metal is moving while this happens.
        if let f = v.photoFiles.first, let img = await Task.detached(operation: { PhotoCache.large(f) }).value { return img }
        #if DEBUG
        // Tests: stripes and dots, so a photo that doesn't line up shows.
        if sample {
            return UIGraphicsImageRenderer(size: CGSize(width: 900, height: 1200)).image { c in
                for i in 0..<12 { UIColor(hue: CGFloat(i) / 12, saturation: 0.6, brightness: 0.8, alpha: 1).setFill(); c.fill(CGRect(x: 0, y: i * 100, width: 900, height: 100))
                    UIColor.white.setFill(); c.cgContext.fillEllipse(in: CGRect(x: 40 + i * 65, y: i * 100 + 15, width: 70, height: 70)) }
            }
        }
        #endif
        let r = ImageRenderer(content: AskBareCard(name: named ? v.place.name : "", kind: v.place.experience).frame(width: 320, height: 290).environment(\.colorScheme, .dark))
        r.scale = 3
        return r.uiImage
    }

    /// Too soft to make anything out, on the metal and on top of it.
    static func blurred(_ i: UIImage?) -> UIImage? {
        guard let i, let c = CIImage(image: i) else { return i }
        let f = CIFilter.gaussianBlur()
        f.inputImage = c.clampedToExtent()
        f.radius = Float(max(c.extent.width, c.extent.height) * 0.06)
        guard let o = f.outputImage?.cropped(to: c.extent), let g = CIContext().createCGImage(o, from: c.extent) else { return nil }
        return UIImage(cgImage: g)
    }
}

private struct AskBareCard: View {
    let name: String
    let kind: Experience
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            KindLight(kind: kind, words: CGRect(x: 0, y: 110, width: 320, height: 180))
            Text(name).font(Typo.fixedDisplay(name.count > 26 ? 34 : name.count > 14 ? 42 : 54)).tracking(-1.2)   // design-ok: art on the shape, drawn at a fixed size
                .foregroundStyle(.white)
                .minimumScaleFactor(0.5).multilineTextAlignment(.leading).padding(24)
        }
    }
}

/// "Sign in" on Ask's own answer: it said to, with no way to do it.
private struct AskSignIn: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Sign in first.").typo(.title).foregroundStyle(Ember.ink)
                Text("Picks come from your friends and everyone on Chili.").font(Typo.body).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
                SignInButtons()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.margin + 4)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground)
    }
}
#endif
