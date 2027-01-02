package com.adityavaidya.chili.app.trips

import com.adityavaidya.chili.app.ask.AskFilters
import com.adityavaidya.chili.app.ask.lastYear
import com.adityavaidya.chili.app.tables.BookedTable
import com.adityavaidya.chili.app.tables.TableWant
import com.adityavaidya.chili.core.ChatCard
import com.adityavaidya.chili.core.ChatPlan
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.plansNow
import java.time.LocalDate
import java.time.ZoneId
import kotlin.test.*

/** Tables booked and days agreed, beside a trip's own places (Ahead.swift). */
class AheadTests {
    private val zone = ZoneId.of("Asia/Dubai"); private val day = TripDay(2027, 1, 9); private val dubai = TripCity("Dubai", "AE", 25.2, 55.27)
    private fun place(name: String, kind: Experience = Experience.Restaurant) = Place(id = name, name = name, experience = kind, lat = 25.1, lng = 55.2)
    private fun table(name: String, minutes: Int = 20 * 60) = Ahead(BookedTable(name, place(name), TableWant(day, minutes, 2), zone.id), null, null, day, minutes)
    private fun card(name: String, day: String? = "2027-01-09", time: String? = "19:30", wants: List<String> = listOf("me"), kind: Experience = Experience.Restaurant) = ChatCard("c-$name", name, place(name, kind), day = day, time = time, wants = wants)
    private fun plan(name: String, time: String? = "19:30", kind: Experience = Experience.Restaurant) = Ahead.of(ChatPlan("sara", card(name, time = time, kind = kind)), Friend("sara", "Sara"))!!

    @Test fun aPlanBecomesItsDayAndHour() { val p = plan("Orfali"); assertEquals(day, p.day); assertEquals(19 * 60 + 30, p.minutes); assertNull(Ahead.of(ChatPlan("sara", card("Orfali", day = null)), Friend("sara", "Sara"))) }
    @Test fun withNoHourItsWhenPeopleGo() { assertEquals(day.at(11.0, zone), plan("Nightjar", null, Experience.Coffee).at(zone)); assertEquals(day.at(20.0, zone), plan("Galaxy", null, Experience.Bar).at(zone)); assertEquals(day.at(19.0, zone), plan("Orfali", null).at(zone)) }
    @Test fun aPlanWithItsTableBookedIsTheTable() { val all = Ahead.merge(listOf(table("Orfali")), listOf(plan("Orfali"), plan("Galaxy"))); assertEquals(listOf("p-c-Galaxy", "t-Orfali"), all.map { it.id }) }
    @Test fun aDayAloneComesAfterTheHours() = assertEquals(listOf("t-Zuma", "p-c-Galaxy"), Ahead.merge(listOf(table("Zuma")), listOf(plan("Galaxy", null))).map { it.id })

    @Test fun itTakesThatMealsPlaceOnly() {
        fun meal(slot: TripSlot, name: String, h: Double) = TripMeal(slot, TripMeal.What(spot = TripMeal.Box(TripSpot(name, name, "restaurant", 25.1, 55.2))), dubai, day.at(h, zone))
        val dinner = meal(TripSlot.evening, "Ossiano", 19.5); val lunch = meal(TripSlot.lunch, "Reif", 13.0); val d = TripDayPlan(day, listOf(dubai), listOf(lunch, dinner))
        assertTrue(taken(dinner, d, listOf(table("Zuma")), emptyMap())); assertFalse(taken(lunch, d, listOf(table("Zuma")), emptyMap()))
        // The same place, at another hour.
        assertTrue(taken(lunch, d, listOf(table("Reif")), emptyMap()))
        // Another day's table leaves this one alone.
        assertFalse(taken(dinner, TripDayPlan(day.adding(1), listOf(dubai), listOf(dinner)), listOf(table("Zuma")), emptyMap()))
    }

    @Test fun aChatKeepsItsPlansUpToDate() {
        val was = listOf(ChatPlan("sara", card("Old")), ChatPlan("sara", card("Gone")))
        // Further back in a long chat: stays. Seen before and no longer there: goes.
        assertEquals(listOf("c-Old"), plansNow("sara", emptyMap(), was, setOf("c-Gone"), "me").map { it.id })
        // The day taken off, or not coming: no plan.
        val cards = listOf(card("Old", day = null), card("Gone", wants = listOf("sara")), card("New")).associateBy { it.id }
        assertEquals(listOf("c-New"), plansNow("sara", cards, was, emptySet(), "me").map { it.id })
    }

    @Test fun thisYearAskedOfTheYearBefore() {
        val now = LocalDate.of(2027, 1, 2); val f = AskFilters(intent = AskFilters.Intent.count, from = "2027-01-01", to = "2027-12-31")
        assertEquals("2026-01-01" to "2026-12-31", f.lastYear(now)?.let { it.from to it.to })
        assertNull(f.copy(from = "2027-01-02").lastYear(now)); assertNull(f.copy(measure = AskFilters.Measure.money).lastYear(now)); assertNull(f.copy(intent = AskFilters.Intent.memory).lastYear(now))
    }
}
