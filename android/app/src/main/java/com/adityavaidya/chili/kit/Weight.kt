package com.adityavaidya.chili.kit

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import androidx.compose.animation.core.AnimationSpec
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.ColorMatrix
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.platform.LocalContext
import kotlin.math.PI
import kotlin.math.pow

/**
 * How the app feels under the thumb (Weight.swift). SwiftUI's springs are written as (response, damping fraction); Compose
 * wants (damping ratio, stiffness). With mass 1 the two are the same spring when stiffness = (2π / response)².
 */
object Weight {
    fun <T> swiftSpring(response: Float, damping: Float): FiniteAnimationSpec<T> =
        spring(dampingRatio = damping, stiffness = (2 * PI / response).pow(2).toFloat())
    /** `.spring(duration:bounce:)`: duration is the response, and bounce is 1 minus the damping. */
    fun <T> bounce(duration: Float, bounce: Float): FiniteAnimationSpec<T> = swiftSpring(duration, 1 - bounce)

    /** The release, and cards coming and going: heavy and settled, never bouncy. */
    fun <T> settle(): FiniteAnimationSpec<T> = swiftSpring(0.45f, 0.82f)
    /** Going down: quick and firm. */
    fun <T> give(): FiniteAnimationSpec<T> = swiftSpring(0.2f, 0.9f)
    /** Things appearing, disappearing and changing colour in place: `.easeOut(duration: 0.22)`. */
    fun <T> fade(): FiniteAnimationSpec<T> = tween(220, easing = EaseOutSwift)
    const val pressScale = 0.97f
    const val pressDarken = -0.05f

    /** SwiftUI's curves, as cubic Béziers. */
    val EaseOutSwift = CubicBezierEasing(0f, 0f, 0.58f, 1f)
    val EaseInSwift = CubicBezierEasing(0.42f, 0f, 1f, 1f)
    val EaseInOutSwift = CubicBezierEasing(0.42f, 0f, 0.58f, 1f)
    fun <T> easeOut(seconds: Float): AnimationSpec<T> = tween((seconds * 1000).toInt(), easing = EaseOutSwift)
    fun <T> easeIn(seconds: Float): AnimationSpec<T> = tween((seconds * 1000).toInt(), easing = EaseInSwift)
    fun <T> easeInOut(seconds: Float): AnimationSpec<T> = tween((seconds * 1000).toInt(), easing = EaseInOutSwift)
}

/** Reduce Motion: Android's "Remove animations" (animator duration scale 0). Things stand still, the haptics stay. */
val LocalReduceMotion = staticCompositionLocalOf { false }
fun reduceMotion(context: Context): Boolean =
    Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f

/** The tap felt as something goes down, by how much it matters (PressFeel and the iPhone's impact weights). */
enum class Feel { Primary, Firm, Secondary, Row, Light, Medium, Heavy, Soft, Rigid, Selection, Success, Warning, Error }

object Haptics {
    private fun vibrator(context: Context): Vibrator? =
        if (Build.VERSION.SDK_INT >= 31) (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
        else @Suppress("DEPRECATION") (context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)

    private fun composed(context: Context, vararg parts: Triple<Int, Float, Int>, fallback: Int) {
        val v = vibrator(context) ?: return
        if (!v.hasVibrator()) return
        if (Build.VERSION.SDK_INT >= 30 && parts.all { v.areAllPrimitivesSupported(it.first) }) {
            val c = VibrationEffect.startComposition()
            parts.forEach { (p, scale, delay) -> c.addPrimitive(p, scale.coerceIn(0f, 1f), delay) }
            v.vibrate(c.compose())
        } else if (Build.VERSION.SDK_INT >= 29) {
            v.vibrate(VibrationEffect.createPredefined(fallback))
        } else {
            @Suppress("DEPRECATION") v.vibrate(20)
        }
    }

    private val CLICK get() = if (Build.VERSION.SDK_INT >= 30) VibrationEffect.Composition.PRIMITIVE_CLICK else 0
    private val THUD get() = if (Build.VERSION.SDK_INT >= 31) VibrationEffect.Composition.PRIMITIVE_THUD else CLICK
    private val TICK get() = if (Build.VERSION.SDK_INT >= 30) VibrationEffect.Composition.PRIMITIVE_TICK else 0
    private val LOW_TICK get() = if (Build.VERSION.SDK_INT >= 31) VibrationEffect.Composition.PRIMITIVE_LOW_TICK else TICK
    private val RISE get() = if (Build.VERSION.SDK_INT >= 30) VibrationEffect.Composition.PRIMITIVE_QUICK_RISE else 0
    private val SLOW_RISE get() = if (Build.VERSION.SDK_INT >= 30) VibrationEffect.Composition.PRIMITIVE_SLOW_RISE else 0
    private const val P_CLICK = 0
    private const val P_TICK = 2
    private const val P_HEAVY = 5

    /** One tap, the closest Android has to the iPhone's impact of that weight and intensity. */
    fun play(context: Context, feel: Feel, intensity: Float = 1f) {
        when (feel) {
            Feel.Primary -> composed(context, Triple(CLICK, 0.8f * intensity, 0), fallback = P_HEAVY)
            Feel.Firm -> composed(context, Triple(CLICK, 0.7f * intensity, 0), fallback = P_CLICK)
            Feel.Secondary, Feel.Light -> composed(context, Triple(TICK, 0.8f * intensity, 0), fallback = P_TICK)
            Feel.Row, Feel.Soft -> composed(context, Triple(LOW_TICK, 0.6f * intensity, 0), fallback = P_TICK)
            Feel.Medium -> composed(context, Triple(CLICK, 0.6f * intensity, 0), fallback = P_CLICK)
            Feel.Heavy -> composed(context, Triple(THUD, intensity, 0), fallback = P_HEAVY)
            Feel.Rigid -> composed(context, Triple(CLICK, 0.4f * intensity, 0), fallback = P_TICK)
            Feel.Selection -> composed(context, Triple(TICK, 0.5f, 0), fallback = P_TICK)
            Feel.Success -> composed(context, Triple(CLICK, 0.6f, 0), Triple(CLICK, 0.9f, 90), fallback = P_CLICK)
            Feel.Warning -> composed(context, Triple(CLICK, 0.8f, 0), Triple(TICK, 0.6f, 120), fallback = P_CLICK)
            Feel.Error -> composed(context, Triple(CLICK, 0.8f, 0), Triple(CLICK, 0.8f, 80), Triple(CLICK, 0.8f, 80), fallback = P_HEAVY)
        }
    }

    /** A verdict saved: one firm thud with a short low tail. */
    fun verdictSaved(context: Context) = composed(context, Triple(THUD, 1f, 0), Triple(LOW_TICK, 0.5f, 10), fallback = P_HEAVY)

    /** The verdict landing on a finished visit. Obsessed hits hardest; the ones you didn't like barely touch down. */
    fun landed(context: Context, verdict: Int) = when (verdict) {
        5 -> verdictSaved(context)
        4 -> composed(context, Triple(CLICK, 0.8f, 0), Triple(LOW_TICK, 0.35f, 10), fallback = P_CLICK)
        3 -> composed(context, Triple(CLICK, 0.65f, 0), fallback = P_CLICK)
        2 -> composed(context, Triple(TICK, 0.35f, 0), fallback = P_TICK)
        else -> composed(context, Triple(LOW_TICK, 0.6f, 0), fallback = P_TICK)
    }

    /** A ranking placed: two quick ticks, then it settles into its spot. */
    fun ranked(context: Context) = composed(context, Triple(CLICK, 0.55f, 0), Triple(CLICK, 0.6f, 90), Triple(THUD, 0.95f, 150), fallback = P_HEAVY)

    /** Something unlocked: a swell that rises, then the thud as it lands. */
    fun unlocked(context: Context) = composed(context, Triple(SLOW_RISE, 0.85f, 0), Triple(THUD, 1f, 30), fallback = P_HEAVY)

    /** Going Pro: it builds from `rise` seconds, then one deep hit at `hit`. */
    fun goingPro(context: Context, rise: Double, hit: Double) =
        composed(context, Triple(SLOW_RISE, 0.75f, (rise * 1000).toInt()), Triple(THUD, 1f, ((hit - rise) * 1000).toInt().coerceAtLeast(0)), fallback = P_HEAVY)
}

/**
 * The shared press (WeightedPress): a touch smaller and darker going down with a tap you can feel, then the heavy settle.
 * `shrink` off for rows, text and anything holding a photo. With Reduce Motion nothing scales.
 */
fun Modifier.weightedPress(
    interaction: MutableInteractionSource,
    feel: Feel?,
    enabled: Boolean = true,
    shrink: Boolean = true,
    darken: Boolean = true,
): Modifier = composed {
    val pressed by interaction.collectIsPressedAsState()
    val still = LocalReduceMotion.current
    val context = LocalContext.current
    val scale by animateFloatAsState(if (shrink && !still && pressed) Weight.pressScale else 1f, if (pressed) Weight.give() else Weight.settle(), label = "press")
    val dim by animateFloatAsState(if (darken && pressed) Weight.pressDarken else 0f, if (pressed) Weight.give() else Weight.settle(), label = "dim")
    LaunchedEffect(pressed) { if (pressed && enabled && feel != null) Haptics.play(context, feel) }
    graphicsLayer {
        scaleX = scale; scaleY = scale
    }.then(if (dim != 0f) Modifier.brightness(dim) else Modifier)
}

/** SwiftUI's `.brightness(x)`: adds x to every colour channel of what's drawn. */
fun Modifier.brightness(amount: Float): Modifier = drawWithContent {
    val m = ColorMatrix(floatArrayOf(1f, 0f, 0f, 0f, amount * 255, 0f, 1f, 0f, 0f, amount * 255, 0f, 0f, 1f, 0f, amount * 255, 0f, 0f, 0f, 1f, 0f))
    val paint = Paint().apply { colorFilter = ColorFilter.colorMatrix(m) }
    drawIntoCanvas { canvas ->
        canvas.saveLayer(Rect(0f, 0f, size.width, size.height), paint)
        drawContent()
        canvas.restore()
    }
}

@Composable
fun rememberPress() = remember { MutableInteractionSource() }
