package com.adityavaidya.chili.app.surprise

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.ProCover
import com.adityavaidya.chili.app.pro.ProFrom
import com.adityavaidya.chili.app.pro.canPick
import com.adityavaidya.chili.app.pro.usedPick
import com.adityavaidya.chili.app.pro.worthWaiting
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** Opens Surprise me from anywhere: Home's Surprise and Find a spot's Surprise me both open this. */
object SurpriseDoors {
    /** `onSearch`: "Nothing new with a vote behind it": the one way on, to find a spot. */
    var open: (onSearch: (() -> Unit)?) -> Unit = {}
}

@Composable
fun SurpriseHost() {
    var showing by remember { mutableStateOf(false) }
    var onSearch by remember { mutableStateOf<(() -> Unit)?>(null) }
    SideEffect { SurpriseDoors.open = { s -> onSearch = s; showing = true } }
    if (showing) SurpriseReveal(onOpen = { p -> AppRouter.open(Route.Place(p)) }, onSearch = onSearch, close = { showing = false })
}

/** Full screen: the reveal, then the spot. It fades in over what's under it, and out again: never a slide. */
@Composable
fun SurpriseReveal(onOpen: (Place) -> Unit, onSearch: (() -> Unit)?, close: () -> Unit,
                   /** Find a spot, once something was chosen there: the pick comes out of that. Without it, from everywhere near you. */
                   among: (suspend (Set<String>) -> TotalSurprise.Outcome)? = null) {
    revealAmong = among
    Dialog(close, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val view = LocalView.current
        SideEffect {
            (view.parent as? DialogWindowProvider)?.window?.let { w ->
                w.setDimAmount(0f); w.setWindowAnimations(0)
                WindowCompat.getInsetsController(w, view).apply { isAppearanceLightStatusBars = false; isAppearanceLightNavigationBars = false }
            }
        }
        androidx.compose.runtime.CompositionLocalProvider(LocalDark provides true) { RevealScreen(onOpen, onSearch, close) }
    }
}

/** The open reveal's `among`: one reveal is on screen at a time. */
private var revealAmong: (suspend (Set<String>) -> TotalSurprise.Outcome)? = null

private enum class Stage { Shut, Opening, Result, Nothing }

@Composable
private fun RevealScreen(onOpen: (Place) -> Unit, onSearch: (() -> Unit)?, dismiss: () -> Unit) {
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val reduce = LocalReduceMotion.current
    var stage by remember { mutableStateOf(Stage.Shut) }
    var pick by remember { mutableStateOf<Surprise.Pick?>(null) }
    var nearest by remember { mutableStateOf<Surprise.Nearest?>(null) }
    var outcome by remember { mutableStateOf<TotalSurprise.Outcome?>(null) }
    var started by remember { mutableDoubleStateOf(doorNow()) }
    var length by remember { mutableDoubleStateOf(1.0) }
    var door by remember { mutableStateOf(true) }
    var through by remember { mutableStateOf(false) }
    var behind by remember { mutableStateOf(false) }
    var ready by remember { mutableStateOf(false) }
    var exitStart by remember { mutableStateOf<Double?>(null) }
    var exitLength by remember { mutableDoubleStateOf(DoorMoment.natural) }
    var minimumDone by remember { mutableStateOf(false) }
    var skipped by remember { mutableStateOf(setOf<String>()) }
    var run by remember { mutableIntStateOf(0) }
    val haptics = remember { DoorHaptics(context) }
    var offering by remember { mutableStateOf(false) }
    var then by remember { mutableStateOf<(() -> Unit)?>(null) }
    var shown by remember { mutableStateOf(false) }
    val alpha by animateFloatAsState(if (shown) 1f else 0f, tween(if (shown) 300 else 250), label = "shown")
    // Apple's places only with Apple's map: this one sits under the door and the page while picks are found.
    val control = remember { AppleMapControl() }
    DisposableEffect(Unit) { AppleSearch.control = control; onDispose { if (AppleSearch.control === control) AppleSearch.control = null; haptics.stop(); DoorArt.forget() } }

    fun close(next: (() -> Unit)? = null) {
        haptics.stop(); run++
        shown = false
        scope.launch { delay(250); dismiss(); next?.invoke() }
    }
    fun landed(p: Surprise.Pick) {
        Pro.usedPick(p.place)
        stage = Stage.Result
        val id = run
        scope.launch { if (id == run) door = false }
    }
    fun land(id: Int) {
        val o = outcome
        if (id != run || stage != Stage.Shut || o == null) return
        when (o) {
            is TotalSurprise.Outcome.Found -> {
                if (!minimumDone) return
                val p = o.pick
                pick = p
                RecentPick.remember(p)
                SurpriseMix.remember(p.familiar)
                if (reduce || length <= 0) { haptics.thud(); landed(p); return }
                // The handle goes down and it opens onto the spot, with the thud as it stops.
                exitStart = doorNow()
                stage = Stage.Opening
                haptics.opening(exitLength)
                scope.launch {
                    delay((exitLength * 1000).toLong())
                    if (id != run || stage != Stage.Opening) return@launch
                    haptics.thud()
                    landed(p)
                }
            }
            is TotalSurprise.Outcome.Nothing -> {
                nearest = o.nearest
                haptics.stop()
                Haptics.play(context, Feel.Warning)
                stage = Stage.Nothing; door = false; behind = false
            }
        }
    }
    fun start(len: Double) {
        run++
        val id = run
        val d = if (reduce) minOf(len, 0.6) else len
        length = d; started = doorNow(); exitStart = null; exitLength = DoorMoment.natural
        minimumDone = d == 0.0; outcome = null
        stage = Stage.Shut; door = d > 0
        if (d > 0 && !reduce) haptics.waiting(scope)
        val skipping = skipped
        scope.launch {
            val o = revealAmong?.invoke(skipping) ?: TotalSurprise.find(skipping) { }
            if (id != run) return@launch
            if (o is TotalSurprise.Outcome.Found) {
                if (d > 0 && !reduce) {
                    // On Another the last spot stays up until the door has covered it.
                    delay(maxOf(0L, (700 - (doorNow() - started) * 1000).toLong()))
                    if (id != run) return@launch
                    ready = false; through = hasRoomPicture(o.pick.place); behind = true; pick = o.pick
                    // The page is finished behind the door before it opens.
                    val by = doorNow() + 1.8
                    while (!ready && doorNow() < by) { delay(50); if (id != run) return@launch }
                } else { through = false; behind = false }
            }
            outcome = o
            land(id)
        }
        if (d > 0) scope.launch {
            delay((d * 1000).toLong())
            if (id != run) return@launch
            minimumDone = true
            land(id)
        }
    }
    fun offer(next: () -> Unit) { then = next; offering = true }
    fun skip() { exitLength = 0.9; minimumDone = true; land(run) }
    fun another(after: Surprise.Pick) {
        if (!Pro.canPick) { offer { skipped = skipped + after.place.id; start(0.9) }; return }
        skipped = skipped + after.place.id
        start(0.9)
    }
    fun go(p: Place) {
        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}"))) }
    }

    LaunchedEffect(Unit) {
        // At most a moment for the prices; after that the pick goes ahead.
        repeat(15) { if (Pro.worthWaiting) delay(100) }
        if (run != 0 || offering) return@LaunchedEffect
        shown = true
        if (!Pro.canPick) { offer { start(1.0) }; return@LaunchedEffect }
        start(1.0)
    }
    BackHandler { close() }

    Box(Modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }.background(Ember.night)) {
        // Under everything: the map Apple's search works through.
        AppleMap(emptyList(), true, Modifier.fillMaxSize().graphicsLayer { this.alpha = 0f }, control = control, start = MapRegion(Store.city.lat, Store.city.lng, 0.1, 0.1), still = true)
        Box(Modifier.fillMaxSize().background(Ember.night))
        val p = pick
        if ((stage == Stage.Result || behind) && p != null) key(p.place.id) {
            Box(Modifier.fillMaxSize().semantics { if (stage != Stage.Result) contentDescription = "" }) {
                SurprisePage(p, through, open = stage == Stage.Result, onReady = { ready = true }, onGo = { go(p.place) },
                    onOpen = { close { onOpen(p.place) } }, onAnother = { another(p) })
                if (stage != Stage.Result) Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) { })
            }
        }
        // Tap anywhere during the reveal to skip to the spot.
        if (stage == Stage.Shut) Box(Modifier.fillMaxSize().clickable(remember { MutableInteractionSource() }, null) { skip() }.semantics { contentDescription = L("Skip") })
        AnimatedVisibility(stage == Stage.Nothing, enter = fadeIn(), exit = fadeOut()) {
            NothingView(skipped.isNotEmpty(), nearest, onRound = { skipped = emptySet(); start(0.6) }) {
                val n = nearest
                if (n != null) {
                    haptics.thud()
                    val np = n.pick.copy(familiar = n.pick.vouch?.kind in listOf("friend", "favourite"))
                    pick = np
                    RecentPick.remember(np)
                    landed(np)
                } else close { onSearch?.invoke() }
            }
        }
        AnimatedVisibility(door && !reduce && length > 0, enter = fadeIn(), exit = fadeOut(tween(350))) {
            SurpriseDoor(started, exitStart, exitLength)
        }
        // Close, over everything.
        Box(Modifier.windowInsetsPadding(WindowInsets.statusBars).padding(horizontal = Theme.margin.dp).padding(top = 8.dp)
            .size(44.dp).background(if (stage == Stage.Result) Color.Black.copy(alpha = 0.45f) else Color.White.copy(alpha = 0.1f), CircleShape)
            .pressable { close() }.semantics { contentDescription = L("Close") }, Alignment.Center) {
            Icon(sf("xmark"), null, Modifier.size(16.dp), tint = Ember.cream)
        }
    }
    // The clock goes while the door is up.
    val window = (view.parent as? DialogWindowProvider)?.window
    LaunchedEffect(stage) {
        window?.let { w ->
            val c = WindowCompat.getInsetsController(w, view)
            if (stage == Stage.Shut || stage == Stage.Opening) c.hide(WindowInsetsCompat.Type.statusBars()) else c.show(WindowInsetsCompat.Type.statusBars())
        }
    }
    ProCover(offering, onDismiss = {
        offering = false
        val next = then; then = null
        if (Pro.active) next?.invoke() else if (!shown || stage == Stage.Shut && outcome == null && pick == null) close()
    }, from = ProFrom.picks, carriesOn = true)
}

/** Nothing to show: never a dead end. */
@Composable
private fun NothingView(seenSome: Boolean, nearest: Surprise.Nearest?, onRound: () -> Unit, onMain: () -> Unit) {
    val cream = Ember.cream
    Column(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.systemBars).padding(Theme.margin.dp), Arrangement.spacedBy(16.dp)) {
        Spacer(Modifier.weight(1f))
        Text(if (!seenSome) (if (revealAmong == null) L("Nothing new near you right now") else L("Nothing new with a vote for what you chose")) else L("You've seen every spot with a vote around here"), style = TypoStep.Title.style, color = cream)
        if (nearest != null) {
            Text(if (nearest.metres > 1500) L("Nearest with a vote: %@, %lld min by car.", nearest.pick.place.name, nearest.minutes)
                else L("Nearest with a vote: %@, %lld min on foot.", nearest.pick.place.name, nearest.minutes), style = Typo.body, color = cream.copy(alpha = 0.75f))
        } else {
            Text(if (!Connectivity.online) L("You're offline, and picks need a signal.") else if (revealAmong != null) L("Try a wider area or another kind.") else if (Store.friends.isEmpty()) L("Save a spot you want to try, and it can turn up here.")
                else L("When a friend rates somewhere Obsessed or Go back, or you save a spot to your hit list, it can turn up here."), style = Typo.body, color = cream.copy(alpha = 0.7f))
        }
        Spacer(Modifier.weight(1f))
        if (seenSome) Row(Modifier.fillMaxWidth().heightIn(min = 50.dp).background(Color.White.copy(alpha = 0.1f), CircleShape).pressable(action = onRound), Arrangement.Center, Alignment.CenterVertically) {
            Icon(sf("arrow.clockwise"), null, Modifier.size(18.dp), tint = cream); Spacer(Modifier.width(6.dp))
            Text(L("Go round again"), style = Typo.headline, color = cream)
        }
        EmberButton(if (nearest == null) L("Search") else L("Show me"), icon = if (nearest == null) "magnifyingglass" else "arrow.right", height = 54.dp, action = onMain)
    }
}
