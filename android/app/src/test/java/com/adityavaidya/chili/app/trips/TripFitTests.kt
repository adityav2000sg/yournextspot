package com.adityavaidya.chili.app.trips

import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.ZonedDateTime
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlin.test.*

/** Days that fit the clock and the calendar. The iPhone's TripFitTests, case for case. */
class TripFitTests {
    private val dubai = ZoneId.of("Asia/Dubai"); private val india = ZoneId.of("Asia/Kolkata")
    private val mumbai = TripCity("Mumbai", "IN", 19.0, 72.83)
    private val taj = TripPoint(18.9217, 72.8330); private val bkc = TripPoint(19.0660, 72.8650); private val mid = TripPoint(19.0, 72.83); private val home = TripPoint(25.2, 55.27)
    private val M = TripSlot.morning; private val L = TripSlot.lunch; private val A = TripSlot.afternoon; private val E = TripSlot.evening; private val N = TripSlot.late
    private fun jan(d: Int) = TripDay(2027, 1, d)
    private fun at(d: Int, h: Double) = jan(d).at(h, india)
    private fun at(d: Int, h: Int) = at(d, h.toDouble())
    private fun spot(id: String, kind: String, p: TripPoint, score: Double = 5.0, north: Double = 0.0, name: String = id) = TripSpot(id, name, kind, p.lat + north / 111, p.lng + 0.002, listOf(TripSpot.Vote("guide", "x")), score)
    private val pool get() = (0 until 12).flatMap { listOf(spot("r$it", "restaurant", mid, 9.0), spot("c$it", "coffee", mid, 9.0), spot("b$it", "bar", mid, 9.0)) } +
        listOf(spot("cafe by taj", "coffee", taj, 4.0, 0.5), spot("bar by taj", "bar", taj, 4.0, 0.4), spot("lunch by taj", "restaurant", taj, 4.0, 0.3), spot("lunch by bkc", "restaurant", bkc, 4.0, 0.6), spot("cafe by bkc", "coffee", bkc, 4.0, 0.6))
    private fun trip(a: Int, b: Int, tables: List<TripTable> = emptyList(), busy: List<TripBusy> = emptyList()) =
        TripFound("IN", jan(a), jan(b), cities = listOf(mumbai), tables = tables, busy = busy, nights = (a until maxOf(b, a + 1)).associate { jan(it) to mumbai })
    private fun plan(t: TripFound, now: Instant, here: TripPoint? = null, p: List<TripSpot>? = null, w: TripDays.Wants = TripDays.Wants()) = TripDays.plan(t, mapOf(mumbai to (p ?: pool)), wants = w, now = now, home = dubai, here = here)
    private fun dinner(d: Int, h: Double = 20.0, at: TripPoint? = null, id: String = "dinner", long: Double = 2.0) = TripTable(id, "Dinner with the board", at(d, h), at(d, h + long), null, at?.lat, at?.lng)
    private fun meeting(d: Int, a: Double, b: Double, at: TripPoint? = null, id: String = "m") = TripBusy(id, at(d, a), at(d, b), "Pitch", at?.lat, at?.lng)
    private fun slots(p: TripDayPlan?) = p?.meals?.map { it.slot } ?: emptyList()
    private fun clock(m: TripMeal?): Double? = m?.at?.let { val z = ZonedDateTime.ofInstant(it, india); z.hour + z.minute / 60.0 }
    private fun TripDayPlan.meal(s: TripSlot) = meals.first { it.slot == s }
    private fun ids(p: List<TripDayPlan>) = p.flatMap { it.meals }.mapNotNull { it.spot?.id }

    @Test fun madeAtFiveItStartsWithDinnerTonight() { val p = plan(trip(4, 6), at(4, 17)); assertEquals(listOf(E), slots(p[0])); assertEquals(19.5, clock(p[0].meals[0])); assertEquals(listOf(M, L, E), slots(p[1])) }
    @Test fun anyHourOfTheDay() {
        for ((h, s) in listOf(0.5 to listOf(M, L, E), 7.0 to listOf(M, L, E), 10.25 to listOf(M, L, E), 11.0 to listOf(L, E), 13.75 to listOf(L, E), 14.25 to listOf(E), 20.5 to listOf(E), 21.75 to listOf(E), 22.75 to emptyList(), 23.9 to emptyList())) {
            val p = plan(trip(4, 6), at(4, h)); assertEquals(s, slots(p[0]), "at $h"); for (m in p[0].meals) assertTrue(m.at!! >= at(4, h).adding(1800.0), "at $h")
        }
    }
    @Test fun lateTonightIsADrink() { val m = plan(trip(4, 6), at(4, 21.75))[0].meals.first(); assertEquals("bar", m.spot?.kind); assertEquals(22.25, clock(m)) }
    @Test fun aOneDayTripMadeThatAfternoon() { assertEquals(listOf(E), slots(plan(trip(4, 4), at(4, 17)).first())); assertEquals(listOf(M, L, E), slots(plan(trip(14, 16), at(4, 17))[0])) }
    @Test fun tonightStartsFromWhereTheyAre() {
        assertEquals("lunch by bkc", plan(trip(4, 6), at(4, 18), bkc)[0].meals.first().spot?.id)
        assertNotEquals("lunch by bkc", plan(trip(4, 6), at(4, 18), home)[0].meals.first().spot?.id); assertNotEquals("lunch by bkc", plan(trip(4, 6), at(4, 15), bkc)[0].meals.first().spot?.id)
    }
    @Test fun aBookedDinnerGetsACafeBesideItAndNoSecondDinner() {
        val p = plan(trip(4, 6, listOf(dinner(5, at = taj))), at(4, 9))[1]; assertEquals(listOf(M, L, A, E), slots(p)); val c = p.meals[2]
        assertEquals("cafe by taj", c.spot?.id); assertEquals(18.0, clock(c)); assertEquals("dinner", c.near?.event); assertEquals(true, c.near?.before); assertEquals(9, c.near?.walk); assertNull(p.meals[3].spot)
    }
    @Test fun aBookedLunchGetsCoffeeAfterIt() {
        val p = plan(trip(4, 6, listOf(dinner(5, 13.0, taj, long = 1.5))), at(4, 9))[1]; assertEquals(listOf(M, L, A, E), slots(p)); assertEquals("cafe by taj", p.meals[2].spot?.id); assertEquals(false, p.meals[2].near?.before); assertEquals(15.0, clock(p.meals[2]))
    }
    @Test fun noCafeNearbyMeansNoneIsClaimed() { assertEquals(listOf(M, L, E), slots(plan(trip(4, 6, listOf(dinner(5, at = taj))), at(4, 9), p = pool.filter { it.id != "cafe by taj" })[1])) }
    @Test fun aDinnerWithNoPlaceIsStillKept() {
        val t = trip(4, 6, listOf(dinner(5))); val p = plan(t, at(4, 9))[1]; assertEquals(listOf(M, L, E), slots(p)); assertNull(p.meals[2].spot)
        assertEquals("cafe by taj", plan(t.copy(placed = mapOf("dinner" to taj)), at(4, 9))[1].meals[2].spot?.id)
    }
    @Test fun lunchIsWhereTheMeetingWas() { val l = plan(trip(4, 6, busy = listOf(meeting(5, 10.0, 12.0, bkc))), at(4, 9))[1].meal(L); assertEquals("lunch by bkc", l.spot?.id); assertEquals("m", l.near?.event); assertEquals(false, l.near?.before); assertEquals(13.0, clock(l)) }
    @Test fun dinnerBeforeAShow() { val m = plan(trip(4, 6, busy = listOf(meeting(5, 19.5, 22.0, taj))), at(4, 9))[1].meal(E); assertEquals("lunch by taj", m.spot?.id); assertEquals(18.0, clock(m)); assertEquals(true, m.near?.before) }
    @Test fun aDrinkAfterALongEvening() { val m = plan(trip(4, 6, busy = listOf(meeting(5, 17.0, 21.0, taj))), at(4, 9))[1].meal(E); assertEquals("bar by taj", m.spot?.id); assertEquals(21.5, clock(m)) }
    @Test fun nothingEverOverlaps() {
        for (i in 0 until 30) for (n in listOf(0.5, 1.0, 2.0, 4.0)) {
            val a = 7 + i * 0.5; val b = meeting(5, a, a + n, bkc); val p = plan(trip(4, 6, listOf(dinner(5, at = taj)), listOf(b)), at(5, 9.4))[1]
            for (m in p.meals) { val s = m.at ?: continue; assertTrue(s > at(5, 9.4)); assertFalse(s < b.end && s.adding(TripFit.window(if (m.slot == E) N else m.slot).length * 3600) > b.start, "$a for $n") }
            val times = p.meals.mapNotNull { it.booked?.at ?: it.at }; assertEquals(times.sorted(), times, "out of order at $a for $n")
        }
    }
    @Test fun theOfficeAtHomeIsntNearby() { val p = plan(trip(4, 6, busy = listOf(meeting(5, 11.5, 15.0, home))), at(4, 9))[1]; assertEquals(listOf(M, L, E), slots(p)); assertNull(p.fixed) }
    private fun ev(t: String, a: Instant, b: Instant, place: String = "", free: Boolean = false, shared: Boolean = false) = TripEvent(t, t, place, start = a, end = b, shared = shared, free = free)
    @Test fun datesTheySaidStillGetTheirCalendar() {
        val r = TripCalendar.read(listOf(ev("Dinner with the board", at(5, 20), at(5, 22), "Taj Mahal Palace, Mumbai"), ev("Pitch", at(5, 10), at(5, 12)), ev("Dentist", at(20, 10), at(20, 11)), ev("Hold", at(5, 13), at(5, 14), free = true),
            ev("Arsenal v Spurs", at(5, 13), at(5, 15), shared = true), ev("Drinks with Sam", at(4, 18), at(4, 19)), ev("Coffee with Ana", at(4, 16), at(4, 16.5)), ev("Table at Cafe Mondegar", at(4, 13), at(4, 14))), dubai)
        val t = TripCalendar.attach(r, trip(4, 6), dubai)
        assertEquals(setOf("Dinner with the board", "Table at Cafe Mondegar"), t.tables.map { it.id }.toSet()); assertEquals(setOf("Pitch", "Drinks with Sam", "Coffee with Ana"), t.busy.map { it.name }.toSet())
        assertNotNull(plan(t, at(3, 9))[0].meals.last().spot)
    }
    @Test fun whatCameInAfterwards() {
        val days = plan(trip(4, 6), at(4, 9)); val t = trip(4, 6, listOf(dinner(5, at = taj))); val c = TripFit.clashes(days, t, at(4, 12), dubai)
        assertEquals(listOf(jan(5)), c.map { it.day }); assertEquals("dinner", c.first().event.id)
        assertEquals(emptyList(), TripFit.clashes(plan(t, at(4, 9)), t, at(4, 12), dubai)); assertEquals(emptyList(), TripFit.clashes(days, t, at(6, 12), dubai))
    }
    @Test fun nothingOfTheCalendarIsInWhatGoesUp() {
        val days = plan(trip(4, 6, listOf(dinner(5, at = taj, id = "secret-id")), listOf(meeting(5, 10.0, 12.0, bkc, "other-id"), meeting(4, 14.0, 15.0, bkc, "third-id"))), at(4, 9))
        val j = Json { explicitNulls = false }; val kept = j.encodeToString(days); val sent = j.encodeToString(days.map { it.withoutCalendar })
        for (w in listOf("secret-id", "other-id", "third-id", "Dinner with the board", "Pitch", "18.9217", "19.066", "72.865", "\"near\"", "\"fixed\"", "booked")) assertFalse(w in sent, w)
        assertTrue("Dinner with the board" in kept); assertEquals(days.flatMap { it.meals }.mapNotNull { it.spot }, days.map { it.withoutCalendar }.flatMap { it.meals }.mapNotNull { it.spot })
        assertEquals(days, j.decodeFromString<List<TripDayPlan>>(kept))
    }
    @Test fun aConferenceFromNineGetsACafeOnTheWayIn() { val d = plan(trip(5, 6, busy = listOf(meeting(5, 9.0, 17.0, bkc))), at(1, 9)).first(); val c = d.meal(M); assertEquals("cafe by bkc", c.spot?.id); assertEquals(7.75, clock(c)); assertEquals(true, c.near?.before); assertFalse(L in slots(d)) }
    @Test fun anEarlyConferenceGetsACafeOnTheWayOut() { val c = plan(trip(5, 6, busy = listOf(meeting(5, 8.0, 15.5, bkc))), at(1, 9)).first().meal(A); assertEquals("cafe by bkc", c.spot?.id); assertEquals(16.0, clock(c)); assertEquals(false, c.near?.before) }
    @Test fun aConferenceAtElevenDoesNotGetTwoCoffees() { assertEquals(listOf("cafe by bkc"), plan(trip(5, 6, busy = listOf(meeting(5, 11.5, 16.0, bkc))), at(1, 9)).first().meals.mapNotNull { it.spot }.filter { it.kind == "coffee" }.map { it.id }) }
    @Test fun anAllDayConferenceDrawsCoffeeAndLunchButTakesNoTime() {
        val r = TripCalendar.read(listOf(TripEvent("conf", "Design conference", start = jan(5).at(0.0, dubai), end = jan(7).at(0.0, dubai), allDay = true, lat = bkc.lat, lng = bkc.lng, free = true)), dubai)
        assertEquals(listOf(jan(5), jan(6)), r.busy.first().days); val p = plan(TripCalendar.attach(r, trip(5, 8), dubai), at(1, 9)); assertEquals(listOf(M, L, E), slots(p.first()))
        assertEquals(listOf<String?>("cafe by bkc", "lunch by bkc"), p.first().meals.take(2).map { it.spot?.id }); assertNotNull(p.first().meals.first().near); assertNull(p.first().meals.last().near)
        assertTrue(p.first { it.day == jan(7) }.meals.all { it.near == null })
    }
    @Test fun anAllDayNoteWithNoPinIsNotAPlace() { assertTrue(TripCalendar.read(listOf(TripEvent("b", "Mum's birthday", start = jan(5).at(0.0, dubai), end = jan(6).at(0.0, dubai), allDay = true)), dubai).busy.isEmpty()) }
    @Test fun theFirstCoffeeIsNearTheHotel() {
        val p = plan(trip(5, 7).copy(stays = listOf(TripStay("h", "Hotel", mumbai, jan(5), jan(7), taj.lat, taj.lng))), at(1, 9)); fun coffee(d: Int) = p.first { it.day == jan(d) }.meals.firstOrNull { it.slot == M }
        assertNull(coffee(5)?.near); assertEquals("cafe by taj", coffee(6)?.spot?.id); assertEquals("h", coffee(6)?.near?.event); assertNull(p.first { it.day == jan(6) }.meals.last().near)
        assertTrue(p.map { it.withoutCalendar }.all { d -> d.fixed == null && d.meals.all { it.near == null } })
    }
    @Test fun onlyWhatTheyWant() {
        val w = TripDays.Wants(slots = setOf(E, N)); val p = plan(trip(5, 6), at(1, 9), w = w).first(); assertEquals(listOf(E, N), slots(p)); assertEquals("bar", p.meals.last().spot?.kind); assertEquals(21.5, clock(p.meals.last()))
        assertEquals(listOf(L, E), slots(plan(trip(5, 6, listOf(dinner(5, at = taj))), at(1, 9), w = TripDays.Wants(slots = setOf(L))).first()))
        val q = plan(trip(5, 6), at(5, 21), w = w).first(); assertEquals(1, q.meals.size); assertEquals("bar", q.meals.first().spot?.kind)
    }
    @Test fun theirOwnHabitsAnswerFirst() {
        assertEquals(TripSlot.everyDay.toSet(), TripDays.usual(listOf(E))); assertEquals(setOf(L, E, N), TripDays.usual(List(10) { E } + List(5) { N } + M)); assertEquals(setOf(M, L, E), TripDays.usual(List(6) { A } + List(6) { L }))
    }
    @Test fun swapsAreTheSameKindAndNew() {
        val p = plan(trip(5, 7), at(1, 9)); val o = TripDays.swaps(p[0].meals.last(), p[0].day, p, TripDays.spare(mapOf(mumbai to pool), p)); val used = ids(p).toSet(); assertTrue(o.size >= 3); assertTrue(o.all { it.kind == "restaurant" && it.id !in used })
    }
    @Test fun aSwapBesideADinnerStaysBesideIt() {
        val p = plan(trip(5, 6, listOf(dinner(5, at = taj))), at(1, 9)); val m = p[0].meal(A); val near = spot("second cafe by taj", "coffee", taj, 3.0, 0.6)
        assertEquals(near.id, TripDays.swaps(m, p[0].day, p, pool + near).first().id); val q = TripDays.swapped(p, p[0].day, m.id, near); val n = q[0].meal(A)
        assertEquals(near.id, n.spot?.id); assertEquals(m.at, n.at); assertEquals("dinner", n.near?.event); assertNull(TripDays.swapped(p, p[0].day, m.id, spot("far", "coffee", bkc))[0].meal(A).near)
        assertEquals(p.drop(1), q.drop(1)); assertFalse(TripDays.same(p, q))
    }
    @Test fun aPlaceShutThatDayIsNoSwap() { val p = plan(trip(5, 6), at(1, 9)); assertFalse(TripDays.swaps(p[0].meals.last(), p[0].day, p, listOf(spot("shut", "restaurant", mid, 99.0).copy(closed = setOf(jan(5).weekday)))).any { it.id == "shut" }) }
    @Test fun aNewTimeIsNotANewPlan() { val was = plan(trip(5, 6), at(1, 9)); val p = was.mapIndexed { i, d -> if (i > 0) d else d.copy(meals = d.meals.mapIndexed { k, m -> if (k > 0) m else m.copy(at = m.at?.adding(900.0)) }) }; assertNotEquals(was, p); assertTrue(TripDays.same(p, was)) }
    @Test fun movingANight() {
        val delhi = TripCity("Delhi", "IN", 28.6, 77.2); val t = trip(4, 7).let { it.copy(nights = it.nights + (jan(6) to delhi), cities = it.cities + delhi) }; fun legs(x: TripFound) = TripCalendar.legs(x).map { it.nights }
        assertEquals(listOf(2, 1), legs(t)); val less = TripCalendar.move(t, 0, -1); assertEquals(listOf(1, 2), legs(less)); assertEquals(listOf(2, 1), legs(TripCalendar.move(t, 0, 5))); assertEquals(listOf(2, 1), legs(TripCalendar.move(less, 0, 9))); assertEquals(listOf(1, 2), legs(TripCalendar.move(t, 0, -9)))
    }
    @Test fun theHotelOnTheirDatesStartsTheMornings() {
        val p = plan(TripCalendar.attach(TripCalendar.Read(stays = listOf(TripStay("h", "The Taj", mumbai, jan(5), jan(8), taj.lat, taj.lng))), trip(5, 8), dubai), at(1, 9)); assertEquals("cafe by taj", p[1].meals.first().spot?.id); assertEquals("h", p[1].meals.first().near?.event)
    }
    @Test fun onePlaceUnderTwoNamesIsThereOnce() {
        val a = spot("a", "restaurant", mid, 20.0, name = "Trattoria Trippa"); val b = spot("b", "restaurant", mid, 19.0, 0.1, "Trippa"); val p = plan(trip(5, 7), at(1, 9), p = pool + a + b); assertTrue("a" in ids(p)); assertFalse("b" in ids(p))
        val day = p.first { d -> d.meals.any { it.spot?.id == "a" } }; assertFalse(TripDays.swaps(day.meals.first { it.spot?.id == "a" }, day.day, p, listOf(b)).any { it.id == "b" })
        assertFalse(TripDays.twins("Trippa", 19.0, 72.83, "Trippa", 19.02, 72.83)); assertFalse(TripDays.twins("Bar Basso", 19.0, 72.83, "Bar Luce", 19.0, 72.83)); assertFalse(TripDays.twins("The Coffee Bar", 19.0, 72.83, "Restaurant", 19.0, 72.83)); assertTrue(TripDays.twins("Café Loste", 19.0, 72.83, "Loste Cafe", 19.0, 72.83))
    }
    @Test fun aPhoneOnAnotherClockIsNotThereYet() {
        val now = at(4, 17); assertEquals(now, TripFit.there(now, india, india, null)); assertEquals(4.5 * 3600, TripFit.there(now, dubai, india, null).since(now)); assertEquals(now, TripFit.there(now, dubai, india, now))
        assertEquals(6.0 * 3600, TripFit.there(now, ZoneOffset.ofHours(-8), ZoneOffset.ofHours(13), null).since(now))
    }
    @Test fun theCafeBesideADinnerIsReallyClose() { assertEquals("cafe by taj", plan(trip(5, 6, listOf(dinner(5, at = taj))), at(1, 9), p = pool + spot("famous", "coffee", taj, 30.0, 3.5))[0].meal(A).spot?.id) }
    @Test fun aDinnerBookedLaterIsNews() {
        val days = plan(trip(5, 7), at(1, 9)); val r = TripCalendar.Read(tables = listOf(dinner(6, at = taj))); fun news(d: List<TripDayPlan>, now: Instant) = TripFit.news(d, r, now = now, home = dubai).map { it.event.id }
        assertEquals(listOf("dinner"), news(days, at(1, 9))); assertEquals(listOf("dinner"), TripFit.live(days, r, home = dubai)[jan(6)]?.map { it.id }); assertEquals(emptyList(), TripFit.live(days, r, home = dubai)[jan(5)])
        assertEquals(emptyList(), news(plan(trip(5, 7, listOf(dinner(6, at = taj))), at(1, 9)), at(1, 9))); assertEquals(emptyList(), news(days, at(6, 21)))
    }
    @Test fun aMeetingOverLunchIsNewsAndAnEarlyOneIsNot() {
        val days = plan(trip(5, 7), at(1, 9)); fun news(b: TripBusy) = TripFit.news(days, TripCalendar.Read(busy = listOf(b)), now = at(1, 9), home = dubai).map { it.event.id }
        assertEquals(listOf("m"), news(meeting(6, 12.5, 14.0))); assertEquals(emptyList(), news(meeting(6, 7.0, 7.5))); assertEquals(emptyList(), news(meeting(6, 12.5, 14.0, home)))
    }
    @Test fun aMonthInWeeks() {
        val j = TripFit.weeks(TripDay(2027, 1, 9), 2); assertEquals(5, j.size); assertTrue(j.all { it.size == 7 }); assertEquals(listOf(null, null, null, null, jan(1), jan(2), jan(3)), j[0]); assertEquals(jan(31), j[4][6])
        assertEquals(4, TripFit.weeks(TripDay(2027, 2, 1), 2).size); assertEquals(6, TripFit.weeks(jan(1), 1).size); assertEquals(listOf(2, 3, 4, 5, 6, 7, 1), TripFit.weekdays(2)); assertEquals(7, TripFit.weekdays(7).first())
        assertEquals(TripDay(2026, 12, 1), TripFit.month(jan(1), -1)); assertEquals(jan(1), TripFit.month(TripDay(2026, 12, 1), 1))
    }
    @Test fun thingsAtTheSameTimeStandSideBySide() {
        fun l(vararg a: Pair<Int, Int>) = TripFit.lanes(a.map { it.first.toDouble() to it.second.toDouble() }).map { "${it.lane}/${it.of}" }
        assertEquals(emptyList(), l()); assertEquals(listOf("0/1", "0/1", "0/1"), l(9 to 10, 10 to 11, 13 to 14)); assertEquals(listOf("0/2", "1/2", "1/2", "0/1"), l(9 to 17, 10 to 11, 12 to 13, 18 to 19)); assertEquals(listOf("0/3", "1/3", "2/3"), l(9 to 12, 9 to 12, 10 to 11))
    }
    @Test fun onlyTheDayWithTheNewDinnerChanges() {
        val old = plan(trip(5, 8), at(1, 9)); val t = trip(5, 8, listOf(dinner(6, at = taj))); val r = TripCalendar.Read(tables = listOf(dinner(6, at = taj))); val fresh = TripFit.news(old, r, now = at(1, 9), home = dubai).map { it.day }.toSet(); assertEquals(setOf(jan(6)), fresh)
        val new = TripDays.only(plan(t, at(1, 9), p = TripDays.without(pool, fresh, old)), fresh, old); old.zip(new).filter { it.first.day != jan(6) }.forEach { (a, b) -> assertEquals(a, b) }
        assertTrue(new[1].meals.any { it.booked != null }); assertEquals(ids(new).size, ids(new).toSet().size); assertTrue(TripFit.news(new, r, now = at(1, 9), home = dubai).isEmpty())
    }
}
