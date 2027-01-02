package com.adityavaidya.chili.app.onboarding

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
import com.adityavaidya.chili.app.friends.Ago
import com.adityavaidya.chili.app.friends.FriendRankRow
import com.adityavaidya.chili.app.passport.eatingTypes
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant

/*
 * How Chili works: eight cards, one idea each (HowChiliWorks.swift).
 *
 * Behind "Take a look" on the first screen, and in Profile for good. Every card is finished when it arrives: nothing to wait for, nothing to
 * fill in, and a tap, a swipe or Next moves on. The people and places are examples that live only here; none of it is saved, sent or looked
 * up. Two of them can be played with: the verdict slider, which first runs through its whole range once, and the board's tabs.
 */

private enum class How { search, rate, logged, friends, board, ask, pick, passport;
    val title: String get() = when (this) {
        search -> L("Find any place in the world."); rate -> L("Rate the place with the slider."); logged -> L("Save where you went, who with and what you had."); friends -> L("See where your friends go.")
        board -> L("Who's been to the most?"); ask -> L("Ask where to go next."); pick -> L("Or let Chili pick."); passport -> L("Your Passport shows everywhere you've been.")
    }
    val line: String get() = when (this) {
        search -> L("Every restaurant, café and bar, in every city. Search a name, a city or a dish."); rate -> L("From Never again to Obsessed. Have a go, and Chili learns what you like.")
        logged -> L("Who came, your photos, what you had and the bill are on one page. Only how it was is needed."); friends -> L("Find them by name or username. Once you're connected, their places show up here.")
        board -> L("See which friend has been to the most new places, by month, year or all time."); ask -> L("In your own words. It only names places somebody rates highly.")
        pick -> L("Tap Find a spot on Home for one good place near you, and who's behind it."); passport -> L("Every spot, visit and city, what you spent, and what kind of eater they make you.")
    }
}

object HowParts {
    /** Ask's metal shape (AskShapeView): resting, or turned into the glass. Filled by Ask's own screen. */
    var metal: (@Composable (glass: Boolean, modifier: Modifier) -> Unit)? = null
    /** Test builds: opens on this card, 1 to 8. */
    var test = 1
}

/** [last]: the words on the last card's button. [leave]: at the top right of every card, which is [skip]. [close]: back, from the first card. */
@Composable
fun HowChiliWorks(last: String = L("Done"), leave: String = L("Done"), finish: () -> Unit, skip: () -> Unit, close: () -> Unit) = CompositionLocalProvider(LocalDark provides true) {
    val pages = How.entries; val at = rememberPagerState((HowParts.test - 1).coerceIn(pages.indices)) { pages.size }; val scope = rememberCoroutineScope(); val feel = rememberFeel(); val still = LocalReduceMotion.current; val end = at.targetPage == pages.lastIndex
    fun go(to: Int) { if (to in pages.indices) scope.launch { if (still) at.scrollToPage(to) else at.animateScrollToPage(to, animationSpec = Weight.settle()) } }
    var first by remember { mutableStateOf(true) }; LaunchedEffect(at.settledPage) { if (first) first = false else feel(Feel.Selection) }
    androidx.activity.compose.BackHandler { if (at.targetPage == 0) close() else go(at.targetPage - 1) }
    val density = LocalDensity.current
    // A picture of a screen: past a point larger words leave no room for it.
    CompositionLocalProvider(LocalDensity provides androidx.compose.ui.unit.Density(density.density, density.fontScale.coerceAtMost(1.9f))) {
        Column(Modifier.fillMaxSize().background(Ember.bandA).statusBarsPadding().navigationBarsPadding()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 4.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { val said = L("%lld of %lld", at.targetPage + 1, pages.size)
                Row(Modifier.weight(1f).clearAndSetSemantics { contentDescription = said }, Arrangement.spacedBy(4.dp)) { pages.indices.forEach { Box(Modifier.weight(1f).height(4.dp).background(Ember.cream.copy(alpha = if (it <= at.targetPage) 1f else 0.24f), Capsule)) } }
                Box(Modifier.pressable(shrink = false) { skip() }.heightIn(min = 44.dp), Alignment.Center) { Text(leave, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.cream, maxLines = 1) }
            }
            HorizontalPager(at, Modifier.weight(1f).fillMaxWidth(), beyondViewportPageCount = 1) { n -> val p = pages[n]; val big = LocalDensity.current.fontScale >= 1.6f; val next = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
                Column(Modifier.fillMaxSize().clickable(next, null) { if (n < pages.lastIndex) go(n + 1) }.then(if (big) Modifier.verticalScroll(rememberScrollState()) else Modifier).padding(horizontal = Theme.margin.dp).padding(top = 8.dp), Arrangement.spacedBy(20.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Text(p.title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.cream); Text(p.line, style = Typo.body, color = Ember.cream.copy(alpha = 0.78f)) }
                    Picture(p, at.targetPage == n, if (big) Modifier.height(440.dp) else Modifier.weight(1f, fill = false).heightIn(max = 620.dp).fillMaxHeight())
                }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                IconCircle("chevron.left", L("Back"), size = 52.dp) { if (at.targetPage == 0) close() else go(at.targetPage - 1) }
                CreamButton(if (end) last else L("Next"), Modifier.weight(1f), height = 52.dp) { if (end) finish() else go(at.targetPage + 1) }
            }
        }
    }
}

@Composable
private fun Picture(p: How, on: Boolean, modifier: Modifier) { val d = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides androidx.compose.ui.unit.Density(d.density, d.fontScale.coerceAtMost(1.15f))) {
        BoxWithConstraints(modifier.fillMaxWidth().clip(corner(Corner.hero)).background(if (p == How.logged) Ember.yes else Ember.night).border(1.dp, Ember.line, corner(Corner.hero))) { val w = maxWidth.value; val h = maxHeight.value
            when (p) { How.search -> Search(h); How.rate -> Rate(h, on); How.logged -> Logged(h); How.friends -> Friends(h); How.board -> Board(h); How.ask -> Ask(w, h, on); How.pick -> Pick(h); How.passport -> Passport(w, h) }
        }
    }
}

// The people and places in the pictures

private object Sample {
    val priya = Friend(id = "how-priya", name = "Priya"); val arjun = Friend(id = "how-arjun", name = "Arjun"); val mei = Friend(id = "how-mei", name = "Mei")
    fun place(name: String, e: Experience, cuisine: String, city: String, area: String = "") = Place(id = "how-$name", name = name, experience = e, cuisine = cuisine, area = area.ifEmpty { L10n.city(city) }, lat = 1.3043, lng = 103.8100, city = city)
    val jigger = place("Jigger & Pony", Experience.Bar, "Cocktail bar", "Singapore", "Tanjong Pagar"); val candlenut = place("Candlenut", Experience.Restaurant, "Peranakan", "Singapore", "Dempsey"); val atlas = place("Atlas", Experience.Bar, "Cocktail bar", "Singapore", "Bugis")
    val benfiddich = place("Bar Benfiddich", Experience.Bar, "Cocktail bar", "Tokyo"); val belles = place("Ten Belles", Experience.Coffee, "", "Paris")
    fun ago(days: Int): String = Ago.words(Instant.now().minusSeconds(days * 86_400L))
}

/** A place's picture: its kind's colour and mark. */
@Composable
private fun Tile(kind: Experience, side: Dp = 48.dp) = Box(Modifier.size(side).clip(corner(Corner.small)), Alignment.Center) { KindLight(kind, Modifier.matchParentSize()); ExperienceIcon(kind, Color.White, Modifier.size(side * 0.42f)) }

@Composable
private fun Faces(l: List<Friend>, ground: Color) = Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) { l.forEach { Box(Modifier.background(ground, CircleShape).padding(2.dp)) { Avatar(it, 32.dp) } } }

private const val TABS = 84f
/** Whether a picture this tall has room for the tabs. */
private fun fit(h: Float) = h > 470
/** The app's own tabs, with the one this lives on lit: where to find it later. */
@Composable
private fun BoxScope.Tabs(on: String) = Row(Modifier.align(Alignment.BottomCenter).padding(horizontal = 12.dp).padding(bottom = 12.dp).fillMaxWidth().background(Ember.nightCard, Capsule).border(1.dp, Ember.line, Capsule).padding(4.dp).clearAndSetSemantics {}) {
    listOf(Triple("home", "map", L("Home")), Triple("ask", "sparkle", L("Ask")), Triple("trips", "suitcase", L("Trips")), Triple("friends", "person.2", L("Friends")), Triple("passport", "globe.europe.africa", L("Passport"))).forEach { (id, icon, name) -> val c = if (id == on) Ember.link else Ember.ink2
        Column(Modifier.weight(1f).height(52.dp).then(if (id == on) Modifier.background(Ember.wash, Capsule) else Modifier), Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { Icon(sf("$icon.fill"), null, Modifier.size(20.dp), tint = c); Text(name, style = androidx.compose.ui.text.TextStyle(fontSize = fixedSp(11f), fontWeight = FontWeight.Medium), color = c, maxLines = 1) } }
}
@Composable private fun One(t: String, style: androidx.compose.ui.text.TextStyle, c: Color, modifier: Modifier = Modifier) = FitText(t, style, modifier, color = c, minScale = 0.8f)

// 1. Search

@Composable
private fun BoxScope.Search(h: Float) {
    // As many finds as leave the world room to be seen: large words on a small phone leave it one, or none.
    val least = if (h >= 348) 2 else if (h >= 280) 1 else 0; val rows = minOf(4, maxOf(least, ((h - 76 - 168) / 68).toInt())); val list = 76 + rows * 68f; val world = maxOf(0f, h - list)
    // Its foot goes under the search bar.
    CityGlobe(12 + (world + 90) * 0.05f, world + 90, Modifier.fillMaxSize())
    Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(list.dp).background(Ember.night).padding(horizontal = 16.dp).semantics(mergeDescendants = true) {}) {
        Box(Modifier.height(76.dp).padding(top = 12.dp)) { Row(Modifier.fillMaxWidth().height(52.dp).background(Ember.nightCard, corner(Corner.tile)).border(1.dp, Ember.line, corner(Corner.tile)).padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Icon(sf("magnifyingglass"), null, Modifier.size(20.dp), tint = Ember.ink2); One(L("A spot, a city or a dish"), Typo.body, Ember.ink2) } }
        listOf(Sample.place("Jigger & Pony", Experience.Bar, "Cocktail bar", "Singapore"), Sample.place("Café de Flore", Experience.Coffee, "", "Paris"), Sample.place("Bird Land", Experience.Restaurant, "Yakitori", "Tokyo"), Sample.place("Orfali Bros Bistro", Experience.Restaurant, "", "Dubai")).take(rows).forEach { p ->
            Row(Modifier.fillMaxWidth().height(68.dp), Arrangement.spacedBy(12.dp)) { Tile(p.experience); Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { One(p.name, Typo.headline, Ember.ink); One(p.kindLine, Typo.subheadline, Ember.ink2) } } }
    }
}

// 2. The verdict

@Composable
private fun Rate(h: Float, on: Boolean) {
    var rating by remember { mutableStateOf<Rating?>(Rating.Never) }; var done by remember { mutableStateOf(false) }; val still = LocalReduceMotion.current
    // Large words leave a short card: the place gives way, so it keeps clear of the edge.
    val tight = h < 352
    // Never again to Obsessed, once: the card's colour is the answer, so all five are seen. It stops when a finger gets there first.
    LaunchedEffect(on) { if (!on || done) return@LaunchedEffect; if (still) { rating = Rating.entries.last(); done = true; return@LaunchedEffect }
        rating = Rating.Never; delay(650); for (r in Rating.entries.drop(1)) { if (done) return@LaunchedEffect; rating = r; delay(680) }; done = true }
    Column(Modifier.fillMaxSize().padding(horizontal = 12.dp), Arrangement.spacedBy(if (tight) 8.dp else 20.dp, Alignment.CenterVertically)) {
        Row(Modifier.padding(horizontal = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Tile(Experience.Bar, if (tight) 44.dp else 56.dp)
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { One(Sample.jigger.name, TypoStep.Section.style, Ember.ink); One(Sample.jigger.kindLine, Typo.subheadline, Ember.ink2) } }
        RatingSlider(rating, { rating = it }, onTouch = { done = true })
    }
}

// 3. A night, logged

@Composable
private fun Logged(h: Float) {
    // A short phone: the verdict goes on the photo, or there'd be no photo to see.
    val short = h < 430
    Column(Modifier.fillMaxSize().padding(12.dp).padding(top = 8.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
        Column(Modifier.padding(horizontal = 8.dp), Arrangement.spacedBy(4.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("checkmark"), null, Modifier.size(16.dp), tint = Ember.cream.copy(alpha = 0.86f)); Text(L("Logged, tonight"), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.cream.copy(alpha = 0.86f)) }
            FitText(L("Drinks are logged"), TypoStep.Title.style, color = Ember.cream, minScale = 0.7f)
        }
        // Cream in both looks, like the finished card in the app.
        CompositionLocalProvider(LocalDark provides false) { Column(Modifier.weight(1f).fillMaxWidth().background(Ember.paper, corner(Corner.card)).padding(8.dp)) {
            // The photo takes whatever room the lines under it leave.
            BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().clip(corner(Corner.tile))) { val room = maxHeight
                androidx.compose.foundation.Image(androidx.compose.ui.res.painterResource(com.adityavaidya.chili.R.drawable.ios_photo_old_fashioned), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
                Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color.Transparent, 0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.66f))))
                // Not where it would lie on the name.
                if (room >= 124.dp) Row(Modifier.padding(12.dp).height(32.dp).background(Color.Black.copy(alpha = 0.5f), Capsule).padding(horizontal = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf("camera.fill"), null, Modifier.size(14.dp), tint = Color.White); Text(L("Your photo"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Color.White) }
                if (short) Box(Modifier.align(Alignment.TopEnd).padding(12.dp)) { RatingMark(Rating.Obsessed, 32.dp) }
                Column(Modifier.align(Alignment.BottomStart).padding(12.dp), Arrangement.spacedBy(4.dp)) { One(Sample.jigger.name, TypoStep.Section.style, Color.White); One(Sample.jigger.kindLine, Typo.subheadline, Color.White) }
            }
            Column(Modifier.padding(horizontal = 12.dp)) {
                if (!short) { Row(Modifier.fillMaxWidth().height(52.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { RatingMark(Rating.Obsessed, 28.dp); Text(Rating.Obsessed.word, style = Typo.headline, color = Ember.ink) }; Hairline() }
                Line(L("With")) { Faces(listOf(Sample.priya, Sample.mei), Ember.paper); Text(Facts.andList(listOf("Priya", "Mei")), style = Typo.headline, color = Ember.ink, maxLines = 1) }
                Hairline(); Line(L("You paid")) { Text("$64", style = TypoStep.Group.style, color = Ember.ink) }
            }
        } }
    }
}
@Composable
private fun Line(name: String, value: @Composable RowScope.() -> Unit) = Row(Modifier.fillMaxWidth().height(52.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(name, Modifier.weight(1f), style = Typo.body, color = Ember.ink2, maxLines = 1); value() }

// 4. Friends' places

@Composable
private fun BoxScope.Friends(h: Float) { val tabs = fit(h); val room = h - 72 - (if (tabs) TABS else 12f)
    class R(val f: Friend, val p: Place, val r: Rating, val days: Int)
    val rows = listOf(R(Sample.arjun, Sample.benfiddich, Rating.Obsessed, 0), R(Sample.priya, Sample.belles, Rating.Solid, 1), R(Sample.mei, Sample.candlenut, Rating.Obsessed, 3), R(Sample.priya, Sample.place("3 Fils", Experience.Restaurant, "", "Dubai"), Rating.GoBack, 4))
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp).semantics(mergeDescendants = true) {}) {
        Box(Modifier.height(72.dp).padding(horizontal = 4.dp), Alignment.CenterStart) { FitText(L("From your friends"), TypoStep.Title.style, color = Ember.ink, minScale = 0.7f) }
        rows.take(maxOf(2, (room / 88).toInt())).forEachIndexed { i, r -> val saved = i == 0
            Row(Modifier.fillMaxWidth().height(87.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box { Tile(r.p.experience, 52.dp); Box(Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp).background(Ember.night, CircleShape).padding(2.dp)) { Avatar(r.f, 24.dp) } }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { One(r.p.name, Typo.headline, Ember.ink); Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { RatingMark(r.r, 15.dp); One(r.r.word, Typo.subheadline, Ember.ink) }; One("${r.f.name}, ${Sample.ago(r.days)}", Typo.footnote, Ember.ink2) }
                Box(Modifier.height(40.dp).background(if (saved) Ember.cream else Ember.wash, Capsule).padding(horizontal = 12.dp), Alignment.Center) { Text(if (saved) L("On your Hit list") else L("Add to Hit list"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (saved) Ember.emberLo else Ember.ink, maxLines = 1) }
            }
            Hairline()
        }
    }
    if (tabs) Tabs("friends")
}

// 5. The board

@Composable
private fun BoxScope.Board(h: Float) {
    var period by remember { mutableStateOf(BoardPeriod.Month) }; val tabs = h > 500; val titled = h > 440; val room = maxOf(3, ((h - (if (titled) 108 else 56) - (if (tabs) TABS else 0f)) / 76).toInt())
    class R(val f: Friend, val me: Boolean, val count: Int, val p: Place, val days: Int)
    val c = when (period) { BoardPeriod.Month -> listOf(4, 3, 2, 1); BoardPeriod.Year -> listOf(12, 31, 9, 18); BoardPeriod.All -> listOf(30, 64, 22, 40) }
    val rows = listOf(R(Friend(id = "how-you", name = L("You")), true, c[0], Sample.jigger, 0), R(Sample.priya, false, c[1], Sample.belles, 1), R(Sample.arjun, false, c[2], Sample.benfiddich, 0), R(Sample.mei, false, c[3], Sample.candlenut, 3)).sortedByDescending { it.count }
    Column(Modifier.fillMaxSize().padding(horizontal = 16.dp)) {
        if (titled) Box(Modifier.height(60.dp), Alignment.BottomStart) { Text(L("Friends"), style = TypoStep.Title.style, color = Ember.ink) }
        LineTabs(BoardPeriod.entries.map { it to it.short }, period, { period = it }, Modifier.padding(top = if (titled) 0.dp else 8.dp)) { Text(BoardMetric.NewSpots.label, style = Typo.subheadline, color = Ember.ink2, maxLines = 1) }
        // A short phone has room for three: you're always one of them.
        rows.take(room).forEachIndexed { i, r -> key(r.f.id) { Lined(below = i < rows.lastIndex) { FriendRankRow(i + 1, r.count, r.f.name, "${r.p.name}, ${Sample.ago(r.days)}", r.me || i == 0) { Avatar(r.f, 48.dp) } } } }
    }
    if (tabs) Tabs("friends")
}

// 6. Ask

@Composable
private fun BoxScope.Ask(w: Float, h: Float, on: Boolean) {
    val tabs = fit(h); val foot = 148 + (if (tabs) TABS else 0f); val room = maxOf(0f, h - foot - 60)
    // The app's own metal, in its own proportions. It turns into the glass as the card arrives.
    HowParts.metal?.let { Box(Modifier.padding(top = 60.dp).fillMaxWidth().height(room.dp), Alignment.Center) { it(on, Modifier.size(minOf(w, room * 1.5f).dp, room.dp)) } }
    Text(L("“A proper martini in Singapore”"), Modifier.padding(horizontal = 20.dp).padding(top = 20.dp), style = Typo.body, color = Ember.ink, maxLines = 2)
    Column(Modifier.align(Alignment.BottomStart).padding(bottom = if (tabs) TABS.dp else 12.dp).height(136.dp).padding(horizontal = 20.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
        Text(Sample.atlas.name, style = TypoStep.Title.style, color = Ember.ink); Text(Sample.atlas.kindLine, style = Typo.body, color = Ember.ink2)
        Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Avatar(Sample.priya, 32.dp); Text(L("Priya had the martini and loved it"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2) }
    }
    if (tabs) Tabs("ask")
}

// 7. Recommend

@Composable
private fun BoxScope.Pick(h: Float) { val tabs = fit(h); val p = Sample.candlenut
    Column(Modifier.fillMaxSize().semantics(mergeDescendants = true) {}) {
        Box(Modifier.weight(1f).fillMaxWidth()) { AppleMap(emptyList(), true, Modifier.fillMaxSize(), start = MapRegion(p.lat, p.lng, 0.0099, 0.0099), still = true)
            // Over the web map: a touch there turns the page, as it does everywhere else on the card.
            Column(Modifier.align(Alignment.Center)) { StandingPin(PinFace.Been(p.experience), 40.dp); Spacer(Modifier.height(40.dp)) } }
        Column(Modifier.padding(horizontal = 20.dp).padding(top = 16.dp, bottom = if (tabs) (TABS + 4).dp else 20.dp), Arrangement.spacedBy(4.dp)) {
            Text(L("Top pick"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link); Text(p.name, style = TypoStep.Title.style, color = Ember.ink); One(p.kindLine, Typo.body, Ember.ink2)
            Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Faces(listOf(Sample.mei, Sample.arjun), Ember.night); Text(L("Mei and Arjun, obsessed"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2) }
            Row(Modifier.padding(top = 12.dp), Arrangement.spacedBy(8.dp)) { listOf(Triple(L("Save"), Color.White, Ember.yes), Triple(L("Directions"), Ember.ink, Ember.wash)).forEach { (t, ink, fill) -> Box(Modifier.weight(1f).height(44.dp).background(fill, Capsule).padding(horizontal = 12.dp), Alignment.Center) { One(t, Typo.headline, ink) } } }
        }
    }
    if (tabs) Tabs("home")
}

// 8. Passport

@Composable
private fun BoxScope.Passport(w: Float, h: Float) { val tabs = fit(h); val foot = 116 + (if (tabs) TABS else 0f); val tall = maxOf(120f, h - foot - 40); val card = minOf(tall * MetalCardSize.RATIO, w - 80, 300f)
    Column(Modifier.fillMaxSize().semantics(mergeDescendants = true) {}) {
        Box(Modifier.weight(1f).fillMaxWidth().padding(top = 8.dp), Alignment.Center) { MetalCard("explorer", eatingTypes["explorer"]?.title ?: "", "", 12, Modifier.width(card.dp)) }
        Column(Modifier.height(foot.dp).padding(horizontal = 20.dp), Arrangement.spacedBy(12.dp)) {
            Text(L("Rarely the same place twice, always somewhere new."), style = Typo.subheadline, color = Ember.ink2, maxLines = 2)
            // The number, and its word under it out of the whole "14 visits", so the two always agree.
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { listOf(14 to L("%lld visits", 14), 4 to L("%lld cities", 4), 9 to L("%lld areas", 9)).forEach { (n, t) -> Column(Modifier.weight(1f)) { Text("$n", style = TypoStep.Section.style, color = Ember.ink); One(t.trim { !it.isLetter() }, Typo.subheadline, Ember.ink2) } } }
        }
    }
    if (tabs) Tabs("passport")
}
