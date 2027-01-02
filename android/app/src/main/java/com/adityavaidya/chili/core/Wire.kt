package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import java.time.Instant
import java.util.Locale
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max

/*
 * What travels to the server and back, and the money rules both ends share. Ports of Models.swift's wire formats
 * (PlaceDTO, VisitDTO, ListDTO, FeedItem, LogResult, Money, Usual), Outings.swift's OutingBill, Reactions.swift's
 * VisitSocial, Dishes.swift's OrderItem and CostField.swift's Currency.
 */

/** Swift's `rounded()`: halves go away from zero. */
fun Double.swRounded(): Double = if (this >= 0) floor(this + 0.5) else ceil(this - 0.5)
/** Swift's `String(format:)`: always a full stop for decimals. */
fun fmt(pattern: String, vararg a: Any?): String = String.format(Locale.ROOT, pattern, *a)

/** Arabic, Persian or Devanagari figures typed on another keyboard, read as 0-9. */
val String.figures: String get() {
    if (all { it.code < 128 }) return this
    val out = StringBuilder()
    var i = 0
    while (i < length) {
        val cp = codePointAt(i)
        val ch = String(Character.toChars(cp))
        out.append(
            when {
                ch == "٫" -> "."
                ch == "٬" -> ","
                cp >= 128 && Character.getType(cp) == Character.DECIMAL_DIGIT_NUMBER.toInt() -> Character.digit(cp, 10).toString()
                else -> ch
            }
        )
        i += Character.charCount(cp)
    }
    return out.toString()
}

@Serializable
data class VisitSocial(val chilis: Int = 0, val chilied: Boolean = false, val comments: Int = 0)

// MARK: - The table's bill

/** The table's bill and how it's split. The same shape the server checks. */
@Serializable
data class OutingBill(
    val currency: String,
    val total: Double,
    val mode: Mode,
    val parts: List<Part>,
) {
    @Serializable
    enum class Mode {
        @kotlinx.serialization.SerialName("even") Even,
        @kotlinx.serialization.SerialName("percent") Percent,
        @kotlinx.serialization.SerialName("amount") Amount;
        val label: String get() = when (this) { Even -> L("Evenly"); Percent -> L("By %"); Amount -> L("By amount") }
    }

    /** One person's part: someone on Chili (userId) or a name. `value` is a % or an amount, by the mode. */
    @Serializable
    data class Part(val userId: String? = null, val name: String? = null, val value: Double? = null)

    /** Why it doesn't add up, in the app's voice, or null when it's fine. Mirrors the server's check. */
    val problem: String? get() {
        if (mode == Mode.Even) return null
        if (parts.any { it.value == null }) return L("Every share needs a number.")
        val sum = parts.sumOf { it.value ?: 0.0 }
        if (mode == Mode.Percent) {
            return if (abs(sum - 100) <= 0.5) null else L("The shares come to %@%%, not 100%%.", number((sum * 10).swRounded() / 10))
        }
        return if (abs(sum - total) <= 0.01 * parts.size) null
        else L("The shares come to %@, not %@.", Money.exact(currency, sum), Money.exact(currency, total))
    }

    /** What each person pays, to the cent (or to the yen). The last person takes the leftover cent, as on the server. */
    fun amounts(digits: Int = 2): List<Double> {
        val unit = if (digits == 0 && total == total.swRounded()) 1.0 else 100.0
        val r = { x: Double -> (x * unit).swRounded() / unit }
        if (mode == Mode.Amount) return parts.map { r(it.value ?: 0.0) }
        val each = parts.map { r(if (mode == Mode.Even) total / max(1, parts.size) else total * (it.value ?: 0.0) / 100) }.toMutableList()
        if (each.isNotEmpty()) each[each.size - 1] = r(each.last() + total - each.sum())
        return each
    }

    companion object {
        /**
         * Keeps a split adding up while it's typed: the shares you've set stay, and whoever you haven't set splits what's
         * left. `typed` is who has been set, oldest first; when everyone has been, the one set longest ago gives way.
         */
        fun settle(ids: List<String>, values: Map<String, String>, typed: List<String>, editing: String?, whole: Double,
                   mode: Mode, digits: Int = 2): Pair<Map<String, String>, List<String>> {
            val t = typed.filter { it in ids && it != editing }.toMutableList()
            if (editing != null && editing in ids) t.add(editing)
            var free = ids.filter { it !in t }
            if (free.isEmpty() && ids.size > 1) {
                t.firstOrNull { it != editing }?.let { oldest -> t.removeAll { it == oldest }; free = listOf(oldest) }
            }
            val out = values.filterKeys { it in ids }.toMutableMap()
            if (free.isEmpty()) return tidy(out, mode, digits, editing) to t
            val set = t.sumOf { share(out[it]) ?: 0.0 }
            val rest = max(0.0, whole - set)
            val unit = if (mode == Mode.Percent) 10.0 else if (digits == 0) 1.0 else 100.0
            val each = floor(rest / free.size * unit + 0.000_001) / unit
            free.forEachIndexed { i, id ->
                // The last one takes the leftover cent.
                val v = if (i == free.size - 1) rest - each * (free.size - 1) else each
                out[id] = fmt("%.2f", v)
            }
            return tidy(out, mode, digits, editing) to t
        }

        /** Every share written the same way. The one being typed is left alone until you're done with it. */
        fun tidy(values: Map<String, String>, mode: Mode, digits: Int, typing: String? = null): Map<String, String> {
            val nums = values.mapValues { share(it.value) ?: 0.0 }
            val places = if (mode == Mode.Amount) digits else if (nums.values.any { abs(it - it.swRounded()) > 0.04 }) 1 else 0
            return values.mapValues { (k, v) -> if (k == typing) v else fmt("%.${places}f", nums[k] ?: 0.0) }
        }

        /** A share as typed: "30", "12.5" or "12,5". Null when it's blank. */
        fun share(s: String?): Double? = (s ?: "").trim().replace(",", ".").toDoubleOrNull()?.takeIf { (s ?: "").isNotBlank() }

        fun number(x: Double): String = if (x.swRounded() == x) x.toLong().toString() else fmt("%.1f", x)
    }
}

@Serializable
data class OutingTagBody(
    val friendIds: List<String>,
    val guests: List<String>,
    val bill: OutingBill?,
    val clearBill: Boolean?,
    val newBill: Boolean?,
    val takenOff: List<String>,
    val namesOff: List<String>,
)

data class LogResult(
    val spotNumber: Int,
    val newArea: Boolean,
    val firstTime: Boolean,
    val visitsThisMonth: Int,
    /** Back at a brand you know, at one of its other locations. */
    val newOutlet: Boolean = false,
    /** "Ticked off your Hit list", when the place was on one of your lists. */
    val ticked: String? = null,
    /** You placed it yourself, by answering which of two wins. */
    val compared: Boolean = false,
)

// MARK: - Currency

object Currency {
    /** The symbols people actually write. Anything else shows its ISO code ("45 AED"). */
    val symbols: Map<String, String> = mapOf(
        "SGD" to "S$", "USD" to "$", "GBP" to "£", "EUR" to "€", "INR" to "₹", "JPY" to "¥", "CNY" to "¥", "HKD" to "HK$",
        "AUD" to "A$", "NZD" to "NZ$", "CAD" to "C$", "MYR" to "RM", "KRW" to "₩", "THB" to "฿", "PHP" to "₱", "VND" to "₫",
        "IDR" to "Rp", "TWD" to "NT$", "CHF" to "CHF", "TRY" to "₺", "ILS" to "₪", "BRL" to "R$", "MXN" to "MX$", "ZAR" to "R",
        "RUB" to "₽", "UAH" to "₴", "PLN" to "zł", "NGN" to "₦", "PKR" to "Rs", "LKR" to "Rs", "BDT" to "৳", "NPR" to "Rs",
    )
    private val iso: Set<String> by lazy { java.util.Currency.getAvailableCurrencies().map { it.currencyCode }.toSet() }

    fun symbol(code: String): String = symbols[code] ?: code

    /** The currency a country pays in: "SG" → "SGD". */
    fun code(forCountry: String): String? {
        if (forCountry.isEmpty()) return null
        return runCatching { java.util.Currency.getInstance(Locale("", forCountry.uppercase())).currencyCode }.getOrNull()
    }

    /** Your phone's own currency: the region's, else dollars. */
    val home: String get() = runCatching { java.util.Currency.getInstance(Locale.getDefault()).currencyCode }.getOrNull()
        ?: code(Locale.getDefault().country) ?: "USD"

    /** What a saved symbol means. "$" depends on where you were, so the spot's country breaks the tie. */
    fun code(forSymbol: String, country: String): String? {
        val t = forSymbol.trim()
        if (t.isEmpty()) return null
        if (t.length == 3 && t.all { it.isLetter() }) return t.uppercase()
        val local = code(country)
        if (local != null && symbols[local] == t) return local
        if (t == "$" && local != null && symbol(local).endsWith("$")) return local
        return symbols.entries.firstOrNull { it.value == t && it.key !in listOf("CNY", "LKR", "NPR") }?.key
    }

    /** How an amount paid in a country is written down, so it reads back as the same money. US dollars in Singapore go down as "100 USD": as "$100" they came back as Singapore's. */
    fun written(c: String, country: String): String { val s = symbol(c); return if (code(s, country) == c) s else c }

    /** One way of writing each kind of money, for sums over many countries: Canada's "$" is C$, "USD" is "$", and yuan, which share yen's sign, go by their code. */
    fun apart(s: String, country: String): String {
        val c = (if (s.isEmpty()) code(country) else code(s, country)) ?: return s
        return if (c in listOf("CNY", "LKR", "NPR")) c else symbol(c)
    }

    /** The symbol for what a bill prints. Nothing printed, or a word that's no currency: the spot's own. */
    fun printed(s: String, country: String): String {
        val local = code(country)
        val t = s.trim('.', ' ')
        val own = symbol(local ?: home)
        when (t.lowercase()) {
            "" -> return own
            "rs", "re", "rupees", "₨" -> return if ((local ?: "") in listOf("INR", "PKR", "LKR", "NPR")) own else symbol("INR")
            "dh", "dhs", "د.إ" -> return if (local == "MAD") own else symbol("AED")
        }
        val c = code(t, country)
        if (c == null || (symbols[c] == null && c !in iso)) return own
        return written(c, country)
    }

    /** Money nobody pays in fractions of. */
    private val whole = setOf("JPY", "KRW", "VND", "IDR", "CLP", "ISK", "PYG", "UGX", "XAF", "XOF", "RWF", "KMF",
        "DJF", "GNF", "VUV", "XPF", "BIF")
    fun digitsOfCode(code: String): Int = if (code in whole) 0 else 2
    /** How many decimals an amount in this currency shows. With no symbol, the country's own currency. */
    fun digits(symbol: String, country: String = ""): Int = digitsOfCode(code(symbol, country) ?: code(country) ?: "")

    fun name(code: String): String = runCatching { java.util.Currency.getInstance(code).getDisplayName(Locale.getDefault()) }.getOrNull() ?: code

    /** Every currency worth listing, by name. */
    val all: List<String> by lazy { iso.sortedBy { name(it) } }

    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val recentKey = "currency.recent"
    var recent: List<String>
        get() = prefs.getString(recentKey, null)?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
        set(v) { prefs.edit().putString(recentKey, v.take(4).joinToString(",")).apply() }
    fun used(code: String) { recent = listOf(code) + recent.filter { it != code } }

    /** What you last paid in, per country. */
    fun preferred(country: String): String? = if (country.isEmpty()) null else prefs.getString("currency.for.${country.uppercase()}", null)
    fun prefer(code: String, country: String) { if (country.isNotEmpty()) prefs.edit().putString("currency.for.${country.uppercase()}", code).apply() }
}

// MARK: - Money

object Money {
    private val numberRe = Regex("""\d[\d.,]*""")

    /** "S$45", "£12.50", "45 sgd", "about 30", "12,50 €", "1.234,50" → the symbol (or code) and the number. */
    fun parse(raw: String): Pair<String, Double>? {
        val s = raw.figures
        val m = numberRe.find(s) ?: return null
        val v = number(m.value) ?: return null
        val before = s.substring(0, m.range.first).trim()
        val after = s.substring(m.range.last + 1).trim()
        val sym = before.split(" ").filter { it.isNotEmpty() }.lastOrNull()
            ?: after.split(" ").filter { it.isNotEmpty() }.firstOrNull()?.uppercase() ?: ""
        return (if (sym.lowercase() == "about" || sym.lowercase() == "roughly") "" else sym) to v
    }

    /** One number as people write it: a last comma with one or two digits after it is a decimal comma. */
    fun number(raw: String): Double? {
        var t = raw.figures
        while (t.isNotEmpty() && (t.last() == '.' || t.last() == ',')) t = t.dropLast(1)
        if (t.isEmpty()) return null
        val comma = t.lastIndexOf(',')
        if (comma >= 0 && !t.substring(comma).contains('.') && (t.length - comma - 1) in 1..2) {
            val whole = t.substring(0, comma).replace(".", "").replace(",", "")
            return (whole + "." + t.substring(comma + 1)).toDoubleOrNull()
        }
        val plain = t.replace(",", "")
        if (plain.count { it == '.' } > 1) return plain.replace(".", "").toDoubleOrNull()
        return plain.toDoubleOrNull()
    }

    fun format(symbol: String, v: Double): String {
        val n = if (v >= 100) v.swRounded().toLong().toString() else if (v == v.swRounded()) v.toLong().toString() else fmt("%.2f", v)
        return join(symbol, grouped(n))
    }

    /** Money that has to add up (a bill and its shares): always the currency's own decimals. */
    fun exact(symbol: String, v: Double, country: String = ""): String {
        var d = Currency.digits(symbol, country)
        // "¥" with no country could be yuan, which has cents.
        if (d == 0 && symbol == "¥" && country.isEmpty() && v != v.swRounded()) d = 2
        return join(symbol, grouped(fmt("%.${d}f", v)))
    }

    /** "260.00 AED" but "$260.00": a currency's letters go behind the figure, also beside a field. */
    fun after(symbol: String): Boolean = symbol.length == 3 && symbol.all { it.isLetter() && it.isUpperCase() }

    /** What one visit cost, as its own page says it: 425.50 is never 426, and 45 stays 45. */
    fun paid(symbol: String, v: Double): String = if (v == v.swRounded()) format(symbol, v) else exact(symbol, v)

    /** 21400 → 21,400. `parse` reads it back. */
    private fun grouped(n: String): String {
        val whole = n.takeWhile { it != '.' }
        val sign = if (whole.startsWith("-")) "-" else ""
        val figures = whole.dropWhile { it == '-' }
        if (figures.length <= 3) return n
        val out = figures.mapIndexed { i, c -> (if (i > 0 && (figures.length - i) % 3 == 0) "," else "") + c }.joinToString("")
        return sign + out + n.drop(whole.length)
    }

    /** A saved cost as it's read: "Rp1500000" is Rp1,500,000. What somebody wrote in words stays as it is. */
    fun shown(cost: String, country: String): String {
        val m = parse(cost) ?: return cost
        if (precise(m.first, m.second) != cost) return cost
        return if (m.second == m.second.swRounded()) join(m.first, grouped(fmt("%.0f", m.second))) else exact(m.first, m.second, country)
    }

    /** What a cost is saved as: to the cent, and no decimals on a round number. */
    fun precise(symbol: String, v: Double): String =
        join(symbol, if (abs(v - v.swRounded()) < 0.005) fmt("%.0f", v) else fmt("%.2f", v))

    private fun join(symbol: String, n: String): String {
        if (symbol.isEmpty()) return n
        return if (symbol.length == 3 && symbol == symbol.uppercase() && symbol.all { it.isLetter() }) "$n $symbol" else "$symbol$n"
    }
}

// MARK: - What you ordered

/**
 * The dishes with a bill's added: what's there stays, a dish that's there already isn't doubled, and an earlier photo's own dishes
 * make way for the new one, unless they were changed or starred since. Says which came from this bill.
 */
fun List<OrderItem>.adding(bill: List<OrderItem>, instead: List<OrderItem>): Pair<List<OrderItem>, List<OrderItem>> {
    val kept = filter { it !in instead }; val had = kept.map { FriendTyping.fold(it.name.trim()) }.toSet(); val new = bill.filter { FriendTyping.fold(it.name.trim()) !in had }
    return (kept + new) to new
}

/** One dish: a name, how many, and whether it was a standout. Stored as answers["dishes"] (JSON [{name, qty, star?}]). */
data class OrderItem(val name: String, val qty: Int = 1, val star: Boolean = false, val id: String = java.util.UUID.randomUUID().toString()) {
    /** "2× Iced latte" */
    val label: String get() = if (qty > 1) "$qty× $name" else name

    @Serializable
    private data class Wire(val name: String, val qty: Int? = null, val star: Boolean? = null)

    companion object {
        private val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

        fun encode(items: List<OrderItem>): String? {
            val clean = items.filter { it.name.isNotBlank() }
            if (clean.isEmpty()) return null
            return json.encodeToString(clean.map { Wire(it.name, it.qty, if (it.star) true else null) })
        }
        fun decode(s: String?): List<OrderItem>? {
            s ?: return null
            return runCatching {
                json.decodeFromString<List<Wire>>(s).map { OrderItem(it.name, max(1, it.qty ?: 1), it.star ?: false) }
            }.getOrNull()
        }
        /** The readable line older builds and the export read. */
        fun text(items: List<OrderItem>): String = items.joinToString(", ") { "${it.name} ×${it.qty}" }

        private val endsInQty = Regex(""" ×\d{1,2}$""")
        private val eachDish = Regex("""(.+?) ×(\d{1,2})(?:, |$)""")
        private val leadQty = Regex("""^(\d{1,2})\s*[×x]\s+""")
        private val trailQty = Regex("""\s+×(\d{1,2})$""")

        /** Text from before dishes were itemised: one dish per line or semicolon. Commas stay inside a dish. */
        fun legacy(s: String?): List<OrderItem> {
            if (s != null && endsInQty.containsMatchIn(s)) {
                val found = eachDish.findAll(s).toList()
                if (found.sumOf { it.value.length } == s.length) {
                    return found.map { OrderItem(it.groupValues[1].trim(), max(1, it.groupValues[2].toIntOrNull() ?: 1)) }
                }
            }
            return (s ?: "").split(';', '\n').map { it.trim() }.filter { it.isNotEmpty() }.map { piece ->
                leadQty.find(piece)?.let { r ->
                    val n = r.value.filter { it.isDigit() }.toIntOrNull()
                    if (n != null) return@map OrderItem(piece.substring(r.range.last + 1), max(1, n))
                }
                trailQty.find(piece)?.let { r ->
                    val n = r.value.filter { it.isDigit() }.toIntOrNull()
                    if (n != null) return@map OrderItem(piece.substring(0, r.range.first), max(1, n))
                }
                OrderItem(piece)
            }
        }
    }
}

/** What you had, dish by dish. */
val Visit.orderItems: List<OrderItem> get() = OrderItem.decode(answers["dishes"]) ?: OrderItem.legacy(order)

// MARK: - Your usual

/** What you order and spend somewhere, from your own visits. */
class Usual(visits: List<Visit>) {
    val topOrder: String?
    val orderCount: Int
    val spend: String?

    init {
        val counts = LinkedHashMap<String, Pair<String, Int>>()
        for (v in visits) for (item in v.orderItems) {
            val name = item.name.trim()
            if (name.length <= 1) continue
            val k = name.lowercase()
            val (n0, c0) = counts[k] ?: (name to 0)
            counts[k] = n0 to c0 + 1
        }
        // Most ordered; on a tie, the name first in the alphabet.
        val top = counts.values.maxWithOrNull(compareBy<Pair<String, Int>> { it.second }.thenByDescending { it.first })
        topOrder = top?.first
        orderCount = top?.second ?: 0
        // Averaged within one currency only (the one you've paid in most).
        val costs = visits.mapNotNull { v -> v.answer("cost")?.let(Money::parse) }
        val byCurrency = costs.groupBy { it.first.uppercase() }
        val main = byCurrency.entries.maxWithOrNull { a, b ->
            when {
                a.value.size != b.value.size -> a.value.size.compareTo(b.value.size)
                a.key.isEmpty() != b.key.isEmpty() -> if (a.key.isEmpty()) -1 else 1
                else -> b.key.compareTo(a.key)
            }
        }?.value ?: emptyList()
        spend = main.firstOrNull()?.first?.let { sym -> Money.format(sym, main.sumOf { it.second } / main.size) }
    }
    val isEmpty: Boolean get() = topOrder == null && spend == null
}

// MARK: - Wire formats

@Serializable
data class PlaceDTO(
    val key: String,
    val name: String,
    val experience: Experience,
    val cuisine: String? = null,
    val area: String? = null,
    val city: String? = null,
    val country: String? = null,
    val lat: Double? = null,
    val lng: Double? = null,
    val applePlaceId: String? = null,
) {
    fun same(o: PlaceDTO): Boolean = key == o.key && name == o.name && experience == o.experience && cuisine == o.cuisine &&
        area == o.area && city == o.city && country == o.country && lat == o.lat && lng == o.lng

    val place: Place get() = Place(id = applePlaceId ?: key, name = name, experience = experience, cuisine = cuisine ?: experience.single,
        area = area ?: "", lat = lat ?: 0.0, lng = lng ?: 0.0, city = city ?: "", country = country ?: "")

    companion object {
        fun of(p: Place) = PlaceDTO(key = p.id, name = p.name, experience = p.experience, cuisine = p.cuisine, area = p.area,
            city = p.city, country = p.country, lat = p.lat, lng = p.lng, applePlaceId = p.id)
    }
}

/** The answers key the day travels under to the server and back. Never shown: it's taken out on the way in. */
const val DAY_ANSWER = "_day"
/** And the one that says it ticked the place off your Hit list: "From: Hit list" in an older app. */
const val FROM_ANSWER = "From"
const val FROM_HIT_LIST_VALUE = "Hit list"

@Serializable
data class VisitDTO(
    val place: PlaceDTO,
    @Serializable(with = InstantSerializer::class) val visitDate: Instant,
    val verdict: Int,
    val rank: Int? = null,
    val moment: String? = null,
    val vibes: List<String>,
    val answers: Map<String, String>,
    val withNames: List<String>,
    val note: String? = null,
    /** Left out when there isn't one, which keeps whatever the server has. */
    val outingId: String? = null,
    /** Left out until it's been chosen. */
    val justMe: Boolean? = null,
    /** Everyone on the shared visit sees all of this one. Left out until the form has said so. */
    val openTable: Boolean? = null,
    /** Only the place is new: the server leaves the rest of the visit as it has it. */
    val placeOnly: Boolean? = null,
    /** What's different from the copy it was edited on: the server takes only those. Null: a new visit, taken whole. */
    val changed: List<String>? = null,
    val changedAnswers: List<String>? = null,
    val baseNames: List<String>? = null,
) {
    companion object {
        fun of(v: Visit): VisitDTO {
            val a = v.answers.toMutableMap()
            // The day rides along in answers, so another phone or a reinstall gets the day you logged.
            a[DAY_ANSWER] = v.day ?: Visit.dayKey(v.visitDate)
            if (v.fromHitList == true) a[FROM_ANSWER] = FROM_HIT_LIST_VALUE
            return VisitDTO(place = PlaceDTO.of(v.place), visitDate = v.visitDate, verdict = v.rating.raw, rank = v.rank,
                moment = v.moment, vibes = v.vibes, answers = a, withNames = v.with, note = v.note.ifEmpty { null },
                outingId = v.outingId, justMe = v.justMe, openTable = v.openTable)
        }

        fun of(v: Visit, since: Visit?): VisitDTO {
            val d = of(v)
            since ?: return d
            val b = of(since)
            val c = mutableListOf<String>()
            var baseNames: List<String>? = null
            if (!d.place.same(b.place)) c.add("place")
            if (d.visitDate != b.visitDate) c.add("visitDate")
            if (d.verdict != b.verdict) c.add("verdict")
            if (d.rank != b.rank) c.add("rank")
            if (d.moment != b.moment) c.add("moment")
            if (d.vibes != b.vibes) c.add("vibes")
            if ((d.note ?: "") != (b.note ?: "")) c.add("note")
            if (d.withNames != b.withNames) { c.add("withNames"); baseNames = b.withNames }
            if (d.justMe != b.justMe) c.add("justMe")
            if (d.outingId != b.outingId) c.add("outingId")
            val ca = (d.answers.keys + b.answers.keys).filter { d.answers[it] != b.answers[it] }.sorted()
            return d.copy(changed = c, changedAnswers = ca, baseNames = baseNames)
        }
    }

    @Serializable
    data class Out(
        /** The server's id: comments, chilis and their pushes name it. */
        val id: String? = null,
        val clientKey: String,
        val place: PlaceDTO,
        @Serializable(with = InstantSerializer::class) val visitDate: Instant,
        val verdict: Int,
        val rank: Int? = null,
        val moment: String? = null,
        val vibes: List<String> = emptyList(),
        val answers: Map<String, String>? = null,
        val withNames: List<String> = emptyList(),
        val note: String? = null,
        val outingId: String? = null,
        val justMe: Boolean? = null,
        @Serializable(with = InstantSerializer::class) val createdAt: Instant? = null,
    ) {
        fun visit(photos: List<String>): Visit {
            val a = (answers ?: emptyMap()).toMutableMap()
            val day = a.remove(DAY_ANSWER)
            val ticked = a[FROM_ANSWER] == FROM_HIT_LIST_VALUE
            if (ticked) a.remove(FROM_ANSWER)
            return Visit(id = clientKey, place = place.place, visitDate = visitDate, moment = moment ?: "",
                rating = Rating.entries.firstOrNull { it.raw == verdict } ?: Rating.Solid, rank = rank, vibes = vibes, answers = a,
                note = note ?: "", with = withNames, photoFiles = photos, outingId = outingId, day = day,
                justMe = justMe, loggedAt = createdAt, fromHitList = if (ticked) true else null)
        }
    }
}

@Serializable
data class ListDTO(
    val name: String,
    val emoji: String? = null,
    val items: List<Item>,
    /** Left out: stays as it is. True gives the list a public page (shareUrl); false takes it down. */
    val shared: Boolean? = null,
    /** The version the edit started from. On a list with collaborators, a stale one is refused (409, with the latest). */
    val baseVersion: Long? = null,
    /** Refused when it's out of date even if only you edit it. */
    val checkVersion: Boolean? = null,
    /** Owner only: the friends who can edit it. Left out: unchanged. */
    val collaboratorIds: List<String>? = null,
) {
    @Serializable
    data class Item(val placeKey: String, val place: PlaceDTO)

    @Serializable
    data class Out(
        val clientKey: String,
        val name: String,
        val emoji: String? = null,
        val items: List<Item> = emptyList(),
        val listId: String? = null,
        val shared: Boolean? = null,
        val shareUrl: String? = null,
        val role: String? = null,
        val owner: Friend? = null,
        val collaborators: List<Friend>? = null,
        val version: Long? = null,
    ) {
        val isEditor: Boolean get() = role == "editor"
        /** The ID it goes by on this phone: your own by its key, someone else's by theirs. */
        val localID: String get() = if (isEditor) EDITOR_PREFIX + (listId ?: clientKey) else clientKey
        val spotList: SpotList get() = SpotList(id = localID, name = name, emoji = emoji ?: "✨", places = items.map { it.place.place },
            serverId = listId, shared = shared, shareUrl = shareUrl, role = role, owner = owner, collaborators = collaborators,
            version = version, baseIDs = items.map { it.place.place.id }, baseName = name)
    }

    /** The 409's body: the list as it is now. */
    @Serializable
    data class Conflict(val list: Out)

    companion object {
        /** Lists you edit for someone else go by this prefix and their server id. */
        const val EDITOR_PREFIX = "with-"
    }
}

@Serializable
data class FeedItem(
    val visitId: String,
    val friend: Friend,
    val place: PlaceDTO,
    val verdict: Int,
    val note: String? = null,
    @Serializable(with = InstantSerializer::class) val visitDate: Instant? = null,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant? = null,
    /** In place of both dates when you follow them and they don't follow you: "2026-12". */
    val month: String? = null,
    val withYou: Boolean? = null,
    val outingId: String? = null,
    /** You're tagged on it and haven't rated it yet: it shows like any other, but no alert is made of it. */
    val sealed: Boolean? = null,
    val chilis: Int? = null,
    val chilied: Boolean? = null,
    val comments: Int? = null,
) {
    val friendVisit: FriendVisit get() {
        val day = visitDate ?: month?.let(VisitMonth::date) ?: Instant.now()
        return FriendVisit(id = visitId, friend = friend, place = place.place, visitDate = day, createdAt = createdAt ?: day,
            rating = Rating.entries.firstOrNull { it.raw == verdict } ?: Rating.Solid, note = note ?: "", withYou = withYou,
            outingId = outingId, sealed = sealed,
            social = if (chilis == null && comments == null) null else VisitSocial(chilis ?: 0, chilied ?: false, comments ?: 0),
            month = if (visitDate == null) month else null)
    }
}
