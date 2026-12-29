package com.adityavaidya.chili.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tag
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.FeedItem
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.Person
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.parseDay
import com.adityavaidya.chili.data.parseInstant
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

private val FM = 20.dp

fun whenText(iso: String): String {
    val t = parseInstant(iso)
    val d = Duration.between(t, Instant.now())
    return when {
        d.toMinutes() < 60 -> "${d.toMinutes().coerceAtLeast(1)}m ago"
        d.toHours() < 24 -> "${d.toHours()}h ago"
        d.toDays() < 7 -> t.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE"))
        else -> t.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM"))
    }
}

/** "today", "yesterday", "3 days ago", "2 weeks ago", then the date. */
private fun ago(d: LocalDate): String {
    val days = ChronoUnit.DAYS.between(d, LocalDate.now())
    return when {
        days < 1 -> "today"
        days == 1L -> "yesterday"
        days < 7 -> "$days days ago"
        days < 14 -> "a week ago"
        days < 31 -> "${days / 7} weeks ago"
        else -> d.format(DateTimeFormatter.ofPattern(if (d.year == LocalDate.now().year) "d MMM" else "d MMM yyyy", Locale.getDefault()))
    }
}

private fun first(name: String) = name.split(" ").firstOrNull()?.ifEmpty { null } ?: name

/**
 * Friends, as on the iPhone (Ember): the title with search and an ember plus; requests on glass; friends' latest
 * spots as big photo cards; Your friends as rows; the league podium; the week's feed; your code as a poster; and
 * the Showdown band to close.
 */
@Composable
fun FriendsScreen(nav: Nav, invite: String?, inviteHandled: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val me by store.me.collectAsState()
    val signedIn = store.signedIn.collectAsState().value || store.demo
    val friendsR by store.friends.collectAsState()
    val feed by store.feed.collectAsState()
    val visits by store.visits.collectAsState()
    var entering by remember { mutableStateOf(false) }
    var contacts by remember { mutableStateOf(false) }
    var showdownCode by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }
    var confirm by remember { mutableStateOf<Pair<String, Person>?>(null) }
    var reportingFriend by remember { mutableStateOf<Person?>(null) }
    var leagueMonth by remember { mutableStateOf(false) }
    var open by remember { mutableStateOf(setOf<String>()) }

    LaunchedEffect(signedIn) { if (signedIn) runCatching { store.refreshSocial() } }
    LaunchedEffect(invite, signedIn) {
        if (invite != null && signedIn) {
            message = try {
                val r = store.addByCode(invite)
                if (r.status == "friends") "You and ${r.friend.name} are friends now." else "Asked ${r.friend.name}. You'll see their spots once they say yes."
            } catch (e: ApiException) { e.message }
            inviteHandled()
        }
    }
    val friends = friendsR.friends

    Column(Modifier.fillMaxSize().background(E.char).verticalScroll(rememberScrollState())) {
        Row(Modifier.statusBarsPadding().padding(horizontal = FM).padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text("Friends", style = display(34f, -1f), color = E.ink, modifier = Modifier.weight(1f))
            IconCircle(Icons.Filled.Search, "Search and add", size = 44.dp) { nav.push(Route.Search) }
            IconCircle(Icons.Filled.Add, "Add people", size = 44.dp, ember = true) { if (signedIn) entering = true else nav.push(Route.Settings) }
        }

        if (!signedIn) {
            FriendsEmpty("Eating's better with friends", "Sign in to swap spots with friends. Your visits stay private until you add someone.", "Sign in", Modifier.padding(horizontal = FM).padding(top = 28.dp)) { nav.push(Route.Settings) }
        } else {
            if (friendsR.incoming.isNotEmpty() || friendsR.outgoing.isNotEmpty()) Column(Modifier.padding(horizontal = FM).padding(top = 20.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                friendsR.incoming.forEach { f ->
                    Row(Modifier.fillMaxWidth().glass(RoundedCornerShape(26.dp)).padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Avatar(f.name, f.id, 44.dp)
                        Column(Modifier.weight(1f)) {
                            Text(f.name, style = Typo.sys(17f, FontWeight.SemiBold), color = E.ink, maxLines = 1)
                            Text("Wants to be friends", style = Typo.sys(13.5f), color = E.ink2, maxLines = 1)
                        }
                        EmberButton("Accept", height = 36.dp) { scope.launch { runCatching { store.accept(f) } } }
                        IconCircle(Icons.Filled.Close, "Not now", size = 36.dp) { scope.launch { runCatching { store.removeFriend(f) } } }
                    }
                }
                friendsR.outgoing.forEach { f ->
                    Row(Modifier.padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Avatar(f.name, f.id, 28.dp)
                        Text("Waiting for ${first(f.name)}", style = Typo.sys(13.5f), color = E.ink2, maxLines = 1, modifier = Modifier.weight(1f))
                        TextLink("Cancel", chevron = false) { scope.launch { runCatching { store.removeFriend(f) } } }
                    }
                }
            }
            if (friends.isEmpty()) {
                FriendsEmpty("No friends yet. Fixable.", "Send your invite link. When they open it and say yes, their spots show up here.", "Send your invite", Modifier.padding(horizontal = FM).padding(top = 28.dp)) {
                    shareInvite(context, me?.inviteUrl, me?.inviteCode)
                }
            } else {
                // Friends' latest spots: a big photo card each.
                val latest = feed.groupBy { it.friend.id }.mapValues { (_, vs) -> vs.maxBy { it.createdAt } }
                val order = friends.sortedByDescending { latest[it.id]?.createdAt ?: "" }
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = FM).padding(top = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    order.forEach { f ->
                        val v = latest[f.id]
                        FriendMenu(f, onPassport = { nav.push(Route.Friend(f.id, f.name)) }, onAction = { confirm = it }, onReport = { reportingFriend = f }) { showMenu ->
                            FriendSpotCard(f, v, Modifier.combinedPress({ if (v != null) nav.push(Route.Place(v.place, v.visitId)) else nav.push(Route.Friend(f.id, f.name)) }, showMenu))
                        }
                    }
                }
                // Your friends: one row each.
                Column(Modifier.padding(horizontal = FM).padding(top = 40.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    EmberTitle("Your friends", count = if (friends.size > 1) "${friends.size}" else null)
                    val lastBy = feed.groupBy { it.friend.id }.mapValues { (_, vs) -> vs.maxBy { it.visitDate } }
                    val rows = friends.sortedWith(compareByDescending<Person> { lastBy[it.id]?.visitDate ?: "" }.thenBy { it.name.lowercase() })
                    EmberRowGroup(rows.map { f -> @Composable {
                        val last = lastBy[f.id]
                        FriendMenu(f, onPassport = { nav.push(Route.Friend(f.id, f.name)) }, onAction = { confirm = it }, onReport = { reportingFriend = f }) { showMenu ->
                            Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).combinedPress({ nav.push(Route.Friend(f.id, f.name)) }, showMenu).padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                Avatar(f.name, f.id, 38.dp)
                                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                    Text(f.name, style = Typo.sys(17f, FontWeight.SemiBold), color = E.ink, maxLines = 1)
                                    Text(last?.let { "${it.place.name} · ${ago(parseDay(it.visitDate))}" } ?: "Nothing logged yet", style = Typo.subheadline, color = E.ink2, maxLines = 1)
                                }
                                f.spots?.let { n -> Text("$n ${if (n == 1) "spot" else "spots"}", style = Typo.subheadline, color = E.ink2) }
                                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
                            }
                        }
                    } })
                }
                // The league: a podium for the top three, plain rows after.
                League(friends, visits.map { Outlet.key(it.place) }.toSet().size, visits.filter { it.date.year == LocalDate.now().year && it.date.month == LocalDate.now().month }.map { Outlet.key(it.place) }.toSet().size, leagueMonth, { leagueMonth = it }, nav, Modifier.padding(horizontal = FM).padding(top = 44.dp))
                // The feed: one line per friend, opened on tap.
                FeedSummary(feed, open, { id -> open = if (id in open) open - id else open + id }, nav, Modifier.padding(horizontal = FM).padding(top = 28.dp))
            }
            FriendCodeCard(me?.inviteCode, onShare = { shareInvite(context, me?.inviteUrl, me?.inviteCode) }, onEnterCode = { entering = true }, onContacts = { contacts = true }, modifier = Modifier.padding(horizontal = FM).padding(top = 52.dp))
            ShowdownEntryCard(onStart = { nav.push(Route.Showdown()) }, onCode = { showdownCode = true }, closing = true, modifier = Modifier.padding(top = 52.dp))
        }
        if (!signedIn) Spacer(Modifier.height(TabBarClearance))
    }

    if (contacts) ContactsSheet { contacts = false }
    if (entering) CodeDialog(
        "Add a friend by code", "Their code is their name and a number, like MAYA4821, on their profile in Chili. They get a request and say yes. They don't need yours.", "MAYA4821", "Send request",
        onDismiss = { entering = false },
    ) { c ->
        entering = false
        scope.launch {
            message = try {
                val r = store.addByCode(c)
                if (r.status == "friends") "You and ${r.friend.name} are friends now." else "Asked ${r.friend.name}. You'll see their spots once they say yes."
            } catch (e: ApiException) { e.message }
        }
    }
    if (showdownCode) CodeDialog("Join a Showdown", "Type the code from whoever started it.", "Game code", "Join", onDismiss = { showdownCode = false }) { c -> showdownCode = false; nav.push(Route.Showdown(c)) }
    message?.let { m -> AlertDialog({ message = null }, confirmButton = { TextButton({ message = null }) { Text("OK") } }, text = { Text(m) }, containerColor = E.char) }
    confirm?.let { (what, f) ->
        val block = what == "block"
        AlertDialog(
            { confirm = null },
            title = { Text(if (block) "Block ${f.name}? You'll stop being friends and won't see each other's visits." else "Remove ${f.name} as a friend? You'll stop seeing each other's spots.") },
            confirmButton = { TextButton({ confirm = null; scope.launch { runCatching { if (block) store.block(f.id) else store.removeFriend(f) } } }) { Text(if (block) "Block" else "Remove", color = Ember.ember) } },
            dismissButton = { TextButton({ confirm = null }) { Text("Cancel") } },
            containerColor = E.char,
        )
    }
    reportingFriend?.let { f ->
        AlertDialog(
            { reportingFriend = null },
            title = { Text("What's wrong with ${first(f.name)}'s account?") },
            text = {
                Column {
                    listOf("Inappropriate" to "inappropriate", "Spam" to "spam", "Harassment" to "harassment", "Misleading" to "misleading", "Something else" to "other").forEach { (label, reason) ->
                        Text(label, style = Typo.body, color = E.ink, modifier = Modifier.fillMaxWidth().rowPress { reportingFriend = null; scope.launch { runCatching { store.report(f.id, null, reason, null) }; message = "Thanks. We'll look into it." } }.padding(vertical = 12.dp))
                    }
                }
            },
            confirmButton = { TextButton({ reportingFriend = null }) { Text("Cancel") } },
            containerColor = E.char,
        )
    }
}

/** A tap opens, a long press shows the menu (the iPhone's hold). */
@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun Modifier.combinedPress(onClick: () -> Unit, onLong: () -> Unit): Modifier = this.combinedClickable(onClick = onClick, onLongClick = onLong)

/** Held on a friend's card or row: their Passport, then remove, report and block. */
@Composable
private fun FriendMenu(f: Person, onPassport: () -> Unit, onAction: (Pair<String, Person>) -> Unit, onReport: () -> Unit, content: @Composable (() -> Unit) -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box {
        content { menu = true }
        DropdownMenu(menu, { menu = false }) {
            DropdownMenuItem({ Text("See ${first(f.name)}'s Passport") }, { menu = false; onPassport() })
            DropdownMenuItem({ Text("Remove friend") }, { menu = false; onAction("remove" to f) })
            DropdownMenuItem({ Text("Report") }, { menu = false; onReport() })
            DropdownMenuItem({ Text("Block", color = Ember.ember) }, { menu = false; onAction("block" to f) })
        }
    }
}

/** A friend's latest spot as a big photo card: face and name on top, the spot and their verdict on the fade. */
@Composable
private fun FriendSpotCard(f: Person, v: FeedItem?, modifier: Modifier) {
    val shape = RoundedCornerShape(28.dp)
    Box(modifier.size(152.dp, 200.dp).clip(shape).border(1.dp, Color.White.copy(alpha = 0.08f), shape)) {
        if (v != null) PlaceThumb(v.place, Modifier.fillMaxSize(), corner = 0.dp, hero = true) else Box(Modifier.fillMaxSize().background(Ember.fill))
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.45f), 0.3f to Color.Transparent, 0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.8f))))
        Row(Modifier.padding(10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Box(Modifier.border(1.5.dp, Color.White.copy(alpha = 0.9f), CircleShape)) { Avatar(f.name, f.id, 28.dp) }
            Text(first(f.name), style = Typo.sys(13.5f, FontWeight.SemiBold), color = Color.White, maxLines = 1)
        }
        Column(Modifier.align(Alignment.BottomStart).padding(12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            FitText(v?.place?.name ?: "Nothing yet", display(22f, -0.6f), color = Color.White, minScale = 0.8f, maxLines = 2)
            if (v != null) Box(
                Modifier.height(24.dp).clip(CircleShape).then(if (v.rating == Verdict.Obsessed) Modifier.background(Ember.fill) else Modifier.background(Color.White.copy(alpha = 0.22f))).padding(horizontal = 10.dp),
                contentAlignment = Alignment.Center,
            ) { Text(v.rating.short, style = Typo.sys(12.5f, FontWeight.SemiBold), color = Color.White) }
        }
    }
}

@Composable
private fun League(friends: List<Person>, mineAll: Int, mineMonth: Int, month: Boolean, setMonth: (Boolean) -> Unit, nav: Nav, modifier: Modifier) {
    val monthName = LocalDate.now().month.getDisplayName(java.time.format.TextStyle.FULL, Locale.getDefault())
    data class R(val name: String, val friend: Person?, val count: Int)
    val rows = (friends.map { R(it.name, it, (if (month) it.thisMonthSpots else it.spots) ?: 0) } + R("You", null, if (month) mineMonth else mineAll))
        .sortedWith(compareByDescending<R> { it.count }.thenBy { if (it.friend == null) 0 else 1 }.thenBy { it.name })
    val leader = rows.first()
    val tied = rows.size > 1 && rows[1].count == leader.count
    val podium = rows.take(3)
    val stand = when (podium.size) { 3 -> listOf(1, 0, 2); 2 -> listOf(1, 0); else -> listOf(0) }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(20.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            FitText(if (month) "This month's league" else "The league", display(24f, -0.7f), Modifier.weight(1f), color = E.ink, minScale = 0.75f)
            Segment(listOf(true to "Month", false to "All time"), month, setMonth)
        }
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            stand.forEach { i ->
                val r = podium[i]
                val hot = i == 0 && r.friend == null
                Column(
                    Modifier.weight(1f).press({ r.friend?.let { nav.push(Route.Friend(it.id, it.name)) } }, scale = 0.97f),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(Modifier.border(2.5.dp, if (i == 0) Ember.fill else androidx.compose.ui.graphics.SolidColor(E.ink.copy(alpha = 0.7f)), CircleShape).padding(3.dp)) {
                        if (r.friend != null) Avatar(r.friend.name, r.friend.id, 60.dp) else MyFace(60.dp)
                    }
                    Text(if (r.friend == null) "You" else first(r.name), style = Typo.subheadlineBold, color = E.ink, maxLines = 1)
                    Column(
                        Modifier.fillMaxWidth().heightIn(min = if (i == 0) 128.dp else if (i == 1) 98.dp else 80.dp)
                            .then(if (hot) Modifier.emberFill(RoundedCornerShape(22.dp)) else Modifier.glass(RoundedCornerShape(22.dp), shadow = false)),
                        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center,
                    ) {
                        Text("${r.count}", style = display(if (i == 0) 38f else 32f, -1f), color = if (hot) Color.White else E.ink)
                        Text(if (r.count == 1) "spot" else "spots", style = Typo.sys(13f), color = if (hot) Color.White.copy(alpha = 0.85f) else E.ink2)
                    }
                }
            }
        }
        if (rows.size > 3) Column {
            rows.drop(3).take(5).forEachIndexed { i, r ->
                if (i > 0) Hairline()
                Row(Modifier.fillMaxWidth().rowPress { r.friend?.let { nav.push(Route.Friend(it.id, it.name)) } }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("${i + 4}", style = Typo.sys(17f, FontWeight.SemiBold), color = E.ink2, modifier = Modifier.width(18.dp))
                    if (r.friend != null) Avatar(r.friend.name, r.friend.id, 32.dp) else MyFace(32.dp)
                    Text(r.name, style = Typo.sys(17f, if (r.friend == null) FontWeight.SemiBold else FontWeight.Normal), color = E.ink, modifier = Modifier.weight(1f))
                    Text("${r.count} ${if (r.count == 1) "spot" else "spots"}", style = Typo.sys(17f, FontWeight.SemiBold), color = E.ink)
                    Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(16.dp))
                }
            }
        }
        Text(
            when {
                month && leader.count == 0 -> "Nobody's logged a spot in $monthName yet. First one takes the lead."
                month -> "Spots you each visited in $monthName." + if (tied) " Neck and neck." else ""
                tied -> "Every spot you've each logged. Neck and neck."
                leader.friend == null -> "Every spot you've each logged. You're top."
                else -> "Every spot you've each logged. ${first(leader.name)} leads."
            },
            style = Typo.sys(13.5f), color = E.ink3,
        )
    }
}

/** Your own face: your initial on ember. */
@Composable
fun MyFace(size: androidx.compose.ui.unit.Dp) {
    val me by ChiliApp.store.me.collectAsState()
    Box(Modifier.size(size).emberFill(CircleShape, glow = false), contentAlignment = Alignment.Center) {
        Text(me?.displayName?.take(1)?.uppercase() ?: "Y", style = Typo.sys(size.value * 0.4f, FontWeight.SemiBold), color = Color.White)
    }
}

@Composable
private fun FeedSummary(feed: List<FeedItem>, open: Set<String>, toggle: (String) -> Unit, nav: Nav, modifier: Modifier) {
    val now = Instant.now()
    val week = feed.filter { parseInstant(it.createdAt).isAfter(now.minus(Duration.ofDays(7))) }
    val recent = week.ifEmpty { feed.filter { parseInstant(it.createdAt).isAfter(now.minus(Duration.ofDays(30))) } }
    val span = if (week.isEmpty()) "this month" else "this week"
    val groups = recent.groupBy { it.friend.id }.values.sortedByDescending { vs -> vs.maxOf { it.createdAt } }
    Column(modifier) {
        if (groups.isEmpty()) Text("Quiet in here. Nobody's logged anything in the last month.", style = Typo.sys(13.5f), color = E.ink2)
        groups.forEachIndexed { i, raw ->
            val vs = raw.sortedByDescending { it.createdAt }
            val f = vs[0].friend
            val spots = vs.map { Outlet.key(it.place) }.toSet().size
            val names = vs.map { it.place.name }.distinct()
            val listed = names.take(2).joinToString(", ") + if (names.size > 2) " and ${names.size - 2} more" else ""
            if (i > 0) Hairline()
            Row(Modifier.fillMaxWidth().rowPress { toggle(f.id) }.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Avatar(f.name, f.id, 44.dp)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(buildAnnotatedString {
                        withStyle(SpanStyle(fontWeight = FontWeight.Bold)) { append(first(f.name)) }
                        append(" logged $spots ${if (spots == 1) "spot" else "spots"} $span")
                    }, style = Typo.subheadline, color = E.ink)
                    Text(listed, style = Typo.sys(13.5f), color = E.ink2, maxLines = 1)
                }
                PlaceThumb(vs[0].place, Modifier.size(52.dp), corner = 14.dp)
            }
            if (f.id in open) Column {
                vs.forEach { v ->
                    Row(Modifier.fillMaxWidth().rowPress { nav.push(Route.Place(v.place, v.visitId)) }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        PlaceThumb(v.place, Modifier.size(44.dp), corner = 12.dp)
                        Column(Modifier.weight(1f)) {
                            Text(v.place.name, style = Typo.headline, color = E.ink, maxLines = 1)
                            Text(listOfNotNull(v.rating.word, v.note?.takeIf { it.isNotBlank() }).joinToString(" · "), style = Typo.caption, color = E.ink2, maxLines = 1)
                        }
                        RatingMark(v.rating, 22.dp)
                    }
                }
                Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), contentAlignment = Alignment.Center) { TextLink("See all of ${first(f.name)}'s spots") { nav.push(Route.Friend(f.id, f.name)) } }
            }
        }
    }
}

/** Add people, as a poster: your code big and hot, then share and copy, then a code to enter. */
@Composable
private fun FriendCodeCard(code: String?, onShare: () -> Unit, onEnterCode: () -> Unit, onContacts: () -> Unit, modifier: Modifier) {
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    LaunchedEffect(copied) { if (copied) { kotlinx.coroutines.delay(2000); copied = false } }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Poster("Bring your people.", kicker = "Add people")
        if (code != null) {
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Your code", style = Typo.subheadline, color = E.ink2)
                FitText(code, display(50f, -1.5f).copy(brush = hot()), minScale = 0.5f)
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                EmberButton("Share invite link", icon = Icons.Outlined.IosShare, height = 50.dp, onClick = onShare)
                IconCircle(if (copied) Icons.Filled.Check else Icons.Filled.ContentCopy, if (copied) "Copied" else "Copy your code", size = 50.dp) {
                    (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Chili code", code))
                    copied = true
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            GlassButton("From contacts", icon = Icons.Filled.PersonAdd, onClick = onContacts)
            GlassButton("Enter a code", icon = Icons.Filled.Tag, onClick = onEnterCode)
        }
        Text("Anyone with your code can send you a request. You say yes.", style = Typo.sys(13.5f), color = E.ink3)
    }
}

/** Showdown, as the band that closes the page: white type on ember, a cream Start one and a glass Got a code. */
@Composable
fun ShowdownEntryCard(onStart: () -> Unit, onCode: (() -> Unit)?, closing: Boolean, modifier: Modifier = Modifier) {
    CompositionLocalProviderNight {
        Box(modifier.fillMaxWidth().background(Ember.band)) {
            if (closing) Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Ember.bandA)))
            Text("VS", style = display(170f, -8f), color = Color.White.copy(alpha = 0.06f), maxLines = 1, softWrap = false, modifier = Modifier.align(Alignment.TopEnd).offset(x = 30.dp, y = (-10).dp))
            Column(Modifier.padding(horizontal = FM).padding(top = 36.dp, bottom = if (closing) 64.dp + TabBarClearance - 40.dp else 36.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("Showdown", style = Typo.subheadlineBold, color = E.saffronText)
                Text("Can't decide where to go?", style = display(36f, -1.1f), color = Color.White)
                Text("Everyone swipes, the top four fight it out, and Chili names a winner.", style = Typo.body, color = Color.White.copy(alpha = 0.82f))
                Row(Modifier.padding(top = 6.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CreamButton("Start one", onClick = onStart)
                    if (onCode != null) GlassButton("Got a code?", height = 46.dp, dark = true, onClick = onCode)
                }
            }
        }
    }
}

@Composable
private fun CompositionLocalProviderNight(content: @Composable () -> Unit) = androidx.compose.runtime.CompositionLocalProvider(LocalEmber provides Ember.Night, content = content)

/** Signed out or no friends yet: a poster line and one ember button. No box. */
@Composable
private fun FriendsEmpty(title: String, text: String, button: String, modifier: Modifier, onClick: () -> Unit) {
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Poster(title, size = 36f)
        Text(text, style = Typo.body, color = E.ink2)
        EmberButton(button, Modifier.padding(top = 4.dp), onClick = onClick)
    }
}

@Composable
private fun CodeDialog(title: String, text: String, hint: String, action: String, onDismiss: () -> Unit, onDone: (String) -> Unit) {
    var code by remember { mutableStateOf("") }
    AlertDialog(
        onDismiss,
        title = { Text(title) },
        text = { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text(text, style = Typo.subheadline, color = E.ink2); Field(code, { code = it.uppercase().trim() }, hint) } },
        confirmButton = { TextButton({ if (code.isNotBlank()) onDone(code) }) { Text(action) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
        containerColor = E.char,
    )
}

fun shareInvite(context: Context, url: String?, code: String?) {
    val text = "Come rank spots with me on Chili. My code is ${code ?: ""}" + (url?.let { "\n$it" } ?: "")
    context.startActivity(android.content.Intent.createChooser(android.content.Intent(android.content.Intent.ACTION_SEND).setType("text/plain").putExtra(android.content.Intent.EXTRA_TEXT, text), "Invite a friend"))
}
