package com.adityavaidya.chili.app.year

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import android.content.Context
import android.graphics.Bitmap
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import android.widget.VideoView
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.FileProvider
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.passport.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File

/* "My year on the map" (YearVideo.swift): 15 seconds, 1080 x 1920, for Reels, TikTok and Stories. Pins fade in in the order you went, city by
 * city, the counters tick up, then your Chili card. Fades only. The iPhone draws Apple's map under the pins; Android has no way to take a
 * picture of that map, so this is the iPhone's own version for when the map can't be fetched: the pins on Chili's dark ground. */

class YearVideoPlan(val year: Int, val cities: List<CityStop>, val totalSpots: Int, val totalCities: Int, val totalCountries: Int) {
    class Pin(val lat: Double, val lng: Double, val country: String)
    class CityStop(val name: String, val pins: List<Pin>) {
        /** Where each pin lands: laid out from its coordinates inside the middle band, clear of the title and the counters. */
        val points: List<Pair<Float, Float>> by lazy {
            val la = pins.minOf { it.lat }; val lb = pins.maxOf { it.lat }; val xa = pins.minOf { it.lng }; val xb = pins.maxOf { it.lng }
            pins.map { p -> (200 + (p.lng - xa) / maxOf(0.0001, xb - xa) * 680).toFloat() to (700 + (1 - (p.lat - la) / maxOf(0.0001, lb - la)) * 600).toFloat() }
        }
    }
    companion object {
        /** The year's visits with a map position, by city in the order you first went. At most 6 cities (the ones with most spots) and 30 pins each. */
        fun make(year: Int): YearVideoPlan? {
            val vs = Store.visits.filter { YearVideo.shows(it, year) }.sortedBy { it.visitDate }; if (vs.isEmpty()) return null
            val byCity = LinkedHashMap<String, MutableList<Place>>(); val seen = HashSet<String>()
            for (v in vs) if (seen.add(Outlet.key(v.place))) byCity.getOrPut(v.place.cityKey) { ArrayList() }.add(v.place)
            val keep = byCity.entries.sortedByDescending { it.value.size }.take(6).map { it.key }.toSet()
            return YearVideoPlan(year, byCity.filterKeys { it in keep }.map { (c, ps) -> CityStop(if (c == Facts.nowhere) L("On the road") else c, ps.take(30).map { Pin(it.lat, it.lng, it.country) }) }, seen.size, Facts.cities(vs).size, Store.countryCount(vs))
        }
    }
}

object YearVideo {
    const val width = 1080; const val height = 1920; private const val FPS = 30; private const val SECONDS = 15; private const val END = 11.6
    internal fun shows(v: Visit, year: Int) = !v.isJustMe && v.year == year && (v.place.lat != 0.0 || v.place.lng != 0.0)
    /** Whether there's anything to put on the map this year. */
    fun available(year: Int = Facts.thisYear): Boolean = Store.visits.any { shows(it, year) }

    /** Makes the video and returns the file. `progress` is 0 to 1. */
    suspend fun make(c: Context, plan: YearVideoPlan, end: Bitmap, progress: (Float) -> Unit): File = withContext(Dispatchers.Default) {
        val out = File(File(c.cacheDir, "share").apply { mkdirs() }, "Chili-${plan.year}-on-the-map.mp4"); out.delete()
        val f = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface); setInteger(MediaFormat.KEY_BIT_RATE, 10_000_000); setInteger(MediaFormat.KEY_FRAME_RATE, FPS); setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC); val mux = MediaMuxer(out.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4); var track = -1; var written = 0L; val drawer = Drawer(c, plan, end); val info = MediaCodec.BufferInfo()
        /** Takes what's ready. The frames' own clock is how fast this phone drew them, so each gets its place in the film instead. */
        fun drain(finish: Boolean) {
            while (true) {
                val i = codec.dequeueOutputBuffer(info, if (finish) 10_000 else 0)
                if (i == MediaCodec.INFO_TRY_AGAIN_LATER) { if (finish) continue else return }
                if (i == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) { track = mux.addTrack(codec.outputFormat); mux.start(); continue }
                if (i < 0) continue
                if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) { info.presentationTimeUs = written++ * 1_000_000L / FPS; mux.writeSampleData(track, codec.getOutputBuffer(i)!!, info) }
                codec.releaseOutputBuffer(i, false)
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
            }
        }
        try {
            codec.configure(f, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE); val surface = codec.createInputSurface(); codec.start(); val total = FPS * SECONDS
            for (n in 0 until total) {
                coroutineContext.ensureActive(); val k = surface.lockHardwareCanvas(); try { drawer.draw(k, n / FPS.toDouble()) } finally { surface.unlockCanvasAndPost(k) }
                drain(false); if (n % 10 == 0) progress(n / total.toFloat())
            }
            codec.signalEndOfInputStream(); drain(true); codec.stop(); surface.release(); mux.stop()
        } catch (e: Throwable) { out.delete(); throw e } finally { runCatching { codec.release() }; runCatching { mux.release() } }
        progress(1f); out
    }

    /** One frame: the city's pins fading in in visit order, its name, the counters, and at the end the card. Nothing moves or scales. */
    private class Drawer(c: Context, val plan: YearVideoPlan, val end: Bitmap) {
        private val each = (END - 0.4) / plan.cities.size; private fun start(i: Int) = 0.4 + i * each
        private val p = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG)
        private val big = c.resources.getFont(R.font.bricolage_chili_76); private val mid = android.graphics.Typeface.create("sans-serif-medium", 0)
        private fun ramp(t: Double, from: Double, over: Double) = ((t - from) / over).coerceIn(0.0, 1.0).toFloat()
        private fun text(k: android.graphics.Canvas, s: String, x: Float, y: Float, size: Float, color: Int, alpha: Float, display: Boolean = false) {
            p.typeface = if (display) big else mid; p.textSize = size; p.color = color; p.alpha = (p.alpha * alpha).toInt(); p.letterSpacing = if (display) -0.03f else 0f; val room = width - x - 60; var shown = s
            if (p.measureText(shown) > room) { while (shown.isNotEmpty() && p.measureText("$shown…") > room) shown = shown.dropLast(1); shown += "…" }
            k.drawText(shown, x, y - p.fontMetrics.ascent, p)
        }
        fun draw(k: android.graphics.Canvas, t: Double) {
            k.drawColor(0xFF0B0807.toInt()); val on = plan.cities.indices.lastOrNull { t >= start(it) } ?: 0; val rise = ramp(t, 0.0, 0.5); val swap = if (on > 0) ramp(t, start(on), 0.35) else 1f; var spots = 0; val countries = HashSet<String>()
            for (ci in 0..on) { val stop = plan.cities[ci]; val span = maxOf(0.4, each - 0.6)
                stop.pins.forEachIndexed { i, pin ->
                    val at = start(ci) + 0.25 + span * i / stop.pins.size; if (t < at) return@forEachIndexed
                    spots += 1; if (pin.country.isNotEmpty()) countries += pin.country
                    // The city on screen, and the one before it while it fades out.
                    val a = ramp(t, at, 0.25) * rise * (if (ci == on) swap else if (ci == on - 1) 1 - swap else 0f); if (a <= 0) return@forEachIndexed
                    val (x, y) = stop.points[i]; p.color = 0xFFF0433A.toInt(); p.alpha = (255 * 0.28f * a).toInt(); k.drawCircle(x, y, 34f, p)
                    p.color = 0xFFFFF3E8.toInt(); p.alpha = (255 * a).toInt(); k.drawCircle(x, y, 19f, p); p.color = 0xFFF0433A.toInt(); p.alpha = (255 * a).toInt(); k.drawCircle(x, y, 14f, p)
                }
            }
            val cities = plan.cities.indices.count { t >= start(it) + 0.25 }; val a = ramp(t, 0.2, 0.6) * (1 - ramp(t, END, 0.5))
            if (a > 0) {
                text(k, L("My %@ on the map", "${plan.year}"), 80f, 250f, 46f, 0xFFFFC49A.toInt(), a); text(k, L10n.city(plan.cities[on].name), 80f, 310f, 112f, 0xFFFFF3E8.toInt(), a * swap, true); val y = height - 420f
                listOf(Triple(spots, L("%lld spots", spots), 80f), Triple(minOf(cities, if (plan.totalCities == 0) cities else plan.totalCities), L("%lld cities", cities), 420f), Triple(countries.size, L("%lld countries", countries.size), 740f)).forEach { (n, l, x) ->
                    text(k, "$n", x, y, 132f, 0xFFFF8A5C.toInt(), a, true); text(k, countLabel(l), x + 4, y + 160, 40f, 0xFFFFF3E8.toInt(), a * 0.75f)
                }
            }
            val e = ramp(t, END + 0.2, 0.6); if (e > 0) { p.color = -1; p.alpha = (255 * e).toInt(); k.drawBitmap(end, null, android.graphics.Rect(0, 0, width, height), p) }
        }
    }
}

/** The video's last 3 seconds: the year in three numbers, the Chili card, and where to get the app. */
@Composable
private fun YearVideoEndCard(plan: YearVideoPlan) = CompositionLocalProvider(LocalDark provides true, androidx.compose.material3.LocalContentColor provides Ember.cream) {
    val a = ArchetypeStore.current; val ink = Ember.cream; val first = Session.user?.displayName?.split(" ")?.firstOrNull() ?: ""; val wine = Ember.wine; val red = Ember.ember
    Column(Modifier.size(360.dp, 640.dp).background(HT.char).drawBehind {
        fun soft(c: Color, x: Float, y: Float, r: Float) { drawRect(Brush.radialGradient(listOf(c, c.copy(alpha = 0f)), Offset(x.dp.toPx(), y.dp.toPx()), r.dp.toPx())) }
        soft(red.copy(alpha = 0.32f), 320f, 130f, 270f); soft(wine.copy(alpha = 0.3f), 10f, 670f, 260f)
    }.padding(horizontal = 28.dp).padding(top = 90.dp, bottom = 130.dp), Arrangement.spacedBy(18.dp, Alignment.CenterVertically)) {
        FitText(L("My %@ on Chili", "${plan.year}"), big(38f, -1f).copy(brush = Ember.hotNight)); Text(listOf(L("%lld spots", plan.totalSpots), L("%lld cities", plan.totalCities), L("%lld countries", plan.totalCountries)).joinToString(" · "), style = plain(17f, FontWeight.SemiBold), color = ink.copy(alpha = 0.8f))
        if (a != null) MyCard(a, Modifier.padding(vertical = 10.dp).width(185.dp), first, plan.totalSpots) else Text("chili", Modifier.padding(vertical = 20.dp), style = big(96f, -3f))
        Column(Modifier.fillMaxWidth().background(Ember.ember.copy(alpha = 0.16f), corner(18f)).border(1.dp, Ember.ember.copy(alpha = 0.45f), corner(18f)).padding(16.dp), Arrangement.spacedBy(4.dp)) {
            Text(L("Get Chili on the App Store"), style = big(24f)); FitText(ShareLinks.appStore(ShareLinks.Source.Story).substringAfter("://"), plain(13f), color = ink.copy(alpha = 0.6f), minScale = 0.6f)
        }
    }
}

/** Making it: progress, then the video to watch, and a button to share it. Seen first, then shared. */
@Composable
fun YearVideoSheet(show: Boolean, year: Int, close: () -> Unit) = Sheet(show, close) {
    val context = LocalContext.current; val feel = rememberFeel(); val plan = remember { YearVideoPlan.make(year) }; var progress by remember { mutableFloatStateOf(0f) }; var file by remember { mutableStateOf<File?>(null) }; var failure by remember { mutableStateOf<String?>(null) }; var tries by remember { mutableIntStateOf(0) }
    val shoot = rememberShot(360, 640) { if (plan != null) YearVideoEndCard(plan) }
    LaunchedEffect(tries) {
        failure = null; progress = 0f; if (plan == null) { failure = L("Log a spot this year first, then there's a map to show."); return@LaunchedEffect }
        if (ArchetypeStore.current == null) ArchetypeStore.load(); withFrameNanos {}; withFrameNanos {}
        try { file = YearVideo.make(context, plan, shoot()!!) { progress = it }; feel(Feel.Success) } catch (e: CancellationException) { throw e } catch (_: Throwable) { failure = L("Couldn't make the video. Try again.") }
    }
    Column(Modifier.fillMaxSize().padding(horizontal = Theme.margin.dp).padding(bottom = 16.dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp)) {
        SheetBar("")
        Text(if (file == null) L("Drawing your year on the map") else L("Your video is ready"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        Text(L("15 seconds, every city in the order you went, ending on your Chili card. Made for Reels, TikTok and Stories."), style = Typo.subheadline, color = Ember.ink2)
        // The video in its own shape, the same size while it's being drawn, so nothing jumps when it's done.
        Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) { Box(Modifier.aspectRatio(9 / 16f, matchHeightConstraintsFirst = true).clip(corner(Corner.card)).background(Color.Black), Alignment.Center) {
            val f = file; val wrong = failure; val making = L("Making your video"); val part = "${(progress * 100).toInt()}%"
            if (f != null) Film(f) else if (wrong != null) Text(wrong, Modifier.padding(24.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Color.White, textAlign = TextAlign.Center)
            else Box(Modifier.padding(horizontal = 32.dp).fillMaxWidth().height(4.dp).background(Color.White.copy(alpha = 0.2f), Capsule).semantics { contentDescription = making; stateDescription = part }) { Box(Modifier.fillMaxWidth(progress.coerceIn(0.01f, 1f)).fillMaxHeight().background(Ember.ember, Capsule)) }
        } }
        if (failure != null) EmberButton(L("Try again")) { tries += 1 }
        else EmberButton(L("Share video"), icon = "square.and.arrow.up", enabled = file != null) { file?.let { RichShare.file(context, FileProvider.getUriForFile(context, context.packageName + ".files", it), "video/mp4", ShareWhat.hottakes) } }
    }
}
/** Going round and round, with no sound of its own, so music that's playing carries on. */
@Composable
private fun Film(file: File) { val still = LocalReduceMotion.current; AndroidView({ c -> VideoView(c).apply {
    if (android.os.Build.VERSION.SDK_INT >= 26) setAudioFocusRequest(android.media.AudioManager.AUDIOFOCUS_NONE); setZOrderMediaOverlay(true); setVideoPath(file.path); setOnPreparedListener { it.isLooping = true; if (!still) start() else seekTo(1) }; setOnClickListener { if (isPlaying) pause() else start() }
} }, Modifier.fillMaxSize(), onRelease = { it.stopPlayback() }) }
