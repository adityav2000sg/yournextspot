package com.adityavaidya.chili.app.profile

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import android.content.ClipData
import android.content.Intent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.*
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** Hands files to the share sheet. */
fun shareFiles(c: android.content.Context, files: List<File>, type: String = "application/octet-stream") {
    if (files.isEmpty()) return
    val uris = ArrayList(files.map { FileProvider.getUriForFile(c, c.packageName + ".files", it) })
    val i = (if (uris.size == 1) Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_STREAM, uris[0]) else Intent(Intent.ACTION_SEND_MULTIPLE).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris))
        .setType(type).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = ClipData.newRawUri(null, uris[0]).also { d -> uris.drop(1).forEach { d.addItem(ClipData.Item(it)) } } }
    runCatching { c.startActivity(Intent.createChooser(i, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
}

/** "Download my spots" (SpotsExport.swift): from the server, or the same files built from what's on this phone. */
object SpotsExport {
    val headers = listOf("Date", "Place", "Kind", "Cuisine", "Area", "City", "Country", "Verdict", "Rank", "When", "Vibes", "With", "You had", "Note", "Latitude", "Longitude")
    suspend fun files(): List<File> {
        val day = LocalDate.now().toString(); val dir = File(ChiliApp.instance.cacheDir, "export").apply { deleteRecursively(); mkdirs() }
        val csv = File(dir, "chili-spots-$day.csv"); val json = File(dir, "chili-$day.json"); val signed = Session.user != null
        // Offline, over the day's limit, or a server fault: built here instead.
        suspend fun fetch(q: Map<String, String>) = if (!signed || AppConfig.demo) null else try { Api.data("/me/export", q).takeIf { it.isNotEmpty() } } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
        val a = fetch(mapOf("format" to "csv")); val b = fetch(emptyMap()); val visits = Store.visits; val local = localJson()
        return withContext(Dispatchers.IO) { runCatching { csv.writeBytes(a ?: localCsv(visits).toByteArray()); json.writeBytes(b ?: local.toByteArray()) }; listOf(csv, json).filter { it.exists() } }
    }
    private fun day(v: Visit) = v.day ?: v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate().toString()
    fun row(v: Visit): List<String> { val p = v.place
        fun six(d: Double) = String.format(java.util.Locale.ROOT, "%.6f", d)
        return listOf(day(v), p.name, p.experience.single, p.cuisine, p.area, p.city, p.country, v.rating.exported, v.rank?.toString() ?: "", v.moment, v.vibes.joinToString("; "), v.with.joinToString("; "), v.answers.values.sorted().joinToString("; "), v.note, six(p.lat), six(p.lng)) }
    /** With a byte-order mark so Excel reads it as UTF-8. */
    fun localCsv(visits: List<Visit>): String = "\uFEFF" + (listOf(headers) + visits.sortedByDescending { it.visitDate }.map(::row)).joinToString("\r\n") { r -> r.joinToString(",") { cell(it) } } + "\r\n"
    /** Cells that start with = + - @ get an apostrophe so a spreadsheet never runs them; cells with commas, quotes or line breaks are quoted. */
    fun cell(raw: String): String { val s = if (raw.firstOrNull()?.let { it in "=+-@" } == true) "'$raw" else raw; return if (s.any { it in ",\"\n\r" }) "\"" + s.replace("\"", "\"\"") + "\"" else s }
    private fun localJson(): String { val u = Session.user; val pretty = Json { prettyPrint = true; explicitNulls = false }
        return pretty.encodeToString(JsonObject.serializer(), buildJsonObject {
            put("app", "Chili"); put("exportedAt", Instant.now().truncatedTo(ChronoUnit.SECONDS).toString())
            put("lists", buildJsonArray { for ((n, ps) in listOf("Hit list" to Store.wantToGo) + Store.lists.map { it.name to it.places }) add(buildJsonObject { put("name", n); put("places", JsonArray(ps.map { JsonPrimitive(it.name) })) }) })
            put("profile", buildJsonObject { u?.displayName?.let { put("name", it) }; u?.email?.let { put("email", it) }; u?.inviteCode?.let { put("friendCode", it) }; u?.homeCity?.let { put("homeCity", it) } })
            put("visits", buildJsonArray { for (v in Store.visits.sortedByDescending { it.visitDate }) add(buildJsonObject { val p = v.place
                put("area", p.area); put("city", p.city); put("country", p.country); put("cuisine", p.cuisine); put("date", day(v)); put("had", JsonObject(v.answers.mapValues { JsonPrimitive(it.value) })); put("kind", p.experience.single); put("lat", p.lat); put("lng", p.lng); put("note", v.note); put("place", p.name)
                v.rank?.let { put("rank", it) }; put("verdict", v.rating.exported); put("vibes", JsonArray(v.vibes.map { JsonPrimitive(it) })); put("when", v.moment); put("with", JsonArray(v.with.map { JsonPrimitive(it) })) }) })
        }) }
}
@Composable
fun DownloadSpotsButton() {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf(false) }
    SettingsButton(L("Download my spots"), "arrow.down.doc", trailing = { if (busy) Spinner() }) { if (!busy) { busy = true; scope.launch { shareFiles(c, SpotsExport.files(), "text/csv"); busy = false } } }
}

// MARK: One-file backup (Backup.swift). The same .chili file as the iPhone's: made on either, opened on either.

class ChiliBackup(val exportedAt: Instant, val visits: List<Visit>, val wants: List<Place>, val lists: List<SpotList>, val rankings: Map<String, List<String>>, val settings: Map<String, JsonObject>, val photos: Map<String, String>)
object BackupFile {
    /** Settings worth carrying to a new phone. Not the one-off "seen this" flags, which a new phone should show again. */
    val keys = listOf("appearance", "city", "taste.style", "taste.budget", "taste.looks", "taste.notForMe", "taste.rejected", "taste.rejectedNames", "money.home", "recap.muted", "leaderboard.period", "leaderboard.metric", "showdown-name", "list.tiers")
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** As Swift writes an enum with a value: {"int":{"_0":2}}. */
    private fun box(v: Any?): JsonObject? {
        fun of(kind: String, e: JsonElement) = buildJsonObject { put(kind, buildJsonObject { put("_0", e) }) }
        return when (v) { is String -> of("string", JsonPrimitive(v)); is Boolean -> of("bool", JsonPrimitive(v)); is Int -> of("int", JsonPrimitive(v)); is Long -> of("int", JsonPrimitive(v)); is Float -> of("double", JsonPrimitive(v)); is Set<*> -> of("strings", JsonArray(v.map { JsonPrimitive(it.toString()) })); else -> null }
    }
    /** Photos are streamed in one at a time, so a big library isn't held in memory twice. */
    suspend fun write(photos: Boolean): File? {
        val all = d.all; val visits = Store.visits; val names = if (photos) visits.flatMap { it.photoFiles }.distinct() else emptyList()
        val head = buildJsonObject {
            put("kind", "chili-backup"); put("version", 1); put("exportedAt", Instant.now().truncatedTo(ChronoUnit.SECONDS).toString()); put("appVersion", BuildConfig.VERSION_NAME)
            put("visits", Api.json.encodeToJsonElement(ListSerializer(Visit.serializer()), visits)); put("wantToGo", Api.json.encodeToJsonElement(ListSerializer(Place.serializer()), Store.wantToGo))
            put("lists", Api.json.encodeToJsonElement(ListSerializer(SpotList.serializer()), Store.lists)); put("rankings", JsonObject(Store.rankings.mapValues { (_, v) -> JsonArray(v.map { JsonPrimitive(it) }) }))
            put("settings", buildJsonObject { for (k in keys) box(all[k])?.let { put(k, it) } })
        }
        return withContext(Dispatchers.IO) { runCatching {
            val f = File(File(ChiliApp.instance.cacheDir, "export").apply { mkdirs() }, "Chili backup ${LocalDate.now()}.chili")
            f.bufferedWriter().use { w ->
                val s = Json.encodeToString(JsonObject.serializer(), head)
                if (names.isEmpty()) w.write(s) else {
                    w.write(s.dropLast(1)); w.write(",\"photos\":{"); var first = true
                    for (n in names) { val b = Photos.file(n).takeIf { it.exists() }?.readBytes() ?: continue; if (!first) w.write(","); first = false; w.write(JsonPrimitive(n).toString()); w.write(":\""); w.write(android.util.Base64.encodeToString(b, android.util.Base64.NO_WRAP)); w.write("\"") }
                    w.write("}}")
                }
            }
            f
        }.getOrNull() }
    }
    /** Null when it isn't one. Forgiving, like the store: a visit this build can't read is skipped, not the whole file. */
    suspend fun read(uri: android.net.Uri): ChiliBackup? = withContext(Dispatchers.IO) { runCatching { ChiliApp.instance.contentResolver.openInputStream(uri)?.use { parse(it.readBytes().decodeToString()) } }.getOrNull() }
    fun parse(text: String): ChiliBackup? {
        val o = runCatching { Json.parseToJsonElement(text).jsonObject }.getOrNull() ?: return null
        if ((o["kind"] as? JsonPrimitive)?.contentOrNull != "chili-backup") return null
        val at = runCatching { Instant.parse(o["exportedAt"]!!.jsonPrimitive.content) }.getOrDefault(Instant.now())
        return ChiliBackup(at, lossyList(o["visits"], Visit.serializer()), lossyList(o["wantToGo"], Place.serializer()), lossyList(o["lists"], SpotList.serializer()),
            (o["rankings"] as? JsonObject)?.mapValues { (_, v) -> (v as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull } ?: emptyList() } ?: emptyMap(),
            (o["settings"] as? JsonObject)?.mapNotNull { (k, v) -> (v as? JsonObject)?.let { k to it } }?.toMap() ?: emptyMap(),
            (o["photos"] as? JsonObject)?.mapNotNull { (k, v) -> (v as? JsonPrimitive)?.contentOrNull?.let { k to it } }?.toMap() ?: emptyMap())
    }
    class Back(val visits: Int, val lists: Int, val wants: Int, val photos: Int)
    /** Photos first, each saved under a new name, then visits pointed at them, lists, the hit list and rankings; settings only where this phone has none. */
    suspend fun restore(b: ChiliBackup): Back {
        val have = Store.visits.map { it.id }.toSet(); val wanted = b.visits.filter { it.id !in have }.flatMap { it.photoFiles }.toSet(); val names = HashMap<String, String>()
        // Only the photos of visits that are new here: the rest are on this phone already.
        withContext(Dispatchers.IO) { for ((n, s) in b.photos) if (n in wanted) runCatching { val new = java.util.UUID.randomUUID().toString() + ".jpg"; Photos.file(new).writeBytes(android.util.Base64.decode(s, android.util.Base64.DEFAULT)); names[n] = new } }
        val visits = b.visits.map { v ->
            // Shared visits and tagged friends belong to the account the backup came from; the names stay.
            v.copy(photoFiles = v.photoFiles.mapNotNull { names[it] ?: it.takeIf { n -> Photos.has(n) } }, videoFiles = emptyList(), outingId = null, withIds = emptyList(), bill = null, clearBill = null, newBill = null, takenOff = null, namesOff = null)
        }
        val r = Store.restore(visits, b.wants, b.lists, b.rankings); val e = d.edit(); val all = d.all
        for ((k, o) in b.settings) if (k in keys && all[k] == null) { val (kind, v) = o.entries.firstOrNull()?.let { it.key to (it.value as? JsonObject)?.get("_0") } ?: continue
            when (kind) { "string" -> (v as? JsonPrimitive)?.contentOrNull?.let { e.putString(k, it) }; "int" -> (v as? JsonPrimitive)?.intOrNull?.let { e.putInt(k, it) }; "bool" -> (v as? JsonPrimitive)?.booleanOrNull?.let { e.putBoolean(k, it) }; "double" -> (v as? JsonPrimitive)?.floatOrNull?.let { e.putFloat(k, it) }; "strings" -> (v as? JsonArray)?.let { a -> e.putStringSet(k, a.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet()) } } }
        e.apply()
        return Back(r.visits, r.lists, r.wants, names.size)
    }
}

/** Back up to a file (with or without photos), and restore one. */
@Composable
fun BackupRows() {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); var busy by remember { mutableStateOf<Boolean?>(null) }; var restoring by remember { mutableStateOf<android.net.Uri?>(null) }
    val photos = Store.visits.sumOf { it.photoFiles.size }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { restoring = it }
    fun export(with: Boolean) { Haptics.play(c, Feel.Selection); busy = with; scope.launch { val f = BackupFile.write(with); busy = null; if (f == null) Store.fail(L("Couldn't write the backup. Try again.")) else shareFiles(c, listOf(f)) } }
    SettingsSection(L("One-file backup"), L("A .chili file you keep wherever you like. Open it in Chili on any phone and it brings back what's missing; nothing already here is doubled."), rows = listOfNotNull(
        { SettingsButton(L("Back up to a file"), "doc.badge.arrow.up", L("Visits, lists, hit list and settings"), busy == null, trailing = { if (busy == false) Spinner() }) { export(false) } },
        if (photos > 0) ({ SettingsButton(L("Back up with photos"), "photo.on.rectangle", L("Adds your %lld photos. A bigger file.", photos), busy == null, trailing = { if (busy == true) Spinner() }) { export(true) } }) else null,
        { SettingsButton(L("Restore from a backup"), "arrow.down.doc", L("Pick a .chili file"), busy == null) { Haptics.play(c, Feel.Selection); pick.launch(arrayOf("*/*")) } },
    ))
    SheetFor(restoring, { restoring = null }) { BackupRestoreView(it) }
}

/** Opened from Settings, or by opening a .chili file in Chili: what's in it, what's new here, one button. */
@Composable
fun ColumnScope.BackupRestoreView(uri: android.net.Uri) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val close = LocalDismiss.current
    var backup by remember { mutableStateOf<ChiliBackup?>(null) }; var failed by remember { mutableStateOf(false) }; var result by remember { mutableStateOf<BackupFile.Back?>(null) }; var working by remember { mutableStateOf(false) }
    LaunchedEffect(uri) { backup = BackupFile.read(uri); failed = backup == null }
    SheetBar(L("Restore a backup"), close = { close?.invoke() })
    val b = backup; val r = result
    @Composable fun line(icon: String, title: String, note: String?) = Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.width(28.dp), Alignment.Center) { Icon(sf(icon), null, Modifier.size(22.dp), tint = Ember.link) }
        Text(title, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); if (note != null) Text(note, style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
    }
    if (r != null) Column(Modifier.weight(1f).fillMaxWidth().padding(Theme.margin.dp), Arrangement.spacedBy(12.dp)) {
        Text(if (r.visits + r.lists + r.wants == 0) L("Nothing missing.") else L("Your backup is restored"), style = TypoStep.Title.style, color = Ember.ink)
        for ((n, words, icon) in listOf(Triple(r.visits, L("%lld visits back on your map", r.visits), "fork.knife"), Triple(r.wants, L("%lld on your hit list", r.wants), "bookmark.fill"), Triple(r.lists, L("%lld lists added", r.lists), "list.bullet"), Triple(r.photos, L("%lld photos", r.photos), "photo.on.rectangle")))
            if (n > 0) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf(icon), null, Modifier.size(20.dp), tint = Ember.ink); Text(words, style = Typo.body, color = Ember.ink) }
    } else if (b != null) {
        val have = Store.visits.map { it.id }.toSet(); val n = (b.visits.map { it.id }.toSet() - have).size
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(Theme.margin.dp), Arrangement.spacedBy(16.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(if (n == 0) L("You're all caught up.") else L("%lld visits to bring back.", n), style = TypoStep.Title.style, color = Ember.ink)
                Text(L("Backed up %@. Anything already on this phone stays as it is.", java.time.format.DateTimeFormatter.ofLocalizedDate(java.time.format.FormatStyle.LONG).format(b.exportedAt.atZone(ZoneId.systemDefault()))), style = Typo.body, color = Ember.ink2)
            }
            Column(Modifier.plate(corner(Theme.radius)).clip(corner(Theme.radius))) {
                line("fork.knife", L("%lld visits", b.visits.size), if (n == b.visits.size) L("All new here") else L("%lld new here", n)); Hairline()
                line("bookmark.fill", L("%lld on your hit list", b.wants.size), null); Hairline(); line("list.bullet", L("%lld lists", b.lists.size), null)
                if (b.photos.isNotEmpty()) { Hairline(); line("photo.on.rectangle", L("%lld photos", b.photos.size), null) }
            }
        }
        Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
            EmberButton(if (n == 0) L("Bring in lists and settings") else L("Bring back %lld visits", n), icon = "arrow.down.doc", enabled = !working) { working = true; scope.launch { result = BackupFile.restore(b); Haptics.play(c, Feel.Success) } }
        }
    } else if (failed) Column(Modifier.weight(1f).fillMaxWidth().padding(Theme.margin.dp), Arrangement.spacedBy(12.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
        Text(L("That isn't a Chili backup."), style = TypoStep.Section.style, color = Ember.ink)
        Text(L("Pick a .chili file made from Settings, Your data, Back up to a file."), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
    } else Box(Modifier.weight(1f).fillMaxWidth(), Alignment.Center) { Spinner() }
}
