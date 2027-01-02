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
import androidx.compose.ui.input.pointer.pointerInput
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
import coil3.compose.AsyncImage
import com.adityavaidya.chili.app.trips.Room
import com.adityavaidya.chili.app.trips.TripPoint
import com.adityavaidya.chili.app.trips.WorldRect
import com.adityavaidya.chili.kit.map.AppleMap
import kotlin.math.max
import kotlin.math.min

/* The pieces Passport's pages share: CountBars, SpotTile, AreaMap, MapTile and Pairs (CountBars.swift, SpotTile.swift, AreaMap.swift). */

// MARK: One bar for each day, month or time of day

/** A bar that isn't the busiest. Ink, not a weaker red: half a red is pink on cream. */
val quietBar: Color @Composable get() = Ember.ink.copy(alpha = 0.28f)

/** [grown]: 0 before it has come up, 1 after. None at all is a thin line. */
@Composable
fun CountBar(n: Int, top: Int, height: Float, modifier: Modifier = Modifier, tint: Color = Ember.yes, corner: Float = 10f, grown: Float = 1f) {
    val whole = if (n == 0) 4f else max(8f, height * n / max(1, top)); val r = if (n == 0) 2f else min(corner, 6 + height * n / max(1, top) / 4)
    Box(modifier.fillMaxWidth().height((4 + (whole - 4) * grown).coerceAtLeast(1f).dp).background(if (n == 0) Ember.ink.copy(alpha = 0.16f) else tint, corner(r)))
}

/** The chart is always the same height: the most fills it and the rest are to that scale, so three visits and sixty take the same room. [open]: what each bar opens; without it the whole chart is one picture. */
@Composable
fun CountBars(counts: List<Int>, names: List<String>, label: String, modifier: Modifier = Modifier, full: List<String>? = null, on: (Int) -> Boolean = { false }, height: Float = 150f, open: ((Int) -> Page)? = null) {
    val top = max(1, counts.maxOrNull() ?: 1); var up by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { up = true }
    val grown by animateFloatAsState(if (up) 1f else 0f, Weight.settle(), label = "bars")
    val pages = LocalPages.current; val d = LocalDensity.current; val said = counts.indices.joinToString("; ") { "${(full ?: names)[it]}, ${counts[it]}" }
    CompositionLocalProvider(LocalDensity provides Density(d.density, min(d.fontScale, 1.2f))) {
        Row(modifier.fillMaxWidth().heightIn(min = (height + 60).dp).then(if (open == null) Modifier.clearAndSetSemantics { contentDescription = label; stateDescription = said } else Modifier), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
            counts.indices.forEach { i ->
                val one = "${(full ?: names)[i]}, ${counts[i]}"
                Column(Modifier.weight(1f).then(if (open != null && counts[i] > 0) Modifier.pressable { pages.push(open(i)) } else Modifier).then(if (open != null) Modifier.clearAndSetSemantics { contentDescription = one } else Modifier), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    Text("${counts[i]}", style = TypoStep.Group.style.copy(fontFeatureSettings = "tnum"), color = if (counts[i] == 0) Ember.ink2 else Ember.ink, maxLines = 1, softWrap = false)
                    CountBar(counts[i], top, height, tint = if (on(i)) Ember.yes else quietBar, grown = grown)
                    Text(names[i], style = scaled(13f, if (on(i)) FontWeight.SemiBold else FontWeight.Normal, 1.25f), color = if (on(i)) Ember.ink else Ember.ink2, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Visible)
                }
            }
        }
    }
}

// MARK: A place as one picture

/** The photo a page was given for a place: off this phone, or off the web. */
data class TilePhoto(val local: String? = null, val remote: String? = null) { val model: Any? get() = local?.let { Photos.file(it) } ?: remote }

/** Darker towards the foot, from where the words start (PhotoShade). */
fun photoShade(from: Float): Brush = Brush.verticalGradient(max(0f, from - 0.28f) to Color.Transparent, min(0.96f, from + 0.08f) to Color.Black.copy(alpha = 0.5f), 1f to Color.Black.copy(alpha = 0.78f))

/**
 * A place's photo with the name on it, or its street over its kind's colour. No white under it and no second card round it. The words
 * start on one line at the left, and a long name takes the room it needs. [given]: only this photo, or none, for a page other people see.
 */
@Composable
fun SpotTile(place: Place, modifier: Modifier = Modifier, line: String? = null, strong: String? = null, quote: String? = null, height: Dp = 252.dp, step: TypoStep = TypoStep.Large, given: TilePhoto? = null, lead: (@Composable () -> Unit)? = null) {
    val d = LocalDensity.current; var words by remember { mutableIntStateOf(0) }; var tall by remember { mutableIntStateOf(0) }
    val photo: Any? = if (given != null) given.model else ownPhotoFile(place)?.let { Photos.file(it) }
    Box(modifier.fillMaxWidth().clip(corner(Corner.hero)).onSizeChanged { tall = it.height }.semantics(mergeDescendants = true) {}) {
        val foot = with(d) { (tall - words).coerceAtLeast(0).toDp() }
        when {
            photo != null -> { AsyncImage(photo, null, Modifier.matchParentSize(), contentScale = ContentScale.Crop); Box(Modifier.matchParentSize().background(photoShade(if (tall > 0) (tall - words) / tall.toFloat() else 0.6f))) }
            place.hasStreet && com.adityavaidya.chili.kit.map.MapKitToken.on != false && words > 0 && tall > 0 -> Column(Modifier.matchParentSize()) { StreetMap(place, Modifier.fillMaxWidth().height(foot)); KindLight(place.experience, Modifier.fillMaxWidth().weight(1f)) }
            else -> KindLight(place.experience, Modifier.matchParentSize())
        }
        // A street needs some room over the words, a photo a little less.
        Column(Modifier.fillMaxWidth().heightIn(min = height).padding(top = 96.dp), Arrangement.Bottom) {
            Column(Modifier.fillMaxWidth().onSizeChanged { words = it.height }.padding(16.dp), Arrangement.spacedBy(4.dp)) {
                lead?.let { Box(Modifier.padding(bottom = 4.dp)) { it() } }
                FullName(place.name, step = step, color = Ember.paper)
                line?.let { Text(it, style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.88f)) }
                strong?.let { Text(it, style = Typo.headline, color = Ember.paper) }
                quote?.let { Text("\u201C$it\u201D", Modifier.padding(top = 4.dp), style = Typo.body, color = Ember.paper) }
            }
        }
    }
}

/** A verdict on a picture: its mark and its words on paper, so it reads over a photo and over a street. */
@Composable
fun VerdictPill(rating: Rating, more: String? = null) = Row(Modifier.background(Ember.paper, corner(Corner.tile)).padding(start = 4.dp, end = 12.dp, top = 4.dp, bottom = 4.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
    RatingMark(rating, 26.dp); Text(listOfNotNull(rating.word, more).joinToString(", "), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Theme.inkOnLight)
}

// MARK: A city or an area, as a picture of its map

/** Where they were, for a map. */
val List<Visit>.points: List<TripPoint> get() = mapNotNull { v -> v.place.takeIf { it.hasStreet }?.let { TripPoint(it.lat, it.lng) } }

/**
 * Framed on the places someone went to there, and never one far off (AreaMap.draw). Apple's name is at its foot, so nothing is laid over the
 * bottom left. [city]: a whole city is drawn from further off.
 */
@Composable
fun AreaMap(at: List<TripPoint>, modifier: Modifier = Modifier, city: Boolean = false) = BoxWithConstraints(modifier.background(Theme.ground).background(Ember.wash)) {
    if (at.isEmpty() || maxWidth < 40.dp || maxHeight < 40.dp) return@BoxWithConstraints
    val w = maxWidth.value; val h = maxHeight.value
    val r = remember(at, w, h, city) { areaFrame(at, w, h, city).region }
    AppleMap(emptyList(), LocalDark.current, Modifier.fillMaxSize(), start = r, still = true)
    // The web page under it would take the touches that open the tile or scroll the page: they stop here, and what holds the map gets them.
    Box(Modifier.matchParentSize().pointerInput(Unit) {})
}
private fun areaFrame(at: List<TripPoint>, w: Float, h: Float, city: Boolean): WorldRect {
    val p = framed(at.map { it.lat to it.lng }).map { at[it] }; val least = if (city) 0.14 else 0.012
    val a = p.minOf { it.lat }; val b = p.maxOf { it.lat }; val x = p.minOf { it.lng }; val y = p.maxOf { it.lng }
    val r = WorldRect.of(com.adityavaidya.chili.kit.map.MapRegion((a + b) / 2, (x + y) / 2, max(least, (b - a) * 1.35), max(least, (y - x) * 1.35)))
    // All of it in view, in the shape of the picture.
    val k = max(r.w / w, r.h / h); return WorldRect(r.midX - w * k / 2, r.midY - h * k / 2, w * k, h * k)
}
/** One a long way out of town would shrink the whole city to a dot, so it's left out of the frame: further than 15 km from the middle, and more than four times as far as most. */
fun framed(all: List<Pair<Double, Double>>): List<Int> {
    if (all.size <= 3) return all.indices.toList()
    fun middle(v: List<Double>) = v.sorted()[v.size / 2]
    val c = middle(all.map { it.first }) to middle(all.map { it.second }); val far = all.map { metres(c, it) }; val limit = max(15_000.0, middle(far) * 4)
    return all.indices.filter { far[it] <= limit }
}
/** Metres between two points on the ground (PastRules.metres). */
fun metres(a: Pair<Double, Double>, b: Pair<Double, Double>): Double {
    val r = Math.PI / 180; val la = (b.first - a.first) * r; val lo = (b.second - a.second) * r
    val h = Math.sin(la / 2).let { it * it } + Math.cos(a.first * r) * Math.cos(b.first * r) * Math.sin(lo / 2).let { it * it }
    return 2 * 6_371_000 * Math.asin(Math.sqrt(min(1.0, h)))
}

/**
 * A city or an area to tap: its map, and its name on Chili's red under it. [narrow]: two side by side, the end goes on the map, so the
 * name has the whole width.
 */
@Composable
fun MapTile(at: List<TripPoint>, title: String, modifier: Modifier = Modifier, line: String? = null, step: TypoStep = TypoStep.Title, map: Dp = 140.dp, pro: Boolean = false, city: Boolean = false, narrow: Boolean = false, end: (@Composable () -> Unit)? = null) {
    val open = mapsOpen; val aside = narrow && open
    Box(modifier.fillMaxWidth().clip(corner(Corner.card)).semantics(mergeDescendants = true) {}) {
        KindLight(Experience.Restaurant, Modifier.matchParentSize().padding(top = if (open) map else 0.dp))
        Column {
            if (open) Box(Modifier.fillMaxWidth().height(map)) { AreaMap(at, Modifier.fillMaxSize(), city); if (narrow && end != null) Box(Modifier.align(Alignment.TopEnd).padding(12.dp)) { end() } }
            Row(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    FullName(title, step = step, color = Ember.paper)
                    line?.let { Text(it, style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.88f)) }
                    if (pro) ProPill()
                }
                if (!aside && end != null) CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides Ember.paper) { end() }
            }
        }
    }
}

/** Two by two, each pair as tall as the taller one, and one left over takes the whole width. One above the other at the largest text sizes. */
@Composable
fun <T> Pairs(items: List<T>, modifier: Modifier = Modifier, tile: @Composable (T, Modifier) -> Unit) {
    val across = if (LocalDensity.current.fontScale >= 1.6f) 1 else 2
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        items.chunked(across).forEach { PairRow(it, tile) }
    }
}
/** Side by side, the shorter ones as tall as the tallest: [content] gives each one that height as its least. */
@Composable
private fun <T> PairRow(items: List<T>, tile: @Composable (T, Modifier) -> Unit) {
    var tall by remember(items) { mutableIntStateOf(0) }; val d = LocalDensity.current
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.Top) { items.forEach { tile(it, Modifier.weight(1f).onSizeChanged { s -> if (s.height > tall) tall = s.height }.heightIn(min = with(d) { tall.toDp() })) } }
}

/** Plays something. [onMap]: on a map, where paper would be lost. */
@Composable
fun PlayDisc(side: Dp = 44.dp, onMap: Boolean = false) = Box(Modifier.size(side).background(if (onMap) Ember.yes else Ember.paper, CircleShape), Alignment.Center) {
    Icon(sf("play.fill"), null, Modifier.size(side * 0.5f), tint = if (onMap) Ember.paper else Theme.inkOnLight)
}
