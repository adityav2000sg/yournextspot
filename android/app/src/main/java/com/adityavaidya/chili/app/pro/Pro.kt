package com.adityavaidya.chili.app.pro

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Account
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.MeUser
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.art.CardFinish
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import java.time.Instant
import java.time.ZonedDateTime
import kotlin.math.floor

/*
 * Chili Pro: who has it, buying it, and what the card wears (ChiliPro.swift).
 *
 * The iPhone sells it through the App Store. On Android it will be Google Play, once there's a Play account and the server can
 * check Google's purchases. Until then there is no [ProShop], so nothing is on sale here. The iPhone has a rule for that (a
 * country where Pro isn't sold): everything Chili does is open, and nothing asks anyone to pay. Someone who bought Pro on an
 * iPhone has it here too, because the account says so.
 */

/** Where Pro is bought. Google Play's goes in here when buying is switched on. */
interface ProShop {
    /** The plans on sale. Null: no answer, which changes nothing. Empty: nothing to sell here. */
    suspend fun plans(): List<Pro.Plan>?
    suspend fun buy(plan: Pro.Plan): Pro.Outcome
    /** What this phone's store account has now. Null: nothing. */
    suspend fun current(): Pro.Current?
    /** Asks the store again. Null when it worked, else what to say. */
    suspend fun restore(): String?
}

object Pro {
    const val yearlyID = "com.adityavaidya.chili.pro.yearly"
    const val monthlyID = "com.adityavaidya.chili.pro.monthly"
    const val lifetimeID = "com.adityavaidya.chili.pro.lifetime"
    val ids = listOf(yearlyID, monthlyID, lifetimeID)

    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    var shop: ProShop? = null

    var active by mutableStateOf(d.getBoolean("pro.active", false))
        private set
    private var fromStore: Boolean
        get() = d.getBoolean("pro.store", false)
        set(v) { d.edit().putBoolean("pro.store", v).apply() }
    /** The card's finish changed here and the account hasn't heard yet. */
    private var finishWaiting: Boolean
        get() = d.getBoolean("pro.finishWaiting", false)
        set(v) { d.edit().putBoolean("pro.finishWaiting", v).apply() }

    // MARK: Where Pro isn't on sale

    var notSold by mutableStateOf(d.getBoolean("pro.notSold", true))
        private set
    /** Everything Chili does is open: you have Pro, or there's no way to get it here. How things look still goes by `active`. */
    val works: Boolean get() = active || notSold
    private fun sold(on: Boolean) { if (notSold == on) { notSold = !on; d.edit().putBoolean("pro.notSold", !on).apply() } }

    /** Pro on or off, from the store and the account together. Turning off puts the finish back; nothing you've logged is touched. */
    private fun settle() {
        val now = fromStore || Session.user?.pro == true || demoBought
        if (now == active) return
        val was = active
        active = now
        d.edit().putBoolean("pro.active", now).apply()
        if (was && CardFinish.palette.containsKey(CardWear.choice)) wear("")
    }

    // MARK: The card's finish

    /** Puts a finish on the card: a type's key (Pro), "scoville" (earned by inviting), or "" for your type's own. */
    fun wear(key: String) {
        if (key == CardWear.choice) return
        CardWear.choice = key
        finishWaiting = true
        Session.scope.launch { sendFinish() }
    }

    @Serializable private data class UserAnswer(val user: MeUser)
    private suspend fun sendFinish() {
        val me = Session.user?.id
        if (!finishWaiting || AppConfig.demo || Api.token == null || me == null) return
        val choice = CardWear.choice
        val key = choice.takeIf { it == CardWear.type || (active && CardFinish.palette.containsKey(it)) }
        // Null has to be sent as null: a missing key would mean "leave it".
        val body = buildJsonObject { put("cardFinish", key?.let { JsonPrimitive(it) } ?: JsonNull) }
        val (status, text) = runCatching { Api.sendReading("PATCH", "/me", body) }.getOrNull() ?: return
        val r = if (status in 200..299) runCatching { Api.json.decodeFromString<UserAnswer>(text) }.getOrNull() else null
        // A server from before Pro says yes and forgets it.
        if (r == null || r.user.pro == null || Session.user?.id != me) return
        // Changed again while that was on its way: the newer one goes next.
        if (CardWear.choice != choice) { sendFinish(); return }
        finishWaiting = false
        Session.save(r.user)
    }

    /** The account changed (sign-in, sign-out, a fresh /me): its Pro, and the finish picked on another phone. */
    fun accountSaid(u: MeUser?) {
        if (u != null && u.pro != null && !finishWaiting) {
            val theirs = u.cardFinish?.takeIf { CardWear.onAccount(it) }
            // Scoville lives on the phone: only another finish replaces it.
            if (theirs != null || CardWear.onAccount(CardWear.choice)) CardWear.choice = theirs ?: ""
        }
        settle()
    }
    /** Sign-out: the finish belonged to that account. A subscription belongs to the store account, so it stays. */
    fun forgetAccount() {
        finishWaiting = false
        d.edit().remove("pro.sent").apply()
        if (CardWear.onAccount(CardWear.choice)) CardWear.choice = ""
        settle()
    }

    // MARK: Plans

    /** How long Pro is free for to begin with, and what Chili says about it. */
    enum class FreeTime {
        week, month;
        val ends: Instant get() = ZonedDateTime.now().let { if (this == week) it.plusDays(7) else it.plusMonths(1) }.toInstant()
        val button: String get() = if (this == week) L("Try a week free") else L("Try a month free")
        val note: String get() = if (this == week) L("First week free.") else L("First month free.")
        val over: String get() = if (this == week) L("Your free week is ending") else L("Your free month is ending")
    }
    val freeNow: FreeTime get() = plans.firstOrNull { it.id == current?.productID }?.free ?: FreeTime.month

    /** One way to pay. The price is always the store's own words. */
    data class Plan(
        val id: String, val price: String,
        /** The yearly price spread over twelve months. */
        val aMonth: String? = null,
        /** What a year saves against twelve months of monthly, in whole percent, rounded down. */
        val saves: Int? = null,
        /** Free first, for someone who hasn't had a trial. */
        val trial: Boolean = false, val free: FreeTime = FreeTime.month,
    ) { val yearly get() = id == yearlyID; val lifetime get() = id == lifetimeID }
    /** What you have now, for the Chili Pro page. */
    data class Current(val expires: Instant?, val renews: Boolean, val trial: Boolean, val productID: String, val stillPaying: Boolean = false) { val lifetime get() = productID == lifetimeID }
    sealed interface Outcome { data object Bought : Outcome; data object Waiting : Outcome; data object Cancelled : Outcome; data class Failed(val why: String) : Outcome }

    var plans by mutableStateOf<List<Plan>>(emptyList())
        private set
    var loadingPlans by mutableStateOf(false)
        private set
    var current by mutableStateOf<Current?>(null)
        private set
    private var asked = 0
    /** `--ez proDemo true` in a test build: sample prices, and buying just works, so the screens can be looked at. */
    var demoShop = false
    private var demoBought = false
    fun buyDemo() { demoBought = true; settle() }

    /** Fills the session's hooks and asks the shop. Called once, when Chili starts. */
    fun start() {
        Links.proAccountSaid = ::accountSaid
        Account.onWipe { forgetAccount() }
        settle()
        Session.scope.launch { refresh(); loadPlans() }
    }

    /** The store has at least one plan to sell. */
    val canBuy: Boolean get() = plans.isNotEmpty()

    /** Asked at launch, and again each time Chili comes to the front until there are prices. */
    suspend fun loadPlans() {
        if (loadingPlans) return
        loadingPlans = true
        asked += 1
        val mine = asked
        // After a while the screen says so and offers another try. An answer that comes later still counts.
        val limit: Job = Session.scope.launch { delay(12_000); if (asked == mine) loadingPlans = false }
        val answer = when {
            demoShop -> listOf(Plan(yearlyID, "US$49.99", "US$4.17", 30, trial = true), Plan(monthlyID, "US$5.99", trial = true), Plan(lifetimeID, "US$149.99"))
            shop == null -> emptyList()
            else -> shop?.plans()
        }
        limit.cancel()
        if (asked == mine) loadingPlans = false
        // A late, empty answer never takes away prices a second try already brought.
        if (!answer.isNullOrEmpty() || plans.isEmpty()) plans = answer ?: emptyList()
        if (plans.isNotEmpty()) sold(true) else if (answer != null) sold(false)
    }

    /** 49.99 against 12 × 5.99 is 30. Nothing when a year saves nothing worth saying. */
    fun saving(year: Double, month: Double): Int? = if (year <= 0 || month <= 0) null else floor((1 - year / (month * 12)) * 100 + 0.000001).toInt().takeIf { it >= 1 }

    suspend fun buy(plan: Plan, from: ProFrom): Outcome {
        if (demoShop) { delay(600); buyDemo(); return Outcome.Bought }
        val s = shop ?: return Outcome.Cancelled
        val o = s.buy(plan)
        if (o == Outcome.Bought) {
            fromStore = true
            settle()
            ProSeen.count(if (plan.trial) ProSeen.Did.trial else ProSeen.Did.bought, from)
            refresh()
        }
        return o
    }
    /** Null when it worked or you backed out, else what to say. */
    suspend fun restore(): String? { val said = shop?.restore(); refresh(); return if (active) null else said }

    suspend fun refresh() {
        val s = shop ?: run { if (fromStore) { fromStore = false; settle() }; return }
        val c = s.current()
        current = c
        fromStore = c != null
        settle()
        sendFinish()
    }
}

// MARK: - What the card is wearing

object CardWear {
    /** First Edition's art. Only the people the server gives it to can wear it. */
    const val first = "first"
    /** The choice of someone with First Edition who'd rather wear their eating type's own card. */
    const val type = "type"
    private const val KEY = "card.finish"
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    val hasFirst: Boolean get() = Session.user?.edition != null
    /** Ten people joined through you, or you're Chili's founder (InviteLadder.hasScoville). */
    val hasScoville: Boolean get() = Session.user?.let { it.founder == true || (it.invitedCount ?: 0) >= 10 } ?: false

    /** What to save when this finish is picked. */
    fun choiceFor(key: String, own: String?): String = if (key == first) "" else if (key == own) (if (hasFirst) type else "") else key
    /** The choices the account keeps; Scoville lives on the phone. */
    fun onAccount(choice: String): Boolean = choice == type || CardFinish.palette.containsKey(choice)

    /** "" is your type's own finish (or First Edition); "scoville" is the invite reward; anything else is another type's key, with Pro. */
    private var shown by mutableStateOf(d.getString(KEY, "") ?: "")
    var choice: String
        get() { val now = d.getString(KEY, "") ?: ""; return if (shown == now) shown else now }
        internal set(v) { d.edit().putString(KEY, v).apply(); shown = v }

    /** The key that shows: the choice when you may wear it, else your type's own. */
    fun worn(choice: String, own: String): String {
        if (choice == type) return own
        val usual = if (hasFirst) first else own
        if (choice == "scoville") return if (hasScoville) choice else usual
        return if (Pro.active && CardFinish.palette.containsKey(choice)) choice else usual
    }
}

// MARK: - Counting the Chili Pro screen (ProSeen.swift). A count on the server, never who.

enum class ProFrom { trip, picks, guide, ask, hottakes, setup, settings, open, answer, home, friends, receipt, list, filter, past, calendar, other }

object ProSeen {
    enum class Did { seen, trial, bought }
    @Serializable private data class Body(val from: String, val did: String, val first: Boolean)
    fun count(did: Did, from: ProFrom) {
        val me = Session.user?.id ?: return
        // Nothing is on sale here, so there's nothing to count.
        if (AppConfig.demo || Api.token == null || Pro.notSold) return
        val d = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        val key = "pro.seen.${did.name}.$me"; val first = !d.getBoolean(key, false)
        d.edit().putBoolean(key, true).apply()
        Session.scope.launch { runCatching { Api.send("POST", "/pro/seen", Api.body(Body(from.name, did.name, first))) } }
    }
}

// MARK: - What Chili asks for when it opens: Pro, or a rating (ProTiming.swift)

object ProTiming {
    /** What this phone remembers: how many openings could have asked, and whether the rating is next. */
    @Serializable data class Seen(val openings: Int = 0, val rating: Boolean = false)
    enum class Turn { offer, rate }
    /** Nobody is asked for anything before they've logged this many places. */
    const val places = 3
    /** Pro doesn't come up by itself before they've logged on this many different days (Boss, 2 January 2027). */
    const val days = 2
    /** The days somebody logged on, from when each visit was put in, not when it happened: three old dinners added in one evening are one day. */
    fun days(logged: List<Instant>, zone: java.time.ZoneId = java.time.ZoneId.systemDefault()): Int = logged.map { it.atZone(zone).toLocalDate() }.toSet().size
    /** Away for less than this, in seconds, it's still the same visit. */
    const val away = 5 * 60L

    fun turn(s: Seen, places: Int, days: Int, sells: Boolean, ratingDue: Boolean, every: Int): Turn? {
        if (places < this.places || every <= 0 || s.openings % every != 0) return null
        if (ratingDue && (s.rating || !sells)) return Turn.rate
        return if (sells && days >= this.days) Turn.offer else null
    }
    fun next(s: Seen, did: Turn?): Seen = Seen(s.openings + 1, if (did == null) s.rating else did == Turn.offer)

    /** Which reminder free time is due inside Chili: 1 with three days left, 2 with two. */
    fun reminder(ends: Instant, renews: Boolean, now: Instant): Int? {
        val left = (ends.toEpochMilli() - now.toEpochMilli()) / 3_600_000.0
        if (left <= 0 || left > 72) return null
        if (left > 48) return 1
        return if (left > 24 || !renews) 2 else null
    }
}

@Suppress("unused") private val keep = InstantSerializer
