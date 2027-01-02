package com.adityavaidya.chili.app.past

import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.profile.BackupRestoreView
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.*
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlinx.coroutines.*

/*
 * Bring your history (ImportHistoryView, QuickRateView): paste a list, pick screenshots or a file, tick the places Chili found, then rate the
 * ones you've been to with one tap each.
 */

/** From anywhere: the import page (Home, Get set up, a file opened in Chili) and the one-tap rating. */
object ImportDoor {
    enum class From { Screenshots, File }
    class Open(val from: From? = null, val file: Uri? = null)
    var now by mutableStateOf<Open?>(null)
    /** A .chili backup opened in Chili: what's in it, and one button. */
    var restore by mutableStateOf<Uri?>(null)
    private val lists = setOf("application/json", "application/geo+json", "text/csv", "text/comma-separated-values", "application/csv", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
    @Suppress("DEPRECATION") private fun stream(i: android.content.Intent): Uri? = if (android.os.Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(android.content.Intent.EXTRA_STREAM, Uri::class.java) else i.getParcelableExtra(android.content.Intent.EXTRA_STREAM)
    /** A file shared to Chili or opened in it (Timeline, Swarm's check-ins, a CSV list): the import, ready to match. True when it was one. */
    fun open(c: Context, i: android.content.Intent): Boolean {
        val u = when (i.action) {
            android.content.Intent.ACTION_VIEW -> i.data?.takeIf { it.scheme == "content" }
            android.content.Intent.ACTION_SEND -> if (i.type?.lowercase() in lists) stream(i) else null
            else -> null
        } ?: return false
        val name = runCatching { c.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } }.getOrNull().orEmpty()
        if (name.lowercase().endsWith(".chili")) restore = u else now = Open(file = u)
        i.action = android.content.Intent.ACTION_MAIN // turning the phone doesn't ask again
        return true
    }
    /** Pictures only: "review" reads a made-up list straight into the review. */
    var test: String? = null
}

/** Over the tabs. */
@Composable
fun ImportHost() {
    val o = ImportDoor.now; var kept by remember { mutableStateOf(o) }; if (o != null) kept = o
    Sheet(o != null, { ImportDoor.now = null }) { ListImportView(kept) }
    SheetFor(ImportDoor.restore, { ImportDoor.restore = null }) { BackupRestoreView(it) }
    FullCover(RateQueue.rating, { RateQueue.rating = false }) { PageStackView(remember { PageStack() }) { QuickRateView { RateQueue.rating = false } } }
}

internal enum class ListKind(val raw: String) { Been("Been"), Want("Want to try") }
internal enum class ImportStep { Source, Matching, Review, Done }

/** One line, and the places it could be. [asking]: a Timeline stop with several places around it: we ask which, and nothing is added until you say. */
internal class ImportRow(candidate: ImportCandidate, val options: List<ApplePlace>, on: Boolean, kind: ListKind, asking: Boolean) {
    val id: String = UUID.randomUUID().toString()
    var candidate by mutableStateOf(candidate); var pick by mutableIntStateOf(0); var on by mutableStateOf(on); var kind by mutableStateOf(kind); var asking by mutableStateOf(asking)
    // Your sheet knows better than Apple's category: a bar on the Bars tab is a bar.
    val place: Place by derivedStateOf { Place.of(options[pick]).let { p -> p.copy(experience = this.candidate.kind ?: p.experience, price = p.price.ifEmpty { this.candidate.price ?: "" }) } }
}

/** What the page is holding: the list, what was found, and what it became. */
internal class ListImport {
    var step by mutableStateOf(ImportStep.Source); var text by mutableStateOf(""); var kind by mutableStateOf(ListKind.Been)
    /** The list has both: you sort each place in the review. */
    var mixed by mutableStateOf(false)
    var rows by mutableStateOf(listOf<ImportRow>()); var missed by mutableStateOf(listOf<String>()); var progress by mutableIntStateOf(0); var total by mutableIntStateOf(0)
    var addedBeen by mutableIntStateOf(0); var addedWant by mutableIntStateOf(0)
    /** Came with a verdict (a Beli score) and went straight onto the map. */
    var ranked by mutableIntStateOf(0)
    /** The first few that landed: the place, and what it became. */
    var landed by mutableStateOf(listOf<Pair<Place, String>>())
    /** This list came from Beli, or the app a file came from: the title says so. */
    var beli by mutableStateOf(false); var fromApp by mutableStateOf<String?>(null)
    /** Why a file couldn't be read. */
    var note by mutableStateOf<String?>(null)
    /** Timeline or Swarm stops with no restaurant, café or bar there: home, work, the gym. */
    var notFood by mutableIntStateOf(0)

    private fun known(): Set<String> = (Store.visits.map { it.place.id } + Store.wantToGo.map { it.id }).toSet()

    suspend fun start(list: List<ImportCandidate>) {
        if (list.isEmpty()) return
        total = list.size; progress = 0; rows = emptyList(); missed = emptyList(); notFood = 0; note = null; step = ImportStep.Matching
        val city = Store.city; val span = max(city.span * 6, 0.4); val region = if (city.id.isEmpty()) null else MapRegion(city.lat, city.lng, span, span)
        val known = known(); val usual = kind; val found = ArrayList<ImportRow>(); val misses = ArrayList<String>()
        PastMap.use {
            // Nothing to look the names up with: say so, and keep what was pasted.
            if (!AppConfig.demo && (MapKitToken.on == false || !PastMap.ready())) { note = L("Apple Maps isn't answering."); step = ImportStep.Source; return@use }
            // A few at a time: fast, and kind to Apple's rate limit.
            for (chunk in list.chunked(4)) coroutineScope { chunk.map { c -> async { (c to if (c.foodOnly) ListMatch.stop(c) else ListMatch.match(c, region)).also { progress += 1 } } }.awaitAll() }.forEach { (c, items) ->
                // A Timeline stop with nothing to eat or drink there was somewhere else: not a miss, just not ours.
                val best = items.firstOrNull(); if (best == null) { if (c.foodOnly) notFood += 1 else misses += c.query; return@forEach }
                // A stop with no name is sure when only one place is there; a named one when the name matches.
                val nameless = c.foodOnly && c.query.isEmpty(); val sure = if (nameless) TimelineImport.onlyOne(items.map { ListMatch.distance(c, it) }) else HistoryImport.sameName(c.query, best)
                val there = c.address?.let { HistoryImport.at(it, best) } == true
                found += ImportRow(c, items, (sure || there) && Place.of(best).id !in known, c.been?.let { if (it) ListKind.Been else ListKind.Want } ?: usual, nameless && !sure)
            }
            // One row per real place, in the order they were given. Two Timeline stops at one place: their days together.
            val at = HashMap<String, ImportRow>(); val merged = ArrayList<ImportRow>()
            for (r in found) {
                // Not known yet, so its days can't join anyone else's.
                if (r.asking) { merged += r; continue }
                val first = at[r.place.id]
                if (first == null) { at[r.place.id] = r; merged += r } else if (r.candidate.stamps.isNotEmpty()) first.candidate = first.candidate.copy(stamps = TimelineImport.merge(first.candidate.stamps, r.candidate.stamps))
            }
            rows = merged.filter { !it.asking } + merged.filter { it.asking }; missed = misses; step = ImportStep.Review
        }
    }

    suspend fun file(c: Context, u: Uri) {
        val (name, data) = withContext(Dispatchers.IO) {
            val n = runCatching { c.contentResolver.query(u, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null } }.getOrNull() ?: u.lastPathSegment.orEmpty()
            n to try { c.contentResolver.openInputStream(u)?.use { it.readBytes() } } catch (_: Exception) { null } catch (_: OutOfMemoryError) { null }
        }
        if (data == null) { note = L("Couldn't open that file. Try saving it to Files first."); return }
        file(data, name)
    }

    private sealed interface Read { class Stops(val from: TimelineImport.Source, val list: List<ImportCandidate>, val n: Int) : Read; class Places(val list: List<ImportCandidate>, val mixed: Boolean = false, val beli: Boolean = false) : Read; object Sheet : Read; object Big : Read }
    /** A spreadsheet (Excel, or a CSV with columns like Price and Classification) comes in with its tiers; a Timeline or Swarm export with its days; anything else as a list. */
    suspend fun file(data: ByteArray, name: String) {
        fromApp = null; note = null; val lower = name.lowercase()
        // Timeline files run to tens of megabytes: read off the main thread.
        val got: Read = withContext(Dispatchers.Default) { try {
            if (lower.endsWith(".json")) TimelineImport.stops(data)?.let { (s, l) -> return@withContext Read.Stops(s, TimelineImport.candidates(l), l.size) }
            if (lower.endsWith(".xlsx")) return@withContext SheetImport.candidates(SheetImport.sheets(data)).let { if (it.isEmpty()) Read.Sheet else Read.Places(it, mixed = true) }
            if (lower.endsWith(".csv")) {
                val rows = HistoryImport.csvRows(String(data, Charsets.UTF_8).removePrefix("\uFEFF"))
                // Name and score columns: a Beli list, scores and order kept.
                HistoryImport.beliRows(rows)?.let { l -> return@withContext Read.Places(l, l.any { it.been == false }, true) }
                // Swarm's check-ins: a venue, where it is and when.
                TimelineImport.stops(rows)?.let { return@withContext Read.Stops(TimelineImport.Source.Swarm, TimelineImport.candidates(it), it.size) }
                if (SheetImport.looksLikeSheet(rows)) return@withContext Read.Places(SheetImport.candidates(rows, name), mixed = true)
            }
            Read.Places(HistoryImport.fromFile(data, name), mixed)
        } catch (_: OutOfMemoryError) { Read.Big } }
        when (got) {
            Read.Sheet -> note = L("Couldn't read that spreadsheet. Try File, Download as, CSV, then pick that.")
            Read.Big -> note = L("Couldn't open that file. Try saving it to Files first.")
            is Read.Stops -> if (got.n == 0) note = L("No visits in that file. Check it's the Timeline export, not your saved places.") else { fromApp = if (got.from == TimelineImport.Source.Timeline) "Google Maps" else "Swarm"; beli = false; mixed = false; kind = ListKind.Been; start(got.list) }
            is Read.Places -> { mixed = got.mixed; if (got.beli) beli = true; start(got.list) }
        }
    }

    suspend fun screenshots(pictures: List<List<HistoryImport.Read>>, ofBeli: Boolean) {
        note = null; fromApp = null
        if (!ofBeli) { start(HistoryImport.fromText(pictures.joinToString("\n") { HistoryImport.names(it) })); return }
        val l = HistoryImport.beli(pictures); beli = l.isNotEmpty()
        if (l.isEmpty()) { note = L("Couldn't read a Beli list in those. Pick screenshots of Been or Want to try."); return }
        // Scores mean Been; no scores is the Want to try list.
        kind = if (l.any { it.verdict != null }) ListKind.Been else ListKind.Want; mixed = false; start(l)
    }

    fun commit() {
        val on = rows.filter { it.on }; val been = on.filter { it.kind == ListKind.Been }.map { it.place }.distinctBy { it.id }; val want = on.filter { it.kind == ListKind.Want }.map { it.place }.distinctBy { it.id }
        // Two stops can turn out to be one place once you've said which.
        for (r in on) r.candidate.tier?.let { ListTiers.set(it, r.place.id) }
        for (p in want.reversed()) if (!Store.visited(p)) Store.setHitList(p, true)
        val fresh = Store.visits.isEmpty()
        // Beli scores are verdicts already: straight onto the map, ranked in Beli's order after anything ranked before.
        val scored = HashSet<String>(); val next = HashMap<String, Int>() // each kind in each country has its own ranking
        val today = LocalDate.now().atStartOfDay(ZoneId.systemDefault()).toInstant()
        for (r in on.filter { it.kind == ListKind.Been && it.candidate.verdict != null }.sortedBy { it.candidate.order ?: 0 }) {
            val p = r.place; if (Store.visited(p)) continue
            val country = Store.countryKey(p); val shelf = p.experience.raw + country; val at = next[shelf] ?: Store.ranked(p.experience, country).size
            Store.log(Visit(UUID.randomUUID().toString(), p, today, "", r.candidate.verdict!!), at); next[shelf] = at + 1; scored += p.id
        }
        val rate = been.filter { !Store.visited(it) && it.id !in scored }
        // Timeline and Swarm days ride along, so the verdict lands on each day you were there.
        for (p in rate) RateQueue.add(p, on.filter { it.kind == ListKind.Been && it.place.id == p.id }.fold(emptyList()) { l, r -> TimelineImport.merge(l, r.candidate.stamps) })
        if (fresh && scored.isEmpty()) (been + want).filter { it.city.isNotEmpty() }.groupingBy { it.city }.eachCount().maxByOrNull { it.value }?.let { Store.cityID = it.key }
        addedBeen = rate.size; addedWant = want.size; ranked = scored.size
        landed = on.distinctBy { it.place.id }.mapNotNull { r -> val p = r.place
            if (p.id in scored) p to r.candidate.verdict!!.word else if (r.kind == ListKind.Want) p to L("Hit list") else if (rate.any { it.id == p.id }) p to L("To rate") else null }
        step = ImportStep.Done
    }
}

@Composable
fun ColumnScope.ListImportView(open: ImportDoor.Open? = null) {
    val m = remember { ListImport() }; val close = LocalDismiss.current; val c = LocalContext.current; val scope = rememberCoroutineScope(); val feel = rememberFeel()
    var parsed by remember { mutableStateOf(listOf<ImportCandidate>()) }; var opening by remember { mutableStateOf(false) }; val tried = remember { HashSet<String>() }
    var reading by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(m.text) { parsed = withContext(Dispatchers.Default) { HistoryImport.fromText(m.text) } }
    /** Pasted map links (short ones especially) are swapped for links that carry the place's name. */
    fun openLinks() {
        val todo = HistoryImport.toOpen(m.text).filter { it !in tried }; if (opening || todo.isEmpty()) return
        opening = true; tried += todo
        scope.launch {
            val swaps = PastMap.use { if (MapKitToken.on != false) PastMap.ready(); ListMatch.open(todo) }
            for ((from, to) in swaps.toList().sortedByDescending { it.first.length }) m.text = m.text.replace(from, to)
            opening = false; openLinks() // anything pasted while we were busy
        }
    }
    LaunchedEffect(m.text) { openLinks() }
    fun shots(l: List<Uri>, beli: Boolean) { if (l.isEmpty()) return; reading = if (beli) "beli" else "shots"; scope.launch { try { val r = ListMatch.read(c, l); reading = null; m.screenshots(r, beli) } finally { reading = null } } }
    val beli = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(30)) { shots(it, true) }
    val shots = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(20)) { shots(it, false) }
    fun load(u: Uri) { reading = "file"; scope.launch { try { m.file(c, u) } finally { reading = null } } }
    val file = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { it?.let(::load) }
    val images = PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
    val pickFile = { file.launch(arrayOf("text/*", "application/json", "application/geo+json", "application/csv", "application/vnd.ms-excel", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/octet-stream")) }
    LaunchedEffect(Unit) {
        ImportDoor.test?.takeIf { it != "source" }?.let { t -> ImportDoor.test = null; ImportTest.run(m, t); return@LaunchedEffect }
        // Shared from Files, Mail or Google Maps, or opened in Chili.
        open?.file?.let(::load); val from = open?.from ?: return@LaunchedEffect; delay(500) // once the page is up
        if (from == ImportDoor.From.Screenshots) shots.launch(images) else pickFile()
    }

    SheetBar(if (m.step == ImportStep.Source) L("Bring your history") else if (m.beli) L("From Beli") else m.fromApp?.let { L("From %@", it) } ?: L("Bring your history"), close) { if (m.step == ImportStep.Review) ReviewMenu(m) }
    AnimatedContent(m.step, Modifier.weight(1f), transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "step") { s ->
        when (s) {
            ImportStep.Source -> Source(m, parsed, opening, reading, { scope.launch { m.start(parsed) } }, { beli.launch(images) }, { shots.launch(images) }, pickFile)
            ImportStep.Matching -> Matching(m)
            ImportStep.Review -> Review(m) { m.commit(); Haptics.play(c, Feel.Success) }
            ImportStep.Done -> Done(m, { feel(Feel.Selection); close?.invoke(); RateQueue.rating = true }, { feel(Feel.Selection); close?.invoke(); AppRouter.open(Route.Ranking(null), "home") }) { close?.invoke() }
        }
    }
}

// MARK: 1. Where from

@Composable
private fun Source(m: ListImport, parsed: List<ImportCandidate>, opening: Boolean, reading: String?, start: () -> Unit, beli: () -> Unit, shots: () -> Unit, file: () -> Unit) {
    val c = LocalContext.current; val keyboard = LocalSoftwareKeyboardController.current; var photos by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("Bring in the places you've already saved"), style = TypoStep.Title.style, color = Ember.ink)
            Text(L("Paste the list you keep in Notes or links from Apple Maps, or screenshot your Google or Apple Maps lists. We find every place on the map, you tick the right ones."), style = Typo.body, color = Ember.ink2)
        }
        // Ask once, up front, what the list is. A mixed list gets sorted place by place in the review.
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("What's on this list?"), style = TypoStep.Group.style, color = Ember.ink)
            Row(Modifier.fillMaxWidth().height(IntrinsicSize.Min), Arrangement.spacedBy(8.dp)) {
                KindChoice(L("Been there"), "fork.knife", !m.mixed && m.kind == ListKind.Been) { m.kind = ListKind.Been; m.mixed = false }
                KindChoice(L("Want to try"), "bookmark.fill", !m.mixed && m.kind == ListKind.Want) { m.kind = ListKind.Want; m.mixed = false }
                KindChoice(L("A mix"), "arrow.left.arrow.right", m.mixed) { m.kind = ListKind.Been; m.mixed = true }
            }
            Text(if (m.mixed) L("You'll mark each place Been or To try before adding.") else if (m.kind == ListKind.Been) L("They'll go on your map, ready for a quick verdict each.") else L("They'll go on your hit list. You can still switch any of them."), style = Typo.caption, color = Ember.ink2)
        }
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile)).padding(12.dp)) {
                val hint = L("Dishoom\nPrufrock Coffee, get the flat white\nAttaboy, Lower East Side")
                BasicTextField(m.text, { m.text = it }, Modifier.fillMaxWidth().heightIn(min = 150.dp).semantics { contentDescription = L("Bring in the places you've already saved") }, textStyle = Typo.body.copy(color = Ember.ink), cursorBrush = SolidColor(Ember.ember), decorationBox = { field ->
                    Box { if (m.text.isEmpty()) Text(hint, Modifier.clearAndSetSemantics {}, style = Typo.body, color = Ember.ink2); field() } })
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    if (opening) { Spinner(size = 14.dp); Text(L("Opening Apple Maps links"), Modifier.weight(1f), style = Typo.caption, color = Ember.ink2) }
                    else Text(if (m.text.isEmpty()) "" else L("%lld places", parsed.size), Modifier.weight(1f), style = Typo.caption, color = Ember.ink2)
                    GlassButton(c.getString(android.R.string.paste), icon = "doc.on.doc") { c.getSystemService(ClipboardManager::class.java)?.primaryClip?.let { k -> (0 until k.itemCount).mapNotNull { k.getItemAt(it).coerceToText(c)?.toString() }.joinToString("\n") }?.takeIf { it.isNotBlank() }?.let { m.text = (if (m.text.isEmpty()) "" else m.text + "\n") + it } }
                }
            }
            EmberButton(L("Find these places"), icon = "sparkle.magnifyingglass", enabled = !opening && parsed.isNotEmpty()) { keyboard?.hide(); start() }
        }
        Text(L("Or"), Modifier.fillMaxWidth(), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center)
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(L("From another app"), Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            Column(Modifier.fillMaxWidth().clip(corner(Corner.card)).emberSurface(corner(Corner.card))) {
                val idle = reading == null
                SourceRow("list.number", if (reading == "beli") L("Reading your Beli list…") else "Beli", L("Screenshot Been or Want to try as you scroll. Scores and order come too."), reading == "beli", idle, beli); Line()
                if (PastFinds.on) { SourceRow("photo.on.rectangle.angled", L("Your photos"), if (PastFinds.finds.isEmpty()) L("The plate, the menu, the sign outside. Chili works out where it was and asks you.") else L("Some are still waiting for your answer.")) { photos = true }; Line() }
                SourceRow("clock.arrow.circlepath", if (reading == "file") L("Reading your Timeline…") else "Google Maps Timeline", L("In Google Maps, open Settings, then Location, then Export Timeline data. Pick the file."), reading == "file", idle, file); Line()
                SourceRow("checkmark.seal", "Swarm", L("Ask Foursquare for your data in its privacy settings, then pick the check-ins file."), enabled = idle, action = file); Line()
                SourceRow("camera.viewfinder", if (reading == "shots") L("Reading your screenshots…") else L("Screenshots"), L("Of a Notes list, a Google or Apple Maps list, an Instagram save."), reading == "shots", idle, shots); Line()
                SourceRow("doc.badge.arrow.up", L("Google Maps lists"), L("Saved lists or starred places from takeout.google.com. Pick the CSV or JSON."), enabled = idle, action = file); Line()
                SourceRow("tablecells", L("A spreadsheet"), L("Excel or CSV, one place a row. Tiers, prices and tabs come too."), enabled = idle, action = file)
            }
        }
        m.note?.let { Text(it, Modifier.semantics { liveRegion = LiveRegionMode.Polite }, style = Typo.caption, color = Theme.primaryText) }
        Column(Modifier.fillMaxWidth().clip(corner(Corner.card)).emberSurface(corner(Corner.card))) {
            Help(L("How do I get my Google Maps lists?"), L("Easiest: open the list in Google Maps and take screenshots as you scroll, then pick them above.\n\nFor everything at once: go to takeout.google.com on any browser, untick everything except \"Saved\" (your lists) and \"Maps (your places)\" (starred places), and export. Open the download in Files and pick the CSV or Saved Places.json here.")); Line()
            Help(L("How do I bring my Beli list?"), L("In Beli, open your Profile, then Been. Take screenshots as you scroll to the bottom, then pick them all with From Beli above. Do the same for Want to try.\n\nYour scores become verdicts (9 and up is Obsessed, 8s are Would go back, 7s Solid), and your Beli order becomes your starting ranking. You can change any of it after.\n\nGot a CSV with name and score columns? Pick it with A spreadsheet.")); Line()
            Help(L("How do I bring my Apple Maps places?"), L("Saved places and guides: in Apple Maps, open Library, then Places or one of your Guides. Take screenshots as you scroll, then pick them above.\n\nA few favourites: tap a place, then Share and Copy Link, and paste the links in the box. Paste as many as you like; each one comes in at its exact spot."))
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Icon(sf("lock.fill"), null, Modifier.padding(top = 2.dp).size(14.dp), tint = Ember.ink2); Text(L("Everything is read and matched on your phone. Nothing is uploaded."), style = Typo.caption, color = Ember.ink2) }
    }
    Sheet(photos, { photos = false }) { PastPhotosView() }
}

@Composable private fun Line() = Hairline(Modifier.padding(horizontal = 16.dp))

@Composable
private fun RowScope.KindChoice(title: String, icon: String, on: Boolean, pick: () -> Unit) {
    val feel = rememberFeel(); val s = corner(Corner.small); val ink = if (on) Ember.selectedText else Ember.ink
    Column(Modifier.weight(1f).fillMaxHeight().pressable { feel(Feel.Selection); pick() }.clip(s).background(if (on) Ember.selectedFill else Ember.solidGlass).border(1.dp, Ember.ink.copy(alpha = if (on) 0f else 0.1f), s).padding(horizontal = 4.dp, vertical = 12.dp).semantics(mergeDescendants = true) { selected = on },
        Arrangement.spacedBy(8.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Icon(sf(icon), null, Modifier.size(20.dp), tint = ink); Text(title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink, textAlign = TextAlign.Center)
    }
}

/** Another app: what to pick, and one line on how to get it out of that app. */
@Composable
private fun SourceRow(icon: String, title: String, sub: String, busy: Boolean = false, enabled: Boolean = true, action: () -> Unit) =
    Row(Modifier.fillMaxWidth().rowPress(enabled) { action() }.heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        if (busy) Box(Modifier.size(28.dp, 38.dp), Alignment.Center) { Spinner() } else IconTile(icon)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.headline, color = Ember.ink); Text(sub, style = Typo.secondary, color = Ember.ink2) }; EmberChevron()
    }

/** A question that opens to its answer, with the chevron every other row has, turned down once it's open. */
@Composable
private fun Help(title: String, words: String) {
    var open by rememberSaveable(title) { mutableStateOf(false) }; val turn by androidx.compose.animation.core.animateFloatAsState(if (open) 90f else 0f, Weight.settle(), label = "chevron")
    Column(Modifier.fillMaxWidth().animateContentSize(Weight.settle())) {
        Row(Modifier.fillMaxWidth().rowPress { open = !open }.heightIn(min = 52.dp).padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) { stateDescription = if (open) L("Closes the answer") else L("Opens the answer") }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = Typo.body, color = Ember.ink); Box(Modifier.rotate(turn)) { EmberChevron() } }
        if (open) Text(words, Modifier.padding(horizontal = 16.dp).padding(bottom = 16.dp), style = Typo.subheadline, color = Ember.ink2)
    }
}

// MARK: 2. Matching

@Composable
private fun Matching(m: ListImport) = Column(Modifier.fillMaxSize().padding(horizontal = 48.dp), Arrangement.spacedBy(16.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
    LinearProgressIndicator({ m.progress.toFloat() / max(m.total, 1) }, Modifier.widthIn(max = 260.dp).fillMaxWidth().clearAndSetSemantics {}, color = Ember.ember, trackColor = Ember.wash, drawStopIndicator = {})
    Text(L("Finding %lld of %lld", m.progress, m.total), style = Typo.headline, color = Ember.ink)
    Text(if (m.total > 40) L("Matching each one on Apple Maps. A long list takes a few minutes; keep the app open.") else L("Matching each one on Apple Maps"), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center)
}

// MARK: 3. Are these the places?

/** How many were found, how to fix one, and what was left out. */
private fun reviewLine(m: ListImport): String {
    val n = m.rows.size
    if (m.fromApp == null) return if (m.mixed) L("%lld places found. Tap a row to fix the match, swipe to move it.", n) else L("%lld places found. Tap a row to fix the match.", n)
    val line = if (m.fromApp == "Swarm") L("%lld restaurants, cafés and bars in your check-ins. Tap a row to fix the match.", n) else L("%lld restaurants, cafés and bars in your Timeline. Tap a row to fix the match.", n) + if (m.rows.any { it.asking }) " " + L("Some stops had a few places around. Tap those to say which.") else ""
    return if (m.notFood > 0) line + " " + L("%lld other stops left out.", m.notFood) else line
}

@Composable
private fun Review(m: ListImport, add: () -> Unit) {
    val feel = rememberFeel(); val chosen = m.rows.count { it.on }; val known = remember { (Store.visits.map { it.place.id } + Store.wantToGo.map { it.id }).toSet() }
    fun move(r: ImportRow) = (if (r.kind == ListKind.Been) ListKind.Want else ListKind.Been).let { to -> Triple(if (to == ListKind.Been) L("Move to Been") else L("Move to Want to try"), if (to == ListKind.Been) "fork.knife" else "bookmark") { feel(Feel.Selection); r.kind = to } }
    Box(Modifier.fillMaxSize()) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 120.dp)) {
            item("line") { Text(reviewLine(m), style = Typo.secondary, color = Ember.ink2) }
            for (k in ListKind.entries) {
                val l = m.rows.filter { it.kind == k }; if (l.isEmpty()) continue
                item(k.raw) { Head(loc(k.raw), l.size) }
                itemsIndexed(l, { _, r -> r.id }) { i, r ->
                    val s = groupShape(i, l.size); val (title, icon, run) = move(r)
                    Column(Modifier.animateItem().clip(s).background(Ember.wash)) {
                        if (i > 0) Hairline(Modifier.padding(start = 60.dp))
                        SwipeRow(r.id, listOf(SwipeAction(title, icon, Ember.stem, run))) { HoldMenu(listOf(MenuItem(title, icon, action = run))) { ReviewRow(r, !r.asking && r.place.id in known) } }
                    }
                }
            }
            if (m.missed.isNotEmpty()) {
                item("missed") { Head(L("Not found"), m.missed.size) }
                itemsIndexed(m.missed) { i, t -> Column(Modifier.clip(groupShape(i, m.missed.size)).background(Ember.wash)) { if (i > 0) Hairline(Modifier.padding(start = 16.dp)); Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(horizontal = 16.dp, vertical = 12.dp), Alignment.CenterStart) { Text(t, style = Typo.secondary, color = Ember.ink2) } } }
                item("how") { Text(L("Add these from Search with the name as it shows on Maps."), Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = Typo.caption, color = Ember.ink2) }
            }
        }
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
            EmberButton(if (chosen == 0) L("Tick the places to add") else L("Add %lld places", chosen), icon = "checkmark", enabled = chosen > 0, action = add) }
    }
}
private fun groupShape(i: Int, n: Int): Shape { val r = Corner.card.dp; return androidx.compose.foundation.shape.RoundedCornerShape(if (i == 0) r else 0.dp, if (i == 0) r else 0.dp, if (i == n - 1) r else 0.dp, if (i == n - 1) r else 0.dp) }

@Composable
private fun Head(title: String, n: Int) = Row(Modifier.padding(top = 20.dp, bottom = 8.dp).semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(title, style = Typo.headline, color = Ember.ink); Text("$n", style = Typo.secondary, color = Ember.ink2) }

/** Everything that isn't the main action lives here, not in a row of loose links under the button. */
@Composable
private fun ReviewMenu(m: ListImport) {
    fun all(k: ListKind) = m.rows.forEach { it.kind = k }
    TapMenu(buildList {
        add(MenuItem(L("Tick all"), "checkmark.circle") { m.rows.forEach { if (!it.asking) it.on = true } }); add(MenuItem(L("Untick all"), "circle") { m.rows.forEach { it.on = false } })
        if (m.mixed) { add(MenuItem(L("All to Been"), "fork.knife") { all(ListKind.Been) }); add(MenuItem(L("All to Want to try"), "bookmark") { all(ListKind.Want) }) }
        add(MenuItem(L("Start again"), "arrow.counterclockwise") { m.step = ImportStep.Source })
    }, L("More")) { Box(Modifier.size(44.dp), Alignment.Center) { Icon(sf("ellipsis"), null, Modifier.size(20.dp), tint = Ember.ink) } }
}

@Composable
private fun ReviewRow(r: ImportRow, already: Boolean) {
    val feel = rememberFeel(); val said = if (r.on) L("Included") else L("Left out"); val p = r.place
    val items = r.options.mapIndexed { i, o -> MenuItem(L("%@, %@", o.name.ifEmpty { L("Place") }, Place.of(o).let { x -> x.area.ifEmpty { x.city } }), "mappin", checked = i == r.pick && !r.asking) { feel(Feel.Selection); r.pick = i; r.asking = false; r.on = true } } +
        // Still a question: leaving it unanswered leaves it out.
        if (r.asking) emptyList() else listOf(MenuItem(L("Not this place"), destructive = true) { r.on = false })
    Row(Modifier.fillMaxWidth().alpha(if (r.on || r.asking) 1f else 0.5f).heightIn(min = 60.dp).padding(start = 8.dp, end = 16.dp).padding(vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        // Nothing to tick until you've said which place it was: the row asks.
        Box(Modifier.size(44.dp).then(if (r.asking) Modifier.clearAndSetSemantics {} else Modifier.pressable { feel(Feel.Selection); r.on = !r.on }.semantics { contentDescription = said }), Alignment.Center) {
            Icon(sf(if (r.asking) "questionmark.circle" else if (r.on) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (r.on) Ember.ember else Ember.ink3) }
        TapMenu(items, if (r.asking) L("Where was this?") else p.name, Modifier.weight(1f)) { if (r.asking) Asked(r, p) else Found(r, p, already) }
        // What the place becomes: a Beli score's verdict, with the score beside it. The chip is a choice: a score that landed on the wrong side of a line can be moved.
        val v = r.candidate.verdict
        if (!r.asking && r.kind == ListKind.Been && v != null) {
            TapMenu(Rating.entries.reversed().map { x -> MenuItem(x.word, x.symbol, checked = x == v) { feel(Feel.Selection); r.candidate = r.candidate.copy(verdict = x) } }, L("Verdict: %@", v.word)) { Text(v.short, Modifier.clip(Capsule).background(Ember.wash).padding(horizontal = 8.dp, vertical = 4.dp), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.link, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
            r.candidate.score?.let { Text(String.format(Locale.getDefault(), "%.1f", it), style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
        }
    }
}

@Composable
private fun Found(r: ImportRow, p: Place, already: Boolean) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    PlaceThumb(p, Modifier.size(44.dp).clip(corner(10f)), side = 44.dp, cornerRadius = 10f); val c = r.candidate; val strong = Typo.caption.copy(fontWeight = FontWeight.SemiBold)
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
        Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); val at = listOf(p.area, p.city).filter { it.isNotEmpty() }.joinToString(", "); if (at.isNotEmpty()) Text(at, style = Typo.secondary, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        if (already) Text(L("Already on your map"), style = Typo.caption, color = Ember.ink2)
        else if (c.stamps.isNotEmpty()) Text(c.stamps.summary(p.experience), style = strong, color = Ember.kicker)
        else if (c.query.isNotEmpty() && !NameMatch.same(c.query, p.name, listOf(p.city, p.area))) Text(L("Check this one: you had “%@”", c.query), style = strong, color = Ember.saffronText)
        else c.tier?.let { t -> Text(listOfNotNull(t.label, c.price).joinToString(", "), style = strong, color = Ember.kicker) }
    }
}

/** Several places around a stop: when it was, and what it could have been. Never one name as if we knew. */
@Composable
private fun Asked(r: ImportRow, nearest: Place) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
    Text(L("Where was this?"), style = Typo.headline, color = Ember.ink)
    if (r.candidate.stamps.isNotEmpty()) Text(r.candidate.stamps.summary(nearest.experience), style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
    Text(orList(r.options.map { it.name }), style = Typo.caption, color = Ember.ink2)
}

// MARK: 4. Rate now or later

@Composable
private fun Done(m: ListImport, rate: () -> Unit, ranking: () -> Unit, close: () -> Unit) = Column(Modifier.fillMaxSize()) {
    val all = m.addedBeen + m.addedWant + m.ranked
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 20.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        Text(if (all == 0) L("All already on your map.") else L("%lld places in", all), style = TypoStep.Title.style, color = Ember.ink)
        if (all > 0) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (m.ranked > 0) DoneLine("list.number", L("%lld on your map, ranked by your scores", m.ranked)); if (m.addedWant > 0) DoneLine("bookmark.fill", L("%lld on your hit list", m.addedWant)); if (m.addedBeen > 0) DoneLine("hand.tap", L("%lld to rate, one tap each", m.addedBeen)) }
        if (m.landed.isNotEmpty()) Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.card))) {
            m.landed.take(5).forEachIndexed { i, (p, note) -> if (i > 0) Line()
                Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(horizontal = 16.dp, vertical = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    PlaceThumb(p, Modifier.size(44.dp).clip(corner(10f)), side = 44.dp, cornerRadius = 10f)
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); val at = listOf(p.area, p.city).filter { it.isNotEmpty() }.joinToString(", "); if (at.isNotEmpty()) Text(at, style = Typo.secondary, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
                    Text(note, style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) } }
            if (m.landed.size > 5) { Line(); Box(Modifier.heightIn(min = 48.dp).padding(horizontal = 16.dp), Alignment.CenterStart) { Text(L("and %lld more", m.landed.size - 5), style = Typo.secondary, color = Ember.ink2) } }
        }
    }
    Column(Modifier.fillMaxWidth().bottomGround().navigationBarsPadding().padding(horizontal = 16.dp).padding(top = 12.dp, bottom = 12.dp), Arrangement.spacedBy(12.dp)) {
        if (m.addedBeen > 0) { EmberButton(L("Rate the %lld you've been to", m.addedBeen), icon = "hand.tap", action = rate); if (m.ranked > 0) CreamButton(L("See your ranking"), Modifier.fillMaxWidth(), action = ranking) }
        else if (m.ranked > 0) EmberButton(L("See your ranking"), icon = "list.number", action = ranking) else EmberButton(L("Done"), icon = "checkmark", action = close)
    }
}
@Composable private fun DoneLine(icon: String, text: String) = Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf(icon), null, Modifier.size(20.dp), tint = Ember.link); Text(text, style = Typo.body, color = Ember.ink) }

// MARK: - One tap per spot

/** Rate the places you brought in, one card at a time: tap a verdict and the next one slides in. */
@Composable
fun QuickRateView(close: () -> Unit) {
    val q = RateQueue; val c = LocalContext.current; val scope = rememberCoroutineScope()
    var done by remember { mutableIntStateOf(0) }; val began = remember { q.places.size }; var picked by remember { mutableStateOf<Rating?>(null) }
    /** Skipped this time: they stay in the queue for later but don't come round again now. */
    var skipped by remember { mutableStateOf(setOf<String>()) }
    val p = q.places.firstOrNull { it.id !in skipped }
    // Logged from the place page instead: it's done, so it leaves the queue.
    LaunchedEffect(Store.visits.size) { for (x in q.places) if (picked == null && Store.visited(x)) { q.remove(x); done += 1 } }
    fun rate(p: Place, r: Rating) {
        // From Timeline or Swarm: one visit for each day you were there, on that day and at that meal. Otherwise today.
        val days = q.days(p); fun at(d: LocalDate): Instant = d.atStartOfDay(ZoneId.systemDefault()).toInstant()
        if (days.isEmpty()) Store.log(Visit(UUID.randomUUID().toString(), p, at(LocalDate.now()), "", r), null) else for (d in days) Store.log(Visit(UUID.randomUUID().toString(), p, at(d.day), p.experience.moment(d.hour), r), null)
        q.remove(p); done += 1
    }
    /** The pick shows for a moment, lands with a thud, and the next spot comes up. */
    fun answer(p: Place, r: Rating) { if (picked != null) return; picked = r; Haptics.verdictSaved(c); scope.launch { delay(320); rate(p, r); picked = null } }
    Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding()) {
        SheetBar(L("Rate your spots"), close)
        if (p != null) Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).navigationBarsPadding().padding(Theme.margin.dp), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
            Text(L("%lld of %lld", done + 1, max(began, done + q.places.size)), style = Typo.caption, color = Ember.ink2)
            AnimatedContent(p, transitionSpec = { (fadeIn(Weight.fade()) + scaleIn(Weight.settle(), 0.94f)) togetherWith (fadeOut(Weight.fade()) + slideOutHorizontally(Weight.settle()) { -it }) }, contentKey = { it.id }, label = "spot") { x ->
                // Tap the photo to check it's the right place before rating.
                val days = q.days(x); val shown = if (x.id == p.id) picked else null
                QuestionCard(x, x.name, if (days.isEmpty()) x.kindLine else days.summary(x.experience), behind = q.places.size - skipped.size - 1, photoHeight = 320.dp) {
                    QuestionLine(L("Never been"), hidden = shown != null) { q.remove(x) }; VerdictButtons(shown) { answer(x, it) } }
            }
            TextLink(L("Skip for now"), chevron = false) { if (picked == null) skipped = skipped + p.id }
        } else Column(Modifier.weight(1f).fillMaxWidth().navigationBarsPadding().padding(Theme.margin.dp), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
            Spacer(Modifier.weight(1f)); Icon(sf("checkmark.seal.fill"), null, Modifier.size(60.dp), tint = Theme.primary)
            Text(if (done > 0) L("%lld spots on your map.", done) else if (skipped.isEmpty()) L("Nothing to rate.") else L("Saved for later."), style = TypoStep.Title.style, color = Ember.ink, textAlign = TextAlign.Center)
            if (skipped.isNotEmpty()) Text(L("%lld skipped. They'll be here when you're ready.", skipped.size), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center)
            Spacer(Modifier.weight(1f)); EmberButton(L("See your map"), icon = "map") { close() }
        }
    }
}

/** Pictures only: made-up lists, read the way a real one is. */
internal object ImportTest {
    suspend fun run(m: ListImport, what: String) {
        val w = Store.wantToGo.take(3); val v = Store.visits.map { it.place }.distinctBy { it.id }.take(3); val names = (w + v).map { it.name }; if (names.size < 4) return
        when (what) {
            "timeline" -> { m.fromApp = "Google Maps"; val t = LocalDate.now(); m.start((w + v).mapIndexed { i, p -> ImportCandidate(if (i == 1) "" else p.name, p.lat to p.lng, been = true, stamps = List(i % 3 + 1) { n -> ImportStamp(t.minusDays(20L * (n + 1) + i), 19) }, foodOnly = true) }) }
            "beli" -> { m.beli = true; m.start(names.mapIndexed { i, n -> ImportCandidate(n, verdict = HistoryImport.verdict(9.4 - i), score = 9.4 - i, order = i) }) }
            "matching" -> { m.total = 24; m.progress = 9; m.step = ImportStep.Matching; return }
            else -> { m.mixed = true; m.start(names.mapIndexed { i, n -> ImportCandidate(n, been = i % 2 == 0, tier = ListTier.entries[i % 5], price = "$$") } + ImportCandidate("Nowhere Special")) }
        }
        m.rows.forEach { if (!it.asking) it.on = true }; if (what == "done") m.commit()
    }
}
