package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.TextStyle
import java.util.Locale

/*
 * One rule for every fact about you (Facts.swift). Your number one, your regular, when you go out, how many cities: each
 * is worked out here and nowhere else, and every screen, card, widget and notification reads it. Ties always end the same
 * way, whatever order the visits come in: the most recent wins, then the name. A spot's verdict is the one you gave it last.
 */
object Facts {
    // MARK: Time

    val thisYear: Int get() = LocalDate.now().year
    val thisMonth: Int get() = LocalDate.now().monthValue

    data class Count<K>(val key: K, val n: Int, val last: Visit)

    /**
     * The later of two visits: by day, then by meal (dinner is after lunch, whichever you wrote down first), then by the
     * time, then by which was logged last. A visit with no meal (an import) comes before the ones that have one.
     */
    fun newer(a: Visit, b: Visit): Boolean {
        val x = a.day ?: Visit.dayKey(a.visitDate); val y = b.day ?: Visit.dayKey(b.visitDate)
        if (x != y) return x > y
        val m = slot(a); val n = slot(b)
        if (m != n) return m > n
        if (a.visitDate != b.visitDate) return a.visitDate > b.visitDate
        val s = a.loggedAt ?: Instant.MIN; val t = b.loggedAt ?: Instant.MIN
        return if (s != t) s > t else a.id < b.id
    }
    /** `newer` as a sort order: newest first. */
    val newestFirst: Comparator<Visit> = Comparator { a, b -> if (a.id == b.id && a == b) 0 else if (newer(a, b)) -1 else if (newer(b, a)) 1 else 0 }
    private fun slot(v: Visit): Int = v.place.experience.moments.indexOf(v.moment)

    /** Each key with how many visits it's on, most first. Level: the one on the latest visit, then by name. */
    fun <K> most(rows: List<Pair<K, Visit>>): List<Count<K>> {
        val out = LinkedHashMap<K, Pair<Int, Visit>>()
        for ((k, v) in rows) {
            val o = out[k]
            out[k] = if (o != null) (o.first + 1) to (if (newer(v, o.second)) v else o.second) else 1 to v
        }
        return out.map { Count(it.key, it.value.first, it.value.second) }.sortedWith { a, b ->
            when {
                a.n != b.n -> b.n.compareTo(a.n)
                a.last.id != b.last.id -> if (newer(a.last, b.last)) -1 else 1
                else -> a.key.toString().compareTo(b.key.toString())
            }
        }
    }

    // MARK: Your spots, best first

    data class Ranked(val key: String, val place: Place, val visits: Int, val rating: Rating)

    /** Each brand once: the outlet you went to last, every visit counted, the verdict you gave it last. */
    fun spots(vs: List<Visit>): List<Ranked> {
        val out = LinkedHashMap<String, Pair<Visit, Int>>()
        for (v in vs) {
            val k = Outlet.key(v.place)
            val o = out[k]
            out[k] = if (o != null) (if (newer(v, o.first)) v else o.first) to o.second + 1 else v to 1
        }
        return out.map { Ranked(it.key, it.value.first.place, it.value.second, it.value.first.rating) }
    }

    /** Every kind in one list: by verdict, then its place in its own kind's ranking, then more visits, then the name. */
    fun overall(vs: List<Visit>, place: Map<String, Int>): List<Ranked> = spots(vs).sortedWith { a, b ->
        if (a.rating != b.rating) return@sortedWith b.rating.raw.compareTo(a.rating.raw)
        val x = place[a.key] ?: Int.MAX_VALUE; val y = place[b.key] ?: Int.MAX_VALUE
        if (x != y) return@sortedWith x.compareTo(y)
        if (a.visits != b.visits) return@sortedWith b.visits.compareTo(a.visits)
        if (a.place.name != b.place.name) a.place.name.compareTo(b.place.name) else a.key.compareTo(b.key)
    }

    /** Some of your visits (a year's, the ones that aren't Just me): by the last verdict among those, then the overall order. */
    fun overall(vs: List<Visit>, after: List<Ranked>): List<Ranked> {
        val at = HashMap<String, Int>()
        after.forEachIndexed { i, r -> at.putIfAbsent(r.key, i) }
        return spots(vs).sortedWith { a, b ->
            if (a.rating != b.rating) return@sortedWith b.rating.raw.compareTo(a.rating.raw)
            val x = at[a.key] ?: Int.MAX_VALUE; val y = at[b.key] ?: Int.MAX_VALUE
            if (x != y) x.compareTo(y) else a.key.compareTo(b.key)
        }
    }

    // MARK: Your regular, and the one you're most obsessed with

    /** The place you keep going back to: the most visits, at least two, and not one you've since called Never again. */
    fun regular(vs: List<Visit>): Pair<Place, Int>? {
        val all = spots(vs)
        val gone = all.filter { it.rating == Rating.Never }.map { it.key }.toSet()
        val meh = all.filter { it.rating == Rating.Meh }.map { it.key }.toSet()
        val often = most(vs.map { Outlet.key(it.place) to it }).filter { it.key !in gone }
        val top = often.firstOrNull() ?: return null
        if (top.n <= 1) return null
        val pick = often.firstOrNull { it.n == top.n && it.key !in meh } ?: top
        return pick.last.place to pick.n
    }

    data class Obsession(val place: Place, val running: Int, val visits: Int)
    /** The place you're Obsessed with, by the verdict you gave it last: the most in a row, counting back from your latest visit. */
    fun obsession(vs: List<Visit>, after: List<Ranked>): Obsession? {
        val by = vs.groupBy { Outlet.key(it.place) }
        var top: Obsession? = null
        for (r in overall(vs, after)) {
            if (r.rating != Rating.Obsessed) continue
            val n = (by[r.key] ?: emptyList()).sortedWith(newestFirst).takeWhile { it.rating == Rating.Obsessed }.size
            if (n > (top?.running ?: 0)) top = Obsession(r.place, n, r.visits)
        }
        return top
    }

    /** A spot worth going back to this week: loved, in the city you were last out in, and not for a month. */
    fun backTo(vs: List<Visit>, on: Instant = Instant.now(), skip: (Place) -> Boolean = { false }): Place? {
        val city = vs.maxWithOrNull { a, b -> if (newer(a, b)) 1 else if (newer(b, a)) -1 else 0 }?.place?.cityKey ?: return null
        if (city == nowhere) return null
        val monthAgo = on.minusSeconds(30L * 86_400)
        val last = HashMap<String, Instant>()
        for (v in vs) { val k = Outlet.key(v.place); val l = last[k]; if (l == null || v.visitDate > l) last[k] = v.visitDate }
        val due = spots(vs).filter { s ->
            s.place.cityKey == city && s.rating.raw >= Rating.GoBack.raw && last[s.key]!! < monthAgo && !skip(s.place)
        }.sortedWith { a, b ->
            if (a.rating != b.rating) return@sortedWith b.rating.raw.compareTo(a.rating.raw)
            if (last[a.key] != last[b.key]) last[a.key]!!.compareTo(last[b.key]!!) else a.key.compareTo(b.key)
        }.take(4)
        if (due.isEmpty()) return null
        return due[((on.epochSecond / (7 * 86_400)) % due.size).toInt()].place
    }

    // MARK: When you go out

    data class Peak(val weekdays: List<Int>, val visits: Int) {
        /** "Thursday", or "Thursday and Sunday". */
        val label: String get() = andList(weekdays.map(::dayName))
    }
    /** The day you're out the most, with three visits at least. Two level days share it; three or more level, no day stands out. */
    fun peak(vs: List<Visit>): Peak? {
        val d = days(vs); val top = d.maxOrNull() ?: 0; val on = d.indices.filter { d[it] == top }
        return if (top > 2 && on.size < 3) Peak(on, top * on.size) else null
    }
    /** "You're a dinner person": only when that moment is ahead of every other, at a third of your visits or more. */
    fun person(vs: List<Visit>): Pair<String, Int>? {
        val all = most(vs.mapNotNull { v -> moment(v)?.let { it to v } })
        val top = all.firstOrNull() ?: return null
        if ((days(vs).maxOrNull() ?: 0) <= 2) return null
        if (all.size >= 2 && all[1].n >= top.n) return null
        if (top.n * 3 < vs.size) return null
        return top.key to (top.n.toDouble() / vs.size * 100).swRounded().toInt()
    }
    private fun moment(v: Visit): String? = v.moment.trim().ifEmpty { null }
    /** 0 is Monday. */
    fun dayName(weekday: Int): String =
        DayOfWeek.of(weekday + 1).getDisplayName(TextStyle.FULL_STANDALONE, Locale.forLanguageTag(L10n.language))

    /** Visits on each day, Monday first. */
    fun days(vs: List<Visit>): List<Int> {
        val d = IntArray(7)
        for (v in vs) d[v.weekday] += 1
        return d.toList()
    }

    /** The places you've been to more than once on your busiest day, three at most. */
    fun usual(vs: List<Visit>, on: Peak): List<Ranked> = spots(vs.filter { it.weekday in on.weekdays }).filter { it.visits > 1 }.sortedByDescending { it.visits }.take(3)

    // MARK: Times of day

    val timeNames: List<String> get() = listOf(L("Breakfast"), L("Lunch"), L("Afternoon"), L("Dinner"), L("Late"))
    /** Which of those a visit was, by the moment it was saved with. */
    fun time(v: Visit): Int? = when (v.moment.lowercase(Locale.ROOT)) {
        "breakfast", "brunch", "early morning", "morning" -> 0
        "lunch", "midday" -> 1
        "afternoon" -> 2
        "dinner", "evening" -> 3
        "late night" -> 4
        else -> null
    }
    fun times(vs: List<Visit>): List<Int> { val n = IntArray(5); for (v in vs) time(v)?.let { n[it]++ }; return n.toList() }

    // MARK: Months

    data class Month(val year: Int, val month: Int) : Comparable<Month> {
        override fun compareTo(other: Month) = compareValuesBy(this, other, { it.year }, { it.month })
        /** The first of it, for writing its name. */
        val date: LocalDate get() = LocalDate.of(year, month, 1)
    }
    /** The month you went out the most. */
    fun busiestMonth(vs: List<Visit>): Pair<Month, Int>? = most(vs.map { Month(it.year, it.month) to it }).firstOrNull()?.let { it.key to it.n }
    /** The month you tried the most places for the first time. */
    fun newestMonth(vs: List<Visit>): Pair<Month, Int>? = busiestMonth(YearGoal.firsts(vs))
    /** Visits in each of the last months, this one last, the empty ones too. */
    fun lastMonths(vs: List<Visit>, count: Int, now: LocalDate = LocalDate.now()): List<Pair<Month, Int>> {
        val last = now.year * 12 + now.monthValue - 1
        return (last - count + 1..last).map { m -> val month = Month(m / 12, m % 12 + 1); month to vs.count { it.year == month.year && it.month == month.month } }
    }
    /** Visits in each month of these, January first. */
    fun months(vs: List<Visit>): List<Int> {
        val m = IntArray(12)
        for (v in vs) m[v.month - 1] += 1
        return m.toList()
    }

    // MARK: What and where

    /** Visits to restaurants, cafés and bars. Always visits, not spots. */
    fun mix(vs: List<Visit>): List<Pair<Experience, Int>> = Experience.entries.map { e -> e to vs.count { it.place.experience == e } }

    /** Whole percentages that add up to 100: the ones that lost most to rounding get the points left over. */
    fun percents(ns: List<Int>): List<Int> {
        val total = ns.sum()
        if (total <= 0) return ns.map { 0 }
        val out = ns.map { it * 100 / total }.toMutableList()
        val left = 100 - out.sum()
        ns.indices.sortedWith { a, b ->
            val x = ns[a] * 100 % total; val y = ns[b] * 100 % total
            if (x != y) y.compareTo(x) else a.compareTo(b)
        }.take(left).forEach { out[it] += 1 }
        return out
    }

    /** Cities you've been to. A spot saved without a city isn't in one, so it doesn't count as one. */
    fun cities(vs: List<Visit>): Set<String> = vs.map { it.place.cityKey }.toSet() - nowhere
    const val nowhere = "Elsewhere"

    /** The verdict you give most: level ones go to the higher. counts[0] is Never again. */
    fun usual(counts: List<Int>): Rating {
        val i = counts.indices.maxWithOrNull(compareBy<Int> { counts[it] }.thenBy { it }) ?: 3
        return Rating.entries.firstOrNull { it.raw == i + 1 } ?: Rating.GoBack
    }
    /** The kind of critic that makes you, in English as it goes on your Hot Takes page. */
    fun critic(counts: List<Int>): String = when (usual(counts)) {
        Rating.Obsessed -> "The hype machine"
        Rating.GoBack, Rating.Solid -> "The fair judge"
        Rating.Meh -> "The tough crowd"
        Rating.Never -> "The unimpressed"
    }

    data class Area(val city: String, val name: String)
    /** The areas these visits were in, most visits first. The same name in two cities is two areas. */
    fun areas(vs: List<Visit>): List<Count<Area>> = most(vs.mapNotNull { v -> v.place.areaName?.let { Area(v.place.cityKey, it) to v } })
    /** The areas with their names, and their city where two share one. */
    fun areaNames(vs: List<Visit>): List<Pair<String, Int>> {
        val all = areas(vs)
        val times = all.groupingBy { it.key.name }.eachCount()
        return all.map { a -> (if (times[a.key.name]!! > 1 && a.key.city != a.key.name) a.key.name + ", " + a.key.city else a.key.name) to a.n }
    }

    /** The cuisines you ate, in English as they're stored, most visits first. Restaurants only. */
    fun cuisines(vs: List<Visit>): List<Pair<String, Int>> {
        data class Row(val name: String, val visit: Visit)
        val rows = vs.filter { it.place.experience == Experience.Restaurant }.mapNotNull { v ->
            (v.place.realCuisine ?: Links.cachedCuisine(v.place))?.let { Row(it.trim(), v) }
        }.filter { it.name.isNotEmpty() }
        return most(rows.map { it.name.lowercase() to it.visit }).map { c ->
            (rows.firstOrNull { it.visit.id == c.last.id && it.name.lowercase() == c.key }?.name ?: c.key) to c.n
        }
    }

    // MARK: Who with

    data class Person(val key: String, val name: String, val n: Int)
    /** Everyone you've been out with, by person, not by spelling (see Store.company). Most outings first. */
    fun crew(vs: List<Visit>, company: (Visit) -> List<Pair<String, String>>): List<Person> {
        val names = HashMap<String, String>()
        val rows = mutableListOf<Pair<String, Visit>>()
        for (v in vs) for ((k, n) in company(v)) { names[k] = names[k]?.let { if (it < n) it else n } ?: n; rows.add(k to v) }
        return most(rows).map { Person(it.key, names[it.key] ?: it.key, it.n) }
    }
    /** Everyone level at the top. More than one: nobody's crowned. */
    fun leaders(crew: List<Person>): List<Person> = crew.filter { it.n == crew.firstOrNull()?.n }

    /** "Priya and Arjun", "Priya, Arjun and Mei", in the app's language. */
    fun andList(items: List<String>): String = when (items.size) {
        0 -> ""
        1 -> items[0]
        else -> L("%@ and %@", items.dropLast(1).joinToString(", "), items.last())
    }
}

// MARK: - A visit's own day

/** The day it was where you were: what the year, the month and the weekday of a visit always go by. */
private val Visit.ymd: Triple<Int, Int, Int> get() {
    day?.let { d ->
        val p = d.split("-").mapNotNull { it.toIntOrNull() }
        // A phone on another calendar can have kept "2569-12-14": the date itself is still right.
        if (p.size == 3 && p[0] in 1900..2200 && p[1] in 1..12) return Triple(p[0], p[1], p[2])
    }
    val z = ZonedDateTime.ofInstant(visitDate, ZoneId.systemDefault())
    return Triple(z.year, z.monthValue, z.dayOfMonth)
}
val Visit.year: Int get() = ymd.first
val Visit.month: Int get() = ymd.second
/** 0 is Monday. */
val Visit.weekday: Int get() {
    val (y0, m, d) = ymd
    val y = if (m < 3) y0 - 1 else y0
    return (y + y / 4 - y / 100 + y / 400 + intArrayOf(0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4)[m - 1] + d + 6) % 7
}
fun Visit.isIn(year: Int, month: Int? = null): Boolean { val c = ymd; return c.first == year && (month == null || c.second == month) }

// MARK: - The year's goal: first visits

object YearGoal {
    /** Your first ever visit to each place, oldest first: a new place id AND a new brand. */
    fun firsts(visits: List<Visit>): List<Visit> {
        val keys = HashSet<String>(); val ids = HashSet<String>()
        return visits.map { (it.day ?: Visit.dayKey(it.visitDate)) to it }
            .sortedWith { a, b -> if (a.first != b.first) a.first.compareTo(b.first) else a.second.visitDate.compareTo(b.second.visitDate) }
            .mapNotNull { (_, v) ->
                val newID = ids.add(v.place.id); val newKey = keys.add(Outlet.key(v.place))
                if (newID && newKey) v else null
            }
    }
    /** The places that count for a year, by the day it was where you were. */
    fun spots(firsts: List<Visit>, year: Int): List<Visit> = firsts.filter { it.year == year }
}

// MARK: - Ranking order

object RankOrder {
    /** Best verdict first; within a verdict, the order it already had. */
    fun <T> byVerdict(list: List<T>, verdict: (T) -> Int): List<T> =
        list.withIndex().sortedWith { a, b ->
            val x = verdict(a.value); val y = verdict(b.value)
            if (x != y) y.compareTo(x) else a.index.compareTo(b.index)
        }.map { it.value }

    /** Your order with the top five's answers in it: the picks come in the order you chose, and no country's own order changes. */
    fun settle(order: List<Pair<String, String>>, picks: List<String>): List<String> {
        val country = HashMap<String, String>()
        for ((id, c) in order) country.putIfAbsent(id, c)
        val out = mutableListOf<String>(); val done = HashSet<String>()
        for (p in picks) {
            val c = country[p] ?: continue
            for ((id, oc) in order) {
                if (oc != c || p in done) continue
                if (done.add(id)) out.add(id)
            }
        }
        return out + order.map { it.first }.filter { it !in done }
    }
}

/** That country's ranking of a kind, with this spot's place in it (0 is the best). */
data class Standing(val pos: Int, val list: List<Place>, val country: String?)

/** A list split in two: spots still to do, and the ones you've been to. */
data class ListProgress(val todo: List<Place>, val done: List<Place>) {
    val total: Int get() = todo.size + done.size
    /** "4 of 12 done". Null until you've done one. */
    val line: String? get() = if (done.isEmpty()) null else L("%lld of %lld done", done.size, total)
}

/** A list the visit you just logged ticked a spot off. */
data class ListTick(val name: String, val done: Int, val total: Int) {
    companion object {
        fun line(hitList: Boolean, lists: List<ListTick>): String? {
            return when {
                !hitList && lists.isEmpty() -> null
                hitList && lists.isEmpty() -> L("Ticked off your Hit list")
                !hitList && lists.size == 1 -> L("%@: %lld of %lld done", lists[0].name, lists[0].done, lists[0].total)
                hitList && lists.size == 1 -> L("Ticked off your Hit list and %@", lists[0].name)
                !hitList && lists.size == 2 -> L("Ticked off %@ and %@", lists[0].name, lists[1].name)
                else -> L("Ticked off %lld of your lists", lists.size + if (hitList) 1 else 0)
            }
        }
    }
}

