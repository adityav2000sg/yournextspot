package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import kotlinx.coroutines.*
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.text.Normalizer
import java.time.*
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.*

// Opening hours, cuisine and contact details from OpenStreetMap (PlaceExtras.swift). Apple's map doesn't hand apps a
// place's hours, so we read them from OpenStreetMap (free, worldwide, community-maintained) and keep them on the phone.

@Serializable
data class PlaceInfo(
    val hours: String? = null,
    val cuisine: String? = null,
    val website: String? = null,
    val phone: String? = null,
    val fetched: Long = 0,
    /** Everything else OpenStreetMap knows (outdoor seating, Wi-Fi, payment, diets…). */
    val tags: Map<String, String>? = null,
) {
    data class Fact(val icon: String, val text: String)

    /** "Good to know", in our words. Only facts someone has actually mapped; nothing guessed. */
    val facts: List<Fact> get() {
        val t = tags ?: return emptyList()
        fun yes(k: String) = t[k] in setOf("yes", "only", "limited", "designated")
        val out = mutableListOf<Fact>()
        if (yes("outdoor_seating")) out += Fact("sun.max", L("Outdoor seating"))
        t["internet_access"]?.let { if (it in setOf("wlan", "yes", "wifi")) out += Fact("wifi", if (t["internet_access:fee"] == "yes") L("Paid Wi-Fi") else L("Free Wi-Fi")) }
        if (t["drive_through"] == "yes") out += Fact("car", L("Drive-thru"))
        if (t["takeaway"] == "only") out += Fact("bag", L("Takeaway only")) else if (yes("takeaway")) out += Fact("bag", L("Takeaway"))
        if (yes("delivery")) out += Fact("scooter", L("Delivery"))
        when (t["reservation"]) {
            "required" -> out += Fact("calendar.badge.exclamationmark", L("Booking required"))
            "yes", "recommended" -> out += Fact("calendar", L("Takes bookings"))
            "no" -> out += Fact("figure.walk", L("Walk-ins only"))
        }
        if (t["diet:vegan"] == "only") out += Fact("leaf", L("All vegan"))
        else if (t["diet:vegetarian"] == "only") out += Fact("leaf", L("All vegetarian"))
        else {
            if (yes("diet:vegetarian")) out += Fact("leaf", L("Vegetarian options"))
            if (yes("diet:vegan")) out += Fact("leaf.fill", L("Vegan options"))
        }
        if (yes("diet:halal")) out += Fact("checkmark.seal", L("Halal"))
        if (yes("diet:kosher")) out += Fact("checkmark.seal", L("Kosher"))
        if (yes("diet:gluten_free")) out += Fact("checkmark.seal", L("Gluten-free options"))
        if (t["wheelchair"] == "yes") out += Fact("figure.roll", L("Step-free access"))
        if (t["air_conditioning"] == "yes") out += Fact("snowflake", L("Air-conditioned"))
        if (t["smoking"] == "no") out += Fact("nosign", L("Smoke-free")) else if (t["smoking"] == "outside") out += Fact("smoke", L("Smoking outside"))
        if (t["dog"] == "yes") out += Fact("pawprint", L("Dogs welcome"))
        // How to pay stays in English (it's matched by name): show it through loc().
        if (t["payment:cash"] == "no") out += Fact("creditcard", "Card only")
        else if (t["payment:cards"] == "no" && t["payment:credit_cards"] == "no") out += Fact("banknote", "Cash only")
        if (t["payment:google_pay"] == "yes") out += Fact("creditcard", "Google Pay")
        else if (t["payment:contactless"] == "yes") out += Fact("wave.3.right", "Contactless")
        return out
    }

    val instagram: String? get() {
        var h = tags?.get("contact:instagram") ?: tags?.get("instagram") ?: return null
        if (h.startsWith("http")) return h
        h = h.replace("@", "")
        return "https://instagram.com/$h"
    }

    /** OSM cuisine tags look like "indian;vegetarian" or "coffee_shop". Make the first one readable. */
    val cuisineName: String? get() {
        val first = cuisine?.split(";")?.firstOrNull()?.trim()?.ifEmpty { null } ?: return null
        if (first.lowercase() in setOf("coffee_shop", "coffee", "cafe", "regional", "international", "bar", "pub")) return null
        return first.replace("_", " ").split(" ").joinToString(" ") { it.replaceFirstChar(Char::titlecase) }
    }

    val isEmpty get() = hours == null && cuisine == null && tags.isNullOrEmpty()
}

object PlaceInfoStore {
    private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }
    private val file get() = File(ChiliApp.instance.cacheDir, "place-info-v3.json")
    private val cache: MutableMap<String, PlaceInfo> by lazy {
        runCatching { json.decodeFromString<Map<String, PlaceInfo>>(file.readText()).toMutableMap() }.getOrElse { HashMap() }
    }
    private val inflight = HashMap<String, Deferred<PlaceInfo?>>()
    private val client by lazy { OkHttpClient.Builder().connectTimeout(7, TimeUnit.SECONDS).readTimeout(7, TimeUnit.SECONDS).callTimeout(8, TimeUnit.SECONDS).build() }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    fun cached(p: Place): PlaceInfo? = synchronized(cache) { cache[p.id] }

    suspend fun info(p: Place): PlaceInfo? {
        cached(p)?.let { c ->
            val age = System.currentTimeMillis() - c.fetched
            if (age < (if (c.isEmpty) 3 else 14) * 86_400_000L) return if (c.isEmpty) null else c
        }
        val t = inflight[p.id] ?: scope.async {
            // Reached OSM, no match: remember that for a few days. No server answered: nothing kept, so the next look tries again.
            val got = withContext(Dispatchers.IO) { fetch(p) } ?: return@async null
            val keep = got.second ?: PlaceInfo(fetched = System.currentTimeMillis())
            synchronized(cache) { cache[p.id] = keep }
            withContext(Dispatchers.IO) { runCatching { file.writeText(json.encodeToString(synchronized(cache) { cache.toMap() })) } }
            keep
        }.also { inflight[p.id] = it }
        val v = t.await()
        inflight.remove(p.id)
        return v?.takeIf { !it.isEmpty }
    }

    /** Public Overpass servers, most reliable first. Each gets 7 s. */
    private val servers = listOf(
        "https://overpass.openstreetmap.fr/api/interpreter",
        "https://overpass-api.de/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
        "https://overpass.kumi.systems/api/interpreter",
    )

    /** Null when no server answered; (true, null) when OSM answered but has no matching place. */
    private fun fetch(p: Place): Pair<Boolean, PlaceInfo?>? {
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
            val text = runCatching { client.newCall(req).execute().use { r -> if (r.code == 200) r.body?.string() else null } }.getOrNull() ?: continue
            // Overpass reports its own failures as a 200 HTML page, so only trust a body that is JSON.
            if (!text.trimStart().startsWith("{")) continue
            val els = runCatching { json.parseToJsonElement(text).jsonObject["elements"]?.jsonArray }.getOrNull() ?: continue
            return true to best(els, p)
        }
        return null
    }

    /** The OSM entry whose name best matches ours, nearest first on a tie. */
    private fun best(els: JsonArray, p: Place): PlaceInfo? {
        val ours = tokens(p.name)
        if (ours.isEmpty()) return null
        var pick: Triple<Double, Double, Map<String, String>>? = null
        for (e in els) {
            val o = e.jsonObject
            val tags = o["tags"]?.jsonObject?.mapValues { it.value.jsonPrimitive.content } ?: continue
            val name = tags["name"] ?: continue
            val theirs = tokens(name) + tokens(tags["name:en"] ?: "")
            val shared = ours.intersect(theirs).size.toDouble()
            if (shared <= 0) continue
            val score = shared / max(ours.size, 1)
            val c = o["center"]?.jsonObject
            val lat = o["lat"]?.jsonPrimitive?.doubleOrNull ?: c?.get("lat")?.jsonPrimitive?.doubleOrNull ?: p.lat
            val lon = o["lon"]?.jsonPrimitive?.doubleOrNull ?: c?.get("lon")?.jsonPrimitive?.doubleOrNull ?: p.lng
            val dist = hypot(lat - p.lat, (lon - p.lng) * cos(p.lat * PI / 180))
            val pk = pick
            if (pk == null || score > pk.first || (score == pk.first && dist < pk.second)) pick = Triple(score, dist, tags)
        }
        val pk = pick ?: return null
        if (pk.first < 0.5) return null
        val t = pk.third
        return PlaceInfo(t["opening_hours"], t["cuisine"], t["website"] ?: t["contact:website"], t["phone"] ?: t["contact:phone"], System.currentTimeMillis(), t)
    }

    private fun tokens(s: String): Set<String> {
        val stop = setOf("the", "cafe", "café", "coffee", "restaurant", "bar", "and", "&", "co", "by", "de", "la", "le", "el")
        val folded = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase()
        val words = folded.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length > 1 }
        val kept = words.filter { it !in stop }.toSet()
        return kept.ifEmpty { words.toSet() }
    }
}

/** Whether a place is open now, opens later today, or is done for the day. Unknown when OpenStreetMap has no hours. */
sealed interface OpenToday { data object Open : OpenToday; data object Unknown : OpenToday; data class OpensAt(val minutes: Int) : OpenToday; data object Shut : OpenToday }

/** Reading OSM opening_hours ("Mo-Fr 08:00-22:00; Sa,Su 09:00-01:00"). Monday = 0; an end past 1440 runs into the next day. */
class OpeningHours private constructor() {
    var week: Array<List<IntRange>> = Array(7) { emptyList() }; private set
    var everyDay24 = false; private set

    companion object {
        operator fun invoke(raw: String): OpeningHours? = OpeningHours().takeIf { it.parse(raw) }

        private fun minutes(s: String): Int? {
            val p = s.split(":").mapNotNull { it.toIntOrNull() }
            if (p.size != 2 || p[0] !in 0..48 || p[1] !in 0..59) return null
            return p[0] * 60 + p[1]
        }

        fun dayName(d: Int): String = DayOfWeek.of(d + 1).getDisplayName(TextStyle.SHORT_STANDALONE, Locale.forLanguageTag(L10n.language))

        fun clock(minutes: Int): String {
            val m = minutes % 1440
            val t = LocalTime.of(m / 60, m % 60)
            val loc = Locale.forLanguageTag(L10n.language)
            val f = if (android.text.format.DateFormat.is24HourFormat(ChiliApp.instance)) DateTimeFormatter.ofPattern(if (m % 60 == 0) "H:mm" else "H:mm", loc)
                    else DateTimeFormatter.ofPattern(if (m % 60 == 0) "h a" else "h:mm a", loc)
            return t.format(f)
        }
    }

    private fun parse(raw: String): Boolean {
        val s = raw.trim()
        if (s == "24/7") { everyDay24 = true; week = Array(7) { listOf(0..1440) }; return true }
        val names = listOf("mo", "tu", "we", "th", "fr", "sa", "su")
        val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
        var any = false
        // A comma before a day starts a rule that adds to the ones before it, where a semicolon's replaces them.
        val plain = s.split("||").first()
            .replace(Regex("\"[^\"]*\""), "")
            .replace(Regex("(?<=[\\d+]),\\s*(?=(?i:mo|tu|we|th|fr|sa|su|ph|sh)\\b)"), ";&")
        for (part0 in plain.split(";")) {
            val part = part0.trim()
            if (part.isEmpty()) continue
            val adds = part.startsWith("&")
            val rule = (if (adds) part.drop(1) else part).trim().replace(Regex("^(?i:(ph|sh)\\s*,\\s*)+(?=[a-zA-Z])"), "")
            val lower = rule.lowercase()
            if (lower.startsWith("ph") || lower.startsWith("sh") || months.any { lower.startsWith(it) }) continue
            val cut = rule.indexOfFirst { it.isDigit() }.takeIf { it >= 0 }
                ?: lower.indexOf("off").takeIf { it >= 0 } ?: lower.indexOf("closed").takeIf { it >= 0 } ?: rule.length
            val dayPart = rule.substring(0, cut).trim()
            val timePart = rule.substring(cut).trim().lowercase()
            var days = mutableListOf<Int>()
            if (dayPart.isEmpty()) days = (0 until 7).toMutableList() else {
                var bad = false
                for (piece in dayPart.lowercase().split(",")) {
                    val bits = piece.split("-").map { it.trim().take(2) }
                    if (bits.firstOrNull() == "ph") continue
                    val a = names.indexOf(bits.firstOrNull())
                    if (a < 0) { bad = true; break }
                    val b = if (bits.size == 2) names.indexOf(bits[1]) else -1
                    if (b >= 0) { var d = a; while (true) { days += d; if (d == b) break; d = (d + 1) % 7 } } else days += a
                }
                if (bad) days.clear()
                if (days.isEmpty()) continue
            }
            if (timePart.startsWith("off") || timePart.startsWith("closed")) { for (d in days) week[d] = emptyList(); any = true; continue }
            val ranges = mutableListOf<IntRange>()
            for (span in timePart.split(",")) {
                val ends = span.replace("+", "").split("-").map { it.trim() }
                val a = ends.firstOrNull()?.let(::minutes) ?: continue
                var b = if (ends.size > 1) minutes(ends[1]) ?: 1440 else 1440
                if (b <= a) b += 1440
                ranges += a..b
            }
            if (ranges.isEmpty()) continue
            for (d in days) week[d] = if (adds) (week[d] + ranges).sortedBy { it.first } else ranges
            any = true
        }
        return any
    }

    private fun parts(now: Instant, zone: ZoneId): Pair<Int, Int> {
        val z = now.atZone(zone)
        return (z.hour * 60 + z.minute) to (z.dayOfWeek.value - 1)
    }

    /** "Open until 11:00 PM" or "Closed until Tue 9:00 AM", in the place's own time zone. */
    fun status(now: Instant = Instant.now(), zone: ZoneId): Pair<Boolean, String>? {
        if (everyDay24) return true to L("Open 24 hours")
        val (m, d) = parts(now, zone)
        week[d].firstOrNull { m in it && m < it.last }?.let { return true to L("Open until %@", clock(it.last)) }
        val y = (d + 6) % 7
        week[y].firstOrNull { it.last > 1440 && m < it.last - 1440 }?.let { return true to L("Open until %@", clock(it.last)) }
        week[d].firstOrNull { it.first > m }?.let { return false to L("Closed until %@", clock(it.first)) }
        for (step in 1..7) {
            val nd = (d + step) % 7
            val r = week[nd].firstOrNull() ?: continue
            val at = clock(r.first)
            return false to if (step == 1) L("Closed until tomorrow %@", at) else L("Closed until %@ %@", dayName(nd), at)
        }
        return null
    }

    /** Open now, opening later today, or done for the day. */
    fun today(now: Instant = Instant.now(), zone: ZoneId): OpenToday {
        if (everyDay24) return OpenToday.Open
        val (m, d) = parts(now, zone)
        if (week[d].any { m in it && m < it.last }) return OpenToday.Open
        if (week[(d + 6) % 7].any { it.last > 1440 && m < it.last - 1440 }) return OpenToday.Open
        week[d].firstOrNull { it.first > m }?.let { return OpenToday.OpensAt(it.first) }
        return OpenToday.Shut
    }

    /** Mon … Sun rows for the full week. */
    val rows: List<Pair<String, String>> get() = (0 until 7).map { d ->
        val text = if (week[d].isEmpty()) L("Closed") else week[d].joinToString(", ") { r ->
            if (r.first == 0 && r.last >= 1440) L("Open 24 hours") else "${clock(r.first)} – ${clock(r.last)}"
        }
        dayName(d) to text
    }
}

/**
 * The clock where a spot is (CityClock in HomeParts.swift). The iPhone asks Apple's geocoder; Android has no such lookup
 * on the phone, so a country with one clock gives it straight away, and a country with several gives the one whose
 * hours match the spot's longitude. Kept once found.
 */
object CityClock {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val zones: MutableMap<String, String> by lazy {
        runCatching { Json.decodeFromString<Map<String, String>>(prefs.getString("cityClocks", null) ?: "{}").toMutableMap() }.getOrElse { HashMap() }
    }

    private fun key(p: Place) = if (p.cityKey == "Elsewhere") String.format(Locale.US, "%.1f,%.1f", p.lat, p.lng) else p.cityKey

    /** The clock where a spot is, if it can be told. */
    fun ready(p: Place): ZoneId? {
        val k = key(p)
        zones[k]?.let { return runCatching { ZoneId.of(it) }.getOrNull() }
        val z = guess(p) ?: return null
        zones[k] = z.id
        prefs.edit().putString("cityClocks", Json.encodeToString(zones.toMap())).apply()
        return z
    }
    suspend fun known(p: Place): ZoneId? = ready(p)

    private fun guess(p: Place): ZoneId? {
        val country = p.country.uppercase().ifEmpty { return null }
        val ids = runCatching { android.icu.util.TimeZone.getAvailableIDs(android.icu.util.TimeZone.SystemTimeZoneType.CANONICAL_LOCATION, country, null).toList() }.getOrNull()
            ?.filter { runCatching { ZoneId.of(it) }.isSuccess } ?: return null
        if (ids.isEmpty()) return null
        if (ids.size == 1) return ZoneId.of(ids[0])
        // The phone's own clock when it's one of that country's and its hours fit the spot.
        val now = Instant.now()
        fun fit(id: String): Double { val off = ZoneId.of(id).rules.getStandardOffset(now).totalSeconds / 3600.0; return abs(off * 15 - p.lng) }
        val mine = ZoneId.systemDefault().id
        if (mine in ids && fit(mine) < 10) return ZoneId.of(mine)
        return ZoneId.of(ids.minBy(::fit))
    }
}

/** Open now and Nearest, for the Hit list and every list (WantNow.swift). */
object WantNow {
    /** From OpenStreetMap hours we already have on the phone; unknown when there aren't any (RightNow.today). */
    fun today(p: Place, now: Instant = Instant.now()): OpenToday {
        // Closed for good is shut every day: every pick that skips shut places skips it too.
        if (ClosedPlaces.isClosed(p)) return OpenToday.Shut
        val raw = PlaceInfoStore.cached(p)?.hours ?: return OpenToday.Unknown
        val oh = OpeningHours(raw) ?: return OpenToday.Unknown
        val zone = CityClock.ready(p) ?: return OpenToday.Unknown
        return oh.today(now, zone)
    }

    /** Open now, from hours already on the phone. Unknown hours aren't open as far as this filter knows. */
    fun isOpen(p: Place) = today(p) == OpenToday.Open
    fun isUnknown(p: Place) = today(p) == OpenToday.Unknown

    fun metres(p: Place, lat: Double, lng: Double): Double {
        val r = 6_371_000.0
        val dLat = Math.toRadians(p.lat - lat); val dLng = Math.toRadians(p.lng - lng)
        val a = sin(dLat / 2).pow(2) + cos(Math.toRadians(lat)) * cos(Math.toRadians(p.lat)) * sin(dLng / 2).pow(2)
        return 2 * r * asin(sqrt(a))
    }

    /** Fetches hours for the spots that don't have any yet, nearest first, four at a time; `tick` runs as they land. */
    suspend fun loadHours(places: List<Place>, near: Pair<Double, Double>?, limit: Int = 40, tick: () -> Unit) = coroutineScope {
        tick()
        var todo = places.filter { PlaceInfoStore.cached(it) == null }
        if (near != null) todo = todo.sortedBy { metres(it, near.first, near.second) }
        todo = todo.take(limit)
        for (batch in todo.chunked(4)) {
            if (!isActive) break
            batch.map { p -> async { PlaceInfoStore.info(p) } }.awaitAll()
            tick()
        }
    }
}

/** "From Priya": who put a spot on your Hit list, kept on this phone (the server's lists have no field for it). */
object WantReasons {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var from by androidx.compose.runtime.mutableStateOf<Map<String, String>>(
        runCatching { Json.decodeFromString<Map<String, String>>(ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getString("wantReasons", null) ?: "{}") }.getOrElse { emptyMap() })

    /** "From Priya", or null when it wasn't a friend's visit that put it there. */
    fun reason(p: Place): String? = from[p.id]?.let { L("From %@", it) }

    fun set(id: String, friend: String?) {
        if (from[id] == friend) return
        from = if (friend == null) from - id else from + (id to friend)
        prefs.edit().putString("wantReasons", Json.encodeToString(from)).apply()
    }

    fun first(name: String): String = FirstName.of(name)
}

/**
 * Closed for good. Anyone can say a place has shut for good; once two people have, it's closed for everyone. Closed
 * places are dimmed in lists, skipped in picks, and your own flag counts for you straight away. (ClosedPlaces.swift)
 */
object ClosedPlaces {
    @Serializable private data class Entry(val closed: Boolean, val mine: Boolean, val at: Long)
    private val json = Json { ignoreUnknownKeys = true }
    private val file get() = File(ChiliApp.instance.filesDir, "closed-places.json")
    private val cache: MutableMap<String, Entry> by lazy { runCatching { json.decodeFromString<Map<String, Entry>>(file.readText()).toMutableMap() }.getOrElse { HashMap() } }
    var closed by androidx.compose.runtime.mutableStateOf(setOf<String>()); private set
    var mine by androidx.compose.runtime.mutableStateOf(setOf<String>()); private set
    private var started = false
    private var checking = false
    private const val DAY = 86_400_000L

    private fun load() { if (started) return; started = true; closed = cache.filter { it.value.closed }.keys; mine = cache.filter { it.value.mine }.keys }

    fun isClosed(p: Place): Boolean { load(); return p.id in closed || p.id in mine }
    fun isClosed(id: String): Boolean { load(); return id in closed || id in mine }
    fun saidClosed(p: Place): Boolean { load(); return p.id in mine }

    private fun save() { runCatching { file.writeText(json.encodeToString(cache.toMap())) } }

    fun reset() { cache.clear(); closed = emptySet(); mine = emptySet(); file.delete() }

    @Serializable private data class Check(val closed: List<String> = emptyList(), val mine: List<String>? = null)
    @Serializable private data class Flagged(val closed: Boolean = false)

    /** Every place you have on the phone (visits, hit list, lists), checked in batches; each at most once a day. */
    suspend fun refresh() {
        load()
        if (AppConfig.demo || Api.token == null || checking) return
        checking = true
        try {
            val keys = HashSet<String>()
            Store.visits.forEach { keys += it.place.id }; Store.wantToGo.forEach { keys += it.id }; Store.lists.forEach { l -> l.places.forEach { keys += it.id } }
            val now = System.currentTimeMillis()
            val due = keys.filter { k -> cache[k]?.let { now - it.at > DAY } ?: true }.sorted()
            if (due.isEmpty()) return
            for (batch in due.chunked(200)) {
                // A failed batch stays due and is tried again next time; nothing is marked closed on a guess.
                val r = runCatching { Api.call<Check>("POST", "/places/closed/check", buildJsonObject { put("keys", JsonArray(batch.map(::JsonPrimitive))) }) }.getOrNull() ?: continue
                val c = r.closed.toSet(); val m = (r.mine ?: emptyList()).toSet()
                for (k in batch) cache[k] = Entry(k in c, k in m, now)
            }
            closed = cache.filter { it.value.closed }.keys; mine = cache.filter { it.value.mine }.keys
            save()
        } finally { checking = false }
    }

    /** "Closed for good?" from a place's menu. Counts for you at once, with Undo. */
    suspend fun flag(p: Place) {
        set(p.id, true)
        Store.offerUndo(L("Marked %@ as closed for good", p.name)) { Session.scope.launch { unflag(p, quiet = true) } }
        if (AppConfig.demo) return
        val ok = Store.saving(L("Couldn't save that.")) {
            val r = Api.call<Flagged>("POST", "/places/closed", buildJsonObject {
                put("key", p.id); put("name", p.name); put("applePlaceId", p.id); put("lat", p.lat); put("lng", p.lng)
            })
            if (r.closed) setClosed(p.id)
        }
        if (!ok) set(p.id, false)
    }

    /** It's still open after all: takes your flag back. */
    suspend fun unflag(p: Place, quiet: Boolean = false) {
        set(p.id, false)
        if (!quiet) Store.banner = L("Thanks. %@ is back on.", p.name)
        if (AppConfig.demo) return
        val ok = Store.saving(L("Couldn't save that.")) { Api.call<JsonObject>("DELETE", "/places/closed", query = mapOf("key" to p.id)) }
        if (ok) { cache[p.id]?.let { cache[p.id] = it.copy(at = 0) }; save() } else set(p.id, true)
    }

    private fun set(key: String, on: Boolean) {
        load()
        cache[key] = (cache[key] ?: Entry(false, false, 0)).copy(mine = on)
        mine = if (on) mine + key else mine - key
        save()
    }

    private fun setClosed(key: String) {
        cache[key] = (cache[key] ?: Entry(true, true, System.currentTimeMillis())).copy(closed = true)
        closed = closed + key
        save()
    }
}

