package com.adityavaidya.chili.app.past

import org.junit.Assert.*
import org.junit.Test
import java.time.Instant

/** Which place was it? The iPhone's PastRulesTests, one for one. Every name and photo here is made up. */
class PastRulesTests {
    private fun photo(id: String, minutes: Long, lat: Double?, lng: Double?, off: Double? = 10.0) = PastPhoto(id, Instant.ofEpochSecond(1_700_000_000L + minutes * 60), lat, lng, off)

    @Test fun aWholeNameOrNothing() {
        assertTrue(NameMatch.same("Zuma", "Zuma Dubai", listOf("Dubai"))); assertTrue(NameMatch.same("Burnt Ends, 7 Dempsey Road", "Burnt Ends")); assertTrue(NameMatch.same("Joe's Pizza", "Joes Pizza"))
        assertFalse(NameMatch.same("Marina", "Marina Social")); assertFalse(NameMatch.same("Joe's Pizza", "Luigi's Pizza"))
    }
    @Test fun readInAPhoto() {
        assertTrue(NameMatch.reads(listOf("BURNT", "ENDS"), "Burnt Ends")); assertTrue(NameMatch.reads(listOf("SMOKE"), "Smoke"))
        assertFalse(NameMatch.reads(listOf("Smoked duck 18.50", "House salad"), "Smoke")); assertFalse(NameMatch.reads(emptyList(), "Zuma"))
    }
    @Test fun photosBecomeSittings() {
        val s = PastRules.sittings(listOf(photo("a", 0, 1.3, 103.8), photo("b", 20, 1.3001, 103.8), photo("c", 25, null, null), photo("d", 200, 1.3, 103.8), photo("e", 210, 1.31, 103.8), photo("f", 900, null, null)))
        assertEquals(listOf("abc", "d", "e"), s.map { x -> x.photos.joinToString("") { it.id } })
        assertEquals(listOf("a", "d", "e"), PastRules.worthAsking(s).map { it.id })
        assertTrue(PastRules.sittings(listOf(photo("v", 0, 1.3, 103.8, 500.0)))[0].vague)
        // Dinner in the same spot six days running is home.
        assertTrue(PastRules.worthAsking(PastRules.sittings((0L..5L).map { photo("h$it", it * 1440, 1.3, 103.8) })).isEmpty())
    }
    @Test fun beingNearestNamesNothing() {
        fun at(id: String, m: Double, vararg c: PastRules.Clue) = PastRules.Candidate(id, m, c.toSet())
        assertTrue(PastRules.offer(listOf(at("a", 5.0), at("b", 40.0), at("c", 60.0), at("d", 90.0)), false).isEmpty())
        assertEquals(listOf("a", "b"), PastRules.offer(listOf(at("b", 40.0), at("a", 5.0), at("far", 140.0)), false).map { it.id })
        assertEquals(listOf("read"), PastRules.offer(listOf(at("a", 5.0), at("read", 70.0, PastRules.Clue.read), at("c", 60.0), at("d", 90.0)), false).map { it.id })
        assertTrue(PastRules.offer(listOf(at("a", 5.0)), true).isEmpty())
    }
    @Test fun untidyCalendars() {
        for ((title, place) in listOf("Zuma 8pm" to "Zuma", "Lunch - Zuma" to "Zuma", "20:30 Tim Ho Wan x4" to "Tim Ho Wan", "\uD83C\uDF63 Koyo" to "Koyo", "Dentist" to null, "Dinner with Priya" to null, "Dinner Mum" to null, "Team lunch" to null, "Dinner" to null))
            assertEquals(title, place, PlainBooking.name(title))
        assertEquals(listOf("Burnt Ends"), PlainBooking.names("Your reservation at Burnt Ends is confirmed", null))
        assertEquals(listOf("carbone new york"), PlainBooking.names(null, "https://www.opentable.com/r/carbone-new-york?x=1"))
        assertEquals(emptyList<String>(), PlainBooking.names("Join https://zoom.us/j/1", null))
    }
}
