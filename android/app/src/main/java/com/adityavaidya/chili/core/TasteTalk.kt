package com.adityavaidya.chili.core

import kotlin.math.abs

/*
 * Why two people match, worked out from the places they've both been (TasteTalk.swift). Every line is a count somebody could check by hand on
 * "All the places you've both been". When nothing stands out, nothing is said. Kept free of screens, so a test runs it without a phone.
 */
class TasteTalk(val rows: List<Row>) {
    /** One place you've both been: what each of you thinks now, 1 to 5, and how many times you've each gone. */
    data class Row(val name: String, val kind: String, val mine: Int, val theirs: Int, val myVisits: Int = 1, val theirVisits: Int = 1)

    sealed interface Line {
        /** Whoever gives the lower verdict nearly every time the two differ. */
        data class Harder(val me: Boolean, val times: Int, val of: Int) : Line
        /** The kind of place you agree on, beside the one you don't. */
        data class Kinds(val best: String, val same: Int, val of: Int, val worst: String, val worstSame: Int, val worstOf: Int) : Line
        /** Somewhere they keep going back to and you hardly go. */
        data class Regular(val name: String, val theirs: Int, val mine: Int) : Line
    }

    val same: Int get() = rows.count { it.mine == it.theirs }
    /** One verdict apart. */
    val close: Int get() = rows.indices.count { gap(it) == 1 }
    /** Both Obsessed; without any, the places you'd both go back to. */
    val bothObsessed: Boolean get() = rows.any { it.mine == 5 && it.theirs == 5 }
    val loved: List<Int> get() { val five = bothObsessed; return rows.indices.filter { if (five) rows[it].mine == 5 && rows[it].theirs == 5 else rows[it].mine >= 4 && rows[it].theirs >= 4 } }
    /** Two verdicts apart or more, the furthest apart first. */
    val apart: List<Int> get() = rows.indices.filter { gap(it) >= 2 }.sortedByDescending(::gap)
    private fun gap(i: Int) = abs(rows[i].mine - rows[i].theirs)

    /** At most two, the most telling first. */
    val lines: List<Line> get() {
        val out = mutableListOf<Line>(); kinds?.let(out::add)
        val lower = rows.count { it.mine < it.theirs }; val higher = rows.count { it.mine > it.theirs }; val differ = lower + higher; val most = maxOf(lower, higher)
        // Three of four or better, and at least three: one odd evening makes nobody a critic.
        if (most >= 3 && most * 4 >= differ * 3) out += Line.Harder(lower > higher, most, differ)
        rows.filter { it.theirVisits >= 4 && it.theirVisits >= it.myVisits * 3 }.maxByOrNull { it.theirVisits }?.let { out += Line.Regular(it.name, it.theirVisits, it.myVisits) }
        return out.take(2)
    }

    /** Only with three or more places of each kind, and a gap nobody would call chance. */
    private val kinds: Line? get() {
        class Kind(val kind: String, val same: Int, val of: Int) { val share get() = same.toDouble() / of }
        val by = rows.groupBy { it.kind }.filter { it.value.size >= 3 }.map { (k, all) -> Kind(k, all.count { it.mine == it.theirs }, all.size) }.sortedWith(compareByDescending<Kind> { it.share }.thenBy { it.kind })
        if (by.size < 2) return null
        val a = by.first(); val b = by.last(); return if (a.share - b.share >= 0.4) Line.Kinds(a.kind, a.same, a.of, b.kind, b.same, b.of) else null
    }
}
