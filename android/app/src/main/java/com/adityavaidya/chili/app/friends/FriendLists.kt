package com.adityavaidya.chili.app.friends

import android.Manifest
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.ListPage
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.nav.rememberFeel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

// Lists of people (FriendsList.swift, FriendsOfFriend.swift): your friends, theirs, and who's asking.

data object AllFriendsPage : Page
data object RequestsPage : Page
data object ActivityPage : Page
data object FriendFeedPage : Page

/** A heading on the page itself, with a quiet count beside it (HomeEmber.swift). */
@Composable
fun EmberTitle(title: String, modifier: Modifier = Modifier, count: String? = null) {
    Row(modifier.semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(8.dp)) {
        Text(title, Modifier.alignByBaseline().weight(1f, fill = false), style = TypoStep.Section.style, color = Ember.ink)
        count?.let { Text(it, Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2) }
    }
}

/** Mute or Unmute, for a friend's menu. The friends list knows; the friend a page was opened with may be older. */
fun muteItem(f: Friend): MenuItem {
    val on = (Store.friends.firstOrNull { it.id == f.id } ?: f).muted == true
    return MenuItem(if (on) L("Unmute") else L("Mute"), if (on) "bell" else "bell.slash") { Store.scope.launch { Store.setMuted(f, !on) } }
}

/** One friend: avatar, name, their latest and when, and how many spots. */
class FriendRowData(val friend: Friend, val summary: FriendSummary, val last: FriendVisit?,
    /** Their page has loaded, so nothing there means nothing logged, not a bad connection. */
    val known: Boolean = true) {
    /** What they did last: "With you at Bar Cicheti", "Level33, yesterday". */
    val line: String get() {
        if (friend.muted == true) return L("Muted")
        if (!summary.sharing) return L("Keeps their visits private")
        // Theirs may be a visit you're on and haven't rated: it stays secret, but "nothing" would be wrong.
        val v = last ?: return if (summary.spots > 0 || !known) "" else L("Nothing logged yet")
        return if (v.withYou == true) L("With you at %@", v.place.name) else L("%@, %@", v.place.name, Ago.words(v.visitDate))
    }
    companion object {
        /** Most spots first, then by name. Anyone who keeps their visits private comes last: they show no count. */
        fun all(): List<FriendRowData> {
            val latest = Store.friendVisits.groupBy { it.friend.id }.mapValues { e -> e.value.maxBy { it.visitDate } }
            return Store.friends.map { f ->
                val s = FriendProfiles.summary(f)
                val last = listOfNotNull(s.visits.firstOrNull(), latest[f.id]).maxByOrNull { it.visitDate }
                FriendRowData(f, s, if (s.sharing) last else null, AppConfig.demo || FriendProfiles.loaded[f.id] != null)
            }.sortedWith(compareByDescending<FriendRowData> { if (it.summary.sharing) it.summary.spots else -1 }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.friend.name })
        }
    }
}

object Ago {
    fun days(d: Instant): Int = ChronoUnit.DAYS.between(d.atZone(ZoneId.systemDefault()).toLocalDate(), LocalDate.now()).toInt()
    fun date(d: Instant, thisYear: String = "d MMM", older: String = "d MMM yyyy"): String {
        val z = d.atZone(ZoneId.systemDefault())
        return DateTimeFormatter.ofPattern(if (z.year == LocalDate.now().year) thisYear else older, Locale.forLanguageTag(L10n.language)).format(z)
    }
    /** "today", "yesterday", "3 days ago", "2 weeks ago", then the date. */
    fun words(d: Instant): String { val n = days(d); return when {
        n < 1 -> L("today"); n == 1 -> L("yesterday"); n < 7 -> L("%lld days ago", n); n < 14 -> L("a week ago"); n < 31 -> L("%lld weeks ago", n / 7); else -> date(d)
    } }
    /** The same, standing on its own: "Today", "Yesterday", "A week ago". */
    fun alone(d: Instant) = words(d).replaceFirstChar { it.uppercase() }
}

@Composable
fun FriendListRow(row: FriendRowData) {
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).heightIn(min = 40.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Avatar(row.friend, 38.dp)
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(row.friend.name, style = Typo.headline, color = Ember.ink)
            Text(row.line, style = Typo.subheadline, color = Ember.ink2)
        }
        if (row.summary.sharing) Text(L("%lld spots", row.summary.spots), style = Typo.subheadline, color = Ember.ink2, maxLines = 1)
        EmberChevron()
    }
}

/** Which friend a remove, block or report question is about, asked from the list they were held on. */
class FriendQuestions { var blocking by mutableStateOf<Friend?>(null); var removing by mutableStateOf<Friend?>(null); var reporting by mutableStateOf<Friend?>(null) }

@Composable
fun FriendQuestionDialogs(q: FriendQuestions) {
    val scope = rememberCoroutineScope()
    ChoiceFor(q.blocking, { q.blocking = null }, { L("Block %@? You'll stop being friends and won't see each other's visits.", it.name) }) { f -> listOf(DialogButton(L("Block"), ButtonKind.Destructive) { Store.block(f) }) }
    ChoiceFor(q.removing, { q.removing = null }, { if (Follows.on) L("Unfollow %@? You'll stop being friends. They aren't told.", it.name) else L("Remove %@ as a friend? You'll stop seeing each other's spots.", it.name) }) { f ->
        listOf(DialogButton(if (Follows.on) L("Unfollow") else L("Remove"), ButtonKind.Destructive) { if (Follows.on) scope.launch { Follows.unfollow(f) } else Store.removeFriend(f) })
    }
    ChoiceFor(q.reporting, { q.reporting = null }, { L("What's wrong with %@'s account?", FirstName.of(it.name)) }) { f -> reportButtons { r -> scope.launch { Store.report(null, f, r) } } }
}
fun reportButtons(words: Boolean = false, pick: (String) -> Unit) = (if (words) ReportReason.forWords else ReportReason.all).map { (label, r) -> DialogButton(label) { pick(r) } }

/** Your friends, in full: the page behind "See all" on Friends. */
@Composable
fun AllFriendsView() {
    val pages = LocalPages.current
    var query by rememberSaveable { mutableStateOf("") }
    var adding by remember { mutableStateOf(false) }
    val ask = remember { FriendQuestions() }
    val rows = FriendRowData.all().filter { query.isBlank() || it.friend.name.contains(query.trim(), true) }
    LaunchedEffect(FriendProfiles.news) { FriendProfiles.loadAll(Store.friends) }
    ListPage(L("Your friends"), hidesTabBar = false, refresh = { Store.pullFriends(); FriendProfiles.loadAll(Store.friends) },
        bar = { PageBar(L("Your friends")) { IconCircle("person.badge.plus", L("Add friends"), size = 44.dp) { adding = true } } },
        under = { SearchField(query, { query = it }, L("Find a friend"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp)) }) {
        if (rows.isEmpty()) item { Text(if (query.isBlank()) L("No friends yet.") else L("Nobody called that."), Modifier.padding(top = 24.dp), style = Typo.secondary, color = Ember.ink2) }
        itemsIndexed(rows, key = { _, r -> r.friend.id }) { i, r ->
            val f = r.friend
            Lined(below = i < rows.size - 1) {
                HoldMenu(listOf(
                    MenuItem(L("See their Passport"), "person.crop.circle") { pages.push(Route.Person(f)) }, muteItem(f),
                    MenuItem(L("Report"), "flag") { ask.reporting = f }, MenuItem(L("Remove friend"), "person.badge.minus", destructive = true) { ask.removing = f },
                    MenuItem(L("Block"), "hand.raised", destructive = true) { ask.blocking = f })) {
                    Box(Modifier.rowPress { pages.push(Route.Person(f)) }) { FriendListRow(r) }
                }
            }
        }
    }
    FriendQuestionDialogs(ask)
    AddFriendsSheet(adding) { adding = false }
}

/** "Requested": tap to take the request back. */
@Composable
fun RequestedButton(friend: Friend, onCancelled: () -> Unit = {}) {
    var asking by remember { mutableStateOf(false) }
    GlassButton(L("Requested"), icon = "clock") { asking = true }
    Choice(asking, { asking = false }, L("Cancel your request to %@?", FirstName.of(friend.name)), buttons = listOf(
        DialogButton(L("Cancel request"), ButtonKind.Destructive) { Store.dropRequest(friend); onCancelled() }, DialogButton(L("Keep it"), ButtonKind.Cancel)))
}

/** One person asking: face, name, what you share, then a cross or a tick, the same as Waiting on you. */
@Composable
fun RequestRow(friend: Friend, onAccepted: (Friend) -> Unit) {
    var working by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope(); val feel = rememberFeel()
    val facts = listOfNotNull(friend.mutualFriends?.takeIf { it > 0 }?.let { L("%lld friends in common", it) }, friend.spots?.takeIf { it > 0 }?.let { L("%lld spots", it) })
    Row(Modifier.fillMaxWidth().padding(vertical = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Row(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Avatar(friend, 48.dp)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                Text(friend.name, style = Typo.headline, color = Ember.ink, maxLines = 2)
                Text(facts.joinToString(", ").ifEmpty { L("Wants to be friends") }, style = Typo.subheadline, color = Ember.ink2)
            }
        }
        YesNoButton(false, L("Not now, %@", friend.name), !working) { Store.dropRequest(friend) }
        YesNoButton(true, L("Accept %@", friend.name), !working) {
            // Yes: a word to say so, then their spots.
            working = true
            Store.scope.launch {
                val ok = Store.acceptRequest(friend); working = false
                if (ok) { feel(Feel.Success); Store.banner = L("You and %@ are friends now.", FirstName.of(friend.name)); onAccepted(Store.friends.firstOrNull { it.id == friend.id } ?: friend) }
            }
        }
    }
}

/** On Friends, only when there's someone waiting: the first two, and See all for the rest. */
@Composable
fun RequestsCard(modifier: Modifier = Modifier, onAccepted: (Friend) -> Unit) {
    val pages = LocalPages.current
    androidx.compose.runtime.DisposableEffect(Unit) { Follows.opened("card"); onDispose { Follows.left("card") } }
    // Asking to follow you, then asking to be friends (an older app, or before you chose an account).
    val asks = Follows.asking.take(2); val friends = Store.incoming.take(2 - asks.size)
    val n = Store.incoming.size + Follows.asking.size; val waiting = Store.incoming.size + Follows.waiting.size; val all = n > 2 || Store.outgoing.isNotEmpty()
    Column(modifier.fillMaxWidth().emberSurface(corner(Corner.card)).padding(horizontal = 16.dp, vertical = if (n > 0) 16.dp else 4.dp), Arrangement.spacedBy(4.dp)) {
        if (n > 0) {
            EmberTitle(if (asks.isEmpty()) L("%lld people want to be friends", n) else if (waiting == 0) L("New followers") else L("%lld people want to follow you", waiting), Modifier.padding(bottom = 4.dp))
            asks.forEachIndexed { i, p -> androidx.compose.runtime.key(p.id) { Lined(above = i > 0) { FollowRequestRow(p) } } }
            friends.forEachIndexed { i, f -> androidx.compose.runtime.key(f.id) { Lined(above = i > 0 || asks.isNotEmpty()) { RequestRow(f, onAccepted) } } }
            if (all) Hairline()
        }
        if (all) Row(Modifier.fillMaxWidth().pressable(feel = null, shrink = false) { pages.push(RequestsPage) }.heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(if (n > 0) L("See all requests") else L("%lld requests sent", Store.outgoing.size), Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
            EmberChevron()
        }
        FriendAlertsRow()
    }
}

internal fun openAlertSettings(c: Context) {
    runCatching { c.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, c.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}
internal fun alertsOn(c: Context) = c.getSystemService(android.app.NotificationManager::class.java)?.areNotificationsEnabled() != false

/** Under your requests, only while this phone can't be told about them. Never asked: Android asks now. Said no before: Settings. */
@Composable
fun FriendAlertsRow() {
    val c = LocalContext.current
    var on by remember { mutableStateOf(true) }
    LifecycleResumeEffect(Unit) { on = AppConfig.demo || alertsOn(c); onPauseOrDispose { } }
    val prefs = remember { c.getSharedPreferences("chili.defaults", 0) }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> on = alertsOn(c); if (ok) Links.askForPush() }
    AnimatedVisibility(!on, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) {
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(L("Friend alerts are off"), style = Typo.headline, color = Ember.ink)
                Text(L("Hear when someone asks or says yes."), style = Typo.subheadline, color = Ember.ink2)
            }
            GlassButton(L("Turn on")) {
                if (Build.VERSION.SDK_INT >= 33 && !prefs.getBoolean("alerts.asked", false)) { prefs.edit().putBoolean("alerts.asked", true).apply(); ask.launch(Manifest.permission.POST_NOTIFICATIONS) } else openAlertSettings(c)
            }
        }
    }
}

@Composable
fun RequestsView() {
    val pages = LocalPages.current
    var adding by remember { mutableStateOf(false) }
    val accepted: (Friend) -> Unit = { pages.push(Route.Person(it)) }
    LaunchedEffect(Unit) { Store.pullFriends() }
    androidx.compose.runtime.DisposableEffect(Unit) { Follows.opened("page"); onDispose { Follows.left("page") } }
    val asking = Follows.asking; val incoming = Store.incoming; val outgoing = Store.outgoing
    ListPage(L("Requests"), hidesTabBar = false, refresh = { Store.pullFriends() }, top = 12.dp) {
        if (asking.isNotEmpty()) {
            item { EmberTitle(L("Want to follow you"), Modifier.padding(bottom = 4.dp), Follows.waiting.size.takeIf { it > 0 }?.toString()) }
            itemsIndexed(asking, key = { _, p -> "a" + p.id }) { i, p -> Lined(above = i > 0) { FollowRequestRow(p) } }
        }
        if (asking.isEmpty() || incoming.isNotEmpty()) {
            item { EmberTitle(if (Follows.on && incoming.isEmpty()) L("Want to follow you") else L("Want to be friends"), Modifier.padding(top = if (asking.isEmpty()) 0.dp else 32.dp, bottom = 4.dp), incoming.size.takeIf { it > 0 }?.toString()) }
            if (incoming.isEmpty()) item { Text(L("You have no requests."), Modifier.padding(top = 8.dp), style = Typo.body, color = Ember.ink2) }
            itemsIndexed(incoming, key = { _, f -> "i" + f.id }) { i, f -> Lined(above = i > 0) { RequestRow(f, accepted) } }
        }
        if (outgoing.isNotEmpty()) {
            item { EmberTitle(L("Sent"), Modifier.padding(top = 32.dp, bottom = 4.dp), "${outgoing.size}") }
            itemsIndexed(outgoing, key = { _, f -> "o" + f.id }) { i, f ->
                Lined(above = i > 0) {
                    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Avatar(f, 48.dp)
                        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                            Text(f.name, style = Typo.headline, color = Ember.ink)
                            Text(L("Waiting for a yes"), style = Typo.subheadline, color = Ember.ink2)
                        }
                        GlassButton(L("Cancel"), Modifier.semantics { contentDescription = L("Cancel your request to %@", f.name) }) { Store.dropRequest(f) }
                    }
                }
            }
        }
        item { Column(Modifier.padding(top = 32.dp)) { FriendAlertsRow(); EmberButton(L("Add friends"), icon = "person.badge.plus") { adding = true } } }
    }
    AddFriendsSheet(adding) { adding = false }
}

/** A friend's friends, so you can ask them too. Only a friend with a public account shows the list. */
@Composable
fun FriendsOfFriendView(friend: Friend) {
    val first = FirstName.of(friend.name)
    var people by remember { mutableStateOf<List<FriendOfFriend>?>(null) }
    var hidden by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    suspend fun load() {
        if (AppConfig.demo) {
            people = listOf(FriendOfFriend("r-noor", "Noor Haddad"), FriendOfFriend("r-kai", "Kai Tan"), FriendOfFriend("r-sam", "Sam Okafor", status = "incoming"),
                FriendOfFriend("r-lena", "Lena Fischer", status = "requested"), FriendOfFriend("f-arjun", "Arjun", status = "friend")); return
        }
        try {
            val r = Api.call<JsonElement>("GET", "/friends/${friend.id}/friends")
            hidden = r.field("hidden").toString() == "true"; people = lossyList(r.field("people")); failed = false
        } catch (e: CancellationException) { throw e } catch (e: Exception) { failed = true }
    }
    LaunchedEffect(Unit) { if (people == null) load() }
    val blocked = Store.blocked.map { it.id }.toSet()
    val shown = (people ?: emptyList()).filter { it.id !in blocked && (query.isBlank() || it.name.contains(query.trim(), true)) }
    ListPage(L("%@'s friends", first), refresh = { load() }, under = {
        if ((people?.size ?: 0) > 8) SearchField(query, { query = it }, L("Find a friend"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
    }) {
        when {
            hidden -> item { Row(Modifier.padding(top = 24.dp), Arrangement.spacedBy(8.dp)) {
                Icon(sf("lock.fill"), null, Modifier.size(18.dp), tint = Ember.ink2)
                Text(L("%@ has a private account, so their friends list stays closed.", first), style = Typo.secondary, color = Ember.ink2)
            } }
            people == null -> item { if (failed) LoadFailedRow(Modifier.padding(top = 12.dp)) { load() } else WaitingHere(Modifier.padding(top = 48.dp)) }
            shown.isEmpty() -> item { Text(if (query.isEmpty()) L("No other friends yet.") else L("Nobody called that."), Modifier.padding(top = 24.dp), style = Typo.secondary, color = Ember.ink2) }
            else -> {
                itemsIndexed(shown, key = { _, p -> p.id }) { i, p -> Lined(below = i < shown.size - 1) { FriendOfFriendRow(p) { s -> people = people?.map { if (it.id == p.id) it.copy(status = s) else it } } } }
                item { Text(L("You can see someone's Passport once you're friends."), Modifier.padding(top = 16.dp), style = Typo.footnote, color = Ember.ink2) }
            }
        }
    }
}

/** Face, name, and the one thing you can do. Friends open their Passport; nobody else's row is tappable. */
@Composable
fun FriendOfFriendRow(person: FriendOfFriend, onStatus: (String) -> Unit) {
    val pages = LocalPages.current; val feel = rememberFeel()
    var working by remember { mutableStateOf(false) }
    val big = LocalDensity.current.fontScale >= 1.6f
    // This phone may know better than the list: they said yes while it was open.
    val f = Store.friends.firstOrNull { it.id == person.id }
    @Composable fun friends(chevron: Boolean) = Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(sf("checkmark"), null, Modifier.size(16.dp), tint = Ember.ink2)
        Text(L("Friends"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
        if (chevron) EmberChevron()
    }
    fun go(work: suspend () -> Unit) { if (working) return; working = true; Store.scope.launch { work(); working = false } }
    val name: @Composable (Modifier) -> Unit = { m ->
        Row(m, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Avatar(person.person, 44.dp)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                Text(person.name, style = Typo.headline, color = Ember.ink, maxLines = 2)
                person.username?.takeIf { it.isNotEmpty() }?.let { Text("@$it", style = Typo.subheadline, color = Ember.ink2, maxLines = 1) }
            }
        }
    }
    val action: @Composable () -> Unit = {
        when {
            f != null -> friends(true)
            person.status == "requested" -> RequestedButton(person.person) { onStatus("none") }
            person.status == "incoming" -> EmberButton(L("Accept"), Modifier.semantics { contentDescription = L("Accept %@", person.name) }, height = 44.dp, wide = false, enabled = !working) {
                go {
                    // The request may have come in since this phone last looked.
                    if (Store.incoming.none { it.id == person.id }) Store.pullFriends()
                    if (Store.friends.any { it.id == person.id }) onStatus("friend")
                    else if (Store.acceptRequest(Store.incoming.firstOrNull { it.id == person.id } ?: person.person)) { feel(Feel.Success); onStatus("friend") }
                    else if (Store.incoming.none { it.id == person.id }) onStatus("none")   // they took it back: you can ask them instead
                }
            }
            // Friends on the server, not on this phone yet: no Passport to open until it has caught up.
            person.status == "friend" || person.status == "friends" -> { friends(false); LaunchedEffect(Unit) { if (!AppConfig.demo) Store.pullFriends() } }
            else -> EmberButton(L("Add"), Modifier.semantics { contentDescription = L("Add %@", person.name) }, height = 44.dp, wide = false, enabled = !working) {
                if (AppConfig.demo) onStatus("requested") else go { Store.requestFriend(person.id)?.let { onStatus(if (it == "friends") "friend" else "requested") } }
            }
        }
    }
    val press = if (f != null) Modifier.rowPress { pages.push(Route.Person(f)) } else Modifier
    if (big) Column(press.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(12.dp)) { name(Modifier); action() }
    else Row(press.fillMaxWidth().padding(vertical = 12.dp).heightIn(min = 40.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { name(Modifier.weight(1f)); action() }
}
