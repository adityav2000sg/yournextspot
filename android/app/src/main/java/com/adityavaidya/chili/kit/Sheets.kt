package com.adityavaidya.chili.kit

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.pulltorefresh.rememberPullToRefreshState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import com.adityavaidya.chili.kit.nav.PageStack
import com.adityavaidya.chili.kit.nav.PageStackView
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/*
 * What opens over a page: sheets, full-screen covers, alerts, choices, the menu you get by holding something, and pulling to
 * refresh. Each is drawn as the iPhone draws it; Android only brings the window it lives in and the back gesture that closes it.
 */

/** Closes the sheet or cover you're in, with its own way out (`@Environment(\.dismiss)`). */
val LocalDismiss = staticCompositionLocalOf<() -> Unit> { {} }

/** How many sheets, covers and questions are up now. What Chili opens by itself waits for none (ByItself in Reveal.swift). */
object SomethingOpen {
    var count by androidx.compose.runtime.mutableIntStateOf(0); private set
    val now: Boolean get() = count > 0
    @Composable fun Note() = androidx.compose.runtime.DisposableEffect(Unit) { count++; onDispose { count-- } }

    private var opening = false
    /** Something Chili opens by itself. A tap made just before goes first: then this doesn't open now. */
    suspend fun byItself(free: () -> Boolean = { true }, go: () -> Unit): Boolean {
        if (opening || now || !free()) return false
        opening = true
        try {
            // Long enough for a tap that just landed to have opened its sheet.
            kotlinx.coroutines.delay(350)
            if (now || !free()) return false
            go()
            kotlinx.coroutines.delay(500)
            return true
        } finally { opening = false }
    }
}

/** `.presentationDetents`: Large nearly fills the screen, Medium opens half way and can be pulled up, Snug is as tall as what's in it. */
enum class Detent { Large, Medium, Snug }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun Sheet(show: Boolean, onDismiss: () -> Unit, detent: Detent = Detent.Large, ground: Color? = null, hold: Boolean = false, content: @Composable ColumnScope.() -> Unit) {
    // `hold`: a swipe down doesn't close it (interactiveDismissDisabled); its own buttons still do.
    val holding = rememberUpdatedState(hold); val leaving = remember { booleanArrayOf(false) }
    val may = remember { { v: androidx.compose.material3.SheetValue -> v != androidx.compose.material3.SheetValue.Hidden || !holding.value || leaving[0] } }
    // Stays up until it has slid away, also when `show` goes false from outside.
    val state = rememberModalBottomSheetState(skipPartiallyExpanded = detent != Detent.Medium, confirmValueChange = may)
    var up by remember { mutableStateOf(show) }
    val scope = rememberCoroutineScope()
    LaunchedEffect(show) { if (show) { leaving[0] = false; up = true } else if (up) { leaving[0] = true; state.hide(); up = false } }
    if (!up) return
    SomethingOpen.Note()
    val close: () -> Unit = { leaving[0] = true; scope.launch { state.hide(); up = false; onDismiss() } }
    ModalBottomSheet(
        onDismissRequest = { up = false; onDismiss() }, sheetState = state, sheetMaxWidth = 700.dp,
        shape = RoundedCornerShape(topStart = 38.dp, topEnd = 38.dp), containerColor = ground ?: Theme.ground, contentColor = Ember.ink,
        tonalElevation = 0.dp, scrimColor = Color.Black.copy(alpha = if (LocalDark.current) 0.48f else 0.2f),
        dragHandle = { Box(Modifier.fillMaxWidth().padding(top = 5.dp, bottom = 5.dp), Alignment.Center) { Box(Modifier.size(36.dp, 5.dp).background(Ember.ink3, Capsule)) } },
        contentWindowInsets = { androidx.compose.foundation.layout.WindowInsets(0) },
    ) {
        androidx.compose.runtime.CompositionLocalProvider(LocalDismiss provides close) {
            Column(Modifier.fillMaxWidth().then(if (detent == Detent.Snug) Modifier else Modifier.fillMaxHeight(0.94f)), content = content)
        }
    }
}

/** A sheet for one thing (`.sheet(item:)`): up while there is one, and it keeps showing the last one while it slides away. */
@Composable
fun <T : Any> SheetFor(item: T?, onDismiss: () -> Unit, detent: Detent = Detent.Large, content: @Composable ColumnScope.(T) -> Unit) {
    var last by remember { mutableStateOf(item) }
    if (item != null) last = item
    Sheet(item != null, onDismiss, detent) { last?.let { content(it) } }
}

/** A short sheet's inside: scrolls when the text is very large (SnugSheet). Use with Detent.Snug. */
@Composable
fun SnugColumn(modifier: Modifier = Modifier, scroll: ScrollState = rememberScrollState(), content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxWidth().verticalScroll(scroll).imePadding().navigationBarsPadding().then(modifier), content = content)
}

/** The title bar of a sheet: Close on the left, the title in the middle, and what the sheet can do on the right. */
@Composable
fun SheetBar(title: String, close: (() -> Unit)? = LocalDismiss.current, trailing: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {}) {
    Box(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 16.dp)) {
        if (close != null) Box(Modifier.align(Alignment.CenterStart)) { IconCircle("xmark", L("Close"), size = 44.dp) { close() } }
        Text(title, style = Typo.headline, color = Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            modifier = Modifier.align(Alignment.Center).padding(horizontal = 56.dp).semantics { heading() })
        Row(Modifier.align(Alignment.CenterEnd), verticalAlignment = Alignment.CenterVertically, content = trailing)
    }
}

/** A sheet with pages of its own: a NavigationStack inside a sheet. */
@Composable
fun SheetPages(stack: PageStack = remember { PageStack() }, root: @Composable () -> Unit) { PageStackView(stack, root = root) }

/** `.fullScreenCover`: comes up from the bottom over everything. `dark`: a page that is dark in both looks says so, for the clock over it. */
@Composable
fun FullCover(show: Boolean, onDismiss: () -> Unit, dark: Boolean = LocalDark.current, content: @Composable BoxScope.() -> Unit) {
    val state = remember { MutableTransitionState(false) }
    state.targetState = show
    if (!state.currentState && !state.targetState && state.isIdle) return
    SomethingOpen.Note()
    Dialog({ onDismiss() }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        BareWindow(dark)
        AnimatedVisibility(state, enter = slideInVertically(Weight.swiftSpring(0.5f, 1f)) { it }, exit = slideOutVertically(Weight.swiftSpring(0.4f, 1f)) { it }) {
            androidx.compose.runtime.CompositionLocalProvider(LocalDismiss provides onDismiss) { Box(Modifier.fillMaxSize().background(Theme.ground), content = content) }
        }
    }
}

/** The dialog's window without Android's own dimming, edge to edge, with the clock dark or light to match. */
@Composable
private fun BareWindow(dark: Boolean) {
    val view = LocalView.current
    androidx.compose.runtime.SideEffect {
        (view.parent as? DialogWindowProvider)?.window?.let { w ->
            w.setDimAmount(0f)
            w.setWindowAnimations(0)
            WindowCompat.getInsetsController(w, view).apply { isAppearanceLightStatusBars = !dark; isAppearanceLightNavigationBars = !dark }
        }
    }
}

// MARK: - Alerts and choices

enum class ButtonKind { Plain, Cancel, Destructive }
class DialogButton(val title: String, val kind: ButtonKind = ButtonKind.Plain, val enabled: Boolean = true, val action: () -> Unit = {})

/** iOS 26's alert: a rounded card, its words on the left, two buttons side by side or more of them stacked. `body` holds a text field. */
@Composable
fun Alert(show: Boolean, onDismiss: () -> Unit, title: String, message: String? = null, buttons: List<DialogButton>, body: (@Composable () -> Unit)? = null) {
    DialogCard(show, onDismiss) {
        Text(title, style = Typo.headline, color = Ember.ink, modifier = Modifier.semantics { heading() })
        if (message != null) { Spacer(Modifier.height(8.dp)); Text(message, style = Typo.secondary, color = Ember.ink2) }
        if (body != null) { Spacer(Modifier.height(16.dp)); body() }
        Spacer(Modifier.height(20.dp))
        val all = buttons.ifEmpty { listOf(DialogButton(L("OK"), ButtonKind.Cancel)) }
        if (all.size == 2 && all.all { it.title.length < 16 }) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            all.sortedBy { if (it.kind == ButtonKind.Cancel) 0 else 1 }.forEach { b -> DialogKey(b, Modifier.weight(1f), onDismiss) }
        } else Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { all.sortedBy { if (it.kind == ButtonKind.Cancel) 1 else 0 }.forEach { b -> DialogKey(b, Modifier.fillMaxWidth(), onDismiss) } }
    }
}

/** `.confirmationDialog`: the question, its choices one under the other, and Cancel (always there, unless it has its own). */
@Composable
fun Choice(show: Boolean, onDismiss: () -> Unit, title: String, message: String? = null, buttons: List<DialogButton>) {
    val all = if (buttons.any { it.kind == ButtonKind.Cancel }) buttons else buttons + DialogButton(L("Cancel"), ButtonKind.Cancel)
    DialogCard(show, onDismiss) {
        if (title.isNotEmpty()) Text(title, style = Typo.headline, color = Ember.ink, modifier = Modifier.semantics { heading() })
        if (message != null) { Spacer(Modifier.height(8.dp)); Text(message, style = Typo.secondary, color = Ember.ink2) }
        Spacer(Modifier.height(20.dp))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { all.sortedBy { if (it.kind == ButtonKind.Cancel) 1 else 0 }.forEach { b -> DialogKey(b, Modifier.fillMaxWidth(), onDismiss) } }
    }
}

/** A choice about one thing (`presenting:`): up while there is one, and it keeps its words while it fades. */
@Composable
fun <T : Any> ChoiceFor(item: T?, onDismiss: () -> Unit, title: (T) -> String, message: (T) -> String? = { null }, buttons: (T) -> List<DialogButton>) {
    var last by remember { mutableStateOf(item) }
    if (item != null) last = item
    last?.let { Choice(item != null, onDismiss, title(it), message(it), buttons(it)) }
}

@Composable
private fun DialogCard(show: Boolean, onDismiss: () -> Unit, content: @Composable ColumnScope.() -> Unit) {
    val state = remember { MutableTransitionState(false) }
    state.targetState = show
    if (!state.currentState && !state.targetState && state.isIdle) return
    SomethingOpen.Note()
    Dialog({ onDismiss() }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        BareWindow(LocalDark.current)
        AnimatedVisibility(state, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = if (LocalDark.current) 0.48f else 0.2f)).clickable(rememberPress(), null) { onDismiss() }.imePadding(), Alignment.Center) {
                val shape = corner(34f)
                Column(
                    Modifier.padding(horizontal = 24.dp, vertical = 40.dp).widthIn(max = 320.dp).fillMaxWidth()
                        .animateEnterExit(enter = scaleIn(Weight.swiftSpring(0.35f, 0.85f), 1.12f), exit = fadeOut(Weight.fade()))
                        .iosShadow(Color.Black.copy(alpha = 0.25f), 30.dp, 12.dp, shape = shape).background(Ember.solidGlass, shape)
                        .clickable(rememberPress(), null) {}.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 22.dp),
                    content = content,
                )
            }
        }
    }
}

@Composable
private fun DialogKey(b: DialogButton, modifier: Modifier, close: () -> Unit) {
    val press = rememberPress()
    val strong = b.kind == ButtonKind.Plain
    Box(
        modifier.weightedPress(press, Feel.Secondary, b.enabled).alpha(if (b.enabled) 1f else 0.45f).heightIn(min = 48.dp)
            .background(Ember.ink.copy(alpha = 0.08f), Capsule).clickable(press, null, b.enabled, role = Role.Button) { close(); b.action() }
            .padding(horizontal = 16.dp, vertical = 10.dp),
        Alignment.Center,
    ) {
        Text(b.title, style = Typo.body.copy(fontWeight = if (strong) FontWeight.SemiBold else FontWeight.Medium, textAlign = androidx.compose.ui.text.style.TextAlign.Center),
            color = if (b.kind == ButtonKind.Destructive) systemRed else Ember.ink)
    }
}

/** Apple's own red, for words and icons that delete, remove or block. */
val systemRed: Color @Composable get() = if (LocalDark.current) Color(0xFFFF4245) else Color(0xFFFF383C)

// MARK: - Menus

class MenuItem(val title: String, val icon: String? = null, val destructive: Boolean = false, val checked: Boolean = false, /** A menu of its own: a tap opens these in its place. */ val more: List<MenuItem> = emptyList(), val action: () -> Unit = {})

/** `.contextMenu`: hold the content for its menu. A tap still does what the content does. `top`: something over its rows (the marks on a message). */
@Composable
fun HoldMenu(items: List<MenuItem>, modifier: Modifier = Modifier, top: (@Composable ColumnScope.(close: () -> Unit) -> Unit)? = null, content: @Composable BoxScope.() -> Unit) {
    var open by remember { mutableStateOf(false) }
    val context = LocalContext.current
    val any by rememberUpdatedState(items.isNotEmpty())
    Box(
        modifier
            .pointerInput(Unit) {
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    if (!any) return@awaitEachGesture
                    try {
                        // Let go or moved away before then: an ordinary tap or scroll.
                        withTimeout(viewConfiguration.longPressTimeoutMillis) { waitForUpOrCancellation(PointerEventPass.Initial) }
                    } catch (_: PointerEventTimeoutCancellationException) {
                        Haptics.play(context, Feel.Medium)
                        open = true
                        // The finger coming up doesn't press what's under it.
                        do { val e = awaitPointerEvent(PointerEventPass.Initial); e.changes.forEach { it.consume() } } while (e.changes.any { it.pressed })
                    }
                }
            }
            .then(if (items.isEmpty()) Modifier else Modifier.semantics { onLongClick { open = true; true } }),
    ) {
        content()
        MenuCard(open, { open = false }, items, top)
    }
}

/** `Menu { } label: { }`: a tap on the label opens it. */
@Composable
fun TapMenu(items: List<MenuItem>, label: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    var open by remember { mutableStateOf(false) }
    val press = rememberPress()
    Box(modifier.weightedPress(press, Feel.Light).clickable(press, null, role = Role.DropdownList) { open = true }.semantics { contentDescription = label }) {
        content()
        MenuCard(open, { open = false }, items)
    }
}

@Composable
fun MenuCard(open: Boolean, close: () -> Unit, items: List<MenuItem>, top: (@Composable ColumnScope.(close: () -> Unit) -> Unit)? = null) {
    DropdownMenu(open, close, shape = corner(26f), containerColor = Ember.solidGlass, tonalElevation = 0.dp, shadowElevation = 12.dp) {
        top?.invoke(this, close)
        var inside by remember(open) { mutableStateOf<MenuItem?>(null) }
        for (m in inside?.more ?: items) androidx.compose.runtime.key(m.title) {
            val press = rememberPress()
            val pressed by press.collectIsPressedAsState()
            val c = if (m.destructive) systemRed else Ember.ink
            Row(
                Modifier.widthIn(min = 220.dp, max = 300.dp).background(if (pressed) Ember.press else Color.Transparent)
                    .clickable(press, null, role = Role.Button) { if (m.more.isNotEmpty()) inside = m else { close(); m.action() } }.padding(horizontal = 20.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                if (m.icon != null) Icon(sf(m.icon), null, tint = c, modifier = Modifier.size(20.dp))
                Text(m.title, style = Typo.body, color = c, modifier = Modifier.weight(1f))
                if (m.checked) Icon(sf("checkmark"), null, tint = c, modifier = Modifier.size(18.dp))
                else if (m.more.isNotEmpty()) Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(16.dp))
            }
        }
    }
}

// MARK: - Waiting

/** The iPhone's spinner: eight soft spokes, the light going round once a second. */
@Composable
fun Spinner(modifier: Modifier = Modifier, color: Color = Ember.ink2, size: Dp = 20.dp) {
    val turn = androidx.compose.animation.core.rememberInfiniteTransition(label = "spin").animateFloat(
        0f, 8f, androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(1000, easing = androidx.compose.animation.core.LinearEasing)), label = "spin")
    Box(modifier.semantics { contentDescription = L("Loading") }.size(size).drawBehind {
        val w = this.size.width; val at = turn.value.toInt()
        for (i in 0 until 8) rotate(i * 45f) {
            val age = ((at - i) % 8 + 8) % 8
            drawLine(color.copy(alpha = color.alpha * (1f - age * 0.105f)), Offset(w / 2, w * 0.06f), Offset(w / 2, w * 0.27f), w * 0.1f, StrokeCap.Round)
        }
    })
}

/** A spinner in the middle of where the content will be (`ProgressView().frame(maxWidth: .infinity)`). */
@Composable
fun WaitingHere(modifier: Modifier = Modifier) { Box(modifier.fillMaxWidth(), Alignment.Center) { Spinner() } }

/** Pulling down. The work belongs to the page, not to the finger: pulled again while it's still going, the page waits for the first. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PullToRefresh(work: suspend CoroutineScope.() -> Unit, modifier: Modifier = Modifier, top: Dp = 0.dp, content: @Composable BoxScope.() -> Unit) {
    val scope = rememberCoroutineScope()
    val now by rememberUpdatedState(work)
    var running by remember { mutableStateOf<Job?>(null) }
    val state = rememberPullToRefreshState()
    val context = LocalContext.current
    PullToRefreshBox(running != null, {
        if (running == null) { Haptics.play(context, Feel.Light); running = scope.launch { try { now() } finally { running = null } } }
    }, modifier, state, indicator = {
        val f = if (running != null) 1f else state.distanceFraction.coerceIn(0f, 1f)
        if (f > 0f) Box(Modifier.align(Alignment.TopCenter).padding(top = top + 14.dp).alpha(f)) { Spinner() }
    }) {
        // The page moves down with the finger and stays there while it's fetching.
        Box(Modifier.fillMaxSize().offset { androidx.compose.ui.unit.IntOffset(0, ((if (running != null) maxOf(state.distanceFraction, 0.6f) else state.distanceFraction) * 72.dp.toPx()).toInt()) }, content = content)
    }
}

/** Under a button that stays at the bottom of a page: what scrolls beneath fades out before it reaches the button. */
@Composable
fun Modifier.bottomGround(): Modifier {
    val g = Theme.ground
    return drawBehind {
        val fade = 24.dp.toPx(); val top = -12.dp.toPx()
        drawRect(Brush.verticalGradient(listOf(g.copy(alpha = 0f), g), top, top + fade), Offset(0f, top), androidx.compose.ui.geometry.Size(size.width, fade))
        drawRect(g, Offset(0f, top + fade), androidx.compose.ui.geometry.Size(size.width, size.height - top - fade + 200.dp.toPx()))
    }
}
