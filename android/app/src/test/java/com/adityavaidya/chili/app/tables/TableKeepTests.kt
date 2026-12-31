package com.adityavaidya.chili.app.tables

import com.adityavaidya.chili.app.trips.TripDay
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.Place
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Test

/** A table is written on the phone and must read back the same, with its hour on the wall there. */
class TableKeepTests {
    private val place = Place(id = "p1", name = "Trèsind", city = "Dubai", country = "AE", lat = 25.1, lng = 55.2)
    @Test fun aTableComesBackAsItWas() {
        val t = BookedTable("a", place, TableWant(TripDay(2027, 1, 9), 20 * 60 + 30, 4), "Asia/Dubai")
        val back = Api.json.decodeFromString<BookedTable>(Api.json.encodeToString(t))
        assertEquals(t, back); assertEquals("2027-01-09T16:30:00Z", back.date.toString()); assertEquals("2027-01-09T18:30:00Z", back.ends.toString())
    }
    @Test fun oneWithNoHourYetKeepsItsGaps() { val w = TableWant(TripDay(2027, 1, 9)); assertEquals(w, Api.json.decodeFromString<TableWant>(Api.json.encodeToString(w))) }
}
