package com.adityavaidya.chili.app.trips

import java.time.ZoneId
import kotlin.test.*

/** The iPhone's TripDaysTests, case for case. */
class TripDaysTests {
    private val dubai = ZoneId.of("Asia/Dubai"); private val rome = ZoneId.of("Europe/Rome")
    private val milan = TripCity("Milan", "IT")
    private val now get() = jan(1).at(9.0, dubai)
    private fun jan(d: Int) = TripDay(2027, 1, d)
    private fun spot(n: Int, kind: String, score: Double = 5.0, dish: String? = null, hit: Boolean = false, mine: Int? = null, closed: Set<Int> = emptySet(), vote: String = "guide", pricey: Boolean = false) =
        TripSpot("$kind$n", "$kind $n", kind, 45.46, 9.19, listOf(TripSpot.Vote(vote, "x")), score, dish = dish, onHitList = hit, verdict = mine, closed = closed, pricey = pricey)
    private val plenty get() = (0 until 20).flatMap { listOf(spot(it, "restaurant", 5 - it / 10.0), spot(it, "coffee"), spot(it, "bar")) }
    private fun trip(a: Int = 3, b: Int = 6, lands: Double? = null, leaves: Double? = null) =
        TripFound("IT", jan(a), jan(b), lands?.let { jan(a).at(it, rome) }, leaves?.let { jan(b).at(it, rome) }, nights = (a until b).associate { jan(it) to milan }, cities = listOf(milan))
    private fun plan(t: TripFound, s: List<TripSpot>? = null, loved: List<String> = emptyList(), w: TripDays.Wants = TripDays.Wants()) = TripDays.plan(t, mapOf(milan to (s ?: plenty)), loved, w, now, dubai)
    private fun slots(p: TripDayPlan) = p.meals.map { it.slot }
    private fun ids(p: List<TripDayPlan>) = p.flatMap { it.meals }.mapNotNull { it.spot?.id }
    private val m = TripSlot.morning; private val l = TripSlot.lunch; private val e = TripSlot.evening

    @Test fun fullDaysAndNoRepeats() { val p = plan(trip()); assertEquals(4, p.size); assertEquals(listOf(m, l, e), slots(p[1])); assertEquals(ids(p).size, ids(p).toSet().size) }
    @Test fun landingAndLeaving() { val p = plan(trip(lands = 12.67, leaves = 15.42)); assertEquals(listOf(e), slots(p.first())); assertEquals(listOf(m), slots(p.last())) }
    @Test fun inLateIsABar() { assertEquals("bar", plan(trip(lands = 19.25)).first().meals.first().spot?.kind) }
    @Test fun aBookedTableIsKept() {
        val t = trip().copy(tables = listOf(TripTable("b", "Trippa", jan(4).at(20.0, rome), jan(4).at(22.0, rome), null, null, null)))
        val p = plan(t, plenty + TripSpot("t", "Trippa", "restaurant", 45.46, 9.19, score = 99.0))
        assertEquals(TripMeal.Booked("b", "Trippa", jan(4).at(20.0, rome)), p[1].meals.last().booked); assertFalse("t" in ids(p))
    }
    @Test fun nothingOverAMeeting() {
        assertEquals(listOf(m, e), slots(plan(trip().copy(busy = listOf(TripBusy("m", jan(4).at(12.0, rome), jan(4).at(15.0, rome)))))[1]))
        assertEquals(listOf(m, l, e), slots(plan(trip().copy(busy = listOf(TripBusy("m", jan(4).at(12.0, rome), jan(4).at(13.0, rome)))))[1]))
    }
    @Test fun neverAgainNeverComesUp() { assertFalse("restaurant99" in ids(plan(trip(), plenty + spot(99, "restaurant", 50.0, mine = 1)))) }
    @Test fun anOldFavouriteOnce() { assertEquals(1, ids(plan(trip(), plenty + (90 until 95).map { spot(it, "restaurant", 50.0, mine = 5) })).count { it.startsWith("restaurant9") && it.length > 11 }) }
    @Test fun hitListFirst() { assertTrue("restaurant99" in ids(listOf(plan(trip(), plenty + spot(99, "restaurant", 0.0, hit = true))[0]))) }
    @Test fun closedDays() { assertEquals(listOf("restaurant2"), ids(listOf(plan(trip(3, 4), listOf(spot(1, "restaurant", 9.0, closed = setOf(1)), spot(2, "restaurant", 1.0)))[0]))) }
    @Test fun aDishOnceAtDinner() {
        val with = plan(trip(), plenty + (90 until 94).map { spot(it, "restaurant", 4.0, dish = "Tiramisu") }, listOf("Tiramisu")).flatMap { d -> d.meals.filter { it.spot?.dish != null } }
        assertEquals(1, with.size); assertEquals(e, with.first().slot)
    }
    @Test fun knowingTheFoodChangesThePicks() {
        val s = listOf(spot(1, "restaurant", 6.0, vote = "guide"), spot(2, "restaurant", 4.0, vote = "friend")); val t = trip(3, 3, lands = 15.0).copy(nights = mapOf(jan(3) to milan))
        assertEquals(listOf("restaurant1"), ids(plan(t, s, w = TripDays.Wants(TripTaste.Level.taste)))); assertEquals(listOf("restaurant2"), ids(plan(t, s, w = TripDays.Wants(TripTaste.Level.deep))))
    }
    @Test fun notATastingMenuEveryNight() {
        val days = plan(trip(), plenty + (50 until 60).map { spot(it, "restaurant", 30.0, pricey = true) }).map { d -> d.meals.any { it.spot?.pricey == true } }
        assertTrue(true in days); days.zipWithNext().forEach { (a, b) -> assertFalse(a && b) }
    }
    @Test fun oneSplurgeADay() {
        val dear = (50 until 60).map { spot(it, "restaurant", 9.0, pricey = true) }
        for (d in plan(trip(), plenty + dear)) assertTrue(d.meals.count { it.spot?.pricey == true } <= 1)
        assertEquals(1, ids(listOf(plan(trip(), dear)[1])).size)
    }
    @Test fun notEnoughPlacesLeavesAMealEmpty() { assertEquals(1, ids(plan(trip(), listOf(spot(1, "restaurant")))).size) }
}
