package com.adityavaidya.chili.app.trips

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.FullCover
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.art.PinArt
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.PageStackView
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

private const val PIN = 40f

private data class Stop(val spot: TripSpot, val city: TripCity, val day: TripDay, val slot: TripSlot, /** What it's close to, when that's why it's there. */ val why: String?) {
    val id: String get() = "$day-${slot.raw}-${spot.id}"
    /** "Monday, 4 January, Lunch" */
    val words: String get() = L("%@, %@", day.heading, TripWords.slot(slot, spot.kind))
}

/**
 * A finished trip's map, to move and tap (TripMap.swift). Close in, the places stand as pins; from far away a city is its name, with
 * the dotted line to the next. On the page it's pinched and tapped, so a finger still scrolls the page; full screen, it does everything.
 */
@Composable
fun TripMap(trip: BuiltTrip, went: Map<String, Visit>, day: TripDay?, modifier: Modifier = Modifier, full: Boolean = false) {
    var opened by remember { mutableStateOf(false) }
    BoxWithConstraints(modifier) {
        val size = Room(maxWidth.value, maxHeight.value); val c = stagePaint(); val still = LocalReduceMotion.current; val pages = LocalPages.current
        val every = remember(trip) { trip.days.flatMap { d -> d.meals.mapNotNull { m -> m.spot?.let { Stop(it, m.city, d.day, m.slot, TripWords.near(m.near, d.fixed)) } } } }
        // A place on two days is one pin.
        val shown = remember(every, day) { if (day != null) every.filter { it.day == day } else every.distinctBy { it.spot.id } }
        // Their own plans that something was planned around: a dinner, a conference, the hotel.
        val events = remember(trip, day) {
            val had = HashSet<String>()
            trip.days.filter { day == null || it.day == day }.flatMap { d -> val used = d.meals.mapNotNull { it.near?.event }.toSet(); (d.fixed ?: emptyList()).filter { it.at != null && (it.table || it.id in used) && had.add(it.id) }.map { it to d.day } }
        }
        val cities = trip.cities.filter { x -> day == null || shown.any { it.city == x } }

        fun box(x: TripCity) = every.filter { it.city == x }.map { it.spot.point.world }.takeIf { it.isNotEmpty() }?.let { WorldRect.around(it) }
        fun point(x: TripCity): TripPoint? = x.point ?: box(x)?.let { WorldPoint(it.midX, it.midY).place }
        fun frame(s: List<Stop>, centre: TripPoint?): WorldRect {
            val top = PinArt.height(PIN) + 12; val side = PIN / 2 + 16; val buttons = 12 + 44 + PIN / 2 + 4   // clear of the round buttons on the right
            // With what they're close to, so the map shows why they're there.
            val at = if (s.isEmpty()) listOfNotNull(centre) else s.map { it.spot.point } + events.mapNotNull { x -> x.first.at?.takeIf { p -> s.any { TripCalendar.km(p.lat, p.lng, it.spot.lat, it.spot.lng) < 8 } } }
            return WorldRect.fit(at, size, side, top, max(40f, size.w - side - buttons), max(40f, size.h - top - 32))
        }
        val points = cities.mapNotNull { x -> point(x)?.let { x to it } }
        // All of it: the cities with the way between them, or one city's places. The names hang under the cities, clear of Apple's mark.
        val home = remember(shown, events, size) {
            if (points.size < 2) frame(shown, points.firstOrNull()?.second)
            else WorldRect.fit(points.zipWithNext { a, b -> tripWay(a.second, b.second) }.flatten(), size, 60f, 28f, max(80f, size.w - 120), max(40f, size.h - 28 - 64))
        }

        var goal by remember { mutableStateOf(home) }; var turn by remember { mutableIntStateOf(0) }; var moves by remember { mutableStateOf(false) }
        /** Map units in one point of the screen: how far out it is. */
        var scale by remember { mutableStateOf(0.0) }
        var seen by remember { mutableStateOf<WorldRect?>(null) }; var strayed by remember { mutableStateOf(false) }; var settled by remember { mutableStateOf(false) }
        var picked by remember { mutableStateOf<String?>(null) }
        fun go(r: WorldRect, slowly: Boolean = !still) { goal = r; moves = slowly; turn += 1 }
        LaunchedEffect(size) { if (!strayed) go(home, false) }
        LaunchedEffect(day) { if (settled) { picked = null; go(home) } }
        /** On a small map the label has nowhere to go but over the pin it's about: the map moves down, and the label sits above it. */
        fun clear(p: WorldPoint) {
            val s = seen ?: return; val k = s.w / size.w; val y = (p.y - s.y) / k; val tall = s.h / k
            val low = y > tall / 2; val label = 112; val head = PinArt.height(PIN) * 1.2
            if (if (low) y - head >= label else y <= tall - label - 24) return
            go(WorldRect(s.x, p.y - min(tall - 24, label + head + 4) * k, s.w, s.h))
        }

        val k = if (scale > 0) scale else home.w / max(1f, size.w)
        // A city too small on the map for its pins is its name. Never less wide than its middle.
        val far = if (cities.size < 2) emptyList() else cities.filter { x -> val b = box(x); val least = 4_000 * WorldRect.perMetre(point(x)?.lat ?: 0.0); max(max(b?.w ?: 0.0, b?.h ?: 0.0), least) / k < 72 }
        val near = shown.filter { it.city !in far }
        val mine = events.filter { x -> far.none { f -> f.point?.let { TripCalendar.km(x.first.at!!.lat, x.first.at!!.lng, it.lat, it.lng) < 25 } ?: false } }
        // The ones with room for their picture at this distance, the tapped one first, then in the order of the trip.
        val heads = pictured(near, { it.spot.point }, k, PIN, mine.map { it.first.at!!.world }) { it.id == picked }
        for (s in near) s.spot.photo?.let { f -> LaunchedEffect(s.spot.id) { TripFaces.load(s.spot.id, f) } }

        val marks = mutableListOf<StageMark>()
        for ((x, p) in points) if (x in far) marks += Stage.stop("c|${x.key}", p, c, x.shown, tap = "c|${x.key}")
        for (s in near) if (s !in heads) marks += Stage.dot("d|${s.id}", s.spot.point, c, tap = s.id, label = L("%@, %@", s.spot.name, s.words))
        // Back to front, so a nearer head sits over a further one, and the tapped one over them all.
        for (s in heads.sortedWith(compareBy<Stop> { it.id == picked }.thenByDescending { it.spot.lat }))
            marks += Stage.pin("p|${s.id}", s.spot.point, PinFace.Want(s.spot.experience), PIN, c, TripFaces.ready(s.spot.id), tap = s.id, label = L("%@, %@", s.spot.name, s.words), on = s.id == picked)
        // Last, so over everything: it's what the others are planned around, and a place close to it stands aside as a dot.
        for (x in mine) marks += Stage.event(x.first, 32f, c, tap = "e-${x.first.id}")
        // Small, the dots would come out as blobs.
        val lines = if (far.isEmpty()) emptyList() else points.zipWithNext().mapIndexed { i, (a, b) -> Stage.way("w$i|${a.first.key}|${b.first.key}", tripWay(a.second, b.second), c, dotted = full) }

        TripStage(marks, lines, goal, Modifier.fillMaxSize(), moves, hands = if (full) Hands.Full else Hands.Page, version = turn, onTap = { id ->
            if (id.startsWith("c|")) cities.firstOrNull { "c|${it.key}" == id }?.let { x -> go(frame(shown.filter { it.city == x }, point(x))) }
            else {
                picked = if (picked == id) null else id
                if (picked != null) (shown.firstOrNull { it.id == id }?.spot?.point ?: events.firstOrNull { "e-${it.first.id}" == id }?.first?.at)?.let { clear(it.world) }
            }
        }, onRect = { r ->
            val now = r.w / size.w; val then = home.w / size.w
            if (scale == 0.0 || abs(now / scale - 1) > 0.02) scale = now
            val off = abs(now / then - 1) > 0.15 || abs(r.midX - home.midX) > home.w * 0.12 || abs(r.midY - home.midY) > home.h * 0.12
            seen = r
            // The first time it can land a little beside where it was sent.
            if (!settled) { settled = true; if (off) { go(home, false); return@TripStage } }
            // Moved away from what was tapped: its label goes too.
            val p = shown.firstOrNull { it.id == picked }?.spot?.point ?: events.firstOrNull { "e-${it.first.id}" == picked }?.first?.at
            if (p != null && !r.holds(p.world)) picked = null
            strayed = off
        })

        Column(Modifier.align(Alignment.TopEnd).padding(12.dp), Arrangement.spacedBy(8.dp)) {
            if (!full) IconCircle("arrow.up.left.and.arrow.down.right", L("Full screen"), size = 44.dp, overImagery = true) { opened = true }
            AnimatedVisibility(strayed, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) { IconCircle("dot.viewfinder", L("Show everything"), size = 44.dp, overImagery = true) { picked = null; go(home) } }
        }
        // Never over the pin it's about: across from it, clear of Apple's mark and of the buttons.
        val s = shown.firstOrNull { it.id == picked }; val x = mine.firstOrNull { "e-${it.first.id}" == picked }
        (s?.spot?.point ?: x?.first?.at)?.let { p ->
            val low = seen.let { it == null || p.world.y > it.midY }
            Box(Modifier.align(if (low) Alignment.TopStart else Alignment.BottomStart).padding(12.dp).padding(bottom = if (low) 0.dp else 24.dp).widthIn(max = maxWidth - if (low) 80.dp else 24.dp)) {
                if (s != null) Row(Modifier.pressable { pages.push(Route.Place(went[s.spot.id]?.place ?: s.spot.place(s.city))) }.background(Theme.ground, corner(Corner.tile)).heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) { },
                    Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Words(s.spot.name, s.words, s.why, Modifier.weight(1f, fill = false)); EmberChevron() }
                else if (x != null) Box(Modifier.background(Theme.ground, corner(Corner.tile)).padding(horizontal = 16.dp, vertical = 12.dp)) {
                    Words(x.first.name, if (x.first.stay) L("Your hotel") else "${x.second.heading}, ${TripWords.span(x.first, trip.cities.firstOrNull())}", null)
                }
            }
        }
    }
    if (!full) FullCover(opened, { opened = false }) { TripMapPage(trip, went, day) { opened = false } }
}
@Composable
private fun Words(name: String, at: String, why: String?, modifier: Modifier = Modifier) = Column(modifier, Arrangement.spacedBy(4.dp)) {
    Text(name, style = Typo.headline, color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
    Text(at, style = Typo.secondary, color = Ember.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
    if (why != null) Text(why, style = Typo.secondary, color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
}

/** The same map over the whole screen, with its own days. */
@Composable
private fun TripMapPage(trip: BuiltTrip, went: Map<String, Visit>, start: TripDay?, close: () -> Unit) = PageStackView {
    var day by remember { mutableStateOf(start) }; val days = trip.days.filter { d -> d.meals.any { it.spot != null } }.map { it.day }
    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(trip.title, back = null, leading = { IconCircle("xmark", L("Close"), size = 44.dp) { close() } })
        if (days.size > 1) DayChips(days, day, Modifier.padding(vertical = 8.dp), label = { it.chip }) { day = it }
        TripMap(trip, went, day, Modifier.weight(1f).fillMaxWidth(), full = true)
    }
}

/** All, then each day. The day picked is whole on the screen, also at the end of the row. `all`: whether "All" is offered. */
@Composable
internal fun DayChips(days: List<TripDay>, day: TripDay?, modifier: Modifier = Modifier, all: Boolean = true, label: (TripDay) -> String, pick: (TripDay?) -> Unit) = BoxWithConstraints(modifier.fillMaxWidth()) {
    val scroll = rememberScrollState(); val at = remember { HashMap<TripDay, Pair<Float, Int>>() }; val wide = constraints.maxWidth
    LaunchedEffect(day) { val a = at[day] ?: return@LaunchedEffect; scroll.animateScrollTo((a.first + a.second / 2 - wide / 2).toInt().coerceAtLeast(0), Weight.fade()) }
    Row(Modifier.horizontalScroll(scroll).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) {
        if (all) Chip(L("All"), selected = day == null) { pick(null) }
        for (d in days) Chip(label(d), Modifier.onGloballyPositioned { at[d] = it.positionInParent().x to it.size.width }, selected = day == d) { pick(d) }
    }
}
