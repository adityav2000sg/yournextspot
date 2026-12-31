package com.adityavaidya.chili.app.passport

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant

/** What may leave the phone in a guide: the iPhone's GuideDraftTests, one for one. */
class GuideDraftTests {
    private fun v(key: String, verdict: Int, days: Double = 1.0, justMe: Boolean = false, dishes: List<Pair<String, Boolean>> = emptyList(), note: String = "", photos: List<String> = emptyList()) =
        GuideVisit(key, key.uppercase(), "restaurant", lat = 1.0, lng = 103.0, verdict = verdict, at = Instant.ofEpochSecond(1_800_000_000L - (days * 86_400).toLong()), justMe = justMe, dishes = dishes, note = note, photoIds = photos)
    private val none = GuideChoices(); private val both = GuideChoices(photos = true, notes = true)
    private fun keys(p: List<GuidePlace>) = p.map { it.key }

    @Test fun bestFirstAndNothingBelowSolid() = assertEquals(listOf("b", "d", "a"), keys(GuideDraft.places(listOf(v("a", 3), v("b", 5), v("c", 2), v("d", 4)), none)))
    @Test fun aLaterBadVisitTakesItOut() = assertTrue(GuideDraft.places(listOf(v("a", 5, 90.0), v("a", 1, 2.0)), none).isEmpty())
    @Test fun justMeNeverAppears() {
        assertTrue(GuideDraft.places(listOf(v("a", 5, justMe = true, note = "secret", photos = listOf("p"))), both).isEmpty())
        val p = GuideDraft.places(listOf(v("a", 5, 1.0, true, listOf("Secret soup" to true), "secret", listOf("p")), v("a", 4, 9.0, dishes = listOf("Laksa" to false))), both)
        assertEquals(1, p.size); assertEquals(4, p[0].verdict); assertEquals("Laksa", p[0].order); assertNull(p[0].note); assertNull(p[0].photoId)
    }
    @Test fun photosAndNotesAreOffUntilTurnedOn() {
        val one = listOf(v("a", 5, note = "By the window", photos = listOf("p1")))
        assertNull(GuideDraft.places(one, none)[0].photoId); assertNull(GuideDraft.places(one, none)[0].note)
        assertEquals("p1", GuideDraft.places(one, both)[0].photoId); assertEquals("By the window", GuideDraft.places(one, both)[0].note)
        assertEquals("Ask for the corner", GuideDraft.places(one, both.copy(notes = false, lines = mapOf("a" to "Ask for the corner")))[0].note)
        assertNull(GuideDraft.places(one, both.copy(lines = mapOf("a" to "")))[0].note)
    }
    @Test fun whatToOrder() {
        assertEquals("Crab", GuideDraft.places(listOf(v("a", 5, 1.0, dishes = listOf("Rice" to false)), v("a", 5, 2.0, dishes = listOf("Rice" to false, "Crab" to true))), none)[0].order)
        assertEquals("rice", GuideDraft.places(listOf(v("a", 5, 1.0, dishes = listOf("Tea" to false)), v("a", 5, 2.0, dishes = listOf("Rice" to false)), v("a", 5, 3.0, dishes = listOf("rice" to false))), none)[0].order?.lowercase())
        assertNull(GuideDraft.places(listOf(v("a", 5, dishes = listOf("Rice" to true))), none.copy(orders = mapOf("a" to "")))[0].order)
    }
    @Test fun yourOrderHoldsAndNewOnesFollow() {
        val c = none.copy(sequence = listOf("a", "b"))
        assertEquals(listOf("a", "b", "n"), keys(GuideDraft.places(listOf(v("a", 3), v("b", 5), v("n", 5)), c)))
        assertEquals(listOf("b"), keys(GuideDraft.places(listOf(v("a", 3), v("b", 5)), c.copy(out = setOf("a")))))
    }
    @Test fun freeSendsFiveAndNoPhotos() {
        val all = GuideDraft.places((0 until 9).map { v("k$it", 5, it.toDouble(), photos = listOf("p$it")) }, none.copy(photos = true)); val free = GuideDraft.goesOut(all, false); val pro = GuideDraft.goesOut(all, true)
        assertEquals(5, free.size); assertTrue(free.all { it.photoId == null }); assertEquals(9, pro.size); assertEquals("p0", pro[0].photoId)
    }
    @Test fun anOpenGuideOnlyEverLoses() {
        val before = listOf(v("a", 5), v("b", 4, 9.0, dishes = listOf("Laksa" to true), note = "Hi", photos = listOf("p"))); val was = GuideDraft.places(before, both); val known = setOf("a", "b", "p")
        assertEquals(was, GuideDraft.trimmed(was, before, both, known))
        val t = GuideDraft.trimmed(was, before + v("b", 5, 1.0, dishes = listOf("Crab" to true), note = "New", photos = listOf("q")) + v("new", 5), both, known)
        assertEquals(setOf("a", "b"), keys(t).toSet()); val b = t.first { it.key == "b" }
        assertEquals("p", b.photoId); assertEquals("Hi", b.note); assertEquals("Laksa", b.order); assertEquals(5, b.verdict)
    }
    @Test fun deletedOrMadePrivateLeavesThePage() {
        val was = GuideDraft.places(listOf(v("a", 5, dishes = listOf("Rice" to true), note = "Hi", photos = listOf("p"))), both); val known = setOf("a", "p")
        assertTrue(GuideDraft.trimmed(was, emptyList(), both, known).isEmpty())
        assertTrue(GuideDraft.trimmed(was, listOf(v("a", 5, justMe = true, note = "Hi", photos = listOf("p"))), both, known).isEmpty())
        assertTrue(GuideDraft.trimmed(was, listOf(v("a", 2)), both, known).isEmpty())
        val t = GuideDraft.trimmed(was, listOf(v("a", 5, 1.0, true, listOf("Rice" to true), "Hi", listOf("p")), v("a", 4, 9.0)), both, known)
        assertEquals(1, t.size); assertNull(t[0].photoId); assertNull(t[0].note); assertNull(t[0].order); assertEquals(4, t[0].verdict)
    }
    @Test fun aNewPhoneDoesntEmptyTheGuide() { val was = GuideDraft.places(listOf(v("a", 5), v("b", 5)), none); assertEquals(was, GuideDraft.trimmed(was, emptyList(), none, emptySet())) }
    @Test fun privateOnAPhoneThatNeverSawIt() = assertTrue(GuideDraft.trimmed(GuideDraft.places(listOf(v("a", 5)), none), listOf(v("a", 5, justMe = true)), none, emptySet()).isEmpty())
    @Test fun yourOwnWordsStay() { val c = none.copy(lines = mapOf("a" to "Ask for the corner"), orders = mapOf("a" to "The crab")); val was = GuideDraft.places(listOf(v("a", 5)), c); assertEquals(was, GuideDraft.trimmed(was, listOf(v("a", 5)), c, setOf("a"))) }
    @Test fun theRestGoTwoByTwo() {
        fun p(k: String, note: String? = null) = GuidePlace(key = k, name = k, kind = "bar", verdict = 4, note = note)
        val a = p("a"); val b = p("b"); val c = p("c", "Go at five"); val d = p("d")
        assertEquals(listOf(listOf(a, b), listOf(c), listOf(d)), GuideLayout.rows(listOf(a, b, c, d))); assertEquals(listOf(listOf(a), listOf(c), listOf(b, d)), GuideLayout.rows(listOf(a, c, b, d)))
    }
    @Test fun theMapFramesTheCity() {
        val city = listOf(25.20 to 55.24, 25.21 to 55.25, 25.19 to 55.23, 25.22 to 55.27)
        assertEquals(listOf(0, 1, 2, 3), framed(city + (24.75 to 55.80))); assertEquals(listOf(0, 1, 2), framed(city.take(2) + (24.75 to 55.80)))
    }
}
