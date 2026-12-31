package com.adityavaidya.chili.app.trips

import android.graphics.Bitmap
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Photos
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.art.PinArt
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.max
import kotlin.math.tan

/** A stretch of the world as Apple's maps lay it out (MKMapRect), but the whole world is 1 wide. */
data class WorldRect(val x: Double, val y: Double, val w: Double, val h: Double) {
    val midX get() = x + w / 2; val midY get() = y + h / 2
    fun holds(p: WorldPoint) = p.x >= x && p.x <= x + w && p.y >= y && p.y <= y + h
    val region: MapRegion get() { val a = WorldPoint(x, y).place; val b = WorldPoint(x + w, y + h).place; val m = WorldPoint(midX, midY).place; return MapRegion(m.lat, m.lng, abs(a.lat - b.lat), w * 360) }
    companion object {
        fun around(p: List<WorldPoint>): WorldRect { val x = p.minOf { it.x }; val y = p.minOf { it.y }; return WorldRect(x, y, p.maxOf { it.x } - x, p.maxOf { it.y } - y) }
        fun of(r: MapRegion): WorldRect { val a = TripPoint(r.lat + r.dLat / 2, r.lng - r.dLng / 2).world; val b = TripPoint(r.lat - r.dLat / 2, r.lng + r.dLng / 2).world; return WorldRect(a.x, a.y, b.x - a.x, b.y - a.y) }
        /** So many metres across, whatever the shape, filled out to the shape of the screen. */
        fun across(c: TripPoint, metres: Double, size: Room): WorldRect { val k = metres * perMetre(c.lat) / minOf(size.w, size.h); val p = c.world; return WorldRect(p.x - size.w * k / 2, p.y - size.h * k / 2, size.w * k, size.h * k) }
        /** These places inside the clear part of a map this big, never closer than a neighbourhood (PinFrame.rect). */
        fun fit(p: List<TripPoint>, size: Room, x: Float, y: Float, w: Float, h: Float): WorldRect {
            if (p.isEmpty() || size.w <= 0 || size.h <= 0) return WorldRect(0.0, 0.0, 1.0, 1.0)
            val b = around(p.map { it.world }); val closest = 2_400 * perMetre(p[0].lat) / w
            val k = maxOf(b.w / w, b.h / h, closest)
            return WorldRect(b.midX - (x + w / 2) * k, b.midY - (y + h / 2) * k, size.w * k, size.h * k)
        }
        fun perMetre(lat: Double) = 1 / (40_075_016.686 * cos(lat * PI / 180))
    }
}
data class WorldPoint(val x: Double, val y: Double) { val place: TripPoint get() = TripPoint(atan(sinh(PI * (1 - 2 * y))) * 180 / PI, x * 360 - 180) }
private fun sinh(v: Double) = (exp(v) - exp(-v)) / 2
val TripPoint.world: WorldPoint get() { val s = lat.coerceIn(-85.0, 85.0) * PI / 180; return WorldPoint((lng + 180) / 360, (1 - ln(tan(s) + 1 / cos(s)) / PI) / 2) }
/** A size in points. */
data class Room(val w: Float, val h: Float)

/** A gentle bow from one city to the next, not a ruler's line. */
fun tripWay(a: TripPoint, b: TripPoint): List<TripPoint> {
    val p = a.world; val q = b.world; val cx = (p.x + q.x) / 2 + (q.y - p.y) * 0.18; val cy = (p.y + q.y) / 2 - (q.x - p.x) * 0.18
    return (0..48).map { i -> val t = i / 48.0; val u = 1 - t; WorldPoint(u * u * p.x + 2 * u * t * cx + t * t * q.x, u * u * p.y + 2 * u * t * cy + t * t * q.y).place }
}

@Serializable
data class StageMark(
    val id: String, val kind: String, val at: List<Double>, val sig: String,
    /** What a tap on it says back. Empty: it isn't touched. */
    val tap: String = "", val label: String = "", val color: String = "", val hid: Boolean = false, val on: Boolean = false,
    /** Milliseconds until it lands. -1: it's simply there. */
    val wait: Long = -1,
    val art: String = "", val w: Float = 0f, val h: Float = 0f, val below: Float = 0f,
    val there: Boolean = true, val pulse: Boolean = false, val name: String = "", val ground: String = "", val ink: String = "",
    val plane: Boolean = false, val turn: Double = 0.0,
    /** A mark in the pin's head: "calendar" or "bed". */
    val glyph: String = "", val head: Float = 0f, val above: Float = 0f,
)
@Serializable
data class StageLine(val id: String, val points: List<List<Double>>, val n: Int, val color: String, val alpha: Double = 1.0, val width: Double = 6.0, val dash: List<Double> = emptyList(), val fill: Boolean = false, val sig: String = id)
@Serializable private data class StagePicture(val marks: List<StageMark>, val lines: List<StageLine>)

/** The colours the map's own page draws with. */
class StagePaint(val ember: String, val ink: String, val ground: String, val dark: Boolean)
@Composable
fun stagePaint(): StagePaint = StagePaint(hex(Ember.ember), hex(Ember.ink), hex(Theme.ground), LocalDark.current)
private fun hex(c: Color) = "#%06X".format(c.toArgb() and 0xFFFFFF)

object Stage {
    fun dot(id: String, p: TripPoint, c: StagePaint, wait: Long = -1, hid: Boolean = false, tap: String = "", label: String = "") =
        StageMark(id, "dot", listOf(p.lat, p.lng), "dot|$tap|${c.dark}", tap = tap, label = label, color = c.ember, wait = wait, hid = hid)
    fun stop(id: String, p: TripPoint, c: StagePaint, name: String = "", there: Boolean = true, pulse: Boolean = false, tap: String = "") =
        StageMark(id, "stop", listOf(p.lat, p.lng), "stop|$name|$there|$pulse|$tap|${c.dark}", tap = tap, label = name, color = c.ember, there = there, pulse = pulse, name = name, ground = c.ground, ink = c.ink)
    /** A pin standing on its spot. `photo`: the picture in its head. */
    fun pin(id: String, p: TripPoint, face: PinFace, size: Float, c: StagePaint, photo: Bitmap? = null, wait: Long = -1, tap: String = "", label: String = "", on: Boolean = false, glyph: String = "", name: String = ""): StageMark {
        val art = if (photo == null) PinArt.dataUrl(face, size, c.dark) else photoUrl(id, face, size, c.dark, photo)
        return StageMark(id, "pin", listOf(p.lat, p.lng), "pin|$face|$size|${c.dark}|$tap|${photo != null}|$glyph|$name", tap = tap, label = label, wait = wait, on = on, art = art, w = size * 2, h = PinArt.height(size) + PinArt.ABOVE + PinArt.BELOW, below = PinArt.BELOW,
            glyph = glyph, head = size, above = PinArt.ABOVE, name = name, ground = c.ground, ink = c.ink)
    }
    /** Something from their calendar: paper, so it never reads as a place Chili picked (TripEventPin). */
    fun event(e: TripFixed, size: Float, c: StagePaint, tap: String = ""): StageMark =
        pin("e|${e.id}", e.at!!, PinFace.Paper, size, c, tap = tap, label = e.name, glyph = if (e.stay) "bed" else "calendar")
    /** What travels between two cities: a plane when it's far, a dot when it's a train ride. */
    fun go(p: TripPoint, c: StagePaint, plane: Boolean, turn: Double) = StageMark("go", "go", listOf(p.lat, p.lng), "go|$plane", color = c.ember, w = if (plane) 34f else 14f, plane = plane, turn = turn)
    fun way(id: String, p: List<TripPoint>, c: StagePaint, n: Int = p.size, dotted: Boolean = true) =
        StageLine(id, p.map { listOf(it.lat, it.lng) }, n, c.ink, width = if (dotted) 6.0 else 3.0, dash = if (dotted) listOf(0.1, 12.0) else emptyList(), sig = "$id|${p.size}|${c.dark}|$dotted")

    private val urls = android.util.LruCache<String, String>(80)
    private fun photoUrl(id: String, face: PinFace, s: Float, dark: Boolean, photo: Bitmap): String {
        val k = "$id|$face|$s|$dark"
        urls.get(k)?.let { return it }
        val out = java.io.ByteArrayOutputStream()
        PinArt.picture(face, s, dark, 3f, photo, id).compress(Bitmap.CompressFormat.PNG, 100, out)
        return ("data:image/png;base64," + android.util.Base64.encodeToString(out.toByteArray(), android.util.Base64.NO_WRAP)).also { urls.put(k, it) }
    }
    internal val script: String by lazy { ChiliApp.instance.assets.open("mapkit/trip.js").bufferedReader().readText() }
}

/** Their own photos for a trip's pins, cut small and kept, so the build and the day cards don't load twice (TripFaces). */
object TripFaces {
    private val done = mutableStateMapOf<String, Bitmap>()
    fun ready(id: String): Bitmap? = done[id]
    suspend fun load(id: String, file: String) {
        if (id in done) return
        withContext(Dispatchers.IO) {
            val f = Photos.file(file); if (!f.exists()) return@withContext null
            val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
            android.graphics.BitmapFactory.decodeFile(f.path, o)
            var n = 1; while (minOf(o.outWidth, o.outHeight) / (n * 2) >= 168) n *= 2
            android.graphics.BitmapFactory.decodeFile(f.path, android.graphics.BitmapFactory.Options().apply { inSampleSize = n })
        }?.let { done[id] = it }
    }
}

/** Who moves the map. Page: two fingers zoom it and a tap picks, while one finger still scrolls the page it's on. */
enum class Hands { None, Page, Full }

/**
 * Apple's map with a trip on it. The marks and lines are Compose state like anything else; the map's page keeps what's already
 * there. `rect`: what to look at. `moves`: how it gets there. `version`: goes up to look there again.
 */
@Composable
fun TripStage(
    marks: List<StageMark>, lines: List<StageLine>, rect: WorldRect?, modifier: Modifier = Modifier, moves: Boolean = false, control: AppleMapControl = remember { AppleMapControl() },
    top: Dp = 0.dp, bottom: Dp = 0.dp, hands: Hands = Hands.None, version: Int = 0,
    onTap: (String) -> Unit = {}, onRect: (WorldRect) -> Unit = {},
) = BoxWithConstraints(modifier) {
    val w = maxWidth.value; val pick by rememberUpdatedState(onTap); val tell by rememberUpdatedState(onRect); val all by rememberUpdatedState(marks)
    var seen by remember { mutableStateOf<WorldRect?>(null) }
    val now by rememberUpdatedState(seen ?: rect)
    AppleMap(emptyList(), LocalDark.current, Modifier.fillMaxSize(), control, topInset = top, bottomInset = bottom, onTap = { pick(it) }, onRegion = { val r = WorldRect.of(it); seen = r; tell(r) }, still = hands != Hands.Full)
    LaunchedEffect(control) { control.run(Stage.script); if (hands == Hands.Full) control.run("chiliTrip.hands(true,true)") }
    LaunchedEffect(marks, lines) { control.run("chiliTrip.set(${Json.encodeToString(StagePicture(marks, lines))})") }
    LaunchedEffect(rect, version) { if (rect != null) control.run(look(rect, moves)) }
    // The web page under it would take every touch, also the ones that scroll the page around it: they stop here instead.
    if (hands != Hands.Full) Box(Modifier.fillMaxSize().then(if (hands == Hands.None) Modifier.pointerInput(Unit) { } else Modifier
        .pointerInput(w) {
            detectTapGestures { at ->
                val r = now ?: return@detectTapGestures; val k = r.w / w; val x = at.x / density; val y = at.y / density
                all.lastOrNull { m ->
                    if (m.tap.isEmpty() || m.hid) return@lastOrNull false
                    val p = TripPoint(m.at[0], m.at[1]).world; val dx = abs((p.x - r.x) / k - x); val dy = (p.y - r.y) / k - y
                    if (m.kind == "pin") dx < 22 && dy > -8 && dy < PinArt.height(m.head) + 4 else dx < 22 && abs(dy) < 22
                }?.let { pick(it.tap) }
            }
        }
        .pointerInput(w) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false)
                do {
                    val e = awaitPointerEvent()
                    if (e.changes.count { it.pressed } > 1) {
                        val zoom = e.calculateZoom(); val pan = e.calculatePan(); val c = e.calculateCentroid(useCurrent = false); val r = now
                        if (r != null && c.isSpecified && (zoom != 1f || pan != Offset.Zero)) {
                            // What's under the fingers stays under them.
                            val k = r.w / w; val k2 = (k / zoom).coerceIn(1e-9, 1.0 / w); val cx = c.x / density; val cy = c.y / density
                            val n = WorldRect(r.x + cx * k - (cx + pan.x / density) * k2, r.y + cy * k - (cy + pan.y / density) * k2, r.w * k2 / k, r.h * k2 / k)
                            seen = n; control.run(look(n, false))
                        }
                        e.changes.forEach { it.consume() }
                    }
                } while (e.changes.any { it.pressed })
            }
        }))
}
private fun look(r: WorldRect, moves: Boolean) = "chiliTrip.rect(${r.x},${r.y},${r.w},${r.h},$moves)"

/** The ones with room for their picture, in the order given. No head over another: the rest stay dots. */
internal fun <T> pictured(all: List<T>, at: (T) -> TripPoint, perPoint: Double, pin: Float, taken: List<WorldPoint> = emptyList(), first: (T) -> Boolean = { false }): Set<T> {
    val had = taken.toMutableList(); val out = LinkedHashSet<T>()
    for (x in all.filter(first) + all.filterNot(first)) {
        val p = at(x).world
        if (!first(x) && had.any { abs(it.x - p.x) < pin * perPoint && abs(it.y - p.y) < PinArt.height(pin) * 0.9 * perPoint }) continue
        had += p; out += x
    }
    return out
}
val TripSpot.point: TripPoint get() = TripPoint(lat, lng)

/** The build: one real map over the whole page. `foot`: how much of the bottom the words take, kept clear of pins (TripBuildMap). */
@Composable
fun TripBuildMap(model: TripSceneModel, foot: Dp, top: Dp, control: AppleMapControl, modifier: Modifier = Modifier) = BoxWithConstraints(modifier.fillMaxSize()) {
    val c = stagePaint(); val pin = 40f; val now = System.currentTimeMillis()
    val clear = Room(maxWidth.value, max(200f, maxHeight.value - foot.value - top.value))
    val city = if (model.leg == null) model.at else null
    val here = model.dots.filter { it.city == city }; val chosen = here.filter { it.stood != null }
    fun frame(at: TripCity?, dots: List<TripSceneModel.Dot>): WorldRect? {
        val who = at ?: model.cities.firstOrNull(); val p = who?.point ?: return null
        if (dots.isEmpty()) {
            model.shape(who)?.let { o -> return WorldRect.fit(listOf(TripPoint(o.south, o.west), TripPoint(o.north, o.east)), clear, 24f, 24f, max(80f, clear.w - 48), max(80f, clear.h - 48)) }
            return WorldRect.across(p, 16_000.0, clear)
        }
        val up = PinArt.height(pin) + 16; val side = pin / 2 + 16
        return WorldRect.fit(dots.map { it.spot.point }, clear, side, up, max(40f, clear.w - side * 2), max(60f, clear.h - up - 36))
    }
    // With its outline the city is framed whole, until the chosen ones stand up.
    val shaped = model.shape(city) != null; val whole = frame(city, emptyList())
    // Places close together in a big city: once the line is round it, in to where they are. The outline stays drawn.
    val close = shaped && (model.outline?.run ?: 0.0) >= 1 && here.size >= 3 && (frame(city, here)?.w ?: 1.0) < (whole?.w ?: 0.0) * 0.5
    val best = frame(city, chosen.ifEmpty { if (shaped && !close) emptyList() else here })
    // While places arrive, the map holds still, unless a good part of them is off it.
    var held by remember { mutableStateOf<Pair<String, WorldRect>?>(null) }
    val leg = model.leg
    val stage = listOf(city?.key, leg?.to?.key, shaped, close, clear).joinToString("|")
    val rect = if (leg != null) {
        val a = leg.from.point; val b = leg.to.point
        if (a != null && b != null) WorldRect.fit(tripWay(a, b), clear, 64f, 72f, max(80f, clear.w - 128), max(80f, clear.h - 160)) else best
    } else held?.takeIf { (k, r) -> k == stage && chosen.isEmpty() && ((shaped && !close) || here.count { !r.holds(it.spot.point.world) } * 3 <= here.size) }?.second ?: best
    if (rect != null && held?.second != rect) LaunchedEffect(stage, rect) { held = stage to rect }
    val heads = if (rect == null) emptySet() else pictured(chosen, { it.spot.point }, rect.w / clear.w, pin)
    for (d in chosen) d.spot.photo?.let { f -> LaunchedEffect(d.spot.id) { TripFaces.load(d.spot.id, f) } }

    val marks = mutableListOf<StageMark>(); val lines = mutableListOf<StageLine>()
    model.outline?.let { o ->
        val run = if (model.still) 1.0 else o.run.coerceAtMost(1.0); val seen = o.strength * if (model.still) o.run / 1.3 else 1.0; val who = model.at?.key
        o.shape.rings.forEachIndexed { i, r ->
            val way = (r + r.first()).map { listOf(it.lat, it.lng) }
            lines += StageLine("f$i|$who", way, way.size, c.ember, 0.1, fill = true)
            lines += StageLine("l$i|$who", way, if (i == 0) max(2, (way.size * run).toInt()) else way.size, c.ember, if (i == 0) seen else seen * run, 2.5)
        }
    }
    // The city itself, until its own places stand there. Apple Maps can take its time: something on the page always moves.
    (city ?: if (leg == null) model.cities.firstOrNull() else null)?.let { x -> x.point?.let { if (chosen.isEmpty()) marks += Stage.stop("city|${x.key}", it, c, pulse = !model.still) } }
    fun wait(t: Long?) = if (model.still || t == null || t < now - 1000) -1L else max(0, t - now)
    val born = remember { HashMap<String, Long>() }
    for (d in here) marks += Stage.dot("d|${d.spot.id}", d.spot.point, c, born.getOrPut(d.spot.id) { wait(d.born) }, hid = d.sunk != null || d in heads)
    for (d in chosen.filter { it in heads }.sortedByDescending { it.spot.lat }) marks += Stage.pin("p|${d.spot.id}", d.spot.point, PinFace.Want(d.spot.experience), pin, c, TripFaces.ready(d.spot.id), born.getOrPut("p" + d.spot.id) { wait(d.stood) })
    if (leg != null) {
        val a = leg.from.point; val b = leg.to.point
        if (a != null && b != null) {
            val way = remember(leg) { tripWay(a, b) }; val n = max(2, (way.size * model.flown).toInt()).coerceAtMost(way.size)
            lines += Stage.way("way|${leg.to.key}", way, c, n)
            marks += Stage.stop("from|${leg.from.key}", a, c, leg.from.shown)
            marks += Stage.stop("to|${leg.to.key}", b, c, leg.to.shown, there = model.flown >= 1)
            if (model.flown > 0 && model.flown < 1) {
                val p = way[max(0, n - 2)].world; val q = way[n - 1].world
                marks += Stage.go(way[n - 1], c, TripCalendar.km(a.lat, a.lng, b.lat, b.lng) > 400, kotlin.math.atan2(q.y - p.y, q.x - p.x))
            }
        }
    }
    LaunchedEffect(control) { while (!control.ready) kotlinx.coroutines.delay(50); model.load(); kotlinx.coroutines.delay(300); model.visible = true }
    TripStage(marks, lines, rect, Modifier.fillMaxSize(), moves = !model.still && held != null, control = control, top = top, bottom = foot)
}

/** A trip on a card: its one city with its places standing on it, or its cities with the way between them (TripScene). */
@Composable
fun TripCardMap(trip: BuiltTrip, modifier: Modifier = Modifier) = BoxWithConstraints(modifier) {
    val c = stagePaint(); val size = Room(maxWidth.value, maxHeight.value); val one = trip.cities.singleOrNull()
    if (one != null) {
        val spots = trip.days.flatMap { it.meals }.filter { it.city == one }.mapNotNull { it.spot }.distinctBy { it.id }
        val pin = if (size.h < 180) 32f else 40f; val up = PinArt.height(pin) + 8; val side = pin / 2 + 12
        val at = one.point ?: spots.firstOrNull()?.point ?: return@BoxWithConstraints
        val rect = if (spots.isEmpty()) WorldRect.across(at, 9_000.0, size) else WorldRect.fit(spots.map { it.point }, size, side, up, max(40f, size.w - side * 2), max(30f, size.h - up - 24))
        val heads = pictured(spots, { it.point }, rect.w / size.w, pin)
        for (s in spots) s.photo?.let { f -> LaunchedEffect(s.id) { TripFaces.load(s.id, f) } }
        TripStage(spots.filter { it !in heads }.map { Stage.dot(it.id, it.point, c) } + spots.filter { it in heads }.sortedByDescending { it.lat }.map { Stage.pin("p" + it.id, it.point, PinFace.Want(it.experience), pin, c, TripFaces.ready(it.id)) }, emptyList(), rect, Modifier.fillMaxSize())
    } else {
        val stops = trip.cities.mapNotNull { x -> x.point?.let { x to it } }
        if (stops.isEmpty()) return@BoxWithConstraints
        val ways = stops.zipWithNext { a, b -> tripWay(a.second, b.second) }
        val rect = WorldRect.fit(ways.flatten().ifEmpty { stops.map { it.second } }, size, 60f, 28f, max(80f, size.w - 120), max(40f, size.h - 28 - 64))
        TripStage(stops.map { (x, p) -> Stage.stop(x.key, p, c, x.shown) }, ways.mapIndexed { i, w -> Stage.way("w$i", w, c, dotted = false) }, rect, Modifier.fillMaxSize())
    }
}
