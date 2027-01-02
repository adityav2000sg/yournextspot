package com.adityavaidya.chili.app.log

import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.money.BillSplitEditor
import com.adityavaidya.chili.app.money.CostField
import com.adityavaidya.chili.app.money.ReceiptButton
import com.adityavaidya.chili.app.outings.GuestLinkMenu
import com.adityavaidya.chili.app.outings.PeopleFaces
import com.adityavaidya.chili.app.outings.WhoWasThereSheet
import com.adityavaidya.chili.app.friends.fillBleed
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.art.MediaItem
import com.adityavaidya.chili.kit.art.MediaPicture
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingSlider
import com.adityavaidya.chili.kit.art.SmallPill
import com.adityavaidya.chili.kit.art.VibeWords
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max

/** Parts of the log form that live with other pages: the menu, the cover choice, and the card after saving. */
object LogFormParts {
    /** "Pick from the menu" above the dishes (MenuView's PickFromMenu): the sum and its currency come back for the cost. */
    var pickFromMenu: @Composable (place: Place, dishes: List<OrderItem>, onDishes: (List<OrderItem>) -> Unit, onSum: (Double, String) -> Unit) -> Unit = { _, _, _, _ -> }
    /** Which picture is the spot's cover (Cover.swift's CoverChoice). */
    var coverChoice: @Composable (placeID: String) -> Unit = {}
    var usesVenueCover: (placeID: String) -> Boolean = { false }
    /** The card after a log (MomentView). `coming` photos are still being written. */
    var moment: @Composable (visit: Visit, result: LogResult, coming: Int, done: () -> Unit) -> Unit = { v, r, coming, done -> MomentView(v, r, coming, done) }
}

/** What opens the full form from anywhere: a new log for a place, a visit to edit, or a friend's shared visit to rate. */
data class LogFormStart(
    val place: Place, val editing: Visit? = null, val date: Instant? = null, val joining: Outing? = null, val splitting: Boolean = false,
    /** Test builds' pictures only: straight to the moment after saving `editing`. */
    val moment: Boolean = false,
    val id: String = java.util.UUID.randomUUID().toString(),
)

object LogFormDoors {
    var open: (LogFormStart) -> Unit = {}
}

/** Hosts the full form over everything (the iPhone's sheet), for the spot page's Edit and a visit's page. */
@Composable
fun LogFormHost() {
    var start by remember { mutableStateOf<LogFormStart?>(null) }
    SideEffect { LogFormDoors.open = { start = it } }
    FullCover(start != null, { start = null }) {
        val s = start
        if (s != null) key(s.id) {
            val v = s.editing
            if (s.moment && v != null) MomentView(v, LogResult(Store.spotCount, false, true, 1, compared = true)) { start = null }
            else {
                val form = remember { LogForm(s.place, s.editing, s.date, s.joining, s.splitting) }
                LogFormView(form) { start = null }
            }
        }
    }
}


private fun sameDay(a: Instant, b: Instant) = a.atZone(ZoneId.systemDefault()).toLocalDate() == b.atZone(ZoneId.systemDefault()).toLocalDate()

/** The whole log form (LogVisitView.swift): who came, the verdict and where it ranks, when, the bill, what you had, photos and notes. */
@OptIn(ExperimentalLayoutApi::class, androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun LogFormView(f: LogForm, dismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val scroll = rememberScrollState()
    val density = LocalDensity.current
    val shortPhone = LocalConfiguration.current.screenHeightDp < 700
    val large = density.fontScale >= 1.6f
    var confirmDiscard by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var choosingKind by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }
    var picking by remember { mutableStateOf(false) }
    var sumSeen by remember { mutableStateOf(false) }
    var verdictY by remember { mutableIntStateOf(0) }
    var billY by remember { mutableIntStateOf(0) }
    val spot = f.spot
    val e = spot.experience
    val tint = e.textColor
    val fresh = f.fresh

    fun close() { FormDrafts.finish(f.draftKey, saved = false); f.discardMedia(); dismiss() }
    fun leave() { if (f.changed || f.typingDish) confirmDiscard = true else close() }
    fun save() { f.save { f.over = true; dismiss() } }

    LaunchedEffect(Unit) {
        if (fresh != null) Store.holdUndo()
        f.prefill()
        // After the form settles (a moment picked from the date and so on), that's the starting point.
        if (f.baseline == null) f.baseline = f.fingerprint
        // What was on it when Chili closed comes back over that.
        f.bringBack()
        f.refreshShared()
    }
    // Written down a moment after each change, on this phone only (FormDraft), until it's saved or thrown away.
    LaunchedEffect(Unit) {
        snapshotFlow { (f.fingerprint to f.typedDish) to (f.savedVisit != null || f.over) }.collectLatest { (_, done) ->
            if (done) { FormDrafts.finish(f.draftKey, saved = true); return@collectLatest }
            delay(500)
            val d = f.snap()
            if (d != null) FormDrafts.save(d, f.draftKey) else if (FormDrafts.exists(f.draftKey)) FormDrafts.finish(f.draftKey, saved = false)
        }
    }
    DisposableEffect(Unit) {
        onDispose {
            // A draft still being kept holds on to its photos; one that's done with lets them go.
            if (!FormDrafts.exists(f.draftKey) || f.savedVisit != null || f.over) f.discardMedia()
            // Closed without Done: it's saved all the same, and the way back is offered on the page behind.
            if (fresh != null && !f.over && f.savedVisit == null) { Store.releaseUndo(); com.adityavaidya.chili.app.past.PastLinks.logScreenClosed() }
        }
    }
    // A different day isn't the same visit: the question goes, and Log it asks again if it needs to.
    LaunchedEffect(f.visitDate) {
        if (f.sameDay != null) f.sameDay = null
        f.separate = false
        if (!f.momentTouched && f.loaded) f.moment = e.moment(f.visitDate)
    }
    // A friend taken off "who came" is untagged too.
    LaunchedEffect(f.with) {
        val gone = Store.friends.filter { fr -> f.with.none { it == fr.name || Store.friend(it)?.id == fr.id } }.map { it.id }
        if (gone.isNotEmpty() && f.withIds.any { it in gone }) f.withIds = f.withIds.filter { it !in gone }
    }
    LaunchedEffect(f.asked) { if (f.asked > 0) scroll.animateScrollTo(max(0, verdictY - 200)) }
    // "Split the bill" on the card after logging comes straight here.
    LaunchedEffect(Unit) {
        if (!f.splitting) return@LaunchedEffect
        delay(350)
        val was = f.changed
        f.wholeTable(); scroll.animateScrollTo(billY)
        delay(50)
        if (!was && f.baseline != null) f.baseline = f.fingerprint
    }
    BackHandler(f.savedVisit == null) { leave() }

    val media = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { uris: List<Uri> ->
        if (uris.isEmpty()) return@rememberLauncherForActivityResult
        val isClip = { u: Uri -> context.contentResolver.getType(u)?.startsWith("video") == true }
        val clips = uris.filter(isClip); val pics = uris.filterNot(isClip)
        scope.launch { f.addPhotos(context, pics) }
        scope.launch { f.addClips(context, clips) }
    }
    fun pickMedia() = media.launch(PickVisualMediaRequest(if (f.videoRoom > 0) ActivityResultContracts.PickVisualMedia.ImageAndVideo else ActivityResultContracts.PickVisualMedia.ImageOnly))

    val saved = f.savedVisit
    if (saved != null) {
        LogFormParts.moment(saved, f.result ?: LogResult(Store.spotCount, false, true, 1), f.loadingPhotos) { f.over = true; f.savedVisit = null; dismiss(); com.adityavaidya.chili.app.past.PastLinks.logScreenClosed() }
        return
    }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        val title = if (fresh != null) L("Logged") else if (f.isEdit) L("Edit visit") else if (f.joining != null) L("Your rating") else L("How'd it go?")
        PageBar(title, back = null, leading = {
            if (fresh != null) CloseButton { leave() }
            else Text(L("Cancel"), style = Typo.body, color = Ember.link, modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().rowPress { leave() })
        }, trailing = {
            if (fresh != null) Text(L("Undo"), style = Typo.body, color = Ember.link, modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().rowPress {
                if (f.saving || f.over) return@rowPress
                f.over = true
                fresh.undo()
            })
        })
        Column(Modifier.weight(1f).verticalScroll(scroll).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(if (shortPhone) 16.dp else 24.dp)) {
            // MARK: Opening
            Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                PlaceThumb(spot, Modifier.size(56.dp), side = 150.dp, cornerRadius = 14f)
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(spot.name, style = TypoStep.Section.style, color = Ember.ink)
                    Text(listOfNotNull(loc(e.single), spot.realCuisine?.let(::loc)?.takeIf { it != loc(e.single) }, (spot.areaName ?: spot.area).ifEmpty { null }).joinToString(" · "),
                        style = Typo.secondary, color = Ember.ink2)
                    Box(Modifier.padding(top = 4.dp).pressable { choosingKind = true }
                        .semantics(mergeDescendants = true) { contentDescription = L("Kind of place: %@. Change", loc(e.single)) }) { SmallPill(L("Change kind"), icon = "pencil") }
                }
            }
            if (fresh != null) Text(L("Saved. Add anything you like, or just tap Done."), style = Typo.body, color = Ember.ink2)
            if (f.restored) Text(L("Picked up where you left off."), style = Typo.subheadline, color = Ember.ink2)
            val verdict: @Composable () -> Unit = {
                Column(Modifier.onGloballyPositionedY { verdictY = it }.animateContentSize(Weight.settle()), verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    RatingSlider(f.rating, { f.rating = it }, cornerRadius = Corner.hero)
                    // Where it stands follows from the verdict, so it waits for one.
                    val r = f.rating
                    if (r != null) key(e) {
                        RankCompare(spot, r, f.editing?.id, f.visitDate, f.moment, f.rank, { f.rank = it }, f.compared, { f.compared = it })
                    }
                }
            }
            if (fresh != null) verdict()
            val j = f.joining
            if (j != null && !f.changingWho && j.names.isNotEmpty()) Field(L("Who came")) { AlreadyThere(j) { f.changingWho = true } }
            else Field(L("Who came along?")) { WithRow(f, tint) { picking = true } }
            if (fresh == null) verdict() else Field(L("Add photos")) { PhotoRow(f, tint, ::pickMedia) }

            // MARK: Day and kind
            Field(L("When'd you go?")) {
                Row(Modifier.fillMaxWidth().clip(corner(Corner.tile)).emberSurface(corner(Corner.tile)).pressable { pickingDate = !pickingDate }.padding(12.dp),
                    horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(sf("calendar"), null, tint = e.textColor, modifier = Modifier.width(28.dp).height(18.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(f.dayWord, style = Typo.caption, color = Ember.ink2)
                        Text(f.visitDate.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.forLanguageTag(L10n.language))), style = Typo.headline, color = Theme.ink)
                    }
                    val turn by animateFloatAsState(if (pickingDate) 180f else 0f, Weight.settle(), label = "chevron")
                    Icon(sf("chevron.down"), null, tint = Ember.ink2, modifier = Modifier.size(13.dp).rotate(turn))
                }
                AnimatedVisibility(pickingDate, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
                    Box(Modifier.fillMaxWidth().clip(corner(Corner.tile)).emberSurface(corner(Corner.tile)).padding(8.dp)) {
                        val state = rememberDatePickerState(initialSelectedDateMillis = f.visitDate.atZone(ZoneId.systemDefault()).toLocalDate().atStartOfDay(ZoneId.of("UTC")).toInstant().toEpochMilli(),
                            selectableDates = object : SelectableDates { override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= System.currentTimeMillis() })
                        LaunchedEffect(state.selectedDateMillis) {
                            state.selectedDateMillis?.let { ms ->
                                val d = Instant.ofEpochMilli(ms).atZone(ZoneId.of("UTC")).toLocalDate()
                                val picked = if (d == LocalDate.now()) Instant.now() else d.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant()
                                if (!sameDay(picked, f.visitDate)) { f.visitDate = picked; pickingDate = false }
                            }
                        }
                        DatePicker(state, title = null, headline = null, showModeToggle = false,
                            colors = DatePickerDefaults.colors(containerColor = Color.Transparent, selectedDayContainerColor = tint, todayDateBorderColor = tint))
                    }
                }
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    e.moments.forEach { m -> Chip(loc(m), selected = f.moment == m) { f.momentTouched = true; f.moment = m } }
                }
            }
            fun toggle(v: String) { f.vibes = if (v in f.vibes) f.vibes - v else f.vibes + v }
            // What kind of outing: every kind of spot asks, so a date night at a bar counts as one too.
            Field(L("What was it?")) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val occ = VibeWords.occasions(e)
                    (occ + f.vibes.sorted().filter { VibeWords.isOccasion(it) && it !in occ }).forEach { v -> Chip(loc(v), selected = v in f.vibes) { toggle(v) } }
                    // The pills are suggestions: your own words become a chip of their own.
                    AddOwnChip { w -> OwnWords.addOccasion(w); f.vibes = f.vibes + w }
                }
            }
            // The words follow the score: a meh visit gets what let it down, not "Hidden gem".
            Field(if (VibeWords.low(f.rating)) L("What wasn't good?") else L("The vibe")) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val offered = VibeWords.vibes(e, f.rating)
                    // Words this visit was saved with that aren't offered any more still show, so nothing vanishes.
                    (offered + f.vibes.sorted().filter { !VibeWords.isOccasion(it) && it !in offered }).forEach { v -> Chip(loc(v), selected = v in f.vibes) { toggle(v) } }
                    AddOwnChip { w -> f.vibes = f.vibes + w }
                }
                Text(L("You can filter your spots by the occasion and the vibe later."), style = Typo.caption, color = Ember.ink2)
            }
            LaunchedEffect(f.rating) {
                // Praise on a bad score (or gripes on a good one) no longer fits; words you typed yourself stay.
                val fits = VibeWords.vibes(e, f.rating).toSet(); val ours = VibeWords.allSuggested(e).toSet()
                val kept = f.vibes.filter { VibeWords.isOccasion(it) || it in fits || it !in ours }.toSet()
                if (kept != f.vibes) f.vibes = kept
            }

            // MARK: The bill
            Column(Modifier.onGloballyPositionedY { billY = it }) {
                Field(L("The bill")) {
                    // Decide first: is this your bill or the whole table's? The receipt and the split follow from it.
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        BigOption(L("Just mine"), "person.fill", !f.costIsTable, Modifier.weight(1f)) { f.justMine() }
                        BigOption(L("Whole table"), "person.3.fill", f.costIsTable, Modifier.weight(1f)) { f.wholeTable() }
                    }
                    if (f.billStays) Text(L("Only what you spent changes. The bill stays for everyone else."), style = Typo.secondary, color = Ember.ink2)
                    if (f.costIsTable) Stepper(L("Split between %lld people", f.people), f.people, f.fewest, 20,
                        { f.addToSplit() }, { f.takeFromSplit() })
                    ReceiptButton(spot.country, f.people, f.costIsTable, tint = e.textColor) { r ->
                        // Beside what's there: with one dish typed, the bill's were left out while the form said "Added 2 items".
                        val (all, new) = f.dishes.adding(r.items, if (r.items.isEmpty()) emptyList() else f.billDishes)
                        if (r.items.isNotEmpty()) { f.dishes = all; f.billDishes = new }
                        // In the currency's own decimals: a third of ¥1,000 is ¥333.
                        val unit = if (Currency.digits(r.currency, spot.country) == 0) 1.0 else 100.0
                        val yours = Math.round(r.yourCost * unit) / unit
                        // The whole table's bill, when that's what's being filled in: your part of it is in the split below.
                        f.costRow?.let { i -> f.answers = f.answers.toMutableList().also { it[i] = Money.precise(r.currency, r.tableTotal ?: yours) } }
                        f.receiptTable = r.tableTotal?.let { Money.precise(r.currency, it) }
                        val even = r.tableTotal?.let { abs(it / max(1, f.people) - r.yourCost) < 0.01 } ?: false
                        // What you picked goes on the shared bill too, or everyone else (and the tab) saw an even split.
                        val t = r.tableTotal
                        if (t != null && f.costIsTable && f.splitPeople.any { it.id == "me" }) {
                            if (even) { if (f.splitMode != OutingBill.Mode.Even) f.chooseSplitMode(OutingBill.Mode.Even) }
                            else { f.chooseSplitMode(OutingBill.Mode.Amount); f.splitWhole = t; f.editShare("me", String.format(Locale.US, if (unit == 1.0) "%.0f" else "%.2f", yours)) }
                        }
                        f.totalChanged(f.tableTotal?.second)
                        new.size
                    }
                    // What it cost sits with the bill and the receipt, not further down the page.
                    val i = f.costRow
                    if (i != null) {
                        Text(e.questions[i].label, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2, modifier = Modifier.padding(top = 4.dp))
                        CostField(f.answers[i], { v ->
                            val was = f.tableTotal?.second
                            f.answers = f.answers.toMutableList().also { it[i] = v }
                            val now = f.tableTotal?.second
                            if (was != now) f.totalChanged(now)
                        }, spot.country, onCurrency = { f.costSymbol = it }, onFocus = { f.numberPad = it })
                        if (f.costIsTable) {
                            // Evenly, by % or by amount: a row per person, and whether it adds up. Your share is what you paid.
                            val ids = f.splitPeople.map { it.id }
                            LaunchedEffect(ids) { f.splitPeopleChanged() }
                            BillSplitEditor(f.splitPeople, f.billSymbol, spot.country, f.tableTotal?.second, f.splitMode, f.splitValues, f.splitNames,
                                Modifier.padding(top = 4.dp), problem = f.splitProblem, invite = f.guestInvite,
                                onMode = { f.chooseSplitMode(it) }, onEdit = { id, v -> f.editShare(id, v) }, onDone = { f.tidySplit() },
                                onNames = { f.splitNames = it }, onName = { id, n -> f.nameInSplit(id, n) }, onAdd = { f.addToSplit() }, onSeen = { sumSeen = it })
                        }
                    }
                }
            }

            // MARK: What you had, and the rest this kind of place asks
            e.questions.forEachIndexed { i, q ->
                if (q.key == "cost" || i >= f.answers.size) return@forEachIndexed
                Field(q.label) {
                    if (q.key == "order") {
                        LogFormParts.pickFromMenu(spot, f.dishes, { f.dishes = it }) { sum, code ->
                            f.costRow?.let { c -> f.answers = f.answers.toMutableList().also { it[c] = Money.precise(Currency.symbol(code), sum) } }
                        }
                        DishListEditor(f.dishes, { f.dishes = it }, if (VibeWords.low(f.rating)) L("What you wouldn't order again") else q.placeholder, Ember.ember,
                            friendsSee = notesOpen(f) != null, onTyping = { f.typedDish = it })
                    } else {
                        QuietField(f.answers[i], { v -> f.answers = f.answers.toMutableList().also { it[i] = v } }, q.placeholder)
                    }
                }
            }

            // MARK: Closing
            if (fresh == null) Field(L("Add photos")) { PhotoRow(f, tint, ::pickMedia) }
            Field(L("Your notes")) {
                QuietField(f.note, { f.note = it }, L("What to order, what to skip, where to sit"), lines = 3)
                Text(notesOpen(f) ?: L("Only you can read this."), style = Typo.caption, color = Ember.ink2)
            }
            // Only worth asking when friends could see it at all (or it's already yours alone).
            if (f.joining == null && (Session.user?.shareVisits == true || f.justMe == true)) Field(L("Who can see this?")) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    BigOption(L("Friends"), "person.2.fill", f.justMe != true, Modifier.weight(1f)) { setJustMe(f, false) }
                    BigOption(L("Just me"), "lock.fill", f.justMe == true, Modifier.weight(1f)) { setJustMe(f, true) }
                }
                AnimatedVisibility(f.justMe == true, enter = fadeIn(), exit = fadeOut()) {
                    Text(if (isShared(f)) L("Your side comes off the shared visit and friends stop seeing it. Everyone else who came keeps theirs.")
                         else L("It's on your map and in your Passport, and nowhere your friends can see. Nobody who came is told."), style = Typo.caption, color = Ember.ink2)
                }
            }
            val ed = f.editing
            if (ed != null && fresh == null) {
                Text(L("Delete this visit"), style = Typo.body, color = Ember.mark, textAlign = TextAlign.Center,
                    modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp).wrapContentHeight().rowPress { confirmDelete = true })
                Choice(confirmDelete, { confirmDelete = false }, deleteQuestion(ed), buttons = listOf(DialogButton(L("Delete"), ButtonKind.Destructive) {
                    Store.undoable(L("Deleted your visit to %@", ed.place.name)) { Store.deleteVisit(ed) }
                    f.over = true; dismiss()
                }))
            }
        }

        // MARK: Save at the foot, or Done over a number pad
        if (!f.numberPad) {
            Column(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding().animateContentSize(Weight.settle()),
                verticalArrangement = Arrangement.spacedBy(8.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                val problem = f.splitProblem
                // Says why Save waits: a split that doesn't add up. Not when the split is on screen saying the same.
                if (problem != null && !sumSeen) Text(problem, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ember, textAlign = TextAlign.Center)
                if (f.asked > 0 && f.rating == null) Text(L("Say how it was first."), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.mark, textAlign = TextAlign.Center)
                val sd = f.sameDay
                if (sd != null) SameDayStep(f, sd, { save() }) { f.over = true; dismiss() }
                else EmberButton(if (f.saving) L("Saving…") else if (fresh != null) L("Done") else if (f.isEdit) L("Save changes") else L("Log it"),
                    enabled = !f.saving && problem == null) { save() }
            }
        } else {
            val focus = androidx.compose.ui.platform.LocalFocusManager.current
            Row(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp).imePadding()) {
                Spacer(Modifier.weight(1f))
                Text(L("Done"), style = Typo.headline, color = Ember.link, textAlign = TextAlign.Center,
                    modifier = Modifier.widthIn(min = 60.dp).heightIn(min = 44.dp).wrapContentHeight().rowPress { focus.clearFocus() })
            }
        }
    }

    WhoWasThereSheet(picking, { picking = false }, f.with, f.withIds, f.guestInvite, { n -> members(f).any { it.answers(n) } }) { names, ids ->
        f.with = stays(f, names)
        val keep = hasItToo(f)
        f.withIds = ids + f.withIds.filter { it in keep && it !in ids }
    }
    Choice(choosingKind, { choosingKind = false }, L("What kind of place is it?"),
        buttons = Experience.entries.map { k -> DialogButton(loc(k.single).replaceFirstChar { it.uppercase() }) { f.chooseKind(k) } })
    Choice(confirmDiscard, { confirmDiscard = false }, if (fresh != null) L("Keep what you added?") else L("Discard your changes?"),
        message = if (fresh != null) L("Your visit is already saved.") else null,
        buttons = buildList {
            // A split that doesn't add up can't be saved yet.
            if (fresh != null && f.splitProblem == null) add(DialogButton(L("Keep")) { f.quietly = true; save() })
            add(DialogButton(if (fresh != null) L("Discard") else L("Discard changes"), ButtonKind.Destructive) { close() })
            add(DialogButton(L("Keep editing"), ButtonKind.Cancel))
        })
}

private fun Modifier.onGloballyPositionedY(set: (Int) -> Unit) = this.then(Modifier.onGloballyPositioned { c -> set(c.positionInParent().y.toInt()) })

@Composable
private fun Field(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(title, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
        content()
    }
}

@Composable
private fun QuietField(value: String, onValue: (String) -> Unit, hint: String, lines: Int = 1) {
    Box(Modifier.fillMaxWidth().clip(corner(Corner.small)).quiet(corner(Corner.small)).padding(16.dp)) {
        if (value.isEmpty()) Text(hint, style = Typo.body, color = Ember.ink3)
        BasicTextField(value, onValue, textStyle = Typo.body.copy(color = Theme.ink), cursorBrush = SolidColor(Ember.ember),
            minLines = lines, maxLines = if (lines > 1) 6 else 3, modifier = Modifier.fillMaxWidth().semantics { contentDescription = hint })
    }
}

/** Two big choices side by side; the chosen one solid. */
@Composable
private fun BigOption(title: String, icon: String, on: Boolean, modifier: Modifier, tap: () -> Unit) {
    val shape = corner(Corner.tile)
    Row(modifier.heightIn(min = 54.dp).clip(shape).background(if (on) Ember.selectedFill else Ember.solidGlass, shape)
        .then(if (on) Modifier else Modifier.border(1.dp, Theme.ink.copy(alpha = 0.1f), shape))
        .pressable(feel = Feel.Selection) { tap() }.semantics { selected = on }.padding(horizontal = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
        val c = if (on) Ember.selectedText else Theme.ink
        Icon(sf(icon), null, tint = c, modifier = Modifier.size(16.dp))
        Text(title, style = Typo.headline, color = c)
    }
}

/** iOS's Stepper: the words on the left, minus and plus on the right. */
@Composable
private fun Stepper(text: String, value: Int, min: Int, max: Int, up: () -> Unit, down: () -> Unit) {
    Row(Modifier.fillMaxWidth().clip(corner(Corner.small)).emberSurface(corner(Corner.small)).padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically) {
        Text(text, style = Typo.body, color = Ember.ink, modifier = Modifier.weight(1f))
        Row(Modifier.clip(CircleShape).background(Theme.ink.copy(alpha = 0.06f), CircleShape), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(width = 46.dp, height = 32.dp).alpha(if (value > min) 1f else 0.3f).pressable(enabled = value > min, feel = Feel.Selection) { down() }
                .semantics { contentDescription = L("One less") }, contentAlignment = Alignment.Center) { Icon(sf("minus"), null, tint = Ember.ink, modifier = Modifier.size(14.dp)) }
            Box(Modifier.width(1.dp).height(18.dp).background(Ember.line))
            Box(Modifier.size(width = 46.dp, height = 32.dp).alpha(if (value < max) 1f else 0.3f).pressable(enabled = value < max, feel = Feel.Selection) { up() }
                .semantics { contentDescription = L("One more") }, contentAlignment = Alignment.Center) { Icon(sf("plus"), null, tint = Ember.ink, modifier = Modifier.size(14.dp)) }
        }
    }
}


/** A shared visit: one you're adding your rating to, or one friends are already on. */
private fun isShared(f: LogForm) = f.joining != null || f.editing?.outingId != null

/** The people at the table see this visit. */
private fun tableSees(f: LogForm) = f.justMe != true && (f.withIds.isNotEmpty() || isShared(f) || f.sentLink || f.joining != null)

/** Who reads your note, or null when it's only you. */
private fun notesOpen(f: LogForm): String? {
    if (f.justMe == true) return null
    if (Session.user?.shareVisits != true) return if (tableSees(f)) L("Everyone on this visit can read this.") else null
    return when (Session.user?.account) {
        "public" -> L("Everyone can read this.")
        "private" -> L("Your followers can read this.")
        else -> L("Your friends can read this.")
    }
}

private fun setJustMe(f: LogForm, on: Boolean) {
    f.justMe = on
    // Open to friends again: the friends named on it are tagged, as they'd have been.
    if (!on && !isShared(f)) {
        val ids = mutableListOf<String>()
        for (n in f.with) Store.friend(n)?.let { if (it.id !in ids) ids += it.id }
        f.withIds = ids
    }
}

private fun members(f: LogForm): List<Outing.Member> = f.outingNow?.people ?: emptyList()
/** The ones who have this visit in their own list too: only they can leave it. */
private fun hasItToo(f: LogForm): Set<String> = if (f.justMe == true) emptySet() else members(f).filter { it.joined && it.id in f.withIds }.map { it.id }.toSet()
/** Who's left on the visit out of `names`, with anyone who can't be taken off kept where they were, and a line that says so. */
private fun stays(f: LogForm, names: List<String>): List<String> {
    val keep = hasItToo(f)
    val theirs = members(f).filter { it.id in keep }
    val kept = f.with.filter { n -> n !in names && theirs.any { m -> m.answers(n) || Store.friend(n)?.id == m.id } }
    val first = kept.firstOrNull() ?: return names
    Store.banner = L("%@ has this visit too, so they stay on it.", FirstName.of(first, f.with))
    return f.with.filter { it in names || it in kept } + names.filter { it !in f.with }
}

/** Adding your rating to a friend's visit: who came is settled, so it's stated, not asked. */
@Composable
private fun AlreadyThere(o: Outing, change: () -> Unit) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        PeopleFaces(o.faces, 40.dp, Theme.ground)
        Text(Outing.list(o.names), style = Typo.headline, color = Theme.ink, maxLines = 2, modifier = Modifier.weight(1f))
        Box(Modifier.pressable { change() }) { SmallPill(L("Change"), icon = "pencil") }
    }
}

/** Everyone who came, as faces: friends on Chili first (tap to add, tap again to remove), then other names. The + to add anyone else comes before them all. */
@Composable
private fun WithRow(f: LogForm, tint: Color, add: () -> Unit) {
    val large = LocalDensity.current.fontScale >= 1.6f
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        val rowFriends = Store.friends.filter { it.id in f.firstInRow } + Store.friends.filter { it.id !in f.firstInRow }
        // As wide as the page, so nothing is cut at its margin. Each column is 5 wider than its face: the first face starts at the margin.
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(start = Theme.margin.dp - 5.dp, end = Theme.margin.dp).padding(vertical = 4.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.Top) {
            // The + to add anyone else comes before them all.
            Column(Modifier.widthIn(min = 62.dp, max = if (large) 400.dp else 62.dp).pressable { add() }.semantics(mergeDescendants = true) { contentDescription = L("Add a friend") },
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(52.dp).clip(CircleShape).quiet(CircleShape), contentAlignment = Alignment.Center) { Icon(sf("plus"), null, tint = Ember.ink, modifier = Modifier.size(18.dp)) }
                // On two lines, never cut to "Add a fri…": room for the longest word ("znajomego"), a little past the column.
                Text(L("Add a friend"), Modifier.then(if (large) Modifier else Modifier.requiredWidth(72.dp)), style = Typo.caption, color = Ember.ink2, textAlign = TextAlign.Center)
            }
            rowFriends.forEach { fr ->
                val on = fr.id in f.withIds || fr.name in f.with
                Face(fr, fr.name, on, f, tint, large) {
                    if (on) {
                        f.with = stays(f, f.with.filter { it != fr.name && Store.friend(it)?.id != fr.id })
                        if (fr.id !in hasItToo(f)) f.withIds = f.withIds.filter { it != fr.id }
                    } else { f.with = f.with + fr.name; if (fr.id !in f.withIds) f.withIds = f.withIds + fr.id }
                }
            }
            Store.guestNames(f.with, f.withIds).forEach { name ->
                val m = members(f).firstOrNull { it.answers(name) }
                Face(m?.friend ?: Friend(id = "contact-$name", name = name), name, true, f, tint, large) {
                    f.with = stays(f, f.with.filter { it != name })
                    if (m != null && m.id !in hasItToo(f)) f.withIds = f.withIds.filter { it != m.id }
                }
            }
        }
        // Friends newly tagged hear about it, and can add their own rating.
        if (f.withIds.isNotEmpty() && f.joining == null && f.editing?.outingId == null && f.justMe != true) {
            val told = Store.friends.filter { it.id in f.withIds }.map { FirstName.of(it.name, f.with) }
            Text(if (told.size == 1 && f.withIds.size == 1) L("%@ will get a notification to add their own rating.", told[0])
                 else if (told.size == f.withIds.size && told.size < 4) L("%@ will each get a notification to add their own rating.", Outing.list(told))
                 else L("They'll each get a notification to add their own rating."), style = Typo.caption, color = Ember.ink2)
        }
        // Only people who really aren't your friends yet. Someone on the shared visit is on Chili too.
        val strangers = Store.guestNames(f.with, f.withIds).filter { n -> members(f).none { it.answers(n) } }
        val invite = f.guestInvite
        if (strangers.isNotEmpty() && invite != null) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (strangers.size == 1) L("%@ isn't in your friends yet. Your link puts them on this visit, whether they have Chili or not.", strangers[0])
                 else L("Not in your friends yet. Your link puts them on this visit, whether they have Chili or not."), style = Typo.caption, color = Ember.ink2)
            strangers.forEach { n ->
                GuestLinkMenu(invite.visitID, n, invite.place, onMade = invite.onMade) { _ ->
                    Row(Modifier.heightIn(min = 44.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(sf("paperplane.fill"), null, tint = Ember.link, modifier = Modifier.size(15.dp))
                        Text(L("Invite %@", FirstName.of(n, f.with)), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.link)
                    }
                }
            }
        }
    }
}

@Composable
private fun Face(friend: Friend, name: String, on: Boolean, f: LogForm, tint: Color, large: Boolean, tap: () -> Unit) {
    val e = f.spot.experience
    Column(Modifier.widthIn(min = 62.dp, max = if (large) 400.dp else 62.dp).pressable { tap() }.semantics(mergeDescendants = true) { contentDescription = name; selected = on },
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.size(60.dp), contentAlignment = Alignment.Center) {
            Box(Modifier.size(60.dp).border(3.dp, if (on) tint else Color.Transparent, CircleShape))
            Avatar(friend, 52.dp, Modifier.alpha(if (on) 1f else 0.55f))
            if (on) Box(Modifier.align(Alignment.BottomEnd).size(20.dp).background(tint, CircleShape).border(2.dp, Theme.ground, CircleShape), contentAlignment = Alignment.Center) {
                Icon(sf("checkmark"), null, tint = e.onColor, modifier = Modifier.size(10.dp))
            }
        }
        Text(FirstName.of(name, f.with), style = Typo.caption, color = if (on) Theme.ink else Ember.ink2, maxLines = 2, textAlign = TextAlign.Center)
    }
}

/** Photos and clips: one big place to drop them, then a row of what's in, with a lock line on who sees them. */
@Composable
private fun PhotoRow(f: LogForm, tint: Color, pick: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        val nothing = f.photos.isEmpty() && f.keptPhotos.isEmpty() && f.loadingPhotos == 0 && f.videos.isEmpty() && f.keptVideos.isEmpty() && f.loadingVideos == 0
        if (nothing) {
            Column(Modifier.fillMaxWidth().heightIn(min = 150.dp).clip(corner(Corner.card)).quiet(corner(Corner.card)).pressable { pick() },
                horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically)) {
                Icon(sf("photo.badge.plus"), null, tint = Ember.ink, modifier = Modifier.size(30.dp))
                Text(L("Add photos or videos"), style = Typo.headline, color = Ember.ink)
                Text(L("The food, the table, the view"), style = Typo.secondary, color = Ember.ink2)
            }
        } else {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                f.keptPhotos.forEach { p -> Tile(MediaItem(p, MediaItem.Kind.Photo, file = p), L("Remove photo")) { f.keptPhotos = f.keptPhotos - p } }
                f.photos.forEach { p -> Tile(MediaItem(p, MediaItem.Kind.Photo, file = p), L("Remove photo")) { f.photos = f.photos - p; Photos.delete(listOf(p)) } }
                (f.keptVideos + f.videos).forEach { v ->
                    Tile(MediaItem(v, MediaItem.Kind.Video, url = File(Videos.root, v).path), L("Remove video")) {
                        if (v in f.videos) { f.videos = f.videos - v; Videos.delete(listOf(v)) } else f.keptVideos = f.keptVideos - v
                    }
                }
                repeat(f.loadingPhotos + f.loadingVideos) {
                    Box(Modifier.size(130.dp, 150.dp).clip(corner(Corner.tile)).background(tint.copy(alpha = 0.08f)).semantics { contentDescription = L("Loading") }, contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(Modifier.size(22.dp), color = Ember.ink2, strokeWidth = 2.dp)
                    }
                }
                if (f.photoRoom + f.videoRoom > 0) Column(Modifier.size(100.dp, 150.dp).clip(corner(Corner.tile)).quiet(corner(Corner.tile)).pressable { pick() },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically)) {
                    Icon(sf("plus"), null, tint = Ember.ink, modifier = Modifier.size(22.dp))
                    Text(L("More"), style = Typo.secondary, color = Ember.ink)
                }
            }
            LogFormParts.coverChoice(f.spot.id)
            if (f.photos.size + f.keptPhotos.size > 1 && !LogFormParts.usesVenueCover(f.spot.id))
                Text(L("The first photo is the cover. Swipe the photo after you save to pick another."), style = Typo.caption, color = Ember.ink2)
        }
        val u = Session.user
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
            Icon(sf("lock.fill"), null, tint = Ember.ink2, modifier = Modifier.size(13.dp).padding(top = 2.dp))
            Text(when {
                f.justMe == true -> L("Private to you. Only you can see this visit.")
                u?.shareVisits == false -> L("Private to you. Friends see photos only if you turn that on in Privacy.")
                u?.account == "public" -> L("Anyone on Chili can see your photos. You can make your account private in Privacy.")
                u?.account == "private" -> L("Your followers can see your photos.")
                f.withIds.isNotEmpty() || isShared(f) || f.sentLink -> L("The friends you were with can see these photos.")
                u?.photosShown == true -> L("Friends can see your photos. You can turn that off in Privacy.")
                else -> L("Private to you. Friends see photos only if you turn that on in Privacy.")
            }, style = Typo.caption, color = Ember.ink2)
        }
    }
}

@Composable
private fun Tile(item: MediaItem, removeLabel: String, remove: () -> Unit) {
    Box(Modifier.size(130.dp, 150.dp).clip(corner(Corner.tile))) {
        MediaPicture(item, Modifier.fillMaxSize(), maxSide = 400)
        if (item.kind == MediaItem.Kind.Video) Box(Modifier.align(Alignment.Center)) { com.adityavaidya.chili.kit.art.PlayMark(36.dp) }
        Box(Modifier.align(Alignment.TopEnd).size(44.dp).pressable(feel = Feel.Light) { remove() }.semantics { contentDescription = removeLabel }, contentAlignment = Alignment.Center) {
            Box(Modifier.size(24.dp).background(Color.Black.copy(alpha = 0.5f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(sf("xmark"), null, tint = Color.White, modifier = Modifier.size(11.dp))
            }
        }
    }
}

/** Already logged here that day: the question in place of Log it. */
@Composable
private fun SameDayStep(f: LogForm, v: Visit, save: () -> Unit, done: () -> Unit) {
    val today = LocalDate.now(); val d = v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate()
    val date = v.visitDate.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.forLanguageTag(L10n.language)))
    val ask = when (d) { today -> L("You logged this today. Add to that visit?"); today.minusDays(1) -> L("You logged this yesterday. Add to that visit?")
        else -> L("You logged this on %@. Add to that visit?", date) }
    // Who's on it may not be on this phone yet, right after signing in.
    LaunchedEffect(v.id) { v.outingId?.let { id -> OutingStore.get(id)?.let { o -> f.sameDayPeople = o.people.map { it.name } + o.guestNames; f.sameDayBill = o.bill } } }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(ask, style = TypoStep.Group.style, color = Ember.ink, textAlign = TextAlign.Center)
            Text(if (v.moment.isEmpty()) L("What you've added here goes on your earlier visit. Its verdict stays.")
                 else L("What you've added here goes on your %@ visit. Its verdict stays.", loc(v.moment).lowercase()), style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center)
            f.twoBills(v)?.let { Text(it, style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center) }
            val left = f.leftOut(v)
            if (left.isNotEmpty()) Text(L("This bill leaves out %@. You can change the split on the visit.", Outing.list(left)), style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center)
        }
        val ok = !f.saving && f.splitProblem == null
        EmberButton(if (f.saving) L("Adding…") else L("Add to that visit"), enabled = ok) { f.addToSameDay(v) { f.clipsSaved = true; done() } }
        Text(L("Log separately"), style = Typo.body, color = Ember.link, modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().alpha(if (ok) 1f else 0.4f)
            .rowPress(enabled = ok) { f.separate = true; f.sameDay = null; save() })
    }
}
