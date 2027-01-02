import SwiftUI
import MapKit
import ActivityKit
import CoreSpotlight

#if !APPCLIP
@main
#endif
struct YourNextSpotApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage("appearance") private var appearance = 2   // Ember Night first; Light and System from Profile
    init() {
        #if DEBUG
        // UI tests: `-freshStart` opens like a new install. Runs before anything has read what's saved.
        if Launch.has("-freshStart") {
            if let id = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: id) }
            Keychain.set(nil, for: "token")
            for f in (try? FileManager.default.contentsOfDirectory(at: .applicationSupportDirectory, includingPropertiesForKeys: nil)) ?? [] { try? FileManager.default.removeItem(at: f) }
        }
        // Two-person tests: signed in to a server on this Mac, never the real one. The token comes from its /auth/dev.
        if let t = Launch.value("-localToken"), ["localhost", "127.0.0.1"].contains(AppConfig.apiBase.host() ?? ""), API.token != t {
            Keychain.set(t, for: "token")
        }
        // UI tests: signed in as nobody. There's no token, so nothing it does reaches the server.
        if Launch.has("-standInUser"), API.token == nil {
            Session.shared.user = try? JSONDecoder().decode(MeUser.self, from: Data(#"{"id":"stand-in","displayName":"Sam","shareVisits":false}"#.utf8))
        }
        #endif
        UITabBarItem.appearance().badgeColor = UIColor(Ember.ember)   // our red, not the system's
        FreeRules.start()
        OpenLogItIntent.handler = { AppRouter.shared.logNearest() }; BrandFonts.register(); ReviewAsk.noteSignedIn(); _ = AppNews.shared; SpotlightIndex.refresh(Store.shared)
        #if !APPCLIP
        WatchBridge.shared.start()
        WidgetBridge.shared.start()
        OutNow.install()
        #endif
    }
    var body: some Scene {
        WindowGroup {
            RootView()
                // Text grows with the phone's setting, up to a size every screen still lays out well at.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .background(TextCap())
                .environmentObject(Store.shared)
                .environmentObject(Session.shared)
                .environmentObject(Connectivity.shared)
                .environmentObject(Showdown.shared)
                .tint(Ember.link)
                .modifier(Appearance(chosen: appearance))
        }
    }
}

enum Launch {
    static let args = ProcessInfo.processInfo.arguments
    static func has(_ flag: String) -> Bool { args.contains(flag) }
    /// The demo of somebody new and on their own.
    static var early: Bool { has("-dayOne") || has("-dayTwo") }
    /// Screenshot flags that open a screen: only the first time, so browsing afterwards behaves normally.
    nonisolated(unsafe) private static var used: Set<String> = []
    static func once(_ flag: String) -> Bool {
        guard args.contains(flag), !used.contains(flag) else { return false }
        used.insert(flag)
        return true
    }
    static func value(_ flag: String) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }
}

/// The look chosen in Profile. Ask Chili is dark in both.
private struct Appearance: ViewModifier {
    let chosen: Int
    #if !APPCLIP
    @ObservedObject private var ask = AskPage.shared
    private var dark: Bool { ask.isOpen }
    #else
    private let dark = false
    #endif
    func body(content: Content) -> some View { content.modifier(AppLook(chosen: dark || chosen == 2 ? .dark : chosen == 1 ? .light : nil)) }
}

/// Where a navigation push can go.
enum Route: Hashable {
    case place(Place)
    /// One of your own visits, by its id.
    case visit(String)
    /// A dish you've had, by its key (BestDish.key): every place you had it.
    case dish(String)
    /// The same, counting one kind of place only (Passport, narrowed to it).
    case dishIn(String, Experience)
    /// Everything you've had, or only at one kind of place.
    case dishes(Experience?)
    /// What you've spent (Passport).
    case money
    /// Every place you and a friend have both been.
    case bothBeen(Friend)
    /// Every visit with this person on it, or only the ones to one kind of place.
    case visitsWith(String, Experience?)
    /// Every visit of one year.
    case visitsIn(Int)
    /// The visits behind a number on Passport.
    case visitsOf(SpotsScope)
    case map
    /// The full map, framed on a crowd of pins from Home.
    case mapAt(lat: Double, lng: Double, span: Double)
    case list(String)
    case visits
    case spots
    /// Your best's full ranking, optionally of one kind.
    case ranking(Experience?)
    /// Your spots, narrowed: one kind, one city or one area (from Passport).
    case spotsIn(SpotsScope)
    /// Days, times and months you go out, all of them or at one kind of place.
    case goingOut(Experience?)
    /// Your verdicts, charted.
    case verdicts(Experience?)
    case friend(Friend)
    /// A friend's friends, from their Passport (public accounts only).
    case friendsOf(Friend)
    /// Followers or following: theirs, or yours when it's nobody's.
    case follows(Friend?, FollowSide)
    /// One friend's visit: their photos, verdict, dishes and note.
    case friendVisit(FriendVisit)
    case coverage
    case eatingType
    case typePage
    /// One best-of list, in its own order, with the places you've been ticked (opened from a cred).
    case guide(GuideProgress.Book)
    /// "Where now?": the Hit list, open ones only, nearest first.
    case whereNow
    /// A crew: its list, map, taste match and whose turn it is.
    case crew(String)
    /// You and a friend, about places.
    case chat(Friend)
    /// The chat, at one place's card: a plan on Trips.
    case plan(Friend, String)
    /// Your verdicts beside the published best lists.
    case critics
    /// Trip mode: your trips, and one of them.
    case trip(String)
    /// One that built itself, day by day.
    case built(String)
    /// "27 in 2027": the year's challenge and the places so far.
    case yearGoal(Int)
    /// Everything that looks back: each year, Hot Takes, the video, last year.
    case yourYears
    /// Your habits, year on year (Chili Pro).
    case yearHabits
    /// Hot Takes for any year and city (Chili Pro).
    case hotTakes
    /// Places found in your calendar and photos (Chili Pro past the last year).
    case yourPast
    /// Who owes whom, over shared bills.
    case tab
}

struct RootView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @EnvironmentObject var net: Connectivity
    @EnvironmentObject var showdown: Showdown
    @ObservedObject private var trips = Trips.shared
    @ObservedObject private var follows = Follows.shared
    @ObservedObject private var router = AppRouter.shared
    @ObservedObject private var past = PastVisits.shared
    @ObservedObject private var news = AppNews.shared
    #if !APPCLIP
    @ObservedObject private var going = GoingPro.shared
    @ObservedObject private var shareIn = ShareIn.shared
    #endif
    @Environment(\.scenePhase) private var phase
    @AppStorage("onboarded") private var onboarded = false
    @State private var tab = Launch.value("-tab") ?? "home"
    @State private var onboarding = Launch.has("-onboarding")
    /// An invite link waiting for a yes: a QR on a public share card shouldn't add a friend on its own.
    @State private var pendingInvite: InviteAsk?
    @State private var claiming = false
    @State private var askPhotos = false
    @Namespace private var zoomSpace
    @State private var zoomSources = ZoomSources()
    @State private var lastMeRefresh = Date.now
    /// The icon you chose, for a moment as Home loads.
    @State private var arriving = true
    /// The one look at Chili Pro after setup.
    @State private var offering = false

    /// A first launch opens straight onto the onboarding, decided before the first frame: Home never flashes behind it.
    @State private var firstRun = !UserDefaults.standard.bool(forKey: "onboarded") && !AppConfig.demo && !Launch.has("-onboarding")

    var body: some View {
        if Launch.has("-logos") {
            LogoBoardView()
        } else if Launch.has("-askShape") {
            #if DEBUG && !APPCLIP
            AskShapeLab()
            #endif
        } else {
            // Home comes in whole underneath and only the setup fades, off the top. Fading Home in as well left a moment
            // where it showed but took no taps.
            ZStack {
                if !firstRun, !newsUp {
                    tabs
                        // Text grows with the reader's setting, up to the second accessibility size: past that, cards and
                        // tiles built around a photo or a map can't hold it.
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                        .transition(.identity)
                }
                if firstRun { setup.transition(.opacity).zIndex(1) }
                #if !APPCLIP
                if !firstRun, going.asking {
                    // The launch screen, a moment longer.
                    LaunchLook().transition(.identity).zIndex(2).task { await going.ask() }
                } else if !firstRun, let kind = going.opening {
                    goingPro(kind).transition(.modifier(active: FadeAway(going: true), identity: FadeAway(going: false))).zIndex(1)
                } else if !firstRun, let show = news.opening { whatsNew(show).transition(.modifier(active: FadeAway(going: true), identity: FadeAway(going: false))).zIndex(1) }
                else if !firstRun, arriving { OpeningLook { arriving = false }.transition(.identity).zIndex(2) }
                #if DEBUG
                if Launch.has("-proAlerts") { ProAlertsLine().zIndex(3) }
                #endif
                #endif
            }
            #if !APPCLIP
            // Setup and what's new have their own way in, and Home comes in under them.
            .onChange(of: firstRun || news.opening != nil || going.opening != nil, initial: true) { _, other in if other { arriving = false } }
            #endif
        }
    }

    /// Home comes in under the setup as it fades.
    private func enter() {
        withAnimation(.easeInOut(duration: 0.45)) { firstRun = false }
        // Home follows you when it's already allowed to (it never asks on landing), and a waiting invite shows.
        Task { await Whereabouts.shared.update(store: store); showWaitingInvite() }
        // Joined a crew or a friend on the way in: that's where you land.
        if router.openCrew != nil || router.tab == "friends" { tab = "friends"; router.tab = nil }
    }

    /// Like setup, what's new comes before Home is there at all, so nothing of Home's can open over it.
    private var newsUp: Bool {
        #if APPCLIP
        false
        #else
        news.opening != nil || going.asking || (going.opening != nil && !going.overHome)
        #endif
    }

    #if !APPCLIP
    /// They've gone Pro since they last looked. A gift stands in for the What's new film and ends on its list.
    private func goingPro(_ kind: GoingPro.Kind) -> some View {
        let list = kind == .gift ? news.opening?.features ?? (Launch.has("-goingPro") ? NewsFeature.allCases : []) : []
        return leavesForLinks(GoingProView(kind: kind, button: list.isEmpty ? String(localized: "Open Chili") : String(localized: "See what's new"), list: list,
                                           seen: { going.saw(kind); if !list.isEmpty { news.sawWhatsNew() } }) { picked in
            picked?.open()
            leaveNews(played: true)
        })
    }

    private func whatsNew(_ show: NewsShow) -> some View {
        leavesForLinks(NewsOpening(show: show, seen: { news.sawWhatsNew() }) { picked in
            picked?.open()
            leaveNews()
        })
    }

    private func leavesForLinks(_ opening: some View) -> some View {
        opening
        .onAppear { ProNudge.shared.take() }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onAppear { ToastWindow.shared.install(BannerStack().dynamicTypeSize(...DynamicTypeSize.accessibility2)) }
        // Opened for something else (a link, a notification, a widget, a search result): straight to that. Not marked as
        // seen, so what's new plays on the next open.
        .onOpenURL { url in leaveNews(); handle(url) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let u = a.webpageURL { leaveNews(); handle(u) } }
        .onContinueUserActivity(CSSearchableItemActionType) { a in leaveNews(); openFromSearch(a) }
        .onReceive(router.objectWillChange) { leaveNews() }
        .onReceive(trips.$showPlace.compactMap { $0 }) { _ in leaveNews() }
        .onReceive(trips.$logPlace.compactMap { $0 }) { _ in leaveNews() }
    }

    /// Home comes in underneath, on whichever tab was asked for.
    private func leaveNews(played: Bool = false) {
        guard news.opening != nil || going.opening != nil else { return }
        withAnimation(.easeInOut(duration: 0.45)) {
            // After a purchase, what's new still has its turn.
            if !(played && going.opening == .bought) { news.closeWhatsNew() }
            going.close()
        }
        // The router says so just before it changes, so the tab is read a moment later.
        Task { if let t = router.tab { tab = t; router.tab = nil } }
    }
    #endif

    #if !APPCLIP
    /// Once ever, straight after setup: only with real prices to show, never to someone who has Pro or came in on a friend's link.
    private var offerIsDue: Bool {
        Pro.offersAfterSetup && !Pro.shared.active && !Pro.shared.plans.isEmpty && !UserDefaults.standard.bool(forKey: "pro.offered") && !ByLink.came
            && InviteWaiting.ask == nil && router.openCrew == nil
    }
    #endif

    private var setup: some View {
        OnboardingView { through in
            // (Pro isn't brought up again on this opening.)
            // Setup's done, whatever happens next: closed on the offer, Chili opens on Home and never shows it again.
            onboarded = true
            #if !APPCLIP
            ProNudge.shared.take()
            if through, offerIsDue { UserDefaults.standard.set(true, forKey: "pro.offered"); offering = true; return }
            #endif
            enter()
        }
        #if !APPCLIP
        // Prices ready before it's needed, or there's no offer.
        .task { if Pro.offersAfterSetup, !AppConfig.demo, !Pro.shared.canBuy { await Pro.shared.loadPlans() } }
        .fullScreenCover(isPresented: $offering, onDismiss: enter) { ChiliProView(from: .setup) }
        #endif
        .tint(Ember.link)
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .onAppear { ToastWindow.shared.install(BannerStack().dynamicTypeSize(...DynamicTypeSize.accessibility2)) }
        // The link that brought them here, remembered for "where did you hear about us" (sent after sign-in).
        .onOpenURL { waitForLater($0) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let u = a.webpageURL { waitForLater(u) } }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "map", value: "home") { HomeView().tint(Ember.link) }
            #if !APPCLIP
            Tab("Ask", systemImage: "sparkle", value: "ask") { AskView(isOn: tab == "ask").tint(Ember.link) }
            Tab("Trips", systemImage: "suitcase", value: "trips") { TripsTab().tint(Ember.link) }
            #endif
            Tab("Friends", systemImage: "person.2", value: "friends") { FriendsView().tint(Ember.link) }
                .badge(store.incoming.count + follows.waiting.count + store.chatsWaiting)
            Tab("Passport", systemImage: "globe.europe.africa", value: "passport") { PassportView().tint(Ember.link) }
        }
        // iPad, wide window: the tabs become a sidebar. Narrow (iPhone, iPad Split View): the same tab bar as ever.
        .padSidebar()
        // Ember: the system tab bar (Liquid Glass on iOS 26), the selected tab in chili red. The pages in it have a tint of their own.
        .tint(Ember.mark)
        .environment(\.zoomSpace, zoomSpace)
        .environment(\.zoomSources, zoomSources)
        // Banners sit in a window of their own, above any sheet.
        .onAppear { ToastWindow.shared.install(BannerStack().dynamicTypeSize(...DynamicTypeSize.accessibility2)) }
        .fullScreenCover(isPresented: $onboarding) {
            OnboardingView { _ in onboarded = true; onboarding = false }
                .environmentObject(store).environmentObject(session)
                .tint(Ember.link)
        }
        .fullScreenCover(isPresented: Binding(get: {
            guard let min = session.user?.minVersion else { return false }
            return AppNews.newer(min, than: AppNews.version)
        }, set: { _ in })) { UpdateRequiredView() }
        .task { FormDrafts.tidy(); await session.refresh(); await store.pullEverything(); await ClosedPlaces.shared.refresh(store) }
        .task(id: session.user?.id) {
            if session.user != nil { ReviewAsk.noteSignedIn(); showWaitingInvite() }
            await Attribution.sendIfNeeded(userID: session.user?.id)
            await askAboutPhotos()
        }
        .onChange(of: onboarding) { _, on in if !on { showWaitingInvite(); Task { await askAboutPhotos() } } }
        .modifier(SocialHooks())
        #if !APPCLIP
        .modifier(GoingProHooks())
        .modifier(TripSyncHook())
        .modifier(KeptHook())
        // People who set Chili up before this was asked.
        .asksAge(phase == .active && !onboarding && !firstRun)
        .modifier(ProNudgeHooks(tab: tab))
        #endif
        .onChange(of: tab == "friends" && phase == .active, initial: true) { _, on in store.friendsOpen = on }
        // While Chili is open: chats every half a minute, and friends and their feed every two. The pulse below brings
        // anything about your people sooner, so the long lists aren't fetched over and over for nothing.
        .task(id: phase) {
            guard phase == .active, !AppConfig.demo else { return }
            var turn = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                if Task.isCancelled { break }
                turn += 1
                guard API.token != nil else { continue }
                if turn % 4 == 0 { await store.pullFriends(); await openNewOutingInvite() }
                await Chats.shared.load(); await PhotoSync.shared.retryIfDue()
            }
        }
        // And within seconds when something about your people changed: a new friend, a tag, their visit.
        .task(id: phase) {
            guard phase == .active, !AppConfig.demo else { return }
            while !Task.isCancelled {
                let b = await Pulse.beat()
                // Just opened: Chili's own first load goes ahead, and nothing opens over the launch.
                if b.first { try? await Task.sleep(for: .seconds(3)) }
                if b.changed || store.friendsLoadFailed, !Task.isCancelled {
                    await store.pullFriends()
                    FriendProfiles.shared.changed()
                    await openNewOutingInvite()
                }
                // A visit's link opened with no signal: it goes up as soon as there is one.
                if Connectivity.shared.online, !onboarding, !firstRun, let token = UserDefaults.standard.string(forKey: "outing.waiting") { claimGuest(token, again: true) }
                try? await Task.sleep(for: .seconds(b.wait))
            }
        }
        // Tagged on a friend's visit: it opens by itself, once, as soon as Chili is open (a push can be missed).
        .task(id: "\(session.user?.id ?? "")|\(phase == .active)") {
            try? await Task.sleep(for: .seconds(2.5))
            await openNewOutingInvite()
        }
        .onChange(of: phase) { _, p in
            if p == .active {
                Task { await Switches.load() }
                trips.endStale()
                // Cancelled, refunded or renewed while it was away.
                Task { await Pro.shared.refresh() }
                #if !APPCLIP
                if !Pro.shared.canBuy, !AppConfig.demo || Launch.has("-picks") || Launch.has("-proBanner") { Task { await Pro.shared.loadPlans() } }
                Tables.shared.turnOver(store: store)
                OutNow.tidy(); OutNow.tables()
                #endif
                // A must-update (minVersion) applies on the next return to the app, not only on a relaunch.
                if Date.now.timeIntervalSince(lastMeRefresh) > 300 || (session.user != nil && session.user?.invitedCount == nil) {
                    lastMeRefresh = .now
                    Task { await session.refresh() }
                }
                Task {
                    await store.flush(); await store.pullFriends(); await Chats.shared.load(force: true); await WalletCard.shared.refreshIfNeeded(spots: store.spotCount)
                    await ClosedPlaces.shared.refresh(store)   // at most once a day per place
                }
                #if !APPCLIP
                // A link or screenshot shared to Chili while it was away: find the spot and ask.
                if onboarded && !onboarding { shareIn.check(); Task { await ReelInbox.shared.load() } }
                #endif
            }
            if p == .background { store.sendHeldDeletes(); store.saveNow() }
            #if !APPCLIP
            if p == .background { ShareCard.refresh() }
            #endif
            if p == .background && onboarded {
                #if !APPCLIP
                ShareNote.schedule(visits: store.visits)
                #endif
                OldNotes.clear()
            }
        }
        .onOpenURL { url in handle(url) }
        // An invite or Showdown link tapped in Messages opens Chili itself (universal link), keeping its ?k= key.
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { a in if let u = a.webpageURL { handle(u) } }
        // A spot picked from iPhone search opens its place page.
        .onContinueUserActivity(CSSearchableItemActionType) { openFromSearch($0) }
        .onChange(of: router.tab) { _, t in if let t { tab = t; router.tab = nil } }
        .fullScreenCover(isPresented: $showdown.presented) {
            ShowdownView()
                .environmentObject(store).environmentObject(session).environmentObject(showdown)
                .tint(Ember.link)
                .zoomFrom("showdown")
                .environment(\.zoomSpace, zoomSpace).environment(\.zoomSources, zoomSources)
        }
        .task { await showdown.listenForSharePlay() }
        .sheet(item: $trips.logPlace, onDismiss: {
            trips.logDate = nil
            #if !APPCLIP
            // More was shared to Chili than the one just logged.
            shareIn.check()
            #endif
        }) { p in
            QuickLogView(place: p, date: trips.logDate).environmentObject(store).environmentObject(session)
        }
        .sheet(item: $router.quickLog) { s in QuickLogView(start: s).environmentObject(store).environmentObject(session) }
        #if !APPCLIP
        .sheet(item: Binding(get: { shareIn.current }, set: { if $0 == nil { shareIn.finished() } })) { _ in
            ShareInSheet().environmentObject(store)
        }
        .task { if !onboarding { shareIn.check(); await ReelInbox.shared.load() } }
        #endif
        .sheet(isPresented: $past.presented) { PastVisitsSheet().environmentObject(store).environmentObject(session) }
        // The first time 1.3.3 opens, signed in and past onboarding: past visits that look like times out with friends.
        .task(id: session.user?.id) { await offerPastVisits() }
        .fullScreenCover(isPresented: $router.openCalendar) { WalkBackView().environmentObject(store).environmentObject(session) }
        .sheet(item: $router.restoreFile) { f in BackupRestoreView(url: f.url).environmentObject(store).environmentObject(session) }
        .sheet(item: $router.importFile) { f in ImportHistoryView(file: f.url).environmentObject(store).environmentObject(session) }
        .sheet(item: $router.openOuting) { r in OutingInviteSheet(outingId: r.id).environmentObject(store).environmentObject(session) }
        .fullScreenCover(item: $router.shareVisit) { r in
            if let v = store.visits.first(where: { $0.id == r.id }) {
                ShareComposer(content: ShareCardContent.make(place: v.place, visit: v, store: store), alert: true)
                    .environmentObject(store).environmentObject(session)
            }
        }
        .sheet(item: $router.fullCard) { c in
            Group {
                switch c {
                case .joining(let o): LogVisitView(place: o.place.place, joining: o)
                case .editing(let v): LogVisitView(place: v.place, editing: v)
                case .logging(let p, let d): LogVisitView(place: p, date: d)
                }
            }
            .environmentObject(store).environmentObject(session)
        }
        #if DEBUG
        .task { await NudgeShow.run(store) }
        // -worthSharing: as if the weekly note was tapped, on the newest place loved.
        .task {
            if Launch.once("-worthSharing") {
                try? await Task.sleep(for: .seconds(1))
                router.shareVisit = store.visits.filter { !$0.isJustMe && $0.rating.rawValue >= Rating.goBack.rawValue }
                    .max { $0.visitDate < $1.visitDate }.map { ShareRef(id: $0.id) }
            }
        }
        .overlay { if Launch.has("-storyShare") { StoryShareSheet(url: URL(string: "https://chili.app"), text: "", title: "") } }
        // -sharedList: someone's shared list as a link opens it (add -sharedListChoose for the Save all choice).
        .task { if Launch.once("-sharedList") { try? await Task.sleep(for: .seconds(1)); router.openSharedList = SharedListRef(id: "demo") } }
        // Writes "My year on the map" to the app's tmp folder and logs the path (sample cities when nothing is logged this year).
        .task { if Launch.once("-yearVideo") { try? await Task.sleep(for: .seconds(2)); await YearVideo.debugWrite(store: store, session: session) } }
        #endif
        .sheet(item: $router.openList) { l in
            NavigationStack { ListDetailView(listID: l.id).appDestinations()
                .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { router.openList = nil } } } }.environmentObject(store).environmentObject(session).chosenAppearance()
        }
        // "Show my best Japanese": the ranking, cut to that kind or cuisine.
        .sheet(item: $router.openBest) { b in
            NavigationStack { MySpotsView(order: .ranked, kind: b.kind, cuisine: b.cuisine).appDestinations()
                .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { router.openBest = nil } } } }
                .environmentObject(store).environmentObject(session).chosenAppearance()
        }
        .sheet(item: $router.openFriendVisit) { v in
            NavigationStack {
                FriendVisitView(visit: v, inSheet: true).appDestinations()
            }
            .environmentObject(store).environmentObject(session)
        }
        .sheet(item: $router.openJoined) { j in JoinedSheet(ref: j).environmentObject(store).environmentObject(session) }
        .sheet(item: $router.openSharedList) { r in SharedListView(token: r.id).environmentObject(store).environmentObject(session) }
        #if !APPCLIP
        .modifier(GuideSheets())
        #endif
        .sheet(item: $router.openWeb) { w in SafariView(url: w.url).ignoresSafeArea() }
        .sheet(item: $trips.showPlace) { p in
            PlaceOverApp(place: p).environmentObject(store).environmentObject(session).chosenAppearance()
        }
        .task {
            #if DEBUG
            if Launch.once("-calendarList") { AppRouter.shared.openCalendar = true }
            if Launch.once("-lastNight"), AppConfig.demo, let p = store.wantToGo.first { CalendarWatch.shared.seedDemo(p) }
            // -joined: the "just joined Chili" card a contact-joined push opens. -pushComment: a comment push on a friend's visit.
            // -demo -crew: Friends, then the demo crew's page.
            if Launch.once("-goalCheck") { YearGoal.selfCheck() }
            if Launch.once("-factsCheck") { Facts.selfCheck() }
            if Launch.once("-bunchCheck") { PinBunch.timeCheck() }
            // Screenshots: -tabLater <tab> switches tabs once the window is up, the way a push does. On iPad, -tab alone
            // doesn't show (the sidebar-adaptable TabView keeps Home on screen for a starting selection).
            if let t = Launch.value("-tabLater") { try? await Task.sleep(for: .seconds(1.5)); router.tab = t }
            // -demo -crewAsk: a crew link just opened. -demo -crewNew: Start a crew (with -noFriends, nobody to pick).
            // -retryToast: from here, because the banners' own window is hidden, and runs nothing, until there's one to show.
            if Launch.once("-retryToast") { try? await Task.sleep(for: .seconds(1)); store.couldntSave { true } }
            if Launch.once("-crewAsk") { try? await Task.sleep(for: .seconds(1)); pendingInvite = InviteAsk(code: "DEMO", key: nil, crew: "demodemodemodemo") }
            if Launch.once("-crew") { try? await Task.sleep(for: .seconds(1)); router.tab = "friends"; router.openCrew = CrewRef(id: "demo-crew") }
            // -pushList: a "Priya added Kiln" push for the list you edit with her (by its server id).
            if Launch.once("-pushList") { try? await Task.sleep(for: .seconds(1)); _ = PushRoutes.open(kind: "list", info: ["listId": "demo-l5"], title: "") }
            // -pushBest: "Your best of March was ..." tapped. -final -pushTopFive: "Time to pick your top five" tapped.
            if Launch.once("-pushBest"), let v = store.visits.first(where: { $0.place.name.contains("Cicheti") }) { try? await Task.sleep(for: .seconds(1)); PushRoutes.openRecap(visit: v.id, topFive: false) }
            if Launch.once("-pushTopFive") { try? await Task.sleep(for: .seconds(1)); PushRoutes.openRecap(visit: nil, topFive: true) }
            if Launch.once("-joined") { try? await Task.sleep(for: .seconds(1)); router.openJoined = JoinedRef(id: "demo-joined", name: "Sam") }
            if Launch.once("-pushComment"), let v = store.friendVisits.first { try? await Task.sleep(for: .seconds(1)); _ = PushRoutes.open(kind: "comment", info: ["visitId": v.id], title: "") }
            if let n = Launch.value("-pending").flatMap(Int.init), Launch.once("-pending") { await WaitingInbox.seedDemo(n, store: store) }
            // Screenshots: -storyCard writes the three Instagram story cards to the app's tmp folder (story-type.png,
            // story-match.png, story-list.png).
            if Launch.has("-storyCard") {
                try? await Task.sleep(for: .seconds(2))
                let d = StoryData.current(session).with(goalYear: YearGoal.showing ?? YearGoal.firstYear)
                for k in StoryKind.allCases {
                    if let png = d.render(k)?.pngData() { try? png.write(to: FileManager.default.temporaryDirectory.appending(path: "story-\(k.rawValue).png")) }
                }
            }
            if Launch.once("-pastVisits") {
                try? await Task.sleep(for: .seconds(1.2))
                await past.load(force: true)
                past.presented = true
            }
            #if !APPCLIP
            if let v = Launch.value("-shareIn"), Launch.once("-shareIn") { try? await Task.sleep(for: .seconds(1)); shareIn.seedDemo(v) }
            // -shareCard one|which|ask: the iPhone's own share sheet on a page that stands for a Reel, to press Chili in it.
            if let v = Launch.value("-shareCard"), Launch.once("-shareCard") {
                await Chats.shared.load(force: true)
                try? await Task.sleep(for: .seconds(1))
                ShareCard.refresh()
                let top = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }.first
                let sheet = UIActivityViewController(activityItems: [URL(string: "https://example.com/?chili=\(v)")!], applicationActivities: nil)
                sheet.popoverPresentationController?.sourceView = top?.view
                (top?.presentedViewController ?? top)?.present(sheet, animated: true)
            }
            #endif
            // Screenshots: -showBest bar (or restaurant, coffee, or a cuisine like Japanese) opens what Siri's "Show my best" opens.
            if Launch.once("-showBest") {
                let v = Launch.value("-showBest") ?? ""
                router.openBest = BestRef(kind: Experience(rawValue: v), cuisine: Experience(rawValue: v) == nil && !v.hasPrefix("-") && !v.isEmpty ? v : nil)
            }
            if Launch.has("-frameLog") { FrameLog.shared.start() }
            // Scale testing: -seedVisits 5000 adds that many synthetic visits on this phone (signed out or -demo only).
            if let n = Launch.value("-seedVisits").flatMap(Int.init), Launch.once("-seedVisits") { store.seedSynthetic(n) }
            if Launch.once("-wrongArea") { store.seedWrongArea(); await AreaRepair.run(store) }
            if Launch.once("-invite") { try? await Task.sleep(for: .seconds(1.5)); router.openOuting = OutingRef(id: "demo-invite") }
            #endif
            if Launch.value("-showdown") != nil {
                showdown.presented = true
                if Launch.value("-showdown") != "start" { await showdown.create() }
            }
        }
        .alert("Something went wrong", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(session.error ?? "") }
        .modifier(NoticeAlert())
        .sheet(isPresented: $askPhotos, onDismiss: { UserDefaults.standard.set(true, forKey: AccountChoice.askedKey) }) {
            AccountChoice { account in
                askPhotos = false
                guard let account else { return }
                Task {
                    await session.update(account: account)
                    guard session.user?.account == account else { return }
                    store.banner = account == "public" ? String(localized: "Your account is public.") : String(localized: "Your account is private.")
                    await store.pullFriends()
                }
            }
            .environmentObject(store)
        }
        // Swiped away is the same as Not now. Until there's an answer, a waiting invite stays saved.
        .sheet(item: Binding(get: { pendingInvite }, set: { new in
            if new == nil, let a = pendingInvite { InviteWaiting.clear(code: a.code) }
            pendingInvite = new
        })) { ask in
            InviteAskCard(ask: ask) { yes in
                pendingInvite = nil
                guard yes else { InviteWaiting.clear(code: ask.code); return }
                if ask.crew == nil { Task { await store.acceptInvite(ask.code, key: ask.key) } } else { joinCrew(ask) }
            }
        }
    }

    /// Into the crew, then onto its page.
    private func joinCrew(_ ask: InviteAsk, mine: Bool = false) {
        Task { if let id = await Crews.shared.join(ask, mine: mine) { router.show(crew: id) } }
    }

    private func openFromSearch(_ a: NSUserActivity) {
        guard let id = a.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return }
        let list = id.hasPrefix(SpotlightIndex.listPrefix)
        guard let enc = String(id.dropFirst(list ? SpotlightIndex.listPrefix.count : 0)).addingPercentEncoding(withAllowedCharacters: .alphanumerics),
              let url = URL(string: "yournextspot://\(list ? "mylist" : "place")/\(enc)") else { return }
        handle(url)
    }

    /// A link opened during the first run: remembered for "where did you hear about us", and kept until you're in.
    private func waitForLater(_ url: URL) {
        Attribution.note(url)
        PublicList.wait(url)
        #if !APPCLIP
        GuideLink.wait(url)
        #endif
        if let ask = InviteAsk(url: url) { InviteWaiting.save(ask) }
        // A visit somebody shared with you: kept as well, for once you're signed in.
        let parts = url.pathComponents.filter { $0 != "/" }
        if let guest = url.host() == "outing" ? parts.first : parts.first == "o" ? parts.dropFirst().first : nil { UserDefaults.standard.set(guest, forKey: "outing.waiting") }
        if !url.isFileURL { ByLink.note() }
    }

    private func isMine(_ ask: InviteAsk) -> Bool {
        ask.code.caseInsensitiveCompare(session.user?.inviteCode ?? "") == .orderedSame
    }

    /// yournextspot://invite/CODE or https://…/invite/CODE; yournextspot://showdown/CODE or https://…/showdown/CODE
    private func handle(_ url: URL) {
        if OpenLog.unfinished { Task { await OpenLog.closed(); handle(url) }; return }
        #if !APPCLIP
        ProNudge.shared.take()
        #endif
        Attribution.note(url)
        // A file shared to Chili or opened in it (Timeline JSON, Swarm check-ins, a CSV list): the import, ready to match.
        // A .chili backup goes to Restore instead.
        if url.isFileURL {
            if url.pathExtension.lowercased() == "chili" { router.restoreFile = FileRef(url: url) } else { router.importFile = FileRef(url: url) }
            return
        }
        if PhoneCheck.handle(url) { return }
        let parts = url.pathComponents.filter { $0 != "/" }
        let game: String? = url.host() == "showdown" ? parts.first : (parts.first == "showdown" ? parts.dropFirst().first : nil)
        if let game {
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if let id = q.first(where: { $0.name == "id" })?.value, let s = q.first(where: { $0.name == "s" })?.value {
                Task { await showdown.adoptHost(code: game, id: id, secret: s) }
            } else { showdown.open(code: game) }
            return
        }
        // A guest link: yournextspot://outing/TOKEN or https://…/o/TOKEN. Signed out, it waits for sign-in.
        let guest: String? = url.host() == "outing" ? parts.first : (parts.first == "o" ? parts.dropFirst().first : nil)
        if let guest {
            if API.token == nil && !AppConfig.demo || onboarding {
                UserDefaults.standard.set(guest, forKey: "outing.waiting")
                if API.token == nil, !onboarding { store.banner = String(localized: "Sign in from your profile and their visit will be waiting.") }
                return
            }
            claimGuest(guest)
            return
        }
        // The Lock Screen widget: Log it for where you are.
        if url.host() == "log" { router.logNearest(); return }
        if url.host() == "place", let id = parts.first?.removingPercentEncoding {
            // One of yours, or one a friend logged (the friends widget).
            trips.showPlace = store.place(id) ?? store.friendVisits.first { $0.place.id == id }?.place
            return
        }
        // Someone's shared list: read-only, with Save all to Chili. Mid-onboarding, it waits until you're in.
        if let token = PublicList.token(url) {
            if onboarding { PublicList.wait(url) } else { router.openSharedList = SharedListRef(id: token) }
            return
        }
        #if !APPCLIP
        if let token = GuideLink.token(url) {
            if onboarding { GuideLink.wait(url) } else { router.openGuide = GuideRef(id: token) }
            return
        }
        #endif
        // Hot Takes: yours from the app's own link; someone else's page (…/h/<token>) in Safari, inside Chili, since
        // the app has no screen for another person's year.
        if url.scheme == "yournextspot", url.host() == "hottakes" { tab = "passport"; router.openRecap = true; return }
        if PublicList.isHotTakes(url) { router.openWeb = WebRef(url: url); return }
        // One of your own lists, from iPhone search. (yournextspot://list/<token> is kept for shared lists.)
        if url.host() == "mylist", let id = parts.first?.removingPercentEncoding {
            if store.lists.contains(where: { $0.id == id }) { router.openList = ListRef(id: id) }
            return
        }
        // The owner's own link carries a key (?k=): with it, Accept makes you friends straight away. A crew link
        // carries a token too (&c=): Join puts you in the crew.
        guard let ask = InviteAsk(url: url) else { return }
        tab = "friends"
        // Not signed in yet, or still in onboarding: the request waits and shows the moment you're in.
        if API.token == nil || onboarding {
            InviteWaiting.save(ask)
            if API.token == nil, !onboarding { store.banner = String(localized: "Sign in from your profile and their request will be waiting.") }
            return
        }
        if isMine(ask) {
            // Your own crew link just opens the crew.
            if ask.crew == nil { store.banner = String(localized: "That's your own invite. Send it to a friend.") } else { joinCrew(ask, mine: true) }
            return
        }
        pendingInvite = ask
    }

    /// A link opened before you were signed in: show its friend request now.
    /// Somewhere they type: nothing comes up over it by itself.
    private static func writes(_ tab: String) -> Bool { tab == "ask" || tab == "trips" }

    /// The one-time question, public or private, a few seconds in, never over onboarding or an invite.
    /// Nobody known to be under 18 is offered to go public.
    private static var isMinor: Bool {
        #if APPCLIP
        false
        #else
        AgeBand.isMinor
        #endif
    }
    private func askAboutPhotos() async {
        try? await Task.sleep(for: .seconds(3))
        // About who sees your spots, so not before there's one, and never over something you're in the middle of: it closed your profile.
        func free() -> Bool {
            !store.visits.isEmpty && !Self.writes(tab) && !Self.somethingOpen && !openingUsed
                && !onboarding && !firstRun && pendingInvite == nil && router.openOuting == nil && !past.presented && !Self.isMinor
                && AccountChoice.due(session.user)
        }
        // Who you are and where you've been may still be on their way on a slow line.
        for _ in 0..<5 where !Task.isCancelled {
            if await ByItself.open(if: free, {
                useOpening()
                askPhotos = true
            }) { return }
            try? await Task.sleep(for: .seconds(2))
        }
    }

    /// Once, the first time this version opens signed in, and only when there's something to link. Never over
    /// onboarding, another sheet or a question being typed in Ask; if one's up, it waits for the next launch.
    /// Try it: -demo -pastOffer.
    private func offerPastVisits() async {
        guard past.mayOffer else { return }
        try? await Task.sleep(for: .seconds(1.5))
        await past.load(force: true)
        func free() -> Bool {
            !Task.isCancelled && !Self.writes(tab) && !Self.somethingOpen && !openingUsed && !onboarding && !firstRun && !askPhotos && pendingInvite == nil
                && router.openOuting == nil && trips.logPlace == nil && router.quickLog == nil && !router.openCalendar && !showdown.presented && !past.presented && !past.open.isEmpty
        }
        await ByItself.open(if: free) {
            useOpening()
            past.offer()
        }
    }

    /// A friend tagged you on a visit in the last week and you haven't seen it: open it, once. Never over onboarding
    /// or another sheet; if one's up, it waits for the next check (half a minute while Chili is open).
    private func openNewOutingInvite() async {
        guard !AppConfig.demo, phase == .active, session.user != nil, API.token != nil else { return }
        await OutingStore.shared.load()
        guard let o = OutingInviteNudge.next(OutingStore.shared.invites.filter { !heldInvites.contains($0.id) }) else { return }
        func free() -> Bool {
            !Task.isCancelled && !Self.writes(tab) && !onboarding && !firstRun && !askPhotos && pendingInvite == nil && router.openOuting == nil
                && trips.logPlace == nil && router.quickLog == nil && !router.openCalendar && !showdown.presented && !past.presented && !Self.somethingOpen
        }
        await ByItself.open(if: free) {
            OutingInviteNudge.opened(o.id)
            // One at a time: the others wait in Waiting on you, not one after another over whatever you're doing.
            heldInvites.formUnion(OutingStore.shared.invites.map(\.id))
            router.openOuting = OutingRef(id: o.id)
        }
    }
    /// Invitations that were already waiting when one opened. A new one still opens by itself.
    @State private var heldInvites: Set<String> = []

    /// Chili asks for one thing by itself each time it opens: this, a picture of Pro, or a rating. Whichever comes first has it.
    private var openingUsed: Bool {
        #if APPCLIP
        false
        #else
        ProNudge.shared.used
        #endif
    }
    private func useOpening() {
        #if !APPCLIP
        ProNudge.shared.use()
        #endif
    }

    /// A page or sheet is up (a visit half typed, your profile): opening another here would close it. It's asked again in half a minute.
    private static var somethingOpen: Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).contains { $0.rootViewController?.presentedViewController != nil }
    }

    /// Claims a guest link, then opens its shared visit to add your rating. The server's words when it can't.
    /// Kept until the server has answered: with no signal it goes up by itself later (`again`), and says so only the first time.
    private func claimGuest(_ token: String, again: Bool = false) {
        guard API.token != nil || AppConfig.demo, !claiming else { return }
        claiming = true
        if !AppConfig.demo { UserDefaults.standard.set(token, forKey: "outing.waiting") }
        Task {
            let r = await OutingStore.shared.claim(token)
            claiming = false
            if r.unsent {
                if !again, let e = r.error { store.fail(e) }
                return
            }
            if UserDefaults.standard.string(forKey: "outing.waiting") == token { UserDefaults.standard.removeObject(forKey: "outing.waiting") }
            // Come up by itself while you're in the middle of something: it's in Waiting on you.
            if again, Self.somethingOpen { await store.pullFriends(); return }
            if let id = r.outingId {
                await store.pullFriends()
                router.openOuting = OutingRef(id: id)
            } else if let e = r.error {
                store.fail(e)
            }
        }
    }

    private func showWaitingInvite() {
        if !onboarding, let token = PublicList.takeWaiting() { router.openSharedList = SharedListRef(id: token) }
        #if !APPCLIP
        if !onboarding, let token = GuideLink.takeWaiting() { router.openGuide = GuideRef(id: token) }
        #endif
        if API.token != nil, !onboarding, let guest = UserDefaults.standard.string(forKey: "outing.waiting") {
            claimGuest(guest)
        }
        guard API.token != nil, !onboarding, pendingInvite == nil,
              let ask = InviteWaiting.ask else { return }
        if isMine(ask) {
            if ask.crew == nil { InviteWaiting.clear() } else { joinCrew(ask, mine: true) }
            return
        }
        tab = "friends"
        pendingInvite = ask
    }
}

private extension View {
    /// Every message at the top of the app sits on the same solid plate: glass let the page's icons show through the words.
    func toastSurface() -> some View {
        emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
            .shadow(color: Ember.shadow.opacity(0.12), radius: 12, y: 4)
    }
}

/// "Logged Kiln. Undo": five seconds to take it back.
struct UndoToast: View {
    let text: String
    var undo: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Text(text).font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink).lineLimit(2)
            Spacer(minLength: 8)
            Button { undo() } label: {
                Text("Undo").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link)
                    .padding(.horizontal, 16).frame(minHeight: 44)
            }
            .buttonStyle(.pressable)
            .sensoryFeedback(.impact(weight: .medium), trigger: text)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 4)
        .toastSurface()
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Undo") { undo() }
    }
}

/// "Couldn't save. Retry": the one error toast for a change that didn't reach the server.
struct RetryToast: View {
    let text: String
    var retry: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ember.ink)
            Text(text).font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink).lineLimit(2)
            Spacer(minLength: 8)
            Button { retry() } label: {
                Text("Retry").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link)
                    .padding(.horizontal, 16).frame(minHeight: 44)
            }
            .buttonStyle(.pressable)
            .sensoryFeedback(.impact(weight: .medium), trigger: text)
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 4)
        .toastSurface()
        .transition(.opacity)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Retry") { retry() }
    }
}

/// A small floating notice at the top of the screen.
struct Toast: View {
    let icon: String
    let text: String
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(Ember.link)
            Text(text).font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .toastSurface()
        // Fades in and out; nothing drops from the top.
        .transition(.opacity)
    }
}

/// Shared top bar: title on the left, search and profile on the right.
struct TopBar: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let title: String
    var subtitle: String? = nil
    /// Home with nothing logged yet: finds out where you are, for what it shows below.
    var locates = false
    @Binding var showSearch: Bool
    @Binding var showProfile: Bool
    @Environment(\.scenePhase) private var phase

    private func locate() async { await Whereabouts.shared.update(store: store) }

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    if let subtitle { Text(subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2) }
                }
                Text(title).typo(.large).foregroundStyle(.primary)
            }
            Spacer()
            IconCircle(icon: "magnifyingglass", label: String(localized: "Search and add"), size: 44) { showSearch = true }
            ProfileCircle(showProfile: $showProfile)
        }
        .task { if locates { await locate() } }
        .onChange(of: phase) { _, p in if locates, p == .active { Task { await locate() } } }
    }
}

/// A place opened over the app: from a link, a search or an alert. One about your own visit there opens on the visit, with the
/// place's page behind it.
private struct PlaceOverApp: View {
    let place: Place
    @State private var path: [Route]
    init(place: Place) {
        self.place = place
        let key = AppRouter.shared.ownVisitToOpen
        _path = State(initialValue: key.flatMap { k in Store.shared.visits.contains { $0.id == k && $0.place.id == place.id } ? [.visit(k)] : nil } ?? [])
    }
    var body: some View {
        NavigationStack(path: $path) { PlacePage(place: place).appDestinations() }
            .onAppear { AppRouter.shared.ownVisitToOpen = nil }
    }
}

extension View {
    /// Destinations every tab can push to.
    func appDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            ZoomDestination(route: route) {
                switch route {
                case .place(let p): PlacePage(place: p)
                case .visit(let id): VisitPage(id: id)
                case .dish(let key): DishPage(key: key)
                case .dishIn(let key, let e): DishPage(key: key, kind: e)
                case .dishes(let e): DishesView(filter: e)
                case .money: MoneyView()
                case .bothBeen(let f): BothBeenList(friend: f, rows: FriendProfiles.shared.summary(f, store: Store.shared).bothBeen)
                case .visitsWith(let name, let e): MySpotsView(mode: .visits, kind: e, scope: SpotsScope(with: [name]))
                case .visitsOf(let s): MySpotsView(mode: .visits, kind: s.kind, scope: s)
                case .visitsIn(let y): MySpotsView(mode: .visits, scope: SpotsScope(year: y))
                case .map: FullMapView()
                case .mapAt(let lat, let lng, let span):
                    FullMapView(opening: MKCoordinateRegion(center: .init(latitude: lat, longitude: lng), span: .init(latitudeDelta: span, longitudeDelta: span)))
                case .list(let id): ListDetailView(listID: id)
                case .visits: MySpotsView(mode: .visits)
                case .spots: MySpotsView()
                case .ranking(let e): MySpotsView(order: .ranked, kind: e)
                case .spotsIn(let s): MySpotsView(order: .recent, kind: s.kind, scope: s)
                case .verdicts(let e): VerdictsView(kind: e)
                case .goingOut(let e): GoingOutView(filter: e)
                case .coverage: CoverageView()
                case .eatingType: EatingTypeView()
                #if APPCLIP
                case .built: EmptyView()
                #else
                case .built(let id): if let t = BuiltTrips.shared.all.first(where: { $0.id == id }) { TripDaysView(trip: t).navigationBarTitleDisplayMode(.inline) }
                #endif
                case .trip(let id): TripPlanView(id: id)
                case .typePage: TypePageView()
                case .yearGoal(let y): YearGoalView(year: y)
                #if APPCLIP
                case .yourYears, .yearHabits, .hotTakes, .yourPast, .tab: EmptyView()
                #else
                case .yourYears: YourYearsView()
                case .yearHabits: YearHabitsView()
                case .hotTakes: HotTakesShelf()
                case .yourPast: YourPastView()
                case .tab: TabPage()
                #endif
                case .whereNow: ListDetailView(listID: Store.hitListKey, whereNow: true)
                case .guide(let b): GuideBookView(book: b)
                case .friend(let f): FriendProfileView(friend: f)
                case .friendsOf(let f): FriendsOfFriendView(friend: f)
                case .follows(let f, let side): FollowListView(owner: f, side: side)
                case .friendVisit(let v): FriendVisitView(visit: v)
                case .crew(let id): CrewView(crewId: id)
                case .chat(let f): ChatView(friend: f)
                case .plan(let f, let card): ChatView(friend: f, at: card)
                case .critics:
                    #if APPCLIP
                    EmptyView()
                    #else
                    CriticsView()
                    #endif
                }
            }
            // Again here, for a page pushed inside a screen that opened over the app.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
    }
}

/// The same cap for everything on screen, set on the scene, where every window and presentation takes its text size from: sheets, choosers and full screens open beside the app's own views, not
/// inside them, so they never heard of it.
private struct TextCap: UIViewRepresentable {
    func makeUIView(context: Context) -> Cap { Cap() }
    func updateUIView(_ v: Cap, context: Context) {}
    final class Cap: UIView {
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            NotificationCenter.default.addObserver(self, selector: #selector(cap), name: UIContentSizeCategory.didChangeNotification, object: nil)
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            cap()
        }
        /// The phone's own setting, up to the cap: smaller choices are left alone.
        @objc private func cap() {
            guard let scene = window?.windowScene else { return }
            let set = UIApplication.shared.preferredContentSizeCategory, most = UIContentSizeCategory.extraExtraLarge
            if set > most {
                scene.traitOverrides.preferredContentSizeCategory = most
            } else if scene.traitOverrides.contains(UITraitPreferredContentSizeCategory.self) {
                scene.traitOverrides.remove(UITraitPreferredContentSizeCategory.self)
            }
        }
    }
}

/// The offline notice and the banner, at the top of the screen (in ToastWindow, above any sheet).
struct BannerStack: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var net = Connectivity.shared
    /// Said once each time the signal goes. Left up, it sat over the title and the X of every sheet.
    @State private var saidOffline = false
    var body: some View {
        VStack(spacing: 8) {
            if !net.online, !saidOffline {
                Toast(icon: "wifi.slash", text: String(localized: "You're offline. Keep logging, we'll sync when you're back."))
            }
            if let u = store.undoOffer {
                UndoToast(text: u.text) { store.undo() }
                    .task(id: u.id) { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { withAnimation { store.dropUndo(u) } } }
            }
            if let r = store.retryOffer {
                RetryToast(text: r.text) { store.retrySave() }
                    .task(id: r.id) { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { withAnimation { store.dropRetry(r) } } }
            }
            if let b = store.banner {
                Toast(icon: store.bannerIsError ? "exclamationmark.circle.fill" : "checkmark.circle.fill", text: b)
                    // Keyed to the text: a newer banner gets its own 3.5 s instead of the old one's timer clearing it.
                    .task(id: b) { try? await Task.sleep(for: .seconds(3.5)); if !Task.isCancelled { withAnimation { store.banner = nil } } }
                    .onTapGesture { withAnimation { store.banner = nil } }
            }
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { ToastWindow.shared.banners = $0 }
        .padding(.horizontal, 16)
        .task(id: net.online) {
            saidOffline = false
            guard !net.online else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { withAnimation(Weight.settle) { saidOffline = true } }
        }
        .animation(Weight.settle, value: net.online)
        .animation(Weight.settle, value: store.banner)
        .animation(Weight.settle, value: store.undoOffer)
        .animation(Weight.settle, value: store.retryOffer)
        #if DEBUG
        // -retryToast: shows "Couldn't save. Retry" a second after launch, for screenshots.
        .task { if Launch.once("-retryToast") { try? await Task.sleep(for: .seconds(1)); store.couldntSave { true } } }
        #endif
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

/// Something of yours was taken down: said once, before anything else, in words the server wrote in your language.
/// Its own modifier, because RootView's body is as long as the compiler will take.
private struct NoticeAlert: ViewModifier {
    @EnvironmentObject private var session: Session
    private var notice: MeUser.Notice? { session.user?.notices?.first }
    func body(content: Content) -> some View {
        content.alert(notice?.title ?? "", isPresented: Binding(get: { notice != nil }, set: { _ in }), presenting: notice) { n in
            Button("OK", role: .cancel) { session.sawNotice(n.id) }
        } message: { Text($0.text) }
    }
}
