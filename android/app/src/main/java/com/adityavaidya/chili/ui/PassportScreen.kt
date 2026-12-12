package com.adityavaidya.chili.ui

import android.content.Intent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.animation.core.animateFloat
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.Person
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityKey
import com.adityavaidya.chili.data.cityName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.text.Normalizer
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.Month
import java.time.format.TextStyle
import java.time.temporal.TemporalAdjusters
import java.util.Locale
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.sin

// The Passport, in Ember: a port of PassportView.swift and PassportEmber.swift. No title over a card; the numbers sit on
// the page in big type and every section is its own shape (capsule bars, orbs, menu rows, a globe, chips, a 2x2 grid, a ring).

private val Section = 56.dp
private val Margin = 20.dp

@Serializable data class Archetype(val key: String, val title: String, val line: String? = null)
@Serializable data class TwinSpot(val name: String, val city: String? = null)
@Serializable data class TwinSplit(val name: String, val city: String? = null, val mine: Int = 3, val theirs: Int = 3)
@Serializable data class Twin(val friend: Person, val shared: Int = 0, val agreement: Int = 0, val bothLoved: List<TwinSpot> = emptyList(), val splits: List<TwinSplit> = emptyList())
@Serializable data class TwinResult(val twin: Twin? = null)

private object PassportCache {
    var archetype: Archetype? = null
    var twin: Twin? = null
}

// ---------- Numbers per kind, from your own visits (every block follows the filter) ----------

data class Dish(val key: String, val name: String, var count: Int, var places: Int, var last: String, var lastPlace: String, val spots: MutableSet<String>, var topPlace: String = "")

object Dishes {
    fun items(text: String): List<String> {
        var t = text.replace("\n", ",")
        for (sep in listOf(" and ", " & ", " + ", ";", "/", " plus ")) t = t.replace(sep, ",", ignoreCase = true)
        return t.split(",").map { it.trim().trim { c -> !c.isLetterOrDigit() } }.filter { it.length > 1 }
    }
    fun key(s: String): String {
        val folded = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
        val words = folded.split(Regex("[^\\p{Alnum}]+")).filter { it.isNotEmpty() }.toMutableList()
        val filler = setOf("a", "an", "the", "some", "x", "my", "usual", "one", "two", "2", "3", "2x", "x2")
        while (words.size > 1 && (words[0] in filler || words[0].toIntOrNull() != null)) words.removeAt(0)
        if (words.isNotEmpty()) {
            val last = words.last()
            if (last.length > 4 && last.endsWith("s") && !last.endsWith("ss") && !last.endsWith("us") && !last.endsWith("is") && !last.endsWith("ies")) words[words.lastIndex] = last.dropLast(1)
        }
        return words.joinToString(" ")
    }
    fun tally(visits: List<VisitDto>): List<Dish> {
        val out = LinkedHashMap<String, Dish>()
        val at = HashMap<String, HashMap<String, Int>>()
        for (v in visits) {
            val order = v.order ?: continue
            for (item in items(order)) {
                val k = key(item)
                if (k.isEmpty()) continue
                at.getOrPut(k) { HashMap() }.merge(v.place.name, 1, Int::plus)
                val d = out[k]
                if (d != null) {
                    d.count += 1
                    if (d.spots.add(v.place.key)) d.places += 1
                    if (v.visitDate > d.last) { d.last = v.visitDate; d.lastPlace = v.place.name }
                } else out[k] = Dish(k, item, 1, 1, v.visitDate, v.place.name, mutableSetOf(v.place.key))
            }
        }
        for ((k, places) in at) out[k]?.topPlace = places.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).first().key
        return out.values.sortedWith(compareByDescending<Dish> { it.count }.thenByDescending { it.last })
    }
}

data class AreaStamp(val city: String, val area: String, val n: Int)

data class PassportData(
    val spots: Int, val visits: Int, val areas: List<AreaStamp>,
    val critic: List<Int>, val criticLine: String,
    val hungerTitle: String, val hungerMoment: String, val days: List<Int>,
    val cities: List<Triple<String, Int, String>>, // city, spots, country
    val countries: Int,
    val bests: List<Triple<String, String, String>>,
    val crewTitle: String, val crewName: String, val crewFriend: String?, val crewDetail: String, val crewFoot: String, val crewTied: List<String>,
    val orders: List<Pair<Experience, List<Dish>>>,
) {
    val topRating: Verdict get() {
        val i = critic.indices.maxWithOrNull(compareBy<Int>({ critic[it] }, { it })) ?: 3
        return Verdict.of(i + 1)
    }

    companion object {
        fun make(e: Experience?, all: List<VisitDto>): PassportData {
            val vs = all.filter { e == null || it.place.kind == e }
            val noun = if (e == Experience.Coffee) "cups" else if (e == Experience.Bar) "rounds" else "visits"
            fun plural(n: Int, word: String) = "$n ${if (n == 1) word.dropLast(1) else word}"

            val critic = MutableList(5) { 0 }
            for (v in vs) critic[(v.rating.value - 1).coerceIn(0, 4)] += 1
            val obsessed = critic[4]
            val kind = e?.plural?.lowercase() ?: "spots"
            val criticLine = when {
                vs.isEmpty() -> "Log a few and we'll work out what kind of critic you are."
                obsessed == 0 -> "Nothing has made you Obsessed yet. Tough crowd."
                obsessed.toDouble() / vs.size > 0.4 -> "Easily pleased? Or just great taste."
                obsessed == 1 -> "Only one of your $kind made you Obsessed. Standards!"
                else -> "Only $obsessed of your $kind made you Obsessed. Standards!"
            }

            // Peak hunger: Monday first.
            val days = MutableList(7) { 0 }
            for (v in vs) days[v.date.dayOfWeek.value - 1] += 1
            val peak = days.indices.maxByOrNull { days[it] } ?: 4
            val dayName = DayOfWeek.of(peak + 1).getDisplayName(TextStyle.FULL, Locale.getDefault())
            val peakMoment = vs.filter { it.date.dayOfWeek.value - 1 == peak }.mapNotNull { it.moment?.trim()?.takeIf { m -> m.isNotEmpty() } }
                .groupingBy { it.lowercase() }.eachCount().maxByOrNull { it.value }?.key
            val hungerTitle = if (e == Experience.Coffee) "Peak caffeine" else if (e == Experience.Bar) "Peak thirst" else "Peak hunger"

            // Cities and areas.
            val cities = vs.groupBy { it.place.cityKey }.filter { it.key.isNotEmpty() && it.key != "Elsewhere" }.map { (c, list) ->
                Triple(c, list.map { Outlet.key(it.place) }.toSet().size, list.first().place.country.orEmpty())
            }.sortedByDescending { it.second }
            val countries = vs.mapNotNull { it.place.country?.uppercase()?.takeIf { c -> c.isNotEmpty() } }.toSet().size
            val areas = vs.mapNotNull { v -> v.place.areaName?.let { v.place.cityKey to it } }
                .groupBy { it }.map { (k, l) -> AreaStamp(k.first, k.second, l.size) }
                .sortedWith(compareByDescending<AreaStamp> { it.n }.thenBy { it.area })

            // Personal bests.
            val bests = mutableListOf<Triple<String, String, String>>()
            vs.groupBy { it.date.year * 100 + it.date.monthValue }.maxByOrNull { it.value.size }?.let { (k, l) ->
                if (l.size > 1) bests += Triple("Busiest month", Month.of(k % 100).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault()), "${plural(l.size, noun)}. Legend.")
            }
            val byPlace = vs.groupBy { it.place.key }
            byPlace.maxByOrNull { it.value.size }?.let { if (it.value.size > 1) bests += Triple("Your regular", it.value[0].place.name, plural(it.value.size, "visits")) }
            byPlace.filter { p -> p.value.any { it.rating == Verdict.Obsessed } }.maxByOrNull { p -> p.value.count { it.rating == Verdict.Obsessed } }?.let { p ->
                val n = p.value.count { it.rating == Verdict.Obsessed }
                bests += Triple("Most obsessed with", p.value[0].place.name, if (n > 1) "Obsessed $n times running" else "Straight to Obsessed")
            }
            val weeks = vs.map { it.date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)) }.toSet()
            var streak = 0; var best = 0
            vs.minOfOrNull { it.date }?.let { first ->
                var d = first.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
                val now = LocalDate.now()
                while (!d.isAfter(now)) { if (d in weeks) { streak++; best = maxOf(best, streak) } else streak = 0; d = d.plusWeeks(1) }
            }
            // The current run: this week (or last, if this one is still open) and back.
            var run = 0
            var w = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
            if (w !in weeks) w = w.minusWeeks(1)
            while (w in weeks) { run++; w = w.minusWeeks(1) }
            if (run >= 2) bests += Triple("Weeks in a row", "$run weeks", if (best > run) "Your best is $best" else "Your longest run yet")
            else if (best > 1) bests += Triple("Longest streak", "$best weeks", "Out every single week")

            // Crew: most outings, then the most recent, then the name.
            data class C(val name: String, var n: Int, var last: String)
            val crew = HashMap<String, C>()
            for (v in vs) for (raw in v.withNames.map { it.trim() }.filter { it.isNotEmpty() }.distinctBy { it.lowercase() }) {
                val c = crew.getOrPut(raw.lowercase()) { C(raw, 0, "") }
                c.n += 1; if (v.visitDate > c.last) c.last = v.visitDate
            }
            val withs = crew.values.sortedWith(compareByDescending<C> { it.n }.thenByDescending { it.last }.thenBy { it.name.lowercase() })
            val solo = vs.count { it.withNames.isEmpty() }
            val crewTitle = when (e) { Experience.Coffee -> "Café companion"; Experience.Bar -> "Drinking buddy"; Experience.Restaurant -> "Dinner date"; else -> "Partner in crime" }
            val together = when (e) { Experience.Coffee -> "café visits"; Experience.Bar -> "rounds"; Experience.Restaurant -> "meals"; else -> "outings" }
            val one = when (e) { Experience.Coffee -> "café visit"; Experience.Bar -> "round"; Experience.Restaurant -> "meal"; else -> "outing" }
            val tied = withs.filter { it.n == withs.firstOrNull()?.n }
            var crewName = withs.firstOrNull()?.name ?: "Just you"
            var crewFriend = withs.firstOrNull()?.name
            var crewDetail = withs.firstOrNull()?.let { "${it.n} $together together" } ?: "$solo solo $together"
            var crewFoot = when {
                withs.size > 1 -> "${withs[1].name} is close behind on ${withs[1].n}."
                withs.isEmpty() -> if (vs.isEmpty()) "Add who came along when you log a spot." else "Your me time. Respect."
                solo == 1 -> "You flew solo once."
                else -> "You flew solo $solo times."
            }
            var crewTied = emptyList<String>()
            if (tied.size > 1) {
                val n = tied[0].n
                crewTied = tied.take(3).map { it.name }
                crewFriend = null
                val names = tied.map { it.name.lowercase() }.toSet()
                val oneOuting = vs.any { v -> v.withNames.map { it.lowercase() }.toSet().containsAll(names) }
                when {
                    n == 1 && oneOuting -> { crewName = "Too close to call"; crewDetail = "${tied.size} people, one outing"; crewFoot = "One big night out doesn't crown anyone. Whoever's at the next one takes the lead." }
                    n == 1 -> { crewName = "Up for grabs"; crewDetail = "${tied.size} people, 1 $one each"; crewFoot = "Lots of people vying for the title. Your next outing decides it." }
                    else -> { crewName = if (tied.size == 2) "${tied[0].name} and ${tied[1].name}" else "A ${tied.size}-way tie"; crewDetail = "$n $together each"; crewFoot = "One more round settles it." }
                }
            }

            return PassportData(
                spots = vs.map { Outlet.key(it.place) }.toSet().size, visits = vs.size, areas = areas,
                critic = critic, criticLine = criticLine,
                hungerTitle = hungerTitle, hungerMoment = if (vs.isEmpty()) "Not sure yet" else listOfNotNull(dayName, peakMoment).joinToString(" "), days = days,
                cities = cities, countries = countries, bests = bests,
                crewTitle = crewTitle, crewName = crewName, crewFriend = crewFriend, crewDetail = crewDetail, crewFoot = crewFoot, crewTied = crewTied,
                orders = Experience.entries.mapNotNull { x -> Dishes.tally(vs.filter { it.place.kind == x }).takeIf { it.isNotEmpty() }?.let { x to it } },
            )
        }
    }
}

// ---------- The screen ----------

@Composable
fun PassportScreen(nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val signedIn by store.signedIn.collectAsState()
    val me by store.me.collectAsState()
    var filterKey by rememberSaveable { mutableStateOf<String?>(null) }
    val filter = filterKey?.let { Experience.of(it) }
    val d = remember(filter, visits) { PassportData.make(filter, visits) }
    var archetype by remember { mutableStateOf(PassportCache.archetype) }
    var twin by remember { mutableStateOf(PassportCache.twin) }
    var showAreas by remember { mutableStateOf(false) }
    val context = LocalContext.current

    LaunchedEffect(signedIn, visits.size) {
        if (signedIn && !store.demo) {
            runCatching { store.api.get<Archetype>("/me/archetype") }.getOrNull()?.let { archetype = it; PassportCache.archetype = it }
            runCatching { store.api.get<TwinResult>("/me/taste-twin") }.getOrNull()?.let { r -> twin = r.twin?.takeIf { it.shared >= 3 }; PassportCache.twin = twin }
        }
    }
    val since = visits.minOfOrNull { it.date }?.let { "Collecting since " + it.month.getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault()) + " " + it.year } ?: "Your first spot is waiting"
    val year = LocalDate.now().year
    val recapReady = visits.count { it.date.year == year } >= 3
    val season = LocalDate.now().monthValue == 12
    val teaser = LocalDate.now().monthValue == 11

    Column(Modifier.fillMaxSize().background(E.char).verticalScroll(rememberScrollState()).statusBarsPadding().padding(bottom = TabBarClearance + 40.dp)) {
        // A filter pill on the left, share and profile on the right.
        Row(Modifier.fillMaxWidth().padding(horizontal = Margin).padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            FilterPill(filter) { filterKey = it?.key }
            Spacer(Modifier.weight(1f))
            if (visits.isNotEmpty()) IconCircle(Icons.Filled.Share, "Share your Passport", size = 40.dp) {
                val top = archetype?.title?.let { "I'm $it on Chili. " } ?: ""
                val text = "${top}${store.spotCount} spots and counting. ${me?.inviteUrl ?: "https://apps.apple.com/app/id6756296178"}"
                context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
            }
            ProfileCircle(nav, size = 40)
        }

        // Your eating type is about all of you, so it stays put whatever the filter.
        if (visits.isNotEmpty()) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 28.dp).padding(top = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
                archetype?.let { a ->
                    val id = me?.id ?: "chili"
                    val n = id.fold(7L) { acc, c -> (acc * 31 + c.code) % 10_000 }
                    MetalCard(a.key, a.title, me?.displayName?.split(" ")?.firstOrNull().orEmpty(), String.format(Locale.US, "No. %04d", n))
                }
                Text(since, style = Typo.sys(13f), color = E.ink3)
            }
        }

        if (d.visits == 0) {
            EmptyPassport(filter, Modifier.padding(horizontal = Margin).padding(top = 24.dp)) { nav.push(Route.Search) }
            return@Column
        }
        HeroNumbers(d, filter, nav, Modifier.padding(horizontal = Margin).padding(top = if (archetype != null) 36.dp else 20.dp))
        if (season && recapReady) HotTakesBand(year, true, Modifier.padding(top = 44.dp)) { nav.push(Route.HotTakes()) }
        else if (teaser) HotTakesBand(year, false, Modifier.padding(top = 44.dp)) {}

        val m = Modifier.padding(horizontal = Margin).padding(top = Section)
        Critic(d, m) { nav.push(Route.Spots(filter, ranked = true)) }
        Hunger(d, m)
        if (d.orders.isNotEmpty()) Crave(d, filter, m)
        if (d.cities.isNotEmpty()) Cities(d, filter, nav, m)
        if (d.areas.isNotEmpty()) Areas(d, filter, m) { showAreas = true }
        if (d.bests.isNotEmpty()) Bests(d, m)
        Crew(d, m)
        if (filter == null) {
            twin?.let { TasteTwinBlock(it, nav, m) }
            MoneyBlock(visits, nav, m)
        }
    }
    if (showAreas) AllAreasSheet(d.areas, filter) { showAreas = false }
}

@Composable
private fun FilterPill(filter: Experience?, onPick: (Experience?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        Row(
            Modifier.height(40.dp).glass(RoundedCornerShape(50), dark = false).press({ open = true }, scale = 0.96f).padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(filter?.plural ?: "Everything", style = Typo.subheadlineBold, color = E.ink)
            Icon(Icons.Filled.KeyboardArrowDown, null, tint = E.ink, modifier = Modifier.size(16.dp))
        }
        DropdownMenu(open, { open = false }, containerColor = E.solidGlass) {
            DropdownMenuItem({ Text("Everything", color = E.ink) }, { open = false; onPick(null) })
            Experience.entries.forEach { e -> DropdownMenuItem({ Text(e.plural, color = E.ink) }, { open = false; onPick(e) }) }
        }
    }
}

/** A giant hot spot count, "spots, and a lot of opinions.", then visits, cities and areas split by hairlines. */
@Composable
private fun HeroNumbers(d: PassportData, filter: Experience?, nav: Nav, modifier: Modifier) {
    val shown by animateFloatAsState(d.spots.toFloat(), tween(900), label = "count")
    Column(modifier.fillMaxWidth().press({ nav.push(Route.Spots(filter)) }, haptic = false, scale = 0.98f), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Text(
                "${shown.toInt()}",
                style = display(132f, -5f).copy(brush = hot(), lineHeight = androidx.compose.ui.unit.TextUnit(132f, androidx.compose.ui.unit.TextUnitType.Sp), shadow = Shadow(Ember.glow.copy(alpha = 0.45f), blurRadius = 60f)),
                maxLines = 1,
            )
            Text(if (d.spots == 1) "spot,\nand an\nopinion." else "spots,\nand a lot\nof opinions.", style = display(24f, -0.7f), color = E.ink)
        }
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Fact(d.visits, if (d.visits == 1) "visit" else "visits", Modifier.weight(1f))
            Box(Modifier.width(1.dp).height(40.dp).background(E.line))
            Fact(d.cities.size, if (d.cities.size == 1) "city" else "cities", Modifier.weight(1f).padding(start = 16.dp))
            Box(Modifier.width(1.dp).height(40.dp).background(E.line))
            Fact(d.areas.size, if (d.areas.size == 1) "area" else "areas", Modifier.weight(1f).padding(start = 16.dp))
        }
    }
}


@Composable
private fun Fact(n: Int, label: String, modifier: Modifier) {
    Column(modifier) {
        Text("$n", style = display(28f, -0.8f), color = E.ink)
        Text(label, style = Typo.sys(13.5f), color = E.ink2)
    }
}

/** Hot Takes in season: a full-bleed ember band with the year faint and giant, and a white play circle. */
@Composable
private fun HotTakesBand(year: Int, ready: Boolean, modifier: Modifier, onClick: () -> Unit) {
    val pulse by androidx.compose.animation.core.rememberInfiniteTransition(label = "pulse").animateFloat(
        0.3f, 0.7f, androidx.compose.animation.core.infiniteRepeatable(tween(1200), androidx.compose.animation.core.RepeatMode.Reverse), label = "p",
    )
    val days = java.time.temporal.ChronoUnit.DAYS.between(LocalDate.now(), LocalDate.of(year, 12, 1)).toInt()
    Box(modifier.fillMaxWidth().clip(RoundedCornerShape(0.dp)).background(Ember.fill).press(onClick, enabled = ready, scale = 0.98f)) {
        Text(
            "$year", style = display(150f, -8f), color = Color.White.copy(alpha = 0.12f), maxLines = 1, softWrap = false,
            modifier = Modifier.align(Alignment.CenterEnd).wrapContentSize(unbounded = true, align = Alignment.CenterStart).offset(x = 60.dp),
        )
        Row(Modifier.fillMaxWidth().padding(horizontal = Margin, vertical = 30.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(if (ready) "December only" else "$days ${if (days == 1) "day" else "days"} to go", style = Typo.subheadlineBold, color = Color.White.copy(alpha = 0.9f))
                Text("Your $year Hot Takes", style = display(32f, -1f), color = Color.White)
                Text(if (ready) "Your year, ranked and roasted." else "Served 1 December. Every spot you log until then counts.", style = Typo.sys(14.5f), color = Color.White.copy(alpha = 0.82f))
            }
            if (ready) Box(
                Modifier.size(58.dp).shadow((8 + 10 * pulse).dp, CircleShape, ambientColor = Color.White, spotColor = Color.White).clip(CircleShape).background(Color.White),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Filled.PlayArrow, "Play", tint = Ember.ember, modifier = Modifier.size(30.dp).offset(x = 2.dp)) }
        }
    }
}

/** Critic type: a poster with the word hot, then five capsule bars by verdict. The top one glows. */
@Composable
private fun Critic(d: PassportData, modifier: Modifier, onVerdicts: () -> Unit) {
    val top = d.topRating
    val maxC = maxOf(1, d.critic.maxOrNull() ?: 1)
    var grown by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { grown = true }
    val article = if (top.word.lowercase().first() in "aeiou") "an" else "a"
    val hotColor = E.link
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Kicker("Critic type")
            Text(buildAnnotatedString {
                append("You're $article ")
                withStyle(SpanStyle(brush = hot())) { append("“${top.word.lowercase()}”") }
                append(" kind of person.")
            }, style = display(32f, -1f), color = E.ink)
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.Bottom) {
            Verdict.entries.sortedBy { it.value }.forEach { r ->
                val c = d.critic[r.value - 1]
                val h by animateFloatAsState(if (grown) c.toFloat() / maxC * 110f + 14f else 14f, spring(0.55f, Spring.StiffnessLow), label = "bar")
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text("$c", style = display(20f), color = if (r == top) hotColor else E.ink2)
                    VerdictBar(r, r == top, Modifier.fillMaxWidth().height(h.dp))
                    Text(r.short, style = Typo.sys(12.5f, if (r == top) FontWeight.SemiBold else FontWeight.Normal), color = if (r == top) hotColor else E.ink3, maxLines = 1)
                }
            }
        }
        Row(verticalAlignment = Alignment.Top) {
            Text(d.criticLine, style = Typo.sys(14.5f), color = E.ink2, modifier = Modifier.weight(1f))
            Spacer(Modifier.width(8.dp))
            TextLink("Verdicts", onClick = onVerdicts)
        }
    }
}

@Composable
fun VerdictBar(r: Verdict, glow: Boolean, modifier: Modifier) {
    val shape = RoundedCornerShape(50)
    val m = if (glow) modifier.shadow(14.dp, shape, ambientColor = Ember.glow, spotColor = Ember.glow) else modifier
    when (r) {
        Verdict.Never -> Box(m.clip(shape).border(1.5.dp, E.ink.copy(alpha = 0.16f), shape))
        Verdict.Meh -> Box(m.clip(shape).background(if (E.dark) Color(0xFF4A3D38) else Color(0xFFD9C8BE)))
        Verdict.Solid -> Box(m.clip(shape).background(Brush.verticalGradient(listOf(Color(0xFFFFD28A), Color(0xFFFFB25A)))))
        Verdict.GoBack -> Box(m.clip(shape).background(Brush.verticalGradient(listOf(Color(0xFFFF8E5E), Color(0xFFF0603A)))))
        Verdict.Obsessed -> Box(m.clip(shape).background(Ember.fill))
    }
}

/** Peak hunger: a poster line, then seven orbs sized and heated by visits. The peak day glows. */
@Composable
private fun Hunger(d: PassportData, modifier: Modifier) {
    val peak = d.days.indices.maxByOrNull { d.days[it] } ?: 4
    val maxD = maxOf(1, d.days.maxOrNull() ?: 1)
    val total = d.days.sum()
    val dayName = DayOfWeek.of(peak + 1).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault())
    var lit by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { lit = true }
    // Weeks start on Sunday where the phone says so, as on iPhone.
    val firstDay = java.time.temporal.WeekFields.of(Locale.getDefault()).firstDayOfWeek.value - 1
    val order = (0 until 7).map { (firstDay + it) % 7 }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Poster(d.hungerMoment.replaceFirstChar { it.uppercase() } + ".", kicker = d.hungerTitle, size = 32f)
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            order.forEachIndexed { n, i ->
                val share = d.days[i].toFloat() / maxD
                val s by animateFloatAsState(if (lit) share else 0f, spring(0.5f, Spring.StiffnessLow), label = "orb$n")
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Box(Modifier.height(46.dp), contentAlignment = Alignment.Center) {
                        val size = (8 + 34 * s).dp
                        when {
                            d.days[i] == 0 -> Box(Modifier.size(size).border(1.2.dp, E.ink.copy(alpha = 0.2f), CircleShape))
                            i == peak -> Box(Modifier.size(size).shadow(16.dp, CircleShape, ambientColor = Ember.glow, spotColor = Ember.glow).clip(CircleShape).background(Ember.fill))
                            else -> Box(Modifier.size(size).clip(CircleShape).background(if (share > 0.6f) Color(0xFFFF6A3D) else if (share > 0.3f) Color(0xFFFF9A5E) else if (E.dark) Color(0xFF5A4640) else Color(0xFFD9C8BE)))
                        }
                    }
                    Text(
                        DayOfWeek.of(i + 1).getDisplayName(TextStyle.NARROW_STANDALONE, Locale.getDefault()),
                        style = Typo.sys(12.5f, if (i == peak) FontWeight.SemiBold else FontWeight.Normal), color = if (i == peak) E.link else E.ink3,
                    )
                }
            }
        }
        if (total > 0) Text("${d.days[peak]} of your $total ${if (total == 1) "visit" else "visits"} landed on a $dayName.", style = Typo.sys(14.5f), color = E.ink2)
    }
}

/** What you order: menu rows. The kind on the left, the dish in big type, where, and how many times. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Crave(d: PassportData, filter: Experience?, modifier: Modifier) {
    fun label(e: Experience) = when (e) { Experience.Restaurant -> "Food"; Experience.Coffee -> "Café"; else -> "Drinks" }
    fun sheetTitle(e: Experience) = when (e) { Experience.Restaurant -> "Food you order"; Experience.Coffee -> "Your café orders"; else -> "Your drinks" }
    var open by remember { mutableStateOf<Experience?>(null) }
    val groups = d.orders.filter { filter == null || it.first == filter }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Kicker("What you order", Modifier.padding(bottom = 8.dp))
        groups.forEachIndexed { i, (kind, dishes) ->
            if (i > 0) Hairline()
            val x = dishes[0]
            Row(Modifier.fillMaxWidth().rowPress { open = kind }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Text(label(kind), style = Typo.sys(13f), color = E.ink3, modifier = Modifier.width(46.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    FitText(x.name.replaceFirstChar { it.uppercase() }, display(27f, -0.8f), color = E.ink)
                    if (x.topPlace.isNotEmpty()) Text(if (x.places > 1) "Mostly at ${x.topPlace}" else "At ${x.topPlace}", style = Typo.sys(13.5f), color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                Text("${x.count}×", style = display(22f), color = E.link)
            }
        }
    }
    open?.let { e ->
        ModalBottomSheet({ open = null }, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Margin).padding(bottom = 30.dp)) {
                Text(sheetTitle(e), style = display(30f, -0.9f), color = E.ink, modifier = Modifier.padding(bottom = 12.dp))
                d.orders.firstOrNull { it.first == e }?.second.orEmpty().forEachIndexed { i, x ->
                    if (i > 0) Hairline()
                    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(x.name.replaceFirstChar { it.uppercase() }, style = Typo.headline, color = E.ink)
                            Text(if (x.places > 1) "${x.places} spots, mostly ${x.topPlace}" else x.topPlace, style = Typo.sys(13.5f), color = E.ink2)
                        }
                        Text("${x.count}×", style = display(20f), color = E.link)
                    }
                }
            }
        }
    }
}

private fun flag(cc: String): String {
    val c = cc.uppercase()
    if (c.length != 2 || !c.all { it in 'A'..'Z' }) return ""
    return String(Character.toChars(0x1F1E6 + (c[0] - 'A'))) + String(Character.toChars(0x1F1E6 + (c[1] - 'A')))
}

/** Your world: a poster, a dark globe with glowing cities, then city rows with a heat track. */
@Composable
private fun Cities(d: PassportData, filter: Experience?, nav: Nav, modifier: Modifier) {
    val store = ChiliApp.store
    val cities = remember(d) { store.cities().associateBy { it.id } }
    val most = maxOf(1, d.cities.maxOfOrNull { it.second } ?: 1)
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        Poster("${d.cities.size} ${if (d.cities.size == 1) "city" else "cities"}" + if (d.countries > 1) ", ${d.countries} countries." else ".", kicker = "Your world", size = 32f)
        WorldGlobe(d.cities.mapNotNull { (id, n, _) -> cities[id]?.let { Triple(it.name, it.lat to it.lng, n) } }, Modifier.fillMaxWidth().height(300.dp).clip(RoundedCornerShape(28.dp)))
        Column {
            d.cities.forEach { (id, n, cc) ->
                Column(Modifier.fillMaxWidth().rowPress { nav.push(Route.Spots(filter)) }.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    cities[id]?.let { c -> LaunchedEffect(c.id) { com.adityavaidya.chili.data.CityIndexes.load(c) } }
                    val index = com.adityavaidya.chili.data.CityIndexes.of(id)?.count(filter) ?: 0
                    Row(verticalAlignment = Alignment.Bottom) {
                        Text(listOf(flag(cc), id).filter { it.isNotEmpty() }.joinToString(" "), style = display(25f, -0.7f), color = E.ink, modifier = Modifier.weight(1f))
                        if (index > 0) {
                            val share = minOf(1.0, n.toDouble() / index) * 100
                            Text(
                                androidx.compose.ui.text.buildAnnotatedString {
                                    withStyle(androidx.compose.ui.text.SpanStyle(fontWeight = FontWeight.SemiBold)) { append(String.format(java.util.Locale.UK, if (share < 1) "%.2f%%" else "%.1f%%", share)) }
                                    append(" explored")
                                },
                                style = Typo.sys(13.5f), color = E.ink2,
                            )
                        } else Text("$n ${if (n == 1) "spot" else "spots"}", style = Typo.sys(13.5f), color = E.ink2)
                    }
                    BoxWithConstraints(Modifier.fillMaxWidth().height(4.dp).clip(RoundedCornerShape(50)).background(E.ink.copy(alpha = 0.1f))) {
                        Box(Modifier.width(maxWidth * (n.toFloat() / most)).fillMaxHeight().clip(RoundedCornerShape(50)).background(Brush.horizontalGradient(listOf(Color(0xFFFFC46B), Ember.ember))))
                    }
                }
            }
        }
        if (d.cities.any { (com.adityavaidya.chili.data.CityIndexes.of(it.first)?.total ?: 0) > 0 })
            Text("Counted against every café, bar and restaurant on OpenStreetMap.", style = Typo.sys(13f), color = E.ink3)
        TextLink("By country, and by kind") { nav.push(Route.Spots(filter)) }
    }
}

/** The world's land, loaded once from Natural Earth's 1:110m outlines (public domain). */
private object Land {
    @Volatile var polys: List<FloatArray>? = null
    fun load(context: android.content.Context): List<FloatArray> = polys ?: context.assets.open("land110.txt").bufferedReader().readLines()
        .map { line -> line.split(",").map { it.toFloat() }.toFloatArray() }.also { polys = it }
}

/** The globe: still, muted, with your cities glowing and labelled on glass. Drawn as an orthographic projection. */
@Composable
private fun WorldGlobe(cities: List<Triple<String, Pair<Double, Double>, Int>>, modifier: Modifier) {
    val context = LocalContext.current
    var land by remember { mutableStateOf(Land.polys) }
    LaunchedEffect(Unit) { if (land == null) land = withContext(Dispatchers.IO) { runCatching { Land.load(context) }.getOrNull() } }
    val lat0 = if (cities.isEmpty()) 15.0 else cities.map { it.second.first }.average()
    val lng0 = if (cities.isEmpty()) 100.0 else cities.map { it.second.second }.average()
    val phi0 = lat0 * PI / 180; val lam0 = lng0 * PI / 180
    fun project(lat: Double, lng: Double): Triple<Float, Float, Boolean> {
        val phi = lat * PI / 180; val lam = lng * PI / 180
        val cosc = sin(phi0) * sin(phi) + cos(phi0) * cos(phi) * cos(lam - lam0)
        val x = cos(phi) * sin(lam - lam0)
        val y = cos(phi0) * sin(phi) - sin(phi0) * cos(phi) * cos(lam - lam0)
        return Triple(x.toFloat(), y.toFloat(), cosc >= 0)
    }
    val stars = remember { List(90) { Triple(Math.random().toFloat(), Math.random().toFloat(), 0.2f + Math.random().toFloat() * 0.6f) } }
    BoxWithConstraints(modifier.background(Color(0xFF050404))) {
        val w = maxWidth; val h = maxHeight
        val r = minOf(w, h) * 0.36f
        Canvas(Modifier.fillMaxSize()) {
            stars.forEach { (x, y, a) -> drawCircle(Color.White.copy(alpha = a * 0.5f), 0.8.dp.toPx(), Offset(x * size.width, y * size.height)) }
            val c = Offset(size.width / 2, size.height / 2); val rp = r.toPx()
            // Atmosphere, then the ocean with a lit side.
            drawCircle(Brush.radialGradient(listOf(Color(0x332E6BFF), Color.Transparent), c, rp * 1.18f), rp * 1.18f, c)
            drawCircle(Brush.radialGradient(listOf(Color(0xFF1C3554), Color(0xFF0C1A2C), Color(0xFF050B14)), Offset(c.x - rp * 0.35f, c.y - rp * 0.35f), rp * 1.5f), rp, c)
            land?.forEach { poly ->
                val path = Path(); var started = false; var any = false
                var i = 0
                while (i + 1 < poly.size) {
                    val (x, y, vis) = project(poly[i + 1].toDouble(), poly[i].toDouble())
                    val px = c.x + x * rp; val py = c.y - y * rp
                    if (vis) { if (!started) { path.moveTo(px, py); started = true } else path.lineTo(px, py); any = true }
                    else if (started) {
                        // Hug the rim where the outline goes round the back.
                        val len = kotlin.math.sqrt(x * x + y * y).coerceAtLeast(1e-4f)
                        path.lineTo(c.x + x / len * rp, c.y - y / len * rp)
                    }
                    i += 2
                }
                if (any) { path.close(); drawPath(path, Brush.radialGradient(listOf(Color(0xFF6B7350), Color(0xFF3E4530), Color(0xFF262A1C)), Offset(c.x - rp * 0.3f, c.y - rp * 0.3f), rp * 1.6f)) }
            }
            // Night falls off to the lower right.
            drawCircle(Brush.radialGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.55f)), Offset(c.x - rp * 0.4f, c.y - rp * 0.4f), rp * 1.9f), rp, c)
            drawCircle(Color.White.copy(alpha = 0.06f), rp, c, style = Stroke(1.dp.toPx()))
        }
        cities.forEach { (name, ll, n) ->
            val (x, y, vis) = project(ll.first, ll.second)
            if (vis) {
                val px = w / 2 + r * x; val py = h / 2 - r * y
                Box(Modifier.offset(px - 5.dp, py - 5.dp).size(10.dp).shadow(10.dp, CircleShape, ambientColor = Ember.glow, spotColor = Ember.glow).clip(CircleShape).background(Ember.ember))
                Box(Modifier.offset(px - 60.dp, py - 37.dp).width(120.dp), contentAlignment = Alignment.Center) {
                    Text(
                        "$name  $n", style = Typo.sys(12f, FontWeight.SemiBold), color = Color(0xFFF7EEE6), maxLines = 1,
                        modifier = Modifier.height(26.dp).clip(RoundedCornerShape(50)).background(Color(0xFF2A1E1B).copy(alpha = 0.8f))
                            .border(1.dp, Color.White.copy(alpha = 0.12f), RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 5.dp),
                    )
                }
            }
        }
    }
}

/** Areas: a poster, then a cloud of chips. The top area is ember, the next two orange glass, the rest glass. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun Areas(d: PassportData, filter: Experience?, modifier: Modifier, onAll: () -> Unit) {
    val ranked = d.areas
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        val kicker = when (filter) { Experience.Coffee -> "Cafés, by area"; Experience.Bar -> "Areas you've drunk in"; else -> "Areas you've explored" }
        Poster(if (ranked.size == 1) "1 area, and ${ranked[0].area} is home." else "${ranked.size} areas, and ${ranked[0].area} is home.", kicker = kicker, size = 32f)
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            ranked.take(18).forEachIndexed { i, a ->
                val shape = RoundedCornerShape(50)
                val bg = when {
                    i == 0 -> Modifier.emberFill(shape, glow = false)
                    i < 3 -> Modifier.clip(shape).background(Color(0xFFFF6A3D).copy(alpha = 0.22f)).border(1.dp, Color(0xFFFF8E5E).copy(alpha = 0.55f), shape)
                    else -> Modifier.glass(shape, dark = false, shadow = false)
                }
                Row(Modifier.heightIn(min = 34.dp).then(bg).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    val ink = if (i == 0) Color.White else E.ink
                    Text(a.area, style = Typo.sys(14.5f, FontWeight.SemiBold), color = ink)
                    if (a.n > 1) Text("${a.n}", style = Typo.sys(14.5f, FontWeight.SemiBold), color = ink.copy(alpha = 0.75f))
                }
            }
        }
        if (ranked.size > 6) TextLink("All ${ranked.size} areas", onClick = onAll)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AllAreasSheet(areas: List<AreaStamp>, filter: Experience?, onDismiss: () -> Unit) {
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Margin).padding(bottom = 30.dp)) {
            Text(if (filter == Experience.Coffee) "Cafés, by area" else "Every area", style = display(30f, -0.9f), color = E.ink, modifier = Modifier.padding(bottom = 12.dp))
            areas.groupBy { it.city }.forEach { (city, list) ->
                Kicker(city, Modifier.padding(top = 14.dp, bottom = 4.dp))
                list.forEachIndexed { i, a ->
                    if (i > 0) Hairline()
                    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp)) {
                        Text(a.area, style = Typo.body, color = E.ink, modifier = Modifier.weight(1f))
                        Text("${a.n} ${if (a.n == 1) "visit" else "visits"}", style = Typo.sys(14f), color = E.ink2)
                    }
                }
            }
        }
    }
}

/** Personal bests: a 2x2 grid split by hairlines, no boxes. */
@Composable
private fun Bests(d: PassportData, modifier: Modifier) {
    val cells = d.bests.take(4)
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Kicker("Personal bests")
        Column {
            cells.chunked(2).forEachIndexed { row, pair ->
                if (row > 0) Hairline()
                val line = E.line
                Row(Modifier.fillMaxWidth()) {
                    pair.forEachIndexed { col, (k, v, foot) ->
                        // The divider is drawn, not measured: FitText can't answer intrinsic size questions.
                        Column(Modifier.weight(1f).then(if (col == 1) Modifier.drawBehind { drawRect(line, size = androidx.compose.ui.geometry.Size(1.dp.toPx(), size.height)) } else Modifier).padding(vertical = 14.dp).padding(start = if (col == 1) 14.dp else 0.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                            Text(k, style = Typo.sys(13f), color = E.ink2)
                            FitText(v, display(28f, -0.8f), color = E.ink, minScale = 0.6f)
                            Text(foot, style = Typo.sys(13f), color = E.ink3, maxLines = 2)
                        }
                    }
                    if (pair.size == 1) Spacer(Modifier.weight(1f))
                }
            }
        }
    }
}

/** Partner in crime: a big face in an ember ring, the name big, and the lines under it. */
@Composable
private fun Crew(d: PassportData, modifier: Modifier) {
    val ring = Brush.sweepGradient(listOf(Ember.emberHi, Ember.ember, Ember.emberLo, Color(0xFFFFC46B), Ember.emberHi))
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Kicker(d.crewTitle)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            Box(
                Modifier.size(104.dp).shadow(18.dp, CircleShape, ambientColor = Ember.glow, spotColor = Ember.glow).clip(CircleShape).background(E.char)
                    .border(3.5.dp, ring, CircleShape).padding(6.dp),
                contentAlignment = Alignment.Center,
            ) {
                when {
                    d.crewTied.isNotEmpty() -> Row(horizontalArrangement = Arrangement.spacedBy((-14).dp)) {
                        d.crewTied.take(2).forEach { n -> Avatar(n, n, 52.dp, Modifier.border(3.dp, E.char, CircleShape)) }
                    }
                    d.crewFriend != null -> Avatar(d.crewFriend, ChiliApp.store.friends.value.friends.firstOrNull { it.name == d.crewFriend }?.id ?: d.crewFriend, 92.dp)
                    else -> MyFace(92.dp)
                }
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                FitText(d.crewName, display(42f, -1.3f), color = E.ink, minScale = 0.6f)
                Text(d.crewDetail, style = Typo.sys(14.5f), color = E.ink2)
            }
        }
        Text(d.crewFoot, style = Typo.sys(14.5f), color = E.ink2)
    }
}

/** Taste twin: two faces, a hot agreement number, and where you agree and part ways. */
@Composable
private fun TasteTwinBlock(t: Twin, nav: Nav, modifier: Modifier) {
    val first = t.friend.name.split(" ").first()
    val visits = ChiliApp.store.visits.value
    @Composable
    fun spot(label: String, name: String, line: String, m: Modifier) {
        Column(m, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(label, style = Typo.sys(13f), color = E.ink3)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                visits.firstOrNull { it.place.name == name }?.place?.let { PlaceThumb(it, Modifier.size(44.dp), corner = 12.dp) }
                Column {
                    Text(name, style = Typo.subheadlineBold, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(line, style = Typo.sys(12.5f), color = E.ink2, maxLines = 2)
                }
            }
        }
    }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Kicker("Taste twin")
        Row(Modifier.press({ nav.push(Route.Friend(t.friend.id, t.friend.name)) }, scale = 0.97f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy((-14).dp)) {
                Box(Modifier.border(3.dp, E.char, CircleShape)) { MyFace(52.dp) }
                Avatar(t.friend.name, t.friend.id, 52.dp, Modifier.border(3.dp, E.char, CircleShape))
            }
            Text("${t.agreement}%", style = display(76f, -2.5f).copy(brush = hot(), shadow = Shadow(Ember.glow.copy(alpha = 0.4f), blurRadius = 50f)), maxLines = 1)
        }
        Text("You and $first agree on ${t.agreement}% of the ${t.shared} spots you've both been to.", style = Typo.sys(14.5f), color = E.ink2)
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            t.bothLoved.firstOrNull()?.let { spot("You both love", it.name, "Obsessed, both", Modifier.weight(1f)) }
            t.splits.filter { it.mine != it.theirs }.maxByOrNull { abs(it.mine - it.theirs) }?.let {
                spot("Where you part ways", it.name, "You: ${Verdict.of(it.mine).short}. $first: ${Verdict.of(it.theirs).short}.", Modifier.weight(1f))
            }
        }
    }
}

/** Money: what this year cost, by month, in your main currency. Shown once three visits have a cost. */
@Composable
private fun MoneyBlock(visits: List<VisitDto>, nav: Nav, modifier: Modifier) {
    val costed = visits.mapNotNull { v -> v.cost?.let { Money.parse(it) }?.let { v to it } }
    if (costed.size < 3) return
    val sym = costed.groupingBy { it.second.first }.eachCount().maxByOrNull { it.value }!!.key
    val year = LocalDate.now().year
    val spends = costed.filter { it.second.first == sym && it.first.date.year == year }
    val total = spends.sumOf { it.second.second }
    val months = (1..12).map { m -> spends.filter { it.first.date.monthValue == m }.sumOf { it.second.second } }
    val peak = months.indices.maxByOrNull { months[it] } ?: 0
    val maxM = maxOf(1.0, months.maxOrNull() ?: 1.0)
    val each = if (spends.isEmpty()) 0.0 else total / spends.size
    fun fmt(v: Double) = Money.format(sym, Math.round(v).toDouble())
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Kicker("Money")
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.weight(1f, fill = false)) {
                FitText(fmt(total), display(76f, -2.5f).copy(brush = hot(), shadow = Shadow(Ember.glow.copy(alpha = 0.4f), blurRadius = 50f)), minScale = 0.4f)
            }
            Column {
                Text(if (total <= 0) "nothing yet" else "this year", style = Typo.sys(14f), color = E.ink2)
                if (each > 0) Text("${fmt(each)} a go", style = Typo.sys(14f), color = E.ink2)
            }
        }
        Row(Modifier.fillMaxWidth().height(110.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
            months.forEachIndexed { m, v ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    val fill = when {
                        m == peak && v > 0 -> Ember.fill
                        v > 0 -> SolidColor(Color(0xFFFF8E5E).copy(alpha = (0.35 + 0.5 * v / maxM).toFloat()))
                        else -> SolidColor(E.ink.copy(alpha = 0.12f))
                    }
                    Box(Modifier.fillMaxWidth().height((6 + 84 * v / maxM).dp).clip(RoundedCornerShape(50)).background(fill))
                    Text(Month.of(m + 1).getDisplayName(TextStyle.NARROW_STANDALONE, Locale.getDefault()), style = Typo.sys(11f, if (m == peak) FontWeight.SemiBold else FontWeight.Normal), color = if (m == peak) E.link else E.ink3)
                }
            }
        }
        Row(verticalAlignment = Alignment.Top) {
            if (months[peak] > 0) Text("${Month.of(peak + 1).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault())} did the damage: ${fmt(months[peak])}.", style = Typo.sys(14.5f), color = E.ink2, modifier = Modifier.weight(1f))
            else Spacer(Modifier.weight(1f))
            TextLink("Money") { nav.push(Route.Spots(visits = true)) }
        }
    }
}

/** Blank pages: a poster, a first-log button, and the blocks you'll unlock, blurred, with a lock. */
@Composable
private fun EmptyPassport(filter: Experience?, modifier: Modifier, onSearch: () -> Unit) {
    val noun = when (filter) { Experience.Coffee -> "café"; Experience.Bar -> "bar"; Experience.Restaurant -> "restaurant"; else -> "spot" }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(Modifier.padding(bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Poster(
                when (filter) { null -> "Blank pages. For now."; Experience.Coffee -> "Not a single cup. Yet."; Experience.Bar -> "Not a single round. Yet."; else -> "Not a single meal. Yet." },
                kicker = if (filter == null) "Your Passport" else "Your ${filter.plural.lowercase()}", size = 40f,
            )
            Text("Every $noun you log unlocks a page. Here's what's waiting.", style = Typo.body, color = E.ink2)
            EmberButton("Log your first $noun", Modifier.padding(top = 6.dp), onClick = onSearch)
        }
        Locked("Critic type", "Unlocks with your first $noun") {
            Text("You're a “would go back” kind of person", style = display(26f), color = E.ink)
            FakeBars(5, 70.dp)
        }
        Locked(if (filter == Experience.Coffee) "Peak caffeine" else if (filter == Experience.Bar) "Peak thirst" else "Peak hunger", "Unlocks after 3") {
            Text("Friday dinner", style = display(30f), color = E.ink)
            FakeBars(7, 60.dp)
        }
        Locked("How much of each city you've ${if (filter == Experience.Coffee) "sipped" else if (filter == Experience.Bar) "drunk" else "eaten"}", "Unlocks with your first $noun") {
            Text("Your city  0.4%", style = display(24f), color = E.ink)
            Box(Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(50)).background(E.ink.copy(alpha = 0.08f))) {
                Box(Modifier.width(60.dp).fillMaxHeight().clip(RoundedCornerShape(50)).background(E.primary))
            }
        }
    }
}

@Composable
private fun FakeBars(n: Int, height: Dp) {
    Row(Modifier.fillMaxWidth().height(height), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
        repeat(n) { i -> Box(Modifier.weight(1f).fillMaxHeight(0.3f + 0.7f * (((i * 37) % 10) / 10f)).clip(RoundedCornerShape(8.dp)).background(E.primary.copy(alpha = 0.6f))) }
    }
}

@Composable
private fun Locked(title: String, unlock: String, content: @Composable () -> Unit) {
    val shape = RoundedCornerShape(30.dp)
    Column(Modifier.fillMaxWidth().clip(shape).background(if (E.dark) Color(0xFF1A1311) else Color.White).padding(22.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Kicker(title)
        Box {
            Column(Modifier.blur(5.dp).drawBehind { }, verticalArrangement = Arrangement.spacedBy(14.dp)) { Box(Modifier.fillMaxWidth()) { Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp)) { content() } } }
            Row(
                Modifier.align(Alignment.Center).clip(RoundedCornerShape(50)).background(E.solidGlass.copy(alpha = 0.85f)).padding(horizontal = 14.dp, vertical = 9.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Icon(Icons.Filled.Lock, null, tint = E.ink, modifier = Modifier.size(15.dp))
                Text(unlock, style = Typo.sys(15f, FontWeight.SemiBold), color = E.ink, textAlign = TextAlign.Center)
            }
        }
    }
}
