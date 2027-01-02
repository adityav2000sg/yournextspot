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
import android.content.Intent
import androidx.compose.foundation.gestures.snapping.rememberSnapFlingBehavior
import com.adityavaidya.chili.app.place.PlaceDoors
import java.time.*
import java.time.temporal.WeekFields

/* The place, and where the two of you have got to (ChatPlaceCard, HowWasIt, DayChooser, TableChooser and CalendarEntry in ChatView.swift). */

object PlaceLink {
    /** The Reel or page it came from, or the place itself on a map, which opens on any phone. */
    fun url(p: Place, link: String?): String {
        if (link != null) return link
        val b = android.net.Uri.parse("https://maps.apple.com/").buildUpon().appendQueryParameter("q", p.name)
        if (p.lat != 0.0 || p.lng != 0.0) b.appendQueryParameter("ll", "${p.lat},${p.lng}")
        return b.build().toString()
    }
    /** "Osteria Nina, Italian restaurant in Duxton": the link alone doesn't say which place it's about. */
    fun words(p: Place): String = "${p.name}, ${p.kindLine}"
    /** The place in this phone's own maps app. */
    fun maps(c: Context, p: Place) { Leave.app(c, "geo:${p.lat},${p.lng}?q=" + android.net.Uri.encode(if (p.lat != 0.0 || p.lng != 0.0) "${p.lat},${p.lng}(${p.name})" else p.name)) }
}

@Composable
fun ChatPlaceCard(card: ChatCard, friend: Friend, onDay: () -> Unit, onBook: () -> Unit, onUnsend: (() -> Unit)?) {
    val c = LocalContext.current; val pages = LocalPages.current; val me = Chats.myId
    val iWant = me in card.wants; val isCrew = friend.crewId != null
    /** Everyone else who wants to go. */
    val others = ChatPlans.company(card, friend).filter { it.id in card.wants }; val over = ChatDay.over(card); val first = FirstName.of(friend.name)
    // They've said so here, or Friends says already that you both want to: nobody has to say it twice before there's a day.
    val theyWant = others.isNotEmpty() || (!isCrew && iWant && Social.bothWant.any { w -> w.place.place.id == card.place.id && w.friends.any { it.id == friend.id } })
    var callingOff by remember(card.id) { mutableStateOf(false) }
    /** What either of you can do to a day that's been picked. */
    val changes = listOf(MenuItem(L("Change the day"), "calendar", action = onDay), MenuItem(L("Call it off"), "xmark.circle", destructive = true) { callingOff = true })
    fun want(on: Boolean) { Store.scope.launch { Chats.want(card, on, friend) } }
    @Composable fun faces(words: String) = Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        OverlapRow(8.dp) {
            if (isCrew) others.take(4).forEach { Avatar(it, 30.dp) } else if (theyWant || !iWant) Avatar(friend, 30.dp)
            if (iWant) MyFace(30.dp)
        }
        Text(words, style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
    }
    val names = Outing.list(others.map { FirstName.of(it.name) })
    HoldMenu(buildList {
        add(MenuItem(L("Open in Maps"), "map") { PlaceLink.maps(c, card.place) })
        if (card.day != null && !over) addAll(changes)
        if (iWant && card.day == null) add(MenuItem(L("I don't want to go"), "minus.circle") { want(false) })
        // With a day picked it's a plan, and that's called off, so that the other one hears about it.
        if (onUnsend != null && (card.day == null || over)) add(MenuItem(L("Take it back"), "arrow.uturn.backward", destructive = true, action = onUnsend))
    }) {
        Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).clip(corner(Corner.card))) {
            // Its photo. With a Reel or a TikTok behind it, a play mark opens that.
            Box(Modifier.fillMaxWidth().height(168.dp), Alignment.Center) {
                PlaceThumb(card.place, Modifier.fillMaxSize().clickable(rememberPress(), null) { pages.push(Route.Place(card.place)) }.clearAndSetSemantics { }, side = 390.dp, cornerRadius = 0f, hero = true)
                card.link?.let { link ->
                    val video = LinkTitles.isVideo(link)
                    SameInBothModes { Box(Modifier.pressable(feel = Feel.Light) { Leave.web(c, link) }.size(56.dp).glass(CircleShape, dark = false).semantics { contentDescription = if (video) L("Watch the video it came from") else L("Open the page it came from") }, Alignment.Center) { Icon(sf(if (video) "play.fill" else "link"), null, Modifier.size(25.dp), tint = Color.White) } }
                }
            }
            Column(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(16.dp)) {
                Column(Modifier.fillMaxWidth().clickable(rememberPress(), null) { pages.push(Route.Place(card.place)) }, Arrangement.spacedBy(4.dp)) {
                    FullName(card.place.name, step = TypoStep.Section); Text(card.place.kindLine, style = Typo.subheadline, color = Ember.ink2)
                }
                val day = card.day
                when {
                    over -> Results(card, friend, others)
                    day != null -> {
                        Text(ChatDay.words(day, card.time, card.place.experience), style = Typo.headline, color = Ember.ink)
                        if (isCrew) {
                            val all = (if (iWant) listOf(L("you")) else emptyList()) + others.map { FirstName.of(it.name) }
                            faces(if (all.isEmpty()) L("Nobody has said they're coming yet") else if (all.size == 1 && !iWant) L("%@ is going", all[0]) else L("Going: %@", Outing.list(all)))
                        } else if (iWant && others.isEmpty()) Text(L("%@ hasn't answered yet", first), style = Typo.subheadline, color = Ember.ink2)
                        // Also between two: the day can be picked before you've said yes here, and only a yes puts it on your Trips.
                        if (!iWant) EmberButton(L("I'll come")) { want(true) }
                        Pair({ m -> if (card.place.experience != Experience.Coffee) CreamButton(L("Book a table"), m, height = 52.dp) { onBook() } }, { m -> QuietButton(L("Add to calendar"), m) { addToCalendar(c, card, if (isCrew) names else first) } }, card.place.experience != Experience.Coffee)
                        Box(Modifier.fillMaxWidth(), Alignment.Center) { TapMenu(changes, L("Change or call off")) { Box(Modifier.heightIn(min = 44.dp).padding(horizontal = 8.dp), Alignment.Center) { Text(L("Change or call off"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) } } }
                    }
                    iWant && theyWant -> { faces(if (isCrew) (if (others.size == 1) L("You and %@ want to go", names) else L("You, %@ want to go", names)) else L("You both want to go")); CreamButton(L("Pick a day"), Modifier.fillMaxWidth()) { onDay() } }
                    iWant -> faces(if (isCrew) L("You want to go. Waiting for the others.") else L("Waiting for %@", first))
                    else -> {
                        faces(when { others.size > 1 -> L("%@ want to go", names); others.size == 1 -> L("%@ wants to go", names); isCrew -> L("Who's in?"); else -> L("%@ says go", first) })
                        EmberButton(L("I want to go")) { want(true) }
                    }
                }
            }
        }
    }
    Choice(callingOff, { callingOff = false }, L("Call off %@?", card.place.name), if (isCrew) L("Everyone who's going will be told.") else L("%@ will be told.", first),
        listOf(DialogButton(L("Call it off"), ButtonKind.Destructive) { Store.scope.launch { Chats.pick(card, null, false, friend) } }, DialogButton(L("Keep it"), ButtonKind.Cancel)))
}

/** On a place's own page: your plan for it, or a way to make one. */
@Composable
fun PlanRow(place: Place) {
    if (!Chats.isOn || Chats.partners.isEmpty()) return
    val pages = LocalPages.current; var choosing by remember { mutableStateOf(false) }; val plan = Chats.planned(place)
    Box(Modifier.rowPress { if (plan != null) pages.push(ChatAt(plan.second, plan.first.id)) else choosing = true }) {
        if (plan != null) PlainRowLabel(L("Your plan with %@", plan.second.short), plan.first.day?.let { ChatDay.words(it, plan.first.time, place.experience) }) else PlainRowLabel(L("Make a plan with a friend"))
    }
    PlanWithSheet(choosing, { choosing = false }, place) { f -> choosing = false; Chats.offer(place, f); pages.push(Route.Chat(f)) }
}

@Composable
private fun PlanWithSheet(show: Boolean, onDismiss: () -> Unit, place: Place, pick: (Friend) -> Unit) = Sheet(show, onDismiss, Detent.Medium) {
    val all = Chats.partners
    SheetBar(L("Who's going with you?"), close = onDismiss)
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 24.dp).navigationBarsPadding()) {
        all.forEach { f -> key(f.id) { Lined(below = f.id != all.last().id) { Row(Modifier.fillMaxWidth().rowPress { pick(f) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Box(Modifier.clearAndSetSemantics { }) { ChatFace(f, 44.dp) }
            Text(f.name, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); EmberChevron()
        } } } }
    }
}

/** Two buttons side by side; one over the other when the text is large. */
@Composable
private fun Pair(a: @Composable (Modifier) -> Unit, b: @Composable (Modifier) -> Unit, both: Boolean) {
    if (!both) b(Modifier.fillMaxWidth())
    else if (LocalDensity.current.fontScale >= 1.2f) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { a(Modifier.fillMaxWidth()); b(Modifier.fillMaxWidth()) }
    // Side by side when both labels fit on one line each, otherwise one above the other.
    else com.adityavaidya.chili.app.outings.FirstThatFits(Modifier.fillMaxWidth(), { Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { a(Modifier.weight(1f)); b(Modifier.weight(1f)) } },
        { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { a(Modifier.fillMaxWidth()); b(Modifier.fillMaxWidth()) } })
}

/** Been: both verdicts, once yours is in. Until then only the question under the chat asks. */
@Composable
private fun Results(card: ChatCard, friend: Friend, others: List<Friend>) {
    val mine = ChatPlans.visit(card)?.rating; val isCrew = friend.crewId != null
    @Composable fun verdict(who: String, r: Rating?, face: @Composable () -> Unit) = Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        face(); Text(who, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
        if (r != null) { Text(r.word, style = Typo.body, color = Ember.ink); RatingMark(r, 24.dp) } else Text(L("Hasn't said yet"), style = Typo.body, color = Ember.ink2)
    }
    if (mine != null) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        verdict(L("You"), mine) { MyFace(30.dp) }
        ChatPlans.company(card, friend).forEach { f -> verdict(FirstName.of(f.name), ChatPlans.theirs(card, f)) { Avatar(f, 30.dp) } }
        if (isCrew) CrewPlaceBill(card) else ChatPlaceBill(card, friend)
    } else card.day?.let { day ->
        Text(ChatDay.words(day, card.time, card.place.experience), style = Typo.body, color = Ember.ink2)
        if (isCrew && others.isNotEmpty()) Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            OverlapRow(8.dp) { others.take(4).forEach { Avatar(it, 30.dp) }; if (Chats.myId in card.wants) MyFace(30.dp) }
            Text(L("Went: %@", Outing.list(others.map { FirstName.of(it.name) })), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
        }
    }
}

/** The night's been and gone: five verdicts, right there. Theirs stays hidden until yours is in. */
@Composable
fun HowWasIt(card: ChatCard, friend: Friend, didntGo: () -> Unit) {
    val c = LocalContext.current; var picked by remember(card.id) { mutableStateOf<Rating?>(null) }
    val first = FirstName.of(friend.name); val with = ChatPlans.company(card, friend); val isCrew = friend.crewId != null; val answered = ChatPlans.invite(card, with) != null
    Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("How was %@?", card.place.name), style = TypoStep.Section.style, color = Ember.ink)
            Text(if (isCrew) (if (answered) L("Someone has answered. You'll see theirs once you have too.") else L("The others only see yours after giving theirs.")) else if (answered) L("%@ has answered. You'll both see once you have too.", first) else L("%@ only sees yours after giving theirs.", first),
                style = Typo.subheadline, color = Ember.ink2)
        }
        VerdictButtons(picked) { r -> if (picked == null) { picked = r; Haptics.verdictSaved(c); Store.scope.launch { delay(450); ChatPlans.rate(card, r, with) } } }
        Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { TextLink(if (isCrew) L("I didn't go") else L("We didn't go"), chevron = false) { didntGo() } }
    }
}

/** The phone's own "New event" form, filled in. It asks for no access to your calendar: nothing is read, and you save it. */
fun addToCalendar(c: Context, card: ChatCard, friend: String) {
    val p = card.place; val start = card.day?.let { ChatDay.date(it, card.time, p.experience) } ?: Instant.now()
    val i = Intent(Intent.ACTION_INSERT).setData(android.provider.CalendarContract.Events.CONTENT_URI)
        .putExtra(android.provider.CalendarContract.Events.TITLE, if (friend.isEmpty()) p.name else L("%@ with %@", p.name, friend))
        .putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, start.toEpochMilli()).putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, start.toEpochMilli() + 2 * 3_600_000)
        .putExtra(android.provider.CalendarContract.EXTRA_EVENT_ALL_DAY, card.time == null)
        .putExtra(android.provider.CalendarContract.Events.EVENT_LOCATION, listOf(p.name, p.area, p.city).filter { it.isNotEmpty() }.joinToString(", ")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    if (runCatching { c.startActivity(i) }.isFailure) Store.fail(L("That didn't work. Try again."))
}

// MARK: - Choosing a day

@Composable
fun DayChooser(card: ChatCard?, onDismiss: () -> Unit, done: (ChatCard, LocalDateTime, Boolean) -> Unit) = SheetFor(card, onDismiss) { c ->
    val kind = c.place.experience; val close = LocalDismiss.current; val zone = ZoneId.systemDefault()
    // Opens on tonight while there's still an evening to pick, else tomorrow.
    var at by remember(c.id) { mutableStateOf((c.day?.let { ChatDay.date(it, c.time, kind) } ?: ChatDay.date(ChatDay.key(Instant.now()), null, kind)!!.let { if (it > Instant.now()) it else it.plusSeconds(86_400) }).atZone(zone).toLocalDateTime()) }
    var timed by remember(c.id) { mutableStateOf(c.day == null || c.time != null) }; var timing by remember { mutableStateOf(false) }
    SheetBar(c.place.name)
    Box(Modifier.weight(1f)) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 100.dp)) {
            MonthGrid(at.toLocalDate(), LocalDate.now()) { at = LocalDateTime.of(it, at.toLocalTime()) }
            Hairline()
            ToggleRow(L("Set a time"), timed, Modifier.heightIn(min = 56.dp)) { timed = it }
            AnimatedVisibility(timed, enter = fadeIn(Weight.fade()) + expandVertically(Weight.fade()), exit = fadeOut(Weight.fade()) + shrinkVertically(Weight.fade())) { Column {
                Hairline()
                Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(L("Time"), Modifier.weight(1f), style = Typo.body, color = Ember.ink)
                    Box(Modifier.pressable(feel = Feel.Light) { timing = true }.background(Theme.fill, Capsule).padding(horizontal = 12.dp, vertical = 7.dp)) { Text(DayText.time(at.atZone(zone).toInstant()), style = Typo.body, color = if (timing) Ember.ember else Ember.ink) }
                }
            } }
        }
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
            EmberButton(ChatDay.words(ChatDay.key(at.toLocalDate()), if (timed) ChatDay.time(at.toLocalTime()) else null, kind)) { close(); done(c, at, timed) }
        }
    }
    if (timing) TimeWheel(at.toLocalTime(), { timing = false }) { at = LocalDateTime.of(at.toLocalDate(), it) }
}

/** `DatePicker(.graphical)`: the month, on the page. */
@Composable
fun MonthGrid(day: LocalDate, from: LocalDate?, pick: (LocalDate) -> Unit) {
    var month by remember { mutableStateOf(YearMonth.from(day)) }; val first = WeekFields.of(java.util.Locale.getDefault()).firstDayOfWeek; val today = LocalDate.now(); val lower = from != null && month <= YearMonth.from(from)
    Column(Modifier.fillMaxWidth().padding(vertical = 8.dp), Arrangement.spacedBy(2.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(DayText.text(month.atDay(1), "LLLLyyyy").replaceFirstChar { it.uppercase(DayText.locale) }, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
            for ((icon, step) in listOf("chevron.left" to -1L, "chevron.right" to 1L)) { val name = DayText.text(month.plusMonths(step).atDay(1), "LLLLyyyy"); val on = step > 0 || !lower
                Box(Modifier.pressable(on, Feel.Light) { month = month.plusMonths(step) }.size(44.dp).alpha(if (on) 1f else 0.3f).semantics { contentDescription = name }, Alignment.Center) { Icon(sf(icon), null, Modifier.size(24.dp), tint = Ember.ember) } }
        }
        Row { repeat(7) { i -> Text(first.plus(i.toLong()).getDisplayName(java.time.format.TextStyle.SHORT_STANDALONE, DayText.locale).uppercase(DayText.locale), Modifier.weight(1f).clearAndSetSemantics { }, style = scaled(13f, FontWeight.SemiBold, 1.2f).copy(textAlign = TextAlign.Center), color = Ember.ink3, maxLines = 1) } }
        val lead = (month.atDay(1).dayOfWeek.value - first.value + 7) % 7
        val cells = List<Int?>(lead) { null } + (1..month.lengthOfMonth())
        repeat(6) { w -> Row(Modifier.fillMaxWidth().height(44.dp)) { repeat(7) { i ->
            val d = cells.getOrNull(w * 7 + i)?.let { month.atDay(it) }
            Box(Modifier.weight(1f), Alignment.Center) { if (d != null) {
                val ok = from == null || d >= from; val on = d == day
                Box(Modifier.pressable(ok, Feel.Selection) { pick(d) }.size(44.dp).alpha(if (ok) 1f else 0.35f).background(if (on) Ember.ember.copy(alpha = if (d == today) 1f else 0.18f) else Color.Transparent, CircleShape).semantics { contentDescription = DayText.text(d, "EEEEdMMMM"); selected = on }, Alignment.Center) {
                    Text("${d.dayOfMonth}", style = scaled(20f, if (on) FontWeight.SemiBold else FontWeight.Normal, 1.2f), color = if (on && d == today) Color.White else if (on || d == today) Ember.ember else Ember.ink)
                }
            } }
        } } }
    }
}

/** The time wheels: hours, minutes, and am or pm when the phone counts to twelve. */
@Composable
fun TimeWheel(at: LocalTime, close: () -> Unit, pick: (LocalTime) -> Unit) = androidx.compose.ui.window.Dialog(onDismissRequest = close) {
    val full = android.text.format.DateFormat.is24HourFormat(LocalContext.current); var t by remember { mutableStateOf(at) }
    fun set(x: LocalTime) { t = x; pick(x) }
    Row(Modifier.iosShadow(Color.Black.copy(alpha = 0.25f), 30.dp, 12.dp, shape = corner(26f)).background(Ember.solidGlass, corner(26f)).padding(horizontal = 24.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) {
        if (full) Wheel((0..23).map { "%02d".format(it) }, t.hour) { set(t.withHour(it)) }
        else Wheel((1..12).map { "$it" }, (t.hour + 11) % 12) { set(t.withHour((it + 1) % 12 + if (t.hour >= 12) 12 else 0)) }
        Wheel((0..59).map { "%02d".format(it) }, t.minute) { set(t.withMinute(it)) }
        if (!full) { val s = java.text.DateFormatSymbols.getInstance(DayText.locale).amPmStrings; Wheel(s.toList(), if (t.hour >= 12) 1 else 0) { set(t.withHour(t.hour % 12 + it * 12)) } }
    }
}
@Composable
private fun Wheel(all: List<String>, start: Int, pick: (Int) -> Unit) {
    val state = rememberLazyListState(start); val feel = rememberFeel(); val now by rememberUpdatedState(pick); val h = 36.dp; val at by remember { derivedStateOf { state.firstVisibleItemIndex + if (state.firstVisibleItemScrollOffset > 0 && state.layoutInfo.visibleItemsInfo.firstOrNull()?.let { state.firstVisibleItemScrollOffset > it.size / 2 } == true) 1 else 0 } }
    LaunchedEffect(Unit) { var was = start; snapshotFlow { at }.collect { if (it != was) { was = it; feel(Feel.Selection); now(it.coerceIn(all.indices)) } } }
    Box(Modifier.width(64.dp).height(h * 5), Alignment.Center) {
        Box(Modifier.fillMaxWidth().height(h).background(Ember.wash, corner(10f)))
        LazyColumn(Modifier.fillMaxSize(), state, PaddingValues(vertical = h * 2), flingBehavior = rememberSnapFlingBehavior(state)) {
            items(all.size) { i -> val off = kotlin.math.abs(i - at); Box(Modifier.fillMaxWidth().height(h).alpha(if (off == 0) 1f else if (off == 1) 0.45f else 0.2f), Alignment.Center) { Text(all[i], style = Typo.body.copy(fontSize = fixedSp(22f)), color = Ember.ink, maxLines = 1) } }
        }
    }
}

// MARK: - The bill, in the chat with whoever you split it with (ChatBills.swift)

/** Nothing of its own: the sums are the tab's and the bill is the shared visit's. So a bill ticked off here is ticked off everywhere, and the other way round. */
object ChatBills {
    private val twoDays = Duration.ofDays(2)
    /** The ones that belong in the chat on their own: not under a place you picked a day for here, and from since the chat began or just before it. Older ones still open are in the line above it. */
    fun loose(friendId: String, cards: Collection<ChatCard>, since: Instant?): List<TabPerson.Bill> {
        val shown = cards.mapNotNull { ChatPlans.visit(it)?.outingId }.toSet()
        return (TabStore.person("u:$friendId")?.bills ?: emptyList()).filter { b -> b.outingId !in shown && b.amount != 0.0 && since != null && b.visitDate >= since - twoDays }.sortedBy { it.visitDate }
    }
    /** A crew: dinners several of you were at, with a bill on them, since its chat began. Not the ones under a plan made here. */
    fun crew(c: CrewChat?, cards: Collection<ChatCard>, since: Instant?): List<Outing> {
        if (c == null || since == null) return emptyList()
        val shown = cards.mapNotNull { ChatPlans.visit(it)?.outingId }.toSet(); val ids = c.others.map { it.id }.toSet()
        return OutingStore.byId.values.filter { o -> o.bill != null && !o.invited && o.id !in shown && o.visitDate >= since - twoDays && o.people.count { it.id in ids } > 1 }.sortedBy { it.visitDate }
    }
}

/** Everything open between the two of you, above the chat. Tapping it opens your tab with them. */
@Composable
fun ChatTabLine(friend: Friend) {
    val key = "u:" + friend.id; val p = TabStore.person(key); val t = p?.totals?.firstOrNull(); val first = FirstName.of(friend.name)
    var showing by remember { mutableStateOf(false) }
    if (p != null && t != null) Column(Modifier.background(Theme.ground)) {
        Row(Modifier.fillMaxWidth().rowPress { showing = true }.heightIn(min = 44.dp).padding(horizontal = Theme.margin.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Text(if (p.totals.size > 1) L("Your tab with %@", first) else if (t.amount > 0) L("%@ owes you %@", first, t.words) else L("You owe %@ %@", first, t.words), Modifier.weight(1f), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            EmberChevron()
        }
        Hairline()
    }
    Sheet(showing, { showing = false }) { SheetPages { com.adityavaidya.chili.app.money.TabPersonView(key) { SheetBar(TabStore.person(key)?.first ?: first, close = { showing = false }) } } }
}

/** One bill between the two of you: whose turn it is to pay, and the one thing left to do about it. */
@Composable
fun ChatBillState(bill: TabPerson.Bill, friend: Friend) {
    val c = LocalContext.current; val first = FirstName.of(friend.name); var busy by remember { mutableStateOf(false) }
    fun tick(who: String, on: Boolean, sure: Boolean) {
        busy = true
        Store.scope.launch { TabStore.paid(who, on, bill.outingId, sure); busy = false; val p = TabStore.problem; if (p == null) { if (on) Haptics.verdictSaved(c) } else { Store.fail(p); TabStore.problem = null } }
    }
    val words = if (bill.settled) (if (bill.youPaid) L("%@ paid you back", first) else L("You paid %@ back", first)) else if (bill.youPaid) (if (bill.claimed) L("%@ says it's paid.", first) else L("%@ owes you", first)) else if (bill.claimed) L("You've said you've paid") else L("You owe %@", first)
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
            Text(words, Modifier.weight(1f).alignByBaseline(), style = Typo.body, color = Ember.ink); Text(bill.plain, Modifier.alignByBaseline(), style = TypoStep.Section.style, color = if (bill.settled) Ember.ink2 else Ember.ink, maxLines = 1)
        }
        if (!bill.settled) {
            if (bill.youPaid) { val done = { tick("u:" + friend.id, true, true) }; if (bill.claimed) CreamButton(L("It arrived"), Modifier.fillMaxWidth(), enabled = !busy) { done() } else QuietButton(L("%@ has paid", first), enabled = !busy) { done() } }
            else if (bill.claimed) QuietButton(L("I haven't paid yet"), enabled = !busy) { tick(TabKey.me, false, false) }
            else CreamButton(L("I've paid %@", first), Modifier.fillMaxWidth(), enabled = !busy) { tick(TabKey.me, true, false) }
        }
    }
}

@Composable
private fun BillPlate(title: String, line: String, content: @Composable () -> Unit) = Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) { Text(title, style = TypoStep.Section.style, color = Ember.ink); Text(line, style = Typo.subheadline, color = Ember.ink2) }
    content()
}
/** A bill from a visit that wasn't planned here. */
@Composable fun ChatBillCard(bill: TabPerson.Bill, friend: Friend) = BillPlate(bill.place, L("The bill, %@", DayText.dayMonth(bill.visitDate))) { ChatBillState(bill, friend) }
/** A dinner the crew was at: the bill as its visit has it, everyone's share and who has paid. */
@Composable fun CrewBillCard(outing: Outing) { if (outing.bill != null) BillPlate(outing.place.name, DayText.dayWords(outing.visitDate)) { com.adityavaidya.chili.app.outings.OutingBillCard(outing) } }

/** Opens your visit to put the bill on it, then looks again: the visit saves on its own, and the sums follow it. */
private fun addBill(v: Visit, id: String) {
    com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(v.place, editing = v, splitting = true))
    Store.scope.launch { delay(2500); while (com.adityavaidya.chili.kit.SomethingOpen.now) delay(500); for (n in 0 until 3) { delay(2000); OutingStore.get(id); TabStore.load(); if (OutingStore.byId[id]?.bill != null) return@launch } }
}

/** Under everyone's verdict on a place the crew went to: its bill, or a way to put one on it. */
@Composable
private fun CrewPlaceBill(card: ChatCard) {
    val v = ChatPlans.visit(card) ?: return; val id = v.outingId ?: return; val o = OutingStore.byId[id] ?: return
    if (o.bill != null) { Hairline(); com.adityavaidya.chili.app.outings.OutingBillCard(o) } else QuietButton(L("Add the bill")) { addBill(v, id) }
}

/** Under both verdicts on a place you went to together: put the bill on it, say who paid, then who still owes. */
@Composable
private fun ChatPlaceBill(card: ChatCard, friend: Friend) {
    val v = ChatPlans.visit(card) ?: return; val id = v.outingId ?: return; val o = OutingStore.byId[id] ?: return; val bill = o.bill
    val b = TabStore.person("u:" + friend.id)?.bills?.firstOrNull { it.outingId == id && it.amount != 0.0 }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        if (b != null) { Hairline(); ChatBillState(b, friend) }
        else if (bill != null) {
            // Two of you, so there are two answers. More people: the visit has everyone.
            if (o.paidBy == null) {
                Hairline(); Text(L("Who paid the %@?", Money.exact(bill.currency, bill.total, card.place.country)), style = Typo.body, color = Ember.ink)
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    QuietButton(L("I did"), Modifier.weight(1f)) { Store.scope.launch { TabStore.payer(TabKey.me, id) } }
                    QuietButton(L("%@ did", FirstName.of(friend.name)), Modifier.weight(1f)) { Store.scope.launch { TabStore.payer("u:" + friend.id, id) } }
                }
            }
        } else QuietButton(L("Add the bill")) { addBill(v, id) }
    }
}
