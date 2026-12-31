package com.adityavaidya.chili.kit

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.ParentDataModifier
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch
import kotlin.math.abs

/* Rows and the lines between them (EmberRows.swift, SwipeRow.swift), the yes and no buttons, and TidyStack (Theme.swift). */

/** A press and what it does, for anything that isn't one of the kit's buttons (`Button {} label: {}` with `.pressable`). */
@Composable
fun Modifier.pressable(enabled: Boolean = true, feel: Feel? = Feel.Secondary, shrink: Boolean = true, role: Role = Role.Button, action: () -> Unit): Modifier {
    val press = rememberPress()
    return this.weightedPress(press, feel, enabled, shrink = shrink).clickable(press, null, enabled = enabled, role = role, onClick = action)
}

/** The row's content: icon tile, title and subtitle, then whatever sits on the right (a chevron by default). */
@Composable
fun EmberRowLabel(icon: String, title: String, subtitle: String? = null, iconWidth: Dp? = null, trailing: @Composable () -> Unit = { EmberChevron() }) {
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Box(if (iconWidth != null) Modifier.width(iconWidth) else Modifier, Alignment.Center) { IconTile(icon) }
        RowWords(title, subtitle, Modifier.weight(1f).words())
        trailing()
    }
}

@Composable
private fun RowWords(title: String, subtitle: String?, modifier: Modifier) {
    Column(modifier, Arrangement.spacedBy(4.dp)) {
        Text(title, style = Typo.headline, color = Ember.ink)
        if (!subtitle.isNullOrEmpty()) Text(subtitle, style = Typo.subheadline, color = Ember.ink2)
    }
}

/** A title, a line under it and a chevron, and nothing else. `badge` is the Pro pill, when it's part of Pro and you haven't got it. */
@Composable
fun PlainRowLabel(title: String, subtitle: String? = null, badge: (@Composable () -> Unit)? = null) {
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        RowWords(title, subtitle, Modifier.weight(1f))
        badge?.invoke()
        EmberChevron()
    }
}

/** A picture, a name, a line under it and an arrow: a row that opens something. */
@Composable
fun LinkRow(title: String, line: String = "", modifier: Modifier = Modifier, picture: @Composable () -> Unit = {}) {
    Row(modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        picture()
        RowWords(title, line, Modifier.weight(1f))
        EmberChevron()
    }
}

@Composable
fun EmberChevron() { Icon(sf("chevron.right"), null, Modifier.size(18.dp), tint = Ember.ink3) }

// MARK: Lines between rows

private class RowStart { var left by mutableFloatStateOf(0f); var words by mutableFloatStateOf(Float.NaN) }
private val LocalRowStart = compositionLocalOf<RowStart?> { null }

/** Marks a row's words. Its line starts exactly here, whatever sits in front. */
fun Modifier.words(): Modifier = composed {
    val r = LocalRowStart.current ?: return@composed Modifier
    onGloballyPositioned { r.words = it.positionInRoot().x }
}

/** A row with a hairline over or under it, from where its words start. One with nothing in front has no mark, and gets the full width. */
@Composable
fun Lined(above: Boolean = false, below: Boolean = false, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val r = remember { RowStart() }
    val line = Ember.line
    CompositionLocalProvider(LocalRowStart provides r) {
        Box(modifier.onGloballyPositioned { r.left = it.positionInRoot().x }.drawWithContent {
            drawContent()
            val x = if (r.words.isNaN()) 0f else (r.words - r.left).coerceAtLeast(0f)
            val h = 1.dp.toPx()
            if (above) drawRect(line, Offset(x, 0f), Size(size.width - x, h))
            if (below) drawRect(line, Offset(x, size.height - h), Size(size.width - x, h))
        }) { content() }
    }
}

/** A section of a settings sheet: a title, then its rows on one card, a hairline between each. */
@Composable
fun EmberSection(title: String, footer: String? = null, rows: List<@Composable () -> Unit>) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(title, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
        Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).clip(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
            rows.forEachIndexed { i, r -> Lined(below = i < rows.size - 1) { r() } }
        }
        if (footer != null) Text(footer, style = Typo.footnote, color = Ember.ink2)
    }
}

/** A screen or section whose load didn't come back: says so, with Retry, instead of looking empty. */
@Composable
fun LoadFailedRow(modifier: Modifier = Modifier, title: String = L("Couldn't load this."), subtitle: String? = L("Check your connection, then try again."), retry: suspend () -> Unit) {
    var trying by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    Box(modifier.pressable { if (!trying) { trying = true; scope.launch { retry(); trying = false } } }.plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
        EmberRowLabel("arrow.clockwise", title, subtitle) {
            if (trying) Spinner(color = Ember.ink3) else Text(L("Retry"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
        }
    }
}

/** The two answers, side by side: a fine ring for no, solid chili for yes. Flat, with no glow. */
@Composable
fun YesNoButton(yes: Boolean, label: String, enabled: Boolean = true, action: () -> Unit) {
    val side = minOf(42.dp * LocalDensity.current.fontScale, 58.dp)
    Box(
        Modifier.pressable(enabled, if (yes) Feel.Medium else Feel.Light, action = action).size(maxOf(side, 44.dp)).semantics { contentDescription = label }, Alignment.Center,
    ) {
        Box(Modifier.size(side).then(if (yes) Modifier.background(Ember.yes, CircleShape) else Modifier.border(1.2.dp, Ember.ring, CircleShape)), Alignment.Center) {
            Icon(sf(if (yes) "checkmark" else "xmark"), null, Modifier.size(22.dp), tint = if (yes) Color.White else Ember.ink)
        }
    }
}

/** The end of a list that has more: the next page comes when it's asked for, never by itself. */
@Composable
fun ShowMore(loading: Boolean, action: () -> Unit) {
    Box(Modifier.fillMaxWidth().padding(top = 24.dp), Alignment.Center) {
        Box(contentAlignment = Alignment.Center) {
            GlassButton(if (loading) " ".repeat(16) else L("Show more"), enabled = !loading, action = action)
            if (loading) Spinner()
        }
    }
}

// MARK: Swipe actions

class SwipeAction(val title: String, val icon: String, val tint: Color = Ember.husk, val run: () -> Unit) {
    companion object {
        fun delete(title: String = L("Delete"), run: () -> Unit) = SwipeAction(title, "trash", Color(0xFFFF383C), run)
        fun addToList(run: () -> Unit) = SwipeAction(L("Add to list"), "folder.badge.plus", Ember.stem, run)
        fun share(run: () -> Unit) = SwipeAction(L("Share"), "square.and.arrow.up", Ember.husk, run)
    }
}

/** Which row is open, so opening one closes the last. */
private var openRow by mutableStateOf<String?>(null)

/** Swipe left for these actions. `id` must be unique on the screen. Tapping an open row closes it. */
@Composable
fun SwipeRow(id: String, actions: List<SwipeAction>, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    if (actions.isEmpty()) { Box(modifier) { content() }; return }
    val density = LocalDensity.current
    val reveal = with(density) { (76.dp * fontScale.coerceAtMost(1.4f)).toPx() } * actions.size
    val x = remember { androidx.compose.animation.core.Animatable(0f) }
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val shut: () -> Unit = { scope.launch { x.animateTo(0f, Weight.settle()) }; if (openRow == id) openRow = null }
    val full by rememberUpdatedState(reveal)
    LaunchedEffect(openRow) { if (openRow != id && x.value < 0f) x.animateTo(0f, Weight.settle()) }
    Box(modifier.semantics { customActions = actions.map { a -> CustomAccessibilityAction(a.title) { a.run(); true } } }
        .pointerInput(id) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                // Only a finger clearly moving sideways, so scrolling up and down keeps working.
                var dx = 0f; var dy = 0f
                while (true) {
                    val e = awaitPointerEvent(); val c = e.changes.firstOrNull { it.id == down.id } ?: return@awaitEachGesture
                    if (!c.pressed || c.isConsumed) return@awaitEachGesture
                    dx += c.positionChange().x; dy += c.positionChange().y
                    if (abs(dx) > viewConfiguration.touchSlop || abs(dy) > viewConfiguration.touchSlop) {
                        if (abs(dx) <= abs(dy) * 1.4f || (dx > 0 && x.value == 0f)) return@awaitEachGesture
                        c.consume(); break
                    }
                }
                val was = x.value; var moved = 0f; val v = VelocityTracker()
                openRow = id
                horizontalDrag(down.id) { c ->
                    moved += c.positionChange().x; v.addPosition(c.uptimeMillis, c.position); c.consume()
                    val raw = was + moved
                    scope.launch { x.snapTo(if (raw < -full) -full + (raw + full) * 0.25f else minOf(0f, raw)) }
                }
                val speed = v.calculateVelocity().x / density.density
                val to = if (speed < -400) -full else if (speed > 400) 0f else if (x.value < -full / 2) -full else 0f
                if (to < 0f && was == 0f) Haptics.play(context, Feel.Light)
                if (to == 0f && openRow == id) openRow = null
                scope.launch { x.animateTo(to, Weight.settle()) }
            }
        }) {
        Box(Modifier.offset { IntOffset(x.value.toInt(), 0) }) {
            content()
            if (x.value < 0f) Box(Modifier.matchParentSize().clickable(rememberPress(), null) { shut() })
        }
        if (x.value < -1f) Box(Modifier.matchParentSize(), Alignment.CenterEnd) {
            Row(Modifier.padding(vertical = 8.dp).width(with(density) { (-x.value).toDp() }).fillMaxHeight().clip(corner(Corner.small))) {
                for (a in actions) Column(
                    Modifier.weight(1f).fillMaxHeight().background(a.tint).pressable(shrink = false) { shut(); scope.launch { kotlinx.coroutines.delay(150); a.run() } }.padding(horizontal = 4.dp),
                    Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally,
                ) {
                    Icon(sf(a.icon), null, Modifier.size(22.dp), tint = Ember.cream)
                    Text(a.title, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.cream, maxLines = 1, softWrap = false)
                }
            }
        }
    }
}

// MARK: Stacks

private class Gap(val dp: Dp) : ParentDataModifier { override fun Density.modifyParentData(parentData: Any?) = this@Gap }

/** In a TidyStack: the room above this child, instead of the stack's spacing. Goes first in the child's modifiers. */
fun Modifier.gapAbove(gap: Dp): Modifier = this.then(Gap(gap))

/** A column that leaves no gap for a child with nothing to show. */
@Composable
fun TidyStack(modifier: Modifier = Modifier, spacing: Dp = Theme.inside.dp, content: @Composable () -> Unit) {
    Layout(content, modifier) { ms, c ->
        val one = c.copy(minHeight = 0, maxHeight = androidx.compose.ui.unit.Constraints.Infinity)
        val ps = ms.map { it.measure(one.copy(minWidth = 0)) to ((it.parentData as? Gap)?.dp ?: spacing).roundToPx() }
        var y = 0; var shown = false
        val at = ps.map { (p, gap) -> if (p.height > 0) { if (shown) y += gap; val t = y; y += p.height; shown = true; t } else y }
        layout(if (c.hasBoundedWidth) c.maxWidth else ps.maxOfOrNull { it.first.width } ?: 0, y.coerceAtLeast(c.minHeight)) { ps.forEachIndexed { i, (p, _) -> p.place(0, at[i]) } }
    }
}

/** Wraps chips onto new lines (FlowLayout). */
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
fun Flow(modifier: Modifier = Modifier, spacing: Dp = 8.dp, content: @Composable () -> Unit) {
    androidx.compose.foundation.layout.FlowRow(modifier, Arrangement.spacedBy(spacing), Arrangement.spacedBy(spacing)) { content() }
}

