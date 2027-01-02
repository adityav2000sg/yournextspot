package com.adityavaidya.chili.app.year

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
import com.adityavaidya.chili.app.spots.SpotsScope
import com.adityavaidya.chili.app.spots.VisitsOf
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import com.adityavaidya.chili.app.passport.*
import java.time.LocalDate
import java.time.format.TextStyle as MonthStyle

/* Your habits, year on year (YearHabits.swift): spend, areas, cuisines and favourites, by year and month. */

/** One stretch of time, counted: a year, or a month of it. */
class HabitSpan(val visits: Int, val newSpots: Int, val spend: Double, val areas: List<Count>, val cuisines: List<Count>, val favourites: List<Facts.Ranked>) {
    /** Areas: the city, and the visits there, for its map. */
    class Count(val name: String, val n: Int, val city: String = "", val visits: List<Visit> = emptyList())
}
private fun List<HabitSpan.Count>.of(name: String) = firstOrNull { it.name == name }?.n ?: 0

/** A year next to the one before it. This year is held against last year up to the same day, so it's a fair race. */
class HabitCompare(val year: Int, val now: HabitSpan, val before: HabitSpan, val months: List<Pair<Int, Int>>, val costs: PassportParts.Costs?) {
    /** Nothing the year before (up to the same day): there's nothing to hold this one against. */
    val alone: Boolean get() = months.all { it.second == 0 }
    companion object {
        fun years(visits: List<Visit>): List<Int> = visits.map { it.year }.toSet().sortedDescending()
        fun make(year: Int, month: Int?): HabitCompare {
            val costs = PassportParts.costs()?.takeIf { it.byVisit.isNotEmpty() }; val firsts = Store.firstVisits.map { it.id }.toSet()
            // This year so far: last year stops at the same day.
            val cut = java.time.ZonedDateTime.now().minusYears(1).toInstant(); val mine = Store.visits.filter { it.year == year }
            val theirs = Store.visits.filter { it.year == year - 1 && (year != Facts.thisYear || it.visitDate < cut) }
            fun span(all: List<Visit>): HabitSpan {
                val vs = all.filter { month == null || it.month == month }
                // The two lists are in the same order: one has the names as they're said, the other the city behind each.
                val byArea = vs.filter { it.place.areaName != null }.groupBy { it.place.cityKey to it.place.areaName!! }
                val areas = Facts.areaNames(vs).zip(Facts.areas(vs)) { a, b -> HabitSpan.Count(a.first, a.second, b.key.city, byArea[b.key.city to b.key.name] ?: emptyList()) }
                // The overall order, by the best verdict you gave it in that time. Solid isn't a favourite.
                return HabitSpan(vs.size, vs.count { it.id in firsts }, vs.sumOf { costs?.byVisit?.get(it.id) ?: 0.0 }, areas, Facts.cuisines(vs).map { HabitSpan.Count(loc(it.first), it.second) }, Store.rankedOverall(vs).filter { it.rating.raw >= Rating.GoBack.raw })
            }
            return HabitCompare(year, span(mine), span(theirs), Facts.months(mine).zip(Facts.months(theirs)), costs)
        }
    }
}

@Composable
fun YearHabitsView() {
    val visits = Store.visits; val ys = remember(visits) { HabitCompare.years(visits) }; val pages = LocalPages.current; val feel = rememberFeel()
    // Early January, or a gap: open on a year that has something in it.
    var year by remember { mutableIntStateOf(if (Facts.thisYear in ys || ys.isEmpty()) Facts.thisYear else ys.first()) }; var month by remember { mutableStateOf<Int?>(null) }; var offering by remember { mutableStateOf(false) }
    val costs = PassportParts.costs(); val d = remember(visits, year, month, costs) { HabitCompare.make(year, month) }; val last = "${year - 1}"
    fun under(c: HabitSpan.Count, before: List<HabitSpan.Count>) = listOfNotNull(if (c.city.isEmpty() || c.city == c.name || c.name.endsWith(c.city)) null else locCity(c.city), if (d.before.visits > 0) "$last: ${before.of(c.name)}" else null).joinToString(", ").ifEmpty { null }
    fun said(f: Facts.Ranked) = listOf(f.rating.word, L("%lld visits", f.visits)).joinToString(", ")
    ListPage("", spacing = 32.dp) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("$year", Modifier.semantics { heading() }, style = TypoStep.Hero.style, color = Ember.ink)
                    if (!d.alone) Text(if (year == Facts.thisYear) L("Compared with %@, both up to %@", last, Days.say(LocalDate.now(), "dMMMM")) else L("Compared with %@", last), style = Typo.body, color = Ember.ink2)
                }
                // Every year with something in it. One year needs no choosing.
                if (Pro.works && ys.size > 1) Row(Modifier.bleed(Theme.margin.dp).horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) { ys.forEach { y -> Chip("$y", selected = y == year) { month = null; year = y } } }
                // The visits it counts, for the year or the month picked.
                Numbers(d, last, if (d.now.visits == 0) null else ({ pages.push(VisitsOf(SpotsScope(year = d.year, month = month))) }))
            }
        }
        if (!Pro.works) {
            item { Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Text(L("More with Chili Pro"), style = TypoStep.Section.style, color = Ember.ink); Text(L("Your spending, areas, cuisines and favourites, for every year and month."), style = Typo.body, color = Ember.ink2) }
                EmberButton(L("See Chili Pro")) { offering = true }
            } }
            return@ListPage
        }
        item { Months(d, month, last) { feel(Feel.Selection); month = it } }
        if (d.now.visits == 0 && d.before.visits == 0) item { Text(L("Nothing logged in either year here."), style = Typo.body, color = Ember.ink2) }
        // Nothing this year: last year's, so the page still says what you used to do.
        val areas = d.now.areas.ifEmpty { d.before.areas }.take(5)
        if (areas.isNotEmpty()) item { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TitleLine(L("Areas")); val a = areas.first()
            // A tile opens the visits it counts. With none this year (last year's are shown), there's nothing to open.
            @Composable fun opens(c: HabitSpan.Count): Modifier = c.visits.firstOrNull()?.place?.areaName?.takeIf { d.now.areas.of(c.name) > 0 }?.let { n -> Modifier.pressable { pages.push(VisitsOf(SpotsScope(city = c.city, area = n, year = d.year, month = month))) } } ?: Modifier
            MapTile(a.visits.points, a.name, opens(a), line = under(a, d.before.areas)) { Text("${d.now.areas.of(a.name)}", style = TypoStep.Large.style.copy(fontFeatureSettings = "tnum"), color = Ember.paper) }
            if (areas.size > 1) Pairs(areas.drop(1)) { b, m -> MapTile(b.visits.points, b.name, m.then(opens(b)), listOfNotNull(L("%lld visits", d.now.areas.of(b.name)), if (d.before.visits > 0) "$last: ${d.before.areas.of(b.name)}" else null).joinToString(", "), TypoStep.Section, 112.dp, narrow = true) }
        } }
        val cuisines = d.now.cuisines.ifEmpty { d.before.cuisines }.take(5)
        if (cuisines.isNotEmpty()) item { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TitleLine(L("Cuisines")); val top = cuisines.maxOf { d.now.cuisines.of(it.name) }.coerceAtLeast(1)
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { cuisines.forEach { c ->
                val n = d.now.cuisines.of(c.name)
                Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                        Text(c.name, Modifier.weight(1f).alignByBaseline(), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                        under(c, d.before.cuisines)?.let { Text(it, Modifier.alignByBaseline(), style = Typo.subheadline.copy(fontFeatureSettings = "tnum"), color = Ember.ink2) }
                        Text("$n", Modifier.alignByBaseline(), style = Typo.body.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = Ember.ink)
                    }
                    BoxWithConstraints(Modifier.fillMaxWidth().height(8.dp).background(Ember.wash, Capsule)) { if (n > 0) Box(Modifier.width(max(8.dp, maxWidth * (n / top.toFloat()))).fillMaxHeight().background(Ember.yes, Capsule)) }
                }
            } }
        } }
        val f = d.now.favourites; val was = d.before.favourites
        if (f.isNotEmpty() || was.isNotEmpty()) item { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            TitleLine(L("Favourites"))
            f.firstOrNull()?.let { SpotTile(it.place, Modifier.padding(top = 8.dp).pressable { pages.push(Route.Place(it.place)) }, said(it), height = 224.dp) }
            f.drop(1).take(4).forEach { x -> Column(Modifier.rowPress { pages.push(Route.Place(x.place)) }) {
                Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                    PlaceThumb(x.place, Modifier.size(52.dp), side = 52.dp, cornerRadius = 14f)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(x.place.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); Text(said(x), style = Typo.subheadline, color = Ember.ink2) }
                    EmberChevron()
                }
                Hairline()
            } }
            if (was.isNotEmpty()) Text(L("In %@: %@.", last, Facts.andList(was.take(3).map { it.place.name })), Modifier.padding(top = 12.dp), style = Typo.subheadline, color = Ember.ink2)
        } }
    }
    FullCover(offering, { offering = false }) { val close = LocalDismiss.current; CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.other, carriesOn = true, close = close) } }
}

/** Every number at one size on one line: the biggest at which the longest of them still fits, else one above the other. */
@Composable
private fun Numbers(d: HabitCompare, last: String, visits: (() -> Unit)?) {
    class Fact(val title: String, val now: String, val before: String, val open: (() -> Unit)? = null)
    val facts = listOfNotNull(Fact(countLabel(L("%lld visits", d.now.visits)), "${d.now.visits}", "${d.before.visits}", visits), Fact(countLabel(L("%lld new spots", d.now.newSpots)), "${d.now.newSpots}", "${d.before.newSpots}"),
        d.costs?.takeIf { Pro.works }?.let { c -> Fact(if (c.approx) L("spent, about") else L("spent"), c.format(d.now.spend), c.format(d.before.spend)) })
    val m = rememberTextMeasurer(); val density = LocalDensity.current
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val each = with(density) { ((maxWidth - 16.dp * (facts.size - 1)) / facts.size).toPx() }; val styles = listOf(TypoStep.Large.style, TypoStep.Title.style, TypoStep.Section.style); val body = Typo.body; val small = Typo.subheadline
        val fits = styles.firstOrNull { s -> facts.all { f -> m.measure(f.now, s, softWrap = false).size.width <= each && m.measure(f.title, body, softWrap = false).size.width <= each && (d.alone || m.measure("$last: ${f.before}", small, softWrap = false).size.width <= each) } }
        @Composable fun one(f: Fact, s: TextStyle, mod: Modifier) = Column(mod.then(f.open?.let { o -> Modifier.pressable { o() } } ?: Modifier).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            Text(f.now, style = s, color = Ember.ink); Text(f.title, style = body, color = Ember.ink2); if (!d.alone) Text("$last: ${f.before}", style = small, color = Ember.ink2)
        }
        if (fits != null) Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) { facts.forEach { one(it, fits, Modifier.weight(1f)) } }
        else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { facts.forEach { one(it, styles[0], Modifier.fillMaxWidth()) } }
    }
}

/** Two bars a month, last year's quiet beside this one's. Tap one to narrow the page to it. */
@Composable
private fun Months(d: HabitCompare, month: Int?, last: String, set: (Int?) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    fun name(m: Int, s: MonthStyle) = java.time.Month.of(m).getDisplayName(s, Days.locale)
    val top = d.months.maxOf { maxOf(it.first, it.second) }.coerceAtLeast(1); val most = d.months.maxOf { it.first }
    // Three figures are nearly as wide as a month: every number steps down together.
    val size = if (most > 99) 13f else 15f; val tall = 160f; val grey = Ember.ink.copy(alpha = 0.3f)
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        TitleLine(month?.let { name(it, MonthStyle.FULL_STANDALONE) } ?: L("Visits by month"), modifier = Modifier.weight(1f)); if (month != null) TextLink(L("Whole year"), chevron = false) { set(null) }
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), Alignment.Bottom) {
        d.months.forEachIndexed { i, (now, before) ->
            val m = i + 1; val on by animateFloatAsState(if (month == null || month == m) 1f else 0.4f, Weight.fade(), label = "month"); val said = name(m, MonthStyle.FULL_STANDALONE); val value = if (d.alone) "$now" else "${d.year}: $now. $last: $before"
            Column(Modifier.weight(1f).heightIn(min = (tall + 56).dp).alpha(on).clickable(null, null) { set(if (month == m) null else m) }.clearAndSetSemantics { contentDescription = said; stateDescription = value; selected = month == m; role = Role.Button; onClick { set(if (month == m) null else m); true } }, Arrangement.spacedBy(8.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
                Text(if (now > 0) "$now" else " ", style = scaled(size, FontWeight.SemiBold, 1f).copy(fontFeatureSettings = "tnum"), color = Ember.ink, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Visible)
                Row(horizontalArrangement = Arrangement.spacedBy(if (d.alone) 0.dp else 4.dp), verticalAlignment = Alignment.Bottom) {
                    if (!d.alone) CountBar(before, top, tall, Modifier.weight(1f), grey, 4f)
                    CountBar(now, top, tall, Modifier.weight(1f), if (now == most || !d.alone) Ember.yes else quietBar, if (d.alone) 8f else 4f)
                }
                Text(name(m, MonthStyle.NARROW_STANDALONE), style = scaled(13f, if (month == m) FontWeight.Bold else FontWeight.Normal, 1.2f), color = if (month == m) Ember.ink else Ember.ink2)
            }
        }
    }
    if (!d.alone) Row(Modifier.clearAndSetSemantics {}, Arrangement.spacedBy(16.dp)) { listOf(Ember.yes to "${d.year}", grey to last).forEach { (c, t) -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(9.dp).background(c, CircleShape)); Text(t, style = Typo.footnote, color = Ember.ink2) } } }
}
