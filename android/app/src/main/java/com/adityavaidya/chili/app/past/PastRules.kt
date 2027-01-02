package com.adityavaidya.chili.app.past

import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.SearchNames
import com.adityavaidya.chili.core.metres
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * Which place was it? The rules, with nothing of the phone's in them (PastRules.swift).
 *
 * Used for photos from your past, calendar entries and imported lists. In order:
 *  1. Photos close in time and place are one sitting.
 *  2. You picked the photo, so it's asked about, unless it was taken where you are most days. Whether it's food isn't judged: a dim
 *     bowl of ramen looked like a night sky to the phone, and would have been left out.
 *  3. A place is named only by a clue that says its whole name: read in the photo, in the calendar, in Google history.
 *  4. No name and four or more places around: Chili doesn't guess. It asks, and you find it.
 * Being the nearest never names anything: in a mall or an airport the nearest place is usually the wrong one.
 */

/** Whether two names are the same place's name. All of the name has to be there: "Marina" isn't "Marina Social". */
object NameMatch {
    /** Words that say what a place is, not which one. */
    private val kinds = setOf(
        "the", "and", "a", "of", "by", "at", "restaurant", "restaurants", "restaurante", "ristorante", "cafe", "cafeteria", "caffe", "coffee", "bar", "bistro",
        "kitchen", "grill", "lounge", "pub", "club", "eatery", "dining", "food", "house", "bakery", "company", "co", "ltd", "llc",
        "pte", "branch", "outlet", "mall", "airport", "terminal",
    )
    fun words(s: String): List<String> {
        val out = ArrayList<String>(); val b = StringBuilder()
        for (c in SearchNames.plain(s).replace("'", "").replace("\u2019", "")) if (c.isLetterOrDigit() || Character.getType(c) == Character.NON_SPACING_MARK.toInt() || c.isSurrogate()) b.append(c) else if (b.isNotEmpty()) { out += b.toString(); b.clear() }
        if (b.isNotEmpty()) out += b.toString()
        return out
    }
    /** The words that tell a place apart, in order. [area] is where it is: "Zuma Dubai" in Dubai is Zuma. */
    fun key(name: String, area: List<String> = emptyList()): List<String> {
        val all = words(name); val here = area.flatMap(::words).toSet()
        // "The Coffee House" and "Dubai" are all common words: then all of them count.
        return all.filter { it !in kinds && it !in here }.ifEmpty { all }
    }
    /** Chinese, Japanese and Korean put no spaces between words, so those are compared letter by letter. */
    private fun unspaced(s: String) = s.any { it.code in 0x3040..0x9FFF || it.code in 0xAC00..0xD7AF }

    /** What somebody typed or a file says, against a place on the map. */
    fun same(typed: String, place: String, area: List<String> = emptyList()): Boolean {
        if (one(typed, place, area)) return true
        // "Burnt Ends, 7 Dempsey Road" and "Zuma (DIFC)": the part before is the name.
        val cut = typed.indexOfFirst { it in ",(|\u2013\u2014" }
        return cut >= 0 && one(typed.take(cut), place, area)
    }
    private fun one(typed: String, place: String, area: List<String>): Boolean {
        val a = key(typed, area); val b = key(place, area)
        if (a.isEmpty() || b.isEmpty()) return false
        val x = a.joinToString(""); val y = b.joinToString("")
        if (x == y) return true
        if (unspaced(typed) && unspaced(place)) return min(x.length, y.length) >= 3 && (y in x || x in y)
        // One name is the start of the other, two real words at least: "Da Paolo" and "Da Paolo Gastronomia".
        val short = if (a.size < b.size) a else b; val long = if (a.size < b.size) b else a
        return short.size >= 2 && short.sumOf { it.length } >= 6 && long.take(short.size) == short
    }
    /** Whether the text read in a photo says this place's whole name. */
    fun reads(lines: List<String>, place: String, area: List<String> = emptyList()): Boolean {
        val want = key(place, area); if (want.isEmpty()) return false; val w = want.joinToString("")
        if (unspaced(place)) return w.length >= 3 && lines.any { w in words(it).joinToString("") }
        // One word ("Smoke", "Home") turns up in menus: it counts only alone on its line.
        if (want.size == 1) return w.length >= 3 && lines.any { key(it, area) == want }
        // More words can break over lines, as they do on a sign.
        if (w.length < 5) return lines.any { key(it, area) == want }
        val all = lines.flatMap(::words).filter { it !in kinds }
        return all.windowed(want.size).any { it == want }
    }
}

/** What a photo tells us, read on the phone. [date]: the clock on the wall where it was taken. [accuracy]: how far off the location may be, in metres. [lines]: the text in it, biggest first. */
@Serializable
data class PastPhoto(val id: String, @Serializable(with = InstantSerializer::class) val date: Instant, val lat: Double? = null, val lng: Double? = null, val accuracy: Double? = null, val lines: List<String> = emptyList())

/** One meal or one round: photos taken close together in time and place. [vague]: no photo in it had a good location, so only a name can place it. */
@Serializable
data class Sitting(val photos: List<PastPhoto>, val lat: Double, val lng: Double, val vague: Boolean) {
    val id: String get() = photos[0].id
    val date: Instant get() = photos[0].date
    val lines: List<String> get() = photos.flatMap { it.lines }
}

object PastRules {
    /** A photo's location is good when it's within this many metres. */
    const val goodFix = 65.0
    /** Places further than this from the photos aren't offered. */
    const val reach = 100.0
    /** How far around the photos the map is asked, a little wider than what's offered. */
    const val around = 150.0
    /** With no good location, how far away a place read by name can be. */
    const val vagueReach = 1500.0
    private const val gap = 90 * 60L
    const val walk = 200.0

    private val price = Regex("""(?<![\d:/])\d{1,4}[.,]\d{2}(?![\d:/])|[$€£¥₹]\s?\d|(?i:\b(aed|sgd|usd|eur|gbp|inr|thb)\s?\d)""")
    private val totals = setOf("total", "subtotal", "gst", "vat", "cuenta", "conto", "addition", "rachunek", "suma")
    /** A menu or a bill, from its words: several prices ("18.50", "$24", "AED 60", not a year, a phone number or a time), or a total. */
    fun paper(lines: List<String>): Boolean {
        val prices = lines.count { price.containsMatchIn(it) }
        return prices >= 4 || prices >= 1 && lines.any { l -> NameMatch.words(l).any { it in totals } }
    }
    /** Step 1. Photos without a location go with the photos taken around them. */
    fun sittings(all: List<PastPhoto>): List<Sitting> {
        val groups = ArrayList<MutableList<PastPhoto>>()
        for (p in all.sortedBy { it.date }) {
            val g = groups.lastOrNull()
            if (g != null && p.date.epochSecond - g.last().date.epochSecond <= gap && near(p, g)) g += p else groups += mutableListOf(p)
        }
        return groups.mapNotNull { g ->
            val placed = g.filter { it.lat != null && it.lng != null }; val good = placed.filter { (it.accuracy ?: 0.0) <= goodFix }
            if (placed.isEmpty()) return@mapNotNull null
            fun middle(v: List<Double>) = v.sorted()[v.size / 2]
            val use = good.ifEmpty { placed }
            Sitting(g, middle(use.map { it.lat!! }), middle(use.map { it.lng!! }), good.isEmpty())
        }
    }
    private fun near(p: PastPhoto, g: List<PastPhoto>): Boolean {
        val q = g.lastOrNull { it.lat != null && it.lng != null } ?: return true
        if (p.lat == null || p.lng == null) return true
        return metres(p.lat, p.lng, q.lat!!, q.lng!!) <= max(walk, (p.accuracy ?: 0.0) + (q.accuracy ?: 0.0))
    }
    /** Step 2. Not where you are most days (home, the office), unless a name was read there. */
    fun worthAsking(all: List<Sitting>, zone: ZoneId = ZoneId.systemDefault()): List<Sitting> {
        fun cell(s: Sitting) = (s.lat * 1000).roundToInt() to (s.lng * 1000).roundToInt()
        val days = HashMap<Pair<Int, Int>, MutableSet<LocalDate>>()
        for (s in all) days.getOrPut(cell(s)) { HashSet() } += s.date.atZone(zone).toLocalDate()
        return all.filter { days.getValue(cell(it)).size < 5 || paper(it.lines) }
    }
    /** What says a place's name. */
    enum class Clue { read, booked, history }
    data class Candidate(val id: String, val metres: Double, val clues: Set<Clue> = emptySet())
    /** Steps 3 and 4: the places to offer, best first. Empty: too many it could be, so you say it yourself. */
    fun offer(all: List<Candidate>, vague: Boolean): List<Candidate> {
        val named = all.filter { it.clues.isNotEmpty() }.sortedWith(compareByDescending<Candidate> { it.clues.size }.thenBy { it.metres })
        if (named.isNotEmpty()) return named.take(3)
        val around = all.filter { it.metres <= reach }.sortedBy { it.metres }
        return if (!vague && around.size <= 3) around else emptyList()
    }
}

/** Place names in a calendar entry that isn't a tidy "Dinner at X". */
object PlainBooking {
    private val notPlaces = setOf(
        "mum", "mums", "mom", "moms", "dad", "dads", "mama", "papa", "nan", "nana", "granny", "grandma", "grandpa", "parents", "family", "in", "laws", "inlaws",
        "wife", "husband", "babe", "team", "boss", "client", "clients", "friends", "girls", "boys", "kids", "school", "office", "home", "work", "house", "hotel",
        "birthday", "bday", "anniversary", "date", "night", "party", "farewell", "leaving", "catch", "up", "and", "the", "tbc", "tbd", "for", "of", "s", "my", "our",
        "break", "prep", "order", "cook", "cooking", "meal", "ideas", "plan",
    )
    private val i = RegexOption.IGNORE_CASE
    private val takes = listOf(
        Regex("""\b\d{1,2}([:.]\d{2})?\s?(am|pm)\b|\b\d{1,2}:\d{2}\b""", i),
        Regex("""\bfor \d{1,2}( people| pax)?\b|\b\d{1,2} ?(pax|people|ppl|covers)\b|\bx ?\d{1,2}$""", i),
        Regex("""\b(breakfast|brunch|lunch|dinner|supper|drinks|cocktails|coffee date|table|reservation|booking|booked|resy|cena|almuerzo|jantar|almoço|kolacja)\b""", i),
    )
    private val withWhom = Regex("""\b(with|w/|w)\s""", i)
    private val ends = Regex("""^\s*(at|@|in)\s+|\s+(at|@|in|on)\s*$""", i)
    private fun food(c: Int) = c in 0x1F32D..0x1F37F || c == 0x2615 || c in 0x1F950..0x1F96F || c in 0x1F9C0..0x1F9CB
    /** Pictures, and what holds them together. */
    private fun picture(c: Int) = c == 0xFE0F || c in 0x2190..0x21FF || c in 0x2300..0x27BF || c in 0x2B00..0x2BFF || c in 0x1F000..0x1FAFF

    /** "Zuma 8pm", "Zuma for 4", "lunch - Zuma", "🍣 Koyo". Only when the title says it's a meal, a table or a time: looking up every "Dentist" would take an hour and find the wrong things. */
    fun name(raw: String?): String? {
        var t = raw?.trim().orEmpty(); if (t.isEmpty() || t.length > 60) return null
        val points = t.codePoints().toArray(); var said = points.any(::food)
        t = buildString { points.forEach { if (!picture(it)) appendCodePoint(it) } }
        for (r in takes) { val cut = r.replace(t, " "); if (cut != t) { said = true; t = cut } }
        if (!said) return null
        // Who it's with isn't where it is.
        withWhom.find(t)?.let { t = t.take(it.range.first) }
        // "Dinner Mum", "Lunch home": people and rooms, not places.
        val rest = NameMatch.words(t); if (rest.isNotEmpty() && rest.all { it in notPlaces }) return null
        return tidy(ends.replace(t, " "))
    }

    private val inNotes = listOf(Regex("""\b(?:reservation|booking|table|your visit) (?:is confirmed )?at (.{3,50}?)(?=$|[.,!]| on | for | is )""", i), Regex("""^\s*(?:restaurant|venue|where)\s*:\s*(.{3,50}?)\s*(?=$|,)""", i))
    private val inLinks = listOf(Regex("""opentable\.[a-z.]+/r(?:estaurant/profile)?/([a-z][a-z0-9-]+)"""), Regex("""resy\.com/cities/[a-z0-9-]+/(?:venues/)?([a-z][a-z0-9-]+)"""),
        Regex("""exploretock\.com/([a-z][a-z0-9-]+)"""), Regex("""chope\.co/[a-z-]+/restaurant/([a-z][a-z0-9-]+)"""), Regex("""thefork\.[a-z.]+/restaurant/([a-z][a-z0-9-]+?)-r\d+"""))
    /** "Reservation at Burnt Ends", "Restaurant: Zuma", or a booking site's link, in the notes or the event's link. */
    fun names(notes: String?, link: String?): List<String> {
        val out = LinkedHashSet<String>(); val text = (notes ?: "").take(4000)
        for (line in text.lines()) for (p in inNotes) p.find(line)?.let { tidy(it.groupValues[1])?.let(out::add) }
        for (u in listOf(link ?: "", text)) for (p in inLinks) p.find(u.lowercase())?.let { tidy(it.groupValues[1].replace('-', ' '))?.let(out::add) }
        return out.take(2)
    }
    private fun tidy(s: String): String? {
        val t = s.split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ").trim { it.isWhitespace() || it in "-:,.;@|/\u2013\u2014&+" }
        return t.takeIf { it.length in 3..50 && it.any(Char::isLetter) && it.split(' ').size <= 6 }
    }
}
