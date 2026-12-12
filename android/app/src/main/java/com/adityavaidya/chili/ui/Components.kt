package com.adityavaidya.chili.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LocalBar
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.Restaurant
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict

/** Shrinks a touch while held, like the iPhone app's buttons. */
@Composable
fun Modifier.press(onClick: () -> Unit, enabled: Boolean = true, haptic: Boolean = true): Modifier {
    val src = remember { MutableInteractionSource() }
    val pressed by src.collectIsPressedAsState()
    val s by animateFloatAsState(if (pressed) 0.96f else 1f, label = "press")
    val h = LocalHapticFeedback.current
    return this.scale(s).clickable(src, null, enabled) {
        if (haptic) h.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        onClick()
    }
}

/** The one ember call to action. */
@Composable
fun EmberButton(text: String, modifier: Modifier = Modifier, enabled: Boolean = true, busy: Boolean = false, icon: ImageVector? = null, onClick: () -> Unit) {
    Box(
        modifier
            .height(54.dp)
            .shadow(if (enabled) 14.dp else 0.dp, RoundedCornerShape(27.dp), ambientColor = Ember.ember, spotColor = Ember.ember)
            .clip(RoundedCornerShape(27.dp))
            .background(if (enabled) Ember.fill else Brush.linearGradient(listOf(E.wash, E.wash)))
            .press(onClick, enabled && !busy)
            .padding(horizontal = 22.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (busy) CircularProgressIndicator(Modifier.size(22.dp), color = Color.White, strokeWidth = 2.5.dp)
        else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (icon != null) Icon(icon, null, tint = Color.White, modifier = Modifier.size(20.dp))
            Text(text, color = if (enabled) Color.White else E.ink3, style = MaterialTheme.typography.labelLarge.copy(fontSize = 17.sp))
        }
    }
}

/** Glass: floats over the map and photos. */
@Composable
fun GlassButton(text: String, modifier: Modifier = Modifier, icon: ImageVector? = null, onClick: () -> Unit) {
    Row(
        modifier
            .height(48.dp)
            .clip(RoundedCornerShape(24.dp))
            .background(E.glass)
            .border(1.dp, E.glassLine, RoundedCornerShape(24.dp))
            .press(onClick)
            .padding(horizontal = 18.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
    ) {
        if (icon != null) Icon(icon, null, tint = E.ink, modifier = Modifier.size(19.dp))
        Text(text, style = MaterialTheme.typography.labelLarge, color = E.ink)
    }
}

/** A round glass or ink action (back, share, more). */
@Composable
fun RoundAction(icon: ImageVector, desc: String, modifier: Modifier = Modifier, size: Dp = 44.dp, filled: Boolean = false, onClick: () -> Unit) {
    Box(
        modifier
            .size(size)
            .clip(CircleShape)
            .background(if (filled) Ember.fill else Brush.linearGradient(listOf(E.glass, E.glass)))
            .border(1.dp, E.glassLine, CircleShape)
            .press(onClick),
        contentAlignment = Alignment.Center,
    ) { Icon(icon, desc, tint = if (filled) Color.White else E.ink, modifier = Modifier.size(size * 0.45f)) }
}

@Composable
fun Chip(text: String, selected: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier
            .clip(RoundedCornerShape(18.dp))
            .background(if (selected) E.selectedFill else E.wash)
            .border(1.dp, if (selected) Color.Transparent else E.line, RoundedCornerShape(18.dp))
            .press(onClick)
            .padding(horizontal = 14.dp, vertical = 9.dp),
    ) { Text(text, style = MaterialTheme.typography.labelMedium, color = if (selected) E.selectedText else E.ink) }
}

/** Small spaced-out kicker over a section. Sentence case, never thin all-caps. */
@Composable
fun Kicker(text: String, modifier: Modifier = Modifier) {
    Text(text, modifier = modifier, color = E.kicker, style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold))
}

@Composable
fun HotNumber(text: String, size: Int = 64, modifier: Modifier = Modifier, night: Boolean = false) {
    val brush = if (night) Ember.hotNight else Ember.hot(E.dark)
    Text(text, modifier = modifier, style = TextStyle(brush = brush, fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = size.sp, lineHeight = size.sp, letterSpacing = (-size / 40f).sp))
}

val Verdict.icon: ImageVector
    get() = when (this) {
        Verdict.Never -> Icons.Filled.Close
        Verdict.Meh -> Icons.Filled.Remove
        Verdict.Solid -> Icons.Filled.ThumbUp
        Verdict.GoBack -> Icons.Filled.Replay
        Verdict.Obsessed -> Icons.Filled.Favorite
    }

val Experience.icon: ImageVector
    get() = when (this) {
        Experience.Restaurant -> Icons.Filled.Restaurant
        Experience.Coffee -> Icons.Filled.LocalCafe
        Experience.Bar -> Icons.Filled.LocalBar
    }

/** The verdict's badge: its symbol in a filled roundel of its colour. */
@Composable
fun VerdictMark(v: Verdict, size: Dp = 26.dp) {
    Box(Modifier.size(size).clip(CircleShape).background(v.color), contentAlignment = Alignment.Center) {
        Icon(v.icon, v.word, tint = Color.White, modifier = Modifier.size(size * 0.52f))
    }
}

@Composable
fun VerdictPill(v: Verdict) {
    Row(
        Modifier.clip(RoundedCornerShape(14.dp)).background(v.color.copy(alpha = if (E.dark) 0.28f else 0.14f)).padding(start = 4.dp, end = 10.dp, top = 4.dp, bottom = 4.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        VerdictMark(v, 20.dp)
        Text(v.word, style = MaterialTheme.typography.labelMedium, color = E.ink)
    }
}

/** A venue's cover photo, fetched once per phone and kept. Falls back to the kind's icon on a warm tile. */
@Composable
fun SpotPhoto(place: PlaceDto, modifier: Modifier = Modifier, corner: Dp = 14.dp, iconSize: Dp = 26.dp) {
    val store = ChiliApp.store
    var url by remember(place.key) { mutableStateOf(store.cachedPhotoUrl(place.key)) }
    LaunchedEffect(place.key) { if (url == null) url = store.photoUrl(place) }
    Box(modifier.clip(RoundedCornerShape(corner)).background(Brush.linearGradient(listOf(place.kind.color.copy(alpha = 0.55f), Ember.wine.copy(alpha = 0.85f)))), contentAlignment = Alignment.Center) {
        Icon(place.kind.icon, null, tint = Color.White.copy(alpha = 0.85f), modifier = Modifier.size(iconSize))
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

/** A friend's initial on a colour of their own (same every launch). */
@Composable
fun Avatar(name: String, id: String, size: Dp = 40.dp, modifier: Modifier = Modifier) {
    val hue = (id.fold(7L) { a, c -> (a * 31 + c.code) % 1_000_000L } % 1000) / 1000f
    val bg = Color.hsv(hue * 360f * 0.15f + 0f + (hue * 40f), 0.55f, 0.72f)
    Box(modifier.size(size).clip(CircleShape).background(Brush.linearGradient(listOf(bg, Ember.wine))), contentAlignment = Alignment.Center) {
        Text(name.take(1).uppercase(), color = Color.White, fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = (size.value * 0.42f).sp)
    }
}

/** A hairline row with a chevron, for lists and settings (no big white boxes). */
@Composable
fun LineRow(title: String, modifier: Modifier = Modifier, subtitle: String? = null, value: String? = null, leading: (@Composable () -> Unit)? = null, titleColor: Color = E.ink, chevron: Boolean = true, onClick: (() -> Unit)? = null) {
    Column(modifier.fillMaxWidth()) {
        Row(
            Modifier.fillMaxWidth().then(if (onClick != null) Modifier.clickable(onClick = onClick) else Modifier).padding(horizontal = 20.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (leading != null) { leading(); Spacer(Modifier.width(14.dp)) }
            Column(Modifier.weight(1f)) {
                Text(title, style = MaterialTheme.typography.bodyLarge, color = titleColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (subtitle != null) Text(subtitle, style = MaterialTheme.typography.bodyMedium, color = E.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
            if (value != null) Text(value, style = MaterialTheme.typography.bodyMedium, color = E.ink2)
            if (chevron && onClick != null) Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3)
        }
        Hairline(Modifier.padding(start = 20.dp))
    }
}

@Composable
fun Hairline(modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().height(0.6.dp).background(E.line))
}

@Composable
fun SectionTitle(text: String, modifier: Modifier = Modifier, trailing: (@Composable RowScope.() -> Unit)? = null) {
    Row(modifier.fillMaxWidth().padding(start = 20.dp, end = 20.dp, top = 28.dp, bottom = 10.dp), verticalAlignment = Alignment.Bottom) {
        Text(text, style = MaterialTheme.typography.titleLarge, color = E.ink, modifier = Modifier.weight(1f))
        trailing?.invoke(this)
    }
}

@Composable
fun Glass(modifier: Modifier = Modifier, corner: Dp = 22.dp, padding: PaddingValues = PaddingValues(16.dp), content: @Composable () -> Unit) {
    Box(modifier.clip(RoundedCornerShape(corner)).background(E.glass).border(1.dp, E.glassLine, RoundedCornerShape(corner)).padding(padding)) { content() }
}
