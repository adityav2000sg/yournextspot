package com.adityavaidya.chili.app.pro

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.Outlet
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Store
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import java.time.Instant
import java.time.ZoneId

/**
 * What someone really had from Chili Pro on this phone, for the film (ProTally.swift). Counted only while they have Pro, each thing
 * once. Kept per account, and never sent anywhere. Opens of their guide come from the server; only the ones since they went Pro count.
 */
object ProTally {
    @Serializable private data class Trip(val id: String, val cities: List<String>)
    @Serializable private data class Kept(
        @Serializable(InstantSerializer::class) val since: Instant = Instant.now(), val picks: Set<String> = emptySet(), val trips: List<Trip> = emptyList(),
        val questions: Set<String> = emptySet(), val asked: String = "", val opensBefore: Int? = null, val opens: Int = 0,
    )
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var kept by mutableStateOf(Kept())
    private var whose = ""
    /** `--es proTally full|quiet|none` in a test build. */
    var test: String? = null

    private fun change(f: (Kept) -> Kept) {
        if (!Pro.active || AppConfig.demo) return
        read(); kept = f(kept)
        d.edit().putString(key, Api.json.encodeToString(kept)).apply()
    }
    fun picked(p: Place) = change { it.copy(picks = it.picks + Outlet.key(p)) }
    fun asked(question: String) { val q = question.trim(); if (q.isNotEmpty()) change { it.copy(questions = it.questions + q.lowercase(), asked = q) } }
    fun planned(id: String, cities: List<String>) = change { k -> if (k.trips.any { it.id == id }) k else k.copy(trips = k.trips + Trip(id, cities)) }
    /** How often all their guides have been opened, as the server says it. */
    fun guides(n: Int) = change { it.copy(opensBefore = minOf(it.opensBefore ?: n, n), opens = n) }

    @Serializable private data class Guides(val guides: List<Guide> = emptyList())
    @Serializable private data class Guide(val opens: Int = 0)
    /** Asks the account how often their guides have been opened. Null: no answer. */
    suspend fun guideOpens(): Int? = if (AppConfig.demo || Api.token == null) null else runCatching { Api.call<Guides>("GET", "/my-guides").guides.sumOf { it.opens } }.getOrNull()

    private val key get() = "pro.tally.${Session.user?.id ?: "phone"}"
    /** Another account signed in: its own counts. */
    fun read() {
        if (whose == key) return
        whose = key
        kept = d.getString(key, null)?.let { runCatching { Api.json.decodeFromString<Kept>(it) }.getOrNull() } ?: Kept()
    }

    data class Done(
        val since: Instant = Instant.now(), val picks: Int = 0, val went: Int = 0,
        /** The picks they went to and would go back to, best first, and how many of those there are, names shown or not. */
        val loved: List<String> = emptyList(), val lovedCount: Int = 0,
        val trips: Int = 0, val cities: List<String> = emptyList(), val questions: Int = 0, val asked: String = "", val opens: Int = 0,
    ) { val isEmpty get() = picks == 0 && trips == 0 && questions == 0 && opens == 0 }

    val done: Done get() {
        val week = Instant.now().minusSeconds(6 * 86_400)
        when (test ?: if (Pro.demoShop) "full" else null) {
            "full" -> return Done(week, 31, 6, listOf("Kinoya", "3Fils", "Orfali Bros", "Boca", "Trèsind Studio"), 5, 2, listOf("Tokyo", "Istanbul"), 14, "Somewhere quiet near DIFC, just the two of us", 62)
            "quiet" -> return Done(week, picks = 1)
            "none" -> return Done()
        }
        val k = kept
        // Somewhere they'd logged before it was picked is no find of ours.
        val zone = ZoneId.systemDefault(); val from = k.since.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant()
        val latest = Store.visits.filter { Outlet.key(it.place) in k.picks }.groupBy { Outlet.key(it.place) }.values.filter { l -> l.all { it.visitDate >= from } }.map { l -> l.maxBy { it.visitDate } }
        val good = latest.filter { it.rating.raw >= Rating.GoBack.raw }.sortedWith(compareByDescending<com.adityavaidya.chili.core.Visit> { it.rating.raw }.thenByDescending { it.visitDate })
        return Done(k.since, k.picks.size, latest.size, good.take(5).map { it.place.name }, good.size, k.trips.size,
            k.trips.reversed().flatMap { it.cities }.distinctBy { it.lowercase() }.take(3), k.questions.size, k.asked, maxOf(0, k.opens - (k.opensBefore ?: k.opens)))
    }
}
