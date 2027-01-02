package com.adityavaidya.chili.app.tables

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.app.past.PastMap
import com.adityavaidya.chili.app.place.BookingLink
import com.adityavaidya.chili.app.place.TableBooking
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.trips.TripCity
import com.adityavaidya.chili.app.trips.TripDay
import com.adityavaidya.chili.app.year.RichShare
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.Leave
import com.adityavaidya.chili.kit.lineStart
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale
import java.util.UUID
import kotlin.math.abs
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

/*
 * A table: asked for, booked with the place itself, and kept until they've been (BookTable.swift).
 *
 * Chili fills in what it can and opens the place's own booking page, WhatsApp or phone. It never presses their buttons, and
 * can't see what happened there, so it asks. Nothing is "booked" until the person says so.
 */

private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

/** A table the person says is theirs. `id` is the request it came from; `zone` the clock on the wall there. */
@Serializable
data class BookedTable(val id: String, val place: Place, val want: TableWant, val zone: String) {
    val tz: ZoneId get() = runCatching { ZoneId.of(zone) }.getOrDefault(ZoneId.systemDefault())
    val date: Instant get() = want.date(tz) ?: Instant.EPOCH
    /** Most tables are given two hours. */
    val ends: Instant get() = date.plusSeconds(2 * 3600)
}

/** Every table to come, on this phone, one list per account. */
object Tables {
    /** The one switch for booking, set on the server (Switches): false, and Ask doesn't take bookings and a place's Book button opens the plain list, as in 1.3.5. */
    val isOn: Boolean get() = Switches.booking
    /** Soonest first. */
    var all by mutableStateOf<List<BookedTable>>(emptyList()); private set
    /** Their page, WhatsApp or phone was opened for this one, and they haven't said how it went. `asked`: Chili has asked once. */
    @Serializable data class Open(val table: BookedTable, val asked: Boolean = false)
    var open by mutableStateOf<Open?>(null); private set
    @Serializable private data class Kept(val all: List<BookedTable> = emptyList(), val open: Open? = null, val tried: BookedTable? = null)
    private var owner: String? = null
    /** The last one opened that isn't theirs yet: asking for the same place again goes on with it, and isn't another booking. */
    var tried: BookedTable? = null; private set
    /** What was picked on a place's page when it was closed by a slip of the thumb. */
    private var draft: Pair<Place, TableWant>? = null
    private val key get() = "tables." + (owner ?: "")
    private var started = false
    /** Out now's lock screen card and the "How was it?" alert follow the tables: OutNow.tables(), TripNudge. */
    var changed: () -> Unit = {}
    var askAfter: (BookedTable) -> Unit = {}

    fun start() {
        if (started) return
        started = true; load()
        Account.onWipe { parkFor -> reset(parkFor); BookCount.reset() }; Account.onBack(::back)
    }
    /** Someone else signed in: their tables, not the last person's. */
    fun load() {
        owner = Session.user?.id
        val k = prefs.getString(key, null)?.let { runCatching { Api.json.decodeFromString<Kept>(it) }.getOrNull() } ?: Kept()
        all = k.all; open = k.open; tried = k.tried; draft = null
    }
    /** Signed in. Tables kept before there was an account are theirs; otherwise the ones they left here come back. */
    fun back(id: String) {
        if (owner == id) return
        if (owner == null && (all.isNotEmpty() || open != null)) { prefs.edit().remove(key).apply(); owner = id; save() } else load()
    }
    /** Signed out: put away under their name, or gone with a deleted account. Nothing about their evenings stays on screen. */
    fun reset(parkFor: String?) {
        all.forEach(::quiet)
        if (parkFor == null) prefs.edit().remove(key).apply()
        all = emptyList(); open = null; tried = null; draft = null; owner = null
    }
    /** Book was tapped on a trip: this place's page opens its table by itself, once. */
    var wanted by mutableStateOf<String?>(null)
    fun left(p: Place, w: TableWant) { draft = if (w == TableWant()) null else p to w }
    fun begun(p: Place): TableWant = draft?.takeIf { Outlet.same(it.first, p) }?.second ?: TableWant()
    /** Opened, and never said how it went. */
    fun waiting(p: Place): BookedTable? = open?.table?.takeIf { Outlet.same(it.place, p) && it.ends > Instant.now() }
    private fun save() = prefs.edit().putString(key, Api.json.encodeToString(Kept(all, open, tried))).apply()

    fun at(p: Place): BookedTable? = if (!isOn) null else all.firstOrNull { Outlet.same(it.place, p) && it.ends > Instant.now() }
    /** Another table within two hours of this one. */
    fun clash(w: TableWant, zone: ZoneId, except: String): BookedTable? { val d = w.date(zone) ?: return null; return all.firstOrNull { it.id != except && abs(it.date.epochSecond - d.epochSecond) < 2 * 3600 } }

    fun opened(t: BookedTable) { open = Open(t); tried = t; save() }
    fun closed() { open = null; save() }
    fun askedOnce() { open = open?.copy(asked = true); save() }

    /** Test builds only, for pictures: a table that's theirs, kept nowhere. */
    fun pretend(t: BookedTable) { all = listOf(t) }
    /** They have the table. */
    fun keep(t: BookedTable) {
        all.firstOrNull { it.id == t.id }?.let(::quiet)
        all = (all.filter { it.id != t.id } + t).sortedBy { it.date }
        open = null; draft = null
        if (tried?.id == t.id) tried = null
        save()
        if (AppConfig.demo) return
        changed()
        if (!Store.visited(t.place)) Store.setHitList(t.place, true)
        askAfter(t)
        ChatPlans.schedule(t.place, t.date, booking(t).id)
    }
    /** They cancelled it with the place. */
    fun drop(id: String) {
        all.firstOrNull { it.id == id }?.let(::quiet)
        all = all.filter { it.id != id }
        if (open?.table?.id == id) open = null
        save(); changed()
    }
    private fun quiet(t: BookedTable) = ChatPlans.cancel(t.place.id)

    /** Ones that have been are ready to log, beside the ones from the calendar. */
    fun turnOver() {
        if (owner != Session.user?.id) load()
        // Never answered, and the evening is over: not worth asking about any more.
        val now = Instant.now()
        if (open?.let { it.table.ends < now } == true) { open = null; save() }
        val done = all.filter { it.ends < now }
        if (done.isEmpty()) return
        for (t in done) CalendarWatch.take(booking(t))
        val ids = done.map { it.id }.toSet(); all = all.filter { it.id !in ids }
        save()
    }
    private fun booking(t: BookedTable) = CalendarWatch.Booking("table-" + t.id, t.place, t.date)
}

/**
 * Booking by asking is Pro's, with one a month for everyone else. The account keeps the count (server/src/routes/ask.ts), so a
 * new phone doesn't start it again; the phone's own copy is for when there's no account or no answer.
 */
object BookCount {
    @Serializable private data class Kept(val month: String = "", val key: String? = null)
    private const val NAME = "bookings.free"
    private var kept by mutableStateOf(prefs.getString(NAME, null)?.let { runCatching { Api.json.decodeFromString<Kept>(it) }.getOrNull() } ?: Kept())
    val month: String get() = TripDay.today.toString().take(7)
    private fun set(k: String?) { // A clock moved back doesn't give another.
        kept = Kept(maxOf(kept.month, month), k); prefs.edit().putString(NAME, Api.json.encodeToString(kept)).apply()
    }
    /** With no plan to buy nothing locks, as for picks. */
    private val free: Boolean get() = Pro.works || !Pro.canBuy
    private val used: String? get() = if (kept.month >= month) kept.key else null
    fun reset() { kept = Kept(); prefs.edit().remove(NAME).apply() }
    /** This month's one has gone to another booking. */
    fun isGone(key: String): Boolean = !free && used != null && used != key
    /** Theirs to use, and the only one: said on the page before they do. */
    fun isTheOne(key: String): Boolean = !free && (used == null || used == key)

    private val signedIn: Boolean get() = Session.signedIn && Session.user != null && !AppConfig.demo
    @Serializable private data class Out(val ok: Boolean? = null, val key: String? = null)
    @Serializable private data class Body(val key: String, val month: String)
    suspend fun refresh() {
        if (!signedIn || Pro.works) return
        // What this phone knows and the account doesn't was used without a signal: it stays used.
        quiet { Api.call<Out>("GET", "/ask/bookings", query = mapOf("month" to month), timeoutSeconds = 6) }?.key?.let(::set)
    }
    /** Before their page opens. False: it belongs to Pro. */
    suspend fun take(key: String): Boolean {
        if (free) return true
        used?.let { if (it != key) return false }
        if (signedIn) quiet { Api.call<Out>("POST", "/ask/bookings", Api.body(Body(key, month)), timeoutSeconds = 6) }?.let { if (it.ok == false) { set(it.key); return false } }
        set(key); return true
    }
    /** They were full, so it got nobody a table: it doesn't count. */
    fun giveBack(key: String) {
        if (used != key) return
        set(null)
        if (signedIn) Session.scope.launch { quiet { Api.send("DELETE", "/ask/bookings/$key") } }
    }
}

/** The ways this place takes a booking. */
data class BookingWays(val link: BookingLink? = null, val whatsapp: String? = null, val phone: String? = null, val site: String? = null, val google: String? = null, val walkIns: Boolean = false, val hours: OpeningHours? = null, val zone: ZoneId? = null) {
    companion object {
        suspend fun of(p: Place): BookingWays = coroutineScope {
            if (AppConfig.demo) return@coroutineScope BookingWays(phone = "+65 6123 4567", google = TableBooking.google(p, p.city), zone = CityClock.ready(p))
            val details = async { withTimeoutOrNull(6_000) { PlaceInfoStore.info(p) } }
            val item = withTimeoutOrNull(8_000) { item(p) }; val info = details.await()
            val site = item?.url?.ifEmpty { null } ?: info?.website?.let { if (it.startsWith("http")) it else "https://$it" }
            val found = withTimeoutOrNull(9_000) { TableBooking.read(p, site) }
            BookingWays(found?.link, found?.whatsapp ?: typed(info), item?.phone?.ifEmpty { null } ?: info?.phone, site, TableBooking.google(p, p.city), info?.tags?.get("reservation") == "no",
                info?.hours?.let { OpeningHours(it) }, CityClock.ready(p) ?: TripCity(p.city, p.country).zone)
        }
        fun typed(info: PlaceInfo?): String? = (info?.tags?.get("contact:whatsapp") ?: info?.tags?.get("whatsapp"))?.let(BookingChat::number)
        /** Apple's own entry for it, and never a neighbour's. */
        private suspend fun item(p: Place): ApplePlace? {
            if (MapKitToken.on == false) return null
            return PastMap.use {
                if (!PastMap.ready()) return@use null
                PastMap.control.lookup(p.id) ?: PastMap.control.search(p.name, MapRegion(p.lat, p.lng, 0.0135, 0.0135), 0.0135)
                    ?.filter { far(it.lat, it.lng, p.lat, p.lng) < 300 && ListedName.similarity(p.name, it.name) >= 0.6 }?.minByOrNull { far(it.lat, it.lng, p.lat, p.lng) }
            }
        }
        internal fun far(a: Double, b: Double, c: Double, d: Double): Double { val r = FloatArray(1); android.location.Location.distanceBetween(a, b, c, d, r); return r[0].toDouble() }
    }
}

/** One table on its way: asked for, booked, changed or cancelled. Ask and the place's own page both show this. */
class TableTalk private constructor(val id: String, place: Place, want: TableWant, ways: BookingWays, /** Asked for in Ask, so it's the booking a month that counts. The Book button on a place's page is free. */ val counts: Boolean,
                                    /** What they can't or don't eat, as they said it: passed on in the message, never a promise. */ var also: String, held: BookedTable?, step: Step) {
    enum class Step { details, asked, full, booked, changing, cancelling, gone }
    enum class Way { page, whatsapp, call, site, google }
    enum class Row { day, time, party }
    class Other(val id: String, val title: String, val line: String, val place: Place, val want: TableWant)

    var place by mutableStateOf(place); private set
    private var wanted by mutableStateOf(want)
    var want: TableWant get() = wanted; set(v) { if (v != wanted) { wanted = v; said() } }
    var ways by mutableStateOf(ways); private set
    private var stepped by mutableStateOf(step)
    var step: Step get() = stepped; private set(v) { stepped = v; said() }
    /** Which line is open, to pick something else in it. */
    var editing by mutableStateOf<Row?>(null)
    /** The table as it stands, while they change it. */
    var held by mutableStateOf(held); private set
    var others by mutableStateOf<List<Other>>(emptyList()); private set
    var offering by mutableStateOf(false)
    /** Something for the screen around it to follow: a new title, a new pose. */
    var onChange: (() -> Unit)? = null
    /** Opened, and gone from Chili: their page, WhatsApp or the phone. Asked about when they come back. */
    private var away = false
    private var busy = false
    /** A day or a time that has gone by is asked for again, never quietly moved. */
    var wasPast = false; private set
    private var leaving = false

    /** A new one. */
    constructor(place: Place, want: TableWant, ways: BookingWays, counts: Boolean, also: String = "", id: String = UUID.randomUUID().toString()) : this(id, place, want, ways, counts, also, null, Step.details) { tidy() }
    /** One they have already. */
    constructor(t: BookedTable, ways: BookingWays, counts: Boolean, step: Step = Step.booked) : this(t.id, t.place, t.want, ways, counts, "", if (step == Step.details) null else t, step)

    val zone: ZoneId get() = ways.zone ?: held?.tz ?: ZoneId.systemDefault()
    /** What was still being looked up when it opened. */
    fun know(w: BookingWays) { if (step == Step.details || step == Step.booked) ways = w }
    private fun said() { onChange?.invoke() }
    private fun tidy() {
        if (!want.isPast(Instant.now(), zone)) return
        wasPast = true
        // Today is still fine: only the hour has gone.
        want = if (want.day?.let { it >= today } == true) want.copy(minutes = null) else want.copy(day = null)
    }

    // MARK: What it says

    val clock: String get() = want.minutes?.let(::clock) ?: ""
    val today: TripDay get() = TripDay.of(Instant.now(), zone)
    /** "table for four" reads like a person in English; elsewhere the figure is always right. */
    private val party: String get() = if (L10n.language.startsWith("en") && want.party in 1..10) listOf("one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten")[want.party - 1] else "${want.party}"

    val title: String get() = when (step) {
        Step.details -> when {
            ways.walkIns -> L("%@ doesn't take bookings.", place.name)
            want.isWhole -> if (want.party == 1) L("%@, table for one.", place.name) else L("%@, table for %@.", place.name, party)
            want.day != null && want.minutes != null -> L("%@. For how many?", place.name)
            want.day == null && want.minutes != null && want.party > 0 -> L("%@. Which day?", place.name)
            want.day != null && want.party > 0 -> L("%@. What time?", place.name)
            want.party == 0 -> L("%@. When, and how many?", place.name)
            else -> L("%@. When?", place.name)
        }
        Step.asked -> if (held == null) L("So, did you get the table?") else if (leaving) L("Did they cancel it?") else L("Did they change it?")
        Step.full -> want.minutes.let { m -> when {
            m == null -> L("They're full.")
            place.experience == Experience.Restaurant && (m >= 17 * 60 || m in 11 * 60 until 16 * 60) -> L("There's no table at %@. Try another time.", clock)
            else -> L("There's no table at %@.", clock) } }
        Step.booked -> want.day.let { d -> if (d == null) place.name else if (d == today) (if ((want.minutes ?: 0) >= 17 * 60) L("You have a table tonight.") else L("You have a table today.")) else L("You have a table on %@.", weekday(d)) }
        Step.changing -> L("What should change?")
        Step.cancelling -> L("Cancel %@?", place.name)
        Step.gone -> L("Cancelled.")
    }

    val lines: List<String> get() = when (step) {
        Step.details -> if (ways.walkIns) listOf(L("Walk in, or call ahead to ask how long the wait is.")) else buildList {
            if (wasPast && !want.isWhole) add(L("That time has already gone by."))
            val d = want.day; val m = want.minutes; val h = ways.hours
            if (d != null && m != null && h != null && !isOpen(h, d, m)) add(L("They may be closed then. Check with them first."))
            if (want.isWhole) Tables.clash(want, zone, id)?.let { add(L("You also have %@ at %@ that day.", it.place.name, clock(it.want.minutes ?: 0))) }
            if (also.isNotEmpty()) add(L("Tell them about this yourself: %@. I can't promise what a kitchen will do.", also))
            if (zone.rules.getOffset(Instant.now()) != ZoneId.systemDefault().rules.getOffset(Instant.now())) add(L("Times are %@ time.", locCity(place.city)))
        }
        Step.asked -> listOf(L("%@, %@", place.name, whenIs(BookedTable(id, place, want, zone.id))))
        Step.full -> emptyList()
        Step.booked -> listOf(if (want.party == 1) L("%@, table for one at %@.", place.name, clock) else L("%@, table for %@ at %@.", place.name, party, clock))
        Step.changing -> held?.let { listOf(L("You have %@. It stands until they change it.", whenIs(it)), L("The link in their confirmation is usually the quickest way.")) } ?: emptyList()
        Step.cancelling -> held?.let { listOf(whenIs(it), L("The link in their confirmation is usually the quickest way.")) } ?: emptyList()
        Step.gone -> listOf(L("I've taken it out. If you put it in your calendar, delete it there too."))
    }

    /** The best way first. What's there, in the order that gets a table quickest. */
    val routes: List<Way> get() {
        val r = mutableListOf<Way>()
        // Their booking page makes a new table. For one they have it's a person first, so nobody ends up with two.
        if (step == Step.changing || step == Step.cancelling) {
            if (ways.phone != null) r += Way.call
            if (ways.whatsapp != null) r += Way.whatsapp
            if (r.size < 2) r += if (ways.link != null) Way.page else if (ways.site != null) Way.site else Way.google
            return r.take(2)
        }
        if (!ways.walkIns) { if (ways.link != null) r += Way.page; if (ways.whatsapp != null) r += Way.whatsapp }
        if (ways.phone != null) r += Way.call
        if ((r.isEmpty() || r == listOf(Way.call)) && ways.site != null && ways.link == null) r += Way.site
        if (r.isEmpty()) r += Way.google
        return r.take(2)
    }
    fun words(w: Way): String = when (w) {
        Way.page -> if (step == Step.changing || step == Step.cancelling) L("Open their page") else L("Open their booking page")
        Way.whatsapp -> L("Open in WhatsApp"); Way.call -> L("Call them"); Way.site -> L("Open their website"); Way.google -> L("Find a table on Google")
    }
    /** Under the buttons: what will and won't happen. */
    val footnote: String get() {
        val first = routes.firstOrNull(); if (step != Step.details || first == null || ways.walkIns) return ""
        val l = ways.link
        return when (first) {
            Way.page -> if (l != null && BookingPage.fills(l.url) && !BookingPage.takesTime(l.url) && clock.isNotEmpty()) L("Pick %@ on their page. It's yours once they confirm.", clock)
                else if (l != null && BookingPage.fills(l.url)) L("Check the details on their page. It's yours once they confirm.") else L("Their page may ask for this again. It's yours once they confirm.")
            Way.whatsapp -> L("You press send. It's yours when they say yes.")
            Way.call -> L("It's yours when they say yes.")
            Way.site, Way.google -> L("They don't list an online booking page we can find.")
        }
    }
    val message: String get() = BookingChat.message(want, FirstName.of(Session.user?.displayName ?: ""), also, BookingChat.language(place.country, L10n.language))
    val isLocked: Boolean get() = counts && held == null && step == Step.details && !ways.walkIns && BookCount.isGone(id)
    val isFreeOne: Boolean get() = counts && held == null && step == Step.details && !ways.walkIns && BookCount.isTheOne(id)
    /** Ready to go to them. */
    val isReady: Boolean get() = when (step) { Step.details -> want.isWhole || ways.walkIns; Step.changing -> want.isWhole && want != held?.want; else -> true }

    // MARK: What they do

    /** `asItIs`: from a place's own page, straight to theirs with nothing filled in. */
    fun go(w: Way, asItIs: Boolean = false) {
        if (busy || !isReady && !asItIs) return
        if (!asItIs && want.isPast(Instant.now(), zone) && step != Step.cancelling) { wasPast = true; tidy(); return }
        if (ways.walkIns) { ring(); return }
        busy = true
        Session.scope.launch {
            try {
                if (counts && held == null && step == Step.details && !BookCount.take(id)) { said(); offering = true; return@launch }
                leaving = step == Step.cancelling
                // Known on the phone before it opens, so closing Chili in the middle loses nothing. A change keeps the old table.
                if (held == null && want.isWhole) Tables.opened(BookedTable(id, place, want, zone.id))
                val c = ChiliApp.instance
                when (w) {
                    Way.page -> ways.link?.let { away = true; Leave.web(c, if (held != null) it.url else BookingPage.filled(it.url, want)) }
                    Way.site -> ways.site?.let { away = true; Leave.web(c, it) }
                    Way.google -> ways.google?.let(::leave)
                    Way.call -> ring()
                    // A change or a goodbye is theirs to word: only a new table is written for them.
                    Way.whatsapp -> ways.whatsapp?.let { leave(BookingChat.url(it, if (held == null) message else "")) }
                }
            } finally { busy = false }
        }
    }
    /** Full, but someone may have cancelled since. */
    fun ringAgain() { Tables.opened(BookedTable(id, place, want, zone.id)); step = Step.details; ring() }
    private fun ring() { ways.phone?.filter { it in "+0123456789" }?.let { leave("tel:$it") } }
    private fun leave(u: String) { away = true; if (!Leave.app(ChiliApp.instance, u)) { away = false; ask() } }
    /** Their page was closed, or they're back from WhatsApp or a call. */
    fun cameBack() { if (!away) return; away = false; ask() }
    fun ask() { if (!ways.walkIns && want.isWhole && step in setOf(Step.details, Step.changing, Step.cancelling)) { editing = null; step = Step.asked } }

    /** It's theirs, or the change is. */
    fun yes() {
        if (leaving) { Tables.drop(id); held = null; step = Step.gone; return }
        val t = BookedTable(id, place, want, zone.id)
        Tables.keep(t); held = t; step = Step.booked
    }
    fun notYet() {
        held?.let { want = it.want; leaving = false; step = Step.booked; return }
        Tables.closed(); step = Step.details
    }
    fun full() {
        Tables.closed()
        held?.let { want = it.want; step = Step.booked; return }
        BookCount.giveBack(id); others = others(place, want); step = Step.full
    }
    /** Another time, or another place: the same request, so it's still the same booking. */
    suspend fun take(o: Other) {
        want = o.want
        if (o.place.id != place.id) { ways = BookingWays.of(o.place); place = o.place }
        editing = null; step = Step.details
    }
    /** Said in Ask while this is on screen: "make it 8 instead". */
    fun hear(w: TableWant) {
        if (step == Step.booked || step == Step.cancelling) { editing = null; step = Step.changing } else if (step != Step.changing) step = Step.details
        want = TableWant(w.day ?: want.day, w.minutes ?: want.minutes, if (w.party > 0) w.party else want.party)
        wasPast = false; tidy()
    }
    fun change() { editing = null; step = Step.changing }
    fun cancel() { want = held?.want ?: want; editing = null; step = Step.cancelling }
    fun back() { want = held?.want ?: want; editing = null; step = Step.booked }

    fun tellTheOthers(c: android.content.Context) {
        val t = held ?: return
        val map = "https://maps.apple.com/?ll=${t.place.lat},${t.place.lng}&q=" + android.net.Uri.encode(t.place.name)
        RichShare.present(c, null, map, L("%@, %@. Table for %lld.", t.place.name, whenIs(t), t.want.party), t.place.name)
    }
    /** The phone's own "New event" page, filled in. It needs no permission: Chili never sees the calendar through it. */
    fun addToCalendar(c: android.content.Context) {
        val t = held ?: return
        val i = android.content.Intent(android.content.Intent.ACTION_INSERT, android.provider.CalendarContract.Events.CONTENT_URI)
            .putExtra(android.provider.CalendarContract.Events.TITLE, L("%@, table for %lld", t.place.name, t.want.party))
            .putExtra(android.provider.CalendarContract.EXTRA_EVENT_BEGIN_TIME, t.date.toEpochMilli()).putExtra(android.provider.CalendarContract.EXTRA_EVENT_END_TIME, t.ends.toEpochMilli())
            .putExtra(android.provider.CalendarContract.Events.EVENT_TIMEZONE, t.zone)
            .putExtra(android.provider.CalendarContract.Events.EVENT_LOCATION, listOf(t.place.name, t.place.area, t.place.city).filter { it.isNotEmpty() }.distinct().joinToString(", "))
            .addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { c.startActivity(i) }
    }

    companion object {
        fun clock(m: Int): String = LocalTime.of(m / 60 % 24, m % 60).format(DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(Days.locale, if (android.text.format.DateFormat.is24HourFormat(ChiliApp.instance)) "Hmm" else "hmma"), Days.locale))
        fun day(d: TripDay, short: Boolean = false): String = Days.say(d.local, if (short) "EEEdMMM" else "EEEEdMMMM")
        fun weekday(d: TripDay): String = Days.say(d.local, "EEEE").lineStart
        fun whenIs(t: BookedTable): String = t.want.day?.let { "${day(it)}, ${clock(t.want.minutes ?: 0)}" } ?: ""
        internal fun isOpen(h: OpeningHours, d: TripDay, m: Int): Boolean {
            if (h.everyDay24) return true
            val i = (d.weekday + 5) % 7
            return h.week[i].any { m in it } || h.week[(i + 6) % 7].any { (m + 1440) in it }
        }

        /** Another hour there, then places they love, saved or have heard of from a friend, close by. Whether they have a table isn't known. */
        private fun others(p: Place, w: TableWant): List<Other> {
            val out = mutableListOf<Other>(); val seen = hashSetOf(Outlet.key(p))
            w.minutes?.let { m -> val x = if (m + 90 <= 22 * 60) m + 90 else m - 90; out += Other("again", L("%@ at %@", p.name, clock(x)), L("See if they have it"), p, w.copy(minutes = x)) }
            fun near(q: Place) = q.experience == p.experience && abs(q.lat - p.lat) < 0.06 && abs(q.lng - p.lng) < 0.08 && !ClosedPlaces.isClosed(q) && q.lat != 0.0
            fun add(q: Place, line: String) { if (out.size < 3 && near(q) && seen.add(Outlet.key(q))) out += Other(q.id, w.minutes?.let { L("%@ at %@", q.name, clock(it)) } ?: q.name, line, q, w) }
            for (v in FriendVisit.latest(Store.friendVisits).filter { it.rating.raw >= Rating.GoBack.raw }.sortedByDescending { it.rating.raw }.take(200)) {
                if (out.size >= 2) break
                val name = FirstName.of(v.friend.name); add(v.place, if (v.rating == Rating.Obsessed) L("%@ is obsessed.", name) else L("%@ would go back.", name))
            }
            for (q in Store.wantToGo) add(q, L("On your hit list"))
            for (v in Store.visits.sortedByDescending { it.rating.raw }) if (v.rating.raw >= Rating.GoBack.raw && (Store.verdict(v.place)?.raw ?: 0) >= Rating.GoBack.raw) add(v.place, L("One you already love."))
            return out
        }
    }
}
