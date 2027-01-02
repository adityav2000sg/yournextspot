package com.adityavaidya.chili.core

import com.adityavaidya.chili.core.TasteTalk.Line
import com.adityavaidya.chili.core.TasteTalk.Row
import org.junit.Assert.assertEquals
import org.junit.Test

/** The same cases as the iPhone's (native/YourNextSpot/scripts/taste-talk-test.swift). */
class TasteTalkTest {
    private fun r(n: String, k: String, a: Int, b: Int, av: Int = 1, bv: Int = 1) = Row(n, k, a, b, av, bv)
    private fun talk(vararg r: Row) = TasteTalk(r.toList())

    @Test fun sameAsTheIPhone() {
        val none = talk(); assertEquals(emptyList<Line>(), none.lines); assertEquals(emptyList<Int>(), none.loved); assertEquals(0, none.same)
        val alike = talk(r("a", "coffee", 5, 5), r("b", "bar", 4, 4), r("c", "restaurant", 4, 5))
        assertEquals(emptyList<Line>(), alike.lines); assertEquals(2, alike.same); assertEquals(listOf(0), alike.loved); assertEquals(emptyList<Int>(), alike.apart)
        assertEquals(listOf(0, 1), talk(r("a", "bar", 4, 5), r("b", "bar", 4, 4), r("c", "bar", 3, 5)).loved)
        assertEquals(listOf(Line.Harder(true, 3, 4)), talk(r("a", "x", 2, 5), r("b", "x", 3, 5), r("c", "x", 4, 5), r("d", "x", 5, 4)).lines)
        assertEquals(listOf(Line.Harder(false, 3, 3)), talk(r("a", "x", 5, 2), r("b", "x", 5, 3), r("c", "x", 5, 4)).lines)
        assertEquals(emptyList<Line>(), talk(r("a", "x", 5, 2), r("b", "x", 5, 3)).lines)
        assertEquals(emptyList<Line>(), talk(r("a", "x", 5, 2), r("b", "x", 5, 3), r("c", "x", 5, 4), r("d", "x", 1, 4), r("e", "x", 1, 4)).lines)
        assertEquals(listOf(1, 0), talk(r("a", "x", 3, 5), r("b", "x", 1, 5), r("c", "x", 4, 5)).apart)
        assertEquals(listOf(Line.Kinds("coffee", 3, 3, "restaurant", 1, 3)),
            talk(r("a", "coffee", 5, 5), r("b", "coffee", 4, 4), r("c", "coffee", 3, 3), r("d", "restaurant", 5, 4), r("e", "restaurant", 3, 4), r("f", "restaurant", 4, 4)).lines)
        assertEquals(listOf(Line.Regular("a", 8, 1)), talk(r("a", "x", 5, 5, 1, 8), r("b", "x", 4, 4, 2, 5)).lines)
        assertEquals(emptyList<Line>(), talk(r("a", "x", 5, 5, 3, 8)).lines)
    }
}
