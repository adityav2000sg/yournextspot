package com.adityavaidya.chili.app.past

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import androidx.exifinterface.media.ExifInterface
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.FreeRules
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.MapRegion
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.*
import kotlinx.coroutines.tasks.await
import kotlinx.serialization.Serializable
import java.io.ByteArrayInputStream
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/*
 * Photos you pick, turned into questions about where they were taken (PastFinds.swift).
 *
 * You pick the photos: Chili never looks through the library. Each one is read on the phone (when, where, the words in it), and PastRules
 * decides what to offer. Every find is a question. Nothing is logged, sent or backed up until you've said where it was and how it was.
 * Finds wait here, on this phone only, until they're answered.
 */

@Serializable
data class PastFind(val sitting: Sitting, /** Best first. Empty when it could be too many places: you find it yourself. */ val options: List<Option> = emptyList()) {
    @Serializable data class Option(val place: Place, val clues: Set<PastRules.Clue> = emptySet())
    val id: String get() = sitting.id
    val date: Instant get() = sitting.date
    /** The photos, by file name in PastFinds' folder. */
    val files: List<String> get() = sitting.photos.map { it.id }
}

/** The spots brought in and still to rate (RateQueue), once the lists part is there. Until then "Rate it later" isn't offered. */
interface PastQueue {
    data class Stamp(val day: LocalDate, val hour: Int)
    val places: List<Place>
    fun stamps(placeID: String): List<Stamp>
    fun add(p: Place, days: List<Stamp>)
    fun answered(p: Place, day: LocalDate)
}

object PastFinds {
    var queue: PastQueue? = null

    /** Waiting for an answer: ones with a name to offer first, then the newest. */
    var finds by mutableStateOf(listOf<PastFind>()); private set
    /** Photos being read now, and how many of them are done. */
    var reading by mutableStateOf<Pair<Int, Int>?>(null); private set
    /** Sittings read and still to be looked up on the map. */
    var waiting by mutableStateOf(listOf<Sitting>()); private set
    var looking by mutableStateOf(false); private set
    /** Apple Maps didn't answer. The rest is looked up the next time. */
    var stalled by mutableStateOf(false); private set
    /** What was left out of the last photos picked, so it's never a silence: no location or time; nowhere to eat nearby, or where you are most days; on your map that day already; couldn't be opened. */
    data class Left(val blind: Int = 0, val other: Int = 0, val logged: Int = 0, val unread: Int = 0)
    var left by mutableStateOf(Left()); private set

    private var task: Job? = null
    @Serializable private class Saved(val finds: List<PastFind> = emptyList(), val waiting: List<Sitting> = emptyList())
    // Not in the phone's backup: copies of photos you already have.
    private val folder: File get() = File(ChiliApp.instance.noBackupFilesDir, "PastFinds").apply { mkdirs() }
    private val index: File get() = File(folder, "finds.json")
    fun file(id: String): File = File(folder, "$id.jpg")

    init {
        runCatching { Api.json.decodeFromString<Saved>(index.readText()) }.getOrNull()?.let { s ->
            finds = s.finds; waiting = s.waiting
            // Closed halfway through reading, or just after an answer: copies nothing points to any more.
            val used = have().map { "$it.jpg" }.toSet(); folder.listFiles()?.forEach { if (it.name.endsWith(".jpg") && it.name !in used) it.delete() }
        }
    }
    private fun have(): Set<String> = (finds.flatMap { it.files } + waiting.flatMap { s -> s.photos.map { it.id } }).toSet()

    /** Which finds everyone gets. The one place this is decided. */
    fun isFree(d: Instant): Boolean = FreeRules.pastIsFree(d)

    private fun save() { runCatching { val t = File(folder, "finds.tmp"); t.writeText(Api.json.encodeToString(Saved.serializer(), Saved(finds, waiting))); t.renameTo(index) } }
    private fun forget(ids: List<String>) = ids.forEach { file(it).delete() }

    /** Sign-out: these were the last person's photos. */
    fun wipe() {
        task?.cancel(); task = null; finds = emptyList(); waiting = emptyList(); last = null; undone?.cancel(); undone = null
        reading = null; looking = false; stalled = false; left = Left(); folder.deleteRecursively()
    }

    // Reading what you picked

    fun add(c: Context, items: List<Uri>) {
        if (items.isEmpty() || reading != null) return
        left = Left(); stalled = false; reading = 0 to items.size
        val before = task; before?.cancel()
        task = Store.scope.launch { before?.join(); read(c.applicationContext, items); look() }
    }
    /** Carries on with what was still to be looked up when the app closed. */
    fun resume() {
        if (reading != null || looking || waiting.isEmpty()) return
        stalled = false; val before = task; task = Store.scope.launch { before?.join(); look() }
    }

    private suspend fun read(c: Context, items: List<Uri>) {
        val got = ArrayList<PastPhoto>(); var gone = Left(); val have = have()
        try {
            // One at a time: thirty full photos at once is more memory than a phone gives an app.
            items.forEachIndexed { n, u ->
                reading = n to items.size
                when (val one = withContext(Dispatchers.IO) { PhotoReader.read(c, u, ::file) }) {
                    is PhotoReader.Result.Photo -> if (one.p.id !in have && got.none { it.id == one.p.id }) got += one.p
                    PhotoReader.Result.Blind -> gone = gone.copy(blind = gone.blind + 1)
                    PhotoReader.Result.Unreadable -> gone = gone.copy(unread = gone.unread + 1)
                }
            }
        } catch (e: CancellationException) { forget(got.map { it.id }); throw e }
        val all = PastRules.sittings(got)
        // In a group where no photo knows where it was.
        gone = gone.copy(blind = gone.blind + got.size - all.sumOf { it.photos.size })
        val meals = PastRules.worthAsking(all); gone = gone.copy(other = all.sumOf { it.photos.size } - meals.sumOf { it.photos.size })
        val (known, new) = meals.partition(::onMap); gone = gone.copy(logged = known.sumOf { it.photos.size })
        val kept = new.flatMap { s -> s.photos.map { it.id } }.toSet(); forget(got.map { it.id }.filter { it !in kept })
        waiting = waiting + new.sortedByDescending { it.date }; left = gone; reading = null; save()
    }

    private fun local(d: Instant): LocalDateTime = d.atZone(ZoneId.systemDefault()).toLocalDateTime()
    private fun day(d: Instant): LocalDate = local(d).toLocalDate()
    /** There's a visit within a short walk, that day and at that time of day already. */
    private fun onMap(s: Sitting): Boolean = Store.visits.any { v -> day(v.visitDate) == day(s.date) && (v.moment.isEmpty() || v.moment == v.place.experience.moment(s.date)) && metres(v.place.lat, v.place.lng, s.lat, s.lng) <= PastRules.walk }

    // Looking it up

    private sealed interface Answer { class Find(val f: PastFind) : Answer; object Nothing : Answer; object Later : Answer }

    private suspend fun look() {
        if (waiting.isEmpty()) return
        looking = true
        try { PastMap.use {
            var strikes = 0; var asked = 0
            while (true) {
                val s = waiting.firstOrNull() ?: break; val start = System.nanoTime(); val answer = lookUp(s)
                // Signed out, or more photos picked, while Apple was answering.
                currentCoroutineContext().ensureActive(); if (waiting.none { it.id == s.id }) return@use
                when (answer) {
                    Answer.Later -> { strikes += 1; if (strikes >= 3) { stalled = true; return@use }; delay(15_000); continue }
                    Answer.Nothing -> { waiting = waiting.filter { it.id != s.id }; left = left.copy(other = left.other + s.photos.size); forget(s.photos.map { it.id }) }
                    is Answer.Find -> {
                        waiting = waiting.filter { it.id != s.id }
                        // The one on screen stays where it is while the rest come in behind it.
                        finds = finds.take(1) + (finds.drop(1) + answer.f).sortedWith(compareBy<PastFind> { it.options.isEmpty() }.thenByDescending { it.date })
                    }
                }
                strikes = 0; asked += 1; save()
                // Apple Maps allows about 50 searches a minute, and each of these is up to nine: the first few go straight through.
                if (asked >= 4 && waiting.isNotEmpty()) delay(max(0L, 10_000 - (System.nanoTime() - start) / 1_000_000))
            }
        } } finally { looking = false }
    }

    private fun near(p: Place, s: Sitting) = metres(p.lat, p.lng, s.lat, s.lng) <= if (s.vague) PastRules.vagueReach else 300.0
    private fun reads(s: Sitting, p: Place) = NameMatch.reads(s.lines, p.name, listOf(p.city, p.area))
    private fun same(a: Place, b: Place) = a.id == b.id || NameMatch.same(a.name, b.name, listOf(b.city, b.area)) && metres(a.lat, a.lng, b.lat, b.lng) <= 150

    private suspend fun lookUp(s: Sitting): Answer {
        val places = ArrayList<Place>(); fun add(p: Place) { if (places.none { it.id == p.id }) places += p }
        if (!PastMap.ready()) return Answer.Later
        // Half an answer looks like fewer places than there are, and fewer places looks like being sure.
        if (!s.vague) places += everything(s.lat, s.lng, PastRules.around) ?: return Answer.Later
        // The calendar and Google history know the name: add the place even when the map left it out.
        val booked = CalendarWatch.unlogged.filter { abs(it.at.epochSecond - s.date.epochSecond) <= 4 * 3600 }.map { it.place }.filter { near(it, s) }
        val hour = local(s.date).hour; val on = day(s.date)
        val past = queue?.let { q -> q.places.filter { p -> q.stamps(p.id).any { it.day == on && abs(it.hour - hour) <= 3 } } }.orEmpty().filter { near(it, s) }
        (booked + past).forEach(::add)
        // A name read in the photo that none of those has: search for it, close by.
        if (places.none { reads(s, it) }) for (n in SpotFinder.names(s.lines.filter { l -> l.none { it.isDigit() } }.take(6).joinToString("\n")).take(3)) {
            val r = if (s.vague) PastRules.vagueReach else 300.0
            val items = PastMap.control.search(n, region(s.lat, s.lng, r), region(s.lat, s.lng, r).dLat) ?: return Answer.Later
            items.map { Place.of(it) }.filter { metres(it.lat, it.lng, s.lat, s.lng) <= r && reads(s, it) }.forEach(::add)
        }
        // Nothing to eat or drink there, and no name: dinner at home.
        if (places.isEmpty() && !s.vague) return Answer.Nothing
        val all = places.map { p -> PastRules.Candidate(p.id, metres(p.lat, p.lng, s.lat, s.lng), buildSet { if (reads(s, p)) add(PastRules.Clue.read); if (booked.any { same(it, p) }) add(PastRules.Clue.booked); if (past.any { same(it, p) }) add(PastRules.Clue.history) }) }
        return Answer.Find(PastFind(s, PastRules.offer(all, s.vague).mapNotNull { c -> places.firstOrNull { it.id == c.id }?.let { PastFind.Option(it, c.clues) } }))
    }
    private fun region(lat: Double, lng: Double, m: Double): MapRegion { val d = m * 2 / 111_320; return MapRegion(lat, lng, d, d / max(0.05, kotlin.math.cos(Math.toRadians(lat)))) }

    /** Everything to eat or drink this close. Null when Apple left any of it unanswered. */
    suspend fun everything(lat: Double, lng: Double, radius: Double): List<Place>? = coroutineScope {
        val r = region(lat, lng, radius)
        val got = listOf("restaurant", "cafe", "bar", "bakery", "food").map { async { PastMap.control.search(it, r, r.dLat) } }.awaitAll()
        if (got.any { it == null }) null else PlaceSearch.merged(got.filterNotNull().flatten().map { Place.of(it) }.filter { metres(it.lat, it.lng, lat, lng) <= radius }).sortedBy { metres(it.lat, it.lng, lat, lng) }
    }

    // Your answer

    /** Not a meal out, or not one to keep. */
    fun drop(f: PastFind) {
        finds = finds.filter { it.id != f.id }
        // The newest answer can be taken back for a few seconds, so its photos go when the next one does.
        last?.let { l -> val used = have(); forget(l.files.filter { it !in used }) }
        last = f; undone?.cancel(); undone = null; save()
    }
    private var last: PastFind? = null
    private var undone: Job? = null

    /** Undo took the visit away: the question comes back. */
    private fun watch(id: String, f: PastFind, p: Place, days: List<PastQueue.Stamp>) {
        undone = Store.scope.launch {
            withTimeoutOrNull(8_000) { while (Store.visits.any { it.id == id }) delay(100) } ?: return@launch
            if (last?.id != f.id) return@launch
            last = null; finds = listOf(f) + finds; if (days.isNotEmpty()) queue?.add(p, days); save()
        }
    }

    /** How it was: one visit, on the day the photos were taken. */
    fun log(f: PastFind, p: Place, r: Rating, photos: Boolean) {
        val moment = p.experience.moment(f.date); val on = day(f.date)
        // Two lots of photos from one long dinner, or a night you'd logged: still one visit, with what you said last.
        var v = Store.visits.firstOrNull { it.place.id == p.id && day(it.visitDate) == on && (it.moment.isEmpty() || it.moment == moment) } ?: Visit(UUID.randomUUID().toString(), p, f.date, moment, r)
        val kept = if (!photos) emptyList() else f.files.take(max(0, 10 - v.photoFiles.size)).mapNotNull { id -> runCatching { val n = UUID.randomUUID().toString().uppercase() + ".jpg"; file(id).copyTo(Photos.file(n)); n }.getOrNull() }
        v = v.copy(rating = r, photoFiles = v.photoFiles + kept)
        val days = queue?.stamps(p.id).orEmpty().filter { it.day == on }
        Store.undoable(L("%@ logged: %@", p.name, r.word)) { Store.log(v, null) }
        // The same day from Google history or Swarm: said once is enough.
        queue?.answered(p, on); CalendarWatch.sweep(); drop(f); watch(v.id, f, p, days)
    }
    /** You know where, not yet how: it waits with the other spots to rate, on its own day. */
    fun later(f: PastFind, p: Place) { queue?.add(p, listOf(PastQueue.Stamp(day(f.date), local(f.date).hour))); drop(f) }

    /** Pictures: three made-up nights, one with its name in the photo, one with three places around, one with too many. */
    fun seedDemo(c: Context) {
        val p = (Store.wantToGo + Store.visits.map { it.place }).distinctBy { it.id }; if (p.size < 5) return; wipe()
        fun night(n: Int, hour: Int, art: Int, at: Place, o: List<PastFind.Option>): PastFind {
            c.resources.openRawResource(art).use { i -> file("demo-$n").outputStream().use { i.copyTo(it) } }
            return PastFind(Sitting(listOf(PastPhoto("demo-$n", LocalDate.now().minusDays(n.toLong()).atTime(hour, 14).atZone(ZoneId.systemDefault()).toInstant(), at.lat, at.lng, 10.0)), at.lat, at.lng, false), o)
        }
        val d = com.adityavaidya.chili.R.drawable.news_ramen to com.adityavaidya.chili.R.drawable.news_pizza
        finds = listOf(night(40, 20, d.first, p[0], listOf(PastFind.Option(p[0], setOf(PastRules.Clue.read, PastRules.Clue.booked)))), night(75, 13, d.second, p[1], p.subList(1, 4).map { PastFind.Option(it) }), night(120, 21, com.adityavaidya.chili.R.drawable.news_plates, p[4], emptyList()))
    }
}

/** One photo: when, where and the words in it. All on the phone. */
object PhotoReader {
    sealed interface Result { class Photo(val p: PastPhoto) : Result; object Blind : Result; object Unreadable : Result }

    suspend fun read(c: Context, u: Uri, into: (String) -> File): Result {
        val data = runCatching { c.contentResolver.openInputStream(u)?.use { it.readBytes() } }.getOrNull() ?: return Result.Unreadable
        val x = runCatching { ExifInterface(ByteArrayInputStream(data)) }.getOrNull() ?: return Result.Unreadable
        val date = taken(x.getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) ?: x.getAttribute(ExifInterface.TAG_DATETIME)) ?: return Result.Blind
        val small = runCatching { small(data, x) }.getOrNull() ?: return Result.Unreadable
        // The same photo picked again is the same photo.
        val id = "${date.epochSecond}-${data.size}"; val at = x.latLong?.takeIf { it[0] != 0.0 || it[1] != 0.0 }
        val off = x.getAttribute(ExifInterface.TAG_GPS_H_POSITIONING_ERROR)?.let(::fraction)
        val p = PastPhoto(id, date, at?.get(0), at?.get(1), if (at != null) off else null, look(small))
        return if (runCatching { into(id).outputStream().use { small.compress(Bitmap.CompressFormat.JPEG, 82, it) } }.getOrNull() == true) Result.Photo(p) else Result.Unreadable
    }
    /** The clock on the wall where it was taken: dinner at eight in Tokyo is dinner at eight, wherever the phone is now. A camera whose clock was never set says 1980, or a day that hasn't come. */
    fun taken(s: String?, zone: ZoneId = ZoneId.systemDefault(), now: Instant = Instant.now()): Instant? {
        val d = runCatching { LocalDateTime.parse(s!!.trim().take(19), DateTimeFormatter.ofPattern("yyyy:MM:dd HH:mm:ss", Locale.ROOT)).atZone(zone).toInstant() }.getOrNull() ?: return null
        return if (d.epochSecond <= 1_000_000_000 || d >= now.plusSeconds(86_400)) null else minOf(d, now)
    }
    /** "473/100" as the photo writes it. */
    fun fraction(s: String): Double? { val b = s.split("/"); val n = b[0].trim().toDoubleOrNull() ?: return null; val d = b.getOrNull(1)?.trim()?.toDoubleOrNull() ?: 1.0; return if (d == 0.0) null else n / d }

    private fun small(data: ByteArray, x: ExifInterface): Bitmap? {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }; BitmapFactory.decodeByteArray(data, 0, data.size, o); if (o.outWidth <= 0) return null
        var by = 1; while (max(o.outWidth, o.outHeight) / (by * 2) >= 1600) by *= 2
        val b = BitmapFactory.decodeByteArray(data, 0, data.size, BitmapFactory.Options().apply { inSampleSize = by }) ?: return null
        val f = min(1f, 1600f / max(b.width, b.height)); val m = Matrix().apply { postScale(f, f)
            when (x.getAttributeInt(ExifInterface.TAG_ORIENTATION, 1)) { 2 -> postScale(-1f, 1f); 3 -> postRotate(180f); 4 -> postScale(1f, -1f); 5 -> { postRotate(90f); postScale(-1f, 1f) }; 6 -> postRotate(90f); 7 -> { postRotate(-90f); postScale(-1f, 1f) }; 8 -> postRotate(-90f) } }
        return Bitmap.createBitmap(b, 0, 0, b.width, b.height, m, true)
    }
    /** The lines in it, biggest text first. A reader that says nothing about how sure it is says 0 to every line. */
    private suspend fun look(b: Bitmap): List<String> {
        val r = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        return try { r.process(InputImage.fromBitmap(b, 0)).await().textBlocks.flatMap { it.lines }.filter { it.confidence == 0f || it.confidence >= 0.4f }.sortedByDescending { it.boundingBox?.height() ?: 0 }.map { it.text }.take(60) }
        catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() } finally { r.close() }
    }
}
