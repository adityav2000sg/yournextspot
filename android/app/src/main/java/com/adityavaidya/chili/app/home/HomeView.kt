package com.adityavaidya.chili.app.home

import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.graphics.graphicsLayer
import com.adityavaidya.chili.core.AppleSearch
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.search.SearchAddCover
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.ListProgress
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.EmberRowLabel
import com.adityavaidya.chili.kit.QuietButton
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.FullName
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LinkLabel
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.RoundAction
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.TidyStack
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.ExperienceIcon
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.art.hasStreet
import com.adityavaidya.chili.kit.art.ownPhotoFile
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.emberSurface
import com.adityavaidya.chili.kit.gapAbove
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.Box as MapBox
import com.adityavaidya.chili.kit.map.Clear
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapPoints
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.map.PinBunch
import com.adityavaidya.chili.kit.map.PinFrame
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * What Home opens that other parts of the app build: search, Profile, Log it, Explore, Surprise, Showdown, the waiting
 * list. Each is filled by whoever ports that screen; until then the button does nothing.
 */
object HomeDoors {
    var search: (Experience?) -> Unit = {}
    var profile: () -> Unit = {}
    var logNearest: () -> Unit = { com.adityavaidya.chili.app.log.LogDoors.open(com.adityavaidya.chili.app.log.QuickLogStart()) }
    var recommend: () -> Unit = {}
    var surprise: () -> Unit = {}
    var showdown: () -> Unit = {}
    var import: () -> Unit = {}
    var newList: () -> Unit = {}
    /** Waiting on you (OnYourPlate), from the friends side. */
    var onYourPlate: @Composable (Modifier) -> Unit = {}
}

private val SECTION = Theme.section.dp

/** Home (HomeView.swift): the map with search and filters on glass, four round actions, then each section its own shape. */
@Composable
fun HomeView() {
    val pages = LocalPages.current
    val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val empty = Store.visits.isEmpty() && Store.wantToGo.isEmpty()
    val scroll = rememberScrollState()
    // The third friend unlocks two card colours for good; they're tried on from Friends.
    LaunchedEffect(Store.friends.size) { com.adityavaidya.chili.core.InviteReward.note() }
    val heroPx = with(LocalDensity.current) { (HomeHero.height().dp - top - 60.dp).toPx() }
    val scrolled by remember { derivedStateOf { scroll.value > heroPx } }
    var searching by remember { mutableStateOf(false) }
    var searchFilter by remember { mutableStateOf<Experience?>(null) }
    var profile by remember { mutableStateOf(false) }
    SideEffect { HomeDoors.search = { f -> searchFilter = f; searching = true }; HomeDoors.profile = { profile = true } }
    com.adityavaidya.chili.kit.Sheet(profile, { profile = false }) { com.adityavaidya.chili.kit.nav.Slots.profile?.invoke() }
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        // A tidy stack, or the cards' own gaps (gapAbove) count for nothing.
        TidyStack(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = 32.dp + 90.dp), spacing = 0.dp) {
            if (empty) {
                HomeTopBar(L("Your spots"), LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.forLanguageTag(L10n.language))),
                    Modifier.padding(horizontal = Theme.margin.dp).padding(top = top + 8.dp))
                // A newer Chili in the store.
                AppNewsCards(Modifier.padding(horizontal = Theme.margin.dp))
                HomeDoors.onYourPlate(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                HomeEmpty(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(16.dp))
                FirstPicksLookup()
                FirstPicksShelf(Modifier.gapAbove(32.dp))
                NextUpCard(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp), listsAsked = true)
                ListsShelf()
            } else {
                HomeHero(top)
                // A newer Chili in the store.
                AppNewsCards(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                // Somewhere none of your spots are: say so, rather than quietly showing another city.
                AwayCard(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                HomeActions(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 24.dp))
                com.adityavaidya.chili.app.pro.ProBanner(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                // "27 in 2027": how the year's new places are going.
                if (!Store.justStarted) com.adityavaidya.chili.app.year.YearGoalCard(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp)) { y -> pages.push(Route.YearGoal(y)) }
                // Spots near you that friends have logged and you haven't: one tap on a verdict.
                BeenThereCard(Modifier.padding(top = SECTION))
                // One thing at a time after the first open; once those are answered or waved away, a new account's first three.
                NextOrFirstThree(Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                // Where you've been lately, as photos, then every visit as a strip of days.
                if (Store.visits.isNotEmpty()) {
                    val pages = LocalPages.current
                    Column(Modifier.padding(top = SECTION), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        Box(Modifier.padding(horizontal = Theme.margin.dp).fillMaxWidth().rowPress { pages.push(Route.Visits) }) {
                            if (Store.justStarted) EmberTitle(L("Your spots")) else {
                                val here = Store.cityVisits
                                EmberTitle(if (here.isEmpty() || here.size == Store.visits.size) L("Lately") else L("Lately in %@", L10n.city(Store.city.name)),
                                    count = L("%lld visits", (if (here.isEmpty()) Store.visits else here).size))
                            }
                        }
                        LatelyCarousel()
                        if (!Store.justStarted) VisitStrip(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 16.dp))
                    }
                }
                // What logging gets you, while there's little of it on Passport yet (Boss, 2 Jan 2027).
                if (Store.spotCount in 1 until 5) PassportSoonRow(Store.spotCount, Modifier.padding(horizontal = Theme.margin.dp).gapAbove(24.dp))
                // Just starting, with nobody here yet: three vouched places near you.
                if (Store.justStarted && Store.friends.isEmpty()) {
                    FirstPicksShelf(Modifier.padding(top = SECTION))
                    com.adityavaidya.chili.app.past.CriticsRow(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 24.dp))
                }
                // Waiting on you: bookings to log, spots to rate, a trip, a friend match.
                HomeDoors.onYourPlate(Modifier.padding(horizontal = Theme.margin.dp).padding(top = SECTION))
                if (Store.visits.isNotEmpty() && !Store.justStarted) BestOfCard(Modifier.padding(top = SECTION))
                if (!Store.justStarted || Store.lists.isNotEmpty() || Store.wantToGo.isNotEmpty()) ListsShelf()
                // What people on Chili have logged most here in the last two weeks (hides itself when there's nothing).
                HotRightNowShelf(Modifier.padding(top = SECTION))
                // What the city's food press is writing about (hides itself when we have nothing for this city).
                TalkedAboutShelf(Modifier.padding(top = SECTION))
            }
        }
        // Once the map has scrolled away, the clock gets a backdrop so nothing reads under it.
        val back by animateFloatAsState(if (scrolled || empty) 1f else 0f, label = "clock")
        Box(Modifier.fillMaxWidth().height(top).background(Theme.ground.copy(alpha = back)))
    }
    SearchAddCover(searching, { searching = false; searchFilter = null }, startFilter = searchFilter)
}

@Composable
private fun HomeTopBar(title: String, subtitle: String, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(subtitle, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
            Text(title, style = TypoStep.Large.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
        }
        Box(Modifier.size(44.dp).glass(CircleShape, dark = false).pressable { HomeDoors.search(null) }, contentAlignment = Alignment.Center) {
            Icon(sf("magnifyingglass"), L("Search and add"), tint = Ember.ink, modifier = Modifier.size(18.dp))
        }
        Spacer(Modifier.width(12.dp))
        ProfileCircle()
    }
}

// MARK: - The map

object HomeHero {
    /** Shorter on a small phone, so Log it and its neighbours clear the tab bar. */
    @Composable fun height(): Float {
        val h = LocalConfiguration.current.screenHeightDp.toFloat()
        return min(560f, max(360f, h - 300f)) + if (short()) 24f else nameLine()
    }
    @Composable fun short() = LocalConfiguration.current.screenHeightDp < 700
    @Composable fun gap() = if (short()) 8f else 12f
    const val NAME_HEIGHT = 28f
    const val FOOT = 6f
    @Composable fun nameLine() = NAME_HEIGHT - FOOT + gap()
    const val STAR = 44f
    const val LIP = 28f
    fun width(fitted: Boolean) = if (fitted) 30f else 24f
}

/** The map, framed on your city, with search, Profile and the kind filters on glass over it (HomeHero). */
@Composable
private fun HomeHero(top: Dp) {
    val pages = LocalPages.current
    val context = LocalContext.current
    val dark = LocalDark.current
    val height = HomeHero.height()
    val short = HomeHero.short()
    val gap = HomeHero.gap()
    val nameLine = HomeHero.nameLine()
    var kind by remember { mutableStateOf<Experience?>(null) }
    val control = remember { AppleMapControl() }
    // Home's map is on screen: Apple's places can be looked up through it (first picks, and others while Home shows).
    DisposableEffect(control) { if (AppleSearch.control == null) AppleSearch.control = control; onDispose { if (AppleSearch.control === control) AppleSearch.control = null } }
    val city = Store.city
    LaunchedEffect(city.id) { kind = null }
    val (allVisited, allWants) = Store.allPins
    val visited = allVisited.filter { kind == null || it.experience == kind }
    val wants = allWants.filter { kind == null || it.experience == kind }
    // The best few here show their photo: obsessed, in your ranking's order.
    val stars = Experience.entries.flatMap { Store.ranked(it) }
        .filter { Store.verdict(it) == Rating.Obsessed && (it.cityKey == city.id || city.id.isEmpty()) && (kind == null || it.experience == kind) }.take(3)
    val starIDs = stars.map { it.id }.toSet()
    val kinds = Experience.entries.filter { e -> allVisited.any { it.experience == e } }
    val few = (allVisited + allWants).filter { it.cityKey == city.id }
    val fitted = few.size <= 12 && few.isNotEmpty()

    BoxWithConstraints(Modifier.fillMaxWidth().height(height.dp)) {
        val w = maxWidth.value
        val clearStart = top.value + (if (short) 164f else 180f) + nameLine
        val clearEnd = max(clearStart + 90f, height - 72f)
        val clear = Clear(48f, clearStart, max(80f, w - 96f), clearEnd - clearStart)
        val openH = height - 12f
        val cityRegion = MapRegion(city.lat, city.lng, city.span * 1.25, city.span)
        val rect: MapBox = remember(few.map { it.id }, city.id, w, top.value) {
            val spots = few.map { it.lat to it.lng }
            if (fitted) PinFrame.rect(spots, w, openH, clear) else {
                val r = MapBox.of(cityRegion)
                val scale = max(r.w / max(1f, w), r.h / max(1f, openH))
                val whole = MapBox(r.midX - clear.midX * scale, r.midY - clear.midY * scale, w * scale, openH * scale)
                val close = if (spots.isEmpty()) whole else PinFrame.rect(spots, w, openH, clear)
                if (close.w < whole.w) close else whole
            }
        }
        val scale = max(rect.w / max(1f, w), rect.h / max(1f, openH))
        val others = (visited + wants).filter { it.id !in starIDs }
        val bunches = PinBunch.make(stars + others, scale) { p -> if (p.id in starIDs) HomeHero.STAR else HomeHero.width(fitted) }
        val wantIDs = wants.map { it.id }.toSet()
        val pins = bunches.map { b ->
            val p = b.only
            when {
                p == null -> MapPin(b.id, b.lat, b.lng, PinFace.Count(b.places.size), size = 30f, cluster = false)
                p.id in starIDs -> MapPin(p.id, p.lat, p.lng, PinFace.Been(p.experience), size = HomeHero.STAR, title = p.name, cluster = false)
                p.id in wantIDs -> MapPin(p.id, p.lat, p.lng, PinFace.Want(p.experience), size = HomeHero.width(fitted), title = if (fitted) p.name else "", cluster = false)
                else -> MapPin(p.id, p.lat, p.lng, PinFace.Been(p.experience), size = HomeHero.width(fitted), title = if (fitted) p.name else "", cluster = false)
            }
        }
        LaunchedEffect(rect) { control.show(rect.region, animated = false) }

        // The map opens the full map; each pin opens its spot. The map itself takes no touches.
        Box(Modifier.fillMaxWidth().height((height + HomeHero.LIP - 12f).dp).clip(RoundedCornerShape(0.dp))) {
            if (MapKitToken.on != false) AppleMap(pins, dark, Modifier.fillMaxSize(), control = control, start = rect.region, still = true, bottomInset = HomeHero.LIP.dp)
            else Box(Modifier.fillMaxSize().background(Theme.ground))
            Box(Modifier.fillMaxSize().semantics { contentDescription = L("Your map") }.pointerInput(bunches, rect) {
                detectTapGestures { at ->
                    val x = at.x / density; val y = at.y / density
                    // On its head, not its foot.
                    val hit = bunches.map { b ->
                        val px = ((MapPoints.x(b.lng) - rect.x) / scale).toFloat(); val py = ((MapPoints.y(b.lat) - rect.y) / scale).toFloat() - (if (b.only == null) 20f else 16f)
                        b to hypot(px - x, py - y)
                    }.filter { it.second < 23f }.minByOrNull { it.second }?.first
                    Haptics.play(context, Feel.Light)
                    when {
                        hit == null -> pages.push(Route.Map)
                        hit.only != null -> pages.push(Route.Place(hit.only!!))
                        else -> pages.push(Route.MapAt(hit.lat, hit.lng, hit.span))
                    }
                }
            })
            // The page lies over the map: its rounded top edge, and the soft shadow it throws.
            Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(HomeHero.LIP.dp)
                .iosShadow(Ember.shadow.copy(alpha = 0.2f), 12.dp, y = (-4).dp, shape = RoundedCornerShape(topStart = HomeHero.LIP.dp, topEnd = HomeHero.LIP.dp))
                .background(Theme.ground, RoundedCornerShape(topStart = HomeHero.LIP.dp, topEnd = HomeHero.LIP.dp)))
        }

        Column(Modifier.padding(top = top + 6.dp).padding(horizontal = Theme.margin.dp), verticalArrangement = Arrangement.spacedBy(gap.dp)) {
            // A heading: what the map is showing. The neighbourhood name comes with Whereabouts; until then, the city.
            Text(if (city.id.isEmpty()) "" else L10n.city(city.name), style = TypoStep.Section.style, color = Ember.ink, maxLines = 1,
                modifier = Modifier.heightIn(min = HomeHero.NAME_HEIGHT.dp).offset(y = 0.dp).padding(bottom = 0.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(Modifier.weight(1f).heightIn(min = if (short) 44.dp else 52.dp).glass(CircleShape, dark = false)
                    .pressable(feel = Feel.Light) { HomeDoors.search(null) }.padding(horizontal = 20.dp).semantics { contentDescription = L("Search and add") },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(sf("magnifyingglass"), null, tint = Ember.ink2, modifier = Modifier.size(18.dp))
                    Text(L("Search spots, areas, dishes"), style = Typo.body, color = Ember.ink2, maxLines = 1, modifier = Modifier.weight(1f))
                }
                ProfileCircle()
            }
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip(if (Store.spotCount == 0) L("All") else L("All %lld", Store.spotCount), selected = kind == null, overImagery = true, inset = 16.dp) { kind = null }
                if (kinds.size > 1) kinds.forEach { e -> Chip(e.title, selected = kind == e, overImagery = true, inset = 16.dp) { kind = if (kind == e) null else e } }
            }
        }
    }
}

/** Your photo or initial in a glass circle; opens Profile. */
@Composable
fun ProfileCircle() {
    val u = Session.user
    Box(Modifier.size(44.dp).glass(CircleShape, dark = false).pressable { HomeDoors.profile() }.semantics { contentDescription = L("Settings") },
        contentAlignment = Alignment.Center) {
        val initial = u?.displayName?.firstOrNull()?.uppercase()
        if (initial != null) Text(initial, style = scaled(17f, FontWeight.SemiBold, 1.2f), color = Ember.ink)
        else Icon(sf("person.fill"), null, tint = Ember.ink, modifier = Modifier.size(18.dp))
    }
}

// MARK: - The four round actions

@Composable
private fun HomeActions(modifier: Modifier = Modifier) {
    // Under the map: log where you are, or find somewhere to go. Surprise and Showdown are on the page the second one opens:
    // three buttons here used to answer one question. Side by side when both fit on one line; in the largest text one under the other.
    val stacked = LocalDensity.current.fontScale >= 1.6f
    val log = @Composable { m: Modifier -> EmberButton(L("Log it"), m, icon = "plus") { HomeDoors.logNearest() } }
    val find = @Composable { m: Modifier -> QuietButton(L("Find a spot"), m, icon = "safari", height = 52.dp) { HomeDoors.recommend() } }
    if (stacked) Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { log(Modifier.fillMaxWidth()); find(Modifier.fillMaxWidth()) }
    else Row(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { log(Modifier.weight(1f)); find(Modifier.weight(1f)) }
}

// MARK: - Lately

/** A section title in Ember, with an optional count beside it. */
@Composable
fun EmberTitle(title: String, modifier: Modifier = Modifier, count: String? = null) {
    Row(modifier.semantics(mergeDescendants = true) { heading() }, verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        Text(title, style = TypoStep.Section.style, color = Ember.ink)
        if (count != null) Text(count, style = Typo.secondary, color = Ember.ink2, modifier = Modifier.padding(bottom = 3.dp))
    }
}

/** Recent visits as tall picture cards you swipe through. */
@Composable
private fun LatelyCarousel() {
    val pages = LocalPages.current
    val list = (Store.cityVisits.ifEmpty { Store.visits }).take(12)
    Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        list.forEach { v ->
            val elsewhere = if (v.place.cityKey == Store.city.id || v.place.cityKey == "Elsewhere") null else Store.cityFor(v.place).name
            Box(Modifier.pressable { pages.push(com.adityavaidya.chili.app.log.VisitRoute(v.id)) }) { LatelyTile(v, elsewhere) }
        }
    }
}

/** A Lately photo tile: the picture, with the name and verdict on the fade. */
@Composable
fun LatelyTile(visit: Visit, elsewhere: String? = null) {
    // A photo of yours goes on its tile. With none, a plain card with dark words and the kind's mark, the same for every kind.
    val shape = RoundedCornerShape(Corner.card.dp)
    // Only a photo that's really on this phone: a name in the list whose file isn't here yet would leave cream words on a pale card.
    val file = ownPhotoFile(visit.place)
    val pictured = remember(file) { file != null && com.adityavaidya.chili.core.Photos.file(file).exists() }
    Box(Modifier.size(132.dp, 168.dp).clip(shape).then(if (pictured) Modifier else Modifier.background(Theme.ground).background(Ember.wash).border(1.dp, Ember.line, shape))
        .semantics(mergeDescendants = true) {}) {
        if (pictured) PlaceThumb(visit.place, Modifier.fillMaxSize(), side = 168.dp, cornerRadius = 0f, words = 0.42f)
        else ExperienceIcon(visit.place.experience, Ember.ink2, Modifier.padding(16.dp).size(20.dp))
        Column(Modifier.align(Alignment.BottomStart).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (elsewhere != null) Text(L10n.city(elsewhere), style = scaled(13f, FontWeight.SemiBold, 1.5f), color = if (pictured) Color.White.copy(alpha = 0.75f) else Ember.ink2, maxLines = 1)
            FullName(visit.place.name, step = TypoStep.Group, color = if (pictured) Color.White else Ember.ink)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                RatingMark(visit.rating, 18.dp)
                Text(visit.rating.short, style = scaled(13f, FontWeight.SemiBold, 1.8f), color = if (pictured) Ember.paper else Ember.ink)
            }
        }
    }
}

/** "Every visit, day by day" as a strip of the last 35 days: quiet days short and grey, busy days tall and hot. */
@Composable
private fun VisitStrip(modifier: Modifier = Modifier) {
    val pages = LocalPages.current
    val zone = ZoneId.systemDefault()
    val today = LocalDate.now()
    val start = today.minusDays(34)
    val byDay = HashMap<LocalDate, Int>()
    for (v in Store.visits) {
        val d = v.visitDate.atZone(zone).toLocalDate()
        if (d < start) break
        byDay[d] = (byDay[d] ?: 0) + 1
    }
    val counts = (34 downTo 0).map { byDay[today.minusDays(it.toLong())] ?: 0 }
    val new = Store.newThisMonth
    val fmt = DateTimeFormatter.ofPattern("d MMM", Locale.forLanguageTag(L10n.language))
    Column(modifier.fillMaxWidth().rowPress { pages.push(Route.Visits) }
        .semantics(mergeDescendants = true) { contentDescription = L("Every visit, day by day. %lld visits.", Store.visits.size) + if (new > 0) " " + L("%lld new spots this month.", new) else "" },
        verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(L("Every visit, day by day"), style = Typo.headline, color = Ember.ink, modifier = Modifier.weight(1f))
            Text("${Store.visits.size}", style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
            Spacer(Modifier.width(8.dp))
            Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(12.dp))
        }
        Row(Modifier.fillMaxWidth().height(48.dp), verticalAlignment = Alignment.Bottom) {
            val hot = Ember.yes; val quiet = Ember.ink.copy(alpha = 0.16f)
            counts.forEach { n ->
                Box(Modifier.weight(1f), contentAlignment = Alignment.BottomCenter) {
                    Box(Modifier.size(6.dp, if (n == 0) 8.dp else if (n == 1) 28.dp else 48.dp).background(if (n == 0) quiet else hot, CircleShape))
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(start.format(fmt), style = scaled(13f, cap = 1.8f), color = Ember.ink2)
            Spacer(Modifier.weight(1f))
            if (new > 0) {
                Text(L("%lld new spots this month", new), style = scaled(13f, FontWeight.SemiBold, 1.8f), color = Theme.primary)
                Spacer(Modifier.weight(1f))
            }
            Text(L("Today"), style = scaled(13f, cap = 1.8f), color = Ember.ink2)
        }
    }
}

// MARK: - Your best

@Composable
private fun BestOfCard(modifier: Modifier = Modifier) {
    val pages = LocalPages.current
    var kind by remember { mutableStateOf<Experience?>(null) }
    val city = Store.city
    fun here(e: Experience) = Store.ranked(e).filter { it.cityKey == city.id || city.id.isEmpty() }
    val kinds = Experience.entries.filter { here(it).isNotEmpty() }
    if (kinds.isEmpty()) return
    val current = if (kinds.size == 1) kinds[0] else kind?.takeIf { it in kinds }
    val top = current?.let { here(it).take(3) } ?: Store.rankedOverall.map { it.place }.filter { it.cityKey == city.id || city.id.isEmpty() }.take(3)
    fun caption(p: Place) = listOfNotNull(loc(p.experience.single), p.area, Store.verdict(p)?.word).filter { it.isNotEmpty() }.joinToString(", ")
    val title = if (city.id.isEmpty()) L("Your best") else L("Your best in %@", L10n.city(city.name))
    Column(modifier, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(Modifier.padding(horizontal = Theme.margin.dp).fillMaxWidth(), verticalAlignment = Alignment.Bottom) {
            EmberTitle(title, Modifier.weight(1f, fill = false))
            Spacer(Modifier.weight(1f).widthIn(min = 8.dp))
            if (Store.spotCount > top.size) Box(Modifier.rowPress { pages.push(Route.Ranking(current)) }) { LinkLabel(L("Full ranking")) }
        }
        if (kinds.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Chip(L("Overall"), selected = current == null) { kind = null }
            kinds.forEach { e -> Chip(e.title, selected = e == current) { kind = e } }
        }
        top.firstOrNull()?.let { first ->
            Box(Modifier.padding(horizontal = Theme.margin.dp).clip(RoundedCornerShape(Corner.hero.dp)).pressable { pages.push(Route.Place(first)) }) {
                BestPicture(first, caption(first))
            }
        }
        Column(Modifier.padding(horizontal = Theme.margin.dp)) {
            top.drop(1).forEachIndexed { i, p ->
                Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(p)) }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("${i + 2}", style = TypoStep.Large.style, color = Ember.ink.copy(alpha = 0.3f), maxLines = 1, modifier = Modifier.widthIn(min = 30.dp))
                    PlaceThumb(p, Modifier.size(56.dp), side = 120.dp, cornerRadius = 16f)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(p.name, style = TypoStep.Group.style, color = Ember.ink, maxLines = 4)
                        Text(caption(p), style = scaled(15f, cap = 1.5f), color = Ember.ink2, maxLines = 3)
                    }
                }
            }
            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).rowPress { pages.push(Route.Spots) }, verticalAlignment = Alignment.CenterVertically) {
                Text(L("All your spots"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, modifier = Modifier.weight(1f))
                Text("${Store.spotCount}", style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                Spacer(Modifier.width(8.dp))
                Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(12.dp))
            }
        }
    }
}

/** Number one: tall over its photo or its street, low on the kind's light alone. */
@Composable
private fun BestPicture(place: Place, caption: String) {
    val pictured = ownPhotoFile(place) != null
    Box(Modifier.fillMaxWidth().height(if (pictured) 300.dp else if (place.hasStreet) 260.dp else 180.dp)) {
        PlaceThumb(place, Modifier.fillMaxSize(), side = 600.dp, cornerRadius = 0f, hero = true, words = if (pictured) 0.55f else if (place.hasStreet) 0.5f else 0.3f)
        Row(Modifier.align(Alignment.BottomStart).padding(horizontal = 20.dp).padding(bottom = 16.dp), verticalAlignment = Alignment.Bottom,
            horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Text("1", style = TypoStep.Poster.style, color = Ember.paper, modifier = Modifier.offset(y = 16.dp).semantics { contentDescription = L("Number 1") })
            Column(Modifier.padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                FullName(place.name, step = TypoStep.Large, color = Ember.paper)
                Text(caption, style = scaled(15f, cap = 1.5f), color = Color.White.copy(alpha = 0.8f), maxLines = 2)
            }
        }
    }
}

// MARK: - Your lists

@Composable
private fun ListsShelf() {
    val pages = LocalPages.current
    Column(Modifier.padding(top = SECTION), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(Modifier.padding(horizontal = Theme.margin.dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            EmberTitle(L("Your lists"), Modifier.weight(1f))
            Row(Modifier.heightIn(min = 44.dp).rowPress { HomeDoors.newList() }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                Icon(sf("plus"), null, tint = Ember.link, modifier = Modifier.size(11.dp))
                Text(L("New list"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
            }
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
            val hit = Store.progress(Store.HIT_LIST_KEY)
            Box(Modifier.pressable { pages.push(Route.ListOf(Store.HIT_LIST_KEY)) }) {
                ListDeck(L("Hit list"), Store.cityWants + Store.wantToGo.filter { it.cityKey != Store.city.id } + hit.done, progress = hit, icon = "bookmark.fill")
            }
            Store.lists.forEach { l ->
                Box(Modifier.pressable { pages.push(Route.ListOf(l.id)) }) {
                    ListDeck(l.name, l.places, progress = Store.progress(l.id), icon = if (l.isEditor) "person.2.fill" else "folder.fill",
                        byline = l.withLine(Session.user?.id))
                }
            }
        }
    }
}

/** A list as a deck: its first photo with two darker layers peeking out above. */
@Composable
fun ListDeck(name: String, places: List<Place>, count: Int? = null, progress: ListProgress? = null, icon: String = "bookmark.fill", byline: String? = null) {
    val shape = RoundedCornerShape(Corner.card.dp)
    Column(Modifier.width(136.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.padding(top = 12.dp).fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
            Box(Modifier.offset(y = (-12).dp).size(112.dp, 140.dp).background(Ember.deckA, shape))
            Box(Modifier.offset(y = (-6).dp).size(124.dp, 140.dp).background(Ember.deckB, shape))
            Box(Modifier.size(136.dp, 150.dp).iosShadow(Ember.shadow.copy(alpha = 0.16f), 12.dp, y = 6.dp, shape = shape).clip(shape).border(1.dp, Ember.line, shape)) {
                if (places.isNotEmpty()) ListCover(places) else Box(Modifier.fillMaxSize().background(Ember.yes), contentAlignment = Alignment.Center) {
                    Icon(sf(icon), null, tint = Color.White.copy(alpha = 0.85f), modifier = Modifier.size(28.dp))
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            val n = count ?: places.size
            Text(progress?.line ?: if (n == 0) L("Nothing yet") else L("%lld spots", n), style = Typo.secondary, color = Ember.ink2)
            if (byline != null) Text(byline, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
        }
    }
}

/** A list's cover: its first spot's picture; with no picture, what's on it, written on the kind's light. */
@Composable
private fun ListCover(places: List<Place>) {
    // The photos of its first spots, up to four. With no photos, what's on it, in dark words on a plain card.
    val pictured = places.take(8).filter { ownPhotoFile(it) != null }.take(4)
    @Composable fun thumb(i: Int, m: Modifier) = PlaceThumb(pictured[i], m, side = 150.dp, cornerRadius = 0f)
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        when (pictured.size) {
            0 -> Box(Modifier.fillMaxSize().background(Ember.wash)) {
                Column(Modifier.align(Alignment.BottomStart).padding(12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    places.take(3).forEach { Text(it.name, style = scaled(17f, FontWeight.SemiBold, 1.2f), color = Ember.ink, maxLines = 2) }
                }
            }
            1 -> thumb(0, Modifier.fillMaxSize())
            // The seams between photos.
            2 -> Column(Modifier.fillMaxSize(), Arrangement.spacedBy(2.dp)) { thumb(0, Modifier.weight(1f).fillMaxWidth()); thumb(1, Modifier.weight(1f).fillMaxWidth()) }
            3 -> Column(Modifier.fillMaxSize(), Arrangement.spacedBy(2.dp)) {
                thumb(0, Modifier.weight(1f).fillMaxWidth())
                Row(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { thumb(1, Modifier.weight(1f).fillMaxHeight()); thumb(2, Modifier.weight(1f).fillMaxHeight()) }
            }
            else -> Column(Modifier.fillMaxSize(), Arrangement.spacedBy(2.dp)) {
                Row(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { thumb(0, Modifier.weight(1f).fillMaxHeight()); thumb(1, Modifier.weight(1f).fillMaxHeight()) }
                Row(Modifier.weight(1f), Arrangement.spacedBy(2.dp)) { thumb(2, Modifier.weight(1f).fillMaxHeight()); thumb(3, Modifier.weight(1f).fillMaxHeight()) }
            }
        }
    }
}

// MARK: - First open: nothing logged yet

@Composable
private fun HomeEmpty(modifier: Modifier = Modifier) {
    Column(modifier.emberSurface(RoundedCornerShape(Corner.hero.dp)).padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.fillMaxWidth().height(if (LocalConfiguration.current.screenHeightDp < 700) 72.dp else 220.dp).clip(RoundedCornerShape(Corner.card.dp))
            .background(Brush.radialGradient(listOf(Ember.glow.copy(alpha = 0.3f), Color.Transparent))))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("Log your first place"), style = TypoStep.Title.style, color = Ember.ink)
            Text(L("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds."), style = Typo.body, color = Ember.ink2)
        }
        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            QuickStart(Experience.Restaurant, L("Last meal"), L("Restaurants"), Modifier.weight(1f).fillMaxHeight()) { HomeDoors.search(Experience.Restaurant) }
            QuickStart(Experience.Coffee, L("Last café"), L("Cafés"), Modifier.weight(1f).fillMaxHeight()) { HomeDoors.search(Experience.Coffee) }
            QuickStart(Experience.Bar, L("Last drink"), L("Bars"), Modifier.weight(1f).fillMaxHeight()) { HomeDoors.search(Experience.Bar) }
        }
        EmberButton(L("Search any spot"), icon = "magnifyingglass") { HomeDoors.search(null) }
        Row(Modifier.fillMaxWidth().heightIn(min = 40.dp).rowPress { HomeDoors.import() }, verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
            Icon(sf("square.and.arrow.down.on.square"), null, tint = Ember.link, modifier = Modifier.size(17.dp))
            Text(L("Or bring your list from Notes, Google or Apple Maps"), style = Typo.headline, color = Ember.link)
        }
    }
}

/** Three identical tiles: same size, same rhythm, whatever the label length. */
@Composable
private fun QuickStart(experience: Experience, title: String, sub: String, modifier: Modifier, action: () -> Unit) {
    val short = LocalConfiguration.current.screenHeightDp < 700
    Column(modifier.heightIn(min = if (short) 88.dp else 118.dp).quiet(RoundedCornerShape(Corner.card.dp)).pressable { action() }
        .padding(vertical = if (short) 12.dp else 16.dp, horizontal = if (short) 8.dp else 12.dp).semantics(mergeDescendants = true) { contentDescription = "$title, $sub" }) {
        Box(Modifier.size(38.dp).quiet(CircleShape), contentAlignment = Alignment.Center) { ExperienceIcon(experience, Ember.ink, Modifier.size(18.dp)) }
        Spacer(Modifier.height(if (short) 12.dp else 16.dp).weight(1f, fill = false))
        Text(title, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2)
        Text(sub, style = Typo.caption, color = Ember.ink2, maxLines = 2)
    }
}

/** Empty Home has no map on screen, and Apple's places come only with Apple's map: a still one, out of sight, for the first picks. */
@Composable
private fun FirstPicksLookup() {
    if (Store.friends.isNotEmpty() || com.adityavaidya.chili.kit.map.MapKitToken.on == false) return
    val control = remember { AppleMapControl() }
    DisposableEffect(control) { if (AppleSearch.control == null) AppleSearch.control = control; onDispose { if (AppleSearch.control === control) AppleSearch.control = null } }
    com.adityavaidya.chili.kit.map.AppleMap(emptyList(), LocalDark.current, Modifier.size(1.dp).graphicsLayer { alpha = 0f }, control = control,
        start = com.adityavaidya.chili.kit.map.MapRegion(Store.city.lat, Store.city.lng, 0.1, 0.1), still = true)
}

/** With a few spots: how many more until Passport says how you rate. Opens Passport. */
@Composable
private fun PassportSoonRow(spots: Int, modifier: Modifier = Modifier) = Box(modifier.rowPress { com.adityavaidya.chili.kit.nav.AppRouter.tab = "passport" }) {
    EmberRowLabel("globe.europe.africa", L("See your Passport"), L("It has your map, your cities and what you order. At 5 spots it also shows how you rate. You have %lld.", spots))
}
