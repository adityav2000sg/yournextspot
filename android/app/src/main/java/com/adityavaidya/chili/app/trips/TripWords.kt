package com.adityavaidya.chili.app.trips

import com.adityavaidya.chili.core.Clock
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.OpeningHours
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.lineStart
import java.time.Instant
import java.util.Locale

// How a trip talks (TripWords and TripDay's labels in TripViews.swift, BuiltTrip.words in TripsTab.swift).

val TripDay.short: String get() = Days.say(local, "dMMM")
val TripDay.chip: String get() = Days.say(local, "EEEd")
val TripDay.weekdayName: String get() = Days.say(local, "EEEE")
/** "January 2027", standing alone. */
val TripDay.monthName: String get() = Days.say(local, "LLLLyyyy").lineStart
val TripDay.full: String get() = Days.say(local, "EEEEdMMMM")
/** "3–8 Mar", with the year when it isn't this one. */
fun TripDay.through(last: TripDay): String { val y = TripDay.today.y; return Days.through(local, last.local, if (last.y == y && this.y == y) "dMMM" else "dMMMy") }
val TripDay.heading: String get() = full.lineStart

object TripWords {
    fun country(c: String): String = Locale("", c).getDisplayCountry(Days.locale).ifEmpty { c }
    private val adjective = mapOf("IT" to "Italian", "JP" to "Japanese", "FR" to "French", "ES" to "Spanish", "PT" to "Portuguese", "GR" to "Greek", "TR" to "Turkish", "MX" to "Mexican", "IN" to "Indian", "TH" to "Thai", "VN" to "Vietnamese", "KR" to "Korean", "CN" to "Chinese", "LB" to "Lebanese", "MA" to "Moroccan", "PE" to "Peruvian")

    /** How much of a country's food they know, in real numbers. Nothing logged: nothing said. */
    fun taste(t: TripTaste, c: String): Pair<String, String>? {
        val food = adjective[c]?.let { a -> val s = L(a); if (s == a) a else s.lowercase() }
        val cities = Facts.andList(t.cities.take(3)); val dishes = Facts.andList(t.dishes.take(2).map { it.lowercase() })
        val spots = if (t.count == 1) (if (cities.isEmpty()) L("One spot.") else L("One spot, in %@.", cities)) else if (cities.isEmpty()) L("%lld spots.", t.count) else L("%lld spots in %@.", t.count, cities)
        return when (t.level) {
            TripTaste.Level.none -> null
            TripTaste.Level.deep -> (if (c == "IT") L("You're basically Italian already.") else food?.let { L("You know your %@ food inside out.", it) } ?: L("You know this food inside out.")) to
                spots + " " + L("So we'll skip the tourist menus and eat where people there eat.")
            TripTaste.Level.some -> (food?.let { L("You know your %@ food.", it) } ?: L("You know this food.")) to spots + if (dishes.isEmpty()) "" else " " + L("You love the %@.", dishes)
            TripTaste.Level.taste -> (food?.let { L("You've eaten %@ before.", it) } ?: L("You've eaten this before.")) to spots + if (dishes.isEmpty()) "" else " " + L("You loved the %@.", dishes)
        }
    }
    fun slot(s: TripSlot, kind: String?): String = when (s) {
        TripSlot.morning, TripSlot.afternoon -> L("Coffee")
        TripSlot.lunch -> L("Lunch")
        TripSlot.evening -> if (kind == "bar") L("Drinks") else L("Dinner")
        TripSlot.late -> L("Drinks")
    }
    fun time(d: Instant, c: TripCity?): String = Clock.time(d, c?.zone)
    /** "Coffee, 9:30 AM". Trips from before there were times say only what it is. */
    fun `when`(m: TripMeal): String { val s = slot(m.slot, m.spot?.kind); return m.at?.let { "$s, ${time(it, m.city)}" } ?: s }
    fun span(a: TripDay, b: TripDay?): String = b?.let { if (it <= a) a.full else a.through(it) } ?: L("From %@", a.short)
    /** "4 min walk from Board dinner": why this place and not another. Too far to walk isn't close, so nothing says it is. */
    fun near(n: TripNear?, fixed: List<TripFixed>?): String? {
        val e = fixed?.firstOrNull { it.id == n?.event } ?: return null
        val w = n?.walk ?: return null
        return if (e.stay) L("%lld min walk from your hotel", w) else L("%lld min walk from %@", w, e.name)
    }
    /** The best reason for a place, in one line. */
    fun why(s: TripSpot, dishes: List<TripDish>): String = dish(s, dishes) ?: s.votes.firstOrNull { it.kind != "crowd" }?.line ?: ""
    /** "Open until 11 PM", on the day they'd be there. Nothing when its hours aren't known. */
    fun hours(raw: String?, at: Instant?, c: TripCity): String? {
        val x = raw?.let { OpeningHours(it) }?.status(at ?: return null, c.zone ?: java.time.ZoneId.systemDefault()) ?: return null
        return if (x.first) x.second else null
    }
    /** When something in the calendar is. */
    fun span(e: TripFixed, c: TripCity?): String = if (e.days != null) L("All day, from your calendar") else L("%@ to %@, from your calendar", time(e.start, c), time(e.end, c))
    fun dish(s: TripSpot, all: List<TripDish>): String? {
        val d = s.dish ?: return null
        val n = all.firstOrNull { it.dish == d }?.takeIf { it.times > 1 } ?: return L("Great %@", d.lowercase())
        if (n.loved == n.times) return L("Great %@. You've loved it every time.", d.lowercase())
        return L("Great %@. You've loved it %lld of the %lld times you had it.", d.lowercase(), n.loved, n.times)
    }
}

/** "3–8 Mar", and the year once it isn't this one. */
val BuiltTrip.dates: String get() = if (first < last) first.through(last) else first.short + if (last.y == TripDay.today.y) "" else " ${last.y}"
/** The plan as words, to send to whoever is coming along. What a table in their calendar is stays with them. */
fun BuiltTrip.words(): String {
    val out = mutableListOf("$title, $dates")
    for (d in days) if (d.meals.isNotEmpty()) out += (listOf(d.day.heading) + d.meals.map { m ->
        m.spot?.let { "${TripWords.slot(m.slot, it.kind)}: ${it.name}" } ?: ("${TripWords.slot(m.slot, null)}: " + L("Already booked"))
    }).joinToString("\n")
    return (out + L("Planned with Chili")).joinToString("\n\n")
}
val TripSpot.experience: Experience get() = Experience.entries.firstOrNull { it.raw == kind } ?: Experience.Restaurant
fun TripSpot.place(c: TripCity): Place = Place(id = id, name = name, experience = experience, cuisine = experience.single, lat = lat, lng = lng, city = c.name, country = c.country)
