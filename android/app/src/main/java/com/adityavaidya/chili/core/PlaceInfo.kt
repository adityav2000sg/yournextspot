package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.text.Normalizer
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.TextStyle
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max

/*
 * What OpenStreetMap knows about a place, and how its opening hours are read (PlaceInfo, PlaceInfoStore and OpeningHours in
 * PlaceExtras.swift).
 */

/** An icon (SF name) and a few words: "Outdoor seating". */
data class PlaceFact(val icon: String, val text: String)

@Serializable
data class PlaceInfo(
    val hours: String? = null, val cuisine: String? = null, val website: String? = null, val phone: String? = null,
    @Serializable(with = InstantSerializer::class) val fetched: Instant = Instant.now(), val tags: Map<String, String>? = null,
) {
    val empty: Boolean get() = hours == null && cuisine == null && tags.isNullOrEmpty()

    val instagram: String? get() {
        val h = tags?.get("contact:instagram") ?: tags?.get("instagram") ?: return null
        return if (h.startsWith("http")) h else "https://instagram.com/" + h.replace("@", "")
    }

    /** OSM cuisine tags look like "indian;vegetarian" or "coffee_shop". Make the first one readable. */
    val cuisineName: String? get() {
        val first = cuisine?.split(";")?.firstOrNull()?.trim()?.ifEmpty { null } ?: return null
        if (first.lowercase() in setOf("coffee_shop", "coffee", "cafe", "regional", "international", "bar", "pub")) return null
        return first.replace("_", " ").split(" ").joinToString(" ") { w -> w.lowercase().replaceFirstChar { it.titlecase() } }
    }
}

object PlaceInfoStore {
    private val file get() = File(ChiliApp.instance.cacheDir, "place-info-v3.json")
    private val cache: MutableMap<String, PlaceInfo> by lazy {
        (runCatching { Api.json.decodeFromString<Map<String, PlaceInfo>>(file.readText()) }.getOrNull() ?: emptyMap()).toMutableMap()
    }
    private val inflight = HashMap<String, Deferred<Answer>>()
    /** `heard`: a server answered. Then no `info` means OpenStreetMap has no matching place. */
    private class Answer(val heard: Boolean, val info: PlaceInfo?)

    fun cached(p: Place): PlaceInfo? = cache[p.id]

    /** On the main thread. */
    suspend fun info(p: Place): PlaceInfo? = withContext(Dispatchers.Main.immediate) {
        cache[p.id]?.let { c ->
            val age = Instant.now().epochSecond - c.fetched.epochSecond
            if (age < (if (c.empty) 3 else 14) * 86_400) return@withContext if (c.empty) null else c
        }
        val asked = inflight.getOrPut(p.id) { Session.scope.async { fetch(p) } }
        val got = asked.await()
        inflight.remove(p.id)
        // No server answered: don't keep anything, so the next visit tries again.
        if (!got.heard) return@withContext null
        // Reached, no match: remember that for a few days.
        val kept = got.info ?: PlaceInfo()
        cache[p.id] = kept
        val all = cache.toMap()
        withContext(Dispatchers.IO) { runCatching { file.writeText(Api.json.encodeToString(all)) } }
        if (kept.empty) null else kept
    }

    @Serializable private data class Response(val elements: List<Element>)
    @Serializable private data class Element(val lat: Double? = null, val lon: Double? = null, val center: Center? = null, val tags: Map<String, String>? = null)
    @Serializable private data class Center(val lat: Double, val lon: Double)

    /** Public Overpass servers, most reliable first. Each gets 7 s. */
    private val servers = listOf("https://overpass.openstreetmap.fr/api/interpreter", "https://overpass-api.de/api/interpreter",
        "https://overpass.private.coffee/api/interpreter", "https://overpass.kumi.systems/api/interpreter")
    private val http by lazy { OkHttpClient.Builder().callTimeout(7, TimeUnit.SECONDS).build() }

    private suspend fun fetch(p: Place): Answer = withContext(Dispatchers.IO) {
        val around = "(around:110,${p.lat},${p.lng})"
        val query = """
            [out:json][timeout:12];
            (nwr$around["name"]["amenity"~"^(restaurant|cafe|bar|pub|fast_food|food_court|biergarten|ice_cream|nightclub)$"];
             nwr$around["name"]["shop"~"^(bakery|coffee|pastry|confectionery)$"];);
            out tags center 80;
        """.trimIndent()
        for (host in servers) {
            val req = Request.Builder().url(host).post(FormBody.Builder().add("data", query).build())
                .header("User-Agent", "Chili-Android/1.0 (+https://server-production-86e3bd3e.up.railway.app)").header("Accept", "*/*").build()
            // Overpass reports its own failures as a 200 HTML page, so only trust a body that is JSON.
            val r = runCatching {
                http.newCall(req).execute().use { a -> if (a.code != 200) null else a.body.string().takeIf { it.trimStart().startsWith("{") }?.let { Api.json.decodeFromString<Response>(it) } }
            }.getOrNull() ?: continue
            return@withContext Answer(true, best(r.elements, p))
        }
        Answer(false, null)
    }

    /** The OSM entry whose name best matches ours, nearest first on a tie. */
    private fun best(els: List<Element>, p: Place): PlaceInfo? {
        val ours = tokens(p.name)
        if (ours.isEmpty()) return null
        var pick: Triple<Double, Double, Map<String, String>>? = null
        for (e in els) {
            val tags = e.tags ?: continue; val name = tags["name"] ?: continue
            val shared = (ours intersect (tokens(name) + tokens(tags["name:en"] ?: ""))).size
            if (shared == 0) continue
            val score = shared.toDouble() / max(ours.size, 1)
            val dist = hypot((e.lat ?: e.center?.lat ?: p.lat) - p.lat, ((e.lon ?: e.center?.lon ?: p.lng) - p.lng) * cos(Math.toRadians(p.lat)))
            val now = pick
            if (now == null || score > now.first || (score == now.first && dist < now.second)) pick = Triple(score, dist, tags)
        }
        val t = pick?.takeIf { it.first >= 0.5 }?.third ?: return null
        return PlaceInfo(t["opening_hours"], t["cuisine"], t["website"] ?: t["contact:website"], t["phone"] ?: t["contact:phone"], Instant.now(), t)
    }

    private val stop = setOf("the", "cafe", "café", "coffee", "restaurant", "bar", "and", "&", "co", "by", "de", "la", "le", "el")
    private fun tokens(s: String): Set<String> {
        val words = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length > 1 }
        return words.filter { it !in stop }.toSet().ifEmpty { words.toSet() }
    }
}

/** Reading OSM opening_hours: "Mo-Fr 08:00-22:00; Sa,Su 09:00-01:00". */
class OpeningHours private constructor(
    /** Monday = 0. Minutes from midnight; an end past 1440 runs into the next day. */
    val week: List<List<IntRange>>, val everyDay24: Boolean,
) {
    /** "Open until 11:00 PM" or "Closed until Tue 9:00 AM", in the place's own time zone. */
    fun status(now: Instant = Instant.now(), zone: ZoneId? = null): Pair<Boolean, String>? {
        if (everyDay24) return true to L("Open 24 hours")
        val z = ZonedDateTime.ofInstant(now, zone ?: ZoneId.systemDefault())
        val m = z.hour * 60 + z.minute; val d = z.dayOfWeek.value - 1
        week[d].firstOrNull { m in it && m < it.last }?.let { return true to L("Open until %@", clock(it.last)) }
        week[(d + 6) % 7].firstOrNull { it.last > 1440 && m < it.last - 1440 }?.let { return true to L("Open until %@", clock(it.last)) }
        week[d].firstOrNull { it.first > m }?.let { return false to L("Closed until %@", clock(it.first)) }
        for (step in 1..7) {
            val nd = (d + step) % 7
            week[nd].firstOrNull()?.let { r ->
                val at = clock(r.first)
                return false to if (step == 1) L("Closed until tomorrow %@", at) else L("Closed until %@ %@", dayName(nd), at)
            }
        }
        return null
    }

    /** Mon … Sun rows for the full week. */
    val rows: List<Pair<String, String>> get() = (0 until 7).map { d ->
        dayName(d) to if (week[d].isEmpty()) L("Closed") else week[d].joinToString(", ") { if (it.first == 0 && it.last >= 1440) L("Open 24 hours") else "${clock(it.first)} – ${clock(it.last)}" }
    }

    companion object {
        private val names = listOf("mo", "tu", "we", "th", "fr", "sa", "su")
        private val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
        private val quoted = Regex("\"[^\"]*\"")
        private val addRule = Regex("(?<=[\\d+]),\\s*(?=(?i:mo|tu|we|th|fr|sa|su|ph|sh)\\b)")
        private val holidays = Regex("^(?i:(ph|sh)\\s*,\\s*)+(?=[a-zA-Z])")

        fun of(raw: String): OpeningHours? {
            val s = raw.trim()
            if (s == "24/7") return OpeningHours(List(7) { listOf(0..1440) }, true)
            val week = MutableList(7) { emptyList<IntRange>() }
            var any = false
            // "Mo-Fr 09:00-17:00, Sa 10:00-14:00": a comma before a day starts a rule that adds to the ones before it, where a
            // semicolon's replaces them. Words in quotes, and what comes after "||", are notes.
            val plain = addRule.replace(quoted.replace(s.substringBefore("||"), ""), ";&")
            for (part in plain.split(";").map { it.trim() }) {
                if (part.isEmpty()) continue
                val adds = part.startsWith("&")
                // "PH,Mo-Su": public holidays, and every day as well.
                val rule = holidays.replace((if (adds) part.drop(1) else part).trim(), "")
                val lower = rule.lowercase()
                if (lower.startsWith("ph") || lower.startsWith("sh") || months.any { lower.startsWith(it) }) continue
                // Split into the day part and the time part at the first digit or "off"/"closed".
                val cut = rule.indexOfFirst { it.isDigit() }.takeIf { it >= 0 } ?: lower.indexOf("off").takeIf { it >= 0 } ?: lower.indexOf("closed").takeIf { it >= 0 } ?: rule.length
                val dayPart = rule.substring(0, cut).trim(); val timePart = rule.substring(cut).trim().lowercase()
                var days = mutableListOf<Int>()
                if (dayPart.isEmpty()) days = (0 until 7).toMutableList() else {
                    for (piece in dayPart.lowercase().split(",").filter { it.isNotEmpty() }) {
                        val bits = piece.split("-").filter { it.isNotEmpty() }.map { it.trim().take(2) }
                        if (bits.firstOrNull() == "ph") continue
                        val a = names.indexOf(bits.firstOrNull() ?: "")
                        if (a < 0) { days = mutableListOf(); break }
                        val b = if (bits.size == 2) names.indexOf(bits[1]) else -1
                        if (b >= 0) { var d = a; while (true) { days += d; if (d == b) break; d = (d + 1) % 7 } } else days += a
                    }
                    if (days.isEmpty()) continue
                }
                if (timePart.startsWith("off") || timePart.startsWith("closed")) { for (d in days) week[d] = emptyList(); any = true; continue }
                val ranges = ArrayList<IntRange>()
                for (span in timePart.split(",")) {
                    val ends = span.replace("+", "").split("-").map { it.trim() }.filter { it.isNotEmpty() }
                    val a = ends.firstOrNull()?.let(::minutes) ?: continue
                    var b = if (ends.size > 1) minutes(ends[1]) ?: 1440 else 1440
                    if (b <= a) b += 1440
                    ranges += a..b
                }
                if (ranges.isEmpty()) continue
                for (d in days) week[d] = if (adds) (week[d] + ranges).sortedBy { it.first } else ranges
                any = true
            }
            return if (any) OpeningHours(week, false) else null
        }

        private fun minutes(s: String): Int? {
            val p = s.split(":").mapNotNull { it.toIntOrNull() }
            return if (p.size != 2 || p[0] !in 0..48 || p[1] !in 0..59) null else p[0] * 60 + p[1]
        }
        fun dayName(d: Int): String = DayOfWeek.of(d + 1).getDisplayName(TextStyle.SHORT_STANDALONE, Locale.forLanguageTag(L10n.language))
        fun clock(minutes: Int): String { val m = minutes % 1440; return Clock.time(LocalTime.of(m / 60, m % 60), short = m % 60 == 0) }
    }
}

/** Times of day the way this phone writes them: 24-hour or with AM and PM, as set on the phone. */
object Clock {
    private val locale get() = Locale.forLanguageTag(L10n.language)
    private val full get() = runCatching { android.text.format.DateFormat.is24HourFormat(ChiliApp.instance) }.getOrDefault(true)
    /** `short`: on the hour, "7 PM" instead of "7:00 PM". By the 24-hour clock it's always "19:00". */
    fun time(t: LocalTime, short: Boolean = false): String =
        java.time.format.DateTimeFormatter.ofPattern(if (full) "HH:mm" else if (short) "h a" else "h:mm a", locale).format(t)
    fun time(at: Instant, zone: ZoneId? = null, short: Boolean = false): String = time(ZonedDateTime.ofInstant(at, zone ?: ZoneId.systemDefault()).toLocalTime(), short)
}
