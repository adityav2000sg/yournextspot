package com.adityavaidya.chili.app.trips

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.reduceMotion
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/**
 * What the map of a trip shows, while it's being made and once it's finished (TripSceneModel in TripScene.swift). Times are
 * absolute, so nothing can stall halfway: when a city is slow, the last thing that happened stays on screen.
 */
class TripSceneModel(private val scope: CoroutineScope) {
    data class Dot(val spot: TripSpot, val city: TripCity, val born: Long, val sunk: Long? = null, val stood: Long? = null)
    data class Leg(val from: TripCity, val to: TripCity)
    /** The city's own outline: how far the line has run (to 1), and how much of it shows. */
    data class Drawn(val shape: CityShape, val run: Double = 0.0, val strength: Double = 1.0)

    val still = reduceMotion(ChiliApp.instance)
    var running by mutableStateOf(false); private set
    /** The city being looked at, how many places so far, and how many made it. */
    var at by mutableStateOf<TripCity?>(null); private set
    var count by mutableStateOf(0); private set
    var kept by mutableStateOf(0); private set
    var routed by mutableStateOf(false); private set
    /** On the way from one city to the next, and how much of the line is there, 0 to 1. */
    var leg by mutableStateOf<Leg?>(null); private set
    var flown by mutableStateOf(0.0); private set
    var outline by mutableStateOf<Drawn?>(null); private set
    var shapes by mutableStateOf<Map<String, CityShape>>(emptyMap()); private set
    /** Cities whose places turned out to lie elsewhere: their plain street map, for good. */
    private var misfits by mutableStateOf<Set<String>>(emptySet())
    private var tracing: Job? = null
    /** The map can be seen: before that the line would run where nobody sees it. */
    var visible = false

    var country by mutableStateOf(""); private set
    var cities by mutableStateOf<List<TripCity>>(emptyList()); private set
    var dots by mutableStateOf<List<Dot>>(emptyList()); private set
    var began by mutableStateOf<Long?>(null); private set
    private var zoomed: Long? = null
    private val now get() = System.currentTimeMillis()

    fun begin(country: String, cities: List<TripCity>, outlines: Boolean = true) {
        this.country = country; this.cities = cities
        tracing?.cancel(); outline = null; misfits = emptySet()
        dots = emptyList(); count = 0; kept = 0; at = null; zoomed = null; routed = false; leg = null; flown = 0.0
        began = now; running = !still
        if (outlines) scope.launch { load() }
    }
    suspend fun load() {
        for (c in cities) {
            if (c.key in shapes) continue
            val s = CityShape.of(c.key, c.point ?: continue) ?: continue
            if (c in cities && c.key !in shapes) { shapes = shapes + (c.key to s); if (at == c && leg == null) trace(c) }
        }
    }
    fun shape(c: TripCity?): CityShape? = c?.let { if (it.key in misfits) null else shapes[it.key] }
    /** Once around the city, then softly filled. Nothing waits for it. */
    private fun trace(c: TripCity) {
        tracing?.cancel(); outline = null
        val s = shape(c) ?: return
        if (kept != 0) return
        outline = Drawn(s)
        tracing = scope.launch {
            if (!still) delay(250)
            var n = 0; while (n < 50 && !visible) { delay(30); n++ }
            val from = now; var closed = still
            while (isActive && outline != null) {
                val t = (now - from) / 1000.0
                val run = if (still) min(1.3, t / 0.25 * 1.3) else if (t < 0.9) t / 0.9 else min(1.3, 1 + (t - 0.9))
                outline = outline?.copy(run = run)
                if (run >= 1 && !closed) { closed = true; if (count < 3) feel(0.0, 0.3f) }
                if (run >= 1.3) return@launch
                delay(30)
            }
        }
    }
    private fun fadeOutline() {
        tracing?.cancel()
        if (outline == null) return
        tracing = scope.launch {
            val from = now
            while (isActive) {
                val left = 1 - (now - from) / 300.0
                if (left <= 0) { outline = null; return@launch }
                outline = outline?.copy(strength = left)
                delay(30)
            }
        }
    }
    /** The cities, once they're all known. What's on the map stays. */
    fun meet(cities: List<TripCity>) { this.cities = cities; scope.launch { load() } }
    fun pause() { running = false }

    fun go(c: TripCity) { at = c; count = 0; kept = 0; zoomed = now; trace(c) }
    /** Out until both cities are in sight, the line from one to the other, and in again. */
    suspend fun fly(c: TripCity) {
        val a = at
        if (a == null || a == c) return go(c)
        flown = 0.0; feel(0.4, 0.4f); fadeOutline()
        leg = Leg(a, c); count = 0; kept = 0
        rest(0.5)
        val from = now
        while (!still && flown < 1 && currentCoroutineContext().isActive) { flown = ease(now, from, 0.75); delay(30) }
        flown = 1.0
        rest(if (still) 0.5 else 0.05)
        go(c); leg = null
    }
    /** Every city has been seen; only the order of the days is left. */
    fun wrapUp() { routed = true }
    fun drop(s: TripSpot, c: TripCity) {
        if (at != c || leg != null || dots.any { it.city == c && it.spot.id == s.id }) return
        dots = dots + Dot(s, c, if (still) now else max(now, (zoomed ?: now) + 400))
        count += 1
        if (count % 3 == 1) feel(0.75, 0.3f)   // one in three: a patter, not a buzz
        shape(c)?.let { o -> if (!o.fits(dots.filter { it.city == c }.map { TripPoint(it.spot.lat, it.spot.lng) })) { misfits = misfits + c.key; fadeOutline() } }
    }
    /** The ones without the votes go down, the chosen ones stand up. */
    suspend fun settle(c: TripCity, chosen: List<TripSpot>) {
        if (outline != null && shape(c) != null) { tracing?.cancel(); outline = outline?.copy(run = 1.3) }
        rest(max(0.1, min(0.8, ((dots.lastOrNull()?.born ?: now) - now) / 1000.0 + 0.45)))
        val ids = chosen.map { it.id }.toSet(); val t = now; var n = 0
        dots = dots.mapIndexed { i, d ->
            if (d.city != c) d
            else if (d.spot.id in ids) d.copy(stood = t + if (still) 0L else 100L + 30L * n).also { n += 1 }
            else d.copy(sunk = t + if (still) 0L else (i % 7) * 30L)
        }
        kept = n
        if (n > 0) feel(0.45, 0.8f)
        rest(0.75 + min(n, 12) * 0.03)
        dots = dots.filterNot { it.city == c && it.sunk != null }
    }
    /** A trip opened again: the map as it was left, already flat. */
    fun show(t: BuiltTrip) {
        begin(t.country, t.cities, outlines = false)
        val c = cities.singleOrNull()
        if (c != null) dots = t.days.flatMap { it.meals }.filter { it.city == c }.mapNotNull { it.spot }.distinctBy { it.id }.map { Dot(it, c, 0, stood = 0) }
        routed = true; running = false
    }
    private fun feel(after: Double, strength: Float) {
        if (still) return
        scope.launch { delay((after * 1000).toLong()); if (running) Haptics.play(ChiliApp.instance, if (strength > 0.6f) Feel.Heavy else Feel.Soft, strength) }
    }
    private suspend fun rest(s: Double) = delay(((if (still) min(s, 0.6) else s) * 1000).toLong())
    private fun ease(t: Long, from: Long, d: Double): Double {
        val x = ((t - from) / 1000.0 / d).coerceIn(0.0, 1.0)
        return if (x < 0.5) 4 * x * x * x else 1 - (-2 * x + 2).pow(3) / 2
    }
}
