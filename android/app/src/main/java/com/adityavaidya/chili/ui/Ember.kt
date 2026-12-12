package com.adityavaidya.chili.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.R

/**
 * Ember, Chili's design system (the same tokens as the iPhone app's Ember.swift): one heat spectrum from cream to
 * char. Ember Night by dark, Ember Light by day; views read tokens and never check the mode themselves.
 */
@Immutable
data class EmberColors(
    val dark: Boolean,
    val char: Color,
    val ink: Color,
    val ink2: Color,
    val ink3: Color,
    val line: Color,
    val wash: Color,
    val kicker: Color,
    val link: Color,
    val glass: Color,
    val glassLine: Color,
    val solidGlass: Color,
    val selectedFill: Color,
    val selectedText: Color,
    val ghost: Color,
    val shadow: Color,
    /** Cards and sheets: white by day, a warm near-black at night (Theme.card). */
    val card: Color,
    val deckA: Color,
    val deckB: Color,
    /** The pressed highlight across a row. */
    val press: Color,
    /** The ember glow under a fill: a touch softer on cream. */
    val glowShadow: Color,
    /** Under the status bar on the Home map: dark at night, nothing by day. */
    val mapTop: Color,
    /** Segment thumbs are white in both; their text is deep wine at night, ink by day. */
    val thumbText: Color,
    /** Red text and links (Theme.primaryText). */
    val primaryText: Color,
    val primary: Color,
    val saffronText: Color,
)

object Ember {
    val emberHi = Color(0xFFFF8A5C)
    val ember = Color(0xFFF0433A)
    val emberLo = Color(0xFFA3172B)
    val glow = Color(0xFFF0433A)
    val wine = Color(0xFF8E0F1E)
    val bandA = Color(0xFF4A0F08)
    val bandB = Color(0xFFB02A1A)
    val bandC = Color(0xFFF0563A)
    val cream = Color(0xFFFFF3E8)
    val spectrum = listOf(Color(0xFFFFF1E2), Color(0xFFFFC46B), Color(0xFFFF6A3D), Color(0xFFE5303F), Color(0xFF8E0F1E), Color(0xFF3A0710))

    private const val inkD = 0xFFF7EEE6
    private const val inkL = 0xFF1E1A16

    val Night = EmberColors(
        dark = true,
        char = Color(0xFF0B0807),
        ink = Color(inkD),
        ink2 = Color(inkD).copy(alpha = 0.62f),
        ink3 = Color(inkD).copy(alpha = 0.40f),
        line = Color(0xFFFFECDC).copy(alpha = 0.10f),
        wash = Color(inkD).copy(alpha = 0.06f),
        kicker = Color(0xFFFF9A6E),
        link = Color(0xFFFF8E7E),
        glass = Color(0xFF2A1E1B).copy(alpha = 0.72f),
        glassLine = Color.White.copy(alpha = 0.12f),
        solidGlass = Color(0xFF241A18),
        selectedFill = Color.White,
        selectedText = Color(0xFF2A060C),
        ghost = Color(inkD).copy(alpha = 0.25f),
        shadow = Color.Black,
        card = Color(0xFF181211),
        deckA = Color(0xFF2A1A17),
        deckB = Color(0xFF3A2420),
        press = Color.White.copy(alpha = 0.06f),
        glowShadow = Color(0xFFF0433A).copy(alpha = 0.45f),
        mapTop = Color.Black.copy(alpha = 0.5f),
        thumbText = Color(0xFF2A060C),
        primaryText = Color(0xFFFF8E7E),
        primary = Color(0xFFF0433A),
        saffronText = Color(0xFFFFC49A),
    )
    val Day = EmberColors(
        dark = false,
        char = Color(0xFFFFF5EA),
        ink = Color(inkL),
        ink2 = Color(inkL).copy(alpha = 0.62f),
        ink3 = Color(inkL).copy(alpha = 0.42f),
        line = Color(inkL).copy(alpha = 0.10f),
        wash = Color(inkL).copy(alpha = 0.06f),
        kicker = Color(0xFFC2412A),
        link = Color(0xFFA3172B),
        glass = Color.White.copy(alpha = 0.86f),
        glassLine = Color(inkL).copy(alpha = 0.08f),
        solidGlass = Color.White.copy(alpha = 0.96f),
        selectedFill = Color(inkL),
        selectedText = Color(0xFFFFF5EA),
        ghost = Color(inkL).copy(alpha = 0.25f),
        shadow = Color(0xFF501E14),
        card = Color.White,
        deckA = Color(0xFFEADBD0),
        deckB = Color(0xFFDCC6B8),
        press = Color(inkL).copy(alpha = 0.05f),
        glowShadow = Color(0xFFF0433A).copy(alpha = 0.32f),
        mapTop = Color(0xFFFFF5EA).copy(alpha = 0f),
        thumbText = Color(inkL),
        primaryText = Color(0xFF8E0F1E),
        primary = Color(0xFF8E0F1E),
        saffronText = Color(0xFFC2412A),
    )

    /** Pixels per point, set by ChiliTheme, so gradients measured in points (as on iPhone) come out the same size. */
    var density = 2.75f
    /** The ember fill: a radial light from the top-left (x 30%, top), 260pt out, as on iPhone. */
    val fill: Brush get() = object : androidx.compose.ui.graphics.ShaderBrush() {
        override fun createShader(size: androidx.compose.ui.geometry.Size): androidx.compose.ui.graphics.Shader =
            androidx.compose.ui.graphics.RadialGradientShader(
                center = Offset(size.width * 0.3f, 0f), radius = 260f * density,
                colors = listOf(emberHi, ember, emberLo), colorStops = listOf(0f, 0.42f, 1f),
            )
    }
    /** Full-bleed bands: deep coal to hot ember. */
    val band: Brush get() = Brush.linearGradient(listOf(bandA, bandB, bandC), start = Offset(0f, 0f), end = Offset(1400f, 900f))
    /** Hot text for big numbers. */
    fun hot(dark: Boolean): Brush = if (dark)
        Brush.verticalGradient(0f to Color(0xFFFFE6CF), 0.38f to Color(0xFFFFB37A), 0.62f to Color(0xFFFF6A3D), 1f to Color(0xFFE5303F))
    else
        Brush.verticalGradient(0f to Color(0xFFFF7A45), 0.38f to Color(0xFFF55A3E), 0.62f to Color(0xFFF0433A), 1f to Color(0xFFA3172B))
    val hotNight: Brush get() = Brush.verticalGradient(0f to Color(0xFFFFE6CF), 0.38f to Color(0xFFFFB37A), 0.7f to Color(0xFFFF6A3D), 1f to Color(0xFFE5303F))
}

val Bricolage = FontFamily(Font(R.font.bricolage_semibold, FontWeight.SemiBold))

val LocalEmber = staticCompositionLocalOf { Ember.Night }
val E: EmberColors @Composable get() = LocalEmber.current

/** Appearance: follow the phone, or pin light or dark (same choice as on iPhone). */
enum class Appearance { System, Light, Dark }

@Composable
fun ChiliTheme(appearance: Appearance, content: @Composable () -> Unit) {
    val dark = when (appearance) { Appearance.System -> isSystemInDarkTheme(); Appearance.Light -> false; Appearance.Dark -> true }
    val c = if (dark) Ember.Night else Ember.Day
    Ember.density = androidx.compose.ui.platform.LocalDensity.current.density
    val scheme: ColorScheme = if (dark)
        darkColorScheme(primary = Ember.ember, onPrimary = Color.White, background = c.char, surface = c.solidGlass, onBackground = c.ink, onSurface = c.ink, surfaceContainer = c.solidGlass, surfaceContainerHigh = c.solidGlass, outline = c.line)
    else
        lightColorScheme(primary = Ember.emberLo, onPrimary = Color.White, background = c.char, surface = Color.White, onBackground = c.ink, onSurface = c.ink, surfaceContainer = Color.White, surfaceContainerHigh = Color.White, outline = c.line)
    val base = TextStyle(color = c.ink)
    val type = Typography(
        displayLarge = base.copy(fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = 64.sp, lineHeight = 64.sp, letterSpacing = (-1.5).sp),
        headlineLarge = base.copy(fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = 34.sp, lineHeight = 38.sp, letterSpacing = (-0.6).sp),
        headlineMedium = base.copy(fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = 26.sp, lineHeight = 30.sp, letterSpacing = (-0.3).sp),
        titleLarge = base.copy(fontFamily = Bricolage, fontWeight = FontWeight.SemiBold, fontSize = 21.sp, lineHeight = 26.sp),
        titleMedium = base.copy(fontWeight = FontWeight.SemiBold, fontSize = 16.sp, lineHeight = 21.sp),
        bodyLarge = base.copy(fontSize = 16.sp, lineHeight = 22.sp),
        bodyMedium = base.copy(fontSize = 14.sp, lineHeight = 19.sp),
        labelLarge = base.copy(fontWeight = FontWeight.SemiBold, fontSize = 15.sp),
        labelMedium = base.copy(fontWeight = FontWeight.Medium, fontSize = 13.sp),
        labelSmall = base.copy(fontWeight = FontWeight.Medium, fontSize = 12.sp),
    )
    CompositionLocalProvider(LocalEmber provides c) {
        MaterialTheme(colorScheme = scheme, typography = type, content = content)
    }
}
