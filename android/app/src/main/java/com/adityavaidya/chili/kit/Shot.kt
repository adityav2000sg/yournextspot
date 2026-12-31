package com.adityavaidya.chili.kit

import android.graphics.Bitmap
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter

/* A picture of something drawn in Compose, for a share card (ImageRenderer), and QR codes. */

/**
 * Draws `content` where nobody sees it, at a fixed size and scale with the phone's text size ignored, and hands back a way to
 * take its picture: `val shoot = rememberShot(360, 640) { Card() }`, then `Leave.share(context, shoot()!!)`.
 */
@Composable
fun rememberShot(width: Int, height: Int, scale: Float = 3f, content: @Composable () -> Unit): suspend () -> Bitmap? {
    val layer = rememberGraphicsLayer()
    Box(Modifier.requiredSize(0.dp).clipToBounds().clearAndSetSemantics { }) {
        CompositionLocalProvider(LocalDensity provides Density(scale, 1f)) {
            Box(Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).requiredSize(width.dp, height.dp).drawWithContent {
                layer.record { this@drawWithContent.drawContent() }
            }) { content() }
        }
    }
    return remember(layer) { { runCatching { layer.toImageBitmap().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false) }.getOrNull() } }
}

object QR {
    /** One pixel a square, no border: scale it up without smoothing. */
    fun bitmap(text: String, on: Int = android.graphics.Color.BLACK, off: Int = android.graphics.Color.TRANSPARENT): Bitmap {
        val m = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 0, 0, mapOf(EncodeHintType.MARGIN to 0))
        val b = Bitmap.createBitmap(m.width, m.height, Bitmap.Config.ARGB_8888)
        for (y in 0 until m.height) for (x in 0 until m.width) b.setPixel(x, y, if (m.get(x, y)) on else off)
        return b
    }
}

@Composable
fun QRCode(text: String, modifier: Modifier = Modifier) {
    val b = remember(text) { QR.bitmap(text).asImageBitmap() }
    Image(b, null, modifier, filterQuality = FilterQuality.None)
}
