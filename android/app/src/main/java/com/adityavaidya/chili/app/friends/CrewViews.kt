package com.adityavaidya.chili.app.friends

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.kit.map.*

// Crews on Friends and a crew's own page (Crews.swift, CrewLinks.swift).

@Composable
fun CrewsSection(modifier: Modifier = Modifier, start: () -> Unit) {
    val pages = LocalPages.current; val all = Crews.all
    LaunchedEffect(Unit) { Crews.load() }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Text(L("Crews"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        if (all.isEmpty() && Crews.loadFailed) LoadFailedRow(title = L("Couldn't load your crews.")) { Crews.load() }
        else Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
            all.forEach { c -> key(c.id) { Lined(below = true) {
                val said = if (Chats.isOn) Chats.line("crew:" + c.id, null) else null
                Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Crew(c.id)) }.padding(vertical = 12.dp).heightIn(min = 36.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                    CrewPair(c.members)
                    Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                        Text(c.name, style = Typo.headline, color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        val turn = c.nextPicker?.let { if (Crews.isMe(it)) L("Your turn to pick") else L("%@'s turn to pick", FirstName.of(it.name)) }
                        val line = said?.words ?: listOfNotNull(turn, if (c.places == 0) null else L("%lld places on the list", c.places)).joinToString(", ").ifEmpty { L("%lld of you", c.members.size) }
                        Text(line, style = Typo.subheadline.copy(fontWeight = if (said?.new == true) FontWeight.SemiBold else FontWeight.Normal), color = if (said?.new == true) Ember.ink else Ember.ink2, maxLines = if (said == null) Int.MAX_VALUE else 2, overflow = TextOverflow.Ellipsis)
                    }
                    if (Chats.unread("crew:" + c.id) > 0) Box(Modifier.size(10.dp).background(Ember.ember, CircleShape).semantics { contentDescription = L("New message") })
                    EmberChevron()
                }
            } } }
            Box(Modifier.rowPress(action = start)) {
                if (all.isEmpty()) EmberRowLabel("person.3.fill", L("Start a crew"), if (Store.friends.isEmpty()) L("Name it, drop one link in the group chat, and everyone's in. No friends needed yet.") else L("The people you always eat with: a shared list, a group taste match and whose turn it is to pick"))
                else EmberRowLabel("person.3.fill", L("Start another crew"), iconWidth = 38.dp)
            }
        }
    }
}

/** The first two faces in the space of a row's icon, so a crew's name starts where every other row's words do. */
@Composable
fun CrewPair(people: List<Friend>, size: Dp = 38.dp, ring: Color = Theme.card) {
    Box(Modifier.size(size)) {
        if (people.size > 1) {
            Avatar(people[0], size * 0.68f, Modifier.align(Alignment.TopStart))
            Box(Modifier.align(Alignment.BottomEnd).drawBehind { drawCircle(ring, this.size.width / 2 + 2.dp.toPx()) }) { Avatar(people[1], size * 0.68f) }
        } else people.firstOrNull()?.let { Avatar(it, size) }
    }
}

/** Overlapping faces, with "+3" when there are more. */
@Composable
fun CrewFaces(people: List<Friend>, size: Dp = 30.dp, ring: Color = Theme.ground, max: Int = 4) {
    OverlapRow(size * 0.32f, Modifier.clearAndSetSemantics { contentDescription = people.joinToString(", ") { it.name } }) {
        people.take(max).forEach { Box(Modifier.clip(CircleShape).ringed(ring)) { Avatar(it, size) } }
        if (people.size > max) Box(Modifier.size(size).background(Ember.wash, CircleShape).ringed(ring), Alignment.Center) { Text("+${people.size - max}", style = Typo.body.copy(fontSize = fixedSp(size.value * 0.36f), fontWeight = FontWeight.Bold), color = Ember.ink) }
    }
}

/** Picking friends for a crew: a grid of faces. */
@Composable
fun CrewPeopleGrid(friends: List<Friend>, chosen: Set<String>, limit: Int, onChange: (Set<String>) -> Unit) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val n = maxOf(1, ((maxWidth + 12.dp) / 82.dp).toInt())
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { friends.chunked(n).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                row.forEach { f -> Box(Modifier.weight(1f)) { FriendPickFace(f, f.id in chosen) { if (f.id in chosen) onChange(chosen - f.id) else if (chosen.size < limit) onChange(chosen + f.id) } } }
                repeat(n - row.size) { Spacer(Modifier.weight(1f)) }
            }
        } }
    }
}

/** Name it, pick friends, Start the crew. */
@Composable
fun CrewCreateSheet(show: Boolean, onDismiss: () -> Unit, onCreated: (String) -> Unit) = Sheet(show, onDismiss) {
    var name by rememberSaveable { mutableStateOf("") }
    var chosen by remember { mutableStateOf(setOf<String>()) }
    var saving by remember { mutableStateOf(false) }
    val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    LaunchedEffect(Unit) { delay(350); runCatching { focus.requestFocus() } }
    Column(Modifier.fillMaxSize().imePadding()) {
        SheetBar(L("Start a crew"), onDismiss)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(24.dp)) {
            Quiet(L("The people you always end up eating with. You get a shared list, a map of where you've all been, and a fair rotation of who picks."))
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { EmberTitle(L("Name it")); BoxField(name, { name = it.take(40) }, "Thursday dinner lot", focus = focus) }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                EmberTitle(L("Who's in"), count = if (chosen.isEmpty()) null else "${chosen.size}")
                if (Store.friends.isEmpty()) Text(L("Name it, then drop the link in your group chat."), style = Typo.body, color = Ember.ink2)
                else { Quiet(L("Pick friends now, or skip it and drop the link in your group chat.")); CrewPeopleGrid(Store.friends, chosen, Crews.maxMembers - 1) { chosen = it } }
            }
        }
        Box(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
            EmberButton(if (saving) L("Starting…") else L("Start the crew"), icon = "person.3.fill", enabled = name.isNotBlank() && !saving) {
                saving = true
                Store.scope.launch { val id = Crews.create(name, chosen.toList()); saving = false; if (id != null) { if (chosen.isEmpty()) Crews.shareOnOpen = id; onDismiss(); onCreated(id) } }
            }
        }
    }
}

/** "Share invite link", busy while the link comes. */
@Composable
fun CrewLinkButton(id: String, modifier: Modifier = Modifier) {
    var getting by remember { mutableStateOf(false) }; val c = LocalContext.current; val scope = rememberCoroutineScope()
    EmberButton(if (getting) L("Getting the link…") else L("Share invite link"), modifier, icon = "square.and.arrow.up", enabled = !getting) { getting = true; scope.launch { shareCrew(c, id); getting = false } }
}
private suspend fun shareCrew(c: Context, id: String) { Crews.link(id)?.let { Leave.share(c, it, Crews.details[id]?.name) } }

@Composable
fun CrewView(id: String) {
    val pages = LocalPages.current; val ctx = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel(); val list = rememberLazyListState()
    val crew = Crews.details[id]
    var adding by remember { mutableStateOf(false) }; var renaming by remember { mutableStateOf(false) }; var addingPeople by remember { mutableStateOf(false) }; var takingOut by remember { mutableStateOf(false) }
    var reporting by remember { mutableStateOf(false) }; var leave by remember { mutableStateOf(false) }; var linkOff by remember { mutableStateOf(false) }; var leaving by remember { mutableStateOf(false) }; var passing by remember { mutableStateOf(false) }
    LaunchedEffect(id) { Crews.loadDetail(id) }
    LaunchedEffect(id) { if (Crews.shareOnOpen == id) { Crews.shareOnOpen = null; delay(700); shareCrew(ctx, id) } }
    LaunchedEffect(leave) { if (leave) list.animateScrollToItem(0) }
    ListPage(crew?.name ?: L("Crew"), state = list, refresh = { Crews.loadDetail(id) }, bar = { PageBar(crew?.name ?: L("Crew")) {
        if (crew != null) TapMenu(buildList {
            val room = crew.members.size < Crews.maxMembers
            if (room) add(MenuItem(L("Share invite link"), "square.and.arrow.up") { scope.launch { shareCrew(ctx, id) } })
            add(MenuItem(L("Rename"), "pencil") { renaming = true })
            if (room) add(MenuItem(L("Add people"), "person.badge.plus") { addingPeople = true })
            if (crew.yours && crew.members.size > 1) add(MenuItem(L("Take someone out"), "person.badge.minus") { takingOut = true })
            add(MenuItem(L("Report crew"), "flag") { reporting = true })
            add(MenuItem(L("Turn off the link"), "link.badge.minus", destructive = true) { linkOff = true })
            add(MenuItem(L("Leave crew"), "rectangle.portrait.and.arrow.right", destructive = true) { leave = true })
        }, L("Crew options")) { IconCircleLabel("ellipsis", 44.dp) }
    } }) {
        if (crew == null) { item { if (id in Crews.detailFailed) LoadFailedRow(Modifier.padding(top = 12.dp), L("Couldn't load the crew.")) { Crews.loadDetail(id) } else WaitingHere(Modifier.padding(top = 48.dp)) }; return@ListPage }
        item { AnimatedVisibility(leave) {
            Column(Modifier.padding(bottom = 20.dp).fillMaxWidth().plate(corner(Corner.card)).border(1.dp, Ember.ember.copy(alpha = 0.5f), corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
                Text(L("Leave %@?", crew.name), style = TypoStep.Group.style, color = Ember.ink)
                Quiet(if (crew.members.size <= 1) L("You're the last one in, so the crew and its list go with you.") else L("The crew carries on without you. Someone can add you back later."))
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                    EmberButton(if (leaving) L("Leaving…") else L("Leave crew"), height = 44.dp, wide = false, enabled = !leaving) { leaving = true; Store.scope.launch { val out = Crews.leave(id); leaving = false; if (out) pages.pop() } }
                    TextLink(L("Stay"), chevron = false) { leave = false }
                }
            }
        } }
        item { CrewHeader(crew) }
        if (crew.members.size > 1 && Chats.isOn) item { Column(Modifier.padding(top = 20.dp)) { CrewChatRow(id, crew.name) } }
        // A crew that's still filling up: the link is the next thing to do.
        if (crew.members.size < 4) item { CrewLinkButton(id, Modifier.padding(top = 20.dp)) }
        item { Column(Modifier.padding(top = 32.dp), Arrangement.spacedBy(12.dp)) {
            EmberTitle(L("Whose turn"))
            crew.nextPicker?.let { p -> Row(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                Avatar(p, 48.dp)
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                    Text(if (Crews.isMe(p)) L("Your turn to pick") else L("%@'s turn to pick", FirstName.of(p.name)), style = Typo.headline, color = Ember.ink)
                    val i = crew.members.indexOfFirst { it.id == p.id }; val next = if (crew.members.size > 1 && i >= 0) crew.members[(i + 1) % crew.members.size] else null
                    Quiet(if (next == null) L("Pick somewhere, then tap Picked") else if (Crews.isMe(next)) L("Then you") else L("Then %@", FirstName.of(next.name)))
                }
                EmberButton(if (passing) "…" else L("Picked"), height = 44.dp, wide = false, enabled = !passing) { feel(Feel.Medium); passing = true; Store.scope.launch { Crews.picked(id); passing = false } }
            } }
        } }
        item { Column(Modifier.padding(top = 48.dp), Arrangement.spacedBy(12.dp)) {
            EmberTitle(L("The list"), count = if (crew.list.isEmpty()) null else "${crew.list.size}")
            Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                crew.list.forEach { item -> key(item.placeKey) { Lined(below = true) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.weight(1f).rowPress { pages.push(Route.Place(item.place)) }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                        PlaceThumb(item.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
                        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                            Text(item.place.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                            if (item.place.subtitle.isNotEmpty()) Quiet(item.place.subtitle)
                            crew.members.firstOrNull { it.id == item.addedBy }?.let { by -> Text(if (Crews.isMe(by)) L("Added by you") else L("Added by %@", FirstName.of(by.name)), style = Typo.footnote, color = Ember.ink2) }
                        }
                    }
                    TapMenu(listOf(MenuItem(L("Take off the list"), "minus.circle", destructive = true) { Store.scope.launch { Crews.removePlace(id, item) } }), L("More for %@", item.place.name)) { Box(Modifier.size(44.dp), Alignment.Center) { Icon(sf("ellipsis"), null, Modifier.size(20.dp), tint = Ember.ink3) } }
                } } } }
                Row(Modifier.fillMaxWidth().rowPress { adding = true }.padding(vertical = 12.dp).heightIn(min = 36.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                    Box(if (crew.list.isEmpty()) Modifier else Modifier.width(56.dp), Alignment.Center) { IconTile("plus") }
                    Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(L("Add a spot"), style = Typo.headline, color = Ember.ink); if (crew.list.isEmpty()) Quiet(L("From your hit list, or search for any restaurant, café or bar")) }
                    EmberChevron()
                }
            }
        } }
        val pins = crew.map.distinctBy { it.place.id }.mapNotNull { p -> crew.members.firstOrNull { it.id == p.by }?.let { p.place to it } }.take(150)
        if (pins.isNotEmpty()) item { Column(Modifier.padding(top = 48.dp), Arrangement.spacedBy(12.dp)) {
            EmberTitle(L("Where you've been"), count = "${pins.size}")
            // Framed on the crew's busiest city, so one trip abroad doesn't zoom out to the planet.
            val region = remember(pins.size) { val main = pins.groupBy { it.first.city }.maxBy { it.value.size }.value.map { it.first }; val la = main.map { it.lat }; val lo = main.map { it.lng }
                val s = (maxOf(la.max() - la.min(), lo.max() - lo.min()) * 1.4).coerceIn(0.04, 40.0); MapRegion((la.max() + la.min()) / 2, (lo.max() + lo.min()) / 2, s, s) }
            Box(Modifier.fillMaxWidth().height(200.dp).clip(corner(Corner.card)).background(Ember.wash).semantics { contentDescription = L("Map of %lld places the crew has been", pins.size) }) {
                AppleMap(pins.map { (p, _) -> MapPin(p.id, p.lat, p.lng, PinFace.Been(p.experience), 32f, p.name) }, LocalDark.current, Modifier.fillMaxSize(), start = region, topInset = 16.dp, still = true)
            }
        } }
    }
    SpotPicker(adding, { adding = false }, L("Add to the crew list"), Crews.details[id]?.list?.map { it.placeKey }?.toSet() ?: emptySet()) { p -> Store.scope.launch { Crews.addPlace(id, p) } }
    Sheet(renaming, { renaming = false }, Detent.Snug) {
        var name by remember { mutableStateOf(crew?.name ?: "") }; val save = { val n = name; renaming = false; Store.scope.launch { Crews.rename(id, n) }; Unit }
        SheetBar(L("Rename the crew"), { renaming = false })
        Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) { BoxField(name, { name = it.take(40) }, L("Crew name"), onAction = { if (name.isNotBlank()) save() }); EmberButton(L("Save"), enabled = name.isNotBlank(), action = save) }
    }
    Sheet(addingPeople, { addingPeople = false }) {
        var chosen by remember { mutableStateOf(setOf<String>()) }; val inCrew = crew?.members?.map { it.id }?.toSet() ?: emptySet(); val free = Store.friends.filter { it.id !in inCrew }; val room = maxOf(0, Crews.maxMembers - inCrew.size)
        SheetBar(L("Add people"), { addingPeople = false })
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
            if (room > 0) CrewLinkButton(id)
            if (free.isEmpty()) Text(L("Anyone who opens the link is in, friend or not. Every friend you've got is in already."), style = Typo.body, color = Ember.ink2)
            else { Quiet(L("Anyone who opens the link is in. Or add friends yourself: they get a notification that they're in.")); CrewPeopleGrid(free, chosen, room) { chosen = it } }
        }
        if (free.isNotEmpty()) Box(Modifier.padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
            EmberButton(if (chosen.isEmpty()) L("Pick who to add") else L("Add %lld", chosen.size), icon = "person.badge.plus", enabled = chosen.isNotEmpty()) { val ids = chosen.toList(); addingPeople = false; Store.scope.launch { Crews.add(id, ids) } }
        }
    }
    CrewTakeOutSheet(takingOut, id) { takingOut = false }
    Choice(reporting, { reporting = false }, L("What's wrong with this crew?"), buttons = reportButtons { r -> Store.scope.launch { Chats.report(id, r) } })
    Choice(linkOff, { linkOff = false }, L("Turn off the crew's link?"), L("Links already sent stop working. Everyone in the crew stays in, and you can send a new link any time."),
        listOf(DialogButton(L("Turn off the link"), ButtonKind.Destructive) { Store.scope.launch { Crews.turnOffLink(id) } }, DialogButton(L("Keep it on"), ButtonKind.Cancel)))
}

/** Name, faces, group taste match: the taste match band, for the whole crew. */
@Composable
private fun CrewHeader(c: CrewDetail) {
    val cream = Ember.cream
    Column(Modifier.fillMaxWidth().background(Color(0xFFB3202F), corner(Theme.radius)).padding(20.dp), Arrangement.spacedBy(20.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            CrewFaces(c.members, 44.dp, cream, 5)
            Text(if (c.members.size == 1) L("Just you so far") else L("%lld of you", c.members.size), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = cream.copy(alpha = 0.78f))
        }
        Text(c.name, Modifier.semantics { heading() }, style = TypoStep.Large.style, color = cream)
        Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
            Text(L("Group taste match"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = cream.copy(alpha = 0.78f))
            val m = c.match
            if (m != null) {
                FitText("${m.agreement}%", TypoStep.Poster.style, color = cream, minScale = 0.5f)
                Text(TasteMatch.verdict(m.agreement).name, style = TypoStep.Section.style, color = cream)
                Text(L("Based on places two or more of you have been."), style = Typo.footnote, color = Color.White.copy(alpha = 0.62f))
            } else Text(L("Not enough places in common yet. Eat out together and it turns up."), style = TypoStep.Group.style, color = cream)
        }
    }
}

/** Apple's map of what's found: Apple's terms let its places be listed only beside its own map. */
@Composable
internal fun FoundMap(found: List<Place>, map: AppleMapControl) {
    Box(Modifier.padding(horizontal = Theme.margin.dp).fillMaxWidth().height(if (found.isEmpty()) 1.dp else 120.dp).clip(corner(Corner.card)).alpha(if (found.isEmpty()) 0f else 1f)) {
        AppleMap(found.take(12).map { MapPin(it.id, it.lat, it.lng, PinFace.Been(it.experience), 26f, it.name, cluster = false) }, LocalDark.current, Modifier.fillMaxSize(), map, still = true,
            start = found.firstOrNull()?.let { MapRegion(it.lat, it.lng, 0.05, 0.05) })
    }
    LaunchedEffect(found) { found.take(12).takeIf { it.isNotEmpty() }?.let { l -> val la = l.map { it.lat }; val lo = l.map { it.lng }; map.show(MapRegion((la.max() + la.min()) / 2, (lo.max() + lo.min()) / 2, maxOf(0.01, (la.max() - la.min()) * 1.8), maxOf(0.01, (lo.max() - lo.min()) * 1.8))) } }
}

/** Pick a spot: your Hit list first, then any search. `chosen`: ones already in. `once`: closes on the first tap. */
@Composable
fun SpotPicker(show: Boolean, onDismiss: () -> Unit, title: String, chosen: Set<String> = emptySet(), once: Boolean = false, first: List<Place> = Store.wantToGo, firstTitle: String = L("From your hit list"), onPick: (Place) -> Unit) = Sheet(show, onDismiss) {
    val map = remember { AppleMapControl() }; val search = remember { PlaceSearch(map).apply { Store.cities.firstOrNull()?.let { setRegion(it.lat, it.lng, 0.3) } } }
    val feel = rememberFeel(); val q = search.query.trim(); val found = if (q.length < 2) emptyList() else search.items
    val near = remember(q, first) { if (q.isEmpty()) first else first.filter { SearchNames.nameMatches(it.name, q) } }
    @Composable fun row(p: Place, last: Boolean) = Lined(below = !last) {
        val on = p.id in chosen
        Row(Modifier.fillMaxWidth().rowPress { feel(Feel.Selection); if (!on) { onPick(p); if (once) onDismiss() } }.padding(vertical = 10.dp).semantics(mergeDescendants = true) { selected = on }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            PlaceThumb(p, Modifier.size(44.dp), side = 44.dp, cornerRadius = 10f)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4); Text(p.subtitle, style = Typo.subheadline, color = Ember.ink2, maxLines = 2) }
            if (!once) Icon(sf(if (on) "checkmark.circle.fill" else "plus.circle"), null, Modifier.size(26.dp), tint = if (on) Ember.ember else Ember.ink3) else EmberChevron()
        }
    }
    Column(Modifier.fillMaxSize().imePadding()) {
        SheetBar(title, onDismiss)
        SearchField(search.query, { search.type(it) }, L("Search restaurants, cafés and bars"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
        FoundMap(found, map)
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = Theme.margin.dp, vertical = 16.dp)) {
            if (q.length < 2) {
                item { Kicker(firstTitle) }
                item { FormCard { if (near.isEmpty()) Quiet(L("Nothing on your hit list yet. Search for a place instead."), Modifier.padding(vertical = 12.dp)); near.forEachIndexed { i, p -> key(p.id) { row(p, i == near.size - 1) } } } }
            } else if (found.isEmpty()) item { if (search.loading) WaitingHere(Modifier.padding(top = 32.dp)) else Quiet(L("No restaurants, cafés or bars by that name. Try fewer words.")) }
            else item { FormCard { found.forEachIndexed { i, p -> key(p.id) { row(p, i == found.size - 1) } } } }
        }
    }
}
