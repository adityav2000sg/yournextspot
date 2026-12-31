package com.adityavaidya.chili.app.past

import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.ListTier
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.kit.map.ApplePlace
import java.io.ByteArrayOutputStream
import java.time.LocalDate
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import org.junit.Assert.*
import org.junit.Test

/** Lists brought in: what each line, file and screenshot is read as. */
class ListImportTests {
    private fun names(t: String) = HistoryImport.fromText(t).map { it.query }

    @Test fun aNotesListKeepsNamesAndDropsTheRest() {
        assertEquals(listOf("Dishoom", "Prufrock Coffee", "Attaboy, Lower East Side", "Burnt Ends Dempsey", "3 Fils", "11 Madison Park", "Padella"),
            names("Cafés in London:\n- Dishoom\n1. Prufrock Coffee - get the flat white with oat\n• Attaboy, Lower East Side\n[x] Burnt Ends - Dempsey\n3 Fils\n11 Madison Park\n🍝 Padella ⭐️\n4.5 (1,204)\n$$ · Italian\nClosed · Opens 9 am\n212 reviews\n12 Baker Street\ndishoom\nwe went here for my birthday and it was really lovely\nhttps://example.com/x"))
    }
    @Test fun mapLinksSayTheNameAndTheSpot() {
        val g = HistoryImport.fromText("https://www.google.com/maps/place/Burnt+Ends/@1.2834,103.8607,17z/data=!3d1.28!4d103.84").single()
        assertEquals("Burnt Ends", g.query); assertEquals(1.28 to 103.84, g.near)
        val a = HistoryImport.fromText("https://maps.apple.com/place?name=Burnt%20Ends&coordinate=1.2834,103.8607").single()
        assertEquals("Burnt Ends", a.query); assertEquals(1.2834 to 103.8607, a.near)
        assertNull(HistoryImport.nameFromAppleURL("https://maps.apple.com/?q=1.28,103.84"))
        assertEquals(setOf("https://maps.apple/p/abc", "https://maps.app.goo.gl/xyz"), HistoryImport.toOpen("see https://maps.apple/p/abc, and https://maps.app.goo.gl/xyz and https://maps.apple.com/?q=Zuma").toSet())
    }
    @Test fun takeoutFiles() {
        val csv = "Title,Note,URL,Comment\n\"Zuma, Dubai\",,https://www.google.com/maps/place/Zuma/data=!3d25.21!4d55.28,\n,,https://www.google.com/maps/place/Orfali+Bros/,\n"
        assertEquals(listOf("Zuma, Dubai", "Orfali Bros"), HistoryImport.fromFile(csv.toByteArray(), "Want to go.csv").map { it.query })
        val j = """{"features":[{"geometry":{"coordinates":[55.28,25.21]},"properties":{"location":{"name":"Zuma"}}},{"geometry":{"coordinates":[0,0]},"properties":{"Title":"Nobu"}}]}"""
        val l = HistoryImport.fromFile(j.toByteArray(), "Saved Places.json"); assertEquals(25.21 to 55.28, l[0].near); assertNull(l[1].near)
    }
    @Test fun beliScoresAndOrder() {
        fun r(t: String, left: Double, y: Double, tall: Double = 0.02) = HistoryImport.Read(t, left, y - tall / 2, y + tall / 2)
        val l = HistoryImport.beli(listOf(listOf(r("9:41", 0.1, 0.03), r("Been", 0.1, 0.12), r("Lilia", 0.1, 0.3), r("9.4", 0.8, 0.31), r("Italian · Williamsburg", 0.1, 0.33, 0.012), r("Joe's Pizza", 0.1, 0.4), r("6,8", 0.8, 0.4)), listOf(r("Joe's Pizza", 0.1, 0.2), r("Diner Bar", 0.1, 0.5))))
        assertEquals(listOf("Lilia", "Joe's Pizza", "Diner Bar"), l.map { it.query }); assertEquals(listOf(Rating.Obsessed, Rating.Solid, null), l.map { it.verdict }); assertEquals(listOf(0, 1, 2), l.map { it.order })
        val c = HistoryImport.beliRows(HistoryImport.csvRows("Name,Score,City\nLilia,9.4,New York\nNobu,,Dubai"))!!
        assertEquals("Lilia New York", c[0].query); assertEquals(false, c[1].been); assertNull(HistoryImport.beliRows(listOf(listOf("Name", "Price"))))
    }
    @Test fun aSpreadsheetWithTabs() {
        val out = ByteArrayOutputStream(); ZipOutputStream(out).use { z -> fun add(n: String, t: String) { z.putNextEntry(ZipEntry(n)); z.write(t.toByteArray()); z.closeEntry() }
            add("xl/workbook.xml", """<workbook xmlns:r="r"><sheets><sheet name="Bars" sheetId="1" r:id="rId1"/></sheets></workbook>""")
            add("xl/_rels/workbook.xml.rels", """<Relationships><Relationship Id="rId1" Target="worksheets/one.xml"/></Relationships>""")
            add("xl/sharedStrings.xml", "<sst><si><t>Name</t></si><si><t>Price</t></si><si><t>Tier</t></si><si><t>Native (Singapore ⭐️)</t></si><si><t>Landmark Celebration</t></si><si><t>Review</t></si></sst>")
            add("xl/worksheets/one.xml", """<worksheet><sheetData><row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c><c r="D1" t="s"><v>5</v></c></row><row><c r="A2" t="s"><v>3</v></c><c r="C2" t="s"><v>4</v></c><c r="D2"><v>8</v></c></row><row><c r="A3" t="inlineStr"><is><t>Gone Bar</t></is></c><c r="D3" t="inlineStr"><is><t>CLOSED FOR GOOD</t></is></c></row></sheetData></worksheet>""") }
        val c = SheetImport.candidates(SheetImport.sheets(out.toByteArray())).single()
        assertEquals("Native", c.query); assertEquals(Experience.Bar, c.kind); assertEquals(ListTier.Celebration, c.tier); assertEquals(true, c.been); assertNull(c.price)
        assertEquals("$$$", SheetImport.price("$$$")); assertNull(SheetImport.price("45787")); assertEquals(28, SheetImport.column("AC12")); assertTrue(SheetImport.sheets("not a zip".toByteArray()).isEmpty())
    }
    @Test fun timelineInItsThreeShapes() {
        val android = """{"semanticSegments":[{"startTime":"2025-03-14T20:05:00.000+09:00","endTime":"2025-03-14T21:30:00.000+09:00","visit":{"topCandidate":{"placeId":"a","semanticType":"UNKNOWN","placeLocation":{"latLng":"35.6581°, 139.7017°"}}}},{"startTime":"2025-03-14T13:05:00.000+09:00","endTime":"2025-03-14T13:50:00.000+09:00","visit":{"topCandidate":{"placeId":"a","placeLocation":{"latLng":"35.6581°, 139.7017°"}}}},{"startTime":"2025-03-15T13:05:00.000+09:00","endTime":"2025-03-15T13:08:00.000+09:00","visit":{"topCandidate":{"placeId":"b","placeLocation":{"latLng":"35.6°, 139.7°"}}}},{"startTime":"2025-03-15T20:05:00.000+09:00","visit":{"topCandidate":{"placeId":"h","semanticType":"INFERRED_HOME","placeLocation":{"latLng":"35.6°, 139.7°"}}}}]}"""
        val (from, stops) = TimelineImport.stops(android.toByteArray())!!; assertEquals(TimelineImport.Source.Timeline, from); assertEquals(2, stops.size)
        val c = TimelineImport.candidates(stops).single(); assertEquals(listOf(ImportStamp(LocalDate.of(2025, 3, 14), 13)), c.stamps); assertTrue(c.foodOnly && c.query.isEmpty())
        val phone = """[{"startTime":"2025-03-14T20:05:00.000+04:00","visit":{"topCandidate":{"placeID":"a","placeLocation":"geo:25.21,55.28"}}},{"timelinePath":[]}]"""
        assertEquals(20, TimelineImport.stops(phone.toByteArray())!!.second.single().local.hour)
        val old = """{"timelineObjects":[{"placeVisit":{"location":{"latitudeE7":252100000,"longitudeE7":552800000,"name":"Zuma","placeId":"z"},"duration":{"startTimestamp":"2020-01-02T16:00:00Z","endTimestamp":"2020-01-02T18:00:00Z"}}}]}"""
        assertEquals("Zuma", TimelineImport.stops(old.toByteArray())!!.second.single().name)
        assertNull(TimelineImport.stops("""{"features":[]}""".toByteArray())); assertNull(TimelineImport.stops("nope".toByteArray()))
    }
    @Test fun swarmCheckIns() {
        val j = """{"items":[{"createdAt":"2019-05-08 11:23:42.000000","timeZoneOffset":240,"venue":{"id":"v","name":"Tom & Serg"},"lat":25.14,"lng":55.22}]}"""
        val (from, l) = TimelineImport.stops(j.toByteArray())!!; assertEquals(TimelineImport.Source.Swarm, from); assertEquals(15, l.single().local.hour)
        assertEquals("Tom & Serg", TimelineImport.stops(HistoryImport.csvRows("venue,lat,lng,date\nTom & Serg,25.14,55.22,2019-05-08"))!!.single().name)
    }
    @Test fun onlyAPlaceOnItsOwnAtTheDoorIsSure() {
        assertTrue(TimelineImport.onlyOne(listOf(12.0, 140.0))); assertFalse(TimelineImport.onlyOne(listOf(12.0, 60.0))); assertFalse(TimelineImport.onlyOne(listOf(55.0))); assertFalse(TimelineImport.onlyOne(emptyList()))
    }
    @Test fun theAddressWrittenDownDecides() {
        val a = ApplePlace(name = "Burnt Ends", address = "20 Teck Lim Road, Singapore 088391", category = "Restaurant"); val b = ApplePlace(name = "Burnt Ends", address = "7 Dempsey Road, Singapore 249671", category = "Restaurant")
        val c = ImportCandidate("Burnt Ends", address = "7 Dempsey Rd, #01-02, Singapore 249671"); assertEquals(b, HistoryImport.rank(listOf(a, b), c).first()); assertFalse(HistoryImport.at(c.address!!, a))
        assertTrue(HistoryImport.sameName("Marina Social", ApplePlace(name = "Marina Social"))); assertFalse(HistoryImport.sameName("Marina", ApplePlace(name = "Marina Social")))
    }
    @Test fun daysJoinWithoutRepeating() {
        val d = LocalDate.of(2025, 1, 2); assertEquals(listOf(ImportStamp(d.plusDays(1), 9), ImportStamp(d, 13)), TimelineImport.merge(listOf(ImportStamp(d, 20)), listOf(ImportStamp(d, 13), ImportStamp(d.plusDays(1), 9))))
    }
}
