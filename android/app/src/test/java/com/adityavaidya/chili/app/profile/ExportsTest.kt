package com.adityavaidya.chili.app.profile

import com.adityavaidya.chili.core.Rating
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ExportsTest {
    /** As the iPhone writes one, with a visit this build can't read in it. */
    private val file = """{"kind":"chili-backup","version":1,"exportedAt":"2026-12-30T08:00:00Z","appVersion":"1.3.6",
        "visits":[{"id":"a","place":{"id":"p","name":"Kinoya","experience":"restaurant","cuisine":"Ramen","area":"Greens","price":"","lat":25.1,"lng":55.2,"city":"Dubai","country":"AE"},"visitDate":"2026-11-02T18:30:00Z","moment":"Dinner","rating":5,"vibes":["Loud"],"answers":{"q":"tonkotsu"},"note":"","with":["Ana"],"photoFiles":["x.jpg"],"videoFiles":[],"withIds":[],"day":"2026-11-02"},{"id":7}],
        "wantToGo":[],"lists":[{"id":"l","name":"Ramen","emoji":"","places":[]}],"rankings":{"AE|restaurant":["p"]},"settings":{"appearance":{"int":{"_0":1}}},"photos":{"x.jpg":"AAAA"}}"""

    @Test fun readsTheIPhonesFile() {
        val b = BackupFile.parse(file)!!
        assertEquals(1, b.visits.size); assertEquals(Rating.Obsessed, b.visits[0].rating); assertEquals("Kinoya", b.visits[0].place.name)
        assertEquals(listOf("p"), b.rankings["AE|restaurant"]); assertEquals(1, b.lists.size); assertEquals("AAAA", b.photos["x.jpg"]); assertEquals(setOf("appearance"), b.settings.keys)
    }
    @Test fun refusesAnythingElse() { assertNull(BackupFile.parse("{}")); assertNull(BackupFile.parse("hello")) }
    @Test fun cellsAreSafeInASpreadsheet() {
        assertEquals("'=1+1", SpotsExport.cell("=1+1")); assertEquals("\"a, \"\"b\"\"\"", SpotsExport.cell("a, \"b\"")); assertEquals("plain", SpotsExport.cell("plain"))
    }
    @Test fun aRowPerVisit() { val r = SpotsExport.row(BackupFile.parse(file)!!.visits[0]); assertEquals(SpotsExport.headers.size, r.size); assertEquals("2026-11-02", r[0]); assertEquals("25.100000", r[14]) }
}
