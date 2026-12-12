package com.adityavaidya.chili.data

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.FormBody
import okhttp3.OkHttpClient
import okhttp3.Request
import java.text.Normalizer
import java.time.DayOfWeek
import java.time.LocalTime
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle
import java.util.Locale
import java.util.concurrent.TimeUnit
import kotlin.math.cos
import kotlin.math.hypot

/** What OpenStreetMap knows about a spot: hours, cuisine, website, phone and the rest of its tags. The iPhone's PlaceInfo. */
@Serializable
data class PlaceInfo(val hours: String? = null, val cuisine: String? = null, val website: String? = null, val phone: String? = null, val tags: Map<String, String> = emptyMap()) {
    data class Fact(val icon: String, val text: String)

    /** "Good to know", in our words. Only facts someone has actually mapped; nothing guessed. */
    val facts: List<Fact>
        get() {
            val t = tags
            fun yes(k: String) = t[k] in setOf("yes", "only", "limited", "designated")
            val out = ArrayList<Fact>()
            if (yes("outdoor_seating")) out += Fact("sun", "Outdoor seating")
            if (t["internet_access"] in setOf("wlan", "yes", "wifi")) out += Fact("wifi", if (t["internet_access:fee"] == "yes") "Paid Wi-Fi" else "Free Wi-Fi")
            if (t["drive_through"] == "yes") out += Fact("car", "Drive-thru")
            if (t["takeaway"] == "only") out += Fact("bag", "Takeaway only") else if (yes("takeaway")) out += Fact("bag", "Takeaway")
            if (yes("delivery")) out += Fact("scooter", "Delivery")
            when (t["reservation"]) {
                "required" -> out += Fact("calendar", "Booking required")
                "yes", "recommended" -> out += Fact("calendar", "Takes bookings")
                "no" -> out += Fact("walk", "Walk-ins only")
            }
            if (t["diet:vegan"] == "only") out += Fact("leaf", "All vegan")
            else if (t["diet:vegetarian"] == "only") out += Fact("leaf", "All vegetarian")
            else {
                if (yes("diet:vegetarian")) out += Fact("leaf", "Vegetarian options")
                if (yes("diet:vegan")) out += Fact("leaf", "Vegan options")
            }
            if (yes("diet:halal")) out += Fact("seal", "Halal")
            if (yes("diet:kosher")) out += Fact("seal", "Kosher")
            if (yes("diet:gluten_free")) out += Fact("seal", "Gluten-free options")
            if (t["wheelchair"] == "yes") out += Fact("access", "Step-free access")
            if (t["air_conditioning"] == "yes") out += Fact("snow", "Air-conditioned")
            if (t["smoking"] == "no") out += Fact("nosmoke", "Smoke-free") else if (t["smoking"] == "outside") out += Fact("smoke", "Smoking outside")
            if (t["dog"] == "yes") out += Fact("pet", "Dogs welcome")
            if (t["payment:cash"] == "no") out += Fact("card", "Card only")
            else if (t["payment:cards"] == "no" && t["payment:credit_cards"] == "no") out += Fact("cash", "Cash only")
            if (t["payment:google_pay"] == "yes") out += Fact("tap", "Google Pay")
            else if (t["payment:contactless"] == "yes") out += Fact("tap", "Contactless")
            return out
        }

    val instagram: String?
        get() {
            val h = tags["contact:instagram"] ?: tags["instagram"] ?: return null
            return if (h.startsWith("http")) h else "https://instagram.com/" + h.removePrefix("@")
        }

    /** OSM cuisine tags look like "indian;vegetarian": the first one, readable. */
    val cuisineName: String?
        get() {
            val first = cuisine?.split(";")?.firstOrNull()?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            if (first.lowercase() in setOf("coffee_shop", "coffee", "cafe", "regional", "international", "bar", "pub")) return null
            return first.replace("_", " ").split(" ").joinToString(" ") { w -> w.replaceFirstChar { it.uppercase() } }
        }

    val address: String?
        get() {
            val line = listOfNotNull(t("addr:housenumber"), t("addr:street")).joinToString(" ")
            return listOf(line, t("addr:city").orEmpty(), t("addr:postcode").orEmpty()).filter { it.isNotBlank() }.joinToString(", ").ifEmpty { null }
        }
    private fun t(k: String) = tags[k]?.takeIf { it.isNotBlank() }
}

/** Looks spots up on OpenStreetMap (Overpass), once per spot, and keeps the answer on the phone. */
object PlaceInfoStore {
    private val http = OkHttpClient.Builder().callTimeout(8, TimeUnit.SECONDS).build()
    private val servers = listOf(
        "https://overpass.openstreetmap.fr/api/interpreter",
        "https://overpass-api.de/api/interpreter",
        "https://overpass.private.coffee/api/interpreter",
    )
    private val memory = HashMap<String, PlaceInfo?>()

    suspend fun info(context: Context, p: PlaceDto): PlaceInfo? {
        memory[p.key]?.let { return it }
        val prefs = context.getSharedPreferences("chili.placeinfo", Context.MODE_PRIVATE)
        prefs.getString(p.key, null)?.let { s -> runCatching { json.decodeFromString(PlaceInfo.serializer(), s) }.getOrNull()?.let { memory[p.key] = it; return it } }
        val lat = p.lat ?: return null
        val lng = p.lng ?: return null
        val got = withContext(Dispatchers.IO) { fetch(p, lat, lng) } ?: return null
        memory[p.key] = got
        prefs.edit().putString(p.key, json.encodeToString(PlaceInfo.serializer(), got)).apply()
        return got
    }

    private fun fetch(p: PlaceDto, lat: Double, lng: Double): PlaceInfo? {
        val around = "(around:110,$lat,$lng)"
        val q = """[out:json][timeout:12];
(nwr$around["name"]["amenity"~"^(restaurant|cafe|bar|pub|fast_food|food_court|biergarten|ice_cream|nightclub)$"];
 nwr$around["name"]["shop"~"^(bakery|coffee|pastry|confectionery)$"];);
out tags center 80;"""
        for (host in servers) {
            val body = runCatching {
                http.newCall(Request.Builder().url(host).post(FormBody.Builder().add("data", q).build()).header("User-Agent", "Chili-Android/1.0").build())
                    .execute().use { r -> if (r.isSuccessful) r.body.string() else null }
            }.getOrNull() ?: continue
            if (!body.trimStart().startsWith("{")) continue
            val els = runCatching { json.parseToJsonElement(body).jsonObject["elements"]!!.jsonArray }.getOrNull() ?: continue
            return best(els.map { it.jsonObject }, p, lat, lng) ?: PlaceInfo()
        }
        return null
    }

    private fun best(els: List<JsonObject>, p: PlaceDto, lat: Double, lng: Double): PlaceInfo? {
        val ours = tokens(p.name)
        if (ours.isEmpty()) return null
        var pick: Triple<Double, Double, Map<String, String>>? = null
        for (e in els) {
            val tags = e["tags"]?.jsonObject?.mapValues { it.value.jsonPrimitive.contentOrNull.orEmpty() } ?: continue
            val name = tags["name"] ?: continue
            val theirs = tokens(name) + tokens(tags["name:en"].orEmpty())
            val shared = ours.intersect(theirs).size.toDouble()
            if (shared == 0.0) continue
            val score = shared / ours.size
            val c = e["center"]?.jsonObject
            val la = e["lat"]?.jsonPrimitive?.doubleOrNull ?: c?.get("lat")?.jsonPrimitive?.doubleOrNull ?: lat
            val lo = e["lon"]?.jsonPrimitive?.doubleOrNull ?: c?.get("lon")?.jsonPrimitive?.doubleOrNull ?: lng
            val dist = hypot(la - lat, (lo - lng) * cos(lat * Math.PI / 180))
            val cur = pick
            if (cur == null || score > cur.first || (score == cur.first && dist < cur.second)) pick = Triple(score, dist, tags)
        }
        val chosen = pick ?: return null
        if (chosen.first < 0.5) return null
        val t = chosen.third
        return PlaceInfo(t["opening_hours"], t["cuisine"], t["website"] ?: t["contact:website"], t["phone"] ?: t["contact:phone"], t)
    }

    private fun tokens(s: String): Set<String> {
        val stop = setOf("the", "cafe", "coffee", "restaurant", "bar", "and", "co", "by", "de", "la", "le", "el")
        val folded = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{M}"), "")
        val words = folded.split(Regex("[^a-z0-9]+")).filter { it.length > 1 }
        val kept = words.filter { it !in stop }.toSet()
        return kept.ifEmpty { words.toSet() }
    }
}

/** OSM opening_hours ("Mo-Fr 08:00-22:00; Sa,Su 09:00-01:00"), Monday = 0, minutes from midnight. */
class OpeningHours private constructor(private val week: List<List<IntRange>>, private val allDay: Boolean) {
    companion object {
        fun parse(raw: String?): OpeningHours? {
            val s = raw?.trim() ?: return null
            if (s == "24/7") return OpeningHours(List(7) { listOf(0..1440) }, true)
            val names = listOf("mo", "tu", "we", "th", "fr", "sa", "su")
            val months = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")
            val week = MutableList(7) { emptyList<IntRange>() }
            var any = false
            for (rule in s.split(";").map { it.trim() }.filter { it.isNotEmpty() }) {
                val lower = rule.lowercase()
                if (lower.startsWith("ph") || lower.startsWith("sh") || months.any { lower.startsWith(it) }) continue
                val cut = rule.indexOfFirst { it.isDigit() }.takeIf { it >= 0 } ?: lower.indexOf("off").takeIf { it >= 0 } ?: lower.indexOf("closed").takeIf { it >= 0 } ?: rule.length
                val dayPart = rule.substring(0, cut).trim()
                val timePart = rule.substring(cut).trim().lowercase()
                var days = ArrayList<Int>()
                if (dayPart.isEmpty()) days = ArrayList((0..6).toList()) else {
                    for (piece in dayPart.lowercase().split(",")) {
                        val bits = piece.split("-").map { it.trim().take(2) }
                        if (bits.firstOrNull() == "ph") continue
                        val a = names.indexOf(bits.firstOrNull())
                        if (a < 0) { days.clear(); break }
                        val b = if (bits.size == 2) names.indexOf(bits[1]) else -1
                        if (b >= 0) { var d = a; while (true) { days.add(d); if (d == b) break; d = (d + 1) % 7 } } else days.add(a)
                    }
                    if (days.isEmpty()) continue
                }
                if (timePart.startsWith("off") || timePart.startsWith("closed")) { days.forEach { week[it] = emptyList() }; any = true; continue }
                val ranges = ArrayList<IntRange>()
                for (span in timePart.split(",")) {
                    val ends = span.replace("+", "").split("-").map { it.trim() }
                    val a = minutes(ends.firstOrNull()) ?: continue
                    var b = if (ends.size > 1) minutes(ends[1]) ?: 1440 else 1440
                    if (b <= a) b += 1440
                    ranges.add(a..b)
                }
                if (ranges.isEmpty()) continue
                days.forEach { week[it] = ranges }
                any = true
            }
            return if (any) OpeningHours(week, false) else null
        }

        private fun minutes(s: String?): Int? {
            val p = s?.split(":")?.mapNotNull { it.toIntOrNull() } ?: return null
            if (p.size != 2 || p[0] !in 0..48 || p[1] !in 0..59) return null
            return p[0] * 60 + p[1]
        }

        fun clock(minutes: Int): String {
            val m = minutes % 1440
            val t = LocalTime.of(m / 60, m % 60)
            return t.format(DateTimeFormatter.ofPattern(if (m % 60 == 0) "h a" else "h:mm a", Locale.getDefault())).replace("am", "AM").replace("pm", "PM")
        }

        fun dayName(d: Int): String = DayOfWeek.of(d + 1).getDisplayName(TextStyle.SHORT, Locale.getDefault())
    }

    /** "Open · closes 11 PM" or "Closed · opens tomorrow 9 AM". */
    fun status(now: ZonedDateTime = ZonedDateTime.now()): Pair<Boolean, String>? {
        if (allDay) return true to "Open 24 hours"
        val m = now.hour * 60 + now.minute
        val d = now.dayOfWeek.value - 1
        week[d].firstOrNull { m in it && m < it.last }?.let { return true to "Open · closes ${clock(it.last)}" }
        val y = (d + 6) % 7
        week[y].firstOrNull { it.last > 1440 && m < it.last - 1440 }?.let { return true to "Open · closes ${clock(it.last)}" }
        week[d].firstOrNull { it.first > m }?.let { return false to "Closed · opens ${clock(it.first)}" }
        for (step in 1..7) {
            val nd = (d + step) % 7
            week[nd].firstOrNull()?.let { return false to "Closed · opens ${if (step == 1) "tomorrow" else dayName(nd)} ${clock(it.first)}" }
        }
        return null
    }

    val rows: List<Pair<String, String>>
        get() = (0..6).map { d ->
            dayName(d) to if (week[d].isEmpty()) "Closed" else week[d].joinToString(", ") { r ->
                if (r.first == 0 && r.last >= 1440) "Open 24 hours" else "${clock(r.first)} – ${clock(r.last)}"
            }
        }
}
