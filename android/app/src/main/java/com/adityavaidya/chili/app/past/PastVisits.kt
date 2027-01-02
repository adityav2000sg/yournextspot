package com.adityavaidya.chili.app.past

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import androidx.compose.animation.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant
import java.time.ZoneId

/*
 * Past visits with friends (PastVisits.swift): visits logged before shared visits existed (or before a friend joined) that look like times
 * you were out together: a friend you typed into "who with", or a friend who logged the same place within a day and a half. Linking one tags
 * them on it the usual way, so it shows up for both of you.
 */

/** One of your past visits, and the friends who look like they were there. */
@Serializable
data class PastSuggestion(val clientKey: String, val place: String = "", @Serializable(with = InstantSerializer::class) val visitDate: Instant, val friends: List<Person> = emptyList()) {
    /** [why]: "named", you typed their name on the visit; "same-day", they logged the same place within a day and a half. */
    @Serializable data class Person(val id: String, val name: String, val avatarVersion: Long? = null, val why: String? = null) { val friend: Friend get() = Friend(id = id, name = name, avatarVersion = avatarVersion); val first: String get() = FirstName.of(name) }
    val firsts: String get() = Facts.andList(friends.map { it.first })
}

object PastLinks {
    private val d get() = com.adityavaidya.chili.ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private fun kept(k: String): Set<String> = d.getStringSet(k, emptySet())!!.toSet()
    private const val doneKey = "pastVisits.done"; private const val offeredKey = "pastVisits.offered.1.3.3"; private const val askedKey = "pastVisits.askedAfterTag"

    /** Everything the server suggested, before anything you've linked or skipped is taken out. */
    private var all by mutableStateOf(listOf<PastSuggestion>())
    var loaded by mutableStateOf(false); private set
    var presented by mutableStateOf(false)
    /** "clientKey|friendId" for every row linked or skipped on this phone: none of them comes back. */
    private var done by mutableStateOf(kept(doneKey)); private var loadedAt: Instant? = null

    /** What's still there to link: skipped and linked people taken out, and visits that are shared already. */
    val open: List<PastSuggestion> get() { val shared = Store.visits.filter { it.outingId != null || it.isJustMe }.map { it.id }.toSet()
        return all.mapNotNull { s -> if (s.clientKey in shared) null else s.copy(friends = s.friends.filter { key(s.clientKey, it.id) !in done }).takeIf { it.friends.isNotEmpty() } } }
    fun suggestion(visit: String): PastSuggestion? = open.firstOrNull { it.clientKey == visit }
    /** Still to be offered, to someone it's for. */
    val mayOffer: Boolean get() = !AppConfig.demo && Api.token != null && Session.user != null && !d.getBoolean(offeredKey, false)
    /** The one-time sheet: shown, and remembered as shown, however it's closed. Everyone on it has been asked about. */
    fun offer() { d.edit().putBoolean(offeredKey, true).putStringSet(askedKey, kept(askedKey) + open.flatMap { s -> s.friends.map { it.id } }).apply(); presented = true }
    /** Sign-out: these are the last person's visits and friends. */
    fun reset() { all = emptyList(); loaded = false; loadedAt = null; presented = false; ready = false; closed = false }

    suspend fun load(force: Boolean = false) {
        if (!force && loadedAt?.let { Instant.now().epochSecond - it.epochSecond < 300 } == true) return
        if (AppConfig.demo) { all = demo(); loaded = true; loadedAt = Instant.now(); return }
        if (Api.token == null) { all = emptyList(); loaded = true; return }
        val who = Session.user?.id
        val r = try { Api.call<JsonObject>("GET", "/outings/suggestions") } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        if (Session.user?.id != who) return
        if (r == null) { loaded = true; return }
        val rows = (r["suggestions"] as? JsonArray).orEmpty().mapNotNull { x -> runCatching { Api.json.decodeFromJsonElement<PastSuggestion>(x) }.getOrNull() }
        // This can come before your friends do, and then two Bens were both just "Ben".
        FirstName.meet(rows.flatMap { s -> s.friends.map { it.friend } }); all = rows; loaded = true; loadedAt = Instant.now()
    }

    /** Tags everyone still suggested on this visit. Their typed name comes off it, so nobody shows twice. */
    fun link(s: PastSuggestion) {
        val people = (suggestion(s.clientKey) ?: s).friends; if (people.isEmpty()) return
        val keys = people.map { key(s.clientKey, it.id) }; mark(keys); val ids = people.map { it.id }.toSet()
        // One of them tagged you on this same visit already: yours joins theirs, rather than a second shared visit.
        val invite = OutingStore.invites.firstOrNull { it.yourMatch == s.clientKey && it.invitedBy?.id in ids }
        if (Store.tagPastFriends(s.clientKey, people.map { it.friend }, invite)) { invite?.let { OutingStore.joined(it.id) }; return }
        // Not on this phone yet (still syncing down): tag them straight on the server.
        if (AppConfig.demo || Api.token == null) return
        Store.scope.launch { val ok = Store.saving { val st = Api.send("PUT", "/outings/by-visit/${s.clientKey}", buildJsonObject { putJsonArray("friendIds") { people.forEach { add(it.id) } } }); if (st !in 200..299) throw ApiError.Offline }
            if (!ok) { done = done - keys.toSet(); d.edit().putStringSet(doneKey, done).apply() } }
    }
    /** Links every row still there. Returns how many visits. */
    fun linkAll(): Int { val rows = open; rows.forEach(::link); return rows.size }
    /** Not this one: it never comes back on this phone. */
    fun skip(s: PastSuggestion) = mark((suggestion(s.clientKey) ?: s).friends.map { key(s.clientKey, it.id) })
    private fun key(visit: String, friend: String) = "$visit|$friend"
    private fun mark(k: List<String>) { done = done + k; d.edit().putStringSet(doneKey, done).apply() }

    // Offered right after tagging. Suggestions came back for the friends just tagged, and the sheet waits for the log screen to close; or it closed first.
    private var ready = false; private var closed = false
    /** Just tagged friends on a visit: look (after the tag has synced) for older visits with them that aren't linked yet, once for each friend. */
    fun offerAfterTagging(ids: List<String>) {
        val asked = kept(askedKey); val fresh = ids.filter { it !in asked }; if (fresh.isEmpty() || AppConfig.demo || Api.token == null) return
        d.edit().putStringSet(askedKey, asked + fresh).apply(); ready = false; closed = false
        Store.scope.launch { delay(3000); load(true); if (open.none { s -> s.friends.any { it.id in fresh } }) return@launch; if (closed) { closed = false; show() } else ready = true }
    }
    /** The log screen (and its moment) has closed: the offer, if one is waiting, slides up now. */
    fun logScreenClosed() { if (ready) { ready = false; show() } else closed = true }
    /** Once nothing is open and the message about the log, with its Undo, has gone. If you've moved on by then, the list is still there from Friends. */
    private fun show() { Store.scope.launch { delay(700); repeat(40) { if (Store.undoOffer == null && Store.banner == null && SomethingOpen.byItself { presented = true }) return@launch; delay(500) } } }

    /** Three from the demo's visits and friends, the named ones first. */
    private fun demo(): List<PastSuggestion> {
        val friends = Store.friends; if (friends.isEmpty()) return emptyList(); val alone = Store.visits.filter { it.outingId == null }
        fun of(v: Visit, f: List<Friend>, why: String) = PastSuggestion(v.id, v.place.name, v.visitDate, f.map { PastSuggestion.Person(it.id, it.name, it.avatarVersion, why) })
        val out = alone.mapNotNull { v -> friends.filter { f -> v.with.any { PastVisits.sameName(it, f.name) } }.ifEmpty { null }?.let { of(v, it, "named") } }.take(3).toMutableList()
        alone.filter { v -> out.none { it.clientKey == v.id } }.take(3 - out.size).forEachIndexed { i, v -> out += of(v, listOf(friends[friends.size - 1 - i % friends.size]), "same-day") }
        return out.sortedByDescending { it.visitDate }
    }
}

/** Over the tabs: the sheet, and the one-time offer the first time there's something to link. */
@Composable
fun PastVisitsHost() {
    Sheet(PastLinks.presented, { PastLinks.presented = false }) { PastVisitsSheet() }
    LaunchedEffect(Session.user?.id) { if (!PastLinks.mayOffer) return@LaunchedEffect; delay(4000); PastLinks.load(); if (PastLinks.open.isEmpty()) return@LaunchedEffect
        repeat(40) { if (!PastLinks.mayOffer || SomethingOpen.byItself({ !AppRouter.stack(AppRouter.showing).hidesTabBar }) { PastLinks.offer() }) return@LaunchedEffect; delay(1500) } }
}

/** One list of past visits, a Link on each, and Link all at the bottom. */
@Composable
fun ColumnScope.PastVisitsSheet() {
    val rows = PastLinks.open; val close = LocalDismiss.current; val c = LocalContext.current; var linked by remember { mutableIntStateOf(0) }; val done = rows.isEmpty() && PastLinks.loaded
    LaunchedEffect(Unit) { PastLinks.load() }
    Row(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp, vertical = 4.dp)) { TextLink(if (done) L("Done") else L("Not now"), chevron = false) { close?.invoke() } }
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 4.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("Been out with friends before?"), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink); Text(L("These look like times you were together. Link them and they show up for both of you."), style = Typo.body, color = Ember.ink2)
        }
        val card = corner(Corner.card)
        // Steady stand-ins at the rows' own height while the list loads: no spinner.
        if (!PastLinks.loaded) Column(Modifier.fillMaxWidth().emberSurface(card).clip(card)) { repeat(3) { i -> if (i > 0) Hairline(); Box(Modifier.padding(horizontal = 16.dp)) { PlaceholderRow(84.dp) } } }
        else if (rows.isEmpty()) Box(Modifier.fillMaxWidth().emberSurface(card).heightIn(min = 84.dp).padding(16.dp), Alignment.Center) { Text(if (linked > 0) L("All linked. They'll see them in their Passports to rate.") else L("Nothing to link right now."), style = Typo.body.copy(textAlign = TextAlign.Center), color = Ember.ink2) }
        else Column(Modifier.fillMaxWidth().emberSurface(card).clip(card).animateContentSize(Weight.settle())) { rows.forEachIndexed { i, s -> key(s.clientKey) { if (i > 0) Hairline(); LinkRow(s, { Haptics.verdictSaved(c); PastLinks.link(s); linked += 1 }) { PastLinks.skip(s) } } } }
    }
    Box(Modifier.fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
        if (done) EmberButton(L("Done"), icon = "checkmark") { close?.invoke() }
        else EmberButton(if (rows.size == 1) L("Link this visit") else L("Link all"), icon = "link", enabled = PastLinks.loaded) { val n = PastLinks.linkAll(); if (n > 0) { Haptics.verdictSaved(c); Store.banner = if (n == 1) L("Linked. They'll see it too.") else L("Linked %lld visits. They'll see them too.", n) }; close?.invoke() }
    }
}

/** One past visit: the place, the day, who looks like they were there, and Link (or Skip). */
@Composable
private fun LinkRow(s: PastSuggestion, link: () -> Unit, skip: () -> Unit) {
    val place = Store.visits.firstOrNull { it.id == s.clientKey }?.place; val day = s.visitDate.atZone(ZoneId.systemDefault()).toLocalDate(); val big = LocalDensity.current.fontScale >= 1.6f
    // Why we think so, in a few words.
    val why = when (s.friends.mapNotNull { it.why }.toSet()) { setOf("same-day") -> if (s.friends.size == 1) L("logged it the same day") else L("they logged it the same day"); setOf("named") -> L("you named them on it"); else -> null }
    val words: @Composable (Modifier) -> Unit = { m -> Row(m, Arrangement.spacedBy(12.dp)) {
        if (place != null) PlaceThumb(place, Modifier.size(44.dp), side = 44.dp, cornerRadius = 10f) else Box(Modifier.size(44.dp).background(Ember.ink.copy(alpha = 0.07f), corner(10f)), Alignment.Center) { Icon(sf("fork.knife"), null, Modifier.size(20.dp), tint = Ember.ink2) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(s.place.ifEmpty { place?.name ?: L("A past visit") }, style = Typo.headline, color = Ember.ink, maxLines = 2, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            Text(listOfNotNull(Days.say(day, if (day.year == Facts.thisYear) "EEEdMMM" else "dMMMyyyy"), why).joinToString(", "), style = Typo.secondary, color = Ember.ink2)
            Flow(Modifier.padding(top = 4.dp), 12.dp) { s.friends.forEach { p -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Avatar(p.friend, 24.dp); Text(p.first, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) } } }
        }
    } }
    val answers: @Composable () -> Unit = { Column(horizontalAlignment = Alignment.CenterHorizontally) {
        val says = L("Link %@ with %@", s.place, s.firsts); val not = L("Skip %@", s.place)
        Box(Modifier.pressable { link() }.heightIn(min = 44.dp).semantics { contentDescription = says }, Alignment.Center) { Box(Modifier.background(Ember.ink.copy(alpha = 0.07f), Capsule).heightIn(min = 36.dp).padding(horizontal = 16.dp), Alignment.Center) { Text(L("Link"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) } }
        Box(Modifier.pressable { skip() }.defaultMinSize(44.dp, 44.dp).semantics { contentDescription = not }, Alignment.Center) { Text(L("Skip"), style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ink2) }
    } }
    if (big) Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) { words(Modifier.fillMaxWidth()); Box(Modifier.align(Alignment.End)) { answers() } }
    else Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { words(Modifier.weight(1f)); answers() }
}

/** In Friends, while there's something to link: opens the same list. */
@Composable
fun PastVisitsRow(modifier: Modifier = Modifier) { val n = PastLinks.open.size; Box(modifier.rowPress { PastLinks.presented = true }) { PlainRowLabel(L("Add friends to past visits"), if (n == 1) L("One time you were out together") else L("%lld times you were out together", n)) } }

/** On your own visit, when a friend looks like they were there: one tap links. */
@Composable
fun PastVisitLine(visitID: String, modifier: Modifier = Modifier) {
    val s = PastLinks.suggestion(visitID) ?: return; val c = LocalContext.current; val names = s.firsts
    val line = if (s.friends.all { it.why == "named" }) L("You came here with %@. Link?", names) else if (s.friends.size == 1) L("%@ was here that day too. Link?", names) else L("%@ were here that day too. Link?", names)
    Row(modifier.fillMaxWidth().pressable { Haptics.verdictSaved(c); PastLinks.link(s); Store.banner = L("Linked with %@. They'll see it too.", names) }.emberSurface(corner(Corner.tile)).heightIn(min = 48.dp).padding(12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) { s.friends.take(3).forEach { p -> Box(Modifier.border(2.dp, Theme.ground, CircleShape)) { Avatar(p.friend, 28.dp) } } }
        Text(line, Modifier.weight(1f), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink); Icon(sf("link"), null, Modifier.size(18.dp), tint = Ember.link)
    }
}
