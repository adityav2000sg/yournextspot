package com.adityavaidya.chili.app.year

import org.junit.Assert.*
import org.junit.Test

/** The year's top five, head to head. */
class YearFinalTests {
    private fun e(id: String, tier: Int) = FinalRun.Entry(id, tier)

    @Test fun oneCountryNeedsNoQuestions() {
        val r = FinalRun.of(listOf((1..7).map { e("a$it", 5) }))
        assertTrue(r.over); assertEquals(listOf("a1", "a2", "a3", "a4", "a5"), r.picks)
    }
    @Test fun aBetterVerdictGoesFirstWithoutAsking() {
        val r = FinalRun.of(listOf(listOf(e("a", 4)), listOf(e("b", 5)), listOf(e("c", 3))))
        assertTrue(r.over); assertEquals(listOf("b", "a", "c"), r.picks)
    }
    @Test fun levelOnesMeetAndTheRestStayInTheirOrder() {
        var r = FinalRun.of(listOf(listOf(e("a1", 5), e("a2", 5)), listOf(e("b1", 5), e("b2", 4))))
        assertEquals(listOf("a1", "b1"), r.contenders)
        r = r.pick("a1"); assertEquals(listOf("a2", "b1"), r.contenders)
        r = r.pick("b1"); assertTrue(r.over); assertEquals(listOf("a1", "b1", "a2", "b2"), r.picks)
    }
    @Test fun pickingWhatIsNotUpChangesNothing() {
        val r = FinalRun.of(listOf(listOf(e("a", 5)), listOf(e("b", 5))))
        assertSame(r, r.pick("z"))
    }
    @Test fun nothingLogged() = assertTrue(FinalRun.of(emptyList()).let { it.over && it.picks.isEmpty() })
}
