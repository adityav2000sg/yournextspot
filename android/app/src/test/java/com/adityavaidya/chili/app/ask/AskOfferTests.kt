package com.adityavaidya.chili.app.ask

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import org.junit.Assert.*
import org.junit.Test

/** When Ask may bring up Pro by itself (scripts/ask-offer-test.swift), where the card sits, and how soft a held picture is. */
class AskOfferTests {
    private val zone = ZoneId.of("Asia/Singapore")
    private fun at(day: Int, hour: Int): Instant = LocalDateTime.of(2027, 1, day, hour, 0).atZone(zone).toInstant()
    private val good = AskOffer.Moment(answered = true, cautious = false, opened = true, limited = false, last = null, allowed = true, ready = true, busy = false)
    private fun shows(m: AskOffer.Moment) = AskOffer.shows(m, at(9, 20), zone)

    @Test fun onlyAfterAUsefulAnswer() {
        assertTrue("a good answer, a place opened, and back", shows(good))
        assertFalse("can't help, an allergy, nothing found, offline", shows(good.copy(answered = false)))
        assertFalse("picks with something Ask can't vouch for", shows(good.copy(cautious = true)))
        assertFalse("still reading: nothing opened", shows(good.copy(opened = false)))
        assertFalse("told the free ones are gone in this visit", shows(good.copy(limited = true)))
        assertFalse("Ask's own this morning", shows(good.copy(last = at(9, 8))))
        assertTrue("Ask's own late yesterday", shows(good.copy(last = at(8, 23))))
        assertFalse("has Pro, fewer than three places, or this opening has had its one thing", shows(good.copy(allowed = false)))
        assertFalse("prices not in yet", shows(good.copy(ready = false)))
        assertFalse("already asking something else", shows(good.copy(busy = true)))
    }
    @Test fun oneOfAllCombinations() {
        val shown = (0 until 256).count { i -> val b = { n: Int -> ((i shr n) and 1) == 1 }; shows(AskOffer.Moment(b(0), b(1), b(2), b(3), if (b(7)) at(9, 1) else null, b(4), b(5), b(6))) }
        assertEquals(1, shown)
    }
    @Test fun theCardSitsInTheMiddleOfTheShape() {
        val f = AskShape.frame(AskPose.Photo(320f, 290f, -38f), 390f, 560f)!!
        assertEquals(35f, f.left, 0.01f); assertEquals(355f, f.right, 0.01f); assertEquals(290f, f.height, 0.01f); assertEquals(280f + 38f, f.center.y, 0.01f)
        assertNull(AskShape.frame(AskPose.Resting, 390f, 560f))
    }
    @Test fun blurSpreadsADotAndKeepsAFlatColour() {
        val w = 21; val white = 0xFFFFFFFF.toInt(); val black = 0xFF000000.toInt()
        val dot = IntArray(w * w) { if (it == 10 * w + 10) white else black }; val soft = AskBlur.box(dot, w, w, 2, 3)
        assertTrue("the dot is gone", (soft[10 * w + 10] and 255) < 20)
        assertTrue("a flat colour stays", AskBlur.box(IntArray(w * w) { white }, w, w, 2, 3).all { it == white })
    }
}
