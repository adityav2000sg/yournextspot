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
        // The same, the first time a version where the calendar is Pro opens: it was connected already.
        if (!d.contains(connectedKey)) d.edit().putBoolean(connectedKey, ChiliApp.instance.checkSelfPermission(android.Manifest.permission.READ_CALENDAR) == android.content.pm.PackageManager.PERMISSION_GRANTED).apply()
        Links.savedListAdded = SavedLists::add
    }
    // Your calendar is Pro altogether, wherever Chili would read it: past visits, reminders and trips. Putting something into it
    // ("Add to calendar") is the phone's own calendar app, reads nothing and stays free.
    private const val connectedKey = "free.calendar"
    /** Whoever connected it while it was free keeps it, on that phone. False here makes it Pro for them too: it stops being read, and what it found stays. */
    const val connectedKeep = false
    /** `--ez calendarPro true` in a test build: free, and it wasn't connected before, whatever else is on. */
    var testCalendar: Boolean? = null
    private val connectedBefore: Boolean get() = connectedKeep && d.getBoolean(connectedKey, false)
    /** Chili may ask for the calendar and read it. Having been here before isn't enough, and neither are prices that haven't come yet. */
    val calendar: Boolean get() = testCalendar ?: (Pro.works || connectedBefore || AppConfig.demo)

    /** December's year is everyone's. Any other time, and any city, is Pro. */
    fun hotTakesFree(year: Int?): Boolean = open || (com.adityavaidya.chili.app.passport.HotTakesSeason.on && year == com.adityavaidya.chili.app.passport.HotTakesSeason.year)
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

@Suppress("unused") private val keep = Account
