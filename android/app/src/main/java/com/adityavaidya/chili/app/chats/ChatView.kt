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
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.focus.*
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.*
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.input.TextFieldValue
import com.adityavaidya.chili.app.place.TableChooser
import java.time.Instant

/* The chat: you and one friend, or you and a crew, about places (ChatView.swift). */

/** Chili is on screen: a chat looks for new words only then. */
object ChatStage { var on by mutableStateOf(true); /** A place being sent on, from its page. */ var sending by mutableStateOf<Place?>(null) }

private class ChatEntry(val id: String, val from: Friend? = null, val show: ChatWhat)
private sealed interface ChatWhat {
    class Day(val at: Instant) : ChatWhat
    class Note(val words: String) : ChatWhat
    class Card(val card: ChatCard) : ChatWhat
    class Said(val m: ChatMessage) : ChatWhat
    class Vote(val vote: ChatVote, val m: ChatMessage) : ChatWhat
    class Trip(val trip: ChatTrip, val m: ChatMessage) : ChatWhat
    class Bill(val bill: TabPerson.Bill) : ChatWhat
    class CrewBill(val outing: Outing) : ChatWhat
}
/** Up by a little into what's above it, without leaving a gap below. */
private fun Modifier.pullUp(by: Dp) = layout { m, c -> val p = m.measure(c); val y = by.roundToPx(); layout(p.width, maxOf(0, p.height - y)) { p.place(0, -y) } }

/** What the page is doing: what your next words answer, which sheet is up, where on the page you are. */
@Stable
private class ChatDesk(val key: String) {
    var box by mutableStateOf(TextFieldValue()); var why by mutableStateOf<String?>(null)
    /** What the server turned down: the reason stays until you change it. */
    var turnedDown: String? = null
    var picking by mutableStateOf(false); var dating by mutableStateOf<ChatCard?>(null); var booking by mutableStateOf<Place?>(null)
    var reporting by mutableStateOf(false); var blocking by mutableStateOf(false); var searching by mutableStateOf(false); var asking by mutableStateOf(false); var people by mutableStateOf(false); var leaving by mutableStateOf(false)
    var reportingWords by mutableStateOf<ChatMessage?>(null)
    /** What your next words answer, or the message of yours you're changing. Never both. */
    var answering by mutableStateOf<ChatMessage?>(null); var editing by mutableStateOf<ChatMessage?>(null)
    var lit by mutableStateOf<String?>(null); var atEnd by mutableStateOf(true)
    /** Things they said while you were reading further up. */
    var below by mutableIntStateOf(0)
    /** You're at the newest and haven't scrolled away. Whatever arrives or changes height, the page stays there. Only your own finger, or going to an older message, lets go of it. */
    var following = true
    /** On the way to an older message: nothing else moves the page until it's there, or you do. */
    var going = false
    /** Older ones are about to come in above: what you're reading stays where it is. */
    var above = false
    /** Asked to go to the newest: counted, so asking twice moves twice. */
    var ends by mutableIntStateOf(0); var gliding = true
    val opened: Instant = Instant.now(); val places = HashMap<String, LayoutCoordinates>(); val focus = FocusRequester()
    val settled get() = Instant.now().epochSecond - opened.epochSecond >= 2

    fun put(t: String) { box = TextFieldValue(t, TextRange(t.length)) }
    /** Nothing written yet has no newest: that page is read from its top. */
    var started = false
    fun toEnd(glide: Boolean = true) { if (!started) return; below = 0; going = false; following = true; gliding = glide; ends++ }
    /** Words the server wouldn't take: back in the box with the reason, unless something new is there already. */
    fun takeBack(r: Chats.Refused?) { if (r == null || r.friendId != key || editing != null) return; if (box.text.isEmpty()) put(r.text); turnedDown = box.text; why = r.why; Chats.refused = null }
    fun answer(m: ChatMessage) { stopEditing(); answering = m; runCatching { focus.requestFocus() } }
    /** The box holds the message; what was half-written there comes back afterwards. */
    fun change(m: ChatMessage) { answering = null; editing = m; why = null; put(m.text ?: ""); runCatching { focus.requestFocus() } }
    fun stopEditing() { if (editing == null) return; editing = null; why = null; put(Chats.draft(key)); takeBack(Chats.refused) }
}

/** A chat opened for one place: at its card, instead of the newest (Route.plan in YourNextSpotApp.swift). */
data class ChatAt(val friend: Friend, val card: String) : com.adityavaidya.chili.kit.nav.Page

@Composable
fun ChatView(friend: Friend, at: String? = null) {
    // On the way to that card from the first moment, so nothing takes the page to its end.
    val desk = remember(friend.id) { ChatDesk(friend.id).also { if (at != null) { it.going = true; it.following = false } } }; val pages = LocalPages.current; val c = LocalContext.current; val scope = rememberCoroutineScope()
    val isCrew = friend.crewId != null; val crew = Chats.crews[friend.id]
    // The friends list knows their newest name and photo; what opened this page may be older.
    val person = if (isCrew) Friend(friend.id, crew?.name ?: friend.name) else Store.friends.firstOrNull { it.id == friend.id } ?: friend
    val first = if (isCrew) person.name else FirstName.of(friend.name); val room = Chats.rooms[friend.id]; val waiting = Chats.outbox.filter { it.friendId == friend.id }
    val started = !room?.messages.isNullOrEmpty() || waiting.isNotEmpty(); val outside = isCrew && crew?.joined == false; val failed = friend.id in Chats.failed
    desk.started = started
    // The box is there as soon as we know they can read it, or once loading failed: with no signal the words wait and go later.
    val canWrite = if (isCrew) crew?.joined == true else room != null || started || Chats.canChat != null || failed
    // Their Chili can show this. Unknown counts as yes: the server has the last word.
    val canChat = room?.canChat ?: Chats.canChat?.contains(friend.id) ?: true
    fun name(id: String?): String = if (!isCrew) first else id?.let { Chats.face(it, person) }?.let { FirstName.of(it.name) } ?: L("Someone")
    val seen = Chats.seen[friend.id]; val writing = if (seen == null) null else if (isCrew) seen.typers.takeIf { it.isNotEmpty() }?.let { l -> Outing.list(l.map { name(it) }) } else if (seen.typing) first else null
    val scroll = rememberScrollState(Int.MAX_VALUE); val d = LocalDensity.current; val focus = LocalFocusManager.current
    // The room between the bar and the box, so a chat with one thing in it fills the page.
    var tall by remember { mutableIntStateOf(0) }

    HideTabBar()
    DisposableEffect(friend.id) {
        Chats.onScreen = friend.id; if (desk.box.text.isEmpty() && desk.editing == null) desk.put(Chats.draft(friend.id))
        onDispose { if (Chats.onScreen == friend.id) Chats.onScreen = null }
    }
    LaunchedEffect(Chats.refused) { desk.takeBack(Chats.refused) }
    // Signed out with a chat open: there's nothing left to load, so the page goes instead.
    // Blocked here or on their profile, opened from here: nobody is left in the chat with them.
    val gone = !isCrew && Store.blocked.any { it.id == friend.id }; val wasGone = remember(friend.id) { gone }
    LaunchedEffect(gone) { if (gone && !wasGone) pages.pop() }
    LaunchedEffect(Session.user == null) { if (Session.user == null && !AppConfig.demo) { delay(500); pages.pop() } }
    suspend fun bills() = coroutineScope { launch { OutingStore.load() }; TabStore.load() }
    LaunchedEffect(friend.id) { bills() }
    // New things turn up while you're looking: every few seconds, slower once it's gone quiet.
    LaunchedEffect(friend.id, ChatStage.on) {
        if (!ChatStage.on) return@LaunchedEffect
        Chats.refresh(friend.id); Chats.read(friend.id); if (desk.settled) bills()
        var quiet = 0; var looks = 0
        while (!AppConfig.demo) {
            delay(if (quiet < 20) 2500 else if (quiet < 60) 5000 else 12_000)
            quiet = if (Chats.refresh(friend.id) || Chats.seen[friend.id]?.let { it.typing || it.typers.isNotEmpty() } == true) 0 else quiet + 1
            // A share ticked off on the other phone turns up here too.
            if (++looks % 8 == 0 || !TabStore.loaded) TabStore.load()
        }
    }

    // MARK: Staying at the end
    val near = with(d) { 240.dp.roundToPx() }; val close = with(d) { 40.dp.roundToPx() }
    LaunchedEffect(scroll) { launch { snapshotFlow { scroll.maxValue - scroll.value < near }.collect { if (it != desk.atEnd) { desk.atEnd = it; if (it) desk.below = 0 } } }
        launch { var was = scroll.maxValue; snapshotFlow { scroll.maxValue }.collect { now ->
            val old = was; was = now; if (now == Int.MAX_VALUE || old == Int.MAX_VALUE) return@collect
            if (desk.above && now > old) { desk.above = false; scroll.scrollTo(scroll.value + now - old) }
            else if (desk.following && !desk.going) { if (desk.settled) launch { scroll.animateScrollTo(scroll.maxValue, Weight.settle()) } else scroll.scrollTo(now) }
        } }
        launch { var hand = false; var from = 0
            launch { scroll.interactionSource.interactions.collect { if (it is DragInteraction.Start) { hand = true; from = scroll.value; desk.following = false; desk.going = false } } }
            launch { snapshotFlow { scroll.value }.collect { if (hand && from - it > close * 2) focus.clearFocus() } }
            snapshotFlow { scroll.isScrollInProgress }.collect { if (!it && hand) { hand = false; desk.following = scroll.maxValue - scroll.value < close } } }
    }
    LaunchedEffect(desk.ends) {
        if (desk.ends == 0) return@LaunchedEffect
        // Once more when the keyboard is up and the new words have their height.
        for (n in 0..1) { if (n == 0) delay(30) else delay(400); if (desk.following) { if (desk.gliding) scroll.animateScrollTo(scroll.maxValue, Weight.settle()) else scroll.scrollTo(scroll.maxValue) } }
    }
    var count by remember { mutableIntStateOf(waiting.size) }; LaunchedEffect(waiting.size) { if (waiting.size != count) { count = waiting.size; desk.toEnd() } }
    var lastId by remember { mutableStateOf(room?.messages?.lastOrNull()?.id) }
    LaunchedEffect(room?.messages?.lastOrNull()?.id) { val m = room?.messages?.lastOrNull() ?: return@LaunchedEffect; val old = lastId; if (old == m.id) return@LaunchedEffect; lastId = m.id
        if (!desk.going && (old == null || desk.atEnd || desk.following)) desk.toEnd(old != null) else if (!m.mine) desk.below++ }
    // Taken back while you were answering it: your words still go, on their own.
    LaunchedEffect(room?.messages?.size) { val a = desk.answering; if (a != null && room != null && room.messages.none { it.id == a.id }) desk.answering = null }

    val entries = entriesOf(room, person, crew, TabStore.people, OutingStore.byId, ::name)
    /** To a message that may be further back than what's here. */
    fun go(id: String) {
        desk.going = true; desk.following = false; focus.clearFocus()
        scope.launch {
            desk.above = true; val there = Chats.reach(id, friend.id)
            if (!there) { desk.above = false; desk.going = false; desk.following = desk.atEnd; Store.fail(L("That message isn't there any more.")); return@launch }
            // The older ones have to be on the page before it can go to one.
            delay(400); desk.above = false; if (!desk.going) return@launch
            val at = desk.places[id] ?: desk.places["note-$id"] ?: Chats.rooms[friend.id]?.messages?.firstOrNull { it.id == id }?.cardId?.let { desk.places["card-$it"] }
            if (at != null && at.isAttached) { desk.lit = id; scroll.animateScrollTo((at.positionInParent().y + at.size.height / 2f - scroll.viewportSize / 2f).toInt().coerceIn(0, scroll.maxValue), Weight.settle()); scope.launch { delay(1600); if (desk.lit == id) desk.lit = null } }
            delay(300); desk.going = false
        }
    }
    // Opened for one place: its card, wherever it is in the chat. Not there any more: the newest, as always.
    var openedAt by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (at == null) return@LaunchedEffect
        if (openedAt) { desk.going = false; return@LaunchedEffect }
        openedAt = true
        // The chat itself may still be on its way.
        for (n in 0 until 40) { if (Chats.rooms[friend.id] != null) break; delay(250) }
        fun here() = Chats.rooms[friend.id]?.let { r -> at in r.cards && r.messages.any { it.cardId == at && (it.what == ChatMessage.Kind.Place || it.what == ChatMessage.Kind.Day || it.what == ChatMessage.Kind.Off) } } == true
        for (n in 0 until 40) { if (here()) break; desk.above = true; if (!Chats.older(friend.id)) { desk.above = false; break } }
        if (!here()) { desk.going = false; desk.toEnd(false); return@LaunchedEffect }
        for (wait in listOf(150L, 450L)) {
            delay(wait); desk.above = false; if (!desk.going) return@LaunchedEffect
            desk.places["card-$at"]?.takeIf { it.isAttached }?.let { scroll.scrollTo((it.positionInParent().y + it.size.height / 2f - scroll.viewportSize / 2f).toInt().coerceIn(0, scroll.maxValue)) }
        }
        delay(600); desk.going = false
    }
    fun open(u: String) { if (LinkTitles.isVideo(u)) Leave.app(c, u) else Leave.web(c, u) }
    fun quoted(id: String): Pair<String, String>? { val m = room?.messages?.firstOrNull { it.id == id } ?: return null; return (if (m.mine) L("You") else name(m.by)) to (m.text ?: m.cardId?.let { room.cards[it]?.place?.name } ?: "") }
    fun unsend(m: ChatMessage) { Store.scope.launch { Chats.unsend(m, friend.id) } }

    Column(Modifier.fillMaxSize().background(Theme.ground).imePadding()) {
        PageBar(person.name, center = {
            Row(Modifier.clickable(rememberPress(), null) { pages.push(friend.crewId?.let { Route.Crew(it) } ?: Route.Person(person)) }.heightIn(min = 44.dp).semantics(mergeDescendants = true) { contentDescription = person.name; onClick(if (isCrew) L("Opens the crew") else L("Opens %@'s Passport", first), null) }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                ChatFace(person, 32.dp); Text(person.name, style = Typo.headline, color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false)); EmberChevron()
            }
        }) {
            TapMenu(buildList {
                if (started) add(MenuItem(L("Search"), "magnifyingglass") { desk.searching = true })
                if (!isCrew) add(muteItem(person))
                else if (crew?.joined == true) {
                    add(MenuItem(L("Who's in the chat"), "person.2") { desk.people = true })
                    add(MenuItem(if (crew.muted) L("Unmute") else L("Mute"), if (crew.muted) "bell" else "bell.slash") { Store.scope.launch { Chats.mute(person, !crew.muted) } })
                }
                if (!isCrew) add(MenuItem(L("Report or block"), "flag", more = listOf(MenuItem(L("Report"), "flag") { desk.reporting = true }, MenuItem(L("Block"), "hand.raised", destructive = true) { desk.blocking = true })))
                else add(MenuItem(L("Report crew"), "flag") { desk.reporting = true })
                if (isCrew && crew?.joined == true) add(MenuItem(L("Leave the chat"), "rectangle.portrait.and.arrow.right", destructive = true) { desk.leaving = true })
            }, L("More for %@", person.name)) { IconCircleLabel("ellipsis", 44.dp) }
        }
        if (!isCrew) ChatTabLine(person)
        Box(Modifier.weight(1f).onSizeChanged { tall = it.height }) {
            Column(Modifier.fillMaxSize().verticalScroll(scroll).heightIn(min = with(d) { tall.toDp() }).padding(horizontal = Theme.margin.dp, vertical = 16.dp), Arrangement.spacedBy(12.dp)) {
                if (outside) CrewChatDoor(person)
                else if (started) {
                    if (room?.more == true) Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Earlier"), chevron = false) { scope.launch { desk.above = true; if (!Chats.older(friend.id)) desk.above = false } } }
                    // The whole chat is here: it opens with who it's with, and what's said sits by the box however little it is.
                    else { ChatStart(person); Spacer(Modifier.weight(1f)) }
                    entries.forEach { e -> key(e.id) { Box(Modifier.fillMaxWidth().onGloballyPositioned { desk.places[e.id] = it }) { DisposableEffect(e.id) { onDispose { desk.places.remove(e.id) } }
                        val shown: @Composable () -> Unit = { when (val w = e.show) {
                            is ChatWhat.Day -> Small("${Ago.alone(w.at)}, ${DayText.time(w.at)}")
                            is ChatWhat.Note -> Small(w.words)
                            is ChatWhat.Card -> { val m = room?.messages?.lastOrNull { it.cardId == w.card.id && it.what == ChatMessage.Kind.Place }
                                SwipeToAnswer({ if (m != null) desk.answer(m) }) { ChatPlaceCard(w.card, person, { desk.dating = w.card }, { desk.booking = w.card.place }, if (m?.mine == true) ({ unsend(m) }) else null) } }
                            is ChatWhat.Said -> SaidLine(w.m, name(w.m.by), desk, w.m.replyTo?.let { it to quoted(it) }, ::name, ::go, ::open)
                            is ChatWhat.Vote -> ChatVoteCard(w.vote, person, if (w.m.mine && w.vote.winner == null) ({ unsend(w.m) }) else null)
                            is ChatWhat.Trip -> ChatTripCard(w.trip, person, if (w.trip.mine) ({ unsend(room?.messages?.lastOrNull { it.tripId == w.trip.id && it.what == ChatMessage.Kind.Trip } ?: w.m) }) else null)
                            is ChatWhat.Bill -> ChatBillCard(w.bill, person)
                            is ChatWhat.CrewBill -> CrewBillCard(w.outing)
                        } }
                        val f = e.from
                        if (f != null) Column(Modifier.padding(top = 4.dp), Arrangement.spacedBy(8.dp)) {
                            Row(Modifier.clearAndSetSemantics { }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Avatar(f, 24.dp); Text(FirstName.of(f.name), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) }
                            shown()
                        } else shown()
                    } } }
                    // Under the last thing you said: how far it's got.
                    if (waiting.isEmpty()) room?.messages?.lastOrNull { it.what == ChatMessage.Kind.Text || it.what == ChatMessage.Kind.Place }?.takeIf { it.mine }?.let { m ->
                        Text(reached(m, seen, crew), Modifier.fillMaxWidth().pullUp(4.dp), style = Typo.footnote.copy(textAlign = TextAlign.End), color = Ember.ink2)
                    }
                    waiting.forEach { o -> key(o.id) { Outgoing(o, friend.id, o.replyTo?.let { it to quoted(it) }, ::go, ::open) } }
                    if (writing != null) TypingBubble(writing)
                    // Nights that have been and gone, still waiting for your verdict.
                    (room?.cards?.values ?: emptyList()).filter { ChatDay.over(it) && ChatPlans.visit(it) == null && (!isCrew || Chats.myId in it.wants) }.sortedBy { it.day ?: "" }.forEach { card -> key(card.id) {
                        // In a crew the others may well have gone: only you're out of it.
                        Box(Modifier.padding(top = 8.dp)) { HowWasIt(card, person) { Store.scope.launch { if (isCrew) Chats.want(card, false, person) else Chats.pick(card, null, false, person) } } }
                    } }
                } else if (room == null && failed) LoadFailedRow(Modifier.padding(top = 24.dp), L("Couldn't load this chat.")) { Chats.refresh(friend.id) }
                else if (room == null && Chats.isOn) WaitingHere(Modifier.heightIn(min = 200.dp))
                else if (canChat) { ChatStart(person); Spacer(Modifier.height(8.dp)); ChatFirstPlaces(person) { desk.picking = true } }
                else ReachThem(person, Modifier.padding(top = 8.dp))
            }
            androidx.compose.animation.AnimatedVisibility(started && !desk.atEnd, Modifier.align(Alignment.BottomEnd).padding(end = Theme.margin.dp, bottom = 12.dp), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) { Box {
                IconCircle("arrow.down", if (desk.below > 0) L("New messages below") else L("Go to the newest"), size = 44.dp, overImagery = true) { desk.toEnd() }
                if (desk.below > 0) Box(Modifier.align(Alignment.TopEnd).size(12.dp).background(Ember.ember, CircleShape))
            } }
        }
        if (canWrite && canChat) Composer(desk, person, isCrew, ::name) { id -> quoted(id)?.second ?: "" }
    }

    ChatSearch(desk.searching, { desk.searching = false }, person) { m -> go(m.id) }
    SpotPicker(desk.picking, { desk.picking = false }, L("Send a place"), once = true) { p -> Chats.send(p, null, person) }
    VoteMaker(desk.asking, person, { desk.asking = false }) { places, day -> Chats.ask(places, day, person) }
    CrewChatPeople(desk.people, person) { desk.people = false }
    DayChooser(desk.dating, { desk.dating = null }) { card, at, timed -> Store.scope.launch { Chats.pick(card, at, timed, person) } }
    TableChooser(desk.booking) { desk.booking = null }
    Choice(desk.leaving, { desk.leaving = false }, L("Leave the chat?"), L("You're still in the crew, and you can join the chat again. You won't see what's said while you're out."), listOf(DialogButton(L("Leave the chat"), ButtonKind.Destructive) { Store.scope.launch { Chats.leaveChat(person) } }))
    Choice(desk.reporting, { desk.reporting = false }, if (isCrew) L("What's wrong with this crew?") else L("What's wrong with %@'s account?", person.name), buttons = reportButtons { r -> Store.scope.launch { val id = friend.crewId; if (id != null) Chats.report(id, r) else Store.report(null, person, r) } })
    Choice(desk.blocking, { desk.blocking = false }, L("Block %@? You'll stop being friends and won't see each other's visits.", person.name), buttons = listOf(DialogButton(L("Block"), ButtonKind.Destructive) { Store.block(person) }))
    ChoiceFor(desk.reportingWords, { desk.reportingWords = null }, { L("Report message") }) { m -> reportButtons(words = true) { r -> Store.scope.launch { Chats.report(m, r) } } }
}

@Composable private fun Small(t: String) = Text(t, Modifier.fillMaxWidth().padding(vertical = 4.dp), style = Typo.footnote.copy(textAlign = TextAlign.Center), color = Ember.ink2)

private fun reached(m: ChatMessage, s: ChatSeen?, crew: CrewChat?): String {
    val sent = if (s?.got?.let { it >= m.createdAt } == true) L("Delivered") else L("Sent")
    if (crew == null) return if (s?.read?.let { it >= m.createdAt } == true) L("Seen") else sent
    val saw = crew.inIt.filter { p -> s?.reads?.get(p.id)?.let { it >= m.createdAt } == true }
    return if (saw.isEmpty()) sent else if (saw.size == crew.inIt.size && saw.size > 1) L("Seen by everyone") else L("Seen by %@", Outing.list(saw.map { it.first }))
}

/** What's said, in order. Each place shows once, whole, at the last thing that moved it on; before that it's a line saying what happened. */
private fun entriesOf(room: Chats.Room?, person: Friend, crew: CrewChat?, tab: List<TabPerson>, outings: Map<String, Outing>, name: (String?) -> String): List<ChatEntry> {
    if (room == null) return emptyList()
    val isCrew = person.crewId != null; val K = ChatMessage.Kind.Text; val latest = HashMap<String, String>(); val tripAt = HashMap<String, String>()
    for (m in room.messages) {
        if (m.what == ChatMessage.Kind.Place || m.what == ChatMessage.Kind.Day || m.what == ChatMessage.Kind.Off) m.cardId?.let { if (it in room.cards) latest[it] = m.id }
        if (m.what == ChatMessage.Kind.Trip || m.what == ChatMessage.Kind.TripNew) m.tripId?.let { if (it in room.trips) tripAt[it] = m.id }
    }
    // Whose words or card came last, so a name isn't said twice in a row.
    var before: String? = null
    fun from(m: ChatMessage): Friend? {
        val was = before; before = if (m.mine) Chats.myId else m.by; val by = m.by
        if (!isCrew || m.mine || by == null || by == was) return null
        return Chats.face(by, person) ?: Friend(by, L("Someone"))
    }
    /** A yes to a day that stood already. A day picked after it has its line further down. */
    fun coming(m: ChatMessage) = m.what == ChatMessage.Kind.Want && m.cardId?.let { room.cards[it] }?.day != null && room.messages.none { it.what == ChatMessage.Kind.Day && it.cardId == m.cardId && it.createdAt > m.createdAt }
    fun note(m: ChatMessage, at: String) = m.what?.let { Chats.happened(it, m.mine, name(m.by), at, coming(m)) } ?: ""
    val out = ArrayList<ChatEntry>(); var last: Instant? = null; var stops = listOf<ChatMessage>(); val since = room.messages.firstOrNull()?.createdAt
    val bills = ArrayDeque(if (isCrew) emptyList() else ChatBills.loose(person.id, room.cards.values, since)); val shared = ArrayDeque(if (isCrew) ChatBills.crew(crew, room.cards.values, since) else emptyList())
    fun bill(b: TabPerson.Bill) { out.add(ChatEntry("bill-" + b.outingId, show = ChatWhat.Bill(b))) }
    fun bill(o: Outing) { out.add(ChatEntry("bill-" + o.id, show = ChatWhat.CrewBill(o))) }
    for (m in room.messages) {
        while (bills.isNotEmpty() && bills.first().visitDate < m.createdAt) bill(bills.removeFirst())
        while (shared.isNotEmpty() && shared.first().visitDate < m.createdAt) { bill(shared.removeFirst()); before = null }
        // When it was: at the start of a day, and after an hour's quiet.
        val l = last; if (l == null || DayText.day(l) != DayText.day(m.createdAt) || m.createdAt.epochSecond - l.epochSecond > 3600) { out.add(ChatEntry("day-" + m.id, show = ChatWhat.Day(m.createdAt))); before = null }
        last = m.createdAt; val card = m.cardId?.let { room.cards[it] }
        when (m.what) {
            K -> out.add(ChatEntry(m.id, from(m), ChatWhat.Said(m)))
            ChatMessage.Kind.Place, ChatMessage.Kind.Day, ChatMessage.Kind.Off -> if (card != null) { val whole = latest[card.id] == m.id
                if (m.what != ChatMessage.Kind.Place || !whole) { out.add(ChatEntry("note-" + m.id, show = ChatWhat.Note(note(m, card.place.name)))); before = null }
                if (whole) out.add(ChatEntry("card-" + card.id, if (m.what == ChatMessage.Kind.Place) from(m) else null, ChatWhat.Card(card)))
            }
            ChatMessage.Kind.Want -> if (card != null) { out.add(ChatEntry(m.id, show = ChatWhat.Note(note(m, card.place.name)))); before = null }
            ChatMessage.Kind.Vote -> m.voteId?.let { room.votes[it] }?.let { out.add(ChatEntry(m.id, from(m), ChatWhat.Vote(it, m))) }
            ChatMessage.Kind.Trip, ChatMessage.Kind.TripNew -> m.tripId?.let { room.trips[it] }?.let { t -> val whole = tripAt[t.id] == m.id
                if (m.what == ChatMessage.Kind.TripNew || !whole) { out.add(ChatEntry("note-" + m.id, show = ChatWhat.Note(note(m, t.trip.title)))); before = null }
                if (whole) out.add(ChatEntry("trip-" + t.id, if (m.what == ChatMessage.Kind.Trip) from(m) else null, ChatWhat.Trip(t, m)))
            }
            ChatMessage.Kind.Stop -> { before = null; val end = out.lastOrNull(); val lead = stops.lastOrNull()
                // "Dan added Pavilhão and Red Frog": several in a row are one line.
                if (end != null && end.id.startsWith("stops-") && lead != null && lead.by == m.by && lead.mine == m.mine && lead.tripId == m.tripId) { stops = stops + m; out[out.size - 1] = ChatEntry(end.id, show = ChatWhat.Note(note(m, Outing.list(stops.mapNotNull { it.text })))) }
                else { stops = listOf(m); out.add(ChatEntry("stops-" + m.id, show = ChatWhat.Note(note(m, m.text ?: L("a place"))))) }
            }
            ChatMessage.Kind.OnList, ChatMessage.Kind.In -> { out.add(ChatEntry(m.id, show = ChatWhat.Note(note(m, m.text ?: L("a place"))))); before = null }
            else -> {}
        }
    }
    bills.forEach { bill(it) }; shared.forEach { bill(it) }
    return out
}

// MARK: - One message

@Composable
private fun SaidLine(m: ChatMessage, by: String, desk: ChatDesk, quoting: Pair<String, Pair<String, String>?>?, name: (String?) -> String, go: (String) -> Unit, open: (String) -> Unit) {
    val c = LocalContext.current; val clip = LocalClipboardManager.current; val mine = ChatFeeling.of(m.reactions.firstOrNull { it.mine }?.kind ?: "")
    fun react(f: ChatFeeling) { Store.scope.launch { Chats.react(m, f.raw, desk.key) } }
    SwipeToAnswer({ desk.answer(m) }) {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), if (m.mine) Alignment.End else Alignment.Start) {
            HoldMenu(buildList {
                add(MenuItem(L("Reply"), "arrowshape.turn.up.left") { desk.answer(m) })
                add(MenuItem(L("Copy"), "doc.on.doc") { clip.setText(androidx.compose.ui.text.AnnotatedString(m.text ?: "")) })
                if (Chats.canEdit(m)) add(MenuItem(L("Edit"), "pencil") { desk.change(m) })
                if (m.mine) add(MenuItem(L("Take it back"), "arrow.uturn.backward", destructive = true) { Store.scope.launch { Chats.unsend(m, desk.key) } }) else add(MenuItem(L("Report message"), "flag") { desk.reportingWords = m })
            }, if (m.mine) Modifier.padding(start = 48.dp) else Modifier.padding(end = 48.dp), top = { shut ->
                FeelingRow(mine) { shut(); react(it) }
                Text(DayText.text(m.createdAt, "dMMMyyyy") + ", " + DayText.time(m.createdAt), Modifier.padding(horizontal = 16.dp).padding(bottom = 4.dp), style = Typo.footnote, color = Ember.ink2)
            }) { Bubble(m.text ?: "", m.mine, by, quoting, m.edited, desk.lit == m.id, go, open) }
            if (m.reactions.any { ChatFeeling.of(it.kind) != null }) ReactionMarks(m.reactions, name, Modifier.pullUp(12.dp).padding(horizontal = 12.dp)) { react(it) }
            ChatWords.links(m.text ?: "").firstOrNull()?.second?.let { u -> Box(if (m.mine) Modifier.padding(start = 48.dp) else Modifier.padding(end = 48.dp)) { ChatLinkRow(u) { open(u) } } }
        }
    }
}

@Composable
private fun Bubble(text: String, mine: Boolean, by: String, quoting: Pair<String, Pair<String, String>?>?, edited: Boolean, lit: Boolean, go: (String) -> Unit, open: (String) -> Unit) {
    val ink = if (mine) Ember.paper else Ember.ink; val soft = if (mine) Ember.paper.copy(alpha = 0.85f) else Ember.ink2; val old = quoting?.second
    val about = listOfNotNull(quoting?.let { if (old != null) L("Answers %@: %@", old.first, old.second) else L("An earlier message") }, if (edited) L("Edited") else null).joinToString(", ")
    // Held, it's lifted off the page: without the page's colour under it, the chat behind shows through the words.
    Column(Modifier.background(Theme.ground, corner(Corner.tile)).background(if (mine) Ember.yes else Ember.wash, corner(Corner.tile)).then(if (lit) Modifier.border(2.dp, Ember.mark, corner(Corner.tile)) else Modifier).padding(horizontal = 16.dp, vertical = 12.dp)
        .semantics(mergeDescendants = true) { contentDescription = if (mine) L("You: %@", text) else "$by: $text"; if (about.isNotEmpty()) stateDescription = about }, Arrangement.spacedBy(8.dp)) {
        if (quoting != null) Column(Modifier.clickable(rememberPress(), null) { go(quoting.first) }.drawBehind { drawRoundRect(soft, Offset.Zero, Size(4.dp.toPx(), size.height), CornerRadius(2.dp.toPx())) }.padding(start = 12.dp), Arrangement.spacedBy(4.dp)) {
            if (old != null) { Text(old.first, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = soft); Text(old.second, style = Typo.footnote, color = soft, maxLines = 2, overflow = TextOverflow.Ellipsis) } else Text(L("An earlier message"), style = Typo.footnote, color = soft)
        }
        Text(remember(text) { ChatWords.styled(text, open) }, style = Typo.body, color = ink)
        if (edited) Text(L("Edited"), style = Typo.footnote, color = soft)
    }
}

/** On its way, or not through yet. */
@Composable
private fun Outgoing(o: ChatOutgoing, friendId: String, quoting: Pair<String, Pair<String, String>?>?, go: (String) -> Unit, open: (String) -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp), Alignment.End) {
    Box(Modifier.padding(start = 48.dp).alpha(if (o.failed) 0.6f else 1f)) { Bubble(o.words, true, "", quoting, edited = false, lit = false, go, open) }
    if (o.failed) HoldMenu(listOf(MenuItem(L("Don't send it"), "trash", destructive = true) { Chats.discard(o.id) })) {
        Row(Modifier.clickable(rememberPress(), null) { Chats.retry(friendId) }.heightIn(min = 44.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
            Icon(sf("exclamationmark.circle"), null, Modifier.size(17.dp), tint = Ember.link); Text(L("Not sent. Tap to try again."), style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.link)
        }
    }
}

// MARK: - The box

@Composable
private fun Composer(desk: ChatDesk, friend: Friend, isCrew: Boolean, name: (String?) -> String, words: (String) -> String) {
    val scope = rememberCoroutineScope(); var typing by remember { mutableStateOf(false) }; val text = desk.box.text; val empty = text.isBlank(); val editing = desk.editing; val answering = desk.answering
    fun changed(v: TextFieldValue) {
        val new = v.text.take(1000); val same = new == desk.box.text; desk.box = if (new.length == v.text.length) v else TextFieldValue(new, TextRange(new.length)); if (same) return
        if (desk.editing == null) { if (new.isNotEmpty() && new != Chats.draft(desk.key)) Chats.typing(desk.key); Chats.keepDraft(new, desk.key) }
        if (desk.why != null && new != desk.turnedDown) desk.why = null
    }
    fun send() {
        val t = desk.box.text; val m = desk.editing
        if (m != null) { scope.launch {
            // Not changed: the words stay in the box with the reason, so nothing you wrote is lost.
            val no = Chats.edit(m, t, desk.key); if (desk.editing?.id != m.id) return@launch
            if (no != null) { desk.turnedDown = desk.box.text; desk.why = no } else desk.stopEditing()
        }; return }
        val to = desk.answering?.id; desk.put(""); Chats.keepDraft("", desk.key); desk.why = null; desk.answering = null; Chats.say(t, desk.key, to)
    }
    // Going on with words that are already in the box: a tap on it could leave the cursor in front of them.
    LaunchedEffect(typing) { if (typing) { if (!desk.going && (desk.atEnd || desk.following)) desk.toEnd(); for (w in listOf(30L, 100L)) { delay(w); desk.box = desk.box.copy(selection = TextRange(desk.box.text.length)) } } }
    Column(Modifier.fillMaxWidth().background(Theme.ground)) {
        Hairline()
        Column(Modifier.fillMaxWidth().navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
            desk.why?.let { Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) { Icon(sf("exclamationmark.circle"), null, Modifier.size(17.dp), tint = Ember.mark); Text(it, style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.mark) } }
            if (editing != null) ChatStrip(L("Editing"), editing.text ?: "") { desk.stopEditing() }
            else if (answering != null) ChatStrip(if (answering.mine) L("Answering yourself") else L("Answering %@", name(answering.by)), words(answering.id)) { desk.answering = null }
            else Chats.ready[friend.id]?.let { p -> ReadyPlace(p, FirstName.of(friend.name), { Chats.ready -= friend.id; Chats.send(p, null, friend) }) { Chats.ready -= friend.id } }
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.Bottom) {
                if (isCrew) TapMenu(listOf(MenuItem(L("Send a place"), "mappin.and.ellipse") { desk.picking = true }, MenuItem(L("Ask where to go"), "chart.bar") { desk.asking = true }), L("Send a place or ask where to go")) { IconCircleLabel("mappin.and.ellipse", 44.dp) }
                else IconCircle("mappin.and.ellipse", L("Send a place"), size = 44.dp) { desk.picking = true }
                Row(Modifier.weight(1f).quiet(corner(Corner.card)).padding(start = 16.dp), verticalAlignment = Alignment.Bottom) {
                    BasicTextField(desk.box, ::changed, Modifier.weight(1f).padding(vertical = 12.dp).focusRequester(desk.focus).onFocusChanged { typing = it.isFocused }.semantics { contentDescription = L("Message") }, textStyle = Typo.body.copy(color = Ember.ink), maxLines = 6,
                        cursorBrush = SolidColor(Ember.ember), keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Sentences), decorationBox = { f -> Box { if (text.isEmpty()) Text(L("Message"), Modifier.clearAndSetSemantics { }, style = Typo.body, color = Ember.ink2); f() } })
                    Box(Modifier.pressable(!empty) { send() }.size(44.dp).semantics { contentDescription = if (editing == null) L("Send") else L("Save") }, Alignment.Center) {
                        Box(Modifier.size(34.dp).then(if (empty) Modifier.background(Ember.wash, CircleShape) else Modifier.emberFill(CircleShape, glow = false)), Alignment.Center) { Icon(sf(if (editing == null) "arrow.up" else "checkmark"), null, Modifier.size(19.dp), tint = if (empty) Ember.ink3 else Color.White) }
                    }
                }
            }
        }
    }
}
