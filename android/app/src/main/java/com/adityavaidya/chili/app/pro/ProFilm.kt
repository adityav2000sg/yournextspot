package com.adityavaidya.chili.app.pro

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import java.time.Instant
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.input.pointer.pointerInput
import java.text.NumberFormat
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/*
 * What Pro has done for you, as a film (ProFilm.swift). In the colours of their own Pro card: a huge number, the names they'd go back to, the
 * cities they planned, a question they asked, then their card and how it goes on. Only what's true, and what there's none of is left out. A tap goes
 * on to the next. With Reduce Motion or a screen reader nothing moves, and it waits for the tap.
 */

private val Dark = Color(0.027f, 0.02f, 0.016f)
private enum class Scene(val long: Double) { picks(4.2), loved(3.9), trips(3.6), questions(4.0), opens(3.4), end(9.0) }
private fun scenes(d: ProTally.Done) = listOfNotNull(Scene.picks.takeIf { d.picks > 0 }, Scene.loved.takeIf { d.loved.isNotEmpty() }, Scene.trips.takeIf { d.cities.isNotEmpty() }, Scene.questions.takeIf { d.questions > 0 }, Scene.opens.takeIf { d.opens > 0 }, Scene.end)
private fun count(n: Int) = NumberFormat.getIntegerInstance(Days.locale).format(n)
/** The phrase without its number, which is drawn on its own: they're one phrase, so the words always agree with it. */
private fun words(s: String) = s.dropWhile { !it.isLetter() }
/** Comes up whole, from below. */
private fun Modifier.come(q: Double, from: Float) = graphicsLayer { alpha = q.toFloat().coerceIn(0f, 1f); translationY = from * density * (1 - q.toFloat()) }

@Composable
private fun wornKey() = CardWear.worn(CardWear.choice, ArchetypeStore.current?.key ?: "street")
private fun white(c: Color, by: Float) = lerp(c, Color.White, by)

/** `week`: before the free time ends. Without one it's played from the Chili Pro page. */
@Composable
fun ProFilm(week: ProNudge.Week?, close: () -> Unit) {
    val c = LocalContext.current; val still = standsStill(); var at by remember { mutableIntStateOf(0) }
    /** Read once, so nothing changes under them. */
    val done = remember { ProTally.read(); ProTally.done }; val all = remember { scenes(done) }; val now = all[min(at, all.size - 1)]
    LaunchedEffect(Unit) { if (ArchetypeStore.current == null) ArchetypeStore.load(); if (Pro.plans.isEmpty()) Pro.loadPlans() }
    LaunchedEffect(at) { if (at > 0) Haptics.play(c, Feel.Heavy, 0.7f) }
    Box(Modifier.fillMaxSize().background(Dark)) {
        key(now) {
            val t by rememberSeconds(still, if (now == Scene.end) 2.6 else now.long)
            if (now == Scene.end) FilmEnd({ t }, week, done, close) else {
                LaunchedEffect(t >= 99.0) { if (t >= 99.0 && !still) at += 1 }
                val s = if (still) 9.0 else min(t, now.long)
                // Fades as one picture, or the art shows through its own shade on the way out.
                Box(Modifier.fillMaxSize().graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen; alpha = if (still) 1f else (Ease.part(s, 0.0, 0.25) * (1 - Ease.part(s, now.long - 0.25, now.long))).toFloat() }
                    .pointerInput(Unit) { detectTapGestures { at += 1 } }.semantics(mergeDescendants = true) { role = Role.Button; onClick { at += 1; true } }) { FilmScene(now, done, s, still) }
            }
        }
        IconCircle("xmark", L("Close"), Modifier.statusBarsPadding().padding(start = Theme.margin.dp, top = 8.dp), overImagery = true) { close() }
    }
}

/** The card's own metal: the light comes down through it and settles. */
private fun metal(front: List<Color>, t: Double, w: Float, h: Float): Brush {
    val d = (0.5 * (1 - Ease.out(t, 0.1, 2.4))).toFloat()
    return Brush.linearGradient(0f to white(front[2], 0.55f), 0.22f to front[2], 0.62f to front[1], 1f to front[0], start = Offset(0.35f * w, (0.05f - d) * h), end = Offset(0.6f * w, (1.05f - d) * h))
}

@Composable
private fun huge(points: Float, tight: Float) = Typo.fixedDisplay(points).copy(letterSpacing = fixedSp(tight), lineHeight = fixedSp(points))
/** Words lit as metal, as large as fits on one line. */
@Composable
private fun MetalText(s: String, points: Float, tight: Float, front: List<Color>, t: Double, modifier: Modifier = Modifier) = BoxWithConstraints(modifier) {
    val m = androidx.compose.ui.text.rememberTextMeasurer(); val d = LocalDensity.current; val base = huge(points, tight)
    // Measured as wide as it gets, so a number that counts up doesn't change size on the way.
    val wide = m.measure(s.map { if (it.isDigit()) '8' else it }.joinToString(""), base, softWrap = false, maxLines = 1).size.width.toFloat()
    val k = min(1f, with(d) { maxWidth.toPx() } / wide).coerceAtLeast(0.3f)
    val h = with(d) { (points * k).dp.toPx() }
    Text(s, style = huge(points * k, tight * k).copy(brush = metal(front, t, wide * k, h), fontFeatureSettings = "tnum"), maxLines = 1, softWrap = false)
}

@Composable
private fun FilmScene(s: Scene, d: ProTally.Done, t: Double, still: Boolean) = BoxWithConstraints(Modifier.fillMaxSize()) {
    val u = min(min(maxWidth.value / 390f, maxHeight.value / 844f), 1.5f); val front = GoingProLook.of(wornKey()).front.map { Color(0xFF000000 or it) }; val den = LocalDensity.current
    FilmArt(s, if (still) 1.0 else Ease.out(t, 0.05, 1.6))
    val said = @Composable { w: String, m: Modifier -> FitText(w, huge(42 * u, -1.3f * u), m.widthIn(max = (330 * u).dp), Ember.ink, 0.6f, 3) }
    @Composable fun number(n: Int, what: String, under: String?) {
        val shown = if (still) n else (n * Ease.out(t, 0.1, 1.5)).roundToInt()
        Box(Modifier.come(Ease.out(t, 0.0, 0.7), 60 * u)) {
            // The glow behind it (Android 12 and later can blur).
            MetalText(count(shown), 280 * u, -14 * u, front, t, Modifier.blur((30 * u).dp, BlurredEdgeTreatment.Unbounded).alpha(if (android.os.Build.VERSION.SDK_INT >= 31) 0.7f else 0f).clearAndSetSemantics {})
            MetalText(count(shown), 280 * u, -14 * u, front, t)
        }
        said(words(what), Modifier.come(Ease.out(t, 0.7, 1.4), 24 * u))
        if (under != null) Text(under, Modifier.padding(top = (14 * u).dp).come(Ease.out(t, 1.6, 2.3), 18 * u), style = Typo.title3, color = Ember.ink.copy(alpha = 0.76f))
    }
    // Any larger and the words under the number push it off the screen.
    CompositionLocalProvider(LocalDensity provides Density(den.density, min(den.fontScale, 1.9f))) {
        Column(Modifier.align(Alignment.BottomStart).widthIn(max = 640.dp).fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = (72 * u).dp)) {
            when (s) {
                Scene.picks -> number(d.picks, L("%lld places, picked for you.", d.picks), if (d.went <= 0) null else L("You went to %lld.", d.went) + (if (d.lovedCount > 0) " " + L("You'd go back to %lld.", d.lovedCount) else ""))
                // Their own words, when they're short enough to be read in passing.
                Scene.questions -> number(d.questions, L("%lld questions, answered.", d.questions), d.asked.takeIf { it.isNotEmpty() && it.length <= 90 }?.let { "“$it”" })
                Scene.opens -> number(d.opens, L("%lld times, someone opened your guide.", d.opens), null)
                Scene.loved -> {
                    Text(L("The ones you'd go back to"), Modifier.padding(bottom = (20 * u).dp).come(Ease.out(t, 0.1, 0.7), 18 * u), style = Typo.headline, color = front[1])
                    d.loved.forEachIndexed { i, n -> val a = 0.25 + i * 0.26; FitText(n, huge(60 * u, -2.2f * u), Modifier.padding(bottom = (4 * u).dp).come(Ease.out(t, a, a + 0.7), 34 * u), Ember.ink, 0.4f) }
                }
                Scene.trips -> {
                    d.cities.forEachIndexed { i, n -> val a = 0.05 + i * 0.35; MetalText(L10n.city(n), 124 * u, -6 * u, front, t, Modifier.come(Ease.out(t, a, a + 0.8), 50 * u)) }
                    said(L("Every day, planned."), Modifier.padding(top = (14 * u).dp).come(Ease.out(t, 1.1, 1.8), 24 * u))
                }
                Scene.end -> {}
            }
        }
    }
}

/** Their card, very close, a different part of it in each scene. The light finds the C, then rests. */
@Composable
private fun FilmArt(s: Scene, lit: Double) {
    val c = LocalContext.current; val key = wornKey(); val art = ImageBitmap.imageResource(CardArtwork.id(c, key, true).takeIf { it != 0 } ?: R.drawable.ios_card_street_pro)
    // How wide the card is drawn, and which point of it sits at which point of the screen, both in parts of the whole.
    val (wide, of, on) = when (s) {
        Scene.picks -> Triple(2.1f, Offset(0.45f, 0.22f), Offset(0.44f, 0.2f)); Scene.loved -> Triple(2.9f, Offset(0.52f, 0.64f), Offset(0.62f, 0.05f))
        Scene.trips -> Triple(2.3f, Offset(0.33f, 0.53f), Offset(0.5f, 0.13f)); Scene.questions -> Triple(2.7f, Offset(0.28f, 0.26f), Offset(0.5f, 0.2f)); else -> Triple(2.4f, Offset(0.7f, 0.2f), Offset(0.6f, 0.16f))
    }
    Canvas(Modifier.fillMaxSize().clearAndSetSemantics {}) {
        val w = size.width * wide; val h = w / MetalCardSize.RATIO
        // Never past an edge of the picture.
        val x = min(0f, max(size.width - w, on.x * size.width - of.x * w)); val y = min(0f, max(size.height - h, on.y * size.height - of.y * h))
        val less = (-0.5f * (1 - lit).toFloat()) * 255
        val dim = if (lit >= 1) null else ColorFilter.colorMatrix(ColorMatrix(floatArrayOf(1f, 0f, 0f, 0f, less, 0f, 1f, 0f, 0f, less, 0f, 0f, 1f, 0f, less, 0f, 0f, 0f, 1f, 0f)))
        clipRect { drawImage(art, dstOffset = IntOffset(x.toInt(), y.toInt()), dstSize = IntSize(w.toInt(), h.toInt()), alpha = (0.15 + 0.85 * lit).toFloat(), colorFilter = dim, filterQuality = FilterQuality.High) }
        drawRect(Brush.verticalGradient(0f to Dark.copy(alpha = 0.3f), 0.18f to Dark.copy(alpha = 0f), 0.28f to Dark.copy(alpha = 0f), 0.56f to Dark.copy(alpha = 0.8f), 0.86f to Dark))
    }
}

/** Their type's card as it is with Pro. */
@Composable
internal fun MyProCard(modifier: Modifier = Modifier) {
    val type = ArchetypeStore.current; val key = type?.key ?: "street"
    MetalCard(key, type?.title ?: "", Session.user?.displayName ?: "", Store.spotCount, modifier, worn = wornKey(), solid = true, seal = InviteLadder.hasSeal, background = type?.card?.background, foreground = type?.card?.foreground, label = type?.card?.label)
}

@Composable
private fun FilmEnd(time: () -> Double, week: ProNudge.Week?, done: ProTally.Done, close: () -> Unit) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val t = time(); val config = LocalConfiguration.current; val big = LocalDensity.current.fontScale > 1.5f
    // As it is now: they may have just said no, or changed their mind.
    val renews = week != null && (if (Pro.current?.trial == true) Pro.current?.renews == true else week.renews); val monthly = Pro.current?.productID == Pro.monthlyID
    val card = @Composable { m: Modifier -> Box(m.fillMaxWidth().come(Ease.out(t, 0.0, 1.1), 120f), Alignment.Center) { MyProCard(Modifier.widthIn(max = min(config.screenWidthDp * 0.66f, 320f).dp).heightIn(max = (config.screenHeightDp * 0.42f).dp)); } }
    val closing = @Composable { Column(Modifier.widthIn(max = 420.dp).padding(top = 24.dp).come(Ease.out(t, 1.1, 1.9), 24f), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Text(if (week != null) Pro.freeNow.over else L("Your Chili Pro"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink, textAlign = TextAlign.Center)
        Text(if (week != null) goesOn(week.ends, renews, Pro.plans.firstOrNull { it.id == Pro.current?.productID } ?: Pro.plans.firstOrNull { it.yearly }) else L("Since %@, on this phone.", dayMonth(done.since).replace(' ', '\u00A0')), style = Typo.body, color = Ember.ink.copy(alpha = 0.76f), textAlign = TextAlign.Center)
    } }
    // Back from Google Play's page.
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) { val o = androidx.lifecycle.LifecycleEventObserver { _, e -> if (e == androidx.lifecycle.Lifecycle.Event.ON_RESUME && week != null) scope.launch { Pro.refresh() } }; owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) } }
    Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 56.dp, bottom = 4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        // At the largest text sizes the words scroll, and the buttons stay where they are.
        if (big) Column(Modifier.weight(1f).verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) { card(Modifier.height(160.dp)); closing() }
        else { card(Modifier.weight(1f, fill = false)); closing(); Spacer(Modifier.weight(0.0001f)) }
        Spacer(Modifier.height(16.dp))
        if (week != null) Column(Modifier.widthIn(max = 504.dp).come(Ease.out(t, 1.7, 2.4), 14f), Arrangement.spacedBy(4.dp)) {
            EmberButton(if (monthly) L("Keep Pro") else L("Get the yearly plan")) { if (renews) close() else ManagePro.open(c) }
            Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).rowPress { if (renews) ManagePro.open(c) else close() }, Alignment.Center) { Text(if (renews) L("No thanks") else L("Go back to free Chili"), style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.62f)) }
        }
    }
}

/** The same words on the alerts. The store counts a change on the last day as too late. */
fun goesOn(ends: Instant, renews: Boolean, plan: Pro.Plan?): String {
    fun day(i: Instant) = dayMonth(i).replace(' ', '\u00A0')
    if (!renews) return L("Pro ends on %@. Your places, your map and Chili itself stay yours.", day(ends))
    val by = day(ends.minusSeconds(86_400))
    if (plan == null) return L("It carries on from %@. Change your mind any time before %@.", day(ends), by)
    return if (plan.yearly) L("%@ for all of it, from %@. Change your mind any time before %@.", plan.price, day(ends), by) else L("%@ a month for all of it, from %@. Change your mind any time before %@.", plan.price, day(ends), by)
}

/** At the top of the Chili Pro page: its first scene, standing still. A tap plays it. Not there until there's something to show. */
@Composable
fun ProFilmTile() {
    val d = ProTally.done; if (d.isEmpty) return
    var playing by remember { mutableStateOf(false) }; val c = LocalContext.current; val key = wornKey(); val f = GoingProLook.of(key).front.map { Color(0xFF000000 or it) }
    val art = ImageBitmap.imageResource(CardArtwork.id(c, key, true).takeIf { it != 0 } ?: R.drawable.ios_card_street_pro)
    // Dark art, so its words stay cream on a light page.
    CompositionLocalProvider(LocalDark provides true) {
        Column(Modifier.fillMaxWidth().pressable { playing = true }.semantics(mergeDescendants = true) { role = Role.Button }.clip(corner(Corner.tile)).drawBehind {
            val w = size.width * 1.5f
            clipRect { drawImage(art, dstOffset = IntOffset((-0.12f * w).toInt(), (-0.12f * w).toInt()), dstSize = IntSize(w.toInt(), (w / MetalCardSize.RATIO).toInt()), filterQuality = FilterQuality.High) }
            val h = w / MetalCardSize.RATIO
            drawRect(Brush.verticalGradient(0.15f to Color.Transparent, 0.42f to Color.Black.copy(alpha = 0.78f), startY = -0.12f * w, endY = -0.12f * w + h))
        }.heightIn(min = 260.dp).padding(20.dp), Arrangement.Bottom) {
            Spacer(Modifier.height(72.dp))
            MetalText(if (d.picks > 0) count(d.picks) else d.cities.firstOrNull()?.let { L10n.city(it) } ?: count(if (d.questions > 0) d.questions else d.opens), 112f, -5f, f, 9.0)
            Text(L("What Pro has done for you"), style = TypoStep.Group.style, color = Ember.ink)
        }
    }
    DarkCover(playing, { playing = false }) { ProFilm(null) { playing = false } }
}
