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
import android.graphics.Bitmap
import androidx.compose.foundation.gestures.Orientation
import com.adityavaidya.chili.kit.map.*

// A friend's page: who they are as an eater, what they've been up to, what you share (FriendProfile.swift, TasteMatch.swift).

data class BothBeenPage(val friend: Friend, val rows: List<FriendProfile.Both>) : Page

@Composable
fun FriendProfileView(friend: Friend) {
    val pages = LocalPages.current; val scope = rememberCoroutineScope(); val c = LocalContext.current
    var showAll by rememberSaveable { mutableStateOf(false) }
    // A city picked in the Cities row: Recent spots show only that city. null is everywhere.
    var city by rememberSaveable { mutableStateOf<String?>(null) }
    var failed by remember { mutableStateOf(false) }
    var reporting by remember { mutableStateOf(false) }
    var blocking by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    val isFriend = Store.friends.any { it.id == friend.id }
    val page = if (Follows.on) FriendProfiles.pages[friend.id] else null
    val first = FirstName.of(friend.name); val s = FriendProfiles.summary(friend)
    val list = rememberLazyListState()
    val pastName by remember { derivedStateOf { list.firstVisibleItemIndex > 0 || list.firstVisibleItemScrollOffset > 150 } }
    suspend fun load(force: Boolean = false) { if (Follows.on && !AppConfig.demo) failed = !FriendProfiles.loadPage(friend) else FriendProfiles.load(friend, force) }
    val again: () -> Unit = { Store.scope.launch { load() } }
    LaunchedEffect(FriendProfiles.news) { load() }

    // The match, and its story card.
    val match = s.taste; val agreed = match?.takeIf { it.shared >= TasteMatch.threshold }?.agreement
    val me = Session.user?.displayName?.let(FirstName::of)?.ifEmpty { null } ?: L("Me")
    val hue = Session.user?.let { Friend(it.id, me).hue } ?: 0.3
    val shoot = if (agreed != null) rememberShot(360, 640) { TasteShareCard(me, hue, friend, agreed, match.bothLoved.take(3).map { it.name }) } else null
    val shareMatch: () -> Unit = {
        if (shoot != null && agreed != null) scope.launch {
            val words = L("%@ and I are a %lld%% taste match on Chili. %@.", first, agreed, TasteMatch.verdict(agreed).name)
            shoot()?.let { Leave.share(c, it, words, "taste-match") } ?: Leave.share(c, words)
        }
    }
    val passport: LazyListScope.() -> Unit = {
        if (isFriend && match != null) item { TasteMatchHero(friend, match, shareMatch) }
        item { Stats(s) }
        // What they've been up to comes first; their map, what you share and their type follow.
        if (s.cityRows.size > 1) item { CitiesRow(s, city) { city = it; showAll = false } }
        item { Recent(s, city, showAll) { showAll = true } }
        // Somebody you're only looking at: Follow is the one red thing up there, and a match shows once there is one.
        if (!isFriend && match != null && agreed != null) item { TasteMatchHero(friend, match, shareMatch) }
        if (s.visits.isNotEmpty()) item { TheirMap(s, city) }
        if (s.bothBeen.isNotEmpty()) item { BothBeen(friend, s) }
        item { TypeSlot(s) }
    }
    val hidden: LazyListScope.() -> Unit = { item { TypeSlot(s) }; item { ProfileNote(L("Keeps their visits to themselves.")) } }

    ListPage(friend.name, state = list, refresh = { load(force = true) }, bottom = 32.dp, spacing = 20.dp, bar = {
        PageBar(if (pastName) friend.name else "") {
            if (isFriend && Chats.isOn) IconCircle("bubble.left", L("Message %@", first), size = 44.dp) { pages.push(Route.Chat(friend)) }
            if (isFriend || page != null) {
                Spacer(Modifier.width(8.dp))
                TapMenu(buildList {
                    if (page != null && !isFriend) {
                        if (page.relation.youFollow == Relation.Step.Following) add(MenuItem(if (page.muted == true) L("Unmute") else L("Mute"), if (page.muted == true) "bell" else "bell.slash") { Store.scope.launch { Store.setMuted(friend, page.muted != true); load() } })
                    } else add(muteItem(friend))
                    if (Follows.on && Follows.relation(friend.id)?.followsYou == Relation.Step.Following) add(MenuItem(L("Remove follower"), "person.badge.minus") { removing = true })
                    add(MenuItem(L("Report"), "flag") { reporting = true })
                    add(MenuItem(L("Block"), "hand.raised", destructive = true) { blocking = true })
                }, L("More for %@", friend.name)) { IconCircleLabel("ellipsis", 44.dp) }
            }
        }
    }) {
        item { Header(friend, s, page, isFriend) }
        if (Follows.on) when {
            // Everything under their name, for anyone at all: friend, follower, or somebody you've just found.
            friend.id in FriendProfiles.gone -> item { ProfileNote(L("This person isn't on Chili any more.")) }
            page != null -> {
                val now = Follows.relation(friend.id) ?: page.relation
                val a = page.followerCount; val b = page.followingCount
                if (page.account != null && a != null && b != null) item { FollowNumbers(friend, a, b, if (page.open) null else page.spots, page.listsOpen) }
                if (now.followsYou == Relation.Step.Requested) item {
                    // The same cross and tick as in Requests, right where you decide who they are.
                    Row(Modifier.fillMaxWidth().emberSurface(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Text(L("%@ wants to follow you", first), Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
                        fun answer(yes: Boolean) { Store.scope.launch { Follows.answer(friend, yes); load() } }
                        YesNoButton(false, L("Not now, %@", friend.name)) { answer(false) }
                        YesNoButton(true, L("Accept %@", friend.name)) { answer(true) }
                    }
                }
                item { FollowButton(friend, chosen = page.account != null, last = page.relation, wide = true, changed = again) }
                if (isFriend || page.open) { if (s.sharing) passport() else hidden() } else item { Locked(page, now) }
            }
            // Friends are kept on this phone, so there's something to show while it loads, or with no connection.
            isFriend -> if (s.sharing) passport() else hidden()
            failed -> item { LoadFailedRow { load() } }
            else -> item { WaitingHere(Modifier.padding(top = 48.dp)) }
        } else if (!isFriend && (Store.friends.isNotEmpty() || Store.friendsLoaded)) {
            item { TypeSlot(s) }
            if (Store.incoming.any { it.id == friend.id }) {
                item { ProfileNote(L("%@ wants to be friends. Say yes and you'll see each other's spots.", first)) }
                item { EmberButton(L("Accept"), icon = "checkmark") { Store.scope.launch { Store.acceptRequest(friend) } } }
            } else if (Store.outgoing.any { it.id == friend.id }) {
                item { ProfileNote(L("You've asked to be friends. Their spots show up here when they say yes.")) }
                item { RequestedButton(friend) }
            } else item { ProfileNote(L("You're not friends any more, so their spots are hidden.")) }
        } else if (!s.sharing) hidden() else passport()
    }
    Choice(reporting, { reporting = false }, L("What's wrong with %@'s account?", friend.name), buttons = reportButtons { r -> Store.scope.launch { Store.report(null, friend, r) } })
    Choice(blocking, { blocking = false }, if (isFriend) L("Block %@? You'll stop being friends and won't see each other's visits.", friend.name) else L("Block %@? You won't see each other on Chili.", friend.name),
        buttons = listOf(DialogButton(L("Block"), ButtonKind.Destructive) { Store.block(friend); pages.pop() }))
    Choice(removing, { removing = false }, L("Remove %@ as a follower?", first), if (isFriend) L("You'll stop being friends. They aren't told.") else L("They aren't told."),
        listOf(DialogButton(L("Remove"), ButtonKind.Destructive) { Store.scope.launch { Follows.remove(friend, page?.account); load() } }))
}

@Composable internal fun ProfileNote(t: String) { Text(t, Modifier.fillMaxWidth().emberSurface().padding(16.dp), style = Typo.body, color = Ember.ink2) }

/** Their type the way yours leads your Passport: its art in its own colour, fading into the page, edge to edge. */
@Composable
private fun TypeSlot(s: FriendSummary) { val t = s.type; val hero = Slots.typeHero; if (t != null && hero != null) Box(Modifier.fillBleed()) { hero(t, s.friend) } }

/** Out over the page's own margins to both edges of the screen. */
internal fun Modifier.fillBleed(margin: Dp = Theme.margin.dp) = layout { m, c ->
    val w = c.maxWidth + (margin * 2).roundToPx(); val p = m.measure(c.copy(minWidth = w, maxWidth = w)); layout(c.maxWidth, p.height) { p.place(-margin.roundToPx(), 0) }
}

/** The server sends the first of the month to people who aren't friends, so it's read where the server is. */
private fun monthYear(d: java.time.Instant) = java.time.format.DateTimeFormatter.ofPattern("LLLL yyyy", java.util.Locale.forLanguageTag(L10n.language)).withZone(java.time.ZoneOffset.UTC).format(d)
/** "Followed by Priya and Arjun": people you follow who follow them. */
private fun followedBy(k: PersonPage.Known): String? {
    val n = k.people.map { FirstName.of(it.name) }; val more = k.count - n.size; val a = n.firstOrNull() ?: return null
    if (n.size == 1) return L("Followed by %@", a)
    return if (more > 0) L("Followed by %@, %@ and %lld more", a, n[1], more) else L("Followed by %@ and %@", a, n[1])
}

@Composable
private fun Header(friend: Friend, s: FriendSummary, page: PersonPage?, isFriend: Boolean) {
    val pages = LocalPages.current
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Avatar(friend, 72.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            FitText(friend.name, TypoStep.Title.style, Modifier.semantics { heading() }, Ember.ink, maxLines = 2)
            (page?.person?.username ?: friend.username)?.let { Text("@$it", style = Typo.secondary, color = Ember.ink2) }
            if (s.since != null && !s.partial) Text(L("On Chili since %@", monthYear(s.since)), style = Typo.secondary, color = Ember.ink2)
            page?.followedBy?.let(::followedBy)?.let { Text(it, style = Typo.secondary, color = Ember.ink2) }
            // "12 friends": opens their list when their account is public. Private: the number, and a lock saying why not.
            val n = s.friendCount
            if (page?.account == null && n != null && isFriend) {
                if (s.publicProfile) Row(Modifier.heightIn(min = 44.dp).pressable(feel = null) { pages.push(Route.FriendsOf(friend)) }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                    Text(L("%lld friends", n), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
                    Icon(sf("chevron.right"), null, Modifier.size(15.dp), tint = Ember.link)
                } else Column(Modifier.padding(top = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                    Text(L("%lld friends", n), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("lock.fill"), null, Modifier.size(14.dp), tint = Ember.ink2); Text(L("Private account"), style = Typo.footnote, color = Ember.ink2) }
                }
            }
        }
    }
}

/** Nothing to see until they say yes: what's closed, and what opens it. */
@Composable
private fun Locked(p: PersonPage, now: Relation) {
    Column(Modifier.fillMaxWidth().padding(top = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
        Icon(sf("lock.fill"), null, Modifier.padding(bottom = 4.dp).size(26.dp), tint = Ember.ink)
        Text(if (p.account == null) L("Only friends see their spots") else L("This account is private"), style = TypoStep.Group.style, color = Ember.ink)
        Text(if (now.youFollow == Relation.Step.Requested) L("You've asked. Their spots show up here when they say yes.") else if (p.account == null) L("Add them. When they say yes, you see each other's spots.") else L("Follow them to see their spots and verdicts."), style = Typo.body, color = Ember.ink2)
    }
}

@Composable
private fun Stats(s: FriendSummary) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.fillMaxWidth().emberSurface().padding(vertical = 16.dp), verticalAlignment = Alignment.CenterVertically) {
            listOf(s.spots to countLabel(L("%lld spots", s.spots)), s.cities to countLabel(L("%lld cities", s.cities)), s.monthSpots to L("this month")).forEachIndexed { i, (n, label) ->
                if (i > 0) Box(Modifier.size(1.dp, 34.dp).background(Ember.line))
                Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp), Alignment.CenterHorizontally) {
                    Text(whole(n), style = TypoStep.Section.style, color = Theme.ink)
                    Text(label, style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center)
                }
            }
        }
        if (s.partial) Text(L("From their latest posts"), Modifier.padding(bottom = 12.dp), style = Typo.footnote, color = Ember.ink2)
    }
}

@Composable
private fun CitiesRow(s: FriendSummary, city: String?, pick: (String?) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        SectionHeader(L("Cities"))
        LazyRow(Modifier.fillBleed(), contentPadding = PaddingValues(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(s.cityRows, key = { it.name }) { c ->
                val on = city == c.name; val ink = if (on) Ember.selectedText else Theme.ink; val flag = City.flag(c.country ?: "")
                Row(Modifier.pressable { pick(if (on) null else c.name) }.semantics { selected = on }.heightIn(min = 36.dp).background(if (on) Ember.selectedFill else Ember.solidGlass, Capsule).padding(horizontal = 12.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                    if (flag.isNotEmpty()) Text(flag, style = Typo.subheadline)
                    Text(locCity(c.name), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink)
                    Text(whole(c.spots), style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = if (on) ink.copy(alpha = 0.8f) else Ember.ink2)
                }
            }
        }
    }
}
private fun inCity(p: Place, city: String?) = city == null || p.cityKey == city || p.city == city

@Composable
private fun Recent(s: FriendSummary, city: String?, showAll: Boolean, more: () -> Unit) {
    val pages = LocalPages.current; val visits = s.visits.filter { inCity(it.place, city) }
    Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        SectionHeader(city?.let { L("Recent in %@", locCity(it)) } ?: L("Recent spots"))
        if (visits.isEmpty()) Text(if (city == null) L("Nothing logged yet.") else L("Nothing in %@ yet.", locCity(city)), style = Typo.secondary, color = Ember.ink2)
        else {
            Column(Modifier.fillMaxWidth().emberSurface().clip(corner(Theme.radius))) {
                (if (showAll) visits else visits.take(8)).forEachIndexed { i, v -> key(v.id) {
                    Lined(above = i > 0) { SwipeRow("profile-${v.id}", if (Store.visited(v.place)) emptyList() else listOf(iWantToGo(v))) { Box(Modifier.rowPress { pages.push(Route.TheirVisit(v)) }) { CompactVisitRow(v) } } }
                } }
            }
            if (visits.size > 8 && !showAll) Box(Modifier.heightIn(min = 44.dp).pressable(feel = null, action = more), Alignment.CenterStart) { Text(L("Show all %lld", visits.size), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) }
        }
    }
}

/** Framed on the picked city, or on their busiest one, so one trip abroad doesn't zoom out to the planet. */
@Composable
private fun TheirMap(s: FriendSummary, city: String?) {
    val all = remember(s.visits) { s.visits.distinctBy { it.place.id } }
    fun framing(): MapRegion {
        val main = all.filter { city != null && inCity(it.place, city) }.ifEmpty { all.groupBy { it.place.cityKey }.maxWithOrNull(compareBy<Map.Entry<String, List<FriendVisit>>> { it.value.size }.thenByDescending { it.key })?.value ?: all }
        val la = main.map { it.place.lat }; val lo = main.map { it.place.lng }
        val span = maxOf(la.max() - la.min(), lo.max() - lo.min()).times(1.5).coerceIn(0.04, 40.0)
        return MapRegion((la.max() + la.min()) / 2, (lo.max() + lo.min()) / 2, span, span)
    }
    val control = remember { AppleMapControl() }; val start = remember { framing() }
    LaunchedEffect(city) {
        // Only their latest visits come with the profile, so a city they logged a while ago may have none here: then go to the city itself.
        if (city != null && all.none { inCity(it.place, city) }) {
            val country = s.cityRows.firstOrNull { it.name == city }?.country ?: ""
            val at = control.geocode(if (country.isEmpty()) city else city + ", " + java.util.Locale("", country).getDisplayCountry(java.util.Locale.ENGLISH)) ?: return@LaunchedEffect
            control.show(MapRegion(at.lat, at.lng, 0.25, 0.25))
        } else control.show(framing())
    }
    Box(Modifier.fillMaxWidth().height(200.dp).clip(corner(Corner.card)).background(Ember.wash)) {
        AppleMap(all.map { v -> MapPin(v.id, v.place.lat, v.place.lng, PinFace.Been(v.place.experience), 30f, v.place.name, cluster = false) }.filter { p -> city == null || all.firstOrNull { it.id == p.id }?.let { inCity(it.place, city) } == true },
            LocalDark.current, Modifier.fillMaxSize(), control, start, topInset = 16.dp, still = true)
    }
}

@Composable
private fun BothBeen(friend: Friend, s: FriendSummary) {
    val pages = LocalPages.current; val total = maxOf(s.bothBeen.size, FriendProfiles.bothCount(friend) ?: 0)
    Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.weight(1f)) { SectionHeader(L("You've both been")) }
            if (total > 3) Box(Modifier.heightIn(min = 44.dp).pressable(feel = null) { pages.push(BothBeenPage(friend, s.bothBeen)) }, Alignment.Center) { Text(L("See all %lld", total), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) }
        }
        Column(Modifier.fillMaxWidth().emberSurface()) { s.bothBeen.take(3).forEachIndexed { i, b -> if (i > 0) Hairline(Modifier.padding(start = 16.dp)); BothBeenRow(friend, b) } }
    }
}

/** One place you've both been: both verdicts, and how often when it's more than once. */
@Composable
private fun BothBeenRow(friend: Friend, both: FriendProfile.Both) {
    val pages = LocalPages.current
    fun part(who: String, v: Int?, n: Int?): String? { val r = v?.let { x -> Rating.entries.firstOrNull { it.raw == x } } ?: return null; return "$who: ${r.word}" + if ((n ?: 0) > 1) " ×$n" else "" }
    val line = listOfNotNull(part(L("You"), both.mine, both.myVisits), part(FirstName.of(friend.name), both.theirs, both.theirVisits)).joinToString(", ")
    val place = remember(both) { both.place.place }
    Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(place)) }.padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        PlaceThumb(place, Modifier.size(44.dp), side = 44.dp, cornerRadius = 12f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(place.name, style = Typo.headline, color = Theme.ink, maxLines = 4); Text(line, style = Typo.secondary, color = Ember.ink2) }
        EmberChevron()
    }
}

/** Every place you've both been, searchable. */
@Composable
fun BothBeenList(friend: Friend, rows: List<FriendProfile.Both>) {
    var query by rememberSaveable { mutableStateOf("") }; val q = query.trim()
    val shown = if (q.isEmpty()) rows else rows.filter { b -> listOf(b.place.name, b.place.area, b.place.city, b.place.cuisine).any { it?.contains(q, true) == true } }
    ListPage(L("You've both been"), side = 16.dp, top = 16.dp, hidesTabBar = false, under = { SearchField(query, { query = it }, L("Search places"), Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp)) }) {
        // Words or rows, never an empty card with the words under it.
        if (shown.isEmpty()) item { Text(L("No matches."), Modifier.fillMaxWidth().padding(top = 32.dp), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center) }
        else item { Column(Modifier.fillMaxWidth().emberSurface()) { shown.forEachIndexed { i, b -> if (i > 0) Hairline(Modifier.padding(start = 16.dp)); BothBeenRow(friend, b) } } }
    }
}

// MARK: Taste match

/** A short chili band: both of you, the match counting up, a named verdict and a share button. */
@Composable
fun TasteMatchHero(friend: Friend, taste: FriendProfile.Taste, onShare: () -> Unit) {
    val a = if (taste.shared >= TasteMatch.threshold) taste.agreement else null
    val still = LocalReduceMotion.current; val feel = rememberFeel()
    var shown by remember(friend.id) { mutableIntStateOf(if (still || TasteMatch.hasCounted(friend.id)) a ?: 0 else 0) }
    LaunchedEffect(a) {
        if (a == null) return@LaunchedEffect
        if (still || TasteMatch.hasCounted(friend.id)) { shown = a; return@LaunchedEffect }
        TasteMatch.markCounted(friend.id); shown = 0; delay(250)
        try { for (i in 1..40) { delay(28); val t = i / 40.0; shown = Math.round(a * (1 - Math.pow(1 - t, 3.0))).toInt() } } finally { shown = a }
        feel(Feel.Medium)
    }
    val cream = Ember.cream
    val faces: @Composable () -> Unit = { OverlapRow(12.dp) { Box(Modifier.ringed(cream)) { MyFace(38.dp) }; Box(Modifier.ringed(cream)) { Avatar(friend, 38.dp) } } }
    Column(Modifier.fillMaxWidth().background(Color(0xFFB3202F), corner(Theme.radius)).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        if (a == null) Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            faces()
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(L("Taste match"), style = Typo.headline, color = cream)
                Text(L("%lld more places in common unlocks it", maxOf(1, TasteMatch.threshold - taste.shared)), style = Typo.subheadline, color = Color.White.copy(alpha = 0.82f))
            }
        } else {
            val v = TasteMatch.verdict(a)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                faces()
                Text(L("You and %@", FirstName.of(friend.name)), Modifier.weight(1f), style = Typo.headline, color = cream, maxLines = 1, overflow = TextOverflow.Ellipsis)
                SameInBothModes { IconCircle("square.and.arrow.up", L("Share your match"), size = 38.dp) { onShare() } }
            }
            Row(Modifier.clearAndSetSemantics { contentDescription = L("Taste match %lld percent. %@. From %lld places you've both been", a, v.name, taste.shared) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                // The final width holds the space, so the line doesn't jump while it counts.
                Box { Text("$a%", Modifier.alpha(0f), style = TypoStep.Hero.style, maxLines = 1); Text("$shown%", style = TypoStep.Hero.style, color = cream, maxLines = 1) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(v.name, style = TypoStep.Group.style, color = cream)
                    Text(L("Taste match, from %lld places you've both been", taste.shared), style = Typo.secondary, color = Color.White.copy(alpha = 0.78f))
                }
            }
        }
    }
}

/** The story card: 9:16, ember, initials only (never a photo of a person). */
@Composable
fun TasteShareCard(me: String, meHue: Double, friend: Friend, agreement: Int, loved: List<String>) {
    val v = TasteMatch.verdict(agreement)
    fun sf(size: Float, w: FontWeight = FontWeight.Normal) = Typo.body.copy(fontSize = size.sp, lineHeight = (size * 1.25f).sp, fontWeight = w)
    SameInBothModes {
        val cream = Ember.cream
        Column(Modifier.size(360.dp, 640.dp).background(Ember.emberLo).padding(24.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Image(androidx.compose.ui.res.painterResource(com.adityavaidya.chili.R.drawable.chili_logo), null, Modifier.size(28.dp).clip(corner(8f)), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                Text("chili", Modifier.weight(1f), style = Typo.fixedDisplay(20f), color = cream)
                Text(L("Taste match"), style = sf(15f, FontWeight.SemiBold), color = cream.copy(alpha = 0.85f))
            }
            Spacer(Modifier.weight(1f))
            OverlapRow(16.dp) { Box(Modifier.ringed(cream)) { Monogram(me.take(1).uppercase(), meHue, 62.dp) }; Box(Modifier.ringed(cream)) { Monogram(friend.initials.take(1), friend.hue, 62.dp) } }
            Text(L("%@ and %@", me, FirstName.of(friend.name)), Modifier.padding(top = 16.dp), style = Typo.fixedDisplay(28f), color = cream, maxLines = 2)
            FitText("$agreement%", Typo.fixedDisplay(150f), color = cream, minScale = 0.5f)
            FitText(v.name, Typo.fixedDisplay(40f), color = cream, minScale = 0.6f)
            Text(v.line, Modifier.padding(top = 8.dp), style = sf(17f), color = cream.copy(alpha = 0.85f))
            if (loved.isNotEmpty()) Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(8.dp)) {
                Text(L("Both obsessed"), style = sf(15f, FontWeight.SemiBold), color = cream.copy(alpha = 0.75f))
                loved.take(3).forEach { FitText(it, Typo.fixedDisplay(22f), color = cream) }
            }
            Spacer(Modifier.weight(1f))
            Box(Modifier.fillMaxWidth().height(1.dp).background(Color.White.copy(alpha = 0.2f)))
            Row(Modifier.padding(top = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Box(Modifier.background(Color.White, corner(9f)).padding(4.dp)) { QRCode(ShareLinks.appStore(ShareLinks.Source.ShareCard), Modifier.size(42.dp)) }
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(L("Find your taste match"), style = sf(15f, FontWeight.SemiBold), color = cream); Text(L("Chili on the App Store"), style = sf(13f), color = cream.copy(alpha = 0.8f)) }
            }
        }
    }
}
