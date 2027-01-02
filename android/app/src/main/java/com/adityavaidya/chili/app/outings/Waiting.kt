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
import com.adityavaidya.chili.core.WaitingItem.Kind

// Waiting on you on Home and the full list (WaitingInbox.swift). Each is a yes or a no: a cross or a tick. Rating comes second.

private const val MOST = 3
/** Whether the full list is up. */
object WaitingPage { var up by mutableStateOf(false) }

/** Home: the first few things waiting on you. The section isn't there at all when nothing is. */
@Composable
fun OnYourPlate(modifier: Modifier = Modifier, onRate: () -> Unit, onAll: () -> Unit) {
    val items = WaitingInbox.items()
    LaunchedEffect(Unit) { OutingStore.load() }
    AnimatedVisibility(items.isNotEmpty(), modifier, enter = fadeIn(Weight.fade()) + expandVertically(Weight.settle()), exit = fadeOut(Weight.fade()) + shrinkVertically(Weight.settle())) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                EmberTitle(L("Waiting on you"), Modifier.weight(1f).alignByBaseline())
                if (items.size > MOST) TextLink(L("See all %lld", items.size), Modifier.alignByBaseline(), action = onAll)
            }
            WaitingList(items.take(MOST), onRate = onRate)
        }
    }
}

/** "See all": everything waiting, as rows. Inside a sheet. */
@Composable
fun ColumnScope.WaitingAllView(onRate: () -> Unit) {
    val close = LocalDismiss.current; val items = WaitingInbox.items()
    SheetBar("", close)
    // Pulled down: friends' tags, your visits (something logged on another phone answers a row) and the calendar.
    PullToRefresh({ OutingStore.load(); Store.refresh(); WaitingInbox.scan() }, Modifier.weight(1f).fillMaxWidth()) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 48.dp).navigationBarsPadding()) {
            if (items.isEmpty()) Column(Modifier.fillMaxWidth().padding(top = 48.dp), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Icon(sf("checkmark.circle.fill"), null, Modifier.size(38.dp), tint = Ember.kicker); Text(L("All caught up"), style = TypoStep.Section.style, color = Ember.ink)
            } else WaitingParts(items, { go -> close(); Store.scope.launch { delay(450); go() } }, onRate)
        }
    }
}

/** People, this week, your past, and around you: each under its own heading, and only while there's something in it. `leave`: the other screen opens from the app's root, so this one gets out of the way first. */
@Composable
private fun WaitingParts(items: List<WaitingItem>, leave: (() -> Unit) -> Unit, onRate: () -> Unit) = Column(Modifier.fillMaxWidth().animateContentSize(Weight.settle()), Arrangement.spacedBy(32.dp)) {
    Text(L("Waiting on you"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
    fun part(k: Kind) = when (k) { is Kind.Invite, is Kind.Request, is Kind.Who -> 0; is Kind.Rate, is Kind.Unnamed, is Kind.Unfinished, is Kind.Half -> 1; is Kind.Past, is Kind.Imports -> 2; is Kind.Trip -> 3 }
    val titles = listOf(L("People"), L("This week"), L("Your past"), L("Around you"))
    titles.forEachIndexed { n, t ->
        val mine = items.filter { part(it.kind) == n }; val rows = mine.filter { it.kind !is Kind.Past }; val past = mine.firstNotNullOfOrNull { (it.kind as? Kind.Past)?.past }
        if (mine.isNotEmpty()) key(n) { Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            EmberTitle(t)
            if (past != null) PastDays(past, leave)
            if (rows.isNotEmpty()) WaitingList(rows, opensSpots = false, present = leave, onRate = onRate)
        } }
    }
}

/** Four of the days themselves, how many there are, and one way in. */
@Composable
private fun PastDays(p: WaitingInbox.Past, leave: (() -> Unit) -> Unit) = Column(Modifier.padding(top = 8.dp), Arrangement.spacedBy(16.dp)) {
    Row(Modifier.fillMaxWidth().clearAndSetSemantics { }, Arrangement.spacedBy(8.dp)) { p.days.take(4).forEach { (d, kind) -> com.adityavaidya.chili.app.past.DayTile(d, kind, Modifier.weight(1f)) } }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(pastTitle(p), style = TypoStep.Title.style, color = Ember.ink)
        Text(pastLine(p), style = Typo.subheadline, color = Ember.ink2)
        p.source?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
    }
    EmberButton(L("Check past visits")) { leave { AppRouter.openCalendar = true } }
}

@Composable
private fun WaitingList(items: List<WaitingItem>, opensSpots: Boolean = true, present: (() -> Unit) -> Unit = { it() }, onRate: () -> Unit) {
    Column(Modifier.fillMaxWidth().animateContentSize(Weight.settle())) { items.forEachIndexed { i, item -> key(item.id) { Column { if (i > 0) Hairline(); WaitingRow(item, opensSpots, present, onRate) } } } }
}

private enum class Stage { Ask, Rate, RateLater, Saved, Leaving }

/** One question: what it's about, then a cross and a tick. A tick on a visit opens the five verdicts under it. */
@Composable
private fun WaitingRow(item: WaitingItem, opensSpots: Boolean, present: (() -> Unit) -> Unit, onRate: () -> Unit) {
    val c = LocalContext.current; val view = LocalView.current; val pages = LocalPages.current; val a = WaitingAnswers; val k = item.kind
    var picked by remember { mutableStateOf<Rating?>(null) }
    // Put off once already: the way out is now Skip, so nothing can wait here for ever.
    var reopened by remember { mutableStateOf(false) }
    val stage = when { a.saved?.item?.id == item.id -> Stage.Saved; item.id in a.leaving -> Stage.Leaving; item.id in a.rating -> Stage.Rate; item.confirmed -> Stage.RateLater; else -> Stage.Ask }

    /** A calendar meal or a stay: never asked about again. */
    fun drop() { if (k is Kind.Rate) { k.bookings.forEach(WaitingInbox.hideBooking); DwellLog.remove(k.place.id) } }
    fun yes() {
        a.keep(item.id)
        when (k) {
            is Kind.Request -> Store.scope.launch { Store.acceptRequest(k.friend) }
            is Kind.Who -> Store.scope.launch { OutingStore.answer(k.question, true) }
            is Kind.Rate -> { a.confirm(item); a.openRating(item) }
            // Logged it yourself already: the tick joins the two up, and there's nothing left to rate.
            is Kind.Invite -> if (OutingStore.accept(k.outing)) a.openRating(item)
            else -> {}
        }
    }
    fun no() = a.cross(item) {
        when (k) {
            is Kind.Request -> Store.dropRequest(k.friend)
            is Kind.Who -> Store.scope.launch { OutingStore.answer(k.question, false) }
            is Kind.Rate -> drop()
            is Kind.Invite -> {
                // Your calendar may have the same booking: you've answered it, so it doesn't come up next.
                WaitingInbox.bookings().filter { it.place.id == k.outing.place.place.id && DayText.day(it.date) == DayText.day(k.outing.visitDate) }.forEach(WaitingInbox.hideBooking)
                Store.scope.launch { OutingStore.decline(k.outing.id) }
            }
            else -> {}
        }
    }
    /** One tap: logged with just the verdict. The pick shows for a moment, then the row goes. */
    fun rate(r: Rating) {
        if (picked != null) return
        picked = r; Haptics.verdictSaved(c)
        Store.scope.launch {
            delay(420)
            val index = WaitingInbox.items().indexOfFirst { it.id == item.id }.coerceAtLeast(0)
            val id = when (k) {
                is Kind.Rate -> { val v = WaitingInbox.quickRate(k.place, r, k.date); k.bookings.forEach(WaitingInbox.bookingDone); DwellLog.remove(k.place.id); v.id }
                is Kind.Invite -> { OutingStore.rate(k.outing, r); Store.visits.firstOrNull { it.outingId == k.outing.id }?.id }
                else -> null
            }
            a.closeRating(item)
            if (id != null) a.hold(WaitingAnswers.Saved(item, index, r, id))
            @Suppress("DEPRECATION") view.announceForAccessibility(L("%@, saved", r.word))
        }
    }

    val large = LocalDensity.current.fontScale >= 1.6f
    val open: (() -> Unit)? = when (k) {
        is Kind.Invite -> ({ present { AppRouter.openOuting = k.outing.id } })
        is Kind.Rate -> if (opensSpots) ({ pages.push(Route.Place(k.place)) }) else null
        is Kind.Imports -> ({ present(onRate) })
        is Kind.Trip -> ({ present { Social.showTrip = true } })
        is Kind.Unnamed -> ({ present { WaitingInbox.openUnnamed(k.log) } })
        is Kind.Past -> ({ present { AppRouter.openCalendar = true } })
        is Kind.Unfinished -> ({ present { AppRouter.fullCard = AppRouter.FullCard(visitId = k.visit.id) } })
        is Kind.Half -> ({ present { AppRouter.fullCard = AppRouter.FullCard(place = k.log.place, date = k.log.booked) } })
        else -> null
    }
    val about: @Composable (Modifier) -> Unit = { m ->
        Row((if (open != null) m.pressable(shrink = false, action = open) else m).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Thumb(k)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(title(k), style = Typo.headline, color = Ember.ink, maxLines = 4, overflow = TextOverflow.Ellipsis)
                Crossfade(subtitle(item, stage), animationSpec = Weight.fade(), label = "line") { Text(it, style = Typo.subheadline, color = Ember.ink2, maxLines = if (large) 3 else 2, overflow = TextOverflow.Ellipsis) }
                // Where Chili got the idea that you were there, while it's still a question.
                if (stage == Stage.Ask && k is Kind.Rate) (k.bookings.firstOrNull()?.source ?: if (k.stayed) L("From your location: you stayed a while") else null)?.let { Text(it, style = Typo.subheadline, color = Ember.ink2) }
            }
        }
    }
    val trailing: @Composable () -> Unit = {
        when (stage) {
            Stage.Leaving -> TextLink(L("Undo"), chevron = false) { a.undo(item) }
            Stage.RateLater -> TextLink(L("Rate"), chevron = false) { reopened = true; a.openRating(item) }
            Stage.Saved -> TextLink(L("Add more"), Modifier.semantics { contentDescription = L("Add photos, dishes and the bill") }) { a.saved?.let { s -> a.clearSaved(); present { AppRouter.fullCard = AppRouter.FullCard(visitId = s.visitID) } } }
            Stage.Rate -> {}
            Stage.Ask -> if (item.isQuestion) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                YesNoButton(false, when (k) { is Kind.Request -> L("Not now"); is Kind.Who -> L("Somebody else"); else -> L("I wasn't there") }) { no() }
                YesNoButton(true, when (k) { is Kind.Request -> L("Say yes"); is Kind.Who -> L("Yes, that's them"); else -> L("I was there") }) { yes() }
            } else EmberChevron()
        }
    }
    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp).animateContentSize(Weight.settle()), Arrangement.spacedBy(8.dp)) {
        // Room for a two-line question on every row, so they're all the same height.
        if (large) Column(Modifier.heightIn(min = 66.dp), Arrangement.spacedBy(16.dp)) { about(Modifier.fillMaxWidth()); trailing() }
        else Row(Modifier.heightIn(min = 66.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { about(Modifier.weight(1f)); trailing() }
        if (stage == Stage.Rate) Column(Modifier.padding(top = 12.dp), Arrangement.spacedBy(8.dp)) {
            val quiet = Modifier.alpha(if (picked == null) 1f else 0f)
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(L("How was it?"), Modifier.weight(1f), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                Box(quiet.pressable(enabled = picked == null) {
                    // You were there and don't want to rate it: your yes stands, and it stops waiting.
                    if (reopened) { if (k is Kind.Invite) OutingStore.skip(k.outing.id) else drop() }
                    a.closeRating(item)
                }.heightIn(min = 44.dp), Alignment.Center) { Text(if (reopened) L("Skip") else L("Later"), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2) }
            }
            VerdictButtons(picked, said = (k as? Kind.Invite)?.outing?.youSaid) { rate(it) }
            Box(quiet.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Add photos, dishes and the bill")) {
                if (picked == null) {
                    when (k) { is Kind.Rate -> present { AppRouter.fullCard = AppRouter.FullCard(place = k.place, date = k.date) }; is Kind.Invite -> present { AppRouter.fullCard = AppRouter.FullCard(outingId = k.outing.id) }; else -> {} }
                    // Closed without saving, it's back to "Rate", in the same place.
                    a.closeRating(item)
                }
            } }
        }
    }
}

/** The name never changes as you answer, so the row holds still: only the line under it does. */
private fun title(k: Kind) = when (k) {
    is Kind.Rate -> k.place.name
    is Kind.Invite -> k.outing.place.name
    is Kind.Request -> k.friend.name
    is Kind.Who -> L("Is %@ “%@”?", k.question.who, k.question.name)
    is Kind.Imports -> L("%lld imported spots to rate", k.places.size)
    is Kind.Trip -> L("In %@?", k.trip.city)
    is Kind.Unnamed -> L("Which place was it?")
    is Kind.Past -> pastTitle(k.past)
    is Kind.Unfinished -> L("Finish your visit to %@", k.visit.place.name)
    is Kind.Half -> L("Finish your visit to %@", k.log.place.name)
}

private fun pastTitle(p: WaitingInbox.Past) = L("%lld past visits found in your calendar", p.days.size)
private fun pastLine(p: WaitingInbox.Past) = L("The oldest is from %@", Days.say(p.days.last().first, "MMMMyyyy"))

private fun subtitle(item: WaitingItem, stage: Stage): String {
    val k = item.kind
    if (stage == Stage.Leaving) return if (k is Kind.Request) L("Request removed") else if (k is Kind.Who) L("Somebody else") else L("You weren't there")
    if (stage == Stage.Saved) WaitingAnswers.saved?.let { return L("%@, saved", it.rating.word) }
    return when (k) {
        is Kind.Rate -> if (stage == Stage.Ask) L("Were you there %@?", DayText.whenWords(k.date)) else if (k.bookings.isEmpty()) DayText.whenStart(k.date) else L("%@, from your calendar", DayText.whenStart(k.date))
        is Kind.Invite -> if (stage == Stage.Ask) L("%@ added you", k.outing.inviterName) + ", " + DayText.whenWords(k.outing.visitDate)
            // Who came is settled the moment you say yes, so it's stated and never asked.
            else if (k.outing.names.isEmpty()) DayText.whenStart(k.outing.visitDate) else L("With %@", Outing.list(k.outing.names))
        is Kind.Request -> k.friend.mutualFriends?.takeIf { it > 0 }?.let { L("%lld friends in common", it) } ?: L("Wants to be friends")
        is Kind.Who -> L("The name you typed at %@, %@", k.question.place, DayText.whenWords(k.question.visitDate))
        is Kind.Imports -> L("One tap each and they're on your map")
        is Kind.Trip -> L("%lld spots your friends love here", k.trip.places.size)
        is Kind.Unnamed -> L("%@, %@", k.log.rating.word, DayText.whenWords(k.log.date))
        is Kind.Past -> pastLine(k.past)
        is Kind.Unfinished, is Kind.Half -> L("What you added isn't saved yet")
    }
}

@Composable
private fun Thumb(k: Kind) {
    val photo: @Composable (Place) -> Unit = { PlaceThumb(it, Modifier.size(56.dp), side = 56.dp, cornerRadius = Corner.small) }
    when (k) {
        is Kind.Rate -> photo(k.place)
        is Kind.Invite -> Box { photo(k.outing.place.place); k.outing.invitedBy?.let { Box(Modifier.align(Alignment.BottomEnd).offset(8.dp, 8.dp).background(Theme.ground, CircleShape).padding(4.dp)) { Avatar(it, 27.dp) } } }
        is Kind.Request -> Avatar(k.friend, 56.dp)
        is Kind.Who -> Avatar(k.question.person, 56.dp)
        is Kind.Imports -> k.places.firstOrNull()?.let { photo(it) }
        is Kind.Trip -> k.trip.places.firstOrNull()?.let { photo(it.place.place) }
        is Kind.Unnamed -> RatingMark(k.log.rating, 56.dp)
        is Kind.Unfinished -> photo(k.visit.place)
        is Kind.Half -> photo(k.log.place)
        is Kind.Past -> com.adityavaidya.chili.app.past.DayLeaf(k.past.days[0].first)
    }
}
