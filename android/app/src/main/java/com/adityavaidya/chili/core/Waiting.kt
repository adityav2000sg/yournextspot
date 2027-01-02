package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.math.abs

/*
 * Waiting on you (WaitingInbox.swift): everything that wants an answer from you, as a list of questions, newest first.
 * Calendar bookings, imports to rate and logs without a name belong to other parts of the app: they fill the hooks here.
 */

private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

/** The places you stayed long enough for "How was it?", so Home can ask too. Taken back when you leave quickly, log the place, or say it wasn't a visit. */
object DwellLog {
    /** `at`: when the question is due, 45 minutes after you got there. */
    @Serializable data class Stay(val place: Place, @Serializable(with = InstantSerializer::class) val at: Instant)
    private const val key = "dwell-stays.v1"
    /** A stay older than this has gone stale. */
    private const val keep = 3 * 86_400L
    var stays by mutableStateOf(runCatching { Api.json.decodeFromString<List<Stay>>(prefs.getString(key, null) ?: "[]") }.getOrDefault(emptyList())); private set
    fun record(p: Place, at: Instant) { stays = listOf(Stay(p, at)) + stays.filter { it.place.id != p.id && Instant.now().epochSecond - it.at.epochSecond <= keep }; save() }
    fun remove(placeID: String) { if (stays.none { it.place.id == placeID }) return; stays = stays.filter { it.place.id != placeID }; save() }
    /** The ones whose question has come up, and not too long ago. */
    val due: List<Stay> get() { val now = Instant.now(); return stays.filter { it.at <= now && now.epochSecond - it.at.epochSecond < keep } }
    fun reset() { stays = emptyList(); save() }
    private fun save() { prefs.edit().putString(key, Api.json.encodeToString(stays)).apply() }
}

/** One thing waiting on you. */
class WaitingItem(val id: String, val kind: Kind, val date: Instant?) {
    sealed interface Kind {
        /** A meal to rate. `bookings` are the calendar events behind it. */
        class Rate(val place: Place, val date: Instant, val bookings: List<WaitingInbox.Booking>, val stayed: Boolean) : Kind
        class Invite(val outing: Outing) : Kind
        class Request(val friend: Friend) : Kind
        class Who(val question: WhoQuestion) : Kind
        class Imports(val places: List<Place>) : Kind
        class Trip(val trip: Social.Trip) : Kind
        /** Rated with no signal: only its name is missing. */
        class Unnamed(val log: WaitingInbox.Nameless) : Kind
        /** Calendar finds older than a week. */
        class Past(val past: WaitingInbox.Past) : Kind
        /** Something was added to this visit and Chili was closed before it was saved (FormDraft). */
        class Unfinished(val visit: Visit) : Kind
        /** A new log left half done the same way. */
        class Half(val log: com.adityavaidya.chili.app.log.HalfLog) : Kind
    }
    /** Answered with a cross or a tick. */
    val isQuestion get() = kind is Kind.Rate || kind is Kind.Invite || kind is Kind.Request || kind is Kind.Who
    /** You said yes, and the rating is still to come. */
    val confirmed: Boolean get() = when (kind) { is Kind.Rate -> id in WaitingAnswers.confirmed; is Kind.Invite -> kind.outing.accepted; else -> false }
}

object WaitingInbox {
    /** A calendar event at a place you know: CalendarWatch.Booking. */
    data class Booking(val id: String, val place: Place, val date: Instant, val title: String = "", /** "From your calendar “Personal (iCloud)”" */ val source: String? = null)
    /** Calendar finds older than a week: every day of them, newest first, and which calendars they're from. */
    class Past(val days: List<Pair<LocalDate, Experience>>, val source: String? = null)
    /** A verdict given where nothing could be looked up (UnnamedLog). */
    data class Nameless(val id: String, val rating: Rating, val date: Instant)

    // The calendar (CalendarWatch): bookings not logged yet, never ask again, logged, and looking again.
    var bookings: () -> List<Booking> = { emptyList() }
    /** The ones older than a week, together. */
    var past: () -> Past? = { null }
    var hideBooking: (Booking) -> Unit = {}
    var bookingDone: (Booking) -> Unit = {}
    var scan: suspend () -> Unit = {}
    /** Imported spots still to rate (RateQueue.places). */
    var imports: () -> List<Place> = { emptyList() }
    /** Opens them, one tap each (RateQueue). */
    var openImports: () -> Unit = {}
    /** Logs without a name, only once they can be looked up (UnnamedLogs.waiting while online), and naming one. */
    var unnamed: () -> List<Nameless> = { emptyList() }
    var openUnnamed: (Nameless) -> Unit = {}
    /** Logs a visit with only its verdict (Trips.quickRate, notify: false). */
    var quickRate: (Place, Rating, Instant) -> Visit = { p, r, at ->
        Visit(UUID.randomUUID().toString(), p, at, p.experience.moment(at), r).also { Store.log(it, null) }
    }

    /** Every pending item, in order: people, then this week's meals newest first, then your past, then those with no date. */
    fun items(): List<WaitingItem> {
        val invites = OutingStore.invites
        fun key(id: String, d: Instant) = id + "|" + DayText.day(d).atStartOfDay(ZoneId.systemDefault()).toEpochSecond()
        // A shared visit at the same place and day is the same meal: answering the invite logs it.
        val invited = invites.map { key(it.place.place.id, it.visitDate) }.toSet()
        class Meal(val place: Place, val date: Instant, val bookings: MutableList<Booking> = mutableListOf(), var stayed: Boolean = false)
        val meals = LinkedHashMap<String, Meal>(); val now = Instant.now()
        for (b in bookings()) {
            val k = key(b.place.id, b.date)
            if (b.date >= now || k in invited) continue
            meals.getOrPut(k) { Meal(b.place, b.date) }.bookings.add(b)
        }
        for (s in DwellLog.due) {
            if (Store.visits.any { it.place.id == s.place.id && abs(it.visitDate.epochSecond - s.at.epochSecond) < 36 * 3600 }) continue
            val k = key(s.place.id, s.at)
            if (k !in invited) meals.getOrPut(k) { Meal(s.place, s.at) }.stayed = true
        }
        val dated = meals.map { (k, m) -> WaitingItem("rate|$k", WaitingItem.Kind.Rate(m.place, m.date, m.bookings, m.stayed), m.date) to 0 } +
            invites.map { WaitingItem("invite|" + it.id, WaitingItem.Kind.Invite(it), it.visitDate) to 1 }
        val all = dated.sortedWith(compareByDescending<Pair<WaitingItem, Int>> { DayText.day(it.first.date!!) }.thenBy { it.second }.thenByDescending { it.first.date }).map { it.first }
        // The ones you said yes to on another day and never rated wait below the questions. Nothing moves while you're looking.
        fun putOff(i: WaitingItem) = i.confirmed && i.id !in WaitingAnswers.kept
        val (people, meal) = all.partition { it.kind is WaitingItem.Kind.Invite }
        val out = people.filter { !putOff(it) }.toMutableList()
        Store.incoming.mapTo(out) { WaitingItem("friend|" + it.id, WaitingItem.Kind.Request(it), null) }
        OutingStore.who.mapTo(out) { WaitingItem("who|" + it.id, WaitingItem.Kind.Who(it), null) }
        out += meal.filter { !putOff(it) }
        out += (people + meal).filter(::putOff)
        past()?.takeIf { it.days.isNotEmpty() }?.let { p -> out.add(WaitingItem("past", WaitingItem.Kind.Past(p), p.days[0].first.atStartOfDay(ZoneId.systemDefault()).toInstant())) }
        imports().let { if (it.isNotEmpty()) out.add(WaitingItem("imports", WaitingItem.Kind.Imports(it), null)) }
        Social.trip?.let { out.add(WaitingItem("trip|" + it.city, WaitingItem.Kind.Trip(it), null)) }
        out.addAll(0, unnamed().map { WaitingItem("unnamed|" + it.id, WaitingItem.Kind.Unnamed(it), it.date) })
        // First: it's half done, and nothing else in Chili says so.
        val half = com.adityavaidya.chili.app.log.FormDrafts.unfinished; val new = com.adityavaidya.chili.app.log.FormDrafts.halfLogs
        if (half.isNotEmpty()) out.addAll(0, Store.visits.filter { it.id in half }.map { WaitingItem("unfinished|" + it.id, WaitingItem.Kind.Unfinished(it), it.visitDate) })
        if (new.isNotEmpty()) {
            // The booking or the stay it began from isn't asked about as well.
            out.removeAll { i -> val k = i.kind; k is WaitingItem.Kind.Rate && new.any { it.place.id == k.place.id && DayText.day(it.date) == DayText.day(k.date) } }
            out.addAll(0, new.map { WaitingItem("half|" + it.key, WaitingItem.Kind.Half(it), it.date) })
        }
        // Just rated: still in its place for a few seconds.
        WaitingAnswers.saved?.let { s -> if (out.none { it.id == s.item.id }) out.add(minOf(s.index, out.size), s.item) }
        return out
    }

    /** `--es pending N`, in demo mode: last night at the first Hit list spot, then a stay two days ago and calendar finds further back. */
    fun seedDemo(n: Int) {
        if (!AppConfig.demo || n <= 0) return
        fun at(daysAgo: Long, h: Int, m: Int) = LocalDate.now().minusDays(daysAgo).atTime(h, m).atZone(ZoneId.systemDefault()).toInstant()
        val shared = OutingStore.invites.map { it.place.name.lowercase() }.toSet()
        val spots = Store.wantToGo.filter { it.name.lowercase() !in shared }; val first = spots.firstOrNull() ?: return
        val made = mutableListOf(Booking("demo-last-night", first, at(1, 20, 0), "Dinner", L("From your calendar “%@”", "Personal (iCloud)"))); var days = 3L
        val stay = mutableListOf(DwellLog.Stay(first, at(1, 20, 45)))
        spots.drop(1).take((n - 2).coerceAtLeast(0)).forEachIndexed { i, p ->
            if (i == 0) stay.add(DwellLog.Stay(p, at(2, 13, 45))) else { made.add(Booking("demo-pending-$i", p, at(days, 19, 30), "Dinner", L("From your calendar “%@”", "Work (Google)"))); days += 2 }
        }
        val hidden = mutableStateOf(setOf<String>())
        val week = Instant.now().minusSeconds(7 * 86_400)
        bookings = { made.filter { it.id !in hidden.value && it.date > week } }
        past = { Past(made.filter { it.date <= week }.sortedByDescending { it.date }.map { DayText.day(it.date) to it.place.experience }) }
        hideBooking = { hidden.value += it.id }; bookingDone = hideBooking
        stay.reversed().forEach { DwellLog.record(it.place, it.at) }
    }
}

/** Where each question stands between the tick and the rating. */
object WaitingAnswers {
    private const val key = "waiting-confirmed.v1"
    class Saved(val item: WaitingItem, val index: Int, val rating: Rating, val visitID: String)
    /** Just ticked: the verdicts are showing under the row. */
    var rating by mutableStateOf(setOf<String>()); private set
    /** Ticked since the app opened: these keep their place in the list. */
    var kept by mutableStateOf(setOf<String>()); private set
    /** Just crossed out: a few seconds to take it back. */
    var leaving by mutableStateOf(setOf<String>()); private set
    /** Calendar meals and stays you said yes to and haven't rated. A friend's visit keeps this on the server. */
    var confirmed by mutableStateOf(prefs.getString(key, null)?.split("\n")?.filter { it.isNotEmpty() } ?: emptyList()); private set
    /** Rated a moment ago: the row stays a little longer, with a way into the full card. */
    var saved by mutableStateOf<Saved?>(null); private set
    private var savedTimer: Job? = null
    private val timers = HashMap<String, Job>()

    /** Going on to the next one: nothing waits on the row you've just finished. */
    fun openRating(i: WaitingItem) { clearSaved(); rating = rating + i.id }
    fun closeRating(i: WaitingItem) { rating = rating - i.id }
    fun keep(id: String) { kept = kept + id }
    fun confirm(i: WaitingItem) = confirm(listOf(i.id))
    fun confirm(ids: List<String>) { val new = ids - confirmed.toSet(); if (new.isEmpty()) return; confirmed = (confirmed + new).takeLast(200); prefs.edit().putString(key, confirmed.joinToString("\n")).apply() }
    fun hold(s: Saved) { savedTimer?.cancel(); saved = s; savedTimer = Store.scope.launch { delay(6000); saved = null } }
    fun clearSaved() { savedTimer?.cancel(); saved = null }
    /** Crossed out: the row stays with Undo on it, then `final` runs. */
    fun cross(i: WaitingItem, final: () -> Unit) {
        clearSaved(); leaving = leaving + i.id; timers[i.id]?.cancel()
        timers[i.id] = Store.scope.launch { delay(4000); final(); leaving = leaving - i.id; timers.remove(i.id) }
    }
    fun undo(i: WaitingItem) { timers.remove(i.id)?.cancel(); leaving = leaving - i.id }
    /** Sign-out: these were the last person's answers, and nothing of theirs may still be on its way. */
    fun reset() {
        timers.values.forEach { it.cancel() }; timers.clear(); clearSaved()
        rating = emptySet(); kept = emptySet(); leaving = emptySet(); confirmed = emptyList(); prefs.edit().remove(key).apply()
    }
}
