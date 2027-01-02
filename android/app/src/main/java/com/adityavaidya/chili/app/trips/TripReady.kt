package com.adityavaidya.chili.app.trips

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.progressBarRangeInfo
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.setProgress
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.FirstName
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Capsule
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.FaceStack
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.Flow
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalDismiss
import com.adityavaidya.chili.kit.SearchField
import com.adityavaidya.chili.kit.SheetFor
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.plate
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.sf
import kotlinx.coroutines.delay
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.roundToInt

/** Text this big gets one thing a row (isAccessibilitySize: past iOS's largest ordinary size). */
internal val bigText: Boolean @Composable get() = LocalDensity.current.fontScale >= 1.5f

/** "Is this right?": what Chili understood, and what they want out of it, before anything is looked for (TripReady.swift). */
@Composable
fun TripReady(maker: TripMaker, map: AppleMapControl) {
    val t = maker.found ?: return
    var placing by remember { mutableStateOf<TripFixed?>(null) }
    val zone = t.cities.firstOrNull()?.zone ?: ZoneId.systemDefault(); val big = bigText
    // What the days are built around: tables, and anything that fills half a day. A half-hour call isn't worth a line.
    val told = t.fixed.filter { !it.stay && (it.table || it.days != null || TripFit.long(it)) }.sortedBy { it.start }
    Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
        if (maker.leftOut.isNotEmpty()) Text(L("Not in this trip: %@. Chili plans one country at a time.", com.adityavaidya.chili.core.Facts.andList(maker.leftOut.map { it.shown })), style = Typo.body, color = Ember.ink)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            val nights = TripCalendar.legs(t)
            // Three names side by side is what fits, and only nights they gave themselves can move.
            if (!maker.fromCalendar && nights.size in 2..3 && nights.any { it.nights > 1 } && !big) TripNightsBar(nights) { a, b -> maker.move(a, b) }
            for (l in legs(t)) TripCityCard(l.first, TripWords.span(l.second, l.third), told.filter { e -> e.at?.let { near(it, l.first, 25.0) } ?: false }, small = nights.size > 1 && !big)
        }
        // Right under what it's about: at the end of the page it sat behind "Build my trip". Half the page's gap on either side.
        Box(Modifier.fillMaxWidth().layout { m, c -> val p = m.measure(c); val g = 12.dp.roundToPx(); layout(p.width, p.height - 2 * g) { p.place(0, -g) } }.heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Change it"), chevron = false) { maker.change() } }
        if (told.isNotEmpty()) Column {
            for (e in told) { EventRow(e, zone, t.cities.firstOrNull()) { placing = e }; if (e.id != told.last().id) Hairline(Modifier.padding(start = 40.dp)) }
        }
        val k = remember(t.country) { TripWords.taste(TripTaste.read(TripMaker.history(), t.country), t.country) }
        if (k != null) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(k.first, style = Typo.headline, color = Ember.ink); Text(k.second, style = Typo.body, color = Ember.ink2) }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(L("What are you after?"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            Flow {
                for (s in listOf(TripSlot.morning, TripSlot.lunch, TripSlot.evening, TripSlot.late)) Chip(TripWords.slot(s, null), selected = s in maker.slots) {
                    // The last one stays: a trip of nothing isn't one.
                    if (s in maker.slots) { if (maker.slots.size > 1) maker.slots -= s } else maker.slots += s
                }
            }
        }
    }
    SheetFor(placing, { placing = null }) { e -> TripWhereSheet(e, t.nights[TripDay.of(e.start, zone)] ?: t.cities.firstOrNull(), map) { maker.put(e.id, it) } }
}
private fun near(p: TripPoint, c: TripCity, km: Double) = c.point?.let { TripCalendar.km(p.lat, p.lng, it.lat, it.lng) < km } ?: false
private fun legs(t: TripFound): List<Triple<TripCity, TripDay, TripDay>> {
    val out = TripCalendar.legs(t).map { Triple(it.city, it.from, it.from.adding(it.nights)) }.toMutableList()
    val c = t.cities.lastOrNull(); val l = t.last
    // Flying home from a city they don't sleep in.
    if (c != null && l != null && out.none { it.first == c }) out += Triple(c, l, l)
    if (l != null && out.isNotEmpty() && out.last().third > l) out[out.size - 1] = out.last().copy(third = l)
    return out
}
@Composable
private fun EventRow(e: TripFixed, zone: ZoneId, city: TripCity?, place: () -> Unit) = Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp)) {
    Box(Modifier.width(24.dp), Alignment.Center) { Glyph(sf("calendar"), 18f, Ember.ink2) }
    val day = TripDay.of(e.start, zone).weekdayName
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        Text(e.name, style = Typo.headline, color = Ember.ink)
        Text(e.days?.let { TripWords.span(it.firstOrNull() ?: TripDay.of(e.start, zone), it.lastOrNull()) } ?: if (e.table) L("Already booked, %@ at %@", day, TripWords.time(e.start, city)) else L("%@, %@ to %@", day, TripWords.time(e.start, city), TripWords.time(e.end, city)),
            style = Typo.secondary, color = Ember.ink2)
        if (e.at == null) Box(Modifier.heightIn(min = 44.dp), Alignment.CenterStart) { TextLink(L("Where is it?")) { place() } }
    }
}

/** Every city as wide as its nights, and a handle between two of them to move one over. */
@Composable
fun TripNightsBar(legs: List<TripCalendar.Leg>, move: (Int, Int) -> Unit) = BoxWithConstraints(Modifier.fillMaxWidth().height(76.dp)) {
    val least = 92f; val gap = 20f; val room = maxWidth.value - gap * (legs.size - 1); val spare = legs.sumOf { it.nights - 1 }
    val one = max(0f, room - least * legs.size) / max(1, spare); val go by rememberUpdatedState(move)
    val context = LocalContext.current; val nights = legs.map { it.nights }
    var last by remember { mutableStateOf(nights) }
    LaunchedEffect(nights) { if (nights != last) { last = nights; Haptics.play(context, Feel.Selection) } }
    Row {
        legs.forEachIndexed { i, l ->
            val w by animateDpAsState((least + one * (l.nights - 1)).dp, Weight.settle(), label = "nights")
            Column(Modifier.width(w).fillMaxHeight().quiet(corner(Corner.small)).padding(horizontal = 12.dp).semantics(mergeDescendants = true) { }, Arrangement.spacedBy(4.dp, Alignment.CenterVertically)) {
                Text(l.city.shown, style = Typo.headline, color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                Text(L("%lld nights", l.nights), style = Typo.secondary, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            }
            if (i < legs.size - 1) Box(Modifier.width(gap.dp).fillMaxHeight()
                .pointerInput(i, one) {
                    var x = 0f; var moved = 0
                    detectHorizontalDragGestures(onDragStart = { x = 0f; moved = 0 }) { c, d ->
                        c.consume(); x += d / density
                        val n = (x / max(24f, one)).roundToInt()
                        if (n != moved) { go(i, n - moved); moved = n }
                    }
                }
                .semantics {
                    contentDescription = L("Nights in %@", l.city.shown)
                    progressBarRangeInfo = ProgressBarRangeInfo(l.nights.toFloat(), 1f..(l.nights + legs[i + 1].nights - 1).toFloat().coerceAtLeast(1.01f))
                    setProgress { v -> go(i, if (v > l.nights) 1 else -1); true }
                }, Alignment.Center) { Box(Modifier.size(4.dp, 28.dp).background(Ember.ink, Capsule)) }
        }
    }
}

/** One city: where it is, what's waiting for them there, and who has been. `small`: one of several, its map beside the words. */
@Composable
private fun TripCityCard(city: TripCity, dates: String, events: List<TripFixed>, small: Boolean) {
    fun close(p: Place, km: Double) = p.lat != 0.0 && near(TripPoint(p.lat, p.lng), city, km)
    val hits = Store.wantToGo.filter { close(it, 25.0) }
    // Friends who've eaten there, latest first. That they've been, never what they said.
    val friends = Store.friendVisits.filter { close(it.place, 25.0) }.sortedByDescending { it.visitDate }.map { it.friend }.distinctBy { it.id }
    val shape = corner(Corner.card)
    val words = @Composable { m: Modifier ->
        Column(m.padding(16.dp), Arrangement.spacedBy(4.dp)) {
            Text(city.shown, style = TypoStep.Group.style, color = Ember.ink)
            Text(dates, style = Typo.secondary, color = Ember.ink2)
            hits.firstOrNull()?.let { h -> Text(if (hits.size == 1) L("%@ is on your hit list.", h.name) else L("%@ and %lld more on your hit list.", h.name, hits.size - 1), style = Typo.secondary, color = Ember.ink2) }
            friends.firstOrNull()?.let { f ->
                Row(Modifier.padding(top = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    FaceStack(friends, 24.dp)
                    Text(when (friends.size) { 1 -> L("%@ has been.", FirstName.of(f.name)); 2 -> L("%@ and %@ have been.", FirstName.of(f.name), FirstName.of(friends[1].name)); else -> L("%lld friends have been.", friends.size) }, style = Typo.secondary, color = Ember.ink2)
                }
            }
        }
    }
    val map = @Composable { m: Modifier -> city.point?.takeIf { com.adityavaidya.chili.app.passport.mapsOpen }?.let { CityCardMap(it, hits.filter { h -> close(h, 12.0) }.take(12), events, small, m) } }
    if (small && com.adityavaidya.chili.app.passport.mapsOpen) Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min).heightIn(min = 96.dp).plate(shape).clip(shape)) { Aside(Modifier.width(112.dp).fillMaxHeight()) { map(Modifier.fillMaxSize()) }; words(Modifier.weight(1f)) }
    else Column(Modifier.fillMaxWidth().plate(shape).clip(shape)) { map(Modifier.fillMaxWidth().height(132.dp)); words(Modifier.fillMaxWidth()) }
}
/** Beside words that set the height: it's never asked how tall it would like to be, which a map can't answer (Compose crashes). */
@Composable
private fun Aside(modifier: Modifier, content: @Composable () -> Unit) = androidx.compose.ui.layout.Layout(content, modifier, object : androidx.compose.ui.layout.MeasurePolicy {
    override fun androidx.compose.ui.layout.MeasureScope.measure(measurables: List<androidx.compose.ui.layout.Measurable>, constraints: androidx.compose.ui.unit.Constraints): androidx.compose.ui.layout.MeasureResult {
        val l = measurables.map { it.measure(constraints) }; return layout(l.maxOfOrNull { it.width } ?: constraints.minWidth, l.maxOfOrNull { it.height } ?: constraints.minHeight) { l.forEach { it.place(0, 0) } } }
    override fun androidx.compose.ui.layout.IntrinsicMeasureScope.minIntrinsicHeight(measurables: List<androidx.compose.ui.layout.IntrinsicMeasurable>, width: Int) = 0
    override fun androidx.compose.ui.layout.IntrinsicMeasureScope.maxIntrinsicHeight(measurables: List<androidx.compose.ui.layout.IntrinsicMeasurable>, width: Int) = 0
})
@Composable
private fun CityCardMap(centre: TripPoint, hits: List<Place>, events: List<TripFixed>, small: Boolean, modifier: Modifier) {
    val c = stagePaint(); var size by remember { mutableStateOf<Room?>(null) }
    // Its size is asked for after it's laid out: beside the words it's as tall as they are.
    Box(modifier.then(Measured { size = it })) {
        val s = size ?: return@Box
        val at = hits.map { TripPoint(it.lat, it.lng) } + events.mapNotNull { it.at }
        val r = if (at.isEmpty()) WorldRect.across(centre, 5_000.0, s) else WorldRect.fit(at, s, if (small) 24f else 32f, 48f, max(40f, s.w - if (small) 48 else 64), max(20f, s.h - 72))
        TripStage(hits.map { Stage.pin("h|${it.id}", TripPoint(it.lat, it.lng), PinFace.Want(it.experience), 30f, c) } + events.map { Stage.event(it, 32f, c) }, emptyList(), r, Modifier.matchParentSize())
    }
}

/** An event that doesn't say where it is: asked once. They type it; nothing about the event itself is looked up. */
@Composable
private fun ColumnScope.TripWhereSheet(event: TripFixed, city: TripCity?, map: AppleMapControl, done: (TripPoint) -> Unit) {
    var query by remember { mutableStateOf("") }; var found by remember { mutableStateOf<List<ApplePlace>>(emptyList()) }; var none by remember { mutableStateOf(false) }
    val dismiss = LocalDismiss.current
    LaunchedEffect(query) {
        val q = query.trim()
        if (q.length < 2) { found = emptyList(); none = false; return@LaunchedEffect }
        delay(400)
        // Around the city, never around the event.
        found = map.find(q, city?.point); none = found.isEmpty()
    }
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        TripHead(L("Where is it?"), L("Then there can be a good café close to %@.", event.name))
        SearchField(query, { query = it }, L("A hotel, a place or a street"))
        Column {
            for (m in found) Column(Modifier.rowPress { done(TripPoint(m.lat, m.lng)); dismiss() }) {
                Column(Modifier.fillMaxWidth().heightIn(min = 64.dp), Arrangement.Center) { TwoLines(m.name, m.address.takeIf { it.isNotEmpty() && it != m.name }) }
                Hairline()
            }
            if (none) Text(L("Nothing by that name there. Try its street."), style = Typo.secondary, color = Ember.ink2)
        }
        Text(L("Apple Maps looks up what you type. Your calendar and your answer stay on this phone."), style = Typo.secondary, color = Ember.ink2)
        Spacer(Modifier.height(0.dp))
    }
}
