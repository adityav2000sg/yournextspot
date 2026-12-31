package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import java.time.Instant

/**
 * Hot right now: what people on Chili have logged most in this city over the last two weeks (at least three different
 * people each, so nobody's visit stands out), and which of your friends went.
 */
object HotRightNow {
    @Serializable data class Spot(val key: String? = null, val place: PlaceDTO, val people: Int? = null, val logs: Int? = null, val friends: List<String>? = null) {
        val id: String get() = key ?: place.key
        val count: Int get() = people ?: logs ?: 0
    }
    var byCity by mutableStateOf(mapOf<String, List<Spot>>()); private set
    private val loadedAt = HashMap<String, Long>()
    private val loading = HashSet<String>()

    /** Sign-out: these rows name your friends. */
    fun reset() { byCity = emptyMap(); loadedAt.clear() }
    fun spots(city: City): List<Spot> = byCity[city.id] ?: emptyList()

    /** Quiet on purpose: an error, a 404 (not live yet) or nothing hot leaves the section hidden. */
    suspend fun load(city: City, force: Boolean = false) {
        if (city.id.isEmpty() || city.id in loading) return
        if (!force) loadedAt[city.id]?.let { if (Instant.now().epochSecond - it < 1800) return }
        if (AppConfig.demo) { byCity = byCity + (city.id to demo); loadedAt[city.id] = Instant.now().epochSecond; return }
        if (Api.token == null) return
        loading += city.id
        try {
            val who = Store.owner
            val q = mapOf("city" to city.name, "lat" to "${city.lat}", "lng" to "${city.lng}")
            val r = runCatching { Api.call("GET", "/hot", JsonObject.serializer(), query = q) }.getOrNull() ?: return
            if (Store.owner != who) return
            // Lossy: one row the phone can't read never hides the rest.
            val rows = (r["places"] as? JsonArray ?: JsonArray(emptyList())).mapNotNull { runCatching { Api.json.decodeFromJsonElement(Spot.serializer(), it) }.getOrNull() }
            byCity = byCity + (city.id to rows.filter { it.count > 0 })
            loadedAt[city.id] = Instant.now().epochSecond
        } finally { loading -= city.id }
    }

    private val demo: List<Spot> get() {
        fun s(id: String, n: Int, f: List<String>) = Spot(id, PlaceDTO.of(DemoSpots.place(id)), n, null, f)
        return listOf(s("burnt-ends", 14, listOf("Priya", "Arjun")), s("candlenut", 9, listOf("Mei")), s("jigger", 6, emptyList()), s("level33", 4, emptyList()))
    }
}
