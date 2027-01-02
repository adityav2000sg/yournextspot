package com.adityavaidya.chili.app.trips

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.ask.AskDiary
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.ProTally
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.GlassButton
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.HoldMenu
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.IconCircleLabel
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Leave
import com.adityavaidya.chili.kit.LocalDismiss
import com.adityavaidya.chili.kit.MenuItem
import com.adityavaidya.chili.kit.Sheet
import com.adityavaidya.chili.kit.SheetFor
import com.adityavaidya.chili.kit.Spinner
import com.adityavaidya.chili.kit.TapMenu
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.TidyStack
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.bottomGround
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.sf
import kotlinx.coroutines.delay
import java.time.Instant
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.roundToInt

/** The table on a place's page, asked for already: the day and the minutes past midnight are known. Null: booking isn't on. */
var tripBooking: ((Place, TripDay, Int?) -> Unit)? = null

private data class Swapping(val day: TripDayPlan, val meal: TripMeal)

/** The days, all of them open for everyone. What Pro adds is more trips and more changes (TripRules). TripDaysView in TripDaysPage.swift. */
@Composable
fun TripDaysView(opened: BuiltTrip) {
    // As it is now: it may have been called off, brought back or had a place swapped since this page opened.
    val trip = BuiltTrips.all.firstOrNull { it.id == opened.id } ?: opened
    val off = trip.cancelled != null; val today = TripDay.today; val pages = LocalPages.current; val context = LocalContext.current
    var changing by remember { mutableStateOf(false) }; var sending by remember { mutableStateOf(false) }
    // One day alone, on the page and on its map. Null: all of them.
    var only by remember { mutableStateOf<TripDay?>(null) }
    // The days by the hour, one at a time, instead of the list.
    var hours by remember { mutableStateOf(false) }; var swapping by remember { mutableStateOf<Swapping?>(null) }
    val went = remember(trip, Store.visits) { TripFacts.went(trip, Store.visits) }
    val booked = if (off) emptyList() else Ahead.all
    val next = if (off) null else remember(trip, booked, went) { trip.days.filter { it.day >= today }.firstNotNullOfOrNull { d -> d.meals.firstOrNull { it.spot != null && ahead(it, d, off) && !taken(it, d, booked, went) }?.let { "${d.id}|${it.id}" } } }
    val scroll = rememberScrollState(); val tops = remember { HashMap<TripDay, Float>() }
    LaunchedEffect(Unit) {
        // Under way: it opens on today.
        if (off || trip.first >= today || today > trip.last || trip.days.none { it.day == today }) return@LaunchedEffect
        delay(400); tops[today]?.let { scroll.animateScrollTo(it.roundToInt(), Weight.settle()) }
    }
    ReadsCalendar()
    // Hours that were slow to come while it was made: with time for them now, and said where nobody knows.
    var asked by remember { mutableStateOf(false) }
    LaunchedEffect(trip.id) {
        if (off || trip.isOver) return@LaunchedEffect
        for (c in trip.cities) {
            val some = (BuiltTrips.all.firstOrNull { it.id == trip.id } ?: trip).days.filter { it.day >= today }.flatMap { it.meals }.filter { it.city == c }.mapNotNull { it.spot }.filter { it.hours == null }
            BuiltTrips.learn(trip.id, TripMaker.hours(some, c, 8.0))
        }
        asked = true
    }
    // All of its days open: that's one Pro planned.
    LaunchedEffect(Pro.active) { if (Pro.active) ProTally.planned(trip.id, trip.cities.map { it.name }) }
    val margin = Modifier.padding(horizontal = Theme.margin.dp)
    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar("") {
            if (!off) { IconCircle("square.and.arrow.up", L("Share the plan"), size = 44.dp) { if (TripParts.canSend()) sending = true else Leave.share(context, trip.words()) }; Spacer(Modifier.width(8.dp)) }
            TapMenu(listOfNotNull(
                if (!off && !trip.isOver) MenuItem(L("Change trip"), "arrow.triangle.2.circlepath") { changing = true } else null,
            ) + tripActions(trip) { pages.pop() }, L("More")) { IconCircleLabel("ellipsis", 44.dp) }
        }
        // A part with nothing to show takes no room, not even the gap above it.
        TidyStack(Modifier.weight(1f).verticalScroll(scroll).padding(bottom = underTabs), 32.dp) {
            if (com.adityavaidya.chili.app.passport.mapsOpen) TripMap(trip, went, only, margin.fillMaxWidth().height(if (LocalConfiguration.current.screenHeightDp < 700) 220.dp else 260.dp).clip(corner(Corner.card)))
            Column(margin, Arrangement.spacedBy(8.dp)) {
                Text(trip.title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
                Text(trip.dates, style = Typo.body, color = Ember.ink2)
                if (off) Text(L("You cancelled this trip."), style = Typo.body, color = Ember.ink2)
                else if (went.isNotEmpty()) Text(L("You went to %lld of %lld places.", went.size, TripFacts.planned(trip)), style = Typo.body, color = Ember.ink)
                else if (trip.isOver) Text(L("Been to any of these? Tap one to log it."), style = Typo.body, color = Ember.ink2)
            }
            if (!off) Box(margin) { TripParts.tabRow(trip) }
            if (!off && !trip.isOver) { Box(margin) { TripNewsCard(trip) }; if (TripDiary.access != com.adityavaidya.chili.app.year.CalendarReader.Access.pro) Box(margin) { TripConnectCard() } }
            if (off && !trip.isOver) EmberButton(L("Bring it back"), margin) { BuiltTrips.restore(trip.id) }
            if (trip.days.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                GlassButton(if (hours) L("Show as a list") else L("Show as a calendar"), margin, icon = if (hours) "list.bullet" else "calendar", wide = true) {
                    hours = !hours
                    // One day at a time by the hour: today, or the first with something in it.
                    if (hours && only == null) only = trip.upNext?.day ?: trip.days.first().day else if (!hours) only = null
                }
                if (trip.days.size > 1) DayChips(trip.days.map { it.day }, only, all = !hours, label = { if (it == today) L("Today") else it.chip }) { d -> only = if (d == only && !hours) null else d }
            }
            if (hours && trip.days.isNotEmpty()) TripHours(trip, trip.days.firstOrNull { it.day == only } ?: trip.days.first(), went, margin)
            else for (d in trip.days) if (only == null || d.day == only) Box(margin.onGloballyPositioned { tops[d.day] = it.positionInParent().y }) { Day(trip, d, went, booked, next, off, asked) { swapping = it } }
            if (!off && only == null) Box(margin) { TripParts.addedByFriends(trip) }
        }
    }
    TripParts.sendSheet(trip, sending) { sending = false }
    Sheet(changing, { changing = false }, com.adityavaidya.chili.kit.Detent.Medium) { TripChangeSheet(trip.id) { s -> changing = false; TripDesk.change(trip.id, s) } }
    SheetFor(swapping, { swapping = null }) { s -> TripSwapSheet(trip, s.day, s.meal) { BuiltTrips.swap(trip.id, s.day.day, s.meal.id, it) } }
}
private fun ahead(m: TripMeal, d: TripDayPlan, off: Boolean) = !off && (m.at?.let { it > Instant.now() } ?: (d.day >= TripDay.today))

// MARK: A day

/** A stop, or something from their calendar, in the order of the day. */
private sealed interface Line { data class Meal(val m: TripMeal) : Line; data class Event(val e: TripFixed) : Line; data class Booked(val a: Ahead) : Line }
private fun zone(d: TripDayPlan) = d.cities.lastOrNull()?.zone ?: ZoneId.systemDefault()
private fun time(m: TripMeal, d: TripDayPlan): Instant = m.booked?.at ?: m.at ?: d.day.at(TripFit.window(m.slot).likes, m.city.zone ?: ZoneId.systemDefault())
/** That meal is at a table they've booked or a plan they've made, so that is on the page and the meal isn't. Somewhere they've been stays. */
internal fun taken(m: TripMeal, d: TripDayPlan, booked: List<Ahead>, went: Map<String, Visit>): Boolean {
    val name = m.booked?.name ?: m.spot?.let { if (it.id in went) return false; it.name } ?: return false
    return booked.any { it.day == d.day && if (m.booked != null) AskDiary.sameName(it.place.name, name) else it.takes(name, time(m, d), zone(d)) }
}
private fun lines(d: TripDayPlan, booked: List<Ahead>, went: Map<String, Visit>): List<Line> {
    val events = (d.fixed ?: emptyList()).filter { !it.table && !it.stay }
    val timed = d.meals.filter { !taken(it, d, booked, went) }.map { time(it, d) to Line.Meal(it) } + events.filter { it.days == null }.map { it.start to Line.Event(it) } + booked.filter { it.day == d.day }.map { it.at(zone(d)) to Line.Booked(it) }
    return events.filter { it.days != null }.map { Line.Event(it) } + timed.sortedBy { it.first }.map { it.second }
}
private fun point(l: Line, d: TripDayPlan): TripPoint? = when (l) {
    is Line.Event -> if (l.e.days == null) l.e.at else null
    is Line.Booked -> l.a.place.takeIf { it.lat != 0.0 || it.lng != 0.0 }?.let { TripPoint(it.lat, it.lng) }
    is Line.Meal -> l.m.booked?.let { b -> d.fixed?.firstOrNull { it.id == b.id }?.at } ?: l.m.spot?.point
}
/** Minutes on foot from the stop before, when that's how anyone would go. */
private fun walk(a: Line?, b: Line, d: TripDayPlan): Int? {
    val p = point(a ?: return null, d) ?: return null; val q = point(b, d) ?: return null
    // The place already says how far it is from the event beside it.
    fun event(l: Line) = when (l) { is Line.Event -> l.e.id; is Line.Meal -> l.m.booked?.id; is Line.Booked -> null }
    fun near(l: Line) = (l as? Line.Meal)?.m?.near?.event
    event(a)?.let { if (near(b) == it) return null }; event(b)?.let { if (near(a) == it) return null }
    val n = (TripCalendar.km(p.lat, p.lng, q.lat, q.lng) * 1.3 / 4.8 * 60).roundToInt()
    return if (n <= 30) max(1, n) else null
}

@Composable
private fun Day(trip: BuiltTrip, d: TripDayPlan, went: Map<String, Visit>, booked: List<Ahead>, next: String?, off: Boolean, asked: Boolean, swap: (Swapping) -> Unit) {
    val all = remember(d, booked, went) { lines(d, booked, went) }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (d.day == TripDay.today && !off) Text(L("Today"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.mark)
            Text(d.day.heading, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            if (trip.cities.size > 1) Text(Facts.andList(d.cities.map { it.shown }), style = Typo.secondary, color = Ember.ink2)
        }
        if (all.isEmpty()) Text(L("Nothing planned. You're travelling or busy."), style = Typo.body, color = Ember.ink2)
        all.forEachIndexed { i, l ->
            walk(all.getOrNull(i - 1), l, d)?.let { n ->
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    Box(Modifier.width(52.dp), Alignment.Center) { Glyph(sf("figure.walk"), 14f, Ember.ink2) }
                    Text(L("%lld min walk", n), style = Typo.caption, color = Ember.ink2)
                }
            }
            when (l) {
                is Line.Event -> TripEventRow(l.e.name, TripWords.span(l.e, d.cities.firstOrNull()))
                is Line.Booked -> AheadStop(l.a)
                is Line.Meal -> Meal(trip, d, l.m, went, next == "${d.id}|${l.m.id}", off, swap)
            }
        }
        // Said once under the day, not on every row.
        if (asked) all.mapNotNull { l -> (l as? Line.Meal)?.m?.takeIf { ahead(it, d, off) }?.spot?.takeIf { it.hours == null && went[it.id] == null }?.name }.takeIf { it.isNotEmpty() }?.let {
            Text(L("Opening hours unknown: %@", Facts.andList(it)), style = Typo.secondary, color = Ember.ink2)
        }
    }
}
@Composable
private fun Meal(trip: BuiltTrip, d: TripDayPlan, m: TripMeal, went: Map<String, Visit>, first: Boolean, off: Boolean, swap: (Swapping) -> Unit) {
    m.booked?.let { b -> TripEventRow(b.name, L("Already booked, %@", TripWords.time(b.at, m.city)), over = TripWords.slot(m.slot, null)); return }
    val s = m.spot ?: return; val pages = LocalPages.current
    val v = went[s.id]; val p = v?.place ?: s.place(m.city); val swaps = v == null && ahead(m, d, off) && !trip.others.isNullOrEmpty()
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
            HoldMenu(listOfNotNull(
                if (d.day <= TripDay.today) MenuItem(L("Log a visit"), "square.and.pencil") { TripParts.log(p) } else null,
                if (swaps) MenuItem(L("Swap it"), "arrow.left.arrow.right") { swap(Swapping(d, m)) } else null,
            ), Modifier.weight(1f)) { Box(Modifier.rowPress { pages.push(Route.Place(p)) }) { SpotRow(trip, d, m, s, v, ahead(m, d, off)) } }
            if (swaps && !first) IconCircle("arrow.left.arrow.right", L("Swap %@", s.name), size = 44.dp) { swap(Swapping(d, m)) }
        }
        val book = tripBooking.takeIf { com.adityavaidya.chili.app.tables.Tables.isOn && s.kind != "coffee" }
        if (first && v == null && (book != null || swaps)) {
            val buttons = @Composable { mod: Modifier ->
                // The place's own page, with its table asked for already.
                if (book != null) GlassButton(L("Book a table"), mod, wide = true) {
                    book(p, d.day, m.at?.let { ((it.epochSecond - d.day.at(0.0, m.city.zone ?: ZoneId.systemDefault()).epochSecond) / 60).toInt() }); pages.push(Route.Place(p))
                }
                if (swaps) GlassButton(L("Swap it"), mod, wide = true) { swap(Swapping(d, m)) }
            }
            if (bigText) Column(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(8.dp)) { buttons(Modifier) } else Row(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(8.dp)) { buttons(Modifier.weight(1f)) }
        }
    }
}
@Composable
private fun SpotRow(trip: BuiltTrip, d: TripDayPlan, m: TripMeal, s: TripSpot, v: Visit?, ahead: Boolean) = Row(Modifier.fillMaxWidth().heightIn(min = 72.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(16.dp)) {
    Box {
        TripFace(s, m.city)
        if (v != null) Box(Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp).size(20.dp).background(Theme.primary, CircleShape).border(2.dp, Theme.ground, CircleShape), Alignment.Center) { Icon(sf("checkmark"), null, Modifier.size(12.dp), tint = Color.White) }
    }
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        Text(TripWords.`when`(m), style = Typo.caption, color = Ember.ink2)
        Text(s.name, style = Typo.headline, color = Ember.ink)
        val why = v?.let { L("You went. %@", it.rating.word) } ?: TripWords.why(s, trip.dishes)
        if (why.isNotEmpty()) Text(why, style = Typo.secondary, color = Ember.ink2)
        if (v == null) {
            TripWords.near(m.near, d.fixed)?.let { Text(it, style = Typo.secondary, color = Ember.ink) }
            val open = TripWords.hours(s.hours, m.at, m.city); val h = s.hours
            if (open != null) Text(open, style = Typo.secondary, color = Ember.ink2)
            else if (ahead && h != null) { if (TripMaker.shut(h, d.day, m)) Text(L("Closed at that time"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink) }
        }
    }
}
/** The calendar mark, or a train or a plane, on its own tile. */
@Composable
internal fun EventTile(icon: String) = Box(Modifier.size(52.dp).background(Ember.deckB, corner(Corner.small)), Alignment.Center) { Glyph(sf(icon), 18f, Ember.ink, cap = 1.2f) }
@Composable
private fun TripEventRow(name: String, line: String, over: String? = null) = Row(Modifier.fillMaxWidth().heightIn(min = 72.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(16.dp)) {
    EventTile("calendar")
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        if (over != null) Text(over, style = Typo.caption, color = Ember.ink2)
        Text(name, style = Typo.headline, color = Ember.ink); Text(line, style = Typo.secondary, color = Ember.ink2)
    }
}

/** Three others for the same time, out of what was found when the trip was made. The rest of the trip stays as it is. */
@Composable
private fun ColumnScope.TripSwapSheet(trip: BuiltTrip, day: TripDayPlan, meal: TripMeal, done: (TripSpot) -> Unit) {
    var offers by remember { mutableStateOf<List<TripSpot>?>(null) }; var picked by remember { mutableStateOf<TripSpot?>(null) }; val dismiss = LocalDismiss.current
    LaunchedEffect(Unit) {
        val some = TripDays.swaps(meal, day.day, trip.days, trip.others ?: emptyList()).take(8)
        // A moment for their hours: one that's shut then isn't offered.
        val hours = TripMaker.hours(some.filter { it.hours == null }, meal.city, 1.5)
        val open = some.map { it.copy(hours = it.hours ?: hours[it.id]) }.filter { s -> s.hours?.let { TripMaker.shut(it, day.day, meal) } != true }
        offers = open.take(3); picked = open.firstOrNull()
    }
    Box(Modifier.weight(1f)) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 120.dp), Arrangement.spacedBy(20.dp)) {
            TripHead(L("Instead of %@", meal.spot?.name ?: ""), meal.at?.let { L("%@, %@. Everything else stays.", day.day.heading, TripWords.time(it, meal.city)) } ?: L("%@. Everything else stays.", day.day.heading))
            val all = offers
            if (all == null) Box(Modifier.fillMaxWidth().height(200.dp), Alignment.Center) { Spinner() }
            else {
                if (all.isEmpty()) Text(L("Nothing else good is open there then. Change the trip, and Chili looks again."), style = Typo.body, color = Ember.ink2)
                Column { for (s in all) Offer(trip, day, meal, s, picked?.id == s.id) { picked = s } }
            }
        }
        picked?.let { p -> Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp)) { EmberButton(L("Swap to %@", p.name)) { done(p); dismiss() } } }
    }
}
@Composable
private fun Offer(trip: BuiltTrip, day: TripDayPlan, meal: TripMeal, s: TripSpot, on: Boolean, pick: () -> Unit) = Column(Modifier.rowPress { pick() }.semantics(mergeDescendants = true) { selected = on }) {
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).heightIn(min = 52.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        TripFace(s, meal.city)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(s.name, style = Typo.headline, color = Ember.ink)
            for (x in listOfNotNull(TripWords.why(s, trip.dishes).ifEmpty { null }, far(s, meal, day), TripWords.hours(s.hours, meal.at, meal.city))) Text(x, style = Typo.secondary, color = Ember.ink2)
        }
        Glyph(sf(if (on) "checkmark.circle.fill" else "circle"), 22f, if (on) Ember.ink else Ember.ink3, cap = 1.3f)
    }
    Hairline(Modifier.padding(start = 68.dp))
}
/** How far from what it stands beside: their event, or else the place it replaces. */
private fun far(s: TripSpot, meal: TripMeal, day: TripDayPlan): String? {
    val was = meal.spot ?: return null; val n = meal.near; val e = day.fixed?.firstOrNull { it.id == n?.event }; val p = e?.at
    if (n != null && e != null && p != null) {
        val k = TripCalendar.km(p.lat, p.lng, s.lat, s.lng)
        return if (k <= TripFit.near) TripWords.near(TripNear(e.id, k, n.before), day.fixed) else null
    }
    return TripNear("", TripCalendar.km(was.lat, was.lng, s.lat, s.lng), true).walk?.let { L("%lld min walk from %@", it, was.name) }
}
