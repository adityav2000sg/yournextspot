package com.adityavaidya.chili.ui

import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.LocalBar
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.ThumbUp
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import kotlinx.coroutines.delay

// Ember components, one for one with the iPhone app's Ember.swift: EmberButton, GlassButton, CreamButton, TextLink,
// RoundAction, IconCircle, Chip, Segment, Poster, Hairline, rows. Sizes are the iPhone's points as dp/sp.

// ---------- Type ----------

/** Bricolage, the display face, at an iPhone point size. Tracking in points, as SwiftUI's .tracking(). */
fun display(size: Float, tracking: Float = 0f, color: Color = Color.Unspecified): TextStyle =
    TextStyle(fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = size.sp, lineHeight = (size * 1.08f).sp, letterSpacing = tracking.sp, color = color)

/** SF's text styles at their default sizes (body 17, subheadline 15, footnote 13, caption 12). */
object Typo {
    val body = TextStyle(fontSize = 17.sp, lineHeight = 22.sp)
    val headline = TextStyle(fontSize = 17.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold)
    val subheadline = TextStyle(fontSize = 15.sp, lineHeight = 20.sp)
    val subheadlineBold = TextStyle(fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold)
    val footnote = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    val caption = TextStyle(fontSize = 12.sp, lineHeight = 16.sp)
    fun sys(size: Float, weight: FontWeight = FontWeight.Normal) = TextStyle(fontSize = size.sp, lineHeight = (size * 1.3f).sp, fontWeight = weight)
}

/** Hot text: giant numbers and poster accents. */
@Composable
fun hot(night: Boolean = false): Brush = if (night) Ember.hotNight else Ember.hot(E.dark)

// ---------- Pressed state ----------

/** Shrinks while held, springing back, with a light tick: the iPhone app's button feel. */
@Composable
fun Modifier.press(onClick: () -> Unit, enabled: Boolean = true, haptic: Boolean = true, scale: Float = 0.96f, heavy: Boolean = false): Modifier {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val s by animateFloatAsState(if (pressed) scale else 1f, spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMediumLow), label = "press")
    val h = LocalHapticFeedback.current
    return this.scale(s).clickable(src, null, enabled) {
        if (haptic) h.performHapticFeedback(if (heavy) HapticFeedbackType.LongPress else HapticFeedbackType.TextHandleMove)
        onClick()
    }
}

/** A row's press: no shrink, a faint highlight across it. */
@Composable
fun Modifier.rowPress(onClick: () -> Unit): Modifier {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val press = E.press
    val h = LocalHapticFeedback.current
    return this.drawBehind { if (pressed) drawRect(press) }.clickable(src, null) { h.performHapticFeedback(HapticFeedbackType.TextHandleMove); onClick() }
}

// ---------- Fills ----------

/** The ember fill in a shape, with its top highlight and glow. */
@Composable
fun Modifier.emberFill(shape: Shape, glow: Boolean = true, enabled: Boolean = true): Modifier {
    val g = E.glowShadow
    return this
        .then(if (glow && enabled) Modifier.shadow(13.dp, shape, ambientColor = g, spotColor = g) else Modifier)
        .clip(shape)
        .background(Ember.fill)
        .border(1.dp, Brush.verticalGradient(0f to Color.White.copy(alpha = 0.38f), 0.5f to Color.Transparent), shape)
}

/**
 * Glass. At night: clear over imagery, warm-tinted (`dark`) on the char ground. By day: frosted white with ink on
 * it, a fine ink line and a warm shadow.
 */
@Composable
fun Modifier.glass(shape: Shape, dark: Boolean = true, shadow: Boolean = true): Modifier {
    val e = E
    return if (!e.dark) {
        this
            .then(if (shadow) Modifier.shadow(10.dp, shape, ambientColor = e.shadow.copy(alpha = 0.12f), spotColor = e.shadow.copy(alpha = 0.18f)) else Modifier)
            .clip(shape)
            .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.90f), Color.White.copy(alpha = 0.78f))))
            .border(1.dp, e.ink.copy(alpha = 0.06f), shape)
    } else {
        this
            .then(if (shadow) Modifier.shadow(if (dark) 16.dp else 12.dp, shape, ambientColor = Color.Black.copy(alpha = if (dark) 0.5f else 0.35f), spotColor = Color.Black.copy(alpha = if (dark) 0.5f else 0.35f)) else Modifier)
            .clip(shape)
            .background(
                if (dark) Brush.verticalGradient(listOf(Color(0xFF2C1F1D).copy(alpha = 0.86f), Color(0xFF181110).copy(alpha = 0.86f)))
                else Brush.verticalGradient(listOf(Color(0xFF3A3A3E).copy(alpha = 0.62f), Color(0xFF26262A).copy(alpha = 0.55f)))
            )
            .border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = if (dark) 0.16f else 0.30f), Color.White.copy(alpha = if (dark) 0.08f else 0.10f))), shape)
    }
}

/** A quiet surface for a control inside a sheet: a breath of ink and a fine line, never a white box. */
@Composable
fun Modifier.emberSurface(shape: Shape): Modifier = this.clip(shape).background(E.ink.copy(alpha = 0.045f)).border(1.dp, E.line, shape)

// ---------- Buttons ----------

/** The one main action per screen: an ember capsule that glows. */
@Composable
fun EmberButton(
    text: String, modifier: Modifier = Modifier, enabled: Boolean = true, busy: Boolean = false, icon: ImageVector? = null,
    height: Dp = 52.dp, wide: Boolean = false, onClick: () -> Unit,
) {
    val big = height >= 46.dp
    Box(
        modifier
            .then(if (wide) Modifier.fillMaxWidth() else Modifier)
            .heightIn(min = height)
            .press(onClick, enabled && !busy, heavy = true)
            .alpha(if (enabled) 1f else 0.45f)
            .emberFill(CircleShape, enabled = enabled)
            .padding(horizontal = if (big) 22.dp else 16.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (busy) CircularProgressIndicator(Modifier.size(20.dp), color = Color.White, strokeWidth = 2.5.dp)
        else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            if (icon != null) Icon(icon, null, tint = Color.White, modifier = Modifier.size(if (big) 19.dp else 16.dp))
            Text(text, color = Color.White, style = Typo.sys(if (big) 17f else 15f, FontWeight.SemiBold), maxLines = 1)
        }
    }
}

/** Secondary actions: a glass capsule. */
@Composable
fun GlassButton(
    text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, height: Dp = 44.dp, wide: Boolean = false, dark: Boolean = true,
    enabled: Boolean = true, trailingChevron: Boolean = false, onClick: () -> Unit,
) {
    Row(
        modifier
            .then(if (wide) Modifier.fillMaxWidth() else Modifier)
            .heightIn(min = height)
            .press(onClick, enabled)
            .alpha(if (enabled) 1f else 0.45f)
            .glass(CircleShape, dark = dark, shadow = !dark)
            .padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
    ) {
        if (icon != null) Icon(icon, null, tint = E.ink, modifier = Modifier.size(17.dp))
        Text(text, style = Typo.subheadlineBold, color = E.ink, maxLines = 1)
        if (trailingChevron) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink, modifier = Modifier.size(17.dp))
    }
}

/** On ember bands: a cream capsule with deep-ember text. */
@Composable
fun CreamButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, onClick: () -> Unit) {
    Row(
        modifier.heightIn(min = 46.dp).press(onClick, heavy = true).clip(CircleShape).background(Ember.cream).padding(horizontal = 20.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
    ) {
        if (icon != null) Icon(icon, null, tint = Ember.emberLo, modifier = Modifier.size(17.dp))
        Text(text, style = Typo.sys(16f, FontWeight.SemiBold), color = Ember.emberLo)
    }
}

/** Text buttons: link colour, with a small chevron. */
@Composable
fun TextLink(title: String, modifier: Modifier = Modifier, chevron: Boolean = true, color: Color = E.link, onClick: () -> Unit) {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    Row(
        modifier.clickable(src, null) { onClick() }.alpha(if (pressed) 0.6f else 1f).heightIn(min = 44.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp, Alignment.CenterHorizontally),
    ) {
        Text(title, style = Typo.subheadlineBold, color = color)
        if (chevron) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = color, modifier = Modifier.size(16.dp))
    }
}

/** A round action with its label under it: ember for the main one, glass for the rest. */
@Composable
fun RoundAction(icon: ImageVector, label: String, modifier: Modifier = Modifier, primary: Boolean = false, size: Dp = 56.dp, overImagery: Boolean = false, onClick: () -> Unit) {
    Column(
        modifier.width(maxOf(size + 30.dp, 84.dp)).press(onClick, scale = 0.92f, heavy = primary),
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Box(
            Modifier.size(size).then(if (primary) Modifier.emberFill(CircleShape) else Modifier.glass(CircleShape, dark = !overImagery)),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, label, tint = if (primary) Color.White else E.ink, modifier = Modifier.size(size * 0.42f)) }
        Text(label, style = Typo.sys(12.5f, FontWeight.SemiBold), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
    }
}

/** A glass circle with an icon: search, plus, share, close, back, profile. `ember` for the hot one. */
@Composable
fun IconCircle(icon: ImageVector, desc: String, modifier: Modifier = Modifier, size: Dp = 40.dp, ember: Boolean = false, overImagery: Boolean = false, onClick: () -> Unit) {
    Box(
        modifier.size(size).press(onClick, scale = 0.92f)
            .then(if (ember) Modifier.emberFill(CircleShape) else Modifier.glass(CircleShape, dark = !overImagery, shadow = overImagery)),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, desc, tint = if (ember) Color.White else E.ink, modifier = Modifier.size(size * 0.48f)) }
}

/** A filter chip: glass; selected is solid white with deep wine text at night, ink with cream text by day. */
@Composable
fun Chip(text: String, selected: Boolean, modifier: Modifier = Modifier, overImagery: Boolean = false, onClick: () -> Unit) {
    val e = E
    Box(
        modifier
            .press(onClick)
            .then(
                if (selected) Modifier.shadow(4.dp, CircleShape, ambientColor = e.shadow.copy(alpha = 0.22f), spotColor = e.shadow.copy(alpha = 0.22f)).clip(CircleShape).background(e.selectedFill)
                else Modifier.glass(CircleShape, dark = !overImagery, shadow = false)
            )
            .heightIn(min = 34.dp)
            .padding(horizontal = 14.dp),
        contentAlignment = Alignment.Center,
    ) { Text(text, style = Typo.subheadlineBold, color = if (selected) e.selectedText else e.ink, maxLines = 1) }
}

/** Month / All time: a track with a white thumb. */
@Composable
fun <T> Segment(options: List<Pair<T, String>>, selection: T, onSelect: (T) -> Unit, modifier: Modifier = Modifier) {
    val e = E
    Row(
        modifier.then(if (e.dark) Modifier.glass(CircleShape, dark = true, shadow = false) else Modifier.clip(CircleShape).background(e.wash)).padding(3.dp),
    ) {
        options.forEach { (v, title) ->
            val on = v == selection
            Box(
                Modifier
                    .then(if (on) Modifier.shadow(if (e.dark) 0.dp else 3.dp, CircleShape).clip(CircleShape).background(Color.White) else Modifier)
                    .clickable { onSelect(v) }
                    .heightIn(min = 30.dp).padding(horizontal = 14.dp),
                contentAlignment = Alignment.Center,
            ) { Text(title, style = Typo.sys(13f, FontWeight.SemiBold), color = if (on) e.thumbText else e.ink2) }
        }
    }
}

/** A small sentence-case kicker in the kicker colour. */
@Composable
fun Kicker(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier = modifier, color = E.kicker, style = Typo.subheadlineBold)
}

/** A poster line: a small kicker, then one big Bricolage line with attitude. */
@Composable
fun Poster(line: String, modifier: Modifier = Modifier, kicker: String? = null, size: Float = 36f) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        if (kicker != null) Kicker(kicker)
        Text(line, style = display(size, -size * 0.03f), color = E.ink)
    }
}

@Composable
fun HotNumber(text: String, size: Int = 64, modifier: Modifier = Modifier, night: Boolean = false) {
    Text(text, modifier = modifier, style = display(size.toFloat(), -size / 32f).copy(brush = hot(night), lineHeight = size.sp))
}

/** A hairline between rows. */
@Composable
fun Hairline(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(1.dp).background(E.line))
}

/** A section title in Ember: Bricolage 24, with an optional count beside it. */
@Composable
fun EmberTitle(title: String, modifier: Modifier = Modifier, count: String? = null) {
    Row(modifier, verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = display(24f, -0.7f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
        if (count != null) Text(count, style = Typo.subheadline, color = E.ink2, modifier = Modifier.padding(bottom = 2.dp))
    }
}

/** A full-width row: an ember icon tile, a title and a line under it, then a chevron (or whatever's passed). */
@Composable
fun EmberRowLabel(icon: ImageVector, title: String, modifier: Modifier = Modifier, subtitle: String? = null, trailing: (@Composable () -> Unit)? = null) {
    Row(modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(Modifier.size(38.dp).emberFill(RoundedCornerShape(11.dp), glow = false), contentAlignment = Alignment.Center) {
            Icon(icon, null, tint = Color.White, modifier = Modifier.size(18.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Typo.headline, color = E.ink)
            if (!subtitle.isNullOrEmpty()) Text(subtitle, style = Typo.subheadline, color = E.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        if (trailing != null) trailing() else Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(20.dp))
    }
}

/** Rows with a hairline between each, starting under the text, not the icon. */
@Composable
fun EmberRowGroup(rows: List<@Composable () -> Unit>, modifier: Modifier = Modifier) {
    Column(modifier) {
        rows.forEachIndexed { i, r ->
            r()
            if (i < rows.lastIndex) Box(Modifier.padding(start = 52.dp).fillMaxWidth().height(1.dp).background(E.line))
        }
    }
}

// ---------- Verdicts ----------

val Verdict.icon: ImageVector
    get() = when (this) {
        Verdict.Never -> Icons.Filled.Close
        Verdict.Meh -> Icons.Filled.Remove
        Verdict.Solid -> Icons.Filled.ThumbUp
        Verdict.GoBack -> Icons.AutoMirrored.Filled.Undo
        Verdict.Obsessed -> Icons.Filled.Favorite
    }

/** The verdict's word colour on char, hotter the better. */
val Verdict.emberText: Color
    @Composable get() = when (this) {
        Verdict.Never -> E.ink3
        Verdict.Meh -> if (E.dark) Color(0xFFA89892) else Color(0xFF7A6A62)
        Verdict.Solid -> if (E.dark) Color(0xFFFFC46B) else Color(0xFF9A5B0E)
        Verdict.GoBack -> if (E.dark) Color(0xFFFF9A6E) else Color(0xFFC2412A)
        Verdict.Obsessed -> if (E.dark) Color(0xFFFF6A5A) else Color(0xFFA3172B)
    }

/** A verdict's badge: its symbol in a filled roundel of its colour. Inverted: a white roundel, the symbol in colour. */
@Composable
fun RatingMark(v: Verdict, size: Dp = 18.dp, inverted: Boolean = false, modifier: Modifier = Modifier) {
    Box(modifier.size(size).clip(CircleShape).background(if (inverted) Color.White else v.color), contentAlignment = Alignment.Center) {
        Icon(v.icon, null, tint = if (inverted) v.color else Color.White, modifier = Modifier.size(size * 0.5f))
    }
}

@Composable
fun VerdictMark(v: Verdict, size: Dp = 26.dp) = RatingMark(v, size)

@Composable
fun VerdictPill(v: Verdict) {
    Row(
        Modifier.clip(RoundedCornerShape(14.dp)).background(v.color.copy(alpha = if (E.dark) 0.28f else 0.14f)).padding(start = 4.dp, end = 10.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        RatingMark(v, 20.dp)
        Text(v.word, style = MaterialTheme.typography.labelMedium, color = E.ink)
    }
}

// ---------- Kinds of spot ----------

/** The kind's colour (Theme.restaurant / coffee / bar), per mode. */
val Experience.tint: Color
    @Composable get() = when (this) {
        Experience.Restaurant -> if (E.dark) Color(0xFFD42F38) else Color(0xFFC21E2B)
        Experience.Coffee -> if (E.dark) Color(0xFFF2A93B) else Color(0xFFE09A2A)
        Experience.Bar -> if (E.dark) Color(0xFFB6F03C) else Color(0xFF6FA80F)
    }

/** Map pins: lit from the top-left. */
val Experience.pinStops: List<Color>
    get() = when (this) {
        Experience.Restaurant -> listOf(Color(0xFFFFB199), Color(0xFFF0433A), Color(0xFFA3172B))
        Experience.Coffee -> listOf(Color(0xFFFFE2A8), Color(0xFFF2A93B), Color(0xFFB8761A))
        Experience.Bar -> listOf(Color(0xFFE6FFB4), Color(0xFFB6F03C), Color(0xFF6FA80F))
    }
val Experience.pinGlow: Color
    get() = when (this) { Experience.Restaurant -> Ember.glow; Experience.Coffee -> Color(0xFFF2A93B); Experience.Bar -> Color(0xFFB6F03C) }

val Experience.drawable: Int
    get() = when (this) { Experience.Restaurant -> R.drawable.exp_restaurant; Experience.Coffee -> R.drawable.exp_coffee; Experience.Bar -> R.drawable.exp_bar }

/** Kept for older screens: the kind's mark as an icon. */
val Experience.icon: ImageVector
    get() = when (this) {
        Experience.Restaurant -> androidx.compose.material.icons.Icons.Filled.Restaurant
        Experience.Coffee -> androidx.compose.material.icons.Icons.Filled.LocalCafe
        Experience.Bar -> androidx.compose.material.icons.Icons.Filled.LocalBar
    }

/** The category mark: a clean, filled icon (Phosphor, MIT licence) tinted. */
@Composable
fun KindIcon(e: Experience, color: Color, modifier: Modifier = Modifier) {
    Image(painterResource(e.drawable), null, modifier, colorFilter = ColorFilter.tint(color), contentScale = ContentScale.Fit)
}

/** A hero with no photo: the spot's colour, its icon large and quiet, and a soft light. */
@Composable
fun HeroArt(e: Experience, modifier: Modifier = Modifier) {
    val t = e.tint
    BoxWithConstraints(modifier.background(Brush.linearGradient(listOf(Color(0xFF2A231E), Color(0xFF1E1A16))))) {
        Box(Modifier.fillMaxSize().background(Brush.radialGradient(listOf(t.copy(alpha = 0.45f), Color.Transparent), center = Offset(Float.POSITIVE_INFINITY, 0f), radius = 380f * Ember.density)))
        val s = maxHeight * 0.62f
        KindIcon(e, t.copy(alpha = 0.55f), Modifier.size(s).offset(x = maxWidth * 0.76f - s / 2, y = maxHeight * 0.40f - s / 2))
    }
}

/**
 * A venue's picture: its photo (fetched once per phone and kept), else the kind's colour with its icon. `hero`
 * spots with no photo show the designed art instead.
 */
@Composable
fun PlaceThumb(place: PlaceDto, modifier: Modifier = Modifier, corner: Dp = 14.dp, hero: Boolean = false, big: Boolean = false) {
    val store = ChiliApp.store
    var url by remember(place.key) { mutableStateOf(store.cachedPhotoUrl(place.key)) }
    var settled by remember(place.key) { mutableStateOf(false) }
    LaunchedEffect(place.key) { if (url == null) url = store.photoUrl(place) }
    LaunchedEffect(place.key) { delay(1500); settled = true }
    val t = place.kind.tint
    BoxWithConstraints(modifier.clip(RoundedCornerShape(corner)), contentAlignment = Alignment.Center) {
        val pad = if (maxWidth > 120.dp || big) 40.dp else maxWidth * 0.28f
        if (url == null && hero) {
            HeroArt(place.kind, Modifier.fillMaxSize())
        } else {
            Box(Modifier.fillMaxSize().background(t.copy(alpha = if (settled) 0.24f else 0.10f)))
            KindIcon(place.kind, t.copy(alpha = if (settled) 0.9f else 0.5f), Modifier.fillMaxSize().padding(pad))
        }
        if (url != null) {
            AsyncImage(
                model = ImageRequest.Builder(LocalContext.current).data(url).diskCacheKey("place:" + place.key).memoryCacheKey("place:" + place.key).crossfade(true).build(),
                contentDescription = place.name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

/** Older screens' name for PlaceThumb. */
@Composable
fun SpotPhoto(place: PlaceDto, modifier: Modifier = Modifier, corner: Dp = 14.dp, iconSize: Dp = 26.dp) = PlaceThumb(place, modifier, corner)

// ---------- People ----------

/** Avatar colours: the brand's reds, greens and browns, never a random hue. */
private val avatarColours = listOf(0xFFC21E2B, 0xFF2F7D32, 0xFF7A4A2E, 0xFF7C9A2E, 0xFF8E1B22, 0xFF5E554D, 0xFF3F6B4A, 0xFFA8452F)

/** A friend's initial on a colour of their own (the same every launch). */
@Composable
fun Avatar(name: String, id: String, size: Dp = 40.dp, modifier: Modifier = Modifier) {
    val seed = (id.fold(7L) { a, c -> (a * 31 + c.code) and 0xFFFFFFL } % 1000) / 1000.0
    val bg = Color(avatarColours[minOf(avatarColours.size - 1, (seed * avatarColours.size).toInt())])
    Box(modifier.size(size).clip(CircleShape).background(bg), contentAlignment = Alignment.Center) {
        Text(name.take(1).uppercase(), color = Color.White, fontWeight = FontWeight.SemiBold, fontSize = (size.value * 0.4f).sp)
    }
}

// ---------- Older pieces still used by the screens not yet rebuilt ----------

@Composable
fun LineRow(title: String, modifier: Modifier = Modifier, subtitle: String? = null, value: String? = null, leading: (@Composable () -> Unit)? = null, titleColor: Color = E.ink, chevron: Boolean = true, onClick: (() -> Unit)? = null) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(horizontal = 20.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (leading != null) { leading(); Spacer(Modifier.width(14.dp)) }
            Column(Modifier.weight(1f)) {
                Text(title, style = Typo.body, color = titleColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (subtitle != null) Text(subtitle, style = Typo.subheadline, color = E.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            if (value != null) Text(value, style = Typo.subheadline, color = E.ink2)
            if (chevron && onClick != null) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3)
        }
        Hairline(Modifier.padding(start = 20.dp))
    }
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: (@Composable RowScope.() -> Unit)? = null) {
    Row(modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 28.dp, bottom = 10.dp), verticalAlignment = Alignment.Bottom) {
        Text(text, style = display(24f, -0.7f), color = E.ink, modifier = Modifier.weight(1f))
        trailing?.invoke(this)
    }
}

@Composable
fun Glass(modifier: Modifier = Modifier, corner: Dp = 22.dp, padding: PaddingValues = PaddingValues(16.dp), content: @Composable () -> Unit) {
    Box(modifier.glass(RoundedCornerShape(corner)).padding(padding)) { content() }
}

/** A titled block for sheets: a headline, then its content. */
@Composable
fun FormField(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(title, style = Typo.headline, color = E.ink)
        content()
    }
}

