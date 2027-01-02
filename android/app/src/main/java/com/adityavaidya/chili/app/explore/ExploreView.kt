package com.adityavaidya.chili.app.explore

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.core.view.WindowCompat
import androidx.compose.ui.unit.Constraints
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.app.friends.fillBleed
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceHero
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.AppleSuggestion
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.PageStack
import com.adityavaidya.chili.kit.nav.Route

import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** Opens Recommend me from anywhere. */
object ExploreDoors { var open: () -> Unit = {} }

@Composable
fun ExploreHost() {
    var showing by remember { mutableStateOf(false) }
    SideEffect { ExploreDoors.open = { showing = true } }
    if (showing) Dialog({ showing = false }, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        val view = LocalView.current
        val dark = LocalDark.current
        SideEffect { (view.parent as? DialogWindowProvider)?.window?.let { w -> w.setDimAmount(0f); w.setWindowAnimations(0); WindowCompat.getInsetsController(w, view).apply { isAppearanceLightStatusBars = !dark; isAppearanceLightNavigationBars = !dark } } }
        val stack = remember { PageStack() }
        // Its spots open over it, and back comes back to it.
        SheetPages(stack) { ExploreView(close = { showing = false }, open = { stack.push(Route.Place(it)) }) }
    }
}

enum class SheetHeight { Low, Mid, High }

/** Recommend me: the map, a sheet you drag between three heights, the top pick with its vote, and everything else nearby. */
@Composable
fun ExploreView(close: () -> Unit, open: (Place) -> Unit) {
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    val control = remember { AppleMapControl() }
    val m = remember { ExploreModel(control) }
    DisposableEffect(Unit) { AppleSearch.control = control; onDispose { m.close(); if (AppleSearch.control === control) AppleSearch.control = null } }
    var detent by remember { mutableStateOf(SheetHeight.Mid) }
    var filtering by remember { mutableStateOf(false) }
    var turns by remember { mutableIntStateOf(0) }
    var moved by remember { mutableStateOf(false) }
    var programmatic by remember { mutableStateOf(false) }
    var mapRegion by remember { mutableStateOf<MapRegion?>(null) }
    var selected by remember { mutableStateOf<String?>(null) }
    var offering by remember { mutableStateOf(false) }
    var shown by remember { mutableStateOf(false) }
    var resolving by remember { mutableStateOf(false) }
    var typing by remember { mutableStateOf(false) }
    /** Surprise me, over this page: closing it comes back here. */
    var surprising by remember { mutableStateOf(false) }
    /** The free pick this page has just counted, while nothing has been done with it. */
    var passing by remember { mutableStateOf<Place?>(null) }
    val alpha by animateFloatAsState(if (shown) 1f else 0f, Weight.fade(), label = "shown")
    val finder = remember { PlaceSearch(control) }
    var findAsked by remember { mutableStateOf(false) }

    val shownSpots = m.spots.filter { s ->
        if (m.hitListOnly && Store.wantToGo.none { it.id == s.place.id }) return@filter false
        m.maxPrice?.let { top -> if ((s.price ?: 5) > top) return@filter false }
        if (m.friendsOnly && s.vouches.none { it.kind == ExploreVouch.Kind.Friend }) return@filter false
        if (m.openNow) {
            if (s.ranked?.google?.openNow == false) return@filter false
            val t = RightNow.today(s.place); if (t == OpenToday.Shut || t is OpenToday.OpensAt) return@filter false
        }
        true
    }
    val lead = if (m.ranking) null else m.top(shownSpots)
    // Out of free picks: the pick's card gives way to one row. A look that's been paid for stays open.
    val locked = lead?.let { m.counted != m.look && !Pro.canPick(it.place) } ?: false
    val top = if (locked) null else lead

    fun leave() { shown = false; scope.launch { delay(200); close() } }
    fun openPlace(p: Place) { if (passing?.id == p.id) passing = null; typing = false; focus.clearFocus(); open(p) }
    fun frame() {
        programmatic = true; moved = false
        val far = if (m.loading) emptyList() else shownSpots.map { metres(it.place.lat, it.place.lng, m.center.first, m.center.second) }.sorted()
        val reach = if (far.size < 3) m.radius else min(m.radius, max(200.0, far[min(far.size - 1, far.size * 9 / 10)]))
        val span = reach * 2.4 / 111_000
        control.show(MapRegion(m.center.first, m.center.second, span, span), animated = true)
    }
    LaunchedEffect(Unit) { shown = true; m.start() }
    LaunchedEffect(m.framing) { if (m.framing > 0) frame() }
    LaunchedEffect(m.loading) { if (!m.loading && !moved) frame() }
    // Settled on one, with its vote: that's a pick.
    // The top pick whose name has been on the screen: until then it hasn't been given, and doesn't count.
    var seen by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(if (m.loading) null else top?.id, m.look, seen == top?.id) {
        val t = top ?: return@LaunchedEffect
        // On a small phone the card starts below the screen.
        if (m.loading || !t.vouched || seen != t.id) return@LaunchedEffect
        delay(1200)
        if (!surprising && m.counted != m.look && Pro.canPick) {
            m.counted = m.look
            val before = PickCount.used
            Pro.usedPick(t.place)
            passing = if (PickCount.used > before) t.place else null
        }
    }
    BackHandler(typing) { typing = false; m.type(""); focus.clearFocus() }
    BackHandler(!typing) { leave() }
    if (surprising) com.adityavaidya.chili.app.surprise.SurpriseReveal(onOpen = { p -> openPlace(p) }, onSearch = { typing = true }, close = { surprising = false },
        // Pick for me, out of what was chosen here. Nothing chosen: from everywhere near you.
        among = if (m.narrowed) { out -> m.pick(out) { shownSpots } } else null)

    BoxWithConstraints(Modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }.background(Theme.ground)) {
        val full = maxHeight
        var barHeight by remember { mutableIntStateOf(0) }
        val d = LocalDensity.current
        val barDp = with(d) { barHeight.toDp() }
        val below = full - barDp
        // The map, fixed, so dragging the sheet never moves or redraws it.
        AppleMap(shownSpots.map { s -> MapPin(s.id, s.place.lat, s.place.lng, PinFace.Been(s.place.experience), if (s.vouched) 30f else 22f, title = if (selected == s.id || s.vouched) s.place.name else "", on = selected == s.id) },
            LocalDark.current, Modifier.fillMaxSize(), control = control, topInset = barDp + 20.dp, bottomInset = below * 0.6f + 8.dp,
            onTap = { id -> selected = id; if (detent == SheetHeight.Low) detent = SheetHeight.Mid },
            onRegion = { r ->
                mapRegion = r
                if (programmatic) { programmatic = false; return@AppleMap }
                val spanNow = r.dLat * 111_000 / 2
                moved = metres(r.lat, r.lng, m.center.first, m.center.second) > max(300.0, m.radius * 0.4) || spanNow > m.radius * 2.5 || spanNow < m.radius * 0.35
            })
        AnimatedVisibility(moved && mapRegion != null, Modifier.align(Alignment.TopCenter).padding(top = barDp + 12.dp), enter = fadeIn(), exit = fadeOut()) {
            GlassButton(L("Search this area"), icon = "arrow.clockwise", dark = false) { moved = false; mapRegion?.let { m.searchMap(it) } }
        }
        ExploreSheet(detent, { detent = it }, below, Modifier.align(Alignment.BottomCenter), header = {
            Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(bottom = 12.dp), Arrangement.spacedBy(8.dp)) {
                Box(Modifier.padding(top = 8.dp).size(38.dp, 5.dp).clip(CircleShape).background(Ember.ghost).align(Alignment.CenterHorizontally))
                Text(title(m), style = TypoStep.Section.style, color = Ember.ink, maxLines = 2, modifier = Modifier.semantics { heading() })
                Text(if (m.loading) L("Looking around…") else listOf(L("%lld spots", shownSpots.size), L("%lld with a vote", shownSpots.count { it.vouched })).joinToString(", "),
                    style = Typo.secondary, color = Ember.ink2)
            }
        }) { bottomGap ->
            val vouched = shownSpots.filter { it.vouched && it.id != top?.id }
            val rest = shownSpots.filter { !it.vouched }
            val list = rememberLazyListState()
            LaunchedEffect(Pro.active) { if (Pro.active) { delay(500); list.animateScrollToItem(0) } }
            LazyColumn(Modifier.fillMaxSize(), list, contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, bottom = bottomGap + 40.dp)) {
                // The two other ways to settle it: Chili picks one, or everybody swipes.
                item {
                    Ways(Modifier.padding(top = 16.dp), surprise = {
                        // One look at this page and one surprise are one pick, whichever came first.
                        passing?.let { passing = null; PickCount.giveBack(it) }
                        if (!locked) m.counted = m.look
                        surprising = true
                    }, showdown = {
                        leave()
                        // It opens over the whole app, so this page has to be gone first.
                        Store.scope.launch { delay(700); com.adityavaidya.chili.app.showdown.Showdown.open() }
                    })
                }
                if (Store.friends.isNotEmpty()) item { WithFriends(m, Modifier.padding(top = 16.dp)) }
                m.note?.let { n -> item { Text(n, Modifier.padding(top = 16.dp), style = Typo.secondary, color = Ember.ink2) } }
                when {
                    top != null -> item(key = "top." + top.id) {
                        ExploreTopPick(top, m.distanceOrigin, m.ranking, !Pro.canPick, turns, { turns++ }, onOpen = { openPlace(top.place) },
                            onAnother = { passing = null; m.note = null; m.another(top, shownSpots) }, onNotForMe = { why -> m.notForMe(top, why, shownSpots) }, modifier = Modifier.padding(top = 16.dp),
                            onSeen = { on -> if (on) seen = top.id else if (seen == top.id) seen = null })
                    }
                    locked -> item { Box(Modifier.padding(top = 16.dp)) { MorePicksRow { offering = true } } }
                    m.loading || (m.ranking && shownSpots.any { it.vouched }) -> item { Box(Modifier.padding(top = 16.dp).fillMaxWidth().height(210.dp).clip(RoundedCornerShape(Corner.card.dp)).background(Ember.wash).semantics { contentDescription = L("Finding the pick") }) }
                    m.nearest != null -> item {
                        val n = m.nearest!!
                        Text(L("Nothing vouched here yet. Nearest: %@", n.pick.place.name), Modifier.padding(top = 16.dp).pressable { openPlace(n.pick.place) }, style = Typo.secondary, color = Ember.ink2)
                    }
                }
                if (m.loading && shownSpots.isEmpty()) items(4) { Column(Modifier.padding(top = 8.dp)) { PlaceholderRow(); Hairline() } }
                if (!m.loading && shownSpots.isEmpty()) item { Empty(m) }
                if (vouched.isNotEmpty()) {
                    item { Text(if (top == null) L("With a vote") else L("More with a vote"), Modifier.padding(top = 24.dp, bottom = 4.dp), style = TypoStep.Group.style, color = Ember.ink) }
                    items(vouched, key = { it.id }) { s -> Row(s, m, selected == s.id) { openPlace(s.place) } }
                }
                if (rest.isNotEmpty()) {
                    item { Text(L("No votes yet"), Modifier.padding(top = 24.dp, bottom = 4.dp), style = Typo.secondary, color = Ember.ink2) }
                    items(rest, key = { it.id }) { s -> Row(s, m, selected == s.id) { openPlace(s.place) } }
                }
            }
            LaunchedEffect(selected) {
                val id = selected ?: return@LaunchedEffect
                val i = list.layoutInfo.totalItemsCount.let { _ -> (vouched + rest).indexOfFirst { it.id == id } }
                if (id == top?.id) list.animateScrollToItem(if (Store.friends.isNotEmpty()) 1 else 0) else if (i >= 0) {
                    val head = (if (Store.friends.isNotEmpty()) 1 else 0) + (if (m.note != null) 1 else 0) + (if (top != null || locked) 1 else 0) + 1
                    list.animateScrollToItem(head + (if (i >= vouched.size && vouched.isNotEmpty()) i + 1 else i))
                }
            }
        }
        if (typing) Suggestions(m, finder, findAsked, resolving, Modifier.padding(top = barDp).fillMaxSize(),
            nearMe = { typing = false; focus.clearFocus(); m.type(""); scope.launch { m.nearMe() } },
            pick = { c -> resolving = true; scope.launch {
                val r = m.choose(c); resolving = false
                when (r) { is ExploreModel.Choice.Spot -> { typing = false; m.type(""); openPlace(r.place) }; ExploreModel.Choice.Done -> { typing = false; focus.clearFocus() }; ExploreModel.Choice.Nothing -> {} }
            } },
            find = { val q = m.query.trim(); if (q.length >= 2) { findAsked = true; finder.setRegion(m.center.first, m.center.second, 0.1); finder.type(q) } },
            openFound = { p -> m.type(""); openPlace(p) })
        Bar(m, typing, { typing = it; if (!it) findAsked = false }, onClose = { leave() }, onFilters = { filtering = true },
            onSubmit = {
                val c = m.completions.firstOrNull()
                if (c != null) { resolving = true; scope.launch { val r = m.choose(c); resolving = false; if (r is ExploreModel.Choice.Spot) { typing = false; openPlace(r.place) } else if (r == ExploreModel.Choice.Done) { typing = false; focus.clearFocus() } } }
                else { val q = m.query.trim(); if (q.length >= 2) { findAsked = true; finder.setRegion(m.center.first, m.center.second, 0.1); finder.type(q) } }
            }, modifier = Modifier.onSizeChanged { barHeight = it.height })
    }
    if (filtering) ExploreFilters(m) { filtering = false }
    ProCover(offering, { offering = false }, from = ProFrom.picks, carriesOn = true)
}

private fun title(m: ExploreModel): String {
    val what = m.text?.let { "\u201C$it\u201D" } ?: m.cuisine?.let(::loc) ?: m.kind.title
    m.areaName?.let { a -> return if (a == "This area") L("%@ in this area", what) else L("%@ in %@", what, locCity(a)) }
    if (m.unplaced && m.withFriends.isEmpty()) return L("%@ in this area", what)
    return if (m.withFriends.isEmpty()) L("%@ near you", what) else m.groupLine(ExploreModel.GroupLine.Title(what))
}

/** Search, area and kind, filters. */
@Composable
private fun Bar(m: ExploreModel, typing: Boolean, setTyping: (Boolean) -> Unit, onClose: () -> Unit, onFilters: () -> Unit, onSubmit: () -> Unit, modifier: Modifier) {
    val focus = remember { FocusRequester() }
    val f = LocalFocusManager.current
    val scope = rememberCoroutineScope()
    Column(modifier.fillMaxWidth().background(Theme.ground).windowInsetsPadding(WindowInsets.statusBars).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 12.dp), Arrangement.spacedBy(12.dp)) {
        if (!typing) Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            IconCircle("xmark", L("Close"), size = 44.dp, action = onClose)
            Text(L("Find a spot"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).heightIn(min = 44.dp).quiet(CircleShape).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Icon(sf("magnifyingglass"), null, Modifier.size(18.dp), tint = Ember.ink2)
                Box(Modifier.weight(1f)) {
                    if (m.query.isEmpty()) Text(L("Search an area or a spot"), style = Typo.body, color = Ember.ink3)
                    BasicTextField(m.query, { m.type(it) }, Modifier.fillMaxWidth().focusRequester(focus).onFocusChanged { if (it.isFocused) setTyping(true) },
                        textStyle = Typo.body.copy(color = Ember.ink), singleLine = true, cursorBrush = SolidColor(Theme.primary),
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false), keyboardActions = KeyboardActions(onSearch = { onSubmit() }))
                }
                if (m.query.isNotEmpty()) Icon(sf("xmark.circle.fill"), L("Clear the search"), Modifier.size(20.dp).pressable(feel = Feel.Light) { m.type("") }, tint = Ember.ink3)
            }
            if (typing) Text(L("Cancel"), Modifier.pressable(feel = Feel.Light) { m.type(""); setTyping(false); f.clearFocus() }, style = Typo.body, color = Ember.link)
        }
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) {
            val a = m.areaName
            if (a != null) Removable(loc(a), "mappin", Modifier.semantics { contentDescription = L("%@. Clear, back to near me", loc(a)) }) { scope.launch { m.nearMe() } }
            else FilterChipLike(L("Near me"), "location.fill", !m.unplaced, chevron = false) { scope.launch { m.nearMe() } }
            m.text?.let { t -> Removable("\u201C$t\u201D", "magnifyingglass", Modifier.semantics { contentDescription = L("Clear %@", t) }) { m.clearText() } }
            for (e in Experience.entries) Chip(e.title, selected = m.text == null && m.kind == e) { m.chooseKind(e) }
        }
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) {
            val price = m.maxPrice?.let { if (it == 1) L("Budget") else L("Up to %@", ExploreFilterRules.prices[it - 1]) }
            FilterChipLike(L("Within %@", ExploreFilterRules.label(m.radius)), "point.topleft.down.to.point.bottomright.curvepath", false, action = onFilters)
            FilterChipLike(m.cuisine?.let(::loc) ?: L("Cuisine"), "fork.knife", m.cuisine != null, action = onFilters)
            FilterChipLike(price ?: L("Price"), "creditcard", price != null, action = onFilters)
            Chip(L("Open now"), selected = m.openNow) { m.openNow = !m.openNow }
            Chip(L("Hit list"), selected = m.hitListOnly) { m.hitListOnly = !m.hitListOnly }
            Chip(L("Friends loved"), selected = m.friendsOnly) { m.friendsOnly = !m.friendsOnly }
        }
    }
    Hairline()
}

@Composable
private fun FilterChipLike(title: String, icon: String, on: Boolean, chevron: Boolean = true, action: () -> Unit) {
    Row(Modifier.heightIn(min = 34.dp).then(if (on) Modifier.background(Ember.selectedFill, CircleShape) else Modifier.glass(CircleShape, dark = true, shadow = false)).clip(CircleShape)
        .pressable(feel = Feel.Selection, action = action).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        val tint = if (on) Ember.selectedText else Ember.ink
        Icon(sf(icon), null, Modifier.size(13.dp), tint = tint)
        Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = tint, maxLines = 1)
        if (chevron) Icon(sf("chevron.down"), null, Modifier.size(10.dp), tint = tint)
    }
}

/** A selected chip with a cross: the area, or a typed search. */
@Composable
private fun Removable(title: String, icon: String, modifier: Modifier = Modifier, action: () -> Unit) {
    Row(modifier.heightIn(min = 34.dp).background(Ember.selectedFill, CircleShape).clip(CircleShape).pressable(feel = Feel.Selection, action = action).padding(horizontal = 16.dp),
        Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Icon(sf(icon), null, Modifier.size(13.dp), tint = Ember.selectedText)
        Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.selectedText, maxLines = 1)
        Icon(sf("xmark"), null, Modifier.size(10.dp), tint = Ember.selectedText)
    }
}

/** Suggestions while typing. */
@Composable
private fun Suggestions(m: ExploreModel, finder: PlaceSearch, asked: Boolean, resolving: Boolean, modifier: Modifier, nearMe: () -> Unit, pick: (AppleSuggestion) -> Unit, find: () -> Unit, openFound: (Place) -> Unit) {
    Column(modifier.background(Theme.ground).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp)) {
        SuggestionRow("location.fill", L("Near me"), L("Spots around you"), action = nearMe)
        Hairline()
        for (c in m.completions) {
            val subtitle = c.lines.getOrNull(1) ?: ""
            val plain = subtitle.isEmpty() || subtitle.contains("search", true)
            SuggestionRow(if (plain) "magnifyingglass" else "mappin.and.ellipse", c.lines.firstOrNull() ?: "", subtitle) { pick(c) }
            Hairline()
        }
        if (m.query.isNotBlank()) {
            when {
                !asked -> SuggestionRow("fork.knife", L("Search"), "\u201C${m.query}\u201D", action = find)
                finder.loading -> Box(Modifier.fillMaxWidth().padding(vertical = 20.dp), Alignment.Center) { Spinner() }
                finder.items.isEmpty() -> SuggestionRow("fork.knife", L("We couldn't find a place with that name."), "") {}
                else -> for (p in finder.items.take(8)) { SuggestionRow("fork.knife", p.name, p.subtitle) { openFound(p) }; Hairline() }
            }
            if (asked && !finder.loading) SuggestionRow("mappin.and.ellipse", L("Can't find it?"), L("Put it on the map yourself.")) {
                com.adityavaidya.chili.app.search.SearchDoors.addByHand(m.query.trim()) { p -> openFound(p) }
            }
        }
        if (resolving) SuggestionRow("mappin.and.ellipse", L("Finding the area"), L("One moment"), Modifier.graphicsLayer { alpha = 0.4f }) {}
    }
}

@Composable
private fun SuggestionRow(icon: String, title: String, subtitle: String, modifier: Modifier = Modifier, action: () -> Unit) {
    Row(modifier.fillMaxWidth().rowPress(action = action).padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Icon(sf(icon), null, Modifier.size(24.dp).padding(2.dp), tint = Ember.link)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(title, style = Typo.headline, color = Ember.ink, maxLines = 2)
            if (subtitle.isNotEmpty()) Text(subtitle, style = Typo.secondary, color = Ember.ink2, maxLines = 2)
        }
    }
}

/** Tap who's coming: their spots and tastes go into the picks. */
/** "Pick for me" and "Pick with friends". Side by side they share the width, and the longer one keeps to its words.
 *  On a small phone the longer one says it shorter; if even that doesn't fit, one goes under the other. */
@Composable
private fun Ways(modifier: Modifier, surprise: () -> Unit, showdown: () -> Unit) {
    val feel = com.adityavaidya.chili.kit.nav.rememberFeel()
    val door = com.adityavaidya.chili.core.Switches.pickForMe
    val whole = L("Pick with friends")
    val a = @Composable { QuietButton(L("Pick for me"), icon = "dice", height = 44.dp) { feel(Feel.Selection); surprise() } }
    val b = @Composable { short: Boolean -> QuietButton(if (short) L("With friends") else whole, Modifier.semantics { contentDescription = whole }, icon = "person.2", height = 44.dp) { feel(Feel.Selection); showdown() } }
    if (!door) { Box(modifier.fillMaxWidth()) { b(false) }; return }
    androidx.compose.ui.layout.SubcomposeLayout(modifier.fillMaxWidth()) { c ->
        val gap = 8.dp.roundToPx(); val room = c.maxWidth - gap
        val first = subcompose("a") { a() }.first(); val wa = first.maxIntrinsicWidth(Constraints.Infinity)
        for (short in listOf(false, true)) {
            val second = subcompose(short) { b(short) }.first(); val wb = second.maxIntrinsicWidth(Constraints.Infinity)
            if (wa + wb > room) continue
            val x = (room / 2).coerceIn(wa, room - wb)
            val p = first.measure(Constraints.fixedWidth(x)); val q = second.measure(Constraints.fixedWidth(room - x))
            return@SubcomposeLayout layout(c.maxWidth, maxOf(p.height, q.height)) { p.place(0, 0); q.place(x + gap, 0) }
        }
        val w = Constraints.fixedWidth(c.maxWidth); val p = first.measure(w); val q = subcompose("under") { b(false) }.first().measure(w)
        layout(c.maxWidth, p.height + gap + q.height) { p.place(0, 0); q.place(0, p.height + gap) }
    }
}

@Composable
private fun WithFriends(m: ExploreModel, modifier: Modifier) {
    val sharing = Store.friends.filter { FriendProfiles.summary(it).sharing }
    if (sharing.isEmpty()) return
    Column(modifier, Arrangement.spacedBy(8.dp)) {
        Text(if (m.withFriends.isEmpty()) L("Who's coming?") else m.groupLine(ExploreModel.GroupLine.Picking), style = TypoStep.Group.style, color = Ember.ink)
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(start = (Theme.margin - 6).dp, end = Theme.margin.dp), Arrangement.spacedBy(8.dp), Alignment.Top) {
            for (f in sharing) com.adityavaidya.chili.app.friends.FriendPickFace(f, m.withFriends.any { it.id == f.id }, 46.dp) { m.toggle(f) }
        }
    }
}

@Composable
private fun Empty(m: ExploreModel) {
    Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(16.dp)) {
        Text(if (Connectivity.online) L("Nothing here yet. Try a wider area or another kind.") else L("You're offline, and picks need a signal."), style = TypoStep.Group.style, color = Ember.ink)
        if (m.openNow || m.hitListOnly || m.friendsOnly || m.maxPrice != null || m.cuisine != null)
            GlassButton(L("Clear filters"), icon = "line.3.horizontal.decrease") { m.openNow = false; m.hitListOnly = false; m.friendsOnly = false; m.maxPrice = null; m.chooseCuisine(null) }
        else if (m.radius < 40_000) GlassButton(L("Wider area"), icon = "arrow.up.left.and.arrow.down.right") { m.widen() }
    }
}

@Composable
private fun PlaceholderRow() {
    Row(Modifier.height(72.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(44.dp).clip(RoundedCornerShape(10.dp)).background(Ember.wash))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Box(Modifier.size(160.dp, 12.dp).clip(CircleShape).background(Ember.wash))
            Box(Modifier.size(100.dp, 10.dp).clip(CircleShape).background(Ember.wash))
        }
    }
}

@Composable
private fun Row(s: ExploreSpot, m: ExploreModel, picked: Boolean, onOpen: () -> Unit) {
    val saved = Store.wantToGo.any { it.id == s.place.id }
    Column(Modifier.background(if (picked) Ember.wash else Color.Transparent)) {
        ExploreRow(s, m.distanceOrigin, saved, onOpen) { Store.setHitList(s.place, !saved) }
        Hairline()
    }
}

// MARK: - Recommend's bottom sheet

/** A sheet you drag between three heights. It is always laid out at full height and only slides. */
@Composable
fun ExploreSheet(detent: SheetHeight, setDetent: (SheetHeight) -> Unit, full: Dp, modifier: Modifier = Modifier, header: @Composable () -> Unit, content: @Composable (bottomGap: Dp) -> Unit) {
    val d = LocalDensity.current
    val tallest = max(0f, full.value - 8)
    fun height(x: SheetHeight) = when (x) { SheetHeight.Low -> min(170f, full.value * 0.3f); SheetHeight.Mid -> full.value * 0.6f; SheetHeight.High -> tallest }
    val offset = remember { Animatable(tallest - height(detent)) }
    var dragging by remember { mutableStateOf(false) }
    LaunchedEffect(detent, full) { if (!dragging) offset.animateTo(tallest - height(detent), spring(dampingRatio = 0.86f, stiffness = 380f)) }
    val scope = rememberCoroutineScope()
    Column(modifier.fillMaxWidth().height(tallest.dp).offset { IntOffset(0, with(d) { offset.value.dp.roundToPx() }) }
        .shadow(14.dp, RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp), ambientColor = Ember.shadow.copy(alpha = 0.18f), spotColor = Ember.shadow.copy(alpha = 0.18f))
        .background(Theme.ground, RoundedCornerShape(topStart = 26.dp, topEnd = 26.dp))) {
        Box(Modifier.fillMaxWidth()
            .pointerInput(full) {
                var velocity = 0f
                detectVerticalDragGestures(onDragStart = { dragging = true; velocity = 0f }, onDragEnd = {
                    dragging = false
                    val shown = tallest - offset.value - velocity * 0.15f
                    val next = SheetHeight.entries.minByOrNull { abs(height(it) - shown) } ?: SheetHeight.Mid
                    setDetent(next)
                    scope.launch { offset.animateTo(tallest - height(next), spring(dampingRatio = 0.86f, stiffness = 380f)) }
                }, onDragCancel = { dragging = false; scope.launch { offset.animateTo(tallest - height(detent)) } }) { _, dy ->
                    val dyDp = dy / density
                    velocity = dyDp / 0.016f * 0.1f + velocity * 0.9f
                    scope.launch { offset.snapTo((offset.value + dyDp).coerceIn(0f, tallest - height(SheetHeight.Low))) }
                }
            }
            .pressable(feel = Feel.Light, shrink = false) { setDetent(when (detent) { SheetHeight.Low -> SheetHeight.Mid; SheetHeight.Mid -> SheetHeight.High; SheetHeight.High -> SheetHeight.Mid }) }) { header() }
        Hairline()
        // What hangs below the screen at this height, so the end of the list can still be reached.
        Box(Modifier.weight(1f)) { content(max(0f, tallest - height(detent)).dp) }
    }
}
