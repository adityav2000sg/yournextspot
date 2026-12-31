package com.adityavaidya.chili.app.trips

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Api
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * A city's own outline, for the map a trip is made on (CityShape.swift). About 300 cities' real shapes, kept on the phone. A city
 * that isn't here, or whose places turn out to lie elsewhere, has its plain street map and never anything bigger.
 *
 * The shapes are from Overture Maps: © OpenStreetMap contributors, Esri and geoBoundaries. Their licences ask for the credit
 * wherever an outline shows, and for this data to stay open (assets/city-outlines.json, ODbL).
 */
class CityShape private constructor(
    /** The largest piece first; islands and parts across the water after it. */
    val rings: List<List<TripPoint>>, val south: Double, val west: Double, val north: Double, val east: Double,
) {
    fun holds(p: TripPoint): Boolean {
        if (p.lat < south || p.lat > north || p.lng < west || p.lng > east) return false
        return rings.any { r ->
            var inside = false; var j = r.size - 1
            for (i in r.indices) {
                val a = r[i]; val b = r[j]
                if ((a.lat > p.lat) != (b.lat > p.lat) && p.lng < (b.lng - a.lng) * (p.lat - a.lat) / (b.lat - a.lat) + a.lng) inside = !inside
                j = i
            }
            inside
        }
    }
    /** Whether these places belong inside it. A few always lie just over the edge; when it's many, the shape is the wrong one. */
    fun fits(places: List<TripPoint>): Boolean = places.size < 4 || places.count(::holds) * 10 >= places.size * 7

    companion object {
        fun of(rings: List<List<TripPoint>>): CityShape? {
            val all = rings.flatten(); if (all.isEmpty()) return null
            return CityShape(rings, all.minOf { it.lat }, all.minOf { it.lng }, all.maxOf { it.lat }, all.maxOf { it.lng })
        }
        /** Each ring is a first point and then the steps from it, in ten-thousandths of a degree, east then north. */
        fun read(text: String): Map<String, CityShape> {
            val raw = runCatching { Api.json.decodeFromString<Map<String, List<List<Int>>>>(text) }.getOrNull() ?: return emptyMap()
            val out = HashMap<String, CityShape>()
            for ((k, rings) in raw) of(rings.mapNotNull { r ->
                if (r.size < 6 || r.size % 2 != 0) return@mapNotNull null
                var x = 0; var y = 0
                (r.indices step 2).map { i -> x += r[i]; y += r[i + 1]; TripPoint(y / 10_000.0, x / 10_000.0) }
            })?.let { out[k] = it }
            return out
        }
        private var all: Map<String, CityShape>? = null
        private val lock = Mutex()
        /** The one for a city, by TripCity.key ("delhi|IN"). `at` is where the city was found: another place of the same name has no outline. */
        suspend fun of(key: String, at: TripPoint?): CityShape? {
            val every = lock.withLock { all ?: withContext(Dispatchers.IO) { read(runCatching { ChiliApp.instance.assets.open("city-outlines.json").bufferedReader().readText() }.getOrDefault("{}")) }.also { all = it } }
            val s = every[key] ?: return null
            if (at == null) return s
            return s.takeIf { at.lat > s.south - 0.3 && at.lat < s.north + 0.3 && at.lng > s.west - 0.3 && at.lng < s.east + 0.3 }
        }
    }
}
