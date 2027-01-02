package com.adityavaidya.chili.kit.art

import android.graphics.BitmapFactory
import androidx.compose.animation.Crossfade
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.FilterQuality
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Photos
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.sqrt

// A spot's picture (PlaceExtras.swift PlaceThumb, KindLight.swift, StreetMap.swift). Your own photo first. With none, a big
// picture shows the street it's on, on Apple's map, with the pin that stands for it everywhere; a small one the pin alone.
// Where a map can't be, the kind's own colour, lit from the top right.

/** Top right to foot. The first two are light only; words sit on the last two. */
private val Experience.light: List<Color> get() = when (this) {
    Experience.Restaurant -> listOf(0xD4384A, 0xB3202F, 0xA3172B, 0x7E0F20)
    Experience.Coffee -> listOf(0xCE8A24, 0xBC7415, 0xA35F0C, 0x7C4406)
    Experience.Bar -> listOf(0x7FAE22, 0x629217, 0x48740B, 0x2F5205)
}.map { Color(0xFF000000 or it.toLong()) }

/** The line under a name on the kind's light. */
val Experience.lightText: Color get() = Color(0xFF000000 or when (this) { Experience.Restaurant -> 0xFFE3DCL; Experience.Coffee -> 0xFFEBCBL; Experience.Bar -> 0xEAF5CFL })

/** We know where it is, so its street can be shown. */
val Place.hasStreet: Boolean get() = (lat != 0.0 || lng != 0.0) && lat in -90.0..90.0 && lng in -180.0..180.0

/**
 * The kind's light. [words] is where the words are, in this picture's own space (0 to 1 of width and height).
 * Painted small by the processor and stretched: drawn straight on the screen, this gradient hangs some graphics drivers.
 */
@Composable
fun KindLight(kind: Experience, modifier: Modifier = Modifier, words: Rect? = null) {
    val l = kind.light
    Box(modifier.fillMaxSize().drawWithCache {
        val light = if (size.width <= 0 || size.height <= 0) null else lightBitmap(l, size.width, size.height, words)
        onDrawBehind {
            if (light != null) drawImage(light, dstSize = IntSize(ceil(size.width).toInt(), ceil(size.height).toInt()), filterQuality = FilterQuality.Medium)
        }
    })
}

private fun lightBitmap(l: List<Color>, w: Float, h: Float, words: Rect?): ImageBitmap {
    // An ellipse 1.2 wide by 1 high, from just above the top right corner.
    val cx = w * 0.9f; val cy = -h * 0.1f; val rx = w * 1.2f; val ry = h
    var pull = 1f
    if (words != null && !words.isEmpty) {
        val wr = Rect(words.left * w, words.top * h, words.right * w, words.bottom * h)
        val dx = max(0f, max(wr.left - cx, cx - wr.right)) / rx
        val dy = max(0f, wr.top - cy) / ry
        pull = minOf(1f, sqrt(dx * dx + dy * dy) / 0.66f)
    }
    val k = minOf(1f, 360f / max(w, h))
    val bw = ceil(w * k).toInt().coerceAtLeast(1); val bh = ceil(h * k).toInt().coerceAtLeast(1)
    val shader = android.graphics.RadialGradient(0f, 0f, 1f, IntArray(4) { l[it].toArgb() }, floatArrayOf(0f, 0.32f * pull, 0.6f * pull, 1f), android.graphics.Shader.TileMode.CLAMP)
    shader.setLocalMatrix(android.graphics.Matrix().apply { setScale(rx * bw / w, ry * bh / h); postTranslate(cx * bw / w, cy * bh / h) })
    val out = android.graphics.Bitmap.createBitmap(bw, bh, android.graphics.Bitmap.Config.ARGB_8888)
    android.graphics.Canvas(out).drawPaint(android.graphics.Paint(android.graphics.Paint.DITHER_FLAG).apply { this.shader = shader })
    return out.asImageBitmap()
}

/** A square with no photo: the pin that marks it on every map. */
@Composable
fun PinTile(kind: Experience, modifier: Modifier = Modifier) {
    BoxWithConstraints(modifier.fillMaxSize().background(Ember.wash), contentAlignment = Alignment.Center) {
        val s = (min(maxWidth, maxHeight) * 0.57f).coerceIn(14.dp, 48.dp)
        StandingPin(PinFace.Been(kind), s)
    }
}

/** Your own photo of the place, from your latest visit with one. */
internal fun ownPhotoFile(p: Place): String? =
    Store.visits.firstOrNull { it.place.id == p.id && it.photoFiles.isNotEmpty() }?.photoFiles?.firstOrNull()

private object OwnPhotos {
    val kept = android.util.LruCache<String, ImageBitmap>(60)
    suspend fun load(file: String, side: Int): ImageBitmap? {
        val k = "$file|$side"
        kept.get(k)?.let { return it }
        return withContext(Dispatchers.IO) {
            val f = Photos.file(file)
            if (!f.exists()) return@withContext null
            val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(f.path, o)
            var sample = 1
            while (max(o.outWidth, o.outHeight) / (sample * 2) >= side) sample *= 2
            BitmapFactory.decodeFile(f.path, BitmapFactory.Options().apply { inSampleSize = sample })?.asImageBitmap()
        }?.also { kept.put(k, it) }
    }
}

/**
 * A spot's picture at any size. [hero]: a big one, where a spot with no photo shows its street. [words]: words sit on it
 * from here down (0 top, 1 foot), so the light keeps clear and the street ends there.
 */
@Composable
fun PlaceThumb(place: Place, modifier: Modifier = Modifier, side: Dp = 160.dp, cornerRadius: Float = 14f, hero: Boolean = false,
               words: Float? = null, badge: Boolean = false, noStreet: Boolean = false) {
    val file = ownPhotoFile(place)
    var image by remember(place.id, file) { mutableStateOf(file?.let { OwnPhotos.kept.get("$it|${(side.value * 3).toInt()}") }) }
    var looked by remember(place.id, file) { mutableStateOf(image != null) }
    LaunchedEffect(place.id, file) {
        if (file != null && image == null) image = OwnPhotos.load(file, (side.value * 3).toInt())
        looked = true
    }
    Box(modifier.clip(corner(cornerRadius))) {
        val img = image
        when {
            img != null -> Image(img, null, contentScale = ContentScale.Crop, modifier = Modifier.fillMaxSize())
            hero -> BoxWithConstraints(Modifier.fillMaxSize()) {
                val end = maxHeight * (words ?: 1f)
                if (!noStreet && place.hasStreet && maxWidth >= 160.dp && end >= 68.dp && MapKitToken.on != false) {
                    Column(Modifier.fillMaxSize()) {
                        StreetMap(place, Modifier.fillMaxWidth().height(end))
                        if (words != null) Box(Modifier.fillMaxSize().background(Theme.card))
                    }
                } else KindLight(place.experience, words = words?.let { Rect(0f, it, 0.9f, 1f) })
            }
            looked -> PinTile(place.experience)
            else -> Box(Modifier.fillMaxSize().background(Ember.wash))
        }
    }
    if (badge && image != null) {
        Box(Modifier.offset(5.dp, 5.dp).size(20.dp).background(Theme.ground, androidx.compose.foundation.shape.CircleShape), contentAlignment = Alignment.Center) {
            ExperienceIcon(place.experience, Ember.ink, Modifier.size(10.dp))
        }
    }
}

/** Apple's map of the corner the spot is on, with the pin that stands for it everywhere else. Until it's drawn, the same ground and pin. */
@Composable
fun StreetMap(place: Place, modifier: Modifier = Modifier, topInset: Dp = 0.dp) {
    BoxWithConstraints(modifier.background(Theme.ground).background(Ember.wash)) {
        val pin = if (maxWidth < 220.dp || maxHeight < 90.dp) 36.dp else if (topInset > 0.dp) 54.dp else 44.dp
        val pinH = PinArt.height(pin.value).dp
        // The pin's foot sits low enough that its head clears the top, and Apple's name at the foot stays clear.
        val foot = maxOf(topInset + pinH + 12.dp, minOf(maxHeight * 0.62f, maxHeight - 34.dp))
        val h = maxHeight
        val top = if (foot * 2 > h) foot * 2 - h else 0.dp
        val bottom = if (foot * 2 > h) 0.dp else h - foot * 2
        AppleMap(
            pins = emptyList(), dark = LocalDark.current, still = true,
            start = MapRegion(place.lat, place.lng, 0.0035, 0.0035),
            topInset = top, bottomInset = bottom, modifier = Modifier.fillMaxSize(),
        )
        StandingPin(PinFace.Been(place.experience), pin, Modifier.offset(x = maxWidth / 2 - pin / 2, y = foot - pinH))
        // The web page under it would take every touch: they stop here, and the row or tile that holds the map gets them.
        Box(Modifier.matchParentSize().pointerInput(Unit) {})
    }
}
