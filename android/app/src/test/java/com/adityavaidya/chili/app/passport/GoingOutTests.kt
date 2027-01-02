package com.adityavaidya.chili.app.passport

import com.adityavaidya.chili.app.spots.SpotFilter
import com.adityavaidya.chili.core.*
import java.time.Instant
import java.time.LocalDate
import org.junit.Assert.*
import org.junit.Test

/** What "When you go out" and the grouped dishes count. */
class GoingOutTests {
    private var n = 0
    private fun visit(name: String, day: String, moment: String) = Visit("v${++n}", Place(name, name), Instant.parse(day + "T12:00:00Z"), moment, day = day)
    // 1 Jan 2027 is a Friday.
    private val some = listOf(visit("a", "2027-01-01", "Dinner"), visit("a", "2026-12-25", "Lunch"), visit("b", "2026-12-18", "Brunch"), visit("c", "2026-08-31", "Late night"), visit("c", "2026-07-31", "Snack"))

    @Test fun timesOfDay() = assertEquals(listOf(1, 1, 0, 1, 1), Facts.times(some))
    @Test fun lastSixMonthsCrossTheYear() {
        val m = Facts.lastMonths(some, 6, LocalDate.of(2027, 1, 31))
        assertEquals(listOf(8, 9, 10, 11, 12, 1), m.map { it.first.month }); assertEquals(listOf(1, 0, 0, 0, 2, 1), m.map { it.second }); assertEquals(2027, m.last().first.year)
    }
    @Test fun usualPlacesAreTheOnesYouRepeat() = assertEquals(listOf("a"), Facts.usual(some, Facts.Peak(listOf(4), 4)).map { it.place.name })
    @Test fun aBarOpensItsVisits() {
        assertEquals(4, some.count { SpotFilter(onlyDays = setOf(4)).admits(it, it.rating, 1) })
        assertEquals(1, some.count { SpotFilter(onlyTime = 3).admits(it, it.rating, 1) })
    }
    @Test fun dishesHadOnceGoUnderTheirPlace() {
        fun dish(name: String, at: String, times: Int = 1) = BestDish(name, name, times, listOf(BestDishSpot(at, Place(at, at), false, Rating.Solid, 0, Instant.EPOCH)))
        val o = OncePlace.make(listOf(dish("again", "x", 2), dish("one", "y"), dish("two", "x"), dish("three", "y")))
        assertEquals(listOf("y" to listOf("one", "three"), "x" to listOf("two")), o.map { it.id to it.dishes })
    }
}
