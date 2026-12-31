package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import java.util.TimeZone

/*
 * Friends' leaderboard (Leaderboard.swift): you and your friends this month, this year or all time, by new spots or cities.
 * Counts only, never which places. From GET /leaderboard; ranks come from the server (ties share one).
 */
enum class BoardPeriod(val raw: String) {
    Month("month"), Year("year"), All("all");
    val title get() = when (this) { Month -> L("This month"); Year -> L("This year"); All -> L("All time") }
    /** On the tabs over the list. */
    val short get() = when (this) { Month -> L("Month"); Year -> L("Year"); All -> L("All time") }
    companion object { fun of(raw: String?) = entries.firstOrNull { it.raw == raw } ?: Month }
}

enum class BoardMetric(val raw: String) {
    NewSpots("newSpots"), Cities("cities");
    val label get() = if (this == NewSpots) L("New spots") else L("Cities")
    fun count(n: Int) = if (this == NewSpots) L("%lld spots", n) else L("%lld cities", n)
    /** What the number means, under the board. */
    fun explain(p: BoardPeriod): String = if (this == NewSpots) when (p) {
        BoardPeriod.All -> L("Every spot each of you has been to.")
        BoardPeriod.Month -> L("Spots each of you went to for the first time this month.")
        BoardPeriod.Year -> L("Spots each of you went to for the first time this year.")
    } else when (p) {
        BoardPeriod.All -> L("Every city each of you has logged a visit in.")
        BoardPeriod.Month -> L("Cities each of you logged a visit in this month.")
        BoardPeriod.Year -> L("Cities each of you logged a visit in this year.")
    }
    companion object { fun of(raw: String?) = entries.firstOrNull { it.raw == raw } ?: NewSpots }
}

data class Leaderboard(val youShow: Boolean, val people: List<Person>) {
    @Serializable data class Ranks(val newSpots: Int? = null, val cities: Int? = null, val guidePlaces: Int? = null, val visits: Int? = null)
    @Serializable
    data class Person(val friend: Friend, val me: Boolean = false, val newSpots: Int = 0, val cities: Int = 0, val guidePlaces: Int = 0, val visits: Int = 0, val rank: Ranks = Ranks()) {
        fun count(m: BoardMetric) = if (m == BoardMetric.NewSpots) newSpots else cities
        fun place(m: BoardMetric) = if (m == BoardMetric.NewSpots) rank.newSpots else rank.cities
    }

    /** Without someone you've blocked or removed: everyone below them moves up one, as the server will have it. */
    fun without(id: String): Leaderboard {
        val gone = people.firstOrNull { it.friend.id == id && !it.me } ?: return this
        fun up(rank: Int?, past: Int?) = if (rank != null && past != null && rank > past) rank - 1 else rank
        return copy(people = people.filter { it.friend.id != id }.map { p ->
            p.copy(rank = Ranks(up(p.rank.newSpots, gone.rank.newSpots), up(p.rank.cities, gone.rank.cities), up(p.rank.guidePlaces, gone.rank.guidePlaces), up(p.rank.visits, gone.rank.visits)))
        })
    }

    /** By the metric's rank, nobody-yet last; on a tie you come first, then by name, so the order never jumps about. */
    fun sorted(m: BoardMetric): List<Person> = people.sortedWith(compareBy<Person> { it.place(m) ?: Int.MAX_VALUE }.thenByDescending { it.me }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.friend.name })
}

object Leaderboards {
    var boards by mutableStateOf(mapOf<BoardPeriod, Leaderboard>()); private set
    /** Periods whose last load didn't come back (offline, server busy). A 404 from an older server stays quiet. */
    var failed by mutableStateOf(setOf<BoardPeriod>()); private set
    private val fetchedAt = HashMap<BoardPeriod, Long>()
    /** Who your friends were when each board was asked for: somebody new isn't on it yet, somebody who left still is. */
    private val fetchedWith = HashMap<BoardPeriod, Set<String>>()
    /** Goes up when someone's dropped: an answer asked for before that may still have them. */
    private var drops = 0

    fun reset() { boards = emptyMap(); fetchedAt.clear(); fetchedWith.clear(); failed = emptySet() }

    /** Blocked or removed: off every board now, not the next time it's fetched. */
    fun drop(id: String) { drops += 1; boards = boards.mapValues { it.value.without(id) } }

    suspend fun load(period: BoardPeriod, force: Boolean = false) {
        if (AppConfig.demo) { boards = boards + (period to demo(period)); return }
        if (Api.token == null) return
        val friends = Store.friends.map { it.id }.toSet()
        val t = fetchedAt[period]
        if (!force && t != null && System.currentTimeMillis() - t < 300_000 && friends == (fetchedWith[period] ?: emptySet<String>())) return
        val who = Store.owner; val before = drops
        // Offline or the server busy: a Retry row once there's no board to show. Anything else stays hidden.
        val e = try { Api.call<JsonElement>("GET", "/leaderboard", query = mapOf("period" to period.raw, "tz" to TimeZone.getDefault().id)) }
        catch (x: CancellationException) { throw x } catch (x: Exception) { if (Store.owner == who && (x as? ApiError)?.retryable == true) failed = failed + period; return }
        if (Store.owner != who) return
        if (drops != before) return load(period, true)
        val b = Leaderboard((e.field("youShow") as? kotlinx.serialization.json.JsonPrimitive)?.content != "false", lossyList(e.field("people")))
        failed = failed - period
        boards = boards + (period to Store.hiddenPeople.fold(b) { x, id -> x.without(id) })
        fetchedAt[period] = System.currentTimeMillis(); fetchedWith[period] = friends
    }

    /** Demo: you and the three sample friends, with a tie and someone not on the board yet. */
    private fun demo(p: BoardPeriod): Leaderboard {
        // Yours are the ones Home and Passport count, so no two demo screens disagree. Priya is level with you this month.
        val month = p == BoardPeriod.Month; val year = p == BoardPeriod.Year
        val mine = if (month) Store.newThisMonth else if (year) YearGoal.spots(Store.firstVisits, Facts.thisYear).size else Facts.spots(Store.visits).size
        val counts = listOf(
            Triple(Friend("me", "You"), true, listOf(mine, if (month) 1 else Store.cityCount, if (month) 2 else 4)),
            Triple(Friend("f-priya", "Priya"), false, if (month) listOf(mine, 2, 1) else if (year) listOf(44, 3, 12) else listOf(70, 5, 15)),
            Triple(Friend("f-arjun", "Arjun"), false, if (month) listOf(2, 1, 0) else if (year) listOf(21, 4, 3) else listOf(52, 7, 6)),
            Triple(Friend("f-mei", "Mei"), false, if (month) listOf(1, 1, 3) else if (year) listOf(17, 2, 9) else listOf(29, 3, 11)),
        )
        fun ranks(i: Int): Map<String, Int> {
            val s = counts.filter { it.third[i] > 0 }.sortedByDescending { it.third[i] }
            return s.associate { row -> row.first.id to s.indexOfFirst { it.third[i] == row.third[i] } + 1 }
        }
        val r = (0..2).map(::ranks)
        return Leaderboard(true, counts.map { (f, me, c) -> Leaderboard.Person(f, me, c[0], c[1], c[2], c[0] + 2, Leaderboard.Ranks(r[0][f.id], r[1][f.id], r[2][f.id])) })
    }
}
