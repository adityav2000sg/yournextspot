package com.adityavaidya.chili.app.surprise

import android.content.Context
import android.graphics.Bitmap
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import com.adityavaidya.chili.kit.Ember
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.launch
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
import kotlin.math.sqrt

// MARK: - Surprise me's door
//
// A tall chili-red door, shut, with light under it and somebody walking past on the other side. It stays shut until the
// answer is in. Then the brass handle goes down, a line of light cracks open and the door swings in, slow to start and
// heavy, onto the spot itself. Picked by Boss on 30 December 2026, in place of the wormhole.

/** Every moment of the door, worked out from the clock, so a skip or a slow answer never makes it jump. Times in seconds. */
class DoorMoment(now: Double, start: Double, exitStart: Double?, exitLength: Double) {
    companion object {
        /** From the handle going down to the door being all the way open, at its natural pace. */
        const val natural = 1.5
        /** When the handle bottoms out and when the door starts to swing, at that pace. */
        const val latch = 0.3; const val swing = 0.63
        fun ease(v: Double): Double { val x = min(1.0, max(0.0, v)); return x * x * x * (x * (x * 6 - 15) + 10) }
        fun out(v: Double): Double = 1 - (1 - min(1.0, max(0.0, v))).pow(3)
    }
    /** Up out of the dark, 0 to 1. */
    var lit = 0.0
    /** The handle, 0 up to 1 down. */
    var press = 0.0
    /** The first crack of light, then the swing itself, each 0 to 1. */
    var crack = 0.0; var open = 0.0
    /** How far the door has turned, in radians. */
    var angle = 0.0
    /** How over-bright the room still is, 1 to 0, and the light that hits you as it opens. */
    var glare = 1.0; var bloom = 0.0
    /** Where somebody passing by is, 0 to 1 across the door, or null when nobody is. */
    var passer: Double? = null
    var leftwards = true

    init {
        val t = max(0.0, now - start)
        lit = ease((t - 0.1) / 0.5)
        // Somebody goes by soon after it comes up, then every couple of seconds, one way and the other.
        val round = 2.3; val since = t - 0.35
        if (since >= 0) {
            val n = (since / round).toInt(); val p = (since - n * round) / 0.75
            if (p < 1) { passer = p; leftwards = n % 2 == 0 }
        }
        if (exitStart != null) {
            val x = max(0.0, now - exitStart) * natural / max(0.3, exitLength)
            press = ease(x / latch) * (1 - ease((x - 0.9) / 0.3))
            crack = out((x - 0.38) / 0.2)
            val v = min(1.0, max(0.0, (x - swing) / (natural - swing)))
            open = v * v * (1.25 - 0.25 * v)
            angle = crack * 0.035 + open * 1.5
            glare = 1 - ease((x - swing - 0.15) / 0.7)
            bloom = exp(-((x - swing - 0.42) / 0.17).pow(2)) * 0.5
        }
    }
}

private fun hex(h: Long, a: Float = 1f) = Color(0xFF000000 or h).copy(alpha = a)
private val glow = hex(0xFFD694); private val glowDeep = hex(0xFFB05C)

/** The clock the door runs on, in seconds since the app started. */
fun doorNow(): Double = System.nanoTime() / 1e9

/**
 * The door. [start]: when it came up. [exitStart]: set when the answer is in and the handle goes down. Sizes are in the
 * iPhone's points, so it's the same door on every phone.
 */
@Composable
fun SurpriseDoor(start: Double, exitStart: Double?, exitLength: Double, modifier: Modifier = Modifier) {
    val density = LocalDensity.current.density
    BoxWithConstraints(modifier.fillMaxSize().clearAndSetSemantics { }) {
        val w = constraints.maxWidth / density; val h = constraints.maxHeight / density
        val leaf = Size(max(1f, w - DoorArt.jamb), max(1f, h - DoorArt.sill))
        var art by remember { mutableStateOf<DoorArt?>(null) }
        LaunchedEffect(leaf.width.toInt(), leaf.height.toInt()) { art = DoorArt.drawn(leaf, density) }
        var now by remember { mutableDoubleStateOf(doorNow()) }
        LaunchedEffect(Unit) { while (true) withFrameNanos { now = doorNow() } }
        Canvas(Modifier.fillMaxSize()) {
            val m = DoorMoment(now, start, exitStart, exitLength)
            scale(density) {
                val s = Size(w, h)
                // The spot's page is under all this. The light in there is all you see of it at first.
                if (exitStart == null) drawRect(Ember.night, size = s)
                else if (m.glare > 0) drawRect(Brush.horizontalGradient(listOf(glow, glowDeep), 0f, w), size = s, alpha = m.glare.toFloat())
                art?.let { door(it, m, leaf) }
                front(s, m, leaf)
                light(s, m, leaf)
                drawRect(Ember.night, size = s, alpha = (1 - m.lit).toFloat())
            }
        }
    }
}

private inline fun DrawScope.scale(k: Float, block: DrawScope.() -> Unit) {
    drawContext.canvas.save(); drawContext.canvas.scale(k, k); block(); drawContext.canvas.restore()
}

private fun eye(leaf: Size) = Offset((leaf.width + DoorArt.jamb) / 2, (leaf.height + DoorArt.sill) * 0.47f)
private fun away(leaf: Size) = 2.6f * (leaf.width + DoorArt.jamb)

/** A point of the door, turned away from us about its left edge, seen from the middle of the screen. */
private fun project(x: Float, y: Float, angle: Double, leaf: Size): Offset {
    val e = eye(leaf); val z = x * sin(angle).toFloat(); val s = away(leaf) / (away(leaf) + z)
    return Offset(e.x + (x * cos(angle).toFloat() - e.x) * s, e.y + (y - e.y) * s)
}

/** The door and its handle, turning together on the hinge at the left. */
private fun DrawScope.door(art: DoorArt, m: DoorMoment, leaf: Size) {
    val a = m.angle
    val corners = listOf(Offset(0f, 0f), Offset(leaf.width, 0f), Offset(leaf.width, leaf.height), Offset(0f, leaf.height))
    val to = corners.map { project(it.x, it.y, a, leaf) }
    val matrix = Matrix()
    matrix.setPolyToPoly(corners.flatMap { listOf(it.x, it.y) }.toFloatArray(), 0, to.flatMap { listOf(it.x, it.y) }.toFloatArray(), 0, 4)
    drawIntoCanvas { c ->
        val n = c.nativeCanvas
        n.save()
        n.concat(matrix)
        val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        n.drawBitmap(art.leaf, null, RectF(0f, 0f, leaf.width, leaf.height), paint)
        val at = DoorArt.handle(leaf)
        n.save()
        n.translate(at.x - DoorArt.pivot.x, at.y - DoorArt.pivot.y)
        n.rotate((-m.press * 0.42 * 180 / Math.PI).toFloat(), DoorArt.pivot.x, DoorArt.pivot.y)
        n.drawBitmap(art.lever, null, RectF(0f, 0f, DoorArt.leverSize.width, DoorArt.leverSize.height), paint)
        n.restore()
        // It turns out of our light as it opens.
        n.drawRect(0f, 0f, leaf.width, leaf.height, Paint().apply { color = android.graphics.Color.argb((min(0.86, m.open * 1.5) * 255).toInt(), 0x0A, 0x03, 0x03) })
        n.restore()
    }
}

/** The floor, the frame, the door's lit edge and whoever is passing. */
private fun DrawScope.front(size: Size, m: DoorMoment, leaf: Size) {
    val fy = leaf.height
    if (m.open > 0) {
        val e = eye(leaf); val s = away(leaf) / (away(leaf) + leaf.width * sin(m.angle).toFloat())
        val x = e.x + (leaf.width * cos(m.angle).toFloat() - e.x) * s; val top = e.y - e.y * s; val foot = e.y + (leaf.height - e.y) * s
        val thick = 12 * sin(min(1.5, m.angle)).toFloat() * s
        val r = Rect(x - 0.5f, top, x - 0.5f + max(0.5f, thick), foot)
        drawRect(Brush.horizontalGradient(listOf(hex(0xFFCF8C), hex(0xA8592A)), r.left, r.right), r.topLeft, r.size)
    }
    val shut = (1 - DoorMoment.ease(m.open * 2.6)).toFloat()
    if (shut <= 0) return
    val strip = Rect(0f, fy, size.width, size.height)
    drawRect(Brush.verticalGradient(listOf(hex(0x160C08), hex(0x0C0705)), fy, size.height), strip.topLeft, strip.size, alpha = shut)
    drawRect(Brush.verticalGradient(0f to hex(0xFFD696), 0.16f to hex(0xFFA050, 0.62f), 1f to hex(0xA03C14, 0.1f), startY = fy, endY = size.height), strip.topLeft, strip.size, alpha = shut)
    // Two feet, going by in the light under the door.
    m.passer?.let { p ->
        for (step in listOf(0f, 43f)) {
            val along = (size.width + 60) - (size.width + 140) * p.toFloat() + step
            val x = if (m.leftwards) along else size.width - along
            val c = Offset(x, fy + 8)
            drawRect(Brush.radialGradient(0f to hex(0x0C0503, 0.96f), 0.55f to hex(0x0C0503, 0.8f), 1f to hex(0x0C0503, 0f), center = c, radius = 37f), strip.topLeft, strip.size, alpha = shut)
        }
    }
    // The frame, and the line of light in the gap.
    drawRect(hex(0x120706), Offset(leaf.width + 2, 0f), Size(DoorArt.jamb, size.height), alpha = shut)
    if (m.open < 0.06) {
        val b = (0.55 + m.crack * 0.45).toFloat()
        drawRect(Brush.verticalGradient(listOf(hex(0xFFBE6E, 0.25f * b), hex(0xFFE2AA, b), hex(0xFFC882, 0.8f * b)), 0f, fy),
            Offset(leaf.width, 0f), Size((1.8 + m.crack * 2.5).toFloat(), fy), alpha = shut)
    }
}

/** What the light does to the door, and the warm light that reaches you as it opens. Added, never painted over. */
private fun DrawScope.light(size: Size, m: DoorMoment, leaf: Size) {
    val fy = leaf.height; val shut = (1 - DoorMoment.ease(m.open * 2.6)).toFloat()
    if (shut > 0) {
        drawRect(Brush.verticalGradient(listOf(hex(0xFF823C, 0f), hex(0xFF823C, 0.2f * shut)), fy - 75, fy), Offset(0f, fy - 75), Size(size.width, 75f), blendMode = BlendMode.Plus)
        drawRect(Brush.horizontalGradient(listOf(hex(0xFF7832, 0f), hex(0xFF9646, ((0.1 + 0.4 * m.crack) * shut).toFloat())), leaf.width - 45, leaf.width),
            Offset(leaf.width - 45, 0f), Size(45f, fy), blendMode = BlendMode.Plus)
    }
    if (m.bloom > 0.01) {
        drawRect(Brush.radialGradient(listOf(hex(0xFFC478, m.bloom.toFloat()), hex(0xFF7832, 0f)), Offset(size.width * 0.62f, size.height * 0.45f), size.height * 0.7f), size = size, blendMode = BlendMode.Plus)
    }
}

// MARK: - The door, drawn

/** The door and its handle, drawn once for this screen: lacquer, two moulded panels, brass. Any size of screen gets its own. */
class DoorArt(val leaf: Bitmap, val lever: Bitmap) {
    companion object {
        /** The floor in front of the door, and the frame at its right. */
        const val sill = 26f; const val jamb = 9f
        val leverSize = Size(160f, 70f)
        /** What the lever turns on, inside its own picture. */
        val pivot = Offset(132f, 30f)
        /** Where the handle sits on the door: at the right, between the panels. */
        fun handle(leaf: Size) = Offset(leaf.width - 38, (leaf.height + 26) * 0.515f)

        private var kept: Pair<Size, DoorArt>? = null
        suspend fun drawn(size: Size, density: Float): DoorArt {
            kept?.let { if (it.first == size) return it.second }
            val art = withContext(Dispatchers.Default) { DoorArt(draw(size, density), drawLever()) }
            kept = size to art
            return art
        }
        /** It's a big picture: not kept once the page has closed. */
        fun forget() { kept = null }

        private fun col(h: Long, a: Float = 1f): Int = android.graphics.Color.argb((a * 255).toInt(), ((h shr 16) and 0xFF).toInt(), ((h shr 8) and 0xFF).toInt(), (h and 0xFF).toInt())
        private fun lin(x0: Float, y0: Float, x1: Float, y1: Float, stops: List<Pair<Int, Float>>, mode: Shader.TileMode = Shader.TileMode.CLAMP) =
            LinearGradient(x0, y0, x1, y1, stops.map { it.first }.toIntArray(), stops.map { it.second }.toFloatArray(), mode)

        private fun draw(size: Size, density: Float): Bitmap {
            val w = size.width; val h = size.height
            // Sharp on a phone; a tablet's is drawn a little smaller, so it never takes tens of megabytes.
            val k0 = min(density, min(2f, max(1f, sqrt(5_000_000 / (w * h)))).coerceAtLeast(1f))
            val bmp = Bitmap.createBitmap((w * k0).toInt().coerceAtLeast(1), (h * k0).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
            val c = android.graphics.Canvas(bmp); c.scale(k0, k0)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.shader = lin(0f, 0f, w, h * 0.25f, listOf(col(0x3D0B13) to 0f, col(0x6B1420) to 0.32f, col(0x7D1826) to 0.5f, col(0x5A101B) to 0.72f, col(0x430B14) to 1f))
            c.drawRect(0f, 0f, w, h, p)
            p.shader = lin(0f, 0f, 0f, h, listOf(col(0, 0.6f) to 0f, col(0, 0.08f) to 0.3f, col(0, 0.12f) to 0.62f, col(0, 0.62f) to 1f))
            c.drawRect(0f, 0f, w, h, p)
            // Two panels, one over the other; on a wide screen, two of each side by side.
            val k = h / 848; val left = 44f; val right = 82f; val across = if (w > 600) 2 else 1
            val each = (w - left - right - (across - 1) * 44) / across
            for (i in 0 until across) {
                val x = left + i * (each + 44)
                panel(c, RectF(x, 56 * k, x + each, 56 * k + 372 * k))
                panel(c, RectF(x, 478 * k, x + each, 478 * k + 300 * k))
            }
            // The lacquer: a soft tall reflection, and a grain too fine to see but not to miss.
            p.shader = lin(w * 0.2f, 0f, w * 0.52f, 0f, listOf(col(0xFFDCD2, 0f) to 0f, col(0xFFDCD2, 0.085f) to 0.5f, col(0xFFDCD2, 0f) to 1f))
            c.drawRect(0f, 0f, w, h, p)
            p.shader = android.graphics.BitmapShader(grain, Shader.TileMode.REPEAT, Shader.TileMode.REPEAT)
            p.alpha = (0.07f * 255).toInt()
            if (Build.VERSION.SDK_INT >= 29) p.blendMode = android.graphics.BlendMode.OVERLAY
            c.drawRect(0f, 0f, w, h, p)
            plate(c, handle(size))
            return bmp
        }

        /** A moulding: a shadowed step in, a lit step out, then the raised field. */
        private fun panel(c: android.graphics.Canvas, r: RectF) {
            val p = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 2.4f; strokeJoin = Paint.Join.MITER }
            for ((inset, dark, lit) in listOf(Triple(0f, 0x1F0509L, 0xA83A46L), Triple(5f, 0x8C2A35L, 0x260609L), Triple(13f, 0x2A070CL, 0x7D2530L))) {
                val q = RectF(r.left + inset, r.top + inset, r.right - inset, r.bottom - inset)
                p.color = col(dark, 0.8f)
                c.drawPath(Path().apply { moveTo(q.left, q.bottom); lineTo(q.left, q.top); lineTo(q.right, q.top) }, p)
                p.color = col(lit, 0.8f)
                c.drawPath(Path().apply { moveTo(q.right, q.top); lineTo(q.right, q.bottom); lineTo(q.left, q.bottom) }, p)
            }
            val field = RectF(r.left + 16, r.top + 16, r.right - 16, r.bottom - 16)
            val f = Paint(Paint.ANTI_ALIAS_FLAG)
            f.shader = lin(r.left, r.top, r.right, r.bottom, listOf(col(0xFFBEB4, 0.1f) to 0f, col(0xFFAAA0, 0.02f) to 0.35f, col(0, 0.12f) to 0.62f, col(0, 0.3f) to 1f))
            c.drawRect(field, f)
        }

        private fun plate(c: android.graphics.Canvas, at: Offset) {
            val r = RectF(at.x - 16.5f, at.y - 57.5f, at.x + 16.5f, at.y + 75.5f)
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.color = col(0x80571F); p.setShadowLayer(13f / 2, -4f, 6f, col(0, 0.6f))
            c.drawRoundRect(r, 16.5f, 16.5f, p)
            p.clearShadowLayer()
            p.shader = lin(r.left, 0f, r.right, 0f, listOf(col(0x6D4A1C) to 0f, col(0xE9C27A) to 0.28f, col(0xB98A3E) to 0.46f, col(0x80571F) to 0.8f, col(0xC79A50) to 1f))
            c.drawRoundRect(r, 16.5f, 16.5f, p)
            val s = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.STROKE; strokeWidth = 1f; color = col(0xFFECBE, 0.55f) }
            c.drawRoundRect(r, 16.5f, 16.5f, s)
            val k = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = col(0x120606) }
            c.drawOval(RectF(at.x - 4.5f, at.y + 41.5f, at.x + 4.5f, at.y + 50.5f), k)
            c.drawRect(at.x - 2, at.y + 47, at.x + 2, at.y + 60, k)
        }

        private fun drawLever(): Bitmap {
            val scale = 3f
            val bmp = Bitmap.createBitmap((leverSize.width * scale).toInt(), (leverSize.height * scale).toInt(), Bitmap.Config.ARGB_8888)
            val c = android.graphics.Canvas(bmp); c.scale(scale, scale); c.translate(pivot.x, pivot.y)
            val arm = Path().apply {
                moveTo(7f, -11.5f)
                cubicTo(-30f, -12.5f, -60f, -9f, -98f, -10f)
                cubicTo(-113f, -10f, -113f, 9f, -98f, 9.5f)
                cubicTo(-60f, 9f, -30f, 13.5f, 7f, 12.5f)
                close()
            }
            val p = Paint(Paint.ANTI_ALIAS_FLAG)
            p.color = col(0xA87631); p.setShadowLayer(7f, -3f, 10f, col(0, 0.65f))
            c.drawPath(arm, p)
            p.clearShadowLayer()
            p.shader = lin(0f, -11.5f, 0f, 12.5f, listOf(col(0xFFF0C4) to 0f, col(0xE7BD70) to 0.2f, col(0xA87631) to 0.55f, col(0x5F3C12) to 0.82f, col(0xC4924A) to 1f))
            c.drawPath(arm, p)
            val knob = Paint(Paint.ANTI_ALIAS_FLAG)
            knob.shader = RadialGradient(-3.5f, -4.5f, 17f, intArrayOf(col(0xFFF3CF), col(0xD9AB5B), col(0x7A5220)), floatArrayOf(0f, 0.4f, 1f), Shader.TileMode.CLAMP)
            c.drawCircle(0f, 0f, 16f, knob)
            return bmp
        }

        /** Even noise, the same every time. */
        private val grain: Bitmap by lazy {
            val n = 128; var s = 5L
            val px = IntArray(n * n) { s = s * 16_807 % 2_147_483_647; val v = (s % 256).toInt(); android.graphics.Color.rgb(v, v, v) }
            Bitmap.createBitmap(px, n, n, Bitmap.Config.ARGB_8888)
        }
    }
}

// MARK: - What the door feels like

/** Footsteps while it's shut, the latch as the handle bottoms out, a low build through the swing, and one hard thud when it's open. */
class DoorHaptics(private val context: Context) {
    private var beats: kotlinx.coroutines.Job? = null
    private val vibrator: Vibrator? get() = if (Build.VERSION.SDK_INT >= 31) context.getSystemService(VibratorManager::class.java)?.defaultVibrator
        else @Suppress("DEPRECATION") context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    private fun prim(vararg parts: Triple<Int, Float, Int>): Boolean {
        val v = vibrator ?: return false
        if (Build.VERSION.SDK_INT < 30 || !v.areAllPrimitivesSupported(*parts.map { it.first }.toIntArray())) return false
        val c = VibrationEffect.startComposition()
        for ((id, scale, delay) in parts) c.addPrimitive(id, scale.coerceIn(0f, 1f), delay)
        v.vibrate(c.compose()); return true
    }
    private fun wave(timings: LongArray, amps: IntArray) {
        val v = vibrator ?: return
        if (v.hasAmplitudeControl()) v.vibrate(VibrationEffect.createWaveform(timings, amps, -1)) else v.vibrate(VibrationEffect.createWaveform(timings, -1))
    }

    /** Somebody on the other side, for as long as the door is shut: two soft steps each time they pass. */
    fun waiting(scope: kotlinx.coroutines.CoroutineScope) {
        stop()
        beats = scope.launch {
            kotlinx.coroutines.delay(500)
            while (true) {
                if (!prim(Triple(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, 0.35f, 0), Triple(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, 0.28f, 270)))
                    wave(longArrayOf(0, 12, 258, 12), intArrayOf(0, 70, 0, 55))
                kotlinx.coroutines.delay(2300)
            }
        }
    }

    /** The handle, then the swing, over `length` seconds. */
    fun opening(length: Double) {
        stop()
        val k = length / DoorMoment.natural; val latch = (DoorMoment.latch * k * 1000).toInt(); val swing = (DoorMoment.swing * k * 1000).toInt()
        val total = (length * 1000).toInt()
        if (prim(Triple(VibrationEffect.Composition.PRIMITIVE_CLICK, 0.9f, latch), Triple(VibrationEffect.Composition.PRIMITIVE_TICK, 0.45f, 70))) {
            // A low build through the swing: a rising rumble from the waveform after the latch.
            wave(longArrayOf(swing.toLong(), ((total - swing) * 0.6).toLong(), ((total - swing) * 0.4).toLong()), intArrayOf(0, 30, 90))
            return
        }
        wave(longArrayOf(latch.toLong(), 20, (swing - latch - 20).coerceAtLeast(0).toLong(), ((total - swing) * 0.6).toLong(), ((total - swing) * 0.4).toLong()), intArrayOf(0, 230, 0, 30, 90))
    }

    /** All the way open: one hard hit, with a short low tail so it has weight. */
    fun thud() {
        stop()
        if (prim(Triple(VibrationEffect.Composition.PRIMITIVE_THUD, 1f, 0), Triple(VibrationEffect.Composition.PRIMITIVE_LOW_TICK, 0.45f, 10))) return
        wave(longArrayOf(0, 30, 10, 140), intArrayOf(0, 255, 0, 110))
    }

    fun stop() { beats?.cancel(); beats = null; vibrator?.cancel() }
}

