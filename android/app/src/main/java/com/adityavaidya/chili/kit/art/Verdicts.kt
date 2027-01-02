package com.adityavaidya.chili.kit.art

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.FitText
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import kotlin.math.abs
import kotlin.math.roundToInt

/** A kind's mark: one solid shape (Artwork.swift). */
@Composable
fun ExperienceIcon(experience: Experience, color: Color, modifier: Modifier = Modifier) {
    Icon(sf(experience.icon), contentDescription = null, tint = color, modifier = modifier)
}

/** A verdict's badge: its symbol in a filled roundel of its colour. The same mark everywhere a verdict shows. */
@Composable
fun RatingMark(rating: Rating, size: Dp = 18.dp, inverted: Boolean = false, modifier: Modifier = Modifier) {
    Box(modifier.size(size).background(if (inverted) Color.White else rating.color, CircleShape), contentAlignment = Alignment.Center) {
        Icon(sf(rating.symbol), contentDescription = null, tint = if (inverted) rating.markInk else rating.on, modifier = Modifier.size(size * 0.5f))
    }
}

/** A rating shown as its badge and its word. No numbers, no emoji. */
@Composable
fun ScoreBadge(rating: Rating, large: Boolean = false, color: Color = Ember.ink) {
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.semantics(mergeDescendants = true) {}) {
        RatingMark(rating, if (large) 24.dp else 18.dp)
        Text(rating.word, style = scaled(if (large) 17f else 15f, if (large) FontWeight.SemiBold else FontWeight.Medium, cap = 1.6f), color = color)
    }
}

/** Stronger at every level: a light tick at "Never again", a solid thump at "Obsessed". */
private fun thump(context: android.content.Context, r: Rating) {
    if (r == Rating.Obsessed) Haptics.play(context, Feel.Heavy, 1f)
    else Haptics.play(context, Feel.Rigid, (0.25f + 0.17f * (r.raw - 1)) / 0.4f)
}

/**
 * The rating card fills with the verdict's colour; the word is the hero (Brand.swift's RatingSlider). Drag sideways
 * anywhere on the card; up and down belongs to the page. Snaps to five steps with a tick each. Until you've said, it
 * only asks: nothing is picked for you.
 */
@Composable
fun RatingSlider(
    rating: Rating?,
    onChange: (Rating?) -> Unit,
    modifier: Modifier = Modifier,
    onTouch: (() -> Unit)? = null,
    onSettle: (() -> Unit)? = null,
    cornerRadius: Float = Corner.hero,
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val still = LocalReduceMotion.current
    val fontScale = density.fontScale
    val current by rememberUpdatedState(rating)
    val change by rememberUpdatedState(onChange)
    var drag by remember { mutableStateOf<Float?>(null) }
    var pulse by remember { mutableIntStateOf(0) }
    // No taller than its words need, so nothing looks missing before you've said. Bigger text needs the room.
    val height = if (fontScale >= 1.6f) 400.dp else if (fontScale <= 1f) 220.dp else 250.dp

    BoxWithConstraints(modifier.fillMaxWidth().height(height)
        .semantics {
            contentDescription = L("Verdict")
            stateDescription = rating?.let { "${it.word}. ${it.line}" } ?: L("Not picked yet")
        }) {
        val wPx = with(density) { maxWidth.toPx() } - with(density) { 40.dp.toPx() }
        val thumbPx = with(density) { 30.dp.toPx() }
        val stepPx = (wPx - thumbPx) / 4
        fun move(at: Float) {
            val nx = (at - with(density) { 35.dp.toPx() }).coerceIn(0f, wPx - thumbPx)
            drag = nx
            val r = Rating.of((nx / stepPx).roundToInt() + 1)
            if (r != current) { change(r); pulse++; thump(context, r) }
        }
        Box(Modifier.fillMaxSize().pointerInput(stepPx) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                val before = current
                var sideways = false
                var moved = 0f
                // A tap picks a spot; a sideways slide moves it. Scrolling past the card never changes a verdict.
                val pointer = down.id
                var up = false
                while (!up) {
                    val ev = awaitPointerEvent()
                    val ch = ev.changes.firstOrNull { it.id == pointer } ?: break
                    val d = ch.positionChange()
                    if (!sideways) {
                        moved += abs(d.x) + abs(d.y)
                        if (abs(d.x) > abs(d.y) && moved > viewConfiguration.touchSlop / 2) { sideways = true; onTouch?.invoke(); move(ch.position.x); ch.consume() }
                        else if (abs(d.y) > abs(d.x) && moved > viewConfiguration.touchSlop) return@awaitEachGesture
                    } else { move(ch.position.x); ch.consume() }
                    if (!ch.pressed) {
                        up = true
                        if (!sideways) { onTouch?.invoke(); move(ch.position.x) }
                    }
                }
                drag = null
                if (up) onSettle?.invoke() else change(before)
            }
        }) {
            val r = rating
            if (r == null) Asking(stepPx, thumbPx, cornerRadius) else Face(r, drag ?: (r.raw - 1) * stepPx, stepPx, thumbPx, drag != null, pulse, still, cornerRadius)
        }
    }
}

@Composable
private fun Asking(stepPx: Float, thumbPx: Float, cornerRadius: Float) {
    val density = LocalDensity.current
    val mark = 44.dp
    // Drawn in a little where there's room, so "Obsessed" keeps clear of the card's edge.
    val inset = if (with(density) { stepPx.toDp() } > 70.dp) 6.dp else 0.dp
    val between = with(density) { (stepPx + (thumbPx - mark.toPx()) / 4).toDp() } - inset / 2
    Column(Modifier.fillMaxSize().quiet(corner(cornerRadius)).padding(20.dp)) {
        FitText(L("So, how was it?"), TypoStep.Title.style, color = Ember.ink, minScale = 0.7f, maxLines = 2)
        Text(L("Tap one, or slide."), style = scaled(17f, cap = 1.8f), color = Ember.ink2, modifier = Modifier.padding(top = 4.dp))
        Spacer(Modifier.weight(1f).heightIn(min = 16.dp))
        Box(Modifier.fillMaxWidth().height(mark), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.padding(horizontal = 8.dp).fillMaxWidth().height(6.dp).background(Ember.ink.copy(alpha = 0.14f), CircleShape))
            Rating.entries.forEach { r -> RatingMark(r, mark, modifier = Modifier.offset(x = inset + between * (r.raw - 1))) }
        }
        if (density.fontScale > 1.18f) Row(Modifier.fillMaxWidth().padding(top = 8.dp)) {
            Text(L("Never again"), style = scaled(13f, FontWeight.Medium, 1.8f), color = Ember.ink2)
            Spacer(Modifier.weight(1f))
            Text(L("Obsessed"), style = scaled(13f, FontWeight.Medium, 1.8f), color = Ember.ink2)
        } else Box(Modifier.fillMaxWidth().padding(top = 8.dp)) {
            // Each one's name under it, in the middle: nobody should have to guess what an arrow means.
            Rating.entries.forEach { r ->
                Text(r.short, Modifier.offset(x = inset + between * (r.raw - 1) + (mark - between) / 2).width(between).wrapContentWidth(Alignment.CenterHorizontally, unbounded = true),
                    style = scaled(13f, FontWeight.Medium, 1.2f), color = Ember.ink2, maxLines = 1, softWrap = false)
            }
        }
    }
}

@Composable
private fun Face(rating: Rating, xPx: Float, stepPx: Float, thumbPx: Float, dragging: Boolean, pulse: Int, still: Boolean, cornerRadius: Float) {
    val density = LocalDensity.current
    val on = rating.on
    val x by animateFloatAsState(xPx, if (dragging) spring(stiffness = Spring.StiffnessHigh) else spring(dampingRatio = 0.7f, stiffness = 320f), label = "x")
    val grow by animateFloatAsState(if (dragging) 1.25f else 1f, label = "grow")
    val bg by androidx.compose.animation.animateColorAsState(rating.color, tween(350), label = "bg")
    val hop = remember { Animatable(1f) }
    LaunchedEffect(pulse) { if (pulse > 0) { hop.animateTo(1.06f, tween(100)); hop.animateTo(1f, spring(dampingRatio = 0.5f, stiffness = 400f)) } }
    Column(Modifier.fillMaxSize().background(bg, corner(cornerRadius)).padding(20.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            ChiliWarmth(rating, if (rating == Rating.Obsessed) pulse else 0, still)
            Text(L("So, how was it?"), style = scaled(15f, FontWeight.Medium, 1.8f), color = on.copy(alpha = 0.8f), maxLines = 1, modifier = Modifier.weight(1f))
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                for (i in 1 until 5) {
                    val s by animateFloatAsState(if (rating.raw == i + 1) 1.15f else 1f, spring(dampingRatio = 0.5f), label = "flame")
                    Icon(sf("flame.fill"), null, tint = on.copy(alpha = if (rating.raw > i) 1f else 0.28f), modifier = Modifier.size(15.dp).scale(s))
                }
            }
        }
        Spacer(Modifier.weight(1f).heightIn(min = 12.dp))
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            RatingMark(rating, 40.dp, inverted = true)
            AnimatedContent(rating, transitionSpec = {
                (slideInVertically(tween(350)) { it } + fadeIn(tween(350))) togetherWith (slideOutVertically(tween(350)) { -it } + fadeOut(tween(350)))
            }, label = "word") { r ->
                FitText(r.word, TypoStep.Hero.style, color = on, minScale = 0.35f,
                    modifier = Modifier.graphicsLayer { scaleX = hop.value; scaleY = hop.value; transformOrigin = androidx.compose.ui.graphics.TransformOrigin(0f, 0.5f) })
            }
        }
        FitText(rating.line, scaled(17f, cap = 1.8f), color = on.copy(alpha = 0.85f), minScale = 0.77f, maxLines = if (density.fontScale >= 1.6f) 2 else 1)
        Spacer(Modifier.weight(1f).heightIn(min = 16.dp))
        val thumb = with(density) { thumbPx.toDp() }
        Box(Modifier.fillMaxWidth().height(thumb), contentAlignment = Alignment.CenterStart) {
            Box(Modifier.fillMaxWidth().height(6.dp).background(on.copy(alpha = 0.28f), CircleShape))
            Box(Modifier.width(with(density) { (x + thumbPx / 2).toDp() }).height(6.dp).background(on, CircleShape))
            for (i in 0 until 5) Box(Modifier.offset(x = with(density) { (i * stepPx + thumbPx / 2).toDp() } - 3.dp).size(6.dp).background(on, CircleShape))
            Box(Modifier.offset(x = with(density) { x.toDp() }).size(thumb).scale(grow)
                .iosShadow(Ember.shadow.copy(alpha = 0.2f), 6.dp, 2.dp, shape = CircleShape).background(on, CircleShape))
        }
        Row(Modifier.fillMaxWidth().padding(top = 8.dp)) {
            Text(L("Never again"), style = scaled(13f, FontWeight.Medium, 1.8f), color = on.copy(alpha = 0.75f))
            Spacer(Modifier.weight(1f))
            Text(L("Obsessed"), style = scaled(13f, FontWeight.Medium, 1.8f), color = on.copy(alpha = 0.75f))
        }
    }
}

/** The chili mark on the rating card: brighter and warmer as the verdict climbs, a small jump at "Obsessed". */
@Composable
fun ChiliWarmth(rating: Rating, jump: Int, still: Boolean) {
    val lv = (rating.raw - 1).toFloat()
    val y = remember { Animatable(0f) }
    LaunchedEffect(jump) { if (jump > 0 && !still) { y.animateTo(-7f, tween(140)); y.animateTo(0f, spring(dampingRatio = 0.5f, stiffness = 400f)) } }
    val sc by animateFloatAsState(0.9f + 0.05f * lv, spring(), label = "warm")
    Image(painterResource(R.drawable.ios_chili_glyph), null, colorFilter = ColorFilter.tint(rating.on.copy(alpha = 0.55f + 0.11f * lv)),
        modifier = Modifier.height(18.dp).width(18.dp).offset(y = y.value.dp).scale(sc))
}
