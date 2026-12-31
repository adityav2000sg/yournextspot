package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import java.text.DateFormatSymbols
import java.text.Normalizer
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.temporal.WeekFields
import java.util.Locale

/** Search your own history: what you had, what you wrote, who came, the city and the vibe. On the phone, instant. */
object HistorySearch {
    data class Hit(val visit: Visit, val why: String) { val id get() = visit.id }

    /** Every visit the words find, newest first, each once. The first thing that matched explains it. */
    fun find(raw: String, kind: Experience? = null, skipping: Set<String> = emptySet()): List<Hit> {
        val q = raw.trim()
        if (q.length < 2) return emptyList()
        val names = Store.friends.associate { it.id to it.name }
        val matched = matching(q, Store.visits.filter { kind == null || it.place.experience == kind }, names)
        val plain = PlainQuery(q)
        val seen = HashSet<String>()
        return matched.filter { it.place.id !in skipping && seen.add(it.id) }.map { Hit(it, reason(it, q, names) ?: why(it, plain, names)) }
    }

    /**
     * The visits some words find: the exact phrase first, then every word of it anywhere on the visit ("that ramen in
     * Tokyo", "the bar with Sam", "cocktails last month"), and only if that finds none, what the words hint at.
     */
    fun matching(raw: String, visits: List<Visit>, names: Map<String, String>): List<Visit> {
        val q = raw.trim()
        if (q.isEmpty()) return visits
        val exact = visits.filter { it.place.name.contains(q, true) || reason(it, q, names) != null || it.place.cuisine.contains(q, true) }
        val plain = PlainQuery(q)
        // One plain word that already found something: that's the answer.
        if (exact.isNotEmpty() && plain.isOneWord) return exact
        if (plain.isEmpty) return exact
        val inTime = visits.filter(plain::inTime).map { it to PlainQuery.haystack(it, names) }
        var found = inTime.filter { plain.matches(it.first, it.second, hints = false) }.map { it.first }
        if (found.isEmpty()) found = inTime.filter { plain.matches(it.first, it.second, hints = true) }.map { it.first }
        if (exact.isEmpty()) return found
        val ids = exact.map { it.id }.toSet() + found.map { it.id }
        return visits.filter { it.id in ids }
    }

    private fun why(v: Visit, q: PlainQuery, names: Map<String, String>): String {
        val lines = mutableListOf<String>()
        for (w in q.words) {
            reason(v, w, names)?.let { if (it !in lines) lines += it }
            if (lines.size == 2) break
        }
        return if (lines.isEmpty()) v.place.subtitle.ifEmpty { loc(v.place.experience.single) } else lines.joinToString(", ")
    }

    private fun reason(v: Visit, q: String, names: Map<String, String>): String? {
        fun has(s: String) = s.contains(q, true)
        v.orderItems.firstOrNull { has(it.name) }?.let { return L("Had %@", it.name) }
        v.order?.let { if (has(it)) return L("Had %@", it) }
        val friends = v.withIds.mapNotNull { names[it] } + v.with
        friends.firstOrNull(::has)?.let { return L("With %@", it) }
        v.vibes.firstOrNull(::has)?.let { return loc(it) }
        if (has(v.note)) return "\u201C" + snippet(v.note, q) + "\u201D"
        for ((k, a) in v.answers) if (k != "dishes" && k != "order" && has(a)) return snippet(a, q)
        val city = v.place.cityKey
        if (has(city) || has(v.place.city) || has(v.place.country)) return L("In %@", locCity(city))
        if (has(v.place.area)) return L("In %@", v.place.area)
        return null
    }

    private fun snippet(text: String, q: String): String {
        val flat = text.replace("\n", " ")
        val at = PlainQuery.fold(flat).indexOf(PlainQuery.fold(q))
        if (flat.length <= 60 || at < 0) return flat
        val start = maxOf(0, at - 24); val end = minOf(flat.length, at + q.length + 30)
        return (if (start == 0) "" else "…") + flat.substring(start, end).trim() + (if (end == flat.length) "" else "…")
    }
}

/** Plain words: "that ramen in Tokyo", "the bar with Sam", "cocktails last month". No AI, all on the phone. */
class PlainQuery(raw: String, now: LocalDate = LocalDate.now()) {
    var words: List<String> = emptyList(); private set
    private var range: Pair<LocalDate, LocalDate>? = null
    private var month: Int? = null
    private val count: Int
    val isEmpty get() = words.isEmpty() && range == null && month == null
    val isOneWord get() = count == 1

    companion object {
        private val filler = setOf("that", "the", "a", "an", "this", "place", "places", "spot", "spots", "with", "in", "at", "from", "my", "i", "we",
            "had", "have", "went", "go", "to", "for", "of", "and", "where", "which", "what", "when", "was", "were", "is", "did", "ate", "eat", "drank", "got", "me",
            "one", "some", "near", "around", "on", "last", "us", "our", "been", "visit", "visits", "it", "by", "really", "good", "nice", "time", "ago",
            "el", "la", "los", "las", "un", "una", "ese", "esa", "aquel", "aquella", "con", "en", "de", "del", "al", "y", "donde", "que", "fui", "fuimos", "mi", "sitio", "pasado", "pasada",
            "o", "os", "as", "um", "uma", "aquele", "aquela", "esse", "essa", "com", "em", "no", "na", "nos", "nas", "do", "da", "dos", "das", "e", "onde", "meu", "minha", "lugar", "passado", "passada",
            "ten", "ta", "to", "tamten", "tamta", "z", "ze", "w", "we", "na", "i", "gdzie", "moj", "moja", "miejsce", "zeszly", "zeszlym", "zeszla", "ubiegly", "ubieglym")
        private val kinds = mapOf("bar" to Experience.Bar, "pub" to Experience.Bar, "taproom" to Experience.Bar, "cafe" to Experience.Coffee, "coffee" to Experience.Coffee,
            "bakery" to Experience.Coffee, "restaurant" to Experience.Restaurant, "diner" to Experience.Restaurant, "eatery" to Experience.Restaurant,
            "cafeteria" to Experience.Coffee, "kawiarnia" to Experience.Coffee, "kawiarni" to Experience.Coffee, "restaurante" to Experience.Restaurant,
            "restauracja" to Experience.Restaurant, "restauracji" to Experience.Restaurant, "barze" to Experience.Bar, "baru" to Experience.Bar)
        private val kindHints = mapOf("cocktail" to Experience.Bar, "wine" to Experience.Bar, "beer" to Experience.Bar, "pint" to Experience.Bar, "negroni" to Experience.Bar,
            "drinks" to Experience.Bar, "latte" to Experience.Coffee, "espresso" to Experience.Coffee, "matcha" to Experience.Coffee, "flat" to Experience.Coffee,
            "croissant" to Experience.Coffee, "lunch" to Experience.Restaurant, "dinner" to Experience.Restaurant,
            "cena" to Experience.Restaurant, "almuerzo" to Experience.Restaurant, "comida" to Experience.Restaurant, "jantar" to Experience.Restaurant, "almoco" to Experience.Restaurant,
            "kolacja" to Experience.Restaurant, "obiad" to Experience.Restaurant, "copa" to Experience.Bar, "copas" to Experience.Bar, "vino" to Experience.Bar, "vinho" to Experience.Bar,
            "cerveza" to Experience.Bar, "cerveja" to Experience.Bar, "wino" to Experience.Bar, "piwo" to Experience.Bar, "drink" to Experience.Bar, "kawa" to Experience.Coffee)
        private val cuisineHints = mapOf("ramen" to "japanese", "sushi" to "japanese", "udon" to "japanese", "izakaya" to "japanese", "omakase" to "japanese", "yakitori" to "japanese",
            "pizza" to "italian", "pasta" to "italian", "taco" to "mexican", "burrito" to "mexican", "pho" to "vietnamese", "banh" to "vietnamese", "curry" to "indian", "dosa" to "indian",
            "biryani" to "indian", "dim" to "chinese", "dumpling" to "chinese", "noodle" to "chinese", "bulgogi" to "korean", "bbq" to "korean", "paella" to "spanish", "tapas" to "spanish",
            "burger" to "american", "steak" to "steak", "shawarma" to "middle eastern", "kebab" to "turkish", "laksa" to "malaysian", "satay" to "indonesian")

        fun fold(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFKD).replace(Regex("\\p{Mn}+"), "").lowercase().replace("ł", "l")
        private fun split(s: String): List<String> =
            fold(s).replace("'s", "").replace("\u2019s", "").split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }

        /** Month names in English and the phone's language, full and short. */
        private val months: Map<String, Int> by lazy {
            val out = HashMap<String, Int>()
            for (loc in listOf(Locale.US, Locale.forLanguageTag(L10n.language))) {
                val f = DateFormatSymbols(loc)
                for (names in listOf(f.months, f.shortMonths)) names.forEachIndexed { i, n ->
                    val k = fold(n).trim('.', ',', ' ')
                    if (k.length >= 3 && i < 12) out[k] = i + 1
                }
            }
            out["sept"] = 9
            out
        }

        /** Every word on the visit, folded, with a space before each so a search word can match from a word's start. */
        fun haystack(v: Visit, names: Map<String, String>): String {
            val p = v.place
            val country = if (p.country.isEmpty()) "" else Locale("", p.country.uppercase()).displayCountry
            val parts = listOf(p.name, p.cuisine, p.area, p.city, p.cityKey, country, v.note, v.moment, v.order ?: "") + v.orderItems.map { it.name } + v.vibes +
                v.vibes.map(::loc) + listOf(loc(p.cuisine), loc(p.experience.single)) + v.with + v.withIds.mapNotNull { names[it] } +
                v.answers.filter { it.key != "_day" && it.key != "cost" }.values
            return " " + split(parts.joinToString(" ")).joinToString(" ")
        }
    }

    init {
        val t = split(raw).toMutableList()
        count = t.size
        fun span(unit: ChronoUnit, back: Long): Pair<LocalDate, LocalDate> {
            val d = now.minus(back, unit)
            return when (unit) {
                ChronoUnit.WEEKS -> { val s = d.with(WeekFields.of(Locale.getDefault()).dayOfWeek(), 1); s to s.plusWeeks(1) }
                ChronoUnit.MONTHS -> { val s = d.withDayOfMonth(1); s to s.plusMonths(1) }
                ChronoUnit.YEARS -> { val s = d.withDayOfYear(1); s to s.plusYears(1) }
                else -> d to d.plusDays(1)
            }
        }
        val units = mapOf("week" to ChronoUnit.WEEKS, "month" to ChronoUnit.MONTHS, "year" to ChronoUnit.YEARS)
        val unitWords = mapOf("semana" to "week", "mes" to "month", "ano" to "year", "tydzien" to "week", "tygodniu" to "week", "miesiac" to "month", "miesiacu" to "month", "rok" to "year", "roku" to "year")
        val gone = setOf("pasado", "pasada", "passado", "passada", "zeszly", "zeszlym", "ubiegly", "ubieglym"); val nowWords = setOf("este", "esta", "neste", "nesta", "ten", "tym")
        for (k in t.indices) {
            val u = unitWords[t[k]] ?: continue
            if (k + 1 < t.size && t[k + 1] in gone) { t[k] = "last"; t[k + 1] = u }
            else if (k > 0 && t[k - 1] in gone) { t[k - 1] = "last"; t[k] = u }
            else if (k > 0 && t[k - 1] in nowWords) { t[k - 1] = "this"; t[k] = u }
        }
        val days = mapOf("ayer" to "yesterday", "ontem" to "yesterday", "wczoraj" to "yesterday", "hoy" to "today", "hoje" to "today", "dzisiaj" to "today")
        for (k in t.indices) t[k] = days[t[k]] ?: t[k]
        var i = 0
        while (i < t.size) {
            val next = if (i + 1 < t.size) t[i + 1] else ""
            val u = units[next]
            if ((t[i] == "last" || t[i] == "this") && u != null) { range = span(u, if (t[i] == "last") 1 else 0); t.removeAt(i); t.removeAt(i); continue }
            if (t[i] == "last" && next == "night") { range = span(ChronoUnit.DAYS, 1); t.removeAt(i); t.removeAt(i); continue }
            if (t[i] == "yesterday" || t[i] == "today") { range = span(ChronoUnit.DAYS, if (t[i] == "today") 0 else 1); t.removeAt(i); continue }
            val m = months[t[i]]
            if (m != null) {
                month = m
                // "last March": the one that's gone by, not any of them.
                if (i > 0 && t[i - 1] == "last") {
                    val y = now.year; val past = now.monthValue > m
                    val s = LocalDate.of(if (past) y else y - 1, m, 1); range = s to s.plusMonths(1)
                }
                t.removeAt(i); continue
            }
            val y = t[i].toIntOrNull()
            if (t[i].length == 4 && y != null && y in 2000..now.year) { val s = LocalDate.of(y, 1, 1); range = s to s.plusYears(1); t.removeAt(i); continue }
            i++
        }
        words = t.filter { it !in filler }
    }

    private fun day(v: Visit): LocalDate = v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate()

    fun inTime(v: Visit): Boolean {
        val d = day(v)
        range?.let { (s, e) -> if (d < s || d >= e) return false }
        month?.let { if (d.monthValue != it) return false }
        return true
    }

    fun matches(v: Visit, hay: String, hints: Boolean): Boolean = words.all { w ->
        // "cocktails" finds "cocktail", "bars" finds "bar".
        val one = if (w.length > 3 && w.endsWith("s") && !w.endsWith("ss")) w.dropLast(1) else w
        if (hay.contains(" $one") || kinds[one] == v.place.experience) return@all true
        if (!hints) return@all false
        if ((kindHints[one] ?: kindHints[w]) == v.place.experience) return@all true
        cuisineHints[one]?.let { hay.contains(" $it") } ?: false
    }
}

