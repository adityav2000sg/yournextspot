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
import androidx.compose.ui.layout.layout
import androidx.compose.ui.graphics.graphicsLayer
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

// Friends as one list, ranked (FriendsRanking in Leaderboard.swift), and what you both want to try (Social.swift).

private class RankRow(val friend: Friend, val me: Boolean, val rank: Int?, val count: Int?, val line: String, val chat: Boolean = false, val new: Boolean = false)

/**
 * You and everyone you know, ranked, each of you once, with what you did last. Which period is on the line of tabs, and
 * what's counted is in one menu beside it. Someone who isn't on the board comes after it, with no number.
 */
@Composable
fun FriendsRanking(ask: FriendQuestions, modifier: Modifier = Modifier, actions: (Friend) -> List<MenuItem>) {
    val pages = LocalPages.current; val c = LocalContext.current; val prefs = remember { c.getSharedPreferences("chili.defaults", 0) }
    var period by remember { mutableStateOf(BoardPeriod.of(prefs.getString("leaderboard.period", null))) }
    var metric by remember { mutableStateOf(BoardMetric.of(prefs.getString("leaderboard.metric", null))) }
    val most = 10
    // While another period loads, the last one stays up, faded, so the switch doesn't vanish under your thumb.
    val board = Leaderboards.boards[period] ?: Leaderboards.boards.values.firstOrNull(); val loading = board != null && Leaderboards.boards[period] == null
    LaunchedEffect(period, Store.friends.map { it.id }.sorted()) { Leaderboards.load(period) }

    val known = FriendRowData.all(); val lines = known.associate { it.friend.id to it.line }; val nothing = L("Nothing logged yet")
    val last = Store.visits.maxByOrNull { it.visitDate }
    val myLine = last?.let { L("%@, %@", it.place.name, Ago.words(it.visitDate)) } ?: nothing
    val friends = Store.friends.map { it.id }.toSet()
    // Somebody who stopped being your friend goes at once, not when the board is next fetched.
    val out = (board?.sorted(metric) ?: emptyList()).filter { it.me || !Store.friendsLoaded || it.friend.id in friends }.map { p ->
        RankRow(p.friend, p.me, p.place(metric), p.count(metric), if (p.me) myLine else (lines[p.friend.id] ?: "").let { if (it == nothing && p.count(metric) > 0) "" else it })
    }.toMutableList()
    val there = out.map { it.friend.id }.toSet()
    if (out.none { it.me }) out.add(0, RankRow(Friend(Session.user?.id ?: "me", Session.user?.displayName ?: L("You"), Session.user?.avatarVersion), true, null, null, myLine))
    // The board only has people who show on it. Friends who don't are still your friends.
    known.filter { it.friend.id !in there }.forEach { r -> out += RankRow(r.friend, false, null, if (period == BoardPeriod.All && metric == BoardMetric.NewSpots && r.summary.sharing) r.summary.spots else null, r.line) }
    val went = known.associate { it.friend.id to it.last?.visitDate }
    val all = out.map { r -> if (r.me) r else Chats.line(r.friend.id, went[r.friend.id])?.let { RankRow(r.friend, false, r.rank, r.count, it.words, true, it.new) } ?: r }

    val still = LocalReduceMotion.current
    val faded by androidx.compose.animation.core.animateFloatAsState(if (loading) 0.45f else 1f, if (still) androidx.compose.animation.core.snap() else Weight.fade(), label = "board")
    Column(modifier.fillMaxWidth()) {
        LineTabs(BoardPeriod.entries.map { it to it.short }, period, { period = it; prefs.edit().putString("leaderboard.period", it.raw).apply() }) {
            TapMenu(BoardMetric.entries.map { m -> MenuItem(m.label, null, checked = m == metric) { metric = m; prefs.edit().putString("leaderboard.metric", m.raw).apply() } }, L("Count")) {
                Row(Modifier.heightIn(min = 44.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(metric.label, style = Typo.headline, color = Ember.link, maxLines = 1); Icon(sf("chevron.down"), null, Modifier.size(17.dp), tint = Ember.link) }
            }
        }
        Column(Modifier.graphicsLayer { alpha = faded }) {
            // Somebody waiting for an answer is never hidden behind See all.
            (all.take(most) + all.drop(most).filter { it.new }).forEach { r -> key(if (r.me) "me" else r.friend.id) { Lined(below = true) {
                val name = if (r.me) L("You") else r.friend.name
                val said = listOfNotNull(r.rank?.let { L("Number %lld", it) } ?: if (board == null) null else L("Not on the board yet"), name, r.count?.let(metric::count), if (r.new) L("New message") else null, r.line.ifEmpty { null }).joinToString(", ")
                val row: @Composable () -> Unit = {
                    FriendRankRow(r.rank, r.count, name, r.line, r.me || r.rank == 1, if (r.new) maxOf(1, Chats.unread(r.friend.id)) else 0, Modifier.clearAndSetSemantics { contentDescription = said }) { if (r.me) MyFace(48.dp) else Avatar(r.friend, 48.dp) }
                }
                if (r.me) Box(Modifier.rowPress { AppRouter.tab = "passport" }) { row() }
                else HoldMenu(actions(r.friend)) { Box(Modifier.rowPress { pages.push(if (r.chat) Route.Chat(r.friend) else Route.Person(r.friend)) }) { row() } }
            } } }
        }
        if (all.size > most) { Box(Modifier.rowPress { pages.push(AllFriendsPage) }) { PlainRowLabel(L("See all %lld friends", Store.friends.size)) }; Hairline() }
        if (board == null && period in Leaderboards.failed) LoadFailedRow(Modifier.padding(top = 12.dp), L("Couldn't load the leaderboard.")) { Leaderboards.load(period, force = true) }
        // Settings answers first, so this goes the moment you flip the switch.
        if (board != null && !(Session.user?.leaderboards ?: board.youShow)) Text(L("Friends don't see you on this. Turn it on in Settings, Privacy."), Modifier.padding(top = 12.dp), style = Typo.footnote, color = Ember.ink2)
    }
    FriendQuestionDialogs(ask)
}

/** Rank, face, name with what they did last, and the count. The ranks share a left edge and the counts a right one. */
@Composable
fun FriendRankRow(rank: Int?, count: Int?, name: String, line: String, top: Boolean, unread: Int = 0, modifier: Modifier = Modifier, face: @Composable () -> Unit) {
    val new = unread > 0; val room = 27.dp * LocalDensity.current.fontScale
    Row(modifier.fillMaxWidth().padding(vertical = 12.dp).heightIn(min = 52.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(rank?.toString() ?: "", Modifier.widthIn(min = room), style = TypoStep.Group.style, color = if (top) Ember.ink else Ember.ink2, maxLines = 1)
        face()
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.headline, color = Ember.ink)
            if (line.isNotEmpty()) Text(line, style = Typo.subheadline.copy(fontWeight = if (new) FontWeight.Medium else FontWeight.Normal), color = if (new) Ember.ink else Ember.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
        if (new) Box(Modifier.defaultMinSize(24.dp, 24.dp).background(Ember.yes, Capsule).padding(horizontal = 8.dp), Alignment.Center) { Text(if (unread > 99) "99+" else "$unread", style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper, maxLines = 1) }
        else if (count != null) Text("$count", style = TypoStep.Section.style, color = Ember.ink, maxLines = 1)
    }
}

/** Only spots a friend wants too: a match with nobody else on it isn't "both". */
@Composable
fun BothWantSection(modifier: Modifier = Modifier) {
    val shared = Social.bothWant.filter { it.friends.isNotEmpty() }.take(3)
    if (shared.isNotEmpty()) Column(modifier, Arrangement.spacedBy(24.dp)) { shared.forEach { m -> key(m.id) { BothWantBand(m) } } }
}

/** "You and Priya both want to try": a full-bleed photo band, the spot in big type, and Make a plan. */
@Composable
fun BothWantBand(m: Social.Want) {
    val pages = LocalPages.current; val c = LocalContext.current; val n = m.friends.map { it.first }; val place = remember(m) { m.place.place }
    val who = when (n.size) { 0 -> L("You"); 1 -> L("You and %@", n[0]); 2 -> L("You, %@ and %@", n[0], n[1]); else -> L("You, %@ and %lld others", n[0], n.size - 1) }
    Box(Modifier.fillMaxWidth().height(320.dp).clipToBounds()) {
        PlaceThumb(place, Modifier.fillMaxSize().rowPress { pages.push(Route.Place(place)) }.semantics { contentDescription = place.name }, side = 390.dp, cornerRadius = 0f, hero = true, words = 0.45f)
        Column(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(bottom = 20.dp), Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                FaceStack(m.friends.map { it.friend })
                Text(if (m.friends.size > 1) L("%@ all want to try", who) else L("%@ both want to try", who), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.paper, maxLines = 2)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Bottom) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { FullName(place.name, step = TypoStep.Large, color = Ember.paper); Text(place.kindLine, style = Typo.secondary, color = place.experience.lightText) }
                CreamButton(L("Make a plan")) { Leave.share(c, Social.planMessage(m)) }
            }
        }
    }
}

/** The ready-made list for a city: friends' favourites, most-loved first, with who loved it. */
@Composable
fun TripListSheet(trip: Social.Trip?, onDismiss: () -> Unit) = SheetFor(trip, onDismiss) { t ->
    SheetPages {
        val pages = LocalPages.current
        Column(Modifier.fillMaxSize()) {
            SheetBar("", onDismiss)
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(16.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L("Your friends' %@", t.city), style = TypoStep.Title.style, color = Ember.ink)
                    Text(if (t.friends == 1) L("%lld spots a friend would go back to. Already sorted, best first.", t.places.size) else L("%lld spots %@ would go back to. Already sorted, best first.", t.places.size, L("%lld friends", t.friends)), style = Typo.secondary, color = Ember.ink2)
                }
                EmberButton(L("Save them all as a list"), icon = "bookmark.fill", height = 50.dp) { Social.saveTrip(t); onDismiss() }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { t.places.forEach { p ->
                    val place = remember(p) { p.place.place }; val n = p.friends.map { it.first }; val word = Rating.entries.firstOrNull { it.raw == p.best }?.word ?: ""
                    Row(Modifier.fillMaxWidth().pressable { pages.push(Route.Place(place)) }.emberSurface(corner(Corner.tile)).padding(12.dp), Arrangement.spacedBy(12.dp)) {
                        PlaceThumb(place, Modifier.size(64.dp), side = 64.dp)
                        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                            Row { Text(place.name, Modifier.weight(1f).alignByBaseline(), style = Typo.headline, color = Ember.ink, maxLines = 4); if (Store.visited(place)) Text(L("Been"), Modifier.alignByBaseline(), style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) }
                            Text(place.subtitle, style = Typo.secondary, color = Ember.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                FaceStack(p.friends.map { it.friend }, 20.dp)
                                Text(when (n.size) { 0 -> word; 1 -> "${n[0]}: $word"; 2 -> L("%@ and %@", n[0], n[1]); else -> L("%@ and %lld more", n[0], n.size - 1) }, style = Typo.caption.copy(fontWeight = FontWeight.Medium), color = Theme.primaryText, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            p.note?.let { Text("“$it”", style = Typo.caption, color = Ember.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis) }
                        }
                    }
                } }
            }
        }
    }
}

/** The friends whose name you might be typing, in one row that scrolls sideways. A tap finishes the name for you. No room at all when nobody fits. */
@Composable
fun FriendBubbles(text: String, onText: (String) -> Unit, modifier: Modifier = Modifier, beenOutWith: Boolean = false, onPick: (Friend) -> Unit = {}) {
    val friends = FriendTyping.fitting(text, beenOutWith)
    if (friends.isEmpty()) return
    // Back to the first person each time the letters change.
    key(friends.map { it.id }) {
        LazyRow(modifier, contentPadding = PaddingValues(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(friends, key = { it.id }) { f ->
                Row(Modifier.pressable(feel = Feel.Selection) { onText(FriendTyping.finish(text, f.id, FriendTyping.names(beenOutWith))); onPick(f) }.heightIn(min = 48.dp).quiet(Capsule).padding(start = 8.dp, end = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Avatar(f, 32.dp)
                    Column {
                        Text(f.name, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink, maxLines = 1)
                        // Two with the same name are told apart.
                        val u = f.username
                        if (u != null && friends.any { it.id != f.id && FriendTyping.fold(it.name) == FriendTyping.fold(f.name) }) Text("@$u", style = Typo.footnote, color = Ember.ink2, maxLines = 1)
                    }
                }
            }
        }
    }
}

/** A face you can pick: a ring and a tick once it's in, a little quieter until then (FriendBlend.swift). */
@Composable
fun FriendPickFace(friend: Friend, on: Boolean, size: Dp = 58.dp, action: () -> Unit) {
    Column(Modifier.pressable(role = Role.Checkbox, action = action).widthIn(min = size + 12.dp).semantics { contentDescription = friend.name; selected = on }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        Box(Modifier.padding(4.dp)) {
            val ring = Ember.ember
            Avatar(friend, size, Modifier.alpha(if (on) 1f else 0.75f).then(if (on) Modifier.drawBehind { drawCircle(ring, this.size.width / 2 + 2.5.dp.toPx(), style = Stroke(3.dp.toPx())) } else Modifier))
            if (on) Box(Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp).size(24.dp).background(Theme.ground, CircleShape).padding(2.dp).background(Ember.ember, CircleShape), Alignment.Center) { Icon(sf("checkmark"), null, Modifier.size(14.dp), tint = Color.White) }
        }
        Text(FirstName.of(friend.name), style = Typo.footnote.copy(fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) Ember.ink else Ember.ink2, maxLines = 1)
    }
}
