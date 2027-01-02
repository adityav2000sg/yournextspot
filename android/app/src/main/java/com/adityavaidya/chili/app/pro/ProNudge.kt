package com.adityavaidya.chili.app.pro

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import java.time.Instant
import kotlinx.serialization.encodeToString
import java.time.LocalDate

/** Asking for a rating (ReviewAsk in Growth.swift). [ask] is Google Play's own request, there once Chili is on Google Play. */
object ReviewAsk {
    var ask: ((android.app.Activity) -> Unit)? = null
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val version get() = com.adityavaidya.chili.BuildConfig.VERSION_NAME
    /** The first time this person was signed in on this phone: the first day after that is left alone. */
    fun noteSignedIn() { if (!d.contains("review.firstSeen")) d.edit().putLong("review.firstSeen", System.currentTimeMillis()).apply() }
    fun due(logs: Int): Boolean {
        if (ask == null || ProNudge.discountToday || AppConfig.demo || logs < 3 || !d.getBoolean("onboarded", false)) return false
        val now = System.currentTimeMillis(); val first = d.getLong("review.firstSeen", 0)
        if (first == 0L || now - first < 86_400_000L || d.getString("review.lastVersion", null) == version) return false
        return now - d.getLong("review.lastAsk", 0) >= 120 * 86_400_000L
    }
    fun asked() = d.edit().putLong("review.lastAsk", System.currentTimeMillis()).putString("review.lastVersion", version).apply()
}

/**
 * What Chili asks for by itself when it opens (ProNudge.swift): one thing each time, once there's a page to see and nothing in the way, and never
 * when it was opened for something. A picture that sells Pro and the store's rating request take turns (ProTiming); near the end of the free time,
 * what it did for them and when it ends (ProFilm). With nothing on sale there is nothing to offer, so none of it comes up.
 */
object ProNudge {
    /** The price screen, up by itself. */
    var offering by mutableStateOf(false)
    /** The free time's reminder. */
    var ending by mutableStateOf<Week?>(null)
    data class Week(val ends: Instant, val renews: Boolean)
    /** `--es proNudge offer|renewing|leaving` in a test build. */
    var test: String? = null

    private var taken = false; private var looked = false; private var shown = false
    /** This opening has had its one thing: the others leave it alone. */
    var used = false; private set
    private var left: Instant? = null; private var tapped = false; private var opening = 0
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** Something else that is about to come up by itself, or a question asked only once, that goes first (What's new, "Been out with friends before?"). */
    val before = mutableListOf<suspend () -> Boolean>()
    val busy = mutableListOf<() -> Boolean>()

    /** Went out of sight. Back within five minutes, it's still the same visit. */
    fun away() { left = Instant.now(); taken = false; tapped = false }
    /** Chili was opened for something, or something else has had this opening. */
    fun take() { taken = true }
    /** Another question Chili asks by itself has come up: that's this opening's one thing. */
    fun use() { taken = true; used = true }
    /** The alert about the free time, tapped: that's what it was opened for. */
    fun tappedAlert(a: android.app.Activity) { taken = true; tapped = true; Session.scope.launch { showTapped(a) } }

    fun opened(a: android.app.Activity, here: () -> Boolean) {
        left?.let { l -> left = null; if (Instant.now().epochSecond - l.epochSecond >= ProTiming.away) { looked = false; shown = false; used = false; opening += 1 } else return }
        if (looked) return
        looked = true
        val mine = opening
        Session.scope.launch { look(a, mine, here) }
    }

    private suspend fun look(a: android.app.Activity, mine: Int, here: () -> Boolean) {
        val started = System.currentTimeMillis()
        delay(1000)
        if (tapped) { showTapped(a); return }
        // The questions Chili asks once ever go first, or with one of these at every opening they'd never get a turn.
        if (opening == 0 && before.any { it() }) return
        test?.let { v ->
            if (taken) return
            used = true
            if (v == "offer") { Pro.loadPlans(); offering = true } else ending = Week(Instant.now().plusSeconds(47 * 3600), v == "renewing")
            return
        }
        if (AppConfig.demo) return
        // Still that opening, nothing begun, and they haven't been waiting on a slow line for it.
        fun calm() = !taken && mine == opening && here() && System.currentTimeMillis() - started < 8000 && a.hasWindowFocus() && GoingPro.opening == null && busy.none { it() }
        if (!calm()) return
        Pro.refresh()
        val w = week; val n = w?.let { ProTiming.reminder(it.ends, it.renews, Instant.now()) }
        if (w != null && n != null) {
            if (reminded != mark(w, n) && settled(::calm)) { reminded = mark(w, n); used = true; ending = w }
            return
        }
        if (Store.spotCount < ProTiming.places) return
        if (turn == ProTiming.Turn.offer) { Session.refresh(); if (!Pro.canBuy) Pro.loadPlans() }
        if (!calm()) return
        val now = turn
        when (now) {
            ProTiming.Turn.offer -> { if (!Pro.canBuy || !settled(::calm)) return; used = true; offering = true }
            ProTiming.Turn.rate -> { used = true; ReviewAsk.asked(); ReviewAsk.ask?.invoke(a) }
            null -> {}
        }
        seen = ProTiming.next(seen, now)
    }
    /** Long enough for a tap that just landed to have opened its sheet (ByItself). */
    private suspend fun settled(calm: () -> Boolean): Boolean { delay(350); return calm() }

    private var seen: ProTiming.Seen
        get() = d.getString("pro.nudge", null)?.let { runCatching { Api.json.decodeFromString<ProTiming.Seen>(it) }.getOrNull() } ?: ProTiming.Seen()
        set(v) { d.edit().putString("pro.nudge", Api.json.encodeToString(v)).apply() }
    /** How often, as the server last said. Kept with the account, so it holds without signal too. */
    private val every get() = Session.user?.proAskEvery ?: 1
    /** Different days they've logged on. Visits from before Chili kept that go by their own day. */
    private val days: Int get() = ProTiming.days(Store.visits.map { it.loggedAt ?: it.visitDate })
    private val turn get() = ProTiming.turn(seen, Store.spotCount, days, !Pro.works, ReviewAsk.due(Store.visits.size), every)
    /** Another place about to put up the price screen without being asked (a good answer in Ask) checks this first. */
    val mayOffer: Boolean get() = !Pro.works && !AppConfig.demo && !shown && every > 0 && Store.spotCount >= ProTiming.places && days >= ProTiming.days
    /** The price screen is up, asked for or not. */
    fun priceShown() { shown = true }
    /** The friends discount is on screen: no rating for the rest of the day, so the two never look like a trade. */
    fun discountShown() = d.edit().putLong("pro.discountDay", LocalDate.now().toEpochDay()).apply()
    val discountToday: Boolean get() = d.getLong("pro.discountDay", -1) == LocalDate.now().toEpochDay()

    private val week: Week? get() { val c = Pro.current ?: return null; val e = c.expires ?: return null; return if (c.trial && e > Instant.now()) Week(e, c.renews) else null }
    private var reminded: String get() = d.getString("pro.reminded", "") ?: ""; set(v) { d.edit().putString("pro.reminded", v).apply() }
    private fun mark(w: Week, n: Int) = "${w.ends.epochSecond}|$n"
    /** Whatever the hour, and even over a page they'd left open: they asked for it. */
    private suspend fun showTapped(a: android.app.Activity) {
        if (!tapped) return
        Pro.refresh(); val w = week
        if (!tapped || w == null) { tapped = false; return }
        tapped = false
        ProTiming.reminder(w.ends, w.renews, Instant.now())?.let { reminded = mark(w, it) }
        if (a.hasWindowFocus()) ending = w
    }
}

/** Over the tabs: looks when Chili opens and when it comes back, and holds what comes up by itself. */
@Composable
fun ProOverTabs(tab: String) {
    com.adityavaidya.chili.app.passport.GuideSheets()
    com.adityavaidya.chili.app.past.PastHost()
    com.adityavaidya.chili.app.year.SpotShareCover()
    val a = LocalContext.current as? android.app.Activity ?: return
    val now by rememberUpdatedState(tab); val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        // On Ask and Trips they may be halfway through something.
        val calm = { now != "ask" && now != "trips" }
        val o = androidx.lifecycle.LifecycleEventObserver { _, e ->
            if (e == androidx.lifecycle.Lifecycle.Event.ON_RESUME) { ProNudge.opened(a, calm); GoingPro.cameBack(a) }
            if (e == androidx.lifecycle.Lifecycle.Event.ON_STOP) ProNudge.away()
        }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    ProOpening(ProNudge.offering) { ProNudge.offering = false }
    var week by remember { mutableStateOf<ProNudge.Week?>(null) }; ProNudge.ending?.let { week = it }
    DarkCover(ProNudge.ending != null, { ProNudge.ending = null }) { ProFilm(week) { ProNudge.ending = null } }
    val gift = Session.user?.gift == true && Pro.active
    LaunchedEffect(gift) { if (gift) { GoingPro.offerIfCalm(a); GoingPro.tell() } }
    var kind by remember { mutableStateOf(GoingPro.Kind.gift) }; GoingPro.opening?.let { kind = it }
    CompositionLocalProvider(LocalDark provides true) {
        AnimatedVisibility(GoingPro.opening != null, enter = fadeIn(androidx.compose.animation.core.tween(400)), exit = fadeOut(androidx.compose.animation.core.tween(400))) {
            LaunchedEffect(Unit) { ProNudge.take() }
            DisposableEffect(Unit) {
                // The clock is light over the dark, whatever the phone is set to.
                val bars = androidx.core.view.WindowCompat.getInsetsController(a.window, a.window.decorView); val was = bars.isAppearanceLightStatusBars
                bars.isAppearanceLightStatusBars = false; onDispose { bars.isAppearanceLightStatusBars = was }
            }
            androidx.activity.compose.BackHandler {}
            GoingProView(kind, L("Open Chili"), seen = { GoingPro.saw(kind) }) { GoingPro.close() }
        }
    }
}
