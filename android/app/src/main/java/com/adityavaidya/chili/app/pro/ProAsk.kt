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
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.booleanOrNull
import com.adityavaidya.chili.app.trips.TripRules
import java.time.LocalDate
import kotlin.math.max
import kotlin.math.min

/*
 * Asking for Pro: where a free limit ends (ProAsk.swift), when Chili opens (ProPromo.swift), and the card on Home (ProBanner.swift).
 * One photo, what they get, the button, and the free way on beside it. The limit and the price are always there, small and plain.
 */

private val Dark = Color(0.027f, 0.02f, 0.016f)

/** `up` lifts the photo so the words stay clear of the food. `other`: the way on without Pro; without one, the close button is. */
class ProAsk(val id: String, val photo: Int, val up: Float, val big: String, val line: String, val free: String, val other: String? = null, val from: ProFrom) {
    companion object {
        val receipt get() = ProAsk("receipt", R.drawable.ios_photo_oyster, 60f, L("Chili reads the receipt."), L("Every item and its price, ready to split. Typing the bill in works as it always has."),
            L("Five receipts a month are free."), L("Type it in"), ProFrom.receipt)
        fun list(other: String?) = ProAsk("list", R.drawable.ios_photo_yakitori, 40f, L("Make more lists"), L("Make as many as you like with Pro. The ones you have stay yours to change and share."), L("Three lists of your own are free."), other, ProFrom.list)
        fun hotTakes(what: String) = ProAsk("hottakes", R.drawable.ios_photo_old_fashioned, 40f, L("%@, in Hot Takes.", what), L("Where you went most, what you ordered and your top three, ready to share."), L("Your year in December is free."), null, ProFrom.hottakes)
        /** `photos`: Chili looks through photos too (PastFinds.on). */
        fun past(where: String?, photos: Boolean = false) = ProAsk("past", R.drawable.ios_photo_old_fashioned, 40f, where?.let { L("Find the places you went to in %@", it) } ?: L("Find places you went to over a year ago"),
            if (photos) L("Chili looks through your older plans and photos for where you ate and drank. Adding a place by hand is free, however long ago it was.") else L("Chili looks through your older plans for where you ate and drank. Adding a place by hand is free, however long ago it was."),
            L("The last 12 months are free."), null, ProFrom.past)
        fun tab(first: String?) = ProAsk("tab", R.drawable.ios_photo_oyster, 60f, L("Split bills with all your friends"),
            first?.let { L("Yours with %@ stays free. With Pro there's one for every friend, and a whole trip settles in as few payments as possible.", it) } ?: L("One for every friend, and a whole trip settles in as few payments as possible."),
            L("A tab with one friend is free."), null, ProFrom.tab)
        /** Your calendar, for the past or for a trip. The phone only asks once they have Pro. */
        fun calendar(trip: Boolean, other: String? = null) = ProAsk("calendar", if (trip) R.drawable.ios_photo_nigiri else R.drawable.ios_photo_old_fashioned, if (trip) 30f else 40f,
            if (trip) L("Plan around your calendar") else L("Find past visits in your calendar"),
            if (trip) L("Chili sees the flights, hotels and dinners you've booked, and finds somewhere good around them. Your calendar stays on your phone.")
            else L("Chili finds the restaurants, cafés and bars you booked, and asks how they were. Your calendar stays on your phone."),
            if (trip) L("Picking the dates yourself is free.") else L("Adding a place by hand is free."), other, ProFrom.calendar)
    }
}

/** Puts up the ask, then the plans in its place. `then` runs once they have Pro, `other` when they take the free way; both only once it's gone. */
@Composable
fun ProAsking(ask: ProAsk?, onDismiss: () -> Unit, other: () -> Unit = {}, then: () -> Unit = {}) {
    val scope = rememberCoroutineScope(); var last by remember { mutableStateOf<ProAsk?>(null) }; if (ask != null) last = ask
    fun leave(next: (() -> Unit)?) { onDismiss(); if (next != null) scope.launch { delay(420); next() } }
    val close = { leave(if (Pro.active) then else null) }; val busy = remember { mutableStateOf(false) }
    DarkCover(ask != null, { if (!busy.value) close() }) {
        var picking by remember(ask?.id) { mutableStateOf(false) }; val a = last ?: return@DarkCover
        Crossfade(picking, Modifier.background(Dark), Weight.fade(), label = "ask") { p ->
            if (p) ChiliProView(a.from, carriesOn = true, busyState = busy, close = close) else ProAskView(a, { picking = true }, { leave(other) }, close)
        }
    }
}

private val yearly get() = Pro.plans.firstOrNull { it.yearly }

/** The photo, and a column of words at its foot no larger than the picture allows. */
@Composable
private fun Poster(photo: Int, up: Float, most: Float, top: @Composable RowScope.() -> Unit, words: @Composable ColumnScope.(u: Float) -> Unit) = BoxWithConstraints(Modifier.fillMaxSize().background(Dark)) {
    val u = min(min(maxWidth.value / 390f, maxHeight.value / 844f), 1.5f); val d = LocalDensity.current; val roof = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    PhotoBehind(photo, up)
    // Any larger and the words cover their own picture.
    CompositionLocalProvider(LocalDensity provides Density(d.density, min(d.fontScale, most))) {
        Column(Modifier.align(Alignment.BottomCenter).widthIn(max = 560.dp).fillMaxWidth().heightIn(max = maxHeight - roof - 64.dp).padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp).navigationBarsPadding()) { words(u) }
        Row(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp), Arrangement.SpaceBetween, Alignment.CenterVertically, top)
    }
}
@Composable
private fun big(points: Float, tight: Float) = Typo.fixedDisplay(points).copy(letterSpacing = fixedSp(tight), lineHeight = fixedSp(points * 0.96f))

@Composable
private fun ProAskView(ask: ProAsk, go: () -> Unit, other: () -> Unit, close: () -> Unit) = Poster(ask.photo, ask.up, 1.6f, { IconCircle("xmark", L("Close"), overImagery = true) { close() } }) { u ->
    val y = yearly; val trial = y?.trial == true
    Column(Modifier.semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(12.dp)) {
        FitText(ask.big, big(48 * u, -1.5f * u), color = Ember.cream, minScale = 0.6f, maxLines = 4)
        Text(ask.line, style = Typo.body, color = Ember.ink.copy(alpha = 0.8f))
    }
    EmberButton(if (trial) y!!.free.button else L("See the prices"), Modifier.padding(top = 32.dp), action = go)
    if (ask.other != null) QuietButton(ask.other, Modifier.padding(top = 12.dp), action = other)
    Text(if (y == null) ask.free else ask.free + " " + (if (!trial) L("Pro is %@ a year.", y.price) else if (y.free == Pro.FreeTime.month) L("Pro is %@ a year after the free month.", y.price) else L("Pro is %@ a year after the free time.", y.price)),
        Modifier.fillMaxWidth().padding(top = 12.dp), style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.76f), textAlign = TextAlign.Center)
}

/** A photo from the set, filling the page and fading into the dark the words sit on. */
@Composable
fun PhotoBehind(photo: Int, up: Float) {
    val art = ImageBitmap.imageResource(photo)
    Canvas(Modifier.fillMaxSize().clearAndSetSemantics {}) {
        // Drawn for a tall phone (390 by 847). A shorter screen lifts it by part of what's missing; a wide one fills its width.
        val h = size.width * 2868f / 1320f; val u = min(size.width / 390f, size.height / 844f)
        val y = min(up * u + max(0f, h - size.height) * (if (size.width > 600 * density) 0.18f else 0.42f), max(0f, h - size.height * 0.6f))
        clipRect { drawImage(art, dstOffset = IntOffset(0, -y.toInt()), dstSize = IntSize(size.width.toInt(), h.toInt()), filterQuality = FilterQuality.High) }
        drawRect(Brush.verticalGradient(0f to Dark.copy(alpha = 0.28f), 0.16f to Dark.copy(alpha = 0f), 0.26f to Dark.copy(alpha = 0f), 0.54f to Dark.copy(alpha = 0.8f), 0.8f to Dark))
    }
}

// MARK: - When Chili opens

/** One still picture, there at once and gone with one tap: three take turns, so it's never the same one twice in a row. */
class ProPromo(val photo: Int, val up: Float, val big: String, val size: Float, val then: String?, val line: String) {
    /** How many lines the big words may take, so a long word shrinks to fit instead of breaking in two. */
    val lines: Int get() = if (size < 80) 6 else max(big.split("\n").size, if (big.any { it.isWhitespace() }) 2 else 1)
    companion object {
        /** `--ei proPromo 0` in a test build: a certain one. */
        var test = -1
        val all get() = listOf(
            ProPromo(R.drawable.ios_photo_nigiri, 30f, L("Tokyo"), 140f, L("Every day, planned."), L("Tell Chili where you're going and it plans where to eat.")),
            ProPromo(R.drawable.ios_photo_fried_chicken, 50f, L("“Rooftop, four of us, nothing fancy.”"), 62f, null, L("Chili suggests places based on what you've liked.")),
            ProPromo(R.drawable.ios_photo_yakitori, 40f, L("Where\ntonight?"), 98f, null, L("Ask Chili for a place as often as you like.")))
        fun next(): ProPromo {
            all.getOrNull(test)?.let { return it }
            val d = ChiliApp.instance.getSharedPreferences("chili.defaults", 0); val n = d.getInt("pro.promo", 0)
            d.edit().putInt("pro.promo", (n + 1) % all.size).apply()
            return all[n % all.size]
        }
    }
}

/** What comes up on opening: the picture, then the plans in its place. */
@Composable
fun ProOpening(show: Boolean, onDismiss: () -> Unit) {
    val busy = remember { mutableStateOf(false) }
    DarkCover(show, { if (!busy.value) onDismiss() }) {
        val promo = remember { ProPromo.next() }; var picking by remember { mutableStateOf(false) }
        LaunchedEffect(Unit) { ProNudge.priceShown(); ProSeen.count(ProSeen.Did.seen, ProFrom.open) }
        Crossfade(picking, Modifier.background(Dark), Weight.fade(), label = "promo") { p -> if (p) ChiliProView(ProFrom.open, busyState = busy, close = onDismiss) else ProPromoView(promo, { picking = true }, onDismiss) }
    }
}

@Composable
private fun ProPromoView(promo: ProPromo, go: () -> Unit, close: () -> Unit) = Poster(promo.photo, promo.up, 1.9f, {
    IconCircle("xmark", L("Close"), overImagery = true) { close() }; Box(Modifier.clearAndSetSemantics {}) { CardLogo(Color.White, pro = 1f) }
}) { u ->
    val y = yearly; val trial = y?.trial == true
    Column(Modifier.semantics(mergeDescendants = true) { heading() }) {
        FitText(promo.big, big(promo.size * u, -0.045f * promo.size * u), Modifier.widthIn(max = (342 * u).dp), Ember.cream, 0.4f, promo.lines)
        if (promo.then != null) FitText(promo.then, big(40 * u, -1.2f * u), Modifier.padding(top = 12.dp).widthIn(max = (342 * u).dp), Ember.ink, 0.6f, 3)
        Text(promo.line, Modifier.padding(top = 12.dp), style = Typo.body, color = Ember.ink.copy(alpha = 0.76f))
    }
    EmberButton(if (trial) y!!.free.button else L("Pick your Pro"), Modifier.padding(top = 32.dp), action = go)
    if (y != null) Text(if (trial) L("Then %@ a year. Change your mind any time.", y.price) else L("%@ a year. Change your mind any time.", y.price), Modifier.fillMaxWidth().padding(top = 12.dp), style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.76f), textAlign = TextAlign.Center)
}

// MARK: - Always on Home

/**
 * What the server says about the Pro card on Home, so it can be switched off or reworded without an update. Whatever is missing or can't
 * be read is as if it wasn't sent: the card shows, in its built-in words.
 */
class ProBannerSetting(sent: JsonObject?) {
    val on: Boolean = (sent?.get("on") as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull ?: true
    private val lines = sent?.get("lines") as? JsonObject
    /** The server's words in the language Chili is in. Null when it has none: then the built-in ones, never English by surprise. */
    fun words(language: String): List<Pair<String, String>>? {
        // One language that can't be read, and none of them count (as Swift decodes them).
        fun read(l: String): List<List<String>>? = (lines?.get(l) as? JsonArray)?.map { row -> (row as? JsonArray)?.map { (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.contentOrNull ?: return null } ?: return null }
        if (lines == null || lines.keys.any { read(it) == null }) return null
        val said = read(language) ?: read(language.substringBefore('-')) ?: return null
        return said.mapNotNull { l -> if (l.size < 2) null else (l[0].trim() to l[1].trim()).takeIf { it.first.isNotEmpty() && it.second.isNotEmpty() } }.ifEmpty { null }
    }
}

/** One card under Home's four actions, for anyone without Pro. A different line each day. Not there when Pro isn't on sale. */
@Composable
fun ProBanner(modifier: Modifier = Modifier) {
    var picking by remember { mutableStateOf(false) }; val setting = ProBannerSetting(Session.user?.proBanner)
    if (Pro.canBuy && !Pro.active && setting.on) {
        val own = listOf(L("Where tonight?") to L("Chili suggests places based on what you've liked."), L("Going somewhere?") to L("Tell Chili where you're going and it plans where to eat."), L("Can't decide?") to L("As many picks as you want."))
        val sent = setting.words(L10n.language)
        // The first trip is free: trips aren't sold to somebody who hasn't had theirs.
        val days = sent ?: if (TripRules.mine == null) listOf(own[0], own[2]) else own
        val (title, line) = days[Math.floorMod(LocalDate.now().toEpochDay(), days.size)]; val big = LocalDensity.current.fontScale > 1.5f
        val words = @Composable { m: Modifier -> Column(m, Arrangement.spacedBy(4.dp)) { Text(title, style = TypoStep.Section.style, color = Ember.paper); Text(line, style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.9f)) } }
        val pill = @Composable { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Text("Pro", Modifier.background(Ember.paper, Capsule).padding(horizontal = 8.dp, vertical = 4.dp), style = scaled(13f, FontWeight.Bold, 1.5f), color = Ember.yes)
            androidx.compose.material3.Icon(sf("chevron.right"), null, Modifier.size(16.dp), tint = Ember.paper)
        } }
        Box(modifier.fillMaxWidth().pressable { picking = true }.background(Ember.yes, corner(Corner.hero)).padding(horizontal = 20.dp, vertical = 16.dp).clearAndSetSemantics { contentDescription = "$title $line Chili Pro"; role = Role.Button }) {
            if (big) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { words(Modifier); pill() } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { words(Modifier.weight(1f)); pill() }
        }
    }
    ProCover(picking, { picking = false }, ProFrom.home)
}
