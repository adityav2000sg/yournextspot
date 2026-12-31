package com.adityavaidya.chili.kit.art

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RadialGradient
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import android.util.Base64
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorPath
import androidx.compose.ui.graphics.vector.toPath
import androidx.compose.ui.graphics.asAndroidPath
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.sf
import java.io.ByteArrayOutputStream
import kotlin.math.acos
import kotlin.math.sin

// Pins that stand on their spot (StandingPin.swift): a round head in the kind's colour on a foot, the foot's tip on the
// place itself, and a small shadow lying on the ground. Each look is drawn once and kept as one flat picture, here and on
// Apple's web map alike, so both maps show the very same pin.

/** The one flat colour of each kind, for thumbnails and pins (KindLight.swift: light[2]). */
val Experience.flat: androidx.compose.ui.graphics.Color get() = androidx.compose.ui.graphics.Color(0xFF000000 or when (this) { Experience.Restaurant -> 0xA3172BL; Experience.Coffee -> 0xA35F0CL; Experience.Bar -> 0x48740BL })
/** The foot of the kind's light. */
val Experience.deep: androidx.compose.ui.graphics.Color get() = androidx.compose.ui.graphics.Color(0xFF000000 or when (this) { Experience.Restaurant -> 0x7E0F20L; Experience.Coffee -> 0x7C4406L; Experience.Bar -> 0x2F5205L })

sealed class PinFace {
    /** You've been, or it's on your hit list. */
    data class Been(val e: Experience) : PinFace()
    data class Want(val e: Experience) : PinFace()
    /** Several spots too close together to tell apart. */
    data class Count(val n: Int) : PinFace()
    /** Paper, for a face or a picture laid over the head. */
    object Paper : PinFace()
}

object PinArt {
    /** Room for the outline over the head and the shadow under the foot, in points. */
    const val ABOVE = 2f
    const val BELOW = 8f
    fun height(size: Float) = size * 1.24f

    private val kept = LruCache<String, Bitmap>(200)
    private val urls = LruCache<String, String>(200)

    /** Drawn at [scale] pixels per point. Width is twice the head, so the shadow has room to the right. */
    fun picture(face: PinFace, s: Float, dark: Boolean, scale: Float, photo: Bitmap? = null, key: String = ""): Bitmap {
        val id = "$face|$s|$dark|$scale|${if (photo == null) "" else key + System.identityHashCode(photo)}"
        kept.get(id)?.let { return it }
        return draw(face, s, dark, scale, photo).also { kept.put(id, it) }
    }

    /** The same picture as a data link, for Apple's web map. Drawn at 3x, shown at [s] points. */
    fun dataUrl(face: PinFace, s: Float, dark: Boolean): String {
        val id = "$face|$s|$dark"
        urls.get(id)?.let { return it }
        val bmp = picture(face, s, dark, 3f)
        val out = ByteArrayOutputStream()
        bmp.compress(Bitmap.CompressFormat.PNG, 100, out)
        return ("data:image/png;base64," + Base64.encodeToString(out.toByteArray(), Base64.NO_WRAP)).also { urls.put(id, it) }
    }

    private fun draw(face: PinFace, s: Float, dark: Boolean, k: Float, photo: Bitmap?): Bitmap {
        val paper = Ember.paper.toArgb()
        val ink = Theme.inkOnLight.toArgb()
        val h = height(s); val r = s / 2; val wide = s * 2
        var line = paper
        val body: Int; val inner: Int; val mark: Int
        when (face) {
            is PinFace.Been -> { body = face.e.flat.toArgb(); inner = body; mark = paper }
            is PinFace.Want -> { body = face.e.flat.toArgb(); inner = paper; mark = face.e.flat.toArgb() }
            is PinFace.Count -> if (dark) { body = paper; inner = paper; mark = ink; line = ink } else { body = ink; inner = ink; mark = paper }
            PinFace.Paper -> { body = paper; inner = paper; mark = ink; line = (ink and 0x00FFFFFF) or (0x8C shl 24) }
        }
        val bmp = Bitmap.createBitmap((wide * k).toInt().coerceAtLeast(1), ((h + ABOVE + BELOW) * k).toInt().coerceAtLeast(1), Bitmap.Config.ARGB_8888)
        val c = Canvas(bmp)
        c.scale(k, k)
        c.translate(r, ABOVE)
        // Its shadow, lying on the ground behind it.
        c.save()
        c.translate(r + s * 0.16f, h - s * 0.03f)
        c.rotate(Math.toDegrees(-0.24).toFloat())
        c.scale(1f, 0.3f)
        val shade = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            shader = RadialGradient(0f, 0f, s * 0.46f, intArrayOf(android.graphics.Color.argb(if (dark) 153 else 97, 0, 0, 0), 0), null, Shader.TileMode.CLAMP)
        }
        c.drawCircle(0f, 0f, s * 0.46f, shade)
        c.restore()

        val turn = acos(0.4)
        fun ax(x: Double) = (r + x * r).toFloat()
        fun ay(y: Double) = (y * r).toFloat()
        val p = Path()
        p.moveTo(r, h)
        p.cubicTo(ax(-0.12), ay(2.34), ax(-0.29), ay(1.965), ax(-0.4), ay(1 + sin(turn)))
        val startDeg = Math.toDegrees(Math.PI - turn).toFloat()
        val sweep = Math.toDegrees(Math.PI + 2 * turn).toFloat()
        p.arcTo(RectF(0f, 0f, s, s), startDeg, sweep)
        p.cubicTo(ax(0.29), ay(1.965), ax(0.12), ay(2.34), r, h)
        p.close()
        c.drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = body; style = Paint.Style.FILL })
        c.drawPath(p, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = line; style = Paint.Style.STROKE; strokeWidth = 1.5f; strokeJoin = Paint.Join.ROUND })

        val rim = if (photo != null || face is PinFace.Want) 2.5f else 0f
        val head = RectF(rim, rim, s - rim, s - rim)
        if (rim > 0) c.drawOval(head, Paint(Paint.ANTI_ALIAS_FLAG).apply { color = inner })
        if (photo != null && photo.width > 0 && photo.height > 0) {
            c.save()
            c.clipPath(Path().apply { addOval(head, Path.Direction.CW) })
            val sc = maxOf(s / photo.width, s / photo.height)
            val w = photo.width * sc; val t = photo.height * sc
            c.drawBitmap(photo, null, RectF((s - w) / 2, (s - t) / 2, (s + w) / 2, (s + t) / 2), Paint(Paint.FILTER_BITMAP_FLAG))
            c.restore()
            return bmp
        }
        when (face) {
            is PinFace.Been -> glyph(c, sf(face.e.icon), r, s * 0.5f, mark)
            is PinFace.Want -> glyph(c, sf(face.e.icon), r, s * 0.5f, mark)
            is PinFace.Count -> {
                val n = face.n
                val tp = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    color = mark; textAlign = Paint.Align.CENTER; typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
                    textSize = s * (if (n > 999) 0.3f else if (n > 99) 0.36f else 0.45f)
                }
                val fm = tp.fontMetrics
                c.drawText("$n", r, r - (fm.ascent + fm.descent) / 2, tp)
            }
            PinFace.Paper -> {}
        }
        return bmp
    }

    /** An icon's paths, drawn in one colour, centred on the head. */
    private fun glyph(c: Canvas, icon: ImageVector, r: Float, side: Float, colour: Int) {
        val k = minOf(side / icon.viewportWidth, side / icon.viewportHeight)
        val w = icon.viewportWidth * k; val t = icon.viewportHeight * k
        val m = Matrix().apply { setScale(k, k); postTranslate(r - w / 2, r - t / 2) }
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = colour; style = Paint.Style.FILL }
        fun walk(g: VectorGroup) {
            for (n in g) when (n) {
                is VectorPath -> { val ap = n.pathData.toPath().asAndroidPath(); ap.transform(m); c.drawPath(ap, paint) }
                is VectorGroup -> walk(n)
            }
        }
        walk(icon.root)
    }
}

/** A pin standing on its spot, for screens drawn by the app (Apple's web map draws [PinArt.dataUrl]). */
@Composable
fun StandingPin(face: PinFace, size: Dp = 30.dp, modifier: Modifier = Modifier, photo: Bitmap? = null, photoKey: String = "") {
    val d = LocalDensity.current.density
    val dark = LocalDark.current
    val s = size.value
    val art = remember(face, s, dark, photo, d) { PinArt.picture(face, s, dark, d, photo, photoKey).asImageBitmap() }
    Image(art, contentDescription = null,
        modifier = modifier.size(size, PinArt.height(s).dp)
            .offset(y = (-PinArt.ABOVE).dp)
            .requiredSize((s * 2).dp, (PinArt.height(s) + PinArt.ABOVE + PinArt.BELOW).dp)
            .offset(x = (s / 2).dp, y = ((PinArt.height(s) + PinArt.ABOVE + PinArt.BELOW) / 2 - PinArt.height(s) / 2).dp))
}
