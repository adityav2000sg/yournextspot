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
import android.view.accessibility.AccessibilityManager
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.viewinterop.AndroidView
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/*
 * Going Pro (GoingPro.swift). The moment someone finds out they're Chili Pro: the screen goes dark, a big "Pro" is lit from behind, the card rises as a
 * black slab, the word drives into its logo, and from there the card turns to solid metal. The C never moves, only the light on it does. It plays right
 * after buying, when a yes to a purchase arrives later, and once for someone given First Edition and its free Pro: they press and hold to open that (it
 * opens by itself after five seconds). Reduce Motion and a screen reader go straight to the end.
 */

/** Decides when the moment plays outside the offer screen. */
object GoingPro {
    enum class Kind { gift, bought }
    var opening by mutableStateOf<Kind?>(null); private set
    /** Started with Home already there: Home stays underneath. */
    var overHome = false; private set
    private var lookedAt = Instant.now()
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** A yes to a purchase that hasn't been shown yet. */
    private var owed: Boolean get() = d.getBoolean("goingPro.owed", false); set(v) { d.edit().putBoolean("goingPro.owed", v).apply() }
    /** They opened it here and the account hasn't heard yet: whose it was. */
    private var opened: String? get() = d.getString("goingPro.opened", null); set(v) { d.edit().putString("goingPro.opened", v).apply() }
    private val due: Kind? get() {
        if (!Pro.active) return null
        val me = Session.user
        if (me?.gift == true && opened != me.id) return Kind.gift
        return if (owed) Kind.bought else null
    }
    /** `--es goingPro gift|bought` in a test build. */
    fun test(kind: String) { opening = if (kind == "gift") Kind.gift else Kind.bought }

    /** Chili came to the front. */
    fun cameBack(a: android.app.Activity) { lookedAt = Instant.now(); offerIfCalm(a) }
    /** The account just said there's something to open. Only right after Chili opened and with nothing in the way; else next time. */
    fun offerIfCalm(a: android.app.Activity) {
        if (due == null) return
        Session.scope.launch {
            delay(1000); val k = due
            if (opening != null || AppConfig.demo || k == null || Instant.now().epochSecond - lookedAt.epochSecond >= 20 || !a.hasWindowFocus() || ProNudge.busy.any { it() }) return@launch
            overHome = true; opening = k
        }
    }
    /** Asked to buy, and the yes came: shown at the next calm moment. */
    fun owe() { owed = true }
    /** They've seen the card turn: never again for this one. */
    fun saw(k: Kind) {
        owed = false; val me = Session.user?.id
        if (k != Kind.gift || AppConfig.demo || me == null) return
        opened = me; Session.scope.launch { tell() }
    }
    @Serializable private data class Seen(val giftSeen: Boolean = true)
    @Serializable private data class Answer(val user: MeUser)
    /** Tells the account, so it doesn't play on their other phone. Tried again whenever the account still thinks it's to come. */
    suspend fun tell() {
        val me = Session.user
        if (AppConfig.demo || me == null || me.gift != true || opened != me.id) return
        val body = kotlinx.serialization.json.buildJsonObject { put("giftSeen", kotlinx.serialization.json.JsonPrimitive(true)) }
        val r = try { Api.call<Answer>("PATCH", "/me", body) } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        if (Session.user?.id != me.id) return
        Session.save(r.user)
        // Given again one day, it's a new one to open.
        if (r.user.gift != true) opened = null
    }
    fun close() { opening = null; overHome = false }
}

// MARK: - Time

/** Seconds since it began, and how far the hold has got. Moved on once a frame. */
class GoingProClock {
    companion object {
        /** The beats, from the moment it begins: the word lights, the card comes back, the word goes, it strikes, the type, the button. */
        const val word = 0.55; const val card = 2.35; const val go = 2.72; const val hit = 3.2; const val text = hit + 0.95; const val button = hit + 1.5
        val rest = Offset(0.8f, 0.1f)
    }
    data class Now(val pre: Double = 0.0, val t: Double = 0.0, val held: Double = 0.0, val idle: Double = 0.0, val lampX: Double = 0.8, val lampY: Double = 0.1)
    var down = false; var aim = rest
    var now by mutableStateOf(Now()); private set
    private var last = 0L; private var waited = 0.0
    fun step(nanos: Long, kind: GoingPro.Kind, ready: Boolean) {
        val was = last; last = nanos
        // A stall is waited out: it carries on from the frame it stopped on.
        if (!ready || was == 0L || nanos <= was) return
        val d = min(0.05, (nanos - was) / 1e9); var n = now; val q = min(1.0, d * 5.6)
        n = n.copy(lampX = n.lampX + (aim.x - n.lampX) * q, lampY = n.lampY + (aim.y - n.lampY) * q)
        if (n.t > 0) { val t = n.t + d; now = n.copy(t = t, idle = if (t > hit) n.idle + d else n.idle); return }
        n = n.copy(pre = n.pre + d)
        if (kind == GoingPro.Kind.bought) { now = if (n.pre > 1.1) n.copy(t = 0.0001) else n; return }
        if (n.pre <= 3) { now = n; return }
        waited += d
        val held = (n.held + (if (down || waited > 5) d / 1.05 else -d * 2.2)).coerceIn(0.0, 1.0)
        now = n.copy(held = held, t = if (held >= 1) 0.0001 else 0.0)
    }
}

/** Where things are on this screen, in dp: the card as big as the words and the button leave room for, all of it together. */
class GoingProPlace(val wide: Float, val high: Float, top: Float, bottom: Float, words: Float) {
    val buttonTop = high - max(bottom, 12f) - 20 - 52
    val card: Rect; val wordsTop: Float
    init {
        val roof = top + 16; val room = buttonTop - roof; val gap = if (room < 600) 32f else 50f
        val tall = max(150f, min(min(room - gap - words - 24, wide * 0.77f * 1.4f), 560f)); val over = max(0f, room - tall - gap - words)
        card = Rect(Offset((wide - tall / 1.4f) / 2, roof + over * 0.3f), Size(tall / 1.4f, tall)); wordsTop = card.bottom + gap
    }
    /** Points in one unit of the picture, which is drawn for a card 300 wide. */
    val unit get() = card.width / 300
}

/** Everything on screen at one moment. */
class GoingProFrame(c: GoingProClock.Now, kind: GoingPro.Kind, p: GoingProPlace) {
    val picture = GoingProPicture(); val card: Rect; val corner: Double
    val intro: Double; val grown: Double; val before: Double; val pro: Double; val top: Double; val foot: Double
    var word = 0.0; var wordAt = Offset.Zero; var wordSize = 0.0; var wordFace = 0.0; var sweep = 0.0; var halo = 0.0; var flight = 0.0
    init {
        fun S(t: Double, a: Double, b: Double) = Ease.soft(t, a, b)
        val gift = kind == GoingPro.Kind.gift; val t = c.t; val u = p.unit; val begun = t > 0; val struck = t > GoingProClock.hit; val since = t - GoingProClock.hit
        val C = GoingProClock.card; val G = GoingProClock.go; val H = GoingProClock.hit; val W = GoingProClock.word
        intro = if (gift) 1.0 else S(c.pre, 0.05, 0.5); grown = if (gift) Ease.inOut(c.pre, 0.95, 1.75) else 1.0
        // The card: there, gone into the dark, back in front of the light, struck.
        val back = S(t, C - 0.1, H - 0.1); val flash = if (struck) exp(-since * 3.4) else 0.0; val shock = if (struck) exp(-since * 7) * cos(since * 10) else 0.0
        val gone = if (begun) S(t, 0.0, 0.5) else 0.0; val seen = if (begun) max(1 - gone, S(t, C - 0.05, C + 0.4)) else 1.0
        var size = if (begun) (if (t < C - 0.05) Ease.mix(if (gift) 0.988 else 1.0, 0.94, gone) else Ease.mix(0.90, 1.0, Ease.out(t, C - 0.05, H - 0.05))) else 1 - 0.012 * c.held
        size *= 1 - 0.030 * shock
        val lx = p.card.width * (1 - size).toFloat() / 2; val ly = p.card.height * (1 - size).toFloat() / 2
        val full = Rect(p.card.left + lx, p.card.top + ly, p.card.right - lx, p.card.bottom - ly); val tile = Rect(Offset(p.wide / 2 - 44, p.high / 2 - 44), Size(88f, 88f))
        card = if (grown < 1) Ease.rect(tile, full, grown) else full; corner = Ease.mix(20.0, 22.0 * p.card.width / 360, grown)
        // What's printed.
        val returns = S(t, H + 0.02, H + 0.3)
        before = if (gift) 0.0 else if (begun) (if (t < C) 1 - gone else 0.0) else 1.0
        top = if (begun) max(if (gift) 0.0 else 1 - Ease.part(t, 0.0, 0.35), returns) else if (gift) 0.0 else 1.0
        foot = if (struck) S(t, H + 0.42, H + 0.8) else top
        pro = if (struck) 1.0 else 0.0
        // Where the word lands: its own place in the logo.
        val (at, atSize) = GoingProWord.onCard; val k = card.width / 360; val landing = Offset(card.left + at.x * k, card.top + at.y * k)
        // The light on the metal: it comes in from the top left, settles, and never quite stops.
        val come = Ease.out(t, H + 0.1, H + 1.7)
        val lampX = if (struck) Ease.mix(-0.1, c.lampX + 0.05 * sin(c.idle * 0.6), come) else 0.8; val lampY = if (struck) Ease.mix(-0.25, c.lampY + 0.03 * sin(c.idle * 0.8), come) else 0.1
        val breath = if (gift && !begun) S(c.pre, 1.7, 2.5) * (0.30 + 0.05 * sin(c.pre * 2) + 0.85 * c.held) else 0.0; val dies = 1 - S(t, 0.0, 0.45)
        picture.centre = Offset(card.center.x / u, card.center.y / u); picture.half = Size(card.width / 2 / u, card.height / 2 / u); picture.corner = corner / u
        picture.shows = if (gift) S(c.pre, 1.0, 1.05) * seen else seen
        picture.behind = if (begun) max(back * (if (struck) 0.16 + 0.84 * flash else 1.0), if (gift) 1.15 * dies else 0.0) else breath
        picture.top = if (struck) 0.5 else 0.75
        picture.strike = Offset((landing.x - card.center.x) / u, (landing.y - card.center.y) / u)
        picture.spread = if (struck) Ease.mix(6.0, 560.0, Ease.part(t, H, H + 0.95).pow(0.8)) else 0.0
        picture.ring = if (struck) 1 - Ease.part(t, H + 0.15, H + 0.9) else 0.0
        picture.flood = 0.52 * flash * S(t, H, H + 0.05)
        picture.rim = if (begun) max(back * (if (struck) 0.22 + 0.9 * flash else 0.9), if (gift) dies else 0.0) else breath * 0.9
        picture.sealed = if (gift) 1.0 else if (begun) S(t, 0.0, 0.4) else 0.0
        picture.solid = if (struck) 1.0 else 0.0
        picture.lampX = lampX; picture.lampY = lampY
        picture.wordGlow = S(t, W + 0.1, W + 1) * (1 - S(t, C, G + 0.3))
        picture.turn = 0.9 * (1 - Ease.out(t, H + 0.1, H + 2.2)) + (lampX - 0.8) * 0.5
        // Pro.
        val middle = Offset(p.wide / 2, p.card.center.y + 68 * u); picture.word = Offset(middle.x / u, middle.y / u)
        if (begun && !struck) {
            val f = Ease.part(t, G, H); flight = f * f * f * (f * 0.4 + 0.6); word = S(t, W, W + 0.55)
            wordAt = Offset(Ease.mix(middle.x.toDouble(), landing.x.toDouble(), flight).toFloat(), Ease.mix(middle.y.toDouble(), landing.y.toDouble(), flight).toFloat())
            val big = min(186.0 * u, (p.wide - 44) / GoingProWord.shape.second.width / 1.03)
            wordSize = Ease.mix(big * Ease.mix(0.965, 1.03, Ease.part(t, W, G)), (atSize * k).toDouble(), flight)
            wordFace = S(t, W + 0.55, G); sweep = Ease.mix(-0.5, 1.75, Ease.inOut(t, W + 0.15, G + 0.15)); halo = 0.26 * S(t, W + 0.2, W + 1.1) * (1 - flight * 0.4)
        }
    }
}

// MARK: - The moment

private fun Modifier.arrive(q: Double) = graphicsLayer { alpha = q.toFloat(); translationY = 12 * density * (1 - q.toFloat()) }

/** `button`: under the card at the end. */
@Composable
fun GoingProView(kind: GoingPro.Kind, button: String, seen: () -> Unit = {}, done: () -> Unit) {
    val c = LocalContext.current; val d = LocalDensity.current; val quiet = standsStill(); var still by remember { mutableStateOf(quiet) }
    val clock = remember { GoingProClock() }; val sound = remember { GoingProSound(c) }; val stage = remember { if (quiet) null else GoingProStage(c) }
    var wordsTall by remember { mutableFloatStateOf(104f) }
    val type = ArchetypeStore.current; val own = type?.key ?: "street"; val worn = CardWear.worn(CardWear.choice, own); val look = GoingProLook.of(worn)
    val top = with(d) { WindowInsets.statusBars.getTop(this).toDp().value }; val bottom = with(d) { WindowInsets.navigationBars.getBottom(this).toDp().value }
    val first = Session.user?.displayName?.trim()?.split(" ")?.firstOrNull { it.isNotEmpty() } ?: ""
    LaunchedEffect(Unit) { sound.prepare(); if (ArchetypeStore.current == null) ArchetypeStore.load() }
    // No graphics, for whatever reason: the end of it is still true.
    LaunchedEffect(Unit) { delay(1500); if (stage?.ready != true) still = true }
    LaunchedEffect(still) { if (still) { Haptics.play(c, Feel.Success); seen(); return@LaunchedEffect }
        while (true) withFrameNanos { clock.step(it, kind, stage?.ready == true) } }
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) { val o = androidx.lifecycle.LifecycleEventObserver { _, e -> if (e == androidx.lifecycle.Lifecycle.Event.ON_STOP) sound.hush() }; owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o); sound.hush() } }

    CompositionLocalProvider(LocalDark provides true) { BoxWithConstraints(Modifier.fillMaxSize().background(Color(0.043f, 0.031f, 0.027f))) {
        val p = remember(maxWidth, maxHeight, top, bottom, wordsTall) { GoingProPlace(maxWidth.value, maxHeight.value, top, bottom, wordsTall) }
        val under = Modifier.offset(y = p.wordsTop.dp).align(Alignment.TopCenter).width(min(p.wide - 40, 560f).dp)
        val headline = @Composable { s: String, m: Modifier -> FitText(s, TypoStep.Large.style.copy(textAlign = TextAlign.Center), m, Ember.ink, 0.6f, 2) }
        @Composable fun ending(h: Double, l: Double, b: Double) {
            Column(under.onSizeChanged { wordsTall = it.height / d.density }, Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                headline(if (first.isEmpty()) L("You're Pro.") else L("You're Pro, %@.", first), Modifier.arrive(h).semantics { heading() })
                Text(proLine(kind), Modifier.widthIn(max = 330.dp).arrive(l), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
            }
            // Not there at all until its moment: anything that reads the screen would find a button nobody can see or press.
            if (b > 0) Box(Modifier.offset(y = p.buttonTop.dp).align(Alignment.TopCenter).widthIn(max = 504.dp).padding(horizontal = Theme.margin.dp).arrive(b)) { EmberButton(button, enabled = b > 0.5) { done() } }
        }
        if (still) {
            MyProCard(Modifier.offset(p.card.left.dp, p.card.top.dp).width(p.card.width.dp)); ending(1.0, 1.0, 1.0)
        } else {
            val now = clock.now; val f = GoingProFrame(now, kind, p)
            var struck by remember { mutableStateOf(false) }; var begun by remember { mutableStateOf(false) }
            SideEffect { stage?.draw(look, p.unit * d.density, f.picture) }
            LaunchedEffect(now.t > 0) { if (now.t > 0 && !begun) { begun = true; sound.play(); goingProFeel(c, GoingProClock.word, GoingProClock.hit) } }
            LaunchedEffect(now.t > GoingProClock.hit) { if (now.t > GoingProClock.hit && !struck) { struck = true; seen() } }
            // Holding: it gathers under the finger.
            val held = (now.held * 7).toInt(); var felt by remember { mutableIntStateOf(0) }
            LaunchedEffect(held) { if (held > felt && now.t == 0.0) Haptics.play(c, Feel.Soft, 0.25f + 0.1f * held); felt = held }
            Box(Modifier.fillMaxSize().pointerInput(p) { awaitEachGesture {
                fun aim(o: Offset) { clock.down = true; clock.aim = Offset((o.x / size.width).coerceIn(0.05f, 0.95f), (o.y / size.height * 1.1f - 0.1f).coerceIn(0f, 0.5f)) }
                aim(awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial).position)
                while (true) { val e = awaitPointerEvent(PointerEventPass.Initial); val one = e.changes.firstOrNull { it.pressed } ?: break; aim(one.position) }
                clock.down = false; clock.aim = GoingProClock.rest
            } }) {
                if (stage != null) AndroidView({ stage }, Modifier.fillMaxSize().alpha(f.intro.toFloat()).clearAndSetSemantics {})
                CardWords(f, worn, own)
                if (kind == GoingPro.Kind.gift) LaunchMark(now.pre, f, GoingPro.overHome)
                if (f.word > 0) TheWord(f, p, look)
                // Before it's opened. A purchase says nothing here.
                val gone = 1 - Ease.part(now.t, 0.0, 0.3)
                if (kind == GoingPro.Kind.gift && gone > 0) Column(under.alpha(gone.toFloat()).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                    headline(if (first.isEmpty()) L("You have a gift") else L("%@, you have a gift", first), Modifier.arrive(Ease.out(now.pre, 2.0, 2.8)))
                    Text(L("Press and hold to open it"), Modifier.alpha((Ease.out(now.pre, 2.4, 3.0) * (1 - 0.7 * now.held)).toFloat()), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
                }
                ending(Ease.out(now.t, GoingProClock.text, GoingProClock.text + 0.8), Ease.out(now.t, GoingProClock.text + 0.18, GoingProClock.text + 1), Ease.out(now.t, GoingProClock.button, GoingProClock.button + 0.8))
            }
        }
    } }
}
private fun proLine(kind: GoingPro.Kind): String {
    // The name stays on one line, in every language.
    if (kind == GoingPro.Kind.gift) return L("Your First Edition card, and a year of Chili Pro on us.").replace("Chili Pro", "Chili\u00A0Pro")
    val all = L("You can plan trips, get picks and ask Chili as much as you like."); val c = Pro.current ?: return all
    if (c.lifetime) return L("You can plan trips, get picks and ask Chili as much as you like, for good.")
    return if (c.trial && c.expires != null) all + " " + L("Free until %@.", dayMonth(c.expires)) else all
}

/** The card they had, in its light, until the dark takes it. Then what's printed on the new one. */
@Composable
private fun CardWords(f: GoingProFrame, worn: String, own: String) {
    val type = ArchetypeStore.current; val card = type?.card; val lit = f.before > 0; val isFirst = worn == CardWear.first; val k = f.card.width / MetalCardSize.WIDTH
    val finish = if (worn == own) CardFinish.worn(worn, !lit, card?.background, card?.foreground, card?.label) else CardFinish.worn(worn, !lit)
    Box(Modifier.offset(f.card.left.dp, f.card.top.dp).size(f.card.width.dp, f.card.height.dp).alpha(f.intro.toFloat()).clip(corner(f.corner.toFloat())).clearAndSetSemantics {}) {
        if (lit) CardArt(worn, finish, false, Modifier.alpha(f.before.toFloat()))
        CardPrint(finish, if (isFirst) "First Edition" else type?.title ?: "", if (isFirst) type?.title ?: "" else L("%lld spots", Store.spotCount), Session.user?.displayName ?: "", k, InviteLadder.hasSeal, f.pro.toFloat(), f.top.toFloat(), f.foot.toFloat())
    }
}

/** The launch screen's own tile, growing into the dark slab. The mark and its red go together. */
@Composable
private fun BoxScope.LaunchMark(pre: Double, f: GoingProFrame, overHome: Boolean) {
    val red = 1 - Ease.part(pre, 1.02, 1.36); val gone = 1 - Ease.part(pre, 1.0, 1.3); val side = (88 * Ease.mix(1.0, 1.7, f.grown)).toFloat()
    if (red > 0 && pre > 0.3) Box(Modifier.offset(f.card.left.dp, f.card.top.dp).size(f.card.width.dp, f.card.height.dp).alpha(red.toFloat()).background(Color(0xFF870F1D), corner(f.corner.toFloat())))
    if (gone > 0) Image(painterResource(R.drawable.ios_logo), null, Modifier.offset((f.card.center.x - side / 2).dp, (f.card.center.y - side / 2).dp).size(side.dp).alpha(gone.toFloat()).clip(corner(20 * side / 88)))
    val look = if (overHome) 0.0 else 1 - Ease.part(pre, 0.02, 0.3)
    if (look > 0) Box(Modifier.fillMaxSize().alpha(look.toFloat()).background(Ember.night), Alignment.Center) { Image(painterResource(R.drawable.ios_launch_mark), null) }
}

/** One word, as wide as the phone, lit from behind, then driven into the card. */
@Composable
private fun TheWord(f: GoingProFrame, p: GoingProPlace, look: GoingProLook) {
    val paint = remember { android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG) }; val path = remember { android.graphics.Path() }; val m = remember { android.graphics.Matrix() }
    Canvas(Modifier.fillMaxSize().clearAndSetSemantics {}) {
        val own = look.glow; val (shape, size) = GoingProWord.shape; val s = (f.wordSize * density).toFloat(); val cx = f.wordAt.x * density; val cy = f.wordAt.y * density
        fun mix(a: FloatArray, b: FloatArray, q: Double) = FloatArray(3) { a[it] + (b[it] - a[it]) * q.toFloat() }
        fun colour(a: FloatArray, alpha: Double = 1.0) = Color(a[0].coerceIn(0f, 1f), a[1].coerceIn(0f, 1f), a[2].coerceIn(0f, 1f), alpha.toFloat().coerceIn(0f, 1f)).toArgb()
        m.setScale(s, s); m.postTranslate(cx, cy); shape.transform(m, path)
        val w = size.width * s; val h = size.height * s; val x = cx - w / 2; val foot = cy + h / 2; val tile = android.graphics.Shader.TileMode.CLAMP
        drawIntoCanvas { cv -> val n = cv.nativeCanvas
            paint.reset(); paint.isAntiAlias = true
            paint.color = colour(mix(floatArrayOf(1f, 0.93f, 0.84f), own, 0.45), f.halo); paint.xfermode = android.graphics.PorterDuffXfermode(android.graphics.PorterDuff.Mode.ADD)
            paint.maskFilter = android.graphics.BlurMaskFilter((26 * p.unit * density * Ease.mix(1.0, 0.3, f.flight)).toFloat().coerceAtLeast(1f) * 1.7f, android.graphics.BlurMaskFilter.Blur.NORMAL)
            n.drawPath(path, paint)
            paint.reset(); paint.isAntiAlias = true; paint.alpha = (255 * f.word).toInt()
            // Dark metal first, then the light crosses it.
            val low = mix(floatArrayOf(0.13f, 0.10f, 0.09f), mix(floatArrayOf(1f, 0.95f, 0.90f), own, 0.10), max(f.wordFace, f.flight))
            val at = FloatArray(25) { it / 24f }; val stops = IntArray(25) { val u = it / 24.0; colour(mix(low, floatArrayOf(1f, 0.985f, 0.96f), exp(-((u - f.sweep) / 0.20).pow(2)))) }
            paint.shader = android.graphics.LinearGradient(x, foot - w * 0.5f, x + w, foot, stops, at, tile); n.drawPath(path, paint)
            // Polished: brighter at the top edge, falling away towards the foot.
            val fall = IntArray(9) { val u = it / 8.0; colour(floatArrayOf(0.078f, 0.047f, 0.031f), 0.42 * (1 - f.flight) * u * u * (3 - 2 * u)) }
            paint.shader = android.graphics.LinearGradient(0f, foot - h, 0f, foot, fall, FloatArray(9) { it / 8f }, tile); n.drawPath(path, paint)
        }
    }
}

/** It gathers under the word, strikes once, and rings on (Haptics.goingPro). */
private fun goingProFeel(c: android.content.Context, rise: Double, hit: Double) {
    val v = c.getSystemService(android.os.Vibrator::class.java) ?: return
    if (!v.hasVibrator()) return
    if (!v.hasAmplitudeControl()) { Session.scope.launch { delay((hit * 1000).toLong()); Haptics.play(c, Feel.Heavy) }; return }
    val step = 50L; val times = ArrayList<Long>(); val amps = ArrayList<Int>(); times += (rise * 1000).toLong(); amps += 0
    val n = ((hit - rise - 0.05) * 1000 / step).toInt(); val turn = rise + (hit - rise) * 0.7
    for (i in 0 until n) { val t = rise + i * step / 1000.0; val curve = if (t < turn) Ease.mix(0.05, 0.3, Ease.part(t, rise, turn)) else Ease.mix(0.3, 0.75, Ease.part(t, turn, hit - 0.06)); times += step; amps += (255 * 0.8 * curve).toInt().coerceAtLeast(1) }
    times += ((hit * 1000).toLong() - times.sum()).coerceAtLeast(1); amps += 0
    times += 40L; amps += 255
    for (i in 0 until 9) { times += step; amps += (255 * 0.5 * (1 - i / 9.0)).toInt().coerceAtLeast(1) }
    runCatching { v.vibrate(android.os.VibrationEffect.createWaveform(times.toLongArray(), amps.toIntArray(), -1)) }
}
