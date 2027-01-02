package com.adityavaidya.chili.app.profile

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.adityavaidya.chili.core.orderItems
import com.adityavaidya.chili.core.month
import com.adityavaidya.chili.core.year
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.app.passport.*
import com.adityavaidya.chili.app.ask.AskConsent
import com.adityavaidya.chili.app.ask.AskTalk
import com.adityavaidya.chili.app.ask.AskTest
import com.adityavaidya.chili.app.log.LogDoors
import com.adityavaidya.chili.app.log.QuickLogStart
import com.adityavaidya.chili.app.trips.TripParts
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.LocalDismiss
import com.adityavaidya.chili.kit.nav.LocalPages
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Account
import com.adityavaidya.chili.core.ProGate
import androidx.compose.foundation.layout.Box
import com.adityavaidya.chili.core.Connectivity
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.nav.Slots
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.trips.BuiltTrip
import com.adityavaidya.chili.app.trips.BuiltTrips
import com.adityavaidya.chili.app.trips.Making
import com.adityavaidya.chili.app.trips.MakingPage
import com.adityavaidya.chili.app.trips.TripDaysView
import com.adityavaidya.chili.app.trips.TripMadeUp
import com.adityavaidya.chili.app.trips.TripMaker
import com.adityavaidya.chili.app.trips.TripPlanView
import com.adityavaidya.chili.app.trips.TripPlans
import com.adityavaidya.chili.app.trips.place
import com.adityavaidya.chili.app.trips.words
import com.adityavaidya.chili.app.trips.TripDesk
import com.adityavaidya.chili.app.trips.TripOrder
import com.adityavaidya.chili.app.year.*
import com.adityavaidya.chili.app.past.*
import com.adityavaidya.chili.app.log.MomentParts
import com.adityavaidya.chili.app.log.VisitParts
import com.adityavaidya.chili.app.place.PlaceDoors
import com.adityavaidya.chili.core.WaitingInbox
import kotlinx.coroutines.launch
import java.time.Instant
import androidx.compose.runtime.remember
import androidx.compose.runtime.getValue
import com.adityavaidya.chili.core.ChatTrip
import com.adityavaidya.chili.core.ChatTrips
import com.adityavaidya.chili.core.Chats
import com.adityavaidya.chili.core.Currency
import com.adityavaidya.chili.core.Here
import com.adityavaidya.chili.core.Money
import com.adityavaidya.chili.core.MoneyData
import com.adityavaidya.chili.core.ReelInbox
import com.adityavaidya.chili.core.SpotFinder
import com.adityavaidya.chili.core.TasteTwins
import com.adityavaidya.chili.app.tables.*
import com.adityavaidya.chili.app.trips.tripBooking
import com.adityavaidya.chili.core.Dietary
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Sheet
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.PlaceInfoStore
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Destinations
import com.adityavaidya.chili.kit.nav.Route

/** What each visit cost, in one currency where there are rates, for the habits page. */
private fun yearCosts(): PassportParts.Costs? {
    val d = MoneyData.make(); val first = d.pots.firstOrNull() ?: return null; val all = d.converted; val sym = if (all != null) Currency.symbol(d.home) else first.symbol
    val main = d.pots.firstOrNull { it.code == d.home } ?: first
    return PassportParts.Costs(sym, all != null && d.pots.any { it.code.isNotEmpty() && it.code != d.home }, (all ?: main.spends).associate { it.visit.id to it.value }) { Money.format(sym, it) }
}

/** What a chat gets of a trip: its days and places, and nothing that came from the calendar. */
fun forChat(t: BuiltTrip): ChatTrip.Plan = ChatTrip.Plan(t.title.take(200), t.first.toString(), t.last.toString(), t.forAccount.days.take(60).map { d ->
    ChatTrip.Day(d.day.toString(), d.meals.mapNotNull { m ->
        val p = m.spot?.place(m.city) ?: return@mapNotNull null
        ChatTrip.Stop(p.id, p.name, p.experience.raw, m.slot.raw, p.city, p.country, p.lat, p.lng)
    })
})

/** Trips, Ask, Pro, Passport and settings: their pages, and what the store and the session ask of them. Once, when Chili starts. */
object MineSetup {
    fun start() {
        Destinations.show<Making> { MakingPage(it) }
        Destinations.show<Route.Built> { r -> BuiltTrips.all.firstOrNull { it.id == r.id }?.let { TripDaysView(it) } }
        Destinations.show<Route.Trip> { TripPlanView(it.id) }
        Destinations.show<Sub> { it.screen() }
        Destinations.show<Route.TypePage> { TypePageView() }
        Destinations.show<Route.EatingType> { EatingTypeView() }
        Destinations.show<Route.Coverage> { CoverageView() }
        Slots.typeHero = { t, f -> FriendTypeHero(t, f) }
        PassportParts.guideCities = { GuideStore.cities() }; PassportParts.makeGuide = { AppRouter.makeGuide = it }
        Destinations.show<GuideSeen> { GuidePreview(it.city) }
        GuideStore.start()
        Destinations.show<AllTypes> { AllTypesView() }
        Destinations.show<DishesPage> { DishesView(it.filter) }; Destinations.show<DishPage> { DishPlacesView(it.dish) }; Destinations.show<GoingOutPage> { GoingOutView(it.filter) }
        Destinations.show<Route.Verdicts> { VerdictsView(it.kind) }
        Destinations.show<GuideBook> { GuideBookView(it.book) }; Account.onWipe { GuideProgress.reset() }
        GuideParts.editVisit = { com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(it.place, editing = it)) }
        Destinations.show<Route.YearGoal> { YearGoalView(it.year) }
        Destinations.show<Route.YearHabits> { YearHabitsView() }
        Destinations.show<Route.HotTakes> { HotTakesShelfView() }
        PassportExtras.years = { YourYearsRow(it) }; Destinations.show<Route.YourYears> { YourYearsView() }
        PassportExtras.recap = { show, close -> WrappedCover(if (show) remember(show) { WrappedData.make(HotTakesSeason.year) } else null, close) }
        // Money, your taste twin, Reels, and what chats know of a trip (Thread B's).
        PassportParts.tasteTwin = { com.adityavaidya.chili.app.money.TasteTwinCard(it) }; PassportParts.money = { com.adityavaidya.chili.app.money.MoneyEntryCard(it) }; PassportParts.loadTwin = { TasteTwins.load() }
        PassportParts.costs = { yearCosts() }; Account.onWipe { TasteTwins.reset() }
        com.adityavaidya.chili.app.money.MoneyTrips.all = { BuiltTrips.all.filter { it.cancelled == null }.map { t -> Triple(t.title, t.first.local, t.last.local) } }
        ProfileParts.reels = { LocalPages.current.let { p -> com.adityavaidya.chili.app.chats.ReelInboxView { p.pop() } } }; ProfileParts.reelsOn = { ReelInbox.on }
        SpotFinder.here = { Here.coordinate(ask = false) }
        Connectivity.onBack { Chats.flush() }
        BuiltTrips.changedInChats = { id, now -> ChatTrips.changed(id, now) }
        ChatTrips.plan = { id -> BuiltTrips.all.firstOrNull { it.id == id && it.cancelled == null }?.let(::forChat) }
        TripParts.canSend = { Chats.isOn && Chats.partners.isNotEmpty() }
        TripParts.sendSheet = { t, show, close -> com.adityavaidya.chili.app.chats.SendTripSheet(show, forChat(t), t.id, t.words(), close) }
        TripParts.addedByFriends = { com.adityavaidya.chili.app.chats.TripAddedByFriends(it.id) }
        Slots.storyShare = { url, text, title -> StoryShareSheet(url, text, title) }
        ProGate.active = { Pro.works }; ProGate.canBuy = { Pro.canBuy }; ProGate.canScan = { FreeRules.canScan }; ProGate.scanned = { FreeRules.scanned() }
        Slots.profile = { ProfileView() }
        Slots.pro = { from -> LocalDismiss.current?.let { close -> CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.entries.firstOrNull { it.name == from } ?: ProFrom.other, close = close) } } }
        com.adityavaidya.chili.app.spots.SpotsDoors.filtersOpen = { FreeRules.open }
        Slots.tryColours = { com.adityavaidya.chili.app.year.SpotShare.tryColours() }
        Slots.friendsOffer = { FriendsOfferRow() }
        TripParts.log = { LogDoors.open(QuickLogStart(it)) }
        TripParts.pro = { close -> CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.trip, carriesOn = true, close = close) } }
        Slots.finishPicker = { androidx.compose.foundation.layout.Column { FinishPicker() } }
        Account.onWipe { ArchetypeStore.reset() }
        Connectivity.start()
        Links.cachedCuisine = { PlaceInfoStore.cached(it)?.cuisineName }
        ProfileParts.how = { close -> com.adityavaidya.chili.app.onboarding.HowChiliWorks(finish = close, skip = close, close = close) }
        // Your past, the calendar and the critics.
        Destinations.show<Route.YourPast> { YourPastView() }
        Destinations.show<Route.Critics> { CriticsView() }
        Destinations.show<FindsPage> { p -> PastFindsList(p.open) }
        Slots.critics = { CriticsCard() }
        Tables.start(); tripBooking = { p, d, m -> Tables.left(p, TableWant(d, m)); Tables.wanted = p.id }
        TripDesk.mayAskOnline = { AskConsent.isYes }; Account.onWipe { AskTalk.shared.clear() }
        Links.hitSince = com.adityavaidya.chili.core.HitSince::set; Account.onWipe { com.adityavaidya.chili.core.HitSince.reset() }
        // Every shared bill of a trip's days, in that country.
        com.adityavaidya.chili.app.trips.TripParts.tabRow = { t -> com.adityavaidya.chili.app.money.TripTabRow(t.title, Store.visits.filter { v -> val on = com.adityavaidya.chili.app.trips.TripDay.of(v.visitDate, java.time.ZoneId.systemDefault()); v.place.country == t.country && on >= t.first && on <= t.last }.mapNotNull { it.outingId }.distinct()) }
        // Bringing lists in, and the spots still to rate.
        WaitingInbox.imports = { RateQueue.places }; WaitingInbox.openImports = { RateQueue.rating = true }; com.adityavaidya.chili.app.home.NextUp.rateQueueEmpty = { RateQueue.places.isEmpty() }
        ProfileParts.importLists = { androidx.compose.foundation.layout.Column(Modifier.fillMaxSize()) { ListImportView() } }; com.adityavaidya.chili.app.home.HomeDoors.import = { ImportDoor.now = ImportDoor.Open() }
        Account.onWipe { RateQueue.wipe(it) }; Account.onBack { RateQueue.back(it) }
        CalendarWatch.start(); Links.calendarSweep = { CalendarWatch.sweep() }
        // Waiting on you asks about the last week only; what's older waits in Your past.
        WaitingInbox.bookings = { val now = Instant.now(); CalendarWatch.unlogged.filter { it.at < now && it.at > now.minusSeconds(7 * 86_400) }.map { WaitingInbox.Booking(it.id, it.place, it.at, it.title.orEmpty(), it.source) } }
        WaitingInbox.past = { val old = Instant.now().minusSeconds(7 * 86_400); com.adityavaidya.chili.app.past.CalendarFind.all(CalendarWatch.unlogged.filter { it.date <= old }).flatMap { it.bookings }.sortedByDescending { it.date }.takeIf { it.isNotEmpty() }?.let { l -> WaitingInbox.Past(l.map { it.day to it.place.experience }, CalendarWatch.sources(l)) } }
        fun real(b: WaitingInbox.Booking) = CalendarWatch.unlogged.firstOrNull { it.id == b.id }
        WaitingInbox.hideBooking = { real(it)?.let(CalendarWatch::hide) }; WaitingInbox.bookingDone = { real(it)?.let(CalendarWatch::finished) }; WaitingInbox.scan = { CalendarWatch.scan() }
        ProfileParts.setupNote = { val n = CalendarWatch.unlogged.count { it.at < Instant.now() }; if (n > 0) L("%lld to log", n) else null }
        VisitParts.pastVisitLine = { PastVisitLine(it) }; VisitParts.loadPast = { PastLinks.load() }
        MomentParts.yearGoal = { v, go -> YearGoalMoment(v, go) }
        MomentParts.reachedGoal = { v -> val y = YearGoals.current(); val s = YearGoals.spots(y); YearGoals.goal(y) == s.size && s.any { it.id == v.id } }
        MomentParts.share = { p, v -> SpotShare.now = p to v }; PlaceDoors.share = { p, v -> SpotShare.now = p to v }
        Account.onWipe { CalendarWatch.forgetAccount(); PastLinks.reset(); PastFinds.wipe(); Critics.reset() }
        Dietary.start(); Pro.start(); FreeRules.start(); BuiltTrips.start(); TripPlans.start()
    }

    /**
     * Test builds only, as the iPhone's launch arguments: `--es tripsMade many|one|now|done|cancelled`, `--es tripAccess yes|ask|no`,
     * `--es tripCalendar gap|full|booked|...`, `--es tripHour 17`, `--ez proDemo true`, `--es proTally full|quiet|none`,
     * `--es proNudge offer|renewing|leaving`, `--es goingPro gift|bought`, `--ei friendsOffer 2`, `--ei proPromo 0`, and `--es page trip` or `--es make "Milan next week"`.
     */
    fun test(i: Intent) {
        com.adityavaidya.chili.app.onboarding.HowParts.test = i.getIntExtra("how", 1)
        if (i.getBooleanExtra("pastFinds", false)) CalendarWatch.seedDemo(PastDemo.finds())
        if (i.getBooleanExtra("scanDemo", false)) CalendarWatch.demoScan(PastDemo.finds())
        if (i.getBooleanExtra("walk", false)) walkTest = true
        if (i.getBooleanExtra("pastPhotos", false)) PastFinds.seedDemo(ChiliApp.instance)
        i.getIntExtra("appearance", -1).let { if (it >= 0) ChiliApp.instance.getSharedPreferences("chili.defaults", 0).edit().putInt("appearance", it).commit() }
        i.getStringExtra("off")?.let(com.adityavaidya.chili.core.Switches::test)
        i.getStringExtra("tripAccess")?.let { a -> CalendarReader.testAccess = CalendarReader.Access.entries.firstOrNull { it.name == a } }
        i.getStringExtra("tripCalendar")?.let { c -> CalendarReader.testEvents = { TripMadeUp.events(c) } }
        i.getStringExtra("tripHour")?.toDoubleOrNull()?.let { TripMaker.testHour = it }
        i.getStringExtra("tripsMade")?.let { BuiltTrips.pretend(TripMadeUp.trips(it)) }
        if (i.getBooleanExtra("proDemo", false)) { Pro.demoShop = true; Store.scope.launch { Pro.loadPlans() } }
        i.getStringExtra("proTally")?.let { ProTally.test = it }
        i.getStringExtra("proNudge")?.let { ProNudge.test = it }
        i.getStringExtra("goingPro")?.let { GoingPro.test(it) }
        FriendsOffer.test = i.getIntExtra("friendsOffer", -1); ProPromo.test = i.getIntExtra("proPromo", -1)
        i.getStringExtra("ask")?.let { AskTest.question = it }; AskTest.consent = i.getBooleanExtra("askConsent", false); AskTest.photo = i.getBooleanExtra("askPhoto", false); AskConsent.testYes = i.getBooleanExtra("askYes", false)
        i.getStringExtra("import")?.let { ImportDoor.test = it; ImportDoor.now = ImportDoor.Open() }
        if (i.getBooleanExtra("rateQueue", false)) { Store.wantToGo.take(3).forEachIndexed { n, p -> RateQueue.add(p, if (n == 0) listOf(ImportStamp(java.time.LocalDate.now().minusDays(12), 20), ImportStamp(java.time.LocalDate.now().minusDays(90), 13)) else emptyList()) }; RateQueue.rating = true }
        if (i.getBooleanExtra("table", false)) Store.visits.firstOrNull { it.place.experience == com.adityavaidya.chili.core.Experience.Restaurant }?.place?.let { p -> Tables.pretend(com.adityavaidya.chili.app.tables.BookedTable("test", p, TableWant(com.adityavaidya.chili.app.trips.TripDay.today.adding(3), 20 * 60, 4), java.time.ZoneId.systemDefault().id)) }
        // A day agreed on with Priya, for Trips and for the chat opened at its card.
        if (i.getBooleanExtra("plan", false)) { Chats.demoFlags += "plan"; Chats.demoAgain() }
        i.getStringExtra("make")?.let { TripDesk.order = TripOrder(it, null, goes = false) }
        i.getIntExtra("down", -1).let { if (it >= 0) test = PassportTest(it, com.adityavaidya.chili.core.Experience.entries.firstOrNull { e -> e.name.equals(i.getStringExtra("only"), true) }) }
        WrappedTest.slide = i.getIntExtra("slide", -1); YearGoals.test = i.getIntExtra("goal", -1).takeIf { it >= 0 }; YearFinal.test = i.getBooleanExtra("final", false); HotTakesSeason.test = i.getBooleanExtra("hotTakes", false)
        i.getStringExtra("typeKey")?.let { ArchetypeStore.testKey = it }
        when (val p = i.getStringExtra("page")) {
            null -> {}
            "plan" -> AppRouter.open(com.adityavaidya.chili.app.chats.ChatAt(Friend("f-priya", "Priya"), "demo-card"), "trips")
            "trip" -> BuiltTrips.all.firstOrNull()?.let { AppRouter.open(Route.Built(it.id), "trips") }
            else -> pages[p]?.let { AppRouter.open(Sub(p, it), "home") }
        }
    }
    /** `--es page <name>`: a page straight on Home, for pictures of it. */
    private val pages: Map<String, @Composable () -> Unit> = mapOf(
        "you" to { Box(Modifier.background(Theme.ground).statusBarsPadding()) { ProfileView() } }, "privacy" to { PrivacyPage() }, "appearance" to { AppearancePage() }, "data" to { DataPage() }, "about" to { AboutPage {} }, "account" to { AccountPage({}) {} },
        "pro" to { ProPage() }, "offer" to { val pages = LocalPages.current; Dark { ChiliProView(ProFrom.settings) { pages.pop() } } }, "film" to { Dark { ProFilm(null) {} } },
        "bought" to { GoingProView(GoingPro.Kind.bought, "Carry on") {} }, "gift" to { GoingProView(GoingPro.Kind.gift, "Open Chili") {} },
        "ask-receipt" to { ProAsking(ProAsk.receipt, {}) }, "banner" to { Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding().padding(20.dp)) { ProBanner(); FriendsOfferRow() } },
        "type" to { TypePageView() }, "types" to { AllTypesView() }, "dishes" to { DishesView(null) }, "verdicts" to { VerdictsView(null) }, "best-list" to { GuideBookView(GuideProgress.book(Cred.ListRef("asia-bars-2026"))) }, "habits" to { EatingTypeView() }, "coverage" to { CoverageView() }, "guide" to { GuideEditor(GuideStore.cities().firstOrNull() ?: "") }, "guide-seen" to { GuideEditor(GuideStore.cities().firstOrNull() ?: "", startSeen = true) }, "diet" to { DietarySettingsView() },
        "how" to { com.adityavaidya.chili.app.onboarding.HowChiliWorks(finish = {}, skip = {}, close = {}) }, "past" to { YourPastView() }, "critics" to { CriticsView() }, "critics-visit" to { Store.visits.maxByOrNull { it.visitDate }?.let { CriticsView(it) } }, "past-visits" to { Sheet(true, {}) { PastVisitsSheet() } }, "past-photos" to { Sheet(true, {}) { PastPhotosView() } }, "hit-list" to { com.adityavaidya.chili.app.spots.ListDetailView(Store.HIT_LIST_KEY) }, "going-out" to { GoingOutView(null) }, "my-visit" to { Store.visits.firstOrNull { it.orderItems.size > 1 }?.let { com.adityavaidya.chili.app.log.VisitPage(it.id) } }, "dishes" to { DishesView(null) }, "by-area" to { com.adityavaidya.chili.app.spots.MySpotsView(scope = com.adityavaidya.chili.app.spots.SpotsScope(byArea = true)) }, "walk-end" to { WalkBackView(remember { Store.visits.take(3).map { it.id } }) }, "month-visits" to { com.adityavaidya.chili.app.spots.MySpotsView(startMode = com.adityavaidya.chili.app.spots.SpotsMode.Visits, scope = com.adityavaidya.chili.app.spots.SpotsScope(year = Store.visits.first().year, month = Store.visits.first().month)) }, "finds" to { PastFindsList {} }, "finds-all" to { Sheet(true, {}) { CalendarFindsView() } },
        "years" to { YourYearsView() }, "hot-takes" to { HotTakesShelfView() }, "recap" to { DarkCover(true, {}) { WrappedView(remember { WrappedData.make(HotTakesSeason.year) }) } }, "goal" to { YearGoalView(YearGoals.showing ?: YearGoals.firstYear) }, "year" to { YearHabitsView() }, "final" to { YearFinalView() },
        "story" to { Sheet(true, {}) { StoryShareSheet("https://mychili.app", "", L("Share")) } }, "goal-story" to { Sheet(true, {}) { StoryShareSheet("https://mychili.app", "", L("Share"), goalYear = YearGoals.showing ?: YearGoals.firstYear) } },
        "composer" to { val v = Store.visits.maxByOrNull { it.visitDate }; val c by androidx.compose.runtime.produceState<ShareCardContent?>(null) { v?.let { value = ShareCardContent.make(it.place, it) } }; c?.let { ShareComposer(it) } }, "video" to { YearVideoSheet(true, Facts.thisYear) {} }, "finish" to { Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding()) { FinishPicker() } },
    )
    @Composable private fun Dark(content: @Composable () -> Unit) = CompositionLocalProvider(LocalDark provides true, content = content)
}
