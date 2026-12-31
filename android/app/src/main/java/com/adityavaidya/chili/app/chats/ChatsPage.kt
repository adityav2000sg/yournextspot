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
import com.adityavaidya.chili.app.trips.*
import java.time.Instant
import java.time.ZoneId

// Where chats live: a row at the top of Friends, the page behind it, and Message on somebody's profile (ChatsPage.swift).

data object ChatsPage : Page

/** Somebody's face, their name, a line under it and whatever stands at the end. */
@Composable
private fun TalkRow(face: @Composable () -> Unit, name: String, line: String, new: Boolean, lines: Int = 2, between: Dp = 12.dp, end: @Composable () -> Unit) =
    Row(Modifier.fillMaxWidth().heightIn(min = 76.dp).padding(vertical = 12.dp), Arrangement.spacedBy(between), Alignment.CenterVertically) {
        Box(Modifier.clearAndSetSemantics { }) { face() }
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.headline, color = Ember.ink)
            if (line.isNotEmpty()) Text(line, style = Typo.subheadline.copy(fontWeight = if (new) FontWeight.Medium else FontWeight.Normal), color = if (new) Ember.ink else Ember.ink2, maxLines = lines, overflow = TextOverflow.Ellipsis)
        }
        end()
    }

/** At the top of Friends: every chat is behind it, with what was said last and how much of it is new. */
@Composable
fun ChatsRow(modifier: Modifier = Modifier) {
    val pages = LocalPages.current; val latest = Chats.talks.firstOrNull(); val new = Chats.unreadCount
    val line = latest?.let { f -> Chats.line(f.id, null, always = true)?.words?.let { if (f.crewId != null || Chats.rows[f.id]?.last?.mine == true) it else "${f.short}: $it" } } ?: L("Message a friend or a crew")
    Column(modifier.fillMaxWidth()) {
        Box(Modifier.rowPress { pages.push(ChatsPage) }.semantics(mergeDescendants = true) { if (new > 0) stateDescription = L("%lld new", new) }) {
            TalkRow({ if (latest != null) ChatFace(latest, 48.dp) else Box(Modifier.width(48.dp), Alignment.Center) { IconTile("bubble.left") } }, L("Chats"), line, new > 0, between = 16.dp) {
                if (new > 0) UnreadCount(new)
                EmberChevron()
            }
        }
        Hairline()
    }
}

/** How many you haven't read. */
@Composable
fun UnreadCount(n: Int) = Box(Modifier.clearAndSetSemantics { }.defaultMinSize(24.dp, 24.dp).background(Ember.yes, Capsule).padding(horizontal = 8.dp), Alignment.Center) {
    Text(if (n > 99) "99+" else "$n", style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = Ember.paper, maxLines = 1)
}

/** Every chat, then everyone you could start one with, then whoever can't get them yet and how to reach them. */
@Composable
fun ChatsView() {
    val pages = LocalPages.current; val talks = Chats.talks; val fresh = Chats.fresh; val without = Chats.without
    var reaching by remember { mutableStateOf<Friend?>(null) }
    LaunchedEffect(Unit) { Chats.load() }
    ListPage(L("Chats"), hidesTabBar = false, refresh = { Chats.load(force = true) }, bottom = 32.dp) {
        fun head(id: String, title: String, first: Boolean) = item(id) { Text(title, Modifier.padding(top = if (first) 0.dp else 32.dp, bottom = 12.dp).semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink) }
        items(talks, key = { "t" + it.id }) { f -> Lined(below = f.id != talks.last().id) { Talk(f) } }
        if (fresh.isNotEmpty()) {
            head("fresh", if (talks.isEmpty()) L("Start a chat") else L("Start another chat"), talks.isEmpty())
            items(fresh, key = { "f" + it.id }) { f -> Lined(below = f.id != fresh.last().id) {
                Box(Modifier.rowPress { pages.push(Route.Chat(f)) }.semantics(mergeDescendants = true) { contentDescription = L("Message %@", f.name) }) { TalkRow({ ChatFace(f, 52.dp) }, f.name, about(f), false) { EmberChevron() } }
            } }
        }
        if (without.isNotEmpty()) {
            head("without", L("Can't get chats yet"), talks.isEmpty() && fresh.isEmpty())
            items(without, key = { "w" + it.id }) { f -> Lined(below = f.id != without.last().id) {
                Box(Modifier.rowPress { reaching = f }.semantics(mergeDescendants = true) { contentDescription = L("Invite %@ to chat", f.name) }) {
                    TalkRow({ ChatFace(f, 52.dp) }, f.name, about(f), false) { Text(L("Invite"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) }
                }
            } }
        }
    }
    ReachSheet(reaching) { reaching = null }
}

@Composable
private fun Talk(f: Friend) {
    val pages = LocalPages.current; val r = Chats.rows[f.id]; val new = r?.unread ?: 0
    val items = buildList {
        add(if (f.crewId == null) MenuItem(L("See profile"), "person.crop.circle") { pages.push(Route.Person(f)) } else MenuItem(L("See the crew"), "person.2") { pages.push(Route.Crew(f.crewId!!)) })
        if (f.crewId == null) add(muteItem(f))
        else { val quiet = Chats.crews[f.id]?.muted == true; add(MenuItem(if (quiet) L("Unmute") else L("Mute"), if (quiet) "bell" else "bell.slash") { Store.scope.launch { Chats.mute(f, !quiet) } }) }
    }
    HoldMenu(items, Modifier.fillMaxWidth()) {
        Box(Modifier.rowPress { pages.push(Route.Chat(f)) }.semantics(mergeDescendants = true) { if (new > 0) stateDescription = L("%lld new", new) }) {
            TalkRow({ ChatFace(f, 52.dp) }, f.name, Chats.line(f.id, null, always = true)?.words ?: "", new > 0) {
                Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    r?.let { Text(whenSaid(it.last.createdAt), style = Typo.footnote, color = Ember.ink2, maxLines = 1) }
                    if (new > 0) UnreadCount(new)
                }
            }
        }
    }
}

/** Under somebody you haven't written to: something to write about. */
private fun about(f: Friend): String {
    val c = Chats.crews[f.id] ?: return ChatIdeas.both(f)
    if (c.joined) return L("Nothing said yet")
    return if (c.inIt.isEmpty()) L("Nobody has started it yet") else L("%@ in it. Join when you like.", Outing.list(c.inIt.map { it.first }))
}

/** The time today, the weekday this week, then the date. */
private fun whenSaid(d: Instant): String = when (val n = Ago.days(d)) {
    0 -> DayText.time(d); 1 -> Ago.alone(d)
    else -> (if (n in 2..6) java.time.format.DateTimeFormatter.ofPattern("EEEE", DayText.locale).format(d.atZone(ZoneId.systemDefault())) else Ago.date(d, "d MMM", "d MMM"))
}

// MARK: - Message, on a profile

/** Opens your chat with them. When their Chili can't show one, it offers a way to reach them instead of an empty page. Nothing where chats are closed for you. */
@Composable
fun MessageButton(friend: Friend, modifier: Modifier = Modifier) {
    if (!Chats.isOn) return
    val pages = LocalPages.current; var reaching by remember { mutableStateOf<Friend?>(null) }
    LaunchedEffect(Unit) { Chats.load() }
    EmberButton(L("Message"), modifier.semantics { contentDescription = L("Message %@", FirstName.of(friend.name)) }) { if (Chats.reaches(friend) || Chats.rows[friend.id] != null) pages.push(Route.Chat(friend)) else reaching = friend }
    ReachSheet(reaching) { reaching = null }
}

/** Somebody who can't get chats: why, and what you can do about it. */
@Composable
fun ReachSheet(friend: Friend?, onDismiss: () -> Unit) = SheetFor(friend, onDismiss, Detent.Snug) { f ->
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp)) {
        IconCircle("xmark", L("Close"), size = 44.dp) { onDismiss() }
        ReachThem(f)
    }
}

@Composable
fun ReachThem(friend: Friend, modifier: Modifier = Modifier) {
    val first = FirstName.of(friend.name); val c = LocalContext.current; var picking by remember { mutableStateOf(false) }; var place by remember { mutableStateOf<Place?>(null) }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Box(Modifier.clearAndSetSemantics { }) { Avatar(friend, 72.dp) }
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("%@ can't get chats yet", first), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
            Text(L("Chats need the newest Chili, and they aren't open in the UK yet. Once %@ has updated, you can write to each other here.", first), style = Typo.body, color = Ember.ink2)
        }
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
            EmberButton(L("Ask %@ to update", first)) { Leave.share(c, L("Update Chili and we can chat in it.") + "\n" + ShareLinks.appStorePage) }
            // The place is chosen: its link goes through any app.
            val p = place
            Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) {
                if (p != null) TextLink(L("Send %@ as a link", p.name), chevron = false) { Leave.share(c, PlaceLink.words(p) + "\n" + PlaceLink.url(p, null), p.name) }
                else TextLink(L("Send a place as a link"), chevron = false) { picking = true }
            }
        }
    }
    SpotPicker(picking, { picking = false }, L("Send a place"), once = true) { place = it }
}

// MARK: - A chat with little in it

/** Places worth sending to somebody: what you both want first, then your Hit list. */
object ChatIdeas {
    class Idea(val place: Place, val why: String)
    fun places(f: Friend, most: Int = 4): List<Idea> {
        val both = if (f.crewId != null) emptyList() else Social.bothWant.filter { w -> w.friends.any { it.id == f.id } }.map { Idea(it.place.place, L("You both want to go")) }
        return (both + Store.wantToGo.map { Idea(it, L("On your Hit list")) }).distinctBy { it.place.id }.take(most)
    }
    /** "You've both been to 14 places", or nothing when there are none. */
    fun both(f: Friend): String { val n = maxOf(FriendProfiles.bothCount(f) ?: 0, FriendProfiles.summary(f).bothBeen.size); return if (n == 0) "" else if (n == 1) L("You've both been to 1 place") else L("You've both been to %lld places", n) }
}

/** The start of a chat: who it's with, and what you have in common. */
@Composable
fun ChatStart(chat: Friend) {
    val pages = LocalPages.current; val line = if (chat.crewId == null) ChatIdeas.both(chat) else Outing.list((Chats.crews[chat.id]?.inIt ?: emptyList()).map { it.first })
    Column(Modifier.fillMaxWidth().clickable(rememberPress(), null) { pages.push(chat.crewId?.let { Route.Crew(it) } ?: Route.Person(chat)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Box(Modifier.clearAndSetSemantics { }) { ChatFace(chat, 88.dp) }
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(chat.name, style = TypoStep.Section.style.copy(textAlign = TextAlign.Center), color = Ember.ink)
            if (line.isNotEmpty()) Text(line, style = Typo.subheadline.copy(textAlign = TextAlign.Center), color = Ember.ink2)
            Text(if (chat.crewId == null) L("See profile") else L("See the crew"), Modifier.padding(top = 4.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
        }
    }
}

/** Nothing written yet: places to send, each with its own Send. */
@Composable
fun ChatFirstPlaces(chat: Friend, choose: () -> Unit) {
    val ideas = ChatIdeas.places(chat)
    if (ideas.isEmpty()) { EmberButton(L("Send a place")) { choose() }; return }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Text(L("Send a place"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        Column {
            ideas.forEach { i -> key(i.place.id) { Lined(below = true) { Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.clearAndSetSemantics { }) { PlaceThumb(i.place, Modifier.size(56.dp), side = 112.dp, cornerRadius = 12f) }
                Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(i.place.name, style = Typo.headline, color = Ember.ink); Text(i.why, style = Typo.subheadline, color = Ember.ink2) }
                Box(Modifier.defaultMinSize(44.dp, 44.dp).semantics(mergeDescendants = true) { contentDescription = L("Send %@ to %@", i.place.name, chat.short) }, Alignment.Center) { TextLink(L("Send"), chevron = false) { Chats.send(i.place, null, chat) } }
            } } } }
            Box(Modifier.rowPress(action = choose)) { PlainRowLabel(L("Choose another place")) }
        }
    }
}

/** Where a trip goes, on the real map: its cities with a line between them, or one city's places. */
@Composable
fun ChatTripMap(stops: List<ChatTrip.Stop>, modifier: Modifier = Modifier) = BoxWithConstraints(modifier) {
    val c = stagePaint(); val size = Room(maxWidth.value, maxHeight.value); val spots = stops.filter { it.lat != 0.0 || it.lng != 0.0 }
    val cities = spots.groupBy { it.city }.map { (n, l) -> n to TripPoint(l.sumOf { it.lat } / l.size, l.sumOf { it.lng } / l.size) }; val one = cities.size == 1
    if (cities.isEmpty()) return@BoxWithConstraints
    val ways = cities.zipWithNext { a, b -> tripWay(a.second, b.second) }
    val rect = WorldRect.fit(if (one) spots.map { TripPoint(it.lat, it.lng) } else ways.flatten(), size, 48f, 28f, maxOf(80f, size.w - 96), maxOf(40f, size.h - 28 - (if (one) 36 else 56)))
    val marks = if (one) spots.distinctBy { it.placeKey }.map { Stage.stop(it.placeKey, TripPoint(it.lat, it.lng), c) } else cities.map { (n, p) -> Stage.stop(n, p, c, locCity(n)) }
    TripStage(marks, ways.mapIndexed { i, w -> Stage.way("w$i", w, c, dotted = false) }, rect, Modifier.fillMaxSize())
}
