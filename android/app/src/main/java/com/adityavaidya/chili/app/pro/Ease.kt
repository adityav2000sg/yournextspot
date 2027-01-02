package com.adityavaidya.chili.app.pro

import androidx.compose.foundation.layout.BoxScope
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.Dp
import com.adityavaidya.chili.kit.FullCover
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.LocalReduceMotion
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.pow

/** Where something is on its way from a to b, in seconds (Ease in NewsFilm.swift). */
object Ease {
    fun part(t: Double, a: Double, b: Double) = ((t - a) / (b - a)).coerceIn(0.0, 1.0)
    fun out(t: Double, a: Double, b: Double) = 1 - (1 - part(t, a, b)).pow(4)
    fun inOut(t: Double, a: Double, b: Double): Double { val p = part(t, a, b); return if (p < 0.5) 8 * p.pow(4) else 1 - (-2 * p + 2).pow(4) / 2 }
    fun soft(t: Double, a: Double, b: Double): Double { val p = part(t, a, b); return p * p * (3 - 2 * p) }
    /** Springs past and settles. */
    fun pop(t: Double, a: Double, d: Double): Double { val p = part(t, a, a + d); return if (p <= 0) 0.0 else if (p >= 1) 1.0 else 1 - exp(-6.5 * p) * cos(p * 7) }
    fun mix(a: Double, b: Double, p: Double) = a + (b - a) * p
    fun rect(a: Rect, b: Rect, p: Double): Rect { val q = p.toFloat(); return Rect(a.left + (b.left - a.left) * q, a.top + (b.top - a.top) * q, a.right + (b.right - a.right) * q, a.bottom + (b.bottom - a.bottom) * q) }
}

/** Reduce Motion, or a screen reader is reading: nothing moves by itself, and it waits for the tap. */
@Composable
fun standsStill(): Boolean {
    val c = LocalContext.current
    val spoken = androidx.compose.runtime.remember { c.getSystemService(android.view.accessibility.AccessibilityManager::class.java)?.isTouchExplorationEnabled == true }
    return LocalReduceMotion.current || spoken
}

/** A cover that's dark whatever the phone is set to (`sameInBothModes` and `.preferredColorScheme(.dark)`). */
@Composable
fun DarkCover(show: Boolean, onDismiss: () -> Unit, content: @Composable BoxScope.() -> Unit) =
    CompositionLocalProvider(LocalDark provides true) { FullCover(show, onDismiss, content = content) }

/** Seconds since it came up, one step a frame; a stall is waited out. Stops at `until`, so nothing goes on redrawing. */
@Composable
fun rememberSeconds(still: Boolean, until: Double = Double.MAX_VALUE, key: Any? = null): State<Double> = produceState(if (still) 99.0 else 0.0, still, key) {
    if (still) { value = 99.0; return@produceState }
    value = 0.0; var last = 0L
    while (value < until) withFrameNanos { n -> if (last != 0L) value += minOf(0.05, (n - last) / 1e9); last = n }
    value = 99.0
}
