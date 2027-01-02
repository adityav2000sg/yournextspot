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
import com.adityavaidya.chili.kit.map.*

/* The Friends tab (FriendsView.swift). */

/** A page only this tab opens is registered here, with the friends pages everyone can open. Once, when Chili starts. */
object FriendsSetup {
    fun start() {
        Destinations.show<Route.Person> { FriendProfileView(it.friend) }
        Destinations.show<Route.FriendsOf> { FriendsOfFriendView(it.friend) }
        Destinations.show<Route.Follows> { FollowListView(it.owner, it.followers) }
        Destinations.show<Route.Crew> { CrewView(it.id) }
        Destinations.show<AllFriendsPage> { AllFriendsView() }
        Destinations.show<RequestsPage> { RequestsView() }
        Destinations.show<ActivityPage> { ActivityView() }
        Destinations.show<FriendFeedPage> { FriendFeedView() }
        Destinations.show<BothBeenPage> { BothBeenList(it.friend, it.rows) }
        Destinations.show<Route.TheirVisit> { com.adityavaidya.chili.app.outings.FriendVisitView(it.visit) }
        Destinations.show<Route.Tab> { com.adityavaidya.chili.app.money.TabPage() }
        Destinations.show<com.adityavaidya.chili.app.money.TabPersonPage> { com.adityavaidya.chili.app.money.TabPersonView(it.key) }
        Destinations.show<com.adityavaidya.chili.app.money.MoneyPage> { com.adityavaidya.chili.app.money.MoneyView() }
        Destinations.show<Route.Chat> { com.adityavaidya.chili.app.chats.ChatView(it.friend) }
        Destinations.show<com.adityavaidya.chili.app.chats.ChatAt> { com.adityavaidya.chili.app.chats.ChatView(it.friend, it.card) }
        Destinations.show<com.adityavaidya.chili.app.chats.ChatsPage> { com.adityavaidya.chili.app.chats.ChatsView() }
        Chats.offerFace = com.adityavaidya.chili.app.chats.ShareRowFaces::offer; Chats.forgetFace = com.adityavaidya.chili.app.chats.ShareRowFaces::forget
        com.adityavaidya.chili.app.spots.SpotsParts.faces = { com.adityavaidya.chili.app.outings.VisitFaces(it) }
        com.adityavaidya.chili.app.place.TableBooking.info = { p -> PlaceInfoStore.info(p).let { it?.website to it?.phone } }
        ReelInbox.take = com.adityavaidya.chili.app.chats.ShareIn::take
        Links.chatHeaders = ChatCountry::headers
        com.adityavaidya.chili.app.place.PlaceDoors.send = { com.adityavaidya.chili.app.chats.ChatStage.sending = it }
        FriendsParts.all.add(FriendsPart({ TabStore.people.isNotEmpty() }, { TabStore.load() }) { com.adityavaidya.chili.app.money.TabRow() })
        FriendsParts.all.add(0, FriendsPart({ com.adityavaidya.chili.app.past.PastLinks.open.isNotEmpty() }, { com.adityavaidya.chili.app.past.PastLinks.load(true) }) { com.adityavaidya.chili.app.past.PastVisitsRow() })
        OutingStore.reveal = com.adityavaidya.chili.app.outings.Reveal::offer
        Links.followsDrop = Follows::drop
        Links.followsLoadRequests = { Follows.loadRequests() }
        Links.friendGone = { Leaderboards.drop(it); Chats.drop(it); Social.drop(it) }
        Links.afterBlock = { FriendProfiles.reset(); Social.refresh() }
        Links.activityLoad = { ActivityStore.load() }
        Links.rememberServerIds = Reactions::rememberServerIds
        Links.feedArrived = Reactions::feedArrived
        Links.inviteWaitingClear = { InviteWaiting.clear(it) }
        Links.seedDemo = { Sample.load() }
        // Sign-out: nothing about the last person's friends stays for the next one.
        Account.onWipe { Follows.reset(); FriendProfiles.reset(); ActivityStore.reset(); Leaderboards.reset(); Reactions.reset(); Social.reset(); Crews.reset(); OutingStore.reset(); TabStore.reset(); DwellLog.reset(); WaitingAnswers.reset(); Chats.reset(it); TasteTwins.reset(); ReelInbox.reset() }
        Account.onBack { Chats.back(it) }
    }
}

@Composable
fun FriendsView() {
    val stack = LocalPages.current; val scope = rememberCoroutineScope()
    var profile by remember { mutableStateOf(false) }; var adding by remember { mutableStateOf(false) }; var crew by remember { mutableStateOf(false) }
    var coding by remember { mutableStateOf(false) }; var code by remember { mutableStateOf("") }
    val ask = remember { FriendQuestions() }
    val friends = Store.friends; val signedIn = Session.signedIn || AppConfig.demo
    val followsMore = Follows.on && (Session.user?.followingCount ?: 0) > friends.size
    LaunchedEffect(friends.map { it.id }) { Chats.load(); FriendProfiles.loadAll(friends) }
    LaunchedEffect(signedIn) { if (signedIn) { Links.activityLoad(); Links.followsLoadRequests(); Social.refresh(); com.adityavaidya.chili.app.past.PastLinks.load() } }
    FriendsLinks(stack)
    val invite = rememberInvite()
    val margin = Modifier.padding(horizontal = Theme.margin.dp)
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
        PullToRefresh({
            // All at once: one after the other kept the spinner going for as long as you have friends.
            coroutineScope {
                launch { ActivityStore.load(force = true) }; launch { Chats.load(force = true) }; launch { Social.refresh() }; launch { Crews.load() }
                launch { Leaderboards.load(BoardPeriod.of(com.adityavaidya.chili.ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getString("leaderboard.period", null)), force = true) }
                launch { FriendsParts.all.forEach { it.refresh() } }
                Store.pullFriends(); FriendProfiles.loadAll(Store.friends, force = true)
            }
        }, Modifier.fillMaxSize(), top) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(top = top, bottom = 120.dp)) {
                Row(margin.fillMaxWidth().padding(top = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    FitText(L("Friends"), TypoStep.Large.style, Modifier.weight(1f).semantics { heading() }, Ember.ink, 0.6f)
                    if (signedIn) { ActivityButton(); IconCircle("plus", L("Add friends"), size = 44.dp, ember = true) { adding = true } }
                }
                if (!signedIn) { FriendsEmpty(L("Add your friends"), L("Sign in to swap spots with friends."), margin.padding(top = 24.dp), button = L("Sign in")) { profile = true }; return@Column }
                // Chats first: one row, always in the same place. What's said is behind it, not on people's own rows.
                if (Chats.isOn && (friends.isNotEmpty() || Chats.crews.isNotEmpty())) com.adityavaidya.chili.app.chats.ChatsRow(margin.padding(top = 12.dp))
                UsernameCard(margin.padding(top = 24.dp))
                if (Store.incoming.isNotEmpty() || Store.outgoing.isNotEmpty() || Follows.asking.isNotEmpty()) RequestsCard(margin.padding(top = 24.dp)) { stack.push(Route.Person(it)) }
                when {
                    friends.isEmpty() && Store.friendsLoadFailed -> LoadFailedRow(margin.padding(top = 24.dp), L("Couldn't load your friends.")) { Store.pullFriends() }
                    // Not known yet, on a new phone say: "Nobody here" would be wrong to someone with eleven friends.
                    friends.isEmpty() && !Store.friendsLoaded && !AppConfig.demo -> {
                        Box(Modifier.fillMaxWidth().padding(top = 24.dp).height(160.dp), Alignment.Center) { Spinner() }
                        LaunchedEffect(Unit) { delay(6000); if (!Store.friendsLoaded && !Store.friendsLoadFailed) Store.pullFriends() }
                    }
                    friends.isEmpty() -> {
                        Slots.critics?.let { Box(margin.padding(top = 24.dp)) { it() } }
                        FriendsEmpty(L("Know someone already?"), L("Send them your invite link and swap spots."), margin.padding(top = 32.dp), TypoStep.Section, L("Send your invite"), "square.and.arrow.up", invite)
                        if (followsMore) Box(margin.padding(top = 32.dp)) { FeedRow() }
                        CrewsSection(margin.padding(top = 32.dp)) { crew = true }
                        ClinkEntry(margin.padding(top = 24.dp)) { Clinking.open = true }
                    }
                    else -> {
                        // Everyone once, ranked, with what they did last.
                        FriendsRanking(ask, margin.padding(top = 12.dp)) { f ->
                            val first = FirstName.of(f.name)
                            buildList {
                                add(MenuItem(L("See %@'s profile", first), "person.crop.circle") { stack.push(Route.Person(f)) })
                                if (Chats.isOn) add(MenuItem(L("Message %@", first), "bubble.left") { stack.push(Route.Chat(f)) })
                                Store.friendVisits.filter { it.friend.id == f.id }.maxByOrNull { it.createdAt }?.let { v -> add(MenuItem(L("%@'s take on %@", first, v.place.name), "text.bubble") { stack.push(Route.TheirVisit(v)) }) }
                                add(muteItem(f))
                                add(MenuItem(L("Report"), "flag") { ask.reporting = f })
                                add(MenuItem(if (Follows.on) L("Unfollow") else L("Remove friend"), "person.badge.minus", destructive = true) { ask.removing = f })
                                add(MenuItem(L("Block"), "hand.raised", destructive = true) { ask.blocking = f })
                            }
                        }
                        ClinkEntry(margin.padding(top = 24.dp)) { Clinking.open = true }
                        val feed = Store.friendVisits.isNotEmpty() || followsMore; val rows = FriendsParts.all.filter { it.shows() }
                        Column(margin.padding(top = 12.dp)) {
                            // Past visits to link, and your tab: only while there's something in them.
                            rows.forEachIndexed { i, p -> p.row(); if (feed || i < rows.size - 1) Hairline() }
                            if (feed) FeedRow()
                        }
                        CrewsSection(margin.padding(top = 32.dp)) { crew = true }
                        BothWantSection(Modifier.padding(top = 32.dp))
                    }
                }
                InviteLadderCard(margin.padding(top = 24.dp))
                Slots.showdownEntry?.let { Box(margin.padding(top = 24.dp)) { it { coding = true } } }
            }
        }
        // Nothing scrolls under the clock.
        Box(Modifier.fillMaxWidth().height(top).background(Theme.ground))
    }
    Slots.profile?.let { p -> Sheet(profile, { profile = false }) { p() } }
    CrewCreateSheet(crew, { crew = false }) { stack.push(Route.Crew(it)) }
    AddFriendsSheet(adding) { adding = false }
    ClinkCover()
    Alert(coding, { coding = false }, L("Join a Showdown"), L("Type the code from whoever started it."), listOf(DialogButton(L("Cancel"), ButtonKind.Cancel) { code = "" }, DialogButton(L("Join")) { val c = code; code = ""; if (c.isNotEmpty()) Slots.showdownJoin?.invoke(c) })) {
        BoxField(code, { code = it }, L("Game code"), caps = KeyboardCapitalization.Characters, correct = false)
    }
}

/** Rows on Friends that come and go: past visits to link, and your tab. Each brings its own. */
class FriendsPart(val shows: () -> Boolean, val refresh: suspend () -> Unit, val row: @Composable () -> Unit)
object FriendsParts { val all = mutableListOf<FriendsPart>() }

@Composable
private fun FeedRow() {
    val pages = LocalPages.current
    Box(Modifier.rowPress { pages.push(FriendFeedPage) }) { PlainRowLabel(if (Follows.on) L("Everyone you follow") else L("Everything from friends"), L("Where they've been, as they log it")) }
}

/** Whatever a notification or another tab asked Friends to open. */
@Composable
private fun FriendsLinks(stack: PageStack) {
    val r = AppRouter
    LaunchedEffect(r.openChat) { val f = r.openChat ?: return@LaunchedEffect; r.openChat = null; if (Chats.isOn && Chats.onScreen != f.id) stack.push(Route.Chat(Store.friends.firstOrNull { it.id == f.id } ?: f)) }
    LaunchedEffect(r.openCrew) { val id = r.openCrew ?: return@LaunchedEffect; r.openCrew = null; stack.push(Route.Crew(id)) }
    LaunchedEffect(r.openTab) { if (r.openTab) { r.openTab = false; stack.push(Route.Tab) } }
    LaunchedEffect(r.openPerson) { val p = r.openPerson ?: return@LaunchedEffect; r.openPerson = null; stack.push(Route.Person(Store.friends.firstOrNull { it.id == p.id } ?: p)) }
    LaunchedEffect(r.openActivity) { if (r.openActivity) { r.openActivity = false; stack.push(ActivityPage) } }
    LaunchedEffect(r.openRequests) { if (r.openRequests) { r.openRequests = false; stack.set(RequestsPage) } }
    LaunchedEffect(r.openFriendVisit) { val v = r.openFriendVisit ?: return@LaunchedEffect; r.openFriendVisit = null; stack.push(Route.TheirVisit(v)) }
    SheetFor(r.openJoined, { r.openJoined = null }, if (Store.friends.any { it.id == r.openJoined?.id }) Detent.Large else Detent.Snug) { JoinedCard(it) { r.openJoined = null } }
}

/** Someone from your contacts just joined: their face, and Add. Already friends opens their Passport instead. */
@Composable
private fun ColumnScope.JoinedCard(j: AppRouter.Joined, close: () -> Unit) {
    val already = Store.friends.firstOrNull { it.id == j.id }
    if (already != null) { SheetPages(remember { PageStack() }) { FriendProfileView(already) }; return }
    val who = Friend(j.id, j.name.ifEmpty { L("Someone you know") })
    var state by remember { mutableStateOf<String?>(null) }; var sending by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
        CloseButton(action = close)
        Avatar(who, 84.dp)
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("%@ just joined Chili", who.name), style = TypoStep.Title.style, color = Ember.ink)
            Text(if (Follows.on) L("They're in your contacts. Follow them and see where they've been eating.") else L("They're in your contacts. Add them and see where they've been eating."), style = Typo.body, color = Ember.ink2)
        }
        @Composable fun done(t: String) = Row(Modifier.heightIn(min = 50.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf("checkmark"), null, Modifier.size(20.dp), tint = Ember.ink); Text(t, style = Typo.headline, color = Ember.ink) }
        when (state) {
            "requested" -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { RequestedButton(who) { state = null }; Text(L("They get your request and say yes."), style = Typo.secondary, color = Ember.ink2) }
            "following" -> done(L("You follow them now."))
            "friends" -> done(L("You're friends now."))
            else -> EmberButton(if (sending) L("Adding…") else if (Follows.on) L("Follow %@", who.name) else L("Add %@", who.name), enabled = !sending) {
                if (AppConfig.demo) { state = "requested"; return@EmberButton }
                sending = true
                Store.scope.launch {
                    if (Follows.on) Follows.follow(who)?.let { state = if (it.friends) "friends" else if (it.youFollow == Relation.Step.Following) "following" else "requested" }
                    else Store.requestFriend(who.id)?.let { state = if (it == "friends") "friends" else "requested" }
                    sending = false
                }
            }
        }
    }
}

/** Signed out or no friends yet: a poster line and one ember button. No box. */
@Composable
fun FriendsEmpty(title: String, text: String, modifier: Modifier = Modifier, step: TypoStep = TypoStep.Large, button: String? = null, icon: String? = null, action: () -> Unit = {}) {
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
        Poster(title, step = step)
        Text(text, style = Typo.body, color = Ember.ink2)
        if (button != null) EmberButton(button, Modifier.padding(top = 4.dp), icon = icon, action = action)
    }
}
