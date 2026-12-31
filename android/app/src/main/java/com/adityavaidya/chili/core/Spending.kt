package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.*
import java.time.*
import java.time.temporal.ChronoUnit

/* Weeks, months, years and dates of your own (Periods.swift). Part of Facts: which days a period holds, what it's compared with and how it's
   split into bars is worked out here and nowhere else. Days are the ones on the visit, never an instant, so nothing moves when you change time zone. */

data class Period(val by: By, /** Both included. */ val first: LocalDate, val last: LocalDate) {
    enum class By(val raw: String) { Week("week"), Month("month"), Year("year"), Dates("dates"); companion object { fun of(s: String?) = entries.firstOrNull { it.raw == s } } }
    val count: Int get() = ChronoUnit.DAYS.between(first, last).toInt() + 1
    fun holds(d: LocalDate) = d >= first && d <= last

    companion object {
        /** The one a day falls in. Weeks run Monday to Sunday, as everywhere in Chili. */
        fun week(d: LocalDate): Period { val m = d.minusDays((d.dayOfWeek.value - 1).toLong()); return Period(By.Week, m, m.plusDays(6)) }
        fun month(d: LocalDate) = Period(By.Month, d.withDayOfMonth(1), YearMonth.from(d).atEndOfMonth())
        fun year(y: Int) = Period(By.Year, LocalDate.of(y, 1, 1), LocalDate.of(y, 12, 31))
        /** Tapped in either order. */
        fun dates(a: LocalDate, b: LocalDate) = Period(By.Dates, minOf(a, b), maxOf(a, b))
        fun of(by: By, d: LocalDate) = when (by) { By.Week -> week(d); By.Month -> month(d); By.Year -> year(d.year); By.Dates -> dates(d, d) }
    }
    /** The next one or the one before. Your own dates don't step. */
    fun stepped(n: Int): Period = when (by) { By.Week -> week(first.plusDays(7L * n)); By.Month -> month(first.plusMonths(n.toLong())); By.Year -> year(first.year + n); By.Dates -> this }

    /** What it's fair to hold it against: the whole one before or, while this one is still running (`second`), the same number of days of it. 31 March against February is all of February. */
    fun before(today: LocalDate): Pair<Period, Boolean>? {
        if (by == By.Dates || today < first) return null
        val old = stepped(-1); if (today >= last) return old to false
        // A year is held against the same date, so a leap day doesn't push it along by one.
        val end = if (by == By.Year) YearMonth.of(old.first.year, today.monthValue).let { it.atDay(minOf(today.dayOfMonth, it.lengthOfMonth())) } else minOf(old.first.plusDays(ChronoUnit.DAYS.between(first, today)), old.last)
        return Period(by, old.first, end) to true
    }

    enum class Size { Day, Week, Month }
    data class Part(val size: Size, val days: Period) { val id: String get() = days.first.toString() }
    /** Its bars: days up to a fortnight, then weeks up to three months, then months. */
    val parts: List<Part> get() {
        if (by != By.Year && count <= 14) return (0 until count).map { val d = first.plusDays(it.toLong()); Part(Size.Day, dates(d, d)) }
        val weekly = by != By.Year && count <= 92; val out = ArrayList<Part>(); var from = first
        while (from <= last) {
            val whole = if (weekly) week(from) else month(from); val to = minOf(whole.last, last)
            // Whole months stay months, so a bar in a year can open its month.
            out.add(Part(if (weekly) Size.Week else Size.Month, if (from == whole.first && to == whole.last) whole else dates(from, to))); from = to.plusDays(1)
        }
        return out
    }
}

/** The calendar day a visit was, where you were. */
val Visit.ownDay: LocalDate get() = runCatching { LocalDate.parse(day ?: Visit.dayKey(visitDate)) }.getOrElse { DayText.day(visitDate) }

// MARK: - Money: what you spend, per currency, from your own visits' "What did it cost?" (MoneyAndTwin.swift)

/** Exchange rates from GET /fx, kept for 12 hours on the phone. No rates (offline, a 503): per-currency only. */
object FXRates {
    @Serializable data class Table(val base: String, val rates: Map<String, Double>, @Serializable(with = InstantSerializer::class) val updatedAt: Instant? = null, val credit: String? = null, val creditUrl: String? = null)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    var table by mutableStateOf(prefs.getString("fx.table", null)?.let { runCatching { Api.json.decodeFromString<Table>(it) }.getOrNull() }); private set
    suspend fun load() {
        if (Api.token == null || AppConfig.demo) return
        if (table != null && System.currentTimeMillis() - prefs.getLong("fx.at", 0) < 12L * 3_600_000) return
        val t = try { Api.call<Table>("GET", "/fx") } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        if (t.rates.isEmpty()) return
        table = t; prefs.edit().putString("fx.table", Api.json.encodeToString(t)).putLong("fx.at", System.currentTimeMillis()).apply()
    }
    /** amount / rates[from] * rates[to]; null when either rate is missing. */
    fun convert(v: Double, from: String, to: String): Double? {
        if (from == to) return v
        val r = table?.rates ?: return null; val a = r[from] ?: return null; val b = r[to] ?: return null
        return if (a > 0) v / a * b else null
    }
}

class MoneyData(val pots: List<Pot>, /** The currency totals are shown in. */ val home: String) {
    class Spend(val visit: Visit, val value: Double)
    /** One currency's spends, by ISO code ("S$", "SGD" and a "$" in Singapore are all SGD). "" is a cost with no currency. */
    class Pot(val code: String, val spends: List<Spend>) { val symbol: String get() = if (code.isEmpty()) "" else Currency.symbol(code) }
    val costed: Int get() = pots.sumOf { it.spends.size }
    /** Everything in the home currency, or null without rates. Costs with no known rate are left out. */
    val converted: List<Spend>? get() = if (FXRates.table == null) null else pots.filter { it.code.isNotEmpty() }.flatMap { p -> p.spends.mapNotNull { s -> FXRates.convert(s.value, p.code, home)?.let { Spend(s.visit, it) } } }

    companion object {
        private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        /** Your pick in Money. */
        var homePick by mutableStateOf(prefs.getString("money.home", null) ?: ""); private set
        fun pickHome(c: String) { homePick = c; prefs.edit().putString("money.home", c).apply() }

        /** The currency a cost is in: its own symbol or code, else the place's country. */
        fun code(symbol: String, country: String): String = if (symbol.isEmpty()) Currency.code(forCountry = country) ?: "" else Currency.code(forSymbol = symbol, country = country) ?: symbol
        fun make(): MoneyData {
            val groups = HashMap<String, MutableList<Spend>>()
            for (v in Store.visits) { val m = Money.parse(v.answer("cost") ?: continue) ?: continue; if (m.second > 0) groups.getOrPut(code(m.first, v.place.country)) { ArrayList() }.add(Spend(v, m.second)) }
            val home = homeCurrency(groups.values.flatten())
            fun weight(p: Pot) = p.spends.sumOf { FXRates.convert(it.value, p.code, home) ?: 0.0 }
            return MoneyData(groups.map { Pot(it.key, it.value) }.sortedWith(compareByDescending<Pot> { weight(it) }.thenByDescending { it.spends.size }.thenBy { it.code }), home)
        }
        /** Your pick in Money; else where most of your costed visits in the last 90 days were (at least 3), so a two-week trip doesn't flip it; else the phone's own currency. */
        private fun homeCurrency(all: List<Spend>): String {
            if (homePick.isNotEmpty()) return homePick
            val since = Instant.now().minusSeconds(90L * 86400)
            val top = all.filter { it.visit.visitDate >= since && it.visit.place.country.isNotEmpty() }.groupingBy { it.visit.place.country.uppercase() }.eachCount().entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).firstOrNull()
            if (top != null && top.value >= 3) Currency.code(forCountry = top.key)?.let { return it }
            return Currency.home
        }
    }
}

// MARK: - Taste twin: the friend whose verdicts match yours most

object TasteTwins {
    data class Twin(val friend: Friend, val shared: Int, val agreement: Int, val bothLoved: List<TasteTwin.Spot>, val splits: List<TasteTwin.Split>)
    var twin by mutableStateOf<Twin?>(null); private set
    private var loaded = Instant.MIN
    /** Sign-out: your twin is one of your friends, not the next person's. */
    fun reset() { twin = null; loaded = Instant.MIN }
    /** Quietly nothing when the server doesn't have it yet, you're offline, or no friend has three spots in common. */
    suspend fun load(force: Boolean = false) {
        if (AppConfig.demo || !(force || loaded < Instant.now().minusSeconds(600))) return
        loaded = Instant.now(); val who = Store.owner
        val r = try { Api.call<JsonElement>("GET", "/me/taste-twin") } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        if (Store.owner != who) return
        val t = (r as? JsonObject)?.get("twin") as? JsonObject
        fun n(k: String) = (t?.get(k) as? JsonPrimitive)?.intOrNull ?: 0
        val f = t?.get("friend")?.let { runCatching { Api.json.decodeFromJsonElement<Friend>(it) }.getOrNull() }
        twin = if (f == null || n("shared") < 3) null else Twin(f, n("shared"), n("agreement"), list(t?.get("bothLoved")), list(t?.get("splits")))
    }
    private inline fun <reified T> list(e: JsonElement?): List<T> = (e as? JsonArray)?.let { runCatching { Api.json.decodeFromJsonElement<List<T>>(it) }.getOrNull() } ?: emptyList()
}
