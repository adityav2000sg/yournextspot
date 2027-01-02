package com.adityavaidya.chili.app.friends

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.AccountWords
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.FirstName
import com.adityavaidya.chili.core.Follows
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.PersonCard
import com.adityavaidya.chili.core.Relation
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.field
import com.adityavaidya.chili.core.int
import com.adityavaidya.chili.core.lossyList
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.ListPage
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.nav.rememberFeel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import java.text.NumberFormat

// Following people (Follows.swift): the button, the rows and the lists.

internal fun whole(n: Int): String = NumberFormat.getIntegerInstance().format(n)
/** "12 spots" without its number (countLabel). */
internal fun countLabel(phrase: String): String = phrase.dropWhile { !it.isLetter() }

/** Follow, Requested, Following or Friends, and what tapping each one does. */
@Composable
fun FollowButton(person: Friend, modifier: Modifier = Modifier, chosen: Boolean = true, last: Relation? = null, height: Dp = 44.dp, wide: Boolean = false, changed: () -> Unit = {}) {
    val now = Follows.relation(person.id) ?: last ?: Relation()
    val first = FirstName.of(person.name)
    var working by remember { mutableStateOf(false) }
    var asking by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope(); val feel = rememberFeel()
    val title = if (now.friends) L("Friends") else when (now.youFollow) {
        Relation.Step.Following -> L("Following")
        Relation.Step.Requested -> L("Requested")
        Relation.Step.None -> if (!chosen) L("Add") else if (now.followsYou == Relation.Step.Following) L("Follow back") else L("Follow")
    }
    val m = modifier.semantics { contentDescription = "$title, ${person.name}" }
    fun go(work: suspend () -> Unit) {
        if (working) return
        working = true
        scope.launch { Follows.learn(person.id, now); work(); working = false; feel(Feel.Selection); changed() }
    }
    if (now.youFollow == Relation.Step.None) EmberButton(title, m, height = height, wide = wide, enabled = !working) {
        go { if (Follows.follow(person)?.friends == true) Store.banner = L("You and %@ are friends now.", first) }
    }
    val sent = now.youFollow == Relation.Step.Requested
    // The arrow says there's something behind it, and nothing ends on the first tap.
    if (now.youFollow != Relation.Step.None) TapMenu(if (working) emptyList() else listOf(MenuItem(if (sent) L("Cancel request") else L("Unfollow"), "person.badge.minus", destructive = true) { asking = true }), "$title, ${person.name}", modifier) {
        Row((if (wide) Modifier.fillMaxWidth() else Modifier).alpha(if (working) 0.45f else 1f).heightIn(min = height).glass(Capsule, shadow = false).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f, fill = false), style = scaled(15f, FontWeight.SemiBold, 1.6f), color = Ember.ink, maxLines = 1)
            Icon(sf("chevron.down"), null, Modifier.size(15.dp), tint = Ember.ink)
        }
    }
    Choice(asking, { asking = false }, if (sent) L("Cancel your request to %@?", first) else L("Unfollow %@?", first),
        if (now.friends) L("You'll stop being friends. They aren't told.") else if (now.youFollow == Relation.Step.Following) L("They aren't told.") else null,
        listOf(DialogButton(if (sent) L("Cancel request") else L("Unfollow"), ButtonKind.Destructive) { go { Follows.unfollow(person) } }, DialogButton(L("Keep it"), ButtonKind.Cancel)))
}

/** Face and name, which open their page, then whatever this list lets you do. */
@Composable
fun PersonRow(card: PersonCard, line: String? = null, trailing: @Composable () -> Unit) {
    val pages = LocalPages.current
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).heightIn(min = 40.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Row(Modifier.weight(1f).then(if (card.you) Modifier else Modifier.rowPress { pages.push(Route.Person(card.person)) }).semantics(mergeDescendants = true) {},
            Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Avatar(card.person, 44.dp)
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
                Text(card.person.name, style = Typo.headline, color = Ember.ink)
                (line ?: card.username?.let { "@$it" })?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
            }
        }
        trailing()
    }
}

/** Someone asking to follow you: the same cross and tick as every other question. After a yes, Follow back. */
@Composable
fun FollowRequestRow(card: PersonCard) {
    val answered = Follows.relation(card.id)?.followsYou != Relation.Step.Requested
    val scope = rememberCoroutineScope(); val feel = rememberFeel()
    fun answer(yes: Boolean) { scope.launch { Follows.answer(card.person, yes); if (yes) feel(Feel.Success) } }
    PersonRow(card, if (answered) L("Follows you now") else L("Wants to follow you")) {
        AnimatedContent(answered, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "answered") { a ->
            if (a) FollowButton(card.person, chosen = card.account != null, last = card.relation)
            else Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                YesNoButton(false, L("Not now, %@", card.person.name)) { answer(false) }
                YesNoButton(true, L("Accept %@", card.person.name)) { answer(true) }
            }
        }
    }
}

private class Loaded(val people: List<PersonCard> = emptyList(), val next: Int? = null, val hidden: Boolean = false)

/** Followers and following: yours, or somebody else's when you can see their visits. */
@Composable
fun FollowListView(owner: Friend?, startFollowers: Boolean) {
    var followers by rememberSaveable { mutableStateOf(startFollowers) }
    var lists by remember { mutableStateOf(mapOf<Boolean, Loaded>()) }
    var failed by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var removing by remember { mutableStateOf<PersonCard?>(null) }
    val scope = rememberCoroutineScope()
    val q = query.trim()

    suspend fun load(side: Boolean, more: Boolean = false) {
        if (more && loading) { delay(100); return }
        loading = true
        val from = if (more) lists[side]?.next else null
        try {
            val p = Api.call<JsonElement>("GET", "/people/${owner?.id ?: "me"}/${if (side) "followers" else "following"}", query = from?.let { mapOf("from" to "$it") } ?: emptyMap())
            val got = lossyList<PersonCard>(p.field("people"))
            Follows.learn(got)
            val old = if (more) lists[side]?.people ?: emptyList() else emptyList()
            val have = old.map { it.id }.toSet()
            lists = lists + (side to Loaded(old + got.filter { it.id !in have }, p.int("next"), p.field("hidden")?.toString() == "true"))
            failed = false
        } catch (e: CancellationException) { throw e } catch (e: Exception) { failed = true } finally { loading = false }
    }
    LaunchedEffect(followers) { if (lists[followers] == null) load(followers) }
    // Looking for a name goes through the whole list, not only the part that's here.
    LaunchedEffect(followers, q) { while (q.isNotEmpty() && !failed && lists[followers]?.next != null) load(followers, true) }

    val list = lists[followers]; val gone = Store.hiddenPeople
    val shown = (list?.people ?: emptyList()).filter { p ->
        if (p.id in gone) return@filter false
        // Yours change under your hands: someone removed or unfollowed leaves the list at once.
        if (owner == null) Follows.relation(p.id)?.let { r -> if ((if (followers) r.followsYou else r.youFollow) != Relation.Step.Following) return@filter false }
        q.isEmpty() || p.name.contains(q, true) || (p.username ?: "").contains(q, true)
    }
    ListPage(owner?.let { FirstName.of(it.name) } ?: L("Your people"), refresh = { load(followers) }, under = {
        if ((list?.people?.size ?: 0) > 8) SearchField(query, { query = it }, L("Find a friend"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
    }) {
        item("side") { Segment(listOf(true to L("Followers"), false to L("Following")), followers, { followers = it }, Modifier.fillMaxWidth().padding(bottom = 12.dp)) }
        when {
            list?.hidden == true -> item { Note(L("Follow them to see this list.")) }
            list == null -> item { if (failed) LoadFailedRow { load(followers) } else WaitingHere(Modifier.padding(top = 48.dp)) }
            shown.isEmpty() && list.next == null -> item {
                Note(if (q.isNotEmpty()) L("Nobody called that.") else if (followers) L("No followers yet.") else if (owner == null) L("You don't follow anyone yet.") else L("They don't follow anyone yet."))
            }
            else -> {
                itemsIndexed(shown, key = { _, p -> p.id }) { i, p ->
                    Lined(above = i > 0) {
                        if (owner == null && followers) {
                            val both = Follows.relation(p.id)?.friends ?: p.relation?.friends ?: false
                            PersonRow(p, if (both) L("You follow each other") else L("Follows you")) { GlassButton(L("Remove"), Modifier.semantics { contentDescription = L("Remove %@", p.name) }) { removing = p } }
                        } else PersonRow(p) {
                            if (p.you) Text(L("You"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                            else FollowButton(p.person, chosen = p.account != null, last = p.relation)
                        }
                    }
                }
                if (list.next != null) item("more-${list.next}") { WaitingHere(Modifier.padding(vertical = 24.dp)); LaunchedEffect(list.next) { load(followers, true) } }
            }
        }
    }
    ChoiceFor(removing, { removing = null }, { L("Remove %@ as a follower?", FirstName.of(it.name)) },
        { if (Follows.relation(it.id)?.friends ?: it.relation?.friends ?: false) L("You'll stop being friends. They aren't told.") else L("They aren't told.") },
        { p -> listOf(DialogButton(L("Remove"), ButtonKind.Destructive) { scope.launch { Follows.remove(p.person, p.account) } }) })
}

@Composable internal fun Note(t: String) { Text(t, Modifier.padding(top = 12.dp), style = Typo.body, color = Ember.ink2) }

/** "12 followers   9 following", each opening its list. */
@Composable
fun FollowNumbers(owner: Friend?, followers: Int, following: Int, spots: Int? = null, open: Boolean = true) {
    val pages = LocalPages.current
    @Composable fun number(n: Int, label: String, side: Boolean? = null) {
        Column(Modifier.then(if (side != null && open) Modifier.pressable(feel = null, shrink = false) { pages.push(Route.Follows(owner, side)) } else Modifier).heightIn(min = 44.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            Text(whole(n), style = TypoStep.Group.style, color = Ember.ink)
            Text(label, style = Typo.secondary, color = Ember.ink2)
        }
    }
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(24.dp), Alignment.Top) {
        spots?.let { number(it, countLabel(L("%lld spots", it))) }
        number(followers, countLabel(L("%lld followers", followers)), true)
        number(following, L("following"), false)
    }
}

/** Asked once of everyone who joined before there were accounts to follow. Closed without an answer, nothing changes. */
@Composable
fun AccountChoice(done: (String?) -> Unit) {
    var pick by remember { mutableStateOf<String?>(null) }
    val feel = rememberFeel()
    @Composable fun choice(value: String, icon: String, title: String, detail: String) {
        val on = pick == value; val tick by animateFloatAsState(if (on) 1f else 0f, Weight.fade(), label = "tick")
        val shape = corner(Corner.card)
        Row(Modifier.fillMaxWidth().pressable { pick = value; feel(Feel.Selection) }.emberSurface(shape).then(if (on) Modifier.border(2.dp, Ember.ember, shape) else Modifier).padding(16.dp), Arrangement.spacedBy(16.dp)) {
            Icon(sf(icon), null, Modifier.width(24.dp).size(20.dp), tint = Ember.ink)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(title, style = Typo.headline, color = Ember.ink)
                Text(detail.trim(), style = Typo.subheadline, color = Ember.ink2)
            }
            Icon(sf("checkmark"), null, Modifier.size(18.dp).alpha(tick), tint = Ember.ember)
        }
    }
    SnugColumn {
        Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp), Arrangement.spacedBy(24.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(L("You can follow people now"), style = TypoStep.Title.style, color = Ember.ink)
                Text(L("Your friends are still your friends. Only they can see your spots, until you choose."), style = Typo.body, color = Ember.ink2)
            }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                choice("public", "globe", L("Public account"), AccountWords.isPublic + " " + Follows.waitingLine)
                choice("private", "lock.fill", L("Private account"), AccountWords.isPrivate)
            }
            Text(AccountWords.closer, style = Typo.footnote, color = Ember.ink2)
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                EmberButton(L("Continue"), enabled = pick != null) { done(pick) }
                Box(Modifier.fillMaxWidth(), Alignment.Center) { TextLink(L("Not now")) { done(null) } }
            }
        }
    }
}
