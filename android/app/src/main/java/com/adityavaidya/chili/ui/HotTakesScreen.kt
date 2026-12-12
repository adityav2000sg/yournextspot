package com.adityavaidya.chili.ui

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.R
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.cityKey
import com.adityavaidya.chili.data.cityName
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.time.LocalDate
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale

// Chili Hot Takes, like Wrapped.swift: your year in restaurants, cafés and bars, as tap-through stories. Night
// colours in both modes, every slide its own shape, then the poster to share.

data class HotTakesData(
    val year: Int, val visits: Int, val spots: Int, val firstTimers: Int,
    val topCuisine: Pair<String, Int>?, val number1: Triple<PlaceDto, Int, Verdict>?,
    val cities: List<Triple<String, String, Int>>, val moment: Pair<String, Int>?, val month: Pair<String, Int>?,
    val obsessed: Int, val critic: String, val crew: Pair<String, Int>?, val split: List<Pair<Experience, Int>>,
    val top3: List<Triple<PlaceDto, Int, Verdict>>, val months: List<Int>, val verdicts: List<Int>,
) {
    companion object {
        fun make(all: List<VisitDto>, year: Int): HotTakesData {
            val vs = all.filter { it.date.year == year }
            val spotIds = vs.map { Outlet.key(it.place) }.toSet()
            val before = all.filter { it.date.year < year }.map { Outlet.key(it.place) }.toSet()
            fun <K> top(keys: List<K>) = keys.groupingBy { it }.eachCount().maxByOrNull { it.value }?.toPair()
            val byPlace = vs.groupBy { Outlet.key(it.place) }
            val n1 = byPlace.values.maxWithOrNull(compareBy<List<VisitDto>>({ it.size }, { g -> g.maxOf { it.verdict } }, { g -> g.maxOf { it.visitDate } }).thenByDescending { it.first().place.name })
            val number1 = n1?.let { g -> Triple(g.maxBy { it.visitDate }.place, g.size, Verdict.of(g.maxOf { it.verdict })) }
            val cities = vs.filter { it.place.cityKey != "Elsewhere" }.groupBy { it.place.cityKey }
                .map { (k, l) -> Triple(k, flagOf(l.first().place.country.orEmpty()), l.map { Outlet.key(it.place) }.toSet().size) }
                .sortedWith(compareByDescending<Triple<String, String, Int>> { it.third }.thenBy { it.first })
            val moment = top(vs.mapNotNull { it.moment?.takeIf { m -> m.isNotEmpty() } })
            val month = top(vs.map { it.date.monthValue })
            val obsessed = vs.count { it.rating == Verdict.Obsessed }
            val share = if (vs.isEmpty()) 0.0 else obsessed.toDouble() / vs.size
            val critic = if (share > 0.4) "The hype machine" else if (share > 0.15) "The fair judge" else if (obsessed > 0) "The tough crowd" else "The unimpressed"
            val top3 = byPlace.values.map { g -> Triple(g.maxBy { it.visitDate }.place, g.size, Verdict.of(g.maxOf { it.verdict })) }
                .sortedWith(compareByDescending<Triple<PlaceDto, Int, Verdict>> { it.third.value }.thenByDescending { it.second }.thenBy { it.first.name }).take(3)
            return HotTakesData(
                year, vs.size, spotIds.size, (spotIds - before).size,
                top(vs.mapNotNull { if (it.place.kind == Experience.Restaurant) it.place.realCuisine else null }),
                number1, cities,
                moment?.let { it.first to Math.round(it.second * 100.0 / maxOf(1, vs.size)).toInt() },
                month?.let { Month.of(it.first).getDisplayName(TextStyle.FULL_STANDALONE, Locale.getDefault()) to it.second },
                obsessed, critic, top(vs.flatMap { it.withNames }),
                Experience.entries.map { e -> e to vs.count { it.place.kind == e } },
                top3, (1..12).map { m -> vs.count { it.date.monthValue == m } },
                (1..5).map { r -> vs.count { it.verdict == r } },
            )
        }
    }
}

private fun flagOf(cc: String): String {
    val c = cc.uppercase()
    if (c.length != 2 || !c.all { it in 'A'..'Z' }) return ""
    return String(Character.toChars(0x1F1E6 + (c[0] - 'A'))) + String(Character.toChars(0x1F1E6 + (c[1] - 'A')))
}

private object HT {
    val char = Color(0xFF0B0807)
    val cream = Color(0xFFFFF3E8)
    val cream2 = Color(0xFFFFF3E8).copy(alpha = 0.62f)
    val kicker = Color(0xFFFF9A6E)
    val saffron = Color(0xFFFFC46B)
    val line = Color.White.copy(alpha = 0.12f)
    fun kind(e: Experience) = when (e) { Experience.Restaurant -> Color(0xFFF0433A); Experience.Coffee -> Color(0xFFF2A93B); Experience.Bar -> Color(0xFFB6F03C) }
}

/** A soft ember light behind a slide, breathing slowly. `at` is a point in 0..1 of the screen. */
@Composable
private fun Glow(at: Offset, color: Color = Ember.ember, radius: Float = 520f, strength: Float = 0.6f) {
    val b by rememberInfiniteTransition(label = "glow").animateFloat(0.97f, 1.07f, infiniteRepeatable(tween(3400), RepeatMode.Reverse), label = "g")
    Box(Modifier.fillMaxSize().drawWithContent {
        val c = Offset(size.width * at.x, size.height * at.y)
        val r = radius * density * b
        drawRect(Brush.radialGradient(0f to color.copy(alpha = strength), 0.45f to color.copy(alpha = strength * 0.32f), 1f to color.copy(alpha = 0f), center = c, radius = r))
    })
}

private class Slide(val backdrop: @Composable () -> Unit, val content: @Composable () -> Unit)

@Composable
fun HotTakesScreen(nav: Nav, startSlide: Int? = null) {
    val visits = ChiliApp.store.visits.value
    val year = LocalDate.now().year
    val d = remember { HotTakesData.make(visits, year) }
    var index by remember { mutableIntStateOf(startSlide ?: 0) }
    var paused by remember { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    val slides = remember(d) { slides(d) }
    BackHandler { nav.pop() }
    fun go(step: Int) {
        val n = index + step
        if (n >= slides.size) { nav.pop(); return }
        index = maxOf(0, n)
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }
    // The story clock: six seconds a slide, held while pressed. A pinned slide (for screenshots) never moves.
    var progress by remember { mutableFloatStateOf(0f) }
    LaunchedEffect(index) {
        progress = 0f
        if (startSlide != null) { progress = 0.5f; return@LaunchedEffect }
        while (progress < 1f) { delay(50); if (!paused) progress += 0.05f / 6f }
        if (index < slides.size - 1) index += 1
    }
    CompositionLocalProvider(LocalEmber provides Ember.Night) {
        Box(Modifier.fillMaxSize().background(HT.char)) {
            AnimatedContent(index, transitionSpec = { (fadeIn(tween(350)) + scaleIn(initialScale = 0.96f)) togetherWith fadeOut(tween(250)) }, label = "slide") { i ->
                Box(Modifier.fillMaxSize()) {
                    slides[i].backdrop()
                    Box(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = 26.dp)) { slides[i].content() }
                }
            }
            // Tap left to go back, right to go on. Hold to pause.
            Row(Modifier.fillMaxSize()) {
                Box(Modifier.weight(1f).fillMaxHeight().pointerInput(Unit) { detectTapGestures(onPress = { paused = true; tryAwaitRelease(); paused = false }, onTap = { go(-1) }) })
                Box(Modifier.weight(2f).fillMaxHeight().pointerInput(Unit) { detectTapGestures(onPress = { paused = true; tryAwaitRelease(); paused = false }, onTap = { go(1) }) })
            }
            Column(Modifier.statusBarsPadding().padding(horizontal = 16.dp).padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    slides.indices.forEach { i ->
                        BoxWithConstraints(Modifier.weight(1f).height(3.dp).clip(RoundedCornerShape(50)).background(HT.cream.copy(alpha = 0.25f))) {
                            Box(Modifier.width(maxWidth * (if (i < index) 1f else if (i == index) progress else 0f)).fillMaxHeight().background(HT.cream))
                        }
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text("Chili Hot Takes", style = display(19f, -0.5f), color = HT.cream, modifier = Modifier.weight(1f))
                    Box(Modifier.size(40.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.12f)).press({ nav.pop() }, scale = 0.9f), contentAlignment = Alignment.Center) {
                        Icon(Icons.Filled.Close, "Close", tint = HT.cream, modifier = Modifier.size(18.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun Kick(text: String, color: Color = HT.kicker) = Text(text, style = Typo.sys(16f, FontWeight.SemiBold), color = color)

@Composable
private fun HotBig(text: String, size: Float, tracking: Float, modifier: Modifier = Modifier) =
    FitText(text, display(size, tracking).copy(brush = Ember.hotNight, shadow = Shadow(Ember.ember.copy(alpha = 0.5f), blurRadius = 60f)), modifier, minScale = 0.45f)

@Composable
private fun SlideColumn(gap: Dp = 8.dp, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(gap)) {
        Spacer(Modifier.weight(1f))
        content()
        Spacer(Modifier.weight(2f))
    }
}

private fun slides(d: HotTakesData): List<Slide> {
    val out = mutableListOf<Slide>()
    // 1. The year, rising out of the glow.
    out += Slide({ Glow(Offset(0.5f, 1f), radius = 620f, strength = 0.85f); Glow(Offset(0.9f, 1f), HT.saffron, 320f, 0.4f) }) {
        SlideColumn(0.dp) {
            Text("Your", style = display(40f, -1.2f), color = HT.cream)
            HotBig(d.year.toString(), 168f, -7f)
            Text("in restaurants, cafés and bars.", style = display(30f, -0.9f), color = HT.cream)
            Text("Tap through. No skipping the good bits.", style = Typo.body, color = HT.cream2, modifier = Modifier.padding(top = 16.dp))
        }
    }
    // 2. How often you went out, and where it went.
    out += Slide({ Glow(Offset(0f, 0f), radius = 560f, strength = 0.5f) }) {
        SlideColumn {
            Kick("This year you went out")
            HotBig("${d.visits}", 170f, -6f)
            Text("times, to ${d.spots} different ${if (d.spots == 1) "spot" else "spots"}.", style = display(30f, -0.9f), color = HT.cream)
            if (d.firstTimers > 0) Text("${d.firstTimers} of them brand new to you. Adventurous.", style = Typo.body, color = HT.cream2)
            Split(d.split, Modifier.padding(top = 28.dp))
        }
    }
    // 3. Cuisine of the year, on the ember band. Only once it's a habit.
    d.topCuisine?.takeIf { it.second >= 2 }?.let { (name, n) ->
        out += Slide({ Box(Modifier.fillMaxSize().background(Ember.band)); Glow(Offset(1f, 0f), HT.saffron, 420f, 0.28f) }) {
            SlideColumn(12.dp) {
                Kick("Cuisine of the year", Color(0xFFFFC49A))
                FitText(name, display(92f, -3.5f), color = HT.cream, maxLines = 2, minScale = 0.45f)
                Text(if (n >= 5) "$n times. At this point it's a personality trait." else "$n times. A pattern is forming.", style = display(24f, -0.6f), color = HT.cream.copy(alpha = 0.85f))
            }
        }
    }
    // 4. Your number one: its photo, full bleed, and a hot 1.
    d.number1?.let { (p, n, r) ->
        out += Slide({
            BoxWithConstraints(Modifier.fillMaxSize()) {
                val h = maxHeight * 0.64f
                PlaceThumb(p, Modifier.fillMaxWidth().height(h), corner = 0.dp, hero = true, big = true)
                Box(Modifier.fillMaxWidth().height(h).background(Brush.verticalGradient(0f to HT.char.copy(alpha = 0.6f), 0.24f to Color.Transparent, 0.5f to Color.Transparent, 1f to HT.char)))
                Glow(Offset(0.5f, 1f), radius = 420f, strength = 0.55f)
            }
        }) {
            Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Spacer(Modifier.weight(1f))
                Kick("Your number one")
                Text("1", style = display(180f, -6f).copy(brush = Ember.hotNight, shadow = Shadow(Ember.ember.copy(alpha = 0.55f), blurRadius = 60f), lineHeight = androidx.compose.ui.unit.TextUnit(160f, androidx.compose.ui.unit.TextUnitType.Sp)))
                FitText(p.name, display(44f, -1.4f), color = HT.cream, maxLines = 2, minScale = 0.6f)
                Text(if (n > 1) "$n visits and still ${r.word.lowercase()}. Loyal." else "Rated ${r.word.lowercase()}. Go back soon.", style = Typo.body, color = HT.cream2)
                Spacer(Modifier.height(90.dp))
            }
        }
    }
    // 5. Your world: a league of cities.
    if (d.cities.isNotEmpty()) out += Slide({ Glow(Offset(1f, 0f), radius = 480f, strength = 0.4f); Glow(Offset(0f, 1f), HT.saffron, 360f, 0.18f) }) {
        SlideColumn(0.dp) {
            Kick("Your world")
            Text(if (d.cities.size == 1) "One city, thoroughly eaten." else "${d.cities.size} cities, eaten and drunk.", style = display(40f, -1.3f), color = HT.cream, modifier = Modifier.padding(top = 6.dp, bottom = 18.dp))
            val most = maxOf(1, d.cities.maxOf { it.third })
            d.cities.take(5).forEachIndexed { i, (name, flag, n) ->
                Column(Modifier.padding(vertical = 14.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Row(verticalAlignment = Alignment.Bottom) {
                        Text(listOf(flag, name).filter { it.isNotEmpty() }.joinToString(" "), style = display(26f, -0.7f), color = HT.cream, maxLines = 1, modifier = Modifier.weight(1f))
                        Text("$n", style = display(26f).copy(brush = Ember.hotNight))
                    }
                    BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.08f))) {
                        Box(Modifier.width(maxOf(8.dp, maxWidth * (n.toFloat() / most))).fillMaxHeight().clip(RoundedCornerShape(50)).background(Ember.fill))
                    }
                }
                if (i < minOf(5, d.cities.size) - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(HT.line))
            }
        }
    }
    // 6. When you go: the moment, and the year as twelve bars.
    d.moment?.let { (name, share) ->
        out += Slide({ Glow(Offset(1f, 0f), HT.saffron, 520f, 0.42f) }) {
            SlideColumn(6.dp) {
                Kick("Peak hunger")
                Text("You're a", style = display(34f, -1f), color = HT.cream)
                HotBig(name.lowercase(), 96f, -4f)
                Text("person. $share% of your outings.", style = display(28f, -0.8f), color = HT.cream)
                if (d.months.any { it > 0 }) {
                    Months(d.months, Modifier.padding(top = 30.dp))
                    d.month?.let { (m, n) -> Text("$m was your hungriest month, with $n ${if (n == 1) "visit" else "visits"}.", style = Typo.body, color = HT.cream2, modifier = Modifier.padding(top = 8.dp)) }
                }
            }
        }
    }
    // 7. Critic type, with every verdict you gave as one heat bar.
    out += Slide({ Glow(Offset(0.5f, 1f), Ember.wine, 560f, 0.9f) }) {
        SlideColumn(10.dp) {
            Kick("Critic type")
            FitText(d.critic + ".", display(58f, -2f), color = HT.cream, maxLines = 2, minScale = 0.6f)
            if (d.verdicts.any { it > 0 }) Verdicts(d.verdicts, Modifier.padding(top = 20.dp))
            Text(if (d.obsessed == 0) "Nothing made you Obsessed this year. Next year, surely." else "${d.obsessed} ${if (d.obsessed == 1) "spot" else "spots"} made you Obsessed. They should frame that.",
                style = Typo.body, color = HT.cream2, modifier = Modifier.padding(top = 12.dp))
            d.crew?.let { (name, n) ->
                Column(Modifier.padding(top = 22.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Kick("Partner in crime")
                    Text(name, style = display(30f, -0.9f), color = HT.cream)
                    Text("$n ${if (n == 1) "outing" else "outings"} together.", style = Typo.body, color = HT.cream2)
                }
            }
        }
    }
    // 8. The poster to share.
    out += Slide({ Box(Modifier.fillMaxSize().background(Ember.band)); Glow(Offset(0.5f, 0f), Ember.ember, 460f, 0.4f) }) { PosterSlide(d) }
    return out
}

@Composable
private fun PosterSlide(d: HotTakesData) {
    val context = LocalContext.current
    val layer = rememberGraphicsLayer()
    val scope = rememberCoroutineScope()
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterVertically)) {
        // The preview is the share card itself, at its own 9:16 shape, scaled down.
        Box(Modifier.size(270.dp, 480.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.requiredSize(360.dp, 640.dp).scale(0.75f).drawWithContent { layer.record { this@drawWithContent.drawContent() }; drawLayer(layer) }) {
                if (d.top3.isEmpty()) FactsCard(d) else SummaryCard(d)
            }
        }
        Row(
            Modifier.fillMaxWidth().heightIn(min = 54.dp).clip(RoundedCornerShape(50)).background(HT.cream).press({
                scope.launch {
                    val bmp = layer.toImageBitmap().asAndroidBitmap()
                    val dir = File(context.cacheDir, "export").apply { mkdirs() }
                    val f = File(dir, "chili-hot-takes-${d.year}.png")
                    f.outputStream().use { bmp.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", f)
                    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("image/png").putExtra(Intent.EXTRA_STREAM, uri)
                        .putExtra(Intent.EXTRA_TEXT, "My ${d.year} in spots, on Chili").addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null))
                }
            }),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center,
        ) {
            Icon(Icons.Filled.IosShare, null, tint = Color(0xFF5A0A16), modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text("Share my year", style = Typo.sys(17f, FontWeight.SemiBold), color = Color(0xFF5A0A16))
        }
    }
}

@Composable
private fun CardBackground(content: @Composable () -> Unit) {
    Box(Modifier.fillMaxSize().clip(RoundedCornerShape(28.dp)).background(HT.char).drawWithContent {
        drawRect(Brush.radialGradient(0f to Ember.ember.copy(alpha = 0.55f), 0.45f to Ember.wine.copy(alpha = 0.35f), 1f to Color.Transparent, center = Offset(size.width * 0.85f, 0f), radius = 460f * density))
        drawContent()
    }) { content() }
}

@Composable
private fun CardTop(year: Int) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Image(painterResource(R.drawable.chili_logo), null, Modifier.size(30.dp).clip(RoundedCornerShape(7.dp)))
        Text("Chili Hot Takes", style = display(18f), color = HT.cream, modifier = Modifier.weight(1f))
        Text("$year", style = display(20f).copy(brush = Ember.hotNight))
    }
}

/** The poster that gets shared: story-sized, char with an ember glow, your top three as big ranked rows. */
@Composable
private fun SummaryCard(d: HotTakesData) {
    CardBackground {
        Column(Modifier.fillMaxSize().padding(26.dp)) {
            CardTop(d.year)
            Spacer(Modifier.weight(1f))
            Text(if (d.top3.size > 1) "My top ${if (d.top3.size == 2) "two" else "three"}" else "My number one", style = display(42f, -1.4f), color = HT.cream)
            Text("of ${d.year}", style = display(42f, -1.4f).copy(brush = Ember.hotNight))
            Spacer(Modifier.weight(1.2f))
            d.top3.forEachIndexed { i, (p, n, r) ->
                Row(Modifier.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text("${i + 1}", style = display(if (i == 0) 60f else 44f, -2f).copy(brush = Ember.hotNight), modifier = Modifier.width(46.dp))
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        FitText(p.name, display(if (i == 0) 28f else 23f, -0.6f), color = HT.cream)
                        val meta = listOf(p.realCuisine ?: p.kind.single, p.area?.ifEmpty { null } ?: p.cityName).filter { it.isNotEmpty() }.joinToString(" · ")
                        Text(buildAnnotatedString {
                            withStyle(SpanStyle(color = HT.cream2)) { append(if (meta.isEmpty()) "" else "$meta · ") }
                            withStyle(SpanStyle(color = HT.kicker)) { append(if (n > 1) "${r.word}, $n visits" else r.word) }
                        }, style = Typo.sys(14f, FontWeight.Medium), maxLines = 1, overflow = TextOverflow.Clip)
                    }
                }
                if (i < d.top3.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(HT.line))
            }
            Spacer(Modifier.weight(1f))
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text("${d.spots}", style = display(28f).copy(brush = Ember.hotNight))
                Text(if (d.spots == 1) "spot" else "spots", style = Typo.sys(15f, FontWeight.Medium), color = HT.cream2)
                if (d.cities.isNotEmpty()) {
                    Text("·", color = HT.cream2)
                    Text("${d.cities.size}", style = display(28f).copy(brush = Ember.hotNight))
                    Text(if (d.cities.size == 1) "city" else "cities", style = Typo.sys(15f, FontWeight.Medium), color = HT.cream2)
                }
            }
            Text("What's your top three? Get Chili.", style = Typo.sys(14f, FontWeight.Medium), color = HT.cream.copy(alpha = 0.5f), modifier = Modifier.padding(top = 6.dp))
        }
    }
}

/** The poster for a year with no spots to rank: your count and the year's facts. */
@Composable
private fun FactsCard(d: HotTakesData) {
    CardBackground {
        Column(Modifier.fillMaxSize().padding(24.dp)) {
            CardTop(d.year)
            Spacer(Modifier.weight(1f))
            Text("${d.spots}", style = display(110f, -4f).copy(brush = Ember.hotNight))
            Text(if (d.spots == 1) "spot this year" else "spots this year", style = display(26f, -0.8f), color = HT.cream)
            Spacer(Modifier.weight(1f))
            @Composable fun fact(label: String, value: String) = Column(Modifier.padding(vertical = 6.dp)) {
                Text(label, style = Typo.sys(13f, FontWeight.SemiBold), color = HT.kicker)
                Text(value, style = Typo.sys(19f, FontWeight.SemiBold), color = HT.cream, maxLines = 1)
            }
            d.number1?.let { fact("Number one", it.first.name) }
            d.topCuisine?.let { fact("Cuisine of the year", it.first) }
            d.moment?.let { fact("Peak hunger", it.first) }
            fact("Critic type", d.critic)
            if (d.cities.isNotEmpty()) fact(if (d.cities.size == 1) "City" else "Cities", d.cities.take(3).joinToString(", ") { it.first })
            Spacer(Modifier.weight(1f))
            Text("What's your year look like? Get Chili.", style = Typo.sys(14f, FontWeight.Medium), color = HT.cream.copy(alpha = 0.5f))
        }
    }
}

/** Restaurants, cafés and bars as three glowing bars, with their counts under them. */
@Composable
private fun Split(split: List<Pair<Experience, Int>>, modifier: Modifier) {
    val items = split.filter { it.second > 0 }
    val total = maxOf(1, items.sumOf { it.second })
    var grow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(300); grow = true }
    val g by animateFloatAsState(if (grow) 1f else 0.02f, spring(0.6f, 80f), label = "split")
    Column(modifier, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        BoxWithConstraints(Modifier.fillMaxWidth().height(14.dp)) {
            val w = maxWidth - 5.dp * maxOf(0, items.size - 1)
            Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                items.forEach { (e, n) -> Box(Modifier.width(maxOf(10.dp, w * (n.toFloat() / total) * g)).fillMaxHeight().clip(RoundedCornerShape(50)).background(HT.kind(e))) }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(26.dp)) {
            items.forEach { (e, n) ->
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text("$n", style = display(32f), color = HT.kind(e))
                    Text(e.plural, style = Typo.sys(14f, FontWeight.Medium), color = HT.cream2)
                }
            }
        }
    }
}

/** The year as twelve bars; the busiest month glows. */
@Composable
private fun Months(months: List<Int>, modifier: Modifier) {
    val most = maxOf(1, months.max())
    var grow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(250); grow = true }
    val g by animateFloatAsState(if (grow) 1f else 0f, spring(0.6f, 80f), label = "months")
    Row(modifier.fillMaxWidth().height(112.dp), verticalAlignment = Alignment.Bottom) {
        months.forEachIndexed { i, n ->
            val top = n == most
            Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.width(10.dp).height(maxOf(8f, 88f * n / most * g).dp).clip(RoundedCornerShape(50))
                    .then(if (top) Modifier.background(Ember.fill) else Modifier.background(Color.White.copy(alpha = if (n == 0) 0.08f else 0.24f))))
                Text(Month.of(i + 1).getDisplayName(TextStyle.NARROW_STANDALONE, Locale.getDefault()), style = Typo.sys(12f, FontWeight.SemiBold), color = if (top) HT.kicker else HT.cream.copy(alpha = 0.4f))
            }
        }
    }
}

/** Every verdict as one heat bar, read hottest first. */
@Composable
private fun Verdicts(counts: List<Int>, modifier: Modifier) {
    val fills = listOf(0xFF5A4A46, 0xFF8E0F1E, 0xFFE5303F, 0xFFFF6A3D, 0xFFFFC46B)
    val texts = listOf(0xFFB8A8A2, 0xFFF0707C, 0xFFFF6A5A, 0xFFFF8A5C, 0xFFFFC46B)
    val total = maxOf(1, counts.sum())
    val given = Verdict.entries.filter { counts[it.value - 1] > 0 }.reversed()
    var grow by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(300); grow = true }
    val g by animateFloatAsState(if (grow) 1f else 0.02f, spring(0.6f, 80f), label = "verdicts")
    Column(modifier, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        BoxWithConstraints(Modifier.fillMaxWidth().height(14.dp)) {
            val w = maxWidth - 4.dp * maxOf(0, given.size - 1)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                given.forEach { r -> Box(Modifier.width(maxOf(8.dp, w * (counts[r.value - 1].toFloat() / total) * g)).fillMaxHeight().clip(RoundedCornerShape(50)).background(Color(fills[r.value - 1]))) }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            given.forEach { r ->
                Column(verticalArrangement = Arrangement.spacedBy(1.dp)) {
                    Text("${counts[r.value - 1]}", style = display(24f), color = Color(texts[r.value - 1]))
                    Text(r.short, style = Typo.sys(13f, FontWeight.Medium), color = HT.cream2, maxLines = 1)
                }
            }
        }
    }
}
