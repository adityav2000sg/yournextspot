package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import java.util.Locale
import java.util.UUID
import kotlin.math.abs

/*
 * Reading a receipt's lines (ReceiptReader in Receipt.swift): items, each charge on its own, and the total. The rules are the
 * iPhone's own, for phones without Apple Intelligence. The photo and its words never leave the phone.
 */

/** `unsure`: the text on this line was faint, glared or bent, so we ask the person to look at it. */
data class ReceiptItem(
    val name: String,
    /** For all of them together, as the line prints it. */
    val price: Double,
    val unsure: Boolean = false, val id: String = UUID.randomUUID().toString(),
    val qty: Int = 1,
) {
    /** One for each of it ("2 steaks" is one here), so two people can each tick their own. */
    val units: List<String> get() = List(qty) { if (it == 0) id else "$id-$it" }
    val each: Double get() = price / qty
}

data class ReceiptRead(
    val items: List<ReceiptItem> = emptyList(), val total: Double? = null, val currency: String = "", val subtotal: Double? = null,
    /** Service charge, GST, VAT, tips, discounts (negative) and rounding, each as printed. */
    val charges: List<ReceiptItem> = emptyList(),
    /** What a tax line says it was worked out on ("VAT on 474.11"): dishes that come to more have the tax in their prices. */
    val net: Double? = null,
    /** Typed in, with no photo behind it. */
    val typed: Boolean = false,
) {
    /** Almost nothing came through: no total and hardly any items. */
    val unreadable get() = total == null && items.size < 2
    companion object { fun typed(country: String) = ReceiptRead(currency = Currency.symbol(Currency.code(forCountry = country) ?: Currency.home), typed = true) }
}

/** One recognised row, with how sure the reader was about it (0 to 1). */
class ReceiptLine(val text: String, val confidence: Float = 1f)
/** What the receipt sheet hands back: what you had, yours to pay, and the whole bill when it was shared. */
class ReceiptResult(val items: List<OrderItem>, val yourCost: Double, val tableTotal: Double?, val currency: String)

object ReceiptReader {
    /** Below this the reader is guessing: the line shows as "Check this". */
    const val sureEnough = 0.5f

    /** A piece of text on the photo: its middle, height and width as parts of the photo's, measured from the bottom left, and how much it climbs from left to right. */
    class Piece(val x: Double, val y: Double, val h: Double, val w: Double, val slope: Double, val text: String, val confidence: Float)

    /**
     * Receipts put the name and price far apart on one line; stitch pieces at the same height back together. `slope` is how much a
     * printed line climbs across the photo, `bend` how much more it does further up. Held a little crooked, the price at the right
     * stands level with the dish above or below, and every price went to its neighbour.
     */
    fun rows(pieces: List<Piece>, slope: Double = 0.0, bend: Double = 0.0): List<ReceiptLine> {
        val rows = mutableListOf<MutableList<Pair<Double, Piece>>>()
        for (l in pieces.map { p -> (p.y - (slope + bend * (p.y - 0.5)) * (p.x - 0.5)) to p }.sortedByDescending { it.first }) {
            val row = rows.lastOrNull(); val first = row?.first(); val p = l.second
            // Two prices one under the other are two lines, however close: the flatbread's went to the water above it.
            if (row != null && first != null && abs(first.first - l.first) < maxOf(first.second.h, p.h) * 0.6 &&
                row.none { (_, o) -> minOf(o.x + o.w / 2, p.x + p.w / 2) - maxOf(o.x - o.w / 2, p.x - p.w / 2) > minOf(o.w, p.w) * 0.5 }) row.add(l) else rows.add(mutableListOf(l))
        }
        return rows.map { r -> ReceiptLine(r.sortedBy { it.second.x }.joinToString("  ") { it.second.text }, r.minOf { it.second.confidence }) }
    }

    /** The lines of every photo. The bill checks which way it was held: the slope at which the dishes come to the printed total. */
    fun lined(pages: List<List<Piece>>): List<ReceiptLine> {
        // How the long pieces of text lie, as the phone saw them.
        val lies = pages.map { page -> val long = page.filter { it.w > 0.12 }.map { it.slope }.sorted(); if (long.isEmpty()) 0.0 else long[long.size / 2] }
        fun at(more: Double, bend: Double) = pages.zip(lies).flatMap { (p, lie) -> rows(p, lie + more, bend) }
        fun right(l: List<ReceiptLine>): Boolean { val r = parse(l); return r.items.isNotEmpty() && r.total != null && adds(r, r.total) }
        val first = at(0.0, 0.0)
        if (right(first)) return first
        for (bend in listOf(0.0, 0.03, -0.03, 0.06, -0.06)) for (step in 0..12) for (more in if (step == 0) listOf(0.0) else listOf(step * 0.005, step * -0.005)) {
            val l = at(more, bend); if (right(l)) return l
        }
        return first
    }

    /** Whole words only: "Vegetable Biryani" has "table" in it, "Cashew Chicken" has "cash" and "Cardamom Tea" has "card". */
    private val skipWords = setOf("change", "cash", "card", "visa", "mastercard", "amex", "balance", "table", "guest", "guests",
        "receipt", "invoice", "tel", "phone", "date", "time", "amount", "due", "paid", "payment", "thank",
        "efectivo", "tarjeta", "cambio", "entregado", "fecha", "hora", "mesa", "factura", "importe",
        "dinheiro", "troco", "cartão", "pagamento", "gotówka", "karta", "reszta", "stolik", "paragon", "zapłacono")
    /** On a bill with no cents a number on its own could be anything, so more is left out. */
    private val looseWords = setOf("covers", "pax", "order", "bill", "no", "token", "kot", "server", "cashier", "check", "gstin", "trn", "fssai", "pin", "qty", "items")
    private val notLetters = Regex("""[^\p{L}\p{M}]+""")
    private fun words(lower: String) = lower.split(notLetters).toSet()
    /** Lines the bill adds or takes off after the food. Matched anywhere in the label. */
    private val chargeWords = listOf("service", "gst", "gratuity", "surcharge", "cover charge", "discount", "rounding", "round adj", "round off", "roundoff", "descuento", "desconto", "rabat", "pb1")
    /** Only as whole words, so "Tipsy Cake" or "Promo Set Lunch" stay dishes. */
    private val chargeWholeWords = setOf("svc", "vat", "tax", "tip", "tips", "promo", "coperto", "iva", "ptu", "mwst", "propina", "servicio", "serviço", "napiwek", "serwis",
        "fee", "fees", "municipality", "levy", "cess", "hst", "pst", "sst", "tva")
    private fun isCharge(l: String) = chargeWords.any { it in l } || (words(l).any { it in chargeWholeWords } && "set" !in l)
    /** "Incl. GST 9.17": tax already inside the prices, so it isn't added again. */
    private val includedWords = listOf("incl", "included", "includes", "inclusive")
    /** "TOTAL" as other countries print it. Whole words, so "Consuma" isn't one. */
    private val totalWords = setOf("suma", "razem", "summe", "gesamt", "gesamtbetrag", "totale", "totaal", "toplam")
    private fun isTotal(l: String) = "total" in l || "amount due" in l || "do zapłaty" in l || "合計" in l || words(l) == setOf("grand") || words(l).any { it in totalWords }
    private val taxWords = setOf("vat", "tax", "iva", "ptu", "mwst", "tva", "hst", "pst", "sst", "cess", "levy", "municipality", "dm")
    private fun isTax(l: String) = "gst" in l || words(l).any { it in taxWords }

    private val quoted = Regex("(?<=\\d)['’\u00A0\u202F](?=\\d{3}(?!\\d))")
    private val swiss = Regex("""(?<=\d),(\d{3}),(\d{2})(?!\d)""")
    private val spaced = Regex("""(?<![\d.,])(\d{1,3}) (\d{3}),(\d{2})(?!\d)""")
    /** Thousands as they're printed elsewhere, made into the "1,240" the rest reads. With a space only on a total. */
    private fun grouped(line: String, every: Boolean = false): String {
        val t = swiss.replace(quoted.replace(line, ","), "$1,$2")
        return if (every || isTotal(t.lowercase())) spaced.replace(t, "$1$2,$3") else t
    }
    private val threes = Regex("""(?<![\d.,])0\.\d{3}(?!\d)|(?<![A-Za-z])(?:KD|KWD|BD|BHD|OMR|R\.?O|JD|JOD|DT|TND)(?![A-Za-z])""")
    private val dots = Regex("""(?<![\d.,])\d{1,3}(?:\.\d{3})+(?![\d.])""")
    /** "Rp 45.000" and "85.000đ": dots between thousands, where nobody uses cents. A bill that could have three decimals is left to be typed in. */
    private fun dotted(lines: List<ReceiptLine>) = if (lines.any { threes.containsMatchIn(it.text) }) lines else lines.map { l -> ReceiptLine(dots.replace(l.text) { it.value.replace('.', ',') }, l.confidence) }

    fun parse(lines: List<ReceiptLine>): ReceiptRead {
        val read = settled(parseLines(lines.map { ReceiptLine(grouped(it.text), it.confidence) })); val t = read.total
        if (t == null || adds(read, t)) return read
        // It doesn't add up, and would if "1 250,00" on a dish were over a thousand: then it is.
        val all = settled(parseLines(lines.map { ReceiptLine(grouped(it.text, every = true), it.confidence) }))
        return if (all.total != null && adds(all, all.total)) all else read
    }
    private fun adds(r: ReceiptRead, t: Double) = abs((r.items + r.charges).sumOf { it.price } - t) < 0.02
    private fun food(r: ReceiptRead) = r.items.sumOf { it.price }
    /**
     * The charges that really come on top. Many bills only say what's inside the prices, as Dubai's do with VAT and the
     * municipality's fee; others print the same tax twice, on its line and in a table at the foot.
     */
    fun settled(r: ReceiptRead): ReceiptRead {
        val t = r.total; if (t == null || r.items.isEmpty()) return r
        // "Subtotal 474.11" is without the tax. Dishes printed with it can't come to that.
        fun tidy(x: ReceiptRead) = if (x.subtotal != null && abs(food(x) - x.subtotal) >= 0.05) x.copy(subtotal = null) else x
        if (adds(r, t)) return r
        val once = r.copy(charges = r.charges.distinctBy { (it.price * 100).swRounded().toLong() })
        if (adds(once, t)) return once
        val untaxed = r.copy(charges = r.charges.filterNot { it.price > 0 && isTax(it.name.lowercase()) })
        if (adds(untaxed, t)) return tidy(untaxed)
        val bare = r.copy(charges = r.charges.filter { it.price <= 0 })
        if (adds(bare, t)) return tidy(bare)
        // A line was missed, so nothing adds up. The dishes already cost more than what was taxed: the tax is in them.
        var x = r
        if (r.net != null && food(r) > r.net + 0.05 && r.net < t) { x = tidy(untaxed); if (x.charges.isEmpty() && x.subtotal == null) x = x.copy(subtotal = t) }
        // No charge or discount is bigger than the meal: that's another number, read wrong. The printed total stands.
        val most = minOf(food(x), t)
        return x.copy(charges = x.charges.filter { abs(it.price) <= most })
    }
    private fun parseLines(lines: List<ReceiptLine>): ReceiptRead {
        val (read, cents) = parse(lines, false)
        if (cents) return read
        // Not one price with cents: yen, or rupees in round numbers. Then a number at the end of a line is a price, as long as
        // there's a total and nothing on the list costs more than it (a postcode does).
        val whole = parse(dotted(lines), true).first; val t = whole.total ?: return read
        return whole.copy(items = whole.items.filter { it.price <= t })
    }

    /** Before the number, or after it ("12,50 €", "1.234,50 zł", "45.00 AED"). */
    private const val signs = "(?:(?<![A-Za-z])(?:US|SG|CA|AU|HK|NZ|NT|MX|S|R|A|C)\\$|[£\\$€₹¥₩฿₱₫₺]|(?<![A-Za-z])(?:RM|Rs\\.?|Rp\\.?|Dhs?\\.?|zł|AED|INR|SGD|USD|AUD|CAD|NZD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF))"
    /** Dollars said in full: "US$100" was read as "S$100", Singapore's. As a code, so the spot's own "$" can't take it over either. */
    private val dollars = mapOf("US$" to "USD", "SG$" to "SGD", "CA$" to "CAD", "AU$" to "AUD")
    /** After it: the currency, a tax letter ("12.50 A"), and a minus or a bracket that takes it off the bill. */
    private const val tail = "\\s{0,2}(?:([£€₹円元đ₫]|zł|(?:AED|INR|SGD|USD|AUD|CAD|NZD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF|VND|KRW|COP|CLP|Dhs?)\\b\\.?)|(?!AM|PM)[A-Z*]{1,2}(?![A-Za-z]))?\\s{0,2}(/-|-|\\))?\\s*$"
    private val priceRe = Regex("($signs)?\\s{0,3}(?<![\\d.,])(\\d{1,3}(?:,\\d{2,3})+\\.\\d{2}|\\d{1,3}(?:\\.\\d{3})+,\\d{2}|\\d{1,6}[.,]\\d{2})$tail")
    private val wholeRe = Regex("($signs)\\s{0,3}(\\d{1,3}(?:,\\d{2,3})+|\\d{1,6})$tail")
    private val looseRe = Regex("($signs)?\\s{0,3}(?<![\\d.,:/#-])(\\d{1,3}(?:,\\d{2,3})+|\\d{2,6})$tail")
    private val amountRe = Regex("""(?<![\d.,])(?:\d{1,3}(?:,\d{2,3})+\.\d{2}|\d{1,3}(?:\.\d{3})+,\d{2}|\d{1,6}[.,]\d{2})(?![\d.,]|\s?%)""")
    /** "2 x 215.00" on a line of its own. */
    private val timesRe = Regex("""^\s*(\d{1,2})\s*[xX×*@]\s*[^\d]{0,5}([\d.,]+)?\s*[^\d]{0,5}$""")
    /** "2 x 215.00 flat iron steak  430.00". */
    private val eachRe = Regex("""^\s*(\d{1,2})\s*[xX×@]\s*[^\d\s]{0,3}\s?(\d[\d.,]*[.,]\d{2})\s+(\p{L}.*)$""")
    private val frontRe = Regex("""^\s*(\d{1,2})\s*([xX×@])?\s+(\p{L}.*)$""")
    private val behindRe = Regex("""^(.*\p{L}\S*)(\s+)([xX×])?\s*(\d{1,2})\s*([xX×])?$""")
    /** "7 Up", "4 Seasons" and "3 Cheese Pizza" are names. */
    private val namedRe = Regex("""^(?i)(?:up|cheeses?|seasons?|spices?|courses?|fils|pieces?|pcs?|layers?|inch|eggs?|shots?|ways?|stagioni|formaggi|quesos|queijos|estaciones|sery|min|hours?|years?|yo|oz|cl|ml)(?![\p{L}])""")
    private val endCurrency = Regex("[\\s@]*(?:AED|Dhs?\\.?|[£\\$€₹])?\\s*$")
    private val chargeFront = Regex("""^\s*[A-Za-z0-9]\s*[:).]\s*""")
    private val chargeEnd = Regex("(?i)[\\s:=-]*(?:\\bon\\b|\\bof\\b)?[\\s:=-]*(?:AED|Dhs?\\.?|SGD|USD|INR|GBP|EUR|[£\\$€₹])?[\\s:=-]*$")
    private operator fun MatchResult.invoke(i: Int): String = groups[i]?.value ?: ""
    /** Every amount in a piece of a line, rates left out ("5.00%"). */
    private fun figures(s: String): List<Double> = amountRe.findAll(s).mapNotNull { Money.number(it.value) }.toList()
    /** "VAT", from "A: VAT on 474.11: AED 23.71": the numbers have their own place. */
    private fun chargeName(before: String): String {
        val t = (amountRe.find(before)?.let { before.substring(0, it.range.first) } ?: before).replace(chargeFront, "").replace(chargeEnd, "").trim()
        if (!letter.containsMatchIn(t) || t.length < 2) return L("Charge")
        return if (t.length > 4) titled(t) else t
    }
    private val letter = Regex("""\p{L}""")
    private val marks = setOf(Character.CONNECTOR_PUNCTUATION, Character.DASH_PUNCTUATION, Character.START_PUNCTUATION, Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION, Character.FINAL_QUOTE_PUNCTUATION, Character.OTHER_PUNCTUATION)
    private fun bare(c: Char) = c.isWhitespace() || Character.getType(c).toByte() in marks
    private fun titled(s: String) = if (s == s.uppercase()) s.lowercase().replace(Regex("""(?<![\p{L}\p{M}\d'’])\p{L}""")) { it.value.uppercase() } else s

    private fun parse(lines: List<ReceiptLine>, loose: Boolean): Pair<ReceiptRead, Boolean> {
        val items = mutableListOf<ReceiptItem>(); val charges = mutableListOf<ReceiptItem>()
        var total: Double? = null; var subtotal: Double? = null; var currency = ""; var cents = false; var net: Double? = null
        /** A dish whose price is on the next line, by itself: "Flat iron steak", then "2 x 215.00  430.00". */
        var waiting = ""
        /** Dishes with a bare number behind them: a column of how many, when most lines have one. */
        val behind = HashMap<Int, Pair<String, Int>>()
        for (raw in lines) {
            val line = raw.text.trim(); val priced = priceRe.find(line)
            if (priced != null) cents = true
            val m = priced ?: wholeRe.find(line) ?: (if (loose) looseRe.find(line) else null) 
            if (m == null) { waiting = if (line.count { it.isLetter() } > 2 && words(line.lowercase()).none { it in skipWords }) line else ""; continue }
            val above = waiting; waiting = ""; val faint = raw.confidence < sureEnough
            val part = { i: Int -> m(i) }; val sym = part(1).ifEmpty { part(3) }
            // "Rs" is rupees in four countries: the spot's own country says which.
            if (sym.isNotEmpty()) currency = if (sym.startsWith("Rs")) "" else if (sym == "円" || sym == "元") "¥" else if (sym == "đ") "₫" else dollars[sym] ?: sym
            val amount = Money.number(part(2)) ?: 0.0; val before = line.substring(0, m.range.first)
            val label = before.trim(::bare); val lower = label.lowercase(); val spoken = words(lower)
            val tax = isTax(lower); val sum = isTotal(lower); val food = items.sumOf { it.price }
            if (tax && includedWords.any { it in lower }) {
                // "Total incl. GST 124.70" is the total. "Total includes GST 9.17" and "Incl. VAT" are tax already inside the prices.
                if (sum && food > 0 && amount > food * 0.75) total = amount
                continue
            }
            if (listOf("subtotal", "sub total", "sub-total", "小計", "suma częściowa").any { it in lower }) { subtotal = amount; continue }
            // "Total excl. VAT 474.11", often under the total: not what was paid.
            if (sum && spoken.any { it in setOf("excl", "excluding", "exclusive", "before", "without") }) { if (subtotal == null) subtotal = amount; continue }
            if (sum) {
                // "Total GST 9.17" under the total isn't what was paid. The last total wins (it's usually the grand total).
                if (!(tax && (total != null || amount < food * 0.5))) total = amount
                continue
            }
            // "-20.00", "(20.00)" and "20.00-" come off. "Service - 12.00" doesn't: that dash only sits between them.
            val figure = line.substring(0, (m.groups[1] ?: m.groups[2]!!).range.first); val last = figure.lastOrNull()
            val lone = figure.dropLast(1).lastOrNull()?.let { !it.isLetterOrDigit() } ?: true
            val off = (last == '-' && lone) || last == '\u2212' || (last == '(' && part(4) == ")") || part(4) == "-"
            // "VAT on 474.11: AED 23.71 = 497.82" and "A 5% 474.11 23.71 497.82": what was taxed, the tax, and the two together.
            val sums = figures(before) + amount; val three = if (sums.size > 2) sums.takeLast(3) else emptyList()
            val table = three.size == 3 && minOf(three[0], three[1]) > 0 && abs(three[0] + three[1] - three[2]) < 0.025
            if ((table && (isCharge(lower) || '%' in line)) || (tax && sums.size > 1)) {
                val its = if (table) minOf(three[0], three[1]) else sums.min()
                net = maxOf(net ?: 0.0, if (table) maxOf(three[0], three[1]) else sums.max() - (if (tax && sums.max() == amount && " on " !in before.lowercase()) its else 0.0))
                if (its > 0) charges.add(ReceiptItem(chargeName(before), its, faint)); continue
            }
            if (isCharge(lower) || off) {
                val negative = off || listOf("discount", "promo", "descuento", "desconto", "rabat").any { it in lower }
                // Keep the rate ("GST 9%"), so only trim spaces and separators.
                val printed = before.trim { it.isWhitespace() || it in "-\u2212:(" }
                charges.add(ReceiptItem(if (printed.isEmpty()) L("Charge") else titled(printed), if (negative) -amount else amount, raw.confidence < sureEnough)); continue
            }
            // "2 x 215.00" under or over the dish's own line.
            val own = timesRe.find(before); val many = own?.let { it(1).toIntOrNull() } ?: 0
            if (own != null && many > 0) {
                val one = Money.number(own(2)) ?: amount; val whole = if (own(2).isEmpty()) amount * many else amount; val was = items.lastOrNull()
                if (was != null && abs(was.price - one * many) < 0.02) { if (was.qty == 1) items[items.size - 1] = was.copy(qty = minOf(many, 50)) }
                else if (above.isNotEmpty()) items.add(ReceiptItem(titled(above), whole, faint, qty = minOf(many, 50)))
                continue
            }
            if (spoken.any { it in skipWords } || (loose && spoken.any { it in looseWords }) || label.length < (if (label.all { it.code > 0x2E7F || it == ' ' }) 2 else 3)) continue
            // "2 flat iron steak  215.00  430.00": the price of one, before the price of both.
            var name = label; var one: Double? = null
            val g = eachRe.find(name); val u = g?.let { Money.number(it(2)) }
            if (g != null && u != null) { name = g(1) + " x " + g(3); one = u }
            else amountRe.find(label)?.takeIf { it.range.first > 2 }?.let { a -> val cut = label.substring(0, a.range.first); if (letter.containsMatchIn(cut)) { name = cut.replace(endCurrency, ""); one = figures(label).lastOrNull() } }
            fun makes(n: Int) = one?.let { abs(it * n - amount) < 0.02 } ?: false
            var qty = 1; var bare = false
            val front = frontRe.find(name); val back = if (front == null) behindRe.find(name) else null
            if (front != null) { val n = front(1).toInt(); if (!(front(2).isEmpty() && !makes(n) && namedRe.containsMatchIn(front(3)))) { name = front(3); if (n > 1) qty = n } }
            else if (back != null) { val n = back(4).toInt()
                if (makes(n) || back(3).isNotEmpty() || back(5).isNotEmpty()) { name = back(1); if (n > 0) qty = n } else if (back(2).length > 1) { bare = true; behind[items.size] = back(1) to n } }
            one?.takeIf { qty == 1 && !bare && it > 0 }?.let { o -> val n = (amount / o).swRounded(); if (n in 2.0..20.0 && abs(n * o - amount) < 0.02) qty = n.toInt() }
            name = name.trim()
            if (letter.containsMatchIn(name)) items.add(ReceiptItem(titled(name), amount, faint, qty = minOf(qty, 50))) else behind.remove(items.size)
        }
        // "Garlic Naan  3  270.00", when that's how the bill is laid out: one "Cuvée  12" alone is a name.
        if (behind.size * 2 > items.size && (behind.size > 1 || items.size == 1)) for ((i, b) in behind) items[i] = items[i].copy(name = titled(b.first), qty = b.second.coerceIn(1, 50))
        return ReceiptRead(items.take(40), total, currency, subtotal, charges.take(10), net) to cents
    }

    fun plain(v: Double): String = String.format(Locale.US, "%.2f", v)
}
