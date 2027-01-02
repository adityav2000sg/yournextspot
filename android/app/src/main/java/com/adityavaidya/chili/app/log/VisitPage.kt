package com.adityavaidya.chili.app.log

import android.text.format.DateUtils
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.kit.nav.HideTabBar
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import com.adityavaidya.chili.app.friends.OwnVisitConversation
import com.adityavaidya.chili.app.outings.GuestLinksSection
import com.adityavaidya.chili.app.outings.TogetherSection
import com.adityavaidya.chili.app.place.PlaceDoors
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.MediaCarousel
import com.adityavaidya.chili.kit.art.MediaItem
import com.adityavaidya.chili.kit.art.MediaViewer
import com.adityavaidya.chili.kit.art.PlaceHero
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.art.VibeWords
import com.adityavaidya.chili.app.passport.VisitDishes

/** Parts of a visit's page that other pages build. */
object VisitParts {
    /** "Were you with Ana?": a friend who looks like they were there (PastVisitLine). */
    var pastVisitLine: @Composable (visitID: String) -> Unit = {}
    var loadPast: suspend () -> Unit = {}
}

/** Opens one of your visits over everything, from somewhere with no pages of its own. A page pushes Route.Visit instead. */
object VisitDoors { var open: (Visit) -> Unit = {} }

/** A visit's own page (Route.Visit), as `.navigationDestination(Route.visit)`. */
data class VisitRoute(val id: String) : com.adityavaidya.chili.kit.nav.Page

@Composable
fun VisitHost() {
    var showing by remember { mutableStateOf<String?>(null) }
    var shown by remember { mutableStateOf("") }
    SideEffect { VisitDoors.open = { showing = it.id } }
    showing?.let { shown = it }
    FullCover(showing != null, { showing = null }) {
        SheetPages { key(shown) { VisitPage(shown) { showing = null } } }
    }
}

// MARK: - A visit's own page (VisitPage.swift)
// A place, a visit, a person, a dish and a table each have one page, and wherever Chili names one, tapping it opens that page.

/** One of your visits, opened from anywhere by its id: always the visit as it is now, and gone when it's deleted. */
@Composable
fun VisitPage(id: String, back: (() -> Unit)? = null) {
    HideTabBar()
    val pages = LocalPages.current
    val close = back ?: { pages.pop() }
    val v = Store.visits.firstOrNull { it.id == id }
    // It was here while this page was open, so when it goes, it was deleted from its form (or on your other phone).
    var seen by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    val mine = remember(pages) { pages.top }
    LaunchedEffect(v != null) {
        if (v != null) { seen = true; return@LaunchedEffect }
        if (!seen || leaving) return@LaunchedEffect
        // Once the form has slid away: gone while another page is on top, it closes when you come back to it, not under you.
        delay(500)
        snapshotFlow { pages.top }.first { it == mine || back != null }
        if (Store.visits.none { it.id == id } && !leaving) { leaving = true; close() }
    }
    if (v != null) VisitDetailView(v,
        onEdit = { LogFormDoors.open(LogFormStart(v.place, editing = v)) },
        onShare = { PlaceDoors.share(v.place, v) },
        onDelete = {
            leaving = true
            close()
            // Once the page has slid away, so it isn't seen empty.
            Store.scope.launch { delay(450); Store.undoable(L("Deleted your visit to %@", v.place.name)) { Store.deleteVisit(v) } }
        },
        dismiss = close)
    else if (seen) Box(Modifier.fillMaxSize().background(Theme.ground))
    else Column(Modifier.fillMaxSize().background(Theme.ground).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(20.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Text(L("This visit isn't here any more."), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
        QuietButton(L("Back"), Modifier.fillMaxWidth()) { close() }
    }
}

/** Who came along, on a visit that isn't shared: a friend opens their page, any other name the times you went out together. */
@Composable
fun WentWith(visit: Visit) {
    val pages = LocalPages.current
    val people = Store.company(visit)
    if (people.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(L("Went with"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        Column {
            people.forEachIndexed { i, (k, name) ->
                if (i > 0) Hairline()
                val friend = Store.friends.firstOrNull { "u:" + it.id == k }
                val n = Store.visits.count { v -> Store.company(v).any { it.first == k } }
                com.adityavaidya.chili.kit.LinkRow(name, if (n > 1) L("%lld outings together", n) else "", Modifier.rowPress(enabled = target(friend, name) != null) { target(friend, name)?.let(pages::push) }) {
                    Avatar(friend ?: Friend(id = "contact-$name", name = name), 44.dp)
                }
            }
        }
    }
}

/** A friend's page, or every time you went out with someone who isn't on Chili. */
private fun target(friend: Friend?, name: String): com.adityavaidya.chili.kit.nav.Page? =
    friend?.let { Route.Person(it) } ?: Route.VisitsWith(name, null).takeIf { com.adityavaidya.chili.kit.nav.Destinations.has(it) }

/** On a place's page, under your last time there: the friends who came, each opening their page. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun WhoCame(visit: Visit) {
    val pages = LocalPages.current
    val faces = companyFaces(visit, visit.outingId?.let { OutingStore.byId[it] })
    val people = faces.mapNotNull { f -> Store.friends.firstOrNull { it.id == f.id } }
    if (people.isEmpty()) return
    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        people.forEach { f ->
            Row(Modifier.heightIn(min = 44.dp).clip(CircleShape).quiet(CircleShape).pressable { pages.push(Route.Person(f)) }.padding(start = 8.dp, end = 12.dp)
                .semantics(mergeDescendants = true) { contentDescription = f.name }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Avatar(f, 32.dp)
                Text(FirstName.of(f.name), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                EmberChevron()
            }
        }
    }
}

private val hiddenAnswers = setOf("order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage")

/** One visit: its photos (or the spot's), the verdict and day, the words, the note, what you had, the facts, and who came. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun VisitDetailView(visit: Visit, onEdit: () -> Unit, onShare: () -> Unit, onDelete: () -> Unit, dismiss: () -> Unit) {
    val large = LocalDensity.current.fontScale >= 1.6f
    val d = LocalDensity.current
    val scroll = rememberScrollState()
    var opening by remember { mutableStateOf<Int?>(null) }
    var deleting by remember { mutableStateOf(false) }
    val media = remember(visit.photoFiles, visit.videoFiles) { MediaItem.of(visit) }
    val pages = LocalPages.current
    // Room for the name and the line under it at the largest text, clear of the buttons.
    val heroHeight = if (large) 500 else 340
    /** The time you went before this one. */
    val before = Store.visits(visit.place).let { all -> all.indexOfFirst { it.id == visit.id }.takeIf { it >= 0 && it + 1 < all.size }?.let { all[it + 1] } }
    val scrolled = scroll.value > with(d) { ((if (media.isEmpty()) heroHeight - 40 else 420) - 80).dp.toPx() }
    val occasions = visit.vibes.filter(VibeWords::isOccasion); val vibes = visit.vibes.filterNot(VibeWords::isOccasion)
    val outing = visit.outingId?.let { OutingStore.byId[it] }
    val kindLine = listOfNotNull(loc(visit.place.experience.single), visit.place.realCuisine?.let(::loc)?.takeIf { it != loc(visit.place.experience.single) },
        (visit.place.areaName ?: visit.place.area).ifEmpty { null }).joinToString(" · ")
    LaunchedEffect(visit.id) { if (visit.outingId == null) VisitParts.loadPast() }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll)) {
            if (media.isEmpty()) Box(Modifier.pressable(shrink = false) { pages.push(Route.Place(visit.place)) }.semantics { contentDescription = L("Opens %@", visit.place.name) }) {
                PlaceHero(visit.place, visit.place.name, kindLine, height = heroHeight.dp, topInset = if (large) 130.dp else 100.dp)
                // The whole picture is the button to the spot's page.
                Icon(sf("chevron.right"), null, Modifier.align(Alignment.BottomEnd).padding(horizontal = 20.dp, vertical = 24.dp).size(13.dp), tint = Ember.paper)
            }
            else MediaCarousel(media, height = 420.dp) { opening = it }
            Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 48.dp).navigationBarsPadding()) {
                // MARK: Heading
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (media.isNotEmpty()) Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(visit.place)) }.padding(vertical = 4.dp)
                        .semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                            Text(visit.place.name, style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                            Text(kindLine, style = Typo.secondary, color = Ember.ink2)
                        }
                        EmberChevron()
                    }
                    // Side by side when both fit, else the day goes underneath.
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                        // Opens every visit you gave that verdict.
                        Row(Modifier.heightIn(min = 44.dp).clip(CircleShape).quiet(CircleShape)
                            .pressable { pages.push(com.adityavaidya.chili.app.spots.VisitsOf(com.adityavaidya.chili.app.spots.SpotsScope(ratings = setOf(visit.rating)))) }
                            .semantics(mergeDescendants = true) { onClick(L("Opens your other visits like this")) { false } }
                            .padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            RatingMark(visit.rating, 18.dp)
                            Text(visit.rating.word, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                            EmberChevron()
                        }
                        Text(visit.dayAndMeal, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
                    }
                    val e = outing?.edited
                    if (e != null && e.by.id != Session.user?.id) {
                        val ago = DateUtils.getRelativeTimeSpanString(e.at.toEpochMilli(), System.currentTimeMillis(), DateUtils.MINUTE_IN_MILLIS).toString()
                        Text(L("%@ changed %@ %@.", FirstName.of(e.by.name), e.words, ago), style = Typo.caption, color = Ember.ink2)
                    }
                    if (visit.isJustMe) Row(Modifier.semantics(mergeDescendants = true) { contentDescription = L("Only you can see this visit") },
                        horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(sf("lock.fill"), null, tint = Ember.ink2, modifier = Modifier.size(13.dp))
                        Text(L("Just me"), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
                    }
                }
                // What it was and how it felt. Each opens your visits with the same word, which is what you gave it for.
                if (visit.vibes.isNotEmpty()) FlowRow(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    (occasions + vibes).forEach { w ->
                        Row(Modifier.heightIn(min = 44.dp).clip(CircleShape).quiet(CircleShape)
                            .pressable { pages.push(com.adityavaidya.chili.app.spots.VisitsOf(com.adityavaidya.chili.app.spots.SpotsScope(vibes = setOf(w)))) }
                            .semantics(mergeDescendants = true) { onClick(L("Opens your other visits like this")) { false } }
                            .padding(horizontal = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text(loc(w), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
                            EmberChevron()
                        }
                    }
                }
                if (visit.note.isNotEmpty()) Text("\u201C${visit.note}\u201D", style = Typo.body, color = Ember.ink, modifier = Modifier.padding(top = 20.dp))
                Column(Modifier.padding(top = 32.dp), verticalArrangement = Arrangement.spacedBy(32.dp)) {
                    if (visit.orderItems.isNotEmpty()) VisitDishes(visit.orderItems, L("What you had"), yours = true)
                    Facts(visit, outing)
                    // A shared visit: who else came, how they rated it, their photos and the split.
                    if (visit.outingId != null) TogetherSection(visit)
                    else if (!visit.isJustMe) {
                        WentWith(visit)
                        // A friend who looks like they were there: one tap links it for both of you.
                        VisitParts.pastVisitLine(visit.id)
                        GuestLinksSection(visit)
                    }
                    // Friends' likes and comments on it, once there are any.
                    OwnVisitConversation(visit.id)
                    before?.let { b ->
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(L("The time before"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
                            com.adityavaidya.chili.kit.LinkRow(b.dayAndMeal, b.rating.word, Modifier.rowPress { pages.push(VisitRoute(b.id)) }) {
                                com.adityavaidya.chili.app.spots.VisitPhoto(b, Modifier.size(56.dp))
                            }
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        QuietButton(L("Share"), Modifier.weight(1f)) { onShare() }
                        QuietButton(L("Delete"), Modifier.weight(1f), tint = Ember.mark) { deleting = true }
                    }
                }
            }
        }
        // MARK: The bar over the photo; solid once you're past it.
        Box(Modifier.fillMaxWidth().align(Alignment.TopCenter)) {
            AnimatedVisibility(scrolled, Modifier.matchParentSize(), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
                Column(Modifier.fillMaxSize()) { Box(Modifier.weight(1f).fillMaxWidth().background(Theme.ground)); Hairline() }
            }
            Box(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 4.dp, bottom = 8.dp)) {
                Box(Modifier.align(Alignment.CenterStart)) { IconCircle("chevron.left", L("Back"), size = 44.dp, overImagery = !scrolled) { dismiss() } }
                AnimatedVisibility(scrolled, Modifier.align(Alignment.Center), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
                    Text(visit.place.name, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2, textAlign = TextAlign.Center,
                        modifier = Modifier.widthIn(max = 170.dp).semantics { heading() })
                }
                Box(Modifier.align(Alignment.CenterEnd)) {
                    if (scrolled && large) IconCircle("pencil", L("Edit"), size = 44.dp) { onEdit() }
                    else GlassButton(L("Edit"), icon = "pencil", height = 44.dp, wide = false, dark = false) { onEdit() }
                }
            }
        }
    }
    MediaViewer(media, opening) { opening = null }
    Choice(deleting, { deleting = false }, deleteQuestion(visit), buttons = listOf(DialogButton(L("Delete"), ButtonKind.Destructive) { onDelete() }))
}

/** What it cost, who came, and the answers to this kind's questions, in one card. Said once: the bill and who came have their own parts further down. */
@Composable
private fun Facts(visit: Visit, outing: Outing?) {
    val billed = outing?.bill != null
    // Who came is under Together on a shared visit, and has its own rows on any other, unless the shared part isn't here yet.
    val company = if (visit.outingId != null && outing == null) Store.companyNames(visit) else emptyList()
    val cost = visit.answer("cost")?.let { Money.shown(it, visit.place.country) }
    val rows = buildList {
        if (!billed && cost != null) add(Triple("creditcard.fill", L("Paid"), cost))
        if (company.isNotEmpty()) add(Triple("person.2.fill", L("Went with"), Outing.list(company)))
        visit.answers.filter { it.key !in hiddenAnswers && it.value.isNotBlank() }.toSortedMap().forEach { (k, v) -> add(Triple("text.quote", Experience.answerLabel(k), v)) }
    }
    if (rows.isEmpty()) return
    Column(Modifier.fillMaxWidth().clip(corner(Corner.tile)).emberSurface(corner(Corner.tile))) {
        rows.forEachIndexed { i, r ->
            Lined(below = i < rows.size - 1) {
                Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                    Icon(sf(r.first), null, tint = Ember.ink2, modifier = Modifier.width(22.dp).height(15.dp).padding(top = 2.dp))
                    Text(r.second, style = Typo.subheadline, color = Ember.ink2)
                    Spacer(Modifier.weight(1f).widthIn(min = 12.dp))
                    Text(r.third, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink, textAlign = TextAlign.End)
                }
            }
        }
    }
}
