package com.adityavaidya.chili.app.pro

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Account
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.Outlet
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.SpotList
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * What's free, in one place (FreeRules.swift). What you put in is always free. What Chili works out for you is free up to a
 * point, and past it it's Chili Pro. Everyone who had Chili before keeps it all as it was. And with nothing to buy (no prices
 * yet, or none here), nothing locks.
 */
object FreeRules {
    const val scans = 5
    const val lists = 3
    /** How far back found visits go. Longer ago is Pro; typing one in never is. */
    const val pastMonths = 12
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    /** Nothing to count for them. */
    val open: Boolean get() = Pro.works || early || !Pro.canBuy || AppConfig.demo

    /** Asked once, the first time a version with these rules opens: this phone had already been through setup. */
    fun start() {
        if (!d.contains("free.early")) d.edit().putBoolean("free.early", d.getBoolean("onboarded", false)).apply()
        Links.savedListAdded = SavedLists::add
    }
    val early: Boolean get() = d.getBoolean("free.early", false) || Session.user?.early == true

    // Receipts, this month, on this phone. A clock moved back gives nothing.
    private val month: Int get() = LocalDate.now().let { it.year * 12 + it.monthValue }
    private val used: Int get() = if (month > d.getInt("free.scans.month", 0)) 0 else d.getInt("free.scans", 0)
    val canScan: Boolean get() = open || used < scans
    fun scanned() { if (!Pro.works && !AppConfig.demo) d.edit().putInt("free.scans", used + 1).putInt("free.scans.month", maxOf(month, d.getInt("free.scans.month", 0))).apply() }

    /** Lists you made yourself. A friend's you edit, and ones saved from someone's link, don't count. */
    fun ownLists(all: List<SpotList>): Int = all.count { !it.isEditor && !SavedLists.has(it.id) }
    fun canMakeList(all: List<SpotList>): Boolean = open || ownLists(all) < lists

    fun pastIsFree(date: Instant): Boolean = open || date >= LocalDate.now().minusMonths(pastMonths.toLong()).atStartOfDay(ZoneId.systemDefault()).toInstant()
    /** How far back the calendar is read, of what was asked for. */
    fun monthsBack(asked: Int): Int = if (open) asked else minOf(asked, pastMonths)

    /** One friend's tab is free for good, the rest are Pro. */
    fun tabIsFree(key: String, free: String?): Boolean = tripTabIsFree || free == null || free == key
    val tripTabIsFree: Boolean get() = Pro.works || !Pro.canBuy || AppConfig.demo
}

/** Lists that came from somebody else, kept on this phone so they never use up one of yours. */
object SavedLists {
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    fun add(id: String) { d.edit().putStringSet("lists.saved", (d.getStringSet("lists.saved", null) ?: emptySet()) + id).apply() }
    fun has(id: String): Boolean = d.getStringSet("lists.saved", null)?.contains(id) == true
}

/**
 * What someone really had from Chili Pro on this phone, for the film (ProTally.swift). Counted only while they have Pro, each
 * thing once. Kept per account, and never sent anywhere.
 */
object ProTally {
    @Serializable private data class Trip(val id: String, val cities: List<String>)
    @Serializable private data class Kept(
        @Serializable(with = InstantSerializer::class) val since: Instant = Instant.now(),
        val picks: Set<String> = emptySet(), val trips: List<Trip> = emptyList(), val questions: Set<String> = emptySet(), val asked: String = "",
        /** How often their guides had been opened when we first knew, and now. */
        val opensBefore: Int? = null, val opens: Int = 0,
    )
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val key get() = "pro.tally.${Session.user?.id ?: "phone"}"
    private fun read(): Kept = d.getString(key, null)?.let { runCatching { Api.json.decodeFromString<Kept>(it) }.getOrNull() } ?: Kept()
    private fun change(f: (Kept) -> Kept) { if (Pro.active && !AppConfig.demo) d.edit().putString(key, Api.json.encodeToString(f(read()))).apply() }

    fun picked(p: Place) = change { it.copy(picks = it.picks + Outlet.key(p)) }
    fun asked(q: String) { val s = q.trim(); if (s.isNotEmpty()) change { it.copy(questions = it.questions + s.lowercase(), asked = s) } }
    fun planned(id: String, cities: List<String>) = change { k -> if (k.trips.any { it.id == id }) k else k.copy(trips = k.trips + Trip(id, cities)) }
    fun guides(opened: Int) = change { it.copy(opensBefore = minOf(it.opensBefore ?: opened, opened), opens = opened) }

    data class Done(
        val since: Instant = Instant.now(), val picks: Int = 0, val went: Int = 0,
        /** The picks they went to and would go back to, best first. */
        val loved: List<String> = emptyList(), val lovedCount: Int = 0,
        val trips: Int = 0, val cities: List<String> = emptyList(), val questions: Int = 0, val asked: String = "", val opens: Int = 0,
    ) { val isEmpty get() = picks == 0 && trips == 0 && questions == 0 && opens == 0 }

    val done: Done get() {
        if (Pro.demoShop) return Done(Instant.now().minusSeconds(6 * 86_400), 31, 6, listOf("Kinoya", "3Fils", "Orfali Bros", "Boca", "Trèsind Studio"), 5, 2, listOf("Tokyo", "Istanbul"), 14, "Somewhere quiet near DIFC, just the two of us", 62)
        val k = read()
        // Somewhere they'd logged before it was picked is no find of ours.
        val from = k.since.atZone(ZoneId.systemDefault()).toLocalDate().atStartOfDay(ZoneId.systemDefault()).toInstant()
        val latest = Store.visits.filter { Outlet.key(it.place) in k.picks }.groupBy { Outlet.key(it.place) }.values.filter { v -> v.all { it.visitDate >= from } }.map { v -> v.maxBy { it.visitDate } }
        val good = latest.filter { it.rating.raw >= Rating.GoBack.raw }.sortedWith(compareByDescending<Visit> { it.rating.raw }.thenByDescending { it.visitDate })
        return Done(k.since, k.picks.size, latest.size, good.take(5).map { it.place.name }, good.size, k.trips.size,
            k.trips.reversed().flatMap { it.cities }.distinctBy { it.lowercase() }.take(3), k.questions.size, k.asked, maxOf(0, k.opens - (k.opensBefore ?: k.opens)))
    }
}

@Suppress("unused") private val keep = Account
