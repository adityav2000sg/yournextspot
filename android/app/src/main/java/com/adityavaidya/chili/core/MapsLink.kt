package com.adityavaidya.chili.core

import android.net.Uri
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.round

/**
 * Reads the place out of a copied Google Maps or Apple Maps link (MapsLink.swift). Google's Share button copies a short link that says nothing
 * until it's opened, and it often opens to the name and address with no pin, so a link is opened first and its address looked up.
 */
object MapsLink {
    data class Found(
        val name: String? = null, val address: String? = null, val coord: Pair<Double, Double>? = null,
        /** The spot came from looking the address up, not from a pin in the link. `street`: right to the street, not just the city. */
        val lookedUp: Boolean = false, val street: Boolean = false, val city: String? = null,
        /** A plus code in front of the name ("R9Q4+PR"): where in its square degree the spot is, right to a few metres. */
        val plus: Pair<Double, Double>? = null,
        /** The whole line a link carries, to look for the names of real spots in. */
        val line: String? = null,
    ) {
        /** Only a street address: the page of a spot is never called that. */
        val isAddress: Boolean get() = name?.let { address1.matches(it) } == true
        val isEmpty: Boolean get() = name.isNullOrEmpty() && coord == null
    }
    private val address1 = Regex("""(?i)((blk|block)\s+)?\d+[A-Z]?(-\w+)?\s.*\b(st|street|rd|road|ave|avenue|dr|drive|ln|lane|cres|cl|close|walk|way|blvd|pl|place|quay|sq|link|loop|ter|hwy)\b\.?(\s\d+)?$""")
    private const val sq = "[2-9CFGHJMPQRVWX]"

    /** Anything copied: a link, a link with words around it, or just a name. `map` looks addresses up. */
    suspend fun read(raw: String, map: AppleMapControl): Found {
        val text = raw.trim(); val url = firstLink(text) ?: return Found(name = text.takeIf { it.isNotEmpty() && it.length < 80 })
        var f = parse(url)
        if ((f.name == null || f.coord == null) && isMaps(url)) open(url)?.let { (to, title) ->
            val more = parse(to); f = Found(f.name ?: more.name, f.address ?: more.address, f.coord ?: more.coord, plus = f.plus ?: more.plus, line = f.line ?: more.line)
            if (f.name == null && title != null) { val (n, a) = split(title, " · "); f = f.copy(name = n, address = a) }
        }
        // The words that came with the link are the last resort: often the name, on the line above.
        if (f.isEmpty && isMaps(url)) text.lines().map { it.trim() }.firstOrNull { it.isNotEmpty() && it.length < 80 && "http" !in it.lowercase() }?.let { f = f.copy(name = it) }
        val a = f.address
        if (f.coord == null && !a.isNullOrEmpty()) {
            val at = map.geocode(a) ?: f.line?.let { map.geocode(it) }
            if (at != null) f = f.copy(coord = at.lat to at.lng, lookedUp = true, street = at.street.isNotEmpty(), city = at.city.ifEmpty { at.region }.ifEmpty { null })
            val p = f.plus; val c = f.coord; if (p != null && c != null) f = f.copy(coord = near(c, p), lookedUp = false)
        }
        return f
    }
    private val anyLink = Regex("""https?://[^\s<>"]+""", RegexOption.IGNORE_CASE)
    fun firstLink(t: String): String? = anyLink.find(t)?.value?.trimEnd('.', ',', ';', ')', '!', '?')
    private fun host(u: String) = Uri.parse(u).host?.lowercase() ?: ""
    private fun isShortGoogle(u: String) = host(u) in setOf("maps.app.goo.gl", "goo.gl", "g.co")
    private fun isGoogle(u: String) = isShortGoogle(u) || host(u).let { it.startsWith("maps.google.") || ("google." in it && Uri.parse(u).path?.startsWith("/maps") == true) }
    fun isMaps(u: String) = isGoogle(u) || host(u) == "maps.apple.com" || host(u) == "maps.apple"

    // MARK: What the link itself says

    private val pin = Regex("""!3d(-?\d+\.?\d*)!4d(-?\d+\.?\d*)""")
    fun parse(url: String): Found {
        val u = Uri.parse(url.replace("+", "%20")); if (!u.isHierarchical) return Found()
        val q = HashMap<String, String>(); runCatching { u.queryParameterNames.forEach { n -> u.getQueryParameter(n)?.let { q[n] = it } } }
        // Google's cookie page in Europe carries the real link inside it.
        if (u.host?.startsWith("consent.google") == true) q["continue"]?.let { return parse(it) }
        var name: String? = null; var address: String? = null; var line: String? = null; var plus: Pair<Double, Double>? = null
        // !3d1.30!4d103.81 is the pin itself; @1.30,103.81 is only the middle of the map.
        var coord = pin.find(Uri.decode(url))?.let { pair(it.groupValues[1] + "," + it.groupValues[2]) }
        for (k in listOf("ll", "coordinate", "sll", "center")) if (coord == null) coord = q[k]?.let(::pair)
        val parts = u.pathSegments; val i = parts.indexOfFirst { it == "place" || it == "search" }
        if (i >= 0 && i + 1 < parts.size) { val p = parts[i + 1]; val c = pair(p); if (c != null) coord = coord ?: c else if (!p.startsWith("@") && !p.startsWith("data=")) split(p, ", ").let { name = it.first; address = it.second } }
        if (coord == null) parts.firstOrNull { it.startsWith("@") }?.let { coord = pair(it.drop(1)) }
        if (name == null) (q["name"] ?: q["q"] ?: q["query"])?.takeIf { it.isNotEmpty() }?.let { n ->
            val c = pair(n); if (c != null) coord = coord ?: c else { nameAndAddress(n).let { name = it.first; address = it.second }; line = n; plus = plusCode(n) }
        }
        return Found(name, address ?: q["address"], coord, plus = plus, line = line)
    }

    private val lead = Regex("""^$sq{4}[+ ]$sq{2,3}[ ,]+"""); private val inside = Regex("""(?:, | - |، )($sq{4}([+ ])$sq{2,3})(?=$|,|،| )""")
    private val emirates = setOf("dubai", "abu dhabi", "sharjah", "ajman", "al ain", "ras al khaimah", "fujairah", "umm al quwain", "united arab emirates",
        "دبي", "أبوظبي", "أبو ظبي", "الشارقة", "عجمان", "العين", "رأس الخيمة", "الفجيرة", "أم القيوين", "الإمارات العربية المتحدة")
    private val unit = Regex("""^#\s*[A-Za-z]?\d+[A-Za-z]?(\s*[-–/]\s*[A-Za-z]?\d+[A-Za-z]?)*\s*"""); private val numbered = Regex("""(?i)^((blk|block)\s+)?\d""")
    /** The one line of text a phone's Google Maps puts in a shared link: a name, then an address. Written differently in some countries: Singapore can start with the street, the Emirates use dashes, and some start with a plus code. */
    fun nameAndAddress(raw: String): Pair<String?, String?> {
        // Google leaves invisible direction marks after Arabic names.
        var t = raw.filter { Character.getType(it) != Character.FORMAT.toInt() }.replace("، ", ", ").trim()
        val m = lead.find(t)
        if (m != null && m.value.any { it.isDigit() } && m.range.last + 1 < t.length) t = t.substring(m.range.last + 1) else codeInAddress(t)?.let { t = t.removeRange(it) }
        val dashes = t.split(" - ")
        if (dashes.size > 1 && dashes.last().lowercase() in emirates) { val p = dashes.flatMap { it.split(", ") }; return p[0] to p.drop(1).joinToString(", ") }
        val p = t.split(", ")
        if (p.size > 2 && p.last().startsWith("Singapore") && numbered.containsMatchIn(p[0]) && !numbered.containsMatchIn(p[1])) {
            val rest = p.subList(1, p.size - 1); val address = p[0] + ", " + p.last(); val i = rest.indexOfFirst { it.startsWith("#") }; if (i < 0) return p[1] to address
            val named = rest[i].replace(unit, ""); if (named.any { it.isLetter() }) return named to address
            return (if (i + 1 < rest.size) rest[i + 1] else if (i > 0) rest[i - 1] else p[0]) to address
        }
        return split(t, ", ")
    }
    /** A plus code further along the line, with the separator before it. The "+" can arrive as a space; then it needs both a letter and a number, so a house number and a postcode aren't taken for one. */
    private fun codeInAddress(t: String): IntRange? = inside.findAll(t).firstOrNull { m -> m.groupValues[2] == "+" || (m.groupValues[1].any { it.isDigit() } && m.groupValues[1].any { it.isLetter() }) }?.range
    private val short = Regex("""^($sq{4})[+ ]($sq{2})$sq?[ ,]""")
    /** A short plus code (six or seven characters) as an offset inside a one-degree square. */
    private fun plusCode(t: String): Pair<Double, Double>? {
        val code = codeInAddress(t)?.let { t.substring(it).trimStart(',', ' ', '-', '،') + " " } ?: t
        val m = short.find(code)?.takeIf { x -> x.value.any { it.isDigit() } } ?: return null
        val d = (m.groupValues[1] + m.groupValues[2]).map { "23456789CFGHJMPQRVWX".indexOf(it).toDouble() }; if (d.size != 6) return null
        fun off(i: Int) = d[i] / 20 + d[i + 2] / 400 + (d[i + 4] + 0.5) / 8000
        return off(0) to off(1)
    }
    /** The spot with that offset closest to a point we know roughly. */
    private fun near(c: Pair<Double, Double>, p: Pair<Double, Double>) = (round(c.first - p.first) + p.first) to (round(c.second - p.second) + p.second)
    /** "Burnt Ends, 7 Dempsey Rd, Singapore" is a name, then an address. */
    private fun split(s: String, at: String): Pair<String?, String?> { val t = s.trim(); if (t.isEmpty()) return null to null; val i = t.indexOf(at); return if (i < 0) t to null else t.substring(0, i) to t.substring(i + at.length) }
    private fun pair(s: String): Pair<Double, Double>? { val n = s.split(",").take(2).mapNotNull { it.trim().toDoubleOrNull() }; return if (n.size == 2 && abs(n[0]) <= 90 && abs(n[1]) <= 180 && (n[0] != 0.0 || n[1] != 0.0)) n[0] to n[1] else null }

    // MARK: Opening it

    private val web by lazy { OkHttpClient.Builder().followRedirects(false).callTimeout(8, TimeUnit.SECONDS).build() }
    private val full = Regex("""https://(?:www|maps)\.google\.[a-z.]+/maps[^"'<>\\ ]+"""); private val titles = listOf(Regex("""<meta[^>]+content="([^"]+)"[^>]+property="og:title""""), Regex("""<meta[^>]+property="og:title"[^>]+content="([^"]+)""""))
    /** Follows a link until it names a place, stopping at each step, so we read where it points without loading the map. The page's own title comes back when the link never does. */
    private suspend fun open(url: String): Pair<String, String?>? = withContext(Dispatchers.IO) {
        var at = url
        repeat(5) {
            val (to, html) = runCatching { web.newCall(Request.Builder().url(at).build()).execute().use { r -> (if (r.code in 300..399) r.header("Location")?.let { r.request.url.resolve(it)?.toString() } else null) to (if (r.code in 300..399) "" else r.body.source().let { s -> s.request(400_000); s.buffer.snapshot(minOf(400_000L, s.buffer.size).toInt()).utf8() }) } }
                .getOrNull() ?: return@withContext if (at == url) null else at to null
            if (to != null) { at = to; if (parse(at).name != null) return@withContext at to null; return@repeat }
            // A short link that answers with a page instead of a redirect has the full link in that page.
            if (isShortGoogle(at)) full.find(html)?.value?.replace("&amp;", "&")?.let { if (parse(it).name != null) return@withContext it to null }
            val title = titles.firstNotNullOfOrNull { it.find(html)?.groupValues?.get(1) }?.replace("&amp;", "&")?.replace("&#39;", "'")?.replace("&quot;", "\"")
            return@withContext at to title?.takeIf { it.lowercase() != "google maps" && it.lowercase() != "apple maps" }
        }
        at to null
    }

    // MARK: The spot it points to

    private suspend fun search(map: AppleMapControl, t: String, c: Pair<Double, Double>, span: Double = 0.05): List<Place> = (map.search(t, MapRegion(c.first, c.second, span, span), span) ?: emptyList()).map { Place.of(it) }
    /** Apple's entry for it, else Google's, else the link's own name on the link's own pin, so a link that says where a place is always opens it. A link with no pin: the address gives a rough point, then the names of real spots around it are looked for in the link's line. Nothing comes back when no spot fits: better a search than a wrong page. */
    suspend fun spot(f: Found, map: AppleMapControl): Place? {
        val name = f.name ?: return null; val c = f.coord ?: return null; if (!f.lookedUp) return spot(name, c, map)
        val reach = if (f.street) 3000.0 else 40_000.0
        fun away(p: Place): Double = metres(p.lat, p.lng, c.first, c.second)
        val line = SearchNames.fold(f.line ?: name)
        // With the address: it tells a chain's branches apart.
        val pool = (search(map, listOfNotNull(name, f.address).joinToString(", "), c) + search(map, name, c)).filter { away(it) < reach }
        pool.filter { SearchNames.sameName(it.name, name) }.minByOrNull(::away)?.let { return it }
        // "Sol & Luna" anywhere in the line; the longest name wins, then the nearest.
        pool.filter { val n = SearchNames.fold(it.name); n.length > 3 && n in line }.sortedWith(compareByDescending<Place> { SearchNames.fold(it.name).length }.thenBy { away(it) }).firstOrNull()?.let { return it }
        if (f.isAddress) return null
        pool.filter { SearchNames.nameMatches(it.name, name) }.minByOrNull(::away)?.let { return it }
        PlaceSearch.google((f.line ?: name).take(120), MapRegion(c.first, c.second, 0.05, 0.05)).firstOrNull { away(it) < reach }?.let { return it }
        return if (f.street) spot(name, c, map) else null
    }
    suspend fun spot(name: String, c: Pair<Double, Double>, map: AppleMapControl): Place {
        fun best(all: List<Place>) = all.filter { p -> val d = metres(p.lat, p.lng, c.first, c.second); (d < 3000 && (SearchNames.sameName(p.name, name) || SearchNames.nameMatches(p.name, name))) || (d < 300 && SearchNames.nameMatches(name, p.name)) }.minByOrNull { metres(it.lat, it.lng, c.first, c.second) }
        best(search(map, name, c))?.let { return it }
        best(PlaceSearch.google(name, MapRegion(c.first, c.second, 0.05, 0.05)))?.let { return it }
        val near = map.geocode("${c.first},${c.second}")
        return Place.of((near ?: ApplePlace()).copy(id = null, name = name, lat = c.first, lng = c.second, category = "", url = "", phone = ""))
    }
}
