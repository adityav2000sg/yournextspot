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
import com.adityavaidya.chili.app.passport.bleed
import com.adityavaidya.chili.app.profile.ProfileParts
import com.adityavaidya.chili.app.year.CalendarReader
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.ZoneId

/*
 * Your past (YourPast.swift): where you ate and drank before Chili, from your own calendar and the lists you bring in. Whatever has been
 * found stays, and adding a place by hand is free however old it is. It never says how many it might find: it doesn't know until it has looked.
 */

/** `--ez walk true` with the finds: straight into the questions. */
var walkTest = false

@Composable
fun YourPastView() {
    val w = CalendarWatch; val pages = LocalPages.current; val asked = CalendarReader.asked; val access = remember(asked) { CalendarReader.access }
    /** Null until a year is picked: the newest one with a day in it. */
    var picked by remember { mutableStateOf<Int?>(null) }; var importing by remember { mutableStateOf(false) }; var photos by remember { mutableStateOf(false) }; var ask by remember { mutableStateOf<ProAsk?>(null) }; var calendarAsked by remember { mutableStateOf(false) }
    /** The whole calendar has been asked for. */
    val far = w.ranges.last().first; val allTheWay = FreeRules.open && w.monthsBack >= far; val allowed = FreeRules.calendar && (access == CalendarReader.Access.yes || AppConfig.demo); val reading = w.scanning && w.searchesLeft > 0
    // Every day you went somewhere: the visits on your map and what the calendar found.
    val visits = Store.visits; val finds = CalendarFind.all(w.unlogged); val zone = ZoneId.systemDefault()
    val lit = remember(visits, w.unlogged) { (visits.map { LitDay(it.visitDate.atZone(zone).toLocalDate(), it.place.experience) } + finds.flatMap { f -> f.bookings.map { LitDay(it.day, it.place.experience) } }).distinct() }
    val now = LocalDate.now().year; val years = (lit.map { it.day.year } + now).distinct().sortedDescending(); val year = picked ?: years.firstOrNull { y -> lit.any { it.day.year == y } } ?: now
    fun open(d: LitDay) { if (w.unlogged.any { it.day == d.day }) AppRouter.openCalendar = true else visits.firstOrNull { it.visitDate.atZone(zone).toLocalDate() == d.day }?.let { pages.push(Route.Place(it.place)) } }
    LaunchedEffect(Unit) { w.scan() }
    LaunchedEffect(Unit) { if (walkTest) { walkTest = false; delay(600); AppRouter.openCalendar = true } }

    ListPage("", spacing = 32.dp) {
        item("year") { AnimatedContent(reading, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "reading") { r ->
            if (r) CalendarReading() else Column(verticalArrangement = Arrangement.spacedBy(24.dp)) { val mine = lit.filter { it.day.year == year }
                Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text(L("Your past"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Row(Modifier.bleed(Theme.margin.dp).horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) { years.forEach { y -> Chip("$y", selected = y == year, inset = 16.dp) { picked = y } } }
                        val n = mine.map { it.day }.toSet().size; Text(if (n == 0) L("No visits this year") else L("Visits on %lld days", n), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { YearPage(year, lit, tap = ::open); val on = Experience.entries.filter { e -> mine.any { it.kind == e } }; if (on.isNotEmpty()) YearKey(on) }
            }
        } }
        if (finds.isNotEmpty() || !allowed) item("lead") { Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            finds.firstOrNull()?.let { Lead(finds.size, it) }
            // The calendar leads until it has been allowed.
            if (!allowed) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                    Text(L("Chili can find past visits in your calendar. It's read on this phone and stays here."), Modifier.weight(1f), style = Typo.body, color = Ember.ink2)
                    if (!FreeRules.calendar) ProPill()
                }
                EmberButton(L("Look in your calendar")) { if (FreeRules.calendar) AppRouter.openCalendar = true else { calendarAsked = true; ask = ProAsk.calendar(trip = false, other = L("Add a place by hand")) } }
            }
        } }
        item("ways") { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            TitleLine(L("Other ways to add visits"))
            val rows = buildList<Way> {
                if (allowed && !allTheWay) add(Way("clock.arrow.circlepath", L("Look further back"), L("Up to five years of your calendar"), !FreeRules.open) { if (FreeRules.open) w.monthsBack = far else { calendarAsked = false; ask = ProAsk.past(null) } })
                if (WaitingInbox.imports().isNotEmpty()) add(Way("checkmark.circle", L("Rate the places you brought in"), L("One tap each")) { WaitingInbox.openImports() })
                if (ProfileParts.importLists != null) add(Way("map", L("Bring in a list"), L("From Notes, Google Maps or Apple Maps")) { importing = true })
                if (PastFinds.on) add(Way("camera", L("Start from your photos"), L("Pick a few and say where they were")) { photos = true })
                add(Way("plus", L("Add a place by hand"), L("Choose any date")) { AppRouter.openSearch = true })
            }
            Column { rows.forEachIndexed { i, r -> Lined(below = i < rows.lastIndex) { Row(Modifier.fillMaxWidth().rowPress { r.go() }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { IconTile(r.icon, glyph = 20.dp); Box(Modifier.weight(1f).words()) { PlainRowLabel(r.title, r.sub, if (r.pro) ({ ProPill() }) else null) } } } } }
        } }
    }
    // The last ask was about connecting the calendar, not about going further back.
    ProAsking(ask, { ask = null }, other = { calendarAsked = false; AppRouter.openSearch = true }) { if (calendarAsked) { calendarAsked = false; AppRouter.openCalendar = true } else w.monthsBack = far }
    Sheet(importing, { importing = false }) { ProfileParts.importLists?.invoke() }
    Sheet(photos, { photos = false }) { PastPhotosView() }
}
private class Way(val icon: String, val title: String, val sub: String, val pro: Boolean = false, val go: () -> Unit)

/** What there is to do here, in the colour of the first one. */
@Composable
private fun Lead(n: Int, f: CalendarFind) = Box(Modifier.fillMaxWidth().pressable { AppRouter.openCalendar = true }.clip(corner(Corner.card)).semantics(mergeDescendants = true) {}) {
    KindLight(f.place.experience, Modifier.matchParentSize())
    Row(Modifier.fillMaxWidth().heightIn(min = 128.dp).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.Bottom) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(L("%lld places to check", n), style = TypoStep.Title.style, color = Ember.paper); Text(L("Next: %@", f.place.name), style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.88f)) }
        Box(Modifier.size(44.dp).background(Ember.paper, CircleShape), Alignment.Center) { Icon(sf("chevron.right"), null, Modifier.size(20.dp), tint = Theme.inkOnLight) }
    }
}

/** How far back the calendar is read. Past a year is Pro for someone new. */
@Composable
fun LookBackPicker() {
    var ask by remember { mutableStateOf<ProAsk?>(null) }; var wanted by remember { mutableIntStateOf(12) }; val w = CalendarWatch; val on = FreeRules.monthsBack(w.monthsBack)
    TapMenu(w.ranges.map { (m, l) -> MenuItem(l, checked = m == on) { if (FreeRules.monthsBack(m) == m) w.monthsBack = m else { wanted = m; ask = ProAsk.past(null) } } }, L("Look back"), Modifier.fillMaxWidth()) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Text(L("Look back"), Modifier.weight(1f), style = Typo.body, color = Ember.ink); Text(w.ranges.firstOrNull { it.first == on }?.second ?: L("1 year"), style = Typo.body, color = Ember.link); Icon(sf("chevron.up.chevron.down"), null, Modifier.size(16.dp), tint = Ember.link)
        }
    }
    ProAsking(ask, { ask = null }) { w.monthsBack = wanted }
}

/** Pictures: finds made up from the demo's own places, one of them on three days. */
object PastDemo {
    fun finds(): List<CalendarWatch.Booking> {
        val spots = (Store.wantToGo + Store.visits.map { it.place }).distinctBy { it.id }.take(6)
        return listOf(Triple(40, 0, "Lunch with Sam"), Triple(75, 1, "Catch up"), Triple(120, 1, ""), Triple(200, 1, "Coffee"), Triple(160, 2, "Dinner with the team"), Triple(240, 3, "Birthday"), Triple(300, 4, "Drinks")).mapIndexedNotNull { i, (ago, n, t) ->
            spots.getOrNull(n)?.let { CalendarWatch.Booking("demo-past-$i", it, LocalDate.now().minusDays(ago.toLong()).atTime(13, 0).atZone(ZoneId.systemDefault()).toInstant(), t, calendar = if (i % 3 == 2) "Work (Google)" else "Personal (iCloud)") } }
    }
}
