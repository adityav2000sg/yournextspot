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
import androidx.compose.ui.zIndex
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import androidx.compose.foundation.gestures.detectDragGesturesAfterLongPress
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.input.pointer.pointerInput
import coil3.compose.AsyncImage
import com.adityavaidya.chili.app.log.LogDoors
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import kotlinx.serialization.json.jsonPrimitive

/* Your guide, as it's read: a map, then every place with what to order. The preview and a friend's guide are the same screen, so what
 * you see before sharing is what they get (GuideViews.swift). */

class GuideShown(val title: String, val city: String, val intro: String?, val places: List<GuidePlace>,
                 /** Photos by place, off the web page or off this phone. */
                 val remote: Map<String, String> = emptyMap(), val local: Map<String, String> = emptyMap())

val GuidePlace.experience: Experience get() = Experience.entries.firstOrNull { it.raw == kind } ?: Experience.Restaurant
private val GuidePlace.at: Pair<Double, Double>? get() = lat?.let { a -> lng?.let { a to it } }
/** "Italian, Soho" */
private val GuidePlace.whereLine: String get() = listOfNotNull(cuisine?.let(::loc), area).filter { it.isNotEmpty() }.joinToString(", ").ifEmpty { loc(experience.single) }
private val GuidePlace.getLine: String? get() = order?.let { L("Order: %@", it) }
private fun GuidePlace.place(city: String, country: String? = null) = Place(id = key, name = name, experience = experience, cuisine = cuisine ?: experience.single, area = area ?: "", lat = lat ?: 0.0, lng = lng ?: 0.0, city = city, country = country ?: "")
private fun lower(s: String) = loc(s).lowercase(Days.locale)

/** The city behind the title, framed on its places: everything in view with room round the edge, never closer than a few streets. */
@Composable
private fun GuideMap(places: List<GuidePlace>, modifier: Modifier, top: Dp, bottom: Dp) {
    val pins = places.filter { it.at != null }; val all = pins.map { it.at!! }; val c = framed(all).map { all[it] }; if (c.isEmpty()) return
    val a = c.minOf { it.first }; val b = c.maxOf { it.first }; val x = c.minOf { it.second }; val y = c.maxOf { it.second }
    val r = MapRegion((a + b) / 2, (x + y) / 2, kotlin.math.max(0.012, (b - a) * 1.35), kotlin.math.max(0.012, (y - x) * 1.35)); val said = L("Map of %lld places", pins.size)
    Box(modifier.semantics { contentDescription = said }) {
        AppleMap(pins.map { MapPin(it.key, it.lat!!, it.lng!!, PinFace.Been(it.experience), title = it.name, cluster = false) }, LocalDark.current, Modifier.fillMaxSize(), start = r, topInset = top, bottomInset = bottom, still = true)
        Box(Modifier.matchParentSize().pointerInput(Unit) {})
    }
}

/** What can be done to a place while the guide is being made. */
class GuideEditing(val open: (GuidePlace) -> Unit, val move: (String, String) -> Unit, val nudge: (GuidePlace, Int) -> Unit)

private const val MAP = 340
private const val LAP = 32

/** A place being held: where the finger is, and where every place on the screen stands. */
private class Dragging {
    val spots = mutableStateMapOf<String, Rect>()
    var key by mutableStateOf<String?>(null); var finger by mutableStateOf(Offset.Zero); var from = Offset.Zero
    val over: String? get() = key?.let { k -> spots.entries.firstOrNull { it.key != k && it.value.contains(finger) }?.key }
}

/**
 * A guide: its city on a map, whose it is, then the places as pictures. The first three lead. The person making it works on this same
 * page: `edit` puts a pencil on every place, `head` adds what only they see.
 */
@Composable
fun GuidePage(shown: GuideShown, edit: GuideEditing? = null, leading: @Composable () -> Unit, trailing: @Composable RowScope.() -> Unit = {}, button: (@Composable () -> Unit)? = null, foot: (@Composable () -> Unit)? = null, head: (@Composable () -> Unit)? = null) {
    val list = rememberLazyListState(); val d = LocalDensity.current; val drag = remember { Dragging() }
    val mapped = mapsOpen && shown.places.any { it.at != null }; val top = shown.places.take(GuideLayout.first); val rest = shown.places.drop(GuideLayout.first)
    val past by remember { derivedStateOf { list.firstVisibleItemIndex > 0 || list.firstVisibleItemScrollOffset > with(d) { (MAP - 120).dp.toPx() } } }
    val side = Modifier.padding(horizontal = Theme.margin.dp); var tall by remember { mutableIntStateOf(0) }; var topAt by remember { mutableFloatStateOf(0f) }
    // Held near the top or the foot, the page moves on under it.
    LaunchedEffect(drag.key) { while (drag.key != null) { val y = drag.finger.y - topAt; val edge = with(d) { 96.dp.toPx() }; val step = when { y < edge -> (y - edge) / 6; y > tall - edge -> (y - tall + edge) / 6; else -> 0f }; if (step != 0f) list.scrollBy(step); withFrameNanos {} } }
    Column(Modifier.fillMaxSize().background(Theme.ground).imePadding()) {
        Box(Modifier.weight(1f).onGloballyPositioned { tall = it.size.height; topAt = it.positionInWindow().y }) {
            LazyColumn(Modifier.fillMaxSize(), list, PaddingValues(bottom = 32.dp + if (button == null) 24.dp else 0.dp)) {
                item("head") {
                    Box(Modifier.fillMaxWidth()) {
                        // Apple's name sits at the foot of the map, so the map keeps that much clear of the page laid over it.
                        if (mapped) GuideMap(shown.places, Modifier.fillMaxWidth().height(MAP.dp), 64.dp, (LAP + 4).dp)
                        Column(Modifier.fillMaxWidth().padding(top = if (mapped) (MAP - LAP).dp else 60.dp).background(Theme.ground, if (mapped) androidx.compose.foundation.shape.RoundedCornerShape(topStart = LAP.dp, topEnd = LAP.dp) else RectangleShape).then(side).padding(top = 24.dp), Arrangement.spacedBy(12.dp)) {
                            Text(shown.title, Modifier.semantics { heading() }, style = TypoStep.Hero.style, color = Ember.ink)
                            if (edit == null) Text(shown.intro?.ifEmpty { null } ?: L("%lld places, with what to order", shown.places.size), style = Typo.body, color = Ember.ink2)
                            head?.invoke()
                        }
                    }
                }
                if (top.isNotEmpty()) {
                    if (rest.isNotEmpty() || edit != null) item("top") {
                        Column(side.padding(top = 32.dp), Arrangement.spacedBy(4.dp)) {
                            if (rest.isNotEmpty()) TitleLine(L("Top three"))
                            if (edit != null && shown.places.size > 1) Text(L("Hold a place to move it. The first three are shown larger."), style = Typo.subheadline, color = Ember.ink2)
                        }
                    }
                    top.forEachIndexed { i, p -> item("w" + p.key) { Held(p, drag, side.padding(top = if (i == 0 && rest.isEmpty() && edit == null) 32.dp else 12.dp)) { Entry(p, shown, edit, drag, list, it) { m -> WideTile(p, shown, m) } } } }
                }
                if (rest.isNotEmpty()) {
                    item("more") { TitleLine(L("More places"), modifier = side.padding(top = 32.dp)) }
                    for (r in GuideLayout.rows(rest)) item("r" + r[0].key) {
                        if (r.size == 1) Held(r[0], drag, side.padding(top = 12.dp)) { Entry(r[0], shown, edit, drag, list, it) { m -> WideTile(r[0], shown, m, small = true) } }
                        else Box(side.padding(top = 12.dp).then(if (r.any { it.key == drag.key }) Modifier.zIndexed() else Modifier)) { Pairs(r) { p, m -> Entry(p, shown, edit, drag, list, m) { n -> SmallTile(p, TilePhoto(shown.local[p.key], shown.remote[p.key]), shown.city, n) } } }
                    }
                }
                if (foot != null) item("foot") { Box(side.padding(top = 32.dp)) { foot() } }
            }
            val ground by animateFloatAsState(if (past) 1f else 0f, Weight.fade(), label = "bar")
            Row(Modifier.fillMaxWidth().background(Theme.ground.copy(alpha = ground)).height(60.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { leading(); Spacer(Modifier.weight(1f)); trailing() }
        }
        button?.invoke()
    }
}
private fun Modifier.zIndexed() = this.then(Modifier.zIndex(1f))
@Composable
private fun Held(p: GuidePlace, drag: Dragging, modifier: Modifier, content: @Composable (Modifier) -> Unit) = Box(modifier.then(if (drag.key == p.key) Modifier.zIndexed() else Modifier)) { content(Modifier) }

/** One place on the page. Being made, it opens what's said about it, and can be held and dropped somewhere else. */
@Composable
private fun Entry(p: GuidePlace, shown: GuideShown, edit: GuideEditing?, drag: Dragging, list: LazyListState, modifier: Modifier, tile: @Composable (Modifier) -> Unit) {
    if (edit == null) { Box(modifier) { tile(Modifier.fillMaxWidth()) }; return }
    val i = shown.places.indexOf(p); val feel = rememberFeel(); val say = L("Change what it says"); val up = L("Move up"); val down = L("Move down"); var coords by remember { mutableStateOf<LayoutCoordinates?>(null) }
    val held = drag.key == p.key; val over by animateFloatAsState(if (drag.over == p.key) 0.6f else 1f, Weight.fade(), label = "over"); val lift by animateFloatAsState(if (held) 1.03f else 1f, Weight.settle(), label = "lift")
    val move by rememberUpdatedState(edit.move)
    DisposableEffect(p.key) { onDispose { if (drag.key != p.key) drag.spots.remove(p.key) } }
    Box(modifier.onGloballyPositioned { coords = it; if (!held) drag.spots[p.key] = it.boundsInWindow() }
        .graphicsLayer { alpha = over; scaleX = lift; scaleY = lift; if (held) { val o = coords?.takeIf { it.isAttached }?.positionInWindow() ?: Offset.Zero; translationX = drag.finger.x - drag.from.x - o.x; translationY = drag.finger.y - drag.from.y - o.y } }
        .pointerInput(p.key) {
            detectDragGesturesAfterLongPress(
                onDragStart = { at -> drag.from = at; drag.finger = (coords?.positionInWindow() ?: Offset.Zero) + at; drag.key = p.key; feel(Feel.Medium) },
                onDragEnd = { val o = drag.over; drag.key = null; if (o != null) { move(p.key, o); feel(Feel.Selection) } }, onDragCancel = { drag.key = null },
            ) { c, by -> c.consume(); drag.finger += by }
        }
        .semantics { customActions = listOfNotNull(if (i > 0) CustomAccessibilityAction(up) { edit.nudge(p, -1); true } else null, if (i < shown.places.size - 1) CustomAccessibilityAction(down) { edit.nudge(p, 1); true } else null) }
        .pressable(shrink = false) { edit.open(p) }.semantics { onClick(say, null) }) {
        tile(Modifier.fillMaxWidth())
        Box(Modifier.align(Alignment.TopEnd).padding(12.dp).size(36.dp).background(Ember.paper, CircleShape), Alignment.Center) { Icon(sf("pencil"), null, Modifier.size(18.dp), tint = Theme.inkOnLight) }
    }
}
@Composable
private fun WideTile(p: GuidePlace, shown: GuideShown, modifier: Modifier, small: Boolean = false) =
    SpotTile(p.place(shown.city), modifier, p.whereLine, p.getLine, p.note, if (small) 208.dp else 252.dp, if (small) TypoStep.Title else TypoStep.Large, TilePhoto(shown.local[p.key], shown.remote[p.key]), verdict(p))
private fun verdict(p: GuidePlace): (@Composable () -> Unit)? = Rating.entries.firstOrNull { it.raw == p.verdict }?.let { r -> { VerdictPill(r, p.vibe?.let(::lower)) } }

/** Half as wide: its photo or its street, with its name, what to get and the verdict. The picture is as tall on every one, so two side by side line up. */
@Composable
private fun SmallTile(p: GuidePlace, given: TilePhoto, city: String, modifier: Modifier) = BoxWithConstraints(modifier.clip(corner(Corner.tile)).semantics(mergeDescendants = true) {}) {
    val narrow = maxWidth < 160.dp; val map = 96.dp; var tall by remember { mutableIntStateOf(0) }; val top = with(LocalDensity.current) { map.toPx() }
    Box(Modifier.matchParentSize().onSizeChanged { tall = it.height }) {
        if (given.model != null) { AsyncImage(given.model, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop); Box(Modifier.fillMaxSize().background(photoShade(top / tall.coerceAtLeast(1)))) }
        // Narrower than this, Apple leaves its name off.
        else if (p.at != null && !narrow) Column { StreetMap(p.place(city), Modifier.fillMaxWidth().height(map)); KindLight(p.experience, Modifier.fillMaxWidth().weight(1f)) }
        else KindLight(p.experience)
    }
    Column(Modifier.fillMaxWidth().heightIn(min = 208.dp).padding(top = map).padding(16.dp), Arrangement.spacedBy(4.dp)) {
        FullName(p.name, step = TypoStep.Section, color = Ember.paper)
        Text(p.whereLine, style = Typo.subheadline, color = Ember.paper.copy(alpha = 0.88f))
        p.getLine?.let { Text(it, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper) }
        Rating.entries.firstOrNull { it.raw == p.verdict }?.let { r -> Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { RatingMark(r, 26.dp); Text(r.short, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper) } }
    }
}

// MARK: - Making it

private fun guideTitle(name: String?, city: String): String { val first = name?.split(" ")?.firstOrNull() ?: ""; return if (first.isEmpty()) L("Your guide to %@", locCity(city)) else L("%@'s guide to %@", first, locCity(city)) }
/** Your own guide as the page takes it, with its photos off this phone. */
private fun mine(city: String, places: List<GuidePlace>, name: String?) = GuideShown(guideTitle(name, city), city, GuideStore.choices(city).intro, places, local = places.mapNotNull { p -> p.photoId?.let(GuideStore.photoFile)?.let { p.key to it } }.toMap())

@Composable
fun GuideEditor(city: String, startSeen: Boolean = false) = Column(Modifier.fillMaxSize()) { SheetPages { GuideMaking(city, startSeen) } }

@Composable
private fun GuideMaking(city: String, startSeen: Boolean) {
    val close = LocalDismiss.current; val pages = LocalPages.current; val feel = rememberFeel(); val scope = rememberCoroutineScope(); val context = LocalContext.current; val name = Session.user?.displayName
    val c = GuideStore.choices(city); fun set(n: GuideChoices) = GuideStore.set(n, city)
    var editing by remember { mutableStateOf<GuidePlace?>(null) }; var offering by remember { mutableStateOf(false) }; var stopping by remember { mutableStateOf(false) }; var problem by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { if (startSeen) pages.push(GuideSeen(city)); GuideStore.load() }
    val out = GuideStore.out(city); val live = out?.live == true
    // Every place and the photos: with Pro, where it isn't on sale, and in a guide made there. Without Pro there's one city; this would be the second.
    val whole = Pro.works || out?.whole == true; val second = !whole && GuideStore.out.any { !it.city.equals(city, true) }
    val visits = Store.visits; val all = remember(visits, c) { GuideStore.draft(city) }; val going = GuideDraft.goesOut(all, whole); val left = all.size - going.size
    fun move(key: String, other: String) { val keys = all.map { it.key }.toMutableList(); val from = keys.indexOf(key); val to = keys.indexOf(other); if (from < 0 || to < 0) return; keys.removeAt(from); keys.add(minOf(to, keys.size), key); set(c.copy(sequence = keys)) }
    fun nudge(p: GuidePlace, by: Int) { val keys = all.map { it.key }.toMutableList(); val i = keys.indexOf(p.key); if (i < 0 || i + by !in keys.indices) return; keys[i] = keys[i + by].also { keys[i + by] = keys[i] }; set(c.copy(sequence = keys)) }
    GuidePage(mine(city, going, name), GuideEditing({ feel(Feel.Light); editing = it }, ::move, ::nudge),
        leading = { CloseButton { close() } },
        trailing = {
            if (all.isNotEmpty()) IconCircle("eye", L("See what people will see"), size = 44.dp) { pages.push(GuideSeen(city)) }
            if (live) TapMenu(listOf(MenuItem(L("Copy the link"), "link") { out?.let { Leave.copy(context, it.url); Store.banner = L("Copied.") } }, MenuItem(L("Stop sharing"), "eye.slash", destructive = true) { stopping = true }), L("Guide options")) { IconCircleLabel("ellipsis", 44.dp) }
        },
        button = if (all.isEmpty()) null else ({ GuideShare(city, going, second) }),
        foot = { Column(verticalArrangement = Arrangement.spacedBy(32.dp)) {
            if (all.isEmpty()) Text(L("Log a place in %@ that you recommend and it will appear here.", locCity(city)), style = Typo.body, color = Ember.ink2)
            if (left > 0) Row(Modifier.fillMaxWidth().rowPress { offering = true }.heightIn(min = 44.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(L("The other %lld come with Chili Pro", left), Modifier.weight(1f), style = TypoStep.Group.style, color = Ember.ink); EmberChevron() }
            if (all.isNotEmpty()) GuidePrivacy()
        } },
    ) {
        if (live && out != null && out.opens > 0) Text(listOfNotNull(L("Opened %lld times", out.opens), out.gets?.takeIf { whole }?.let { L("%lld went to get Chili", it) }, out.saves?.takeIf { whole }?.let { L("%lld kept it", it) }).joinToString(", "),
            style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val focus = remember { FocusRequester() }
            Row(Modifier.fillMaxWidth().background(Ember.wash, corner(Corner.tile)).padding(16.dp), Arrangement.spacedBy(12.dp)) {
                PlainField(c.intro, { set(c.copy(intro = it.take(240))) }, L("Add an introduction"), Modifier.weight(1f), lines = 5, focus = focus); Icon(sf("pencil"), null, Modifier.size(20.dp), tint = Ember.ink2)
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Switch(L("Your photos"), c.photos && whole) { on -> if (on && !whole) offering = true else set(c.copy(photos = on)) }
                    Switch(L("Your notes"), c.notes) { set(c.copy(notes = it)) }
                }
                val without = all.filter { it.photoId == null }.map { it.key }.toSet()
                val waiting = if (!c.photos || !whole) 0 else Store.visits.filter { it.place.id in without && !it.isJustMe && it.photoFiles.isNotEmpty() }.map { it.place.id }.toSet().size
                Text(if (waiting > 0) L("%lld are still being backed up, and join when they're done", waiting) else L("People with the link see only what you turn on."), style = Typo.subheadline, color = Ember.ink2)
            }
        }
    }
    val stopped = L("The link doesn't open it any more."); val still = L("It's still shared. Check your connection and try again.")
    Choice(stopping, { stopping = false }, L("Stop sharing? The link won't open for anyone."), buttons = listOf(DialogButton(L("Stop sharing"), ButtonKind.Destructive) { stopping = false; scope.launch { if (GuideStore.stop(city)) Store.banner = stopped else problem = still } }))
    Problem(problem) { problem = null }; Offer(offering) { offering = false }
    SheetFor(editing, { editing = null }) { p ->
        GuidePlaceEditor(p, city, p.photoId?.let(GuideStore.photoFile), c.photos && whole, { order, line ->
            val n = GuideStore.choices(city); set(n.copy(orders = if (order != null) n.orders + (p.key to order) else n.orders, lines = if (line != null) n.lines + (p.key to line) else n.lines))
        }) { val n = GuideStore.choices(city); set(n.copy(out = n.out + p.key)) }
    }
}
@Composable
private fun Switch(title: String, on: Boolean, set: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(title, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); Toggle(on, title, onChange = set) }
@Composable
private fun Problem(said: String?, done: () -> Unit) { var last by remember { mutableStateOf("") }; if (said != null) last = said; Alert(said != null, done, last, buttons = listOf(DialogButton(L("OK")) { done() })) }
@Composable
private fun Offer(show: Boolean, done: () -> Unit) = FullCover(show, done) { val close = LocalDismiss.current; CompositionLocalProvider(LocalDark provides true) { ChiliProView(ProFrom.guide, carriesOn = true, close = close) } }

/** What it says about one place, with the place itself on top, changing as you type. */
@Composable
private fun ColumnScope.GuidePlaceEditor(place: GuidePlace, city: String, photo: String?, photos: Boolean, save: (String?, String?) -> Unit, remove: () -> Unit) {
    val close = LocalDismiss.current; val feel = rememberFeel(); val focus = remember { FocusRequester() }
    val dishes = remember(place.key) { Store.visits.filter { it.place.id == place.key && !it.isJustMe }.flatMap { it.orderItems }.sortedByDescending { it.star }.map { it.name }.filter { it.length > 1 }.distinctBy { it.lowercase() }.take(6) }
    var order by remember(place.key) { mutableStateOf(place.order ?: "") }; var line by remember(place.key) { mutableStateOf(place.note ?: "") }
    // Typing a dish that isn't one you've logged there.
    var other by remember(place.key) { mutableStateOf(order.isNotEmpty() && dishes.none { it.equals(order, true) }) }; var typing by remember { mutableStateOf(false) }
    LaunchedEffect(typing) { if (typing) { delay(50); runCatching { focus.requestFocus() }; typing = false } }
    val now = place.copy(order = order.trim().ifEmpty { null }, note = line.trim().ifEmpty { null }); val latest = Store.visits.filter { it.place.id == place.key && !it.isJustMe }.maxByOrNull { it.visitDate }
    SheetBar("")
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(32.dp)) {
        SpotTile(now.place(city), Modifier, now.whereLine, now.getLine, now.note, 224.dp, given = TilePhoto(local = photo), lead = verdict(place))
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(L("What should they order?"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            if (dishes.isNotEmpty()) Flow(spacing = 8.dp) {
                dishes.forEach { d -> Chip(d, selected = !other && order.equals(d, true), inset = 16.dp) { other = false; order = if (order == d) "" else d } }
                Chip(L("Something else"), selected = other, inset = 16.dp) { if (!other) order = ""; other = true; typing = true }
            }
            if (other || dishes.isEmpty()) Written(order, L("What to order"), 120, focus) { order = it }
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text(L("Why do you recommend it?"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink); Written(line, L("Write a short note"), 240) { line = it } }
        Flow(spacing = 12.dp) {
            if (photos && photo == null && latest != null && GuideParts.editVisit != null) QuietButton(L("Add a photo"), icon = "camera", height = 44.dp) { GuideParts.editVisit?.invoke(latest) }
            QuietButton(L("Remove from the guide"), icon = "minus.circle", height = 44.dp) { feel(Feel.Light); remove(); close() }
        }
    }
    Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
        // Only what changed is yours to keep: the rest goes on following your visits.
        EmberButton(L("Done")) { save(if (order == (place.order ?: "")) null else order, if (line == (place.note ?: "")) null else line); close() }
    }
}
@Composable
private fun Written(value: String, hint: String, most: Int, focus: FocusRequester? = null, set: (String) -> Unit) = Box(Modifier.fillMaxWidth().background(Ember.wash, corner(Corner.tile)).padding(16.dp)) { PlainField(value, { set(it.take(most)) }, hint, Modifier.fillMaxWidth(), lines = 6, focus = focus) }

/** What a guide opens that another part of the app builds. */
object GuideParts {
    /** The full log card for a visit, to add a photo to it (LogVisitView). */
    var editVisit: ((Visit) -> Unit)? = null
}

// MARK: - What people will see

@Composable
private fun GuidePrivacy() = Text(L("Anyone with the link can see this page. Dates and who you went with aren't included."), style = Typo.footnote, color = Ember.ink2)

/** The same page with nothing to change on it. */
class GuideSeen(val city: String) : Page
@Composable
fun GuidePreview(city: String) {
    val pages = LocalPages.current; val whole = Pro.works || GuideStore.out(city)?.whole == true; val visits = Store.visits; val c = GuideStore.choices(city)
    val places = remember(visits, c, whole) { GuideDraft.goesOut(GuideStore.draft(city), whole) }
    GuidePage(mine(city, places, Session.user?.displayName), leading = { IconCircle("chevron.left", L("Back"), size = 44.dp) { pages.pop() } },
        button = { GuideShare(city, places, !whole && GuideStore.out.any { !it.city.equals(city, true) }) }, foot = { GuidePrivacy() })
}

/** The one button under a guide you're making. `second`: without Pro there's one city, and this would be another. */
@Composable
private fun GuideShare(city: String, places: List<GuidePlace>, second: Boolean) {
    val scope = rememberCoroutineScope(); val context = LocalContext.current; var sending by remember { mutableStateOf(false) }; var problem by remember { mutableStateOf<String?>(null) }; var offering by remember { mutableStateOf(false) }
    val words = L("My guide to %@, on Chili", locCity(city)); val title = guideTitle(Session.user?.displayName, city)
    Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
        EmberButton(if (sending) L("Getting the link…") else L("Share the link"), enabled = !sending && places.isNotEmpty()) {
            if (second) offering = true else { sending = true; scope.launch {
                try { when (val s = GuideStore.send(city, places)) { is GuideStore.Sent.Ok -> Leave.share(context, words + "\n" + s.url, title); GuideStore.Sent.NeedsPro -> offering = true; is GuideStore.Sent.Failed -> problem = s.why } } finally { sending = false }
            } }
        }
    }
    Problem(problem) { problem = null }; Offer(offering) { offering = false }
}

// MARK: - Someone's guide, opened

@Serializable private data class OpenReply(val token: String? = null, val city: String, val country: String? = null, val intro: String? = null, val owner: OpenOwner, val places: List<JsonObject> = emptyList())
@Serializable private data class OpenOwner(val id: String, val name: String)
private sealed interface Opening { data object Loading : Opening; class Ready(val r: OpenReply, val places: List<GuidePlace>, val photos: Map<String, String>) : Opening; data object Gone : Opening; data object Failed : Opening }

@Composable
fun GuideOpenView(token: String) {
    val close = LocalDismiss.current; val scope = rememberCoroutineScope(); val feel = rememberFeel(); var state by remember { mutableStateOf<Opening>(Opening.Loading) }; var kept by remember { mutableStateOf<String?>(null) }
    suspend fun load() {
        state = Opening.Loading
        state = try {
            val r = Api.call<OpenReply>("GET", "/guides/open/$token", timeoutSeconds = 12); val all = r.places.mapNotNull { o -> runCatching { Api.json.decodeFromJsonElement<GuidePlace>(o) }.getOrNull()?.let { it to o["photo"]?.let { p -> runCatching { p.jsonPrimitive.content }.getOrNull() }?.takeIf { u -> u.startsWith("http") } } }
            Opening.Ready(r, all.map { it.first }, all.mapNotNull { (p, u) -> u?.let { p.key to it } }.toMap())
        } catch (e: CancellationException) { throw e } catch (e: ApiError.Server) { if (e.said != ApiError.BUSY) Opening.Gone else Opening.Failed } catch (_: Exception) { Opening.Failed }
    }
    LaunchedEffect(token) { load() }
    fun keep(o: Opening.Ready) {
        feel(Feel.Light); val name = guideTitle(o.r.owner.name, o.r.city); val places = o.places.map { it.place(o.r.city, o.r.country) }; val ids = places.map { it.id }.toSet()
        // Kept before, from the same link: the same list, not a second one.
        kept = Store.lists.firstOrNull { l -> l.name == name && l.places.map { it.id }.toSet() == ids }?.id ?: Store.newList(name, places)
        Store.scope.launch { runCatching { Api.send("POST", "/guides/open/${o.r.token ?: token}/saved") } }
    }
    @Composable fun Foot(title: String, icon: String? = null, go: () -> Unit) = Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) { EmberButton(title, icon = icon, action = go) }
    when (val s = state) {
        is Opening.Ready -> GuidePage(GuideShown(guideTitle(s.r.owner.name, s.r.city), s.r.city, s.r.intro, s.places, remote = s.photos), leading = { CloseButton { close() } }, button = {
            val id = kept
            if (id != null) Foot(L("Open your new list")) { feel(Feel.Light); close(); Store.scope.launch { delay(400); AppRouter.openList = id } } else Foot(L("Keep all %lld", s.places.size)) { keep(s) }
        })
        else -> Column(Modifier.fillMaxSize()) {
            SheetBar("")
            Column(Modifier.weight(1f).fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 32.dp), Arrangement.spacedBy(8.dp)) {
                when (s) {
                    Opening.Gone -> Poster(L("This guide isn't shared any more."))
                    Opening.Failed -> { Poster(L("Couldn't open the guide.")); Text(L("Check your connection and try again."), style = Typo.body, color = Ember.ink2) }
                    else -> Box(Modifier.fillMaxWidth().height(320.dp), Alignment.Center) { Spinner() }
                }
            }
            if (s == Opening.Failed) Foot(L("Try again"), "arrow.clockwise") { feel(Feel.Light); scope.launch { load() } }
        }
    }
}

/** The two guide sheets, over whatever is showing. A guide asked for before Home was there is picked up once it is. */
@Composable
fun GuideSheets() {
    var opened by remember { mutableStateOf<String?>(null) }; var making by remember { mutableStateOf<String?>(null) }; var settled by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { delay(600); settled = true }
    LaunchedEffect(settled, AppRouter.openGuide, AppRouter.makeGuide) { if (settled) { AppRouter.openGuide?.let { AppRouter.openGuide = null; opened = it }; AppRouter.makeGuide?.let { AppRouter.makeGuide = null; making = it } } }
    SheetFor(opened, { opened = null }) { GuideOpenView(it) }
    SheetFor(making, { making = null }) { GuideEditor(it) }
}

/** The token of a guide's link: yournextspot://guide/<token>, https://…/g/<token>, or "@name/city" for https://…/@name/city. */
object GuideLink {
    private val hex = Regex("[0-9a-fA-F]{8,40}")
    fun token(url: android.net.Uri): String? {
        val parts = url.pathSegments.filter { it.isNotEmpty() }; val own = url.scheme == "yournextspot"
        if (!own && parts.size == 2 && parts[0].startsWith("@") && parts[0].length in 2..41 && parts[1].length in 1..80 && parts[0].drop(1).all { it.isLetterOrDigit() || it in "_.-" } && parts[1].all { it.isLetterOrDigit() || it == '-' }) return parts[0] + "/" + parts[1]
        val t = if (own) (if (url.host == "guide") parts.firstOrNull() else null) else if (parts.firstOrNull() == "g") parts.getOrNull(1) else null
        return t?.takeIf { hex.matches(it) }?.lowercase()
    }
}
