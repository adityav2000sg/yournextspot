package com.adityavaidya.chili.kit

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.LinearGradientShader
import androidx.compose.ui.graphics.RadialGradientShader
import androidx.compose.ui.graphics.Shader
import androidx.compose.ui.graphics.ShaderBrush

/**
 * The iPhone app's colours, value for value, from Ember.swift, Theme.swift and Plate.swift (iOS commit in
 * android/tools/IOS_COMMIT). Each token has a night and a day value; screens read the token and never check the mode.
 * "Increase Contrast" values (`hc`) apply when Android's high-contrast text is on.
 */
val LocalDark = staticCompositionLocalOf { true }
val LocalHighContrast = staticCompositionLocalOf { false }

private fun c(hex: Long, a: Float = 1f) = Color(0xFF000000 or hex).copy(alpha = a)

@Composable @ReadOnlyComposable
private fun d(dark: Color, light: Color, hcDark: Color? = null, hcLight: Color? = null): Color {
    val hc = LocalHighContrast.current
    return if (LocalDark.current) (if (hc) hcDark ?: dark else dark) else (if (hc) hcLight ?: light else light)
}

object Ember {
    private const val inkD = 0xF7EEE6L
    private const val inkL = 0x1E1A16L

    val char @Composable @ReadOnlyComposable get() = d(c(0x0B0807), c(0xFFF5EA))
    val ink @Composable @ReadOnlyComposable get() = d(c(inkD), c(inkL))
    val ink2 @Composable @ReadOnlyComposable get() = d(c(inkD, 0.62f), c(inkL, 0.62f), c(inkD, 0.80f), c(inkL, 0.80f))
    val ink3 @Composable @ReadOnlyComposable get() = d(c(inkD, 0.40f), c(inkL, 0.42f), c(inkD, 0.62f), c(inkL, 0.62f))
    val line @Composable @ReadOnlyComposable get() = d(c(0xFFECDC, 0.10f), c(inkL, 0.10f), c(0xFFECDC, 0.18f), c(inkL, 0.18f))
    /** A breath of ink, for tracks, empty bars and quiet fills. */
    val wash @Composable @ReadOnlyComposable get() = d(c(inkD, 0.06f), c(inkL, 0.06f))
    val kicker @Composable @ReadOnlyComposable get() = d(c(0xFF4438), c(0xA3172B))
    /** Words and icons you can tap: ink. Red is only for what deletes, removes or blocks. */
    val link @Composable @ReadOnlyComposable get() = ink
    /** The chili red for what isn't a button: the day that stands out, a count, a note that something's wrong. */
    /** A true red at night, never a light one: lightened red turns pink, and there's no pink in Chili (Boss, 2 Jan 2027). */
    val mark @Composable @ReadOnlyComposable get() = d(c(0xFF4438), c(0xA3172B))
    /**
     * The tab you're on. The iPhone gives its glass E5261F, which the glass lightens to about FE443D; Android's bar doesn't
     * lighten what it's given, so it gets the red that shows. With Increase Contrast: cream.
     */
    val tab @Composable @ReadOnlyComposable get() = d(c(0xFE443D), c(0xA3172B), hcDark = c(inkD))
    val saffronText @Composable @ReadOnlyComposable get() = d(c(0xFF4438), c(0xA3172B))
    val emberHi = c(0xF0503A)
    /** The accent for small marks, ticks and switches. */
    val ember @Composable @ReadOnlyComposable get() = d(c(0xE5403F), c(0xA3172B))
    val emberLo = c(0xA3172B)
    val glow = c(0xC81E33)
    val wine = c(0x8E0F1E)
    val bandA = c(0x3D0A10)
    val bandB = c(0x86142A)
    val bandC = c(0xB3202F)
    val cream = c(0xFFF3E8)
    /** The night ground, on screens that are dark in both modes. */
    val night = c(0x0B0807)
    val nightCard = c(0x1A1210)
    /** People's discs (Monogram). */
    val honey = c(0xE09A2A)
    val stem = c(0x2F6B3C)
    val husk = c(0x7A4A2E)
    val paper = c(0xFFF5EA)
    /** "It adds up": the green of an open sign. */
    val good @Composable @ReadOnlyComposable get() = d(c(0x8FC45A), c(0x2F6B3C))
    val selectedFill @Composable @ReadOnlyComposable get() = d(c(0xFFFFFF), c(inkL))
    val selectedText @Composable @ReadOnlyComposable get() = d(c(0x2A060C), c(0xFFF5EA))
    val thumbText @Composable @ReadOnlyComposable get() = d(c(0x2A060C), c(inkL))
    val solidGlass @Composable @ReadOnlyComposable get() = d(c(0x241A18), c(0xFFFFFF, 0.96f))
    /** Drop shadows: black at night, warm brown by day (never grey). */
    val shadow @Composable @ReadOnlyComposable get() = d(c(0x000000), c(0x3A2A14))
    val ghost @Composable @ReadOnlyComposable get() = d(c(inkD, 0.25f), c(inkL, 0.25f))
    val deckA @Composable @ReadOnlyComposable get() = d(c(0x2A1A17), c(0xE9DFCF))
    val deckB @Composable @ReadOnlyComposable get() = d(c(0x3A2420), c(0xDACDB8))
    val press @Composable @ReadOnlyComposable get() = d(c(0xFFFFFF, 0.06f), c(inkL, 0.05f))
    val clockVeil @Composable @ReadOnlyComposable get() = d(c(0x000000, 0.45f), c(0xFFF5EA, 0.78f))
    val spectrum = listOf(0xFFF1E2L, 0xFFC46BL, 0xFF6A3DL, 0xE5303FL, 0x8E0F1EL, 0x3A0710L).map { c(it) }

    // Plate.swift
    val plateTop @Composable @ReadOnlyComposable get() = d(c(0x251B18), c(0xFFFFFF))
    val plateFoot @Composable @ReadOnlyComposable get() = d(c(0x1A1311), c(0xFFFBF5))
    val plateBack @Composable @ReadOnlyComposable get() = d(c(0x2B201D), c(0xF6E9DD))
    val plateBack2 @Composable @ReadOnlyComposable get() = d(c(0x211816), c(0xEDDDCF))
    val plateEdge @Composable @ReadOnlyComposable get() = d(Color.White.copy(alpha = 0.15f), Color.White, Color.White.copy(alpha = 0.34f))
    val plateLine @Composable @ReadOnlyComposable get() = d(Color.White.copy(alpha = 0.07f), c(0x3A2A14, 0.12f), Color.White.copy(alpha = 0.22f), c(0x3A2A14, 0.34f))
    val plateContact @Composable @ReadOnlyComposable get() = d(Color.Black.copy(alpha = 0.8f), c(0x3A2A14, 0.12f))
    val plateCast @Composable @ReadOnlyComposable get() = d(Color.Black.copy(alpha = 0.7f), c(0x3A2A14, 0.17f))
    /** A tick, and the main action's fill: flat chili. */
    val yes @Composable @ReadOnlyComposable get() = d(c(0xB3202F), c(0xA3172B))
    /** The ring around a cross. */
    val ring @Composable @ReadOnlyComposable get() = d(c(0xFFECDC, 0.24f), c(0x1E1A16, 0.2f), c(0xFFECDC, 0.6f), c(0x1E1A16, 0.6f))

    /** Points to pixels, set by ChiliLook, so gradients measured in points come out the size they are on the iPhone. */
    @Volatile var density = 2.75f

    /** The ember fill: a radial light from the top-left (x 30%, top), 260 pt out. */
    val fill: Brush get() = object : ShaderBrush() {
        override fun createShader(size: Size): Shader = RadialGradientShader(
            center = Offset(size.width * 0.3f, 0f), radius = 260f * density,
            colors = listOf(c(0xD23645), c(0xB3202F), c(0x7E0F20)), colorStops = listOf(0f, 0.42f, 1f),
        )
    }
    /** Only for the Hot Takes story pages and the year video. */
    val hotNight: Brush get() = Brush.verticalGradient(0f to c(0xFFE3DA), 0.38f to c(0xFFB48E), 0.70f to c(0xFF6A4C), 1f to c(0xEA3F38))
    /** Only for the Hot Takes story pages: from (0.03, 0.24) to (0.97, 0.76) of the shape, as on the iPhone. */
    val band: Brush get() = object : ShaderBrush() {
        override fun createShader(size: Size): Shader = LinearGradientShader(
            from = Offset(size.width * 0.03f, size.height * 0.24f), to = Offset(size.width * 0.97f, size.height * 0.76f),
            colors = listOf(bandA, bandB, bandC),
        )
    }
}

/** Theme.swift's colour roles that Ember doesn't carry. */
object Theme {
    val primary @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xD0303D) else c(0x8E0F1E)
    val primaryText @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xFF4438) else c(0x8E0F1E)
    val primaryOnWhite = c(0x8E0F1E)
    val green @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0x35803D) else c(0x2F7D32)
    val deepGreen = c(0x2F7D32)
    val avatars = listOf(0xC21E2BL, 0x2F7D32L, 0x7A4A2EL, 0x7C9A2EL, 0x8E1B22L, 0x5E554DL, 0x3F6B4AL, 0xA8452FL)
    fun avatar(seed: Double): Color = c(avatars[minOf(avatars.size - 1, (seed * avatars.size).toInt())])
    val peach @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0x3A1A1C) else c(0xF6D5D1)
    val ink @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xF7EEE6) else c(0x1E1A16)
    val restaurant @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xD42F38) else c(0xC21E2B)
    val coffee @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xF2A93B) else c(0xE09A2A)
    val coffeeText @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xF2A93B) else c(0xA86A10)
    val bar @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xB6F03C) else c(0x6FA80F)
    val barText @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xB6F03C) else c(0x4E7A0A)
    val onPrimary = Color.White
    val amber = c(0xD99A1E)
    val amberText @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0xF2B544) else c(0x8A5A00)
    val inkOnLight = c(0x1E1A16)
    val ground @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0x0B0807) else c(0xFFF5EA)
    val card @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0x181211) else c(0xFFFFFF)
    /** UIKit's tertiarySystemFill, which the iPhone uses for a few quiet fills. */
    val fill @Composable @ReadOnlyComposable get() = if (LocalDark.current) c(0x767680, 0.24f) else c(0x767680, 0.12f)

    // Spacing (8 pt grid), in dp: an iPhone point is an Android dp.
    const val margin = 20f
    const val section = 32f
    const val homeSection = 24f
    const val inside = 12f
    const val clearTabBar = 120f
    const val cardPad = 16f
    const val radius = Corner.card
}

/** Corners in four sizes, so everything on a screen nests (Plate.swift). */
object Corner {
    const val hero = 30f
    const val card = 24f
    const val tile = 18f
    const val small = 14f
}
