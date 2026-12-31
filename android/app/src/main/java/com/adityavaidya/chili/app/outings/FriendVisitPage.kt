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
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot

// A friend's take, as its own page (FriendVisitView.swift): their photos and videos, verdict, what it was, the dishes, what they said.

@kotlinx.serialization.Serializable
data class FriendVisitDetail(val visit: Body) {
    @kotlinx.serialization.Serializable data class Media(val id: String, val kind: String, val contentType: String? = null, val url: String)
    @kotlinx.serialization.Serializable data class Dish(val name: String, val qty: Int? = null)
    @kotlinx.serialization.Serializable
    data class Body(
        val visitId: String, val place: PlaceDTO? = null, val verdict: Int? = null,
        @kotlinx.serialization.Serializable(with = InstantSerializer::class) val visitDate: java.time.Instant? = null,
        /** In place of the date for anyone who isn't a friend. */
        val month: String? = null, val moment: String? = null, val vibes: List<String>? = null, val dishes: List<Dish>? = null, val ordered: String? = null, val note: String? = null,
        val withNames: List<String>? = null, val spend: String? = null, val media: List<Media>? = null, val photosShared: Boolean? = null,
        /** A shared visit you were at too. */
        val outingId: String? = null,
        /** You were there too and haven't rated it: what they thought waits for yours. */
        val sealed: Boolean? = null, val chilis: Int? = null, val chilied: Boolean? = null, val comments: Int? = null,
    ) { val social: VisitSocial? get() = if (chilis == null && comments == null) null else VisitSocial(chilis ?: 0, chilied ?: false, comments ?: 0) }

    companion object {
        /** A friend's from the friends' route, anyone else's from the one that says only the month. */
        suspend fun load(id: String, owner: String): FriendVisitDetail =
            Api.call("GET", "/${if (!Follows.on || Store.friends.any { it.id == owner }) "friends" else "people"}/$owner/visits/$id")
        /** Demo mode has no server: a believable visit from what the feed already has. */
        fun demo(v: FriendVisit) = Body(v.id, verdict = v.rating.raw, visitDate = v.visitDate, moment = "Dinner", vibes = listOf("With friends", "Worth the wait"),
            dishes = if (v.place.id == "cicheti") listOf(Dish("Tiramisu", 1), Dish("Ricotta Gnocchi", 1), Dish("Negroni", 2))
                else if (DemoSpots.singapore) listOf(Dish("Buah keluak fried rice", 1), Dish("Beef rendang", 1), Dish("Kueh salat", 2)) else listOf(Dish("Fried chicken", 1), Dish("Den salad", 1), Dish("Foie gras monaka", 2)),
            note = v.note, withNames = listOf("Arjun"), media = emptyList(), photosShared = false)
    }
}

/** `inSheet`: a sheet has its own Close, and the clock sits over the page behind it. */
@Composable
fun FriendVisitView(visit: FriendVisit, inSheet: Boolean = false) {
    val pages = LocalPages.current; val c = LocalContext.current; val scope = rememberCoroutineScope(); val large = LocalDensity.current.fontScale >= 1.6f
    val closeSheet = LocalDismiss.current; val density = LocalDensity.current
    var d by remember { mutableStateOf<FriendVisitDetail.Body?>(null) }; var failed by remember { mutableStateOf(false) }; var opening by remember { mutableStateOf<Int?>(null) }
    val scroll = rememberScrollState(); var talk by remember { mutableIntStateOf(0) }
    suspend fun load() {
        if (AppConfig.demo) { d = FriendVisitDetail.demo(visit); return }
        try { val got = FriendVisitDetail.load(visit.id, visit.friend.id).visit; got.social?.let { Reactions.seed(visit.id, it) }; d = got; failed = false } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true }
    }
    // A shared visit you were at too: the page is about the two (or more) of you, not only their take.
    val outingId = visit.outingId ?: d?.outingId; val outing = outingId?.let { OutingStore.byId[it] }; val together = outingId != null
    LaunchedEffect(Unit) { load() }
    LaunchedEffect(outingId) { outingId?.let { OutingStore.get(it) } }
    HideTabBar()

    val name = FirstName.of(visit.friend.name); val rating = d?.verdict?.let { v -> Rating.entries.firstOrNull { it.raw == v } } ?: visit.rating
    val media = remember(d, outing?.media, together) {
        // Together: everyone's photos from the table (theirs and yours), when the server has them for you.
        val all = outing?.media
        if (together && !all.isNullOrEmpty()) mediaItems(all)
        else (d?.media ?: emptyList()).mapNotNull { m -> MediaFetch.resolve(m.url)?.let { MediaItem(m.id, if (m.kind == "video") MediaItem.Kind.Video else MediaItem.Kind.Photo, url = it) } }
    }
    // Their verdict waits for yours. Once you've rated it, it doesn't, whatever this page loaded before.
    val sealed = (d?.sealed ?: visit.sealed) == true && Store.visits.none { it.outingId != null && it.outingId == outingId }
    val vibes = if (sealed) emptyList() else d?.vibes ?: emptyList()
    // "With friends" says nothing on a page that's already about who came.
    val words = vibes.filter { VibeWords.isOccasion(it) && !(together && it.equals("with friends", ignoreCase = true)) } + vibes.filter { !VibeWords.isOccasion(it) }
    val dishes = (d?.dishes ?: emptyList()).map { OrderItem(it.name, maxOf(1, it.qty ?: 1)) }; val note = if (sealed) "" else d?.note ?: visit.note
    val social = d?.social ?: visit.social
    val dateLine = run {
        val moment = d?.moment?.takeIf { it.isNotEmpty() }?.let(::loc); val month = (d?.month ?: visit.month)?.let(VisitMonth::text)
        val at = d?.visitDate ?: visit.visitDate; val sameYear = DayText.day(at).year == java.time.LocalDate.now().year
        listOfNotNull(month ?: if (sameYear) DayText.full(at) else DayText.text(at, "dMMMMyyyy"), moment).joinToString(", ")
    }
    val openPlace = { pages.push(Route.Place(visit.place)) }
    val top = if (inSheet) 0.dp else WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    val scrolled by remember { derivedStateOf { scroll.value > with(density) { (if (media.isEmpty()) 200 else 240).dp.toPx() } } }
    val onStreet = media.isEmpty() && hasOwnPhoto(visit.place).not() && visit.place.hasStreet
    val quietHero = media.isEmpty() && !hasOwnPhoto(visit.place)

    val socialButtons: @Composable () -> Unit = { Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        ChiliToggle(visit.id, social, whose = "$name's")
        CommentCount(visit.id, social, Modifier.pressable(feel = Feel.Light) { scope.launch { scroll.animateScrollTo((scroll.value + talk - with(density) { (top + 60.dp).roundToPx() }).coerceAtLeast(0)) } })
    } }
    val placeRow: @Composable (Boolean) -> Unit = { title -> Row(Modifier.fillMaxWidth().rowPress(action = openPlace), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            if (title) FullName(visit.place.name, step = TypoStep.Title) else Text(visit.place.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            Text(visit.place.subtitle, style = Typo.subheadline, color = Ember.ink2)
        }
        EmberChevron()
    } }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        Column(Modifier.fillMaxSize().imePadding().verticalScroll(scroll)) {
            if (media.isNotEmpty()) MediaCarousel(media, height = 420.dp) { opening = it }
            // No photos of their own: the place's picture, with its name on it.
            else Box(Modifier.pressable(shrink = false, action = openPlace)) { PlaceHero(visit.place, visit.place.name, visit.place.kindLine, height = if (large) 460.dp else 300.dp, topInset = 80.dp) }
            Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 48.dp).navigationBarsPadding(), Arrangement.spacedBy(24.dp)) {
                if (together || sealed) Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        // Your face over theirs, overlapping: whose night it was, at a glance.
                        val me = Session.user?.let { Friend(it.id, it.displayName ?: L("You"), it.avatarVersion) }
                        val them = (outing?.people?.filter { it.id != me?.id }?.map { it.friend } ?: listOf(visit.friend)).take(3)
                        Box(Modifier.weight(1f)) { OverlapRow(16.dp) { (listOfNotNull(me) + them).forEach { Box(Modifier.ringed(Theme.ground, 3.dp)) { Avatar(it, 44.dp) } } } }
                        socialButtons()
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        // Everyone else at the table, by first name. Just them until it loads.
                        val n = outing?.let { o -> o.people.filter { it.id != Session.user?.id }.map { it.first } + o.guestNames }?.ifEmpty { null } ?: listOf(name)
                        Text(if (n.size > 3) L("You and %lld others", n.size) else if (n.size > 1) Outing.list(listOf(L("You")) + n) else L("You and %@", Outing.list(n)), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
                        Text(dateLine, style = Typo.subheadline, color = Ember.ink2)
                    }
                    placeRow(false)
                } else Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(visit.friend, 36.dp); Text(L("%@'s take", name), Modifier.weight(1f), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); socialButtons()
                    }
                    if (media.isNotEmpty()) placeRow(true)
                    Row(Modifier.fillMaxWidth().background(rating.color.copy(alpha = 0.13f), corner(Corner.card)).padding(16.dp).clearAndSetSemantics { contentDescription = L("%@'s verdict: %@, %@", name, rating.word, dateLine) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                        RatingMark(rating, 44.dp)
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { FitText(rating.word, TypoStep.Section.style, color = Ember.ink, minScale = 0.7f); Text(dateLine, style = Typo.subheadline, color = Ember.ink2) }
                    }
                }
                // Everyone's verdict side by side, you first, then one line on whether you agree.
                if (together && outing != null) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    val all = outing.takes
                    TakeGrid(all)
                    TableTake.agreement(all)?.let { Text(it, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2) }
                    // You were tagged and haven't rated it: the page's one job is to get your take in.
                    if (outing.invited) CreamButton(L("Add your take"), Modifier.fillMaxWidth(), "plus") { AppRouter.openOuting = outing.id }
                } else if (together && !sealed) Row(Modifier.background(rating.color.copy(alpha = 0.14f), Capsule).padding(horizontal = 12.dp, vertical = 8.dp).clearAndSetSemantics { contentDescription = L("%@'s verdict: %@", name, rating.word) }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    RatingMark(rating, 18.dp); Text(rating.word, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                }
                // Their take on its way: a steady stand-in, not a spinner, so nothing jumps when it lands.
                if (d == null && !failed) Box(Modifier.height(56.dp)) { PlaceholderLines(3) }
                if (words.isNotEmpty()) Flow { words.forEach { Text(loc(it), Modifier.quiet(Capsule).padding(horizontal = 12.dp, vertical = 8.dp), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink) } }
                val ordered = d?.ordered?.trim() ?: ""
                if ("dishes" in Trial.off) {} else if (dishes.isNotEmpty()) VisitDishes(dishes, L("What %@ had", name))
                else if (ordered.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text(L("What %@ had", name), style = Typo.headline, color = Ember.ink); Text(ordered, Modifier.fillMaxWidth().emberSurface(corner(Corner.tile)).padding(16.dp), style = Typo.body, color = Ember.ink) }
                if (note.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    // Together, whose words they are isn't obvious any more.
                    if (together) Text(L("%@ said", name), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    Text("“$note”", style = Typo.body, color = Ember.ink)
                }
                // Went with and Paid, only when they share them.
                val facts = if (together) emptyList() else listOfNotNull(d?.withNames?.takeIf { it.isNotEmpty() }?.let { Triple("person.2.fill", L("Went with"), Outing.list(Outing.once(it))) }, d?.spend?.takeIf { it.isNotEmpty() }?.let { Triple("creditcard.fill", L("Paid"), it) })
                if (facts.isNotEmpty()) Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) { facts.forEachIndexed { i, (icon, t, v) -> Lined(below = i < facts.size - 1) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp)) {
                        Box(Modifier.width(22.dp), Alignment.Center) { Icon(sf(icon), null, Modifier.size(18.dp), tint = Ember.ink2) }
                        Text(t, style = Typo.subheadline, color = Ember.ink2); Text(v, Modifier.weight(1f), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink, textAlign = TextAlign.End)
                    }
                } } }
                if (together && outing?.bill != null) OutingBillCard(outing)
                if (failed) LoadFailedRow(title = L("Couldn't load the rest of %@'s visit.", name)) { load() }
                // Chilis and the conversation: one card, the box at the bottom of it.
                if ("talk" !in Trial.off) VisitConversation(visit.id, social, Modifier.onGloballyPositioned { talk = it.positionInRoot().y.toInt() })
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    // Their take sold you: one tap puts the place on your Hit list.
                    if (!Store.visited(visit.place)) { val on = visit.place in Store.wantToGo; CreamButton(if (on) L("On your Hit list") else L("Add to Hit list"), icon = if (on) "checkmark" else "plus") { Haptics.play(c, Feel.Selection); Store.wantFrom(visit) } }
                    Row(Modifier.fillMaxWidth().padding(top = 8.dp).emberSurface(corner(Corner.tile)).rowPress { pages.push(Route.Person(visit.friend)) }.padding(16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Avatar(visit.friend, 32.dp); Text(L("See %@'s profile", name), Modifier.weight(1f), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); EmberChevron()
                    }
                }
            }
        }
        // At rest the photo runs to the top; once you scroll, a solid bar says where you are.
        val solid by androidx.compose.animation.core.animateFloatAsState(if (scrolled) 1f else 0f, Weight.fade(), label = "bar")
        Box(Modifier.fillMaxWidth().background(Theme.ground.copy(alpha = solid)).padding(top = top).height(52.dp).padding(horizontal = 16.dp)) {
            Box(Modifier.align(Alignment.CenterStart)) { HeroBarLabel(if (inSheet) "xmark" else "chevron.left", if (inSheet) L("Close") else L("Back"), quiet = quietHero && !scrolled, past = scrolled, street = onStreet) { if (inSheet) closeSheet() else pages.pop() } }
            Text(visit.place.name, Modifier.align(Alignment.Center).padding(horizontal = 60.dp).alpha(solid), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis)
        }
    }
    MediaViewer(media, opening) { opening = null }
}

private fun hasOwnPhoto(p: Place) = Store.visits.any { it.place.id == p.id && it.photoFiles.any(Photos::has) }
