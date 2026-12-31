package com.adityavaidya.chili.app.past

import android.content.Context
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import java.time.LocalDate
import kotlin.math.cos
import kotlin.math.max
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer

/* Bringing lists in: finding each line on Apple Maps, opening short map links, and the words on a screenshot. Nothing is uploaded: only the names go to Apple Maps, as a search does. */

object ListMatch {
    private val map get() = PastMap.control
    private suspend fun <T> tried(ask: suspend () -> List<T>?): List<T> { repeat(3) { n -> ask()?.let { return it }; delay(3_000L * (n + 1)) }; return emptyList() }
    private fun around(at: Pair<Double, Double>, metres: Double): MapRegion { val d = metres / 111_320; return MapRegion(at.first, at.second, d, d / max(0.05, cos(Math.toRadians(at.first)))) }
    private suspend fun search(q: String, near: Pair<Double, Double>?, region: MapRegion?): List<ApplePlace> {
        val r = near?.let { around(it, 600.0) } ?: region
        return tried { map.search(q, r ?: MapRegion(25.0, 10.0, 90.0, 90.0), r?.dLat ?: 0.0, food = false) }
    }

    /** The best Apple Maps match for a line, and a few others to pick from. */
    suspend fun match(c: ImportCandidate, region: MapRegion?): List<ApplePlace> {
        if (AppConfig.demo) return pretend(c)
        var items = search(c.query, c.near, region); val a = c.address
        // An address makes it surer: when none of the matches is at the postcode (or on the street) you wrote, search again with it and put the one that is there first.
        if (!a.isNullOrEmpty() && items.none { HistoryImport.at(a, it) }) (HistoryImport.postcode(a) ?: HistoryImport.street(a))?.let { hint ->
            val (there, not) = search("${c.query} $hint", c.near, region).partition { HistoryImport.at(a, it) }; items = there + items + not
        }
        return HistoryImport.rank(items.distinctBy { "${it.name}|${it.lat}|${it.lng}" }, c)
    }

    fun distance(c: ImportCandidate, i: ApplePlace): Double = c.near?.let { metres(i.lat, i.lng, it.first, it.second) } ?: Double.MAX_VALUE
    /** The restaurants, cafés and bars around a stop, nearest first. A named stop (Swarm, older Timeline) also searches by its name and puts the closest name match first. */
    suspend fun stop(c: ImportCandidate): List<ApplePlace> {
        val near = c.near ?: return emptyList(); if (AppConfig.demo) return pretend(c)
        var items = tried { map.nearby(near.first, near.second, TimelineImport.radius, TimelineImport.food) }.filter { distance(c, it) <= TimelineImport.radius }.sortedBy { distance(c, it) }
        if (c.query.isNotEmpty()) {
            val named = match(c, null).filter { distance(c, it) <= 400 && (it.category in TimelineImport.food || it.category == "FoodMarket") }
            // The venue as Swarm named it, or nothing: a gym next to a café isn't the café.
            val first = named.filter { HistoryImport.sameName(c.query, it) }.ifEmpty { items.filter { HistoryImport.sameName(c.query, it) } }
            if (first.isEmpty()) return emptyList()
            items = first + items.filter { i -> first.none { it.name == i.name && distance(c, it) == distance(c, i) } }
        }
        return items.take(5)
    }

    /** Pictures only: your made-up spots stand in for Apple Maps. */
    private fun pretend(c: ImportCandidate): List<ApplePlace> {
        val all = (Store.wantToGo + Store.visits.map { it.place }).distinctBy { it.id }.map { ApplePlace(name = it.name, lat = it.lat, lng = it.lng, city = it.city, country = it.country, area = it.area, category = when (it.experience) { Experience.Coffee -> "Cafe"; Experience.Bar -> "Nightlife"; else -> "Restaurant" }) }
        return if (c.query.isEmpty()) all.sortedBy { distance(c, it) }.filter { distance(c, it) < TimelineImport.radius } .ifEmpty { all.take(3) } else HistoryImport.rank(all.filter { HistoryImport.similarity(c.query, it.name) > 0 }, c)
    }

    /** Turns links that say nothing until they're opened into full ones with the place's name and spot in them, so each reads like any other line. Only the link's own maker is asked. */
    suspend fun open(links: List<String>): Map<String, String> {
        val out = HashMap<String, String>()
        for (link in links.take(HistoryImport.maxLines)) withTimeoutOrNull(20_000) {
            val google = HistoryImport.isGoogle(link)
            val known = if (google) null else HistoryImport.placeID(link)?.let { map.lookup(it) }
            val f = if (known != null) MapsLink.Found(known.name, coord = known.lat to known.lng) else MapsLink.read(link, map)
            val name = f.name?.takeIf { it.isNotEmpty() && !it.startsWith("http") }?.let(Uri::encode) ?: return@withTimeoutOrNull; val at = f.coord
            out[link] = if (google) "https://www.google.com/maps/place/$name" + (at?.let { "/@${it.first},${it.second}" } ?: "") else "https://maps.apple.com/place?name=$name" + (at?.let { "&coordinate=${it.first},${it.second}" } ?: "")
        }
        return out
    }

    // MARK: Screenshots

    /** The words on each screenshot and where they are, read on the phone. */
    suspend fun read(c: Context, pictures: List<Uri>): List<List<HistoryImport.Read>> = withContext(Dispatchers.Default) {
        val r = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        try {
            pictures.mapNotNull { u ->
                val b = runCatching { c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it) } }.getOrNull() ?: return@mapNotNull null; val w = b.width.toDouble(); val h = b.height.toDouble()
                try { r.process(InputImage.fromBitmap(b, 0)).await().textBlocks.flatMap { it.lines }.mapNotNull { l -> l.boundingBox?.let { HistoryImport.Read(l.text, it.left / w, it.top / h, it.bottom / h) } } }
                catch (e: CancellationException) { throw e } catch (_: Exception) { null } finally { b.recycle() }
            }
        } finally { r.close() }
    }
}

/** "3 visits, last Sat 14 Mar, dinner" or "Sat 14 Mar, dinner". */
fun List<ImportStamp>.summary(kind: Experience): String {
    val last = first(); val day = Days.say(last.day, if (last.day.year == LocalDate.now().year) "EEEdMMM" else "dMMMyyyy"); val slot = loc(kind.moment(last.hour)).lowercase(Days.locale)
    return if (size == 1) "$day, $slot" else L("%lld visits, last %@, %@", size, day, slot)
}

/** "A, B or C", in the phone's language. Older phones only know how to say "and", so there it's a plain list. */
internal fun orList(names: List<String>): String = if (Build.VERSION.SDK_INT >= 33) android.icu.text.ListFormatter.getInstance(Days.locale, android.icu.text.ListFormatter.Type.OR, android.icu.text.ListFormatter.Width.WIDE).format(names) else names.joinToString(", ")

// MARK: - Spots you've been to and haven't rated yet

object RateQueue {
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val key = "rateQueue.v1"; private const val stampsKey = "rateQueue.stamps.v1"
    private val placeList = ListSerializer(Place.serializer()); private val stampMap = MapSerializer(String.serializer(), ListSerializer(ImportStamp.serializer()))
    private fun places(k: String): List<Place>? = d.getString(k, null)?.let { runCatching { Api.json.decodeFromString(placeList, it) }.getOrNull() }
    private fun days(k: String): Map<String, List<ImportStamp>>? = d.getString(k, null)?.let { runCatching { Api.json.decodeFromString(stampMap, it) }.getOrNull() }

    var places by mutableStateOf(places(key).orEmpty()); private set
    /** From Timeline or Swarm: the days you were at a place, so one verdict logs each of them on its own day. */
    var stamps by mutableStateOf(days(stampsKey).orEmpty()); private set
    /** The page that asks about them is up. */
    var rating by mutableStateOf(false)

    private fun set(p: List<Place>, s: Map<String, List<ImportStamp>>) { places = p; stamps = s; d.edit().putString(key, Api.json.encodeToString(placeList, p)).putString(stampsKey, Api.json.encodeToString(stampMap, s)).apply() }
    fun days(p: Place): List<ImportStamp> = stamps[p.id].orEmpty()
    fun add(p: Place, days: List<ImportStamp> = emptyList()) = set(if (places.any { it.id == p.id }) places else places + p, if (days.isEmpty()) stamps else stamps + (p.id to TimelineImport.merge(days(p), days)))
    fun remove(p: Place) = set(places.filter { it.id != p.id }, stamps - p.id)
    /** Logged from its photos: that day is done, and the place goes once none are left. */
    fun answered(p: Place, on: LocalDate) { if (p.id !in stamps) return; val left = days(p).filter { it.day != on }; if (left.isEmpty()) remove(p) else set(places, stamps + (p.id to left)) }
    /** Sign-out: these were the last person's imports. They're put aside for when they come back. */
    fun wipe(parkFor: String?) {
        if (places.isNotEmpty() && parkFor != null && !AppConfig.demo) d.edit().putString("parked.rate.$parkFor", d.getString(key, null)).putString("parked.rate.stamps.$parkFor", d.getString(stampsKey, null)).commit()
        rating = false; set(emptyList(), emptyMap())
    }
    fun back(id: String) {
        val p = places("parked.rate.$id") ?: return; val s = days("parked.rate.stamps.$id").orEmpty()
        p.forEach { add(it, s[it.id].orEmpty()) }; d.edit().remove("parked.rate.$id").remove("parked.rate.stamps.$id").apply()
    }
}
