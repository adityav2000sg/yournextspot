package com.adityavaidya.chili.app.passport

import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.L

/** Passport's numbers, computed from your own visits. Every block follows the filter (PassportData in PassportView.swift). */
class PassportData(
    /** A place with several outlets is one spot, as on Home. */
    val spots: Int, val visits: Int, val areas: Int,
    /** Never ... Obsessed. */
    val critic: List<Int>,
    /** When you're out the most. Null until there's a habit to name. */
    val peak: Facts.Peak?,
    /** Monday to Sunday. */
    val days: List<Int>,
    val cities: List<Row>,
    /** Cities, without the spots saved with no city ("Elsewhere" has a row, but it isn't one). */
    val cityCount: Int,
    val bests: List<Best>,
    val crew: Crew,
) {
    class Row(val id: String, val spots: Int)
    /** [friend] null: you, on your own. [tied]: everyone sharing the top spot, shown as a stack of faces. */
    class Crew(val title: String, val name: String, val friend: Friend?, val detail: String, val foot: String, val tied: List<Friend> = emptyList())
    /** The rating you give most; a tie goes to the higher one. */
    val topRating: Rating get() = Facts.usual(critic)

    /** A personal best: what it is, its answer, and the line under it. One about a place opens the place. */
    class Best(val title: String, val answer: String, val detail: String, val place: Place? = null)
    companion object {
        fun make(e: Experience?): PassportData {
            val vs = Store.visits.filter { e == null || it.place.experience == e }
            val critic = IntArray(5); vs.forEach { critic[it.rating.raw - 1]++ }
            // Spots per city in one pass, not a scan of every visit for each city.
            val spotsIn = HashMap<String, HashSet<String>>(); vs.forEach { spotsIn.getOrPut(it.place.cityKey) { HashSet() } += Outlet.key(it.place) }
            // By the spots their bars and pins show; level, the order Home has them in.
            val cities = Store.cities.filter { it.id.isNotEmpty() }.map { Row(it.id, spotsIn[it.id]?.size ?: 0) }.filter { it.spots > 0 }.sortedByDescending { it.spots }
            return PassportData(vs.map { Outlet.key(it.place) }.toSet().size, vs.size, Facts.areas(vs).size, critic.toList(), Facts.peak(vs), Facts.days(vs), cities, Facts.cities(vs).size, bests(vs, e), crew(vs, e))
        }

        private fun bests(vs: List<Visit>, e: Experience?): List<Best> = buildList {
            Facts.busiestMonth(vs)?.takeIf { it.second > 1 }?.let { (m, n) -> add(Best(L("Busiest month"), Days.say(m.date, "MMMMy"), if (e == Experience.Coffee) L("%lld café visits", n) else if (e == Experience.Bar) L("%lld bar visits", n) else L("%lld visits", n))) }
            Facts.regular(vs)?.let { (p, n) -> add(Best(L("Your regular"), p.name, L("%lld visits", n), p)) }
            Facts.obsession(vs, Store.rankedOverall)?.let { o -> add(Best(L("Most obsessed with"), o.place.name, if (o.running > 1) L("Obsessed %lld times running", o.running) else if (o.visits == 1) L("Straight to Obsessed") else L("%lld visits", o.visits), o.place)) }
            Facts.newestMonth(vs)?.takeIf { it.second > 1 }?.let { (m, n) -> add(Best(L("Most new spots"), Days.say(m.date, "MMMMy"), L("%lld places you'd never been", n))) }
        }

        private fun crew(vs: List<Visit>, e: Experience?): Crew {
            val crew = Store.crew(vs); val solo = vs.count { Store.company(it).isEmpty() }
            val title = when (e) { Experience.Coffee -> L("Who you go to cafés with most"); Experience.Bar -> L("Who you go to bars with most"); Experience.Restaurant -> L("Who you eat out with most"); null -> L("Who you go out with most") }
            // Each a whole phrase, so it can be translated and counted properly.
            fun together(n: Int) = when (e) { Experience.Restaurant -> L("%lld meals together", n); Experience.Coffee -> L("%lld café visits together", n); Experience.Bar -> L("%lld rounds together", n); null -> L("%lld outings together", n) }
            fun alone(n: Int) = when (e) { Experience.Restaurant -> L("%lld solo meals", n); Experience.Coffee -> L("%lld solo café visits", n); Experience.Bar -> L("%lld solo rounds", n); null -> L("%lld solo outings", n) }
            fun each(n: Int) = when (e) { Experience.Restaurant -> L("%lld meals each", n); Experience.Coffee -> L("%lld café visits each", n); Experience.Bar -> L("%lld rounds each", n); null -> L("%lld outings each", n) }
            fun friend(p: Facts.Person) = Store.friends.firstOrNull { "u:" + it.id == p.key } ?: Friend(p.name, p.name)
            val top = crew.firstOrNull(); val tied = Facts.leaders(crew)
            if (tied.size > 1) {
                val n = tied[0].n; val faces = tied.take(3).map(::friend); val keys = tied.map { it.key }.toSet()
                if (n == 1) {
                    val one = vs.any { v -> Store.company(v).map { it.first }.toSet().containsAll(keys) }
                    // Everyone came to the same one: nobody's ahead, and saying so beats picking one at random.
                    return if (one) Crew(title, L("It's a tie"), null, L("%lld people, one outing", tied.size), L("You've only been out together once, so everyone is level."), faces)
                    else Crew(title, L("It's a tie"), null, L("%lld people", tied.size) + ", " + each(1), L("Several people are level right now."), faces)
                }
                return Crew(title, if (tied.size == 2) L("%@ and %@", tied[0].name, tied[1].name) else L("A %lld-way tie", tied.size), null, each(n), L("They're level right now."), faces)
            }
            val foot = if (crew.size > 1) {
                // Close is three quarters of the way there. Two against twenty isn't.
                if (crew[1].n * 4 >= crew[0].n * 3) L("%@ is close behind on %lld.", crew[1].name, crew[1].n) else L("Next is %@, on %lld.", crew[1].name, crew[1].n)
            } else if (crew.isEmpty()) (if (vs.isEmpty()) L("Add who came along when you log a spot.") else L("You went on your own every time."))
            else L("You went on your own %lld times.", solo)
            return Crew(title, top?.name ?: L("Just you"), top?.let(::friend), top?.let { together(it.n) } ?: alone(solo), foot)
        }
    }
}

/** "Thursdays", for "You go out most on". The other languages say it with the day's plain name. */
val Facts.Peak.often: String get() = if (com.adityavaidya.chili.kit.L10n.language == "en") Facts.andList(weekdays.map { Facts.dayName(it) + "s" }) else label
