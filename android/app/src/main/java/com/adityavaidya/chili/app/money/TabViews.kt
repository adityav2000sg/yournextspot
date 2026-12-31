package com.adityavaidya.chili.app.money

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
import com.adityavaidya.chili.app.pro.ProAsk
import com.adityavaidya.chili.app.pro.ProAsking
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.app.friends.*
import com.adityavaidya.chili.app.outings.*

// The tab's screens (TheTab.swift): everyone, one friend, the rows on a bill, and a whole trip.

data class TabPersonPage(val key: String) : Page

/** On Friends, while there's anything on it. */
@Composable
fun TabRow() {
    val pages = LocalPages.current; val s = TabStore.sums.firstOrNull()
    Box(Modifier.rowPress { pages.push(Route.Tab) }) { PlainRowLabel(L("The tab"), if (s == null) (if (TabStore.unsettled.isEmpty()) L("Everyone is settled up") else L("What's left from shared bills")) else if (s.amount > 0) L("%@ is coming back to you", s.words) else L("You owe %@", s.words)) }
}

@Composable
fun TabPage() {
    val pages = LocalPages.current; var ask by remember { mutableStateOf<ProAsk?>(null) }; var asked by remember { mutableStateOf<TabPerson?>(null) }
    LaunchedEffect(Unit) { TabStore.load() }
    ListPage(L("The tab"), refresh = { TabStore.load() }, top = 16.dp) {
        val t = TabStore
        if (t.failed) { item { LoadFailedRow(title = L("Couldn't add it up.")) { t.load() } }; return@ListPage }
        if (t.people.isEmpty()) { item { Text(if (t.loaded) L("Nothing on the tab. Say who paid on a shared bill and what's left adds up here.") else L("Adding it up…"), style = Typo.body, color = Ember.ink2) }; return@ListPage }
        item { Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            val sums = t.sums
            if (sums.isEmpty()) Text(if (t.unsettled.isEmpty()) L("Everyone is settled up.") else L("Nobody owes anything overall."), style = TypoStep.Title.style, color = Ember.ink)
            sums.forEach { s -> FitText(s.words, TypoStep.Hero.style, color = Ember.ink, minScale = 0.5f); Text(if (s.amount > 0) L("is coming back to you.") else L("is yours to pay."), style = TypoStep.Section.style, color = Ember.ink) }
        } }
        listOf(null to t.unsettled.filter { !it.youOwe }, L("You owe") to t.unsettled.filter { it.youOwe }, L("Settled up") to t.people.filter { it.square }).forEach { (title, people) ->
            if (people.isNotEmpty()) item { Column(Modifier.padding(top = 32.dp), Arrangement.spacedBy(12.dp)) {
                if (title != null) EmberTitle(title)
                Column(Modifier.fillMaxWidth().plate(corner(Corner.card))) { people.forEachIndexed { i, p ->
                    val opens = t.opens(p.key)
                    TabPersonRow(p, !opens) { if (opens) pages.push(TabPersonPage(p.key)) else { asked = p; ask = ProAsk.tab(TabStore.freeName) } }
                    if (i < people.size - 1) Hairline(Modifier.padding(start = 12.dp))
                } }
            } }
        }
        item { Text(L("Pay each other however you usually do. Chili only keeps the sums."), Modifier.padding(top = 32.dp), style = Typo.footnote, color = Ember.ink2) }
    }
    ProAsking(ask, { ask = null }) { asked?.let { pages.push(TabPersonPage(it.key)) }; asked = null }
    TabProblem()
}

@Composable
private fun TabPersonRow(p: TabPerson, pro: Boolean, tap: () -> Unit) {
    val sub = if (p.claimed) (if (p.youOwe) L("You've said you've paid") else L("Says they've paid")) else p.settledAt?.let { L("Since %@", DayText.dayMonth(it)) } ?: run {
        val places = p.bills.filter { !it.settled }.map { it.place }.distinct()
        if (places.isEmpty()) "" else if (places.size == 1) places[0] else L("%@ and %lld more", places[0], places.size - 1)
    }
    Row(Modifier.fillMaxWidth().rowPress(action = tap).padding(12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Avatar(p.friend, 40.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.full, style = Typo.headline, color = Ember.ink); Text(sub, style = Typo.subheadline, color = Ember.ink2) }
        Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(4.dp)) { p.totals.forEach { t -> Text((if (t.amount < 0 && !p.youOwe) "−" else "") + t.words, style = Typo.headline, color = Ember.ink, maxLines = 1) } }
        if (pro) ProPill()
        EmberChevron()
    }
}

/** A small "Pro" beside something that needs it. */
@Composable
internal fun ProPill() { Text("Pro", Modifier.background(Ember.wash, Capsule).padding(horizontal = 8.dp, vertical = 4.dp), style = scaled(12f, FontWeight.Bold, 1.35f), color = Ember.ink) }

@Composable
fun TabPersonView(key: String, bar: @Composable () -> Unit = { PageBar(TabStore.person(key)?.first ?: "") }) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val p = TabStore.person(key)
    var link by remember { mutableStateOf<String?>(null) }; var busy by remember { mutableStateOf(false) }; var undo by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(Unit) { if (!TabStore.loaded) TabStore.load(); if (TabStore.person(key)?.totals?.any { it.amount > 0 } == true) link = TabStore.link(key) }
    LaunchedEffect(undo) { if (undo != null) { delay(8000); undo = null } }
    fun settle(p: TabPerson) { busy = true; scope.launch { val b = TabStore.settle(p.key); busy = false; if (b != null) { if (!p.youOwe) TabStore.used(p.key); Haptics.verdictSaved(c); undo = b } } }
    Box(Modifier.fillMaxSize()) {
        ListPage("", bar = bar, top = 16.dp) {
            if (p == null) { item { if (TabStore.failed) LoadFailedRow(title = L("Couldn't add it up.")) { TabStore.load() } else if (TabStore.loaded) Text(L("Nothing on the tab."), style = Typo.body, color = Ember.ink2) else WaitingHere(Modifier.padding(top = 64.dp)) }; return@ListPage }
            item { Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
                if (p.square) Text(L("You and %@ are all square.", p.first), style = TypoStep.Title.style, color = Ember.ink)
                p.totals.forEach { t -> Text(if (t.amount > 0) L("%@ owes you", p.first) else L("You owe %@", p.first), style = TypoStep.Section.style, color = Ember.ink); FitText(t.words, TypoStep.Hero.style, color = Ember.ink, minScale = 0.5f) }
                if (p.claimed) Text(if (p.youOwe) L("You've said you've paid. It's settled once %@ agrees.", p.first) else L("%@ says it's paid.", p.first), Modifier.padding(top = 4.dp), style = Typo.body, color = Ember.ink2)
            } }
            val left = p.bills.filter { !it.settled }; val done = p.bills.filter { it.settled }
            if (left.isNotEmpty()) item { TabBills(left, p.first, Modifier.padding(top = 24.dp)) }
            if (!p.square) item { Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(12.dp)) {
                // Someone without Chili can't agree to it, so there your word settles it.
                if (p.youOwe) { if (!p.claimed) EmberButton(L("I've paid %@", p.first), enabled = !busy) { settle(p) } }
                else if (p.claimed) EmberButton(L("It arrived"), enabled = !busy) { settle(p) }
                else {
                    link?.let { url -> EmberButton(L("Send %@ the tab", p.first), enabled = !busy) { Leave.share(c, L("What's left from our last few bills") + "\n" + url); TabStore.used(key) } }
                    QuietButton(if (p.owesYou) L("%@ has paid", p.first) else L("Mark as settled"), enabled = !busy) { settle(p) }
                }
            } }
            if (done.isNotEmpty()) item { Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(12.dp)) { EmberTitle(L("Settled")); TabBills(done, p.first) } }
        }
        TickedOff(undo, Modifier.align(Alignment.BottomCenter)) { b -> undo = null; scope.launch { if (!TabStore.undo(b)) undo = b } }
    }
    TabProblem()
}

/** "Ticked off", with Undo, for a few seconds. */
@Composable
private fun TickedOff(batch: String?, modifier: Modifier, undo: (String) -> Unit) {
    var last by remember { mutableStateOf(batch) }; if (batch != null) last = batch
    AnimatedVisibility(batch != null, modifier.navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
        Row(Modifier.fillMaxWidth().iosShadow(Color.Black.copy(alpha = 0.18f), 14.dp, 4.dp, shape = Capsule).background(Theme.card, Capsule).padding(start = 20.dp, end = 12.dp).heightIn(min = 52.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            Text(L("Ticked off"), style = Typo.subheadline, color = Ember.ink); TextLink(L("Undo"), chevron = false) { last?.let(undo) }
        }
    }
}

@Composable
private fun TabBills(bills: List<TabPerson.Bill>, first: String, modifier: Modifier = Modifier) {
    // A minus only where some go the other way: when it's all yours to pay, the page has said so.
    val mixed = bills.any { it.amount > 0 } && bills.any { it.amount < 0 }
    Column(modifier.fillMaxWidth().plate(corner(Corner.card))) { bills.forEachIndexed { i, b ->
        Row(Modifier.fillMaxWidth().padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp)) {
            Column(Modifier.weight(1f).alignByBaseline(), Arrangement.spacedBy(4.dp)) { Text(b.place, style = Typo.body, color = Ember.ink); val day = DayText.dayMonth(b.visitDate); Text(if (b.youPaid) L("%@, you paid", day) else L("%@, %@ paid", day, first), style = Typo.subheadline, color = Ember.ink2) }
            Text(if (mixed) b.words else b.plain, Modifier.alignByBaseline(), style = Typo.headline, color = if (b.settled) Ember.ink2 else Ember.ink, maxLines = 1)
        }
        if (i < bills.size - 1) Hairline(Modifier.padding(start = 16.dp))
    } }
}

@Composable
private fun TabProblem() { val p = TabStore.problem; var last by remember { mutableStateOf("") }; if (p != null) last = p; Alert(p != null, { TabStore.problem = null }, L("The tab"), last, listOf(DialogButton(L("OK"), ButtonKind.Cancel))) }

// MARK: - On the bill itself

/** Under the shares: who paid, and the way to the tab with whoever it's between. */
@Composable
fun BillTabRows(outing: Outing) {
    // Everyone with a share, as the tab knows them.
    val seats = (outing.shares ?: emptyList()).map { s -> val k = TabKey.of(s.userId, s.name); k to if (k == TabKey.me) L("You") else outing.seat(s) }
    val by = outing.paidBy
    val payer = by?.let { b -> seats.firstOrNull { it.first == b }?.second ?: outing.people.firstOrNull { "u:" + it.id == b }?.first }
    // The one it's between: whoever paid, or the only one who still owes you.
    val other = if (by == null) null else if (by != TabKey.me) by.takeIf { seats.any { it.first == TabKey.me } } else seats.map { it.first }.filter { it != by && it !in (outing.paid ?: emptyList()) }.singleOrNull()
    var showing by remember { mutableStateOf<String?>(null) }; var ask by remember { mutableStateOf<ProAsk?>(null) }; var asked by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(outing.id) { TabStore.load() }
    Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) {
        TapMenu(seats.map { (k, n) -> MenuItem(n, checked = k == by) { Store.scope.launch { TabStore.payer(k, outing.id) } } }, L("Who paid?"), Modifier.fillMaxWidth()) {
            Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Text(L("Who paid?"), Modifier.weight(1f), style = Typo.body, color = Ember.ink)
                Text(payer ?: L("Choose"), style = Typo.headline, color = if (payer == null) Ember.link else Ember.ink)
                Icon(sf("chevron.up.chevron.down"), null, Modifier.size(16.dp), tint = Ember.ink3)
            }
        }
        val p = other?.let { TabStore.person(it) }
        if (p != null) {
            Hairline(Modifier.padding(start = 16.dp))
            Row(Modifier.rowPress { if (TabStore.opens(p.key)) showing = p.key else { asked = p.key; ask = ProAsk.tab(TabStore.freeName) } }.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                // Who owes whom, over everything between you: under one bill, a bare amount read as that bill's.
                val t = p.totals.singleOrNull()
                if (t != null) Text(if (t.amount > 0) L("%@ owes you %@", p.first, t.words) else L("You owe %@ %@", p.first, t.words), Modifier.weight(1f), style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink)
                else { Text(L("Your tab with %@", p.first), Modifier.weight(1f), style = Typo.body, color = Ember.ink); if (p.totals.isEmpty()) Text(L("Settled up"), style = Typo.headline, color = Ember.ink, maxLines = 1) }
                EmberChevron()
            }
        }
    }
    ProAsking(ask, { ask = null }) { showing = asked; asked = null }
    SheetFor(showing, { showing = null }) { k -> TabPersonView(k) { SheetBar(TabStore.person(k)?.first ?: "") } }
}

/** Beside a share: open, said to be paid, or paid. */
@Composable
fun PaidTick(outing: Outing, key: String, name: String) {
    val c = LocalContext.current; val paid = key in (outing.paid ?: emptyList()); val said = key in (outing.claimed ?: emptyList())
    // Whoever paid the bill says it arrived; whoever owes says it's sent. A payer without Chili can't, so anyone can.
    val sure = outing.paidBy == TabKey.me || outing.paidBy?.startsWith("n:") == true; val can = sure || (key == TabKey.me && !paid)
    Box((if (can) Modifier.pressable(feel = null) { Haptics.verdictSaved(c); Store.scope.launch { TabStore.paid(key, if (sure) !paid else !said, outing.id, sure) } } else Modifier).size(40.dp, 44.dp)
        .semantics { contentDescription = if (key == TabKey.me) L("You've paid") else L("%@ has paid", name); stateDescription = if (paid) L("Yes") else if (said) L("Said so") else L("Not yet"); selected = paid }, Alignment.Center) {
        AnimatedContent(if (paid) "checkmark.circle.fill" else if (said) "circle.dotted" else "circle", transitionSpec = { (scaleIn(Weight.settle(), 0.7f) + fadeIn()) togetherWith fadeOut() }, label = "paid") { Icon(sf(it), null, Modifier.size(26.dp), tint = if (paid) Ember.yes else Ember.ink3) }
    }
}

// MARK: - A whole trip

/** On a trip with shared bills in it. `ids`: the shared visits of those days (the trip's page works them out). */
@Composable
fun TripTabRow(title: String, ids: List<String>) {
    if (ids.isEmpty()) return
    val free = ProGate.active() || !ProGate.canBuy(); var ask by remember { mutableStateOf<ProAsk?>(null) }; var showing by remember { mutableStateOf(false) }
    Box(Modifier.rowPress { if (free) showing = true else ask = ProAsk.tab(TabStore.freeName) }) { PlainRowLabel(L("Settle the trip"), L("Every shared bill, in as few payments as possible"), badge = if (free) null else ({ ProPill() })) }
    ProAsking(ask, { ask = null }) { showing = true }
    Sheet(showing, { showing = false }) { TripTabView(title, ids) }
}

private class TripWho(val key: String, val userId: String?, val name: String?, val avatar: Long?) {
    val me = key == TabKey.me; val shown = if (me) L("You") else if (userId == null) name?.let(::loc) ?: L("Someone") else FirstName.of(name ?: ""); val friend = Friend(userId ?: "contact-$name", name ?: "", avatar) }
private class TripPay(val from: TripWho, val to: TripWho, currency: String, country: String?, amount: Double) {
    val words = Money.exact(currency, amount, country ?: "")
    // Each way round is a sentence of its own, so other languages can say it right.
    val line = if (from.me) L("You pay %@", to.shown) else if (to.me) L("%@ pays you", from.shown) else L("%@ pays %@", from.shown, to.shown)
    /** For everyone: "you" is nobody in particular there. */
    fun sent(my: String) = L("%@ pays %@", if (from.me) my else from.shown, if (to.me) my else to.shown) + ": " + words
}
private class TripGot(val bills: Int, val batch: String?, val payments: List<TripPay>)

@Composable
private fun ColumnScope.TripTabView(title: String, ids: List<String>) {
    val c = LocalContext.current; val scope = rememberCoroutineScope()
    var got by remember { mutableStateOf<TripGot?>(null) }; var failed by remember { mutableStateOf(false) }; var busy by remember { mutableStateOf(false) }; var undo by remember { mutableStateOf<String?>(null) }
    suspend fun load(settle: Boolean) {
        if (AppConfig.demo) {
            val me = TripWho(TabKey.me, "me", "You", null); val arjun = TripWho("u:f-arjun", "f-arjun", "Arjun", null); val mei = TripWho("u:f-mei", "f-mei", "Mei", null)
            got = TripGot(ids.size, null, if (settle) emptyList() else listOf(TripPay(mei, me, "¥", "JP", 21_400.0), TripPay(arjun, mei, "¥", "JP", 6_250.0))); return
        }
        failed = false
        val r = quiet { Api.call<JsonElement>("POST", "/tab/trip", buildJsonObject { putJsonArray("outingIds") { ids.take(120).forEach { add(it) } }; put("settle", settle) }) }
        if (r == null) { failed = got == null; if (settle) TabStore.problem = L("That didn't go through. Try again."); return }
        fun num(e: JsonElement?) = (e as? JsonPrimitive)?.content?.toDoubleOrNull() ?: 0.0
        fun who(e: JsonElement?) = TripWho(e?.str("key") ?: "", e?.str("userId"), e?.str("name"), (e?.field("avatarVersion") as? JsonPrimitive)?.longOrNull)
        got = TripGot(num(r.field("bills")).toInt(), r.str("batch"), (r.field("payments") as? JsonArray ?: JsonArray(emptyList())).map { TripPay(who(it.field("from")), who(it.field("to")), it.str("currency") ?: "", it.str("country"), num(it.field("amount"))) })
        if (settle) { Haptics.verdictSaved(c); undo = r.str("batch"); TabStore.load() }
    }
    LaunchedEffect(Unit) { load(false) }
    LaunchedEffect(undo) { if (undo != null) { delay(8000); undo = null } }
    SheetBar(title)
    Box(Modifier.weight(1f)) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 48.dp), Arrangement.spacedBy(24.dp)) {
            val r = got
            if (r == null) { if (failed) LoadFailedRow(title = L("Couldn't add it up.")) { load(false) } else WaitingHere(Modifier.padding(top = 64.dp)) } else {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(if (r.payments.isEmpty()) L("Everyone is settled up.") else if (r.payments.size == 1) L("One payment and it's settled.") else L("%lld payments and it's settled.", r.payments.size), style = TypoStep.Title.style, color = Ember.ink)
                if (r.bills < ids.size) Text(L("Bills that don't say who paid aren't in it."), style = Typo.body, color = Ember.ink2)
            }
            if (r.payments.isNotEmpty()) {
                Column(Modifier.fillMaxWidth().plate(corner(Corner.card))) { r.payments.forEachIndexed { i, p ->
                    Row(Modifier.fillMaxWidth().padding(12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Avatar(p.from.friend, 40.dp); Text(p.line, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); Text(p.words, style = Typo.headline, color = Ember.ink, maxLines = 1) }
                    if (i < r.payments.size - 1) Hairline(Modifier.padding(start = 12.dp))
                } }
                EmberButton(L("Send it to everyone")) { val my = FirstName.of(Session.user?.displayName ?: ""); Leave.share(c, (listOf(title) + r.payments.map { it.sent(my) }).joinToString("\n")) }
                QuietButton(L("Everyone has paid"), enabled = !busy) { busy = true; scope.launch { load(settle = true); busy = false } }
            }
            }
        }
        TickedOff(undo, Modifier.align(Alignment.BottomCenter)) { b -> undo = null; scope.launch { if (TabStore.undo(b)) load(false) else undo = b } }
    }
    TabProblem()
}
