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

// Activity, and everything from friends (Activity.swift, the rows from FriendProfile.swift).

/** The heart at the top of Friends, with a number on it while there's something new. */
@Composable
fun ActivityButton() { val pages = LocalPages.current; HeaderIcon("heart", L("Activity"), ActivityStore.unseen) { pages.push(ActivityPage) } }

/** A round button at the top of a page, with how much is new behind it. */
@Composable
fun HeaderIcon(icon: String, label: String, n: Int, action: () -> Unit) {
    Box(Modifier.semantics { contentDescription = label; if (n > 0) stateDescription = L("%lld new", n) }) {
        Box(Modifier.pressable(feel = Feel.Light, action = action).size(44.dp).quiet(CircleShape), Alignment.Center) { Icon(sf(icon), null, Modifier.size(23.dp), tint = Ember.ink) }
        if (n > 0) Box(Modifier.align(Alignment.TopEnd).offset(4.dp, (-4).dp).defaultMinSize(18.dp, 18.dp).background(Ember.ember, Capsule).padding(horizontal = 4.dp), Alignment.Center) {
            Text(if (n > 99) "99+" else "$n", style = Typo.caption2.copy(fontSize = fixedSp(11f), fontWeight = FontWeight.Bold), color = Color.White, maxLines = 1)
        }
    }
}

@Composable
fun ActivityView() {
    val pages = LocalPages.current; val scope = rememberCoroutineScope(); val invite = rememberInvite()
    // The ones that were new when the page opened keep their dot while you read.
    var fresh by remember { mutableStateOf(setOf<String>()) }
    var opening by remember { mutableStateOf<String?>(null) }
    val blocked = Store.blocked.map { it.id }.toSet(); val items = ActivityStore.items?.filter { it.by.id !in blocked }
    suspend fun load() {
        ActivityStore.load(force = true)
        fresh = fresh + (ActivityStore.items ?: emptyList()).take(ActivityStore.unseen).map { it.id }
        ActivityStore.markSeen()
    }
    LaunchedEffect(Unit) { load() }
    fun visit(a: ActivityItem) {
        val id = a.visitId ?: return; if (opening != null) return
        opening = a.id
        scope.launch { try { val o = a.visitOwnerId; if (o != null && o != Session.user?.id) PushRoutes.openFriendsVisit(id, o) else PushRoutes.openVisit(id) } finally { opening = null } }
    }
    fun open(a: ActivityItem) {
        val f = Store.friends.firstOrNull { it.id == a.by.id }
        fun person() { if (f != null) pages.push(Route.Person(f)) }
        when (a.what) {
            // Still waiting: the requests page. Answered already: their Passport, if it was a yes.
            ActivityItem.Kind.Request -> if (Store.incoming.any { it.id == a.by.id }) AppRouter.openRequests = true else person()
            ActivityItem.Kind.FollowRequest -> AppRouter.openRequests = true
            ActivityItem.Kind.Followed, ActivityItem.Kind.FollowYes -> pages.push(Route.Person(a.by))
            ActivityItem.Kind.Yes, ActivityItem.Kind.Added -> person()
            ActivityItem.Kind.Joined -> if (f != null) person() else AppRouter.openJoined = AppRouter.Joined(a.by.id, a.by.name)
            ActivityItem.Kind.Outing -> if (a.id.startsWith("outing:")) AppRouter.openOuting = a.id.removePrefix("outing:")
            else -> visit(a)
        }
    }
    ListPage(L("Activity"), refresh = { load() }) {
        if (!items.isNullOrEmpty()) {
            itemsIndexed(items, key = { _, a -> a.id }) { i, a -> Lined(above = i > 0) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.weight(1f).rowPress { open(a) }.padding(vertical = 12.dp).heightIn(min = 40.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                        Avatar(a.by, 44.dp)
                        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                            val who = FirstName.of(a.by.name)
                            Text(androidx.compose.ui.text.buildAnnotatedString {
                                val t = said(a, who); append(t); val at = t.indexOf(who)
                                if (at >= 0) addStyle(androidx.compose.ui.text.SpanStyle(fontWeight = FontWeight.SemiBold), at, at + who.length)
                            }, style = Typo.body, color = Ember.ink)
                            if (!a.text.isNullOrEmpty()) Text(a.text, style = Typo.subheadline, color = Ember.ink2, maxLines = 2, overflow = TextOverflow.Ellipsis)
                            Text(Ago.alone(a.createdAt), style = Typo.footnote, color = Ember.ink2)
                        }
                        if (opening == a.id) Spinner(color = Ember.ink3) else if (a.id in fresh) Box(Modifier.size(8.dp).background(Ember.ember, CircleShape).semantics { contentDescription = L("New") })
                    }
                    // Follow them back from right here. Friends already: nothing left to do.
                    if (a.what == ActivityItem.Kind.Followed && Follows.relation(a.by.id)?.friends != true) FollowButton(a.by, last = a.relation)
                }
            } }
            if (ActivityStore.more) item { ShowMore(ActivityStore.loading) { scope.launch { ActivityStore.loadMore() } } }
        } else if (items != null) item { Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(20.dp)) {
            Text(L("Nothing yet. Likes, comments and friend requests show up here."), style = Typo.body, color = Ember.ink2)
            if (Store.friends.isEmpty()) EmberButton(L("Send your invite"), icon = "square.and.arrow.up") { invite() }
        } } else item { if (ActivityStore.failed) LoadFailedRow(Modifier.padding(top = 12.dp)) { ActivityStore.load(force = true) } else WaitingHere(Modifier.padding(top = 48.dp)) }
    }
}

private fun said(a: ActivityItem, who: String): String {
    val place = a.placeName?.ifEmpty { null } ?: L("your spot")
    return when (a.what) {
        ActivityItem.Kind.Like -> L("%@ liked your visit to %@", who, place)
        ActivityItem.Kind.Comment -> L("%@ commented on %@", who, place)
        ActivityItem.Kind.Reply -> L("%@ replied on %@", who, place)
        ActivityItem.Kind.Request -> L("%@ wants to be friends", who)
        ActivityItem.Kind.Yes -> L("%@ said yes. You're friends now.", who)
        ActivityItem.Kind.Added -> L("%@ added you as a friend", who)
        ActivityItem.Kind.Joined -> L("%@ joined Chili", who)
        ActivityItem.Kind.Outing -> L("%@ logged %@ with you", who, place)
        ActivityItem.Kind.Because -> L("%@ loved %@, thanks to you", who, place)
        ActivityItem.Kind.Followed -> L("%@ started following you", who)
        ActivityItem.Kind.FollowRequest -> L("%@ wants to follow you", who)
        ActivityItem.Kind.FollowYes -> L("%@ said yes. You follow them now.", who)
        null -> who
    }
}

// MARK: Rows for a friend's visit

/** One friend visit as a single line: thumbnail, place, verdict and when. */
@Composable
fun CompactVisitRow(v: FriendVisit) {
    // The day they went, as the feed says it, never when they got round to logging it.
    val d = DayText.day(v.visitDate); val days = java.time.temporal.ChronoUnit.DAYS.between(d, java.time.LocalDate.now())
    val short = when { v.month != null -> v.`when`; days < 2 -> com.adityavaidya.chili.app.spots.SpotsText.dayTitle(d); days < 7 -> d.dayOfWeek.getDisplayName(java.time.format.TextStyle.SHORT, java.util.Locale.forLanguageTag(L10n.language)); days < 300 -> DayText.text(d, "dMMM") /* no year while it can't be mistaken */; else -> com.adityavaidya.chili.app.spots.SpotsText.shortDay(v.visitDate) }
    val line = if (v.withYou == true) L("%@, with you", v.rating.word) else listOf(v.rating.word, v.place.city.ifEmpty { v.place.area }).filter { it.isNotEmpty() }.joinToString(", ")
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(v.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(v.place.name, style = Typo.headline, color = Ember.ink)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { RatingMark(v.rating, 14.dp); Text(line, style = Typo.caption, color = Ember.ink2) }
        }
        Text(short, style = Typo.caption, color = Ember.ink2, maxLines = 1)
        EmberChevron()
    }
}

/** A friend's visit in the feed: the spot with their face on its corner, its name, the verdict, then who and when. */
@Composable
fun FeedVisitRow(v: FriendVisit) {
    val who = FirstName.of(v.friend.name) + ", " + if (v.month != null) v.`when` else {
        val n = Ago.days(v.visitDate); if (n < 1) L("Today") else if (n == 1) L("Yesterday") else if (n < 7) Ago.date(v.visitDate, "EEEE", "EEEE") else Ago.date(v.visitDate)
    }
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Box {
            PlaceThumb(v.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
            Box(Modifier.align(Alignment.BottomEnd).offset(6.dp, 6.dp).background(Theme.ground, CircleShape).padding(2.dp)) { Avatar(v.friend, 24.dp) }
        }
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(v.place.name, style = Typo.headline, color = Ember.ink)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { RatingMark(v.rating, 15.dp); Text(if (v.withYou == true) L("%@, with you", v.rating.word) else v.rating.word, style = Typo.subheadline, color = Ember.ink) }
            Text(who, style = Typo.caption, color = Ember.ink2)
        }
    }
}

/** Everything from friends, as far back as it goes. */
@Composable
fun FriendFeedView() {
    val pages = LocalPages.current; val scope = rememberCoroutineScope()
    var reporting by remember { mutableStateOf<FriendVisit?>(null) }
    var older by remember { mutableStateOf(listOf<FriendVisit>()) }
    var cursor by remember { mutableStateOf<String?>(null) }
    var done by remember { mutableStateOf(AppConfig.demo) }
    var loading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    val rows = if (Follows.on && !AppConfig.demo) {
        // In the server's order: only it knows when somebody who isn't a friend logged theirs.
        val gone = Store.hiddenPeople; val muted = Store.friends.filter { it.muted == true }.map { it.id }.toSet()
        older.filter { it.id !in Store.reportedVisits && it.friend.id !in gone && it.friend.id !in muted && Follows.relation(it.friend.id)?.youFollow != Relation.Step.None }.distinctBy { it.id }
    } else {
        // Someone removed, blocked or muted while this is open goes from here too.
        val show = Store.friends.filter { it.muted != true }.map { it.id }.toSet()
        (Store.friendVisits + older).filter { it.id !in Store.reportedVisits && it.friend.id in show }.distinctBy { it.id }.sortedByDescending { it.createdAt }
    }
    suspend fun more(fresh: Boolean = false) {
        if (loading || (!fresh && done)) return
        loading = true
        try {
            val follow = Follows.on
            // The cursor is the server's own when following: it can't be read here, only passed back.
            val from = if (follow) cursor.takeIf { !fresh } else cursor ?: Store.friendVisits.minOfOrNull { it.createdAt }?.let(FeedDate::text)
            val r = Api.call<JsonElement>("GET", "/feed", query = (if (follow) mapOf("following" to "1") else emptyMap()) + (from?.let { mapOf("before" to it) } ?: emptyMap()))
            val got = lossyList<FeedItem>(r.field("items")); val new = got.map { it.friendVisit }; val next = r.str("nextBefore")
            older = if (follow && fresh) new else older + new
            // null is the end. Never a "Show more" with nothing behind it.
            done = next == null || (!follow && (got.isEmpty() || next == from))
            cursor = if (follow) next else next ?: cursor
            failed = false
        } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true } finally { loading = false }
    }
    LaunchedEffect(Unit) { if (cursor == null) more() }
    // Somebody left or joined your friends while this is open: the server knows who's in it now.
    val circle = Store.friends.map { it.id }.toSet(); val first = remember { mutableStateOf(circle) }
    LaunchedEffect(circle) { if (first.value != circle) { first.value = circle; if (Follows.on) more(fresh = true) } }
    ListPage(if (Follows.on) L("People you follow") else L("From your friends"), refresh = { Store.pullFriends(); if (Follows.on) more(fresh = true) }) {
        itemsIndexed(rows, key = { _, v -> v.id }) { i, v ->
            val been = Store.visited(v.place); val on = v.place in Store.wantToGo; val name = FirstName.of(v.friend.name)
            Lined(above = i > 0) { SwipeRow("feed-${v.id}", if (been) emptyList() else listOf(iWantToGo(v))) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    HoldMenu(buildList {
                        if (!been) add(MenuItem(if (on) L("Take off your Hit list") else L("Add to Hit list"), if (on) "minus.circle" else "plus.circle") { Store.wantFrom(v) })
                        add(MenuItem(L("Report post"), "flag") { reporting = v })
                    }, Modifier.weight(1f)) { Box(Modifier.rowPress { pages.push(Route.TheirVisit(v)) }) { FeedVisitRow(v) } }
                    ChiliToggle(v.id, v.social, whose = L("%@'s", name))
                    CommentCount(v.id, v.social, Modifier.pressable(feel = Feel.Light) { pages.push(Route.TheirVisit(v)) })
                }
            } }
        }
        if (failed) item { LoadFailedRow(Modifier.padding(top = 12.dp)) { more() } }
        else if (!done) item(key = "more-$cursor") {
            // A page can hold only people you've muted or stopped following: on to the next one.
            if (rows.isEmpty()) { WaitingHere(Modifier.padding(top = 48.dp)); LaunchedEffect(cursor) { more() } } else ShowMore(loading) { scope.launch { more() } }
        } else if (rows.isEmpty()) item { Text(if (Follows.on) L("Nothing yet from the people you follow.") else L("Nothing from friends yet."), Modifier.padding(vertical = 16.dp), style = Typo.secondary, color = Ember.ink2) }
    }
    ChoiceFor(reporting, { reporting = null }, { L("What's wrong with this post?") }) { v -> reportButtons { r -> Store.scope.launch { Store.report(v, null, r) } } }
}
