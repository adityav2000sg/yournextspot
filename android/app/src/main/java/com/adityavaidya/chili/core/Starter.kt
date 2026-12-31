package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import java.util.Locale
import java.util.TimeZone

/**
 * The 60-second start (Starter.swift): a grid of the city's well-known restaurants, cafés and bars to tap. From GET
 * /starter; when that can't answer, names most people there have been to; then Apple Maps' own best-known spots.
 * Every name is looked up on Apple Maps, through the map on screen, and any it doesn't find is left out.
 */
class StarterModel {
    data class Tile(val place: Place, val why: String?) { val id get() = place.id }

    var tiles by mutableStateOf<List<Tile>>(emptyList())
        private set
    var loading by mutableStateOf(true)
        private set
    var city by mutableStateOf("")
        private set
    /** The middle of that city: typed names look round here first. */
    var centre by mutableStateOf<MapRegion?>(null)
        private set
    private var started = false

    @Serializable private data class Out(val city: String? = null, val places: List<Item> = emptyList()) {
        @Serializable data class Item(val name: String, val kind: String? = null, val area: String? = null, val why: String? = null)
    }

    companion object {
        /** Names only: each one is still looked up on Apple Maps, and any that has closed or isn't found is left out. */
        private val wellKnown = mapOf(
            "Dubai" to "r:Arabian Tea House|c:% Arabica|b:Barasti|r:Ravi Restaurant|c:Nightjar Coffee|b:Lock Stock & Barrel|r:Zuma|c:RAW Coffee Company|r:Operation Falafel|c:Common Grounds|r:Orfali Bros|b:Mimi Kakushi|r:Bu Qtair|r:Pierchic|r:Al Ustad Special Kabab",
            "Singapore" to "r:Burnt Ends|c:Tiong Bahru Bakery|b:Atlas|r:Jumbo Seafood|c:Common Man Coffee Roasters|b:Jigger & Pony|r:Candlenut|c:Chye Seng Huat Hardware|b:Smoke & Mirrors|c:PS.Cafe|r:Keng Eng Kee Seafood|b:28 HongKong Street|r:Lau Pa Sat|c:Ya Kun Kaya Toast|r:Maxwell Food Centre",
            "London" to "r:Dishoom|c:Monmouth Coffee|b:Gordon's Wine Bar|r:Padella|c:Prufrock Coffee|b:Bar Termini|r:Flat Iron|c:The Breakfast Club|b:Nightjar|r:Kiln|c:E Pellicci|b:Swift|r:St. John|r:Bao|c:Ottolenghi",
            "New York" to "r:Katz's Delicatessen|c:Devoción|b:Attaboy|r:Joe's Pizza|c:Levain Bakery|b:Please Don't Tell|r:Balthazar|c:Russ & Daughters|b:Westlight|r:Via Carota|c:Abraço|b:Death & Co|r:Los Tacos No. 1|r:Lucali",
        )

        /**
         * The city: the one Home shows, else the time zone's. (The iPhone also uses where the phone already knows you are,
         * without asking; Android only knows that once location has been allowed, which setup never asks for.)
         */
        fun whereabouts(): Pair<String, MapRegion?> {
            val c = runCatching { Store.city }.getOrNull()
            if (c != null && c.id.isNotEmpty() && c.name.isNotEmpty() && c.lat != 0.0) return c.name to MapRegion(c.lat, c.lng, 0.1, 0.1)
            val zone = TimeZone.getDefault().id.split("/").lastOrNull()?.replace("_", " ") ?: ""
            // India has one time zone, named after Kolkata: from Delhi or Mumbai it says nothing about the city.
            if (zone in setOf("Kolkata", "Calcutta")) return "" to null
            return zone to null
        }
    }

    suspend fun load(map: AppleMapControl) {
        if (started) return
        started = true
        loading = true
        try {
            if (AppConfig.demo) {
                val mine = Store.visits.map { it.place }.distinctBy { it.id }
                city = mine.firstOrNull()?.city ?: "Singapore"
                centre = mine.firstOrNull()?.let { MapRegion(it.lat, it.lng, 0.1, 0.1) }
                tiles = mine.filter { it.city == city }.take(12).map { Tile(it, null) }
                return
            }
            val (name, c0) = whereabouts()
            city = name
            if (name.isEmpty()) return
            var c = c0
            if (c == null) c = map.geocode(name)?.let { MapRegion(it.lat, it.lng, 0.1, 0.1) }
            centre = c
            // 1. The server's starter grid.
            if (Api.token != null) {
                val q = buildMap {
                    put("city", name)
                    c?.let { put("lat", String.format(Locale.ROOT, "%.2f", it.lat)); put("lng", String.format(Locale.ROOT, "%.2f", it.lng)) }
                }
                val out = runCatching { Api.sendReading("GET", "/starter", query = q) }.getOrNull()
                    ?.takeIf { it.first in 200..299 }?.let { runCatching { Api.json.decodeFromString<Out>(it.second) }.getOrNull() }
                if (out != null && out.places.isNotEmpty()) resolve(map, out.places.map { Triple(it.name, it.kind, it.why) }, c)
            }
            // Signed out, as everyone is on the first open: ones most people there have been to.
            if (tiles.isEmpty()) wellKnown[name]?.let { known ->
                resolve(map, known.split("|").map { row ->
                    val kind = if (row.startsWith("c:")) Experience.Coffee else if (row.startsWith("b:")) Experience.Bar else Experience.Restaurant
                    Triple(row.drop(2), kind.raw, null)
                }, c)
            }
            // 3. Apple Maps' best-known restaurants, cafés and bars in the city.
            if (tiles.size < 8 && c != null) {
                for (q in listOf("restaurant", "cafe", "bar")) {
                    val found = map.search(q, c, span = 0.22).orEmpty()
                    for (a in found.take(8)) {
                        val p = Place.of(a)
                        if (tiles.none { it.id == p.id }) tiles = tiles + Tile(p, null)
                    }
                }
            }
            tiles = tiles.take(24)
        } finally { loading = false }
    }

    /** Names to places on Apple Maps, four at a time, shown as they land. */
    private suspend fun resolve(map: AppleMapControl, items: List<Triple<String, String?, String?>>, near: MapRegion?) {
        val region = near ?: PlaceSearch.fallback
        for (chunk in items.take(24).chunked(4)) {
            val found = coroutineScope {
                chunk.map { (name, kind, why) -> async { Triple(find(map, name, region), kind, why) } }.awaitAll()
            }
            for ((p0, kind, why) in found) {
                var p = p0 ?: continue
                Experience.entries.firstOrNull { it.raw == kind }?.let { p = p.filed(it) }
                if (tiles.none { it.id == p.id }) tiles = tiles + Tile(p, why)
            }
        }
    }

    private suspend fun find(map: AppleMapControl, name: String, near: MapRegion): Place? {
        val items = map.search(name, near, span = 0.22, food = false).orEmpty()
        return items.take(5).firstOrNull { similar(name, it.name) >= 0.6 || similar(it.name, name) >= 0.6 }?.let { Place.of(it) }
    }

    /** How much of one name's letters the other has, in order (HistoryImport.similarity, close enough for a name list). */
    private fun similar(a: String, b: String): Double {
        val x = SearchNames.fold(a); val y = SearchNames.fold(b)
        if (x.isEmpty() || y.isEmpty()) return 0.0
        if (y.contains(x) || x.contains(y)) return 1.0
        val dp = Array(x.length + 1) { IntArray(y.length + 1) }
        for (i in 1..x.length) for (j in 1..y.length) dp[i][j] = if (x[i - 1] == y[j - 1]) dp[i - 1][j - 1] + 1 else maxOf(dp[i - 1][j], dp[i][j - 1])
        return dp[x.length][y.length].toDouble() / x.length
    }
}
