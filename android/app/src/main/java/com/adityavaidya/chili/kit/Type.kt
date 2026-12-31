package com.adityavaidya.chili.kit

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.R
import kotlin.math.abs
import kotlin.math.min

/**
 * The type, as on the iPhone (Theme.swift, Shared/BrandFace.swift): Bricolage for names, titles and big numbers, in six
 * steps, each with its own cut drawn for that size and its own tracking; the system face for everything else at 17, 15, 13
 * and 11. Apple's SF can't ship on Android, so the system face here is Android's own. That is the one forced difference.
 */
object BrandFace {
    val drawn = listOf(20, 24, 30, 40, 56, 76)
    private val cuts = mapOf(
        20 to FontFamily(Font(R.font.bricolage_chili_20, FontWeight.SemiBold)),
        24 to FontFamily(Font(R.font.bricolage_chili_24, FontWeight.SemiBold)),
        30 to FontFamily(Font(R.font.bricolage_chili_30, FontWeight.SemiBold)),
        40 to FontFamily(Font(R.font.bricolage_chili_40, FontWeight.SemiBold)),
        56 to FontFamily(Font(R.font.bricolage_chili_56, FontWeight.SemiBold)),
        76 to FontFamily(Font(R.font.bricolage_chili_76, FontWeight.SemiBold)),
    )
    /** The cut drawn nearest this size. */
    fun near(size: Float): Int = drawn.minBy { abs(it - size) }
    fun family(size: Float): FontFamily = cuts.getValue(near(size))
    /** Each cut's own tracking, in points, by the size it's drawn for. */
    fun tracking(drawnFor: Float): Float = when (drawnFor.toInt()) { 76 -> -1.4f; 56 -> -0.9f; 40 -> -0.5f; 30 -> -0.2f; else -> 0f }
}

/** One of the six title sizes. `cap` is how far it may grow with the phone's text size (the iPhone's relativeTo style). */
enum class TypoStep(val size: Float) {
    /** A spot's name with no photo, one number on a screen. */
    Poster(76f),
    /** The after-log line, a full-screen moment. */
    Hero(56f),
    /** Tab titles, a name over a photo. */
    Large(40f),
    /** A screen's title, a Passport statement. */
    Title(30f),
    /** A section's heading. */
    Section(24f),
    /** A group on a form or sheet, a small number. */
    Group(20f);

    val tracking get() = BrandFace.tracking(size)

    /** Font and tracking together, growing with the phone's text size as the iPhone's large-title styles do. */
    val style: TextStyle get() = TextStyle(fontFamily = BrandFace.family(size), fontWeight = FontWeight.SemiBold, fontSize = size.sp, letterSpacing = tracking.sp)

    companion object {
        /** Biggest first, for a name that steps down until it fits. */
        val all = listOf(Poster, Hero, Large, Title, Section, Group)
    }
}

object Typo {
    /** For art drawn at a fixed size (share posters, the Wallet card, Hot Takes): never scales, and wears the nearest cut. */
    @Composable @ReadOnlyComposable
    fun fixedDisplay(size: Float): TextStyle = TextStyle(
        fontFamily = BrandFace.family(size), fontWeight = FontWeight.SemiBold, fontSize = fixedSp(size), letterSpacing = 0.sp,
    )
    /** Only for the Chili card's own parts. */
    fun display(size: Float): TextStyle = TextStyle(fontFamily = BrandFace.family(size), fontWeight = FontWeight.SemiBold, fontSize = size.sp)

    // SF's text styles at the default size: headline 17 semibold, body 17, subheadline 15, footnote 13, caption2 11.
    val headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold, lineHeight = 22.sp)
    val body = TextStyle(fontSize = 17.sp, lineHeight = 22.sp)
    val secondary = TextStyle(fontSize = 15.sp, lineHeight = 20.sp)
    val caption = TextStyle(fontSize = 13.sp, lineHeight = 18.sp)
    val caption2 = TextStyle(fontSize = 11.sp, lineHeight = 13.sp)
    val subheadline get() = secondary
    val footnote get() = caption
    val title3 = TextStyle(fontSize = 20.sp, lineHeight = 25.sp)
    val title2 = TextStyle(fontSize = 22.sp, lineHeight = 28.sp)
    val callout = TextStyle(fontSize = 16.sp, lineHeight = 21.sp)
}

/** A size that ignores the phone's text size: points as dp. */
@Composable @ReadOnlyComposable
fun fixedSp(points: Float): TextUnit = with(LocalDensity.current) { (points / fontScale).sp }

/**
 * `.scaledFont(size, weight, cap:)`: the system face at `size` points at the default text size, growing with the phone's
 * text size but never past `cap` times, so icons in fixed circles and labels on tight tiles stay inside their shapes.
 */
@Composable @ReadOnlyComposable
fun scaled(size: Float, weight: FontWeight = FontWeight.Normal, cap: Float = 2f): TextStyle {
    val scale = LocalDensity.current.fontScale
    val shown = min(size * scale, size * cap)
    return TextStyle(fontSize = (shown / scale).sp, fontWeight = weight)
}
