package com.adityavaidya.chili.app.profile

import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.app.passport.*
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
import com.adityavaidya.chili.app.trips.BuiltTrips
import com.adityavaidya.chili.app.trips.Making
import com.adityavaidya.chili.app.trips.MakingPage
import com.adityavaidya.chili.app.trips.TripDaysView
import com.adityavaidya.chili.app.trips.TripMadeUp
import com.adityavaidya.chili.app.trips.TripMaker
import com.adityavaidya.chili.app.trips.TripPlanView
import com.adityavaidya.chili.app.trips.TripPlans
import com.adityavaidya.chili.app.trips.TripDesk
import com.adityavaidya.chili.app.trips.TripOrder
import com.adityavaidya.chili.app.year.*
import androidx.compose.runtime.remember
import com.adityavaidya.chili.core.Dietary
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.PlaceInfoStore
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Destinations
import com.adityavaidya.chili.kit.nav.Route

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
        Destinations.show<Route.YearGoal> { YearGoalView(it.year) }
        Destinations.show<Route.YearHabits> { YearHabitsView() }
        Destinations.show<Route.HotTakes> { HotTakesShelfView() }
        PassportExtras.final = { YearFinalRow(it) }
        PassportExtras.recap = { show, close -> WrappedCover(if (show) remember(show) { WrappedData.make(HotTakesSeason.year) } else null, close) }
        LookBackRows.all = YearRows.all; PassportExtras.over = { YearVideoSheet(YearRows.video.value, com.adityavaidya.chili.core.Facts.thisYear) { YearRows.video.value = false } }
        Slots.storyShare = { url, text, title -> StoryShareSheet(url, text, title) }
        ProGate.active = { Pro.works }; ProGate.canBuy = { Pro.canBuy }; ProGate.canScan = { FreeRules.canScan }; ProGate.scanned = { FreeRules.scanned() }
        Slots.profile = { ProfileView() }
        Slots.pro = { from -> LocalDismiss.current?.let { close -> CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.entries.firstOrNull { it.name == from } ?: ProFrom.other, close = close) } } }
        com.adityavaidya.chili.app.spots.SpotsDoors.filtersOpen = { FreeRules.open }
        Slots.friendsOffer = { FriendsOfferRow() }
        TripParts.log = { LogDoors.open(QuickLogStart(it)) }
        TripParts.pro = { close -> CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.trip, carriesOn = true, close = close) } }
        Slots.finishPicker = { androidx.compose.foundation.layout.Column { FinishPicker() } }
        Account.onWipe { ArchetypeStore.reset() }
        Connectivity.start()
        Links.cachedCuisine = { PlaceInfoStore.cached(it)?.cuisineName }
        Dietary.start(); Pro.start(); FreeRules.start(); BuiltTrips.start(); TripPlans.start()
    }

    /**
     * Test builds only, as the iPhone's launch arguments: `--es tripsMade many|one|now|done|cancelled`, `--es tripAccess yes|ask|no`,
     * `--es tripCalendar gap|full|booked|...`, `--es tripHour 17`, `--ez proDemo true`, `--es proTally full|quiet|none`,
     * `--es proNudge offer|renewing|leaving`, `--es goingPro gift|bought`, `--ei friendsOffer 2`, `--ei proPromo 0`, and `--es page trip` or `--es make "Milan next week"`.
     */
    fun test(i: Intent) {
        i.getIntExtra("appearance", -1).let { if (it >= 0) ChiliApp.instance.getSharedPreferences("chili.defaults", 0).edit().putInt("appearance", it).commit() }
        i.getStringExtra("tripAccess")?.let { a -> CalendarReader.testAccess = CalendarReader.Access.entries.firstOrNull { it.name == a } }
        i.getStringExtra("tripCalendar")?.let { c -> CalendarReader.testEvents = { TripMadeUp.events(c) } }
        i.getStringExtra("tripHour")?.toDoubleOrNull()?.let { TripMaker.testHour = it }
        i.getStringExtra("tripsMade")?.let { BuiltTrips.pretend(TripMadeUp.trips(it)) }
        if (i.getBooleanExtra("proDemo", false)) Pro.demoShop = true
        i.getStringExtra("proTally")?.let { ProTally.test = it }
        i.getStringExtra("proNudge")?.let { ProNudge.test = it }
        i.getStringExtra("goingPro")?.let { GoingPro.test(it) }
        FriendsOffer.test = i.getIntExtra("friendsOffer", -1); ProPromo.test = i.getIntExtra("proPromo", -1)
        i.getStringExtra("make")?.let { TripDesk.order = TripOrder(it, null, goes = false) }
        i.getIntExtra("down", -1).let { if (it >= 0) test = PassportTest(it, com.adityavaidya.chili.core.Experience.entries.firstOrNull { e -> e.name.equals(i.getStringExtra("only"), true) }) }
        i.getStringExtra("typeKey")?.let { ArchetypeStore.testKey = it }
        when (val p = i.getStringExtra("page")) {
            null -> {}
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
        "type" to { TypePageView() }, "types" to { AllTypesView() }, "habits" to { EatingTypeView() }, "coverage" to { CoverageView() }, "guide" to { GuideEditor(GuideStore.cities().firstOrNull() ?: "") }, "guide-seen" to { GuideEditor(GuideStore.cities().firstOrNull() ?: "", startSeen = true) }, "diet" to { DietarySettingsView() }, "finish" to { Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding()) { FinishPicker() } },
    )
    @Composable private fun Dark(content: @Composable () -> Unit) = CompositionLocalProvider(LocalDark provides true, content = content)
}
