package com.adityavaidya.chili.app.money

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.app.friends.*
import com.adityavaidya.chili.app.friends.EmberTitle
import com.adityavaidya.chili.app.outings.FirstThatFits
import java.time.*
import com.adityavaidya.chili.core.Period
import java.time.format.TextStyle as Named
import java.util.Locale

/* What you spent in a week, a month, a year or dates of your own (MoneyView.swift), and the cards that lead there (MoneyAndTwin.swift). */

data object MoneyPage : Page
/** Trips Chili made for you, not called off: their name and dates. Filled in by the trips side. */
object MoneyTrips { var all: () -> List<Triple<String, LocalDate, LocalDate>> = { emptyList() } }

/** A period and its days, in words. */
object PeriodWords {
    /** "4 Nov", or "4 – 11 Nov" in the phone's language. */
    fun range(p: Period): String {
        if (p.first == p.last) return DayText.text(p.first, "dMMM")
        fun noon(d: LocalDate) = d.atTime(12, 0).toInstant(ZoneOffset.UTC).toEpochMilli()
        val f = android.icu.text.DateIntervalFormat.getInstance("dMMM", DayText.locale); f.timeZone = android.icu.util.TimeZone.getTimeZone("UTC")
        return f.format(android.icu.util.DateInterval(noon(p.first), noon(p.last)))
    }
    fun month(d: LocalDate): String = d.month.getDisplayName(Named.FULL_STANDALONE, DayText.locale)
    fun day(d: LocalDate): String = DayText.text(d, "EEEEdMMMM")
    private fun last(p: Period, today: LocalDate) = p == Period.week(today).stepped(-1)
    fun title(p: Period, today: LocalDate): String = when (p.by) { Period.By.Week -> if (p.holds(today)) L("This week") else if (last(p, today)) L("Last week") else range(p); Period.By.Month -> month(p.first); Period.By.Year -> "${p.first.year}"; Period.By.Dates -> range(p) }
    fun line(p: Period, today: LocalDate): String = when (p.by) {
        Period.By.Week -> if (p.holds(today) || last(p, today)) range(p) else "${p.last.year}"
        Period.By.Month -> if (p.holds(today)) L("This month") else "${p.first.year}"
        Period.By.Year -> if (p.holds(today)) L("So far") else L("The whole year")
        Period.By.Dates -> L("%lld days", p.count)
    }
    /** Under a bar. */
    fun short(x: Period.Part, p: Period): String { val a = x.days.first; val b = x.days.last; return when (x.size) {
        Period.Size.Day -> if (p.count <= 7) a.dayOfWeek.getDisplayName(Named.SHORT_STANDALONE, DayText.locale) else "${a.dayOfMonth}"
        Period.Size.Week -> if (p.count > 31 || a == b) "${a.dayOfMonth}" else "${a.dayOfMonth}–${b.dayOfMonth}"
        Period.Size.Month -> letter(a.month)
    } }
    fun letter(m: Month): String = m.getDisplayName(Named.NARROW_STANDALONE, DayText.locale)
    /** The same bar said in full. */
    fun full(x: Period.Part, p: Period): String = when (x.size) {
        Period.Size.Day -> if (p.count <= 7) x.days.first.dayOfWeek.getDisplayName(Named.FULL_STANDALONE, DayText.locale) else range(x.days)
        Period.Size.Week -> range(x.days)
        Period.Size.Month -> if (x.days.by == Period.By.Month) month(x.days.first) else range(x.days)
    }
    fun name(by: Period.By): String = when (by) { Period.By.Week -> L("period.week"); Period.By.Month -> L("period.month"); Period.By.Year -> L("period.year"); Period.By.Dates -> L("period.dates") }
}

/** One spot's visits added up. A brand's outlets are one spot, as everywhere in Chili. */
private class SpotSum(val place: Place, val n: Int, val sum: Double) { val each get() = sum / n; val name get() = place.name + place.id }
private fun perSpot(all: List<MoneyData.Spend>) = all.groupBy { Outlet.key(it.visit.place) }.values.map { l -> SpotSum(l.first().visit.place, l.size, l.sumOf { it.value }) }

@Composable
fun MoneyView() {
    val prefs = LocalContext.current.getSharedPreferences("chili.defaults", 0); val today = LocalDate.now(); val c = LocalContext.current; val pages = LocalPages.current
    /** Null is All (when rates are in), otherwise a currency code. */
    var currency by rememberSaveable { mutableStateOf<String?>(null) }; var choosingHome by remember { mutableStateOf(false) }; var choosingDates by remember { mutableStateOf(false) }; var allCountries by remember { mutableStateOf(false) }
    // The one you used last, so it opens the way you left it. Your own dates start again as a month.
    var p by remember { mutableStateOf(Period.of((Period.By.of(prefs.getString("money.by", null)) ?: Period.By.Month).let { if (it == Period.By.Dates) Period.By.Month else it }, today)) }
    /** A bar you tapped: the list under it narrows to those days. */
    var bar by remember { mutableStateOf<String?>(null) }
    fun show(n: Period) { p = n; bar = null; if (n.by != Period.By.Dates) prefs.edit().putString("money.by", n.by.raw).apply() }
    LaunchedEffect(Unit) { FXRates.load() }
    val d = remember(Store.visits, FXRates.table, MoneyData.homePick) { MoneyData.make() }; val all = remember(d) { d.converted }; val showAll = all != null && currency == null
    val cur = d.pots.firstOrNull { it.code == currency } ?: if (all == null) d.pots.firstOrNull() else null
    val pot = if (showAll) MoneyData.Pot(d.home, all!!) else cur; val first = pot?.spends?.minOfOrNull { it.visit.ownDay }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(L("Money")) {
            TapMenu(buildList {
                if (d.pots.size > 1) { if (all != null) add(MenuItem(L("All (%@)", Currency.symbol(d.home)), checked = showAll) { currency = null; bar = null })
                    d.pots.forEach { x -> add(MenuItem(x.code.ifEmpty { L("No currency") }, checked = !showAll && cur?.code == x.code) { currency = x.code; bar = null }) } }
                add(MenuItem(L("Show totals in"), "arrow.left.arrow.right") { choosingHome = true })
            }, L("Currency")) { Row(Modifier.heightIn(min = 44.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                Text(if (showAll || cur == null) Currency.symbol(d.home) else if (cur.code.isEmpty()) "–" else cur.symbol, style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.link); Icon(sf("chevron.down"), null, Modifier.size(15.dp), tint = Ember.link)
            } }
        }
        // The tab bar floats over this page: the last lines end above it.
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 32.dp + 84.dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp)) {
            // Four in one row, the same width. Where the words are longer they run on sideways, and none is cut.
            @Composable fun pill(by: Period.By, m: Modifier, wide: Boolean) { val on = p.by == by
                Box(m.pressable(feel = Feel.Selection) { if (by == Period.By.Dates) choosingDates = true else if (!on) show(Period.of(by, minOf(p.last, today))) }.heightIn(min = 44.dp).background(if (on) Ember.selectedFill else Ember.wash, Capsule).padding(horizontal = if (wide) 8.dp else 16.dp).semantics { selected = on }, Alignment.Center) {
                    Text(PeriodWords.name(by), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (on) Ember.selectedText else Ember.ink, maxLines = 1, softWrap = false) } }
            FirstThatFits(Modifier.fillMaxWidth(), { EqualRow(8.dp) { Period.By.entries.forEach { pill(it, Modifier, true) } } }, { Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) { Period.By.entries.forEach { pill(it, Modifier, false) } } })
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val own = p.by == Period.By.Dates
                if (!own) StepArrow("chevron.left", L("Earlier"), first == null || first >= p.first) { show(p.stepped(-1)) }
                Column(Modifier.weight(1f).heightIn(min = 44.dp).then(if (own) Modifier.clickable(rememberPress(), null) { choosingDates = true } else Modifier).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
                    Text(PeriodWords.title(p, today), style = TypoStep.Group.style.copy(textAlign = TextAlign.Center), color = Ember.ink); Text(PeriodWords.line(p, today), style = Typo.subheadline.copy(textAlign = TextAlign.Center), color = Ember.ink2)
                }
                if (!own) StepArrow("chevron.right", L("Later"), p.last >= today) { show(p.stepped(1)) }
            }
            if (pot != null) {
                val mine = pot.spends.filter { p.holds(it.visit.ownDay) }; val approx = showAll && d.pots.any { x -> x.code != d.home && x.code.isNotEmpty() && x.spends.any { p.holds(it.visit.ownDay) } }
                Total(pot, mine, p, today, approx, bar) { x -> if (x.days.by == Period.By.Month) show(x.days) else bar = if (bar == x.id) null else x.id }
                if (mine.isEmpty()) {
                    val days = pot.spends.map { it.visit.ownDay }; (days.filter { it < p.first }.maxOrNull() ?: days.filter { it <= today }.maxOrNull())?.let { l -> QuietButton(L("Go to the last one")) { show(Period.of(if (p.by == Period.By.Dates) Period.By.Month else p.by, l)) } }
                } else {
                    @Composable fun row(place: Place, line: String?, much: String, last: Boolean, visit: Visit? = null) = Lined(below = !last) { Row(Modifier.fillMaxWidth().rowPress { if (visit != null) com.adityavaidya.chili.app.log.VisitDoors.open(visit) else pages.push(Route.Place(place)) }.heightIn(min = 60.dp).padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(place.name, style = Typo.body, color = Ember.ink); if (line != null) Text(line, style = Typo.subheadline, color = Ember.ink2) }
                        Text(much, style = Typo.headline, color = Ember.ink, maxLines = 1, softWrap = false)
                        EmberChevron()
                    } }
                    // A handful: each visit. More than that: the spots that took the most.
                    val part = p.parts.firstOrNull { it.id == bar }; val here = if (part == null) mine else mine.filter { part.days.holds(it.visit.ownDay) }
                    if (here.size <= 8) { val rows = here.sortedWith { a, b -> Facts.newestFirst.compare(a.visit, b.visit) }
                        Section(part?.let { PeriodWords.full(it, p) } ?: L("Every visit")) { rows.forEachIndexed { i, s -> key(s.visit.id) { row(s.visit.place, PeriodWords.day(s.visit.ownDay), Money.paid(pot.symbol, s.value), i == rows.size - 1, s.visit) } } }
                    } else { val rows = perSpot(here).sortedWith(compareByDescending<SpotSum> { it.sum }.thenBy { it.name }).take(5)
                        Section(part?.let { PeriodWords.full(it, p) } ?: L("Where it went")) { rows.forEachIndexed { i, s -> key(s.place.id) { row(s.place, L("%lld visits", s.n), Money.format(pot.symbol, s.sum), i == rows.size - 1) } } }
                    }
                    Section(L("Average a visit")) { Row(Modifier.fillMaxWidth().padding(top = 12.dp), Arrangement.spacedBy(8.dp)) { Experience.entries.forEach { e ->
                        val s = mine.filter { it.visit.place.experience == e }
                        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                            FitText(if (s.isEmpty()) "–" else Money.format(pot.symbol, s.sumOf { it.value } / s.size), TypoStep.Section.style, color = if (s.isEmpty()) Ember.ink2 else Ember.ink, minScale = 0.55f)
                            Text(e.title, style = Typo.subheadline.copy(textAlign = TextAlign.Center), color = Ember.ink2)
                        }
                    } } }
                    if (showAll) Countries(d, p, allCountries) { allCountries = !allCountries }
                    // Averaged, so three cheap coffees don't count against one big dinner. One spot isn't a comparison.
                    val best = perSpot(mine).filter { Store.verdictOrNever(it.place) == Rating.Obsessed }.sortedWith(compareBy<SpotSum> { it.each }.thenBy { it.name }).take(3)
                    if (best.size > 1) Section(L("Best value")) { Text(L("The cheapest place you rated Obsessed."), Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink2); best.forEachIndexed { i, r -> key(r.place.id) { row(r.place, null, Money.format(pot.symbol, r.each), i == best.size - 1) } } }
                }
                val t = FXRates.table; val credit = t?.credit
                if (showAll && credit != null) Text(t.updatedAt?.let { L("%@, updated %@", credit, DayText.text(it, "dMMM")) } ?: credit, Modifier.padding(top = 16.dp).then(t.creditUrl?.let { u -> Modifier.clickable(rememberPress(), null) { Leave.web(c, u) } } ?: Modifier), style = Typo.footnote, color = Ember.ink2)
            }
        }
    }
    CurrencyPicker(choosingHome, { choosingHome = false }, d.home, null) { MoneyData.pickHome(it) }
    val days = d.pots.flatMap { it.spends }.map { it.visit.ownDay }
    val trips = MoneyTrips.all().filter { it.second <= today }.sortedByDescending { it.second }.map { it.first to Period.dates(it.second, minOf(it.third, today)) }.filter { t -> days.any { t.second.holds(it) } }.take(3)
    Sheet(choosingDates, { choosingDates = false }, Detent.Snug) { DatesSheet(today, p, trips, days.minOrNull()?.let { Period.dates(minOf(it, today), today) }) { show(it) } }
}

/** `HStack` of equal widths, as wide as there is. Too narrow for the longest word: FirstThatFits takes the next one. */
@Composable
private fun EqualRow(gap: Dp, content: @Composable () -> Unit) = androidx.compose.ui.layout.Layout(content) { ms, c ->
    val g = gap.roundToPx(); val need = ms.maxOf { it.maxIntrinsicWidth(0) }; val w = if (c.hasBoundedWidth) maxOf(need, (c.maxWidth - g * (ms.size - 1)) / ms.size) else need; val ps = ms.map { it.measure(Constraints.fixedWidth(w)) }
    layout(w * ms.size + g * (ms.size - 1), ps.maxOf { it.height }) { ps.forEachIndexed { i, q -> q.placeRelative(i * (w + g), 0) } }
}
@Composable
private fun StepArrow(icon: String, label: String, off: Boolean, go: () -> Unit) = Box(Modifier.pressable(!off, Feel.Light) { go() }.size(44.dp).alpha(if (off) 0.25f else 1f).semantics { contentDescription = label }, Alignment.Center) { Icon(sf(icon), null, Modifier.size(22.dp), tint = Ember.ink) }
@Composable
private fun Section(title: String, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 16.dp)) { EmberTitle(title); content() }

/** The total and its bars. */
@Composable
private fun Total(pot: MoneyData.Pot, mine: List<MoneyData.Spend>, p: Period, today: LocalDate, approx: Boolean, bar: String?, tap: (Period.Part) -> Unit) {
    val sum = mine.sumOf { it.value }; val pre = if (approx) "≈ " else ""; val parts = p.parts.map { x -> x to mine.filter { x.days.holds(it.visit.ownDay) }.sumOf { it.value } }
    val top = parts.maxOfOrNull { it.second } ?: 0.0; val peak = parts.firstOrNull { it.second == top }?.first?.id; val lit = bar ?: peak
    /** Against the one before it, over the same number of days while this one is still running. */
    fun compared(): String? {
        val (old, running) = p.before(today) ?: return null; val was = pot.spends.filter { old.holds(it.visit.ownDay) }.sumOf { it.value }; if (was <= 0) return null
        val at = when (p.by) {
            Period.By.Week -> if (running) L("this point last week") else L("the week before")
            Period.By.Month -> PeriodWords.month(old.first).let { if (running) L("this point in %@", it) else it }
            else -> "${old.first.year}".let { if (running) L("this point in %@", it) else it }
        }
        val gap = Money.format(pot.symbol, kotlin.math.abs(sum - was))
        // Said to be the same when it would read as nothing.
        return if (gap == Money.format(pot.symbol, 0.0)) L("The same as %@.", at) else if (sum > was) L("%@ more than %@.", gap, at) else L("%@ less than %@.", gap, at)
    }
    Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(Theme.cardPad.dp), Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            AnimatedContent(pre + if (mine.size == 1) Money.paid(pot.symbol, sum) else Money.format(pot.symbol, sum), transitionSpec = { fadeIn(Weight.settle()) togetherWith fadeOut(Weight.settle()) }, label = "sum") { FitText(it, TypoStep.Hero.style, color = Ember.ember, minScale = 0.5f) }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (mine.isEmpty()) L("Nothing with a price on it.") else if (mine.size == 1) L("One visit with a price.") else L("%lld visits with a price, %@ a go.", mine.size, pre + Money.format(pot.symbol, sum / mine.size)), style = Typo.subheadline, color = Ember.ink2)
                if (mine.isNotEmpty()) compared()?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
            }
        }
        if (top > 0 && parts.size > 1) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(if (parts.size > 10) 4.dp else 8.dp), Alignment.Bottom) { parts.forEach { (x, v) -> key(x.id) {
                val on = x.id == lit; val tall by androidx.compose.animation.core.animateFloatAsState(if (v == 0.0) 4f else maxOf(8f, (96 * v / top).toFloat()), Weight.settle(), label = "bar"); val says = "${PeriodWords.full(x, p)}: ${Money.format(pot.symbol, v)}"
                // Not faded when empty: the empty days' names stay readable.
                Column(Modifier.weight(1f).then(if (v > 0) Modifier.pressable(feel = Feel.Selection) { tap(x) } else Modifier).heightIn(min = 128.dp).clearAndSetSemantics { contentDescription = says; selected = bar == x.id; if (v > 0) onClick { tap(x); true } }, Arrangement.spacedBy(8.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
                    Box(Modifier.fillMaxWidth().height(tall.dp).background(if (v == 0.0) Ember.line else if (on) Ember.yes else Ember.yes.copy(alpha = 0.4f), corner(4f)))
                    Text(PeriodWords.short(x, p), style = scaled(13f, if (on && v > 0) FontWeight.SemiBold else FontWeight.Normal, 1.2f).copy(textAlign = TextAlign.Center), color = if (on && v > 0) Ember.ink else Ember.ink2)
                }
            } } }
            parts.firstOrNull { it.first.id == lit }?.let { (x, v) -> val name = PeriodWords.full(x, p); val much = Money.format(pot.symbol, v)
                Text(if (bar != null) "$name: $much" else if (x.days.by == Period.By.Month) L("You spent the most in %@: %@.", name, much) else L("money.peak", name, much), style = Typo.subheadline, color = Ember.ink2) }
        }
    }
}

/** Per country: the local total and, in another currency, about what it came to in yours. */
@Composable
private fun Countries(d: MoneyData, p: Period, all: Boolean, toggle: () -> Unit) {
    class Row1(val country: String, val local: String, val home: Double, val foreign: Boolean)
    val by = HashMap<String, HashMap<String, Double>>()
    for (pot in d.pots) if (pot.code.isNotEmpty()) for (s in pot.spends) if (p.holds(s.visit.ownDay)) by.getOrPut(s.visit.place.country.uppercase()) { HashMap() }.merge(pot.code, s.value, Double::plus)
    val rows = by.map { (c, per) -> Row1(c, per.entries.sortedWith(compareByDescending<Map.Entry<String, Double>> { it.value }.thenBy { it.key }).joinToString(" + ") { Money.format(Currency.symbol(it.key), it.value) }, per.entries.sumOf { FXRates.convert(it.value, it.key, d.home) ?: 0.0 }, per.keys.any { it != d.home }) }
        .sortedWith(compareByDescending<Row1> { it.home }.thenBy { it.country })
    if (rows.size < 2) return
    val shown = if (all) rows else rows.take(5)
    Section(L("By country")) {
        shown.forEachIndexed { i, r -> key(r.country) { Lined(below = i < shown.size - 1) { Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Text(City.flag(r.country).ifEmpty { "·" }, Modifier.clearAndSetSemantics { }, style = Typo.body)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(if (r.country.isEmpty()) L("Somewhere") else Locale("", r.country).getDisplayCountry(DayText.locale).ifEmpty { r.country }, style = Typo.body, color = Ember.ink); if (r.foreign) Text(r.local, style = Typo.subheadline, color = Ember.ink2) }
            Text((if (r.foreign) "≈ " else "") + Money.format(Currency.symbol(d.home), r.home), style = Typo.headline, color = Ember.ink, maxLines = 1, softWrap = false)
        } } } }
        if (rows.size > 5) TextLink(if (all) L("Show fewer") else L("Show all %lld", rows.size), Modifier.heightIn(min = 44.dp), chevron = false) { toggle() }
    }
}

// MARK: - Dates of your own

/** The first day and the last, on one month at a time, with the ones you'd reach for on top. */
@Composable
private fun ColumnScope.DatesSheet(today: LocalDate, now: Period, trips: List<Pair<String, Period>>, everything: Period?, done: (Period) -> Unit) {
    val close = LocalDismiss.current; val feel = rememberFeel(); val lastNow = minOf(now.last, today); var month by remember { mutableStateOf(Period.month(lastNow)) }; var from by remember { mutableStateOf(now.first) }
    /** Null after the first tap, until the second. */
    var to by remember { mutableStateOf<LocalDate?>(lastNow) }
    val quick = trips + listOf(L("Last 7 days") to Period.dates(today.minusDays(6), today), L("Last 30 days") to Period.dates(today.minusDays(29), today), L("Last 90 days") to Period.dates(today.minusDays(89), today)) + listOfNotNull(everything?.let { L("Everything") to it })
    SheetBar(L("Pick your dates"))
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) { quick.forEach { (n, q) -> Chip(n, inset = 16.dp) { done(q); close() } } }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StepArrow("chevron.left", L("Earlier"), everything != null && month.first <= everything.first) { month = month.stepped(-1) }
            Text(DayText.text(month.first, "LLLLyyyy"), Modifier.weight(1f).semantics { heading() }, style = TypoStep.Group.style.copy(textAlign = TextAlign.Center), color = Ember.ink)
            StepArrow("chevron.right", L("Later"), month.last >= today) { month = month.stepped(1) }
        }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row { DayOfWeek.entries.forEach { Text(it.getDisplayName(Named.SHORT_STANDALONE, DayText.locale), Modifier.weight(1f).clearAndSetSemantics { }, style = scaled(13f, FontWeight.Normal, 1.2f).copy(textAlign = TextAlign.Center), color = Ember.ink2, maxLines = 1, softWrap = false) } }
            val lead = month.first.dayOfWeek.value - 1; val last = to ?: from
            // Always six weeks tall, so the button under it never jumps.
            repeat(6) { w -> Row(Modifier.fillMaxWidth().height(44.dp)) { repeat(7) { i -> val n = w * 7 + i - lead
                if (n !in 0 until month.count) Spacer(Modifier.weight(1f)) else { val d = month.first.plusDays(n.toLong()); val end = d == from || d == last; val inside = d in from..last; val band = Ember.yes.copy(alpha = 0.16f); val dot = Ember.yes
                    Box(Modifier.weight(1f).fillMaxHeight().clickable(rememberPress(), null, enabled = d <= today) { feel(Feel.Selection); if (to == null && d >= from) to = d else { from = d; to = null } }.drawBehind { if (inside) {
                        // The band runs from the middle of the first day to the middle of the last.
                        val half = Size(size.width / 2, size.height); if (d != from) drawRect(band, Offset.Zero, half); if (d != last) drawRect(band, Offset(size.width / 2, 0f), half); if (end) drawCircle(dot, 22.dp.toPx())
                    } }.semantics { contentDescription = PeriodWords.day(d); selected = inside }, Alignment.Center) {
                        Text("${d.dayOfMonth}", Modifier.clearAndSetSemantics { }, style = scaled(17f, if (end) FontWeight.SemiBold else FontWeight.Normal, 1.3f), color = if (end) Ember.cream else if (d > today) Ember.ink2.copy(alpha = 0.5f) else Ember.ink)
                    } }
            } } }
        }
    }
    val p = Period.dates(from, to ?: from)
    Box(Modifier.fillMaxWidth().background(Theme.ground).navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) { EmberButton(L("See %@", PeriodWords.range(p))) { done(p); close() } }
}

// MARK: - On your Passport

/** Passport's way in: shown once a visit has a cost. */
@Composable
fun MoneyEntryCard(modifier: Modifier = Modifier) {
    val pages = LocalPages.current; val d = remember(Store.visits, FXRates.table, MoneyData.homePick) { MoneyData.make() }; val first = d.pots.firstOrNull(); if (d.costed < 1 || first == null) return
    LaunchedEffect(Unit) { FXRates.load() }
    // January, before anything has a price: last year's, not a big zero.
    val now = Facts.thisYear; val years = d.pots.flatMap { p -> p.spends.map { it.visit.ownDay.year } }.toSet(); val year = if (now in years) now else years.filter { it < now }.maxOrNull() ?: now
    val inYear = { s: MoneyData.Spend -> s.visit.ownDay.year == year }; val codes = d.pots.filter { it.code.isNotEmpty() && it.spends.any(inYear) }.map { it.code }.toSet()
    val all = d.converted; val main = d.pots.firstOrNull { it.code == d.home } ?: first; val spends = (all ?: main.spends).filter(inYear); val total = spends.sumOf { it.value }; val sym = if (all != null) Currency.symbol(d.home) else main.symbol
    val approx = all != null && codes.any { it != d.home }; val months = (1..12).map { m -> spends.filter { it.visit.ownDay.monthValue == m }.sumOf { it.value } }; val most = maxOf(1.0, months.max()); val peak = months.indexOf(months.max())
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        EmberTitle(L("Money"))
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
            FitText((if (approx) "≈ " else "") + Money.format(sym, total), TypoStep.Hero.style, Modifier.weight(1f, fill = false), color = Ember.ember, minScale = 0.4f)
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(if (year != now) L("in %@", "$year") else if (total <= 0) L("nothing yet") else if (all != null && codes.size > 1) L("this year, %lld currencies", codes.size) else L("this year"), style = scaled(15f, FontWeight.Normal, 1.8f), color = Ember.ink2)
                if (total > 0 && spends.size > 1) Text(L("%@ a go", Money.format(sym, total / spends.size)), style = scaled(15f, FontWeight.Normal, 1.8f), color = Ember.ink2)
            }
        }
        Row(Modifier.fillMaxWidth().height(110.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) { months.forEachIndexed { i, m -> val on = i == peak
            Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Box(Modifier.fillMaxWidth().height((6 + 84 * m / most).dp).background(if (on && m > 0) Ember.yes else if (m > 0) Ember.yes.copy(alpha = 0.4f) else Ember.ink.copy(alpha = 0.12f), Capsule))
                Text(PeriodWords.letter(Month.of(i + 1)), style = scaled(11f, if (on) FontWeight.SemiBold else FontWeight.Normal, 1.3f), color = if (on) Ember.mark else Ember.ink2, maxLines = 1)
            }
        } }
        // One month is the whole year's number again.
        if (months.count { it > 0 } > 1) Text(L("You spent the most in %@: %@.", PeriodWords.month(LocalDate.of(year, peak + 1, 1)), Money.format(sym, months[peak])), style = scaled(15f, FontWeight.Normal, 1.8f), color = Ember.ink2)
        Column { Hairline(); Box(Modifier.rowPress { pages.push(MoneyPage) }) { PlainRowLabel(L("See all your spending")) } }
    }
}

@Composable
fun TasteTwinCard(modifier: Modifier = Modifier) {
    LaunchedEffect(Session.user?.id) { if (Session.user != null) TasteTwins.load() }
    val t = TasteTwins.twin ?: return; val first = FirstName.of(t.friend.name); val pages = LocalPages.current; val ground = Theme.ground
    @Composable fun spot(label: String, name: String, line: String, m: Modifier) = Column(m, Arrangement.spacedBy(8.dp)) {
        Text(label, style = scaled(13f, FontWeight.Normal, 1.8f), color = Ember.ink2)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Store.visits.firstOrNull { it.place.name == name }?.place?.let { PlaceThumb(it, Modifier.size(44.dp), side = 44.dp, cornerRadius = 12f) }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(name, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis); Text(line, style = scaled(13f, FontWeight.Normal, 1.8f), color = Ember.ink2, maxLines = 2) }
        }
    }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        EmberTitle(L("Taste twin"))
        Row(Modifier.pressable { pages.push(Route.Person(t.friend)) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            OverlapRow(16.dp) { Box(Modifier.border(3.dp, ground, CircleShape)) { MyFace(52.dp) }; Box(Modifier.border(3.dp, ground, CircleShape)) { Avatar(t.friend, 52.dp) } }
            FitText("${t.agreement}%", TypoStep.Poster.style, color = Ember.ember, minScale = 0.5f)
        }
        Text(L("You and %@ agree on %lld%% of the %lld spots you've both been to.", first, t.agreement, t.shared), style = scaled(15f, FontWeight.Normal, 1.8f), color = Ember.ink2)
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            t.bothLoved.firstOrNull()?.let { spot(L("You both love"), it.name, L("Obsessed, both"), Modifier.weight(1f)) }
            t.splits.maxByOrNull { kotlin.math.abs(it.mine - it.theirs) }?.let { s -> val a = Rating.of(s.mine); val b = Rating.of(s.theirs); if (s.mine != s.theirs && a != null && b != null) spot(L("Where you part ways"), s.name, L("You: %@. %@: %@.", a.short, first, b.short), Modifier.weight(1f)) }
        }
    }
}
