package com.adityavaidya.chili.app.passport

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
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromJsonElement
import java.text.NumberFormat
import java.util.Locale

/* "Your habits" (EatingType.swift), how much of each city you've covered (CoverageView in Coverage.swift), and a friend's type on their page. */

// MARK: How you go out

private val momentNames get() = listOf(L("Breakfast"), L("Lunch"), L("Afternoon"), L("Dinner"), L("Late"))
private fun slot(moment: String): Int? = when (moment.lowercase()) {
    "breakfast", "brunch", "early morning", "morning" -> 0
    "lunch", "midday" -> 1
    "afternoon" -> 2
    "dinner", "evening" -> 3
    "late night" -> 4
    else -> null
}
private fun counted(n: Int, e: Experience) = when (e) { Experience.Restaurant -> L("%lld restaurants", n); Experience.Coffee -> L("%lld cafés", n); Experience.Bar -> L("%lld bars", n) }

/** A hairline and a display line, then the content straight on the page. */
@Composable
private fun HabitPart(title: String, content: @Composable () -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 4.dp), Arrangement.spacedBy(16.dp)) {
    Hairline(); Text(title, Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink); content()
}

/** The mix, the week and the company behind your type, from your own visits. */
@Composable
fun EatingTypeView() {
    val visits = Store.visits; val fade = remember { Animatable(0f) }
    LaunchedEffect(Unit) { fade.animateTo(1f, Weight.fade()) }
    LaunchedEffect(Unit) { ArchetypeStore.load(); FriendProfiles.loadAll(Store.friends) }
    ListPage("", Modifier.graphicsLayer { alpha = fade.value }, spacing = 20.dp) {
        item { Poster(L("How you go out")) }
        if (visits.isNotEmpty()) item { HabitPart(L("Your mix")) { MixPart(visits) } }
        val bySlot = momentNames.indices.map { i -> visits.count { slot(it.moment) == i } }
        if (bySlot.any { it > 0 }) item { HabitPart(L("When you go")) {
            val days = Facts.days(visits); val peak = Facts.peak(visits); val most = bySlot.max()
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                CountBars(days, days.indices.map { shortDay(it) }, L("Visits by day"), full = days.indices.map(Facts::dayName), on = { peak?.weekdays?.contains(it) == true }, height = 120f)
                CountBars(bySlot, momentNames, L("Visits by time of day"), on = { bySlot[it] == most }, height = 120f)
            }
        } }
        val cuisines = Facts.cuisines(visits).take(5); val areas = Facts.areaNames(visits).take(5)
        // Spots, as on Passport and in Hot Takes, and the heading says so.
        val cities = Facts.spots(visits.filter { it.place.cityKey != Facts.nowhere }).groupBy { it.place.cityKey }.map { it.key to it.value.size }.sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first }).take(5)
        if (cuisines.isNotEmpty() || areas.isNotEmpty() || cities.isNotEmpty()) item { HabitPart(L("What you go for")) {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                if (cuisines.isNotEmpty()) Ranked(L("Cuisines"), cuisines.map { loc(it.first) to it.second })
                if (areas.isNotEmpty()) Ranked(L("Areas"), areas)
                if (cities.size > 1) Ranked(L("Spots by city"), cities)
            }
        } }
        if (visits.isNotEmpty()) item { HabitPart(L("Who with")) { Company(visits) } }
        val typed = Store.friends.mapNotNull { f -> FriendProfiles.loaded[f.id]?.type?.let { f to it } }
        if (typed.isNotEmpty()) item { HabitPart(L("Friends' types")) {
            val pages = LocalPages.current
            Column { typed.forEachIndexed { i, (f, t) ->
                if (i > 0) Hairline()
                Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Person(f)) }.padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Avatar(f, 36.dp)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(f.name, style = Typo.headline, color = Ember.ink); Text(loc(t.name), style = Typo.secondary, color = Ember.ink2) }
                    Icon(sf("chevron.right"), null, Modifier.size(16.dp), tint = Ember.ink3)
                }
            } }
        } }
    }
}

@Composable
private fun MixPart(visits: List<Visit>) = Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
    val counts = Facts.mix(visits); val shares = Facts.percents(counts.map { it.second }); val now = java.time.YearMonth.now()
    val months = (5 downTo 0).map { now.minusMonths(it.toLong()) }
    val byMonth = months.map { m -> Experience.entries.map { e -> visits.count { it.year == m.year && it.month == m.monthValue && it.place.experience == e } } }; val top = byMonth.maxOf { it.sum() }.coerceAtLeast(1)
    Text(L("Share of your visits"), style = Typo.secondary, color = Ember.ink2)
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        counts.forEachIndexed { i, (e, n) -> Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text("$n", style = TypoStep.Section.style, color = e.textColor); Text(e.title, style = Typo.secondary, color = Ember.ink2)
            Text("${shares[i]}%", style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
        } }
    }
    if (byMonth.flatten().any { it > 0 }) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.Bottom) {
        months.forEachIndexed { i, m ->
            val day = m.atDay(1); val said = Days.say(day, "MMMM") + ": " + Experience.entries.mapIndexed { j, e -> counted(byMonth[i][j], e) }.joinToString(", ")
            Column(Modifier.weight(1f).clearAndSetSemantics { contentDescription = said }, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                Column(Modifier.fillMaxWidth().heightIn(min = 92.dp), Arrangement.spacedBy(4.dp, Alignment.Bottom)) {
                    Experience.entries.withIndex().reversed().forEach { (j, e) -> if (byMonth[i][j] > 0) Box(Modifier.fillMaxWidth().height((90f * byMonth[i][j] / top).dp).background(e.flat, corner(3f))) }
                }
                Text(Days.say(day, "MMM"), style = Typo.caption2.copy(fontWeight = FontWeight.Medium), color = Ember.ink2, maxLines = 1, softWrap = false)
            }
        }
    }
}

@Composable
private fun Ranked(title: String, rows: List<Pair<String, Int>>) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Text(title, style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
    Flow(spacing = 8.dp) { rows.forEach { (name, n) -> Text("$name, $n", Modifier.background(Ember.ink.copy(alpha = 0.07f), Capsule).padding(horizontal = 12.dp, vertical = 8.dp), style = Typo.secondary.copy(fontWeight = FontWeight.Medium), color = Ember.ink) } }
}

@Composable
private fun Company(visits: List<Visit>) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    val solo = visits.count { Store.company(it).isEmpty() }
    // The same people in the same order as Passport's crew.
    val crew = Store.crew(visits)
    Text(listOf(L("%lld with people", visits.size - solo), L("%lld on your own", solo)).joinToString(", "), style = Typo.body, color = Ember.ink)
    if (crew.isNotEmpty()) Column { crew.take(5).forEachIndexed { i, c ->
        if (i > 0) Hairline()
        val tied = crew.count { it.n == c.n } > 1
        Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Avatar(Store.friends.firstOrNull { "u:" + it.id == c.key } ?: Friend(id = c.name, name = c.name), 32.dp)
            Text(c.name, Modifier.weight(1f), style = Typo.body, color = Ember.ink)
            Text(if (tied) L("%lld (tied)", c.n) else "${c.n}", style = Typo.secondary, color = Ember.ink2)
        }
    } }
}

// MARK: How much of each city you've covered

object Coverage {
    private val locale get() = Locale.forLanguageTag(L10n.language)
    /** "1.4%", "<0.1%" (never 0% when you've been somewhere), "12%" from 10% up. */
    fun percent(spots: Int, total: Int): String? {
        if (total <= 0) return null
        val p = minOf(1.0, spots.toDouble() / total) * 100
        if (spots > 0 && p < 0.1) return "<0.1%"
        if (p < 10) return NumberFormat.getInstance(locale).apply { minimumFractionDigits = 1; maximumFractionDigits = 1; roundingMode = java.math.RoundingMode.HALF_EVEN }.format(p) + "%"
        return whole(p.swRounded().toInt()) + "%"
    }
    class CityRow(val city: City, val spots: Int, val byKind: Map<Experience, Int>, val index: CityIndex?)
    class CountryRow(val code: String, val name: String, val cities: List<CityRow>) { val spots get() = cities.sumOf { it.spots } }

    fun countries(): List<CountryRow> {
        fun outlets(vs: List<Visit>) = vs.map { Outlet.key(it.place) }.toSet().size
        val rows = Store.cities.filter { it.id.isNotEmpty() }.mapNotNull { c ->
            val here = Store.visits.filter { it.place.cityKey == c.id }; val spots = outlets(here)
            if (spots == 0) null else CityRow(c, spots, Experience.entries.associateWith { e -> outlets(here.filter { it.place.experience == e }) }, Store.indexes[c.id])
        }
        return rows.groupBy { r -> Store.visits.firstOrNull { it.place.cityKey == r.city.id && it.place.country.isNotEmpty() }?.place?.country?.uppercase() ?: "" }
            .map { (k, v) -> CountryRow(k, Locale("", k).getDisplayCountry(locale).ifEmpty { k.ifEmpty { L("Elsewhere") } }, v.sortedByDescending { it.spots }) }
            .sortedWith(compareByDescending<CountryRow> { it.spots }.thenBy { it.name })
    }
}

/** Every country, its cities, and how much of each you've done, overall and by kind. */
@Composable
fun CoverageView() {
    val visits = Store.visits; val indexes = Store.indexes; val countries = remember(visits, indexes) { Coverage.countries() }
    LaunchedEffect(Unit) { for (r in countries.flatMap { it.cities }) Store.loadIndex(r.city) }
    // Under 1,500 spots in all: a town, not a city. A percentage of a village isn't a headline.
    fun small(r: Coverage.CityRow) = (r.index?.total ?: Int.MAX_VALUE) < 1500
    ListPage("", hidesTabBar = false) {
        item {
            Text(L("How much you've covered"), Modifier.padding(bottom = 12.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
            Row(Modifier.fillMaxWidth().padding(bottom = 32.dp)) {
                val spots = Store.spotCount; val cities = Store.cityCount; val lands = Store.countryCount(visits)
                Big(spots, countLabel(L("%lld spots overall", spots)), Modifier.weight(1f).alignByBaseline(), hot = true)
                Big(cities, countLabel(L("%lld cities", cities)), Modifier.weight(1f).alignByBaseline()); Big(lands, countLabel(L("%lld countries", lands)), Modifier.weight(1f).alignByBaseline())
            }
        }
        for (c in countries) item(c.code) {
            Column(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
                Row(Modifier.fillMaxWidth().padding(bottom = 4.dp), Arrangement.spacedBy(8.dp)) {
                    FitText(c.name, TypoStep.Title.style, Modifier.weight(1f).alignByBaseline().semantics { heading() }, Ember.ink)
                    Text(L("%lld spots", c.spots), Modifier.alignByBaseline(), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
                }
                val (towns, big) = c.cities.partition(::small)
                big.forEachIndexed { i, r -> if (i > 0) Hairline(); CityCover(r) }
                if (towns.isNotEmpty()) {
                    if (big.isNotEmpty()) Hairline()
                    Text(if (big.isEmpty()) L("Towns") else L("And smaller towns"), Modifier.padding(top = 16.dp, bottom = 4.dp), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    towns.forEach { r -> Row(Modifier.fillMaxWidth().padding(vertical = 8.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
                        Text(locCity(r.city.name), Modifier.weight(1f).alignByBaseline(), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
                        Text(L("%lld spots", r.spots), Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2)
                    } }
                }
            }
        }
    }
}
@Composable
private fun Big(n: Int, label: String, modifier: Modifier, hot: Boolean = false) = Column(modifier.semantics(mergeDescendants = true) {}) {
    FitText("$n", TypoStep.Hero.style.copy(fontFeatureSettings = "tnum"), color = if (hot) Ember.ember else Ember.ink, minScale = 0.6f)
    Text(label, Modifier.padding(end = 8.dp), style = Typo.subheadline, color = Ember.ink2)
}
@Composable
private fun CityCover(r: Coverage.CityRow) = Column(Modifier.fillMaxWidth().padding(vertical = 16.dp), Arrangement.spacedBy(12.dp)) {
    val i = r.index?.takeIf { it.total > 0 }; val name = locCity(r.city.name)
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            Text(if (i != null) L("%lld of %@ spots", r.spots, whole(i.total)) else if (r.city.id in Store.indexUnavailable) L("%lld spots.", r.spots) else L("%lld spots. Counting the rest of %@…", r.spots, name), style = Typo.subheadline, color = Ember.ink2)
        }
        i?.let { Coverage.percent(r.spots, it.total) }?.let { Text(it, style = TypoStep.Title.style.copy(fontFeatureSettings = "tnum"), color = Ember.ember) }
    }
    if (i != null) {
        // The bar always shows a spark for somewhere you've been: an empty track read as "nothing".
        val share = minOf(1f, r.spots / i.total.toFloat())
        BoxWithConstraints(Modifier.fillMaxWidth().height(4.dp).background(Ember.wash, Capsule)) { Box(Modifier.width(max(if (r.spots > 0) 6.dp else 0.dp, maxWidth * share)).fillMaxHeight().background(Ember.ember, Capsule)) }
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
            Experience.entries.filter { i.count(it) > 0 }.forEach { e ->
                val n = r.byKind[e] ?: 0
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                    Text(e.title, style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
                    Text(if (n > 0) Coverage.percent(n, i.count(e)) ?: "–" else "–", style = Typo.headline.copy(fontFeatureSettings = "tnum"), color = if (n > 0) e.textColor else Ember.ink2)
                    Text(L("%lld of %@", n, whole(i.count(e))), style = Typo.caption2, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                }
            }
        }
    }
}

// MARK: A friend's type

/** Their type the way yours leads your Passport, with their top cred as one quiet line. */
@Composable
fun FriendTypeHero(t: FriendProfile.TypeInfo, f: Friend) {
    val card = remember(t) { t.card.read<Archetype.Card>() }; val creds = remember(t) { t.creds.read<List<Cred>>() }
    TypeHero(t.key, loc(t.name), card, eyebrow = L("%@'s eating type", FirstName.of(f.name)), also = Cred.also(creds, 1), height = 420.dp, oneLine = true, textTop = 176.dp)
}
private inline fun <reified T> JsonElement?.read(): T? = this?.let { runCatching { Api.json.decodeFromJsonElement<T>(it) }.getOrNull() }
