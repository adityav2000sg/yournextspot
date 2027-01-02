package com.adityavaidya.chili.app.trips

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.sf
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.ClipOp
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.passport.WorldMap
import com.adityavaidya.chili.app.passport.beenCities
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.TitleLine
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.HoldMenu
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.MenuItem
import com.adityavaidya.chili.kit.PlainField
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.TidyStack
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.gapAbove
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.lineStart
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.kit.nav.PageEntry
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.plate
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.rowPress
import kotlinx.coroutines.delay
import kotlin.math.hypot

/** The trip being made is a page in here like any other, so a place opened from it lies on top of it. */
data class Making(val order: TripOrder) : Page

/**
 * Trips: a tab of its own (TripsTab.swift). Nothing planned: a map with your cities on it, and one place to say where and when. A trip
 * planned: that trip, big, and a way to change it. Ask makes them too: its shape falls into this tab and the page opens out of it.
 */
@Composable
fun TripsTab() {
    val pages = LocalPages.current
    var making by remember { mutableStateOf<String?>(null) }
    val order = TripDesk.order
    LaunchedEffect(order) {
        if (order?.id == making) return@LaunchedEffect
        making = order?.id
        if (order == null) { pages.popToRoot(); return@LaunchedEffect }
        // Out of Ask it's already open when the circle opens: nothing slides in inside it.
        if (TripDesk.behind != null) { pages.popToRoot(); pages.entries.add(PageEntry(Making(order), 0f)) } else pages.set(Making(order))
    }
    // Back out of it: it's gone, and that stops the build.
    val empty = pages.isEmpty
    LaunchedEffect(empty) { if (empty && making != null) { making = null; TripDesk.order = null } }
    val closes = TripDesk.closes; val was = remember { closes }
    LaunchedEffect(closes) { if (closes != was) pages.popToRoot() }
    LaunchedEffect(Session.user?.id) { TripRules.sync() }
    TripsView()
}

/** A trip's page, opening out of the tab bar's middle as a circle over Ask as it was, when Ask handed it over. */
@Composable
internal fun MakingPage(p: Making) = Box(Modifier.fillMaxSize()) {
    TripMakeView(p.order)
    val still = LocalReduceMotion.current; val behind = remember { TripDesk.behind }; val open = remember { Animatable(if (behind == null || still) 1f else 0f) }
    // Fast off the mark: the first frame already shows it.
    LaunchedEffect(Unit) { open.animateTo(1f, tween(700, easing = CubicBezierEasing(0.16f, 0.6f, 0.3f, 1f))) }
    val ember = Ember.ember; val ground = Theme.ground
    if (behind != null && open.value < 1f) Box(Modifier.fillMaxSize().drawBehind {
        val t = open.value; val r = hypot(size.width / 2, size.height + 160.dp.toPx()) * t; val c = Offset(size.width / 2, size.height + 24.dp.toPx())
        val hole = Path().apply { addOval(Rect(c, r)) }
        clipPath(hole, ClipOp.Difference) { drawRect(ground); drawImage(behind, dstSize = IntSize(size.width.toInt(), size.height.toInt())) }
        // Its edge, in chili: on a dark page the circle would open unseen.
        drawCircle(ember.copy(alpha = 1 - t), r, c, style = Stroke(3.dp.toPx()))
    })
}

@Composable
private fun TripsView() {
    val focus = remember { FocusRequester() }; val focuses = LocalFocusManager.current; var typing by remember { mutableStateOf(false) }
    // The trip the field is about, when there's one still to come.
    val next = BuiltTrips.next; val works = Pro.works; val go = remember { BringIntoViewRequester() }
    fun make() {
        val s = TripDesk.draft.trim()
        if (s.isEmpty()) { focus.requestFocus(); return }
        focuses.clearFocus()
        // Free, everything said here is about the one trip. With Pro it's a new one, unless it says it changes something.
        val said = TripAsk.read(s, today = TripDay.today)
        // "A day later", "in February instead": than the one they have.
        val moves = !said.hasPlace && (said.shift != null || said.grow != null || ((said.around != null || said.first != null) && TripRules.isInstead(s)))
        TripDesk.order = TripOrder(s, if (!works || moves || TripRules.isChange(s)) BuiltTrips.next?.id else null, goes = BuiltTrips.next != null)
    }
    // A trip is offered, and they'd rather say one of their own: the field opens.
    var another by remember { mutableStateOf(false) }
    LaunchedEffect(another) { if (another) { delay(300); runCatching { focus.requestFocus() } } }
    ReadsCalendar()
    // Once the keyboard is up, the button under the field stands clear of it.
    LaunchedEffect(typing) { if (typing) { delay(350); go.bringIntoView() } }
    LaunchedEffect(Session.user?.id) { TripDesk.recall() }
    // Another line of words pushes the button down: it stays in sight.
    val draft = TripDesk.draft; LaunchedEffect(draft) { if (typing) go.bringIntoView() }
    val say = @Composable { hint: String, title: String ->
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TripField(hint, draft, { TripDesk.draft = it }, focus, { typing = it }) { make() }
            Box(Modifier.bringIntoViewRequester(go).padding(bottom = 0.dp)) { EmberButton(title) { make() } }
            if (!works) Text(TripRules.line, style = Typo.secondary, color = Ember.ink2)
        }
    }
    val low = LocalConfiguration.current.screenHeightDp < 700; val pages = LocalPages.current
    Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding().imePadding()) {
        TidyStack(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = underTabs), 32.dp) {
            TidyStack(spacing = 20.dp) {
                Text(L("Trips"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
                ComingUp()
                val offer = TripDiary.offers.firstOrNull()
                if (next == null && offer != null) TripOfferCard(offer)
                if (next != null) {
                    NextTripCard(next)
                    if (offer != null) TripOfferCard(offer)
                    TripMonth(Modifier.gapAbove(32.dp))
                    TripConnectCard()
                    Column(Modifier.gapAbove(24.dp), Arrangement.spacedBy(12.dp)) {
                        TitleLine(if (works) L("Going somewhere?") else L("Change your trip"))
                        say(if (works) L("I'm going to Italy next week. Make me a food trip.") else L("Make it five days, or start a day later."), if (works) L("Plan my trip") else L("Change my trip"))
                    }
                } else {
                    if (offer == null) WorldMap(beenCities(), Modifier.fillMaxWidth().height(if (low) 184.dp else 300.dp))
                    // One thing to do here is the trip that's offered: a second red button lay half behind the tab bar on a small phone.
                    if (offer != null && !another && TripDesk.draft.isEmpty()) Column(Modifier.rowPress { another = true }) { com.adityavaidya.chili.kit.PlainRowLabel(L("Going somewhere else?")) }
                    else {
                    TripHead(if (offer == null) L("Going somewhere?") else L("Going somewhere else?"), if (offer == null) L("Say where and when. Chili plans where to eat and drink each day, only in places somebody recommends.") else null)
                    say(L("I'm going to Italy next week. Make me a food trip."), L("Plan my trip"))
                    }
                }
            }
            if (next == null) { TripMonth(); TripConnectCard() }
            // The rest of them, by what they are: still to come, been to, called off.
            var allComing by remember { mutableStateOf(false) }; var allFinished by remember { mutableStateOf(false) }
            TripSection(L("Coming up"), BuiltTrips.coming.drop(1), 5, allComing, { allComing = true }) { t -> val n = TripDay.today.days(t.first); if (n > 1) L("%@, %lld days to go", t.dates, n) else t.dates }
            TripSection(L("Finished"), BuiltTrips.finished, 3, allFinished, { allFinished = true }) { t -> val n = TripFacts.went(t, Store.visits).size; if (n == 0) t.dates else L("%@. You went to %lld of %lld.", t.dates, n, TripFacts.planned(t)) }
            TripSection(L("Cancelled"), BuiltTrips.cancelled, 3, true, {}) { it.dates }
            if (TripPlans.plans.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                TitleLine(L("Cities you saved"))
                for (p in TripPlans.plans) HoldMenu(listOf(MenuItem(L("Remove city"), "trash", destructive = true) { TripPlans.remove(p.id) })) { TripLink(p.city.label, p.line) { pages.push(Route.Trip(p.id)) } }
            }
        }
    }
}
@Composable
private fun TripSection(title: String, ts: List<BuiltTrip>, first: Int, all: Boolean, more: () -> Unit, line: (BuiltTrip) -> String) {
    if (ts.isEmpty()) return
    val pages = LocalPages.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        TitleLine(title, if (ts.size > 1) "${ts.size}" else null)
        for (t in if (all || ts.size <= first + 1) ts else ts.take(first)) HoldMenu(tripActions(t)) { TripLink(t.title, line(t)) { pages.push(Route.Built(t.id)) } }
        if (!all && ts.size > first + 1) SeeAll(ts.size, go = more)
    }
}
@Composable
private fun TripLink(title: String, line: String, go: () -> Unit) = Column(Modifier.rowPress { go() }) {
    Row(Modifier.fillMaxWidth().heightIn(min = 64.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { TwoLines(title, line, Modifier.weight(1f)); EmberChevron() }
    Hairline()
}

/** What can be done to a whole trip, wherever it's held down. `gone`: the trip's own page closes when its trip goes. */
fun tripActions(trip: BuiltTrip, gone: () -> Unit = {}): List<MenuItem> {
    val delete = MenuItem(L("Delete trip"), "trash", destructive = true) { gone(); BuiltTrips.remove(trip.id) }
    return if (trip.cancelled != null) listOfNotNull(if (trip.isOver) null else MenuItem(L("Bring it back"), "arrow.uturn.backward") { BuiltTrips.restore(trip.id) }, delete)
    else if (trip.isOver) listOf(delete)
    else listOf(MenuItem(L("Cancel trip"), "xmark.circle", destructive = true) { BuiltTrips.cancel(trip.id); Store.banner = L("Trip cancelled. You can bring it back from Trips."); gone() })
}

/** One sentence, on glass: where and when, or what's changing. */
@Composable
fun TripField(hint: String, value: String, onValue: (String) -> Unit, focus: FocusRequester, typing: (Boolean) -> Unit = {}, go: () -> Unit) =
    Box(Modifier.fillMaxWidth().glass(corner(Theme.radius)).clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null) { focus.requestFocus() }.padding(16.dp)) {
        PlainField(value, { if ("\n" in it) { onValue(it.replace("\n", "")); go() } else onValue(it) }, hint, Modifier.fillMaxWidth().padding(end = if (value.isEmpty()) 0.dp else 32.dp).onFocusChanged { typing(it.isFocused) }, lines = 5, action = ImeAction.Go, focus = focus, onAction = go)
        // What they wrote stays until they take it out, so there's one tap for that.
        if (value.isNotEmpty()) { val clear = L("Clear")
            Box(Modifier.align(Alignment.TopEnd).offset(12.dp, (-11).dp).size(44.dp).clickable(null, null) { onValue(""); focus.requestFocus() }.semantics { contentDescription = clear; role = Role.Button }, Alignment.Center) { Icon(sf("xmark.circle.fill"), null, Modifier.size(20.dp), tint = Ember.ink3) } }
    }

/** The calendar has a trip and Chili has no plan for it: said first, without anybody having to ask. */
@Composable
private fun TripOfferCard(trip: TripFound) {
    val to = trip.rides.firstOrNull { it.to.country == trip.country }; val city = (to?.to ?: trip.cities.firstOrNull())?.shown ?: TripWords.country(trip.country)
    Column(Modifier.fillMaxWidth().plate(corner(Corner.hero)).padding(20.dp), Arrangement.spacedBy(20.dp)) {
        TripHead(if (to?.kind == TripRide.Kind.flight) L("You're flying to %@ on %@", city, trip.first.full) else L("You're going to %@ on %@", city, trip.first.full), L("It's in your calendar. Chili can find you places to eat and drink for each day."))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            EmberButton(L("Plan this trip")) { TripDesk.order = TripOrder("", offer = TripOffer(trip.country, trip.first, trip.last)) }
            Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Not now"), chevron = false) { TripDiary.pass(trip) } }
        }
    }
}

/** "What's changing?", over the page of the trip it's about. */
@Composable
fun ColumnScope.TripChangeSheet(trip: String, done: (String) -> Unit) {
    // Half a sentence, and the sheet put away: it's still there next time.
    var sentence by remember { mutableStateOf(TripDesk.changes[trip] ?: "") }; val focus = remember { FocusRequester() }
    fun go() { val s = sentence.trim(); if (s.isEmpty()) focus.requestFocus() else done(s) }
    LaunchedEffect(Unit) { delay(300); runCatching { focus.requestFocus() } }
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp), Arrangement.spacedBy(20.dp)) {
        TripHead(L("What's changing?"), L("Chili plans it again and keeps everything you don't mention."))
        TripField(L("Make it five days, or start a day later."), sentence, { sentence = it; TripDesk.changes[trip] = it }, focus) { go() }
        EmberButton(L("Change my trip")) { go() }
        if (!Pro.works) Text(TripRules.line, style = Typo.secondary, color = Ember.ink2)
    }
}

/** On Passport, once a trip has sent them somewhere. */
@Composable
fun SentLine(places: Int) = Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) { }, Arrangement.spacedBy(8.dp)) {
    TitleLine(L("Good trips"))
    Text(if (places == 1) L("Your trips have sent you to one place.") else L("Your trips have sent you to %lld places.", places), style = Typo.body, color = Ember.ink2)
}

/** The trip to come: its own map, and how long to go. */
@Composable
private fun NextTripCard(trip: BuiltTrip) {
    val n = TripDay.today.days(trip.first); val pages = LocalPages.current; val shape = corner(Corner.hero)
    HoldMenu(tripActions(trip)) {
        Column(Modifier.pressable { pages.push(Route.Built(trip.id)) }.plate(shape).clip(shape).semantics(mergeDescendants = true) { }) {
            if (com.adityavaidya.chili.app.passport.mapsOpen) TripCardMap(trip, Modifier.fillMaxWidth().height(if (LocalConfiguration.current.screenHeightDp < 700) 140.dp else 200.dp))
            Row(Modifier.padding(20.dp), Arrangement.spacedBy(16.dp), Alignment.Bottom) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(if (n < 0) L("You're there now") else if (n == 0) L("It starts today") else if (n == 1) L("It starts tomorrow") else L("%lld days to go", n).lineStart, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.mark)
                    Text(trip.title, style = TypoStep.Title.style, color = Ember.ink)
                    Text(trip.dates, style = Typo.body, color = Ember.ink2)
                }
                EmberChevron()
            }
        }
    }
}
