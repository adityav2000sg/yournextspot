package com.adityavaidya.chili.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

/**
 * Finding places on Android, free and in any city: OpenStreetMap through Photon (komoot), filtered to food and
 * drink, biased to where you are. The iPhone app uses Apple Maps for the same job.
 */
object PlaceSearch {
    private val http = OkHttpClient.Builder().callTimeout(12, TimeUnit.SECONDS).build()

    private val tags = listOf(
        "amenity:restaurant", "amenity:cafe", "amenity:bar", "amenity:pub", "amenity:fast_food", "amenity:food_court",
        "amenity:ice_cream", "amenity:biergarten", "amenity:nightclub", "shop:bakery", "shop:coffee", "shop:pastry",
    )

    suspend fun search(text: String, lat: Double?, lng: Double?): List<PlaceDto> = withContext(Dispatchers.IO) {
        val q = text.trim()
        if (q.length < 2) return@withContext emptyList()
        val url = "https://photon.komoot.io/api/".toHttpUrl().newBuilder().apply {
            addQueryParameter("q", q)
            addQueryParameter("limit", "25")
            if (lat != null && lng != null) {
                addQueryParameter("lat", "%.4f".format(java.util.Locale.US, lat))
                addQueryParameter("lon", "%.4f".format(java.util.Locale.US, lng))
                addQueryParameter("location_bias_scale", "0.3")
            }
            tags.forEach { addQueryParameter("osm_tag", it) }
        }.build()
        val req = Request.Builder().url(url).header("User-Agent", "Chili-Android/1.0").build()
        val body = try {
            http.newCall(req).execute().use { if (it.isSuccessful) it.body.string() else return@withContext emptyList() }
        } catch (_: Exception) {
            throw ApiException("Search isn't answering. Check your connection and try again.")
        }
        val features = runCatching { json.parseToJsonElement(body).jsonObject["features"]?.jsonArray }.getOrNull() ?: return@withContext emptyList()
        features.mapNotNull { f ->
            val o = f.jsonObject
            val p = o["properties"]?.jsonObject ?: return@mapNotNull null
            val coords = o["geometry"]?.jsonObject?.get("coordinates")?.jsonArray
            fun s(k: String) = (p[k]?.jsonPrimitive?.contentOrNull)?.takeIf { it.isNotBlank() }
            val name = s("name") ?: return@mapNotNull null
            val value = s("osm_value") ?: ""
            val kind = when (value) {
                "cafe", "coffee", "bakery", "pastry", "ice_cream" -> Experience.Coffee
                "bar", "pub", "biergarten", "nightclub" -> Experience.Bar
                else -> Experience.Restaurant
            }
            val cuisine = when (value) {
                "fast_food" -> "Fast food"; "food_court" -> "Food court"; "ice_cream" -> "Ice cream"; "bakery" -> "Bakery"
                "pub" -> "Pub"; "biergarten" -> "Beer garden"; "nightclub" -> "Club"; else -> null
            }
            PlaceDto(
                key = "osm:${s("osm_type") ?: "N"}${s("osm_id") ?: name}",
                name = name,
                experience = kind.key,
                cuisine = cuisine,
                area = s("district") ?: s("locality") ?: s("suburb") ?: s("street"),
                city = s("city") ?: s("county") ?: s("state"),
                country = s("countrycode")?.uppercase()?.take(3),
                lat = coords?.getOrNull(1)?.jsonPrimitive?.doubleOrNull,
                lng = coords?.getOrNull(0)?.jsonPrimitive?.doubleOrNull,
            )
        }.distinctBy { it.key }
    }

    /** A place you type in yourself when it isn't on the map. */
    fun custom(name: String, kind: Experience, city: String?, lat: Double?, lng: Double?) = PlaceDto(
        key = "custom:" + name.trim().lowercase().replace(Regex("[^a-z0-9]+"), "-") + (city?.let { "-" + it.lowercase() } ?: ""),
        name = name.trim(), experience = kind.key, city = city, lat = lat, lng = lng,
    )

    @Suppress("unused") private fun JsonObject.str(k: String) = this[k]?.jsonPrimitive?.contentOrNull
}
