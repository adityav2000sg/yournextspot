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
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import coil3.compose.AsyncImage
import androidx.compose.animation.*
import com.adityavaidya.chili.app.search.PlaceResultRow
import com.adityavaidya.chili.app.search.SearchDoors
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.ZoneId

/* Pick photos, say where and how (PastPhotosView.swift): one question at a time, where first, then how it was. Close keeps the rest for later. */

@Composable
fun ColumnScope.PastPhotosView() {
    val past = PastFinds; val c = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel(); val close = LocalDismiss.current
    var place by remember { mutableStateOf<Place?>(null) }; var verdict by remember { mutableStateOf<Rating?>(null) }; var keep by remember { mutableStateOf(false) }; var finding by remember { mutableStateOf(false) }; var logged by remember { mutableIntStateOf(0) }; var ask by remember { mutableStateOf<ProAsk?>(null) }
    val find = past.finds.firstOrNull { PastFinds.isFree(it.date) }
    // Kept here and never asked about until they want to go further back than a year.
    val older = past.finds.any { !PastFinds.isFree(it.date) }; val busy = past.reading != null || past.looking
    val fresh = past.finds.isEmpty() && past.waiting.isEmpty() && past.reading == null && logged == 0 && past.left == PastFinds.Left()
    LaunchedEffect(find?.id) { place = null; verdict = null }
    LaunchedEffect(Unit) { past.resume() }

    // The phone's own file page, not its photo picker: that one takes the place out of every photo it hands over.
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { past.add(c, it.take(40)) }
    val where = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { pick.launch(arrayOf("image/*")) }
    fun open() { if (Build.VERSION.SDK_INT >= 29 && c.checkSelfPermission(Manifest.permission.ACCESS_MEDIA_LOCATION) != PackageManager.PERMISSION_GRANTED) where.launch(Manifest.permission.ACCESS_MEDIA_LOCATION) else pick.launch(arrayOf("image/*")) }
    fun choose(p: Place) { feel(Feel.Selection); place = p }
    /** The pick shows for a moment, lands with a thud, and the next photo comes up. */
    fun answer(f: PastFind, p: Place, r: Rating) { if (verdict != null) return; verdict = r; Haptics.verdictSaved(c); scope.launch { delay(320); logged += 1; past.log(f, p, r, keep); verdict = null } }

    SheetBar(L("From your photos"), close)
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
        if (find != null) {
            AnimatedContent(find, transitionSpec = { (fadeIn(Weight.fade()) + scaleIn(Weight.settle(), 0.94f)) togetherWith fadeOut(Weight.fade()) }, contentKey = { it.id }, label = "find") { f -> Card(f, if (f.id == find.id) place else null, verdict, keep, { keep = it }, ::choose, { place = null }, { finding = true }) { p, r -> answer(f, p, r) } }
            Box(Modifier.heightIn(min = 44.dp), Alignment.Center) { val p = place
                if (p == null) TextLink(L("Skip this one"), chevron = false) { if (verdict == null) past.drop(find) }
                // Later keeps the place and the day, not the photo. With the photo wanted on it, it waits for the verdict.
                else if (!keep && PastFinds.queue != null) TextLink(L("Rate it later"), chevron = false) { if (verdict == null) { logged += 1; past.later(find, p) } }
            }
            if (busy) Working()
        } else if (busy) Box(Modifier.padding(top = 48.dp)) { Working() }
        else if (fresh) Column(Modifier.fillMaxWidth().padding(top = 24.dp), Arrangement.spacedBy(16.dp)) {
            Text(L("Remember that one place?"), style = TypoStep.Title.style, color = Ember.ink)
            Text(L("Pick photos from places you've been: the plate, the menu, the sign outside, the round of drinks. Chili works out where it could have been and asks you."), style = Typo.body, color = Ember.ink2)
            EmberButton(L("Pick photos"), icon = "photo.on.rectangle.angled") { open() }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("lock.fill"), null, Modifier.size(14.dp), tint = Ember.ink2); Text(L("Your photos are read on your phone. Nothing is uploaded."), style = Typo.caption, color = Ember.ink2) }
        } else Column(Modifier.fillMaxWidth().padding(top = 24.dp), Arrangement.spacedBy(16.dp)) {
            Text(if (past.stalled) L("Apple Maps isn't answering.") else if (older) L("Some of these are from over a year ago.") else if (logged > 0) L("That's all of them.") else L("Nothing left to ask."), style = TypoStep.Title.style, color = Ember.ink)
            if (past.stalled) { Text(L("The rest of your photos are kept here. Try again in a minute."), style = Typo.body, color = Ember.ink2); EmberButton(L("Try again")) { past.resume() } } else {
                if (older) { Text(L("Working out where those were is part of Chili Pro. They're kept here, and adding a place by hand is free however long ago it was."), style = Typo.body, color = Ember.ink2); EmberButton(L("Look further back")) { ask = ProAsk.past(null) } }
                LeftOut(past.left); EmberButton(if (logged > 0) L("Pick more photos") else L("Pick other photos"), icon = "photo.on.rectangle.angled") { open() }
            }
        }
    }
    Sheet(finding, { finding = false }) { if (find != null) PastPlaceSearch(find) { finding = false; choose(it) } }
    ProAsking(ask, { ask = null }) {}
}

/** Why a photo didn't turn into a question. */
@Composable
private fun LeftOut(l: PastFinds.Left) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    listOfNotNull(if (l.blind > 0) L("Some photos don't say where or when they were taken. Chili needs access to photo locations to read it.") else null, if (l.other > 0) L("Some had nowhere to eat or drink nearby, or were taken where you are most days.") else null,
        if (l.logged > 0) L("Some are from visits already on your map.") else null, if (l.unread > 0) L("Some photos couldn't be opened.") else null).forEach { Text(it, style = Typo.body, color = Ember.ink2) }
}

@Composable
private fun Working() = Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Spinner(color = Ember.ink)
    val r = PastFinds.reading; Text(if (r != null) L("Reading photo %lld of %lld", minOf(r.first + 1, r.second), r.second) else L("Looking at what's around there"), style = Typo.secondary, color = Ember.ink2) }

/** "Saturday 7 February 2026, 20:14", in the phone's own way. */
private fun whenSaid(d: Instant): String = d.atZone(ZoneId.systemDefault()).let { z -> Days.say(z.toLocalDate(), "EEEEdMMMMyyyy") + ", " + android.text.format.DateFormat.getTimeFormat(com.adityavaidya.chili.ChiliApp.instance).format(java.util.Date.from(d)) }

/** What the guess rests on, so it can be judged. */
private fun why(f: PastFind): String {
    val o = f.options.firstOrNull() ?: return if (f.sitting.vague) L("This photo only knows roughly where it was taken.") else L("There's a lot to eat and drink around there, so we won't guess."); val n = o.place.name
    return if (PastRules.Clue.read in o.clues && PastRules.Clue.booked in o.clues) L("%@ is in your photo, and in your calendar that day.", n) else if (PastRules.Clue.read in o.clues) L("We read %@ in your photo.", n) else if (PastRules.Clue.booked in o.clues) L("%@ was in your calendar that day.", n)
        else if (PastRules.Clue.history in o.clues) L("%@ is in the history you brought in.", n) else if (f.options.size == 1) L("The only place we found right there.") else L("These are the places we found right there.")
}

private fun photoLine(keep: Boolean): String {
    if (!keep) return L("Off, nothing leaves this phone but the visit."); val u = Session.user; val a = u?.account; val shares = u?.shareVisits != false
    if (a != null && shares) return if (a == "public") L("On, it's backed up to your account and anyone on Chili can see it on your visit.") else L("On, it's backed up to your account and your followers can see it on your visit.")
    return if (u?.photosShown == true && shares) L("On, it's backed up to your account and friends can see it on your visit.") else L("On, it's backed up to your account and only you can see it.")
}

/** The plate the question sits on, with the edges of up to two more behind it. */
@Composable
private fun Card(f: PastFind, place: Place?, verdict: Rating?, keep: Boolean, onKeep: (Boolean) -> Unit, choose: (Place) -> Unit, elsewhere: () -> Unit, find: () -> Unit, answer: (Place, Rating) -> Unit) {
    val behind = (PastFinds.finds.count { PastFinds.isFree(it.date) } - 1).coerceIn(0, 2); val hero = corner(Corner.hero)
    Box(Modifier.fillMaxWidth().padding(bottom = (behind * 10).dp)) {
        for (n in behind downTo 1) Box(Modifier.align(Alignment.BottomCenter).padding(horizontal = (n * 12).dp).offset(y = (n * 10).dp).fillMaxWidth().height(90.dp).alpha(1f - n * 0.25f).plate(hero))
        Column(Modifier.fillMaxWidth().plate(hero).clip(hero).animateContentSize(Weight.settle())) {
            FindPhotos(f.files, place?.name ?: L("Where was this?"), whenSaid(f.date), if (place == null) 260.dp else 320.dp)
            Column(Modifier.padding(16.dp), Arrangement.spacedBy(12.dp)) {
                if (place != null) {
                    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { Text(L("How was it?"), Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
                        Box(Modifier.alpha(if (verdict == null) 1f else 0f).pressable(verdict == null) { elsewhere() }.heightIn(min = 44.dp), Alignment.Center) { Text(L("Somewhere else"), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink2) } }
                    VerdictButtons(verdict) { answer(place, it) }
                    Hairline()
                    Box(Modifier.padding(horizontal = 8.dp)) { ToggleRow(if (f.files.size == 1) L("Add this photo to the visit") else L("Add these photos to the visit"), keep, subtitle = photoLine(keep)) { onKeep(it) } }
                } else {
                    Text(why(f), Modifier.padding(horizontal = 8.dp), style = Typo.secondary, color = Ember.ink2)
                    if (f.options.isNotEmpty()) Column { f.options.forEachIndexed { i, o -> if (i > 0) Hairline(Modifier.padding(start = 8.dp))
                        Row(Modifier.fillMaxWidth().rowPress { choose(o.place) }.heightIn(min = 56.dp).padding(horizontal = 8.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(o.place.name, style = Typo.headline, color = Ember.ink); Text(o.place.kindLine, style = Typo.secondary, color = Ember.ink2) }; EmberChevron() } } }
                    if (f.options.isEmpty()) EmberButton(L("Find the place"), icon = "magnifyingglass") { find() } else GlassButton(L("Somewhere else"), Modifier.fillMaxWidth()) { find() }
                }
            }
        }
    }
}

/** The photos of one sitting, with the question on the shade. */
@Composable
private fun FindPhotos(files: List<String>, title: String, sub: String, height: androidx.compose.ui.unit.Dp) {
    var on by remember(files) { mutableIntStateOf(0) }; val said = L("Your photo")
    Box(Modifier.fillMaxWidth().height(IntrinsicSize.Min).clipToBounds()) {
        Box(Modifier.matchParentSize().background(Ember.ink3.copy(alpha = 0.2f))) { androidx.compose.animation.Crossfade(files[on.coerceAtMost(files.lastIndex)], label = "photo") { AsyncImage(PastFinds.file(it), said, Modifier.fillMaxSize(), contentScale = ContentScale.Crop) } }
        Box(Modifier.matchParentSize().background(Brush.verticalGradient(0f to Color.Transparent, 0.35f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.72f))))
        Column(Modifier.fillMaxWidth().heightIn(min = height).padding(horizontal = 20.dp, vertical = 16.dp).padding(end = if (files.size > 1) 48.dp else 0.dp), Arrangement.spacedBy(4.dp, Alignment.Bottom)) {
            Text(title, style = TypoStep.Large.style, color = Color(0xFFFFF6EC)); Text(sub, style = scaled(15f, FontWeight.Normal, 1.5f), color = Color(0xFFFFF6EC).copy(alpha = 0.9f)) }
        if (files.size > 1) Box(Modifier.align(Alignment.BottomEnd).padding(16.dp)) { IconCircle("photo.stack", L("Next photo"), size = 44.dp, overImagery = true) { on = (on + 1) % files.size } }
    }
}

/** Everything to eat or drink right where the photo was taken, and a search for the rest. */
@Composable
private fun ColumnScope.PastPlaceSearch(find: PastFind, pick: (Place) -> Unit) {
    val search = remember { PlaceSearch(PastMap.control) }; var around by remember { mutableStateOf<List<Place>?>(null) }; val close = LocalDismiss.current; val s = find.sitting; val typed = search.query.trim()
    DisposableEffect(Unit) { PastMap.wanted += 1; onDispose { PastMap.wanted -= 1 } }
    LaunchedEffect(Unit) { val span = if (s.vague) 0.05 else 0.01; search.setRegion(s.lat, s.lng, span); around = if (s.vague || !PastMap.ready()) emptyList() else PastFinds.everything(s.lat, s.lng, 150.0) ?: emptyList() }
    SheetBar(L("Where was this?"), close)
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        SearchField(search.query, { search.type(it) }, L("Name of the place"), start = s.vague)
        if (typed.length >= 2) {
            if (search.items.isNotEmpty()) Group(L("Places by that name"), search.items.take(12), pick) else if (search.loading) Wait()
            TextLink(L("Can't find it? Add it")) { SearchDoors.addByHand(typed) { pick(it) } }
        } else around.let { a -> if (a == null) Wait() else if (a.isNotEmpty()) Group(L("Right where it was taken"), a, pick) }
    }
}
@Composable private fun Wait() = Box(Modifier.fillMaxWidth(), Alignment.Center) { Spinner() }
@Composable
private fun Group(title: String, l: List<Place>, pick: (Place) -> Unit) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { Text(title, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
    Column(Modifier.clip(corner(Corner.card)).emberSurface(corner(Corner.card))) { l.forEach { PlaceResultRow(it, null) { pick(it) } } } }
