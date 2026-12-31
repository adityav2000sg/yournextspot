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
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.input.KeyboardType
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.spots.VisitPhoto
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import java.time.LocalDate

/* "40 in 2027": a goal for new places this year, at a number you pick (YearGoal.swift). It only ever counts up, and nothing breaks or
 * runs out. A place counts once, in the year of your first ever visit. */

/** The goals themselves: which year, the number, and whether it was turned down. Kept per account and year on this phone. */
object YearGoals {
    /** The first year with a goal at all. */
    const val firstYear = 2027
    val range = 1..366
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** Goes up with every change, so cards and pages redraw. */
    private var changes by mutableIntStateOf(0)

    /** This year, or from 26 December the year ahead. Null before the first one opens. */
    fun open(on: LocalDate = LocalDate.now()): Int? = (if (on.monthValue == 12 && on.dayOfMonth >= 26) on.year + 1 else on.year).takeIf { it >= firstYear }
    fun current(on: LocalDate = LocalDate.now()): Int = on.year
    /** The year Home shows: the one you're in while it has a goal (the last week of December included), else the open one. */
    val showing: Int? get() = current().takeIf { goal(it) != null } ?: open()
    /** Where the picker starts: as many as you found the year before, or one a month when that was next to nothing. */
    fun start(found: Int): Int = if (found < 5) 12 else minOf(found, range.last)

    private val account get() = Store.owner ?: "local"
    private fun key(year: Int, who: String) = "yeargoal.$who.$year"
    private fun noKey(year: Int) = "yeargoal.no.$account.$year"
    /** Demo goals live for one launch. 0: taken off. */
    private val demoGoals = HashMap<Int, Int>()
    /** `--ei goal 27` in a test build. */
    var test = 0

    fun goal(year: Int): Int? {
        changes
        if (AppConfig.demo) return (demoGoals[year] ?: test).takeIf { it > 0 }
        // Set before signing in: it's this account's from then on.
        if (account != "local" && !d.contains(key(year, account)) && d.contains(key(year, "local"))) d.edit().putInt(key(year, account), d.getInt(key(year, "local"), 0)).remove(key(year, "local")).apply()
        return d.getInt(key(year, account), 0).takeIf { it > 0 }
    }
    fun set(n: Int?, year: Int) {
        val k = n?.coerceIn(range)
        if (AppConfig.demo) demoGoals[year] = k ?: 0
        // Taken off on purpose: Home doesn't ask again this year.
        else if (k != null) d.edit().putInt(key(year, account), k).apply() else d.edit().remove(key(year, account)).putBoolean(noKey(year), true).apply()
        changes += 1
    }
    fun dismissed(year: Int): Boolean { changes; return d.getBoolean(noKey(year), false) }
    fun dismiss(year: Int) { d.edit().putBoolean(noKey(year), true).apply(); changes += 1 }
    /** The account was deleted: its goals go too. */
    fun forget(account: String) { val e = d.edit(); d.all.keys.filter { it.startsWith("yeargoal.$account.") || it.startsWith("yeargoal.no.$account.") }.forEach { e.remove(it) }; e.apply() }

    /** The places that count for a year's goal, oldest first. */
    fun spots(year: Int): List<Visit> = YearGoal.spots(Store.firstVisits, year)
    /** "40 in 2027": places to try in a year, not in a city. */
    fun name(goal: Int, year: Int): String = L("goal.year", goal, "$year")
    /** What's next, in a line: when it starts, how many to go, or that it's done. */
    fun next(count: Int, goal: Int, year: Int): String = when {
        year > current() -> L("Starts 1 January")
        count == 0 -> L("The next new place you log is number one")
        count < goal -> L("%lld to go", goal - count)
        count == goal -> L("You did it")
        else -> L("%lld past your goal", count - goal)
    }
}

/** How far along, as a filling bar. */
@Composable
private fun GoalBar(count: Int, goal: Int, height: Dp = 8.dp) = BoxWithConstraints(Modifier.fillMaxWidth().height(height).background(Ember.wash, Capsule)) {
    val w by animateFloatAsState(if (count > 0) maxOf(height.value, maxWidth.value * minOf(1f, count / maxOf(goal, 1).toFloat())) else 0f, Weight.settle(), label = "goal")
    if (count > 0) Box(Modifier.width(w.dp).fillMaxHeight().background(Ember.yes, Capsule))
}

// MARK: Home: one compact card

/** The goal and how far along you are, or the question. Never in someone's first session: they've only just got here. */
@Composable
fun YearGoalCard(modifier: Modifier = Modifier, hadChili: Boolean = Store.visits.isNotEmpty(), onOpen: (Int) -> Unit) {
    val year = YearGoals.showing ?: return; val goal = YearGoals.goal(year)
    if (goal != null) {
        val count = YearGoals.spots(year).size
        Column(modifier.pressable { onOpen(year) }.plate(corner(Corner.card)).fillMaxWidth().padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Row(Modifier.weight(1f), Arrangement.spacedBy(12.dp)) {
                    Text(L("%lld of %lld", count, goal), Modifier.alignByBaseline(), style = TypoStep.Section.style.copy(fontFeatureSettings = "tnum"), color = Ember.ink)
                    Text(L("new spots in %@", "$year"), Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2)
                }
                EmberChevron()
            }
            GoalBar(count, goal); Text(YearGoals.next(count, goal, year), style = Typo.subheadline, color = Ember.ink2)
        }
    } else if ((hadChili || AppConfig.demo) && !YearGoals.dismissed(year)) {
        var picking by remember { mutableStateOf(false) }; val found = YearGoals.spots(year - 1).size
        // A question, never a number of ours: the one you pick is the whole point of it.
        Column(modifier.plate(corner(Corner.card)).fillMaxWidth().padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(L("How many new spots in %@?", "$year"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
                    if (found >= 5) Text(L("You found %lld in %@.", found, "${year - 1}"), style = Typo.subheadline, color = Ember.ink2)
                }
                val no = L("Not this year")
                Box(Modifier.offset(12.dp, (-12).dp).size(44.dp).clickable(null, null, onClickLabel = no) { YearGoals.dismiss(year) }.semantics { contentDescription = no }, Alignment.Center) { Icon(sf("xmark"), null, Modifier.size(15.dp), tint = Ember.ink3) }
            }
            EmberButton(L("Pick a number")) { picking = true }
        }
        Sheet(picking, { picking = false }, Detent.Snug) { YearGoalSheet(year) }
    }
}

// MARK: The goal page

@Composable
fun YearGoalView(year: Int) {
    val visits = Store.visits; val spots = remember(visits, year) { YearGoals.spots(year) }; val goal = YearGoals.goal(year); val pages = LocalPages.current
    var changing by remember { mutableStateOf(false) }; var sharing by remember { mutableStateOf(false) }; var next by remember { mutableStateOf<Int?>(null) }
    val large = LocalDensity.current.fontScale >= 1.6f
    ListPage("", top = 12.dp, bottom = 32.dp, bar = { PageBar(goal?.let { YearGoals.name(it, year) } ?: L("New spots in %@", "$year"), trailing = { if (goal != null) TextLink(L("Change"), chevron = false) { changing = true } }) },
        foot = if (goal == null) null else ({ Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) { EmberButton(L("Share it"), icon = "square.and.arrow.up") { sharing = true } } })) {
        item {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                if (goal != null) {
                    FitText(L("%lld of %lld", spots.size, goal), TypoStep.Hero.style.copy(fontFeatureSettings = "tnum"), Modifier.semantics { heading() }, Ember.ember, minScale = 0.5f)
                    GoalBar(spots.size, goal, 10.dp); Text(YearGoals.next(spots.size, goal, year), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                } else {
                    Text(L("How many new spots in %@?", "$year"), Modifier.padding(top = 24.dp).semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
                    EmberButton(L("Pick a number")) { changing = true }
                }
                Text(L("A place counts once, the first time you ever go."), style = Typo.subheadline, color = Ember.ink2)
            }
        }
        if (spots.isNotEmpty()) {
            item { TitleLine(L("So far"), "${spots.size}", Modifier.padding(top = 24.dp, bottom = 4.dp)) }
            spots.withIndex().chunked(if (large) 2 else 3).forEach { row -> item(row[0].value.id) {
                Row(Modifier.padding(top = 12.dp), Arrangement.spacedBy(12.dp)) {
                    row.forEach { (i, v) -> GoalTile(i + 1, v, Modifier.weight(1f)) { pages.push(Route.Place(v.place)) } }
                    repeat((if (large) 2 else 3) - row.size) { Spacer(Modifier.weight(1f)) }
                }
            } }
        }
        // The last week of December: next year's is open too.
        val ahead = YearGoals.open()
        if (ahead != null && ahead > year) item { Box(Modifier.padding(top = 24.dp).rowPress { next = ahead }) { EmberRowLabel("calendar", YearGoals.goal(ahead)?.let { YearGoals.name(it, ahead) } ?: L("New spots in %@", "$ahead"), L("Starts 1 January")) } }
    }
    Sheet(changing, { changing = false }, Detent.Snug) { YearGoalSheet(year) }
    SheetFor(next, { next = null }, Detent.Snug) { YearGoalSheet(it) }
    // The story card and the share sheet. Your invite link goes with it when you're signed in.
    Sheet(sharing, { sharing = false }) {
        val n = YearGoals.goal(year) ?: 12
        StoryShareSheet(Session.user?.inviteUrl ?: ShareLinks.appStore(ShareLinks.Source.Invite), L("%lld new restaurants, cafés and bars in %@. Who's in?", n, "$year"), YearGoals.name(n, year), goalYear = year)
    }
}
@Composable
private fun GoalTile(n: Int, v: Visit, modifier: Modifier, open: () -> Unit) {
    val said = L("Number %lld, %@", n, v.place.name)
    Box(modifier.pressable { open() }.height(140.dp).clip(corner(Corner.tile)).clearAndSetSemantics { contentDescription = said; role = Role.Button }) {
        VisitPhoto(v, Modifier.fillMaxSize(), 0f); Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.25f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.72f))))
        Column(Modifier.align(Alignment.BottomStart).padding(12.dp)) {
            Text("$n", style = TypoStep.Group.style.copy(fontFeatureSettings = "tnum"), color = Color.White)
            Text(v.place.name, style = scaled(15f, FontWeight.SemiBold, 1.4f), color = Color.White, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        }
    }
}

// MARK: Pick a number

@Composable
fun YearGoalSheet(year: Int) {
    val close = LocalDismiss.current; val found = remember { YearGoals.spots(year - 1).size }; val feel = rememberFeel(); val focus = remember { FocusRequester() }; val manager = LocalFocusManager.current
    var typed by remember { mutableStateOf("${YearGoals.goal(year) ?: YearGoals.start(found)}") }
    // The number that was there when you tapped it, back if you type nothing.
    var was by remember { mutableStateOf("") }; val picked = typed.toIntOrNull()?.takeIf { it in YearGoals.range }
    var first by remember { mutableStateOf(true) }; LaunchedEffect(picked) { if (first) first = false else feel(Feel.Selection) }
    val paces = listOf(12 to L("One a month"), 24 to L("Two a month"), 36 to L("Three a month"), 52 to L("One a week"), 104 to L("Two a week"))
    // The same again, then the next two up from it.
    val options = if (found < 5) listOf(paces[0], paces[1], paces[3]) else listOf(minOf(found, YearGoals.range.last) to L("Same again")) + paces.filter { it.first > found }.take(2)
    val pace = when {
        picked == null -> L("Anything from 1 to 366.")
        found >= 5 && picked == found -> L("As many as you found in %@.", "${year - 1}")
        picked < 12 -> L("Less than one a month.")
        picked >= 330 -> L("Nearly one a day.")
        picked < 52 -> L("About %lld a month.", (picked / 12.0).swRounded().toInt())
        else -> L("About %lld a week.", (picked / 52.0).swRounded().toInt())
    }
    SheetBar(L("New spots in %@", "$year"))
    SnugColumn(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 16.dp)) {
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            val now = (typed.ifEmpty { was }).toIntOrNull() ?: 0; val label = L("Your number")
            Nudge("minus", L("One fewer"), now - 1 in YearGoals.range) { manager.clearFocus(); val n = ((typed.ifEmpty { was }).toIntOrNull() ?: 0) - 1; if (n in YearGoals.range) typed = "$n" }
            BasicTextField(typed, { t -> typed = t.figures.filter { it.isDigit() }.take(3) },
                // Tapping it starts afresh: the cursor lands between two digits otherwise, and 12 became 512.
                Modifier.weight(1f).focusRequester(focus).onFocusChanged { f -> if (f.isFocused) { was = typed; typed = "" } else if (typed.isEmpty() && was.isNotEmpty()) typed = was }.semantics { contentDescription = label },
                textStyle = TypoStep.Poster.style.copy(color = Ember.ember, textAlign = TextAlign.Center, fontFeatureSettings = "tnum"), singleLine = true, cursorBrush = SolidColor(Ember.ember), keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                decorationBox = { inner -> Box(contentAlignment = Alignment.Center) { if (typed.isEmpty()) Text(was, style = TypoStep.Poster.style.copy(textAlign = TextAlign.Center), color = Ember.ink3); inner() } })
            Nudge("plus", L("One more"), now + 1 in YearGoals.range) { manager.clearFocus(); val n = ((typed.ifEmpty { was }).toIntOrNull() ?: 0) + 1; if (n in YearGoals.range) typed = "$n" }
        }
        Text(pace, Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 20.dp), style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center)
        options.forEachIndexed { i, (n, title) ->
            Row(Modifier.fillMaxWidth().rowPress { manager.clearFocus(); typed = "$n" }.heightIn(min = 56.dp).semantics { selected = picked == n }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Text(title, style = Typo.body, color = Ember.ink); Text("$n", Modifier.weight(1f), style = Typo.subheadline.copy(fontFeatureSettings = "tnum"), color = Ember.ink2)
                if (picked == n) Icon(sf("checkmark"), null, Modifier.size(20.dp), tint = Ember.ember)
            }
            if (i < options.size - 1) Hairline()
        }
        if (YearGoals.goal(year) != null) Box(Modifier.fillMaxWidth().padding(top = 20.dp), Alignment.Center) { TextLink(L("Take the goal off"), chevron = false) { YearGoals.set(null, year); close() } }
        Box(Modifier.padding(top = 24.dp, bottom = 12.dp)) { EmberButton(picked?.let { L("Go for %lld", it) } ?: L("Pick a number"), enabled = picked != null) { picked?.let { YearGoals.set(it, year) }; close() } }
    }
}
/** One more or one fewer, and on while it's held. */
@Composable
private fun Nudge(icon: String, label: String, enabled: Boolean, step: () -> Unit) {
    val go by rememberUpdatedState(step); val on by rememberUpdatedState(enabled); val scope = rememberCoroutineScope(); val feel = rememberFeel()
    Box(Modifier.size(52.dp).quiet(CircleShape).alpha(if (enabled) 1f else 0.4f).semantics { contentDescription = label; role = Role.Button; onClick { if (on) go(); true } }
        .pointerInput(Unit) { detectTapGestures(onPress = {
            if (!on) return@detectTapGestures
            feel(Feel.Light); go(); val held = scope.launch { delay(500); while (true) { if (on) go(); delay(90) } }
            tryAwaitRelease(); held.cancel()
        }) }, Alignment.Center) { Icon(sf(icon), null, Modifier.size(22.dp), tint = Ember.ink) }
}

// MARK: After logging a new spot

/** "Spot 9 of 27" on the Logged screen. On the goal itself, a card, then "Go for 52?". `go`: the rest of the screen has landed. */
@Composable
fun YearGoalMoment(visit: Visit, go: Boolean, color: Color = Ember.cream) {
    // Worked out once, so taking a bigger goal doesn't change what this visit did.
    val h = remember(visit.id) { val y = YearGoals.current(); YearGoals.goal(y)?.let { g -> YearGoals.spots(y).takeIf { s -> s.any { it.id == visit.id } }?.let { Triple(it.size, g, y) } } } ?: return
    val (count, goal, year) = h; var bigger by remember { mutableStateOf<Int?>(null) }; val feel = rememberFeel()
    LaunchedEffect(go) { if (go && count == goal) { delay(500); feel(Feel.Success) } }
    if (count != goal) { Text(if (count < goal) L("Spot %lld of %lld", count, goal) else L("Spot %lld, past your goal of %lld", count, goal), style = Typo.subheadline, color = color.copy(alpha = 0.9f)); return }
    val next = when { goal < 52 -> 52; goal < 100 -> 100; goal < 200 -> 200; goal < 366 -> 366; else -> null }
    Column(Modifier.fillMaxWidth().background(Ember.yes, corner(Corner.card)).padding(20.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Text(YearGoals.name(goal, year), style = TypoStep.Title.style, color = Ember.cream, textAlign = TextAlign.Center)
        Text(L("You reached your goal of %lld new places this year.", goal), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.cream.copy(alpha = 0.85f), textAlign = TextAlign.Center)
        val b = bigger
        if (b != null) Box(Modifier.heightIn(min = 44.dp), Alignment.Center) { Text(L("Your goal is %lld places", b), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.cream) }
        else if (next != null) CreamButton(L("Go for %lld?", next)) { YearGoals.set(next, year); bigger = next }
    }
}
