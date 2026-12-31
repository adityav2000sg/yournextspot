package com.adityavaidya.chili.app.outings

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
import android.provider.ContactsContract
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts

// Who came: friends, people from your own visits, contacts, or a name you type (WhoWasThereSheet, People.swift).

private class Contact(val full: String, val first: String)

object WhoNames {
    /** Contacts picked, by whole name, and the name each was kept under. Outlives the sheet. */
    internal var remembered: Map<String, String> = emptyMap()

    /** The one of `names` that is this person, whole or shortened ("Ana L" for Ana Lim). Nothing when the short name fits somebody else in `beside` too. A first name alone only counts with `first`. */
    fun name(full: String, among: List<String>, beside: List<String>, first: Boolean = false): String? {
        // By first letter to begin with: this runs for every contact at each letter typed.
        val names = among.filter { it.take(1).equals(full.take(1), ignoreCase = true) }
        names.firstOrNull { it.equals(full, ignoreCase = true) }?.let { return it }
        fun words(s: String) = s.split(" ").count { it.isNotEmpty() }
        val size = words(full)
        return names.firstOrNull { n ->
            val w = words(n)
            w <= size && (w > 1 || first) && PastVisits.sameName(n, full) &&
                // Somebody known by less than that ("Ben" beside "Ben K") doesn't make it unclear who it is.
                beside.none { words(it) >= w && !it.equals(full, ignoreCase = true) && !it.equals(n, ignoreCase = true) && PastVisits.sameName(n, it) }
        }
    }
}

/** `invite`: makes a link to this visit for anyone here who isn't a friend yet; null when there are no links from here (a visit that's just yours). `onVisit`: already on the shared visit, so there's nobody to invite. `onChange`: the names, and the Chili friends among them by id so they can be tagged. Names typed or from Contacts stay names. */
@Composable
fun WhoWasThereSheet(show: Boolean, onDismiss: () -> Unit, selected: List<String>, friendIds: List<String> = emptyList(), invite: GuestInvite? = null, onVisit: (String) -> Boolean = { false }, onChange: (names: List<String>, ids: List<String>) -> Unit) =
    Sheet(show, onDismiss) { WhoWasThere(selected, friendIds, invite, onVisit, onChange) }

@Composable
private fun ColumnScope.WhoWasThere(selected: List<String>, ids: List<String>, invite: GuestInvite?, onIt: (String) -> Boolean, onChange: (List<String>, List<String>) -> Unit) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel()
    var query by remember { mutableStateOf("") }; var contacts by remember { mutableStateOf(listOf<Contact>()) }
    var allowed by remember { mutableStateOf(PhoneContacts.allowed(c)) }
    val prefs = remember { c.getSharedPreferences("chili.defaults", 0) }; var asked by remember { mutableStateOf(prefs.getBoolean("contacts.asked", false)) }
    var picked by remember { mutableStateOf(WhoNames.remembered) }
    suspend fun load() { contacts = PhoneContacts.load(c, hashes = false).map { Contact(it.name, it.first) }.distinctBy { it.full } }
    LaunchedEffect(Unit) { if (allowed) load() }

    val friends = Store.friends; val fit = { n: String -> val q = query.trim(); q.isEmpty() || n.contains(q, ignoreCase = true) }
    fun others(names: List<String>) = names.filter { n -> friends.none { it.name == n } }
    // Names from your own visits, most frequent first. A typed "Anousha" is your friend Anousha: she's up in Friends, not again down here.
    val everyone = remember(Store.visits, friends) {
        Store.visits.flatMap { it.with }.groupingBy { it }.eachCount().filterKeys { Store.friend(it) == null }.entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).map { it.key } }
    // On this visit as "Ana L", Ana Lim is already here: her row would add her a second time.
    val past = everyone.filter { n -> fit(n) && (n in selected || WhoNames.name(n, others(selected), everyone) == null) }
    val fulls = contacts.map { it.full }
    val fromContacts = contacts.filter { k -> fit(k.full) && Store.friend(k.full) == null && WhoNames.name(k.full, past, fulls, first = true) == null }

    fun add(name: String) {
        val f = friends.firstOrNull { it.name == name }
        onChange(if (name in selected) selected else selected + name, if (f == null || f.id in ids) ids else ids + f.id)
    }
    fun toggle(raw: String) {
        // A friend picked by first name is that friend: full name, tagged by id.
        val n = Store.friend(raw)?.name ?: raw; feel(Feel.Selection)
        if (n !in selected) add(n) else onChange(selected - n, friends.firstOrNull { it.name == n }?.let { ids - it.id } ?: ids)
    }
    /** The name this contact is on the visit under, if they're on it. */
    fun onVisit(k: Contact): String? {
        picked[k.full]?.takeIf { it in selected }?.let { return it }
        // Without the list of contacts there's no telling whether "Ben" is this Ben, so picking one adds them.
        return WhoNames.name(k.full, others(selected).filter { n -> picked.none { it.key != k.full && it.value == n } }, fulls, first = contacts.isNotEmpty())
    }
    /** The first name, and as much of the surname as it takes when a friend, or somebody already picked, has that first name too. */
    fun kept(k: Contact): String {
        val taken = { n: String -> Store.friend(n) != null || selected.any { PastVisits.sameName(n, it) } || friends.any { PastVisits.sameName(n, it.name) } }
        // Out with you before: the same name again, so one person stays one.
        WhoNames.name(k.full, everyone, fulls)?.let { if (it !in selected) return it }
        // Another of your contacts it would fit just as well.
        val shared = { n: String -> contacts.any { it.full != k.full && " " in it.full && PastVisits.sameName(n, it.full) } }
        if (!(taken(k.first) || shared(k.first)) || k.full.length <= k.first.length) return k.first
        val short = k.first + " " + k.full.drop(k.first.length + 1).take(1)
        return if (taken(short) || shared(short)) k.full else short
    }
    fun toggle(k: Contact) {
        val on = onVisit(k)
        if (on != null) { onChange(selected - on, ids); picked = picked - k.full }
        else { val n = kept(k); picked = picked.filterValues { it != n } + (k.full to n); if (n !in selected) onChange(selected + n, ids) }
        WhoNames.remembered = picked
    }
    val typed = query.trim().takeIf { q ->
        // Already on it, or a first name two friends share: they're listed right below, whole.
        val means = { n: String -> PastVisits.sameName(q, n) && q.length <= n.length }
        q.isNotEmpty() && selected.none(means) && !(Store.friend(q) == null && friends.any { means(it.name) }) && (friends.map { it.name } + past + fulls + selected).none { it.equals(q, ignoreCase = true) }
    }
    val askContacts = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> prefs.edit().putBoolean("contacts.asked", true).apply(); asked = true; allowed = ok; if (ok) scope.launch { load() } }
    val pickOne = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { r ->
        val uri = r.data?.data ?: return@rememberLauncherForActivityResult
        runCatching { c.contentResolver.query(uri, arrayOf(ContactsContract.Contacts.DISPLAY_NAME), null, null, null)?.use { q ->
            if (q.moveToFirst()) (q.getString(0) ?: "").trim().takeIf { it.isNotEmpty() }?.let { full -> val k = Contact(full, full.substringBefore(" ")); val f = Store.friend(full); if (f != null) add(f.name) else if (onVisit(k) == null) toggle(k) }
        } }
    }

    val tick: @Composable (Boolean) -> Unit = { on -> Crossfade(on, animationSpec = Weight.fade(), label = "tick") { Icon(sf(if (it) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (it) Ember.ember else Ember.ink3) } }
    val head: @Composable (String) -> Unit = { Text(it, Modifier.padding(start = 16.dp, top = 24.dp, bottom = 8.dp), style = Typo.subheadline, color = Ember.ink2) }
    @Composable fun row(first: Boolean, last: Boolean, on: Boolean, tap: () -> Unit, content: @Composable RowScope.() -> Unit) {
        val shape = androidx.compose.foundation.shape.RoundedCornerShape(if (first) Corner.small.dp else 0.dp, if (first) Corner.small.dp else 0.dp, if (last) Corner.small.dp else 0.dp, if (last) Corner.small.dp else 0.dp)
        Column(Modifier.fillMaxWidth().clip(shape).background(Theme.card).semantics { this.selected = on }) {
            Row(Modifier.fillMaxWidth().rowPress(action = tap).padding(horizontal = 16.dp, vertical = 4.dp).heightIn(min = 44.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically, content)
            if (!last) Hairline(Modifier.padding(start = 16.dp))
        }
    }
    @Composable fun link(icon: String, title: String, tap: () -> Unit) = row(true, true, false, tap) { Icon(sf(icon), null, Modifier.size(22.dp), tint = Ember.link); Text(title, style = Typo.body, color = Ember.link) }

    SheetBar(L("Who was there?"))
    SearchField(query, { query = it }, L("Search names"), Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp), start = true)
    LazyColumn(Modifier.weight(1f).fillMaxWidth().imePadding(), contentPadding = PaddingValues(16.dp, 8.dp, 16.dp, 48.dp)) {
        if (selected.isNotEmpty()) item(key = "on") { Flow(Modifier.fillMaxWidth().clip(corner(Corner.small)).background(Theme.card).padding(16.dp)) { selected.forEach { n ->
            Row(Modifier.pressable { onChange(selected - n, friends.firstOrNull { it.name == n }?.let { ids - it.id } ?: ids) }.glass(Capsule, shadow = false).padding(horizontal = 12.dp, vertical = 8.dp).clearAndSetSemantics { contentDescription = L("Remove %@", n) }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                Text(n, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.link); Icon(sf("xmark"), null, Modifier.size(14.dp), tint = Ember.link) }
        } } }
        // Picked, but not a friend: the ones a link is for.
        val strangers = if (invite == null) emptyList() else Store.guestNames(selected, ids).filter { !onIt(it) }
        if (invite != null && strangers.isNotEmpty()) {
            item(key = "links") { head(L("Not in your friends yet")) }
            itemsIndexed(strangers, key = { _, n -> "g$n" }) { i, n -> GuestSendRow(n, invite, i == 0, i == strangers.size - 1) }
            item(key = "linksfoot") { Text(L("The link adds them to this visit."), Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = Typo.footnote, color = Ember.ink2) }
        }
        if (typed != null) item(key = "typed") {
            // A friend's first name adds that friend, and says so.
            val name = Store.friend(typed)?.name ?: typed
            Box(Modifier.padding(top = if (selected.isEmpty()) 0.dp else 24.dp)) { link("plus.circle.fill", L("Add %@", name)) { add(name); query = "" } }
        }
        fun names(title: String, all: List<String>, faces: Boolean) {
            if (all.isEmpty()) return
            item(key = "h$title") { head(title) }
            itemsIndexed(all, key = { _, n -> title + n }) { i, n -> val on = n in selected
                row(i == 0, i == all.size - 1, on, { toggle(n) }) {
                    if (faces) friends.firstOrNull { it.name == n }?.let { Avatar(it, 36.dp) }
                    Text(n, Modifier.weight(1f), style = Typo.body.copy(fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal), color = Ember.ink); tick(on)
                } }
        }
        names(L("Chili friends"), friends.map { it.name }.filter(fit).distinct(), true)
        names(L("People you've been out with"), past, false)
        if (allowed) { if (fromContacts.isNotEmpty()) {
            item(key = "contacts") { head(L("Contacts")) }
            itemsIndexed(fromContacts, key = { _, k -> "c" + k.full }) { i, k -> val on = onVisit(k) != null; row(i == 0, i == fromContacts.size - 1, on, { toggle(k) }) { Text(k.full, Modifier.weight(1f), style = Typo.body, color = Ember.ink); tick(on) } }
        } } else item(key = "ask") { Column(Modifier.padding(top = 24.dp)) {
            if (!asked) { link("magnifyingglass", L("Search your contacts here")) { askContacts.launch(PhoneContacts.permission) }; Text(L("Names stay on your phone. The visit keeps the first name, and an initial if it needs one."), Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = Typo.footnote, color = Ember.ink2) }
            else link("person.crop.circle.badge.plus", L("Choose from Contacts")) { runCatching { pickOne.launch(Intent(Intent.ACTION_PICK, ContactsContract.Contacts.CONTENT_URI)) } }
        } }
    }
}

/** Somebody who isn't in your friends yet, with their link one tap away. */
@Composable
private fun GuestSendRow(name: String, invite: GuestInvite, first: Boolean, last: Boolean) {
    var busy by remember { mutableStateOf(false) }; val c = LocalContext.current; val r = Corner.small.dp
    fun send() {
        if (busy) return
        busy = true
        Store.scope.launch { val l = OutingStore.guestLink(invite.visitID, name, invite.place); busy = false
            if (l.error != null) { Store.fail(l.error); return@launch }
            invite.onMade(name); Leave.share(c, l.text ?: l.url ?: "", L("Add your rating on Chili")) }
    }
    Column(Modifier.fillMaxWidth().clip(androidx.compose.foundation.shape.RoundedCornerShape(if (first) r else 0.dp, if (first) r else 0.dp, if (last) r else 0.dp, if (last) r else 0.dp)).background(Theme.card)) {
        Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            GuestFace(name); Text(name, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
            CreamButton(L("Send link"), Modifier.semantics { contentDescription = L("Send %@ a link", name) }, icon = "paperplane.fill", height = 44.dp, enabled = !busy) { send() }
        }
        if (!last) Hairline(Modifier.padding(start = 16.dp))
    }
}
