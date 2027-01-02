package com.adityavaidya.chili.app.year

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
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
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import com.adityavaidya.chili.app.spots.VisitPhoto
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.ZoneId
import androidx.compose.ui.res.painterResource
import com.adityavaidya.chili.R

/* "27 in 2027": the year's challenge (YearGoal.swift). 27 new places in 2027, 28 in 2028: the number is the year's, the same for everyone,
 * and nobody picks or changes it. One card, earned at the number, and nothing smaller on the way: no bar, no levels, no streak. It only
 * counts up. A place counts once, in the year of your first ever visit. */

object YearGoals {
    /** The first year with a challenge at all. */
    const val firstYear = 2027
    /** `--ei goal 11` in a demo: as if it were 2027, with 11 new places. */
    var test: Int? = null; set(v) { field = v; had = null }
    private val demo get() = test.takeIf { AppConfig.demo }

    /** How many new places a year asks for. Null for the years before there was one. */
    fun goal(year: Int): Int? = (year % 100).takeIf { year >= firstYear }
    /** This year, or from 26 December the year ahead. Null before the first one opens. */
    fun open(on: LocalDate = LocalDate.now()): Int? = (if (on.monthValue == 12 && on.dayOfMonth >= 26) on.year + 1 else on.year).takeIf { it >= firstYear }
    fun current(on: LocalDate = LocalDate.now()): Int = if (demo != null) firstYear else on.year
    /** The year Home shows: the one you're in (the last week of December included), else the one about to start. */
    val showing: Int? get() = current().takeIf { goal(it) != null } ?: open()

    private var had: List<Visit>? = null
    /** The places that count for a year's goal, oldest first. */
    fun spots(year: Int): List<Visit> {
        val n = demo ?: return YearGoal.spots(Store.firstVisits, year)
        // The demo's own places, and any logged since it opened. It hasn't 27 places, so they go round again.
        val now = Store.firstVisits; val old = had ?: now.also { had = it }; val ids = old.map { it.id }.toSet()
        val made = if (old.isEmpty()) emptyList() else (0 until n).map { i -> old[i % old.size].let { if (i < old.size) it else it.copy(id = "goal-$i") } }
        return made + now.filter { it.id !in ids }
    }

    /** "27 in 2027". The year goes in as text, so it never reads "2,027". */
    fun name(goal: Int, year: Int): String = L("goal.year", goal, "$year")
    /** The day the card was earned: the day of the visit that made the number. */
    fun earnedOn(spots: List<Visit>, goal: Int): String? = spots.getOrNull(goal - 1)?.let { Days.say(it.visitDate.atZone(ZoneId.systemDefault()).toLocalDate(), "dMMMM") }
    /** What it takes, in a line: how many to go, or the day it was earned. */
    fun next(spots: List<Visit>, goal: Int): String = earnedOn(spots, goal)?.let { L("You earned this card on %@.", it) }
        ?: if (spots.isEmpty()) L("Go to %lld new places and this card is yours.", goal) else L("%lld more new places and this card is yours.", goal - spots.size)
}

private val yearFinish = CardFinish(top = Ember.bandB, base = Ember.bandA, glow = Ember.honey, ink = Ember.paper, sub = Ember.paper)
/** The year's card, laid out like the Chili card (MetalCard) in its own wine and gold. Your name goes on it once it's yours: null until then. */
@Composable
fun YearCard(year: Int, goal: Int, modifier: Modifier = Modifier, name: String? = null) = BoxWithConstraints(modifier.aspectRatio(MetalCardSize.RATIO).clearAndSetSemantics {}) {
    val k = maxWidth.value / MetalCardSize.WIDTH; val shape = corner(MetalCardSize.CORNER * k)
    Box(Modifier.fillMaxSize().iosShadow(Color.Black.copy(alpha = 0.18f), 10.dp, 6.dp, shape = shape).clip(shape).border(1.dp, Color.White.copy(alpha = 0.11f), shape)) {
        Image(painterResource(R.drawable.ios_card_year), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        CardPrint(yearFinish, YearGoals.name(goal, year), "", name ?: "", k, titleSize = 56f, nameSize = 24f)
    }
}
private fun nameOn(spots: List<Visit>, goal: Int): String? = if (spots.size >= goal) Session.user?.displayName ?: "" else null

// MARK: Home: the card, and how many

@Composable
fun YearGoalCard(modifier: Modifier = Modifier, onOpen: (Int) -> Unit) {
    val year = YearGoals.showing ?: return; val goal = YearGoals.goal(year) ?: return
    val visits = Store.visits; val spots = remember(visits, year, YearGoals.test) { YearGoals.spots(year) }; val hint = L("Opens the challenge")
    @Composable fun words(m: Modifier) = Column(m) {
        CountUp(spots.size, TypoStep.Hero); Text(L("of %lld", goal), style = TypoStep.Section.style, color = Ember.ink)
        Text(YearGoals.next(spots, goal), Modifier.padding(top = 12.dp), style = Typo.subheadline, color = Ember.ink2)
        if (spots.isEmpty() && year > YearGoals.current()) Text(L("Starts 1 January"), Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink2)
    }
    Column(modifier.fillMaxWidth().rowPress { onOpen(year) }.semantics(mergeDescendants = true) { onClick(hint, null) }, Arrangement.spacedBy(16.dp)) {
        // The card has its own name on it: this says what's counted.
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(L("New places in %@", "$year"), Modifier.weight(1f), style = TypoStep.Section.style, color = Ember.ink); EmberChevron() }
        if (LocalDensity.current.fontScale >= 1.6f) { YearCard(year, goal, Modifier.width(150.dp), nameOn(spots, goal)); words(Modifier.fillMaxWidth()) }
        else Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(20.dp), Alignment.CenterVertically) { YearCard(year, goal, Modifier.width(150.dp), nameOn(spots, goal)); words(Modifier.weight(1f)) }
    }
}

// MARK: The goal page

@Composable
fun YearGoalView(year: Int) {
    val visits = Store.visits; val spots = remember(visits, year, YearGoals.test) { YearGoals.spots(year) }; val goal = YearGoals.goal(year) ?: 0; val pages = LocalPages.current
    var sharing by remember { mutableStateOf(false) }; val wide = if (LocalDensity.current.fontScale >= 1.6f) 2 else 3
    // Nothing to share before the first one.
    ListPage("", top = 12.dp, bottom = 32.dp, bar = { PageBar(YearGoals.name(goal, year)) },
        foot = if (spots.isEmpty()) null else ({ Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) { EmberButton(L("Share it"), icon = "square.and.arrow.up") { sharing = true } } })) {
        item {
            Column {
                Box(Modifier.fillMaxWidth(), Alignment.Center) { YearCard(year, goal, Modifier.width(240.dp), nameOn(spots, goal)) }
                FitText(L("%lld of %lld", spots.size, goal), TypoStep.Hero.style.copy(fontFeatureSettings = "tnum"), Modifier.padding(top = 32.dp).semantics { heading() }, Ember.ink, minScale = 0.5f)
                Text(YearGoals.next(spots, goal), Modifier.padding(top = 8.dp), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                if (spots.isEmpty() && year > YearGoals.current()) Text(L("Starts 1 January"), Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink2)
                Text(L("A place counts once, the first time you ever go."), Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink2)
            }
        }
        if (spots.isNotEmpty()) {
            item { TitleLine(L("So far"), "${spots.size}", Modifier.padding(top = 24.dp, bottom = 4.dp)) }
            spots.withIndex().chunked(wide).forEach { row -> item(row[0].value.id) {
                Row(Modifier.padding(top = 12.dp), Arrangement.spacedBy(12.dp)) {
                    row.forEach { (i, v) -> GoalTile(i + 1, v, Modifier.weight(1f)) { pages.push(Route.Place(v.place)) } }
                    repeat(wide - row.size) { Spacer(Modifier.weight(1f)) }
                }
            } }
        }
        // The last week of December: next year's is open too.
        val ahead = YearGoals.open()?.takeIf { it > year }; val n = ahead?.let(YearGoals::goal)
        if (ahead != null && n != null) item { Box(Modifier.padding(top = 24.dp).rowPress { pages.push(Route.YearGoal(ahead)) }) { EmberRowLabel("calendar", YearGoals.name(n, ahead), L("Starts 1 January")) } }
    }
    // The story card and the share sheet. Your invite link goes with it when you're signed in.
    Sheet(sharing, { sharing = false }) {
        StoryShareSheet(Session.user?.inviteUrl ?: ShareLinks.appStore(ShareLinks.Source.Invite), L("%lld new restaurants, cafés and bars in %@. Who's in?", goal, "$year"), YearGoals.name(goal, year), goalYear = year)
    }
}
/** Your photo with white words on the fade. With no photo, a plain card with dark words. */
@Composable
private fun GoalTile(n: Int, v: Visit, modifier: Modifier, open: () -> Unit) {
    val said = L("Number %lld, %@", n, v.place.name); val pictured = ownPhotoFile(v.place) != null; val shape = corner(Corner.tile)
    Box(modifier.pressable { open() }.height(140.dp).clip(shape).clearAndSetSemantics { contentDescription = said; role = Role.Button }) {
        if (pictured) { VisitPhoto(v, Modifier.fillMaxSize(), 0f); Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.25f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.72f)))) }
        else Box(Modifier.fillMaxSize().background(Theme.ground).background(Ember.wash).border(1.dp, Ember.line, shape))
        val ink = if (pictured) Color.White else Ember.ink
        Column(Modifier.align(Alignment.BottomStart).padding(12.dp)) {
            Text("$n", style = TypoStep.Group.style.copy(fontFeatureSettings = "tnum"), color = ink)
            FitText(v.place.name, scaled(15f, FontWeight.SemiBold, 1.4f), color = ink, minScale = 0.87f, maxLines = 4)
        }
    }
}

// MARK: After logging a new spot

/** "9 of 27 new places in 2027" on the Logged screen. On the 27th, the card itself, and your name comes onto it. `go`: the rest of the screen has landed. */
@Composable
fun YearGoalMoment(visit: Visit, go: Boolean, color: Color = Ember.cream) {
    // Worked out once, so what you log next doesn't change what this visit did.
    val h = remember(visit.id) { val y = YearGoals.current(); YearGoals.goal(y)?.let { g -> YearGoals.spots(y).takeIf { s -> s.any { it.id == visit.id } }?.let { Triple(it.size, g, y) } } } ?: return
    val (count, goal, year) = h; var named by remember { mutableStateOf(false) }; val c = LocalContext.current
    if (count != goal) { Text(if (count < goal) L("%lld of %lld new places in %@", count, goal, "$year") else L("%lld new places in %@", count, "$year"), style = Typo.subheadline, color = color.copy(alpha = 0.9f)); return }
    LaunchedEffect(go) { if (go) { delay(500); Haptics.unlocked(c); named = true } }
    Column(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        androidx.compose.animation.Crossfade(named, animationSpec = Weight.settle(), label = "named") { YearCard(year, goal, Modifier.width(200.dp), if (it) Session.user?.displayName ?: "" else null) }
        Text(L("You've been to %lld new places this year. This card is yours.", goal), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = color, textAlign = TextAlign.Center)
    }
}
