package com.adityavaidya.chili.kit

import android.graphics.BlurMaskFilter
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** TRIAL, never merged: what the screenshot run leaves out. */
object Trial { @JvmField var off: Set<String> = emptySet() }

/** The iPhone's continuous rounded rectangle. Compose's rounded corners are circular; at these sizes the two look alike. */
fun corner(r: Float): Shape = RoundedCornerShape(r.dp)
val Capsule: Shape = RoundedCornerShape(percent = 50)

/**
 * SwiftUI's `.shadow(color:radius:x:y:)`: a blurred copy of the shape behind it. Compose's elevation shadows are grey and
 * lit from Android's light source, so Chili draws its own, the same colour, blur and offset as on the iPhone.
 */
fun Modifier.iosShadow(color: Color, radius: Dp, y: Dp = 0.dp, x: Dp = 0.dp, shape: Shape = RectangleShapeCompat): Modifier =
    if (color.alpha == 0f || "shadow" in Trial.off) this else drawBehind {
        val outline = shape.createOutline(size, layoutDirection, this)
        val path = Path().apply {
            when (outline) {
                is Outline.Rectangle -> addRect(outline.rect)
                is Outline.Rounded -> addRoundRect(outline.roundRect)
                is Outline.Generic -> addPath(outline.path)
            }
            translate(Offset(x.toPx(), y.toPx()))
        }
        val paint = Paint().apply {
            this.color = color
            if (radius.value > 0) asFrameworkPaint().maskFilter = BlurMaskFilter(radius.toPx().coerceAtLeast(0.5f), BlurMaskFilter.Blur.NORMAL)
        }
        drawIntoCanvas { it.drawPath(path, paint) }
    }

private val RectangleShapeCompat: Shape = androidx.compose.ui.graphics.RectangleShape

/** The main action's fill (EmberFill): one flat chili and a tight, neutral shadow. No sheen and no red glow. */
@Composable
fun Modifier.emberFill(shape: Shape, glow: Boolean = true, pressed: Boolean = false, enabled: Boolean = true): Modifier {
    val yes = Ember.yes
    return this
        .iosShadow(if (glow && enabled) Color.Black.copy(alpha = if (pressed) 0.1f else 0.16f) else Color.Transparent,
            radius = if (pressed) 2.dp else 5.dp, y = if (pressed) 1.dp else 3.dp, shape = shape)
        .background(if (pressed) darker(yes, 0.05f) else yes, shape)
}

fun darker(c: Color, by: Float) = Color((c.red - by).coerceIn(0f, 1f), (c.green - by).coerceIn(0f, 1f), (c.blue - by).coerceIn(0f, 1f), c.alpha)

/**
 * Glass (GlassFill). By day: frosted white with ink on it, a fine ink line and a warm shadow. At night: clear over imagery,
 * warm-tinted (`dark`) on the char ground. Android has no live backdrop blur for an app's own views, so this is the iPhone's
 * own pre-iOS 26 look: the gradients it draws over its blur, slightly denser to make up for the missing frost.
 */
@Composable
fun Modifier.glass(shape: Shape, dark: Boolean = true, shadow: Boolean = true, pressed: Boolean = false): Modifier {
    val night = LocalDark.current
    val sh = Ember.shadow
    val ink = Ember.ink
    return if (!night) {
        this.iosShadow(sh.copy(alpha = if (shadow) 0.12f else 0f), 14.dp, 10.dp, shape = shape)
            .background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.90f), Color.White.copy(alpha = 0.74f))), shape)
            .border(1.dp, ink.copy(alpha = 0.06f), shape)
            .then(if (pressed) Modifier.background(ink.copy(alpha = 0.05f), shape) else Modifier)
    } else {
        val fill = if (dark) Brush.verticalGradient(listOf(Color(44, 31, 29).copy(alpha = 0.86f), Color(24, 17, 16).copy(alpha = 0.86f)))
        else Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.22f), Color.White.copy(alpha = 0.10f)))
        this.iosShadow(sh.copy(alpha = if (shadow) (if (dark) 0.5f else 0.35f) else 0f), if (dark) 20.dp else 15.dp, if (dark) 16.dp else 10.dp, shape = shape)
            .background(fill, shape)
            .border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = if (dark) 0.16f else 0.30f), Color.White.copy(alpha = if (dark) 0.08f else 0.10f))), shape)
            .then(if (pressed) Modifier.background(Color.White.copy(alpha = 0.10f), shape) else Modifier)
    }
}

/**
 * A plate (PlateFill): a fine highlight along its top edge, a tight shadow where it sits and a wide one under it.
 * `depth` 1 and 2 are the plates waiting behind; `low` sits close to the page, for groups of rows.
 */
@Composable
fun Modifier.plate(shape: Shape, depth: Int = 0, low: Boolean = false): Modifier {
    val top = Ember.plateTop; val foot = Ember.plateFoot; val back = Ember.plateBack; val back2 = Ember.plateBack2
    val contact = Ember.plateContact; val cast = Ember.plateCast; val line = Ember.plateLine; val edge = Ember.plateEdge
    return this
        .iosShadow(cast.copy(alpha = cast.alpha * if (low) 0.6f else 1f), if (low) 9.dp else 17.dp, if (low) 5.dp else 14.dp, shape = shape)
        .iosShadow(contact, 1.5.dp, 1.dp, shape = shape)
        .then(if (depth == 0) Modifier.background(Brush.verticalGradient(listOf(top, foot)), shape) else Modifier.background(if (depth == 1) back else back2, shape))
        .then(if ("edge" in Trial.off) Modifier else Modifier.border(1.dp, line, shape).border(1.dp, Brush.verticalGradient(0f to edge, 0.12f to edge.copy(alpha = 0f)), shape))
}

/** A group of rows, or a small card, inside a screen: a plate close to the page (emberSurface). */
@Composable
fun Modifier.emberSurface(shape: Shape = corner(Theme.radius)): Modifier = plate(shape, low = true)

/** Flat, a breath of ink (quiet). */
@Composable
fun Modifier.quiet(shape: Shape): Modifier = background(Ember.wash, shape)

/** A soft red glow behind a hero (aura). Never a hard edge. */
@Composable
fun Modifier.aura(strength: Float = 0.45f, size: Dp = 420.dp): Modifier = drawBehind {
    val s = size.toPx()
    drawCircle(
        Brush.radialGradient(listOf(Ember.glow.copy(alpha = strength), Ember.glow.copy(alpha = strength * 0.3f), Color.Transparent),
            center = Offset(this.size.width / 2, -s * 0.35f + s / 2), radius = s / 2),
        radius = s / 2, center = Offset(this.size.width / 2, -s * 0.35f + s / 2),
    )
}

/** CardBox: content on a plate, padded. */
@Composable
fun CardBox(modifier: Modifier = Modifier, padding: Dp = Theme.cardPad.dp, content: @Composable BoxScope.() -> Unit) {
    Box(modifier.emberSurface().padding(padding), content = content)
}

/** A screen that is dark in both modes (alwaysDarkScreen / sameInBothModes): everything inside resolves to night. */
@Composable
fun SameInBothModes(content: @Composable () -> Unit) {
    androidx.compose.runtime.CompositionLocalProvider(LocalDark provides true, content = content)
}

@Composable @ReadOnlyComposable
fun circle(): Shape = CircleShape
