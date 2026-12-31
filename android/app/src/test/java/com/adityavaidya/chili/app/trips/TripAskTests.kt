package com.adityavaidya.chili.app.trips

import kotlin.test.*

/** The iPhone's TripAskTests, case for case. */
class TripAskTests {
    private val today = TripDay(2026, 12, 29)
    private fun day(y: Int, m: Int, d: Int) = TripDay(y, m, d)
    private fun ask(s: String) = TripAsk.read(s, today)
    private fun check(s: String, country: String?, city: String? = null, a: TripDay? = null, b: TripDay? = null) {
        val r = ask(s); assertEquals(country, r.country, s); assertEquals(city, r.city?.name, s); assertEquals(a, r.first, s); assertEquals(b, r.last, s)
    }
    @Test fun sentences() {
        check("I'm going to Italy next week. Make me a food trip.", "IT", null, day(2027, 1, 4), day(2027, 1, 10))
        check("Tokyo 3 to 10 January", "JP", "Tokyo", day(2027, 1, 3), day(2027, 1, 10))
        check("Lisbon Jan 3-10", "PT", "Lisbon", day(2027, 1, 3), day(2027, 1, 10))
        check("Paris this weekend", "FR", "Paris", day(2027, 1, 2), day(2027, 1, 3))
        check("Going to Japan for 5 days on Friday", "JP", null, day(2027, 1, 1), day(2027, 1, 5))
        check("Milan 30 January to 2 February", "IT", "Milan", day(2027, 1, 30), day(2027, 2, 2))
        check("London tomorrow for 3 nights", "GB", "London", day(2026, 12, 30), day(2027, 1, 2))
    }
    @Test fun everyCityNamed() {
        fun cities(s: String, vararg c: String) { val r = ask(s); assertEquals(c.toList(), if (r.cities.isEmpty()) listOf(r.city?.name ?: "") else r.cities.map { it.name }, s) }
        cities("New Delhi and Mumbai, 10 to 15 January", "Delhi", "Mumbai"); cities("Milan, Florence and Rome, 10 to 16 March", "Milan", "Florence", "Rome")
        cities("Florence & Siena then Rome in May", "Florence", "Siena", "Rome"); cities("a nice weekend in Paris", "Paris"); cities("Paris and Nice next week", "Paris", "Nice")
        cities("Paris and a nice dinner", "Paris"); cities("Take Florence to Rome tomorrow", "Rome"); cities("from Dubai to Milan, 10 to 13 March", "Milan"); cities("Rome instead of Milan", "Rome")
        cities("Lizbona i Porto w maju", "Lisbon", "Porto"); cities("Tokyo, Japan, 3 to 10 January", "Tokyo"); cities("Madrid y Barcelona en mayo", "Madrid", "Barcelona")
    }
    @Test fun otherLanguages() {
        check("Me voy a Italia la próxima semana", "IT", null, day(2027, 1, 4), day(2027, 1, 10)); check("Vou para o Japão de 3 a 10 de janeiro", "JP", null, day(2027, 1, 3), day(2027, 1, 10))
        check("Jadę do Włoch w przyszłym tygodniu", "IT", null, day(2027, 1, 4), day(2027, 1, 10)); check("Del 3 al 10 de enero en Sevilla", "ES", "Seville", day(2027, 1, 3), day(2027, 1, 10))
    }
    @Test fun againstTheTripTheyHave() {
        fun moved(s: String, n: Int) { val r = ask(s); assertEquals(n, r.shift, s); assertNull(r.grow, s); assertNull(r.length, s); assertNull(r.first, s) }
        fun longer(s: String, n: Int) { val r = ask(s); assertEquals(n, r.grow, s); assertNull(r.shift, s); assertNull(r.length, s) }
        moved("Start a day later", 1); moved("start two days earlier.", -2); moved("a week later", 7); moved("push it back two days", 2); moved("bring it forward a day", -1)
        moved("Empieza un día después", 1); moved("un día más tarde", 1); moved("dos días antes", -2)
        moved("Comece um dia depois", 1); moved("Começa um dia mais tarde", 1); moved("dois dias mais cedo", -2)
        moved("Zacznij dzień później", 1); moved("dwa dni wcześniej", -2); moved("przesuń o dzień", 1); moved("o jeden dzień później", 1)
        longer("a day longer", 1); longer("Two more days", 2); longer("add a day", 1); longer("another day please", 1); longer("a day shorter", -1); longer("one less day", -1)
        longer("come home a day later", 1); longer("end it a day earlier", -1)
        longer("un día más", 1); longer("dos días menos", -2); longer("vuelve un día antes", -1); longer("mais um dia", 1); longer("um dia a mais", 1); longer("volta um dia depois", 1)
        longer("dzień dłużej", 1); longer("dwa dni krócej", -2); longer("dodaj dzień", 1); longer("wracam dzień później", 1)
        for (s in listOf("Make it five days, or start a day later.", "Que sean cinco días, o empieza un día después.", "Que sejam cinco dias, ou comece um dia depois.", "Niech będzie pięć dni albo zacznij dzień później.")) { assertEquals(5, ask(s).length, s); assertEquals(1, ask(s).shift, s) }
        assertEquals(5, ask("Make it five days").length); assertEquals(1, ask("Make it one day").length); assertEquals(3, ask("three days, more coffee").length)
        for (s in listOf("Make it five days", "Italy for 5 days", "move the dinner", "more days")) { assertNull(ask(s).shift, s); assertNull(ask(s).grow, s) }
    }
    @Test fun missingThingsStayMissing() {
        check("Take me to Italy", "IT"); check("A food trip next week", null, null, day(2027, 1, 4), day(2027, 1, 10)); check("Italy in March", "IT")
        assertNull(ask("make me a food trip").country); assertEquals(5, ask("Italy for 5 days").length); assertNull(ask("Italy for 5 days").first)
    }
    private fun had(n: Int, cuisine: String, city: String, v: Int = 4, loved: List<String> = emptyList()) = (0 until n).map { TripTaste.Had("$cuisine$city$it", "x", cuisine, city, v, loved) }
    @Test fun tasteLevels() {
        val deep = TripTaste.read(had(25, "Italian", "Singapore") + had(12, "Pizza", "Dubai") + had(4, "Italian", "London") + had(9, "Japanese", "London"), "IT")
        assertEquals(TripTaste.Level.deep, deep.level); assertEquals(41, deep.count); assertEquals(listOf("Singapore", "Dubai", "London"), deep.cities)
        assertEquals(TripTaste.Level.some, TripTaste.read(had(25, "Italian", "Dubai", 3), "IT").level); assertEquals(TripTaste.Level.some, TripTaste.read(had(5, "Italian", "Dubai"), "IT").level)
        assertEquals(listOf("Tiramisu"), TripTaste.read(had(2, "Italian", "Dubai", loved = listOf("Tiramisu")), "IT").dishes); assertEquals(TripTaste(), TripTaste.read(had(9, "Japanese", "Dubai"), "IT"))
        assertEquals(1, TripTaste.read((0 until 5).flatMap { had(1, "Italian", "Dubai") }, "IT").count)
    }
    @Test fun startingTonight() {
        val today = day(2026, 12, 30)
        for ((s, last) in listOf("Milan tonight for three days" to day(2027, 1, 1), "Milán esta noche, tres días" to day(2027, 1, 1), "Milan tonight until Sunday" to day(2027, 1, 3), "I'm in Rome right now, leaving Sunday" to day(2027, 1, 3))) {
            val a = TripAsk.read(s, today); assertEquals(today, a.first, s); assertEquals(last, a.last, s)
        }
    }

    // Days in each city, and the server's reading.
    private val eve = TripDay(2026, 12, 31)
    @Test fun daysInEachCity() {
        for (s in listOf("I'm going to Dheli from 2nd to 14 and then going to Bombay till the 18th", "delhi 2-14 jan then bombay till 18")) {
            val a = TripAsk.read(s, eve); assertEquals(listOf("Delhi", "Mumbai"), a.cities.map { it.name }, s); assertEquals(listOf(12, 4), a.nights, s); assertEquals(day(2027, 1, 2), a.first, s); assertEquals(day(2027, 1, 18), a.last, s)
        }
        assertEquals(emptyList(), TripAsk.read("Milan and Rome, 10 to 16 March", eve).nights)
    }
    private fun said(s: String) = kotlinx.serialization.json.Json.decodeFromString<TripAsk.Said>(s)
    @Test fun whatTheServerMadeOfIt() {
        val two = said("""{"stops":[{"city":"Delhi","country":"IN","from":"2027-01-02","to":"2027-01-14","nights":0},{"city":"Mumbai","country":"IN","from":"2027-01-14","to":"2027-01-18","nights":0}],"from":"2027-01-02","to":"2027-01-18","days":0,"month":""}""")
        val a = TripAsk.read("dlhi 2nd to 14 bmbay til 18", eve).with(two, eve)
        assertEquals(listOf("Delhi", "Mumbai"), a.cities.map { it.name }); assertEquals(listOf(12, 4), a.nights); assertEquals(day(2027, 1, 18), a.last); assertTrue(a.isClear)
        // Nothing understood: the phone's own reading stands.
        val none = said("""{"stops":[],"from":"","to":"","days":0,"month":""}"""); val mine = TripAsk.read("Rome 3 to 6 March", eve); assertEquals(mine, mine.with(none, eve))
        // A place with no days: they're asked for, never made up.
        val b = TripAsk.read("somewhere in the boot", eve).with(said("""{"stops":[{"city":"","country":"IT","from":"","to":"","nights":0}],"from":"","to":"","days":0,"month":""}"""), eve)
        assertEquals("IT", b.country); assertNull(b.city); assertNull(b.first)
    }
    @Test fun twoCountriesAreNeverDroppedQuietly() {
        val a = TripAsk.read("Rome from 3 to 6 March, then Paris till the 9th", eve)
        assertEquals("Rome", a.city?.name); assertEquals(day(2027, 3, 3), a.first); assertEquals(day(2027, 3, 6), a.last); assertEquals(listOf("Paris"), a.others.map { it.name })
        val b = TripAsk.read("Milan 3 to 6 March, Rome till the 9th, then Paris till the 12th", eve)
        assertEquals(listOf("Milan", "Rome"), b.cities.map { it.name }); assertEquals(listOf(3, 3), b.nights); assertEquals(day(2027, 3, 9), b.last); assertEquals(listOf("Paris"), b.others.map { it.name })
        assertEquals(1, TripAsk.read("Rome and Paris, 3 to 9 March", eve).others.size); assertEquals(emptyList(), TripAsk.read("from Dubai to Milan, 10 to 13 March", eve).others); assertEquals(emptyList(), TripAsk.read("Delhi 2nd to 14 then Bombay till the 18th", eve).others)
        val c = TripAsk.read("mlan 10 to 14 feb back london 15th", eve).with(said("""{"stops":[{"city":"Milan","country":"IT","from":"2027-02-10","to":"2027-02-14","nights":0},{"city":"London","country":"GB","from":"2027-02-15","to":"","nights":0}],"from":"2027-02-10","to":"","days":0,"month":""}"""), eve)
        assertEquals("Milan", c.city?.name); assertEquals(day(2027, 2, 14), c.last); assertEquals(listOf("London"), c.others.map { it.name })
    }
    @Test fun peopleArentDays() {
        for (s in listOf("Goa with 4 friends 10-14 jan", "Goa for 2 people, 10 to 14 January", "3 of us to Goa 10-14 jan", "Goa 10-14 jan with 2 kids", "group of 6 to Goa 10-14 jan", "Goa con 4 amigos del 10 al 14 de enero", "Goa com 2 crianças de 10 a 14 de janeiro", "Goa od 10 do 14 stycznia, 4 osoby")) {
            val a = TripAsk.read(s, eve); assertEquals(day(2027, 1, 10), a.first, s); assertEquals(day(2027, 1, 14), a.last, s); assertFalse(a.unsure, s)
        }
    }
    @Test fun nightsStayWithTheirCity() {
        val a = TripAsk.read("London for 3 nights then Rome for 2", eve)
        assertEquals("London", a.city?.name); assertEquals(4, a.length); assertNull(a.first); assertEquals(listOf("Rome"), a.others.map { it.name })
        assertEquals(listOf(3, 2), TripAsk.read("Milan for 3 nights then Rome for 2", eve).nights); assertNull(TripAsk.read("Rome for a bit and 3 nights in Paris", eve).length)
        val b = TripAsk.read("Not Rome, Milan instead 3 to 6 March", eve)
        assertEquals("Milan", b.city?.name); assertEquals(emptyList(), b.cities); assertEquals(day(2027, 3, 3), b.first)
    }
}
