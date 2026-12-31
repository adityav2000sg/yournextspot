package com.adityavaidya.chili.app.trips

import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import kotlin.test.*

/** What a calendar says about a trip, and what it doesn't. The iPhone's TripCalendarTests, case for case. */
class TripCalendarTests {
    private val dubai = ZoneId.of("Asia/Dubai"); private val rome = ZoneId.of("Europe/Rome")
    private val now get() = at(2026, 12, 29, 9)
    private fun at(y: Int, m: Int, d: Int, h: Int, min: Int = 0, z: ZoneId = dubai): Instant = LocalDateTime.of(y, m, d, h, min).atZone(z).toInstant()
    private var n = 0
    private fun ev(t: String, a: Instant, b: Instant, at: String = "", notes: String = "", shared: Boolean = false): TripEvent { n += 1; return TripEvent("$n", t, at, notes, a, b, shared = shared) }
    private fun days(t: String, a: Int, b: Int, at: String = ""): TripEvent { n += 1; return TripEvent("$n", t, at, start = at(2027, 1, a, 0), end = at(2027, 1, b, 23, 59), allDay = true) }
    private fun jan(d: Int) = TripDay(2027, 1, d)
    private fun out(t: String = "EK 91 DXB-MXP", d: Int = 3) = ev(t, at(2027, 1, d, 8, 55), at(2027, 1, d, 12, 40, rome))
    private fun back(t: String = "EK 98 FCO-DXB", d: Int = 10) = ev(t, at(2027, 1, d, 15, 25, rome), at(2027, 1, d, 23, 55))
    private fun trips(e: List<TripEvent>, country: String = "IT", now: Instant = this.now) = TripCalendar.trips(TripCalendar.read(e, dubai), country, now = now, home = dubai)
    private fun names(t: TripFound?) = t?.cities?.map { it.name } ?: emptyList()

    @Test fun twoCitiesWithAGapAskAndNeverInvent() {
        val t = trips(listOf(out(), days("Hotel Spadari", 3, 6, "Via Spadari 11, 20123 Milano MI, Italy"), back()))
        assertEquals(1, t.size); assertEquals(listOf("Milan", "Rome"), names(t.first()))
        assertEquals(jan(3), t[0].first); assertEquals(jan(10), t[0].last); assertEquals("Milan", t[0].nights[jan(5)]?.name)
        assertEquals(listOf(listOf(jan(6), jan(7), jan(8), jan(9))), t[0].gaps)
        assertEquals(listOf(listOf(jan(8), jan(9))), TripCalendar.answer(t[0], listOf(jan(6), jan(7)), TripCity("Rome", "IT")).gaps)
    }
    @Test fun oneCityInAndOut() {
        val t = trips(listOf(out(), back("EK 92 MXP-DXB")))
        assertEquals(listOf("Milan"), names(t.first())); assertEquals(emptyList(), t[0].gaps); assertEquals(7, t[0].nights.size)
        assertEquals(at(2027, 1, 3, 12, 40, rome), t[0].lands); assertEquals(at(2027, 1, 10, 15, 25, rome), t[0].leaves)
    }
    @Test fun openJawWithNoHotelsAsksForEveryNight() {
        val t = trips(listOf(out(), back())); assertEquals(listOf("Milan", "Rome"), names(t.first())); assertEquals(emptyMap(), t[0].nights); assertEquals(7, t[0].gaps.first().size)
    }
    @Test fun aTrainPlacesTheNights() {
        val t = trips(listOf(out(), ev("Train to Rome", at(2027, 1, 6, 10, 0, rome), at(2027, 1, 6, 13, 10, rome), "Milano Centrale"), back()))
        assertEquals(1, t.size); assertEquals(emptyList(), t[0].gaps); assertEquals("Milan", t[0].nights[jan(5)]?.name); assertEquals("Rome", t[0].nights[jan(6)]?.name)
    }
    @Test fun noCalendar() { assertEquals(emptyList(), trips(emptyList())); assertEquals(emptyList(), trips(listOf(out(), back()), "JP")) }
    @Test fun twoTripsToOneCountry() {
        val t = trips(listOf(out(), back("EK 92 MXP-DXB"), ev("EK 97 DXB-FCO", at(2027, 3, 5, 9), at(2027, 3, 5, 12, 30, rome)), ev("EK 98 FCO-DXB", at(2027, 3, 9, 15, 0, rome), at(2027, 3, 9, 23, 0))))
        assertEquals(listOf(listOf("Milan"), listOf("Rome")), t.map { names(it) })
    }
    @Test fun oneWay() { val t = trips(listOf(out())); assertEquals(1, t.size); assertNull(t[0].last); assertEquals(listOf("Milan"), names(t[0])) }
    @Test fun alreadyThere() {
        assertEquals(1, trips(listOf(out(), back("EK 92 MXP-DXB")), now = at(2027, 1, 6, 9)).size)
        assertEquals(emptyList(), trips(listOf(out(), back("EK 92 MXP-DXB")), now = at(2027, 1, 12, 9)))
    }
    @Test fun anotherTimeZone() {
        val t = trips(listOf(ev("Flight to Tokyo", at(2027, 1, 3, 9), at(2027, 1, 4, 0, 30, ZoneId.of("Asia/Tokyo")), "Dubai (DXB)")), "JP"); assertEquals(jan(4), t.firstOrNull()?.first)
    }
    @Test fun someoneElsesFlightIsAsked() {
        assertTrue(trips(listOf(ev("EK 91 DXB-MXP", at(2027, 1, 3, 9), at(2027, 1, 3, 12, 40, rome), shared = true)))[0].maybeNotYours)
        for (s in listOf("Ana's flight to Milan", "Vuelo de Ana a Milán", "Dad flight to Milan")) assertTrue(trips(listOf(ev(s, at(2027, 1, 3, 9), at(2027, 1, 3, 12)))).firstOrNull()?.maybeNotYours ?: false, s)
        assertFalse(trips(listOf(out()))[0].maybeNotYours)
        assertFalse(trips(listOf(ev("Vuelo de Dubái a Milán", at(2027, 1, 3, 9), at(2027, 1, 3, 12))))[0].maybeNotYours)
    }
    @Test fun flightStyles() {
        for ((title, place, notes) in listOf(Triple("Flight to Milan", "Dubai DXB", ""), Triple("Flight to Milan (EK 91)", "", ""), Triple("EK 91 DXB-MXP", "", ""), Triple("DXB → MXP", "", ""), Triple("✈ Dubai to Milan", "", ""),
            Triple("Vuelo a Milán", "", ""), Triple("Vuelo Dubái - Milán", "", ""), Triple("Voo para Milão", "", ""), Triple("Lot do Mediolanu", "", "DXB MXP"), Triple("Emirates EK91", "Dubai DXB", "DXB 08:55 - MXP 12:40"),
            Triple("Flight from Dubai to Milan", "", ""), Triple("Fly to Milan", "", "")))
            assertEquals("Milan", TripCalendar.read(listOf(ev(title, at(2027, 1, 3, 9), at(2027, 1, 3, 13), place, notes)), dubai).rides.firstOrNull()?.to?.name, title)
    }
    @Test fun notFlights() {
        for (t in listOf("Wine flight with Sam", "Personal training", "Train legs at the gym", "Flight club", "Nice lunch", "Meet Milan about the deck", "Call FCO legal", "Check in for flight to Milan"))
            assertEquals(emptyList(), TripCalendar.read(listOf(ev(t, at(2027, 1, 3, 9), at(2027, 1, 3, 10))), dubai).rides, t)
    }
    @Test fun stays() {
        val r = TripCalendar.read(listOf(days("Airbnb Trastevere", 6, 9, "Via della Scala, Roma"), ev("Check-in: Hotel Danieli", at(2027, 1, 9, 15, 0, rome), at(2027, 1, 9, 16, 0, rome), "Riva degli Schiavoni, Venezia"),
            ev("Check-out Hotel Danieli", at(2027, 1, 11, 11, 0, rome), at(2027, 1, 11, 12, 0, rome), "Venezia"), days("Hotel Lisboa", 20, 22, "Lisboa")), dubai)
        assertEquals(listOf<String?>("Rome", "Venice", "Lisbon"), r.stays.map { it.city?.name }); assertEquals(jan(9), r.stays[0].checkOut); assertEquals(jan(11), r.stays[1].checkOut)
    }
    @Test fun tablesAndMeetings() {
        val t = trips(listOf(out(), back("EK 92 MXP-DXB"), ev("Dinner at Trippa", at(2027, 1, 4, 20, 0, rome), at(2027, 1, 4, 22, 0, rome)), ev("Cena en Ratanà", at(2027, 1, 5, 20, 30, rome), at(2027, 1, 5, 22, 0, rome)),
            ev("Board call", at(2027, 1, 6, 12, 30, rome), at(2027, 1, 6, 14, 30, rome)), ev("Dentist", at(2027, 1, 20, 12), at(2027, 1, 20, 13))))
        assertEquals(listOf("Trippa", "Ratanà"), t[0].tables.map { it.name }); assertEquals(1, t[0].busy.size)
    }
    @Test fun hotelsWithNoFlights() {
        val t = trips(listOf(days("Hotel Milano Scala", 3, 6, "Milano"), days("Hotel de Russie", 6, 9, "Roma")))
        assertEquals(1, t.size); assertEquals(listOf("Milan", "Rome"), names(t[0])); assertEquals(jan(9), t[0].last); assertEquals(emptyList(), t[0].gaps)
    }
    @Test fun aHotelForPartOfTheTimeStillAsksAboutTheRest() {
        assertEquals(listOf(listOf(jan(6), jan(7), jan(8), jan(9))), trips(listOf(out(), days("Hotel Spadari", 3, 6, "Milano"), back("EK 92 MXP-DXB")))[0].gaps)
    }
    @Test fun anotherCountrysHotelIsntPartOfIt() { assertEquals(listOf("Milan"), names(trips(listOf(out(), days("Hotel Adlon", 5, 7, "Berlin"), back("EK 92 MXP-DXB"))).firstOrNull())) }

    // Offered before anybody asks: an invitation from the airline, and nothing typed.
    @Test fun aFlightInTheCalendarIsATripToOffer() {
        val india = ZoneId.of("Asia/Kolkata"); val now = at(2026, 12, 31, 16, 40)
        val there = ev("IndiGo flight from Dubai to Delhi", at(2027, 1, 2, 11, 25), at(2027, 1, 2, 16, 10, india), shared = true)
        fun offers(e: List<TripEvent>, now: Instant, z: ZoneId) = TripCalendar.ahead(TripCalendar.read(e, z), now, z)
        val one = offers(listOf(there), now, dubai)
        assertEquals(listOf("IN"), one.map { it.country }); assertEquals(listOf("Delhi"), names(one.firstOrNull())); assertEquals(jan(2), one[0].first); assertNull(one[0].last)
        val on = ev("6E 5047 DEL-BOM", at(2027, 1, 14, 9, 0, india), at(2027, 1, 14, 11, 15, india)); val home = ev("6E 1461 BOM-DXB", at(2027, 1, 18, 9, 0, india), at(2027, 1, 18, 11, 0))
        val all = offers(listOf(there, on, home), now, dubai)
        assertEquals(1, all.size); assertEquals(listOf("Delhi", "Mumbai"), names(all[0])); assertEquals(jan(18), all[0].last); assertEquals(emptyList(), all[0].gaps)
        assertEquals(listOf(12, 4), TripCalendar.legs(all[0]).map { it.nights })
        // Already in Delhi, on Delhi's clock: the way home still isn't one.
        assertEquals(emptyList(), offers(listOf(there, on, home), at(2027, 1, 5, 12, 0, india), india)); assertEquals(emptyList(), offers(emptyList(), now, dubai))
    }
    @Test fun theLastCityLastsUntilTheyLeave() {
        val india = ZoneId.of("Asia/Kolkata")
        val t = trips(listOf(ev("EK 510 DXB-DEL", at(2027, 1, 2, 9), at(2027, 1, 2, 14, 0, india)), ev("6E 5047 DEL-BOM", at(2027, 1, 14, 9, 0, india), at(2027, 1, 14, 11, 0, india))), "IN")[0]
        assertNull(t.last); val u = TripCalendar.place(t.copy(last = jan(18)), dubai)
        assertEquals(emptyList(), u.gaps); assertEquals(listOf(12, 4), TripCalendar.legs(u).map { it.nights })
    }
    @Test fun aWeeklyLunchAtHomeStaysHome() {
        fun tables(change: (TripEvent) -> TripEvent) = trips(listOf(out(), back(), change(ev("Lunch with Sam", at(2027, 1, 6, 13), at(2027, 1, 6, 14)))))[0].tables.size
        assertEquals(0, tables { it.copy(repeats = true) }); assertEquals(0, tables { it.copy(repeats = true, location = "Dubai") })
        assertEquals(1, tables { it }); assertEquals(1, tables { it.copy(repeats = true, location = "Rome") })
    }
}
