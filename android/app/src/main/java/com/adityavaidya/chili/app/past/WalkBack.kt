package com.adityavaidya.chili.app.past

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import androidx.compose.animation.*
import androidx.compose.foundation.lazy.*
import com.adityavaidya.chili.app.passport.SpotTile
import com.adityavaidya.chili.app.year.CalendarReader
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/*
 * Walking back through your past (CalendarInbox.swift): what the calendar found, one question at a time: the month, the day in it, what
 * the entry was called, and the place. Were you there comes first, and how it was only after a yes. The same place on several days is one
 * question with its days side by side. Nothing already known is asked again, and a place you said yes to and put off comes straight to the verdict.
 */

/** A place the calendar found, with every day it was found on, newest first. */
class CalendarFind(val place: Place, val bookings: List<CalendarWatch.Booking>) {
    val id: String get() = place.id
    val latest: CalendarWatch.Booking get() = bookings[0]
    companion object {
        fun all(b: List<CalendarWatch.Booking>): List<CalendarFind> { val now = Instant.now()
            return b.filter { it.date < now && !CalendarWatch.isLogged(it) }.groupBy { it.place.id }.values.map { l -> CalendarFind(l[0].place, l.sortedByDescending { it.date }) }.sortedByDescending { it.latest.date } }
    }
}

/** The id its row has in Waiting on you, so a yes said in either place is one yes. */
private val CalendarWatch.Booking.rateID: String get() = "rate|" + place.id + "|" + day.atStartOfDay(ZoneId.systemDefault()).toEpochSecond()

/** AppRouter.openCalendar, over everything. */
@Composable
fun WalkBackCover() = FullCover(AppRouter.openCalendar, { AppRouter.openCalendar = false }) { SheetPages { WalkBackView() } }

private object FindsList : Page
private sealed interface Answer { class Hid(val b: List<CalendarWatch.Booking>) : Answer; class Rated(val ids: List<String>, val hid: List<CalendarWatch.Booking>) : Answer }

/** The page's own state, kept while its list or a spot's page is over it. */
private class Walk {
    /** The question on the page. It stays until it's answered, even when an older find arrives. */
    var now by mutableStateOf<CalendarFind?>(null); var yes by mutableStateOf(false)
    /** Just said yes: "Rate it later" lands where that button was, so a second touch there mustn't skip the verdict. */
    var settling by mutableStateOf(false)
    /** Days of this place you say you weren't there. */
    var off by mutableStateOf(setOf<String>()); var picked by mutableStateOf<Rating?>(null)
    /** Put off this time: they come back the next time this is opened. */
    var later by mutableStateOf(setOf<String>()); var last by mutableStateOf<Answer?>(null); var days by mutableIntStateOf(0)
    /** The visits these answers made, newest answer first, to open once there's nothing left to ask. */
    var made by mutableStateOf(listOf<String>())
    val finds: List<CalendarFind> get() = CalendarFind.all(CalendarWatch.unlogged)
    val left: List<CalendarFind> get() = finds.filter { it.id !in later }
    fun show(f: CalendarFind) { now = f; off = emptySet(); picked = null; yes = f.bookings.size == 1 && f.latest.rateID in WaitingAnswers.confirmed }
    fun next() { val l = left; val f = l.firstOrNull { it.id != now?.id || picked == null } ?: l.firstOrNull(); if (f != null) show(f) else { now = null; picked = null } }
    // The change to `unlogged` brings the next one.
    fun no(f: CalendarFind) { last = Answer.Hid(f.bookings); f.bookings.forEach(CalendarWatch::hide) }
    fun putOff(f: CalendarFind) { later = later + f.id; next() }
    fun undo() {
        val l = last ?: return; last = null; var back: String? = null
        when (l) {
            is Answer.Hid -> { l.b.forEach(CalendarWatch::restore); back = l.b.firstOrNull()?.place?.id }
            is Answer.Rated -> {
                for (id in l.ids) Store.visits.firstOrNull { it.id == id }?.let { back = it.place.id; Store.deleteVisit(it) }
                l.hid.forEach(CalendarWatch::restore); days -= l.ids.size; made = made - l.ids.toSet(); CalendarWatch.reconcile()
            }
        }
        finds.firstOrNull { it.id == back }?.let(::show)
    }
}

@Composable
fun WalkBackView(made: List<String> = emptyList()) {
    val w = remember { Walk().also { it.made = made; it.days = made.size } }; val pages = LocalPages.current; val close = LocalDismiss.current; val c = LocalContext.current; val scope = rememberCoroutineScope(); val big = LocalDensity.current.fontScale >= 1.6f
    val asked = CalendarReader.asked; val access = remember(asked) { CalendarReader.access }; val refused = !AppConfig.demo && com.adityavaidya.chili.app.pro.FreeRules.calendar && access == CalendarReader.Access.no
    LaunchedEffect(Unit) {
        // Opened before Chili was ever allowed to look: this is where it asks.
        if (access == CalendarReader.Access.ask && !AppConfig.demo && com.adityavaidya.chili.app.pro.FreeRules.calendar) CalendarWatch.connect()
        w.next(); CalendarWatch.scan()
    }
    LaunchedEffect(pages.isEmpty) { if (pages.isEmpty) CalendarWatch.checking = null }
    // The first find while it's still reading, or this one answered from its own page.
    val unlogged = CalendarWatch.unlogged; LaunchedEffect(unlogged) { if (w.now == null || w.picked == null && w.finds.none { it.id == w.now?.id }) w.next() }
    LaunchedEffect(Store.visits.size) { CalendarWatch.sweep() }

    /** One tap saves every day that's still on. */
    fun rate(r: Rating) {
        val f = w.now ?: return; if (w.picked != null) return; w.picked = r; Haptics.verdictSaved(c)
        val (gone, there) = f.bookings.partition { it.id in w.off }
        scope.launch {
            delay(420)
            // Oldest first, so the latest one is what the place's own page leads with.
            val ids = there.reversed().map { CalendarWatch.quickRate(f.place, r, it.at).id }
            there.forEach(CalendarWatch::finished); gone.forEach(CalendarWatch::hide); w.days += there.size; w.made = ids + w.made; w.last = Answer.Rated(ids, gone); w.picked = null; w.next()
        }
    }
    val now = w.now
    BoxWithConstraints(Modifier.fillMaxSize().background(Theme.ground)) {
        val short = maxHeight < 700.dp || big
        Column(Modifier.fillMaxSize()) {
            Box(Modifier.statusBarsPadding()) { SheetBar(if (now == null) "" else L("%lld to go", w.left.size), { close?.invoke() }) {
                if (w.last != null) IconCircle("arrow.uturn.backward", L("Undo"), size = 44.dp) { w.undo() }
                if (!refused) { Spacer(Modifier.width(8.dp)); IconCircle("list.bullet", L("See them all"), size = 44.dp) { pages.push(FindsPage { f -> pages.pop(); w.show(f) }) } }
            } }
            Box(Modifier.weight(1f).fillMaxWidth()) {
                AnimatedContent(now?.id, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "question") { id ->
                    // The one going out keeps its own words.
                    val f = remember { w.now }.takeIf { id != null }?.let { if (it.id == now?.id) now else it }
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp)) {
                        if (f == null) Rest(refused, w) { close?.invoke() } else if (f.bookings.size > 1) Several(f, w, big, ::rate) else One(f, w, short, ::rate)
                    }
                }
            }
            if (now != null) Dock(now, w, big)
        }
    }
}

@Composable
private fun One(f: CalendarFind, w: Walk, short: Boolean, rate: (Rating) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val b = f.latest; val title = b.title?.trim().orEmpty()
    Text(Days.say(b.day, "LLLLyyyy").lineStart, Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
    // Once they say yes, the verdict has to be on the screen without scrolling: the month makes room for it.
    AnimatedVisibility(!(w.yes && short), enter = fadeIn(Weight.fade()) + expandVertically(Weight.settle()), exit = fadeOut(Weight.fade()) + shrinkVertically(Weight.settle())) { Box(Modifier.animateContentSize(Weight.settle())) { MonthPage(b.day, f.place.experience, short || w.yes) } }
    // The entry as it sits in the calendar: a coloured edge, its name, its day and time, and which calendar it's in.
    Row(Modifier.fillMaxWidth().background(f.place.experience.flat.copy(alpha = 0.13f), corner(12f)).heightIn(min = 44.dp).height(IntrinsicSize.Min).padding(8.dp).padding(end = 8.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.width(4.dp).fillMaxHeight().background(f.place.experience.flat, Capsule)); 
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            if (title.isNotEmpty()) Text(title, style = Typo.headline, color = Ember.ink)
            Text(DayText.text(b.at, if (android.text.format.DateFormat.is24HourFormat(LocalContext.current)) "EEEEdMMMMHmm" else "EEEEdMMMMhmma"), style = Typo.subheadline, color = Ember.ink2); Text(b.source, style = Typo.subheadline, color = Ember.ink2)
        }
    }
    if (short) AnimatedVisibility(w.yes, enter = fadeIn(Weight.fade())) { Verdict(L("How was it?"), w, Modifier.padding(bottom = 12.dp), rate) }
    Tile(f)
    if (!short) AnimatedVisibility(w.yes, enter = fadeIn(Weight.fade())) { Verdict(L("How was it?"), w, rate = rate) }
}

@Composable
private fun Tile(f: CalendarFind) { val pages = LocalPages.current
    // Logged from its own page instead: on this day, not today's.
    SpotTile(f.place, Modifier.pressable(shrink = false) { CalendarWatch.checking = f.latest; pages.push(Route.Place(f.place)) }, line = f.place.kindLine) }

@Composable
private fun Several(f: CalendarFind, w: Walk, big: Boolean, rate: (Rating) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
    val on = f.bookings.count { it.id !in w.off }
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(L("%lld times at %@?", f.bookings.size, f.place.name), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink); Text(L("Tap a day you weren't there."), style = Typo.body, color = Ember.ink2)
        CalendarWatch.sources(f.bookings)?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
    }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { val n = if (big) 2 else 3
        f.bookings.chunked(n).forEach { row -> Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            row.forEach { b -> val there = b.id !in w.off; DayTile(b.day, f.place.experience, Modifier.weight(1f).pressable(feel = Feel.Selection) { w.off = if (there) w.off + b.id else w.off - b.id }.semantics { selected = there }, big = true, on = there) }
            repeat(n - row.size) { Spacer(Modifier.weight(1f)) }
        } }
    }
    if (on > 0) Verdict(if (on == f.bookings.size) L("Yes to all %lld. How was it?", on) else L("Yes to %lld. How was it?", on), w, rate = rate)
    Tile(f)
}

@Composable
private fun Verdict(title: String, w: Walk, modifier: Modifier = Modifier, rate: (Rating) -> Unit) = Column(modifier.padding(top = 12.dp), Arrangement.spacedBy(16.dp)) { TitleLine(title); VerdictButtons(w.picked) { rate(it) } }

@Composable
private fun Dock(f: CalendarFind, w: Walk, big: Boolean) {
    val scope = rememberCoroutineScope(); val on = w.picked == null
    Box(Modifier.fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
        fun yes() { WaitingAnswers.confirm(f.bookings.map { it.rateID }); w.yes = true; w.settling = true; scope.launch { delay(700); w.settling = false } }
        if (f.bookings.size > 1) { if (f.bookings.all { it.id in w.off }) EmberButton(L("I wasn't there"), enabled = on) { w.no(f) } else QuietButton(L("Decide later"), Modifier.fillMaxWidth(), enabled = on) { w.putOff(f) } }
        else if (w.yes) QuietButton(L("Rate it later"), Modifier.fillMaxWidth(), enabled = on) { if (!w.settling) w.putOff(f) }
        else if (big) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { QuietButton(L("Not there"), Modifier.fillMaxWidth(), "xmark") { w.no(f) }; EmberButton(L("I was here"), icon = "checkmark") { yes() } }
        else Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { QuietButton(L("Not there"), Modifier.weight(1f), "xmark") { w.no(f) }; EmberButton(L("I was here"), Modifier.weight(1f), "checkmark") { yes() } }
    }
}

/** Nothing to ask. */
@Composable
private fun Rest(refused: Boolean, w: Walk, close: () -> Unit) { val c = LocalContext.current
    if (refused) Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(24.dp)) {
        Text(L("Allow calendar access in Settings to find past visits"), style = TypoStep.Title.style, color = Ember.ink)
        EmberButton(L("Open Settings")) { c.startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", c.packageName, null))) }
    } else if (CalendarWatch.scanning && CalendarWatch.searchesLeft > 0) CalendarReading()
    else Column(Modifier.padding(top = 48.dp), Arrangement.spacedBy(24.dp)) {
        Text(if (w.days > 0) L("%lld days added", w.days) else if (w.later.isEmpty()) L("All caught up") else L("You can finish this later"), style = TypoStep.Hero.style, color = Ember.ink)
        val added = w.made.mapNotNull { id -> Store.visits.firstOrNull { it.id == id } }
        if (added.isNotEmpty()) Column {
            Text(L("Open one to add photos, who came or what you had."), Modifier.padding(bottom = 12.dp), style = Typo.body, color = Ember.ink2)
            added.forEachIndexed { i, v -> if (i > 0) Hairline(); MadeRow(v) }
        }
        EmberButton(L("Done")) { close() }
    }
}

@Composable
private fun MadeRow(v: Visit) { val pages = LocalPages.current
    Row(Modifier.fillMaxWidth().rowPress { pages.push(com.adityavaidya.chili.app.log.VisitRoute(v.id)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(v.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 14f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(v.place.name, style = TypoStep.Group.style, color = Ember.ink); Text(v.visitDate.dayWords, style = Typo.subheadline, color = Ember.ink2) }
        EmberChevron()
    }
}

/** "Thursday 1 January", and "1 January 2026" once that could be taken for another year's. */
internal val Instant.dayWords: String get() {
    val near = DayText.day(this).year == LocalDate.now().year || java.time.Duration.between(this, Instant.now()).abs().toDays() < 180
    return if (near) DayText.full(this) else DayText.text(this, "dMMMMyyyy")
}

// MARK: - The calendar being read

/** Where it has got to: the month it's in, the year with the days it has read, the newest find, and how far there is to go. */
@Composable
fun CalendarReading() { val w = CalendarWatch
    val day = w.reading?.atZone(ZoneId.systemDefault())?.toLocalDate() ?: LocalDate.now()
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(Days.say(day, "LLLLyyyy").lineStart, Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink); Text(L("Reading your calendar"), style = Typo.body, color = Ember.ink2) }
        YearPage(day.year, w.unlogged.map { LitDay(it.day, it.place.experience) }, readTo = day)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            AnimatedContent(w.found, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, contentKey = { it?.id }, label = "found") { f ->
                if (f != null) Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { DayLeaf(f.day)
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(f.place.name, style = TypoStep.Group.style, color = Ember.ink); Text(L("Found just now"), style = Typo.subheadline, color = Ember.ink2) } }
            }
            ReadBar(w.entriesRead, w.entries)
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                Text(L("%lld of %lld events", w.entriesRead, w.entries), Modifier.weight(1f).alignByBaseline(), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = Ember.ink)
                if (w.minutesLeft > 0) Text(L("About %lld min left", w.minutesLeft), Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2)
            }
        }
    }
}
@Composable
private fun ReadBar(n: Int, of: Int) { val part by animateFloatAsState(n.coerceAtMost(of) / of.coerceAtLeast(1).toFloat(), Weight.fade(), label = "read")
    Box(Modifier.fillMaxWidth().height(8.dp).background(Ember.wash, Capsule)) { Box(Modifier.fillMaxWidth(part).fillMaxHeight().background(Ember.ember, Capsule)) } }

// MARK: - All of them

class FindsPage(val open: (CalendarFind) -> Unit) : Page

/** Every find still to answer, by year, with a no and a yes on each. A yes goes to its question for the verdict. */
@Composable
fun PastFindsList(open: (CalendarFind) -> Unit) {
    val all = CalendarFind.all(CalendarWatch.unlogged); val years = all.groupBy { it.latest.day.year }; var rest by remember { mutableStateOf(false) }
    ListPage("") {
        item { Text(if (all.isEmpty()) L("All caught up") else L("%lld places to check", all.size), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
            CalendarWatch.sources(all.flatMap { it.bookings })?.let { Text(it, Modifier.padding(top = 8.dp), style = Typo.subheadline, color = Ember.ink2) } }
        years.keys.sortedDescending().forEach { y -> val l = years.getValue(y)
            item(y) { TitleLine("$y", modifier = Modifier.padding(top = 32.dp, bottom = 4.dp)) }
            items(l, { it.id }) { f -> Lined(below = f.id != l.last().id, modifier = Modifier.animateItem()) { FindRow(f, open) } }
        }
        item("rest") { Box(Modifier.padding(top = 32.dp).rowPress { rest = true }) { PlainRowLabel(L("Logged and hidden"), L("Search them, or bring one back")) } }
    }
    Sheet(rest, { rest = false }) { CalendarFindsView() }
}

@Composable
private fun FindRow(f: CalendarFind, open: (CalendarFind) -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    val t = f.latest.title?.trim().orEmpty()
    val under = if (f.bookings.size > 1) L("%lld times, also %@", f.bookings.size, f.bookings.drop(1).take(2).joinToString(", ") { Days.say(it.day, "MMMyyyy") }) else t.takeIf { it.isNotEmpty() && !it.equals(f.place.name, true) }
    Row(Modifier.weight(1f).pressable(shrink = false) { open(f) }.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { DayLeaf(f.latest.day)
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(f.place.name, style = Typo.headline, color = Ember.ink); if (under != null) Text(under, style = Typo.subheadline, color = Ember.ink2) } }
    YesNoButton(false, L("I wasn't there")) { f.bookings.forEach(CalendarWatch::hide) }
    YesNoButton(true, L("I was there")) { if (f.bookings.size == 1) WaitingAnswers.confirm(f.bookings.map { it.rateID }); open(f) }
}

/** Everything the calendar found: to log, logged, and the ones you hid (with Restore), all searchable, so a booking you only remember months later is still one search away. */
@Composable
fun ColumnScope.CalendarFindsView() {
    var q by remember { mutableStateOf("") }; val close = LocalDismiss.current; val w = CalendarWatch
    fun match(l: List<CalendarWatch.Booking>): List<CalendarWatch.Booking> { val s = q.trim(); return if (s.isEmpty()) l else l.filter { b -> listOf(b.place.name, b.place.area, b.place.city, b.title ?: "", Days.say(b.day, "dMMMMyyyy")).any { it.contains(s, true) } } }
    LaunchedEffect(Unit) { w.scan() }
    LaunchedEffect(Store.visits.size) { w.sweep() }
    SheetBar(L("From your calendar"), close)
    SearchField(q, { q = it }, L("Search places, dates, event names"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
    val todo = match(w.unlogged); val done = match(w.logged); val hid = match(w.hidden)
    @Composable fun day(b: CalendarWatch.Booking, modifier: Modifier) = Column(modifier, Arrangement.spacedBy(4.dp)) { Text(b.place.name, style = Typo.body, color = Ember.ink); Text(Days.say(b.day, "dMMMyyyy"), style = Typo.secondary, color = Ember.ink2) }
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 32.dp), Arrangement.spacedBy(24.dp)) {
        EmberSection(L("To log"), rows = if (todo.isEmpty()) listOf({ Text(if (q.isNotBlank()) L("No match to log.") else if (w.scanning) L("Looking through your calendar…") else L("Nothing left to log."), Modifier.padding(vertical = 16.dp), style = Typo.secondary, color = Ember.ink2) }) else todo.map { b -> { BookingRow(b) } })
        if (done.isNotEmpty()) EmberSection(L("Logged"), L("Delete one of these visits and its booking comes back to log."), done.map { b -> { Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Icon(sf("checkmark.circle.fill"), null, Modifier.size(22.dp), tint = Ember.mark); day(b, Modifier.weight(1f)) } } })
        if (hid.isNotEmpty()) EmberSection(L("Hidden"), rows = hid.map { b -> { Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { day(b, Modifier.weight(1f)); TextLink(L("Restore"), chevron = false) { w.restore(b) } } } })
        if (com.adityavaidya.chili.app.pro.FreeRules.calendar) EmberSection(L("Look back"), w.rangeLine + " " + L("It keeps events whose Location (or a title like \"Dinner at Burnt Ends\") is a restaurant, café or bar on Apple Maps. Nothing leaves your phone. It skips cancelled events, invites you declined, birthdays and video calls. Apple Maps allows about 45 searches a minute, so a big calendar takes a few minutes; it keeps going while Chili is open."),
            listOfNotNull({ LookBackPicker() }, if (w.scanning && w.total > 0) ({ Column(Modifier.padding(vertical = 12.dp), Arrangement.spacedBy(8.dp)) { ReadBar(w.checked, w.total)
                Text(L("Checked %lld of %lld events", w.checked, w.total) + (if (w.minutesLeft > 0) ", " + L("about %lld min left", w.minutesLeft) else ""), style = Typo.caption, color = Ember.ink2) } }) else null))
    }
}

@Composable
private fun BookingRow(b: CalendarWatch.Booking) {
    val under = listOfNotNull(Days.say(b.day, "EEEdMMMyyyy"), b.title?.trim()?.takeIf { it.isNotEmpty() }).joinToString(", "); val big = LocalDensity.current.fontScale >= 1.6f
    fun log() { CalendarWatch.checking = b; com.adityavaidya.chili.app.log.LogDoors.open(com.adityavaidya.chili.app.log.QuickLogStart(b.place, b.at)) }
    @Composable fun words(m: Modifier) = Column(m, Arrangement.spacedBy(4.dp)) { Text(b.place.name, style = Typo.headline, color = Ember.ink); Text(under, style = Typo.secondary, color = Ember.ink2) }
    @Composable fun no() = IconCircle("xmark", L("Not a visit"), size = 32.dp) { CalendarWatch.hide(b) }
    // Large text: the name keeps the whole width, and Log it sits under it.
    if (big) Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { words(Modifier.weight(1f)); no() }; EmberButton(L("Log it"), height = 44.dp) { log() } }
    else Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { PlaceThumb(b.place, Modifier.size(48.dp), side = 48.dp, cornerRadius = 12f); words(Modifier.weight(1f)); EmberButton(L("Log it"), height = 44.dp, wide = false) { log() }; no() }
}
