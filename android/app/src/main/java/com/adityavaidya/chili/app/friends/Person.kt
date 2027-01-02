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
import androidx.compose.ui.layout.onSizeChanged
import com.adityavaidya.chili.app.passport.noHeight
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
    // Their big name has gone under the bar: the bar says it from there.
    val pastName by remember { derivedStateOf { list.firstVisibleItemIndex > 0 || list.firstVisibleItemScrollOffset > 340 } }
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
    // Why you match, then where they go. Somebody you're only looking at: where they go first, and the match once there is one.
    val matchPart: LazyListScope.() -> Unit = { if (match != null) item(key = "match") { TasteMatchPart(friend, match, s.bothBeen, Modifier.padding(top = 8.dp), shareMatch) } }
    val passport: LazyListScope.() -> Unit = {
        if (isFriend) matchPart()
        // Their numbers, their cities, the map and their latest, as one part.
        item(key = "places") { Column(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(16.dp)) {
            Text(L("Where %@ goes", first), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
            if (s.visits.isEmpty()) Text(L("Nothing logged yet."), style = Typo.body, color = Ember.ink2)
            else { Stats(s); if (com.adityavaidya.chili.kit.map.MapKitToken.on != false) TheirMap(s, city, first); if (s.cityRows.size > 1) CitiesRow(s, city) { city = it; showAll = false }; Recent(s, city, showAll) { showAll = true } }
        } }
        if (!isFriend && agreed != null) matchPart()
    }
    val hidden: LazyListScope.() -> Unit = { item { ProfileNote(L("Keeps their visits to themselves.")) } }

    HideTabBar()
    // The type's art runs from behind the status bar, so the bar lies over the page and gets its ground once the name has gone.
    val over = WindowInsets.statusBars.asPaddingValues().calculateTopPadding() + 52.dp; val foot = WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding()
    val solid by androidx.compose.animation.core.animateFloatAsState(if (pastName) 1f else 0f, Weight.fade(), label = "bar")
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
    PullToRefresh({ load(force = true) }, Modifier.fillMaxSize(), over) { LazyColumn(Modifier.fillMaxSize(), list, PaddingValues(Theme.margin.dp, over, Theme.margin.dp, 32.dp + foot), verticalArrangement = Arrangement.spacedBy(24.dp)) {
        item { Header(friend, s, page, isFriend, over) }
        if (Follows.on) when {
            // Everything under their name, for anyone at all: friend, follower, or somebody you've just found.
            friend.id in FriendProfiles.gone -> item { ProfileNote(L("This person isn't on Chili any more.")) }
            page != null -> {
                val now = Follows.relation(friend.id) ?: page.relation
                val a = page.followerCount; val b = page.followingCount
                if (page.account != null && a != null && b != null) item { FollowNumbers(friend, a, b, if (page.open) null else page.spots, page.listsOpen) }
                if (now.followsYou == Relation.Step.Requested) item {
                    // The same cross and tick as in Requests, right where you decide who they are.
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Text(L("%@ wants to follow you", first), Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
                        fun answer(yes: Boolean) { Store.scope.launch { Follows.answer(friend, yes); load() } }
                        YesNoButton(false, L("Not now, %@", friend.name)) { answer(false) }
                        YesNoButton(true, L("Accept %@", friend.name)) { answer(true) }
                    }
                }
                item { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
                    if (isFriend && Chats.isOn) com.adityavaidya.chili.app.chats.MessageButton(friend, Modifier.weight(1f))
                    FollowButton(friend, Modifier.weight(1f), chosen = page.account != null, last = page.relation, height = 52.dp, wide = true, changed = again)
                } }
                if (isFriend || page.open) { if (s.sharing) passport() else hidden() } else item { Locked(page, now) }
            }
            // Friends are kept on this phone, so there's something to show while it loads, or with no connection.
            isFriend -> { if (Chats.isOn) item { com.adityavaidya.chili.app.chats.MessageButton(friend) }; if (s.sharing) passport() else hidden() }
            failed -> item { LoadFailedRow { load() } }
            else -> item { WaitingHere(Modifier.padding(top = 48.dp)) }
        } else if (!isFriend && (Store.friends.isNotEmpty() || Store.friendsLoaded)) {
            if (Store.incoming.any { it.id == friend.id }) {
                item { ProfileNote(L("%@ wants to be friends. Say yes and you'll see each other's spots.", first)) }
                item { EmberButton(L("Accept"), icon = "checkmark") { Store.scope.launch { Store.acceptRequest(friend) } } }
            } else if (Store.outgoing.any { it.id == friend.id }) {
                item { ProfileNote(L("You've asked to be friends. Their spots show up here when they say yes.")) }
                item { RequestedButton(friend) }
            } else item { ProfileNote(L("You're not friends any more, so their spots are hidden.")) }
        } else if (!s.sharing) hidden() else { if (Chats.isOn) item { com.adityavaidya.chili.app.chats.MessageButton(friend) }; passport() }
    } }
    PageBar(if (pastName) friend.name else "", Modifier.background(Theme.ground.copy(alpha = solid)), ground = false) {
        if (isFriend || page != null) TapMenu(buildList {
            if (page != null && !isFriend) {
                if (page.relation.youFollow == Relation.Step.Following) add(MenuItem(if (page.muted == true) L("Unmute") else L("Mute"), if (page.muted == true) "bell" else "bell.slash") { Store.scope.launch { Store.setMuted(friend, page.muted != true); load() } })
            } else add(muteItem(friend))
            if (Follows.on && Follows.relation(friend.id)?.followsYou == Relation.Step.Following) add(MenuItem(L("Remove follower"), "person.badge.minus") { removing = true })
            add(MenuItem(L("Report"), "flag") { reporting = true })
            add(MenuItem(L("Block"), "hand.raised", destructive = true) { blocking = true })
        }, L("More for %@", friend.name)) { IconCircleLabel("ellipsis", 44.dp) }
    }
    }
    Choice(reporting, { reporting = false }, L("What's wrong with %@'s account?", friend.name), buttons = reportButtons { r -> Store.scope.launch { Store.report(null, friend, r) } })
    Choice(blocking, { blocking = false }, if (isFriend) L("Block %@? You'll stop being friends and won't see each other's visits.", friend.name) else L("Block %@? You won't see each other on Chili.", friend.name),
        buttons = listOf(DialogButton(L("Block"), ButtonKind.Destructive) { Store.block(friend); pages.pop() }))
    Choice(removing, { removing = false }, L("Remove %@ as a follower?", first), if (isFriend) L("You'll stop being friends. They aren't told.") else L("They aren't told."),
        listOf(DialogButton(L("Remove"), ButtonKind.Destructive) { Store.scope.launch { Follows.remove(friend, page?.account); load() } }))
}

@Composable internal fun ProfileNote(t: String) { Text(t, Modifier.fillMaxWidth(), style = Typo.body, color = Ember.ink2) }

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

/** Who they are: their face, their name, and their eating type with its own art behind it, as on your Passport. `over`: how far under the top of the screen this starts. */
@Composable
private fun Header(friend: Friend, s: FriendSummary, page: PersonPage?, isFriend: Boolean, over: Dp) {
    val pages = LocalPages.current; val t = s.type; val card = remember(t) { t?.card.read<com.adityavaidya.chili.app.passport.Archetype.Card>() }
    Box(Modifier.fillMaxWidth()) {
        // From behind the status bar, edge to edge: nothing cuts the art but the screen.
        if (t != null) com.adityavaidya.chili.app.passport.TypeBackdrop(t.key, card, 460.dp, Modifier.noHeight(maxOf(over, 122.dp)).fillBleed())
        CompositionLocalProvider(LocalDark provides if (t == null) LocalDark.current else com.adityavaidya.chili.app.passport.typeArtDark(card)) { Column(Modifier.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(16.dp)) {
            Avatar(friend, 88.dp)
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                FullName(friend.name, Modifier.semantics { heading() }, step = TypoStep.Large)
                (page?.person?.username ?: friend.username)?.let { Text("@$it", style = Typo.body, color = Ember.ink2) }
            }
            if (t != null) Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                Text(loc(t.name), style = TypoStep.Group.style, color = Ember.ink)
                Text(L("%@'s eating type", FirstName.of(friend.name)), style = Typo.subheadline, color = Ember.ink2)
            }
            val since = s.since?.takeIf { !s.partial }; val by = page?.followedBy?.let(::followedBy); val n = s.friendCount.takeIf { page?.account == null && isFriend }
            if (since != null || by != null || n != null) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                since?.let { Text(L("On Chili since %@", monthYear(it)), style = Typo.subheadline, color = Ember.ink2) }
                by?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
            // "12 friends": opens their list when their account is public. Private: the number, and a lock saying why not.
            if (n != null) {
                if (s.publicProfile) Row(Modifier.heightIn(min = 44.dp).pressable(feel = null) { pages.push(Route.FriendsOf(friend)) }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                    Text(L("%lld friends", n), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
                    Icon(sf("chevron.right"), null, Modifier.size(15.dp), tint = Ember.link)
                } else Column(Modifier.padding(top = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                    Text(L("%lld friends", n), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("lock.fill"), null, Modifier.size(14.dp), tint = Ember.ink2); Text(L("Private account"), style = Typo.footnote, color = Ember.ink2) }
                }
            }
            }
        } }
    }
}
private inline fun <reified T> JsonElement?.read(): T? = this?.let { runCatching { Api.json.decodeFromJsonElement<T>(it) }.getOrNull() }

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
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            listOfNotNull(s.spots to countLabel(L("%lld spots", s.spots)), s.cities to countLabel(L("%lld cities", s.cities)), (s.monthSpots to L("this month")).takeIf { s.monthSpots > 0 }).forEachIndexed { i, (n, label) ->
                if (i > 0) Box(Modifier.size(1.dp, 40.dp).background(Ember.line))
                Column(Modifier.weight(1f).padding(start = if (i > 0) 16.dp else 0.dp).semantics(mergeDescendants = true) {}) { Text(whole(n), style = TypoStep.Title.style, color = Ember.ink); Text(label, style = Typo.subheadline, color = Ember.ink2) }
            }
        }
        if (s.partial) Text(L("From their latest visits"), style = Typo.footnote, color = Ember.ink2)
    }
}

@Composable
private fun CitiesRow(s: FriendSummary, city: String?, pick: (String?) -> Unit) {
        LazyRow(Modifier.fillBleed(), contentPadding = PaddingValues(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            items(s.cityRows, key = { it.name }) { c ->
                val on = city == c.name; val ink = if (on) Ember.selectedText else Theme.ink;
                Row(Modifier.pressable { pick(if (on) null else c.name) }.semantics { selected = on }.heightIn(min = 44.dp).background(if (on) Ember.selectedFill else Ember.wash, Capsule).padding(horizontal = 16.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                    Text(locCity(c.name), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink)
                    Text(whole(c.spots), style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = if (on) ink.copy(alpha = 0.8f) else Ember.ink2)
                }
            }
        }
}
private fun inCity(p: Place, city: String?) = city == null || p.cityKey == city || p.city == city

@Composable
private fun Recent(s: FriendSummary, city: String?, showAll: Boolean, more: () -> Unit) {
    val pages = LocalPages.current; val visits = s.visits.filter { inCity(it.place, city) }.sortedByDescending { it.visitDate }
    Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        Text(city?.let { L("Recent in %@", locCity(it)) } ?: L("Recent spots"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        if (visits.isEmpty()) Text(if (city == null) L("Nothing logged yet.") else L("Nothing in %@ yet.", locCity(city)), style = Typo.secondary, color = Ember.ink2)
        else {
            Column(Modifier.fillMaxWidth()) {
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
private fun TheirMap(s: FriendSummary, city: String?, first: String) {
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
    com.adityavaidya.chili.app.map.OpensWhole(L("Where %@ goes", first), remember(all) { all.map { v -> com.adityavaidya.chili.app.map.WholePin(v.place, listOf(v.rating.word, v.`when`).filter { it.isNotEmpty() }.joinToString(", "), Route.TheirVisit(v)) } }, { framing() },
        Modifier.fillMaxWidth().height(200.dp).clip(corner(Corner.card)).background(Ember.wash)) {
        AppleMap(all.map { v -> MapPin(v.id, v.place.lat, v.place.lng, PinFace.Been(v.place.experience), 30f, v.place.name, cluster = false) }.filter { p -> city == null || all.firstOrNull { it.id == p.id }?.let { inCity(it.place, city) } == true },
            LocalDark.current, Modifier.fillMaxSize(), control, start, topInset = 16.dp, still = true)
    }
}

/** One place you've both been: whose verdict is which, each beside its mark, and how often when it's more than once. */
@Composable
private fun BothBeenRow(friend: Friend, both: FriendProfile.Both) {
    val pages = LocalPages.current; val place = remember(both) { both.place.place }
    @Composable fun verdict(who: String, v: Int?, n: Int?) { val r = v?.let { x -> Rating.entries.firstOrNull { it.raw == x } } ?: return
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { RatingMark(r, 18.dp); Text("$who: " + if ((n ?: 0) > 1) L("%@, %lld visits", r.word, n!!) else r.word, style = Typo.subheadline, color = Ember.ink2) } }
    Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(place)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(place.name, style = Typo.headline, color = Theme.ink); verdict(L("You"), both.mine, both.myVisits); verdict(FirstName.of(friend.name), both.theirs, both.theirVisits) }
        EmberChevron()
    }
}

/** Every place you've both been, searchable. */
@Composable
fun BothBeenList(friend: Friend, rows: List<FriendProfile.Both>) {
    var query by rememberSaveable { mutableStateOf("") }; val q = query.trim()
    val shown = if (q.isEmpty()) rows else rows.filter { b -> listOf(b.place.name, b.place.area, b.place.city, b.place.cuisine).any { it?.contains(q, true) == true } }
    ListPage(L("You've both been"), top = 12.dp, hidesTabBar = false, under = { SearchField(query, { query = it }, L("Search places"), Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp)) }) {
        // Words or rows, never an empty card with the words under it.
        if (shown.isEmpty()) item { Text(L("No matches."), Modifier.fillMaxWidth().padding(top = 32.dp), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center) }
        else itemsIndexed(shown) { i, b -> Lined(above = i > 0) { BothBeenRow(friend, b) } }
    }
}

// MARK: Taste match

/**
 * Why you match, straight on the page: the number, what it counts, the places you both love, where you disagree, and at most two things the
 * count shows about the two of you. Under three places in common, the ones there are and how many it takes. `both`: loved first.
 */
@Composable
fun TasteMatchPart(friend: Friend, taste: FriendProfile.Taste, both: List<FriendProfile.Both>, modifier: Modifier = Modifier, onShare: () -> Unit) {
    // The number and the lines under it always count the same places, or the lines stay away.
    val rated = remember(both, taste.shared) { both.filter { it.mine != null && it.theirs != null }.let { if (it.size == taste.shared) it else emptyList() } }
    val a = taste.agreement.takeIf { taste.shared >= TasteMatch.threshold }; val them = FirstName.of(friend.name); val pages = LocalPages.current
    val still = LocalReduceMotion.current; val feel = rememberFeel()
    var shown by remember(friend.id) { mutableIntStateOf(if (still || TasteMatch.hasCounted(friend.id)) a ?: 0 else 0) }
    LaunchedEffect(a) {
        if (a == null) return@LaunchedEffect
        if (still || TasteMatch.hasCounted(friend.id)) { shown = a; return@LaunchedEffect }
        TasteMatch.markCounted(friend.id); shown = 0; delay(250)
        try { for (i in 1..40) { delay(28); val t = i / 40.0; shown = Math.round(a * (1 - Math.pow(1 - t, 3.0))).toInt() } } finally { shown = a }
        feel(Feel.Medium)
    }
    if (a == null) { Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Text(L("You and %@", them), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        if (taste.shared == 0) Text(L("No places in common yet."), style = Typo.body, color = Ember.ink)
        if (rated.isNotEmpty()) Column { rated.forEachIndexed { i, b -> Lined(below = i < rated.size - 1) { BothBeenRow(friend, b) } } }
        Text(L("After %lld places in common, you see how alike your taste is.", TasteMatch.threshold), style = Typo.subheadline, color = Ember.ink2)
    }; return }
    val v = TasteMatch.verdict(a)
    val t = remember(rated) { TasteTalk(rated.map { TasteTalk.Row(it.place.name, it.place.experience.raw, it.mine ?: 0, it.theirs ?: 0, it.myVisits ?: 1, it.theirVisits ?: 1) }) }
    val loved = t.loved.take(4); val apart = t.apart.take(3)
    @Composable fun title(s: String) = Text(s, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(24.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(L("You and %@", them), Modifier.weight(1f).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
                IconCircle("square.and.arrow.up", L("Share your match"), size = 44.dp) { onShare() }
            }
            Row(Modifier.clearAndSetSemantics { contentDescription = L("Taste match %lld percent. %@. From %lld places you've both been", a, v.name, taste.shared) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                // The final width holds the space, so the line doesn't jump while it counts.
                val d = LocalDensity.current; val big = TypoStep.Poster.style.copy(fontFeatureSettings = "tnum")
                CompositionLocalProvider(LocalDensity provides Density(d.density, minOf(d.fontScale, 1.1f))) { Box { Text("$a%", Modifier.alpha(0f), style = big, maxLines = 1, softWrap = false); Text("$shown%", style = big, color = Ember.ember, maxLines = 1, softWrap = false) } }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(v.name, style = TypoStep.Group.style, color = Ember.ink)
                    Text(if (rated.isEmpty()) L("Taste match, from %lld places you've both been", taste.shared) else if (t.same == taste.shared) L("Same verdict at all %lld places you've both been", taste.shared)
                        else if (t.same > 0 && t.close > 0) L("Of %lld places you've both been, %lld got the same verdict and %lld a close one", taste.shared, t.same, t.close) else L("Same verdict at %lld of the %lld places you've both been", t.same, taste.shared),
                        style = Typo.subheadline, color = Ember.ink2)
                }
            }
        }
        if (loved.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { title(if (t.bothObsessed) L("You both love") else L("You'd both go back to"))
            Pairs(loved) { i, tall, m -> val p = remember(rated[i]) { rated[i].place.place }
                com.adityavaidya.chili.app.passport.SpotTile(p, m.pressable { pages.push(Route.Place(p)) }, line = rated[i].place.city?.let(::locCity), height = maxOf(180.dp, tall), step = TypoStep.Group) } }
        if (apart.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { title(L("Where you disagree"))
            t.lines.firstOrNull { it is TasteTalk.Line.Harder }?.let { Text(tasteWords(it, them).second, style = Typo.subheadline, color = Ember.ink2) }
            Column { apart.forEach { i -> key(i) { Lined(below = i != apart.last()) { BothBeenRow(friend, rated[i]) } } } } }
        t.lines.filter { apart.isEmpty() || it !is TasteTalk.Line.Harder }.forEach { l -> val (big, small) = tasteWords(l, them)
            Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) { Text(big, style = TypoStep.Group.style, color = Ember.ink); Text(small, style = Typo.subheadline, color = Ember.ink2) } }
        if (rated.size > loved.size + apart.size) TextLink(L("All %lld places you've both been", rated.size)) { pages.push(BothBeenPage(friend, rated)) }
    }
}

private fun tasteWords(l: TasteTalk.Line, them: String): Pair<String, String> = when (l) {
    is TasteTalk.Line.Harder -> (if (l.me) L("You're harder to please") else L("%@ is harder to please", them)) to
        (if (l.times == l.of) (if (l.me) L("Every time your verdicts differ, yours is the lower one.") else L("Every time your verdicts differ, %@'s is the lower one.", them))
        else if (l.me) L("Your verdict is the lower one at %lld of the %lld places where they differ.", l.times, l.of) else L("%@'s verdict is the lower one at %lld of the %lld places where they differ.", them, l.times, l.of))
    is TasteTalk.Line.Kinds -> { val a = Experience.of(l.best); val b = Experience.of(l.worst)
        when (a) { Experience.Restaurant -> L("You agree most on restaurants"); Experience.Coffee -> L("You agree most on cafés"); Experience.Bar -> L("You agree most on bars") } to
            L("%@: same verdict at %lld of %lld. %@: %lld of %lld.", a.title, l.same, l.of, b.title, l.worstSame, l.worstOf) }
    is TasteTalk.Line.Regular -> L("%@ goes to %@ a lot", them, l.name) to L("%lld visits to your %lld.", l.theirs, l.mine)
}

/** Two by two, each pair as tall as the taller one, and one left over takes the whole width. One above the other at the largest text sizes. */
@Composable
private fun <T> Pairs(items: List<T>, tile: @Composable (T, tall: Dp, Modifier) -> Unit) {
    val d = LocalDensity.current; val across = if (d.fontScale >= 1.6f) 1 else 2
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { items.chunked(across).forEach { two -> key(two.first()) {
        var tall by remember(two) { mutableIntStateOf(0) }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { two.forEach { i -> key(i) { tile(i, with(d) { tall.toDp() }, Modifier.weight(1f).onSizeChanged { if (it.height > tall) tall = it.height }) } } }
    } } }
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
