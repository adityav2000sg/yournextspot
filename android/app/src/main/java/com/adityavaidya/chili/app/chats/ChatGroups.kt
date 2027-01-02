package com.adityavaidya.chili.app.chats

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
import com.adityavaidya.chili.app.friends.*
import java.time.LocalDate

/* What a crew's chat has over one with a friend, and trips and places sent into either (ChatCrews, ChatVotes, ChatTrips and SendPlace.swift). */

/** Before you've joined: who's in it, and what joining means. Nothing of what they say. */
@Composable
fun CrewChatDoor(chat: Friend) {
    val inside = Chats.crews[chat.id]?.inIt ?: emptyList(); var busy by remember { mutableStateOf(false) }; val title = if (inside.isEmpty()) L("Start the chat") else L("Join the chat")
    Column(Modifier.fillMaxWidth().padding(top = 24.dp), Arrangement.spacedBy(16.dp)) {
        Text(title, style = TypoStep.Title.style, color = Ember.ink)
        if (inside.isEmpty()) Text(L("Nobody in %@ is in it yet. The others hear that you've started one, and join if they like.", chat.name), style = Typo.body, color = Ember.ink2)
        else {
            CrewFaces(inside.map { it.friend }, 44.dp, max = 6)
            Text(if (inside.size == 1) L("%@ is in it.", inside[0].first) else L("%@ are in it.", Outing.list(inside.map { it.first })), style = Typo.headline, color = Ember.ink)
            Text(L("You'll see what's said from now on, not what came before. Leave whenever you like and you're still in the crew."), style = Typo.body, color = Ember.ink2)
        }
        EmberButton(title, Modifier.padding(top = 4.dp), enabled = !busy) { busy = true; Store.scope.launch { Chats.join(chat); busy = false } }
    }
}

/** Who's in the crew, and which of them read this chat. */
@Composable
fun CrewChatPeople(show: Boolean, chat: Friend, onDismiss: () -> Unit) = Sheet(show, onDismiss, Detent.Medium) { SheetPages { Column(Modifier.fillMaxSize()) {
    val pages = LocalPages.current
    val all = Chats.crews[chat.id]?.others ?: emptyList()
    SheetBar(L("Who's in the chat"), onDismiss)
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 24.dp).navigationBarsPadding()) {
        all.sortedBy { !it.isIn }.forEach { p -> key(p.id) { Lined(below = true) { Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Person(p.friend)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Avatar(p.friend, 40.dp)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink); if (!p.isIn) Text(L("Not in the chat"), style = Typo.subheadline, color = Ember.ink2) }
            EmberChevron()
        } } } }
        if (all.any { !it.isIn }) Text(L("Someone who isn't in the chat hasn't joined it, or can't: their Chili may need an update, or chats aren't open in their country yet."), Modifier.padding(top = 16.dp), style = Typo.footnote, color = Ember.ink2)
    }
} }
}

// MARK: - "Where on Thursday?": two to five places, one voice each, and the winner becomes the plan

/** The vote in the chat: a bar for each place, tap one to vote for it. */
@Composable
fun ChatVoteCard(vote: ChatVote, chat: Friend, onUnsend: (() -> Unit)?) {
    val me = Chats.myId; val crew = Chats.crews[chat.id]; val over = vote.winner != null; val feel = rememberFeel()
    val people = 1 + if (chat.crewId == null) 1 else crew?.inIt?.size ?: 0; val voted = vote.options.flatMap { it.voices }.toSet().size
    /** Whoever asked decides when it's over; anyone can once everybody has voted, or when they've gone. */
    val maySettle = !over && voted > 0 && (vote.mine || voted >= people || crew?.inIt?.any { it.id == vote.by } == false)
    var busy by remember { mutableStateOf(false) }; var breaking by remember { mutableStateOf(false) }; val best = vote.best; val top = maxOf(1, vote.options.maxOfOrNull { it.voices.size } ?: 1)
    fun settle(pick: String?) { busy = true; Store.scope.launch { Chats.settle(vote, pick, chat); busy = false } }
    HoldMenu(if (onUnsend != null) listOf(MenuItem(L("Take it back"), "arrow.uturn.backward", destructive = true, action = onUnsend)) else emptyList()) {
        Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Text(vote.day?.let { L("Where on %@?", ChatDay.words(it, vote.time, vote.options.firstOrNull()?.place?.experience ?: Experience.Restaurant)) } ?: L("Where to?"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { vote.options.forEach { o -> key(o.placeKey) {
                val mine = me in o.voices; val won = vote.winner == o.placeKey; val faces = o.voices.mapNotNull { if (it == me) Crews.me else Chats.face(it, chat) }
                val value = listOfNotNull(L("%lld votes", o.voices.size), if (mine) L("You voted for this") else null, if (won) L("The winner") else null).joinToString(", ")
                Column(Modifier.fillMaxWidth().clickable(rememberPress(), null, enabled = !over) { feel(Feel.Selection); Store.scope.launch { Chats.vote(vote, if (mine) null else o.placeKey, chat) } }.heightIn(min = 44.dp)
                    .clearAndSetSemantics { contentDescription = o.place.name; stateDescription = value; if (!over) { role = Role.Button; onClick { Store.scope.launch { Chats.vote(vote, if (mine) null else o.placeKey, chat) }; true } } }, Arrangement.spacedBy(8.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(o.place.name, Modifier.weight(1f), style = if (mine || won) Typo.headline else Typo.body, color = Ember.ink)
                        if (faces.isNotEmpty()) CrewFaces(faces, 24.dp, Theme.card, 3)
                        Text("${o.voices.size}", style = Typo.headline, color = Ember.ink)
                    }
                    Box(Modifier.fillMaxWidth().height(8.dp).background(Ember.wash, Capsule)) { Box(Modifier.fillMaxWidth(o.voices.size.toFloat() / top).fillMaxHeight().background(if (over && !won) Ember.ink3 else if (mine || won) Ember.ember else Ember.ink2, Capsule)) }
                }
            } } }
            if (maySettle) CreamButton(if (best.size > 1) L("Break the tie") else L("Go with %@", best.firstOrNull()?.place?.name ?: ""), Modifier.fillMaxWidth(), enabled = !busy) { if (best.size > 1) breaking = true else settle(null) }
            else if (!over) Text(if (voted >= people) L("Everyone has voted") else L("%lld of %lld have voted", voted, people), style = Typo.subheadline, color = Ember.ink2)
        }
    }
    Choice(breaking, { breaking = false }, L("It's a tie. Which one?"), buttons = best.map { o -> DialogButton(o.place.name) { settle(o.placeKey) } })
}

private const val mostPlaces = 5

/** Making one: two to five places from the crew's list, your Hit list or a search, and a day if you have one. */
@Composable
fun VoteMaker(show: Boolean, chat: Friend, onDismiss: () -> Unit, ask: (List<Place>, LocalDate?) -> Unit) = Sheet(show, onDismiss) {
    val map = remember { com.adityavaidya.chili.kit.map.AppleMapControl() }; val search = remember { PlaceSearch(map).apply { Store.cities.firstOrNull()?.let { setRegion(it.lat, it.lng, 0.3) } } }
    var chosen by remember { mutableStateOf(listOf<Place>()) }; var dated by remember { mutableStateOf(false) }; var day by remember { mutableStateOf(LocalDate.now().plusDays(1)) }; var choosing by remember { mutableStateOf(false) }
    val ids = chosen.map { it.id }.toSet(); val typed = search.query.trim().length > 1; val feel = rememberFeel()
    val crewList = chat.crewId?.let { Crews.details[it]?.list?.map { i -> i.place } } ?: emptyList(); val onList = crewList.map { it.id }.toSet()
    val mine = Store.wantToGo.filter { it.id !in onList && it.id !in ids }; val theirs = crewList.filter { it.id !in ids }; val found = if (typed) search.items.filter { it.id !in ids } else emptyList()
    LaunchedEffect(Unit) { chat.crewId?.let { if (Crews.details[it] == null) Crews.loadDetail(it) } }
    @Composable fun row(p: Place, last: Boolean) = Lined(below = !last) {
        val on = p.id in ids; val can = on || chosen.size < mostPlaces
        Row(Modifier.fillMaxWidth().alpha(if (can) 1f else 0.5f).rowPress { if (can) { feel(Feel.Selection); chosen = if (on) chosen.filter { it.id != p.id } else chosen + p } }.padding(vertical = 10.dp).semantics(mergeDescendants = true) { contentDescription = L("Vote on %@", p.name); selected = on }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            PlaceThumb(p, Modifier.size(44.dp), side = 44.dp, cornerRadius = 10f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink); Text(p.kindLine, style = Typo.subheadline, color = Ember.ink2) }
            Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(26.dp), tint = if (on) Ember.ember else Ember.ink3)
        }
    }
    fun LazyListScope.section(id: String, title: String?, all: List<Place>) { if (all.isNotEmpty()) item(id) { Column(Modifier.padding(bottom = 24.dp)) { if (title != null) Kicker(title); FormCard { all.forEachIndexed { i, p -> key(p.id) { row(p, i == all.size - 1) } } } } } }
    Column(Modifier.fillMaxSize().imePadding()) {
        SheetBar(L("Ask where to go"), onDismiss)
        SearchField(search.query, { search.type(it) }, L("Search restaurants, cafés and bars"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
        FoundMap(found, map)
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(horizontal = Theme.margin.dp, vertical = 16.dp)) {
            section("chosen", L("%lld of %lld picked", chosen.size, mostPlaces), chosen)
            if (typed) { if (found.isEmpty() && search.loading) item("wait") { WaitingHere(Modifier.padding(top = 32.dp)) }; section("found", null, found) }
            else {
                item("day") { Column(Modifier.padding(bottom = 24.dp)) { FormCard {
                    ToggleRow(L("Ask about a day"), dated, Modifier.heightIn(min = 52.dp)) { dated = it }
                    AnimatedVisibility(dated, enter = fadeIn(Weight.fade()) + expandVertically(Weight.fade()), exit = fadeOut(Weight.fade()) + shrinkVertically(Weight.fade())) { Lined(above = true) { Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text(L("Day"), Modifier.weight(1f), style = Typo.body, color = Ember.ink)
                        Box(Modifier.pressable(feel = Feel.Light) { choosing = true }.background(Theme.fill, Capsule).padding(horizontal = 12.dp, vertical = 7.dp)) { Text(DayText.text(day, "dMMMyyyy"), style = Typo.body, color = if (choosing) Ember.ember else Ember.ink) }
                    } } }
                } } }
                section("theirs", L("From the crew's list"), theirs); section("mine", L("From your hit list"), mine)
            }
        }
        Box(Modifier.fillMaxWidth().background(Theme.ground).navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
            EmberButton(if (chosen.size < 2) L("Pick two to five places") else L("Ask the crew"), enabled = chosen.size >= 2) { onDismiss(); ask(chosen, if (dated) day else null) }
        }
    }
    if (choosing) androidx.compose.ui.window.Dialog(onDismissRequest = { choosing = false }) { Box(Modifier.background(Ember.solidGlass, corner(26f)).padding(12.dp)) { MonthGrid(day, LocalDate.now()) { day = it; choosing = false } } }
}

// MARK: - A trip in a chat: its days and places, and what your friends add to it

/** The trip in the chat. Tapping it opens its days. */
@Composable
fun ChatTripCard(trip: ChatTrip, chat: Friend, onUnsend: (() -> Unit)?) {
    var open by remember { mutableStateOf(false) }; val stops = trip.trip.days.flatMap { it.stops }
    HoldMenu(if (onUnsend != null) listOf(MenuItem(L("Take it back"), "arrow.uturn.backward", destructive = true, action = onUnsend)) else emptyList()) {
        Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).clip(corner(Corner.card)).rowPress { open = true }.semantics(mergeDescendants = true) {}.alpha(if (trip.off) 0.6f else 1f)) {
            if (stops.any { it.lat != 0.0 || it.lng != 0.0 }) ChatTripMap(stops, Modifier.fillMaxWidth().height(160.dp).clearAndSetSemantics { })
            Row(Modifier.padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(trip.trip.title, style = TypoStep.Section.style, color = Ember.ink); Text(trip.dates, style = Typo.subheadline, color = Ember.ink2)
                    Text(if (trip.off) L("This trip is off.") else L("%lld days", trip.trip.days.size) + ", " + L("%lld places", trip.places), style = Typo.subheadline, color = Ember.ink2)
                }
                EmberChevron()
            }
        }
    }
    ChatTripPage(open, trip.id, chat) { open = false }
}

/** Its days, with who added what, and a way to add to it. */
@Composable
fun ChatTripPage(show: Boolean, cardId: String, chat: Friend, onDismiss: () -> Unit) = Sheet(show, onDismiss) {
    val t = Chats.rooms[chat.id]?.trips?.get(cardId); var picking by remember { mutableStateOf(false) }; var picked by remember { mutableStateOf<Place?>(null) }; val scope = rememberCoroutineScope()
    LaunchedEffect(t == null) { if (t == null) onDismiss() }
    fun name(id: String) = if (id == Chats.myId) L("You") else Chats.face(id, chat)?.let { FirstName.of(it.name) } ?: L("A friend")
    SheetPages {
        val pages = LocalPages.current
        @Composable fun row(p: Place, by: String?) = Lined(below = true) { Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(p)) }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            PlaceThumb(p, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink); Text(p.kindLine, style = Typo.subheadline, color = Ember.ink2); if (by != null) Text(by, style = Typo.footnote, color = Ember.ink2) }
        } }
        @Composable fun section(title: String, stops: List<ChatTrip.Stop>, added: List<ChatTrip.Added>, t: ChatTrip) = Column {
            Text(title, Modifier.padding(bottom = 8.dp).semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            if (stops.isEmpty() && added.isEmpty()) Text(L("Nothing yet"), Modifier.padding(vertical = 8.dp), style = Typo.body, color = Ember.ink2)
            stops.forEach { row(it.place, null) }
            added.forEach { a -> HoldMenu(if (a.by == Chats.myId || t.mine) listOf(MenuItem(L("Take it off"), "minus.circle", destructive = true) { Store.scope.launch { Chats.takeOff(a, t, chat) } }) else emptyList()) {
                row(a.place, if (a.by == Chats.myId) L("Added by you") else L("Added by %@", name(a.by)))
            } }
        }
        Column(Modifier.fillMaxSize().background(Theme.ground)) {
            SheetBar("", onDismiss)
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 32.dp), Arrangement.spacedBy(32.dp)) { if (t != null) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(t.trip.title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink); Text(t.dates, style = Typo.body, color = Ember.ink2)
                    Text(if (t.off) L("This trip is off.") else if (t.mine) L("Your trip. Changes you make in Trips show here.") else L("%@ is planning it. Add anywhere you'd go.", name(t.by)), style = Typo.body, color = Ember.ink2)
                }
                t.trip.days.forEach { d -> section(ChatTrip.words(d.day), d.stops, t.stops.filter { it.day == d.day }, t) }
                val loose = t.stops.filter { s -> t.trip.days.none { it.day == s.day } }; if (loose.isNotEmpty()) section(L("Any day"), emptyList(), loose, t)
            } }
            if (t != null && !t.off) Box(Modifier.fillMaxWidth().background(Theme.ground).navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) { EmberButton(L("Add a place")) { picking = true } }
        }
    }
    // Once the sheet before it has gone: a question can't open over one that's closing.
    SpotPicker(picking, { picking = false }, L("Add a place"), once = true) { p -> scope.launch { delay(600); picked = p } }
    fun add(p: Place, day: String?) { if (t != null) Store.scope.launch { Chats.add(p, day, t, chat) } }
    ChoiceFor(picked, { picked = null }, { L("Which day for %@?", it.name) }) { p -> (t?.trip?.days?.take(10)?.map { d -> DialogButton(ChatTrip.words(d.day)) { add(p, d.day) } } ?: emptyList()) + DialogButton(L("Any day")) { add(p, null) } }
}

/** From a trip's menu: which chat it goes to. */
@Composable
fun SendTripSheet(show: Boolean, trip: ChatTrip.Plan, tripId: String, words: String = "", onDismiss: () -> Unit) = Sheet(show, onDismiss, Detent.Snug) {
    LaunchedEffect(Unit) { Chats.load() }; val c = LocalContext.current
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp)) {
        IconCircle("xmark", L("Close"), size = 44.dp) { onDismiss() }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("Send the trip"), style = TypoStep.Title.style, color = Ember.ink)
            Text(L("They see the days and the places, and can add their own. Nothing from your calendar goes with it."), style = Typo.body, color = Ember.ink2)
        }
        Column { Chats.partners.forEach { f -> key(f.id) { Lined(below = true) {
            Row(Modifier.fillMaxWidth().rowPress { Chats.send(trip, tripId, f); ChatTrips.wasSent(tripId); Store.banner = L("Sent to %@", f.short); onDismiss() }.heightIn(min = 60.dp).padding(vertical = 12.dp).semantics(mergeDescendants = true) { contentDescription = L("Send it to %@", f.name) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                ChatFace(f, 40.dp); Text(f.name, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); EmberChevron()
            }
        } } }
            if (words.isNotEmpty()) Row(Modifier.fillMaxWidth().rowPress { Leave.share(c, words) }.heightIn(min = 60.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                Box(Modifier.size(40.dp), Alignment.Center) { Icon(sf("square.and.arrow.up"), null, Modifier.size(20.dp), tint = Ember.ink) }
                Text(L("Send another way"), Modifier.weight(1f), style = Typo.headline, color = Ember.ink); EmberChevron()
            }
        }
    }
}

/** On the trip's own page: places friends added in a chat. */
@Composable
fun TripAddedByFriends(tripId: String) {
    val pages = LocalPages.current; var added by remember(tripId) { mutableStateOf(listOf<ChatTrip.Added>()) }
    LaunchedEffect(tripId) { added = ChatTrips.added(tripId) }
    if (added.isNotEmpty()) Column(Modifier.fillMaxWidth()) {
        Text(L("Added by friends"), Modifier.padding(bottom = 8.dp).semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        added.forEach { a -> key(a.placeKey) { Lined(below = true) { Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(a.place)) }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            PlaceThumb(a.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(a.place.name, style = Typo.headline, color = Ember.ink); Text(listOfNotNull(a.name?.let { FirstName.of(it) }, a.day?.let { ChatTrip.words(it) }).joinToString(", "), style = Typo.subheadline, color = Ember.ink2) }
        } } } }
    }
}

// MARK: - Sending a place to somebody

/** Under a place: send it on. To a friend, in your chat, or to anybody in any app as a link with its name. `sent`: sent to them in Chili. */
@Composable
fun SendRow(place: Place, link: String? = null, bleed: Dp = Theme.margin.dp, sent: (Friend) -> Unit) {
    // Whoever you talk to most lately first, crews among them. A friend whose Chili is older isn't here: they'd see nothing.
    val friends = if (Chats.isOn) Chats.partners else emptyList(); val c = LocalContext.current; val feel = rememberFeel()
    fun share() = Leave.share(c, PlaceLink.words(place) + "\n" + PlaceLink.url(place, link), place.name)
    LaunchedEffect(Unit) { Chats.load() }
    @Composable fun tile(name: String, says: String, action: () -> Unit, face: @Composable () -> Unit) = Column(Modifier.width(76.dp).pressable { action() }.semantics(mergeDescendants = true) { contentDescription = says }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        face(); Text(name, style = Typo.footnote.copy(fontWeight = FontWeight.Medium, textAlign = TextAlign.Center), color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
    }
    if (friends.isEmpty()) Box(Modifier.fillMaxWidth().rowPress { share() }) { PlainRowLabel(L("Send it to someone")) }
    else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(L("Send it to"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        Row(Modifier.fillBleed(bleed).horizontalScroll(rememberScrollState()).padding(horizontal = bleed), Arrangement.spacedBy(12.dp)) {
            friends.forEach { f -> key(f.id) { tile(f.short, L("Send it to %@", f.name), { feel(Feel.Success); Chats.send(place, link, f); sent(f) }) { ChatFace(f, 60.dp) } } }
            tile(L("Not on Chili"), L("Not on Chili"), ::share) { Box(Modifier.size(60.dp).background(Ember.wash, CircleShape), Alignment.Center) { Icon(sf("square.and.arrow.up"), null, Modifier.size(24.dp), tint = Ember.ink) } }
        }
    }
}

/** From a spot's page: who to send it to. */
@Composable
fun SendPlaceSheet(place: Place?, onDismiss: () -> Unit) = SheetFor(place, onDismiss, Detent.Snug) { p ->
    Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp)) {
        IconCircle("xmark", L("Close"), size = 44.dp) { onDismiss() }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { FullName(p.name, step = TypoStep.Title); Text(p.kindLine, style = Typo.body, color = Ember.ink2) }
        SendRow(p) { f -> Store.banner = L("Sent to %@", f.short); onDismiss() }
    }
}
