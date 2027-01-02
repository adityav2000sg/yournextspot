package com.adityavaidya.chili.app.passport

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.trips.Room
import com.adityavaidya.chili.app.trips.Stage
import com.adityavaidya.chili.app.trips.TripPoint
import com.adityavaidya.chili.app.trips.TripStage
import com.adityavaidya.chili.app.trips.WorldPoint
import com.adityavaidya.chili.app.trips.WorldRect
import com.adityavaidya.chili.app.trips.stagePaint
import com.adityavaidya.chili.app.trips.world
import com.adityavaidya.chili.core.City
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.Outlet
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.corner
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Everywhere you've eaten, on Apple's map, each city a pin with its count (WorldMap in PassportEmber.swift). The whole world is only so
 * small on Apple's map: a small card can't hold London and Singapore at that, so the map is laid out larger and shown smaller.
 */
@Composable
fun WorldMap(cities: List<Pair<City, Int>>, modifier: Modifier = Modifier) = if (!mapsOpen) Unit else BoxWithConstraints(modifier.clip(corner(Corner.card)), Alignment.Center) {
    val size = Room(maxWidth.value, maxHeight.value); val c = stagePaint(); val f = remember(cities, size) { frame(cities, size) }
    Box(Modifier.requiredSize((size.w * f.k).dp, (size.h * f.k).dp).graphicsLayer { scaleX = 1 / f.k; scaleY = 1 / f.k }) {
        // The busiest last, so it lies on top. Its name is part of what stands on the map.
        TripStage(f.pins.asReversed().map { Stage.pin(it.city.id, TripPoint(it.city.lat, it.city.lng), PinFace.Count(it.spots), 30f * f.k, c, name = if (it.named) L10n.city(it.city.name) else "") }, emptyList(), f.rect, Modifier.matchParentSize())
    }
}
/** Apple's maps can be asked for. While the server has them switched off, a page closes up instead of keeping an empty square. */
val mapsOpen: Boolean get() = com.adityavaidya.chili.kit.map.MapKitToken.on != false
/** Everywhere you've logged, with your spots there. */
fun beenCities(): List<Pair<City, Int>> {
    val spots = Store.visits.groupBy { it.place.cityKey }.mapValues { (_, v) -> v.map { Outlet.key(it.place) }.toSet().size }
    return Store.cities.mapNotNull { c -> spots[c.id]?.takeIf { it > 0 && c.id.isNotEmpty() && c.id != Facts.nowhere }?.let { c to it } }
}

private class Pin(val city: City, val spots: Int, val named: Boolean)
private class Frame(val rect: WorldRect, val k: Float, val pins: List<Pin>)
private const val ABOVE = 46f; private const val BELOW = 28f; private const val SIDE = 44f; private const val WORLD = 1024.0; private const val MOST = 1.6
/** Everything that fits, the busiest first: a city too far round the world for the card is left to the list under it. */
private fun frame(cities: List<Pair<City, Int>>, size: Room): Frame {
    val w = max(60f, size.w - SIDE * 2); val h = max(40f, size.h - ABOVE - BELOW); val unit = 1 / WORLD
    fun need(b: WorldRect) = max(b.w / w, b.h / h) / unit
    var box: WorldRect? = null; val shown = mutableListOf<Triple<City, Int, WorldPoint>>()
    for ((c, n) in cities.take(30)) {
        val at = TripPoint(c.lat, c.lng).world; val b = box
        val wider = if (b == null) WorldRect.around(listOf(at)) else WorldRect.around(listOf(at, WorldPoint(b.x, b.y), WorldPoint(b.x + b.w, b.y + b.h)))
        if (need(wider) <= MOST) { box = wider; shown += Triple(c, n, at) }
    }
    val b = box; val middle = b?.let { WorldPoint(it.midX, it.midY) } ?: TripPoint(25.0, 40.0).world; val n = b?.let { need(it) } ?: 0.0
    // Near neighbours still show the part of the world they're in.
    val k = min(MOST, max(1.0, n * 1.03)); val scale = unit * if (shown.isEmpty()) 1.0 else max(0.4, n * 1.03)
    val rect = WorldRect(middle.x - (SIDE + w / 2) * scale, middle.y - (ABOVE + h / 2) * scale, size.w * scale, size.h * scale)
    val named = mutableListOf<WorldPoint>()
    return Frame(rect, k.toFloat(), shown.map { (c, s, at) -> val free = named.none { abs(it.x - at.x) < 76 * scale && abs(it.y - at.y) < 40 * scale }; if (free) named += at; Pin(c, s, free) })
}
