package com.adityavaidya.chili.app.shell

import android.content.Context
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.app.ask.AskView
import com.adityavaidya.chili.app.friends.FriendsView
import com.adityavaidya.chili.app.home.HomeView
import com.adityavaidya.chili.app.onboarding.OnboardingView
import com.adityavaidya.chili.app.passport.PassportView
import com.adityavaidya.chili.app.trips.TripsTab
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.PageStackView
import com.adityavaidya.chili.kit.reduceMotion
import com.adityavaidya.chili.kit.sf
import dev.chrisbanes.haze.HazeState
import dev.chrisbanes.haze.hazeSource
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant

/*
 * The app's root (RootView in YourNextSpotApp.swift): setup the first time, then the five tabs. What runs around the
 * tabs runs here too, as on the iPhone: the first load, the half-minute refresh while Chili is open, catching up when it
 * comes back, and writing everything down when it goes to the background.
 */

/** Which tab is showing, for anything inside that needs to switch it (Router.tab on the iPhone). */
class Router { var tab by mutableStateOf<ChiliTab?>(null) }
/** Pages, and asking for one from anywhere, are in kit/nav: LocalPages.current.push(Route.Chat(friend)), AppRouter.open(...). */
val LocalRouter = staticCompositionLocalOf { Router() }

/** The appearance you chose: 0 as the phone, 1 light, 2 dark (the iPhone's default). Same key as the iPhone's. */
fun appearance(context: Context): Int = context.getSharedPreferences("chili.defaults", 0).getInt("appearance", 2)

@Composable
fun ChiliRoot(startTab: String? = null) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    var appearanceChoice by remember { mutableIntStateOf(appearance(context)) }
    DisposableEffect(Unit) {
        val l = android.content.SharedPreferences.OnSharedPreferenceChangeListener { p, k -> if (k == "appearance") appearanceChoice = p.getInt("appearance", 2) }
        prefs.registerOnSharedPreferenceChangeListener(l)
        onDispose { prefs.unregisterOnSharedPreferenceChangeListener(l) }
    }
    val dark = when (appearanceChoice) { 1 -> false; 2 -> true; else -> isSystemInDarkTheme() }
    // The clock and battery follow Chili's look, not the phone's: a dark Chili on a light phone had them black on black.
    val root = androidx.compose.ui.platform.LocalView.current
    androidx.compose.runtime.SideEffect { (context as? android.app.Activity)?.window?.let { w -> androidx.core.view.WindowCompat.getInsetsController(w, root).apply { isAppearanceLightStatusBars = !dark; isAppearanceLightNavigationBars = !dark } } }
    val router = remember { Router() }
    CompositionLocalProvider(LocalDark provides dark, LocalReduceMotion provides reduceMotion(context), LocalRouter provides router) {
        com.adityavaidya.chili.core.Switches.Watch()
        var onboarded by remember { mutableStateOf(prefs.getBoolean("onboarded", false) || AppConfig.demo) }
        Box(Modifier.fillMaxSize().background(Ember.char)) {
            if (!onboarded) {
                OnboardingView { _ -> prefs.edit().putBoolean("onboarded", true).apply(); onboarded = true; OpenLink.afterSetup() }
            } else {
                Tabs(startTab, router)
            }
            com.adityavaidya.chili.app.log.LogHost()
            BannerStack()
        }
    }
}

@Composable
private fun Tabs(startTab: String?, router: Router) {
    var tab by rememberSaveable { mutableStateOf(ChiliTab.of(startTab).key) }
    val selected = ChiliTab.of(tab)
    val haze = remember { HazeState() }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var resumed by remember { mutableStateOf(true) }
    var lastMeRefresh by remember { mutableStateOf(Instant.now()) }

    // First open: the account, then everything in it.
    LaunchedEffect(Unit) { Session.refresh(); Store.pullEverything() }
    // Something inside asked for another tab.
    LaunchedEffect(router) { snapshotFlow { router.tab }.collect { t -> if (t != null) { tab = t.key; router.tab = null } } }
    LaunchedEffect(Unit) { snapshotFlow { AppRouter.tab }.collect { t -> if (t != null) { tab = ChiliTab.of(t).key; AppRouter.tab = null } } }
    AppRouter.showing = selected.key
    // Friends is on screen: requests that arrive now have been seen.
    LaunchedEffect(selected, resumed) { Store.friendsOpen = selected == ChiliTab.Friends && resumed }

    // Back in Chili, and going away (scenePhase on the iPhone).
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e ->
            when (e) {
                Lifecycle.Event.ON_RESUME -> {
                    resumed = true
                    // A must-update applies on the next return to the app, not only on a relaunch.
                    if (Instant.now().epochSecond - lastMeRefresh.epochSecond > 300 || (Session.user != null && Session.user?.invitedCount == null)) {
                        lastMeRefresh = Instant.now()
                        scope.launch { Session.refresh() }
                    }
                    scope.launch { Store.flush(); Store.pullFriends() }
                }
                Lifecycle.Event.ON_PAUSE -> resumed = false
                Lifecycle.Event.ON_STOP -> { Store.sendHeldDeletes(); Store.saveNow() }
                else -> {}
            }
        }
        owner.lifecycle.addObserver(o)
        onDispose { owner.lifecycle.removeObserver(o) }
    }
    // While Chili is open: friends and their feed every two minutes. (Chats every half minute join with the chats work.)
    LaunchedEffect(resumed) {
        if (!resumed || AppConfig.demo) return@LaunchedEffect
        var turn = 0
        while (true) {
            delay(30_000)
            turn += 1
            if (Api.token == null) continue
            if (turn % 4 == 0) Store.pullFriends()
        }
    }

    com.adityavaidya.chili.app.outings.OutingsHost(resumed)
    Box(Modifier.fillMaxSize()) {
        Box(Modifier.fillMaxSize().hazeSource(haze)) {
            // Each tab keeps its place when you come back to it, as on the iPhone.
            for (t in ChiliTab.entries) {
                val on = t == selected
                Box(Modifier.fillMaxSize().then(if (on) Modifier else Modifier.size(0.dp))) {
                    // Every tab has its own pages, and keeps them when you go to another.
                    if (on || visited(t, selected)) PageStackView(AppRouter.stack(t.key), active = on) {
                        when (t) {
                            ChiliTab.Home -> HomeView()
                            ChiliTab.Ask -> AskView()
                            ChiliTab.Trips -> TripsTab()
                            ChiliTab.Friends -> FriendsView()
                            ChiliTab.Passport -> PassportView()
                        }
                    }
                }
            }
        }
        // A page can take the whole screen (HideTabBar). Tapping the tab you're on goes back to its first page.
        AnimatedVisibility(!AppRouter.stack(selected.key).hidesTabBar, Modifier.align(Alignment.BottomCenter), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            // Ask is dark whatever the phone is set to, and the bar lies over it.
            CompositionLocalProvider(LocalDark provides (LocalDark.current || com.adityavaidya.chili.app.ask.AskPage.isOpen)) {
                // The end of a page that scrolls under the bar: the page's own ground, full by the bar's top, fading in over
                // the 32 dp above it, so a heading or a map never shows through the glass as a smudge (groundTabEdge).
                Box(contentAlignment = Alignment.BottomCenter) {
                    if (selected != ChiliTab.Ask) Column(Modifier.fillMaxWidth()) {
                        Box(Modifier.fillMaxWidth().height(32.dp).background(androidx.compose.ui.graphics.Brush.verticalGradient(listOf(Theme.ground.copy(alpha = 0f), Theme.ground))))
                        Box(Modifier.fillMaxWidth().background(Theme.ground).navigationBarsPadding().height(83.dp))
                    }
                    ChiliTabBar(selected, badge = Store.incoming.size + Store.chatsWaiting, haze = haze, onSelect = { if (it == selected) AppRouter.stack(it.key).popToRoot() else tab = it.key })
                }
            }
        }
        // What comes up by itself: Chili Pro arriving, and the asks.
        com.adityavaidya.chili.app.pro.ProOverTabs(selected.key)
    }
}

private val seen = HashSet<ChiliTab>()
/** A tab that's been opened stays alive behind the others, so it keeps its scroll and state. */
private fun visited(t: ChiliTab, now: ChiliTab): Boolean { if (t == now) seen.add(t); return t in seen }

/** The message at the top of the screen (BannerStack on the iPhone): a tick, or a warning mark when something went wrong. */
@Composable
fun BannerStack() {
    val text = Store.banner
    val error = Store.bannerIsError
    LaunchedEffect(text) { if (text != null) { delay(3_200); if (Store.banner == text) Store.banner = null } }
    Box(Modifier.fillMaxWidth().statusBarsPadding().padding(top = 8.dp), contentAlignment = Alignment.TopCenter) {
        AnimatedVisibility(text != null, enter = fadeIn(Weight.fade()) + slideInVertically(Weight.settle()) { -it }, exit = fadeOut(Weight.fade()) + slideOutVertically(Weight.settle()) { -it }) {
            val shape = RoundedCornerShape(22.dp)
            Row(
                Modifier.padding(horizontal = 20.dp).iosShadow(androidx.compose.ui.graphics.Color.Black.copy(alpha = 0.18f), 14.dp, 4.dp, shape = shape)
                    .background(com.adityavaidya.chili.kit.Theme.card, shape).padding(horizontal = 16.dp, vertical = 12.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(sf(if (error) "exclamationmark.triangle.fill" else "checkmark.circle.fill"), null, tint = if (error) Ember.mark else Ember.ember, modifier = Modifier.size(18.dp))
                Text(text ?: "", style = Typo.subheadline, color = Ember.ink)
            }
        }
    }
}

/** What a tab shows until its iPhone screen is copied over. Never in a build for testers. */
@Composable
fun StandIn(title: String, source: String, onDone: (() -> Unit)? = null) {
    Column(Modifier.fillMaxSize().statusBarsPadding().padding(24.dp), verticalArrangement = Arrangement.Center, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(L(title), style = TypoStep.Large.style, color = Ember.ink, textAlign = TextAlign.Center)
        Spacer(Modifier.height(8.dp))
        Text(source, style = Typo.secondary, color = Ember.ink3, textAlign = TextAlign.Center)
        if (onDone != null) {
            Spacer(Modifier.height(24.dp))
            com.adityavaidya.chili.kit.EmberButton(L("Continue"), Modifier.width(220.dp)) { onDone() }
        }
    }
}

@Suppress("unused") private val keepFont = FontWeight.Medium
