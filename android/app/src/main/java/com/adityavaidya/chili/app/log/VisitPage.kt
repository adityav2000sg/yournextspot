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
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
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
import com.adityavaidya.chili.kit.art.VisitDishes

/** Parts of a visit's page that other pages build. */
object VisitParts {
    /** "Were you with Ana?": a friend who looks like they were there (PastVisitLine). */
    var pastVisitLine: @Composable (visitID: String) -> Unit = {}
    var loadPast: suspend () -> Unit = {}
}

/** Opens one of your visits over everything (VisitDetailView). */
object VisitDoors { var open: (Visit) -> Unit = {} }

@Composable
fun VisitHost() {
    var showing by remember { mutableStateOf<Visit?>(null) }
    SideEffect { VisitDoors.open = { showing = it } }
    FullCover(showing != null, { showing = null }) {
        // The newest copy: an edit from the form shows here as soon as it's saved.
        val v = showing?.let { s -> Store.visits.firstOrNull { it.id == s.id } ?: s }
        if (v != null) VisitDetailView(v,
            onEdit = { LogFormDoors.open(LogFormStart(v.place, editing = v)) },
            onShare = { PlaceDoors.share(v.place, v) },
            onDelete = { showing = null; Store.undoable(L("Deleted your visit to %@", v.place.name)) { Store.deleteVisit(v) } },
            dismiss = { showing = null })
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
    val heroHeight = if (large) 460 else 300
    val scrolled = scroll.value > with(d) { ((if (media.isEmpty()) heroHeight - 40 else 420) - 80).dp.toPx() }
    val occasions = visit.vibes.filter(VibeWords::isOccasion); val vibes = visit.vibes.filterNot(VibeWords::isOccasion)
    val outing = visit.outingId?.let { OutingStore.byId[it] }
    val kindLine = listOfNotNull(loc(visit.place.experience.single), visit.place.realCuisine?.let(::loc)?.takeIf { it != loc(visit.place.experience.single) },
        (visit.place.areaName ?: visit.place.area).ifEmpty { null }).joinToString(" · ")
    LaunchedEffect(visit.id) { if (visit.outingId == null) VisitParts.loadPast() }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll)) {
            if (media.isEmpty()) PlaceHero(visit.place, visit.place.name, kindLine, height = heroHeight.dp, topInset = if (large) 80.dp else 48.dp)
            else MediaCarousel(media, height = 420.dp) { opening = it }
            Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 48.dp).navigationBarsPadding()) {
                // MARK: Heading
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    if (media.isNotEmpty()) {
                        Text(visit.place.name, style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                        Text(kindLine, style = Typo.secondary, color = Ember.ink2)
                    }
                    // Side by side when both fit, else the day goes underneath.
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                        Row(Modifier.clip(CircleShape).quiet(CircleShape).padding(horizontal = 12.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            RatingMark(visit.rating, 18.dp)
                            Text(visit.rating.word, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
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
                // What it was and how it felt, in one run of chips.
                if (visit.vibes.isNotEmpty()) FlowRow(Modifier.padding(top = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    (occasions + vibes).forEach { w ->
                        Text(loc(w), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink,
                            modifier = Modifier.clip(CircleShape).quiet(CircleShape).padding(horizontal = 12.dp, vertical = 8.dp))
                    }
                }
                if (visit.note.isNotEmpty()) Text("\u201C${visit.note}\u201D", style = Typo.body, color = Ember.ink, modifier = Modifier.padding(top = 20.dp))
                Column(Modifier.padding(top = 32.dp), verticalArrangement = Arrangement.spacedBy(32.dp)) {
                    if (visit.orderItems.isNotEmpty()) VisitDishes(visit.orderItems, L("What you had"))
                    Facts(visit, outing)
                    // A shared visit: who else came, how they rated it, their photos and the split.
                    if (visit.outingId != null) TogetherSection(visit)
                    else if (!visit.isJustMe) {
                        // A friend who looks like they were there: one tap links it for both of you.
                        VisitParts.pastVisitLine(visit.id)
                        GuestLinksSection(visit)
                    }
                    // Friends' likes and comments on it, once there are any.
                    OwnVisitConversation(visit.id)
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
            Box(Modifier.fillMaxWidth().statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 12.dp)) {
                Box(Modifier.align(Alignment.CenterStart)) { IconCircle("xmark", L("Close"), size = 40.dp, overImagery = !scrolled) { dismiss() } }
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
    val together = outing?.let { it.people.isNotEmpty() || it.guestNames.isNotEmpty() } ?: false
    val company = Store.companyNames(visit)
    val cost = visit.answer("cost")?.let { Money.shown(it, visit.place.country) }
    val rows = buildList {
        if (!billed && cost != null) add(Triple("creditcard.fill", L("Paid"), cost))
        if (!together && company.isNotEmpty()) add(Triple("person.2.fill", L("Went with"), Outing.list(company)))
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
