package com.adityavaidya.chili.kit.art

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.widget.MediaController
import android.widget.VideoView
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Photos
import com.adityavaidya.chili.core.Videos
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.abs

// A visit's photos and videos: a swipeable strip, and a full-screen viewer that swipes across all of them (VisitView.swift, MediaFetch).

/** One photo or video on a visit: a file on this phone, or a link (a friend's, from the server). */
data class MediaItem(val id: String, val kind: Kind, val file: String? = null, val url: String? = null) {
    enum class Kind { Photo, Video }
    companion object {
        /** Your own visit's photos, in the order you added them. */
        fun of(v: Visit): List<MediaItem> = v.photoFiles.map { MediaItem(it, Kind.Photo, file = it) } + v.videoFiles.map { MediaItem(it, Kind.Video, url = File(Videos.root, it).path) }
    }
}

/** Media from our server needs the sign-in; a signed link from storage doesn't. */
object MediaFetch {
    fun resolve(s: String): String? = if (s.startsWith("/")) AppConfig.apiBase.trimEnd('/') + s else s.takeIf { it.startsWith("http") }
    fun needsAuth(url: String) = url.startsWith("http") && Uri.parse(url).host == Uri.parse(AppConfig.apiBase).host
    fun headers(url: String): Map<String, String> = Api.token?.takeIf { needsAuth(url) }?.let { mapOf("Authorization" to "Bearer $it") } ?: emptyMap()
    suspend fun data(url: String): ByteArray? = withContext(Dispatchers.IO) {
        runCatching {
            if (!url.startsWith("http")) return@runCatching File(url).readBytes()
            val c = java.net.URL(url).openConnection() as java.net.HttpURLConnection
            c.connectTimeout = 30_000; c.readTimeout = 30_000
            headers(url).forEach { (k, v) -> c.setRequestProperty(k, v) }
            try { if (c.responseCode == 200) c.inputStream.use { it.readBytes() } else null } finally { c.disconnect() }
        }.getOrNull()
    }

    private val kept = object : android.util.LruCache<String, Bitmap>(48 * 1024 * 1024) { override fun sizeOf(k: String, b: Bitmap) = b.allocationByteCount }
    fun ready(m: MediaItem, side: Int): Bitmap? = kept.get("${m.id}|$side")
    /** The photo, or a video's first frame. */
    suspend fun picture(m: MediaItem, side: Int): Bitmap? = ready(m, side) ?: withContext(Dispatchers.IO) {
        runCatching {
            if (m.kind == MediaItem.Kind.Photo) {
                val b = m.file?.let { Photos.file(it).takeIf(File::exists)?.readBytes() } ?: m.url?.let { data(it) } ?: return@runCatching null
                decode(b, side)
            } else m.url?.let { u ->
                val r = MediaMetadataRetriever()
                try { if (u.startsWith("http")) r.setDataSource(u, headers(u)) else r.setDataSource(u); r.getFrameAtTime(0) } finally { r.release() }
            }
        }.getOrNull()
    }?.also { kept.put("${m.id}|$side", it) }

    /** No bigger than it's shown, and the right way up. */
    fun decode(b: ByteArray, side: Int): Bitmap? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(b, 0, b.size, o)
        var n = 1
        while (maxOf(o.outWidth, o.outHeight) / (n * 2) >= side) n *= 2
        val p = BitmapFactory.decodeByteArray(b, 0, b.size, BitmapFactory.Options().apply { inSampleSize = n }) ?: return null
        val turn = runCatching { android.media.ExifInterface(b.inputStream()).rotationDegrees() }.getOrDefault(0)
        return if (turn == 0) p else Bitmap.createBitmap(p, 0, 0, p.width, p.height, android.graphics.Matrix().apply { postRotate(turn.toFloat()) }, true)
    }
    private fun android.media.ExifInterface.rotationDegrees() = when (getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) { 3 -> 180; 6 -> 90; 8 -> 270; else -> 0 }
}

/** The picture for a photo or a video's first frame, from this phone or the server. A quiet wash until it's in, no spinner. */
@Composable
fun MediaPicture(item: MediaItem, modifier: Modifier = Modifier, fill: Boolean = true, maxSide: Int = 1600) {
    var image by remember(item.id) { mutableStateOf<ImageBitmap?>(MediaFetch.ready(item, maxSide)?.asImageBitmap()) }
    LaunchedEffect(item.id) { if (image == null) image = MediaFetch.picture(item, maxSide)?.asImageBitmap() }
    val i = image
    if (i != null) Image(i, null, modifier.fillMaxSize(), contentScale = if (fill) ContentScale.Crop else ContentScale.Fit)
    else Box(modifier.fillMaxSize().background(Ember.ink.copy(alpha = 0.06f)))
}

/** Page dots for a strip of photos: the current one a little wider. Quiet white on imagery. */
@Composable
fun PageDots(count: Int, page: Int, modifier: Modifier = Modifier) {
    Row(modifier.background(Color.Black.copy(alpha = 0.25f), Capsule).padding(8.dp).clearAndSetSemantics { contentDescription = L("Photo %lld of %lld", page + 1, count) }, Arrangement.spacedBy(4.dp)) {
        repeat(count) { i ->
            val w by animateDpAsState(if (i == page) 16.dp else 6.dp, Weight.fade(), label = "dot")
            Box(Modifier.size(w, 6.dp).background(Color.White.copy(alpha = if (i == page) 1f else 0.5f), Capsule))
        }
    }
}

/** A visit's photos and videos, full width: swipe through them, tap one to open it full screen. */
@Composable
fun MediaCarousel(items: List<MediaItem>, modifier: Modifier = Modifier, height: Dp = 340.dp, onOpen: (Int) -> Unit) {
    val pager = rememberPagerState { items.size }; val c = LocalContext.current
    var was by remember { mutableIntStateOf(0) }
    LaunchedEffect(pager.currentPage) { if (pager.currentPage != was) { was = pager.currentPage; Haptics.play(c, Feel.Selection) } }
    Box(modifier.fillMaxWidth().height(height)) {
        HorizontalPager(pager, Modifier.fillMaxSize(), key = { items[it].id }) { i ->
            val m = items[i]
            Box(Modifier.fillMaxSize().clipToBounds().pressable(feel = Feel.Selection, shrink = false) { onOpen(i) }.semantics { contentDescription = if (m.kind == MediaItem.Kind.Video) L("Video") else L("Photo") }, Alignment.Center) {
                MediaPicture(m)
                if (m.kind == MediaItem.Kind.Video) PlayMark()
            }
        }
        if (items.size > 1) PageDots(items.size, pager.currentPage, Modifier.align(Alignment.BottomCenter).padding(bottom = 12.dp))
    }
}

/** The play button on a video's first frame. */
@Composable
fun PlayMark(size: Dp = 56.dp) {
    Box(Modifier.size(size).background(Color.Black.copy(alpha = 0.4f), CircleShape), Alignment.Center) { Icon(sf("play.fill"), null, Modifier.size(size * 0.45f), tint = Color.White) }
}

/** Every photo and video on a visit, full screen on black. Swipe sideways for the next one, pinch or double-tap to zoom a photo, swipe down to close. */
@Composable
fun MediaViewer(items: List<MediaItem>, start: Int?, onDismiss: () -> Unit) {
    var last by remember { mutableIntStateOf(0) }
    if (start != null) last = start
    FullCover(start != null, onDismiss) {
        val pager = rememberPagerState(last.coerceIn(0, maxOf(0, items.size - 1))) { items.size }
        var drop by remember { mutableFloatStateOf(0f) }; var zoomed by remember { mutableStateOf(false) }; val c = LocalContext.current
        LaunchedEffect(pager.currentPage) { zoomed = false; drop = 0f }
        Box(Modifier.fillMaxSize().background(Color.Black)) {
            HorizontalPager(pager, Modifier.fillMaxSize(), userScrollEnabled = !zoomed, key = { items[it].id }) { i ->
                val m = items[i]
                // Below Close and the count: a player's own buttons sit in its corners, right where those are.
                if (m.kind == MediaItem.Kind.Video) Box(Modifier.fillMaxSize().statusBarsPadding().padding(top = 60.dp)) { VideoPage(m, pager.currentPage == i) }
                else ZoomPhoto(m, { zoomed = it }, { drop = it }) { Haptics.play(c, Feel.Light); onDismiss() }
            }
            Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = 16.dp).padding(top = 8.dp).alpha(if (drop > 0) (1 - drop / 150).coerceAtLeast(0f) else 1f), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                IconCircle("xmark", L("Close"), size = 44.dp, overImagery = true) { onDismiss() }
                if (items.size > 1) Text(L("%lld of %lld", pager.currentPage + 1, items.size), Modifier.background(Color.Black.copy(alpha = 0.35f), Capsule).padding(horizontal = 12.dp, vertical = 8.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Color.White)
            }
        }
    }
}

/** One full-screen photo you can pinch, pan and double-tap. Pulled down when it isn't zoomed, it closes. */
@Composable
private fun ZoomPhoto(item: MediaItem, onZoom: (Boolean) -> Unit, onPull: (Float) -> Unit, onDismiss: () -> Unit) {
    var image by remember(item.id) { mutableStateOf<ImageBitmap?>(null) }
    LaunchedEffect(item.id) { image = MediaFetch.picture(item, 2400)?.asImageBitmap() }
    val i = image ?: run { Box(Modifier.fillMaxSize(), Alignment.Center) { Spinner(color = Color.White) }; return }
    val zoom = remember { Animatable(1f) }; val x = remember { Animatable(0f) }; val y = remember { Animatable(0f) }; val scope = rememberCoroutineScope(); val c = LocalContext.current
    Image(i, L("Photo"), Modifier.fillMaxSize()
        .pointerInput(Unit) {
            detectTapGestures(onDoubleTap = { p ->
                Haptics.play(c, Feel.Light)
                val to = if (zoom.value > 1.01f) 1f else 2.5f
                onZoom(to > 1f)
                scope.launch { zoom.animateTo(to, Weight.settle()) }
                scope.launch { x.animateTo(if (to > 1f) (size.width / 2f - p.x) * (to - 1) else 0f, Weight.settle()) }
                scope.launch { y.animateTo(if (to > 1f) (size.height / 2f - p.y) * (to - 1) else 0f, Weight.settle()) }
            })
        }
        .pointerInput(Unit) {
            awaitEachGesture {
                awaitFirstDown(requireUnconsumed = false)
                var pull = 0f; var side = 0f; var pulling = false
                do {
                    val e = awaitPointerEvent()
                    val z = e.calculateZoom(); val pan = e.calculatePan(); val two = e.changes.size > 1
                    if (two || zoom.value > 1.01f) {
                        val to = (zoom.value * z).coerceIn(1f, 4f)
                        val at = e.calculateCentroid().takeIf { it != Offset.Unspecified } ?: Offset(size.width / 2f, size.height / 2f)
                        val mx = size.width * (to - 1) / 2; val my = size.height * (to - 1) / 2
                        val nx = (x.value + pan.x + (size.width / 2f - at.x) * (to - zoom.value)).coerceIn(-mx, mx); val ny = (y.value + pan.y + (size.height / 2f - at.y) * (to - zoom.value)).coerceIn(-my, my)
                        scope.launch { zoom.snapTo(to); x.snapTo(nx); y.snapTo(ny) }
                        onZoom(to > 1.01f)
                        e.changes.forEach { if (it.positionChanged()) it.consume() }
                    } else {
                        side += pan.x; pull += pan.y
                        if (!pulling && pull > viewConfiguration.touchSlop && pull > abs(side) * 1.5f) pulling = true
                        if (pulling) { val at = maxOf(0f, pull); scope.launch { y.snapTo(at) }; onPull(at / density); e.changes.forEach { it.consume() } }
                    }
                } while (e.changes.any { it.pressed })
                if (pulling) { if (pull / density > 110) onDismiss() else { onPull(0f); scope.launch { y.animateTo(0f, Weight.settle()) } } }
            }
        }
        .graphicsLayer { scaleX = zoom.value; scaleY = zoom.value; translationX = x.value; translationY = y.value }, contentScale = ContentScale.Fit)
}

/** One full-screen video: plays when you land on it, pauses when you swipe away. Until it moves you see its first frame. */
@Composable
private fun VideoPage(item: MediaItem, active: Boolean) {
    var view by remember { mutableStateOf<VideoView?>(null) }; var moving by remember { mutableStateOf(false) }
    LaunchedEffect(active, view) { val v = view ?: return@LaunchedEffect; if (active) v.start() else v.pause() }
    LaunchedEffect(view) { while (!moving) { if ((view?.currentPosition ?: 0) > 50) moving = true; delay(100) } }
    Box(Modifier.fillMaxSize().semantics { contentDescription = L("Video") }, Alignment.Center) {
        AndroidView({ c ->
            VideoView(c).apply {
                val u = item.url ?: ""
                setMediaController(MediaController(c).also { it.setAnchorView(this) })
                setOnErrorListener { _, _, _ -> moving = true; false }
                if (u.startsWith("http")) setVideoURI(Uri.parse(u), MediaFetch.headers(u)) else setVideoPath(u)
                view = this
            }
        }, onRelease = { it.stopPlayback() })
        if (!moving) Box(Modifier.fillMaxSize().background(Color.Black), Alignment.Center) {
            MediaPicture(item, fill = false)
            Box(Modifier.background(Color.Black.copy(alpha = 0.4f), CircleShape).padding(16.dp)) { Spinner(color = Color.White) }
        }
    }
}
