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
import com.adityavaidya.chili.app.money.*

// On your visit to a shared one: who came and how they rated it, everyone's photos, and the split (TogetherSection, OutingBillCard, guest links in Outings.swift).

@Composable
fun TogetherSection(visit: Visit, modifier: Modifier = Modifier) {
    val o = visit.outingId?.let { OutingStore.byId[it] }
    val pages = com.adityavaidya.chili.kit.nav.LocalPages.current
    LaunchedEffect(visit.outingId) { visit.outingId?.let { AskAgain.until { OutingStore.get(it) != null } } }
    fun theirs(m: Outing.Member, o: Outing) = m.visitId?.let { FriendVisit(it, m.friend, o.place.place, o.visitDate, o.visitDate, m.rating ?: Rating.Solid, "") }
    // Everyone else has deleted theirs: nobody to show, so no heading over nothing.
    AnimatedVisibility(o != null && (o.people.isNotEmpty() || o.guestNames.isNotEmpty() || !o.media.isNullOrEmpty() || o.bill != null), modifier, enter = fadeIn(Weight.fade()) + expandVertically(Weight.settle())) {
        if (o == null) return@AnimatedVisibility
        Column(verticalArrangement = Arrangement.spacedBy(32.dp)) {
            if (o.people.isNotEmpty() || o.guestNames.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(L("Together"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
                Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) {
                    o.people.forEachIndexed { i, m ->
                        val open = m.joined && m.visitId != null; val r = m.rating.takeIf { m.joined }
                        // The name opens the person, the verdict what they said about it.
                        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                            Row(Modifier.weight(1f).rowPress { pages.push(Route.Person(Store.friends.firstOrNull { it.id == m.id } ?: m.friend)) }.padding(start = 16.dp, top = 12.dp, bottom = 12.dp).semantics(mergeDescendants = true) {
                                contentDescription = if (m.joined) listOfNotNull(m.first, m.had?.let { L("Had %@", it) }, m.wrote).joinToString(". ") else L("%@ hasn't rated it yet", m.first) }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                Avatar(m.friend, 40.dp)
                                Column(Modifier.weight(1f).clearAndSetSemantics { }, Arrangement.spacedBy(4.dp)) { Text(m.first, style = Typo.headline, color = Ember.ink); if (r != null) MemberSaid(m) else Text(L("Hasn't rated it yet"), style = Typo.subheadline, color = Ember.ink2) }
                            }
                            if (open) Row(Modifier.pressable { theirs(m, o)?.let { pages.push(Route.TheirVisit(it)) } }.heightIn(min = 64.dp).padding(horizontal = 16.dp).clearAndSetSemantics { contentDescription = L("%@: %@. See their visit", m.first, r?.word ?: L("rated")) },
                                Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { if (r != null) RatingMark(r, 26.dp); EmberChevron() }
                        }
                        if (i < o.people.size - 1) Hairline(Modifier.padding(horizontal = 16.dp))
                    }
                    o.guestNames.forEachIndexed { i, g -> if (o.people.isNotEmpty() || i > 0) Hairline(Modifier.padding(horizontal = 16.dp)); GuestRow(g, o, visit) }
                }
            }
            TablePhotos(o)
            if (o.bill != null) OutingBillCard(o)
        }
    }
}

/** What one person on a shared visit thought, had and wrote. */
@Composable
fun MemberSaid(m: Outing.Member) {
    m.rating?.let { Text(it.word, style = Typo.subheadline, color = Ember.ink2) }
    m.had?.let { Text(L("Had %@", it), style = Typo.subheadline, color = Ember.ink2, maxLines = 3, overflow = TextOverflow.Ellipsis) }
    m.wrote?.let { Text("\u201C$it\u201D", style = Typo.subheadline, color = Ember.ink, maxLines = 4, overflow = TextOverflow.Ellipsis) }
}

/** Everyone's photos from a shared visit, in one row: yours and theirs. */
@Composable
fun TablePhotos(o: Outing) {
    var opening by remember { mutableStateOf<Int?>(null) }; var reporting by remember { mutableStateOf<Outing.Media?>(null) }
    val all = o.media ?: emptyList(); val items = remember(all) { mediaItems(all) }
    if (items.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(L("Everyone's photos"), style = TypoStep.Group.style, color = Ember.ink)
        Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(12.dp)) { items.forEachIndexed { i, item ->
            val m = all.first { it.id == item.id }; val mine = m.mine == true; val film = item.kind == MediaItem.Kind.Video
            val who = if (mine) L("You") else o.people.firstOrNull { it.id == m.userId }?.first ?: ""
            val said = if (mine) (if (film) L("Your video") else L("Your photo")) else if (who.isEmpty()) L("Photo") else if (film) L("%@'s video", who) else L("%@'s photo", who)
            HoldMenu(if (mine) emptyList() else listOf(MenuItem(L("Report"), "flag") { reporting = m })) {
                Column(Modifier.pressable(feel = Feel.Selection) { opening = i }.clearAndSetSemantics { contentDescription = said }, Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.size(120.dp, 150.dp).clip(corner(Corner.small))) { MediaPicture(item, maxSide = 600); if (film) Box(Modifier.align(Alignment.BottomEnd).padding(8.dp)) { PlayMark(26.dp) } }
                    Text(who, style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
                }
            }
        } }
    }
    MediaViewer(items, opening) { opening = null }
    val report = { reason: String -> val m = reporting; if (m != null) o.people.firstOrNull { it.id == m.userId }?.let { who -> who.visitId?.let { FriendVisit(it, who.friend, o.place.place, o.visitDate, o.visitDate, who.rating ?: Rating.Solid, "") } }?.let { v -> Store.scope.launch { Store.report(v, null, reason) } }; Unit }
    Choice(reporting != null, { reporting = null }, L("Report this photo?"), null, listOf(DialogButton(L("Shows me without my permission")) { report(ReportReason.showsMe) }, DialogButton(L("Report"), ButtonKind.Destructive) { report("inappropriate") }))
}

internal fun mediaItems(all: List<Outing.Media>) = all.mapNotNull { m -> MediaFetch.resolve(m.url)?.let { MediaItem(m.id, if (m.kind == "video") MediaItem.Kind.Video else MediaItem.Kind.Photo, url = it) } }

/** Lays out the first of `options` whose words fit on one line, else the last (ViewThatFits). */
@Composable
fun FirstThatFits(modifier: Modifier = Modifier, vararg options: @Composable () -> Unit) = androidx.compose.ui.layout.SubcomposeLayout(modifier) { c ->
    var last: List<androidx.compose.ui.layout.Measurable> = emptyList()
    for ((i, o) in options.withIndex()) {
        last = subcompose(i, o)
        if (i == options.size - 1 || last.maxOf { it.maxIntrinsicWidth(Constraints.Infinity) } <= c.maxWidth) break
    }
    val ps = last.map { it.measure(c.copy(minHeight = 0)) }
    layout(ps.maxOf { it.width }, ps.maxOf { it.height }) { ps.forEach { it.placeRelative(0, 0) } }
}

@Composable
internal fun GuestFace(g: String) = Box(Modifier.size(40.dp).background(Ember.ink.copy(alpha = 0.07f), CircleShape), Alignment.Center) { Text(g.take(1).uppercase(), style = Typo.headline, color = Ember.ink2) }

@Composable
private fun GuestRow(g: String, o: Outing, v: Visit) {
    // Typed as a name by somebody else, and a friend of yours: not a stranger to send a link to.
    val known = Store.friend(g); val r = o.ratingOfGuest(g)
    @Composable fun row(mark: Boolean, under: Boolean) = Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            if (known != null) Avatar(known, 40.dp) else GuestFace(g)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(g, style = Typo.headline, color = Ember.ink)
                // Rated it on the web page their link opens: that says more than who they aren't.
                Text(r?.word ?: if (known == null) L("Not in your friends yet") else L("Hasn't rated it yet"), style = Typo.subheadline, color = Ember.ink2)
            }
            if (mark && r != null) RatingMark(r, 26.dp)
            if (known == null && !under) GuestLinkButton(v.id, g, v.place.name)
        }
        if (known == null && under) GuestLinkButton(v.id, g, v.place.name, wide = true)
    }
    FirstThatFits(Modifier.fillMaxWidth(), { row(true, false) }, { row(false, false) }, { row(true, true) })
}

/** Anyone not named is saved as "Someone else" or "Someone else 2", in English: translated as it's drawn. */
fun seatName(name: String): String {
    if (name == "You" || name == "Someone else") return loc(name)
    if (name.startsWith("Someone else ")) name.drop(13).toIntOrNull()?.let { return L("Someone else %lld", it) }
    return name
}

/** The bill on a shared visit: the total, how it was split, and everyone's part (yours in bold). */
@Composable
fun OutingBillCard(outing: Outing, modifier: Modifier = Modifier) {
    // As it is now: a tick shows before the page around it has loaded again.
    val o = OutingStore.byId[outing.id] ?: outing; val bill = o.bill ?: outing.bill ?: return
    val country = o.place.country ?: ""; val me = Session.user?.id; val large = LocalDensity.current.fontScale >= 1.6f
    val rows = (o.shares ?: emptyList()).map { s -> val mine = s.userId != null && (s.userId == me || (AppConfig.demo && s.userId == "me")); Triple(if (mine) L("You") else o.seat(s), s.amount, TabKey.of(s.userId, s.name)) }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        val total = Money.exact(bill.currency, bill.total, country) + if (rows.size == 1) "" else ", " + when (bill.mode) { OutingBill.Mode.Even -> L("split evenly"); OutingBill.Mode.Percent -> L("split by share"); OutingBill.Mode.Amount -> L("split by amount") }
        if (large) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(L("The bill"), style = TypoStep.Group.style, color = Ember.ink); Text(total, style = Typo.subheadline, color = Ember.ink2) }
        else Row { Text(L("The bill"), Modifier.weight(1f).alignByBaseline(), style = TypoStep.Group.style, color = Ember.ink); Text(total, Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2) }
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) {
            rows.forEachIndexed { i, (name, amount, key) ->
                val mine = key == TabKey.me; val st = Typo.body.copy(fontWeight = if (mine) FontWeight.SemiBold else FontWeight.Normal); val by = o.paidBy
                val state = when { by == null -> null; by == key -> L("Paid the bill"); key in (o.paid ?: emptyList()) -> L("Paid back"); key in (o.claimed ?: emptyList()) -> L("Says it's paid"); else -> null }
                val part = Money.exact(bill.currency, amount, country); val tick = by != null && by != key && amount > 0
                Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = if (!tick) 12.dp else if (state == null) 4.dp else 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                        // An amount never breaks in two: when both don't fit on a line, it goes under the name.
                        FirstThatFits(Modifier.fillMaxWidth(), { Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) { Text(name, Modifier.weight(1f), style = st, color = Ember.ink, maxLines = 1); Text(part, style = st, color = Ember.ink, maxLines = 1) } },
                            { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(name, style = st, color = Ember.ink); FitText(part, st, color = Ember.ink, minScale = 0.6f) } })
                        if (state != null) Text(state, style = Typo.subheadline, color = Ember.ink2)
                    }
                    if (tick) PaidTick(o, key, name)
                }
                if (i < rows.size - 1) Hairline(Modifier.padding(horizontal = 16.dp))
            }
        }
        if (rows.size > 1) BillTabRows(o)
    }
}

// MARK: - Guest links: for whoever was there and isn't one of your friends yet

/** Where a link made on the log form leads: the visit being logged, saved or not. `onMade`: the visit has to be shared when it's saved, even with nobody tagged. */
class GuestInvite(val visitID: String, val place: String, val onMade: (String) -> Unit = {})

/** Makes someone's link, to copy or to send from the share sheet with a ready message. `label` is told while it's busy. */
@Composable
fun GuestLinkMenu(visitID: String, name: String, place: String, modifier: Modifier = Modifier, onMade: (String) -> Unit = {}, label: @Composable (busy: Boolean) -> Unit) {
    var busy by remember { mutableStateOf(false) }; val c = LocalContext.current
    fun make(then: (String) -> Unit) {
        if (busy) return
        busy = true
        Store.scope.launch {
            val r = OutingStore.guestLink(visitID, name, place); busy = false
            if (r.error != null) { Store.fail(r.error); return@launch }
            onMade(name); then(r.text ?: r.url ?: "")
        }
    }
    TapMenu(listOf(MenuItem(L("Copy link"), "doc.on.doc") { make { Leave.copy(c, it); Store.banner = L("Invite copied. Paste it in WhatsApp or a text.") } },
        MenuItem(L("Send link"), "paperplane") { make { Leave.share(c, it, L("Add your rating on Chili")) } }), L("Invite %@", name), modifier) { label(busy) }
}

/** "Send link" next to a name. `wide`: under the name instead of beside it. */
@Composable
fun GuestLinkButton(visitID: String, name: String, place: String, wide: Boolean = false) {
    GuestLinkMenu(visitID, name, place, if (wide) Modifier.fillMaxWidth() else Modifier) { busy ->
        Row((if (wide) Modifier.fillMaxWidth() else Modifier).height(44.dp).background(Ember.wash, Capsule).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
            if (busy) Spinner(size = 16.dp) else Icon(sf("paperplane"), null, Modifier.size(18.dp), tint = Ember.ink)
            Text(L("Send link"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1, softWrap = false)
        }
    }
}

/** On a visit that isn't shared yet: the people you named who aren't your friends yet, each with a link to send. */
@Composable
fun GuestLinksSection(visit: Visit, modifier: Modifier = Modifier) {
    val guests = Store.guestNames(visit.with, visit.withIds)
    if (visit.outingId != null || guests.isEmpty()) return
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Text(L("Not in your friends yet"), style = Typo.headline, color = Ember.ink)
        Text(L("Send them a link to add their own rating. They'll see your visit when they open it."), style = Typo.subheadline, color = Ember.ink2)
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) { guests.forEachIndexed { i, g ->
            if (i > 0) Hairline(Modifier.padding(horizontal = 16.dp))
            val who: @Composable RowScope.() -> Unit = { GuestFace(g); Text(g, Modifier.weight(1f), style = Typo.headline, color = Ember.ink) }
            FirstThatFits(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp),
                { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { who(); GuestLinkButton(visit.id, g, visit.place.name) } },
                { Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { who() }; GuestLinkButton(visit.id, g, visit.place.name, wide = true) } })
        } }
    }
}
