package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.map.ApplePlace
import java.text.Normalizer
import kotlin.math.abs
import kotlin.math.min

/**
 * Is this place on Apple Maps the one on the list? (ListedName.swift) A wrong place is worse than none, so sharing a word
 * isn't enough: with the city, the area, the kind of place and the food set aside, what's left has to be the same on both
 * sides. "Hachi" isn't "Ken Hachi", and "Ah Boy Koay Teow Th'ng" isn't "Ah Boy Fruit Rojak".
 */
object ListedName {
    /** `areas`: the city asked about, and the neighbourhood, city and country Apple files it under. */
    fun same(listed: String, found: String, areas: List<String> = emptyList()): Boolean {
        val a = words(cut(listed)); val b = words(cut(found))
        if (a.isEmpty() || b.isEmpty()) return false
        if (a.joinToString("") == b.joinToString("")) return true
        // Both name a dish, and not the same one: two places.
        val foodA = a.toSet() intersect food; val foodB = b.toSet() intersect food
        if (foodA.isNotEmpty() && foodB.isNotEmpty() && (foodA intersect foodB).isEmpty()) return false
        val near = areas.flatMap(::words)
        val x = core(a, near); val y = core(b, near)
        if (x.isEmpty() || y.isEmpty()) return false
        return close(x.joinToString(""), y.joinToString("")) || x.toSet() == y.toSet()
    }

    /** The one it is among Apple's first few answers, the plainest match first. Null when none of them is. */
    fun pick(items: List<ApplePlace>, name: String, city: String, near: Pair<Double, Double>? = null): ApplePlace? {
        // A place Apple hasn't filed counts, and so does a hotel: many a listed table is an inn's.
        val fit = items.filter { it.category.isEmpty() || it.category in served }.take(8).filter { m ->
            // Only this far: the same name in another city is another place.
            if (near != null && metres(near.first, near.second, m.lat, m.lng) > 40_000) return@filter false
            same(name, m.name, listOf(city, m.city, m.area, m.region, java.util.Locale("", m.country).getDisplayCountry(java.util.Locale.ENGLISH)).filter { it.isNotEmpty() })
        }
        val plain = words(name).joinToString("")
        return fit.firstOrNull { words(it.name).joinToString("") == plain } ?: fit.firstOrNull()
    }
    private val served = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Nightlife", "FoodMarket", "Hotel")

    /** "FZN by Björn Frantzén", "Ali Ocakbaşı (Karaköy)": the name is the part before. */
    private fun cut(s: String): String {
        var n = s
        for (sep in listOf(" by ", " (", " | ", " @ ")) { val i = n.indexOf(sep, ignoreCase = true); if (i > 0) n = n.substring(0, i) }
        return n
    }
    private val marks = Regex("\\p{Mn}+"); private val between = Regex("[^\\p{L}\\p{M}\\p{N}]+")
    fun words(s: String): List<String> {
        var n = marks.replace(Normalizer.normalize(s, Normalizer.Form.NFKD), "").lowercase(java.util.Locale.ENGLISH)
        // Letters of their own, which folding leaves alone.
        for ((from, to) in own) n = n.replace(from, to)
        return n.split(between).filter { it.isNotEmpty() }
    }
    private val own = listOf("ı" to "i", "ł" to "l", "ø" to "o", "đ" to "d", "ß" to "ss", "æ" to "ae", "œ" to "oe", "'" to "", "’" to "", "`" to "")
    /** What makes the name this place's own. A name that's all kind and area ("Bar Sathorn") keeps every word. */
    private fun core(w: List<String>, areas: List<String>): List<String> {
        val left = w.filter { x -> x !in kind && x !in food && areas.none { it == x || (x.length >= 5 && it.startsWith(x)) } }
        return left.ifEmpty { w }
    }
    /** The same, or one letter apart in a long name: "Miyamaso", "Miyamasou". */
    private fun close(a: String, b: String): Boolean {
        if (a == b) return true
        if (min(a.length, b.length) < 8 || abs(a.length - b.length) > 1) return false
        var i = 0
        while (i < min(a.length, b.length) && a[i] == b[i]) i += 1
        val restA = if (a.length >= b.length) a.drop(i + 1) else a.drop(i)
        val restB = if (b.length >= a.length) b.drop(i + 1) else b.drop(i)
        return restA == restB
    }

    /** 0…1: how much of the typed name the match covers (HistoryImport.similarity). */
    fun similarity(q: String, name: String): Double {
        fun w(s: String) = marks.replace(Normalizer.normalize(s, Normalizer.Form.NFD), "").lowercase().split(between).filter { it.length > 1 && it !in plain }.toSet()
        val a = w(q); val b = w(name)
        return if (a.isEmpty() || b.isEmpty()) 0.0 else (a intersect b).size.toDouble() / min(a.size, b.size)
    }
    private val plain = setOf("the", "and", "cafe", "bar", "restaurant")

    private val kind = setOf(
        "the", "and", "n", "restaurant", "restaurante", "ristorante", "restaurace", "restauracja", "restoran", "lokanta", "lokantasi", "mutfagi",
        "cafe", "caffe", "kafe", "kawiarnia", "coffee", "roasters", "roastery", "bar", "pub", "bistro", "brasserie", "bakery", "eatery", "kitchen", "dining",
        "shop", "store", "cuisine", "exclusive", "cocktail", "cocktails", "wine",
    )
    private val food = setOf(
        "sushi", "ramen", "soba", "teuchisoba", "udon", "noodle", "noodles", "mee", "mian", "pizza", "pizzeria", "pasta", "roti", "koay", "kway", "teow", "thng",
        "rojak", "laksa", "curry", "satay", "prawn", "seafood", "steakhouse", "burger", "burgers", "taco", "tacos", "kebab", "tempura", "yakitori", "hand", "roll",
        "japanese", "thai", "chinese", "italian", "french", "indian", "turkish", "swiss", "nyonya", "korean", "vietnamese", "mexican",
    )
}
