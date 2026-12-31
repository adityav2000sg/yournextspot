package com.adityavaidya.chili.kit.map

import com.adityavaidya.chili.core.Place
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.hypot
import kotlin.math.ln
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToLong
import kotlin.math.sin

/*
 * MapKit's flat map in numbers (MKMapPoint, MKMapRect): the world is 2^28 points across, Web Mercator. The iPhone frames
 * Home and groups its pins in these, so Android does the same sums and lands on the same picture.
 */
object MapPoints {
    const val WORLD = 268435456.0
    fun x(lng: Double) = (lng + 180.0) / 360.0 * WORLD
    fun y(lat: Double): Double {
        val s = sin(lat.coerceIn(-85.0511, 85.0511) * PI / 180)
        return (0.5 - ln((1 + s) / (1 - s)) / (4 * PI)) * WORLD
    }
    fun lng(x: Double) = x / WORLD * 360.0 - 180.0
    fun lat(y: Double): Double { val n = PI - 2 * PI * y / WORLD; return 180 / PI * atan(0.5 * (exp(n) - exp(-n))) }
    /** MKMapPointsPerMeterAtLatitude. */
    fun perMetre(lat: Double) = WORLD / (40075016.686 * cos(lat * PI / 180))
}

data class Pt(val x: Double, val y: Double)
data class Box(val x: Double, val y: Double, val w: Double, val h: Double) {
    val midX get() = x + w / 2
    val midY get() = y + h / 2
    /** As a region for the map: centre and spans. */
    val region: MapRegion get() {
        val top = MapPoints.lat(y); val bottom = MapPoints.lat(y + h)
        return MapRegion(MapPoints.lat(midY), MapPoints.lng(midX), abs(top - bottom), w / MapPoints.WORLD * 360.0)
    }
    companion object {
        fun of(r: MapRegion): Box {
            val ax = MapPoints.x(r.lng - r.dLng / 2); val ay = MapPoints.y(r.lat + r.dLat / 2)
            val bx = MapPoints.x(r.lng + r.dLng / 2); val by = MapPoints.y(r.lat - r.dLat / 2)
            return Box(ax, ay, abs(bx - ax), abs(by - ay))
        }
        val world = Box(0.0, 0.0, MapPoints.WORLD, MapPoints.WORLD)
    }
}

/** A rectangle on screen, in dp. */
data class Clear(val x: Float, val y: Float, val w: Float, val h: Float) { val midX get() = x + w / 2; val midY get() = y + h / 2 }

/** Frames a handful of spots so every one sits in a given part of the screen, clear of whatever lies over the map (PinFrame). */
object PinFrame {
    /** The streets around you, with you in the middle of the clear part: 2.5 km across, or up to 4.6 to have three of your spots in sight. */
    fun around(meLat: Double, meLng: Double, spots: List<Pair<Double, Double>>, w: Float, h: Float, clear: Clear): Box {
        val ax = MapPoints.x(meLng); val ay = MapPoints.y(meLat); val metre = MapPoints.perMetre(meLat)
        val needs = spots.map { (la, lo) -> max(abs(MapPoints.x(lo) - ax) / (clear.w / 2), abs(MapPoints.y(la) - ay) / (clear.h / 2)) }.sorted()
        val wide = metre / max(1f, w); val least = 2500 * wide; val most = 4600 * wide
        var scale = least
        needs.take(3).lastOrNull()?.let { scale = min(most, max(least, it * 1.08)) }
        return Box(ax - clear.midX * scale, ay - clear.midY * scale, w * scale, h * scale)
    }

    fun rect(spots: List<Pair<Double, Double>>, w: Float, h: Float, clear: Clear): Box {
        val first = spots.firstOrNull() ?: return Box.world
        if (w <= 0 || h <= 0) return Box.world
        val xs = spots.map { MapPoints.x(it.second) }; val ys = spots.map { MapPoints.y(it.first) }
        val bw = xs.max() - xs.min(); val bh = ys.max() - ys.min()
        // Never closer than a neighbourhood: one spot alone still shows where it is.
        val closest = 2400 * MapPoints.perMetre(first.first) / clear.w
        val scale = maxOf(bw / clear.w, bh / clear.h, closest)
        val mx = (xs.max() + xs.min()) / 2; val my = (ys.max() + ys.min()) / 2
        return Box(mx - clear.midX * scale, my - clear.midY * scale, w * scale, h * scale)
    }
}

/** Pins that would overlap by more than a third, or hide the spot another stands on, gathered into one (PinBunch). */
class PinBunch(val places: List<Place>, val id: String, val lat: Double, val lng: Double) {
    val only: Place? get() = places.singleOrNull()
    /** Close enough in to pull them apart. */
    val span: Double get() {
        val la = places.map { it.lat }; val lo = places.map { it.lng }
        return maxOf(la.max() - la.min(), lo.max() - lo.min(), 0.002) * 2.4
    }

    companion object {
        private val kept = ArrayDeque<Pair<Int, List<PinBunch>>>()

        /** `scale` is map points per dp on screen, `width` how wide each spot's pin is drawn. */
        fun make(places: List<Place>, scale: Double, width: (Place) -> Float): List<PinBunch> {
            val step = if (scale > 0) 10.0.pow(floor(log10(scale)) - 2) else 1.0
            val s = if (scale > 0) (scale / step).roundToLong() * step else 0.0
            val widths = places.map { width(it).toDouble() }
            var key = s.hashCode()
            places.forEachIndexed { i, p -> key = 31 * key + (p.id.hashCode() xor p.lat.hashCode() xor p.lng.hashCode() xor p.experience.hashCode() xor widths[i].hashCode()) }
            kept.firstOrNull { it.first == key }?.let { return it.second }
            val made = work(places, widths, s)
            kept.addLast(key to made)
            if (kept.size > 6) kept.removeFirst()
            return made
        }

        private class Group(var x: Double, var y: Double, var width: Double, var at: MutableList<Int>)

        fun work(places: List<Place>, widths: List<Double>, scale: Double): List<PinBunch> {
            val count = 30.0
            var groups = places.mapIndexed { i, p ->
                val k = if (scale > 0) scale else 1.0
                Group(MapPoints.x(p.lng) / k, MapPoints.y(p.lat) / k, widths[i], mutableListOf(i))
            }
            val reach = max(count, widths.maxOrNull() ?: 0.0)
            fun hides(a: Group, b: Group): Boolean {
                val front = if (a.y > b.y) a else b
                val w = min(front.width, 34.0)
                return abs(a.x - b.x) < w * 0.56 && abs(a.y - b.y) < w * 1.28
            }
            var merged = scale > 0
            while (merged) {
                merged = false
                val out = ArrayList<Group>(groups.size)
                val cells = HashMap<Long, MutableList<Int>>()
                fun cell(x: Int, y: Int) = (x.toLong() shl 32) or (y.toLong() and 0xffffffffL)
                for (g in groups) {
                    val cx = floor(g.x / reach).toInt(); val cy = floor(g.y / reach).toInt()
                    var into: Int? = null
                    search@ for (dx in -1..1) for (dy in -1..1) {
                        for (j in cells[cell(cx + dx, cy + dy)] ?: emptyList()) {
                            val o = out[j]
                            if (hypot(o.x - g.x, o.y - g.y) < (o.width + g.width) / (if (o.at.size + g.at.size > 2) 2 else 3) || hides(o, g)) { into = j; break@search }
                        }
                    }
                    val j = into
                    if (j != null) {
                        val o = out[j]; val a = o.at.size.toDouble(); val b = g.at.size.toDouble()
                        o.x = (o.x * a + g.x * b) / (a + b); o.y = (o.y * a + g.y * b) / (a + b)
                        o.width = count; o.at.addAll(g.at); merged = true
                    } else {
                        cells.getOrPut(cell(cx, cy)) { mutableListOf() }.add(out.size)
                        out.add(g)
                    }
                }
                groups = out
            }
            return groups.map { g ->
                val ps = g.at.map { places[it] }
                if (ps.size == 1) PinBunch(ps, ps[0].id, ps[0].lat, ps[0].lng)
                else PinBunch(ps, "bunch-${ps.minOf { it.id }}-${ps.size}-${g.x.toLong()}-${g.y.toLong()}", MapPoints.lat(g.y * scale), MapPoints.lng(g.x * scale))
            }
        }
    }
}
