import SwiftUI
import MapKit
import UserNotifications

#if !APPCLIP
// MARK: - The first open, in seven beats: your eating type inside a minute
//
//   1 film (black, one ember, the lit globe, the mark, the line; your friend's face if their invite brought you)
//   2 name three places you love (search, or tap ones you know; three slots fill in)
//   3 a verdict each (one at a time, let go and it moves on)
//   4 reveal (the sparks fall into your card and it lights from inside)
//   5 keep it (Apple, Google or later; the camera pulls back into Home's map)
//   6 your username (only a new account, UsernameStep.swift)
//   7 share the places you named with friends (ShareThree.swift)
//
// Nothing here guesses where you've been. A place is on your map because you picked it, by name and area. No photo
// library, no microphone and no location question anywhere in it.
//
// Bringing a list in, bookings, friends and what you don't eat come after, one quiet card at a time on Home (NextUp.swift).
// Restaurant, café or bar comes from the place itself, never a question. No notification prompt here: it's asked after
// your first real log (NudgeAsk). Screenshots: -demo -onboarding -step <name>.

enum OnboardStep: String, CaseIterable {
    case welcome, name, rate, reveal, save, username, share
    /// Position for the progress bar.
    var progress: Double { Double(Self.allCases.firstIndex(of: self) ?? 0) }
    var counted: SetupSteps.Step {
        switch self {
        case .welcome: .opening
        case .name: .places
        case .rate: .verdicts
        case .reveal: .reveal
        case .save: .keep
        case .username: .username
        case .share: .share
        }
    }
}

struct OnboardingView: View {
    /// True when they went all the way through, false for "Sign in" on the first screen.
    var onFinish: (Bool) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session

    @State private var step: OnboardStep = OnboardStep(rawValue: Launch.value("-step") ?? "") ?? .welcome
    @State private var history: [OnboardStep] = []
    @State private var places: [Place] = []
    /// Your verdicts from the rate step, by place.
    @State private var ratings: [String: Rating] = [:]
    @State private var committed = Set<String>()
    /// Each place's visit, named before it's logged: logging it again after a restart finds it already there.
    @State private var visitIDs: [String: String] = [:]
    @State private var finished = false
    @State private var signIn = false
    /// The last beat: the camera pulling back into Home's map before the cover goes.
    @State private var leaving = false
    /// Signed in on the last screen, seeing what the account already has.
    @State private var settling = false
    /// Making you friends with whoever invited you, started the moment you signed in. Whether it went through.
    @State private var joining: Task<Bool, Never>?
    @StateObject private var starter = StarterModel()

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                if step == .name || step == .rate { topBar.transition(.opacity) }
                page
                    .id(step)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { v in
                                if v.startLocation.x < 40 && v.translation.width > 80 && abs(v.translation.height) < 80 { back() }
                            }
                    )
            }
            // iPad: one centred column on the full-screen cover, not a stretched phone (the film fills the screen).
            .readableColumn(step == .welcome || step == .save ? .infinity : Pad.column)
        }
        // On its way out it takes no touches, so a tap during the fade reaches Home underneath.
        .allowsHitTesting(!leaving)
        .animation(Weight.fade, value: step)
        .sensoryFeedback(.selection, trigger: step)
        .onChange(of: session.user) { _, u in
            guard u != nil else { return }
            signIn = false
            // From the last step, or "Sign in" on the first: your map comes back from the account.
            if step == .save { signedIn() } else if step == .welcome { finish(false) }
        }
        .onChange(of: step, initial: true) { _, s in SetupSteps.reached(s.counted) }
        // Where a law asks for it: after the opening, before there's an account.
        // The last step has the sign-in buttons, which ask everyone.
        .asksAge(step != .welcome && step != .save)
        .onAppear(perform: resume)
        .onChange(of: step) { keep() }
        .onChange(of: places) {
            for p in places where visitIDs[p.id] == nil { visitIDs[p.id] = UUID().uuidString.lowercased() }
            keep()
        }
        .onChange(of: ratings) { keep() }
        .sheet(isPresented: $signIn) { SignInSheet().presentationDetents([.height(344), .large]) }
        // The city's spots are looked up during the film, so the next screen has them waiting.
        .task { await starter.load(store) }
        .task { prepareForScreenshot() }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 16) {
            IconCircle(icon: "chevron.left", label: String(localized: "Back"), size: 40) { back() }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ember.ink.opacity(0.12))
                    Capsule().fill(Ember.fill)
                        .frame(width: max(10, g.size.width * step.progress / OnboardStep.save.progress))
                        .shadow(color: Ember.glow.opacity(0.6), radius: 6)
                }
            }
            .frame(height: 6)
            .accessibilityHidden(true)
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 8)
        .animation(.easeInOut(duration: 0.4), value: step)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: HookStep(start: { go(.name) }, signIn: { signIn = true })
        case .name: NameStep(places: $places, starter: starter, next: { go(places.isEmpty ? .save : .rate) })
        case .rate: RateStep(pool: places, ratings: $ratings, next: { commit(); go(.reveal) })
        case .reveal: RevealStep(places: places, ratings: ratings, next: { go(.save) })
        case .save: SaveStep(count: places.count, places: places.isEmpty ? store.visits.map(\.place) : places, leaving: leaving,
                             signedIn: session.user != nil, settling: settling, done: { if session.user != nil { signedIn() } else { leave() } })
        case .username: UsernameStep { if toShare.isEmpty { arrive() } else { go(.share) } }
        case .share: ShareThreeStep(places: toShare, done: arrive)
        }
    }

    /// The places worth sending: named in this setup, and none you'd never go back to.
    private var toShare: [Place] {
        guard AppConfig.demo || session.user?.shareThree == true else { return [] }
        return places.filter { (ratings[$0.id] ?? .goBack).rawValue >= Rating.goBack.rawValue }
    }

    // MARK: Leaving halfway

    /// Closed or killed partway: the same screen again, with the places and verdicts still there.
    private func resume() {
        guard !AppConfig.demo, !Launch.has("-step"), step == .welcome, places.isEmpty, let d = SetupDraft.load(), let s = OnboardStep(rawValue: d.step), s != .welcome else { return }
        places = d.places
        visitIDs = d.visitIDs
        ratings = d.ratings.compactMapValues(Rating.init(rawValue:))
        history = s == .rate ? [.welcome, .name] : [.welcome]
        step = s
        // Closed before the phone had finished saving them: only the missing ones go in.
        if s == .reveal || s == .save { commit() }
    }
    private func keep() {
        guard !AppConfig.demo, !finished, step != .welcome || !places.isEmpty else { return }
        SetupDraft(step: step.rawValue, places: places, ratings: ratings.mapValues(\.rawValue), visitIDs: visitIDs).save()
    }

    // MARK: Moving around

    private func go(_ next: OnboardStep) {
        withAnimation(Weight.fade) {
            history.append(step)
            step = next
        }
    }

    private func back() {
        // Past the reveal your spots are logged: going back would log them twice.
        guard step == .name || step == .rate, let prev = history.popLast() else { return }
        withAnimation(Weight.fade) { step = prev }
    }

    /// Puts what you named on your map with the verdicts you gave: best first, and in the order you said them where two
    /// tie. "Which one wins?" sorts out the rest as you log more.
    private func commit() {
        var rankedNext: [String: Int] = [:]
        let ordered = places.enumerated().sorted { a, b in
            let x = (ratings[a.element.id] ?? .goBack).rawValue, y = (ratings[b.element.id] ?? .goBack).rawValue
            return x != y ? x > y : a.offset < b.offset
        }.map(\.element)
        for p in ordered where committed.insert(p.id).inserted && !AppConfig.demo && !store.visits.contains(where: { $0.id == visitIDs[p.id] }) {
            // Only a verdict you gave is ever saved.
            guard let verdict = ratings[p.id] else { continue }
            // Each kind ranks apart, country by country.
            let shelf = p.experience.rawValue + "|" + store.countryKey(p)
            let position = rankedNext[shelf, default: 0]
            rankedNext[shelf] = position + 1
            let v = Visit(id: visitIDs[p.id] ?? UUID().uuidString.lowercased(), place: p, visitDate: Calendar.current.startOfDay(for: .now), moment: "",
                          rating: verdict, rank: nil, vibes: [], answers: [:], note: "", with: [])
            _ = store.log(v, rankPosition: position)
            RateQueue.shared.remove(p)
        }
        if let busiest = Dictionary(grouping: places.filter { !$0.city.isEmpty }, by: \.city).max(by: { $0.value.count < $1.value.count })?.key {
            store.cityID = busiest
        }
    }

    /// Signed in on the last screen: a new account picks its username, anyone else goes straight in.
    private func signedIn() {
        guard !settling else { return }
        settling = true
        joinThem()
        Task {
            // The account's own spots are on their way down. Not waited for long.
            for _ in 0..<40 where session.busy { try? await Task.sleep(for: .milliseconds(100)) }
            guard needsUsername else { arrive(); return }
            // Setup is done from here: closed on this step, Chili opens on Home next time.
            finished = true
            SetupDraft.clear()
            UserDefaults.standard.set(true, forKey: "onboarded")
            go(.username)
        }
    }

    /// Spots that didn't come from this setup mean the account isn't new. One saved in 1.3.5 was never final, so it's asked about.
    private var needsUsername: Bool {
        guard API.token != nil, let u = session.user, !u.hasFinalUsername else { return false }
        let named = Set(visitIDs.values)
        return u.username != nil || !store.visits.contains { !named.contains($0.id) }
    }

    /// "Join Ana" was the button you came in on: friends from the moment you're signed in, not at the end of setup, so she
    /// sees you while you're still picking a name. A visit's link does the same, and the visit opens once you're in.
    private func joinThem() {
        guard joining == nil, !AppConfig.demo else { return }
        if let token = UserDefaults.standard.string(forKey: "outing.waiting") { Task { _ = await OutingStore.shared.claim(token) } }
        guard let ask = InviteWaiting.ask, ask.crew == nil, UserDefaults.standard.bool(forKey: Self.saidYes),
              ask.code.caseInsensitiveCompare(session.user?.inviteCode ?? "") != .orderedSame else { return }
        joining = Task { await store.acceptInvite(ask.code, key: ask.key) }
    }

    /// In. "Join Thursday dinner lot" was the button you came in on, so that happens now.
    private func arrive() {
        Task {
            if let ask = InviteWaiting.ask, UserDefaults.standard.bool(forKey: Self.saidYes) {
                if ask.crew != nil {
                    if let id = await Crews.shared.join(ask) { AppRouter.shared.show(crew: id) }
                } else if joining == nil, await store.acceptInvite(ask.code, key: ask.key) { AppRouter.shared.tab = "friends" }
            }
            // Asked at sign-in. No signal then: once more now. After that it waits on Home.
            if let joining {
                var ok = await joining.value
                if !ok, let ask = InviteWaiting.ask { ok = await store.acceptInvite(ask.code, key: ask.key) }
                if ok { AppRouter.shared.tab = "friends" }
            }
            UserDefaults.standard.removeObject(forKey: Self.saidYes)
            leave()
        }
    }
    /// The first screen's button named who you were joining, and you tapped it.
    static let saidYes = "invite.saidYes"

    /// The camera pulls back, then the cover fades into Home's map.
    private func leave() {
        guard !leaving else { return }
        if step == .username || step == .share { finish(true); return }   // no map behind these to pull back into
        withAnimation(.easeInOut(duration: 0.9)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(900))
            finish(true)
        }
    }

    private func finish(_ through: Bool) {
        SetupDraft.clear()
        finished = true
        SetupSteps.reached(.done)
        onFinish(through)
    }

    /// For `-demo -onboarding -step X`: fill in what the earlier steps would have produced.
    private func prepareForScreenshot() {
        #if DEBUG
        // UI tests on a local server start here with three places named, as the search needs Apple's.
        if !AppConfig.demo, Launch.has("-threeNamed"), places.isEmpty {
            places = ["dishoom", "kiln", "monmouth"].map(DemoSpots.place)
            return
        }
        #endif
        guard AppConfig.demo, step != .welcome, step != .name else { return }
        var seen = Set<String>()
        places = Array(store.visits.map(\.place).filter { (!DemoSpots.singapore || $0.city == "Singapore") && seen.insert($0.id).inserted }.prefix(3))
        for (p, r) in zip(places, [Rating.obsessed, .goBack, .obsessed]) { ratings[p.id] = r }
    }
}

/// What you'd said when setup was left halfway. On this phone only, gone once you're in.
private struct SetupDraft: Codable {
    var step: String
    var places: [Place]
    var ratings: [String: Int]
    var visitIDs: [String: String]
    private static let key = "setup.draft"
    static func load() -> SetupDraft? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(SetupDraft.self, from: $0) } }
    func save() { if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) } }
    static func clear() { UserDefaults.standard.removeObject(forKey: key) }
}

// MARK: - 1. The film, then the way in

private struct HookStep: View {
    var start: () -> Void
    var signIn: () -> Void
    @State private var invite: InviteAsk? = HookStep.waiting
    @State private var inviter: String?
    /// The crew the link leads into, once the server has said.
    @State private var crew: CrewLinkInfo?
    @State private var mayPaste = false
    /// A friend's guide was pasted: it opens as soon as they're in.
    @State private var guideKept = false
    /// The eight cards that say how Chili works are up.
    @State private var looking = Launch.has("-how")
    /// Pasted the link to a visit somebody shared with them.
    @State private var guest = UserDefaults.standard.string(forKey: "outing.waiting") != nil

    @AppStorage(FilmBeat.seenKey) private var seen = false
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var began = Date.now
    /// On its last frame: seen before, skipped, or Reduce Motion.
    @State private var still = true
    @State private var words = false
    @State private var way = false
    /// The globe has turned to a stop.
    @State private var done = false
    /// Where the logo rests, beside Sign in.
    @State private var corner: CGRect?
    /// Where the words begin, so the logo can keep clear of them.
    @State private var wordsTop: CGFloat?
    @State private var score = FilmScore()
    @State private var rolling: Task<Void, Never>?

    /// Seen before, or motion isn't wanted: straight to the last frame.
    private static var noFilm: Bool {
        (UserDefaults.standard.bool(forKey: FilmBeat.seenKey) && !Launch.has("-film")) || UIAccessibility.isReduceMotionEnabled || UIAccessibility.isVoiceOverRunning
    }
    @AppStorage("appearance") private var appearance = 2
    private var day: Bool { appearance == 1 || (appearance == 0 && UIScreen.main.traitCollection.userInterfaceStyle == .light) }

    private static var waiting: InviteAsk? {
        AppConfig.demo && Launch.has("-crewInvite") ? InviteAsk(code: "DEMO", key: nil, crew: "demodemodemodemo") : InviteWaiting.ask
    }
    private var startTitle: String {
        if let c = crew?.crew { return String(localized: "Join \(c.name)") }
        guard invite != nil else { return String(localized: "Log my first place") }
        return inviter.map { String(localized: "Join \($0)") } ?? String(localized: "Join them")
    }

    /// Into setup. The button named who you were joining, so that's remembered.
    private func begin() {
        UserDefaults.standard.set(invite != nil, forKey: OnboardingView.saidYes)
        start()
    }

    private func look(_ on: Bool) { withAnimation(.easeInOut(duration: 0.3)) { looking = on } }

    /// Somebody a friend sent goes straight in on the main button. Anybody else is asked to look round first.
    private var ways: some View {
        VStack(spacing: 8) {
            if invite == nil {
                EmberButton(title: String(localized: "Take a look"), height: 52) { look(true) }.accessibilityIdentifier("hook.look")
                second(startTitle, "hook.start") { begin() }
            } else {
                EmberButton(title: startTitle, height: 52) { begin() }.accessibilityIdentifier("hook.start")
                second(String(localized: "Take a look"), "hook.look") { look(true) }
            }
        }
    }
    private func second(_ title: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 48).contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(id)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            FirstOpenFilm(still: still, started: began, done: done, day: day, markY: size >= .xxLarge ? 0.24 : 0.33, corner: corner, wordsTop: wordsTop)
                .environment(\.colorScheme, .dark)   // the film is night in both modes; it brings up the day's ground itself
            VStack(alignment: .leading, spacing: 16) {
                if invite != nil {
                    // Someone sent you: their face first.
                    HStack(spacing: 12) {
                        InviterFace(name: inviter, size: 40)
                        Text(inviter.map { String(localized: "\($0) invited you to Chili") } ?? String(localized: "A friend invited you to Chili")).font(.system(.headline)).foregroundStyle(Ember.ink)
                    }
                    .padding(.vertical, 8).padding(.leading, 8).padding(.trailing, 16)   // two lines, in a longer language, keep off the edge
                    .glass(Capsule())
                    .transition(.opacity)
                    .opacity(way ? 1 : 0)
                }
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: -4) {
                        Text("Never forget")
                        Text("a good spot.")
                    }
                    .typo(.large).foregroundStyle(Ember.ink)
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("hook.line")
                    .accessibilityAddTraits(.isHeader)
                    // What Chili is, for somebody who has never heard of it. Short: the globe lives in the room it leaves.
                    Text("Every restaurant, café and bar you've been to, and what you thought of each.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .opacity(words ? 1 : 0)
                .offset(y: words || reduce ? 0 : 14)
                VStack(spacing: 8) {
                    ways
                    if guideKept {
                        Text("Your friend's guide opens as soon as you're in.").font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).frame(minHeight: 50)
                    } else if guest {
                        Text("Your invite is in. Make your account and the visit will be waiting.")
                            .font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, minHeight: 50)
                    } else if invite == nil && mayPaste {
                        // A link copied from Messages before the install: one tap to bring it in.
                        HStack(spacing: 12) {
                        Text("Got an invite link?").font(Typo.secondary).foregroundStyle(Ember.ink2)
                        PasteButton(payloadType: String.self) { strings in
                            #if !APPCLIP
                            if let guide = strings.lazy.compactMap({ GuideLink.find($0) }).first {
                                Task { @MainActor in
                                    GuideLink.wait(guide); Attribution.note(guide); buzz(.medium)
                                    withAnimation(.easeOut(duration: 0.4)) { guideKept = true }
                                }
                                return
                            }
                            #endif
                            // A visit somebody shared with them: it opens once they're signed in.
                            if let url = strings.lazy.compactMap({ OutingStore.guestLink(in: $0) }).first {
                                Task { @MainActor in
                                    UserDefaults.standard.set(url.lastPathComponent, forKey: "outing.waiting")
                                    Attribution.note(url)
                                    ByLink.note()
                                    buzz(.medium)
                                    withAnimation(.easeOut(duration: 0.4)) { guest = true }
                                }
                                return
                            }
                            guard let found = strings.lazy.compactMap({ InviteAsk(text: $0) }).first else { return }
                            Task { @MainActor in
                                InviteWaiting.save(found)
                                Attribution.noteInvite(found.code)
                                buzz(.medium)
                                withAnimation(.easeOut(duration: 0.4)) { invite = found }
                            }
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                        .tint(day ? Ember.ink : Ember.solidGlass)   // its own words are always white
                        .frame(height: 50)
                        .accessibilityLabel("Use my invite")
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 8)
                .opacity(way ? 1 : 0)
                .offset(y: way || reduce ? 0 : 26)
            }
            // The whole block, not the lines that slide up inside it: this is where they come to rest.
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
                // Set outright the first time; after that a row joining the words moves the logo along with it.
                withAnimation(wordsTop == nil || reduce ? nil : .easeOut(duration: 0.4)) { wordsTop = top }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 12)
            .readableColumn()   // iPad: the film fills the screen, the words and buttons keep to a column
            // The logo's corner, and the way back in for somebody who has an account.
            HStack {
                Color.clear.frame(width: 40, height: 40)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { corner = $0 }
                    .accessibilityHidden(true)
                Spacer()
                Button { signIn() } label: { Text("Sign in").lineLimit(1) }
                    .buttonStyle(.glass(dark: false))
                    .accessibilityIdentifier("hook.signIn")
                    .opacity(way ? 1 : 0)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 4)
            .frame(maxHeight: .infinity, alignment: .top)
            // Anywhere on the screen skips to the end.
            if !way {
                Color.clear.contentShape(Rectangle()).ignoresSafeArea().onTapGesture { skip() }
                    .accessibilityHidden(true)
                    .transition(.identity)   // gone at once: fading out, it ate the first tap on the button under it
            }
            if looking {
                // An invite's way in is a promise ("Join Priya"), so it's only ever on its own button.
                HowChiliWorks(last: startTitle, leave: invite == nil ? String(localized: "Start logging") : String(localized: "Done"),
                              finish: begin, skip: { invite == nil ? begin() : look(false) }, close: { look(false) })
                    .transition(.opacity).zIndex(1)
                    .accessibilityAddTraits(.isModal)
            }
        }
        // The look you chose, from the first frame. Turning the whole app from night to day as the film ended stopped the film
        // for a fifth of a second.
        .environment(\.colorScheme, day ? .light : .dark)
        .preference(key: PosterUp.self, value: looking || !day)
        .task(id: invite) {
            crew = nil
            guard let invite else { return }
            if let t = invite.crew, let c = await CrewLinkInfo.load(t) { inviter = c.first; crew = c } else { inviter = await InviterFace.name(invite.code) }
        }
        // The link that opened Chili can land just after this screen does.
        .onReceive(NotificationCenter.default.publisher(for: InviteWaiting.changed).receive(on: RunLoop.main)) { _ in
            if invite != InviteWaiting.ask { withAnimation(.easeOut(duration: 0.4)) { invite = InviteWaiting.ask } }
        }
        .onAppear { roll() }
        .onDisappear { rolling?.cancel(); score.stop() }
        .task {
            #if DEBUG
            // Screenshots: -pasteRow, as if a link had been copied.
            if AppConfig.demo, Launch.has("-pasteRow") { try? await Task.sleep(for: .seconds(0.3)); withAnimation(.easeOut(duration: 0.4)) { mayPaste = true }; return }
            #endif
            // Only ask iOS whether the clipboard might hold a link: nothing is read until you tap Paste.
            guard invite == nil, UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings else { return }
            if let found = try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL]), found.contains(\.probableWebURL) {
                withAnimation(.easeOut(duration: 0.4)) { mayPaste = true }
            }
        }
    }

    private func roll() {
        guard rolling == nil else { return }
        if HookStep.noFilm || reduce {
            seen = true
            done = true
            withAnimation(.easeOut(duration: 0.6)) { words = true; way = true }
            return
        }
        _ = SparkField.mark   // drawn up before the clock starts, so the first frames don't hitch
        began = .now
        still = false
        score.play()
        rolling = Task {
            func wait(until t: Double) async -> Bool {
                try? await Task.sleep(for: .seconds(max(0, t - Date.now.timeIntervalSince(began))))
                return !Task.isCancelled
            }
            guard await wait(until: FilmBeat.line) else { return }
            withAnimation(Weight.settle) { words = true }
            guard await wait(until: FilmBeat.button) else { return }
            withAnimation(Weight.settle) { way = true }
            seen = true
            guard await wait(until: FilmBeat.rest) else { return }
            done = true
        }
    }

    private func skip() {
        guard !still, !way else { return }
        rolling?.cancel()
        score.stop()
        Haptics.verdictSaved()
        seen = true
        withAnimation(.easeOut(duration: 0.3)) { still = true; words = true; way = true }
    }
}

// MARK: - 2. Name three places you love

private struct NameStep: View {
    @Binding var places: [Place]
    @ObservedObject var starter: StarterModel
    var next: () -> Void
    @StateObject private var search = PlaceSearch()
    @FocusState private var typing: Bool
    @Environment(\.dynamicTypeSize) private var type

    static let goal = 3
    private var full: Bool { places.count >= Self.goal }
    /// Looking for a place with the keyboard up on a small iPhone: the headline and the button step aside, or what's found is hidden.
    private var tight: Bool { typing && searching && UIScreen.main.bounds.height < 700 }
    private var searching: Bool { !search.query.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                if !tight {
                    Text("Name three places you love.").typo(.large).foregroundStyle(Ember.ink)
                        .lineLimit(2).minimumScaleFactor(0.7).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .accessibilityAddTraits(.isHeader)
                        .transition(.opacity)
                    if places.isEmpty {
                        Text("One is enough to start.").font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 4).padding(.top, -12).transition(.opacity)
                    }
                }
                slots
                if !full { field.transition(.opacity) }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 16)
            if full {
                // All three, on one map: what you've just made.
                NamedMap(places: places)
                    .padding(.horizontal, Theme.margin).padding(.bottom, 16)
                    .transition(.opacity)
            } else {
                ScrollView {
                    Group { if searching { results } else { tiles } }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 16)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            Group {
                if places.isEmpty {
                    if !typing { TextLink(title: String(localized: "Skip for now")) { next() }.frame(maxWidth: .infinity, minHeight: 44) }
                } else if !(typing && searching) {   // back as soon as one is picked or the field is empty
                    PrimaryButton(title: places.count == 1 ? String(localized: "Rate it") : String(localized: "Rate these \(places.count)")) { typing = false; next() }
                        .accessibilityIdentifier("rate")
                }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
            .background(alignment: .top) {
                // The list fades out before the button instead of running into it.
                if !full {
                    LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom)
                        .frame(height: 28).offset(y: -28).allowsHitTesting(false)
                }
            }
        }
        .animation(.easeInOut(duration: 0.3), value: places)
        .animation(.easeInOut(duration: 0.25), value: typing)
        .animation(.easeInOut(duration: 0.25), value: searching)
        .sensoryFeedback(.impact(weight: .medium), trigger: places.count) { old, new in new > old }
        .onChange(of: starter.centre?.latitude, initial: true) { _, _ in
            // Typing "Atlas" looks round your city first, without asking where you are.
            if let c = starter.centre { search.setRegion(center: c, span: 0.1) }
        }
    }

    private func toggle(_ p: Place) {
        if let i = places.firstIndex(where: { Self.same($0, p) }) { places.remove(at: i); return }
        guard !full else { return }
        places.append(p)
        // Ready for the next name: the field empties and the keyboard stays, until there are three.
        search.query = ""
        if full { typing = false }
    }

    /// Search and the tiles can hand back the same place under two Apple IDs.
    private static func same(_ a: Place, _ b: Place) -> Bool {
        a.id == b.id || (PlaceSearch.sameName(a.name, b.name) && CLLocation(latitude: a.lat, longitude: a.lng).distance(from: CLLocation(latitude: b.lat, longitude: b.lng)) < 200)
    }

    // MARK: The three slots

    private var slots: some View {
        let across = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return across {
            ForEach(0..<Self.goal, id: \.self) { i in slot(places.indices.contains(i) ? places[i] : nil) }
        }
        .fixedSize(horizontal: false, vertical: true)   // all three as tall as the tallest name needs
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(places.count) of \(Self.goal)")
    }

    @ViewBuilder private func slot(_ p: Place?) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        ZStack {
            shape.fill(Ember.ink.opacity(0.045)).overlay(shape.strokeBorder(Ember.line, lineWidth: 1))
            if let p {
                Button { toggle(p) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(alignment: .top) {
                            ExperienceIcon(experience: p.experience, color: .white).frame(width: 15, height: 15)
                            Spacer(minLength: 0)
                            Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                        }
                        Spacer(minLength: 4)
                        FullName(p.name).foregroundStyle(.white)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .background { EmberFill(shape: shape, glow: false) }
                    .contentShape(shape)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("\(p.name), \(whereabouts(p))")
                .accessibilityHint("Takes it off")
                .id(p.id)
                .transition(.scale(scale: 0.86).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity)
        .accessibilityHidden(p == nil)
    }

    private func whereabouts(_ p: Place) -> String {
        var parts = [PlaceSearch.mall(of: p.id) ?? p.areaName ?? p.area, p.city].filter { !$0.isEmpty }
        if parts.count == 2, parts[0] == parts[1] { parts.removeLast() }
        return parts.isEmpty ? loc(p.experience.single) : parts.joined(separator: ", ")
    }

    // MARK: Searching

    private var field: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").foregroundStyle(Ember.ink2).accessibilityHidden(true)
            TextField("", text: $search.query).hint("Search any spot", empty: search.query.isEmpty)
                .font(Typo.body).focused($typing).submitLabel(.search).autocorrectionDisabled()
                .accessibilityIdentifier("name")
            if search.loading { ProgressView().controlSize(.small) }
            else if searching {
                Button { search.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3).tapTarget() }
                    .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .glass(Capsule())
        .contentShape(Capsule())
        .onTapGesture { typing = true }
    }

    /// Your city's first, then the rest of the world. Naming an area ("dishoom shoreditch") already puts it first.
    private var found: [Place] {
        var items = search.items
        if search.zone == nil, let c = starter.centre {
            let home = CLLocation(latitude: c.latitude, longitude: c.longitude)
            func near(_ i: MKMapItem) -> Bool { (i.placemark.location?.distance(from: home) ?? .infinity) < 60_000 }
            items = items.filter(near) + items.filter { !near($0) }
        }
        return items.prefix(12).map { Place(item: $0) }
    }

    @ViewBuilder private var results: some View {
        let found = found
        if found.isEmpty, !search.loading {
            Text("Nothing by that name. Try the area too, like “Monmouth Borough”.").font(.subheadline).foregroundStyle(Ember.ink2)
                .padding(.horizontal, 4).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
        }
        VStack(spacing: 0) {
            ForEach(Array(found.enumerated()), id: \.offset) { i, p in
                let on = places.contains { Self.same($0, p) }
                Button { withAnimation { toggle(p) } } label: { row(p, on: on) }
                    .buttonStyle(.row)
                    .lineAbove(i > 0)
                    .accessibilityIdentifier("result")
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func row(_ p: Place, on: Bool) -> some View {
        HStack(spacing: 16) {
            ExperienceIcon(experience: p.experience, color: Ember.ink).frame(width: 18, height: 18)
                .frame(width: 36, height: 36).background(p.experience.color.opacity(0.14), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                FullName(p.name).foregroundStyle(Ember.ink)
                Text(whereabouts(p)).font(.subheadline).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            Image(systemName: on ? "checkmark.circle.fill" : "plus.circle").font(.title3).foregroundStyle(on ? Ember.ember : Ember.ink3).accessibilityHidden(true)
        }
        .padding(.horizontal, 8).padding(.vertical, 12).frame(minHeight: 58)
    }

    // MARK: Tapping them

    @ViewBuilder private var tiles: some View {
        if !starter.tiles.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(starter.city.isEmpty ? String(localized: "Or tap ones you love") : String(localized: "Or tap ones you love in \(locCity(starter.city))"))
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Ember.ink2).padding(.horizontal, 4)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: type.isAccessibilitySize ? 1 : Pad.isPad ? 3 : 2), spacing: 12) {
                    ForEach(starter.tiles.prefix(12)) { t in
                        StarterTile(place: t.place, on: places.contains { Self.same($0, t.place) }) { withAnimation { toggle(t.place) } }
                            .accessibilityIdentifier("tile")
                    }
                }
            }
        }
    }
}

/// Your three places, dropping in on a map that frames all of them.
private struct NamedMap: View {
    let places: [Place]
    var body: some View {
        GeometryReader { g in
            Map(initialPosition: .rect(PinFrame.rect(places.map(\.coordinate), in: g.size, clear: CGRect(origin: .zero, size: g.size).insetBy(dx: 56, dy: 64)))) {
                ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { NamedPin(place: p, delay: 0.25 + 0.16 * Double(i)) }
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            .id(Int(g.size.width))
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .accessibilityHidden(true)
    }
}

private struct NamedPin: View {
    let place: Place
    let delay: Double
    @State private var on = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        StandingPin(face: .been(place.experience), size: 34)
            .offset(y: on || still ? 0 : -46)
            .opacity(on ? 1 : 0)
            .onAppear { withAnimation(.spring(response: 0.42, dampingFraction: 0.7).delay(still ? 0 : delay)) { on = true } }
    }
}

// MARK: - 3. A verdict each

/// One place, the whole screen: its picture, its name and the heat slider. Let go and the next one comes.
private struct RateStep: View {
    let pool: [Place]
    @Binding var ratings: [String: Rating]
    var next: () -> Void
    @State private var i = 0
    @State private var opened = false
    @State private var moving: Task<Void, Never>?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        if pool.indices.contains(i) {
            let p = pool[i]
            VStack(alignment: .leading, spacing: 0) {
                PlaceThumb(place: p, size: CGSize(width: 700, height: 900), corner: 28, hero: true)
                    // The picture gives way first, so the name and the slider always have their room.
                    .frame(minHeight: 60, maxHeight: .infinity).frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .overlay(alignment: .topTrailing) {
                        if pool.count > 1 {
                            Text("\(i + 1) of \(pool.count)").font(.subheadline.weight(.semibold)).foregroundStyle(Ember.ink)
                                .padding(.horizontal, 16).frame(minHeight: 34).glass(Capsule(), shadow: false).padding(12).sameInBothModes()
                        }
                    }
                VStack(alignment: .leading, spacing: 4) {
                    FullName(p.name, step: .title).foregroundStyle(Ember.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text([loc(p.experience.single), p.areaName ?? p.area, p.city].reduce(into: [String]()) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }.joined(separator: ", "))
                        .font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4).padding(.top, 16).padding(.bottom, 16)
                RatingSlider(rating: Binding(get: { ratings[p.id] }, set: { ratings[p.id] = $0 }),
                             onTouch: { moving?.cancel() }, onSettle: { settled(p) })
                if voiceOver {
                    PrimaryButton(title: String(localized: "Next")) { settled(p) }.padding(.top, 12).disabled(ratings[p.id] == nil)
                } else {
                    Text("Slide to choose a rating.").font(.subheadline).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity).padding(.top, 16)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 16)
            .dynamicTypeSize(...(UIScreen.main.bounds.height < 700 ? DynamicTypeSize.xxxLarge : .accessibility2))
            .id(p.id)
            .transition(.opacity)
            // Back after leaving halfway: on to the first one without a verdict.
            .onAppear { if !opened { opened = true; i = pool.firstIndex { ratings[$0.id] == nil } ?? 0 } }
        }
    }

    private func settled(_ p: Place) {
        guard ratings[p.id] != nil else { return }
        moving?.cancel()
        moving = Task {
            // Long enough to see the word land, and to grab it again.
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled else { return }
            Haptics.verdictSaved()
            if i + 1 < pool.count { withAnimation(Weight.fade) { i += 1 } } else { next() }
        }
    }
}

// MARK: - 4. Your type so far

/// Your card is there from the first frame, dark. Sparks from every side fall into it, it lights from inside, and it's
/// your eating type. One card the whole time: the sparks aim at the card's own frame, wherever layout puts it, and
/// everything that lights it is drawn in its shape.
private struct RevealStep: View {
    let places: [Place]
    let ratings: [String: Rating]
    var next: () -> Void
    @State private var began = Date.now
    /// 0 dark, 1 lit.
    @State private var light = 0.0
    /// The heat inside as the last sparks land; it cools to nothing.
    @State private var heat = 0.0
    @State private var words = false
    @State private var rest = false
    @State private var haptics = RevealHaptics()
    @EnvironmentObject var session: Session
    @Environment(\.accessibilityReduceMotion) private var still

    private var type: (String, String) { Self.earlyType(places) }
    private var name: String { session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "" }
    private static let gather = 1.45

    var body: some View {
        GeometryReader { g in
            let w = min(g.size.width - 2 * Theme.margin - 8, 300, g.size.height * (g.size.height < 760 ? 0.28 : 0.32))   // on a short phone the last line keeps its room above the button
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    card(w).frame(maxWidth: .infinity).padding(.top, max(28, g.size.height * 0.07))
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Your type so far").kicker()
                        Text(type.0).typo(.hero).foregroundStyle(Ember.ember).lineLimit(type.0.contains("-") ? 1 : 2).minimumScaleFactor(0.6)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        Text(type.1).font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    .opacity(words ? 1 : 0).offset(y: words || still ? 0 : 14)
                    Text(places.count < 3 ? "An early read. Every spot you add sharpens it." : "From \(places.count) spots. Every one you add sharpens it.")
                        .font(.subheadline).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 4)
                        .opacity(rest ? 1 : 0)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.bottom, 20)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Takes touches from the first frame, under a cover that fades. Switching touches on as it faded in lost any
                // tap that landed right then. Tapped early, the card just lights at once.
                PrimaryButton(title: String(localized: "See my map")) { rest ? next() : settle() }
                    .accessibilityIdentifier("seeMap")
                    .accessibilityHidden(!rest)
                    .padding(.horizontal, Theme.margin).padding(.bottom, 8).padding(.top, 12)
                    .overlay { Theme.ground.padding(.horizontal, -8).padding(.vertical, -32).opacity(rest ? 0 : 1).allowsHitTesting(false).accessibilityHidden(true) }   // design-ok: a mask a little wider than the words
            }
            .overlayPreferenceValue(CardFrame.self) { anchor in
                GeometryReader { all in
                    if !still, !rest, let anchor {
                        TimelineView(.animation) { tl in
                            SparkCanvas(field: .card, t: tl.date.timeIntervalSince(began), into: all[anchor], falling: true)
                        }
                    }
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
            }
        }
        .task { await play() }
        .onDisappear { haptics.stop() }
    }

    private struct CardFrame: PreferenceKey {
        static var defaultValue: Anchor<CGRect>? { nil }
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = nextValue() ?? value }
    }

    private func card(_ w: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: MetalCard.corner * w / MetalCard.size.width, style: .continuous)
        return MetalCard(a: Self.archetype(places), name: name, spots: places.count, glow: light)
            .overlay {
                ZStack {
                    // The dark lies over the art, the lettering and the edge alike, so they all come up together.
                    shape.fill(.black.opacity(0.84 * (1 - light)))
                    // design-ok: the light inside the card as it wakes
                    shape.fill(RadialGradient(colors: [Ember.c(0xFFF1E2).opacity(0.95), Ember.emberHi.opacity(0.75), Ember.ember.opacity(0.3)],
                                              center: .center, startRadius: 0, endRadius: 200))
                        .blendMode(.plusLighter).opacity(heat)
                }
                .allowsHitTesting(false)
            }
            .frame(width: w, height: w / MetalCard.ratio)
            .dynamicTypeSize(.large)   // drawn, like a real card: its lettering never outgrows it
            .anchorPreference(key: CardFrame.self, value: .bounds) { $0 }
    }

    private func settle() {
        withAnimation(.easeOut(duration: 0.5)) { light = 1; heat = 0; words = true; rest = true }
    }

    private func play() async {
        if still { return settle() }
        began = .now
        haptics.rumble(over: Self.gather)
        // It warms as they land, then catches.
        withAnimation(.easeIn(duration: Self.gather - 0.35).delay(0.35)) { light = 0.35; heat = 0.5 }
        try? await Task.sleep(for: .seconds(Self.gather))
        guard !rest else { return }
        haptics.thud()
        withAnimation(.easeOut(duration: 0.3)) { light = 1 }
        withAnimation(.easeOut(duration: 0.9)) { heat = 0 }
        try? await Task.sleep(for: .milliseconds(450))
        withAnimation(Weight.settle) { words = true }
        try? await Task.sleep(for: .milliseconds(600))
        withAnimation(.easeOut(duration: 0.4)) { rest = true }
    }

    /// A first guess from the mix, before the server has enough to name your real eating type.
    static func earlyType(_ places: [Place]) -> (String, String) {
        let n = Double(max(1, places.count))
        let share = { (e: Experience) in Double(places.filter { $0.experience == e }.count) / n }
        if places.count >= 2, share(.bar) >= 0.5 { return (String(localized: "The Night Owl"), String(localized: "You mostly go to bars.")) }
        if places.count >= 2, share(.coffee) >= 0.5 { return (String(localized: "The Café Regular"), String(localized: "You mostly go to cafés.")) }
        if share(.restaurant) >= 0.7 { return (String(localized: "The Table Hunter"), String(localized: "You mostly go to restaurants.")) }
        // The line only claims what you named: no nightcap for someone who said no bar.
        let everyKind = share(.bar) > 0 && share(.coffee) > 0 && share(.restaurant) > 0
        return (String(localized: "The All-Rounder"), everyKind ? String(localized: "You like cafés, restaurants and bars.") : places.count < 2 ? String(localized: "This is a first guess, from one place.") : String(localized: "You like more than one kind of place."))
    }

    /// The metal card's colour for the early read, from the server's own palette.
    static func archetype(_ places: [Place]) -> ArchetypeStore.Archetype {
        let t = earlyType(places)
        let key = t.0 == String(localized: "The Night Owl") ? "night" : t.0 == String(localized: "The Café Regular") ? "cafe"
            : t.0 == String(localized: "The Table Hunter") ? "street" : "cocktail"
        return ArchetypeStore.Archetype(key: key, title: t.0, line: t.1, mix: nil, facts: nil, card: nil)
    }
}

// MARK: - 5. Keep it

/// Your spots on the map, with Apple, Google or Later under them. Either way the words clear and the camera settles into
/// Home's own framing before the cover fades.
private struct SaveStep: View {
    let count: Int
    let places: [Place]
    let leaving: Bool
    let signedIn: Bool
    var settling = false
    var done: () -> Void
    @State private var camera: MapCameraPosition = .automatic

    /// The busiest city, so one trip abroad doesn't zoom the map out to the whole planet.
    private var main: [CLLocationCoordinate2D] {
        (Dictionary(grouping: places, by: \.city).max { $0.value.count < $1.value.count }?.value ?? places).map(\.coordinate)
    }

    var body: some View {
        GeometryReader { g in
            let top = g.safeAreaInsets.top, size = CGSize(width: g.size.width, height: g.size.height + top + g.safeAreaInsets.bottom)
            ZStack(alignment: .bottom) {
                Map(position: $camera) {
                    ForEach(places.prefix(40), id: \.id) { p in
                        Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { StandingPin(face: .been(p.experience), size: 26) }
                            .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .mapControlVisibility(.hidden)
                .allowsHitTesting(false)
                .ignoresSafeArea()
                .accessibilityHidden(true)
                .overlay {
                    LinearGradient(stops: [.init(color: .clear, location: 0.36), .init(color: Theme.ground.opacity(0.94), location: 0.56),
                                           .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                        .ignoresSafeArea().allowsHitTesting(false)
                        .opacity(leaving ? 0 : 1)
                }
                VStack(alignment: .leading, spacing: 16) {
                    Text(count > 0 ? "Keep your \(count) spots." : "Keep your spots.")
                        .typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Backed up, back on any phone you pick up next, and ready to swap with friends.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 8) {
                        if settling {
                            ProgressView().frame(maxWidth: .infinity, minHeight: 58)
                        } else if signedIn {
                            PrimaryButton(title: String(localized: "Show me my map")) { done() }
                        } else {
                            SignInButtons()
                            TextLink(title: String(localized: "Later")) { done() }.frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityIdentifier("later")
                        }
                    }
                    .padding(.top, 8)
                }
                .padding(.horizontal, Theme.margin).padding(.bottom, 8)
                .readableColumn()
                .opacity(leaving ? 0 : 1)
            }
            .onAppear {
                guard !main.isEmpty else { return }
                camera = .rect(PinFrame.rect(main, in: size, clear: CGRect(x: 56, y: top + 36, width: size.width - 112, height: size.height * 0.4 - top - 36)))
            }
            .onChange(of: leaving) { _, l in
                guard l, !main.isEmpty else { return }
                withAnimation(.easeInOut(duration: 0.9)) { camera = .rect(PinFrame.rect(main, in: size, clear: PinFrame.home(size, top: top, card: false))) }
            }
        }
    }
}

/// "Sign in" from the first screen.
private struct SignInSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome back.").typo(.title).foregroundStyle(Ember.ink)
            Text("Sign in and your map comes straight back.").font(Typo.body).foregroundStyle(Ember.ink2)
            SignInButtons(returning: true)
        }
        .padding(Theme.margin + 4)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Theme.ground)
    }
}


#else
/// The App Clip opens straight onto a game: it has no first open.
struct OnboardingView: View {
    var onFinish: (Bool) -> Void
    var body: some View { Color.clear.onAppear { onFinish(false) } }
}
#endif

@MainActor private func buzz(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}

/// The friend who invited you: their initial in an ember circle. Their first name comes from the server.
struct InviterFace: View {
    let name: String?
    var size: CGFloat = 48
    var body: some View {
        Text(String((name ?? "").prefix(1)).uppercased().ifEmpty("+"))
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(Ember.paper)
            .frame(width: size, height: size)
            .emberFill(Circle())
    }

    /// The first name behind an invite code, or nil (offline, or the server doesn't say yet).
    static func name(_ code: String) async -> String? {
        struct R: Decodable { let name: String? }
        // A slow line on the first screen: asked again, so it still says who it was.
        for wait in [1.0, 2, 4, 0] {
            let r: R? = try? await API.call("GET", "/invite/\(code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? code)", timeout: 6)
            if let r { return r.name?.split(separator: " ").first.map(String.init) }
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if Task.isCancelled { return nil }
        }
        return nil
    }
}

// MARK: - After you log: alerts, asked when it makes sense

/// Under the finished visit, until alerts are answered one way or the other. The whole row turns them on.
struct NudgeAsk: View {
    @AppStorage("nudge.ask.dismissed") private var dismissed = false
    @State private var undecided = false
    @Environment(\.dynamicTypeSize) private var type
    /// One line on a short phone, so the card and its numbers stay in view above it.
    private var slim: Bool { UIScreen.main.bounds.height < 700 && !type.isAccessibilitySize }

    var body: some View {
        // A stack, not a Group: with nothing in it a Group may never run its task, and the row would never come.
        VStack(spacing: 0) {
            if undecided && !dismissed && (!AppConfig.demo || Launch.has("-nudgeAsk")) {
                HStack(spacing: 0) {
                    Button {
                        buzz()
                        Task {
                            await Push.ask()
                            withAnimation(Weight.fade) { undecided = false }
                        }
                    } label: {
                        let row = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                        row {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Hear what friends think").font(.system(slim ? .subheadline : .body, weight: .semibold)).foregroundStyle(Ember.ink)
                                if !slim && !type.isAccessibilitySize {
                                    Text("When friends rate it, or love a spot thanks to you.")
                                        .font(.system(.footnote)).foregroundStyle(Ember.ink2)
                                }
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Text("Turn on").font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white).fixedSize()
                                .padding(.horizontal, 16).frame(minHeight: 40)
                                .background(Ember.yes, in: Capsule())
                        }
                        .padding(.leading, 16).padding(.vertical, slim ? 8 : 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    Button { buzz(); withAnimation(Weight.fade) { dismissed = true } } label: {
                        Image(systemName: "xmark").font(.system(.footnote, weight: .bold)).foregroundStyle(Ember.ink2)
                            .accessibilityHidden(true)   // or it's a second item, "Close", inside the button
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel("No thanks")
                }
                // Cream paper day and night, like the visit's card above it.
                .background(Ember.paper, in: Corner.shape(Corner.card))
                .environment(\.colorScheme, .light)
                .padding(.bottom, 8)
                .transition(.opacity)
            }
        }
        .task {
            // -nudgeAsk: shown whatever was answered before, for tests and pictures.
            if Launch.has("-nudgeAsk") {
                if Launch.once("-nudgeAsk") { dismissed = false }
                undecided = true
                return
            }
            undecided = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
        }
    }
}
