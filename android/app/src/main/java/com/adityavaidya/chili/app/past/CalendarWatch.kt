package com.adityavaidya.chili.app.past

import android.annotation.SuppressLint
import android.content.ContentUris
import android.provider.CalendarContract
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.FreeRules
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import java.time.*
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.max

/*
 * Bookings from your calendar, picked up on their own (CalendarWatch.swift).
 *
 * Whenever the app opens, Chili reads back as far as you chose (1 year unless you change it) and a month ahead, in every calendar on
 * this phone. All on the phone, nothing uploaded. An event counts only when its title ("Dinner at X", "Reservation: X", "X reservation")
 * or its Location names a restaurant, café or bar on Apple Maps, by name:
 * - past ones you haven't logged wait on Home and in Your past,
 * - upcoming ones stay on this phone: your Hit list is saved to your account, and a friend who wants to go to the same place is told.
 * Each event is looked at once. Ones you hide stay in "Hidden" and can be brought back. Apple Maps allows about 50 searches a minute, so
 * the scan paces itself, remembers each search, and carries on behind the app. A throttled search is tried later, never counted as "no".
 */

/** Apple's search for what runs behind the app: one hidden map, there only while something needs it. */
object PastMap {
    val control = AppleMapControl()
    internal var wanted by mutableIntStateOf(0)
    /** Up and answering, or not after twenty seconds. */
    suspend fun ready(): Boolean = withTimeoutOrNull(20_000) { while (!control.ready) delay(150); true } ?: false
    suspend fun <T> use(block: suspend () -> T): T { wanted += 1; try { return block() } finally { wanted -= 1 } }
}

/** Over the tabs: holds that map, and looks at the calendar each time Chili opens. */
@Composable
fun PastHost() {
    if (PastMap.wanted > 0 && !AppConfig.demo && MapKitToken.on != false) Box(Modifier.size(1.dp).alpha(0f)) { AppleMap(emptyList(), true, Modifier.fillMaxSize(), PastMap.control, still = true) }
    val owner = androidx.compose.ui.platform.LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_START) { com.adityavaidya.chili.app.tables.Tables.turnOver(); CalendarWatch.scan() } }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    WalkBackCover()
    PastVisitsHost()
    ImportHost()
}

object CalendarWatch {
    /** [id]: the calendar event. [title]: the event's own name, so you can see why it was picked. [sync]: the same booking on any phone: a hash of the calendar's own id for the event and its start. [zone]: the time zone it was written in. [calendar]: the one it's in, by the name you gave it, and its account: "Work (Google)". */
    @Serializable
    data class Booking(val id: String, val place: Place, @Serializable(with = InstantSerializer::class) val date: Instant, val title: String? = null, val sync: String? = null, val zone: String? = null, val calendar: String? = null) {
        /** Where Chili found it, in words. One that's simply called Calendar says nothing twice. */
        val source: String get() = if (id.startsWith("table-")) L("You booked it in Chili") else calendar?.takeIf { !it.equals("Calendar", true) }?.let { L("From your calendar “%@”", it) } ?: L("From your calendar")
        /** The day and time it was there, on this phone's clock. What's shown and logged; [date] is the instant. */
        val at: Instant get() = EventWords.asWritten(date, zone)
        val day: LocalDate get() = at.atZone(ZoneId.systemDefault()).toLocalDate()
        /** "Lunch with Sam" was lunch, whatever the clock says. Cafés and bars go by the time of day, and a café's breakfast can be at any hour of the morning. */
        val moment: String get() = EventWords.meal(title, place.name)?.let { i -> if (place.experience == Experience.Restaurant || i > 1) place.experience.moments.getOrNull(i) else null } ?: place.experience.moment(at)
    }

    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val seenKey = "calendar-seen"; private const val pendingKey = "calendar-unlogged"; private const val hiddenKey = "calendar-hidden"
    private const val loggedKey = "calendar-logged"; private const val cacheKey = "calendar-search-cache"; private const val accountKey = "calendar-account-hidden"; private const val queuedKey = "calendar-hides-queued"
    private inline fun <reified T> read(key: String): T? = d.getString(key, null)?.let { runCatching { Api.json.decodeFromString<T>(it) }.getOrNull() }
    private inline fun <reified T> write(key: String, v: T) { d.edit().putString(key, Api.json.encodeToString(v)).apply() }

    /** Past bookings you haven't logged yet. */
    var unlogged by mutableStateOf(read<List<Booking>>(pendingKey) ?: emptyList()); private set
    /** Ones you said weren't visits. Kept so they can be restored. */
    var hidden by mutableStateOf(read<List<Booking>>(hiddenKey) ?: emptyList()); private set
    /** Ones you've logged. If the visit is deleted later, the booking goes back to "to log". */
    var logged by mutableStateOf(read<List<Booking>>(loggedKey) ?: emptyList()); private set

    /** The booking whose place page you opened to check it. Logging that place from there takes the booking's date, not today's, so the booking clears. */
    var checking: Booking? = null; set(v) { field = v; checkedAt = if (v == null) null else Instant.now() }
    private var checkedAt: Instant? = null
    /** The booking being checked for this place, if it was picked in the last quarter of an hour. */
    fun checkingDate(p: Place): Instant? { val b = checking ?: return null; val t = checkedAt ?: return null; return if (b.place.id == p.id && Instant.now().epochSecond - t.epochSecond < 15 * 60) b.at else null }
    /** The meal a visit from the calendar was, when it's this booking being logged. Null: go by the time of day. */
    fun moment(p: Place, on: Instant): String? = (unlogged + logged + hidden).firstOrNull { it.place.id == p.id && abs(it.at.epochSecond - on.epochSecond) < 60 }?.moment

    /** Calendar never asked yet: Home explains what we'd do with it before the phone asks. */
    var canAsk by mutableStateOf(false); private set
    var scanning by mutableStateOf(false); private set
    /** Progress through the chosen range: events checked of all the candidate events in it. */
    var checked by mutableIntStateOf(0); private set
    var total by mutableIntStateOf(0); private set
    /** Every entry in the range that has been, and how many of those have been read back through. */
    var entries by mutableIntStateOf(0); private set
    var entriesRead by mutableIntStateOf(0); private set
    /** The day it has read back to. Null when it isn't reading. */
    var reading by mutableStateOf<Instant?>(null); private set
    /** The newest find of this run, to show as it comes. */
    var found by mutableStateOf<Booking?>(null); private set
    /** Apple Maps searches still to do (each distinct place text once). */
    var searchesLeft by mutableIntStateOf(0); private set
    /** Minutes left at about 45 searches a minute. */
    val minutesLeft: Int get() = if (searchesLeft == 0) 0 else max(1, ceil(searchesLeft / 45.0).toInt())
    private var pastDays = emptyList<Instant>()
    private fun read(to: Instant?) {
        reading = to; if (to == null) { entriesRead = entries; return }
        // Newest first: how many are at or after this one.
        var lo = 0; var hi = pastDays.size
        while (lo < hi) { val mid = (lo + hi) / 2; if (pastDays[mid] >= to) lo = mid + 1 else hi = mid }
        entriesRead = max(entriesRead, lo)
    }

    /** How far back to look. Widening it scans the newly added stretch. */
    private var months by mutableIntStateOf(d.getInt("calendar-months-back", 12))
    var monthsBack: Int get() = months; set(v) { months = v; d.edit().putInt("calendar-months-back", v).apply(); start() }
    val ranges: List<Pair<Int, String>> get() = listOf(3 to L("3 months"), 6 to L("6 months"), 12 to L("1 year"), 24 to L("2 years"), 36 to L("3 years"), 60 to L("5 years"))
    /** What it reads, as a whole sentence for the range picked. */
    val rangeLine: String get() { val m = if (ranges.any { it.first == monthsBack }) FreeRules.monthsBack(monthsBack) else 12
        return if (m < 12) L("Chili reads the last %lld months of every calendar on this phone, from any account you've added to it.", m) else L("Chili reads the last %lld years of every calendar on this phone, from any account you've added to it.", m / 12) }

    /** What the alerts add (NudgeBook, TableTonight): a note when it has found something, and before a table that's coming up. */
    var tell: suspend (List<Booking>) -> Unit = {}
    var comingUp: (place: Place, booking: String, start: Instant, end: Instant, quiet: Boolean) -> Unit = { _, _, _, _, _ -> }

    // Search text → the place it named (null: searched, not a food or drink place).
    private val cache: HashMap<String, Place?> by lazy { HashMap(read<Map<String, Place?>>(cacheKey) ?: emptyMap()) }
    // What your account remembers you hid (keys only), and hides or restores not sent yet.
    private var accountHidden = read<Set<String>>(accountKey) ?: emptySet()
    private var queued = read<Map<String, Boolean>>(queuedKey) ?: emptyMap()
    private var task: Job? = null
    private var run = 0

    /** Starts (or restarts, after the range changes) the scan. It belongs to the app, not to a screen. */
    fun start() { task?.cancel(); task = Store.scope.launch { run() } }
    fun scan() { if (task?.isActive != true || !scanning) start() }
    /** After the explainer: now let the phone ask, then look. */
    suspend fun connect() { canAsk = false; if (!com.adityavaidya.chili.app.pro.FreeRules.calendar) return; if (CalendarReader.ask()) start() }

    // MARK: Which calendar

    /** "Work (Google)". One name when the account adds nothing: a calendar called after its own address, or one kept on the phone. */
    internal fun named(title: String?, account: String?, type: String?): String? {
        val t = title?.trim().orEmpty(); val a = account?.trim().orEmpty()
        return when { t.isEmpty() -> a.ifEmpty { null }; a.isEmpty() || a.equals(t, true) || type == CalendarContract.ACCOUNT_TYPE_LOCAL -> t; else -> "$t ($a)" }
    }
    /** Every calendar these came from, in one line. Null when none of them says. */
    fun sources(all: List<Booking>): String? {
        val names = all.mapNotNull { it.calendar }.distinct().sortedWith(String.CASE_INSENSITIVE_ORDER)
        return when { names.isEmpty() -> null; names.size == 1 -> if (names[0].equals("Calendar", true)) L("From your calendar") else L("From your calendar “%@”", names[0]); names.size > 3 -> L("From %lld of your calendars", names.size)
            else -> L("From your calendars %@", android.icu.text.ListFormatter.getInstance(Days.locale).format(names.map { "“$it”" })) }
    }

    // MARK: Which events

    /** An event as the calendar has it, copied out. */
    private class Event(val key: Long, val title: String?, val location: String, val notes: String?, val start: Instant, val end: Instant, val zone: String?, val uid: String?, val repeats: Boolean, val guests: List<String>, val calendar: String?)
    private class Query(val text: String, val name: String)
    /** [id]: the event, or for a repeating one this occurrence of it. */
    private class Candidate(val event: Event, val id: String, val queries: List<Query>) {
        /** The same on every phone: this phone's own id isn't. */
        val sync: String? get() = event.uid?.takeIf { it.isNotEmpty() }?.let { u ->
            java.security.MessageDigest.getInstance("SHA-256").digest("$u@${event.start.epochSecond}".toByteArray()).joinToString("") { "%02x".format(it) } }
    }

    private val base = arrayOf(CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.TITLE, CalendarContract.Instances.EVENT_LOCATION, CalendarContract.Instances.DESCRIPTION, CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
        CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.STATUS, CalendarContract.Instances.SELF_ATTENDEE_STATUS, CalendarContract.Instances.OWNER_ACCOUNT, CalendarContract.Instances.EVENT_TIMEZONE, CalendarContract.Instances.RRULE, CalendarContract.Instances.CALENDAR_ID)
    /** Off the main thread: years of events can take a moment, and the app shouldn't stutter. */
    @SuppressLint("MissingPermission")
    private suspend fun fetch(back: Int): Pair<List<Event>, Set<Instant>> = withContext(Dispatchers.IO) {
        val c = ChiliApp.instance.contentResolver; val zone = ZoneId.systemDefault(); val now = LocalDate.now()
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also { ContentUris.appendId(it, now.minusMonths(back.toLong()).atStartOfDay(zone).toInstant().toEpochMilli()); ContentUris.appendId(it, now.plusMonths(1).atStartOfDay(zone).toInstant().toEpochMilli()) }.build()
        // Who's invited, by event: "Dinner Ben" is who, not where.
        val guests = HashMap<Long, MutableList<String>>()
        runCatching { c.query(CalendarContract.Attendees.CONTENT_URI, arrayOf(CalendarContract.Attendees.EVENT_ID, CalendarContract.Attendees.ATTENDEE_NAME), null, null, null)?.use { a ->
            while (a.moveToNext()) a.getString(1)?.takeIf { it.isNotBlank() }?.let { guests.getOrPut(a.getLong(0)) { ArrayList() } += it } } }
        val calendars = HashMap<Long, String?>()
        runCatching { c.query(CalendarContract.Calendars.CONTENT_URI, arrayOf(CalendarContract.Calendars._ID, CalendarContract.Calendars.CALENDAR_DISPLAY_NAME, CalendarContract.Calendars.ACCOUNT_NAME, CalendarContract.Calendars.ACCOUNT_TYPE), null, null, null)?.use { a ->
            while (a.moveToNext()) calendars[a.getLong(0)] = named(a.getString(1), a.getString(2), a.getString(3)) } }
        val out = ArrayList<Event>(); val all = HashSet<Instant>()
        fun rows(columns: Array<String>) = c.query(uri, columns, null, null, null)?.use { r ->
            while (r.moveToNext()) {
                val start = Instant.ofEpochMilli(r.getLong(4)); all += start
                // A whole day, called off, a birthday or one you said no to.
                if (r.getInt(6) == 1 || !r.isNull(7) && r.getInt(7) == CalendarContract.Events.STATUS_CANCELED || "contacts@group" in (r.getString(9) ?: "") || !r.isNull(8) && r.getInt(8) == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue
                val uid = if (columns.size > base.size) r.getString(base.size)?.takeIf { it.isNotEmpty() } ?: r.getString(base.size + 1)?.takeIf { it.isNotEmpty() }?.let { if ('@' in it || '/' in it) it else "$it@google.com" } else null
                out += Event(r.getLong(0), r.getString(1), r.getString(2) ?: "", r.getString(3), start, Instant.ofEpochMilli(r.getLong(5)), r.getString(10), uid, !r.getString(11).isNullOrEmpty(), guests[r.getLong(0)] ?: emptyList(), calendars[r.getLong(12)])
            }
        }
        // Some phones' calendars don't hand out the event's own id: without it a hidden booking stays hidden on this phone only.
        runCatching { rows(base + CalendarContract.Events.UID_2445 + CalendarContract.Events._SYNC_ID) }.onFailure { out.clear(); all.clear(); runCatching { rows(base) } }
        out to all
    }

    private val online = listOf("zoom.us", "zoom", "meet.google", "google meet", "teams.microsoft", "microsoft teams", "webex", "http://", "https://", "facetime", "skype", "whereby")
    private fun worthChecking(e: Event): Boolean {
        val l = e.location.lowercase()
        // A booking site's link in Location is a table, not a video call.
        return online.none { it in l } || PlainBooking.names(e.notes, l).isNotEmpty()
    }

    /** What to look up for an event, most specific first. Each must match the Apple Maps result by its name. None: it wasn't a meal or a drink, or nothing in it names a place. */
    private fun queries(e: Event): List<Query> {
        var loc = e.location.lineSequence().first().trim(); val link = if ("http" in loc.lowercase()) loc else ""; if (link.isNotEmpty()) loc = ""
        // The guests on the event, and everyone you've logged a visit with.
        val first = (e.guests + Store.visits.flatMap { it.with }).mapNotNull { NameMatch.words(it).firstOrNull() }.toSet()
        val out = ArrayList<Query>()
        for (n in EventWords.names(EventWords.Entry(e.title, loc, false, e.notes, link)) { who -> NameMatch.words(who).all { it in first } }) {
            // "Dinner at X" with an address in Location: the address narrows the search.
            if (!n.isLocation && loc.isNotEmpty() && !NameMatch.same(loc, n.name)) out += Query("${n.name}, $loc", n.name)
            out += Query(n.name, n.name)
        }
        return out.take(4)
    }

    /** Also the ones that name nowhere to eat or drink. */
    private suspend fun candidates(): Pair<List<Candidate>, Set<String>> {
        val (all, starts) = fetch(FreeRules.monthsBack(monthsBack)); val now = Instant.now()
        pastDays = starts.filter { it < now }.sortedDescending(); entries = pastDays.size
        // A repeating event (a standing Friday lunch) keeps its latest past one and its next one, each under its own id, so a new week's lunch shows up without flooding the list.
        val latest = HashMap<Long, Event>(); val next = HashMap<Long, Event>(); val single = HashMap<Long, Event>()
        for (e in all) if (worthChecking(e)) when {
            !e.repeats -> single.putIfAbsent(e.key, e)
            e.end < now -> if (latest[e.key]?.let { it.start < e.start } != false) latest[e.key] = e
            else -> if (next[e.key]?.let { it.start > e.start } != false) next[e.key] = e
        }
        val kept = single.map { it.key.toString() to it.value } + (latest.values + next.values).map { "${it.key}@${it.start.epochSecond}" to it }
        return withContext(Dispatchers.Default) {
            val out = ArrayList<Candidate>(); val ruledOut = HashSet<String>()
            for ((id, e) in kept.sortedByDescending { it.second.start }) { val q = queries(e); if (q.isEmpty()) ruledOut += id else out += Candidate(e, id, q) }
            out to ruledOut
        }
    }

    /** The event says this place's whole name. One word in common put the wrong place on the list. */
    private fun names(said: String, p: Place) = NameMatch.same(said, p.name, listOf(p.city, p.area))

    // MARK: The scan

    private suspend fun run() {
        if (AppConfig.demo) return
        // Only for who may connect it: nobody else is asked, and a phone that said yes isn't read any more.
        canAsk = CalendarReader.access == CalendarReader.Access.ask && com.adityavaidya.chili.app.pro.FreeRules.calendar
        if (CalendarReader.access != CalendarReader.Access.yes) return
        if (!com.adityavaidya.chili.app.pro.FreeRules.calendar) { com.adityavaidya.chili.app.nudges.TableTonight.keep(emptySet()); return }
        val me = ++run
        scanning = true; entriesRead = 0; found = null
        try { PastMap.use { look(me) } } finally { if (run == me) { scanning = false; reading = null } }
    }

    private suspend fun look(me: Int) {
        val seen = HashSet(read<Set<String>>(seenKey) ?: emptySet())
        val (all, ruledOut) = candidates(); if (run != me) return
        // Found before, and never a visit: "Study Corp Finance @ library". What you logged or hid stays.
        if (unlogged.any { it.id in ruledOut }) { unlogged = unlogged.filter { it.id !in ruledOut }; save() }
        // Found before Chili kept which calendar, or the calendar has a new name.
        val names = all.associate { it.id to it.event.calendar }
        val told = unlogged.map { b -> names[b.id]?.let { b.copy(calendar = it) } ?: b }; if (told != unlogged) { unlogged = told; save() }
        reconcile(); sweep()
        // Line up with your account: hides made on this phone go up, and ones you hid (or brought back) on another phone follow here.
        pushHides(); pullHides(); if (run != me) return
        // Events already checked are matched again from the remembered searches, so a booking that slipped out of every list comes back.
        val back = ArrayList<Booking>()
        for (c in all) if (c.id in seen) for (q in c.queries) { val p = cache[key(q.text)] ?: continue; if (names(q.name, p)) { handle(c, p, back, quiet = true); break } }
        if (back.isNotEmpty()) { unlogged = (back + unlogged).sortedByDescending { it.date }; save() }
        total = all.size
        val todo = ArrayDeque(all.filter { it.id !in seen }); checked = total - todo.size; left(todo)
        val fresh = ArrayList<Booking>(); val thisRun = ArrayList<Booking>(); var last = 0L; var strikes = 0
        // Show finds as they come.
        fun flush() { if (fresh.isEmpty()) return; unlogged = (fresh + unlogged).sortedByDescending { it.date }; thisRun += fresh; fresh.clear(); save() }
        while (todo.isNotEmpty()) {
            val c = todo.removeFirst(); read(c.event.start); var place: Place? = null; var retry = false
            for (q in c.queries) {
                val k = key(q.text)
                if (k in cache) { val p = cache[k]; if (p != null && names(q.name, p)) { place = p; break }; continue }
                // Pace: about 45 searches a minute.
                delay((1350 - (android.os.SystemClock.elapsedRealtime() - last)).coerceAtLeast(0)); last = android.os.SystemClock.elapsedRealtime()
                val got = lookup(q.text, q.name); if (got == null) retry = true else { cache[k] = got.place; place = got.place }
                if (place != null || retry) break
            }
            if (retry) {
                // Throttled or offline: this event isn't counted as checked. Wait a minute, then carry on; after five misses in a row, stop for now.
                strikes += 1; persist(seen); flush(); if (strikes >= 5 || MapKitToken.on == false) break
                todo.addFirst(c); delay(60_000); continue
            }
            strikes = 0; seen += c.id; checked += 1; left(todo)
            place?.let { handle(c, it, fresh) }; flush()
            if (checked % 20 == 0) persist(seen)
        }
        if (todo.isEmpty()) read(null)
        persist(seen); flush()
        // Still in setup: the finds are on screen as they come.
        if (thisRun.isNotEmpty() && d.getBoolean("onboarded", false)) tell(thisRun)
    }

    private fun handle(c: Candidate, place: Place, fresh: MutableList<Booking>, quiet: Boolean = false) {
        val e = c.event
        if (e.end < Instant.now()) {
            val b = Booking(c.id, place, e.start, e.title, c.sync, e.zone, e.calendar)
            if ((unlogged + hidden + logged + fresh).any { it.id == b.id } || (unlogged + hidden).any { it.id.startsWith("table-") && same(it, b) }) return
            if (isLogged(b)) { logged = listOf(b) + logged; save() }
            else if (b.sync != null && b.sync in accountHidden) { hidden = listOf(b) + hidden; save() }   // hidden on another phone
            else { fresh += b; if (!quiet) found = b }
        } else comingUp(place, c.id, e.start, e.end, quiet)
    }

    private fun left(todo: Collection<Candidate>) { searchesLeft = todo.mapNotNull { c -> c.queries.firstOrNull { key(it.text) !in cache }?.let { key(it.text) } }.toSet().size }
    private fun key(text: String) = text.lowercase().trim()

    private class Found(val place: Place?)
    /** Null: throttled, offline or server trouble. */
    private suspend fun lookup(text: String, name: String): Found? {
        if (!PastMap.ready()) return null
        // No place named: near where you are, or your own city, and anywhere else after that.
        val at = Here.last ?: Store.cities.firstOrNull()?.let { it.lat to it.lng }; val near = at?.let { MapRegion(it.first, it.second, 0.35, 0.5) } ?: PlaceSearch.fallback
        val items = PastMap.control.search(text, near, 0.0) ?: return null
        return Found(items.take(5).filter(::eats).map { Place.of(it) }.firstOrNull { names(name, it) })
    }
    private val kinds = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Nightlife")
    private val junk = listOf("mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "provision", "provisions", "convenience", "7-eleven", "7 eleven", "cheers", "fairprice", "giant", "cold storage", "sheng siong", "petrol", "shell", "esso", "caltex", "spc", "food court", "foodcourt", "kopitiam", "koufu", "food republic", "canteen", "hawker centre", "market", "vending", "kiosk", "pharmacy", "hotel lobby", "catering", "wholesale", "carrefour", "spinneys", "lulu", "waitrose", "tesco", "sainsbury", "sainsburys", "co-op", "spar", "family mart", "familymart", "lawson", "circle k", "insta chef", "instachef", "vending machine")
    private fun eats(a: ApplePlace) = (a.category in kinds || a.category == "FoodMarket" && KindHints.serves(a.name)) && !KindHints.has(a.name, junk)

    private fun persist(seen: Set<String>) { write(seenKey, seen); write(cacheKey, cache.toMap()) }

    // MARK: Your answers

    /** A visit at this place within a day and a half of the booking. */
    fun isLogged(b: Booking) = Store.visits.any { it.place.id == b.place.id && abs(it.visitDate.epochSecond - b.date.epochSecond) < 36 * 3600 }
    /** Any booking that now has its visit moves to Logged, wherever the visit was logged from. */
    fun sweep() { val done = unlogged.filter(::isLogged); if (done.isEmpty()) return; val ids = done.map { it.id }.toSet(); unlogged = unlogged.filter { it.id !in ids }; logged = done + logged.filter { it.id !in ids }; save() }
    /** A table booked through Chili that has been: ready to log, unless the calendar already found the same evening. */
    fun take(b: Booking) { if (isLogged(b) || (unlogged + hidden + logged).any { same(it, b) }) return; unlogged = (unlogged + b).sortedByDescending { it.date }; save() }
    private fun same(a: Booking, b: Booking) = a.id == b.id || a.place.id == b.place.id && abs(a.date.epochSecond - b.date.epochSecond) < 6 * 3600
    /** The log screen closed. Only a saved visit moves the booking to Logged; Cancel leaves it to log. */
    fun finished(b: Booking) { if (!isLogged(b)) return; unlogged = unlogged.filter { it.id != b.id }; logged = listOf(b) + logged.filter { it.id != b.id }; save() }
    /** Logged bookings whose visit has since been deleted go back to "to log". */
    fun reconcile() { val gone = logged.filter { !isLogged(it) }; if (gone.isEmpty()) return; val ids = gone.map { it.id }.toSet(); logged = logged.filter { it.id !in ids }; unlogged = (unlogged + gone).sortedByDescending { it.date }; save() }
    /** "Not a visit": moves to Hidden, where it can be restored. */
    fun hide(b: Booking) { unlogged = unlogged.filter { it.id != b.id }; hidden = listOf(b) + hidden.filter { it.id != b.id }; save(); b.sync?.let { queue(it, true) } }
    fun restore(b: Booking) { hidden = hidden.filter { it.id != b.id }; unlogged = (unlogged.filter { it.id != b.id } + b).sortedByDescending { it.date }; save(); b.sync?.let { queue(it, false) } }
    /** Logs a visit with only its verdict (Trips.quickRate). */
    fun quickRate(p: Place, r: Rating, on: Instant): Visit = Visit(java.util.UUID.randomUUID().toString(), p, on, moment(p, on) ?: p.experience.moment(on), r).also { Store.log(it, null) }

    // MARK: Hidden bookings live on your account

    private fun queue(key: String, hide: Boolean) { queued = queued + (key to hide); accountHidden = if (hide) accountHidden + key else accountHidden - key; persistAccount(); if (!AppConfig.demo) Store.scope.launch { pushHides() } }
    /** Sends hides and restores made here. Offline or the server busy: they wait for the next run. */
    private suspend fun pushHides() {
        if (AppConfig.demo || Api.token == null) return
        for ((key, hide) in queued) {
            val s = try { Api.send(if (hide) "PUT" else "DELETE", "/calendar/hidden/$key") } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
            if (s >= 500 || s == 429 || s == 408) return
            // Done, or refused for good: either way it's off the list (unless it changed again meanwhile).
            if (queued[key] == hide) queued = queued - key
        }
        persistAccount()
    }
    @Serializable private class Keys(val keys: List<String> = emptyList())
    /** Takes your account's list. A booking hidden on another phone hides here; one brought back there comes back here. */
    private suspend fun pullHides() {
        if (AppConfig.demo || Api.token == null) return
        val r = try { Api.call<Keys>("GET", "/calendar/hidden") } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        val before = accountHidden; val now = r.keys.toMutableSet()
        // Changes still waiting to go up win over the account's copy.
        for ((k, hide) in queued) if (hide) now += k else now -= k
        accountHidden = now
        val hideHere = unlogged.filter { it.sync != null && it.sync in now }; val bringBack = hidden.filter { it.sync != null && it.sync in before && it.sync !in now }
        if (hideHere.isNotEmpty() || bringBack.isNotEmpty()) { unlogged = (unlogged - hideHere.toSet() + bringBack).sortedByDescending { it.date }; hidden = hideHere + (hidden - bringBack.toSet()); save() }
        persistAccount()
    }
    private fun persistAccount() { write(accountKey, accountHidden); write(queuedKey, queued) }
    /** Sign-out or another account: the account's list was theirs. What this phone hid stays hidden here. */
    fun forgetAccount() { accountHidden = emptySet(); queued = emptyMap(); persistAccount() }
    private fun save() { if (AppConfig.demo) return; write(pendingKey, unlogged); write(hiddenKey, hidden); write(loggedKey, logged) }

    // MARK: Test builds

    /** `--ez pastFinds true`: these are waiting to be answered (not saved). */
    fun seedDemo(b: List<Booking>) { unlogged = b.sortedByDescending { it.date } }
    /** `--ez scanDemo true` reads a made-up year back, one find now and then. */
    fun demoScan(finds: List<Booking>) {
        scanning = true; entries = 936; entriesRead = 0; unlogged = emptyList(); searchesLeft = 240
        Store.scope.launch {
            for (n in 0 until 365) {
                val day = LocalDate.now().minusDays(n.toLong()); reading = day.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant(); entriesRead = n * 936 / 365; searchesLeft = 240 - n * 240 / 365
                finds.firstOrNull { it.day == day }?.let { f -> found = f; unlogged = (unlogged + f).sortedByDescending { it.date } }
                delay(80)
            }
            entriesRead = entries; reading = null; searchesLeft = 0; scanning = false
        }
    }
}
