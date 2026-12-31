package com.adityavaidya.chili.app.passport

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
import androidx.compose.ui.input.pointer.pointerInput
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

import androidx.compose.animation.*
import com.adityavaidya.chili.core.AppConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.max
import kotlin.math.min

/* Your eating type at the top of Passport, and its own page (TypeHero.swift, TypeFit.swift). */

// MARK: The art

private object TypeArtStore {
    class Art(val image: ImageBitmap, val dark: Boolean)
    val kept = mutableStateMapOf<String, Art>()
    suspend fun load(url: String) {
        if (kept[url] != null) return
        // Kept on the phone too, so the page has its art without a connection.
        val file = java.io.File(com.adityavaidya.chili.ChiliApp.instance.cacheDir, "typeart").apply { mkdirs() }.resolve(url.substringAfter("//").replace('/', '_'))
        kept[url] = withContext(Dispatchers.IO) {
            runCatching {
                if (!file.exists()) { val part = java.io.File(file.path + ".part"); java.net.URL(url).openStream().use { i -> part.outputStream().use { i.copyTo(it) } }; part.renameTo(file) }
                android.graphics.BitmapFactory.decodeFile(file.path)?.let { Art(it.asImageBitmap(), isDark(it)) }
            }.getOrNull()
        } ?: return
    }
    /** The average brightness of where the words sit (the left of the art, from a quarter of the way down), shrunk to 8 by 8: under 45% is dark. */
    private fun isDark(b: android.graphics.Bitmap): Boolean {
        val part = android.graphics.Bitmap.createBitmap(b, 0, (b.height * 0.22).toInt(), max(1, (b.width * 0.65).toInt()), max(1, (b.height * 0.45).toInt()))
        val small = android.graphics.Bitmap.createScaledBitmap(android.graphics.Bitmap.createScaledBitmap(part, 64, 64, true), 8, 8, true); var sum = 0.0
        for (y in 0 until 8) for (x in 0 until 8) { val p = small.getPixel(x, y); sum += 0.299 * ((p shr 16) and 0xFF) + 0.587 * ((p shr 8) and 0xFF) + 0.114 * (p and 0xFF) }
        return sum / 64 / 255 < 0.45
    }
}
/** Light mode never borrows the dark art: a card saved before light art existed has no heroLight, so it's worked out from the dark one's address. */
private fun artUrl(card: Archetype.Card?, dark: Boolean): String? {
    val s = if (dark) card?.hero else card?.heroLight ?: card?.hero?.replace("-hero@", "-herolight@")
    // The one C, drawn again for 1.3.6: same names, one folder along.
    return s?.replace("/brand/cards/", "/brand/cards2/")
}

/** While the art loads: the card's own colour (dark), a wash of it on the page (light, and a pale card in dark). */
@Composable
private fun TypeArt(key: String, art: TypeArtStore.Art?, modifier: Modifier) = Box(modifier) {
    val base = CardFinish.of(key).base
    if (LocalDark.current && !CardFinish.solidSub.containsKey(key)) Box(Modifier.fillMaxSize().background(base)) else Box(Modifier.fillMaxSize().background(Theme.ground).background(base.copy(alpha = 0.14f)))
    AnimatedVisibility(art != null, enter = fadeIn(tween(350)), exit = fadeOut(tween(0))) {
        var last by remember { mutableStateOf(art) }; if (art != null) last = art
        last?.let { Image(it.image, null, Modifier.fillMaxSize(), alignment = Alignment.TopCenter, contentScale = ContentScale.Crop) }
    }
}

/** Drawn, and taking no height of its own. */
fun Modifier.noHeight(up: Dp = 0.dp) = layout { m, c -> val p = m.measure(c.copy(minHeight = 0, maxHeight = Constraints.Infinity)); layout(p.width, 0) { p.place(0, -up.roundToPx()) } }

/** Whether a type's art is dark, once it's loaded: the words over it follow it. Until then, the phone's mode. */
@Composable
fun typeArtDark(card: Archetype.Card?): Boolean { val dark = LocalDark.current; return artUrl(card, dark)?.let { TypeArtStore.kept[it] }?.dark ?: dark }

/** A type's art across the top of a page, quiet behind the words at its left and faded into the page at its foot. */
@Composable
fun TypeBackdrop(key: String, card: Archetype.Card?, height: Dp, modifier: Modifier = Modifier) {
    val dark = LocalDark.current; val url = artUrl(card, dark); LaunchedEffect(url) { url?.let { TypeArtStore.load(it) } }
    val art = url?.let { TypeArtStore.kept[it] }; val narrow = LocalConfiguration.current.screenWidthDp < 500; val shade = if (art?.dark ?: dark) Color.Black else Color.White
    Box(modifier.fillMaxWidth().requiredHeight(height).graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }.drawWithContent {
        drawContent()
        // On a phone the ring runs behind the words, so it's quietened there and the words stay readable.
        if (narrow) {
            val r = Rect(Offset.Zero, size); drawContext.canvas.saveLayer(r, Paint())
            drawRect(Brush.horizontalGradient(0f to shade.copy(alpha = 0.72f), 0.45f to shade.copy(alpha = 0.6f), 0.72f to shade.copy(alpha = 0f)))
            drawRect(Brush.verticalGradient(0.12f to Color.Transparent, 0.34f to Color.Black), size = androidx.compose.ui.geometry.Size(size.width + 1f, size.height + 1f), blendMode = BlendMode.DstIn); drawContext.canvas.restore()
        }
        // Fade the art itself away: the page shows through, no band drawn over it.
        drawRect(Brush.verticalGradient(0f to Color.Black, 0.62f to Color.Black, 1f to Color.Transparent), size = androidx.compose.ui.geometry.Size(size.width + 1f, size.height + 1f), blendMode = BlendMode.DstIn)
    }) { TypeArt(key, art, Modifier.fillMaxSize()) }
}

/**
 * The hero: art, faded into the page at the bottom, with the type set over it. [hugs]: the page goes on 32 under the last line, over the
 * foot of the art, however few lines there are. The words go light on dark art and dark on light art, whatever the phone's mode.
 */
@Composable
fun TypeHero(key: String, title: String, card: Archetype.Card?, modifier: Modifier = Modifier, line: String? = null, eyebrow: String = L("Your eating type"), also: String? = null,
             height: Dp = 520.dp, oneLine: Boolean = false, textTop: Dp = 190.dp, hugs: Boolean = false, accessory: (@Composable () -> Unit)? = null) {
    val dark = LocalDark.current; val url = artUrl(card, dark); LaunchedEffect(url) { url?.let { TypeArtStore.load(it) } }
    val onDark = url?.let { TypeArtStore.kept[it] }?.dark ?: dark
    val shown = if (oneLine || !title.startsWith("The ") || title.length <= 10) listOf(title) else listOf("The", title.drop(4))
    Box(modifier.fillMaxWidth().then(if (hugs) Modifier else Modifier.clipToBounds().heightIn(min = height))) {
        // Takes no room of its own when the words decide the height: the page's next part runs over its foot.
        TypeBackdrop(key, card, height, if (hugs) Modifier.noHeight() else Modifier)
        CompositionLocalProvider(LocalDark provides onDark) {
            Column(Modifier.padding(start = Theme.margin.dp, end = Theme.margin.dp, top = textTop, bottom = 32.dp), Arrangement.spacedBy(12.dp)) {
                Text(eyebrow, style = scaled(15f, FontWeight.SemiBold, 1.8f), color = Ember.ink.copy(alpha = 0.75f))
                Column(Modifier.semantics(mergeDescendants = true) { heading() }) { shown.forEach { FullName(it, step = if (oneLine) TypoStep.Large else TypoStep.Poster) } }
                if (!line.isNullOrEmpty()) Text(line, Modifier.widthIn(max = 270.dp), style = scaled(17f, cap = 1.8f).copy(lineHeight = 22.sp), color = Ember.ink)
                if (!also.isNullOrEmpty()) Text(also, Modifier.widthIn(max = 300.dp), style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.7f))
                accessory?.let { Box(Modifier.padding(top = 8.dp)) { it() } }
            }
        }
    }
}

// MARK: How close someone is to each type

/** A visit, as the sums see it. The same sums as the server's (lib/archetype.ts), which has the last word on which type they are. */
data class Went(val kind: String, val moment: String, val verdict: Int, val city: String, val area: String, val place: String)
val Visit.went: Went get() = Went(place.experience.raw, moment, rating.raw, if (place.cityKey == Facts.nowhere) "" else place.cityKey, place.areaName ?: "", Outlet.key(place))

object TypeFit {
    enum class Of { Percent, Areas, Cities, PerPlace, Rating }
    /** [figure]: their own number, in the type's unit. [strength]: 1 is where the type starts. */
    data class Fit(val key: String, val figure: Double, val unit: Of, val strength: Double)

    private val mornings = setOf("Breakfast", "Brunch", "Early morning", "Morning")
    private fun late(v: Went) = v.moment == "Late night" || (v.kind == "bar" && v.moment == "Evening")

    /** Closest first. Nothing before four visits, as on the server. */
    fun all(vs: List<Went>): List<Fit> {
        if (vs.size < 4) return emptyList()
        val n = vs.size.toDouble(); val places = vs.map { it.place }.toSet().size; val out = mutableListOf<Fit>()
        fun share(f: (Went) -> Boolean) = vs.count(f) / n
        fun percent(key: String, s: Double, need: Double) { out += Fit(key, s * 100, Of.Percent, s / need) }
        percent("night", share(::late), 0.4)
        val am = vs.filter { it.moment in mornings }; val coffee = am.count { it.kind == "coffee" }
        percent(if (coffee * 2 > am.size) "ritual" else "brunch", am.size / n, 0.4)
        if (vs.filter { it.kind == "coffee" }.map { it.place }.toSet().size >= 3) percent("cafe", share { it.kind == "coffee" }, 0.5)
        percent("cocktail", share { it.kind == "bar" }, 0.4)
        if (places >= 8 && places / n >= 0.85) { val areas = vs.filter { it.area.isNotEmpty() }.map { it.city + "|" + it.area }.toSet().size; out += Fit("explorer", areas.toDouble(), Of.Areas, areas / 8.0) }
        val cities = (vs.map { it.city }.toSet() - "").size; out += Fit("globetrotter", cities.toDouble(), Of.Cities, cities / 4.0)
        if (places >= 2) out += Fit("loyalist", n / places, Of.PerPlace, n / places / 1.7)
        val rated = vs.map { it.verdict }.filter { it > 0 }
        if (rated.size >= 8) { val avg = rated.sum().toDouble() / rated.size; out += Fit("critic", avg, Of.Rating, max(0.0, (3.6 - avg) / 0.6)); percent("enthusiast", rated.count { it == 5 }.toDouble() / rated.size, 0.5) }
        return out.sortedByDescending { it.strength }
    }

    /** How many of the visits (or ratings) make them this type, out of how many. Null where it isn't a count. */
    fun count(key: String, vs: List<Went>): Pair<Int, Int>? {
        val rated = vs.filter { it.verdict > 0 }; val places = vs.map { it.place }.toSet().size
        return when (key) {
            "night" -> vs.count(::late) to vs.size
            "brunch", "ritual" -> vs.count { it.moment in mornings } to vs.size
            "cafe" -> vs.count { it.kind == "coffee" } to vs.size
            "cocktail" -> vs.count { it.kind == "bar" } to vs.size
            "explorer" -> places to vs.size
            "loyalist" -> vs.size - places to vs.size
            "critic" -> rated.count { it.verdict <= 3 } to rated.size
            "enthusiast" -> rated.count { it.verdict == 5 } to rated.size
            else -> null
        }?.takeIf { it.first > 0 }
    }
}

/** The types in words (TypeWords). */
object TypeWords {
    fun tint(key: String): Color = lerp(CardFinish.dot(key), Color.Black, 0.3f)
    fun reason(key: String, n: Int, of: Int): String? = when (key) {
        "night" -> L("%lld of your %lld visits were late at night, or to a bar in the evening", n, of)
        "brunch" -> L("%lld of your %lld visits were for breakfast or brunch", n, of)
        "ritual" -> L("%lld of your %lld visits were in the morning", n, of)
        "cafe" -> L("%lld of your %lld visits were to cafés", n, of)
        "cocktail" -> L("%lld of your %lld visits were to bars", n, of)
        "explorer" -> L("%lld of your %lld visits were to a new place", n, of)
        "loyalist" -> L("%lld of your %lld visits were to a place you'd been before", n, of)
        "critic" -> L("%lld of your %lld ratings are Solid or lower", n, of)
        "enthusiast" -> L("%lld of your %lld ratings are Obsessed", n, of)
        else -> null
    }
    /** Your own number for a type. */
    fun figure(f: TypeFit.Fit): String {
        val one = java.text.NumberFormat.getInstance(Days.locale).apply { maximumFractionDigits = 1; minimumFractionDigits = 0 }.format(f.figure)
        return when (f.unit) {
            TypeFit.Of.Percent -> L("You're at %lld%%", Math.round(f.figure).toInt()); TypeFit.Of.Areas -> L("Your areas: %lld", f.figure.toInt())
            TypeFit.Of.Cities -> L("Your cities: %lld", f.figure.toInt()); TypeFit.Of.PerPlace -> L("Your visits per place: %@", one); TypeFit.Of.Rating -> L("Your average rating: %@ out of 5", one)
        }
    }
}

// MARK: The type page

/** The card as you wear it, wherever it's shown whole. */
@Composable
fun MyCard(a: Archetype, modifier: Modifier = Modifier, name: String = Session.user?.displayName ?: "", spots: Int = Store.spotCount) = MetalCard(a.key, a.title, name, spots, modifier, worn = CardWear.worn(CardWear.choice, a.key), solid = Pro.active, seal = InviteLadder.hasSeal,
    background = a.card?.background, foreground = a.card?.foreground, label = a.card?.label)

@Composable
fun TypePageView() {
    HideTabBar()
    val a = ArchetypeStore.current; val pages = LocalPages.current; val scroll = rememberScrollState(); var finishes by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { ArchetypeStore.load() }
    val past = with(LocalDensity.current) { scroll.value.toDp() > 240.dp }; val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        if (a != null) Column(Modifier.fillMaxSize().verticalScroll(scroll).navigationBarsPadding().padding(bottom = 48.dp)) {
            // Room for the words on the art, more of it with larger text.
            val text = (200 * LocalDensity.current.fontScale).coerceIn(200f, 360f)
            TypeHero(a.key, a.title, a.card, height = (240 + text).dp, oneLine = true, textTop = 240.dp, hugs = true)
            // One gap between sections, all the way down, and the same one under the words on the art.
            Column(Modifier.padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(32.dp)) {
                Why(a); val creds = Cred.clean(a.creds); if (creds.isNotEmpty()) Creds(creds)
                Part(L("Your Chili card")) { YourCard(a) { finishes = true } }
                AllTypesRow(a) { pages.push(AllTypes) }
            }
        }
        // At the top the art runs behind the glass back button; scrolled past it, a solid bar with the type's name.
        PageBar(if (past) a?.title ?: "" else "", ground = past)
    }
    Sheet(finishes, { finishes = false }) { FinishPicker() }
}
data object AllTypes : Page

@Composable
private fun Part(title: String, content: @Composable () -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { Text(title, Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink); content() }

/** The reason first, counted from your own visits, then where, then what kind. */
@Composable
private fun Why(a: Archetype) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(32.dp)) {
    val n = TypeFit.count(a.key, Store.visits.map { it.went })
    val areas = Store.stamps.sortedWith(compareByDescending<AreaStamp> { it.visits }.thenByDescending { it.last }).map { it.area }
    val cities = Facts.most(Store.visits.filter { it.place.cityKey != Facts.nowhere }.map { it.place.cityKey to it }).map { L10n.city(it.key) }
    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(n?.let { TypeWords.reason(a.key, it.first, it.second) } ?: eatingTypes[a.key]?.earns ?: "", Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        n?.let { CountStrip(it.first, it.second, TypeWords.tint(a.key)) }
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(20.dp), Alignment.Top) {
        if (areas.isNotEmpty()) Amount(areas.size, countLabel(L("%lld areas", areas.size)), areas, Modifier.weight(1f))
        if (cities.isNotEmpty()) Amount(cities.size, countLabel(L("%lld cities", cities.size)), cities, Modifier.weight(1f))
    }
    if (Store.visits.isNotEmpty()) Mix(Facts.mix(Store.visits))
}
/** A big number, its word, and the first few by name. */
@Composable
private fun Amount(n: Int, label: String, names: List<String>, modifier: Modifier) = Column(modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
    Text(whole(n), style = TypoStep.Hero.style, color = Ember.ink); Text(label, style = Typo.headline, color = Ember.ink)
    Text(if (names.size > 4) L("%@ and %lld more", names.take(3).joinToString(", "), names.size - 3) else names.joinToString(", "), style = Typo.subheadline, color = Ember.ink2)
}
internal fun whole(n: Int): String = java.text.NumberFormat.getIntegerInstance(Days.locale).format(n)

/** Restaurants, cafés and bars as wide as their share of your visits, each in its colour. */
@Composable
private fun Mix(m: List<Pair<Experience, Int>>) = Part(L("Restaurants, cafés and bars")) {
    val pages = LocalPages.current; val parts = m.zip(Facts.percents(m.map { it.second })).filter { it.first.second > 0 }.map { it.first.first to it.second }
    Row(Modifier.fillMaxWidth().height(56.dp).clearAndSetSemantics {}, Arrangement.spacedBy(4.dp)) { parts.forEach { (e, s) -> KindLight(e, Modifier.weight(max(s, 4).toFloat()).fillMaxHeight().clip(corner(Corner.small))) } }
    Flow(spacing = 16.dp) { parts.forEach { (e, s) -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(8.dp).background(e.flat, CircleShape)); Text("${e.title} $s%", style = Typo.subheadline, color = Ember.ink) } } }
    TextLink(L("Your week and who you go with")) { pages.push(Route.EatingType) }
}

/** What the best-of lists say about you, each in the colour of what it's about. A tap opens the list behind it. */
@Composable
private fun Creds(creds: List<Cred>) = Part(L("From the best-of lists")) {
    val pages = LocalPages.current
    creds.forEach { c ->
        val list = c.lists.firstOrNull(); val kind = if (c.key == "coffee") Experience.Coffee else if (c.key == "bars") Experience.Bar else Experience.Restaurant
        Box(Modifier.fillMaxWidth().clip(corner(Corner.card)).then(if (list != null) Modifier.pressable { pages.push(GuideBook(GuideProgress.book(list))) } else Modifier).semantics(mergeDescendants = true) {}, Alignment.BottomStart) {
            KindLight(kind, Modifier.matchParentSize())
            Row(Modifier.fillMaxWidth().heightIn(min = 128.dp).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.Bottom) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(c.title.unbroken, style = TypoStep.Section.style, color = Ember.paper); if (c.fact.isNotEmpty()) Text(c.fact, style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.92f)) }
                if (list != null) Box(Modifier.size(44.dp).background(Ember.paper, CircleShape), Alignment.Center) { Icon(sf("chevron.right"), null, Modifier.size(20.dp), tint = Theme.inkOnLight) }
            }
        }
    }
}

@Composable
private fun YourCard(a: Archetype, pick: () -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
    val worn = CardWear.worn(CardWear.choice, a.key); val first = worn == CardWear.first
    MyCard(a, Modifier.widthIn(max = 362.dp).fillMaxWidth().padding(bottom = 8.dp))
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Text(if (first) "First Edition" else L("%@ finish", finishName(worn)), style = TypoStep.Group.style, color = Ember.ink, textAlign = TextAlign.Center)
        // "Keeps itself up to date in Wallet" is Apple's: here the card lives in the app.
        Text(if (first) L("For the first people on Chili.") else if (worn != a.key) L("Your pick. It stays the same when your type changes.") else L("Every %@ gets this one. It changes when your type does.", a.title.replace("The ", "")), style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center)
    }
    GlassButton(L("Pick another finish"), icon = "creditcard", height = 52.dp, wide = true) { pick() }
}

/** The types as cards, yours first, and the way to all of them. */
@Composable
private fun AllTypesRow(a: Archetype, open: () -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
    val near = TypeFit.all(Store.visits.map { it.went }).map { it.key }.filter { it != a.key }.take(3)
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(L("All eating types"), Modifier.weight(1f).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink); TextLink(L("See all")) { open() } }
    Row(Modifier.bleed(Theme.margin.dp).horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(12.dp)) { (listOf(a.key) + near).forEach { k -> TypeCardTile(k, Modifier.width(152.dp).pressable { open() }, mine = k == a.key) } }
}
/** Out to the edges of the screen, past the page's own margins. */
internal fun Modifier.bleed(by: Dp): Modifier = layout { m, c -> val x = by.roundToPx(); val p = m.measure(c.copy(minWidth = c.maxWidth + x * 2, maxWidth = c.maxWidth + x * 2)); layout(c.maxWidth, p.height) { p.place(-x, 0) } }

// MARK: All fifteen

/** Every type: yours, the ones you're closest to with how far along you are, then the others. */
@Composable
fun AllTypesView() {
    val mine = ArchetypeStore.current?.key ?: ""; val fits = TypeFit.all(Store.visits.map { it.went })
    val near = fits.filter { it.key != mine }.take(4); val shown = near.map { it.key }.toSet() + mine; val rest = CardFinish.typeKeys.filter { it !in shown }
    val large = LocalDensity.current.fontScale >= 1.6f
    ListPage("", spacing = 32.dp, bottom = 32.dp) {
        item { Text(L("All eating types"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink) }
        eatingTypes[mine]?.let { t -> item {
            val fit = fits.firstOrNull { it.key == mine }
            @Composable fun words(m: Modifier) = Column(m, Arrangement.spacedBy(8.dp)) { Text(t.title, style = TypoStep.Section.style, color = Ember.ink); Text(t.earns, style = Typo.body, color = Ember.ink2); fit?.let { Text(TypeWords.figure(it), style = Typo.headline, color = Ember.ink) } }
            if (large) Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { TypeCardTile(mine, Modifier.width(152.dp), mine = true, named = false); words(Modifier) }
            else Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) { TypeCardTile(mine, Modifier.width(152.dp), mine = true, named = false); words(Modifier.weight(1f)) }
        } }
        if (near.isNotEmpty()) item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { TitleLine(L("Closest to you")); Text(L("The line on each bar is what that type needs."), style = Typo.subheadline, color = Ember.ink2) }
                Column(verticalArrangement = Arrangement.spacedBy(24.dp)) { near.forEach { FitRow(it) } }
            }
        }
        item {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TitleLine(L("Other types"))
                Column(verticalArrangement = Arrangement.spacedBy(24.dp)) { rest.chunked(if (large) 1 else 2).forEach { row -> Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    row.forEach { k -> Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) { TypeCardTile(k); Text(eatingTypes[k]?.earns ?: "", style = Typo.subheadline, color = Ember.ink2) } }
                    if (row.size == 1 && !large) Spacer(Modifier.weight(1f))
                } } }
            }
        }
    }
}
@Composable
private fun FitRow(f: TypeFit.Fit) = Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.Top) {
    TypeCardTile(f.key, Modifier.width(72.dp), named = false)
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        Text(eatingTypes[f.key]?.title ?: "", style = Typo.headline, color = Ember.ink); Text(eatingTypes[f.key]?.earns ?: "", style = Typo.subheadline, color = Ember.ink2)
        Text(TypeWords.figure(f), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); FitBar(f.strength.toFloat(), TypeWords.tint(f.key), Modifier.padding(top = 8.dp))
    }
}

/** A type's card, small: the C on its own colour, with its name at the foot. */
@Composable
fun TypeCardTile(key: String, modifier: Modifier = Modifier, mine: Boolean = false, named: Boolean = true) {
    val f = CardFinish.of(key); val title = eatingTypes[key]?.title ?: key.replaceFirstChar { it.uppercase() }
    Box(modifier.fillMaxWidth().aspectRatio(MetalCardSize.RATIO).clip(corner(Corner.small)).clearAndSetSemantics { contentDescription = if (mine) "$title, ${L("You")}" else title }) {
        CardArt(key, f, false)
        if (named) Text(title, Modifier.align(Alignment.BottomStart).padding(12.dp), style = TypoStep.Group.style, color = f.ink)
        // The near-black ones have no edge of their own on a dark page.
        Box(Modifier.matchParentSize().border(1.dp, Ember.ink.copy(alpha = 0.14f), corner(Corner.small)))
        if (mine) Text(L("You"), Modifier.align(Alignment.TopEnd).padding(8.dp).background(Ember.paper, Capsule).padding(horizontal = 12.dp, vertical = 4.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Theme.inkOnLight)
    }
}
/** One mark for each visit, the ones that count in colour. Too many to tell apart become one bar. */
@Composable
private fun CountStrip(n: Int, of: Int, tint: Color) { val off = Ember.ink.copy(alpha = 0.14f)
    Row(Modifier.fillMaxWidth().height(44.dp).clearAndSetSemantics {}, Arrangement.spacedBy(4.dp)) {
        if (of <= 50) repeat(of) { Box(Modifier.weight(1f).fillMaxHeight().background(if (it < n) tint else off, Capsule)) }
        else { Box(Modifier.weight(max(n.toFloat(), of * 0.02f)).fillMaxHeight().background(tint, Capsule)); if (n < of) Box(Modifier.weight((of - n).toFloat()).fillMaxHeight().background(off, Capsule)) }
    }
}
/** How far along, with a line where the type starts. */
@Composable
private fun FitBar(strength: Float, tint: Color, modifier: Modifier) { val top = max(1.35f, strength); val ink = Ember.ink
    Canvas(modifier.fillMaxWidth().height(20.dp)) {
        val h = 8.dp.toPx(); val y = (size.height - h) / 2; val r = CornerRadius(h / 2)
        drawRoundRect(ink.copy(alpha = 0.14f), Offset(0f, y), Size(size.width, h), r); drawRoundRect(tint, Offset(0f, y), Size(max(h, size.width * strength / top), h), r)
        drawRect(ink, Offset(size.width / top - 1.dp.toPx(), 0f), Size(2.dp.toPx(), size.height))
    }
}
