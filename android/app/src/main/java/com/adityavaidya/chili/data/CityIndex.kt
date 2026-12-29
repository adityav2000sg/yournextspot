package com.adityavaidya.chili.data

import android.content.Context
import androidx.compose.runtime.mutableStateMapOf
import com.adityavaidya.chili.ChiliApp
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

/** How many restaurants, cafés and bars a city has on OpenStreetMap, from the server: what "explored" counts against. */
@Serializable
data class CityIndex(val restaurant: Int = 0, val coffee: Int = 0, val bar: Int = 0) {
    val total get() = restaurant + coffee + bar
    fun count(e: Experience?) = when (e) { null -> total; Experience.Restaurant -> restaurant; Experience.Coffee -> coffee; Experience.Bar -> bar }
}

object CityIndexes {
    @Serializable private data class R(val index: CityIndex)
    private val ser = MapSerializer(String.serializer(), CityIndex.serializer())
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.index", Context.MODE_PRIVATE)
    /** The iPhone's sample numbers, so sample mode reads the same. */
    private val sample = mapOf("Singapore" to CityIndex(9_800, 2_600, 1_800), "London" to CityIndex(15_000, 4_600, 4_200))
    val known = mutableStateMapOf<String, CityIndex>().apply {
        runCatching { prefs.getString("all", null)?.let { putAll(json.decodeFromString(ser, it)) } }
    }
    private val unavailable = HashSet<String>()

    fun of(id: String): CityIndex? = if (ChiliApp.store.demo) sample[id] else known[id]

    suspend fun load(c: City) {
        val store = ChiliApp.store
        if (store.demo || c.id.isEmpty() || known.containsKey(c.id) || c.id in unavailable) return
        val r = runCatching { store.api.get<R>("/index", mapOf("name" to c.name, "lat" to "${c.lat}", "lng" to "${c.lng}")) }.getOrNull()
        if (r != null && r.index.total > 0) {
            known[c.id] = r.index
            prefs.edit().putString("all", json.encodeToString(ser, known.toMap())).apply()
        } else unavailable.add(c.id)
    }
}
