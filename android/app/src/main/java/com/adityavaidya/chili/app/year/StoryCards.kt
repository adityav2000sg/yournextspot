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
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import com.adityavaidya.chili.R
import androidx.compose.ui.res.painterResource
import com.adityavaidya.chili.app.passport.*
import kotlinx.coroutines.launch

/* Instagram story cards (StoryCards.swift): 1080 x 1920 looks for the invite story, 360 x 640 at 3x. Everything readable sits between
 * Instagram's top bar and its reply bar; the colour fills the whole canvas. */

enum class StoryKind { Type, Match, List, Year;
    val title: String get() = when (this) { Type -> L("Your type"); Match -> L("Taste match"); List -> L("See my list"); Year -> L("Your year") } }

/** What the cards show, gathered once. */
class StoryData(val first: String, val name: String, val code: String, val spots: Int, val cities: Int, val countries: Int, val archetype: Archetype?, val avatar: ImageBitmap?, val top: List<Spot>, val goal: Goal? = null) {
    class Spot(val name: String, val kind: Experience, val verdict: Rating)
    class Goal(val year: Int, val target: Int, val count: Int, val latest: List<Spot>)
    val kinds: List<StoryKind> get() = if (goal != null) listOf(StoryKind.Year) else listOfNotNull(if (archetype != null) StoryKind.Type else null, StoryKind.Match, if (top.size >= 4) StoryKind.List else null)
    companion object {
        fun current(goalYear: Int? = null): StoryData {
            // For your story, so Just me visits stay out of it.
            val u = Session.user; val open = Store.openVisits; val best = Store.rankedOverall(open)
            val goal = goalYear?.let { y -> val s = YearGoals.spots(y).filter { !it.isJustMe }; Goal(y, YearGoals.goal(y) ?: 0, s.size, s.takeLast(3).reversed().map { Spot(it.place.name, it.place.experience, it.rating) }) }
            return StoryData(u?.displayName?.split(" ")?.firstOrNull() ?: "", u?.displayName ?: "", u?.inviteCode ?: "", best.size, Facts.cities(open).size, Store.countryCount(open), ArchetypeStore.current, u?.let { AvatarStore.image(it.id, it.avatarVersion) },
                best.take(5).map { Spot(it.place.name, it.place.experience, it.rating) }, goal)
        }
    }
}

private val cream = Color(0xFFFFF0E8)
private val emberInk = Color(0xFFF0433A)
private val honey = Color(0xFFFFAA3C)
/** Letters touch across lines at SF's own spacing, so lines are set as on the iPhone. */
@Composable private fun Say(text: String, style: TextStyle, modifier: Modifier = Modifier, alpha: Float = 1f, align: TextAlign? = TextAlign.Center, lines: Int = Int.MAX_VALUE) = Text(text, modifier, style = style, color = cream.copy(alpha = alpha), textAlign = align, maxLines = lines)
/** Frosted glass that survives being made a picture: a white wash, a hairline and a top highlight. */
private fun Modifier.frost(radius: Float) = corner(radius).let { s -> iosShadow(Color.Black.copy(alpha = 0.28f), 10.dp, 8.dp, shape = s).background(Color(0xFF2A1512).copy(alpha = 0.55f), s).background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.13f), Color.White.copy(alpha = 0.06f))), s).border(0.5.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.24f), Color.White.copy(alpha = 0.10f))), s) }

@Composable
fun StoryCard(kind: StoryKind, d: StoryData) = CompositionLocalProvider(LocalDark provides true, androidx.compose.material3.LocalContentColor provides cream) {
    Box(Modifier.size(360.dp, 640.dp).clipToBounds().backdrop(kind, d).grain()) {
        // As a stack on the iPhone: what's too tall for the room between the top and the button spills out evenly, never over itself.
        Column(Modifier.fillMaxSize().padding(top = (260 / 3f).dp, bottom = 128.dp).padding(horizontal = (80 / 3f).dp).wrapContentHeight(Alignment.CenterVertically, unbounded = true).heightIn(min = (640 - 260 / 3f - 128).dp), horizontalAlignment = Alignment.CenterHorizontally) {
            when (kind) { StoryKind.Type -> YourType(d); StoryKind.Match -> TasteMatch(d); StoryKind.List -> SeeList(d); StoryKind.Year -> d.goal?.let { GoalStory(d, it) } }
            Spacer(Modifier.height(10.dp)); Spacer(Modifier.weight(1f))
            CallToAction(when (kind) { StoryKind.Type -> L("What's your type?"); StoryKind.Match -> L("Find out on Chili"); StoryKind.List -> L("Get my list on Chili"); StoryKind.Year -> L("Count yours on Chili") }, d.code)
        }
    }
}

private class Blob(val color: Color, val x: Float, val y: Float, val w: Float, val h: Float, val alpha: Float)
private fun Modifier.backdrop(kind: StoryKind, d: StoryData): Modifier {
    fun c(h: Long) = Color(0xFF000000 or h)
    val (ground, blobs) = when (kind) {
        // From the card's own colour family: its bright accent, honey, and a deep version of the accent.
        StoryKind.Type -> { val a = CardFinish.dot(d.archetype?.key ?: "cocktail"); c(0x150206) to listOf(Blob(a, 290f, 230f, 420f, 420f, 0.62f), Blob(honey, 40f, 400f, 360f, 360f, 0.34f), Blob(lerp(a, Color.Black, 0.6f), 190f, 600f, 460f, 380f, 0.8f)) }
        StoryKind.Match -> c(0x120403) to listOf(Blob(emberInk, 120f, 200f, 420f, 420f, 0.55f), Blob(honey, 300f, 360f, 380f, 380f, 0.42f), Blob(c(0x8E0F1E), 160f, 600f, 460f, 380f, 0.8f))
        StoryKind.Year -> c(0x150503) to listOf(Blob(emberInk, 180f, 250f, 480f, 480f, 0.6f), Blob(honey, 320f, 110f, 340f, 340f, 0.36f), Blob(c(0x5A0A12), 120f, 600f, 480f, 400f, 0.85f))
        StoryKind.List -> c(0x140803) to listOf(Blob(honey, 280f, 170f, 420f, 420f, 0.5f), Blob(emberInk, 60f, 420f, 380f, 380f, 0.42f), Blob(c(0x4A0F08), 200f, 610f, 460f, 380f, 0.9f))
    }
    return drawBehind {
        drawRect(ground)
        blobs.forEach { b -> val at = Offset(b.x.dp.toPx(), b.y.dp.toPx()); drawOval(Brush.radialGradient(listOf(b.color.copy(alpha = b.alpha), b.color.copy(alpha = b.alpha * 0.45f), b.color.copy(alpha = 0f)), at, b.w.dp.toPx() / 2), Offset(at.x - b.w.dp.toPx() / 2, at.y - b.h.dp.toPx() / 2), Size(b.w.dp.toPx(), b.h.dp.toPx())) }
    }
}
/** A fixed, faint film grain: the same specks every time, so two pictures match. */
private val specks: Pair<List<Offset>, List<Offset>> by lazy {
    var seed = -7046029254386353131L; fun next(): Float { seed = seed * 6364136223846793005L + 1442695040888963407L; return ((seed ushr 33).toDouble() / (1L shl 31)).toFloat() }
    val light = ArrayList<Offset>(); val dark = ArrayList<Offset>(); repeat(14_000) { val o = Offset(next(), next()); (if (next() > 0.5f) light else dark) += o }; light to dark
}
private fun Modifier.grain() = drawWithCache {
    val w = 0.4.dp.toPx(); val a = specks.first.map { Offset(it.x * size.width, it.y * size.height) }; val b = specks.second.map { Offset(it.x * size.width, it.y * size.height) }
    onDrawBehind { drawPoints(a, PointMode.Points, Color.White.copy(alpha = 0.07f), w, blendMode = BlendMode.Overlay); drawPoints(b, PointMode.Points, Color.Black.copy(alpha = 0.07f), w, blendMode = BlendMode.Overlay) }
}

@Composable
private fun YourType(d: StoryData) {
    val a = d.archetype ?: return
    Say(if (d.first.isEmpty()) L("I'm") else L("%@ is", d.first), plain(12f, FontWeight.SemiBold), Modifier.padding(top = 18.dp), 0.7f)
    FitText(a.title, big(36f, -1.4f).copy(textAlign = TextAlign.Center), Modifier.padding(top = 4.dp), cream, 0.6f, 2)
    Say(a.line, plain(11.3f).copy(lineHeight = fixedSp(15.5f)), Modifier.padding(top = 7.dp).widthIn(max = 250.dp), 0.72f, lines = 3)
    // The person's own card.
    MyCard(a, Modifier.padding(top = 20.dp).width(152.dp), d.name, d.spots)
    Stats(d, Modifier.padding(top = 20.dp))
}
@Composable
private fun TasteMatch(d: StoryData) {
    Who(d.first)
    Say(L("How close is your taste to mine?"), big(31f, -1.2f), Modifier.padding(top = 14.dp).widthIn(max = 270.dp), lines = 2)
    Row(Modifier.padding(top = 20.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(78.dp).iosShadow(emberInk.copy(alpha = 0.55f), 16.dp, shape = CircleShape).clip(CircleShape).background(Brush.verticalGradient(listOf(Color(0xFFF0563A), Color(0xFFB01A26)))).border(1.6.dp, cream, CircleShape), Alignment.Center) {
            if (d.avatar != null) Image(d.avatar, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) else Say(d.first.take(1).uppercase(), big(36f))
        }
        Box(Modifier.padding(horizontal = 3.dp).size(34.dp, 1.6.dp).iosShadow(emberInk.copy(alpha = 0.9f), 4.dp).background(Brush.horizontalGradient(listOf(honey, emberInk)), Capsule))
        Box(Modifier.size(66.dp).drawBehind { drawCircle(cream.copy(alpha = 0.55f), size.minDimension / 2 - 0.5.dp.toPx(), style = Stroke(1.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(3.dp.toPx(), 3.dp.toPx())))) }, Alignment.Center) { Say(L("You"), plain(13.5f, FontWeight.SemiBold), alpha = 0.85f) }
    }
    Text("?%", Modifier.padding(top = 4.dp), style = big(104f, -4f).copy(brush = Brush.verticalGradient(listOf(Color(0xFFFFB347), emberInk)), shadow = glow()))
    Say(L("Add me, rate a few spots, and Chili works out our match."), plain(11.3f).copy(lineHeight = fixedSp(15.5f)), Modifier.widthIn(max = 240.dp), 0.72f)
    Stats(d, Modifier.padding(top = 14.dp))
}
@Composable private fun glow() = with(LocalDensity.current) { Shadow(emberInk.copy(alpha = 0.35f), Offset(0f, 6.dp.toPx()), 40.dp.toPx()) }
@Composable
private fun SeeList(d: StoryData) { val more = maxOf(d.spots - 3, 0)
    Who(d.first)
    Say(L("See my list."), big(40f, -1.6f), Modifier.padding(top = 16.dp)); Say(L("My %lld favourite spots in %@, ranked.", d.spots, L("%lld cities", d.cities)), plain(11.3f), Modifier.padding(top = 6.dp), 0.72f)
    Column(Modifier.padding(top = 20.dp).fillMaxWidth().frost(16f).padding(vertical = 4.dp)) {
        d.top.take(3).forEachIndexed { i, s -> SpotRow(i + 1, s); Thin() }
        Box(contentAlignment = Alignment.Center) {
            Column { d.top.drop(3).take(2).forEachIndexed { i, s -> SpotRow(i + 4, s, hidden = true) } }
            if (more > 0) Box(Modifier.iosShadow(emberInk.copy(alpha = 0.5f), 10.dp, 4.dp, shape = Capsule).background(Brush.verticalGradient(listOf(Color(0xFFF0563A), Color(0xFFC21E2B))), Capsule).border(0.5.dp, Color.White.copy(alpha = 0.2f), Capsule).padding(horizontal = 14.dp, vertical = 8.dp)) { Say(L("+ %lld more when you add me", more), plain(10.5f, FontWeight.SemiBold)) }
        }
    }
}
@Composable private fun Thin() = Box(Modifier.padding(start = 40.dp).fillMaxWidth().height(0.5.dp).background(Color.White.copy(alpha = 0.08f)))
@Composable
private fun GoalStory(d: StoryData, g: StoryData.Goal) {
    val ink = Brush.verticalGradient(listOf(Color(0xFFFFD08A), Color(0xFFFF6A3D), emberInk)); Who(d.first); Spacer(Modifier.height(10.dp))
    if (g.count >= g.target) {
        YearCard(g.year, g.target, Modifier.width(230.dp), d.name)
        Say(L("%lld new restaurants, cafés and bars in %@", g.count, "${g.year}"), plain(14f).copy(lineHeight = fixedSp(20f)), Modifier.padding(top = 24.dp).widthIn(max = 230.dp), 0.8f); Spacer(Modifier.height(10.dp))
    } else if (g.count == 0) {
        // Before the first one: the dare.
        FitText("${g.target}", big(150f, -7f).copy(brush = ink, shadow = glow()), Modifier.tucked(14.dp), minScale = 0.6f); FitText(L("in %@", "${g.year}"), big(50f, -2f), color = cream, minScale = 0.6f)
        Say(L("%lld new restaurants, cafés and bars. Who's in?", g.target), plain(14f).copy(lineHeight = fixedSp(20f)), Modifier.padding(top = 16.dp).widthIn(max = 230.dp), 0.8f); Spacer(Modifier.height(10.dp))
    } else {
        FitText("${g.count}", big(124f, -6f).copy(brush = ink, shadow = glow()), Modifier.tucked(12.dp), minScale = 0.6f); Say(L("of %lld", g.target), big(38f, -1.4f))
        Say(L("new restaurants, cafés and bars in %@", "${g.year}"), plain(12f), Modifier.padding(top = 10.dp).widthIn(max = 230.dp), 0.76f)
        Spacer(Modifier.height(10.dp)); Column(Modifier.fillMaxWidth().frost(16f).padding(vertical = 4.dp)) { g.latest.forEachIndexed { i, s -> if (i > 0) Thin(); SpotRow(g.count - i, s) } }
    }
}
/** `hidden`: only a smudge of it, on every Android version (a live blur needs Android 12). */
@Composable
private fun SpotRow(n: Int, s: StoryData.Spot, hidden: Boolean = false) = Row(Modifier.fillMaxWidth().height(42.dp).padding(horizontal = 12.dp).alpha(if (hidden) 0.7f else 1f), verticalAlignment = Alignment.CenterVertically) {
    val smudge = with(LocalDensity.current) { 11.dp.toPx() }; val shown = s.verdict.let { if (it == Rating.Obsessed) Color(0xFFFF7A5C) else cream.copy(alpha = 0.62f) }
    fun TextStyle.blurred(c: Color) = if (hidden) copy(color = Color.White.copy(alpha = 0.01f), shadow = Shadow(c, Offset.Zero, smudge)) else copy(color = c)
    Text("$n", Modifier.width(28.dp), style = big(16f).copy(textAlign = TextAlign.Center).blurred(cream.copy(alpha = 0.6f)))
    Column(Modifier.weight(1f).padding(start = 8.dp, end = 8.dp), Arrangement.spacedBy(2.dp)) {
        Text(s.name, style = plain(13f, FontWeight.SemiBold).blurred(cream), maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(4.dp).background(HT.kind(s.kind), CircleShape)); Text(loc(s.kind.single), style = plain(8.5f).blurred(cream.copy(alpha = 0.62f))) }
    }
    Text(s.verdict.word, style = plain(9.3f, FontWeight.SemiBold).blurred(shown), maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
}
@Composable
private fun Who(first: String) = Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
    Image(painterResource(R.drawable.ios_logo), null, Modifier.size(20.dp).clip(corner(4.7f))); Say(if (first.isEmpty()) L("On Chili") else L("%@ on Chili", first), plain(10f, FontWeight.SemiBold), alpha = 0.78f)
}
@Composable
private fun Stats(d: StoryData, modifier: Modifier) = Row(modifier, Arrangement.spacedBy(5.dp)) {
    listOfNotNull(d.spots to L("%lld spots", d.spots), d.cities to L("%lld cities", d.cities), if (d.countries > 0) d.countries to L("%lld countries", d.countries) else null).forEach { (n, l) ->
        Row(Modifier.frost(100f).padding(horizontal = 10.dp, vertical = 6.dp), Arrangement.spacedBy(3.dp)) { Say("$n", big(11.5f), Modifier.alignByBaseline()); Say(countLabel(l), plain(10f, FontWeight.SemiBold), Modifier.alignByBaseline()) }
    }
}
@Composable
private fun CallToAction(hook: String, code: String) = Row(Modifier.fillMaxWidth().height(50.dp).frost(13f).padding(start = 9.dp, end = 11.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
    Image(painterResource(R.drawable.ios_logo), null, Modifier.size(33.dp).clip(corner(7.7f)))
    Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { Say(hook, big(12.7f, -0.2f), align = null); Say(L("Free on the App Store"), plain(8f), alpha = 0.66f, align = null) }
    if (code.isNotEmpty()) Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(1.dp)) { Say(L("Add me"), plain(7.3f), alpha = 0.62f); Say(code, big(14.7f, -0.1f), lines = 1) }
}

/** The places you named in setup, as a story (ShareThree). */
@Composable
fun ThreeStory(places: List<Place>, title: String, code: String) = CompositionLocalProvider(LocalDark provides true, androidx.compose.material3.LocalContentColor provides cream) {
    Column(Modifier.size(360.dp, 640.dp).background(Color(0xFF150206)).padding(top = (260 / 3f).dp, bottom = 128.dp).padding(horizontal = (80 / 3f).dp), Arrangement.spacedBy(10.dp)) {
        FitText(title, big(30f, -0.4f), Modifier.padding(bottom = 12.dp), cream, 0.6f, 4)
        places.forEach { p -> Row(Modifier.fillMaxWidth().height(76.dp).background(p.experience.flat, corner(20f)).padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            ExperienceIcon(p.experience, cream, Modifier.size(20.dp)); Column(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { FitText(p.name, big(18f), color = cream, minScale = 0.7f, maxLines = 2); Say(p.areaName ?: p.area, plain(11f), alpha = 0.85f, align = null, lines = 1) }
        } }
        Spacer(Modifier.weight(1f)); CallToAction(L("Share yours on Chili"), code)
    }
}

/** The share screen: swipe to pick a card, then Share. `goalYear` shares a year's goal instead of the invite cards. */
@Composable
fun StoryShareSheet(url: String, text: String, title: String, goalYear: Int? = null) {
    var data by remember { mutableStateOf<StoryData?>(null) }; val context = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel()
    LaunchedEffect(Unit) { Session.user?.let { AvatarStore.load(it.id, it.avatarVersion) }; if (ArchetypeStore.current == null) ArchetypeStore.load(); data = StoryData.current(goalYear) }
    Column(Modifier.fillMaxSize().background(Ember.char)) {
        SheetBar(L("Share your card"))
        val d = data ?: return@Column; val kinds = d.kinds; val pager = rememberPagerState { kinds.size }; val on = kinds[pager.currentPage.coerceIn(0, kinds.lastIndex)]; val shoot = rememberShot(360, 640) { StoryCard(on, d) }
        LaunchedEffect(pager) { var first = true; snapshotFlow { pager.currentPage }.collect { if (first) first = false else feel(Feel.Selection) } }
        HorizontalPager(pager, Modifier.weight(1f)) { i -> val said = L("%@ card", kinds[i].title)
            Preview(360, 640, Modifier.fillMaxSize().padding(horizontal = 36.dp).padding(top = 16.dp, bottom = 24.dp).semantics { contentDescription = said }) { Box(Modifier.iosShadow(Color.Black.copy(alpha = 0.25f), 10.dp, 4.dp, shape = corner(20f)).clip(corner(20f))) { StoryCard(kinds[i], d) } }
        }
        // One card needs no dots, and its own title says what it is.
        if (kinds.size > 1) Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            Row(Modifier.clearAndSetSemantics {}, Arrangement.spacedBy(8.dp)) { kinds.forEach { Box(Modifier.size(7.dp).background(if (it == on) Ember.ink else Ember.ink3, CircleShape)) } }; Text(on.title, style = Typo.headline, color = Ember.ink2)
        }
        EmberButton(L("Share to your story"), Modifier.padding(horizontal = 20.dp).padding(top = 14.dp, bottom = 12.dp).navigationBarsPadding(), "square.and.arrow.up") {
            scope.launch {
                val img = shoot(); val l = Store.lists.filter { it.isShared }.maxByOrNull { it.places.size }
                // See my list: your biggest shared list's page, when you have one, in place of the invite.
                if (on == StoryKind.List && l != null) RichShare.present(context, img, l.shareUrl, L("See my list on Chili: %@.", l.name), L("%@ on Chili", l.name), ShareWhat.other)
                else RichShare.present(context, img, url, text, title, if (goalYear == null) ShareWhat.type else ShareWhat.goal)
            }
        }
    }
}
