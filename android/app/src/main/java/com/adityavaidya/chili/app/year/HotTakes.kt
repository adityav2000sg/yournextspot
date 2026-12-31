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
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.window.DialogWindowProvider
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import androidx.compose.ui.res.painterResource
import com.adityavaidya.chili.app.passport.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.format.TextStyle as MonthStyle

/* Chili Hot Takes: your year in restaurants, cafés and bars, as tap-through stories (Wrapped.swift). On Passport from 1 to 31 December.
 * Every number comes from your own visits that year. */

/** `city`: Hot Takes for a city, over every year. Null: the year's. */
class WrappedData(val year: Int, val city: String?, val visits: Int, val spots: Int, val firstTimers: Int, val topCuisine: Pair<String, Int>?, val top5: List<Facts.Ranked>, val cities: List<Stop>,
                  val peak: Facts.Peak?, val person: Pair<String, Int>?, val month: Month?, val obsessed: Int, val critic: String, val crew: List<Facts.Person>, val split: List<Pair<Experience, Int>>, val months: List<Int>, val verdicts: List<Int>) {
    class Stop(val name: String, val flag: String, val spots: Int)
    class Month(val index: Int, val name: String, val visits: Int)
    /** The year going on now: only that one says "this year" and has a page on the web. */
    val current: Boolean get() = city == null && year == Facts.thisYear
    /** "2026", or "Tokyo". */
    val title: String get() = city?.let { L10n.city(it) } ?: "$year"
    val number1: Facts.Ranked? get() = top5.firstOrNull()
    val top3: List<Facts.Ranked> get() = top5.take(3)
    val cuisineWords: String get() = if (city == null) L("Cuisine of the year") else L("What you ate and drank most")

    companion object {
        fun make(year: Int, city: String? = null): WrappedData {
            // Made to be shown around (and a public page): nothing from a Just me visit is in it.
            val vs = Store.openVisits.filter { v -> if (city != null) v.place.cityKey == city else v.year == year }
            val cities = vs.filter { it.place.cityKey != Facts.nowhere }.groupBy { it.place.cityKey }.map { (k, v) -> Stop(k, City.flag(v.firstOrNull { it.place.country.isNotEmpty() }?.place?.country ?: ""), Facts.spots(v).size) }
                .sortedWith(compareByDescending<Stop> { it.spots }.thenBy { it.name })
            // By the year's last verdict on each, then your overall order (the November top five included).
            val ranked = Store.rankedOverall(vs); val counts = Rating.entries.map { r -> vs.count { it.rating == r } }
            return WrappedData(year, city, vs.size, ranked.size, if (city == null) YearGoal.spots(Store.firstVisits, year).count { !it.isJustMe } else 0, Facts.cuisines(vs).firstOrNull(), ranked.take(5), if (city == null) cities else emptyList(),
                Facts.peak(vs), Facts.person(vs), if (city != null) null else Facts.busiestMonth(vs)?.let { (m, n) -> Month(m.month - 1, java.time.Month.of(m.month).getDisplayName(MonthStyle.FULL_STANDALONE, Days.locale), n) },
                ranked.count { it.rating == Rating.Obsessed }, Facts.critic(counts), Facts.leaders(Store.crew(vs)), Facts.mix(vs), if (city == null) Facts.months(vs) else emptyList(), counts)
        }
    }
}

/** Your Hot Takes as a public page. One page per person per year; posting again updates it. The last link is kept for the share card. */
object HotTakesLink {
    @Serializable private data class Stats(val spots: Int, val cities: Int, val countries: Int)
    @Serializable private data class Top(val name: String, val city: String? = null)
    @Serializable private data class Body(val title: String, val line: String, val typeKey: String, val stats: Stats, val top: List<Top>)
    @Serializable private data class R(val url: String)
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private fun key(year: Int) = "hottakes.url.$year"
    fun cached(w: WrappedData): String? = if (w.current) d.getString(key(w.year), null) else null
    /** Shown on the card without the scheme: "server.example.com/h/abc". */
    fun short(url: String): String = url.substringAfter("://").substringBefore("?")
    suspend fun publish(w: WrappedData): String? {
        // There's one page, and it's this year's. A city's or an older year's Hot Takes are shared as a picture.
        if (!w.current) return null
        if (AppConfig.demo || Session.user == null || w.spots <= 0) return cached(w)
        val type = ArchetypeStore.current; val countries = Store.countryCount(Store.openVisits.filter { it.year == w.year })
        val line = listOfNotNull("${w.critic}.", "${w.visits} ${if (w.visits == 1) "visit" else "visits"}, ${w.firstTimers} of them first times.", w.topCuisine?.let { "Cuisine of the year: ${it.first}." }).joinToString(" ")
        val body = Body((type?.title ?: w.critic).take(80), line.take(200), (type?.key ?: "").take(40), Stats(w.spots, w.cities.size, maxOf(countries, if (w.cities.isEmpty()) 0 else 1)), w.top5.map { Top(it.place.name.take(120), it.place.cityName.ifEmpty { null }?.take(80)) })
        val url = try { Api.call<R>("POST", "/hottakes/share", Api.body(body)).url } catch (e: kotlinx.coroutines.CancellationException) { throw e } catch (_: Exception) { return cached(w) }
        d.edit().putString(key(w.year), url).apply(); return url
    }
}

/** Hot Takes' fixed night palette. */
internal object HT {
    val char = Color(0xFF0B0807); val cream = Color(0xFFFFF3E8); val cream2 = cream.copy(alpha = 0.62f); val kicker = Color(0xFFFF9A9A); val saffron = Color(0xFFFFC46B); val line = Color.White.copy(alpha = 0.12f)
    /** The kind colours as they look at night. */
    fun kind(e: Experience) = Color(when (e) { Experience.Restaurant -> 0xFFF0433A; Experience.Coffee -> 0xFFF2A93B; Experience.Bar -> 0xFFB6F03C })
}
/** The brand face at a fixed size, tightened by `track` points. */
@Composable internal fun big(size: Float, track: Float = 0f) = Typo.fixedDisplay(size).copy(letterSpacing = fixedSp(track))
/** The system face at a fixed size. */
@Composable internal fun plain(size: Float, weight: FontWeight = FontWeight.Medium) = TextStyle(fontSize = fixedSp(size), fontWeight = weight)
@Composable private fun hot(size: Float, track: Float = 0f, glow: Float = 0f) = big(size, track).copy(brush = Ember.hotNight, shadow = if (glow > 0) Shadow(Ember.ember.copy(alpha = glow), blurRadius = with(LocalDensity.current) { 28.dp.toPx() }) else null)
/** Takes `by` less room below than it draws. */
internal fun Modifier.tucked(by: Dp) = layout { m, c -> val p = m.measure(c); layout(p.width, (p.height - by.roundToPx()).coerceAtLeast(0)) { p.place(0, 0) } }

private class WrappedSlide(val backdrop: @Composable BoxScope.() -> Unit, val full: Boolean = false, val hasButton: Boolean = false, val content: @Composable () -> Unit)

/** A soft ember light behind a slide. Breathes slowly unless animations are off. */
@Composable
private fun BoxScope.Glow(x: Float, y: Float, color: Color = Ember.ember, radius: Float = 520f, strength: Float = 0.6f) {
    val k = if (LocalReduceMotion.current) 1f else rememberInfiniteTransition(label = "glow").animateFloat(1f, 1.1f, infiniteRepeatable(tween(3400, easing = EaseInOut), RepeatMode.Reverse), label = "glow").value
    Canvas(Modifier.matchParentSize()) {
        // Never smaller than the screen: that left a strip down each side.
        drawRect(Brush.radialGradient(0f to color.copy(alpha = strength), 0.45f to color.copy(alpha = strength * 0.32f), 1f to color.copy(alpha = 0f), center = Offset(size.width * x, size.height * y), radius = radius.dp.toPx() * k))
    }
}
/** The small line above a poster line. */
@Composable private fun Kicker(text: String, color: Color = HT.kicker) = Text(text, style = plain(16f, FontWeight.SemiBold), color = color)
@Composable private fun Page(gap: Dp = 0.dp, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxSize(), Arrangement.spacedBy(gap, Alignment.CenterVertically), content = content)

/** The story bars along the top, with their own clock: only they redraw as a slide plays. */
@Composable
private fun Progress(count: Int, index: Int, paused: State<Boolean>, still: Boolean, onFinish: () -> Unit) {
    val played = remember { mutableFloatStateOf(0f) }; val done by rememberUpdatedState(onFinish)
    LaunchedEffect(index, still) {
        played.floatValue = if (still) 0.5f else 0f; if (still) return@LaunchedEffect
        var last = 0L
        while (played.floatValue < 1f) withFrameNanos { n -> if (last != 0L && !paused.value) played.floatValue += (minOf(0.05, (n - last) / 1e9) / 6.0).toFloat(); last = n }
        done()
    }
    Canvas(Modifier.fillMaxWidth().height(3.dp).clearAndSetSemantics {}) {
        val gap = 4.dp.toPx(); val w = (size.width - gap * (count - 1)) / count; val r = CornerRadius(size.height / 2)
        for (i in 0 until count) {
            val x = i * (w + gap); drawRoundRect(HT.cream.copy(alpha = 0.25f), Offset(x, 0f), Size(w, size.height), r); val f = if (i < index) 1f else if (i == index) played.floatValue.coerceAtMost(1f) else 0f
            if (f > 0) drawRoundRect(HT.cream, Offset(x, 0f), Size(w * f, size.height), r)
        }
    }
}

/** Hot Takes, over everything. `slide`: a test build pins it on one. */
@Composable
fun WrappedCover(d: WrappedData?, onDismiss: () -> Unit) { var last by remember { mutableStateOf<WrappedData?>(null) }; if (d != null) last = d; DarkCover(d != null, onDismiss) { last?.let { WrappedView(it) } } }
object WrappedTest { /** `--ei slide 3`. */ var slide = -1 }

@Composable
fun WrappedView(d: WrappedData) {
    val close = LocalDismiss.current; val context = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel()
    var index by remember { mutableIntStateOf(WrappedTest.slide.coerceAtLeast(0)) }; val paused = remember { mutableStateOf(false) }; var picture by remember { mutableStateOf<android.graphics.Bitmap?>(null) }; var link by remember { mutableStateOf(HotTakesLink.cached(d)) }; var making by remember { mutableStateOf(false) }
    LaunchedEffect(d) { HotTakesLink.publish(d)?.let { link = it } }
    val shoot = rememberShot(360, 640) { PosterCard(d, link) }
    val slides = remember(d) { slides(d, { PosterCard(d, link) }) { scope.launch { shoot()?.let { picture = it } } } }
    val at = index.coerceIn(0, slides.lastIndex); val slide = slides[at]
    fun go(step: Int) { val n = index + step; if (n > slides.lastIndex) close() else { index = maxOf(0, n); feel(Feel.Light) } }
    // A story has no status bar.
    val view = LocalView.current
    DisposableEffect(view) {
        val w = (view.parent as? DialogWindowProvider)?.window ?: (context as? android.app.Activity)?.window; val now = android.os.Build.VERSION.SDK_INT
        @Suppress("DEPRECATION") val old = android.view.WindowManager.LayoutParams.FLAG_FULLSCREEN
        if (now >= 30) w?.insetsController?.hide(android.view.WindowInsets.Type.statusBars()) else w?.addFlags(old)
        onDispose { if (now >= 30) w?.insetsController?.show(android.view.WindowInsets.Type.statusBars()) else w?.clearFlags(old) }
    }
    val spoken = remember { (context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager)?.isTouchExplorationEnabled == true }
    val next = L("Next slide"); val previous = L("Previous slide")
    CompositionLocalProvider(LocalDark provides true, LocalDensity provides Density(LocalDensity.current.density, 1f)) {
        Box(Modifier.fillMaxSize().background(HT.char).semantics { customActions = listOf(CustomAccessibilityAction(next) { go(1); true }, CustomAccessibilityAction(previous) { go(-1); true }) }) {
            val fade = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }
            AnimatedContent(at, Modifier.fillMaxSize(), { fade() }, label = "back") { i -> Box(Modifier.fillMaxSize()) { slides[i].backdrop(this) } }
            // Tap left to go back, right to go on. Hold to pause. Under the page with the share button, or it would take its taps.
            val taps = @Composable { Row(Modifier.fillMaxSize().clearAndSetSemantics {}) { listOf(-1, 1).forEach { s -> Box(Modifier.weight(1f).fillMaxHeight().pointerInput(slides.size) { detectTapGestures(onPress = { paused.value = true; tryAwaitRelease(); paused.value = false }, onLongPress = {}, onTap = { go(s) }) }) } } }
            if (slide.hasButton) taps()
            // Centred in the room under the top row, not behind it.
            AnimatedContent(at, Modifier.fillMaxSize(), { fade() }, label = "slide") { i -> CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides HT.cream) { Box(Modifier.fillMaxSize().padding(horizontal = Theme.margin.dp).then(if (slides[i].full) Modifier else Modifier.displayCutoutPadding().padding(top = 72.dp)).navigationBarsPadding()) { slides[i].content() } } }
            if (!slide.hasButton) taps()
            Column(Modifier.displayCutoutPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp), Arrangement.spacedBy(14.dp)) {
                // A screen reader reads at its own pace: no auto-advance.
                Progress(slides.size, at, paused, spoken || WrappedTest.slide >= 0) { if (index < slides.lastIndex) index += 1 }
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
                    val shut = L("Close")
                    Box(Modifier.size(40.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.12f)).clickable { close() }.semantics { contentDescription = shut; role = Role.Button }, Alignment.Center) { Icon(sf("xmark"), null, Modifier.size(19.dp), tint = HT.cream) }
                    Text(L("Chili %@", L("Hot Takes")), style = big(19f, -0.5f), color = HT.cream)
                }
            }
        }
    }
    Sheet(picture != null, { picture = null }, Detent.Snug) {
        SnugColumn(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 24.dp, bottom = 16.dp)) {
            EmberButton(L("Share my %@ Hot Takes", d.title), icon = "square.and.arrow.up") {
                picture?.let { RichShare.present(context, it, null, L("My %@ in spots, on Chili: %@", d.title, link ?: ShareLinks.appStore(ShareLinks.Source.Story)), L("My %@ on Chili", d.title), ShareWhat.hottakes) }
            }
            // The year as a 15-second map video: a quiet line well under the share button.
            if (d.city == null && YearVideo.available(d.year)) Box(Modifier.fillMaxWidth().padding(top = 18.dp), Alignment.Center) { TextLink(L("Make my year on the map video"), chevron = false) { making = true } }
        }
    }
    YearVideoSheet(making, d.year) { making = false }
}

// MARK: Slides

private fun slides(d: WrappedData, poster: @Composable () -> Unit, share: () -> Unit): List<WrappedSlide> = buildList {
    // 1. The year, rising out of the glow.
    add(WrappedSlide({ Glow(0.5f, 1f, radius = 620f, strength = 0.85f); Glow(0.9f, 1f, HT.saffron, 320f, 0.4f) }) {
        Page {
            Text(L("Your"), style = big(40f, -1.2f)); FitText(d.title, hot(168f, -7f, 0.55f), minScale = 0.5f); Text(L("in restaurants, cafés and bars."), style = big(30f, -0.9f))
            Text(L("Tap through. No skipping the good bits."), Modifier.padding(top = 16.dp), style = Typo.body, color = HT.cream2)
        }
    })
    // 2. How often you went out, and where it went.
    add(WrappedSlide({ Glow(0f, 0f, radius = 560f, strength = 0.5f) }) {
        Page(8.dp) {
            Kicker(if (d.current) L("This year you went out") else L("In %@ you went out", d.title)); HotCount(d.visits, 170f); Text(L("times, to %lld different spots.", d.spots), style = big(30f, -0.9f))
            if (d.firstTimers > 0) Text(L("%lld of them brand new to you. Adventurous.", d.firstTimers), style = Typo.body, color = HT.cream2)
            Split(d.split, Modifier.padding(top = 28.dp))
        }
    })
    // 3. Cuisine of the year, on a wine band. Only once it's a habit (one visit isn't a trait).
    d.topCuisine?.takeIf { it.second >= 2 }?.let { (name, n) -> add(WrappedSlide({ Box(Modifier.matchParentSize().background(Ember.band)); Glow(1f, 0f, HT.saffron, 420f, 0.28f) }) {
        Page(12.dp) {
            Kicker(d.cuisineWords, Color(0xFFFFC49A)); FitText(loc(name), big(92f, -3.5f), minScale = 0.45f, maxLines = 2)
            Text(if (n >= 5) L("%lld times. At this point it's a personality trait.", n) else L("%lld times. A pattern is forming.", n), style = big(24f, -0.6f), color = HT.cream.copy(alpha = 0.85f))
        }
    }) }
    // 4. Your number one: its photo, full bleed, and a hot 1.
    d.number1?.let { n1 -> add(WrappedSlide({
        BoxWithConstraints(Modifier.matchParentSize()) {
            // The picture ends where the words begin: they need 480 with a two-line name.
            val art = max(200.dp, min(maxHeight * 0.64f, maxHeight - 480.dp)); val c = HT.char
            Box(Modifier.fillMaxWidth().height(art)) {
                PlaceThumb(n1.place, Modifier.fillMaxSize(), side = 900.dp / 3, cornerRadius = 0f, hero = true, noStreet = true)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to c.copy(alpha = 0.6f), 0.24f to c.copy(alpha = 0f), 0.36f to c.copy(alpha = 0f), 0.55f to c.copy(alpha = 0.18f), 0.75f to c.copy(alpha = 0.55f), 0.9f to c.copy(alpha = 0.88f), 1f to c)))
            }
        }
        Glow(0.5f, 1f, radius = 420f, strength = 0.55f)
    }, full = true) {
        Column(Modifier.fillMaxSize().padding(bottom = 90.dp), Arrangement.spacedBy(4.dp, Alignment.Bottom)) {
            Kicker(L("Your number one")); Text("1", Modifier.tucked(18.dp), style = hot(180f, -6f, 0.55f)); FitText(n1.place.name, big(44f, -1.4f), minScale = 0.6f, maxLines = 4)
            val word = n1.rating.word.lowercase(Days.locale); Text(if (n1.visits > 1) L("%lld visits and still %@. Loyal.", n1.visits, word) else L("Rated %@. Go back soon.", word), style = Typo.body, color = HT.cream2)
        }
    }) }
    // 5. Your world: a league of cities, each with its own heat track.
    if (d.cities.isNotEmpty()) add(WrappedSlide({ Glow(1f, 0f, radius = 480f, strength = 0.4f); Glow(0f, 1f, HT.saffron, 360f, 0.18f) }) {
        // The map goes when a small phone has no room for it over five cities.
        BoxWithConstraints { val room = maxHeight; val five = d.cities.take(5); Page {
            Kicker(L("Your world"))
            Text(if (d.cities.size == 1) (if (d.visits < 10) L("One city so far.") else L("One city, thoroughly eaten.")) else L("%lld cities, eaten and drunk.", d.cities.size), Modifier.padding(top = 6.dp, bottom = 20.dp), style = big(40f, -1.3f))
            if (room > (340 + 78 * five.size).dp) { val on = remember(d) { d.cities.mapNotNull { c -> Store.cities.firstOrNull { it.id == c.name }?.let { it to c.spots } } }; WorldMap(on, Modifier.fillMaxWidth().height(200.dp)); Spacer(Modifier.height(8.dp)) }
            Cities(five)
        } }
    })
    // 6. When you go: the moment, and the year as twelve bars. Level days name no day, and the page still has your year to show.
    if (d.peak != null || d.person != null || (d.month?.visits ?: 0) > 2) add(WrappedSlide({ Glow(1f, 0f, HT.saffron, 520f, 0.42f) }) {
        Page(6.dp) {
            Kicker(if (d.peak == null && d.person == null) L("When you go") else L("Peak hunger")); val p = d.peak; val m = d.person; val day = p?.label?.replaceFirstChar { it.uppercase() } ?: ""
            if (m != null) {
                Text(L("You're a"), style = big(34f, -1f)); FitText(loc(m.first).lowercase(Days.locale), hot(96f, -4f), minScale = 0.45f); Text(L("person. %lld%% of your outings.", m.second), style = big(28f, -0.8f))
                if (p != null) Text(L("%@ most of all.", day), style = Typo.body, color = HT.cream2)
            } else if (p != null) {
                // No one moment has a third of your year: the day you're out the most, and no more than that.
                FitText(day, hot(72f, -3f), minScale = 0.45f, maxLines = 2); Text(L("That's %lld of your %lld visits.", p.visits, d.visits), style = big(28f, -0.8f))
            }
            if (d.months.size == 12 && d.months.any { it > 0 }) {
                Months(d.months, d.month?.index, Modifier.padding(top = 30.dp)); d.month?.let { Text(L("%@ was your hungriest month, with %lld visits.", it.name, it.visits), Modifier.padding(top = 8.dp), style = Typo.body, color = HT.cream2) }
            }
        }
    })
    // 7. Critic type, with every verdict you gave as one heat bar.
    add(WrappedSlide({ Glow(0.5f, 1f, Ember.wine, 560f, 0.9f) }) {
        Page(10.dp) {
            Kicker(L("Critic type")); FitText(loc(d.critic) + ".", big(58f, -2f), minScale = 0.6f, maxLines = 2); if (d.verdicts.any { it > 0 }) Verdicts(d.verdicts, Modifier.padding(top = 20.dp))
            Text(if (d.obsessed == 0) (if (d.current) L("Nothing made you Obsessed this year. Next year, surely.") else L("Nothing made you Obsessed.")) else L("%lld spots made you Obsessed. They should frame that.", d.obsessed), Modifier.padding(top = 12.dp), style = Typo.body, color = HT.cream2)
            val c = d.crew.firstOrNull()
            if (c != null && (d.crew.size == 1 || c.n > 1)) Column(Modifier.padding(top = 22.dp), Arrangement.spacedBy(2.dp)) {
                Kicker(L("Who you go out with most"))
                // Level at the top: the same words as on Passport, and nobody's crowned.
                Text(when (d.crew.size) { 1 -> c.name; 2 -> L("%@ and %@", c.name, d.crew[1].name); else -> L("A %lld-way tie", d.crew.size) }, style = big(30f, -0.9f))
                Text(if (d.crew.size == 1) L("%lld outings together", c.n) else L("%lld outings each", c.n), style = Typo.body, color = HT.cream2)
            }
        }
    })
    // 8. The poster to share, on the wine band.
    add(WrappedSlide({ Box(Modifier.matchParentSize().background(Ember.band)); Glow(0.5f, 0f, Ember.ember, 460f, 0.4f) }, hasButton = true) {
        // A small phone gets a smaller preview. The preview is the share card itself, scaled down: nothing cut off.
        val tall = (LocalConfiguration.current.screenHeightDp - 230).coerceIn(360, 480)
        Column(Modifier.fillMaxSize(), Arrangement.spacedBy(22.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            Preview(360, 640, Modifier.size((tall * 9 / 16f).dp, tall.dp).iosShadow(Color.Black.copy(alpha = 0.45f), 24.dp, 12.dp, shape = corner(20f))) { poster() }
            Row(Modifier.fillMaxWidth().pressable { share() }.heightIn(min = 54.dp).background(HT.cream, Capsule), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                Icon(sf("square.and.arrow.up"), null, Modifier.size(22.dp), tint = Color(0xFF5A0A16)); Text(if (d.current) L("Share my year") else L("Share my %@", d.title), style = plain(17f, FontWeight.SemiBold), color = Color(0xFF5A0A16))
            }
        }
    })
}

@Composable
private fun HotCount(value: Int, size: Float) {
    val still = LocalReduceMotion.current; var target by remember { mutableIntStateOf(if (still) value else 0) }; LaunchedEffect(value) { delay(100); target = value }
    val shown by animateIntAsState(target, Weight.bounce(0.9f, 0.2f), label = "count"); FitText("$shown", hot(size, 0f, 0.45f), minScale = 0.5f)
}
/** From 0 to 1 as it comes up. */
@Composable private fun grown(wait: Long): Float { val still = LocalReduceMotion.current; var up by remember { mutableStateOf(still) }; LaunchedEffect(Unit) { delay(wait); up = true }; return animateFloatAsState(if (up) 1f else 0f, Weight.bounce(0.9f, 0.2f), label = "grow").value }
/** Parts of a whole as capsules side by side, `gap` between them. */
@Composable
private fun PartBar(parts: List<Pair<Int, Color>>, gap: Float, least: Float, glow: Boolean) {
    val grow = grown(300); val total = parts.sumOf { it.first }.coerceAtLeast(1)
    BoxWithConstraints(Modifier.fillMaxWidth().height(14.dp)) {
        val room = maxWidth - (gap * (parts.size - 1)).dp
        Row(horizontalArrangement = Arrangement.spacedBy(gap.dp)) { parts.forEach { (n, c) -> Box(Modifier.width(max(least.dp, room * (n / total.toFloat() * grow.coerceAtLeast(0.02f)))).fillMaxHeight().then(if (glow) Modifier.iosShadow(c.copy(alpha = 0.6f), 10.dp, shape = Capsule) else Modifier).background(c, Capsule)) } }
    }
}
/** Restaurants, cafés and bars as three glowing bars, with their counts under them. */
@Composable
private fun Split(split: List<Pair<Experience, Int>>, modifier: Modifier) { val on = split.filter { it.second > 0 }
    Column(modifier, Arrangement.spacedBy(16.dp)) {
        PartBar(on.map { it.second to HT.kind(it.first) }, 5f, 10f, true)
        Row(horizontalArrangement = Arrangement.spacedBy(26.dp)) { on.forEach { (e, n) -> Column(verticalArrangement = Arrangement.spacedBy(2.dp)) { Text("$n", style = big(32f), color = HT.kind(e)); Text(e.title, style = plain(14f), color = HT.cream2) } } }
    }
}
/** Up to five cities, busiest first: name and count, then a heat track against the busiest. */
@Composable
private fun Cities(cities: List<WrappedData.Stop>) { val most = cities.maxOf { it.spots }.coerceAtLeast(1)
    Column { cities.forEachIndexed { i, c ->
        val still = LocalReduceMotion.current; var up by remember { mutableStateOf(still) }; LaunchedEffect(Unit) { delay(i * 120L); up = true }; val a by animateFloatAsState(if (up) 1f else 0f, Weight.settle(), label = "city")
        Column(Modifier.graphicsLayer { alpha = a.coerceIn(0f, 1f); translationY = (1 - a) * 14.dp.toPx() }.semantics(mergeDescendants = true) {}) {
            Column(Modifier.padding(vertical = 14.dp), Arrangement.spacedBy(10.dp)) {
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp)) { FitText(listOf(c.flag, L10n.city(c.name)).filter { it.isNotEmpty() }.joinToString(" "), big(26f, -0.7f), Modifier.weight(1f), minScale = 0.7f); Text("${c.spots}", style = hot(26f)) }
                BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp).background(Color.White.copy(alpha = 0.08f), Capsule)) { Box(Modifier.width(max(8.dp, maxWidth * (c.spots / most.toFloat()))).fillMaxHeight().background(Ember.fill, Capsule)) }
            }
            if (i < cities.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(HT.line))
        }
    } }
}
/** The year as twelve bars; the busiest month glows. Level with another, only the one the line under it names. */
@Composable
private fun Months(months: List<Int>, busiest: Int?, modifier: Modifier) { val most = months.max().coerceAtLeast(1); val grow = grown(250)
    Row(modifier.fillMaxWidth().height(112.dp).clearAndSetSemantics {}, verticalAlignment = Alignment.Bottom) { months.forEachIndexed { i, n -> val top = i == busiest
        Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Box(Modifier.size(10.dp, (8f + (maxOf(8f, 88f * n / most) - 8f) * grow).coerceAtLeast(1f).dp).then(if (top) Modifier.iosShadow(Ember.ember.copy(alpha = 0.7f), 10.dp, shape = Capsule).background(Ember.fill, Capsule) else Modifier.background(Color.White.copy(alpha = if (n == 0) 0.08f else 0.24f), Capsule)))
            Text(java.time.Month.of(i + 1).getDisplayName(MonthStyle.NARROW_STANDALONE, Days.locale), style = plain(12f, FontWeight.SemiBold), color = if (top) HT.kicker else HT.cream.copy(alpha = 0.4f))
        }
    } }
}
/** Every verdict you gave as one bar, Never again to Obsessed, in the verdicts' own colours. One column each, all the same width. */
@Composable
private fun Verdicts(counts: List<Int>, modifier: Modifier) { val given = Rating.entries.filter { counts[it.raw - 1] > 0 }
    Column(modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp)) {
        PartBar(given.map { counts[it.raw - 1] to it.color }, 4f, 8f, false)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { given.forEach { r -> Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(8.dp).background(r.color, CircleShape)); Text("${counts[r.raw - 1]}", style = big(24f)) }
            FitText(r.short, plain(13f), color = HT.cream2, minScale = 0.8f, maxLines = 2)
        } } }
    }
}

// MARK: The poster

/** Story-sized, char with an ember glow: your top three as big ranked rows, or the year's facts when there are no spots to rank. */
@Composable
private fun PosterCard(d: WrappedData, link: String?) = CompositionLocalProvider(LocalDark provides true, androidx.compose.material3.LocalContentColor provides HT.cream) {
    val on = link?.let(HotTakesLink::short); val ranked = d.top3.isNotEmpty(); val wine = Ember.wine; val red = Ember.ember
    Column(Modifier.size(360.dp, 640.dp).clip(corner(28f)).background(HT.char).drawBehind { drawRect(Brush.radialGradient(0f to red.copy(alpha = 0.55f), 0.45f to wine.copy(alpha = 0.35f), 1f to wine.copy(alpha = 0f), center = Offset(size.width * 0.85f, 0f), radius = 460.dp.toPx())) }.padding(if (ranked) 26.dp else 24.dp), Arrangement.SpaceBetween) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
            Image(painterResource(R.drawable.ios_logo), null, Modifier.size(30.dp).clip(corner(7f))); Text(L("Chili %@", L("Hot Takes")), Modifier.weight(1f), style = big(18f)); Text(d.title, style = hot(20f))
        }
        if (ranked) {
            Column { FitText(when (d.top3.size) { 1 -> L("My number one"); 2 -> L("My top two"); else -> L("My top three") }, big(42f, -1.4f), minScale = 0.6f); FitText(if (d.city == null) L("of %@", d.title) else L("in %@", d.title), hot(42f, -1.4f), minScale = 0.6f) }
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { d.top3.forEachIndexed { i, t ->
                Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Text("${i + 1}", Modifier.width(46.dp).alignByBaseline(), style = hot(if (i == 0) 60f else 44f, -2f), maxLines = 1, softWrap = false)
                    // Names never shrink to fit the height: only a long name narrows, and the facts sit on one line.
                    Column(Modifier.weight(1f).alignByBaseline(), Arrangement.spacedBy(4.dp)) { FitText(t.place.name, big(if (i == 0) 28f else 23f, -0.6f), minScale = 0.7f); PosterFacts(t) }
                }
                if (i < d.top3.size - 1) Box(Modifier.fillMaxWidth().height(1.dp).background(HT.line))
            } }
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    @Composable fun RowScope.tally(n: Int, words: String, m: Modifier = Modifier) { Text("$n", m.alignByBaseline(), style = hot(28f)); Text(countLabel(words), Modifier.alignByBaseline(), style = plain(15f), color = HT.cream2) }
                    tally(d.spots, L("%lld spots", d.spots)); if (d.cities.isNotEmpty()) tally(d.cities.size, L("%lld cities", d.cities.size), Modifier.padding(start = 12.dp))
                }
                PosterFoot(on, L("What's your top three? Get Chili."))
            }
        } else {
            Column { FitText("${d.spots}", hot(110f, -4f), minScale = 0.5f); Text(if (!d.current) (if (d.spots == 1) L("spot") else L("spots")) else if (d.spots == 1) L("spot this year") else L("spots this year"), style = big(26f, -0.8f)) }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                @Composable fun fact(label: String, value: String) = Column(verticalArrangement = Arrangement.spacedBy(1.dp)) { Text(label, style = plain(13f, FontWeight.SemiBold), color = HT.kicker); FitText(value, plain(19f, FontWeight.SemiBold), minScale = 0.7f) }
                d.number1?.let { fact(L("Number one"), it.place.name) }; d.topCuisine?.let { fact(d.cuisineWords, loc(it.first)) }; d.peak?.let { fact(L("Peak hunger"), it.label.replaceFirstChar { c -> c.uppercase() }) }; fact(L("Critic type"), loc(d.critic))
                if (d.cities.isNotEmpty()) fact(if (d.cities.size == 1) L("City") else L("Cities"), d.cities.take(3).joinToString(", ") { L10n.city(it.name) })
            }
            PosterFoot(on, if (d.current) L("What's your year look like? Get Chili.") else L("Get Chili."))
        }
    }
}
/** Never cut off on a card people share: drop the area, then the cuisine, before the verdict. */
@Composable
private fun PosterFacts(t: Facts.Ranked) = BoxWithConstraints {
    val m = rememberTextMeasurer(); val style = plain(14f); val kind = loc(t.place.realCuisine ?: t.place.experience.single); val area = t.place.area.ifEmpty { t.place.cityName }; val said = if (t.visits > 1) L("%@, %lld visits", t.rating.word, t.visits) else t.rating.word
    fun line(facts: List<String>) = buildAnnotatedString { val f = facts.filter { it.isNotEmpty() }.joinToString(", "); if (f.isNotEmpty()) withStyle(SpanStyle(HT.cream2)) { append("$f, ") }; withStyle(SpanStyle(HT.kicker)) { append(said) } }
    val all = listOf(line(listOf(kind, area)), line(listOf(kind)), line(emptyList())); val width = constraints.maxWidth
    Text(all.firstOrNull { m.measure(it, style, softWrap = false).size.width <= width } ?: all.last(), style = style, maxLines = 1, softWrap = false)
}
/** The poster's last line: your Hot Takes page when there is one, else the nudge to get Chili. */
@Composable
private fun PosterFoot(link: String?, fallback: String) {
    if (link != null) Column(verticalArrangement = Arrangement.spacedBy(1.dp)) { Text(L("All my picks"), style = plain(13f, FontWeight.SemiBold), color = HT.kicker); FitText(link, plain(14f, FontWeight.SemiBold), color = HT.cream.copy(alpha = 0.85f), minScale = 0.6f) }
    else Text(fallback, style = plain(14f), color = HT.cream.copy(alpha = 0.5f))
}

// MARK: Any year and any city (HotTakesAny.swift)

/** The rest of the shelf: earlier years, this one before December, and every city with enough in it. */
object HotTakesShelf {
    /** Fewer visits than this and there's nothing to say. */
    private const val least = 5
    class Pick(val year: Int, val city: String?, val visits: Int) { val name: String get() = city?.let { L10n.city(it) } ?: "$year"; val free: Boolean get() = FreeRules.hotTakesFree(if (city == null) year else null) }
    fun years(): List<Pick> = Store.openVisits.groupBy { it.year }.filter { it.value.size >= least }.map { Pick(it.key, null, it.value.size) }.sortedByDescending { it.year }
    fun cities(): List<Pick> = Store.openVisits.filter { it.place.cityKey != Facts.nowhere }.groupBy { it.place.cityKey }.filter { it.value.size >= least }.map { Pick(Facts.thisYear, it.key, it.value.size) }.sortedWith(compareByDescending<Pick> { it.visits }.thenBy { it.name })
    val available: Boolean get() = years().isNotEmpty() || cities().isNotEmpty()
}

@Composable
fun HotTakesShelfView() {
    val visits = Store.visits; val years = remember(visits) { HotTakesShelf.years() }; val cities = remember(visits) { HotTakesShelf.cities() }
    var showing by remember { mutableStateOf<WrappedData?>(null) }; var asked by remember { mutableStateOf<HotTakesShelf.Pick?>(null) }; var ask by remember { mutableStateOf<ProAsk?>(null) }
    fun open(p: HotTakesShelf.Pick) { if (p.free) showing = WrappedData.make(p.year, p.city) else { asked = p; ask = ProAsk.hotTakes(p.name) } }
    fun line(p: HotTakesShelf.Pick) = L("%lld visits", p.visits)
    fun points(p: HotTakesShelf.Pick) = Store.openVisits.filter { it.place.cityKey == p.city }.points
    HideTabBar()
    ListPage("", spacing = 32.dp, hidesTabBar = true) {
        item { Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Text(L("Hot Takes"), Modifier.semantics { heading() }, style = TypoStep.Hero.style, color = Ember.ink); Text(L("A recap of a year or a city"), style = Typo.body, color = Ember.ink2) }
            years.firstOrNull()?.let { f -> Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { YearTile(f.name, line(f), !f.free, false) { open(f) }; Pairs(years.drop(1)) { p, m -> YearTile(p.name, line(p), !p.free, true, m) { open(p) } } } }
        } }
        cities.firstOrNull()?.let { f -> item { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TitleLine(L("Cities")); MapTile(points(f), f.name, Modifier.pressable { open(f) }, line(f), pro = !f.free, city = true) { PlayDisc() }
            Pairs(cities.drop(1)) { p, m ->
                // One left over has the whole width: it's laid out like the first.
                val whole = cities.size % 2 == 0 && p === cities.last()
                MapTile(points(p), p.name, m.pressable { open(p) }, line(p), TypoStep.Section, 112.dp, pro = !p.free, city = true, narrow = !whole) { PlayDisc(if (whole) 44.dp else 36.dp, onMap = !whole) }
            }
        } } }
    }
    ProAsking(ask, { ask = null }) { asked?.let { showing = WrappedData.make(it.year, it.city) } }
    WrappedCover(showing) { showing = null }
}
/** A year to play, on Chili's red. */
@Composable
private fun YearTile(year: String, line: String, pro: Boolean, small: Boolean, modifier: Modifier = Modifier, open: () -> Unit) = Box(modifier.pressable { open() }.fillMaxWidth().heightIn(min = if (small) 128.dp else 208.dp).clip(corner(if (small) Corner.card else Corner.hero)).semantics(mergeDescendants = true) {}, Alignment.BottomStart) {
    KindLight(Experience.Restaurant, Modifier.matchParentSize())
    Row(Modifier.fillMaxWidth().padding(if (small) 16.dp else 20.dp), Arrangement.spacedBy(12.dp), Alignment.Bottom) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(year, style = (if (small) TypoStep.Title else TypoStep.Poster).style, color = Ember.paper); Text(line, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper); if (pro) ProPill() }
        PlayDisc(if (small) 36.dp else 60.dp)
    }
}
