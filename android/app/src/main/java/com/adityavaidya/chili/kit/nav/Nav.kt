package com.adityavaidya.chili.kit.nav

import androidx.activity.compose.PredictiveBackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.FriendVisit
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.Weight
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlin.math.roundToInt
import kotlin.reflect.KClass

/*
 * The iPhone's NavigationStack: pages pushed on top of a root, sliding in from the right while the page under them moves
 * a third of the way left. Android's back gesture drags the page off as the iPhone's edge swipe does. Pages underneath
 * stay alive, so they keep their scroll and everything typed in them.
 *
 * A page is a small data class (`Page`). Whoever builds its screen says so once: Destinations.show<Route.Chat> { ChatView(it.friend) }.
 * Anyone can then open it with LocalPages.current.push(Route.Chat(friend)), without knowing the screen.
 */
interface Page

/** The pages features open in one another (Route in YourNextSpotApp.swift). A page only one feature opens lives with that feature. */
object Route {
    data class Place(val place: com.adityavaidya.chili.core.Place) : Page
    data object Map : Page
    data class MapAt(val lat: Double, val lng: Double, val span: Double) : Page
    data class ListOf(val id: String) : Page
    data object Visits : Page
    data object Spots : Page
    data class Ranking(val kind: Experience?) : Page
    data class Verdicts(val kind: Experience?) : Page
    data class Person(val friend: Friend) : Page
    data class FriendsOf(val friend: Friend) : Page
    /** `followers` false: following. `owner` null: yours. */
    data class Follows(val owner: Friend?, val followers: Boolean) : Page
    data class TheirVisit(val visit: FriendVisit) : Page
    data object Coverage : Page
    data object EatingType : Page
    data object TypePage : Page
    data object WhereNow : Page
    data class Crew(val id: String) : Page
    data class Chat(val friend: Friend) : Page
    data object Critics : Page
    data class Trip(val id: String) : Page
    data class Built(val id: String) : Page
    data class YearGoal(val year: Int) : Page
    data object YearHabits : Page
    data object HotTakes : Page
    data object YourPast : Page
    data object YourYears : Page
    /** Every visit with someone, and every visit of one year. */
    data class VisitsWith(val name: String, val kind: Experience?) : Page
    data class VisitsIn(val year: Int) : Page
    data object Tab : Page
}

/** Which screen each page is (appDestinations). Filled in once, when Chili starts. */
object Destinations {
    private val screens = HashMap<KClass<*>, @Composable (Page) -> Unit>()
    @Suppress("UNCHECKED_CAST")
    fun <T : Page> put(type: KClass<T>, screen: @Composable (T) -> Unit) { screens[type] = { screen(it as T) } }
    inline fun <reified T : Page> show(noinline screen: @Composable (T) -> Unit) = put(T::class, screen)
    fun has(p: Page) = screens.containsKey(p::class)
    @Composable internal fun Show(p: Page) {
        val s = screens[p::class]
        if (s != null) s(p) else Box(Modifier.fillMaxSize().background(Theme.ground)) { PageBar("") }
    }
}

class PageEntry internal constructor(val page: Page, start: Float) {
    /** 1: off to the right. 0: in place. */
    internal val x = Animatable(start)
    internal var leaving by mutableStateOf(false)
    /** This page covers the tab bar (`.toolbar(.hidden, for: .tabBar)`): see HideTabBar. */
    var hidesTabBar by mutableStateOf(false)
}

class PageStack {
    internal val entries = mutableStateListOf<PageEntry>()
    private val live get() = entries.filter { !it.leaving }
    val top: Page? get() = live.lastOrNull()?.page
    val isEmpty: Boolean get() = live.isEmpty()
    val hidesTabBar: Boolean get() = live.lastOrNull()?.hidesTabBar == true

    fun push(p: Page) {
        // The same page twice in a row is a double tap.
        if (top == p) return
        entries.add(PageEntry(p, 1f))
    }
    fun pop() { live.lastOrNull()?.leaving = true }
    fun popToRoot() { live.forEach { it.leaving = true } }
    /** Only this page on top of the root. */
    fun set(p: Page) { val old = live; push(p); if (top == p) old.filter { it.page != p }.forEach { it.leaving = true } }
}

/** The pages of the stack you're in: a tab's, or a sheet's own. */
val LocalPages = staticCompositionLocalOf { PageStack() }
private val LocalEntry = staticCompositionLocalOf<PageEntry?> { null }

/** While this page is up, the tab bar is out of the way. */
@Composable
fun HideTabBar() {
    val e = LocalEntry.current ?: return
    DisposableEffect(e) { e.hidesTabBar = true; onDispose { } }
}

/** The clock and battery in white while `on`: a page whose top is a photo or a dark colour, in the light look (`toolbarColorScheme(.dark)`). Only while it's the page in front. */
@Composable
fun WhiteClock(on: Boolean) {
    val e = LocalEntry.current; val front = LocalPages.current.entries.lastOrNull { !it.leaving } === e
    if (on && front) DisposableEffect(Unit) { ClockLook.whites++; onDispose { ClockLook.whites-- } }
}
/** What the app's own window is told about its clock: one place says it, so nothing sets it back a moment later. */
object ClockLook {
    internal var whites by mutableIntStateOf(0)
    @Composable
    fun Keep(dark: Boolean) {
        val view = androidx.compose.ui.platform.LocalView.current; val w = (androidx.compose.ui.platform.LocalContext.current as? android.app.Activity)?.window ?: return; val white = dark || whites > 0
        SideEffect { androidx.core.view.WindowCompat.getInsetsController(w, view).apply { isAppearanceLightStatusBars = !white; isAppearanceLightNavigationBars = !dark } }
    }
}

/** UIKit's push: fast away, then a long settle, no bounce. */
private fun <T> slide(): FiniteAnimationSpec<T> = Weight.swiftSpring(0.42f, 1f)

@Composable
fun PageStackView(stack: PageStack = remember { PageStack() }, active: Boolean = true, root: @Composable () -> Unit) {
    val still = LocalReduceMotion.current
    val scope = rememberCoroutineScope()
    CompositionLocalProvider(LocalPages provides stack) {
        Box(Modifier.fillMaxSize()) {
            Layer(null, stack.entries.firstOrNull()) { root() }
            stack.entries.forEachIndexed { i, e ->
                key(e) {
                    LaunchedEffect(e.leaving) {
                        val to = if (e.leaving) 1f else 0f
                        if (still) e.x.snapTo(to) else e.x.animateTo(to, slide())
                        if (e.leaving) stack.entries.remove(e)
                    }
                    CompositionLocalProvider(LocalEntry provides e) { Layer(e, stack.entries.getOrNull(i + 1)) { Destinations.Show(e.page) } }
                }
            }
        }
        // Registered after the pages, so a page's own back (closing a panel) is asked before this one only if it was added later.
        PredictiveBackHandler(enabled = active && !stack.isEmpty) { progress ->
            val e = stack.entries.lastOrNull { !it.leaving } ?: return@PredictiveBackHandler
            try {
                progress.collect { if (!still) e.x.snapTo(it.progress * 0.6f) }
                e.leaving = true
            } catch (c: CancellationException) {
                scope.launch { e.x.animateTo(0f, slide()) }
                throw c
            }
        }
    }
}

/** One page: slid by its own place, and pushed a third left (and dimmed a touch) by the one above it. Covered: not drawn at all. */
@Composable
private fun Layer(e: PageEntry?, above: PageEntry?, content: @Composable () -> Unit) {
    Box(
        Modifier.fillMaxSize()
            .layout { m, c ->
                val p = m.measure(c)
                layout(p.width, p.height) {
                    val under = above?.let { 1f - it.x.value } ?: 0f
                    if (under < 0.999f) {
                        val dx = ((e?.x?.value ?: 0f) * p.width - under * 0.3f * p.width).roundToInt()
                        p.placeWithLayer(dx, 0)
                    }
                }
            }
            .drawWithContent {
                drawContent()
                val under = above?.let { 1f - it.x.value } ?: 0f
                if (under > 0f) drawRect(Color.Black.copy(alpha = 0.1f * under.coerceIn(0f, 1f)))
            }
            // A page takes every touch on it: nothing reaches the one underneath.
            .then(if (e != null) Modifier.pointerInput(Unit) { } else Modifier),
    ) { content() }
}

/**
 * The bar at the top of a pushed page (`navigationTitle`, inline, `groundBar`): Back in a glass circle, the title in the
 * middle, and the page's own buttons on the right. It paints the status bar, so nothing scrolls under the clock.
 */
@Composable
fun PageBar(
    title: String, modifier: Modifier = Modifier, back: (() -> Unit)? = LocalPages.current.let { s -> { s.pop() } }, ground: Boolean = true,
    leading: (@Composable () -> Unit)? = null, center: (@Composable () -> Unit)? = null, trailing: @Composable RowScope.() -> Unit = {},
) {
    Box(modifier.fillMaxWidth().then(if (ground) Modifier.background(Theme.ground) else Modifier).statusBarsPadding().height(52.dp).padding(horizontal = 16.dp)) {
        Box(Modifier.align(Alignment.CenterStart)) {
            if (leading != null) leading() else if (back != null) IconCircle("chevron.left", L("Back"), size = 44.dp) { back() }
        }
        Box(Modifier.align(Alignment.Center).padding(horizontal = 56.dp)) {
            if (center != null) center()
            else Text(title, style = Typo.headline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center, modifier = Modifier.semantics { heading() })
        }
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically, content = trailing)
    }
}

/** What a scrolling page leaves at its foot: the phone's own bar, and the tab bar when it's showing. */
@Composable
fun bottomRoom(extra: Int = 48): PaddingValues = PaddingValues(bottom = extra.dp)
