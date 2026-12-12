package com.adityavaidya.chili.ui

import android.os.Build
import android.view.HapticFeedbackConstants
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.drag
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import kotlin.math.PI
import kotlin.math.roundToInt
import kotlin.math.sin

/** One line of text that shrinks (down to `minScale`) rather than wrap or cut off, like SwiftUI's minimumScaleFactor. */
@Composable
fun FitText(text: String, style: TextStyle, modifier: Modifier = Modifier, color: Color = Color.Unspecified, minScale: Float = 0.7f, maxLines: Int = 1) {
    val measurer = rememberTextMeasurer()
    BoxWithConstraints(modifier) {
        val w = constraints.maxWidth
        var scale = 1f
        if (w > 0 && w != Constraints.Infinity) {
            while (scale > minScale) {
                val r = measurer.measure(text, style.copy(fontSize = style.fontSize * scale, lineHeight = style.lineHeight * scale), maxLines = maxLines, softWrap = maxLines > 1, constraints = Constraints(maxWidth = w))
                if (!r.hasVisualOverflow && !r.didOverflowWidth) break
                scale -= 0.04f
            }
        }
        Text(text, style = style.copy(fontSize = style.fontSize * scale, lineHeight = style.lineHeight * scale), color = color, maxLines = maxLines, softWrap = maxLines > 1)
    }
}

/** A tick under the thumb, stronger at every level; a solid thump at Obsessed. */
fun android.view.View.thump(v: Verdict) {
    val c = when {
        v == Verdict.Obsessed && Build.VERSION.SDK_INT >= 30 -> HapticFeedbackConstants.CONFIRM
        v == Verdict.Obsessed -> HapticFeedbackConstants.LONG_PRESS
        v.value >= 3 -> HapticFeedbackConstants.VIRTUAL_KEY
        else -> HapticFeedbackConstants.CLOCK_TICK
    }
    performHapticFeedback(c)
}

/**
 * The rating card fills with the verdict's colour; the word is the hero. Drag anywhere on the card. Snaps to five
 * steps with a tick each.
 */
@Composable
fun RatingSlider(rating: Verdict, onChange: (Verdict) -> Unit, modifier: Modifier = Modifier) {
    val view = LocalView.current
    val density = LocalDensity.current
    var dragX by remember { mutableStateOf<Float?>(null) }
    var pulse by remember { mutableIntStateOf(0) }
    val current by rememberUpdatedState(rating)
    val change by rememberUpdatedState(onChange)
    val colour = rating.color
    BoxWithConstraints(
        modifier.fillMaxWidth().height(250.dp)
            .clip(RoundedCornerShape(30.dp))
            .background(Brush.linearGradient(listOf(colour, colour.copy(alpha = 0.82f))))
    ) {
        val thumbPx = with(density) { 30.dp.toPx() }
        val pad = with(density) { 20.dp.toPx() }
        val w = constraints.maxWidth - pad * 2
        val step = (w - thumbPx) / 4
        val x = dragX ?: ((rating.value - 1) * step)
        HeatShimmer(rating.value - 1, Modifier.fillMaxSize())
        Column(
            Modifier.fillMaxSize()
                .pointerInput(step) {
                    fun at(px: Float) {
                        val nx = (px - pad - thumbPx / 2).coerceIn(0f, w - thumbPx)
                        dragX = nx
                        val r = Verdict.of((nx / step).roundToInt() + 1)
                        if (r != current) { change(r); pulse++; view.thump(r) }
                    }
                    awaitEachGesture {
                        val down = awaitFirstDown()
                        at(down.position.x)
                        drag(down.id) { c -> at(c.position.x); c.consume() }
                        dragX = null
                    }
                }
                .padding(20.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                val lv = rating.value - 1
                val jump by animateFloatAsState(if (rating == Verdict.Obsessed && pulse % 2 == 1) -7f else 0f, spring(dampingRatio = 0.4f), label = "jump")
                Image(
                    painterResource(R.drawable.chili_glyph), null,
                    Modifier.height(18.dp).offset(y = jump.dp).scale(0.9f + 0.05f * lv),
                    colorFilter = ColorFilter.tint(Color.White.copy(alpha = 0.55f + 0.11f * lv)),
                )
                Text("So, how was it?", style = Typo.sys(15f, FontWeight.Medium), color = Color.White.copy(alpha = 0.8f), modifier = Modifier.weight(1f))
                Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                    for (i in 1..4) {
                        val on = rating.value > i
                        val s by animateFloatAsState(if (rating.value == i + 1) 1.15f else 1f, spring(dampingRatio = 0.5f), label = "flame")
                        Icon(Icons.Filled.LocalFireDepartment, null, tint = Color.White, modifier = Modifier.size(15.dp).scale(s).alpha(if (on) 1f else 0.28f))
                    }
                }
            }
            Spacer(Modifier.weight(1f).heightIn(min = 12.dp))
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                AnimatedContent(rating, transitionSpec = { fadeIn(tween(200)) togetherWith fadeOut(tween(150)) }, label = "mark") { r -> RatingMark(r, 40.dp, inverted = true) }
                AnimatedContent(
                    rating,
                    transitionSpec = { (slideInVertically { it } + fadeIn()) togetherWith (slideOutVertically { -it } + fadeOut()) },
                    label = "word",
                ) { r -> FitText(r.word, display(48f), color = Color.White, minScale = 0.7f) }
            }
            AnimatedContent(rating, transitionSpec = { fadeIn() togetherWith fadeOut() }, label = "line") { r ->
                Text(r.line, style = Typo.sys(17f), color = Color.White.copy(alpha = 0.85f))
            }
            Spacer(Modifier.weight(1f).heightIn(min = 18.dp))
            val thumbScale by animateFloatAsState(if (dragX == null) 1f else 1.25f, spring(dampingRatio = 0.6f), label = "thumb")
            val shown by animateFloatAsState(x, if (dragX == null) spring(dampingRatio = 0.7f, stiffness = Spring.StiffnessMedium) else spring(stiffness = Spring.StiffnessHigh), label = "x")
            Box(Modifier.fillMaxWidth().height(30.dp), contentAlignment = Alignment.CenterStart) {
                Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.28f)))
                Box(Modifier.width(with(density) { (shown + thumbPx / 2).toDp() }).height(6.dp).clip(CircleShape).background(Color.White))
                for (i in 0..4) Box(Modifier.offset(x = with(density) { (i * step + thumbPx / 2).toDp() } - 3.dp).size(6.dp).clip(CircleShape).background(Color.White))
                Box(
                    Modifier.offset(x = with(density) { shown.toDp() }).scale(thumbScale)
                        .shadow(6.dp, CircleShape, ambientColor = Color.Black.copy(alpha = 0.2f), spotColor = Color.Black.copy(alpha = 0.2f))
                        .size(30.dp).clip(CircleShape).background(Color.White)
                )
            }
            Row(Modifier.fillMaxWidth().padding(top = 8.dp)) {
                Text("Never again", style = Typo.sys(13f, FontWeight.Medium), color = Color.White.copy(alpha = 0.75f), modifier = Modifier.weight(1f))
                Text("Obsessed", style = Typo.sys(13f, FontWeight.Medium), color = Color.White.copy(alpha = 0.75f))
            }
        }
    }
}

/** Heat rising off the card: soft warm plumes drifting up and wavering, more and brighter as the rating climbs. */
@Composable
fun HeatShimmer(level: Int, modifier: Modifier = Modifier) {
    if (level <= 0) return
    var t by remember { mutableLongStateOf(0L) }
    LaunchedEffect(Unit) { while (true) withFrameNanos { t = it } }
    Canvas(modifier.blur(18.dp)) {
        val time = t / 1_000_000_000.0
        val plumes = 2 + level * 2
        val lv = level.toDouble()
        for (i in 0 until plumes) {
            val seed = i * 1.618
            val speed = 0.10 + 0.03 * lv + 0.02 * sin(seed)
            val phase = ((time * speed + seed) % 1.0)
            val across = (seed * 0.37) % 1.0
            val sway = sin(time * 1.7 + seed * 3) * 10 * density
            val x = size.width * (0.08 + 0.84 * across) + sway + sin(time * 3.1) * level * 0.6 * density
            val y = size.height * (1.1 - phase * 1.3)
            val w = (60 + 26 * lv) * density
            val h = w * 1.6
            val fade = sin(phase * PI)
            drawOval(Color(1f, 0.62f, 0.3f, (0.05 * lv * fade).toFloat().coerceIn(0f, 1f)), Offset((x - w / 2).toFloat(), (y - h / 2).toFloat()), Size(w.toFloat(), h.toFloat()))
        }
    }
}

/** Better or worse: a few taps binary-search the spot into your own ranking. `rank` is 0-based, null until placed. */
@Composable
fun RankCompare(place: PlaceDto, rank: Int?, onRank: (Int?) -> Unit) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val rivals = remember(visits, place.key, place.experience) { store.ranked(place.kind).filterNot { Outlet.same(it, place) } }
    key(place.experience) {
        var lo by remember { mutableIntStateOf(0) }
        var hi by remember { mutableStateOf<Int?>(null) }
        val kinds = place.kind.plural.lowercase()
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            when {
                rank != null -> {
                    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("#${rank + 1}", style = display(44f), color = E.primaryText)
                        Text(if (rivals.isEmpty()) "your first ${place.kind.single.lowercase()}" else "of your ${rivals.size + 1} $kinds", style = Typo.body, color = E.ink2, modifier = Modifier.padding(bottom = 8.dp))
                    }
                    if (rivals.isNotEmpty()) TextLink("Redo the ranking", chevron = false, color = E.primaryText) { onRank(null); lo = 0; hi = null }
                }
                rivals.isEmpty() -> {
                    Text("Your first ${place.kind.single.lowercase()}. Straight in at #1.", style = display(22f), color = E.ink)
                    LaunchedEffect(place.key) { onRank(0) }
                }
                else -> {
                    val h = hi ?: rivals.size
                    val rival = rivals[minOf((lo + h) / 2, rivals.size - 1)]
                    Text("Better or worse than ${rival.name}?", style = display(22f), color = E.ink)
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        fun answer(better: Boolean) {
                            val mid = (lo + h) / 2
                            if (better) hi = mid else { lo = mid + 1; hi = h }
                            if (lo >= (hi ?: rivals.size)) onRank(lo)
                        }
                        CompareButton("Better", Modifier.weight(1f)) { answer(true) }
                        CompareButton("Worse", Modifier.weight(1f)) { answer(false) }
                    }
                    Text("A few taps and it's ranked against everything you've rated.", style = Typo.footnote, color = E.ink2)
                }
            }
        }
    }
}

@Composable
fun CompareButton(title: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    Box(
        modifier.heightIn(min = 64.dp).press(onClick).emberSurface(RoundedCornerShape(18.dp)),
        contentAlignment = Alignment.Center,
    ) { Text(title, style = display(22f), color = E.ink) }
}
