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
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.spots.SpotsIn
import com.adityavaidya.chili.app.spots.SpotsScope
import com.adityavaidya.chili.app.spots.VisitsOf
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import androidx.compose.animation.animateContentSize
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.friends.FollowNumbers
import com.adityavaidya.chili.app.home.HomeDoors
import com.adityavaidya.chili.app.home.ProfileCircle
import com.adityavaidya.chili.app.trips.BuiltTrips
import com.adityavaidya.chili.app.trips.SentLine
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.sin

/*
 * The Passport (PassportView.swift, PassportEmber.swift): the type's art is the hero, the numbers sit on the page in big type, and every
 * section is its own shape. Every number comes from your own visits.
 */

private val SECTION = Theme.section.dp

@Composable
fun PassportView() {
    var filter by remember { mutableStateOf(test?.filter) }; val scroll = rememberScrollState(); val scope = rememberCoroutineScope()
    val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding(); val pages = LocalPages.current
    val visits = Store.visits; val d = remember(filter, visits, Store.friends) { PassportData.make(filter) }
    val a = ArchetypeStore.current; val leads = a != null && visits.isNotEmpty(); val side = Modifier.padding(horizontal = Theme.margin.dp)
    var recap by remember { mutableStateOf(false) }
    // Just me visits are never in Hot Takes, so they can't open it either.
    val recapReady = remember(visits) { Store.openVisits.count { it.isIn(HotTakesSeason.year) } >= 5 }
    LaunchedEffect(Store.spotCount) { ArchetypeStore.load() }
    LaunchedEffect(Session.user?.id) { if (Session.user != null) PassportParts.loadTwin() }
    LaunchedEffect(AppRouter.openRecap) { if (AppRouter.openRecap) { AppRouter.openRecap = false; if (HotTakesSeason.on && recapReady) recap = true } }
    LaunchedEffect(Unit) { test?.let { t -> if (t.down > 0) { kotlinx.coroutines.delay(1500); scroll.scrollTo((t.down * ChiliApp.instance.resources.displayMetrics.density).toInt()) } } }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        // Pulled down: your visits from the server (another phone's logs), then your eating type on top of them.
        PullToRefresh({ Store.refresh(); ArchetypeStore.load() }, Modifier.fillMaxSize(), top = top) {
            Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = 48.dp + 90.dp)) {
                TidyStack(spacing = 0.dp) {
                    // Your eating type leads, about all of you, so it stays put whatever the filter: its art fills the top of the page under
                    // the status bar, with the filter, share and profile floating over it on glass.
                    if (a != null && leads) {
                        // In the finish you're wearing. Scoville and First Edition have no art up here, so the type keeps its own.
                        val wear = CardWear.worn(CardWear.choice, a.key); val worn = if (CardFinish.palette.containsKey(wear)) wear else a.key; val also = a.alsoLine
                        Box {
                            TypeHero(worn, a.title, (a.card ?: Archetype.Card()).wearing(worn, a.key), line = a.line, also = also,
                                height = 430.dp + top * 0.4f + (if (also == null) 0 else 56).dp, textTop = 115.dp + top * 0.4f, hugs = true) { TextLink(L("What makes you one")) { pages.push(Route.TypePage) } }
                            TopBar(filter, { filter = it }, Modifier.padding(top = top + 8.dp))
                        }
                        Text(since(), side.gapAbove((-16).dp).heightIn(min = 36.dp).wrapContentHeight(Alignment.CenterVertically), style = scaled(13f, cap = 1.8f), color = Ember.ink2)
                    } else TopBar(filter, { filter = it }, Modifier.padding(top = top + 8.dp))

                    val me = Session.user; val followers = me?.followerCount; val following = me?.followingCount
                    if (Follows.on && filter == null && followers != null && following != null) Box(Modifier.gapAbove(if (a != null) 12.dp else 24.dp).then(side)) { FollowNumbers(null, followers, following) }

                    if (d.visits == 0) EmptyPassport(filter, Modifier.gapAbove(24.dp).then(side)) { HomeDoors.search(null) }
                    else {
                        HeroNumbers(filter, d, Modifier.gapAbove(if (a != null) 24.dp else 32.dp).then(side))
                        // Hot Takes, the top five, the video, last year and before Chili: one row for all of it.
                        if (filter == null) PassportExtras.years?.invoke(Modifier.gapAbove(24.dp).then(side))
                        val dishes = remember(filter, visits) { BestDish.make(visits.filter { filter == null || it.place.experience == filter }) }
                        key(filter) {
                            val part = Modifier.gapAbove(SECTION).then(side); val most = d.days.maxOrNull() ?: 0
                            // Three spots don't make anyone a kind of person yet.
                            if (d.spots >= 5) Critic(d, filter, part)
                            // What the bills came to, right after what you thought of them: at the foot of the page nobody found it.
                            if (filter == null) PassportParts.money?.invoke(part)
                            // Bars with nothing to say about them wait at the foot, with what brings them.
                            if (d.peak != null || most > 2) Hunger(d, filter, part)
                            if (dishes.isNotEmpty()) EmberDishes(dishes, filter, early = d.visits < 3, part)
                            if (d.cities.isNotEmpty()) Cities(d, filter, part)
                            if (d.areas > 0) Areas(filter, part)
                            if (d.bests.size > 1) Bests(d, part)
                            // "Just you" says nothing until there's something to compare it with.
                            if (d.crew.friend != null || d.crew.tied.isNotEmpty() || d.visits >= 5) CrewPart(d.crew, filter, part)
                            if (d.spots < 5 || most < 3) ComingPages(d, filter, part)
                            // About all of you, not one kind of spot: shown on Everything only.
                            if (filter == null) {
                                if (Store.ledCount > 0) LedToLine(Store.ledCount, part)
                                val sent = com.adityavaidya.chili.app.trips.TripFacts.sent(BuiltTrips.all, visits); if (sent > 0) Box(part) { SentLine(sent) }
                                PassportParts.tasteTwin?.invoke(part)
                            }
                        }
                    }
                }
            }
        }
        // Scrolled at all: the status bar gets the page's colour behind it, or the pill and the big words run through the clock.
        val past = with(LocalDensity.current) { scroll.value.toDp() > 20.dp }; val veil by animateFloatAsState(if (past) 1f else 0f, Weight.fade(), label = "veil")
        Column(Modifier.fillMaxWidth().alpha(veil)) {
            Box(Modifier.fillMaxWidth().height(top).background(Theme.ground))
            // The art goes under it softly, not along a ruled line.
            Box(Modifier.fillMaxWidth().height(16.dp).background(Brush.verticalGradient(listOf(Theme.ground, Theme.ground.copy(alpha = 0f)))))
        }
    }
    PassportExtras.recap?.invoke(recap) { recap = false }
}
private fun since(): String { val first = Store.visits.minOfOrNull { it.visitDate } ?: return L("Your first spot is waiting"); return L("Collecting since %@", Days.say(first.atZone(java.time.ZoneId.systemDefault()).toLocalDate(), "MMMMy")) }

/** The years behind you live in app/year. */
object PassportExtras {
    /** Passport's one way into the years behind you (YourYearsRow). */
    var years: (@Composable (Modifier) -> Unit)? = null
    var recap: (@Composable (show: Boolean, close: () -> Unit) -> Unit)? = null
}
/** Hot Takes shows on Your years in December, with a teaser in November. */
object HotTakesSeason {
    var test = false
    val on: Boolean get() = test || Facts.thisMonth == 12
    val teaser: Boolean get() = !test && Facts.thisMonth == 11
    val year: Int get() = Facts.thisYear
    val daysToGo: Int get() = java.time.temporal.ChronoUnit.DAYS.between(java.time.LocalDate.now(), java.time.LocalDate.of(Facts.thisYear, 12, 1)).toInt().coerceAtLeast(1)
    fun title(year: Int) = L("Your %@ Hot Takes", "$year")
}
/** Test builds only: `--es passport "down=900 filter=coffee"`. */
class PassportTest(val down: Int, val filter: Experience?)
var test: PassportTest? = null

/** No title over a card: a filter on the left, share and profile on the right. */
@Composable
private fun TopBar(filter: Experience?, set: (Experience?) -> Unit, modifier: Modifier) = Row(modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    var sharing by remember { mutableStateOf(false) }; val a = ArchetypeStore.current; val context = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel()
    TapMenu(listOf(MenuItem(L("Everything"), checked = filter == null) { feel(Feel.Selection); set(null) }) + Experience.entries.map { e -> MenuItem(e.title, checked = filter == e) { feel(Feel.Selection); set(e) } }, L("Show")) {
        Row(Modifier.glass(Capsule).heightIn(min = 40.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(filter?.title ?: L("Everything"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); Icon(sf("chevron.down"), null, Modifier.size(14.dp), tint = Ember.ink)
        }
    }
    Spacer(Modifier.weight(1f))
    if (a != null) {
        // The metal card as a picture, on its own dark ground.
        val shoot = rememberShot(404, 540) { CompositionLocalProvider(LocalDark provides true) { Box(Modifier.fillMaxSize().background(Ember.char).padding(32.dp)) { MyCard(a) } } }
        fun card() { scope.launch { shoot()?.let { Leave.share(context, it, name = "passport") } } }
        // With a city worth sending, Share asks which: the card, or your guide to it.
        val cities = PassportParts.guideCities()
        IconCircle("square.and.arrow.up", L("Share your Passport"), size = 40.dp) { if (cities.isEmpty()) card() else sharing = true }
        Sheet(sharing, { sharing = false }, Detent.Snug) { val shut = LocalDismiss.current; PassportShare(a, cities.take(6), { shut(); card() }) { c -> shut(); PassportParts.makeGuide(c) } }
    }
    ProfileCircle()
}

/** Share, on Passport: the card as it will be sent, and a guide to each city with enough in it. */
@Composable
private fun PassportShare(a: Archetype, cities: List<String>, share: () -> Unit, guide: (String) -> Unit) = SnugColumn(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 24.dp)) {
    Column(verticalArrangement = Arrangement.spacedBy(32.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
            Text(L("Share"), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
            Row(horizontalArrangement = Arrangement.spacedBy(20.dp), verticalAlignment = Alignment.CenterVertically) {
                MyCard(a, Modifier.width(132.dp))
                Column(Modifier.weight(1f), Arrangement.spacedBy(16.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(L("Your Passport card"), style = TypoStep.Group.style, color = Ember.ink); Text(L("A picture of your eating type and your number of spots"), style = Typo.subheadline, color = Ember.ink2) }
                    QuietButton(L("Share the card"), height = 44.dp) { share() }
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TitleLine(L("Your city guides"))
            Pairs(cities) { c, m -> MapTile(Store.visits.filter { it.place.cityKey == c }.points, L10n.city(c), m.pressable { guide(c) }, step = TypoStep.Group, map = 112.dp, city = true) { Icon(sf("chevron.right"), null, Modifier.size(18.dp), tint = Ember.paper) } }
        }
    }
}

// MARK: The numbers

/** A giant hot spot count, "spots on your map", then visits, cities and areas split by hairlines. */
@Composable
private fun HeroNumbers(filter: Experience?, d: PassportData, modifier: Modifier) {
    val pages = LocalPages.current; val words = if (d.spots == 1) L("1 spot on your map") else L("%@ on your map", countLabel(L("%lld spots", d.spots)))
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Row(Modifier.fillMaxWidth().pressable { pages.push(PassportParts.spots(filter, null, null, null)) }.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Box(Modifier.weight(1f)) { BlockNumber(d.spots, words) }; EmberChevron() }
        // Each number opens what it counts.
        Row(verticalAlignment = Alignment.CenterVertically) {
            Fact(d.visits, L("%lld visits", d.visits), Modifier.weight(1f).pressable { pages.push(VisitsOf(SpotsScope(filter))) }); Upright()
            // The cities page counts every kind of place.
            Fact(d.cityCount, L("%lld cities", d.cityCount), Modifier.weight(1f).pressable { pages.push(if (filter == null) Route.Coverage else SpotsIn(SpotsScope(filter))) }.padding(start = 16.dp)); Upright()
            Fact(d.areas, L("%lld areas", d.areas), Modifier.weight(1f).pressable { pages.push(SpotsIn(SpotsScope(filter, byArea = true))) }.padding(start = 16.dp))
        }
    }
}
@Composable private fun Upright() = Box(Modifier.width(1.dp).height(40.dp).background(Ember.line))
/** The number big, its word under it: [counted] is the whole "3 visits", so the word always agrees with the number. */
@Composable
private fun Fact(n: Int, counted: String, modifier: Modifier) = Column(modifier.semantics(mergeDescendants = true) {}) {
    FitText(whole(n), TypoStep.Title.style, color = Ember.ink, minScale = 0.6f)
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { Text(counted.trim { !it.isLetter() }, Modifier.weight(1f, fill = false), style = scaled(15f, cap = 1.8f), color = Ember.ink2); EmberChevron() }
}

/**
 * The one number sized to the words beside it, not to the scale: its digits run from the top of the tallest letter on the first line to the
 * baseline of the last, whatever the language or text size. Drawn as an outline from the largest cut. When the words don't fit beside it,
 * it stands on its own line.
 */
@Composable
private fun BlockNumber(value: Int, words: String) {
    val still = standsStill(); var target by remember { mutableFloatStateOf(if (still) value.toFloat() else 0f) }; LaunchedEffect(value) { if (!still) kotlinx.coroutines.delay(100); target = value.toFloat() }
    val shown by animateFloatAsState(target, Weight.easeOut(0.8f), label = "count"); val hot = Ember.ember; val style = TypoStep.Section.style; val density = LocalDensity.current
    val end = remember(value) { digits(value) }; val ratio = end.second.width() / end.second.height().coerceAtLeast(1f)
    // The ink above the baseline on the first line, in the words' own face at the reader's text size.
    val ink = remember(words, density) { val b = android.graphics.Rect(); face(R.font.bricolage_chili_24, with(density) { style.fontSize.toPx() }).getTextBounds(words, 0, words.length, b); -b.top }
    Layout({
        Canvas(Modifier.clearAndSetSemantics { contentDescription = "$value" }) {
            val now = digits(shown.toInt().coerceIn(0, max(value, shown.toInt()))); val k = size.height / end.second.height().coerceAtLeast(1f)
            // Its first digit starts exactly on the margin.
            val m = android.graphics.Matrix().apply { setTranslate(-now.second.left, -end.second.bottom); postScale(k, k); postTranslate(0f, size.height) }
            drawContext.canvas.nativeCanvas.drawPath(android.graphics.Path(now.first).apply { transform(m) }, android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { color = hot.toArgb() })
        }
        Text(words, style = style, color = Ember.ink)
        CountUp(value, TypoStep.Poster, color = Ember.ember)
    }) { ms, c ->
        val gap = 16.dp.roundToPx(); val t = ms[1].measure(Constraints()); val first = t[FirstBaseline]; val h = t[LastBaseline] - first + ink; val w = (h * ratio).toInt()
        if (w + gap + t.width <= c.maxWidth) { val n = ms[0].measure(Constraints.fixed(w.coerceAtLeast(1), h.coerceAtLeast(1))); layout(c.maxWidth, t.height) { n.place(0, first - ink); t.place(w + gap, 0) } }
        else { val n = ms[2].measure(c.copy(minWidth = 0, minHeight = 0)); val u = 8.dp.roundToPx(); layout(c.maxWidth, n.height + u + t.height) { n.place(0, 0); t.place(0, n.height + u) } }
    }
}
private fun face(font: Int, size: Float) = android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply { typeface = ChiliApp.instance.resources.getFont(font); textSize = size }
private fun digits(n: Int): Pair<android.graphics.Path, android.graphics.RectF> {
    val p = android.graphics.Path(); val b = android.graphics.RectF(); val s = whole(n)
    face(R.font.bricolage_chili_76, 760f).apply { letterSpacing = BrandFace.tracking(76f) / 76f }.getTextPath(s, 0, s.length, 0f, 0f, p); p.computeBounds(b, true); return p to b
}

/** What kind of critic you are: one sentence, the count behind it, then your verdicts ripening left to right. */
@Composable
private fun Critic(d: PassportData, filter: Experience?, modifier: Modifier) {
    val top = d.topRating; val most = max(1, d.critic.maxOrNull() ?: 1); val total = d.critic.sum(); val word = top.word.lowercase(Days.locale); val n = d.critic[top.raw - 1]; val pages = LocalPages.current
    var up by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { up = true }
    // Two level at the top are both named.
    val level = Rating.entries.filter { d.critic[it.raw - 1] == most }
    Column(modifier.fillMaxWidth()) {
        // Two of five is no kind of person: it takes half of them.
        Text(if (level.size > 1 || n * 2 < total) L("Your verdicts so far") else if (top == Rating.Obsessed) L("You're an %@ kind of person.", word) else L("You're a %@ kind of person.", word), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
        if (level.size < 3) Text(L("%lld of your %lld verdicts were %@.", most * level.size, total, Facts.andList(level.map { it.word })), Modifier.padding(top = 8.dp), style = Typo.body, color = Ember.ink2)
        Text(L("Tap a verdict to see those visits."), Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink2)
        Row(Modifier.fillMaxWidth().padding(top = 24.dp, bottom = 16.dp), Arrangement.spacedBy(12.dp), Alignment.Bottom) {
            Rating.entries.forEachIndexed { i, r ->
                val c = d.critic[r.raw - 1]; val tall by animateFloatAsState(if (c == 0 || !up) 4f else max(16f, c.toFloat() / most * 140), delayedSettle(100 + (i + 1) * 50L), label = "bar")
                Column(Modifier.weight(1f).then(if (c > 0) Modifier.pressable { pages.push(VisitsOf(SpotsScope(filter, ratings = setOf(r)))) } else Modifier).clearAndSetSemantics { contentDescription = "${r.word}, $c" }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    Text("$c", style = TypoStep.Section.style, color = if (c == 0) Ember.ink2 else Ember.ink)
                    Box(Modifier.fillMaxWidth().height(tall.coerceAtLeast(1f).dp).background(if (c == 0) Ember.line else r.color, corner(if (c == 0) 2f else 10f)))
                    Text(r.short, style = scaled(13f, if (r in level) FontWeight.SemiBold else FontWeight.Normal, 1.25f), color = if (r in level) Ember.ink else Ember.ink2, maxLines = 1, softWrap = false, overflow = androidx.compose.ui.text.style.TextOverflow.Visible)
                    // The arrow every row that opens has: the bars once looked like a picture.
                    Box(Modifier.alpha(if (c == 0) 0f else 1f)) { EmberChevron() }
                }
            }
        }
        Hairline(); Box(Modifier.rowPress { pages.push(Route.Verdicts(filter)) }) { PlainRowLabel(L("See all your verdicts")) }
    }
}
/** The settle spring, after a wait. Compose's springs can't wait, so this is the same curve as frames. */
internal fun delayedSettle(ms: Long): AnimationSpec<Float> = tween(620, ms.toInt(), Easing { t -> val w = 2 * Math.PI / 0.45; val z = 0.82; val s = t * 0.62; val wd = w * Math.sqrt(1 - z * z)
    (1 - Math.exp(-z * w * s) * (Math.cos(wd * s) + z * w / wd * sin(wd * s))).toFloat() })

/** Your busiest day: its name, how many visits, and a bar for each day of the week. When no day stands out, none is picked out. All of it opens the page behind it, with the times and months too. */
@Composable
private fun Hunger(d: PassportData, filter: Experience?, modifier: Modifier) { val pages = LocalPages.current
  Column(modifier.fillMaxWidth().pressable { pages.push(GoingOutPage(filter)) }.semantics(mergeDescendants = true) {}) { Column(Modifier.padding(bottom = 16.dp), Arrangement.spacedBy(24.dp)) {
    val order = weekOrder(); val p = d.peak
    if (p != null) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(L("You go out most on %@", p.often), style = TypoStep.Title.style, color = Ember.ink); Text(L("%lld of your %lld visits", p.visits, d.days.sum()), style = Typo.body, color = Ember.ink2)
    } else TitleLine(L("Visits by day"))
    CountBars(order.map { d.days[it] }, order.map { shortDay(it) }, L("Visits by day"), full = order.map { Facts.dayName(it) }, on = { p?.weekdays?.contains(order[it]) == true })
    }
    Hairline(); PlainRowLabel(L("See your days, times and months"))
  }
}
/** The week as this phone starts it; 0 is Monday. */
internal fun weekOrder(): List<Int> { val start = java.time.temporal.WeekFields.of(Days.locale).firstDayOfWeek.value - 1; return (0..6).map { (start + it) % 7 } }
/** "Mon". 0 is Monday. */
internal fun shortDay(i: Int): String = java.time.DayOfWeek.of(i + 1).getDisplayName(java.time.format.TextStyle.SHORT_STANDALONE, Days.locale)

/** A place you've been a lot: its name, how much, a bar against your busiest, and a chevron, because it opens. */
@Composable
private fun TrackRow(name: String, count: String, share: Float, open: () -> Unit) = Row(Modifier.fillMaxWidth().rowPress { open() }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { Text(name, Modifier.weight(1f).alignByBaseline(), style = TypoStep.Section.style, color = Ember.ink); Text(count, Modifier.alignByBaseline(), style = scaled(13f, cap = 1.8f), color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
        Box(Modifier.fillMaxWidth().height(4.dp).background(Ember.ink.copy(alpha = 0.1f), Capsule)) { if (share > 0) Box(Modifier.fillMaxWidth(share).fillMaxHeight().background(Ember.yes, Capsule)) }
    }
    EmberChevron()
}
internal fun cityShown(id: String) = if (id == Facts.nowhere) L("Elsewhere") else L10n.city(id)

/** Your world: a poster, a map with a pin on each city, then city rows with a heat track. */
@Composable
private fun Cities(d: PassportData, filter: Experience?, modifier: Modifier) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
    val pages = LocalPages.current; val countries = Store.countryCount(Store.visits.filter { filter == null || it.place.experience == filter }); val all = Store.cities
    val rows = d.cities.map { r -> r to (all.firstOrNull { it.id == r.id } ?: City.anywhere) }
    // Each track shows how much you eat in that city next to your busiest one, so a city you've barely started never shows as a lone sliver.
    val most = max(1, rows.maxOfOrNull { it.first.spots } ?: 1)
    Poster(listOfNotNull(L("%lld cities", d.cityCount), if (countries > 1) L("%lld countries", countries) else null).joinToString(", ") + ".")
    WorldMap(rows.filter { it.second.id.isNotEmpty() && it.second.id != Facts.nowhere }.map { it.second to it.first.spots }, Modifier.fillMaxWidth().height(300.dp))
    Column {
        rows.forEach { (r, c) -> LaunchedEffect(c.id) { Store.loadIndex(c) }
            TrackRow(listOf(c.flag, cityShown(c.name)).filter { it.isNotEmpty() }.joinToString(" "), L("%lld spots", r.spots), r.spots / most.toFloat()) { pages.push(PassportParts.spots(filter, r.id, null, null)) } }
        Box(Modifier.rowPress { pages.push(Route.Coverage) }) { PlainRowLabel(L("See by country and kind")) }
    }
}

/** Areas: a poster, then the ones you go to most, as rows like the cities above them. The rest are one tap further. */
@Composable
private fun Areas(filter: Experience?, modifier: Modifier) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
    val pages = LocalPages.current; var every by remember { mutableStateOf(false) }
    // By how much you've been there, most first; level, the one you were in last.
    val r = remember(Store.visits, filter) { Store.stamps(filter).sortedWith(compareByDescending<AreaStamp> { it.visits }.thenByDescending { it.last }.thenBy { it.id }) }; val first = r.firstOrNull() ?: return@Column
    // Named once it's somewhere you keep going back to, more than anywhere else.
    Poster(if (first.visits >= 3 && (r.size < 2 || r[1].visits < first.visits)) L("You go to %@ the most", first.area) else if (r.size == 1) L("%@ is on your map.", first.area) else L("%lld areas on your map.", r.size))
    Column {
        r.take(5).forEach { s -> TrackRow(s.area, L("%lld visits", s.visits), s.visits / max(1, first.visits).toFloat()) { pages.push(PassportParts.spots(filter, null, s.area, s.city)) } }
        if (r.size > 5) Box(Modifier.rowPress { every = true }) { PlainRowLabel(L("See all %lld areas", r.size)) }
    }
    Sheet(every, { every = false }) { SheetPages { AllAreas(r, filter) { every = false } } }
}
/** Every area you've been to; each opens your spots there. */
@Composable
private fun AllAreas(stamps: List<AreaStamp>, filter: Experience?, close: () -> Unit) { val pages = LocalPages.current
    ListPage(L("Your areas"), hidesTabBar = false, bar = { SheetBar(L("Your areas"), close) }) {
        items(stamps.size) { i -> val s = stamps[i]
            Column { if (i > 0) Hairline()
                Row(Modifier.fillMaxWidth().rowPress { pages.push(PassportParts.spots(filter, null, s.area, s.city)) }.padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(8.dp).background(s.experience.color, CircleShape))
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(s.area, style = Typo.headline, color = Ember.ink); Text(listOf(s.city, s.date).filter { it.isNotEmpty() }.joinToString(", "), style = Typo.secondary, color = Ember.ink2) }
                    Text(L("%lld spots", s.spots), style = Typo.secondary, color = Ember.ink2); EmberChevron()
                }
            }
        }
    }
}

/** Personal bests: a 2×2 grid split by hairlines, no boxes. */
@Composable
private fun Bests(d: PassportData, modifier: Modifier) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
    TitleLine(L("Personal bests")); val line = Ember.line
    Column { d.bests.take(4).chunked(2).forEachIndexed { i, row ->
        if (i > 0) Hairline()
        Row(Modifier.fillMaxWidth()) {
            row.forEachIndexed { j, c -> val p = c.place; val pages = LocalPages.current
                Box(Modifier.weight(1f).then(if (j == 1) Modifier.drawBehind { drawRect(line, size = Size(1.dp.toPx(), size.height)) } else Modifier).padding(start = if (j == 1) 16.dp else 0.dp, end = if (j == 0) 16.dp else 0.dp).padding(vertical = 16.dp)) {
                    Column(Modifier.fillMaxWidth().then(if (p != null) Modifier.pressable { pages.push(Route.Place(p)) } else Modifier).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                        Text(c.title, style = scaled(13f, cap = 1.8f), color = Ember.ink2)
                        // One size for all four, small enough for a two-word name; a longer one takes a second line.
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { FullName(c.answer, Modifier.weight(1f, fill = false), step = TypoStep.Group); if (p != null) EmberChevron() }
                        Text(c.detail, style = Typo.secondary, color = Ember.ink2)
                    }
                } }
            if (row.size == 1) Spacer(Modifier.weight(1f))
        }
    } }
}

/** Who you go with most: a big face in a chili ring, the name big, and the lines under it. */
@Composable
private fun CrewPart(c: PassportData.Crew, filter: Experience?, modifier: Modifier) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
    TitleLine(c.title); val pages = LocalPages.current; val f = c.friend
    // Their visits with you, all of them. Level with somebody else, there's nobody to open.
    Row(Modifier.fillMaxWidth().then(if (f != null) Modifier.pressable { pages.push(Route.VisitsWith(f.name, filter)) } else Modifier).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Box(Modifier.border(2.5.dp, Ember.yes, CircleShape).padding(8.dp).size(92.dp), Alignment.Center) { if (c.tied.isNotEmpty()) FaceStack(c.tied, 52.dp) else if (c.friend != null) Avatar(c.friend, 92.dp) else MyFace(92.dp) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { FullName(c.name, step = TypoStep.Title); Text(c.detail, style = scaled(15f, cap = 1.8f), color = Ember.ink2) }
        if (f != null) EmberChevron()
    }
    Text(c.foot, style = scaled(15f, cap = 1.8f), color = Ember.ink2)
}

/** How often a friend loved a spot they first saw on yours. Only on Passport once it's happened. */
@Composable
private fun LedToLine(times: Int, modifier: Modifier) = Column(modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
    TitleLine(L("Friends liked your spots")); Text(L("Friends have loved spots they first saw on yours %lld times.", times), style = Typo.body, color = Ember.ink2)
}

// MARK: Not there yet

/** Nothing logged yet (or nothing in this category): a peek at the pages you'll unlock. */
@Composable
private fun EmptyPassport(filter: Experience?, modifier: Modifier, search: () -> Unit) {
    fun line(any: String, food: String, coffee: String, bar: String) = L(when (filter) { null -> any; Experience.Restaurant -> food; Experience.Coffee -> coffee; Experience.Bar -> bar })
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Column(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(16.dp)) {
            Poster(line("You haven't logged any spots yet", "You haven't logged a restaurant yet", "You haven't logged a café yet", "You haven't logged a bar yet"))
            Text(line("Every spot you log unlocks a page. Here's what's waiting.", "Every restaurant you log unlocks a page. Here's what's waiting.", "Every café you log unlocks a page. Here's what's waiting.", "Every bar you log unlocks a page. Here's what's waiting."), style = Typo.body, color = Ember.ink2)
            EmberButton(line("Log your first spot", "Log your first restaurant", "Log your first café", "Log your first bar"), Modifier.padding(top = 8.dp)) { search() }
        }
        CriticLocked(L("After 5 spots")); HungerLocked(filter)
        LockedBlock(line("How much of each city you've eaten", "How much of each city you've eaten", "How much of each city you've sipped", "How much of each city you've drunk"), line("Unlocks with your first spot", "Unlocks with your first restaurant", "Unlocks with your first café", "Unlocks with your first bar")) {
            Text(L("Your city  0.4%"), style = TypoStep.Section.style, color = Ember.ink)
            Box(Modifier.fillMaxWidth().height(8.dp).background(Theme.ink.copy(alpha = 0.08f), Capsule)) { Box(Modifier.width(60.dp).fillMaxHeight().background(filter?.color ?: Theme.primary, Capsule)) }
        }
    }
}
@Composable private fun CriticLocked(unlock: String) = LockedBlock(L("How you rate"), unlock) { Text(L("You're a would go back kind of person."), style = TypoStep.Section.style, color = Ember.ink); FakeBars(5, Theme.primary, 70f) }
@Composable private fun HungerLocked(filter: Experience?) = LockedBlock(L("The day you go out most"), L("After 3 visits on the same day of the week")) {
    Text(Facts.dayName(4), style = TypoStep.Title.style, color = Ember.ink); FakeBars(7, filter?.color ?: Theme.primary, 60f)
}
/** The first few visits: the pages still to come, each with what brings it. */
@Composable
private fun ComingPages(d: PassportData, filter: Experience?, modifier: Modifier) = Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
    Text(L("Still to come"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
    if (d.spots < 5) CriticLocked(L("Spots so far: %lld of 5", d.spots))
    if ((d.days.maxOrNull() ?: 0) < 3) HungerLocked(filter)
}
/** A Passport page you haven't earned yet: blurred, with a lock. */
@Composable
private fun LockedBlock(title: String, unlock: String, content: @Composable () -> Unit) = Column(Modifier.fillMaxWidth().plate(corner(Corner.hero), low = true).padding(20.dp), Arrangement.spacedBy(16.dp)) {
    Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink.copy(alpha = 0.75f))
    Box(contentAlignment = Alignment.Center) {
        Column(Modifier.fillMaxWidth().blur(5.dp).alpha(0.55f).clearAndSetSemantics {}, Arrangement.spacedBy(16.dp)) { content() }
        Row(Modifier.background(Ember.solidGlass, Capsule).padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf("lock.fill"), null, Modifier.size(17.dp), tint = Ember.ink); Text(unlock, style = scaled(15f, FontWeight.SemiBold), color = Ember.ink) }
    }
}
/** Bars at a few heights, for a page that isn't there yet. */
@Composable
private fun FakeBars(count: Int, color: Color, height: Float) = Row(Modifier.fillMaxWidth().height(height.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
    repeat(count) { i -> Box(Modifier.weight(1f).height((height * (0.25f + 0.6f * kotlin.math.abs(sin(i * 1.7f + 0.4f)))).dp).background(if (i == count / 2) color else color.copy(alpha = 0.35f), corner(8f))) }
}
