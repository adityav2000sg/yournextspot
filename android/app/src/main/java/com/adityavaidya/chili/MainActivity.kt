package com.adityavaidya.chili

import android.content.Intent
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.ui.Appearance
import com.adityavaidya.chili.ui.ChiliTheme
import com.adityavaidya.chili.ui.E
import com.adityavaidya.chili.ui.FriendProfileScreen
import com.adityavaidya.chili.ui.LogVisitScreen
import com.adityavaidya.chili.ui.MainTabs
import com.adityavaidya.chili.ui.PlaceScreen
import com.adityavaidya.chili.ui.SearchScreen
import com.adityavaidya.chili.ui.SettingsScreen
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.spots
import com.adityavaidya.chili.ui.IconCircle
import com.adityavaidya.chili.ui.ListDetailScreen
import com.adityavaidya.chili.ui.OnboardingScreen
import com.adityavaidya.chili.ui.PasteListScreen
import com.adityavaidya.chili.ui.ShowdownScreen
import com.adityavaidya.chili.ui.HotTakesScreen
import com.adityavaidya.chili.ui.SpotsMap
import com.adityavaidya.chili.ui.FullMapScreen
import com.adityavaidya.chili.ui.SurpriseScreen
import com.adityavaidya.chili.ui.SpotsScreen
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.ui.unit.dp

/** Where you are in the app. A plain back stack: Home tabs at the bottom, pages pushed on top. */
sealed interface Route {
    data object Tabs : Route
    data object Search : Route
    data object Settings : Route
    data class Place(val place: PlaceDto, val take: String? = null) : Route
    data class Log(val place: PlaceDto, val editing: VisitDto? = null) : Route
    data class Friend(val id: String, val name: String) : Route
    data object Map : Route
    data class Pick(val instant: Boolean, val demo: Boolean = false) : Route
    data class Showdown(val code: String? = null, val demo: String? = null) : Route
    data class Spots(val kind: Experience? = null, val ranked: Boolean = false, val visits: Boolean = false) : Route
    data class ListDetail(val id: String) : Route
    data object PasteList : Route
    data object Calendar : Route
    data class HotTakes(val slide: Int? = null) : Route
}

class Nav {
    val stack = mutableStateListOf<Route>(Route.Tabs)
    val top get() = stack.last()
    fun push(r: Route) { stack.add(r) }
    fun pop() { if (stack.size > 1) stack.removeAt(stack.lastIndex) }
    fun popTo(r: Route) { while (stack.size > 1 && stack.last() != r) stack.removeAt(stack.lastIndex) }
    fun reset() { stack.clear(); stack.add(Route.Tabs) }
}

class MainActivity : ComponentActivity() {
    private var pendingInvite by mutableStateOf<String?>(null)
    private var startScreen: String? = null
    /** Android's own question (location, calendar), put up by whatever screen needs it: Here.ask waits for the answer. */
    private var asking: kotlinx.coroutines.CompletableDeferred<Boolean>? = null
    private val askFor = registerForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions()) { r ->
        asking?.complete(r.values.any { it }); asking = null
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()
        super.onCreate(savedInstanceState)
        enableEdgeToEdge(statusBarStyle = SystemBarStyle.auto(0x00000000, 0x00000000), navigationBarStyle = SystemBarStyle.auto(0x00000000, 0x00000000))
        readInvite(intent)
        com.adityavaidya.chili.core.Here.ask = { perms ->
            asking?.cancel()
            val wait = kotlinx.coroutines.CompletableDeferred<Boolean>()
            asking = wait
            runCatching { askFor.launch(perms) }.onFailure { wait.complete(false) }
            runCatching { wait.await() }.getOrDefault(false)
        }
        com.adityavaidya.chili.app.nudges.Trips.askPermission = { com.adityavaidya.chili.core.Here.ask(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS)) }
        if (savedInstanceState == null) readAlert(intent)
        if (savedInstanceState == null && intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) if (!com.adityavaidya.chili.app.past.ImportDoor.open(this, intent)) com.adityavaidya.chili.app.chats.ShareIn.open(intent)
        // Debug builds only: `adb shell am start ... --ez demo true --es screen passport` for screenshots.
        if (BuildConfig.DEMO_ALLOWED && intent.getBooleanExtra("calendarPro", false)) com.adityavaidya.chili.app.pro.FreeRules.testCalendar = false
        if (BuildConfig.DEMO_ALLOWED && intent.getBooleanExtra("leaveAsk", false)) com.adityavaidya.chili.app.nudges.LeaveAsk.testing = true
        if (BuildConfig.DEMO_ALLOWED && intent.getBooleanExtra("demo", false)) {
            ChiliApp.store.loadDemo()
            startScreen = intent.getStringExtra("screen")
            com.adityavaidya.chili.ui.lastTab = when (startScreen) { "friends" -> 1; "passport" -> 2; else -> 0 }
            // "onboard-<step>": the onboarding at that step, with what the earlier steps would have brought in.
            if (startScreen?.startsWith("onboard") == true) ChiliApp.store.demoOnboarding()
        }
        // 1.3.6, the copy of the iPhone app, unless asked for the 1.3.1 screens (`--ez legacy true`) while they're replaced.
        if (!intent.getBooleanExtra("legacy", false)) {
            if (BuildConfig.DEMO_ALLOWED && intent.getBooleanExtra("demo", false)) {
                com.adityavaidya.chili.core.AppConfig.demo = true
                if (!intent.getBooleanExtra("maps", true)) com.adityavaidya.chili.kit.map.MapKitToken.closeForDemo()
                com.adityavaidya.chili.core.Links.seedDemo()
                com.adityavaidya.chili.app.profile.MineSetup.test(intent)
                intent.getStringExtra("look")?.let { getSharedPreferences("chili.defaults", 0).edit().putInt("appearance", if (it == "light") 1 else 2).commit() }
                if (savedInstanceState == null) intent.getStringExtra("open")?.let(com.adityavaidya.chili.app.friends.DemoOpen::go)
            }
            val tab = intent.getStringExtra("tab")
            setContent { com.adityavaidya.chili.app.shell.ChiliRoot(startTab = tab) }
            return
        }
        val prefs = getSharedPreferences("chili.settings", MODE_PRIVATE)
        setContent {
            var appearance by remember { mutableStateOf(Appearance.valueOf(prefs.getString("appearance", Appearance.System.name)!!)) }
            ChiliTheme(appearance) {
                ChiliRoot(
                    appearance = appearance,
                    setAppearance = { appearance = it; prefs.edit().putString("appearance", it.name).apply() },
                    invite = pendingInvite,
                    startScreen = startScreen,
                    inviteHandled = { pendingInvite = null },
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readInvite(intent)
        if (!com.adityavaidya.chili.app.past.ImportDoor.open(this, intent)) com.adityavaidya.chili.app.chats.ShareIn.open(intent)
        readAlert(intent)
    }

    /** A note was tapped: what it's about opens. */
    private fun readAlert(i: Intent?) {
        if (i?.action != com.adityavaidya.chili.app.nudges.AlertLine.open) return
        val id = i.getStringExtra("id") ?: return
        val info = i.getStringExtra("info")?.let { runCatching { com.adityavaidya.chili.core.Api.json.decodeFromString<Map<String, String>>(it) }.getOrNull() } ?: emptyMap()
        i.action = null
        com.adityavaidya.chili.app.nudges.Trips.opened(id, i.getStringExtra("action") ?: "open", info)
    }

    override fun onStop() {
        super.onStop()
        com.adityavaidya.chili.app.nudges.NudgeSetup.leaving()
    }

    private fun readInvite(i: Intent?) {
        val uri = i?.data ?: return
        // 1.3.6: every kind of link (a Showdown, a guest visit, a list, a guide, Hot Takes, an invite) goes to OpenLink.
        if (i.getBooleanExtra("legacy", false)) { if (uri.path?.startsWith("/invite/") == true) pendingInvite = uri.toString() }
        else com.adityavaidya.chili.app.shell.OpenLink.handle(uri)
    }
}

@Composable
fun ChiliRoot(appearance: Appearance, setAppearance: (Appearance) -> Unit, invite: String?, inviteHandled: () -> Unit, startScreen: String? = null) {
    val store = ChiliApp.store
    val signedIn by store.signedIn.collectAsState()
    val onboarded by store.onboarded.collectAsState()
    val nav = remember { Nav() }
    LaunchedEffect(signedIn) { if (signedIn) store.refreshAll() }
    LaunchedEffect(startScreen) {
        val first = store.visits.value.firstOrNull()?.place
        when (startScreen) {
            "place" -> if (first != null) nav.push(Route.Place(first))
            "log" -> if (first != null) nav.push(Route.Log(first))
            "search" -> nav.push(Route.Search)
            "settings" -> nav.push(Route.Settings)
            "ranking" -> nav.push(Route.Spots(null, ranked = true))
            "spots" -> nav.push(Route.Spots())
            "map" -> nav.push(Route.Map)
            "recommend" -> nav.push(Route.Pick(true))
            "friend" -> store.feed.value.firstOrNull()?.friend?.let { nav.push(Route.Friend(it.id, it.name)) }
            "recommend-pick" -> nav.push(Route.Pick(true, demo = true))
            "hitlist" -> nav.push(Route.ListDetail(com.adityavaidya.chili.data.Store.HIT_LIST))
            else -> if (startScreen?.startsWith("hottakes") == true) nav.push(Route.HotTakes(startScreen.removePrefix("hottakes").removePrefix("-").toIntOrNull()))
            else if (startScreen?.startsWith("showdown") == true) nav.push(Route.Showdown(demo = startScreen.removePrefix("showdown").removePrefix("-").ifEmpty { "lobby" }))
        }
    }

    Box(Modifier.fillMaxSize().background(E.char)) {
        if (!onboarded) {
            OnboardingScreen(invite, startScreen?.removePrefix("onboard")?.removePrefix("-")?.ifEmpty { null }) { nav.reset() }
            return@Box
        }
        BackHandler(enabled = nav.stack.size > 1) { nav.pop() }
        AnimatedContent(targetState = nav.top, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "nav") { r ->
            when (r) {
                Route.Tabs -> MainTabs(nav, invite, inviteHandled)
                Route.Search -> SearchScreen(nav)
                Route.Settings -> SettingsScreen(nav, appearance, setAppearance)
                is Route.Place -> PlaceScreen(nav, r.place, r.take)
                is Route.Log -> LogVisitScreen(nav, r.place, r.editing)
                is Route.Friend -> FriendProfileScreen(nav, r.id, r.name)
                Route.Map -> FullMapScreen(nav)
                is Route.Pick -> SurpriseScreen(nav, r.instant, r.demo)
                is Route.Showdown -> ShowdownScreen(nav, r.code, r.demo)
                is Route.HotTakes -> HotTakesScreen(nav, r.slide)
                is Route.Spots -> SpotsScreen(nav, r.kind, r.ranked, r.visits)
                is Route.ListDetail -> ListDetailScreen(nav, r.id)
                Route.PasteList -> PasteListScreen(nav)
                Route.Calendar -> com.adityavaidya.chili.ui.CalendarScreen(nav)
            }
        }
    }
}
