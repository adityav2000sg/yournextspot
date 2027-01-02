package com.adityavaidya.chili.app.trips

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.Account
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.ApiError
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Facts
import com.adityavaidya.chili.core.Outlet
import com.adityavaidya.chili.core.SearchNames
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.AppRouter
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.decodeFromJsonElement
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.util.UUID
import kotlin.math.max

// A trip that's been made, kept on the phone and with the account (TripMaker.swift, TripSync.swift, TripDesk.swift, TripFacts.swift).

@Serializable data class TripDish(val dish: String, val times: Int, val loved: Int)

@Serializable
data class BuiltTrip(
    val id: String = UUID.randomUUID().toString().uppercase(),
    val country: String, val first: TripDay, val last: TripDay, val cities: List<TripCity>, val days: List<TripDayPlan>,
    val dishes: List<TripDish> = emptyList(),
    /** How many places it chose from. */
    val looked: Int = 0,
    @Serializable(with = TripInstant::class) val made: Instant = Instant.now(),
    /** Called off. Kept, so it can be brought back. */
    @Serializable(with = TripInstant::class) val cancelled: Instant? = null,
    /** Planned again while they were there: the day the new plan starts. */
    val again: TripDay? = null,
    /** How many times it was changed without Pro. */
    val redone: Int? = null,
    /** Made where Pro isn't on sale: every day of it stays open once it is. */
    val whole: Boolean? = null,
    /** What they wanted found. */
    val wants: List<TripSlot>? = null,
    /** Found and not used, so one place can be swapped without planning again. */
    val others: List<TripSpot>? = null,
    /** When it was last changed on any phone. */
    @Serializable(with = TripInstant::class) val changed: Instant? = null,
) {
    val spots: List<TripSpot> get() = days.flatMap { it.meals }.mapNotNull { it.spot }
    val title: String get() = Facts.andList(cities.map { it.shown })
    val at: Instant get() = changed ?: cancelled ?: made
    /** Without anything read from the calendar: no table, no event, and not that a place is close to one. */
    val forAccount: BuiltTrip get() = copy(days = days.map { it.withoutCalendar })
    /** This trip as another phone changed it, with the tables this phone had on those days. */
    fun withTables(mine: BuiltTrip): BuiltTrip = copy(days = days.map { d ->
        val was = mine.days.firstOrNull { it.day == d.day } ?: return@map d
        val meals = d.meals.map { m -> m.copy(near = was.meals.firstOrNull { it.id == m.id && it.at == m.at }?.near) }.toMutableList()
        for (m in was.meals) if (m.spot == null && meals.none { it.slot == m.slot }) {
            // Where it sat in the day.
            val before = was.meals.takeWhile { it != m }.map { it.slot }
            meals.add(meals.indexOfLast { it.slot in before } + 1, m)
        }
        d.copy(fixed = was.fixed, meals = meals)
    })
    val isOver: Boolean get() = last < TripDay.today
    /** The day to look at now: today once they're there, else the first with somewhere to go. */
    val upNext: TripDayPlan? get() { val t = TripDay.today; return days.firstOrNull { d -> d.day >= t && d.meals.any { it.spot != null } } }
}

object BuiltTrips {
    var all by mutableStateOf<List<BuiltTrip>>(emptyList())
        private set
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private fun file(name: String) = File(ChiliApp.instance.filesDir, name)
    private const val FILE = "trips-built.json"
    private const val WAITING = "trips.waiting"
    /** Made-up trips of a test or the demo aren't kept. */
    private var pretend = false
    /** A trip was changed, called off or replaced: a chat that has it says so (ChatTrips.changed). */
    var changedInChats: (id: String, now: String?) -> Unit = { _, _ -> }

    fun start() {
        Account.onWipe { reset(it) }
        Account.onBack { back(it) }
        if (AppConfig.demo) return
        val t = read(file(FILE)) ?: return
        all = t
        // The first time with a version that keeps them with the account: all of them go up.
        waiting = d.getStringSet(WAITING, null)?.toSet() ?: t.map { it.id }.toSet()
    }
    fun pretend(t: List<BuiltTrip>) { pretend = true; all = t }

    private fun read(f: File): List<BuiltTrip>? = runCatching { Api.json.decodeFromString<List<BuiltTrip>>(f.readText()) }.getOrNull()
    private fun write(f: File, t: List<BuiltTrip>) { runCatching { val tmp = File(f.path + ".tmp"); tmp.writeText(Api.json.encodeToString(t)); tmp.renameTo(f) } }

    // MARK: Kept with the account

    /** Changed on this phone and not with the account yet. */
    private var waiting: Set<String> = emptySet()
        set(v) { val was = field; field = v; if (keeps && v != was) d.edit().putStringSet(WAITING, v).apply() }
    private var syncing = false
    private var again = false
    private val keeps get() = !AppConfig.demo && !pretend

    /** In place of the one it changes, when it changes one. */
    fun add(t: BuiltTrip, old: String? = null) {
        if (old != null) drop(old)
        all = listOf(t) + all; changed(t.id)
        if (old != null) changedInChats(old, t.id)
    }
    fun remove(id: String) { drop(id); save(); changedInChats(id, null); go() }
    fun cancel(id: String) = edit(id) { it.copy(cancelled = Instant.now()) }
    fun restore(id: String) = edit(id) { it.copy(cancelled = null) }
    /** One place for another; nothing else moves. Not a new plan, so it isn't one of the two free changes. */
    fun swap(id: String, day: TripDay, meal: String, s: TripSpot) {
        val was = all.firstOrNull { it.id == id }?.days?.firstOrNull { it.day == day }?.meals?.firstOrNull { it.id == meal }?.spot ?: return
        edit(id) { it.copy(days = TripDays.swapped(it.days, day, meal, s), others = (it.others ?: emptyList()).filter { o -> o.id != s.id } + was) }
    }
    /** Opening hours that came after it was made. The plan is as it was, so it isn't a change. */
    fun learn(id: String, hours: Map<String, String>) {
        if (hours.isEmpty() || all.none { it.id == id }) return
        all = all.map { t -> if (t.id != id) t else t.copy(days = t.days.map { d -> d.copy(meals = d.meals.map { m -> m.spot?.takeIf { it.hours == null }?.let { s -> hours[s.id]?.let { m.with(s.copy(hours = it)) } } ?: m }) }) }
        save()
    }
    private fun edit(id: String, f: (BuiltTrip) -> BuiltTrip) {
        if (all.none { it.id == id }) return
        all = all.map { if (it.id == id) f(it) else it }; changed(id); changedInChats(id, null)
    }
    private fun changed(id: String) {
        if (keeps) { all = all.map { if (it.id == id) it.copy(changed = Instant.now()) else it }; waiting = waiting + id }
        save(); go()
    }
    private fun go() { Session.scope.launch { sync() } }
    private fun drop(id: String) {
        all = all.filter { it.id != id }; waiting = waiting - id
        val who = Session.user?.id
        if (keeps && who != null) setGone(id, Instant.now(), who)
    }
    /** Sign-out: these were the last person's. Put aside for that account, and there again when it signs back in. */
    private fun reset(parkFor: String?) {
        if (pretend) return
        if (parkFor != null && all.isNotEmpty() && !AppConfig.demo) write(parked(parkFor), all)
        all = emptyList(); waiting = emptySet(); file(FILE).delete(); TripPlaced.forget(); TripDiary.forget(); TripDesk.reset()
    }
    /** This account is back on this phone: so are its trips, beside any made before signing in. */
    private fun back(id: String) {
        val t = read(parked(id)) ?: return
        val new = t.filter { p -> all.none { it.id == p.id } }
        all = all + new; waiting = waiting + new.map { it.id }
        save(); parked(id).delete()
    }
    /** The account is gone: nothing of it is kept. */
    fun discard(id: String) { parked(id).delete(); d.edit().remove(goneKey(id)).apply() }
    private fun parked(id: String) = file("trips-parked-${id.filter { it.isLetterOrDigit() }.take(64)}.json")
    private fun save() { if (keeps) write(file(FILE), all) }

    // MARK: Up first, then down. The later change of a trip wins (TripSync.swift)

    @Serializable private data class Up(val changedAt: String, val trip: BuiltTrip)
    @Serializable private data class Kept(val id: String, @Serializable(with = com.adityavaidya.chili.core.InstantSerializer::class) val changedAt: Instant, val trip: JsonElement? = null)
    @Serializable private data class Answer(val trips: List<JsonObject>)

    /** Safe to call as often as you like: one runs at a time, and a change made meanwhile goes round again. */
    suspend fun sync() {
        val who = Session.user?.id
        if (!keeps || Api.token == null || who == null) return
        if (syncing) { again = true; return }
        syncing = true
        try {
            do { again = false; if (!up(who) || !down(who)) return } while (again && Session.user?.id == who)
        } finally { syncing = false }
    }
    private fun stamp(i: Instant): String = Instant.ofEpochMilli(i.toEpochMilli()).let { java.time.format.DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(java.time.ZoneOffset.UTC).format(it) }

    private suspend fun up(who: String): Boolean {
        for ((id, at) in gone(who)) {
            if (!done { Api.empty("DELETE", "/me/trips/$id?changedAt=${stamp(at)}") } || Session.user?.id != who) return false
            setGone(id, null, who)
        }
        for (id in waiting) {
            val t = all.firstOrNull { it.id == id }
            if (t == null) { waiting = waiting - id; continue }
            if (!done { Api.empty("PUT", "/me/trips/$id", Api.body(Up(stamp(t.at), t.forAccount))) } || Session.user?.id != who) return false
            // Changed again while it was on its way: it goes up once more.
            if ((all.firstOrNull { it.id == id }?.at ?: t.at) == t.at) waiting = waiting - id else again = true
        }
        return true
    }
    /** Sent, or refused for good (asking again wouldn't change that; the phone keeps its copy). */
    private suspend fun done(send: suspend () -> Unit): Boolean = try { send(); true } catch (e: ApiError.Server) { !e.retryable } catch (e: ApiError) { false }

    private suspend fun down(who: String): Boolean {
        val a = runCatching { Api.call<Answer>("GET", "/me/trips") }.getOrNull() ?: return false
        if (Session.user?.id != who) return false
        val mine = gone(who); var next = all
        for (raw in a.trips) {
            val k = runCatching { Api.json.decodeFromJsonElement<Kept>(raw) }.getOrNull() ?: continue
            if (k.id in waiting || k.id in mine) continue
            val old = next.firstOrNull { it.id == k.id }
            if (k.trip == null || k.trip is JsonNull) { if ("trip" in raw && old != null) next = next - old; continue }
            // One this version can't read is left alone, never taken for a deleted one.
            val t = runCatching { Api.json.decodeFromJsonElement<BuiltTrip>(k.trip) }.getOrNull()?.copy(changed = k.changedAt) ?: continue
            if (old == null) next = next + t
            // The stamp loses a thousandth or so on the way: the same change isn't a newer one.
            else if (k.changedAt > old.at.plusMillis(10)) next = next.map { if (it.id == k.id) t.withTables(old) else it }
        }
        if (next != all) { all = next; save() }
        return true
    }

    // Deleted here, not yet there. Kept by account, so it still goes up after signing out and in again.
    private fun goneKey(who: String) = "trips.gone.$who"
    private fun gone(who: String): Map<String, Instant> = (d.getStringSet(goneKey(who), null) ?: emptySet()).mapNotNull { x ->
        val i = x.lastIndexOf('|'); x.substring(i + 1).toLongOrNull()?.let { x.substring(0, i) to Instant.ofEpochMilli(it) }
    }.toMap()
    private fun setGone(id: String, at: Instant?, who: String) {
        val g = gone(who).toMutableMap(); if (at == null) g.remove(id) else g[id] = at
        d.edit().putStringSet(goneKey(who), g.map { "${it.key}|${it.value.toEpochMilli()}" }.toSet()).apply()
    }

    // MARK: By what they are

    /** The next trip, or the one they're on. */
    val next: BuiltTrip? get() = coming.firstOrNull()
    val coming: List<BuiltTrip> get() { val t = TripDay.today; return all.filter { it.cancelled == null && it.last >= t }.sortedBy { it.first } }
    val finished: List<BuiltTrip> get() { val t = TripDay.today; return all.filter { it.cancelled == null && it.last < t }.sortedByDescending { it.first } }
    val cancelled: List<BuiltTrip> get() = all.filter { it.cancelled != null }.sortedByDescending { it.cancelled }
}

/** Where an event is, when they said so themselves: asked once, kept on this phone, gone with the person who signs out. */
object TripPlaced {
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    val all: Map<String, TripPoint> get() = d.getString("trips.placed", null)?.let { runCatching { Api.json.decodeFromString<Map<String, TripPoint>>(it) }.getOrNull() } ?: emptyMap()
    fun keep(id: String, p: TripPoint) = d.edit().putString("trips.placed", Api.json.encodeToString(all + (id to p))).apply()
    fun forget() = d.edit().remove("trips.placed").apply()
}

// MARK: - A trip asked for, in Ask or in Trips, on its way to being built in the Trips tab

data class TripOrder(
    val sentence: String,
    /** The trip this changes. Null: a new one, unless the sentence says otherwise. */
    val changes: String? = null,
    /** Asked for in one go: built as soon as nothing is left to ask. */
    val goes: Boolean = false,
    /** The calendar changed, not their mind: the same trip, fitted to it. */
    val around: Boolean = false,
    /** Planned from what the calendar has, before they said anything. */
    val offer: TripOffer? = null,
    val id: String = UUID.randomUUID().toString(),
)

/** A trip the calendar has and Chili doesn't. */
data class TripOffer(val country: String, val first: TripDay, val last: TripDay?)

object TripDesk {
    /** Whether a sentence may go to the server to be read: their yes to Claude in Ask. */
    var mayAskOnline: () -> Boolean = { false }
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val KEPT = "trip.draft."
    private val draftKey get() = KEPT + (Session.user?.id ?: "-")
    private var written by mutableStateOf("")
    /** What's in the field on Trips. It's there until a trip has been made of it: going back never loses it. */
    var draft: String get() = written; set(v) { if (v != written) { written = v; prefs.edit().putString(draftKey, v).apply() } }
    /** Still there after Android has closed Chili, for whoever is signed in. */
    fun recall() { if (draft.isEmpty()) prefs.getString(draftKey, null)?.takeIf { it.isNotEmpty() }?.let { draft = it } }
    /** "Not now" to the calendar: said once while planning. Trips itself still has the way to it. */
    var noCalendar: Boolean get() = prefs.getBoolean(KEPT + "noCalendar." + (Session.user?.id ?: "-"), false)
        set(v) = prefs.edit().putBoolean(KEPT + "noCalendar." + (Session.user?.id ?: "-"), v).apply()
    /** The same for "What's changing?", by trip. */
    val changes = HashMap<String, String>()
    /** The trip is there, so what it was made of can go. */
    fun made(o: TripOrder) { if (draft.trim() == o.sentence) draft = ""; o.changes?.let { changes.remove(it) } }
    /** Signed out: none of it stays on the phone. */
    fun reset() { written = ""; changes.clear(); val e = prefs.edit(); prefs.all.keys.filter { it.startsWith(KEPT) }.forEach { e.remove(it) }; e.apply() }

    /** The one being made. Back takes it away, and that stops the build. */
    var order by mutableStateOf<TripOrder?>(null)
    /** Goes up when Ask hands one over: Trips opens out of the shape that fell into its tab. */
    var arrivals by mutableStateOf(0)
        private set
    /** Ask as it looked when it handed over: the circle opens over that, not over an empty page. */
    var behind by mutableStateOf<androidx.compose.ui.graphics.ImageBitmap?>(null)
        private set
    /** Goes up when the page of a trip should close, so its new version can open in its place. */
    var closes by mutableStateOf(0)
        private set

    /** Said on the page of one trip: that one is planned again, whichever trip comes next. */
    fun change(id: String, sentence: String, around: Boolean = false) {
        order = null; closes += 1
        AppRouter.tab = "trips"
        Session.scope.launch { delay(450); order = TripOrder(sentence, id, goes = true, around = around) }
    }
    /** Out of Ask. */
    fun take(sentence: String, picture: androidx.compose.ui.graphics.ImageBitmap? = null) {
        behind = picture
        Session.scope.launch { delay(1500); behind = null }
        order = TripOrder(sentence, if (TripRules.isChange(sentence)) BuiltTrips.next?.id else null, goes = true)
        arrivals += 1
        AppRouter.tab = "trips"
    }
}

/**
 * Free: one country, planned once and changed twice. More changes, and another country, are Chili Pro's: every plan costs new
 * searches. The account remembers both, so a new phone doesn't give another one. The trip itself always stays theirs.
 */
object TripRules {
    const val changes = 2
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val key get() = "trip.free." + (Session.user?.id ?: "-")
    private val redoneKey get() = "trip.redone." + (Session.user?.id ?: "-")
    /** The country their free trip went to. */
    val mine: String? get() = d.getString(key, null) ?: Session.user?.tripCountry
    /** Changes made without Pro, wherever the most are known. */
    val redone: Int get() = maxOf(d.getInt(redoneKey, 0), Session.user?.tripChanges ?: 0, BuiltTrips.all.mapNotNull { it.redone }.maxOrNull() ?: 0)
    val left: Int get() = max(0, changes - redone)
    fun allows(country: String): Boolean = Pro.works || mine == null || (mine == country && left > 0)

    /** A plan is finished. Says how many changes that makes, or null with Pro (or where it isn't on sale). */
    fun made(country: String, new: Boolean): Int? {
        if (Pro.works) return null
        if (mine == null) d.edit().putString(key, country).apply()
        else if (new) d.edit().putInt(redoneKey, redone + 1).apply()
        Session.scope.launch { sync() }
        return redone
    }
    @Serializable private data class Body(val country: String, val changes: Int)
    /** Told again whenever the account doesn't have it yet: it may have been made with no signal. */
    suspend fun sync() {
        val u = Session.user ?: return; val c = mine ?: return
        if (Api.token == null || AppConfig.demo) return
        val n = redone
        if (u.tripCountry != null && n <= (u.tripChanges ?: 0)) return
        runCatching { Api.send("POST", "/me/trip-country", Api.body(Body(c, n))) }
    }
    /** Under the field on Trips: what's free, and how much of it is left. */
    val line: String get() {
        val c = mine?.let { TripWords.country(it) } ?: return L("Your first trip is free, with two changes if you want them.")
        return when (left) {
            0 -> L("%@ is yours to keep. More changes, and other trips, come with Chili Pro.", c)
            1 -> L("Your free trip is %@, with one change left. Other trips come with Chili Pro.", c)
            else -> L("Your free trip is %@, with two changes left. Other trips come with Chili Pro.", c)
        }
    }

    private fun has(s: String, w: List<String>): Boolean { val t = " " + TripCities.fold(s) + " "; return w.any { it in t } }
    /** "Actually no, redo the trip", "I've changed my itinerary", "make it five days instead". */
    fun isChange(s: String): Boolean = has(s, listOf(" redo ", " replan ", " rehaz ", " rehacer ", " refaz ", " refazer ", " przerob ")) ||
        (has(s, listOf(" change", " again ", " instead ", " different ", " make it ", " cambi", " otra vez ", " de nuevo ", " en vez ", " mud", " de novo ", " outra vez ", " em vez ", " zmien", " zmian", " jeszcze raz ", " zamiast ")) &&
            has(s, listOf(" trip ", " itinerary ", " plan ", " plans ", " dates ", " days ", " nights ", " viaje ", " itinerario ", " planes ", " fechas ", " dias ", " noches ", " viagem ", " planos ", " datas ", " noites ", " podroz", " wyjazd", " plany ", " daty ", " dni ", " nocy ", " itinerar")))
    /** Other days than now, with no word for the trip. */
    fun isInstead(s: String): Boolean = has(s, listOf(" instead ", " en vez ", " en su lugar ", " em vez ", " zamiast "))
    /** Said without the server: only what is plainly about going somewhere. */
    fun isTrip(s: String): Boolean = has(s, listOf(" food trip", " a trip ", " the trip ", " my trip ", " going to ", " flying to ", " un viaje ", " mi viaje ", " viajo a ", " voy a ir a ", " uma viagem ", " a viagem ", " a minha viagem ", " minha viagem ", " vou para ", " vou a ", " jade do ", " lece do ", " podroz", " wyjazd"))
}

// MARK: - What a trip led to. Worked out here only, for Trips, the trip's own page and Passport.

object TripFacts {
    /**
     * The planned places they went to, each with their latest visit: the same place, from the day before the trip to the day
     * after it, and not before it was planned.
     */
    fun went(t: BuiltTrip, vs: List<Visit>): Map<String, Visit> {
        if (t.cancelled != null) return emptyMap()
        val from = maxOf(TripDay.of(t.made, ZoneId.systemDefault()), t.first.adding(-1)); val to = t.last.adding(1)
        val then = vs.filter { v -> val d = TripDay.of(v.day ?: Visit.dayKey(v.visitDate)); d != null && d >= from && d <= to }
        if (then.isEmpty()) return emptyMap()
        val out = LinkedHashMap<String, Visit>()
        for (s in t.spots) if (s.id !in out) then.filter { v ->
            v.place.id == s.id || (TripCalendar.km(v.place.lat, v.place.lng, s.lat, s.lng) < 0.25 && SearchNames.sameName(v.place.name, s.name))
        }.reduceOrNull { a, b -> if (Facts.newer(b, a)) b else a }?.let { out[s.id] = it }
        return out
    }
    /** How many different places a trip has planned. */
    fun planned(t: BuiltTrip): Int = t.spots.map { it.id }.toSet().size
    /** Every place a trip sent them to, each once. */
    fun sent(ts: List<BuiltTrip>, vs: List<Visit>): Int = ts.flatMap { t -> went(t, vs).values.map { Outlet.key(it.place) } }.toSet().size
}

// MARK: - The calendar on Trips, read again whenever they come back to it (TripDiary.swift)

object TripDiary {
    var access by mutableStateOf(CalendarReader.Access.ask)
        private set
    /** Null until it has been read. */
    var read by mutableStateOf<TripCalendar.Read?>(null)
        private set
    /** Trips it has a flight or a train for and Chili has no plan for, soonest first. */
    var offers by mutableStateOf<List<TripFound>>(emptyList())
        private set
    private const val NO = "trips.notThis"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val no: Set<String> get() = prefs.getStringSet(NO, null)?.toSet() ?: emptySet()
    private fun key(t: TripFound) = "${t.country} ${t.first}"
    fun find() {
        val r = read; val no = no; val had = BuiltTrips.coming
        offers = if (r == null) emptyList() else TripCalendar.ahead(r, Instant.now(), ZoneId.systemDefault()).filter { t ->
            key(t) !in no && TripRules.allows(t.country) && had.none { it.country == t.country && it.first <= (t.last ?: t.first) && it.last >= t.first }
        }
    }
    /** "Not now": not offered again. It can still be typed. */
    fun pass(t: TripFound) { prefs.edit().putStringSet(NO, no + key(t)).apply(); find() }
    fun forget() = prefs.edit().remove(NO).apply()
    /** Opening Trips, a trip, or coming back from Settings. */
    suspend fun look() {
        access = CalendarReader.tripAccess
        if (access != CalendarReader.Access.yes) { read = null; find(); return }
        val events = CalendarReader.tripEvents()
        read = TripCalendar.read(events, ZoneId.systemDefault(), BuiltTrips.all.flatMap { it.cities }); find()
    }
    /** What's in the calendar on each day of a trip. */
    fun on(t: BuiltTrip): Map<TripDay, List<TripFixed>> = read?.let { TripFit.live(t.days, it, TripPlaced.all, ZoneId.systemDefault()) } ?: emptyMap()
    /** What a trip doesn't know about yet: a table booked since, or something on top of a meal. */
    fun news(t: BuiltTrip): List<TripFit.News> = if (t.cancelled != null) emptyList() else read?.let { TripFit.news(t.days, it, TripPlaced.all, Instant.now(), ZoneId.systemDefault()) } ?: emptyList()
}
