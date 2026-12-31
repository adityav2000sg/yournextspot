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
data class ReceiptItem(val name: String, val price: Double, val unsure: Boolean = false, val id: String = UUID.randomUUID().toString())

data class ReceiptRead(
    val items: List<ReceiptItem> = emptyList(), val total: Double? = null, val currency: String = "", val subtotal: Double? = null,
    /** Service charge, GST, VAT, tips, discounts (negative) and rounding, each as printed. */
    val charges: List<ReceiptItem> = emptyList(),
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
class ReceiptResult(val items: List<String>, val yourCost: Double, val tableTotal: Double?, val currency: String)

object ReceiptReader {
    /** Below this the reader is guessing: the line shows as "Check this". */
    const val sureEnough = 0.5f

    class Piece(val top: Float, val bottom: Float, val x: Float, val text: String, val confidence: Float) { val y get() = (top + bottom) / 2; val h get() = bottom - top }
    /** Receipts put the name and price far apart on one line; stitch pieces at the same height back together. */
    fun rows(pieces: List<Piece>): List<ReceiptLine> {
        val rows = mutableListOf<MutableList<Piece>>()
        for (p in pieces.sortedBy { it.y }) {
            val first = rows.lastOrNull()?.first()
            if (first != null && abs(first.y - p.y) < maxOf(first.h, p.h) * 0.6f) rows.last().add(p) else rows.add(mutableListOf(p))
        }
        return rows.map { r -> ReceiptLine(r.sortedBy { it.x }.joinToString("  ") { it.text }, r.minOf { it.confidence }) }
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
    private val chargeWholeWords = setOf("svc", "vat", "tax", "tip", "tips", "promo", "coperto", "iva", "ptu", "mwst", "propina", "servicio", "serviço", "napiwek", "serwis")
    private fun isCharge(l: String) = chargeWords.any { it in l } || (words(l).any { it in chargeWholeWords } && "set" !in l)
    /** "Incl. GST 9.17": tax already inside the prices, so it isn't added again. */
    private val includedWords = listOf("incl", "included", "includes", "inclusive")
    /** "TOTAL" as other countries print it. Whole words, so "Consuma" isn't one. */
    private val totalWords = setOf("suma", "razem", "summe", "gesamt", "gesamtbetrag", "totale", "totaal", "toplam")
    private fun isTotal(l: String) = "total" in l || "amount due" in l || "do zapłaty" in l || "合計" in l || words(l) == setOf("grand") || words(l).any { it in totalWords }
    private val taxWords = setOf("vat", "tax", "iva", "ptu", "mwst")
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
    /** It comes to the total without the tax line: that says what's inside the prices, and adds nothing. */
    private fun settled(r: ReceiptRead): ReceiptRead {
        val untaxed = r.copy(charges = r.charges.filterNot { it.price > 0 && isTax(it.name.lowercase()) })
        return if (r.total != null && adds(untaxed, r.total)) untaxed else r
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
    private const val signs = "(?:S\\$|HK\\$|R\\$|A\\$|NZ\\$|C\\$|NT\\$|MX\\$|[£\\$€₹¥₩฿₱₫₺]|(?<![A-Za-z])(?:RM|Rs\\.?|Rp\\.?|Dhs?\\.?|zł|AED|INR|SGD|USD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF))"
    /** After it: the currency, a tax letter ("12.50 A"), and a minus or a bracket that takes it off the bill. */
    private const val tail = "\\s{0,2}(?:([£€₹円元đ₫]|zł|(?:AED|INR|SGD|USD|GBP|EUR|JPY|PLN|MYR|HKD|THB|IDR|QAR|SAR|CHF|VND|KRW|COP|CLP|Dhs?)\\b\\.?)|(?!AM|PM)[A-Z*]{1,2}(?![A-Za-z]))?\\s{0,2}(/-|-|\\))?\\s*$"
    private val priceRe = Regex("($signs)?\\s{0,3}(?<![\\d.,])(\\d{1,3}(?:,\\d{2,3})+\\.\\d{2}|\\d{1,3}(?:\\.\\d{3})+,\\d{2}|\\d{1,6}[.,]\\d{2})$tail")
    private val wholeRe = Regex("($signs)\\s{0,3}(\\d{1,3}(?:,\\d{2,3})+|\\d{1,6})$tail")
    private val looseRe = Regex("($signs)?\\s{0,3}(?<![\\d.,:/#-])(\\d{1,3}(?:,\\d{2,3})+|\\d{2,6})$tail")
    private val count = Regex("""^\d+\s*[xX@]?\s+""")
    private val letter = Regex("""\p{L}""")
    private val marks = setOf(Character.CONNECTOR_PUNCTUATION, Character.DASH_PUNCTUATION, Character.START_PUNCTUATION, Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION, Character.FINAL_QUOTE_PUNCTUATION, Character.OTHER_PUNCTUATION)
    private fun bare(c: Char) = c.isWhitespace() || Character.getType(c).toByte() in marks
    private fun titled(s: String) = if (s == s.uppercase()) s.lowercase().replace(Regex("""(?<![\p{L}\p{M}\d'’])\p{L}""")) { it.value.uppercase() } else s

    private fun parse(lines: List<ReceiptLine>, loose: Boolean): Pair<ReceiptRead, Boolean> {
        val items = mutableListOf<ReceiptItem>(); val charges = mutableListOf<ReceiptItem>()
        var total: Double? = null; var subtotal: Double? = null; var currency = ""; var cents = false
        for (raw in lines) {
            val line = raw.text.trim(); val priced = priceRe.find(line)
            if (priced != null) cents = true
            val m = priced ?: wholeRe.find(line) ?: (if (loose) looseRe.find(line) else null) ?: continue
            val part = { i: Int -> m.groups[i]?.value ?: "" }; val sym = part(1).ifEmpty { part(3) }
            // "Rs" is rupees in four countries: the spot's own country says which.
            if (sym.isNotEmpty()) currency = if (sym.startsWith("Rs")) "" else if (sym == "円" || sym == "元") "¥" else if (sym == "đ") "₫" else sym
            val amount = Money.number(part(2)) ?: 0.0; val before = line.substring(0, m.range.first)
            val label = before.trim(::bare); val lower = label.lowercase(); val spoken = words(lower)
            val tax = isTax(lower); val sum = isTotal(lower); val food = items.sumOf { it.price }
            if (tax && includedWords.any { it in lower }) {
                // "Total incl. GST 124.70" is the total. "Total includes GST 9.17" and "Incl. VAT" are tax already inside the prices.
                if (sum && food > 0 && amount > food * 0.75) total = amount
                continue
            }
            if (listOf("subtotal", "sub total", "sub-total", "小計", "suma częściowa").any { it in lower }) { subtotal = amount; continue }
            if (sum) {
                // "Total GST 9.17" under the total isn't what was paid. The last total wins (it's usually the grand total).
                if (!(tax && (total != null || amount < food * 0.5))) total = amount
                continue
            }
            // "-20.00", "(20.00)" and "20.00-" come off. "Service - 12.00" doesn't: that dash only sits between them.
            val figure = line.substring(0, (m.groups[1] ?: m.groups[2]!!).range.first); val last = figure.lastOrNull()
            val lone = figure.dropLast(1).lastOrNull()?.let { !it.isLetterOrDigit() } ?: true
            val off = (last == '-' && lone) || last == '\u2212' || (last == '(' && part(4) == ")") || part(4) == "-"
            if (isCharge(lower) || off) {
                val negative = off || listOf("discount", "promo", "descuento", "desconto", "rabat").any { it in lower }
                // Keep the rate ("GST 9%"), so only trim spaces and separators.
                val printed = before.trim { it.isWhitespace() || it in "-\u2212:(" }
                charges.add(ReceiptItem(if (printed.isEmpty()) L("Charge") else titled(printed), if (negative) -amount else amount, raw.confidence < sureEnough)); continue
            }
            if (spoken.any { it in skipWords } || (loose && spoken.any { it in looseWords }) || label.length < (if (label.all { it.code > 0x2E7F || it == ' ' }) 2 else 3)) continue
            val name = count.replace(label, "").trim()
            if (letter.containsMatchIn(name)) items.add(ReceiptItem(titled(name), amount, raw.confidence < sureEnough))
        }
        return ReceiptRead(items.take(40), total, currency, subtotal, charges.take(10)) to cents
    }

    fun plain(v: Double): String = String.format(Locale.US, "%.2f", v)
}
