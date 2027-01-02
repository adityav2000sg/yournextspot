package com.adityavaidya.chili.kit

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/*
 * Ember's buttons (Ember.swift), each with its own pressed state and haptic: EmberButton, GlassButton, CreamButton, TextLink,
 * RoundAction, IconCircle, Chip, Segment, LineTabs, a Row, QuietButton. Same sizes, paddings and weights as the iPhone.
 */

/** The label inside a button: SF's `Label`, an icon then the words. */
@Composable
private fun ButtonLabel(title: String, icon: String?, style: androidx.compose.ui.text.TextStyle, color: Color, wide: Boolean, center: Boolean = true) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
        if (icon != null) {
            Icon(sf(icon), null, tint = color, modifier = Modifier.size(with(LocalDensity.current) { style.fontSize.toDp() } * 1.1f))
            Spacer(Modifier.width(8.dp))
        }
        Text(title, style = style, color = color, textAlign = if (center) TextAlign.Center else TextAlign.Start,
            maxLines = if (wide) Int.MAX_VALUE else 1, overflow = TextOverflow.Ellipsis)
    }
}

/** The one main action per screen: a flat chili capsule. Off: a quiet wash with pale words. */
@Composable
fun EmberButton(title: String, modifier: Modifier = Modifier, icon: String? = null, height: Dp = 52.dp, wide: Boolean = true, enabled: Boolean = true,
                /** On its way: the same button, the same size and colour, turning. Never greyed out and back. */
                working: Boolean = false, action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    val big = height >= 46.dp
    Box(
        modifier
            .weightedPress(press, Feel.Primary, enabled)
            .then(if (wide) Modifier.fillMaxWidth() else Modifier)
            .defaultMinSize(minHeight = height)
            .then(if (enabled) Modifier.emberFill(Capsule, pressed = pressed) else Modifier.background(Ember.wash, Capsule))
            .clickable(press, null, enabled = enabled, role = Role.Button, onClick = { if (!working) action() })
            .padding(horizontal = if (big) 20.dp else 16.dp, vertical = if (wide) 8.dp else 0.dp),
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.alpha(if (working) 0f else 1f)) { ButtonLabel(title, icon, scaled(if (big) 17f else 15f, FontWeight.SemiBold, 1.6f), if (enabled) Color.White else Ember.ink3, wide) }
        if (working) Spinner(color = Color.White)
    }
}

/** Secondary actions: a glass capsule. */
@Composable
fun GlassButton(title: String, modifier: Modifier = Modifier, icon: String? = null, height: Dp = 44.dp, wide: Boolean = false, dark: Boolean = true, enabled: Boolean = true, action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    Box(
        modifier
            .weightedPress(press, Feel.Secondary, enabled)
            .alpha(if (enabled) 1f else 0.45f)
            .then(if (wide) Modifier.fillMaxWidth() else Modifier)
            .defaultMinSize(minHeight = height)
            .glass(Capsule, dark = dark, shadow = !dark, pressed = pressed)
            .clickable(press, null, enabled = enabled, role = Role.Button, onClick = action)
            .padding(horizontal = 16.dp, vertical = if (wide) 8.dp else 0.dp),
        contentAlignment = Alignment.Center,
    ) { ButtonLabel(title, icon, scaled(15f, FontWeight.SemiBold, 1.6f), Ember.ink, wide) }
}

/** On ember bands: a cream capsule with deep-ember words. */
@Composable
fun CreamButton(title: String, modifier: Modifier = Modifier, icon: String? = null, height: Dp = 46.dp, enabled: Boolean = true, action: () -> Unit) {
    val press = rememberPress()
    Box(
        modifier
            .weightedPress(press, Feel.Firm, enabled)
            .alpha(if (enabled) 1f else 0.45f)
            .defaultMinSize(minHeight = height)
            .background(Ember.cream, Capsule)
            .clickable(press, null, enabled = enabled, role = Role.Button, onClick = action)
            .padding(horizontal = 20.dp),
        contentAlignment = Alignment.Center,
    ) { ButtonLabel(title, icon, scaled(17f, FontWeight.SemiBold, 1.6f), Ember.emberLo, true) }
}

/** The quieter of two answers: a flat capsule, the same height as the main one. */
@Composable
fun QuietButton(title: String, modifier: Modifier = Modifier, icon: String? = null, height: Dp = 52.dp, tint: Color = Ember.ink, enabled: Boolean = true, action: () -> Unit) {
    val press = rememberPress()
    Box(
        modifier
            .weightedPress(press, Feel.Secondary, enabled)
            .alpha(if (enabled) 1f else 0.45f)
            .fillMaxWidth()
            .defaultMinSize(minHeight = height)
            .quiet(Capsule)
            .clickable(press, null, enabled = enabled, role = Role.Button, onClick = action)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center,
    ) { ButtonLabel(title, icon, scaled(17f, FontWeight.SemiBold, 1.6f), tint, true) }
}

/** Text buttons: ink, fades while pressed. With a chevron where it leads somewhere. */
@Composable
fun TextLink(title: String, modifier: Modifier = Modifier, chevron: Boolean = true, action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    Box(
        modifier
            .weightedPress(press, Feel.Secondary, shrink = false, darken = false)
            .alpha(if (pressed) 0.6f else 1f)
            .clickable(press, null, role = Role.Button, onClick = action),
        contentAlignment = Alignment.CenterStart,
    ) {
        if (chevron) LinkLabel(title)
        else Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link, textAlign = TextAlign.Center)
    }
}

/** The words of a link and its chevron: the same size and the same gap wherever one leads somewhere. */
@Composable
fun LinkLabel(title: String, color: Color = Ember.link) {
    Row(Modifier.defaultMinSize(minHeight = 44.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = color)
        Icon(sf("chevron.right"), null, tint = color, modifier = Modifier.size(with(LocalDensity.current) { scaled(11f, FontWeight.Bold, 1.35f).fontSize.toDp() } + 2.dp))
    }
}

/** A tappable hairline row: no box, a faint highlight across it while pressed (RowStyle). */
@Composable
fun Modifier.rowPress(enabled: Boolean = true, action: () -> Unit): Modifier {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    val hi = Ember.press
    return this
        .weightedPress(press, Feel.Row, enabled, shrink = false, darken = false)
        .background(if (pressed) hi else Color.Transparent)
        .clickable(press, null, enabled = enabled, role = Role.Button, onClick = action)
}

/** A round action with its label under it: ember for the main one, a quiet flat circle for the rest. */
@Composable
fun RoundAction(icon: String, label: String, modifier: Modifier = Modifier, primary: Boolean = false, size: Dp = 56.dp, overImagery: Boolean = false, labelSize: Float? = null, action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    Column(
        modifier
            .weightedPress(press, if (primary) Feel.Medium else Feel.Light)
            .widthIn(min = maxOf(size + 30.dp, 84.dp), max = maxOf(size + 30.dp, 84.dp))
            .clickable(press, null, role = Role.Button, onClick = action)
            .semantics { contentDescription = label },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier.size(size).then(
                when {
                    primary -> Modifier.emberFill(CircleShape, pressed = pressed)
                    overImagery -> Modifier.glass(CircleShape, pressed = pressed)
                    else -> Modifier.background(Ember.wash, CircleShape)
                }
            ),
            contentAlignment = Alignment.Center,
        ) { Icon(sf(icon), null, tint = if (primary) Color.White else Ember.ink, modifier = Modifier.size(size * 0.42f)) }
        Text(label, style = scaled(labelSize ?: 13f, FontWeight.SemiBold, 1.5f), color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A glass circle with an icon: search, plus, share, close, back, profile. `ember` for the hot one. */
@Composable
fun IconCircle(icon: String, label: String, modifier: Modifier = Modifier, size: Dp = 40.dp, ember: Boolean = false, overImagery: Boolean = false, action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    Box(
        modifier
            .weightedPress(press, if (ember) Feel.Medium else Feel.Light)
            .tapTarget(size)
            .clickable(press, null, role = Role.Button, onClick = action)
            .semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) { IconCircleLabel(icon, size, ember, overImagery, pressed) }
}

/** The look of an IconCircle, for a menu's or share button's label. */
@Composable
fun IconCircleLabel(icon: String, size: Dp = 40.dp, ember: Boolean = false, overImagery: Boolean = false, pressed: Boolean = false) {
    Box(
        Modifier.size(size).then(if (ember) Modifier.emberFill(CircleShape, pressed = pressed) else Modifier.glass(CircleShape, dark = !overImagery, shadow = overImagery, pressed = pressed)),
        contentAlignment = Alignment.Center,
    ) { Icon(sf(icon), null, tint = if (ember) Color.White else Ember.ink, modifier = Modifier.size(size * 0.5f)) }
}

/** A filter chip: a wash; selected is solid white with deep wine words at night, ink with cream words by day. */
@Composable
fun Chip(text: String, modifier: Modifier = Modifier, selected: Boolean = false, overImagery: Boolean = false, inset: Dp = 14.dp, onClick: (() -> Unit)? = null) {
    val context = LocalContext.current
    var last by remember { mutableStateOf(selected) }
    LaunchedEffect(selected) { if (selected && !last) Haptics.play(context, Feel.Selection); last = selected }
    val fill by animateColorAsState(if (selected) Ember.selectedFill else if (overImagery) Color.Transparent else Ember.wash, Weight.fade(), label = "chip")
    val ink by animateColorAsState(if (selected) Ember.selectedText else Ember.ink, Weight.fade(), label = "chipInk")
    val press = rememberPress()
    Box(
        modifier
            .tapTarget()
            .then(if (onClick != null) Modifier.weightedPress(press, Feel.Light).clickable(press, null, role = Role.Button) { onClick() } else Modifier)
            .defaultMinSize(minHeight = 34.dp)
            .then(if (!selected && overImagery) Modifier.glass(Capsule, shadow = false) else Modifier.background(fill, Capsule))
            .padding(horizontal = inset)
            .semantics { this.selected = selected },
        contentAlignment = Alignment.Center,
    ) { Text(text, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink, maxLines = 1) }
}

/** Month / All time: a track with a white thumb that springs across. */
@Composable
fun <T> Segment(options: List<Pair<T, String>>, selection: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val night = LocalDark.current
    val widths = remember { mutableStateOf(IntArray(options.size)) }
    val idx = options.indexOfFirst { it.first == selection }.coerceAtLeast(0)
    val density = LocalDensity.current
    val x by animateDpAsState(with(density) { widths.value.take(idx).sum().toDp() }, Weight.settle(), label = "thumb")
    val w by animateDpAsState(with(density) { widths.value.getOrElse(idx) { 0 }.toDp() }, Weight.settle(), label = "thumbW")
    val shadow = Ember.shadow
    Box(
        modifier
            .then(if (!night) Modifier.background(Ember.wash, Capsule) else Modifier.glass(Capsule, dark = true, shadow = false))
            .padding(4.dp),
    ) {
        if (w > 0.dp) Box(
            Modifier.offset(x = x).width(w).height(30.dp)
                .iosShadow(shadow.copy(alpha = if (!night) 0.12f else 0f), 4.dp, 2.dp, shape = Capsule)
                .background(Color.White, Capsule)
        )
        Row {
            options.forEachIndexed { i, (value, title) ->
                val on = value == selection
                Box(
                    Modifier
                        .onSizeChanged { s -> if (widths.value[i] != s.width) widths.value = widths.value.copyOf().also { it[i] = s.width } }
                        .defaultMinSize(minHeight = 30.dp)
                        .clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, role = Role.Tab) {
                            if (!on) { Haptics.play(context, Feel.Selection); onSelect(value) }
                        }
                        .padding(horizontal = 12.dp)
                        .semantics { selected = on },
                    contentAlignment = Alignment.Center,
                ) { Text(title, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = if (on) Ember.thumbText else Ember.ink2, maxLines = 1) }
            }
        }
    }
}

/** A line of tabs: words on a hairline, the chosen one in ink with a rule under it. */
@Composable
fun <T> LineTabs(options: List<Pair<T, String>>, selection: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier, trailing: @Composable () -> Unit = {}) {
    val context = LocalContext.current
    val line = Ember.line; val ink = Ember.ink
    Box(modifier.fillMaxWidth()) {
        Box(Modifier.align(Alignment.BottomStart).fillMaxWidth().height(2.dp).background(line))
        Row(verticalAlignment = Alignment.CenterVertically) {
            Row(horizontalArrangement = Arrangement.spacedBy(20.dp)) {
                options.forEach { (value, title) ->
                    val on = value == selection
                    Box(
                        Modifier.defaultMinSize(minHeight = 48.dp)
                            .clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null, role = Role.Tab) {
                                if (!on) { Haptics.play(context, Feel.Selection); onSelect(value) }
                            }
                            .semantics { selected = on }
                            // Drawn, not laid out: a rule that fills the width took the whole line and pushed the other words off it.
                            .drawBehind { if (on) drawRect(ink, androidx.compose.ui.geometry.Offset(0f, size.height - 2.dp.toPx()), androidx.compose.ui.geometry.Size(size.width, 2.dp.toPx())) },
                        contentAlignment = Alignment.CenterStart,
                    ) {
                        // Semibold keeps its room, so nothing moves when you choose.
                        Text(title, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Color.Transparent, maxLines = 1)
                        Text(title, style = Typo.body.copy(fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) Ember.ink else Ember.ink2, maxLines = 1)
                    }
                }
            }
            Spacer(Modifier.weight(1f).widthIn(min = 16.dp))
            trailing()
        }
    }
}

/** One big line with attitude. */
@Composable
fun Poster(line: String, modifier: Modifier = Modifier, step: TypoStep = TypoStep.Title) {
    Text(line, style = step.style, color = Ember.ink, modifier = modifier.fillMaxWidth().semantics { heading() })
}

/** A hairline between rows. */
@Composable
fun Hairline(modifier: Modifier = Modifier) { Box(modifier.fillMaxWidth().height(1.dp).background(Ember.line)) }

/** A section's heading, with an optional action word at the right. */
@Composable
fun SectionHeader(title: String, action: String? = null, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
        Text(title, style = TypoStep.Section.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
        Spacer(Modifier.weight(1f))
        if (action != null) Text(action, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
    }
}

/** A sheet's close: a glass circle with a cross. */
@Composable
fun CloseButton(label: String = L("Close"), action: () -> Unit) {
    val press = rememberPress()
    val pressed by press.collectIsPressedAsState()
    Box(
        Modifier.weightedPress(press, Feel.Light).tapTarget().clickable(press, null, role = Role.Button, onClick = action).semantics { contentDescription = label },
        contentAlignment = Alignment.Center,
    ) {
        Box(Modifier.size(32.dp).glass(CircleShape, shadow = false, pressed = pressed), contentAlignment = Alignment.Center) {
            Icon(sf("xmark"), null, tint = Ember.ink, modifier = Modifier.size(14.dp))
        }
    }
}

/**
 * At least a 44 pt square to tap, without moving anything (tapTarget). Compose already does this for anything you can press:
 * its hit test grows a small target to the phone's minimum touch size (48 dp) without changing the layout. Kept so ports
 * read like the Swift.
 */
@Suppress("UNUSED_PARAMETER")
fun Modifier.tapTarget(side: Dp = 44.dp): Modifier = this

/** A one-line hint beside a control, shown the first time and never again (`hint.<key>`). */
@Composable
fun FirstUseHint(key: String, text: String) {
    val context = LocalContext.current
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    var showing by remember { mutableStateOf(!prefs.getBoolean("hint.$key", false)) }
    LaunchedEffect(Unit) { prefs.edit().putBoolean("hint.$key", true).apply() }
    AnimatedVisibility(showing, enter = fadeIn(), exit = fadeOut()) {
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
            Icon(sf("hand.point.up.left.fill"), null, tint = Ember.ember, modifier = Modifier.size(16.dp))
            Text(text, style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
        }
    }
}

/** Steady stand-ins while something loads: the rough size of what replaces them. */
@Composable
fun PlaceholderLines(lines: Int = 3) {
    Column(Modifier.fillMaxWidth().semantics { contentDescription = L("Loading") }, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        repeat(lines) { i ->
            Box((if (i == lines - 1) Modifier.width(180.dp) else Modifier.fillMaxWidth()).height(12.dp).background(Ember.wash, Capsule))
        }
    }
}

@Composable
fun PlaceholderRow(height: Dp = 64.dp) {
    Row(Modifier.height(height), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(28.dp, 18.dp).background(Ember.wash, corner(8f)))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(170.dp, 12.dp).background(Ember.wash, Capsule))
            Box(Modifier.size(110.dp, 10.dp).background(Ember.wash, Capsule))
        }
    }
}

/** The icon at the start of a row: ink, no tile. */
@Composable
fun IconTile(icon: String, side: Dp = 38.dp, glyph: Dp = 16.dp) {
    Box(Modifier.size(minOf(28.dp, side), side), contentAlignment = Alignment.Center) { Icon(sf(icon), null, tint = Ember.ink, modifier = Modifier.size(glyph + 4.dp)) }
}

/** A number that rolls up from zero the first time it shows (CountUp). */
@Composable
fun CountUp(value: Int, step: TypoStep = TypoStep.Poster, fixed: Float? = null, color: Color = Ember.ink) {
    val still = LocalReduceMotion.current
    var target by remember { mutableIntStateOf(if (still) value else 0) }
    LaunchedEffect(value) { kotlinx.coroutines.delay(100); target = value }
    val shown by androidx.compose.animation.core.animateIntAsState(target, Weight.bounce(0.9f, 0.2f), label = "count")
    Text("$shown", style = fixed?.let { Typo.fixedDisplay(it) } ?: step.style, color = color)
}

@Suppress("unused") private val unusedSp = 0.sp
@Suppress("unused") private val unusedVector: ImageVector? = null
