package com.adityavaidya.chili.app.past

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.ZoneOffset

/** You against the critics: the iPhone's scripts/critics-test.swift, one for one. And what a photo says about when it was taken. */
class CriticsTests {
    private fun s(n: String, k: String, r: Int, l: Int?, c: Boolean = true) = CriticsSpot(n, n, k, r, l, c)

    @Test fun whatYourVerdictSays() {
        assertEquals(CriticsSay.wrong, CriticsSay.of(2, 2, true)); assertEquals(CriticsSay.wrong, CriticsSay.of(1, 1, true)); assertEquals(CriticsSay.close, CriticsSay.of(3, 1, true)); assertEquals(CriticsSay.agree, CriticsSay.of(5, 1, false))
        assertEquals(CriticsSay.first, CriticsSay.of(4, 0, true)); assertNull(CriticsSay.of(5, 0, false)); assertNull(CriticsSay.of(2, 0, true))
    }
    @Test fun theScore() {
        val none = CriticsScore(emptyList()); assertEquals(0, none.been); assertNull(none.toughest)
        val a = CriticsScore(listOf(s("A", "restaurant", 5, 2), s("B", "restaurant", 4, 1), s("C", "restaurant", 2, 1), s("D", "bar", 2, 1), s("E", "bar", 3, 1), s("F", "bar", 5, 1),
            s("H", "coffee", 4, 0), s("G", "coffee", 5, 0), s("I", "coffee", 5, 0, false), s("J", "coffee", 5, null), s("K", "bar", 3, 0)))
        assertEquals(3, a.loved); assertEquals(6, a.been); assertEquals(CriticsScore.Kind("bar", 1, 3), a.toughest); assertEquals(listOf("G", "H"), a.unlisted)
        assertNull(CriticsScore(listOf(s("A", "bar", 1, 1), s("B", "bar", 1, 1), s("C", "bar", 1, 1))).toughest)
        assertNull(CriticsScore(listOf(s("A", "bar", 1, 1), s("B", "bar", 1, 1), s("C", "coffee", 5, 1))).toughest)
        assertNull(CriticsScore((0..2).flatMap { listOf(s("A$it", "bar", 5, 1), s("B$it", "coffee", 5, 1)) }).toughest)
    }
    @Test fun whenAPhotoWasTaken() {
        val now = Instant.parse("2026-12-31T12:00:00Z"); fun t(x: String?) = PhotoReader.taken(x, ZoneOffset.UTC, now)
        assertEquals(Instant.parse("2026-02-07T20:14:05Z"), t("2026:02:07 20:14:05")); assertNull(t("1980:01:01 00:00:00")); assertNull(t("2031:01:01 00:00:00")); assertNull(t("0000:00:00 00:00:00")); assertNull(t(null))
        assertEquals(now, t("2026:12:31 15:00:00"))
        assertEquals(4.73, PhotoReader.fraction("473/100")!!, 1e-9); assertEquals(65.0, PhotoReader.fraction("65")!!, 1e-9); assertNull(PhotoReader.fraction("1/0"))
    }
}
