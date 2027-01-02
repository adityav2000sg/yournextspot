package com.adityavaidya.chili.app.past

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/** What a calendar entry was: the iPhone's EventWordsTests, one for one. Every entry here is made up. */
class EventWordsTests {
    private fun names(title: String, location: String = "", pinned: Boolean = false, notes: String? = null, link: String = "") =
        EventWords.names(EventWords.Entry(title, location, pinned, notes, link)).map { it.name }

    @Test fun notEveryEntryIsAMeal() {
        for (t in listOf("Study Corp Finance @ library", "Study session at The Library", "Exam revision @ Starbucks", "Gym", "Gym at Zuma", "Yoga class @ The Studio 7am", "Flight to London", "BA107 flight at 8:30am",
                  "Flight reservation", "Dentist 9am", "Haircut @ The Salon", "Call with Sam at 5pm", "Movie @ The Projector", "Cook dinner", "Meal prep", "Dinner prep at home", "Padel @ Alserkal", "Estudiar @ biblioteca",
                  "Siłownia 18:00", "Voo para Lisboa", "Meet Anna @ library", "Drinks at the office", "Lunch at school", "Pay rent", "Interview at Zuma", "Team meeting @ Zuma", "Group project @ Library",
                  "Coffee machine repair", "Wine delivery 3pm", "Dinner at home", "Meeting",
                  "Booking: Haircut", "Read ch 5 @ cafe", "Coffee at a cafe", "Corp Fin @ library", "Tuition 5pm", "Dance practice 6pm", "Table tennis 5pm", "The Library 8pm")) assertEquals(t, emptyList<String>(), names(t))
        assertEquals(emptyList<String>(), names("Study Corp Finance", "The Library, 47 Keong Saik Road", pinned = true))
        for ((t, l) in listOf("Catch up" to "Library", "Catch up" to "Library, Main Street", "Catch up" to "Meeting Room 4", "Lunch" to "Office")) assertEquals("$t, $l", emptyList<String>(), names(t, l))
    }
    @Test fun mealsStillCount() {
        for ((t, want) in listOf("Dinner at Burnt Ends" to "Burnt Ends", "Drinks @ Atlas" to "Atlas", "Dinner at The Library" to "The Library", "Client dinner at Zuma" to "Zuma", "Gym then lunch at Zuma" to "Zuma",
                          "Zuma 8pm" to "Zuma", "Reservation: The Study" to "The Study", "Flight Club for 6" to "Flight Club", "Birthday @ Lune Lounge" to "Lune Lounge", "Coffee with Sam at Orto" to "Orto",
                          "Team lunch @ Dishoom" to "Dishoom", "Interview lunch at Zuma" to "Zuma", "Zuma reservation" to "Zuma", "Dinner @ Wine Bar George" to "Wine Bar George", "Booking: Zuma" to "Zuma", "Dinner at Office Bar" to "Office Bar", "Lunch @ Gym Kitchen" to "Gym Kitchen")) assertEquals(t, want, names(t).firstOrNull())
        assertEquals(listOf("Common Man Coffee Roasters"), names("Lunch with Kunal", "Common Man Coffee Roasters"))
        assertEquals(listOf("Bacha Coffee, ION Orchard"), names("Catch up", "Bacha Coffee, ION Orchard"))
        assertEquals(listOf("Zuma"), names("Catch up", notes = "Your reservation at Zuma is confirmed"))
        assertEquals(emptyList<String>(), names("Meeting with Sam", "Orto Cafe"))
        assertEquals(listOf("Orto Cafe"), names("Meeting with Sam", "Orto Cafe", pinned = true))
        assertEquals(listOf("carbone new york"), names("Study break", link = "https://www.opentable.com/r/carbone-new-york"))
    }
    @Test fun lunchIsLunch() {
        for ((t, place, want) in listOf<Triple<String, String, Int?>>(Triple("Lunch with Kunal", "", 2), Triple("Breakfast @ Zuma", "", 0), Triple("Team dinner", "", 4), Triple("Dinner and drinks", "", 4), Triple("Lunch or dinner?", "", null), Triple("Drinks @ Atlas", "", null), Triple("Catch up", "", null),
                                 Triple("Breakfast Club 8pm", "The Breakfast Club", null), Triple("Dinner @ Breakfast Club", "Breakfast Club", 4), Triple("Afternoon tea with Mum", "", 3), Triple("Almoço com Ana", "", 2), Triple("Pequeno almoço", "", 0),
                                 Triple("Kolacja z Olą", "", 4), Triple("Sunday brunch", "", 1))) assertEquals(t, want, EventWords.meal(t, place))
    }
    @Test fun theTimeItWasThere() {
        val dubai = ZoneId.of("Asia/Dubai"); fun at(h: Int, m: Int, z: String): Instant = LocalDateTime.of(2026, 3, 4, h, m).atZone(ZoneId.of(z)).toInstant()
        assertEquals(at(12, 30, "Asia/Dubai"), EventWords.asWritten(at(12, 30, "Asia/Singapore"), "Asia/Singapore", dubai))
        assertEquals(at(21, 0, "Asia/Dubai"), EventWords.asWritten(at(21, 0, "America/New_York"), "America/New_York", dubai))
        for (z in listOf(null, "GMT", "Asia/Dubai", "nowhere")) assertEquals(at(20, 0, "Asia/Dubai"), EventWords.asWritten(at(20, 0, "Asia/Dubai"), z, dubai))
    }
}
