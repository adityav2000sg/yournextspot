package com.adityavaidya.chili.app.tables

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.offset
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.app.place.TableBooking
import com.adityavaidya.chili.app.pro.ProCover
import com.adityavaidya.chili.app.pro.ProFrom
import com.adityavaidya.chili.app.trips.TripDay
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.nav.*
import java.time.Instant
import kotlinx.coroutines.launch

/* The table on screen: its day, time and people, and what to do next (BookTableView.swift). */

/** Everything under the title. The same in Ask, where it's always dark, and on a place's own page. */
@Composable
fun TableDetails(talk: TableTalk, modifier: Modifier = Modifier) {
    var taking by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope()
    Column(modifier.fillMaxWidth().animateContentSize(Weight.settle())) {
        when (talk.step) {
            TableTalk.Step.details -> { if (!talk.ways.walkIns) Lines(talk); Send(talk) }
            TableTalk.Step.changing -> { Lines(talk); Send(talk); Second(L("Cancel the table"), Modifier.padding(top = 12.dp)) { talk.cancel() } }
            TableTalk.Step.cancelling -> { Send(talk); Second(L("Keep it"), Modifier.padding(top = 12.dp)) { talk.back() } }
            TableTalk.Step.asked -> Column(Modifier.padding(top = 20.dp), Arrangement.spacedBy(12.dp)) {
                EmberButton(if (talk.held == null) L("Yes, it's booked") else L("Yes, they did")) { talk.yes() }
                if (talk.held == null) Second(L("They're full")) { talk.full() }
                Second(L("Not yet")) { talk.notYet() }
            }
            TableTalk.Step.full -> Column(Modifier.padding(top = 12.dp)) {
                talk.others.forEachIndexed { i, o -> if (i > 0) Hairline(); Item(o.title, o.line, !taking) { taking = true; scope.launch { try { talk.take(o) } finally { taking = false } } } }
                if (talk.ways.phone != null) { if (talk.others.isNotEmpty()) Hairline(); Item(L("Call %@", talk.place.name), L("Someone may have cancelled"), !taking) { talk.ringAgain() } }
            }
            TableTalk.Step.booked -> Column(Modifier.padding(top = 12.dp)) {
                val c = LocalContext.current
                Item(L("Tell the others"), L("Sends the place and the time")) { talk.tellTheOthers(c) }; Hairline()
                Item(L("Add to calendar"), L("With a nudge two hours before")) { talk.addToCalendar(c) }; Hairline()
                Item(L("Change or cancel"), L("Or just tell Chili")) { talk.change() }
            }
            TableTalk.Step.gone -> {}
        }
    }
}

// MARK: Day, time, people

@Composable
private fun Lines(talk: TableTalk) = Column(Modifier.padding(top = 12.dp)) {
    Line(talk, TableTalk.Row.day, L("Day"), talk.want.day?.let { TableTalk.day(it) }); Hairline()
    Line(talk, TableTalk.Row.time, L("Time"), talk.want.minutes?.let(TableTalk::clock)); Hairline()
    Line(talk, TableTalk.Row.party, L("People"), if (talk.want.party > 0) "${talk.want.party}" else null)
}
@Composable
private fun Line(talk: TableTalk, r: TableTalk.Row, name: String, value: String?) {
    val open = value == null || talk.editing == r
    Column {
        Row((if (value != null) Modifier.rowPress { talk.editing = if (talk.editing == r) null else r } else Modifier).fillMaxWidth().heightIn(min = 48.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Text(name, Modifier.weight(1f), style = Typo.body, color = Ember.ink2)
            if (value != null) Text(value, style = Typo.body.copy(fontWeight = FontWeight.Medium, textAlign = TextAlign.End), color = Ember.ink)
        }
        AnimatedVisibility(open) { Picks(talk, r) }
    }
}
@Composable
private fun Picks(talk: TableTalk, r: TableTalk.Row) {
    val today = talk.today; val want = talk.want
    fun name(d: TripDay) = if (d == today) L("Today") else if (d == today.adding(1)) L("Tomorrow") else TableTalk.day(d, short = true)
    val picks: List<Triple<String, Boolean, () -> Unit>>; val start: Int
    when (r) {
        TableTalk.Row.day -> { val days = (0 until 28).map { today.adding(it) }.let { l -> want.day?.takeIf { it !in l }?.let { l + it } ?: l }
            picks = days.map { d -> Triple(name(d), want.day == d) { talk.want = talk.want.copy(day = d) } }; start = days.indexOf(want.day).coerceAtLeast(0) }
        TableTalk.Row.time -> { val times = times(talk); val usual = if (talk.place.experience == Experience.Coffee) 600 else 1140
            // Opens on the hour they said, or on when people usually go.
            picks = times.map { m -> Triple(TableTalk.clock(m), want.minutes == m) { talk.want = talk.want.copy(minutes = m) } }; start = times.indexOf(want.minutes).takeIf { it >= 0 } ?: times.indexOfFirst { it >= usual }.takeIf { it >= 0 } ?: times.lastIndex }
        TableTalk.Row.party -> { picks = (1..20).map { n -> Triple("$n", want.party == n) { talk.want = talk.want.copy(party = n) } }; start = (want.party - 1).coerceAtLeast(0) }
    }
    val at = rememberLazyListState((start - 1).coerceAtLeast(0))
    LazyRow(Modifier.padding(bottom = 12.dp).edgeToEdge(), at, contentPadding = PaddingValues(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        itemsIndexed(picks) { _, (title, on, tap) ->
            Box(Modifier.pressable(feel = Feel.Selection) { tap(); talk.editing = null }.clip(Capsule).background(if (on) Ember.ink else Ember.wash).defaultMinSize(52.dp, 44.dp).padding(horizontal = 16.dp).semantics { selected = on }, Alignment.Center) {
                Text(title, style = scaled(15f, FontWeight.Medium, 1.6f).copy(fontFeatureSettings = "tnum"), color = if (on) Theme.ground else Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            }
        }
    }
}
/** As wide as the page, out past the margins the words keep. */
private fun Modifier.edgeToEdge() = layout { m, c ->
    val out = Theme.margin.dp.roundToPx(); val p = m.measure(c.offset(horizontal = out * 2)); layout(p.width - out * 2, p.height) { p.place(-out, 0) }
}
/** Every half hour, today only what's left of it. One they said themselves ("7:15") is in there too. */
private fun times(talk: TableTalk): List<Int> {
    var l = ((if (talk.place.experience == Experience.Bar) 12 * 60 else 7 * 60)..(23 * 60 + 30) step 30).toList()
    talk.want.minutes?.let { if (it !in l) l = (l + it).sorted() }
    if (talk.want.day != talk.today) return l
    return l.filter { !TableWant(talk.today, it).isPast(Instant.now(), talk.zone) }.ifEmpty { l }
}

// MARK: To them

@Composable
private fun Send(talk: TableTalk) = Column(Modifier.fillMaxWidth().padding(top = 20.dp), Arrangement.spacedBy(12.dp)) {
    val ways = talk.routes; val first = ways.firstOrNull()
    if (talk.isLocked) {
        Small(L("You've had this month's free booking. Their number and website are on the spot's page."))
        EmberButton(L("Book with Chili Pro")) { talk.offering = true }
    } else {
        // What WhatsApp will open with, before it does.
        if (talk.step == TableTalk.Step.details && talk.isReady && first == TableTalk.Way.whatsapp) Text(talk.message, Modifier.fillMaxWidth().background(Ember.wash, corner(Corner.tile)).padding(16.dp), style = Typo.body, color = Ember.ink)
        if (first != null && !(talk.ways.walkIns && talk.ways.phone == null)) EmberButton(talk.words(first), enabled = talk.isReady) { talk.go(first) }
        if (talk.isReady && !talk.ways.walkIns) for (w in ways.drop(1)) Second(talk.words(w)) { talk.go(w) }
        // From the place's own page nobody has to say when first.
        if (!talk.isReady && !talk.counts && talk.step == TableTalk.Step.details && first != null) Second(if (first == TableTalk.Way.call) talk.words(first) else L("Skip this and open it")) { talk.go(first, asItIs = true) }
        if (talk.isReady && talk.footnote.isNotEmpty()) Small(talk.footnote)
        if (talk.isReady && talk.isFreeOne) Small(L("One booking a month is free."))
    }
}
@Composable
private fun Small(s: String) = Text(s, Modifier.fillMaxWidth(), style = Typo.secondary.copy(textAlign = TextAlign.Center), color = Ember.ink2)
@Composable
private fun Second(title: String, modifier: Modifier = Modifier, tap: () -> Unit) = QuietButton(title, modifier) { tap() }
@Composable
private fun Item(title: String, line: String, enabled: Boolean = true, tap: () -> Unit) =
    Row(Modifier.rowPress(enabled) { tap() }.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink); Text(line, style = Typo.secondary, color = Ember.ink2) }
        EmberChevron()
    }

/** The way back from their page, WhatsApp or a call, and Pro. Kept off the words themselves, which come and go. */
@Composable
fun TableHands(talk: TableTalk) {
    val owner = androidx.compose.ui.platform.LocalLifecycleOwner.current
    DisposableEffect(owner, talk) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_RESUME) talk.cameBack() }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    ProCover(talk.offering, { talk.offering = false }, ProFrom.ask, carriesOn = true)
}

/** On a place's page: the Book button, or the table they have there. */
@Composable
fun TableSheet(talk: TableTalk?, close: () -> Unit) = SheetFor(talk, { talk?.let { if (it.step == TableTalk.Step.details) Tables.left(it.place, it.want) }; close() }, Detent.Large) { t ->
    val leave = LocalDismiss.current
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).navigationBarsPadding().padding(bottom = 16.dp)) {
        Row(Modifier.fillMaxWidth().padding(bottom = 16.dp)) { CloseButton { leave() } }
        Text(t.title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
        for (l in t.lines) Text(l, Modifier.padding(top = 8.dp), style = Typo.body, color = Ember.ink2)
        TableDetails(t)
    }
    TableHands(t)
}

/** A place's page and booking a table there: what's behind its Book button, and "Your table". Free for everyone: only asking Chili to book counts. */
class PlaceTable internal constructor(private val place: Place) {
    internal var talk by mutableStateOf<TableTalk?>(null)
    private var ways: BookingWays? = null
    internal var item: ApplePlace? = null
    internal suspend fun look() { val w = BookingWays.of(place); ways = w; talk?.know(w) }
    fun open(mine: BookedTable? = null) {
        // What the page already looked up isn't looked up again.
        val kept = TableBooking.cached(place); val info = PlaceInfoStore.cached(place)
        val w = ways ?: BookingWays(kept?.link, kept?.whatsapp ?: BookingWays.typed(info), item?.phone?.ifEmpty { null } ?: info?.phone, item?.url?.ifEmpty { null } ?: info?.website, TableBooking.google(place, place.area.ifEmpty { place.city }),
            info?.tags?.get("reservation") == "no", info?.hours?.let { OpeningHours(it) }, CityClock.ready(place))
        if (mine != null) { talk = TableTalk(mine, w, false); return }
        // Their page was opened for this place and nobody has said how it went: that comes first.
        Tables.waiting(place)?.let { talk = TableTalk(it, w, false, TableTalk.Step.details).also { t -> t.ask() }; return }
        talk = TableTalk(place, Tables.begun(place), w, false)
    }
}
@Composable
fun rememberPlaceTable(place: Place, item: ApplePlace?): PlaceTable {
    val t = remember(place.id) { PlaceTable(place) }; t.item = item
    LaunchedEffect(place.id) { if (place.experience != Experience.Coffee) t.look() }
    // Book was tapped on a trip: this place's page opens its table by itself, once.
    LaunchedEffect(Tables.wanted) { if (Tables.wanted == place.id) { Tables.wanted = null; if (Tables.isOn) t.open() } }
    TableSheet(t.talk) { t.talk = null }
    return t
}
/** "Your table: Friday 1 January, 7 pm": tap to tell the others, change or cancel. */
@Composable
fun YourTableRow(place: Place, table: PlaceTable, modifier: Modifier = Modifier) {
    val t = Tables.at(place) ?: return
    Row(modifier.rowPress { table.open(t) }.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(L("Your table"), style = Typo.secondary, color = Ember.ink2); Text(TableTalk.whenIs(t), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink) }
        EmberChevron()
    }
}

/** The tables they've booked, soonest first. Each opens its place, where the table can be changed or cancelled. */
@Composable
fun ComingTables() {
    val soon = if (Tables.isOn) Tables.all.filter { it.ends > Instant.now() } else emptyList()
    if (soon.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(L("Your tables"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        for (t in soon.take(3)) TableRow(t)
    }
}
/** One booked table: its picture, when, and the name. */
@Composable
fun TableRow(t: BookedTable) {
    val pages = LocalPages.current
    Column(Modifier.rowPress { pages.push(Route.Place(t.place)) }.semantics(mergeDescendants = true) { }) {
        Row(Modifier.fillMaxWidth().heightIn(min = 76.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            PlaceThumb(t.place, Modifier.size(52.dp), side = 52.dp, cornerRadius = 12f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(TableTalk.whenIs(t), style = Typo.caption, color = Ember.ink2); Text(t.place.name, style = Typo.headline, color = Ember.ink) }
            EmberChevron()
        }
        Hairline(Modifier.padding(start = 68.dp))
    }
}
