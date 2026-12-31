package com.adityavaidya.chili.app.tables

import com.adityavaidya.chili.app.place.TableBooking
import com.adityavaidya.chili.app.tables.BookingAsk.What
import com.adityavaidya.chili.app.trips.TripDay
import java.time.ZoneId
import kotlin.test.*

/** "Book Zuma for 4 tomorrow at 7", read on the phone, and what's put in each booking page's address (BookWordsTests.swift). */
class BookWordsTests {
    /** Tuesday 29 December 2026. */
    private val today = TripDay(2026, 12, 29)
    private fun check(q: String, what: What, place: String, day: String?, clock: String?, party: Int) {
        val a = assertNotNull(BookingAsk.read(q, today), "Not read as a booking: $q"); assertEquals(listOf(what, place, day, clock, party), listOf(a.what, a.place, a.want.day?.toString(), a.want.clock, a.want.party), q)
    }
    @Test fun bookings() {
        check("Book Zuma for 4 tomorrow at 7", What.new, "Zuma", "2026-12-30", "19:00", 4)
        check("hey Chili, book this restaurant for me for like 7 p.m. for 4 people tomorrow", What.new, "", "2026-12-30", "19:00", 4)
        check("Book Bar Cicheti for 4 tomorrow at 7", What.new, "Bar Cicheti", "2026-12-30", "19:00", 4)
        check("table for two at Burnt Ends tonight 8:30", What.new, "Burnt Ends", "2026-12-29", "20:30", 2)
        check("get us a table at Orfali Bros on Friday", What.new, "Orfali Bros", "2027-01-01", null, 0)
        check("Reserve Tom & Serg for 5 people, Sunday 10am", What.new, "Tom & Serg", "2027-01-03", "10:00", 5)
        check("book zuma for 4 on 3 January at 7", What.new, "zuma", "2027-01-03", "19:00", 4)
        check("Book The Coconut Club for me and three friends at half past eight", What.new, "The Coconut Club", null, "20:30", 4)
        check("book breakfast at Clinton St for 2 at 9", What.new, "Clinton St", null, "09:00", 2)
        check("Book lunch at Cicheti at noon", What.new, "Cicheti", null, "12:00", 0)
        check("book a table", What.new, "", null, null, 0)
        check("move my table at Zuma to 9", What.change, "Zuma", null, "21:00", 0)
        check("Cancel my table at Orfali Bros", What.cancel, "Orfali Bros", null, null, 0)
        check("cancel the reservation tomorrow", What.cancel, "", "2026-12-30", null, 0)
        check("When is my table at Odette?", What.show, "Odette", null, null, 0)
        check("What have I booked?", What.show, "", null, null, 0)
        check("Resérvame Ichiran para 3 mañana a las 9 de la noche", What.new, "Ichiran", "2026-12-30", "21:00", 3)
        check("Reserva una mesa en Casa Lucio para dos el viernes", What.new, "Casa Lucio", "2027-01-01", null, 2)
        check("Cancela mi reserva en Casa Lucio", What.cancel, "Casa Lucio", null, null, 0)
        check("Reserva uma mesa no Ramiro para 4 hoje às 20h", What.new, "Ramiro", "2026-12-29", "20:00", 4)
        check("Zarezerwuj stolik w Soul Kitchen dla 2 osób jutro o 19", What.new, "Soul Kitchen", "2026-12-30", "19:00", 2)
        check("Odwołaj moją rezerwację w Soul Kitchen", What.cancel, "Soul Kitchen", null, null, 0)
    }
    @Test fun `not a booking`() { for (q in listOf("dinner for four tonight at 8", "do I need to book for Dishoom?", "book me a hotel in Rome", "book me a flight to Tokyo", "the last place I booked with Priya", "where can I get coffee", "that hummus I had last year", "reserva un hotel en Roma")) assertNull(BookingAsk.read(q, today), q) }

    private val want = TableWant(TripDay(2027, 1, 8), 19 * 60, 4)
    private fun filled(s: String) = BookingPage.filled(s, want)
    @Test fun `pages that take the details`() {
        assertEquals("https://www.opentable.com/restref/client?rid=123&restref=123&partysize=4&datetime=2027-01-08T19:00", filled("https://www.opentable.com/restref/client?rid=123&restref=123&partysize=2"))
        assertEquals("https://www.opentable.ae/r/zuma-dubai?covers=4&dateTime=2027-01-08T19:00", filled("https://www.opentable.ae/r/zuma-dubai"))
        assertEquals("https://www.opentable.com/restref/client?rid=77&restref=77&partysize=4&datetime=2027-01-08T19:00", filled("https://www.opentable.com/widget/reservation/loader?rid=77&type=standard"))
        assertEquals("https://resy.com/cities/sg/venues/x?seats=4&date=2027-01-08", filled("https://resy.com/cities/sg/venues/x?date=2026-01-01&seats=2"))
        assertEquals("https://www.sevenrooms.com/explore/zuma/reservations/create/search?party_size=4&date=2027-01-08&start_time=19:00", filled("https://www.sevenrooms.com/explore/zuma/reservations/create/search"))
        assertEquals("https://bookings.zenchef.com/results?rid=9&pax=4&day=2027-01-08&slot=19:00", filled("https://bookings.zenchef.com/results?rid=9"))
        assertEquals("https://booking.resdiary.com/widget/Standard/Place/1?partySize=4&date=2027-01-08&time=19:00", filled("https://booking.resdiary.com/widget/Standard/Place/1"))
        val search = "https://www.sevenrooms.com/explore/lpmdubai/reservations/create/search/?party_size=4&date=2027-01-08&start_time=19:00"
        for (s in listOf("lpmdubai", "lpmdubai/ig", "lpmdubai/", "lpmdubai?venues=lpmdubai%2Clpmabudhabi", "lpmdubai?tracking=site")) assertEquals(search, filled("https://www.sevenrooms.com/reservations/$s"))
        assertTrue(filled("https://www.sevenrooms.com/reservations/lpmgroup?venues=lpmdubai%2Clpmabudhabi").startsWith("https://www.sevenrooms.com/reservations/lpmgroup?"))
        assertFalse(BookingPage.takesTime("https://resy.com/x")); assertTrue(BookingPage.takesTime("https://www.opentable.com/r/x"))
        for (s in listOf("https://www.tablecheck.com/en/shops/odette/reserve", "https://their-own-site.com/book?x=1", "https://notresy.com/x")) { assertEquals(s, filled(s)); assertFalse(BookingPage.fills(s), s) }
        assertEquals("https://resy.com/x", BookingPage.filled("https://resy.com/x", TableWant(null, 60, 2)))
    }
    @Test fun whatsapp() {
        assertEquals("6591234567", TableBooking.whatsapp("""<a href="https://api.whatsapp.com/send?text=x&amp;phone=+6591234567">""")); assertNull(TableBooking.whatsapp("""<a href="https://wa.me/?text=Look">"""))
        assertEquals("971501234567", BookingChat.number("+971 50 123 4567")); assertNull(BookingChat.number("050 123 4567"))
        assertEquals("Hello, could I book a table for 4 on Friday 8 January at 7 pm? The name is Aditya. Thank you.", BookingChat.message(want, "Aditya", language = "en"))
        assertEquals("Hello, could I book a table for 2 on Friday 8 January at 8:30 pm? Please note: vegan. Thank you.", BookingChat.message(TableWant(want.day, 1230, 2), " ", "vegan", "en"))
        assertEquals("en", BookingChat.language("AE", "pl")); assertEquals("es", BookingChat.language("ES", "es-MX")); assertEquals("en", BookingChat.language("ES", "en"))
        assertEquals("https://wa.me/971501234567?text=A%20%26%20B%20%2B%202", BookingChat.url("971501234567", "A & B + 2"))
    }
    @Test fun past() {
        val dubai = ZoneId.of("Asia/Dubai"); val now = TripDay(2027, 1, 8).at(18.9, dubai)
        assertTrue(want.isPast(now, dubai)); assertFalse(want.isPast(now, ZoneId.of("Europe/London"))); assertTrue(TableWant(TripDay(2027, 1, 7)).isPast(now, dubai)); assertFalse(TableWant(TripDay(2027, 1, 8)).isPast(now, dubai))
    }
}
