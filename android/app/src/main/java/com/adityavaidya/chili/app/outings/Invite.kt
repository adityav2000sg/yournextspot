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
import androidx.compose.ui.layout.onSizeChanged

// Shared visits (Outings.swift, Reveal.swift): the invite, everyone's verdicts turned over together, and the faces on a visit.

/** One person's verdict on a shared visit. `isIn`: they've rated it, and you'll see it once you have. */
class TableTake(val friend: Friend, val name: String, val rating: Rating?, val isMe: Boolean = false, val isIn: Boolean = false) {
    companion object {
        /** "You both said Would go back." / "You rated it differently." Nothing until you and somebody else have rated. */
        fun agreement(all: List<TableTake>): String? {
            val rated = all.mapNotNull { it.rating }; val first = rated.firstOrNull() ?: return null
            if (rated.size < 2 || all.none { it.isMe && it.rating != null }) return null
            if (rated.all { it == first }) return if (rated.size == 2) L("You both said %@.", first.word) else L("You all said %@.", first.word)
            return L("You rated it differently.")
        }
    }
}

/** Everyone's verdict, you first, then people on Chili, then the names typed in. */
val Outing.takes: List<TableTake> get() {
    val me = Session.user; val mine = Store.visits.firstOrNull { it.outingId == id }?.rating
    return listOf(TableTake(Friend(me?.id ?: "me", me?.displayName ?: L("You"), me?.avatarVersion), L("You"), mine, isMe = true)) +
        people.filter { it.id != me?.id }.map { TableTake(it.friend, it.first, if (it.joined) it.rating else null, isIn = it.rated == true) } +
        guestNames.map { TableTake(Friend("contact-$it", it), it, ratingOfGuest(it)) }
}
/** Whose share it is, by first name. */
fun Outing.seat(s: Outing.Share): String = s.userId?.let { id -> people.firstOrNull { it.id == id }?.first } ?: s.name?.let(::seatName) ?: L("Someone")

/** The table's verdicts side by side. `shown` is false for the moment before they turn over together. */
@Composable
fun TakeGrid(takes: List<TableTake>, modifier: Modifier = Modifier, shown: Boolean = true) {
    val across = if (LocalDensity.current.fontScale >= 1.6f) 1 else 2
    val turned by androidx.compose.animation.core.animateFloatAsState(if (shown) 1f else 0f, Weight.settle(), label = "turn")
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        takes.chunked(across).forEach { row -> Row(Modifier.height(IntrinsicSize.Min), Arrangement.spacedBy(12.dp)) {
            row.forEach { t ->
                val tint = t.rating?.color; val quiet = Ember.ink.copy(alpha = 0.05f)
                Column(Modifier.weight(1f).fillMaxHeight().heightIn(min = 138.dp).background(if (tint == null) quiet else lerp(quiet, tint.copy(alpha = 0.13f), turned), corner(Corner.tile)).padding(16.dp)
                    .clearAndSetSemantics { contentDescription = t.name + ": " + (t.rating?.word ?: L("not rated yet")) }, Arrangement.spacedBy(12.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Avatar(t.friend, 26.dp); Text(t.name, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink) }
                    Spacer(Modifier.weight(1f))
                    val r = t.rating
                    if (r != null) { RatingMark(r, 30.dp, modifier = Modifier.alpha(turned)); Text(r.word, Modifier.alpha(turned), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2) }
                    else Text(if (t.isMe) L("You haven't rated it") else if (t.isIn) L("Rated it. Add yours to see.") else L("Hasn't rated it yet"), Modifier.alpha(turned), style = Typo.subheadline, color = Ember.ink2)
                }
            }
            repeat(across - row.size) { Spacer(Modifier.weight(1f)) }
        } }
    }
}

/** Overlapping faces: up to three, then "+2" for the rest. `ring`: the page's colour on a page, white over a photo. */
@Composable
fun PeopleFaces(people: List<Friend>, size: Dp = 26.dp, ring: Color = Color.White, modifier: Modifier = Modifier) {
    OverlapRow(size * 0.3f, modifier.clearAndSetSemantics { contentDescription = L("With %@", Outing.list(people.map { it.name })) }) {
        people.take(3).forEach { Box(Modifier.clip(CircleShape).ringed(ring, 1.5.dp)) { Avatar(it, size) } }
        if (people.size > 3) Box(Modifier.size(size).background(Theme.inkOnLight, CircleShape).ringed(ring, 1.5.dp), Alignment.Center) { Text("+${people.size - 3}", style = Typo.body.copy(fontSize = fixedSp(size.value * 0.4f), fontWeight = FontWeight.Bold), color = Color.White, maxLines = 1) }
    }
}

/** The people you were with, in the corner of a visit's card. Nothing at all when it was just you. */
@Composable
fun VisitFaces(visit: Visit, modifier: Modifier = Modifier, size: Dp = 26.dp, ring: Color = Color.White) {
    val people = companyFaces(visit, visit.outingId?.let { OutingStore.byId[it] })
    if (people.isNotEmpty()) PeopleFaces(people, size, ring, modifier)
}

// MARK: - The invite

/** "Priya added you at Bar Cicheti": were you there? Yes or no first. After a yes the five verdicts, and the full form for photos, dishes and notes. */
@Composable
fun OutingInviteSheet(outingId: String?, onDismiss: () -> Unit) = SheetFor(outingId, onDismiss, Detent.Snug) { id ->
    val close = LocalDismiss.current; val c = LocalContext.current; val scope = rememberCoroutineScope()
    var got by remember(id) { mutableStateOf<Outing?>(null) }; var loaded by remember(id) { mutableStateOf(false) }
    var saidYes by remember(id) { mutableStateOf(false) }; var picked by remember(id) { mutableStateOf<Rating?>(null) }
    LaunchedEffect(id) { got = OutingStore.get(id); loaded = true }
    val large = LocalDensity.current.fontScale >= 1.6f
    SheetBar(L("Added by a friend"), close)
    val o = OutingStore.byId[id] ?: got
    if (o == null) {
        if (loaded) Text(L("That shared visit isn't there any more."), Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp, vertical = 48.dp), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
        // A steady stand-in while the shared visit loads: no spinner.
        else Column(Modifier.padding(Theme.margin.dp).semantics { contentDescription = L("Loading") }, Arrangement.spacedBy(16.dp)) { Box(Modifier.fillMaxWidth().height(260.dp).background(Ember.wash, corner(Corner.hero))); PlaceholderLines(3) }
        return@SheetFor
    }
    val asking = !(!o.invited && picked == null) && !(saidYes || o.accepted)
    val answers: @Composable () -> Unit = { Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        QuietButton(L("Wasn't me"), Modifier.weight(1f)) { Store.scope.launch { OutingStore.decline(o.id) }; close() }
        // Joined up with the visit you'd logged yourself: nothing left to do here.
        EmberButton(L("I was there"), Modifier.weight(1f)) { WaitingAnswers.keep("invite|" + o.id); if (OutingStore.accept(o)) saidYes = true else close() }
    } }
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 32.dp).then(if (large && asking) Modifier else Modifier.navigationBarsPadding()), Arrangement.spacedBy(24.dp)) {
        val moment = o.moment?.let(::loc)?.takeIf { it.isNotEmpty() }
        PlaceHero(o.place.place, o.place.name, listOfNotNull(DayText.full(o.visitDate), moment).joinToString(", "), Modifier.clip(corner(Corner.hero)), if (large) 180.dp else 260.dp) { if (o.faces.isNotEmpty()) PeopleFaces(o.faces, 36.dp) }
        AnimatedContent(if (!o.invited && picked == null) 0 else if (saidYes || o.accepted) 2 else 1, transitionSpec = { fadeIn(Weight.settle()) togetherWith fadeOut(Weight.settle()) using SizeTransform(clip = false) { _, _ -> Weight.settle() } }, label = "ask") { step ->
            when (step) {
                0 -> Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(24.dp)) {
                    Text(L("It's in your Passport already."), style = Typo.body, color = Ember.ink2)
                    // Its page opens over the app, so this has to be gone first.
                    Store.visits.firstOrNull { it.outingId == o.id }?.let { v -> QuietButton(L("Open the visit"), Modifier.fillMaxWidth()) { close(); Store.scope.launch { delay(700); com.adityavaidya.chili.app.log.VisitDoors.open(v) } } }
                }
                1 -> Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(L("Were you there?"), style = TypoStep.Title.style, color = Ember.ink)
                        Text(if (o.names.size > 1) L("%@ added you, with %@.", o.inviterName, Outing.list(o.names.filter { it != o.inviterName })) else L("%@ added you.", o.inviterName), style = Typo.body, color = Ember.ink2)
                    }
                    if (!large) answers()
                }
                else -> Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(L("How was it?"), style = TypoStep.Title.style, color = Ember.ink)
                            val said = o.youSaid; val rated = o.alreadyRated
                            val line = if (said != null) L("You said %@ on the web. Tap it to keep it, or change your mind.", said.word)
                                // That it's in, never what it says: nobody is swayed before they've said their own.
                                else if (rated.size == 1) L("%@'s rating is in. Add yours to see it.", rated[0]) else if (rated.isNotEmpty()) L("%@ have rated it. Add yours to see what they said.", Outing.list(rated)) else null
                            if (line != null) Text(line, style = Typo.body, color = Ember.ink2)
                        }
                        VerdictButtons(picked, said = o.youSaid) { r ->
                            picked = r; Haptics.verdictSaved(c)
                            scope.launch { delay(420); OutingStore.rate(o, r); Store.banner = L("%@: %@. Add photos and dishes any time.", o.place.name, r.word); close() }
                        }
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        QuietButton(L("Add photos, dishes and the bill"), enabled = picked == null) { AppRouter.fullCard = AppRouter.FullCard(outingId = o.id); close() }
                        Box(Modifier.pressable(enabled = picked == null) { close() }.fillMaxWidth().heightIn(min = 48.dp), Alignment.Center) { Text(L("Later"), style = Typo.headline, color = Ember.ink2) }
                    }
                    Text(L("Everyone who was there sees the day, the bill and your rating. What you had and your notes stay yours, and your photos follow your Privacy settings."), style = Typo.caption, color = Ember.ink2)
                }
            }
        }
    }
    if (large && asking) Box(Modifier.background(Theme.ground).padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) { answers() }
}

// MARK: - The reveal: everyone's verdict turns over together, once yours is in. Shown once, by itself. It asks for nothing.

object Reveal {
    private val shown = HashSet<String>()
    /** The visit as it is now that yours is in. Nothing when nobody else has rated it: there's nothing to turn over. */
    fun offer(o: Outing) {
        val takes = o.takes
        if (o.id in shown || takes.none { it.isMe && it.rating != null } || takes.none { !it.isMe && it.rating != null }) return
        shown.add(o.id)
        // Whatever you rated it from closes first, and the full form has its own moment after a log: ten minutes, for whoever stays there to share it.
        Store.scope.launch { repeat(1200) { delay(500); if (SomethingOpen.byItself { AppRouter.reveal = o.id }) return@launch } }
    }
}

@Composable
fun RevealSheet(outingId: String?, onDismiss: () -> Unit) = SheetFor(outingId, onDismiss, Detent.Snug) { id ->
    val o = OutingStore.byId[id]; val still = LocalReduceMotion.current; val c = LocalContext.current; val view = LocalView.current
    var shown by remember(id) { mutableStateOf(false) }
    LaunchedEffect(id) {
        // Long enough to see whose cards they are.
        if (!still) delay(700)
        shown = true; Haptics.play(c, Feel.Medium)
        o?.let { TableTake.agreement(it.takes) }?.let { @Suppress("DEPRECATION") view.announceForAccessibility(it) }
    }
    SheetBar(o?.place?.name ?: "")
    if (o != null) SnugColumn(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 24.dp)) {
        val takes = o.takes
        Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
            Text(if (o.names.size > 3) L("You and %lld others", o.names.size) else L("You and %@", Outing.list(o.names)), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
            TakeGrid(takes, shown = shown)
            TableTake.agreement(takes)?.let { Text(it, Modifier.alpha(androidx.compose.animation.core.animateFloatAsState(if (shown) 1f else 0f, Weight.settle(), label = "line").value), style = Typo.headline, color = Ember.ink) }
        }
    }
}
