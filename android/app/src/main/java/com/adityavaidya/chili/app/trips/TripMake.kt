package com.adityavaidya.chili.app.trips

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.onboarding.SignInButtons
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.HereCity
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.DateRow
import com.adityavaidya.chili.kit.Detent
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.Flow
import com.adityavaidya.chili.kit.GlassButton
import com.adityavaidya.chili.core.Switches
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.Sheet
import com.adityavaidya.chili.kit.SnugColumn
import com.adityavaidya.chili.kit.Spinner
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.bottomGround
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId

/** Room the tab bar takes at the foot of a page: the phone's own bar and the glass one over it. */
internal val underTabs @Composable get() = Theme.clearTabBar.dp

/** Making a trip: one thing asked at a time, then the build, then the days (TripMakeView in TripViews.swift). */
@Composable
fun TripMakeView(order: TripOrder) {
    val scope = rememberCoroutineScope(); val map = remember { AppleMapControl() }; val maker = remember { TripMaker(scope, map) }
    val pages = LocalPages.current
    var offering by remember { mutableStateOf(false) }; var picking by remember { mutableStateOf(false) }
    var picked by remember { mutableStateOf<Set<TripDay>>(emptySet()) }; var asking by remember { mutableStateOf(false) }
    var calendarAsk by remember { mutableStateOf<com.adityavaidya.chili.app.pro.ProAsk?>(null) }
    val step = maker.step
    // As it was when the page opened: an answer that comes in later never takes a trip away half made.
    val on = remember { Switches.trips }
    LaunchedEffect(Unit) { if (on && step == TripMaker.Step.Reading && !maker.started) maker.start(order) }
    // Back stops it. Another tab doesn't: it's still being built when they return.
    DisposableEffect(Unit) { onDispose { if (TripDesk.order?.id != order.id && maker.trip == null) maker.stop() } }
    LaunchedEffect(Pro.active) { if (Pro.active) maker.carryOn() }
    val who = Session.user?.id
    LaunchedEffect(who) { if (who != null) maker.signedIn() }
    LaunchedEffect(step) { asking = step == TripMaker.Step.Calendar; if (step is TripMaker.Step.Nights) picked = step.days.toSet() }
    suspend fun pick(c: HereCity) {
        val t = TripCity(c.name, c.country.uppercase(), c.lat, c.lng)
        if (maker.step is TripMaker.Step.Nights) maker.answer(picked.sorted(), t) else maker.place(t)
    }
    val mapping = on && !maker.needsAccount && (step == TripMaker.Step.Building || step == TripMaker.Step.Done || (step == TripMaker.Step.Reading && maker.early))
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        // The map is there from the first question: Apple's places are asked for through it, and it's drawn by the time it's shown.
        TripBuildView(maker, map)
        AnimatedVisibility(!mapping, Modifier.fillMaxSize(), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            Column(Modifier.fillMaxSize().background(Theme.ground)) {
                PageBar("")
                Box(Modifier.weight(1f)) {
                    if (!on) Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = underTabs)) {
                        Ask(L("Planning trips is off for now."), L("We're fixing something. Trips you've already made are still here.")) { }
                    } else Crossfade(if (maker.needsAccount) null else step, animationSpec = Weight.fade(), label = "step") { s ->
                        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = underTabs + if (s == TripMaker.Step.Ready) 80.dp else 0.dp)) {
                            if (s == null) Ask(L("Sign in first."), L("Picks come from your friends and everyone on Chili.")) { SignInButtons() }
                            else Question(s, maker, map, picked, { picked = it }, { picking = true }, { offering = true }, { pages.pop() }, { calendarAsk = com.adityavaidya.chili.app.pro.ProAsk.calendar(trip = true, other = L("I'll pick the dates")) })
                        }
                    }
                    // Always in reach, however much there is above it.
                    if (on && step == TripMaker.Step.Ready && !maker.needsAccount) Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = underTabs)) {
                        EmberButton(L("Build my trip")) { maker.build() }
                    }
                }
            }
        }
    }
    com.adityavaidya.chili.kit.FullCover(offering, { offering = false }) { TripParts.pro { offering = false } }
    com.adityavaidya.chili.app.pro.ProAsking(calendarAsk, { calendarAsk = null }) { scope.launch { maker.unlocked() } }
    Sheet(picking, { picking = false }) { CityPicker(map, L("Where to?")) { pick(it) } }
    Sheet(asking, { asking = false; if (maker.step == TripMaker.Step.Calendar) scope.launch { maker.useCalendar(false) } }, Detent.Snug) {
        TripCalendarSheet(maker.saidWhen) { yes -> asking = false; scope.launch { maker.useCalendar(yes) } }
    }
}

/** No city found in what they wrote: their own words, ready to put right, and a list to choose from. */
@Composable
private fun TripPlaceQuestion(said: String, go: (String) -> Unit, pick: () -> Unit) {
    var sentence by remember { mutableStateOf(said) }; val focus = remember { androidx.compose.ui.focus.FocusRequester() }; val manager = androidx.compose.ui.platform.LocalFocusManager.current
    fun plan() { val s = sentence.trim(); if (s.isEmpty()) focus.requestFocus() else { manager.clearFocus(); go(s) } }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(24.dp)) {
        TripHead(L("Which city?"), L("Chili couldn't tell from what you wrote. Change it here, or pick the city."))
        TripField(L("I'm going to Italy next week. Make me a food trip."), sentence, { sentence = it }, focus) { plan() }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { EmberButton(L("Plan my trip")) { plan() }; GlassButton(L("Pick a city"), wide = true) { pick() } }
    }
}

@Composable
private fun Ask(title: String, line: String? = null, content: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(24.dp)) { TripHead(title, line); content() }

@Composable
private fun Question(step: TripMaker.Step, maker: TripMaker, map: AppleMapControl, picked: Set<TripDay>, pick: (Set<TripDay>) -> Unit, choose: () -> Unit, offer: () -> Unit, back: () -> Unit, calendar: () -> Unit) {
    val scope = rememberCoroutineScope(); val context = LocalContext.current
    when (step) {
        TripMaker.Step.Reading, TripMaker.Step.Calendar, TripMaker.Step.Building, TripMaker.Step.Done -> LateSpinner()
        TripMaker.Step.Pro -> {
            val mine = TripWords.country(TripRules.mine ?: ""); val there = TripWords.country(maker.country ?: ""); val again = TripRules.mine == maker.country
            Ask(if (again) L("You've already changed this trip") else L("Your free trip is %@.", mine),
                if (again) L("Your plan stays as it is. With Chili Pro, change it as often as you like.") else L("It stays yours. %@ comes with Chili Pro.", there)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    EmberButton(if (again) L("Change it with Pro") else L("See Chili Pro")) { offer() }
                    Middle { TextLink(L("Not now"), chevron = false) { back() } }
                }
            }
        }
        TripMaker.Step.Place -> TripPlaceQuestion(maker.said?.sentence ?: "", { maker.again(it) }) { choose() }
        TripMaker.Step.Which -> Ask(L("Which trip?"), L("Your calendar has more than one.")) {
            Rows(maker.choices.map { t -> Choice(Facts.andList(t.cities.map { it.shown }), TripWords.span(t.first, t.last)) { scope.launch { maker.choose(t) } } } +
                Choice(L("Another one"), L("I'll pick the dates")) { scope.launch { maker.choose(null) } })
        }
        TripMaker.Step.Yours -> maker.found?.rides?.firstOrNull { it.maybeNotYours }?.let { r ->
            Ask(L("Is this your flight?"), L("%@, %@", r.to.shown, TripDay.of(r.leaves, r.from?.zone ?: ZoneId.systemDefault()).full)) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    EmberButton(L("Yes, it's mine")) { scope.launch { maker.mine(true) } }
                    GlassButton(L("No, someone else's"), height = 52.dp, wide = true) { scope.launch { maker.mine(false) } }
                }
            }
        }
        TripMaker.Step.Dates -> {
            val f = maker.found?.takeIf { maker.fromCalendar }
            Ask(if (f != null) L("When do you leave?") else L("When are you there?"), f?.let { L("Your calendar has the way there, on %@, and nothing after.", it.first.full) }) {
                Column {
                    if (f == null) { DateRow(L("First day"), maker.first, from = LocalDate.now()) { maker.first = it; if (maker.last < it) maker.last = it }; Hairline() }
                    DateRow(L("Last day"), maxOf(maker.last, maker.first), from = maker.first) { maker.last = it }
                }
                EmberButton(L("Continue")) { scope.launch { maker.setDates() } }
                if (maker.locked) Row(Modifier.rowPress { calendar() }.heightIn(min = 44.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Text(L("Your calendar could fill this in."), Modifier.weight(1f, fill = false), style = Typo.secondary, color = Ember.ink2); com.adityavaidya.chili.app.money.ProPill()
                }
                if (maker.refused) Box(Modifier.rowPress { openSettings(context) }.heightIn(min = 44.dp), Alignment.CenterStart) { Text(L("Your calendar could fill this in. Allow it in Settings."), style = Typo.secondary, color = Ember.ink2) }
            }
        }
        is TripMaker.Step.Nights -> {
            val days = step.days
            Ask(where(days), if (maker.fromCalendar) L("Your calendar doesn't say.") else null) {
                // Not all in one place: leave some out, and they're asked about next.
                if (days.size > 1) Flow { for (d in days) Chip(d.chip, selected = d in picked) { if (d in picked) { if (picked.size > 1) pick(picked - d) } else pick(picked + d) } }
                Rows(maker.offers.map { c -> Choice(c.shown, null) { scope.launch { maker.answer(days.filter { it in picked }, c) } } } + Choice(L("Somewhere else"), null) { choose() })
            }
        }
        TripMaker.Step.Ready -> Ask(if (maker.fromCalendar) L("Here's your trip.") else L("Is this right?"), if (maker.fromCalendar) L("From the calendar on your phone.") else null) { TripReady(maker, map) }
    }
}
@Composable
private fun Middle(content: @Composable () -> Unit) = Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { content() }
private class Choice(val title: String, val line: String?, val go: () -> Unit)
@Composable
private fun Rows(all: List<Choice>) = Column {
    for (x in all) Column(Modifier.rowPress { x.go() }) {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) { TwoLines(x.title, x.line, Modifier.weight(1f).padding(end = 8.dp)); EmberChevron() }
        Hairline()
    }
}
private fun where(d: List<TripDay>): String =
    if (d.size > 3) L("Where are you from %@ to %@?", d.first().short, d.last().short) else L("Where are you on %@?", Facts.andList(d.map { it.weekdayName }))

/** Only when it's taking a while. Most sentences are read at once, and then it would only flash. */
@Composable
private fun LateSpinner() {
    var late by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(800); late = true }
    Box(Modifier.fillMaxWidth().height(320.dp), Alignment.Center) { AnimatedVisibility(late, enter = fadeIn(Weight.fade())) { Spinner() } }
}

/** The one time the calendar is asked for: while planning, never in setup. `dated`: they've said when already. */
@Composable
private fun ColumnScope.TripCalendarSheet(dated: Boolean, done: (Boolean) -> Unit) = SnugColumn(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp)) {
    TripHead(if (dated) L("Anything booked already?") else L("Look for bookings in your calendar"), L("Chili looks for flights, hotels and tables you've already booked. Your calendar stays on your phone."))
    Spacer(Modifier.height(24.dp))
    EmberButton(L("Use my calendar")) { done(true) }
    Spacer(Modifier.height(8.dp))
    Middle { TextLink(if (dated) L("Not now") else L("I'll pick the dates"), chevron = false) { done(false) } }
}

// MARK: - The build, and the days in its place

@Composable
private fun TripBuildView(maker: TripMaker, map: AppleMapControl) {
    val scene = maker.scene; val done = maker.trip?.takeIf { maker.step == TripMaker.Step.Done }; val d = LocalDensity.current
    var foot by remember { mutableStateOf(220.dp) }; var away by remember { mutableStateOf(false) }; val slide = with(d) { 32.dp.roundToPx() }
    LaunchedEffect(done == null) { away = false; if (done != null) { delay(600); away = true } }
    Box(Modifier.fillMaxSize()) {
        if (!away) {
            TripBuildMap(scene, foot, top = with(d) { WindowInsets.statusBars.getTop(d).toDp() } + 52.dp, control = map)
            Box(Modifier.align(Alignment.BottomCenter)) { Panel(maker) { foot = with(d) { it.toDp() } } }
            PageBar("", ground = false)
        }
        AnimatedVisibility(done != null, Modifier.fillMaxSize(), enter = fadeIn(tween(if (scene.still) 200 else 450)) + if (scene.still) fadeIn() else slideInVertically(tween(450)) { slide }, exit = fadeOut(Weight.fade())) {
            maker.trip?.let { TripDaysView(it) }
        }
    }
}

/** What it's doing, always in words, how far it is, and a way out. */
@Composable
private fun Panel(maker: TripMaker, tall: (Int) -> Unit) {
    val scene = maker.scene; val still = LocalReduceMotion.current; val problem = maker.problem; val ground = Theme.ground
    // Changes with every part of the work, not with every place.
    val stage = listOf(scene.at?.key ?: "", scene.leg?.to?.key ?: "", if (scene.routed) "r" else "", problem ?: "", if (scene.kept > 0) "k" else if (scene.count > 0) "c" else "").joinToString("/")
    val bar = remember { Animatable(0.02f) }; var slow by remember { mutableStateOf(false) }
    LaunchedEffect(scene.began) { bar.snapTo(0.02f) }
    // Quickly to where it is, then slowly on towards the next part: it never stands still.
    LaunchedEffect(stage, scene.began) {
        slow = false
        if (problem != null || scene.began == null) return@LaunchedEffect
        launch { delay(6600); slow = true }
        val (a, b) = reach(scene)
        if (still) bar.snapTo(a) else {
            bar.animateTo(maxOf(bar.value, a), Weight.swiftSpring(0.6f, 1f))
            bar.animateTo(maxOf(bar.value, b), tween(14_000, easing = Weight.EaseOutSwift))
        }
    }
    val ink = Ember.ink.copy(alpha = 0.12f); val ember = Ember.ember
    Column(
        Modifier.fillMaxWidth().onSizeChanged { tall(it.height) }
            // Full by the first words: a city's name on the map never runs into them.
            .background(Brush.verticalGradient(0f to ground.copy(alpha = 0f), 0.14f to ground.copy(alpha = 0.94f), 0.25f to ground))
            .padding(horizontal = Theme.margin.dp).padding(top = 48.dp, bottom = underTabs - if (problem == null) 24.dp else 8.dp),
        Arrangement.spacedBy(16.dp),
    ) {
        BuildWords(maker, slow)
        if (problem == null) {
            Box(Modifier.fillMaxWidth().height(4.dp).drawBehind {
                val r = CornerRadius(size.height / 2)
                drawRoundRect(ink, cornerRadius = r); drawRoundRect(ember, size = Size(maxOf(size.height, size.width * bar.value), size.height), cornerRadius = r)
            })
            if (maker.step == TripMaker.Step.Building) Middle { TextLink(L("Cancel"), chevron = false) { maker.cancel() } }
        }
        // Its licence asks for this wherever an outline shows. Its line is kept while the trip has one, so the words never jump.
        if (scene.shapes.isNotEmpty()) Text(L("City outline © OpenStreetMap contributors"), Modifier.alpha(if (scene.outline == null) 0f else 1f), style = scaled(11f, cap = 1.35f), color = Ember.ink2)
    }
}
/** Where the bar is at this part, and how far it may creep before the next. */
private fun reach(s: TripSceneModel): Pair<Float, Float> {
    if (s.routed) return 0.95f to 1f
    val i = s.cities.indexOf(s.leg?.to ?: s.at); if (i < 0) return 0.02f to 0.12f
    val one = 0.8f / maxOf(1, s.cities.size); val from = 0.12f + one * i
    return if (s.kept > 0) from + one * 0.8f to from + one else if (s.count > 0) from + one * 0.2f to from + one * 0.75f else from to from + one * 0.2f
}
@Composable
private fun BuildWords(maker: TripMaker, slow: Boolean) {
    val s = maker.scene; val p = maker.problem; val all = Facts.andList(s.cities.map { it.shown })
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        if (p != null) {
            Text(if (maker.sparse) all else L("That didn't finish."), style = TypoStep.Title.style, color = Ember.ink)
            Text(p, style = Typo.body, color = Ember.ink2)
            EmberButton(if (maker.sparse) L("Change it") else L("Try again"), Modifier.padding(top = 12.dp)) { if (maker.sparse) { maker.cancel(); maker.change() } else maker.build() }
            return@Column
        }
        Text(L("Building your trip"), style = Typo.secondary, color = Ember.ink2)
        val at = s.at; val leg = s.leg
        val (title, line) = when {
            s.routed -> all to L("Putting your days in order.")
            leg != null -> leg.to.shown to L("Finding places in the next city.")
            at != null -> at.shown to if (s.kept > 0) L("Chose %lld of %lld places.", s.kept, s.count) else if (slow) L("Still looking. This can take a minute.") else if (s.count > 1) L("%lld recommended places.", s.count) else L("Looking for good places here.")
            else -> (if (s.country.isEmpty()) " " else TripWords.country(s.country)) to if (s.cities.size > 1) L("Finding your cities.") else L("Looking for good places here.")
        }
        Text(title, style = TypoStep.Title.style, color = Ember.ink)
        Text(line, style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink2)
    }
}
