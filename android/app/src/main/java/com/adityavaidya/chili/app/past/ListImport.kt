package com.adityavaidya.chili.app.past

import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.map.ApplePlace
import java.net.URLDecoder
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeFormatterBuilder
import java.time.temporal.ChronoField
import java.util.Locale
import java.util.zip.Inflater
import kotlin.math.abs
import kotlin.math.min
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import org.xml.sax.Attributes
import org.xml.sax.helpers.DefaultHandler

/*
 * Bring your history (ImportHistory, SheetImport and TimelineImport.swift): a pasted Notes list or Google and Apple Maps links, words off
 * screenshots, a Google Takeout file, a spreadsheet, a Beli list, Google's Timeline or Swarm's check-ins. This is the reading, all on the
 * phone; ListMatch.kt finds each one on Apple Maps, and ListImportView.kt is the page.
 */

/** One day at one place: the day as it was where you were, and the hour (for the meal slot). */
@Serializable
data class ImportStamp(@Serializable(with = LocalDateText::class) val day: LocalDate, val hour: Int)
object LocalDateText : kotlinx.serialization.KSerializer<LocalDate> {
    override val descriptor = kotlinx.serialization.descriptors.PrimitiveSerialDescriptor("LocalDate", kotlinx.serialization.descriptors.PrimitiveKind.STRING)
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: LocalDate) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): LocalDate = LocalDate.parse(decoder.decodeString())
}

/** One line someone gave us, before it's matched to a real place. */
data class ImportCandidate(
    val query: String, val near: Pair<Double, Double>? = null,
    /** From a spreadsheet: the address as written, the kind of place (its sheet), your tier, the price, and whether you've been. */
    val address: String? = null, val kind: Experience? = null, val tier: ListTier? = null, val price: String? = null, val been: Boolean? = null,
    /** From Beli: the score's verdict, where it sat in the list (best first), and Beli's own score, shown next to the verdict it becomes. */
    val verdict: Rating? = null, val order: Int? = null, val score: Double? = null,
    /** From Timeline or Swarm: the days you were there, and only a restaurant, café or bar counts as a match. */
    val stamps: List<ImportStamp> = emptyList(), val foodOnly: Boolean = false,
)

object HistoryImport {
    const val maxLines = 200

    // MARK: Reading text

    /** Words from app screens (Notes, Google Maps, Apple Maps, Instagram) that are never a place. */
    private val noise = setOf(
        "saved", "share", "directions", "open", "closed", "opens", "closes", "open now", "add note", "note", "notes", "reviews", "edit", "follow", "following", "places", "place", "search", "list", "lists", "want to go", "favourites",
        "favorites", "starred places", "labeled", "visited", "done", "back", "more", "menu", "call", "website", "start", "save", "today", "yesterday", "restaurants", "cafes", "cafés", "bars", "food", "coffee", "drinks", "to try",
        "been", "map", "maps", "google maps", "explore", "go", "you", "contribute", "updates", "new list", "sort",
        // Apple Maps: Library, Places and Guides.
        "library", "guides", "guide", "my guides", "new guide", "edit guide", "share guide", "add places", "add a place", "pinned", "recents", "recently viewed", "see all", "apple maps", "routes", "saved places", "my places", "home", "work",
        "collections", "add", "cancel", "share place", "add to guide", "report an issue",
    )

    /** Turns pasted text or text read off screenshots into place names: one per line, without bullets, ticks, numbering, ratings, prices and opening hours. */
    fun fromText(text: String): List<ImportCandidate> {
        val out = ArrayList<ImportCandidate>(); val seen = HashSet<String>()
        for (raw in text.lines()) for (piece in raw.split(';', '|')) {
            val c = clean(piece) ?: continue
            // A map link also says exactly where the place is, which makes the match far surer.
            val near = if ("google." in piece) inMapsURL(piece) else inAppleURL(piece)
            if (seen.add(c.lowercase())) out += ImportCandidate(c, near)
            if (out.size >= maxLines) return out
        }
        return out
    }

    private val bullet = Regex("""^\s*(\[[ xX✓]?\]|[-–—*•·▪◦○●☐☑✓✔>]+|\d{1,3}[.)\]:]|\(\d{1,3}\))\s*""")
    private val counts = Regex("""^\d[\d.,:/+-]*$|^\d[\d.,]*\+?\s*(k|reviews?|places?|spots?|saved|photos?|people|friends?|followers?|items?|results?|lists?|stars?|hours?|hrs?|mins?|minutes?|days?|weeks?|months?|years?)\b|^\d+[a-z]?([-/]\d+)?,?\s.*\b(st|street|rd|road|ave|avenue|blvd|boulevard|dr|drive|ln|lane|way|sq|square|crescent|terrace|marg|nagar)\b\.?$""")
    private val details = Regex("""★|\(\d[\d,.]*\)|\$\$|·|\d+\s?(km|mi|m|min)\b|\b\d{1,2}(:\d{2})?\s?(am|pm)\b|^(open|closed|opens|closes)\b""")
    private val clock = Regex("""^\d{1,2}:\d{2}$|%$""")

    /** Pictures, not letters: emoji and the marks that go with them. */
    internal fun plain(s: String): String { val b = StringBuilder(); s.codePoints().forEach { c -> if (!isEmoji(c)) b.appendCodePoint(c) }; return b.toString() }
    private fun isEmoji(c: Int) = c == 0xFE0F || c == 0x200D || c in 0x1F000..0x1FAFF || c in 0x2190..0x21FF && c in setOf(0x2194, 0x2195, 0x2196, 0x2197, 0x2198, 0x2199, 0x21A9, 0x21AA) || c in 0x2300..0x23FF || c in 0x2600..0x27BF && c !in listOf(0x2610, 0x2611, 0x2713, 0x2605, 0x2606) || c in listOf(0x2B50, 0x2B55, 0x2B1B, 0x2B1C, 0x2122, 0x2139, 0x3030, 0x303D, 0x3297, 0x3299)
    private fun trimmed(s: String, keep: String) = s.trim { it.isWhitespace() || (it !in keep && isPunctuation(it)) }
    private fun isPunctuation(c: Char) = when (Character.getType(c).toByte()) { Character.CONNECTOR_PUNCTUATION, Character.DASH_PUNCTUATION, Character.START_PUNCTUATION, Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION, Character.FINAL_QUOTE_PUNCTUATION, Character.OTHER_PUNCTUATION -> true; else -> false }
    internal fun name(s: String) = trimmed(s, "&'’")

    fun clean(line: String): String? {
        var s = line.trim()
        // A Google Maps or Apple Maps link carries the name.
        (nameFromMapsURL(s) ?: nameFromAppleURL(s))?.let { return it }
        if (s.lowercase().startsWith("http") || "www." in s) return null
        // Bullets, ticks, checkboxes and numbering at the start: "- ", "• ", "1. ", "12) ", "[x] ".
        s = plain(s).replaceFirst(bullet, "").trim()
        // A section header ("Cafés in London:") isn't a place.
        if (s.endsWith(":")) return null
        // Keep the name, drop what follows a dash or bracket when that's a note ("Burnt Ends - get the sanger").
        for (sep in listOf(" - ", " – ", " — ", " (", ": ", " // ", " | ")) {
            val i = s.indexOf(sep); if (i < 0) continue
            val head = s.take(i); val tail = s.substring(i + sep.length)
            // A short tail is usually an area ("Burnt Ends - Dempsey"), which helps the match.
            s = if (tail.split(" ").count { it.isNotEmpty() } <= 2 && tail.none { it.isDigit() }) head + " " + tail.trim(')') else head
            break
        }
        s = trimmed(s, "&'"); val lower = s.lowercase()
        if (s.length !in 3..60 || s.none { it.isLetter() } || lower in noise) return null
        // Google Maps list rows: ratings, review counts, price, hours, distance, "Restaurant · Tiong Bahru".
        // A name can start with a number too ("3 Fils", "11 Madison Park"): only a bare number, a count or a street address goes.
        if (counts.containsMatchIn(lower) || details.containsMatchIn(lower) || clock.containsMatchIn(lower)) return null
        // Sentences are notes, not names.
        return if (s.split(" ").count { it.isNotEmpty() } > 7) null else s
    }

    private fun decoded(s: String) = runCatching { URLDecoder.decode(s, "UTF-8") }.getOrDefault(s)
    private val mapsPath = Regex("""/maps/(place|search)/([^/@?]+)""")
    /** google.com/maps/place/Burnt+Ends/... → "Burnt Ends" */
    fun nameFromMapsURL(s: String): String? = if ("google." !in s || "/maps/" !in s) null else mapsPath.find(s)?.groupValues?.get(2)?.let(::decoded)?.takeIf { it.length >= 2 }
    private val pins = listOf(Regex("""!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)"""), Regex("""@(-?\d+\.\d+),(-?\d+\.\d+)"""))
    /** "@1.2834,103.8607" or "!3d1.2834!4d103.8607" in a Google Maps link. */
    fun inMapsURL(s: String): Pair<Double, Double>? = pins.firstNotNullOfOrNull { p -> p.find(s)?.let { it.groupValues[1].toDouble() to it.groupValues[2].toDouble() } }

    // MARK: Map links

    private val appleLink = Regex("""https?://(www\.)?maps\.apple(\.com)?/[^\s<>"]*""", RegexOption.IGNORE_CASE)
    /** Every Apple Maps link in some text: maps.apple.com/… and the short maps.apple/p/… ones. */
    fun appleLinks(text: String) = appleLink.findAll(text).map { it.value.trim(*".,;:!?)]}'\"".toCharArray()) }.toList()
    private fun query(link: String): Map<String, String>? {
        val l = appleLinks(link).firstOrNull() ?: return null
        if (!l.substringAfter("://").substringBefore('/').lowercase().endsWith("maps.apple.com")) return null
        return l.substringAfter('?', "").substringBefore('#').split('&').filter { '=' in it }.associate { it.substringBefore('=') to decoded(it.substringAfter('=')) }
    }
    /** maps.apple.com/place?name=Burnt%20Ends&coordinate=… (or the older ?q=Burnt+Ends&ll=…) → "Burnt Ends". A bare "1.28,103.84" isn't a name. */
    fun nameFromAppleURL(s: String): String? { val q = query(s) ?: return null; return listOf("name", "q", "query").firstNotNullOfOrNull { k -> q[k]?.trim()?.takeIf { v -> v.length >= 2 && v.any { it.isLetter() } } } }
    /** "coordinate=1.2834,103.8607" (or ll, center, sll) in an Apple Maps link. */
    fun inAppleURL(s: String): Pair<Double, Double>? { val q = query(s) ?: return null
        return listOf("coordinate", "ll", "center", "sll").firstNotNullOfOrNull { k -> q[k]?.split(',')?.mapNotNull { it.trim().toDoubleOrNull() }?.takeIf { it.size >= 2 && abs(it[0]) <= 90 && abs(it[1]) <= 180 && (it[0] != 0.0 || it[1] != 0.0) }?.let { it[0] to it[1] } } }
    fun placeID(s: String): String? = query(s)?.get("place-id")
    private val googleLink = Regex("""https?://(maps\.app\.goo\.gl|goo\.gl/maps|maps\.google\.[a-z.]+|(www\.)?google\.[a-z.]+/maps)[^\s<>"]*""", RegexOption.IGNORE_CASE)
    fun isGoogle(link: String) = googleLink.containsMatchIn(link)
    /** Links that have to be opened before they say which place they are: short ones, and full Apple ones that carry only a place ID. */
    fun toOpen(text: String): List<String> = (appleLinks(text).filter { nameFromAppleURL(it) == null } + googleLink.findAll(text).map { it.value }.filter { nameFromMapsURL(it) == null }).distinct().sortedByDescending { it.length }

    // MARK: Google Takeout

    /** A Google Takeout export: a saved list (CSV: Title, Note, URL…) or starred places (GeoJSON). */
    fun fromFile(data: ByteArray, name: String): List<ImportCandidate> {
        val text = String(data, Charsets.UTF_8).removePrefix("\uFEFF"); val n = name.lowercase()
        if (n.endsWith(".json") || n.endsWith(".geojson")) (runCatching { Api.json.parseToJsonElement(text) }.getOrNull() as? JsonObject)?.arr("features")?.let { fs ->
            return fs.take(maxLines).mapNotNull { f ->
                val props = f.obj("properties"); val loc = props?.obj("location")
                val title = loc?.str("name") ?: props?.str("Title") ?: props?.str("name") ?: props?.str("google_maps_url")?.let(::nameFromMapsURL)
                val c = (f.obj("geometry")?.get("coordinates") as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.doubleOrNull }
                if (title.isNullOrEmpty()) null else ImportCandidate(title, c?.takeIf { it.size >= 2 && (it[0] != 0.0 || it[1] != 0.0) }?.let { it[1] to it[0] })
            }
        }
        val rows = csvRows(text); val head = rows.firstOrNull()?.map { it.lowercase() }
        if (head == null || "title" !in head && "url" !in head) return fromText(text)
        val ti = head.indexOf("title"); val ui = head.indexOf("url"); val out = ArrayList<ImportCandidate>(); val seen = HashSet<String>()
        for (r in rows.drop(1)) {
            val url = r.getOrNull(ui) ?: ""; val place = r.getOrNull(ti)?.trim()?.ifEmpty { null } ?: nameFromMapsURL(url) ?: continue
            if (seen.add(place.lowercase())) out += ImportCandidate(place, inMapsURL(url))
            if (out.size >= maxLines) break
        }
        return out
    }

    fun csvRows(text: String): List<List<String>> {
        val rows = ArrayList<List<String>>(); var row = ArrayList<String>(); val field = StringBuilder(); var quoted = false; var i = 0
        fun end() { row.add(field.toString()); field.clear(); if (row.any { it.isNotEmpty() }) rows.add(row); row = ArrayList() }
        while (i < text.length) {
            val c = text[i]
            if (quoted) { if (c == '"') { if (text.getOrNull(i + 1) == '"') { field.append('"'); i += 1 } else quoted = false } else field.append(c) }
            else when (c) { '"' -> quoted = true; ',' -> { row.add(field.toString()); field.clear() }; '\r' -> { if (text.getOrNull(i + 1) == '\n') i += 1; end() }; '\n' -> end(); else -> field.append(c) }
            i += 1
        }
        end(); return rows
    }

    // MARK: Screenshots

    /** A line read off a picture: its words, and where they are, in parts of the picture (0 at the top left). */
    data class Read(val text: String, val left: Double, val top: Double, val bottom: Double) { val tall get() = bottom - top; val mid get() = (top + bottom) / 2 }

    /** Small grey text (addresses, ratings) is usually under the name; the bigger lines stay. */
    fun names(lines: List<Read>): String { val m = median(lines); return lines.sortedBy { it.top }.filter { it.tall >= m * 0.8 }.joinToString("\n") { it.text } }
    private fun median(l: List<Read>) = l.map { it.tall }.sorted().let { if (it.isEmpty()) 0.0 else it[it.size / 2] }

    /** Beli's own screen words: tabs, filters and headers, never a place. */
    private val beliNoise = setOf(
        "been", "want to try", "recs", "recommendations", "lists", "list", "feed", "search", "profile", "leaderboard", "your lists", "reservations", "reserve", "map", "filter", "filters", "sort", "city", "cuisine", "price", "score", "share", "restaurants",
        "bars", "bakeries", "coffee & tea", "coffee and tea", "dessert", "members", "member", "followers", "following", "add", "see all", "rank", "ranked", "beli", "edit", "done", "cancel", "trending", "nearby", "notifications", "activity",
        "your rankings", "my lists", "all", "open now", "friends", "you", "home",
    )
    /** Beli's 0 to 10 score as a Chili verdict. */
    fun verdict(s: Double): Rating = when { s >= 9 -> Rating.Obsessed; s >= 8 -> Rating.GoBack; s >= 6.7 -> Rating.Solid; s >= 3.4 -> Rating.Meh; else -> Rating.Never }
    private val scored = Regex("""^(10(\.0)?|\d\.\d)$""")
    /** "8.7", "10.0", "8,7": a Beli score. */
    fun beliScore(s: String): Double? = s.trim().replace(',', '.').takeIf(scored::matches)?.toDoubleOrNull()?.takeIf { it in 0.0..10.0 }

    /**
     * Screenshots of Beli's Been or Want to try list, in the order picked: each row's name, and the score on its right. The small "cuisine ·
     * area" line under a name and Beli's own tabs are left out; a row seen on two overlapping screenshots comes in once.
     */
    fun beli(pictures: List<List<Read>>): List<ImportCandidate> {
        val out = ArrayList<ImportCandidate>(); val seen = HashSet<String>()
        for (all in pictures) {
            val lines = all.sortedBy { it.mid }; val scores = lines.filter { it.left > 0.55 }.mapNotNull { r -> beliScore(r.text)?.let { it to r.mid } }; val m = median(lines)
            for (r in lines) {
                // The status bar and Beli's header sit in the top tenth; tabs in the bottom tenth.
                if (r.mid <= 0.08 || r.mid >= 0.92 || r.left >= 0.6 || r.tall < m * 0.85 || r.text.any { it in "·|•$" } || r.text.lowercase().trim() in beliNoise) continue
                val name = clean(r.text) ?: continue
                if (name.lowercase() in beliNoise || !seen.add(name.lowercase())) continue
                // The score is level with the name, give or take a line.
                val score = scores.minByOrNull { abs(it.second - r.mid) }?.takeIf { abs(it.second - r.mid) < 0.05 }?.first
                out += ImportCandidate(name, verdict = score?.let(::verdict), score = score, order = out.size)
                if (out.size >= maxLines * 2) return out
            }
        }
        return out
    }

    /** A CSV from Beli or a sheet copied from it: name, score and city columns, in rank order. */
    fun beliRows(rows: List<List<String>>): List<ImportCandidate>? {
        val head = rows.firstOrNull()?.map { it.lowercase().trim() } ?: return null
        fun col(vararg names: String) = head.indexOfFirst { it in names }.takeIf { it >= 0 }
        val n = col("name", "restaurant", "place", "title") ?: return null; val s = col("score", "rating", "beli score", "your score") ?: return null
        val city = col("city", "location", "area", "neighborhood", "neighbourhood"); val out = ArrayList<ImportCandidate>()
        for (r in rows.drop(1)) {
            val name = r.getOrNull(n)?.trim()?.ifEmpty { null } ?: continue; val at = city?.let { r.getOrNull(it)?.trim() } ?: ""; val score = r.getOrNull(s)?.let(::beliScore)
            // A row with no score is on the Want to try list.
            out += ImportCandidate(if (at.isEmpty()) name else "$name $at", score = score, verdict = score?.let(::verdict), been = score != null, order = out.size)
        }
        return out.ifEmpty { null }
    }

    // MARK: Which of Apple's places it is

    private val post = Regex("""\b\d{5,6}\b""")
    /** A six-digit (or five-digit) postcode, the surest part of an address. */
    fun postcode(address: String): String? = post.find(address)?.value
    /** "7 Dempsey Rd, #01-02, Singapore 249671" → "7 Dempsey Rd". */
    fun street(address: String): String? = address.split(',').firstOrNull { it.isNotEmpty() }?.trim()?.takeIf { it.length >= 4 && it.any { c -> c.isLetter() } }
    /** Is this match at the address written down? By postcode, or failing that the street. */
    fun at(address: String, i: ApplePlace): Boolean {
        val there = "${i.address} ${i.postcode}".lowercase(); postcode(address)?.let { return it in there }
        val words = (street(address) ?: return false).lowercase().split(' ').filter { it.length > 2 && it.toIntOrNull() == null }
        return words.isNotEmpty() && words.all { it in there }
    }
    private val food = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Nightlife", "FoodMarket")
    fun rank(items: List<ApplePlace>, c: ImportCandidate): List<ApplePlace> {
        val kinds = when (c.kind) { Experience.Coffee -> setOf("Cafe", "Bakery"); Experience.Bar -> setOf("Nightlife", "Brewery", "Winery"); Experience.Restaurant -> setOf("Restaurant"); null -> emptySet() }
        fun score(i: ApplePlace) = similarity(c.query, i.name) + (if (i.category in food) 0.15 else 0.0) + (if (i.category in kinds) 0.1 else 0.0) + if (c.address != null && at(c.address, i)) 0.6 else 0.0
        return items.map { it to score(it) }.sortedByDescending { it.second }.take(5).map { it.first }
    }
    /** The whole name is the same: sure enough to tick for you. "Marina" isn't "Marina Social". */
    fun sameName(typed: String, i: ApplePlace) = NameMatch.same(typed, i.name, listOf(i.city, i.area, i.region).filter { it.isNotEmpty() })
    /** 0…1: how much of the typed name the match covers. */
    fun similarity(q: String, name: String): Double {
        fun words(s: String) = SearchNames.plain(s).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length > 1 && it !in listOf("the", "and", "cafe", "bar", "restaurant") }.toSet()
        val a = words(q); val b = words(name)
        return if (a.isEmpty() || b.isEmpty()) 0.0 else a.intersect(b).size.toDouble() / min(a.size, b.size)
    }
}

internal fun JsonElement.obj(k: String): JsonObject? = (this as? JsonObject)?.get(k) as? JsonObject
internal fun JsonElement.arr(k: String): List<JsonElement>? = (this as? JsonObject)?.get(k) as? JsonArray
internal fun JsonElement.str(k: String): String? = ((this as? JsonObject)?.get(k) as? JsonPrimitive)?.takeIf { it.isString }?.content
private fun JsonElement.num(k: String): Double? = ((this as? JsonObject)?.get(k) as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull

// MARK: - A spreadsheet of places (Excel or CSV): one row per spot, with the tier, price and whether you've been

object SheetImport {
    private const val maxRows = 400
    data class Sheet(val name: String, val rows: List<List<String>>)

    /** Each sheet of an .xlsx as rows of text, with its name. Empty when the file isn't one. */
    fun sheets(xlsx: ByteArray): List<Sheet> {
        val files = runCatching { Zip.entries(xlsx) }.getOrDefault(emptyMap()); val book = files["xl/workbook.xml"] ?: return emptyList(); val shared = ArrayList<String>()
        files["xl/sharedStrings.xml"]?.let { d -> val cur = StringBuilder(); var on = false; xml(d, { e, _ -> if (e == "si") cur.clear() else if (e == "t") on = true }, { e -> if (e == "si") shared += cur.toString() else if (e == "t") on = false }) { if (on) cur.append(it) } }
        // Sheet names, and the file each one lives in.
        val rels = HashMap<String, String>(); files["xl/_rels/workbook.xml.rels"]?.let { d -> xml(d, { e, a -> if (e == "Relationship") { val id = a.getValue("Id"); val t = a.getValue("Target"); if (id != null && t != null) rels[id] = t } }) }
        val named = ArrayList<Pair<String, String>>(); xml(book, { e, a -> if (e == "sheet") a.getValue("name")?.let { n -> named += n to ((0 until a.length).firstOrNull { a.getQName(it).endsWith(":id") }?.let(a::getValue) ?: "") } })
        return named.mapIndexedNotNull { i, (name, rid) ->
            var t = rels[rid] ?: "worksheets/sheet${i + 1}.xml"; t = if (t.startsWith("/")) t.drop(1) else if (t.startsWith("xl/")) t else "xl/$t"
            files[t]?.let { cells(it, shared) }?.takeIf { it.isNotEmpty() }?.let { Sheet(name, it) }
        }
    }
    /** A worksheet's cells into rows, placed by their column letter so blank cells don't shift the row. */
    private fun cells(d: ByteArray, shared: List<String>): List<List<String>> {
        val rows = ArrayList<List<String>>(); var row = ArrayList<String>(); var col = 0; var type = ""; val text = StringBuilder(); var on = false
        xml(d, { e, a -> when (e) { "row" -> row = ArrayList(); "c" -> { col = column(a.getValue("r") ?: "") ?: row.size; type = a.getValue("t") ?: ""; text.clear() }; "v", "t" -> on = true } }, { e -> when (e) {
            "v", "t" -> on = false
            "c" -> { val v = text.toString().let { if (type == "s") shared.getOrNull(it.toIntOrNull() ?: -1) ?: it else it }; if (v.isNotEmpty() && col < 1000) { while (row.size <= col) row.add(""); row[col] = v } }
            "row" -> if (row.any { it.isNotBlank() }) rows.add(row)
        } }) { if (on) text.append(it) }
        return rows
    }
    /** "C12" → 2. */
    fun column(ref: String): Int? { var n = 0; var any = false; for (c in ref.uppercase()) { if (c !in 'A'..'Z') break; n = n * 26 + (c - 'A' + 1); any = true }; return if (any) n - 1 else null }
    private fun xml(d: ByteArray, start: (String, Attributes) -> Unit, end: (String) -> Unit = {}, chars: (String) -> Unit = {}) { runCatching {
        // A file from anywhere: nothing it names outside itself is ever opened.
        javax.xml.parsers.SAXParserFactory.newInstance().newSAXParser().parse(d.inputStream(), object : DefaultHandler() {
            override fun startElement(u: String?, l: String?, q: String, a: Attributes) = start(q.substringAfterLast(':'), a)
            override fun endElement(u: String?, l: String?, q: String) = end(q.substringAfterLast(':'))
            override fun characters(c: CharArray, s: Int, n: Int) = chars(String(c, s, n))
            override fun resolveEntity(p: String?, s: String?) = org.xml.sax.InputSource(java.io.StringReader(""))
        })
    } }

    /** Does this CSV look like a list of places with columns we understand (price, tier, address…)? */
    fun looksLikeSheet(rows: List<List<String>>): Boolean = rows.firstOrNull()?.let(::Columns)?.let { it.tier != null || it.price != null || it.location != null || it.review != null } ?: false

    /** The places in one sheet. The sheet's name says what kind of place they are ("Coffee", "Bars"), unless a column does. */
    fun candidates(rows: List<List<String>>, sheet: String): List<ImportCandidate> {
        if (rows.isEmpty()) return emptyList()
        val at = rows.take(5).indexOfFirst { Columns(it).name != null }.coerceAtLeast(0); val cols = Columns(rows[at]); val sheetKind = kind(sheet); val out = ArrayList<ImportCandidate>()
        for (r in rows.drop(at + 1)) {
            fun cell(i: Int?) = i?.let { r.getOrNull(it) }?.trim() ?: ""
            val name = cleanName(cell(cols.name ?: 0))
            // Gone for good: never worth matching.
            if (name.isEmpty() || r.any(::isClosed)) continue
            // A date or a score means you've been; a blank means it's one to try.
            out += ImportCandidate(name, address = cell(cols.location).ifEmpty { null }, kind = cols.kind?.let { kind(cell(it)) } ?: sheetKind, tier = ListTier.of(cell(cols.tier)), price = price(cell(cols.price)), been = cols.review?.let { cell(it).isNotEmpty() })
            if (out.size >= maxRows) break
        }
        return out
    }
    /** Every sheet in the workbook, in order, without the same place twice. */
    fun candidates(sheets: List<Sheet>): List<ImportCandidate> = sheets.flatMap { candidates(it.rows, it.name) }.distinctBy { "${it.kind?.raw ?: ""}|${it.query.lowercase()}" }.take(maxRows)

    fun isClosed(s: String): Boolean { val t = s.uppercase(); return "CLOSED FOR GOOD" in t || "CLSOED" in t || "PERMANENTLY CLOSED" in t || t == "CLOSED" }
    private val brackets = Regex("""\s*\([^)]*\)""")
    /** "Native (Singapore ⭐️)" → "Native": notes in brackets and stars aren't part of the name. */
    fun cleanName(s: String) = HistoryImport.name(HistoryImport.plain(s.replace(brackets, "")))
    fun kind(s: String): Experience? { val t = s.lowercase(); fun has(vararg w: String) = w.any { it in t }
        return if (has("bar", "drink", "cocktail", "pub")) Experience.Bar else if (has("coffee", "caf", "bakery", "brunch")) Experience.Coffee else if (has("restaurant", "food", "eat", "dining")) Experience.Restaurant else null }
    /** "$$$" stays; "45787" (a stray date in the price column) doesn't. */
    fun price(s: String): String? = s.count { it in "$£€" }.takeIf { it in 1..4 }?.let { "$".repeat(it) }

    /** Which column is which, from the header row. */
    class Columns(header: List<String>) {
        var name: Int? = null; var location: Int? = null; var price: Int? = null; var review: Int? = null; var tier: Int? = null; var kind: Int? = null
        init { header.forEachIndexed { i, raw ->
            val h = raw.lowercase().trim(); fun has(vararg w: String) = w.any { it in h }
            if (h.isEmpty()) return@forEachIndexed
            if (name == null && has("restaurant", "eatery", "name", "place", "spot", "bar", "cafe", "café", "coffee", "title")) name = i
            else if (location == null && has("location", "address")) location = i
            else if (price == null && has("price", "cost")) price = i
            else if (review == null && has("review", "visited", "been", "score", "rating")) review = i
            else if (tier == null && has("classification", "tier", "occasion")) tier = i
            else if (kind == null && h in listOf("kind", "type", "category")) kind = i
        } }
    }
}

/** The files in a zip, by path. Stored and deflated entries; anything else is skipped. */
internal object Zip {
    /** Far past any list of places, so a file made to swell can't fill the phone's memory. */
    private const val most = 64 * 1024 * 1024
    fun entries(b: ByteArray): Map<String, ByteArray> {
        fun u8(o: Int) = if (o in b.indices) b[o].toInt() and 255 else 0
        fun u16(o: Int) = u8(o) or (u8(o + 1) shl 8)
        fun u32(o: Int) = u16(o).toLong() or (u16(o + 2).toLong() shl 16)
        // The end-of-central-directory record, searched for from the back.
        val end = (b.size - 22 downTo maxOf(0, b.size - 65_557)).firstOrNull { u32(it) == 0x06054B50L } ?: return emptyMap()
        var p = u32(end + 16).toInt(); val out = HashMap<String, ByteArray>(); var all = 0L
        repeat(u16(end + 10)) {
            if (u32(p) != 0x02014B50L) return out
            val method = u16(p + 10); val packed = u32(p + 20); val size = u32(p + 24); val n = u16(p + 28); val local = u32(p + 42)
            if (p + 46 + n > b.size) return out
            val name = String(b, p + 46, n, Charsets.UTF_8); p += 46 + n + u16(p + 30) + u16(p + 32)
            val at = local.toInt(); if (local > b.size || u32(at) != 0x04034B50L) return@repeat
            val start = at + 30 + u16(at + 26) + u16(at + 28); all += size
            if (start + packed > b.size || all > most) return@repeat
            if (method == 0) out[name] = b.copyOfRange(start, start + packed.toInt())
            else if (method == 8) { val i = Inflater(true); try { i.setInput(b, start, packed.toInt()); val d = ByteArray(size.toInt()); var got = 0; while (got < d.size) { val k = i.inflate(d, got, d.size - got); if (k == 0) break; got += k }; if (got == d.size) out[name] = d } catch (_: java.util.zip.DataFormatException) {} finally { i.end() } }
        }
        return out
    }
}

// MARK: - Google Maps Timeline and Swarm: where you actually went

/** A stop read from a Timeline or Swarm file, before it's matched. [local]: the time on the wall where you were. */
data class TimelineStop(val key: String, val name: String?, val lat: Double, val lng: Double, val local: LocalDateTime)

/**
 * Google Maps exports Timeline as JSON, in three shapes: Android's {"semanticSegments": [{visit: {topCandidate: {placeLocation: {latLng}}}}]},
 * the iPhone's bare array of the same with "geo:1.28,103.86", and the older Takeout's {"timelineObjects": [{placeVisit}]}. Swarm's download
 * has check-ins as JSON or CSV. Each stop is grouped by place, one visit a day, and keeps only the day and the hour. Timeline has no names,
 * so a stop is matched to the restaurants, cafés and bars around it. Only one there: that's the place. Several: the review asks which, never
 * the nearest. Anywhere else (home, work, the gym) just doesn't match and is left out.
 */
object TimelineImport {
    /** Distinct places matched at most: each one is an Apple Maps search, and Apple asks us to go easy. */
    const val maxPlaces = 300
    /** Stops shorter than this (when the file says how long) are walking past, not eating. */
    private const val minMinutes = 10L
    /** How far from the stop a restaurant, café or bar can be and still count, in metres; and at the door: about as far out as a phone's location usually is. */
    const val radius = 100.0; const val door = 40.0
    val food = listOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Distillery", "Nightlife")
    enum class Source { Timeline, Swarm }

    /** The file's stops, or null when it isn't a Timeline or Swarm export. */
    fun stops(json: ByteArray): Pair<Source, List<TimelineStop>>? {
        val d = runCatching { Api.json.parseToJsonElement(String(json, Charsets.UTF_8).removePrefix("\uFEFF")) }.getOrNull() ?: return null
        if (d is JsonObject) {
            d.arr("semanticSegments")?.let { return Source.Timeline to segments(it) }
            d.arr("timelineObjects")?.let { return Source.Timeline to takeout(it) }
            // Swarm: {"items": [...]}, sometimes under "response" or "checkins".
            for (l in listOf(d.arr("items"), d.obj("checkins")?.arr("items"), d.arr("checkins"), d.obj("response")?.obj("checkins")?.arr("items"))) if (l != null && l.any { it.obj("venue") != null }) return Source.Swarm to checkins(l)
            return null
        }
        val l = d as? JsonArray ?: return null
        if (l.any { i -> i is JsonObject && ("visit" in i || "timelinePath" in i || "activity" in i) }) return Source.Timeline to segments(l)
        return if (l.any { it.obj("venue") != null }) Source.Swarm to checkins(l) else null
    }

    /** Swarm's check-ins as a CSV: a venue name, a latitude and longitude, and a date. Null when the columns aren't there. */
    fun stops(csv: List<List<String>>): List<TimelineStop>? {
        val head = csv.firstOrNull()?.map { it.lowercase().trim() } ?: return null
        fun col(vararg n: String) = head.indexOfFirst { it in n }.takeIf { it >= 0 }
        val lat = col("lat", "latitude", "venue_lat", "venue lat", "venuelat") ?: return null; val lng = col("lng", "lon", "long", "longitude", "venue_lng", "venue lng", "venuelng") ?: return null
        val at = col("createdat", "created_at", "created at", "date", "checkin_date", "time", "timestamp") ?: return null
        val name = col("venue", "venue_name", "venue name", "venuename", "name", "place"); val tz = col("timezoneoffset", "timezone_offset", "time_zone_offset"); val vid = col("venue_id", "venueid", "venue id")
        return csv.drop(1).mapNotNull { r ->
            fun cell(i: Int?) = i?.let { r.getOrNull(it) }?.trim()?.ifEmpty { null }
            val la = cell(lat)?.toDoubleOrNull(); val lo = cell(lng)?.toDoubleOrNull(); val t = cell(at)?.let(::parse)
            if (la == null || lo == null || t == null || !valid(la, lo)) null else TimelineStop(cell(vid) ?: cell(name)?.lowercase() ?: key(la, lo), cell(name), la, lo, wall(t.first, cell(tz)?.toIntOrNull() ?: t.second))
        }.ifEmpty { null }
    }

    /** Semantic types that are never a meal out. */
    private val notOut = setOf("inferred_home", "inferred_work", "home", "work", "searched_address")
    private fun short(a: Instant, b: Instant?) = b != null && Duration.between(a, b).toMinutes() < minMinutes
    private fun segments(l: List<JsonElement>) = l.mapNotNull { s ->
        val top = s.obj("visit")?.obj("topCandidate") ?: return@mapNotNull null
        if (top.str("semanticType")?.lowercase() in notOut) return@mapNotNull null
        val c = coordinate(top["placeLocation"]) ?: return@mapNotNull null; val st = s.str("startTime")?.let(::parse) ?: return@mapNotNull null
        if (short(st.first, s.str("endTime")?.let(::parse)?.first)) return@mapNotNull null
        TimelineStop(top.str("placeId") ?: top.str("placeID") ?: key(c.first, c.second), null, c.first, c.second, wall(st.first, s.num("startTimeTimezoneUtcOffsetMinutes")?.toInt() ?: st.second))
    }
    private fun takeout(l: List<JsonElement>) = l.mapNotNull { o ->
        val v = o.obj("placeVisit") ?: return@mapNotNull null; val loc = v.obj("location") ?: return@mapNotNull null
        if (loc.str("semanticType")?.lowercase()?.let { "home" in it || "work" in it } == true) return@mapNotNull null
        val la = (loc.num("latitudeE7") ?: return@mapNotNull null) / 1e7; val lo = (loc.num("longitudeE7") ?: return@mapNotNull null) / 1e7; val d = v.obj("duration")
        val st = time(d?.get("startTimestamp") ?: d?.get("startTimestampMs")) ?: return@mapNotNull null
        if (!valid(la, lo) || short(st.first, time(d?.get("endTimestamp") ?: d?.get("endTimestampMs"))?.first)) return@mapNotNull null
        TimelineStop(loc.str("placeId") ?: key(la, lo), loc.str("name")?.ifEmpty { null }, la, lo, wall(st.first, st.second))
    }
    private fun checkins(l: List<JsonElement>) = l.mapNotNull { i ->
        val venue = i.obj("venue"); val loc = venue?.obj("location"); val name = venue?.str("name")?.ifEmpty { null }
        fun num(vararg k: String) = listOf(loc, venue, i as? JsonObject).firstNotNullOfOrNull { d -> k.firstNotNullOfOrNull { (d?.get(it) as? JsonPrimitive)?.content?.toDoubleOrNull() } }
        val la = num("lat", "latitude"); val lo = num("lng", "lon", "longitude"); val o = i as? JsonObject; val at = time(o?.get("createdAt") ?: o?.get("created_at") ?: o?.get("date"))
        if (la == null || lo == null || at == null || !valid(la, lo)) null else TimelineStop(venue?.str("id") ?: name?.lowercase() ?: key(la, lo), name, la, lo, wall(at.first, i.num("timeZoneOffset")?.toInt() ?: at.second))
    }

    /** One candidate per place (most recent first), each with its days. A place seen twice in a day counts once, at the first meal there. */
    fun candidates(stops: List<TimelineStop>): List<ImportCandidate> = stops.groupBy { it.key }.values.map { l ->
        val s = l.first(); val days = l.groupBy { it.local.toLocalDate() }.map { (d, x) -> ImportStamp(d, x.minOf { it.local.hour }) }.sortedByDescending { it.day }
        ImportCandidate(l.firstNotNullOfOrNull { it.name } ?: "", s.lat to s.lng, been = true, stamps = days, foodOnly = true)
    }.sortedByDescending { it.stamps.first().day }.take(maxPlaces)

    /** Same place, more than one source key (Timeline's ID changes now and then): the days together, a day once. */
    fun merge(a: List<ImportStamp>, b: List<ImportStamp>) = (a + b).groupBy { it.day }.map { (d, l) -> ImportStamp(d, l.minOf { it.hour }) }.sortedByDescending { it.day }

    /** Whether a stop with no name can only have been one place, from how far each place around it is: it's at the door, and nothing else to eat or drink is around. The nearest of several isn't enough: in a mall, an airport or a stacked street it's usually wrong. */
    fun onlyOne(metres: List<Double>): Boolean { val around = metres.filter { it <= radius }; return around.size == 1 && around[0] <= door }

    // MARK: Times and places

    private val number = Regex("""-?\d+(?:\.\d+)?""")
    /** "1.2834°, 103.8607°", "geo:1.2834,103.8607" or {"latLng": "..."}. */
    fun coordinate(e: JsonElement?): Pair<Double, Double>? { val s = (e as? JsonPrimitive)?.content ?: e?.str("latLng") ?: return null; val n = number.findAll(s).map { it.value.toDouble() }.toList(); return if (n.size >= 2 && valid(n[0], n[1])) n[0] to n[1] else null }
    private fun valid(la: Double, lo: Double) = abs(la) <= 90 && abs(lo) <= 180 && (la != 0.0 || lo != 0.0)
    private fun key(la: Double, lo: Double) = String.format(Locale.ROOT, "%.4f,%.4f", la, lo)
    private fun time(e: JsonElement?): Pair<Instant, Int?>? = (e as? JsonPrimitive)?.content?.let(::parse)

    private val swarm = DateTimeFormatterBuilder().appendPattern("yyyy-MM-dd[ ]['T']HH:mm:ss").appendFraction(ChronoField.NANO_OF_SECOND, 0, 9, true).toFormatter(Locale.ROOT)
    private val older = DateTimeFormatter.ofPattern("EEE MMM dd HH:mm:ss Z yyyy", Locale.US); private val tight = Regex("""([+-]\d{2})(\d{2})$""")
    /** A timestamp as text (ISO 8601, with or without an offset, or Swarm's "2019-05-08 11:23:42.000000"), or seconds or milliseconds since 1970. The offset comes back when the text carried one, so the hour is the one where you were. */
    fun parse(raw: String): Pair<Instant, Int?>? {
        val s = raw.trim(); s.toDoubleOrNull()?.let { v -> return Instant.ofEpochMilli((if (v > 1e11) v else v * 1000).toLong()) to null }
        runCatching { OffsetDateTime.parse(s.replace(tight, "$1:$2")) }.getOrNull()?.let { return it.toInstant() to if (s.endsWith("Z")) null else it.offset.totalSeconds / 60 }
        runCatching { LocalDateTime.parse(s, swarm) }.getOrNull()?.let { return it.toInstant(ZoneOffset.UTC) to null }
        runCatching { OffsetDateTime.parse(s, older) }.getOrNull()?.let { return it.toInstant() to null }
        return runCatching { LocalDate.parse(s) }.getOrNull()?.let { it.atStartOfDay(ZoneOffset.UTC).toInstant() to null }
    }
    /** The time it was where you were: a dinner at 8 pm in Tokyo stays 8 pm on that day, whatever time zone the phone is in now. No offset known: this phone's own zone. */
    private fun wall(at: Instant, offset: Int?): LocalDateTime = LocalDateTime.ofInstant(at, offset?.takeIf { abs(it) <= 18 * 60 }?.let { ZoneOffset.ofTotalSeconds(it * 60) } ?: ZoneId.systemDefault())
}
