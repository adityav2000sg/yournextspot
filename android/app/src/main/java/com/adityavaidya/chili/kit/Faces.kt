package com.adityavaidya.chili.kit

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Rect
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.PersonColour
import com.adityavaidya.chili.core.Session
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream
import java.io.File

/* People's faces and spots' names (Monogram.swift, ProfilePhoto.swift's store, Avatar in PlacePage.swift). */

/** A person with no photo: their initial, set in Bricolage, on one flat colour. The same person always gets the same one. */
@Composable
fun Monogram(initial: String, hue: Double, size: Dp = 40.dp, ring: Boolean = false, modifier: Modifier = Modifier) {
    val fills = listOf(Ember.ink to Ember.char, Ember.emberLo to Ember.paper, Ember.honey to Theme.inkOnLight, Ember.stem to Ember.paper, Ember.husk to Ember.paper)
    val (fill, text) = fills[(hue * fills.size).toInt().coerceIn(0, fills.size - 1)]
    val yes = Ember.yes
    Box(
        modifier.size(size).drawWithContent {
            drawContent()
            if (ring) {
                val w = maxOf(2.dp.toPx(), this.size.width / 22)
                drawCircle(yes, this.size.width / 2 * 1.18f - w / 2, style = Stroke(w))
            }
        }.background(fill, CircleShape).clearAndSetSemantics { },
        Alignment.Center,
    ) { Text(initial.ifEmpty { "+" }, style = Typo.fixedDisplay(size.value * 0.42f), color = text, maxLines = 1) }
}

/** Profile photos, kept on the phone by person and version. */
object AvatarStore {
    private val images = mutableStateMapOf<String, ImageBitmap>()
    private val loading = HashSet<String>()
    private val dir get() = File(ChiliApp.instance.cacheDir, "avatars").apply { mkdirs() }
    private fun key(id: String, v: Long) = "$id-$v"

    fun image(id: String, version: Long?): ImageBitmap? = version?.let { images[key(id, it)] }

    suspend fun put(jpeg: ByteArray, id: String, version: Long?) {
        val k = key(id, version ?: return)
        val img = withContext(Dispatchers.IO) {
            BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size)?.also { runCatching { File(dir, "$k.jpg").writeBytes(jpeg) } }
        } ?: return
        images[k] = img.asImageBitmap()
    }

    suspend fun load(id: String, version: Long?) {
        if (version == null || AppConfig.demo) return
        val k = key(id, version)
        if (images[k] != null || !loading.add(k)) return
        try {
            val kept = withContext(Dispatchers.IO) { File(dir, "$k.jpg").takeIf { it.exists() }?.let { BitmapFactory.decodeFile(it.path) } }
            if (kept != null) { images[k] = kept.asImageBitmap(); return }
            runCatching { Api.data("/avatar/$id") }.getOrNull()?.let { put(it, id, version) }
        } finally { loading.remove(k) }
    }

    /** Centre-crops to a square and shrinks to 400 px, so it stays small (about 30 KB). */
    fun squareJpeg(b: Bitmap, side: Int = 400): ByteArray {
        val s = minOf(b.width, b.height)
        val out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        Canvas(out).drawBitmap(b, Rect((b.width - s) / 2, (b.height - s) / 2, (b.width + s) / 2, (b.height + s) / 2), Rect(0, 0, side, side), android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
        return ByteArrayOutputStream().also { out.compress(Bitmap.CompressFormat.JPEG, 80, it) }.toByteArray()
    }
}

/** A friend's photo, or their Monogram. A face always sits beside the name, so TalkBack skips it. */
@Composable
fun Avatar(friend: Friend, size: Dp = 40.dp, modifier: Modifier = Modifier) {
    LaunchedEffect(friend.id, friend.avatarVersion) { AvatarStore.load(friend.id, friend.avatarVersion) }
    val photo = AvatarStore.image(friend.id, friend.avatarVersion)
    if (photo != null) Image(photo, null, modifier.size(size).clip(CircleShape), contentScale = ContentScale.Crop)
    else Monogram(friend.initials, friend.hue, size, modifier = modifier)
}

/** Your own face: your photo, or your initial. */
@Composable
fun MyFace(size: Dp = 40.dp) {
    val u = Session.user
    if (u?.avatarVersion != null) Avatar(Friend(id = u.id, name = u.displayName ?: "", avatarVersion = u.avatarVersion), size)
    else Monogram((u?.displayName?.takeIf { it.isNotEmpty() } ?: L("You")).take(1).uppercase(), PersonColour.hue("me"), size)
}

/** Little stack of friend faces. */
@Composable
fun FaceStack(people: List<Friend>, size: Dp = 28.dp, max: Int = 3, ring: Color = Theme.ground) {
    OverlapRow(size * 0.32f) {
        for (f in people.take(max)) Box(Modifier.drawWithContent {
            drawContent()
            drawCircle(ring, this.size.width / 2 - 1.dp.toPx(), style = Stroke(2.dp.toPx()))
        }) { Avatar(f, size) }
    }
}

/** A row whose children sit `by` over one another, the later ones on top (`HStack(spacing: -by)`). */
@Composable
fun OverlapRow(by: Dp, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Layout(content, modifier) { ms, c ->
        val ps = ms.map { it.measure(c.copy(minWidth = 0, minHeight = 0)) }
        val o = by.roundToPx()
        val w = (ps.sumOf { it.width } - o * (ps.size - 1).coerceAtLeast(0)).coerceAtLeast(0)
        val h = ps.maxOfOrNull { it.height } ?: 0
        layout(w, h) { var x = 0; ps.forEach { it.place(x, (h - it.height) / 2); x += it.width - o } }
    }
}

/** Any place picture with no photo: the kind's mark, small and fine, in quiet ink on a breath of ink. */
@Composable
fun PlaceTile(experience: Experience, modifier: Modifier = Modifier, corner: Float = 14f, icon: Boolean = true) {
    BoxWithConstraints(modifier.clip(corner(corner)).background(Theme.ground).background(Ember.wash).clearAndSetSemantics { }, Alignment.Center) {
        val side = (minOf(maxWidth, maxHeight) * 0.32f).coerceIn(13.dp, 40.dp)
        if (icon) Icon(painterResource(when (experience) { Experience.Restaurant -> R.drawable.ios_kind_restaurant; Experience.Coffee -> R.drawable.ios_kind_coffee; Experience.Bar -> R.drawable.ios_kind_bar }),
            null, Modifier.size(side), tint = Ember.ink2)
        else Box(Modifier.fillMaxSize())
    }
}

/**
 * A place's whole name, never cut short: it wraps, steps its type down until its longest word fits on a line, and whatever
 * holds it grows. With a `step`, the steps are the title sizes; otherwise 17, 15 and 13.
 */
@Composable
fun FullName(name: String, modifier: Modifier = Modifier, step: TypoStep? = null, weight: FontWeight = FontWeight.SemiBold, color: Color = Ember.ink, align: TextAlign = TextAlign.Start) {
    val styles: List<TextStyle> =
        if (step != null) TypoStep.all.filter { it.size <= step.size }.map { it.style } + scaled(15f, weight, 1.8f)
        else listOf(scaled(17f, weight, 1.8f), scaled(15f, weight, 1.8f), scaled(13f, weight, 1.8f))
    val measurer = rememberTextMeasurer()
    val longest = name.split(Regex("\\s+")).maxByOrNull { it.length } ?: name
    Layout({ styles.forEach { Text(name, style = it, color = color, textAlign = align) } }, modifier.clearAndSetSemantics { contentDescription = name }) { ms, c ->
        val i = if (!c.hasBoundedWidth) 0 else styles.indexOfFirst { measurer.measure(longest, it, softWrap = false, maxLines = 1).size.width <= c.maxWidth }.let { if (it < 0) styles.size - 1 else it }
        val p = ms[i].measure(c.copy(minWidth = 0, minHeight = 0))
        val w = p.width.coerceIn(c.minWidth, c.maxWidth); val h = p.height.coerceAtLeast(c.minHeight)
        layout(w, h) { p.place(when (align) { TextAlign.Center -> (w - p.width) / 2; TextAlign.End -> w - p.width; else -> 0 }, 0) }
    }
}

/** A small ring drawn just inside the edge (`strokeBorder`). */
fun Modifier.ringed(color: Color, width: Dp = 2.dp) = border(width, color, CircleShape)

