package com.adityavaidya.chili.app.trips

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * TripFit.swift: a day planned around what's already in it. Pure.
 *
 * Everything here comes off the calendar on this phone and stays on it. No event's name, time or position is sent to Chili,
 * to Apple or to anyone: a place near an event is picked from places that were already found for the city.
 * What a trip keeps of an event is taken out before it's saved to the account (BuiltTrip.forAccount) or shared.
 */

@Serializable data class TripPoint(val lat: Double, val lng: Double)

/** Something in the calendar that a day was planned around. */
@Serializable
data class TripFixed(
    val id: String, val name: String, @Serializable(with = TripInstant::class) val start: Instant, @Serializable(with = TripInstant::class) val end: Instant,
    /** Null when the event doesn't say where it is in a way this phone can place. */
    val at: TripPoint? = null,
    /** A table, so it takes a meal. Everything else only takes time. */
    val table: Boolean = false,
    /** The days of something with no hours: a three-day conference, or the hotel. It takes no time, and says where they'll be. */
    val days: List<TripDay>? = null,
    /** Where they sleep. Only the morning starts from there. */
    val stay: Boolean = false,
)

/** Why a place was picked where it was: it's close to something they're already going to. */
@Serializable
data class TripNear(
    /** The event's id. Its name is read from the day's `fixed`, so it's kept in one place. */
    val event: String, val km: Double,
    /** Before the event, or after it. */
    val before: Boolean,
) {
    /** Minutes on foot, streets being longer than a straight line. Null when it's too far to call it a walk. */
    val walk: Int? get() = if (km <= TripFit.walkable) max(1, (km * 1.3 / 4.8 * 60).roundToInt()) else null
}

typealias Span = Pair<Instant, Instant>

object TripFit {
    const val walkable = 1.5
    /** "Close to that": ten or fifteen minutes on foot. Looked for first. */
    const val close = 1.0
    /** Past this, a place isn't "near" the event and nothing says it is. */
    const val near = 4.0
    /** An event further than this from the city isn't in it: the office at home, on a trip. */
    const val elsewhere = 60.0

    data class Window(val from: Double, val to: Double, val likes: Double, val length: Double)
    /** The hours each one can start in, the one it likes best, and how long to sit down for. */
    fun window(s: TripSlot): Window = when (s) {
        TripSlot.morning -> Window(8.0, 11.0, 9.5, 0.75)
        TripSlot.lunch -> Window(12.0, 14.5, 13.0, 1.25)
        TripSlot.afternoon -> Window(14.5, 18.0, 16.0, 0.75)
        TripSlot.evening -> Window(18.5, 21.5, 19.5, 1.5)
        TripSlot.late -> Window(21.0, 22.5, 21.5, 1.0)
    }
    /** Dinner before a show: earlier, and quicker. */
    val early = Window(17.0, 18.5, 18.0, 1.0)

    /**
     * The soonest they could be there. A phone still on another city's clock isn't in this one yet, and nothing in the calendar
     * says when they land: about as long as the way takes, by the hours between the two.
     */
    fun there(now: Instant, home: ZoneId, city: ZoneId?, lands: Instant?): Instant {
        if (lands != null || city == null) return now
        val apart = abs((city.rules.getOffset(now).totalSeconds - home.rules.getOffset(now).totalSeconds).toDouble()) / 3600
        return if (apart == 0.0) now else now.adding((3 + min(apart, 24 - apart)) * 3600)
    }

    private fun secs(i: Instant) = i.toEpochMilli() / 1000.0
    private fun date(s: Double) = Instant.ofEpochMilli(Math.round(s * 1000))
    /** Up to the next quarter of an hour: nobody plans to eat at 5:34. */
    fun quarter(d: Instant): Instant = date(ceil(secs(d) / 900) * 900)
    private fun quarterDown(d: Instant): Instant = date(floor(secs(d) / 900) * 900)

    private fun List<Span>.blocks(t: Instant, need: Double) = any { it.first < t.adding(need) && it.second > t }

    /** The best time to start in this window: as close as there is to the hour it likes, in a gap long enough for it. */
    fun start(w: Window, d: TripDay, zone: ZoneId, after: Instant, before: Instant?, taken: List<Span>): Instant? {
        val need = w.length * 3600; val first = maxOf(quarter(after), d.at(w.from, zone)); val last = minOf(d.at(w.to, zone), before?.adding(-need) ?: distantFuture)
        if (first > last) return null
        val likes = d.at(w.likes, zone)
        // The only times worth trying: the one it likes, the earliest, the latest, and the edges of whatever is in the way.
        val tries = listOf(likes, first, last) + taken.flatMap { listOf(quarter(it.second), quarterDown(it.first.adding(-need))) }
        return tries.filter { it >= first && it <= last && !taken.blocks(it, need) }.minWithOrNull(compareBy({ abs(it.since(likes)) }, { it }))
    }

    /** What's on that day in that city. An event somewhere else isn't: nobody walks out of an office in Dubai into lunch in Delhi. */
    fun on(t: TripFound, d: TripDay, zone: ZoneId, city: TripPoint?): List<TripFixed> = t.fixed.filter { e ->
        if (!(e.days?.contains(d) ?: (TripDay.of(e.start, zone) == d))) return@filter false
        val a = e.at; if (a == null || city == null) true else TripCalendar.km(a.lat, a.lng, city.lat, city.lng) < elsewhere
    }.sortedBy { it.start }

    /** The time an event takes, with the way there and back. A call takes none of that. */
    fun takes(e: TripFixed): Span { val way = if (e.at != null || e.table) 1800.0 else 900.0; return e.start.adding(-way) to e.end.adding(way) }

    data class By(val event: TripFixed, val before: Boolean)
    /**
     * The event a meal should be close to: the one nearest to it in time, two and a quarter hours away at most.
     * With none, the conference they're at that day, for coffee and lunch. With none of those, the hotel, for the first coffee.
     */
    fun anchor(start: Instant, length: Double, all: List<TripFixed>, s: TripSlot): By? {
        timed(start, length, all)?.let { return it }
        val whole = all.filter { it.at != null && it.days != null }
        if (s == TripSlot.morning || s == TripSlot.lunch) whole.firstOrNull { !it.stay }?.let { return By(it, true) }
        return if (s == TripSlot.morning) whole.firstOrNull { it.stay }?.let { By(it, false) } else null
    }
    private fun timed(start: Instant, length: Double, all: List<TripFixed>): By? =
        all.filter { it.at != null && it.days == null }.mapNotNull { e ->
            val to = e.start.since(start.adding(length * 3600)); val from = start.since(e.end)
            val gap = if (to >= 0) to else from
            if (gap >= 0 && gap <= 2.25 * 3600) By(e, to >= 0) to gap else null
        }.minByOrNull { it.second }?.first

    /** Half a day or more in one place, with a time: a conference, a workshop. */
    fun long(e: TripFixed): Boolean = !e.table && e.days == null && e.end.since(e.start) >= 3 * 3600

    /**
     * Where to stop beside a table that's already booked: coffee before it, or after it when it's lunch.
     * Beside a long event: coffee on the way in, or on the way out when that would be before half past seven.
     * Null when the day has no room for one.
     */
    fun beside(e: TripFixed, d: TripDay, zone: ZoneId, after: Instant, before: Instant?, taken: List<Span>): Pair<TripSlot, Instant>? {
        if (!(e.table || long(e)) || e.at == null) return null
        val need = 0.75 * 3600
        fun ends(t: Instant) = before == null || t.adding(need) <= before
        fun open(s: TripSlot, t: Instant): Boolean { val w = window(s); return t >= after && t >= d.at(w.from, zone) && t <= d.at(w.to, zone) && ends(t) && !taken.blocks(t, need) }
        if (long(e)) {
            val t = quarterDown(e.start.adding(-1.25 * 3600))
            if (t >= maxOf(after, d.at(7.5, zone)) && t <= d.at(11.0, zone) && ends(t) && !taken.blocks(t, need)) return TripSlot.morning to t
        } else if (TripDays.slot(e.start, zone) == TripSlot.evening) {
            // An hour and a quarter before, so there's time to sit and then to walk over. A late dinner: no later than six.
            val t = minOf(quarter(e.start.adding(-1.25 * 3600 - 899)), d.at(18.0, zone))
            return if (open(TripSlot.afternoon, t)) TripSlot.afternoon to t else null
        }
        val t = maxOf(quarter(e.end.adding(1800.0)), d.at(14.5, zone))
        return if (open(TripSlot.afternoon, t)) TripSlot.afternoon to t else null
    }

    // MARK: A month of days

    /** 1 Sunday … 7 Saturday, from the day their week starts on. */
    fun weekdays(first: Int): List<Int> = (0 until 7).map { (first - 1 + it) % 7 + 1 }
    /** The first of the month, some months on. */
    fun month(d: TripDay, by: Int): TripDay { val n = d.y * 12 + d.m - 1 + by; return TripDay(n / 12, n % 12 + 1, 1) }
    /** The month in weeks of seven, with nothing where another month's days would be. */
    fun weeks(d: TripDay, first: Int): List<List<TripDay?>> {
        val a = TripDay(d.y, d.m, 1); val n = a.days(month(a, 1)); val lead = (a.weekday - first + 7) % 7
        val all: List<TripDay?> = List(lead) { null } + (0 until n).map { a.adding(it) }
        return (all + List((7 - all.size % 7) % 7) { null }).chunked(7)
    }

    data class Lane(val lane: Int, val of: Int)
    /** Where each of these stands when some are at the same time: side by side, in as many lanes as that needs. In order of their start. */
    fun lanes(all: List<Pair<Double, Double>>): List<Lane> {
        val out = MutableList(all.size) { Lane(0, 1) }; var ends = mutableListOf<Double>(); var run = mutableListOf<Int>()
        fun close() { for (i in run) out[i] = out[i].copy(of = ends.size); ends = mutableListOf(); run = mutableListOf() }
        all.forEachIndexed { i, x ->
            if (ends.all { it <= x.first }) close()
            val l = ends.indexOfFirst { it <= x.first }
            if (l >= 0) { out[i] = out[i].copy(lane = l); ends[l] = x.second } else { out[i] = out[i].copy(lane = ends.size); ends += x.second }
            run += i
        }
        close()
        return out
    }

    // MARK: The calendar, after the trip was made

    /** A finished trip with the calendar as it is now laid over it. */
    private fun over(days: List<TripDayPlan>, r: TripCalendar.Read, placed: Map<String, TripPoint>, home: ZoneId): TripFound? {
        val a = days.firstOrNull() ?: return null; val b = days.last(); val country = days.flatMap { it.cities }.firstOrNull()?.country ?: return null
        val nights = LinkedHashMap<TripDay, TripCity>(); val cities = mutableListOf<TripCity>()
        for (d in days) d.cities.lastOrNull()?.let { nights[d.day] = it; if (it !in cities) cities += it }
        return TripCalendar.attach(r, TripFound(country, a.day, b.day, nights = nights, cities = cities), home).copy(placed = placed)
    }
    /** Everything the calendar has on each of its days, by the clock of the city they're in. */
    fun live(days: List<TripDayPlan>, r: TripCalendar.Read, placed: Map<String, TripPoint> = emptyMap(), home: ZoneId): Map<TripDay, List<TripFixed>> {
        val t = over(days, r, placed, home) ?: return emptyMap()
        val out = LinkedHashMap<TripDay, List<TripFixed>>()
        for (d in days) out.getOrPut(d.day) { on(t, d.day, d.cities.lastOrNull()?.zone ?: home, d.cities.lastOrNull()?.point) }
        return out
    }
    data class News(val day: TripDay, val event: TripFixed)
    /** What the plan doesn't have yet and would be different with: a table, or anything on top of a planned meal. Still to come. */
    fun news(days: List<TripDayPlan>, r: TripCalendar.Read, placed: Map<String, TripPoint> = emptyMap(), now: Instant, home: ZoneId): List<News> {
        val t = over(days, r, placed, home) ?: return emptyList()
        val live = live(days, r, placed, home); val out = mutableListOf<News>()
        for (d in days) for (e in live[d.day] ?: emptyList()) if (e.table && e.start > now && (d.fixed ?: emptyList()).none { it.id == e.id && it.start == e.start }) out += News(d.day, e)
        for (c in clashes(days, t, now, home)) if (out.none { it.event.id == c.event.id }) out += News(c.day, c.event)
        return out.sortedBy { it.event.start }
    }

    data class Clash(val day: TripDay, val meal: String, val event: TripFixed)
    /** Planned meals that something new in the calendar now sits on top of. Only days still to come, and only events the plan didn't already know about at that time. */
    fun clashes(days: List<TripDayPlan>, t: TripFound, now: Instant, home: ZoneId): List<Clash> = days.flatMap { d ->
        d.meals.mapNotNull { m ->
            val at = m.at
            if (m.spot == null || at == null || at <= now) return@mapNotNull null
            val zone = m.city.zone ?: home; val end = at.adding(window(m.slot).length * 3600)
            on(t, d.day, zone, m.city.point).firstOrNull { e ->
                (d.fixed ?: emptyList()).none { it.id == e.id && it.start == e.start && it.end == e.end } && e.days == null && e.start < end && e.end > at
            }?.let { Clash(d.day, m.id, it) }
        }
    }
}

/**
 * The day with nothing from the calendar in it: no table, no event, and not that a place is close to one.
 * The only form of a day that may leave this phone, for the account or for a friend.
 */
val TripDayPlan.withoutCalendar: TripDayPlan get() = copy(fixed = null, meals = meals.filter { it.spot != null }.map { it.copy(near = null) })
