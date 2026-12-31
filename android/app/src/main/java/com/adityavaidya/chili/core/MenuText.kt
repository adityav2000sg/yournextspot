package com.adityavaidya.chili.core

import kotlinx.serialization.Serializable
import java.text.Normalizer
import kotlin.math.abs
import kotlin.math.sqrt

/*
 * MenuText.swift: reading a menu out of words.
 *
 * A photo of a spot's menu turned into dishes and prices. Rules only: no AI, no server, nothing guessed. If it can't be read
 * cleanly there's no list at all: half a menu, or a wrong price, is worse than none. Only names and prices are kept.
 * (The iPhone's web-page reading, MenuHTML and MenuLinks, is switched off there since 30 December 2026, so it isn't here.)
 */

@Serializable
data class MenuDish(val name: String, val price: Double? = null, /** It comes in more than one size or price; `price` is the first one written. */ val more: Boolean? = null)

@Serializable
data class MenuGroup(/** Empty when the menu doesn't name its sections. */ val title: String, val dishes: List<MenuDish>)

/** What was read, and the currency it said (null: it never did). */
@Serializable
data class MenuText(val groups: List<MenuGroup>, val currency: String? = null) {
    val dishes: List<MenuDish> get() = groups.flatMap { it.dishes }
}

// Money

object MenuMoney {
    /** What a menu writes, and the currencies it can mean. */
    val marks: List<Pair<String, List<String>>> = listOf(
        "S$" to listOf("SGD"), "SG$" to listOf("SGD"), "US$" to listOf("USD"), "HK$" to listOf("HKD"), "A$" to listOf("AUD"), "AU$" to listOf("AUD"), "NZ$" to listOf("NZD"), "C$" to listOf("CAD"), "CA$" to listOf("CAD"),
        "NT$" to listOf("TWD"), "R$" to listOf("BRL"), "MX$" to listOf("MXN"), "Dhs." to listOf("AED"), "Dhs" to listOf("AED"), "Dh" to listOf("AED", "MAD"), "د.إ" to listOf("AED"), "درهم" to listOf("AED", "MAD"), "\u20C3" to listOf("AED"),
        "ر.س" to listOf("SAR"), "ريال" to listOf("SAR", "QAR", "OMR"), "\u20C1" to listOf("SAR"), "SR" to listOf("SAR"), "QR" to listOf("QAR"), "KD" to listOf("KWD"), "BD" to listOf("BHD"),
        "฿" to listOf("THB"), "บาท" to listOf("THB"), "Baht" to listOf("THB"), "RM" to listOf("MYR"), "Rp." to listOf("IDR"), "Rp" to listOf("IDR"), "₫" to listOf("VND"), "đ" to listOf("VND"), "₱" to listOf("PHP"), "₩" to listOf("KRW"), "원" to listOf("KRW"),
        "¥" to listOf("JPY", "CNY"), "￥" to listOf("JPY", "CNY"), "円" to listOf("JPY"), "元" to listOf("CNY", "TWD"), "₹" to listOf("INR"), "Rs." to listOf("INR", "PKR", "LKR", "NPR", "MUR"), "Rs" to listOf("INR", "PKR", "LKR", "NPR", "MUR"),
        "€" to listOf("EUR"), "£" to listOf("GBP"), "zł" to listOf("PLN"), "Kč" to listOf("CZK"), "Ft" to listOf("HUF"), "₺" to listOf("TRY"), "TL" to listOf("TRY"), "₪" to listOf("ILS"), "₽" to listOf("RUB"), "₴" to listOf("UAH"), "kr." to listOf("DKK", "SEK", "NOK", "ISK"), "kr" to listOf("SEK", "NOK", "DKK", "ISK"),
        "Fr." to listOf("CHF"), "$" to listOf("USD", "SGD", "AUD", "CAD", "NZD", "HKD", "TWD", "MXN", "CLP", "COP", "ARS", "JMD", "FJD"),
    )
    private val codes = listOf("AED", "SGD", "USD", "GBP", "EUR", "INR", "JPY", "CNY", "HKD", "AUD", "NZD", "CAD", "MYR", "KRW", "THB", "PHP", "VND", "IDR", "TWD", "CHF", "TRY", "ILS", "BRL", "MXN", "ZAR",
        "PLN", "SEK", "NOK", "DKK", "CZK", "HUF", "RON", "SAR", "QAR", "KWD", "BHD", "OMR", "EGP", "MAD", "JOD", "LKR", "PKR", "NPR", "BDT", "KES", "NGN", "GEL", "UAH", "RUB", "CLP", "COP", "PEN", "ARS", "THB.")
    private fun asciiLetter(c: Char) = c in 'a'..'z' || c in 'A'..'Z'
    /** Every way to write money, longest first, for a pattern. */
    val pattern: String = (marks.map { it.first } + codes).sortedByDescending { it.length }.joinToString("|") { m ->
        // Letters need an edge ("Rs" isn't in "Burgers"), but they may touch the number: "AED45".
        (if (asciiLetter(m.first())) "(?<![A-Za-z])" else "") + Regex.escape(m) + (if (asciiLetter(m.last())) "(?![A-Za-z])" else "")
    }

    fun meanings(mark: String): List<String> {
        val m = mark.trim()
        marks.firstOrNull { it.first.equals(m, ignoreCase = true) }?.let { return it.second }
        val up = m.uppercase().trim('.')
        return if (up in codes) listOf(up) else emptyList()
    }

    private val threes = setOf("KWD", "BHD", "OMR", "JOD", "TND")
    /** "45", "12.50", "12,50", "1,250", "45.000" (rupiah) and "45k". Three digits after a dot or comma are thousands, except in dinars. */
    fun number(raw: String, currency: String): Double? {
        var t = raw.trim().lowercase(); var times = 1.0
        if (t.endsWith("k")) { t = t.dropLast(1); times = 1000.0 }
        val last = t.indexOfLast { it == '.' || it == ',' }
        if (last < 0) return t.toDoubleOrNull()?.times(times)
        val after = t.length - last - 1
        val whole = t.substring(0, last).filter { it.isDigit() }; val rest = t.substring(last + 1)
        if (after == 3 && (currency !in threes || whole.length > 2)) return (whole + rest).toDoubleOrNull()?.times(times)
        return "$whole.$rest".toDoubleOrNull()?.times(times)
    }

    /** What a dish can cost somewhere, so a phone number or a year is never a price. */
    fun sane(v: Double, code: String): Boolean = when (code) {
        "IDR", "VND" -> v in 1_000.0..20_000_000.0
        "KRW", "CLP", "COP", "PYG", "HUF", "ISK" -> v in 100.0..2_000_000.0
        "JPY" -> v in 50.0..200_000.0
        "KWD", "BHD", "OMR", "JOD" -> v in 0.1..500.0
        "INR", "THB", "PHP", "TWD", "LKR", "PKR", "NPR", "BDT", "EGP", "NGN", "KES", "RUB", "CZK", "TRY", "ARS", "UAH", "MXN" -> v in 5.0..60_000.0
        else -> v in 0.5..5_000.0
    }
    /** The middle price of a real menu isn't this high: the numbers are cents, or they're not prices. */
    fun tooDear(middle: Double, code: String) = code in listOf("USD", "GBP", "EUR", "AED", "SGD", "AUD", "CAD", "NZD", "CHF", "SAR", "QAR") && middle > 400
}

// Lines

/** One line of a page: its words, and what they looked like. */
data class MenuLine(
    val text: String,
    /** Marked as a heading by the page, or set clearly larger than the words around it. */
    val heading: Boolean = false,
    /** The kind of box it sat in: lines that play the same part share one. */
    val style: String = "",
)

object MenuReading {
    private const val AMOUNT = """\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?|\d{1,7}(?:[.,]\d{1,3})?"""
    private val ONE = "(?:(${MenuMoney.pattern})\\s{0,3}($AMOUNT)k?|($AMOUNT)k?\\s{0,3}(${MenuMoney.pattern})?)(?:\\s?/-)?"
    /** What may stand between two sizes' prices: "12 / 18", "S 12 L 18", "Glass 45 | Bottle 210". */
    private const val SIZE = """(?:small|medium|large|regular|glass|bottle|btl|single|double|half|full|hot|iced|cold|s|m|l|r|gls|\d{2,3}\s?ml|\d{1,2}\s?oz)"""
    /** A comma between two prices has a space after it, or it's part of a number; and nothing on a menu has more than six prices. */
    private const val BETWEEN = "(?:\\s*[/|·•–—]\\s*|\\s+-\\s+|\\s*,\\s+|\\s+)"
    private val onlyRe = Regex("^(?:from\\s+|$SIZE\\s*:?\\s*)?$ONE($BETWEEN(?:$SIZE\\s*:?\\s*)?$ONE){0,5}$", RegexOption.IGNORE_CASE)
    private val firstRe = Regex(ONE, RegexOption.IGNORE_CASE)
    /** A price at the end of a line that starts with words. */
    private val endRe = Regex("^(.*?\\p{L}.*?)([\\s.…·_:|–—-]+)(?:$SIZE\\s*:?\\s*)?$ONE($BETWEEN(?:$SIZE\\s*:?\\s*)?$ONE){0,5}$", RegexOption.IGNORE_CASE)
    private val sizedRe = Regex("""\d{1,4}\s?(?:ml|cl|oz|g|gr|kg|cm|pcs?|pieces?|pax|persons?|people|servings?)\b""", RegexOption.IGNORE_CASE)
    private val centsRe = Regex("""\d[.,]\d{2}\b""")

    data class Price(val value: Double, val mark: String?, val more: Boolean)

    private fun prices(s: String, currency: String): Price? {
        // "250ml 18" and "8oz 4.50": the size isn't the price.
        val sized = s.replace(sizedRe, "")
        if (sized != s) return prices(sized, currency)
        val found = firstRe.findAll(s).mapNotNull { m ->
            val n = m.groups[2]?.value ?: m.groups[3]?.value ?: return@mapNotNull null
            val k = if (m.value.lowercase().contains(n + "k")) "k" else ""
            MenuMoney.number(n + k, currency)?.let { it to (m.groups[1]?.value ?: m.groups[4]?.value) }
        }.toList()
        val first = found.firstOrNull { it.second != null } ?: found.firstOrNull() ?: return null
        if (!MenuMoney.sane(first.first, currency)) return null
        return Price(first.first, found.firstNotNullOfOrNull { it.second }, found.size > 1 && found.any { it.first != first.first })
    }

    /** A line that is nothing but its price. */
    fun onlyPrice(line: String, currency: String): Price? {
        if (line.length > 60 || line.none { it.isDigit() }) return null
        val s = line.replace("/-", "").trim { it in " \t.…·_:|–—-()*" }
        if (s.length > 40 || !onlyRe.containsMatchIn(s)) return null
        // 2026 on its own is a year.
        s.toIntOrNull()?.let { if (it in 1900..2099 && currency !in listOf("JPY", "KRW", "IDR", "VND")) return null }
        return prices(s, currency)
    }

    data class End(val name: String, val price: Price, val plain: Boolean)
    /** "Flat white ..... 26": the words, and the price at the end. */
    fun endPrice(raw: String, currency: String): End? {
        // The dots that lead to the price say nothing by how many there are, and a long run of them is slow to read.
        val line = raw.replace(Regex("""(?:[.…·_]\s?){4,}"""), "... ")
        if (line.length > 160 || line.none { it.isDigit() }) return null
        val m = endRe.find(line) ?: return null
        val a = m.groups[1] ?: return null; val gap = m.groups[2] ?: return null
        var tail = line.substring(gap.range.last + 1); var name = a.value
        // "Tomato salad9.50": the photo's reader left no space, and the point split the price in two.
        if ((gap.value == "." || gap.value == ",") && name.lastOrNull()?.isDigit() == true) {
            val whole = name.reversed().takeWhile { it.isDigit() }.reversed()
            name = name.dropLast(whole.length); tail = whole + gap.value + tail
        }
        val p = prices(tail, currency) ?: return null
        // Without a currency, cents or a gap, "Table for 2" and "Route 66" look the same as a dish.
        val plain = p.mark == null && !centsRe.containsMatchIn(tail) && gap.value.trim().isEmpty() && gap.value.length < 2
        return End(name, p, plain)
    }

    // Names

    private val notDishes = listOf("subtotal", "total", "delivery", "minimum order", "service charge", "vat", "tax", "phone", "tel:", "call us", "open daily", "opening hours", "copyright", "©", "all rights",
        "add to cart", "add to bag", "add to basket", "quantity", "qty", "sort by", "filter by", "price", "regular price", "sale price", "unit price", "checkout", "your cart", "gift card", "voucher",
        "reservation", "book a table", "per person", "deposit", "newsletter", "subscribe", "cookie", "followers", "calories", "kcal", "allerg", "po box", "p.o. box", "http", "www.", "@")

    private val cleaners = listOf(
        Regex("""[.…·_]{2,}.*$""") to "",
        Regex("""\s*\((?:[A-Za-z]{1,3}|\d{1,2})(?:\s*[,/|&·]\s*(?:[A-Za-z]{1,3}|\d{1,2}))*\)""") to "",
        Regex("""^\s*\d{1,3}\s*[.)]\s+""") to "",
        Regex("""^\s*[A-Z]?\d{1,3}\s{2,}""") to "",
        Regex("""(?i)\s*(?:add to (?:cart|bag|order)|sold out|quick view|new!?|bestseller|best seller|must try)\s*$""") to "",
        Regex("""\s+""") to " ",
    )
    private const val TRIMMED = " \t.…·•_:|–—-+*,;/✦★☆◆●○▪️"

    /** A dish's name without what menus hang on it: dots to the price, "(V)", "Add +", a number in front. */
    fun clean(raw: String): String {
        var s = raw.replace('\u00A0', ' ')
        for ((p, r) in cleaners) s = s.replace(p, r)
        s = s.trim { it in TRIMMED }.removePrefix("🌶").removeSuffix("🌶").removePrefix("🌱").removeSuffix("🌱").trim { it in TRIMMED }
        // SHOUTED menus are read quietly: "FLAT WHITE" is "Flat White".
        if (s.length > 3 && s == s.uppercase() && s != s.lowercase()) s = quiet(s)
        return s
    }
    private val small = setOf("and", "with", "of", "the", "on", "in", "a", "de", "la", "le", "al", "di", "e", "y", "con", "du", "à", "or", "z", "i", "w")
    private fun quiet(s: String): String = s.lowercase().split(" ").mapIndexed { i, w ->
        if (i > 0 && w in small) return@mapIndexed w
        val f = w.indexOfFirst { it.isLetter() }
        if (f < 0) w else w.substring(0, f) + w.substring(f, f + 1).uppercase() + w.substring(f + 1)
    }.joinToString(" ")

    private val shortCode = Regex("""^[a-z]{1,2}\d{2}$""")
    private val addressEnd = Regex("""(?:^|[\s,])(?:street|floor|level|block|unit|building|table for|tables? of|gate|phase|route|since|page)$|\d.*\sroad$""")
    private val timesOrPhones = Regex("""\d{1,2}(?::\d{2})?\s?(?:am|pm)\b|\d{1,2}:\d{2}|\+\d{2,}|\d{3}[ -]\d{3,4}""")
    private val besideEnd = Regex("""\b(?:serves|for|from)$""")

    fun isName(s: String): Boolean {
        val l = s.lowercase(); val letters = s.count { it.isLetter() }
        val wide = s.any { it.code > 0x2E80 }
        if (s.length > 80 || !(letters >= (if (wide) 1 else 3) || shortCode.containsMatchIn(l)) || s.split(" ").filter { it.isNotEmpty() }.size > 12) return false
        val said = words(l)
        // Whole words for words, anywhere for phrases and signs.
        if (notDishes.any { n -> if (n.all { it.isLetter() }) said.any { it == n || (n.length > 5 && it.startsWith(n)) } else l.contains(n) }) return false
        // Days on their own ("Sunday roast" is a dish), and what's left of an address or "Table for 2" without its number.
        if (days.containsAll(said) || addressEnd.containsMatchIn(l)) return false
        // "Mon to Fri, 8am" and phone numbers.
        if (timesOrPhones.containsMatchIn(l)) return false
        // "From", "Per piece": what stands beside a price, never a dish.
        if (besides.containsAll(said) || besideEnd.containsMatchIn(l)) return false
        // Dates, and a price that got into the name.
        if (said.any { it in months } && said.size <= 6 && (said.any { w -> w.all { it.isDigit() } } || (months + days).containsAll(said))) return false
        if (markRe.containsMatchIn(s)) return false
        // "slices)": the end of a name whose start wasn't read.
        val shut = s.indexOf(')')
        if (shut >= 0 && !s.substring(0, shut).contains('(')) return false
        return !s.endsWith("?")
    }
    private val months = setOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec")
    private val besides = setOf("from", "to", "price", "prices", "per", "each", "only", "starting", "starts", "at", "piece", "pieces", "pc", "pcs", "pax", "person", "persons", "people", "serving", "servings", "g", "gr", "kg", "ml", "cl", "oz", "size",
        "small", "medium", "large", "regular", "the", "and", "or", "of", "a", "x")
    private val goodsWords = setOf("tote", "totes", "tshirt", "shirt", "shirts", "hoodie", "hoodies", "sweatshirt", "apron", "aprons", "tumbler", "tumblers", "keychain", "keychains", "keyring", "sticker", "stickers", "cookbook", "cookbooks", "notebook",
        "poster", "posters", "postcard", "postcards", "candle", "candles", "giftcard", "hamper", "hampers", "voucher", "vouchers", "merch", "merchandise", "socks", "umbrella", "aeropress", "chemex", "subscription")
    private val teeCap = Regex("""['"’”]\s*(?:tee|cap)s?$""", RegexOption.IGNORE_CASE)
    private val goodsEnd = Regex("""\b(?:book|books|mug|mugs|gift cards?|gift sets?|gift box(?:es)?|t shirts?|baseball cap|filter papers?|whole beans?|wholesale coffee|coffee beans?)$""")
    /** Things you'd carry home, not eat. One of them for sale and the page is a shop's, whatever else is on it. */
    fun isGoods(s: String): Boolean {
        if (words(s.lowercase()).any { it in goodsWords }) return true
        // "'Dine Hard' Tee". On its own it's German for tea.
        if (teeCap.containsMatchIn(s)) return true
        return goodsEnd.containsMatchIn(key(s))
    }
    private val days = setOf("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "wed", "thu", "fri", "sat", "sun", "to", "and", "daily", "weekdays", "weekends")
    private fun words(l: String): Set<String> = l.split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }.toSet()

    /** Whether these words tell you about the dish named just before them. */
    private fun describes(s: String, name: MenuLine): Boolean {
        if (name.heading && s.length <= 28) return false
        return s.length > 40 || s.endsWith(".") || s.firstOrNull()?.isLowerCase() == true || (s.contains(",") && !name.text.contains(","))
    }

    private fun isHeading(line: MenuLine): Boolean {
        val s = line.text
        if (s.length > 60 || !isTitle(s)) return false
        if (line.heading) return true
        return s.split(" ").filter { it.isNotEmpty() }.size <= 5 && !s.contains(",") && !s.endsWith(".") && s.firstOrNull()?.let { !it.isLowerCase() } == true
    }
    private val badges = Regex("""^(?:v|vg|vegan|vegetarian|gf|new|popular|spicy|n|d|g)$""")
    /** Words a section could be called. */
    private fun isTitle(s: String): Boolean {
        val l = s.lowercase()
        return !s.startsWith("(") && s.any { it.isLetter() } && listOf("cookie", "©", "http", "@", "copyright", "add to", "view", "click", "download", "back to").none { l.contains(it) } && !badges.containsMatchIn(l)
    }
    private fun isShop(title: String) = words(title.lowercase()).any { it in setOf("merch", "merchandise", "retail", "gift", "gifts", "equipment", "accessories", "subscription", "subscriptions", "apparel", "beans") }

    private sealed interface Kind { data object Words : Kind; data class Alone(val p: Price) : Kind; data class Dish(val name: String, val p: Price, val plain: Boolean) : Kind }
    private val countWord = Regex("""(?i)^(?:pcs?|pieces?|pax|persons?|people|servings?|gr?|kg|ml|cl|oz)\b""")

    /** `local` is the currency of the country the spot is in. Null: it isn't a menu, or it can't be read cleanly. */
    fun menu(input: List<MenuLine>, local: String, web: Boolean = false): MenuText? {
        var lines = input.map { it.copy(text = it.text.replace('\u00A0', ' ').trim()) }.filter { it.text.isNotEmpty() }
        // "Kushiyaki 2" and "PCS" in two boxes: how many you get, not what it costs.
        lines = lines.fold(mutableListOf()) { out, l ->
            val last = out.lastOrNull()
            if (last != null && last.text.lastOrNull()?.isDigit() == true && countWord.containsMatchIn(l.text)) out[out.size - 1] = last.copy(text = last.text + " " + l.text) else out.add(l)
            out
        }
        val code = currency(lines.map { it.text }, local) ?: return null

        var kinds: List<Kind> = lines.map { l ->
            onlyPrice(l.text, code.first)?.let { return@map Kind.Alone(it) }
            endPrice(l.text, code.first)?.let { return@map Kind.Dish(it.name, it.price, it.plain) }
            Kind.Words
        }
        // A bare number after words is a price only where that's how this menu is written: most of them, and at least six.
        val plain = kinds.count { it is Kind.Dish && it.plain }
        val marked = kinds.count { (it is Kind.Dish && !it.plain) || (it is Kind.Alone && it.p.mark != null) }
        if (plain < 6 || marked > plain) kinds = kinds.map { if (it is Kind.Dish && it.plain) Kind.Words else it }

        if (web) {
            val all = lines.indices.mapNotNull { i ->
                when (val k = kinds[i]) {
                    Kind.Words -> null
                    is Kind.Alone -> k.p.mark != null || centsRe.containsMatchIn(lines[i].text)
                    is Kind.Dish -> k.p.mark != null || centsRe.containsMatchIn(lines[i].text)
                }
            }
            if (all.count { it } * 10 < all.size * 7) return null
        }

        // Which look the names have. Between one price and the next come a heading, a name and a description, in any mix:
        // the look that turns up before the most prices is the name's.
        val buffers = mutableListOf<List<Int>>(); var run = mutableListOf<Int>()
        kinds.forEachIndexed { i, k ->
            when (k) { Kind.Words -> run.add(i); is Kind.Alone -> { buffers.add(run); run = mutableListOf() }; is Kind.Dish -> run = mutableListOf() }
        }
        // Different words each time, because a badge ("New") or a stock description repeats and names don't. On a tie the one
        // further from the price: a description sits between them.
        val seenSaid = HashMap<String, MutableSet<String>>(); val seenBack = HashMap<String, Int>()
        for (b in buffers) {
            val near = b.takeLast(6)
            near.forEachIndexed { k, i ->
                val s = lines[i].style
                val again = near.indexOfLast { lines[it].style == s }
                if (again != k) return@forEachIndexed
                seenSaid.getOrPut(s) { mutableSetOf() }.add(lines[i].text)
                seenBack[s] = (seenBack[s] ?: 0) + near.size - k
            }
        }
        val styled = lines.map { it.style }.toSet().size > 1
        // A look that's the page's own heading, and nearly as common as any: that's the name, and what follows it describes it.
        val headed = lines.filter { it.heading }.map { it.style }.toSet(); val most = seenSaid.values.maxOfOrNull { it.size } ?: 0
        val titled = seenSaid.keys.filter { it in headed && seenSaid[it]!!.size * 10 >= most * 7 }
        val pool = titled.ifEmpty { seenSaid.keys.toList() }
        val nameStyle: String? = if (!styled) null else pool.maxWithOrNull { a, b ->
            val sa = seenSaid[a]!!.size; val sb = seenSaid[b]!!.size
            if (sa != sb) sa.compareTo(sb) else if (seenBack[a] != seenBack[b]) (seenBack[a] ?: 0).compareTo(seenBack[b] ?: 0) else b.compareTo(a)
        }

        // Some pages write the price first. Read the usual way, every dish would get the next one's price.
        val firstNonWords = kinds.firstOrNull { it != Kind.Words }
        val firstBuffer = buffers.firstOrNull()
        if (firstNonWords is Kind.Alone && firstBuffer != null && buffers.size >= 3 && run.isNotEmpty()) {
            if (styled && nameStyle != null && firstBuffer.none { lines[it].style == nameStyle } && run.any { lines[it].style == nameStyle }) {
                val l = mutableListOf<MenuLine>(); val k = mutableListOf<Kind>(); var held: Pair<MenuLine, Kind>? = null
                for (i in lines.indices) {
                    if (kinds[i] is Kind.Alone) { held = lines[i] to kinds[i]; continue }
                    l.add(lines[i]); k.add(kinds[i])
                    val h = held
                    if (lines[i].style == nameStyle && h != null) { l.add(h.first); k.add(h.second); held = null }
                }
                lines = l; kinds = k
            } else if (!styled && firstBuffer.isEmpty()) return null
        }

        // The look of a line that follows a name or a price: descriptions, never headings.
        val follow = HashMap<String, Int>()
        if (styled) for (i in lines.indices.drop(1)) {
            if (kinds[i] == Kind.Words && (lines[i].text.length > 28 || lines[i].text.contains(","))) follow[lines[i].style] = (follow[lines[i].style] ?: 0) + 1
        }
        val describing = follow.maxByOrNull { it.value }?.key ?: "\u0000"
        val groups = mutableListOf<MutableList<MenuDish>>(); val titles = mutableListOf<String>(); val had = HashSet<String>()
        run = mutableListOf()
        var afterDish = false; var goods = false
        // How often each look turns up: a section's title is rarer than its dishes, a description isn't.
        val looks = lines.groupingBy { it.style }.eachCount(); val priced = kinds.count { it != Kind.Words }
        /** `before`: the lines between the last price and this dish. Names the section they start, if they do. */
        fun open(before: List<Int>) {
            fun fits(i: Int): Boolean {
                if (!isHeading(lines[i])) return false
                if (!styled) return lines[i].heading || !afterDish
                // Looks like a dish: only a heading if a dish comes straight after it, and the page gives neither a class.
                if (lines[i].style == nameStyle) return lines[i].heading && i == before.lastOrNull() && lines[i].style.endsWith(".")
                return lines[i].heading || (lines[i].style != describing && (looks[lines[i].style] ?: 0) * 2 <= priced)
            }
            val h = before.lastOrNull { lines[it].heading && fits(it) } ?: before.lastOrNull { fits(it) } ?: return
            titles.add(clean(lines[h].text)); groups.add(mutableListOf())
        }
        fun add(raw: String, p: Price) {
            val name = clean(raw); val key = fold(name)
            if (isGoods(name) && !isShop(titles.lastOrNull() ?: "")) goods = true
            // The same page is often written twice, once for phones: one dish, once.
            if (!isName(name)) return
            if (!had.add(key)) {
                // The same name at another price (a starter and a main): which one you had is anybody's guess.
                for (g in groups) for (d in g.indices) if (g[d].name.equals(name, ignoreCase = true) && g[d].price != p.value) g[d] = g[d].copy(more = true)
                return
            }
            if (groups.isEmpty()) { titles.add(""); groups.add(mutableListOf()) }
            groups.last().add(MenuDish(name, p.value, if (p.more) true else null))
        }
        kinds.forEachIndexed { i, k ->
            when (k) {
                Kind.Words -> run.add(i)
                is Kind.Dish -> { open(run); add(k.name, k.p); run = mutableListOf(); afterDish = true }
                is Kind.Alone -> {
                    val p = k.p
                    try {
                        // A second price straight after the first: another size, in a column of its own.
                        if (run.isEmpty() && groups.isNotEmpty() && groups.last().isNotEmpty() && i > 0 && kinds[i - 1] is Kind.Alone && groups.last().last().price != p.value) {
                            val g = groups.last(); g[g.size - 1] = g.last().copy(more = true)
                        }
                        if (run.isEmpty()) return@forEachIndexed
                        val near = run.takeLast(6)
                        val fair = near.filter { isName(clean(lines[it].text)) }
                        // One look for everything, or a description that looks like the name: step back over the longer words.
                        var c = fair.filter { lines[it].style == nameStyle }.toMutableList()
                        if (c.isEmpty()) c = fair.toMutableList()
                        while (c.size > 1 && describes(lines[c.last()].text, lines[c[c.size - 2]])) c.removeAt(c.size - 1)
                        val n = c.lastOrNull() ?: return@forEachIndexed
                        open(run.takeWhile { it < n })
                        // Two lines of the names' own look and one price: a long name on two lines, or a dish with no price before this one.
                        if (styled && n > 0 && (n - 1) in run && lines[n - 1].style == nameStyle && lines[n].style == nameStyle && lines[n - 1].style.contains(".") && !lines[n - 1].style.endsWith(".") && isName(clean(lines[n - 1].text))) return@forEachIndexed
                        add(lines[n].text, p)
                    } finally { run = mutableListOf(); afterDish = true }
                }
            }
        }
        if (goods) return null
        return tidy(MenuText(titles.zip(groups).map { MenuGroup(it.first, it.second.toList()) }, if (code.second) code.first else null), code.first)
    }

    private val markRe = Regex("(${MenuMoney.pattern})\\s{0,3}\\d|\\d(?:k|/-)?\\s{0,3}(${MenuMoney.pattern})(?![A-Za-z])", RegexOption.IGNORE_CASE)
    /** The currency the page writes, if it fits the country. Another country's prices aren't this spot's menu. */
    private fun currency(lines: List<String>, local: String): Pair<String, Boolean>? {
        var fits = 0; val others = HashMap<String, Int>()
        for (l in lines) {
            if (l.length > 300 || l.none { it.isDigit() }) continue
            val m = markRe.find(l) ?: continue
            val mark = m.groups[1]?.value ?: m.groups[2]?.value ?: continue
            val codes = MenuMoney.meanings(mark)
            if (local in codes) fits++ else codes.firstOrNull()?.let { others[it] = (others[it] ?: 0) + 1 }
        }
        others.maxByOrNull { it.value }?.let { o ->
            if (o.value > fits && o.value >= 3) {
                // A few countries price in dollars or euros beside their own money; anything else is another branch's page.
                return if (o.key in listOf("USD", "EUR") && local in listOf("KHR", "LBP", "MVR", "ZWL", "TRY", "GEL", "ARS", "EGP")) o.key to true else null
            }
        }
        if (local.isEmpty()) return "" to false
        // "All prices in AED" counts as saying so.
        val said = Regex("\\b${Regex.escape(local)}\\b", RegexOption.IGNORE_CASE)
        val told = lines.any { it.length < 200 && said.containsMatchIn(it) }
        return local to (fits > 0 || told)
    }

    /** Sections with something in them, and only if the whole reads like a menu. */
    fun tidy(m0: MenuText, local: String): MenuText? {
        // Beans under "Retail" are kept apart by the menu itself. A mug among the food means a shop's page.
        var groups = m0.groups.filter { it.dishes.isNotEmpty() && !isShop(it.title) }
        if (groups.any { g -> g.dishes.any { isGoods(it.name) } }) return null
        groups = groups.fold(mutableListOf()) { out, g ->
            val last = out.lastOrNull()
            if (last != null && last.title == g.title) out[out.size - 1] = last.copy(dishes = last.dishes + g.dishes) else out.add(g)
            out
        }
        val m = MenuText(groups, m0.currency)
        val all = m.dishes
        // Signs that it was read the wrong way round: a heading for every other dish, or names that are lists of what's in them.
        if (all.size >= 8 && m.groups.size * 2 > all.size) return null
        if (all.count { it.name.contains(",") } * 3 > all.size) return null
        val prices = all.mapNotNull { it.price }.sorted()
        if (all.size < 5 || all.size > 600 || prices.size * 2 < all.size) return null
        // Real menus have several prices, short names, and nothing absurd in the middle.
        if (prices.toSet().size < minOf(3, prices.size) || MenuMoney.tooDear(prices[prices.size / 2], local) || all.count { it.name.length <= 45 }.toDouble() / all.size <= 0.6) return null
        return m
    }

    /** Several parts of one menu (food, drinks, a PDF's pages) as one. A dish already there isn't added again. */
    fun join(parts: List<MenuText>): MenuText? {
        val first = parts.firstOrNull() ?: return null
        val groups = first.groups.map { it.title to it.dishes.toMutableList() }.toMutableList(); var currency = first.currency
        val had = first.dishes.map { key(it.name) }.toMutableSet()
        for (p in parts.drop(1)) {
            currency = currency ?: p.currency
            for (g in p.groups) {
                for (d in g.dishes) if (key(d.name) in had) {
                    for ((_, ds) in groups) for (j in ds.indices) if (key(ds[j].name) == key(d.name) && d.price != null && ds[j].price != d.price) ds[j] = ds[j].copy(more = true)
                }
                val fresh = g.dishes.filter { had.add(key(it.name)) }
                if (fresh.isNotEmpty()) groups.add(g.title to fresh.toMutableList())
            }
        }
        return MenuText(groups.map { MenuGroup(it.first, it.second) }, currency)
    }

    // Your dishes on it

    private fun fold(s: String) = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{M}+"), "").lowercase()
    fun key(s: String): String = fold(s).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }.joinToString(" ")
    private val little = setOf("the", "a", "of", "with", "and", "de", "al")
    private fun stems(s: String) = key(s).split(" ").filter { it.isNotEmpty() }.map { w -> if (w.length > 3 && w.endsWith("s") && !w.endsWith("ss")) w.dropLast(1) else w }.filter { it !in little }
    /** Whether what somebody typed is this dish: every word they wrote must be in the name, or every word of the name in what they wrote. */
    fun same(typed: String, name: String): Boolean {
        val a = stems(typed).toSet(); val b = stems(name).toSet()
        if (a.isEmpty() || b.isEmpty()) return false
        if (a == b) return true
        val (few, many) = if (a.size < b.size) a to b else b to a
        return few.size >= 2 && many.containsAll(few) && many.size - few.size <= 2
    }
    /** The words of a name, whatever their order, number or little words: everything we say about a dish goes by this. */
    fun exact(s: String): String {
        val w = stems(s)
        return if (w.isEmpty()) key(s) else w.sorted().joinToString(" ")
    }
}

/** A menu made ready to look things up in, once: a long one is asked about on every letter you type. */
class MenuIndex(dishes: List<MenuDish>) {
    private val byName = HashMap<String, MenuDish>(); private val twice = HashSet<String>(); private val keys = HashMap<String, String>()
    init {
        for (d in dishes) {
            keys[d.name] = MenuReading.key(d.name)
            val e = MenuReading.exact(d.name)
            if (e.isEmpty()) continue
            val had = byName[e]
            if (had != null) { if (had != d) twice.add(e) } else byName[e] = d
        }
    }
    /** The dish of that name. Two that read the same at different prices: neither, so no price is ever a guess. */
    fun find(typed: String): MenuDish? { val e = MenuReading.exact(typed); return if (e in twice) null else byName[e] }
    /** `q` is a `MenuReading.key`. */
    fun matches(d: MenuDish, q: String) = q.isEmpty() || (keys[d.name] ?: MenuReading.key(d.name)).contains(q)
}

/** A piece of text and where it sits, from the top left, measured in page widths. */
data class MenuPiece(val text: String, val x: Double, val y: Double, val w: Double, val h: Double)

/** A 2D point, in widths of the photo, down from the top. */
data class V2(val x: Double, val y: Double) {
    operator fun plus(o: V2) = V2(x + o.x, y + o.y); operator fun minus(o: V2) = V2(x - o.x, y - o.y)
    operator fun times(k: Double) = V2(x * k, y * k); operator fun div(k: Double) = V2(x / k, y / k)
    val length get() = sqrt(x * x + y * y)
    fun dot(o: V2) = x * o.x + y * o.y
}

/** Words where a photo has them: their four corners. A menu in a hand is never quite straight. */
data class MenuBox(val text: String, val topLeft: V2, val topRight: V2, val bottomRight: V2, val bottomLeft: V2) {
    internal val along get() = (topRight - topLeft + bottomRight - bottomLeft) / 2.0
    internal val centre get() = (topLeft + topRight + bottomRight + bottomLeft) / 4.0
}

object MenuLayout {
    /** Turns the page upright and flattens what the angle of the photo did to it, so a price is level with its own dish. */
    fun straight(boxes: List<MenuBox>): List<MenuPiece> {
        // Which way the words run: longer ones say it best. A logo or a stamp at its own angle doesn't count the second time.
        var way = boxes.fold(V2(0.0, 0.0)) { s, b -> s + b.along * b.along.length }
        repeat(2) {
            if (way.length > 0) {
                val unit = way / way.length
                way = boxes.filter { it.along.dot(unit) > 0.85 * it.along.length }.fold(V2(0.0, 0.0)) { s, b -> s + b.along * b.along.length }
            }
        }
        val u = if (way.length > 0) way / way.length else V2(1.0, 0.0)
        fun turned(p: V2) = V2(p.x * u.x + p.y * u.y, p.y * u.x - p.x * u.y)
        data class Turned(val text: String, val c: V2, val w: Double, val h: Double, val slope: Double)
        val all = boxes.map { b ->
            val a = turned(b.along); val down = (b.bottomLeft - b.topLeft + b.bottomRight - b.topRight) / 2.0
            Turned(b.text, turned(b.centre), b.along.length, down.length, if (a.x > 0) a.y / a.x else 9.0)
        }
        // Seen from an angle, the lines fan out: how steep they are changes across and down the page.
        val good = all.filter { it.w > it.h * 3 && abs(it.slope) < 0.35 }
        val mid = if (good.isEmpty()) V2(0.0, 0.0) else good.fold(V2(0.0, 0.0)) { s, g -> s + g.c } / good.size.toDouble()
        var fit = doubleArrayOf(0.0, 0.0, 0.0)
        if (good.size >= 6) {
            var trust = good.map { it.w * it.w }
            repeat(4) {
                val m = Array(3) { DoubleArray(4) }
                for ((g, t) in good.zip(trust)) {
                    val v = doubleArrayOf(1.0, g.c.x - mid.x, g.c.y - mid.y)
                    for (i in 0 until 3) { for (j in 0 until 3) m[i][j] += t * v[i] * v[j]; m[i][3] += t * v[i] * g.slope }
                }
                // A little weight against fanning, so a page with few words stays flat.
                val whole = trust.sum(); m[1][1] += whole * 0.002; m[2][2] += whole * 0.002
                for (i in 0 until 3) {
                    if (abs(m[i][i]) <= 1e-12) continue
                    for (k in 0 until 3) if (k != i) { val f = m[k][i] / m[i][i]; for (j in 0 until 4) m[k][j] -= f * m[i][j] }
                }
                fit = DoubleArray(3) { if (abs(m[it][it]) > 1e-12) m[it][3] / m[it][it] else 0.0 }
                trust = good.map { g ->
                    val off = abs(g.slope - fit[0] - fit[1] * (g.c.x - mid.x) - fit[2] * (g.c.y - mid.y))
                    g.w * g.w / (1 + (off / 0.02) * (off / 0.02))
                }
            }
        }
        return all.map { t ->
            // Follows its line back to the middle of the page, and takes the height it has there.
            val dx = t.c.x - mid.x
            var y = t.c.y
            repeat(4) { y = t.c.y - dx * (fit[0] + fit[1] * dx / 2 + fit[2] * ((y + t.c.y) / 2 - mid.y)) }
            MenuPiece(t.text, t.c.x - t.w / 2, y - t.h / 2, t.w, t.h)
        }
    }

    private data class Cell(var text: String, val x0: Double, var x1: Double, var words1: Double, val y: Double, val h: Double, var priced: Boolean = false)
    private class Column(var x0: Double, var x1: Double, val cells: MutableList<Cell>)

    /** Pieces into lines in the order you'd read them: each column top to bottom, a price beside its own dish. */
    fun lines(pieces: List<MenuPiece>, local: String): List<MenuLine> {
        if (pieces.isEmpty()) return emptyList()
        val heights = pieces.map { it.h }.sorted(); val usual = heights[heights.size / 2]
        // Rows first: a price belongs to the words just left of it, however wide the gap.
        val rows = mutableListOf<MutableList<MenuPiece>>()
        for (p in pieces.sortedBy { it.y }) {
            val i = rows.indices.reversed().take(3).firstOrNull { abs((rows[it][0].y + rows[it][0].h / 2) - (p.y + p.h / 2)) < minOf(rows[it][0].h, p.h) * 0.6 }
            if (i != null) rows[i].add(p) else rows.add(mutableListOf(p))
        }
        val cells = mutableListOf<Cell>()
        for (r in rows) {
            val row = mutableListOf<Cell>()
            for (p in r.sortedBy { it.x }) {
                val price = MenuReading.onlyPrice(p.text, local) != null
                val last = row.lastOrNull()
                if (last != null) {
                    val gap = p.x - last.x1
                    if (price && last.text.isNotEmpty() && (!last.priced || gap < usual * 4)) { last.text += "  " + p.text; last.x1 = p.x + p.w; last.priced = true; continue }
                    // One line the reader broke in two.
                    if (!last.priced && gap < usual * 1.5) { last.text += " " + p.text; last.x1 = p.x + p.w; last.words1 = p.x + p.w; last.priced = MenuReading.endPrice(p.text, local)?.let { !it.plain } ?: false; continue }
                }
                row.add(Cell(p.text, p.x, p.x + p.w, p.x + p.w, p.y, p.h, MenuReading.endPrice(p.text, local)?.let { !it.plain } ?: false))
            }
            cells += row
        }
        // Then columns: a cell joins the column it overlaps most. A title across the whole page starts a new band.
        val out = mutableListOf<MenuLine>(); val columns = mutableListOf<Column>()
        // "PANCAKES" over "bacon" and "salmon": capitals make a title where a priced dish comes next and isn't in capitals too.
        fun capitals(t: String) = t.count { it.isLetter() } > 3 && t == t.uppercase() && t != t.lowercase()
        val worded = cells.filter { c -> c.text.any { it.isLetter() } }; val shouted = worded.count { capitals(it.text) } * 3 < worded.size
        fun close() {
            for (c in columns.sortedBy { it.x0 }) c.cells.forEachIndexed { i, cell ->
                val over = shouted && capitals(cell.text) && i + 1 < c.cells.size && c.cells[i + 1].priced
                out.add(MenuLine(cell.text, heading = (cell.h > usual * 1.35 || over) && !cell.priced))
            }
            columns.clear()
        }
        for (c in cells.sortedBy { it.y }) {
            val over = columns.indices.map { i -> i to (minOf(columns[i].x1, c.x1) - maxOf(columns[i].x0, c.x0)) }.filter { it.second > 0 }
            if (over.size > 1 && c.h > usual * 1.2) close()
            val hit = over.maxByOrNull { it.second }
            if (hit != null && columns.isNotEmpty() && hit.first < columns.size) {
                // A price on its own, well below the words over it, is for something else on the page.
                val up = columns[hit.first].cells.lastOrNull()
                if (MenuReading.onlyPrice(c.text, local) != null && up != null && c.y + c.h / 2 - up.y - up.h / 2 > usual * 2.6) continue
                columns[hit.first].cells.add(c)
                // A column is as wide as its dishes, not its widest title.
                if (over.size == 1) { columns[hit.first].x0 = minOf(columns[hit.first].x0, c.x0); columns[hit.first].x1 = maxOf(columns[hit.first].x1, c.x1) }
            } else columns.add(Column(c.x0, c.x1, mutableListOf(c)))
        }
        close()
        return out
    }

    fun menu(pages: List<List<MenuPiece>>, local: String): MenuText? {
        val m = MenuReading.menu(pages.flatMap { lines(it, local) }, local) ?: return null
        // "$495" among prices like 4.75: the point didn't show in the photo. The dish stays, without a price.
        val cents = m.dishes.mapNotNull { it.price }.filter { it != Math.rint(it) }.sorted()
        if (cents.size >= 3 && cents.size * 3 >= m.dishes.size) {
            val middle = cents[cents.size / 2]
            return m.copy(groups = m.groups.map { g -> g.copy(dishes = g.dishes.map { d ->
                val v = d.price
                if (v != null && v == Math.rint(v) && v >= 100 && v > middle * 12 && v / 100 > middle / 5 && v / 100 < middle * 5) d.copy(price = null) else d
            }) })
        }
        return m
    }
}
