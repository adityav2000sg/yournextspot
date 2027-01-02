package com.adityavaidya.chili.app.nudges

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale

/*
 * Notify.swift, NudgeRules.swift and Nudges.swift: when Chili may write, what it has sent, and the facts behind each line.
 * The words are in core/Say.kt.
 */

internal val defaults get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
private fun now() = System.currentTimeMillis()
private const val day = 86_400_000L

/** Every kind of notification, each with its own switch in Profile > Notifications. */
enum class NotifyKind(val raw: String) {
    arrival("arrival"), walkPast("walkPast"), favourites("favourites"), table("table"), howWasIt("howWasIt"),
    friends("friends"), recap("recap"), share("share"), lastCall("lastCall");

    val title: String get() = when (this) {
        arrival -> L("Landing somewhere new"); walkPast -> L("Walking past your hit list"); favourites -> L("Old favourites when you're away")
        table -> L("Before a table"); howWasIt -> L("How was it?"); friends -> L("Friends"); recap -> L("Your best of the month")
        share -> L("Worth sharing"); lastCall -> L("Hot Takes last call")
    }
    val detail: String get() = when (this) {
        arrival -> L("Your spots and your friends' picks when you land in another city.")
        walkPast -> L("A heads-up when you're steps from a spot you saved.")
        favourites -> L("Places you loved, when you're back in their city after a while.")
        table -> L("Two hours before a booking in your calendar, when you've been before or a friend left a note.")
        howWasIt -> L("A nudge to rate a spot after you've been: after Directions, a booking in your calendar, or a visit (with Smart nudges on).")
        friends -> L("Requests, yeses, a friend raving about somewhere you haven't been, and spots you both want.")
        recap -> L("On the 1st: the place you loved most last month.")
        share -> L("Once a week at most: a place you loved, its card ready to send. Never one you kept to yourself.")
        lastCall -> L("30 December: your Hot Takes go away on the 31st.")
    }
}

/** The alerts inside Friends, each with its own switch. The server keeps to them (PUT /me/push, `kinds`). */
enum class FriendAlert(val raw: String) {
    requests("requests"), messages("messages"), likes("likes"), comments("comments"), showdowns("showdowns"), lists("lists");
    val title: String get() = when (this) {
        requests -> L("Friend requests"); messages -> L("Messages"); likes -> L("Likes"); comments -> L("Comments")
        showdowns -> L("Showdown invites"); lists -> L("Shared lists")
    }
    val on: Boolean get() = defaults.getBoolean("notify-friends-$raw", true)
    fun set(on: Boolean) = defaults.edit().putBoolean("notify-friends-$raw", on).apply()
}

object Notify {
    fun enabled(k: NotifyKind): Boolean = defaults.getBoolean("notify-" + k.raw, true)
    fun set(k: NotifyKind, on: Boolean) = defaults.edit().putBoolean("notify-" + k.raw, on).apply()

    private fun hour(at: Long) = ZonedDateTime.ofInstant(Instant.ofEpochMilli(at), ZoneId.systemDefault()).hour
    /** Quiet from 10pm to 8am. */
    fun quiet(at: Long = now()): Boolean { val h = hour(at); return h >= 22 || h < 8 }

    /** One a day at most (one a week for Chili's own ideas), never at night, and only kinds you've left on. "How was it?" is exempt
     *  from the daily limit and the quiet hours. A friend request skips the daily limit too, but keeps to the quiet hours. */
    fun mayPost(k: NotifyKind, at: Long = now(), request: Boolean = false): Boolean {
        if (!NudgeBook.may(k, at)) return false
        if (k == NotifyKind.howWasIt) return true
        if (quiet(at)) return false
        if (request) return true
        val last = defaults.getLong("notify-last", 0)
        if (last > 0 && sameDay(last, at)) return false
        return true
    }

    fun didPost(k: NotifyKind, at: Long = now()) { if (k != NotifyKind.howWasIt) defaults.edit().putLong("notify-last", at).apply() }

    /** The next 8am, for things that happen in the middle of the night. */
    fun nextMorning(after: Long = now()): Long {
        val z = ZonedDateTime.ofInstant(Instant.ofEpochMilli(after), ZoneId.systemDefault())
        val today8 = z.withHour(8).withMinute(5).withSecond(0).withNano(0)
        return (if (today8.toInstant().toEpochMilli() > after) today8 else today8.plusDays(1)).toInstant().toEpochMilli()
    }

    val allowed: Boolean get() = AlertLine.allowed

    internal fun sameDay(a: Long, b: Long) = day(a) == day(b)
    internal fun day(at: Long): LocalDate = Instant.ofEpochMilli(at).atZone(ZoneId.systemDefault()).toLocalDate()
}

// MARK: - When Chili may write (NudgeRules.swift)

/** One notification Chili planned or sent. */
@Serializable
data class NudgeNote(val id: String, val kind: String, val place: String? = null, val at: Long, val opened: Boolean = false, val logged: Boolean = false, val counted: Boolean = false)

object NudgeRules {
    /** Chili's own ideas: one a week between them. Everything else follows something you or a friend did. */
    val own = setOf("walkPast", "favourites", "share", "recap")
    const val week = 7 * day
    /** Left alone this many times in a row, a kind goes quiet: asking how it was sooner than the rest. */
    fun patience(kind: String) = if (kind == "howWasIt") 2 else 3
    const val rest = 60 * day
    const val settle = day

    fun room(notes: List<NudgeNote>, kind: String, at: Long, skip: String? = null): Boolean {
        if (kind !in own) return true
        return notes.none { it.kind in own && it.id != skip && it.at <= at && at - it.at < week }
    }

    fun crowded(notes: List<NudgeNote>, kind: String, at: Long, by: String, now: Long): List<NudgeNote> {
        if (kind !in own) return emptyList()
        return notes.filter { it.kind in own && it.place != null && it.id != by && it.at > now && it.at >= at && it.at - at < week }
    }

    fun adding(n: NudgeNote, notes: List<NudgeNote>, now: Long): List<NudgeNote> =
        notes.filter { it.id != n.id || (it.at <= now && (n.at > now || now - it.at > 3_600_000)) } + n

    fun resting(notes: List<NudgeNote>, kind: String, now: Long): Boolean {
        val p = patience(kind)
        val past = notes.filter { it.kind == kind && now - it.at >= settle }.sortedByDescending { it.at }.take(p)
        val newest = past.firstOrNull() ?: return false
        if (past.size != p || now - newest.at >= rest) return false
        return past.all { !it.opened && !it.logged }
    }

    fun log(notes: List<NudgeNote>, place: String, now: Long): Pair<List<NudgeNote>, List<String>> {
        val worked = mutableListOf<String>()
        val out = notes.map { n ->
            if (n.at > now || n.logged) n
            else if (n.place == place && now - n.at < 2 * day) { worked += n.kind; n.copy(logged = true) }
            else if (n.kind == "howWasIt") n.copy(logged = true) else n
        }
        return out to worked
    }
}

// MARK: - What Chili has sent, and whether it helped (Nudges.swift)

object NudgeBook {
    private const val key = "nudge-book"
    enum class Did { sent, opened, logged, off }

    var notes: List<NudgeNote>
        get() = defaults.getString(key, null)?.let { runCatching { Api.json.decodeFromString(ListSerializer(NudgeNote.serializer()), it) }.getOrNull() } ?: emptyList()
        private set(v) { defaults.edit().putString(key, Api.json.encodeToString(ListSerializer(NudgeNote.serializer()), v.sortedBy { it.at }.takeLast(80))).apply() }

    /** Left on, not resting after being left alone, and inside one a week for Chili's own ideas. */
    fun may(k: NotifyKind, at: Long = now(), skip: String? = null): Boolean =
        Notify.enabled(k) && !NudgeRules.resting(notes, k.raw, now()) && NudgeRules.room(notes, k.raw, at, skip)

    fun add(id: String, k: NotifyKind, place: String? = null, at: Long = now()) {
        val n = now(); val crowded = NudgeRules.crowded(notes, k.raw, at, id, n)
        notes = NudgeRules.adding(NudgeNote(id, k.raw, place, at), notes, n)
        takeBack(crowded)
    }

    /** Taken back before it arrived. */
    fun remove(id: String) { val all = notes; val left = all.filter { it.id != id || it.at <= now() }; if (left.size != all.size) notes = left }

    /** Switched off: what was already planned doesn't come either. */
    fun off(k: NotifyKind) { count(k.raw, Did.off); takeBack(notes.filter { it.kind == k.raw && it.at > now() }) }

    private fun takeBack(planned: List<NudgeNote>) {
        if (planned.isEmpty()) return
        AlertLine.remove(planned.map { it.id })
        val ids = planned.map { it.id }.toSet()
        notes = notes.filter { it.id !in ids || it.at <= now() }
    }

    fun opened(id: String) {
        val all = notes.toMutableList()
        val i = all.indexOfLast { it.id == id && it.at <= now() + 60_000 }
        if (i < 0 || all[i].opened) return
        all[i] = all[i].copy(opened = true); notes = all
        count(all[i].kind, Did.opened)
    }

    fun logged(p: Place) { val (n, worked) = NudgeRules.log(notes, p.id, now()); notes = n; worked.forEach { count(it, Did.logged) } }

    /** The ones that have arrived since the last look are counted as sent. */
    fun settle() {
        if (!Notify.allowed) { notes = notes.filter { it.counted || it.at > now() }; return }
        val new = mutableListOf<String>()
        val all = notes.map { if (!it.counted && it.at <= now()) { new += it.kind; it.copy(counted = true) } else it }
        if (new.isEmpty()) return
        notes = all; new.forEach { count(it, Did.sent) }
    }

    /** Only the kind of note and what came of it: never who, which place or where. Nothing waits for it and nothing shows if it fails. */
    fun count(kind: String, did: Did) {
        if (AppConfig.demo || Api.token == null) return
        Store.scope.launch { runCatching { Api.send("POST", "/nudges", buildJsonObject { put("kind", kind); put("did", did.name) }) } }
    }

    /** Sign-out: the next person's list starts empty. */
    fun reset() { defaults.edit().remove(key).remove(HitSince.key).remove(TableTonight.key).apply() }
}

/** When you saved a place yourself, on this phone. */
object HitSince {
    const val key = "hit-since"
    private val all: Map<String, Long> get() = defaults.getString(key, null)?.let { runCatching { Api.json.decodeFromString(MapSerializer(String.serializer(), Long.serializer()), it) }.getOrNull() } ?: emptyMap()
    fun set(ids: List<String>, on: Boolean) {
        val d = all.toMutableMap()
        for (id in ids) if (on) d[id] = d[id] ?: now() else d.remove(id)
        defaults.edit().putString(key, Api.json.encodeToString(MapSerializer(String.serializer(), Long.serializer()), d)).apply()
    }
    /** "August", or null when it's not known or it was this month. */
    fun month(id: String): String? {
        val on = all[id] ?: return null
        val d = Notify.day(on); val t = LocalDate.now()
        if (d.year == t.year && d.month == t.month) return null
        return Said.month(on)
    }
}

/** Facts out of what Chili has, in the shape Say wants them. */
object Said {
    fun month(at: Long): String {
        val d = Notify.day(at); val loc = Locale.getDefault()
        return if (d.year == LocalDate.now().year) DateTimeFormatter.ofPattern("LLLL", loc).format(d) else DateTimeFormatter.ofPattern("LLLL yyyy", loc).format(d)
    }
    fun kind(e: Experience): Say.Kind = when (e) { Experience.Restaurant -> Say.Kind.restaurant; Experience.Coffee -> Say.Kind.cafe; Experience.Bar -> Say.Kind.bar }

    /** Your last visit there that isn't Just me: a lock screen isn't private. */
    fun last(p: Place): Say.Last? = Store.visits.filter { !it.isJustMe && Outlet.key(it.place) == Outlet.key(p) }
        .reduceOrNull { a, b -> if (Facts.newer(b, a)) b else a }?.let { last(it) }
    fun last(v: Visit) = Say.Last(month(v.visitDate.toEpochMilli()), with(v), star(v), v.rating.word)

    /** Somewhere you'd go back to, by your last visit to each, leaving out Just me and anywhere that has shut. */
    fun loved(visits: List<Visit>): List<Visit> {
        val last = HashMap<String, Visit>()
        for (v in visits) if (!v.isJustMe) { val k = Outlet.key(v.place); if (last[k]?.let { Facts.newer(v, it) } != false) last[k] = v }
        return last.values.filter { it.rating.raw >= Rating.GoBack.raw && !ClosedPlaces.isClosed(it.place) }
            .sortedWith { a, b -> if (a.rating != b.rating) b.rating.raw - a.rating.raw else if (Facts.newer(a, b)) -1 else 1 }
    }

    /** The one person you were with. More than one, or nobody: no name. */
    fun with(v: Visit): String? = if (v.with.size == 1) FirstName.of(v.with[0]).ifEmpty { v.with[0] } else null
    fun star(v: Visit): String? = v.orderItems.firstOrNull { it.star }?.name?.trim()?.takeIf { it.isNotEmpty() && it.length <= 40 }

    /** Friends who've been, newest first: only visits this person can already open. */
    fun friends(p: Place): List<FriendVisit> =
        FriendVisit.latest(Store.friendVisits.filter { it.sealed != true && it.friend.id !in Store.hiddenPeople && Outlet.key(it.place) == Outlet.key(p) })
    fun names(p: Place): List<String> = friends(p).map { FirstName.of(it.friend.name) }

    /** What a friend who'd go back wrote about it. */
    fun note(p: Place): Say.Quote? = friends(p).filter { it.rating.raw >= Rating.GoBack.raw }.firstNotNullOfOrNull { note(it) }
    fun note(v: FriendVisit): Say.Quote? = Say.Quote(FirstName.of(v.friend.name), v.note)
}

private fun placeInfo(p: Place): String = Api.json.encodeToString(p)

// MARK: - "How was it?" after Directions (TripActivity.swift)

object TripNudge {
    fun schedule(title: String, body: String, place: Place, afterMs: Long) {
        AlertLine.add(AlertNote("nudge-" + place.id, title, body, "nudges", AlertLine.rateCategory,
            info = mapOf("placeID" to place.id, "place" to placeInfo(place)), at = now() + maxOf(60_000L, afterMs)))
    }
    fun cancel(placeId: String) = AlertLine.remove(listOf("nudge-$placeId"))
}

// MARK: - The morning after a booking

/** A booking you haven't logged by the next morning: "How was X last night?" at 9:30, opening the log on the booking's date. */
object MorningAfter {
    fun schedule(place: Place, booked: Instant, ended: Instant, booking: String, chat: String? = null) {
        val id = "morning-" + place.id
        if (!NudgeBook.may(NotifyKind.howWasIt)) return
        val z = ZoneId.systemDefault()
        val whenAt = ended.atZone(z).toLocalDate().plusDays(1).atTime(9, 30).atZone(z).toInstant().toEpochMilli()
        if (whenAt <= now()) return
        val hour = booked.atZone(z).hour
        val line = Say.howWas(place.name, if (hour >= 17) Say.Ago.lastNight else if (hour >= 11) Say.Ago.yesterday else Say.Ago.yesterdayMorning, Said.names(place))
        val info = mutableMapOf("kind" to "calendar", "place" to placeInfo(place), "date" to booked.epochSecond.toString(), "booking" to booking)
        // Planned in a chat: a tap opens that chat, where the question already has whoever went on it.
        chat?.let { info["chat"] = it }
        AlertLine.add(AlertNote(id, line.title, line.body, "nudges", AlertLine.rateCategory, info = info, at = whenAt))
        NudgeBook.add(id, NotifyKind.howWasIt, place.id, whenAt)
    }
    fun cancel(placeId: String) { AlertLine.remove(listOf("morning-$placeId")); NudgeBook.remove("morning-$placeId") }
}

// MARK: - Two hours before a table in your calendar

/** Only when there's something to add to what your calendar says: what you had last time, or a friend's note. */
object TableTonight {
    private const val prefix = "table-"
    private const val ahead = 2 * 3_600_000L
    const val key = "tables-ahead"
    @Serializable private data class Table(val id: String, val place: Place, val start: Long, val end: Long)
    private var tables: List<Table>
        get() = defaults.getString(key, null)?.let { runCatching { Api.json.decodeFromString(ListSerializer(Table.serializer()), it) }.getOrNull() } ?: emptyList()
        set(v) { defaults.edit().putString(key, Api.json.encodeToString(ListSerializer(Table.serializer()), v)).apply() }

    /** The ones still to come. */
    val coming: List<Pair<Place, Instant>> get() = tables.filter { it.start > now() }.map { it.place to Instant.ofEpochMilli(it.start) }

    fun plan(p: Place, booking: String, start: Instant, end: Instant) {
        if (start.toEpochMilli() <= now()) return
        val was = tables.firstOrNull { it.id == booking }
        val t = Table(booking, p, start.toEpochMilli(), end.toEpochMilli())
        tables = tables.filter { it.id != booking } + t
        schedule(t)
        // Moved: "How was it?" moves with it.
        if (was != null && (was.start != t.start || was.end != t.end)) ask(p, booking, start, end)
    }

    /** "How was it?", once: an hour after it ends, or the next morning when that's late. */
    fun ask(p: Place, booking: String, start: Instant, end: Instant) {
        unask(p.id)
        val at = end.toEpochMilli() + 3_600_000
        if (Notify.quiet(at)) { MorningAfter.schedule(p, start, end, booking); return }
        if (!NudgeBook.may(NotifyKind.howWasIt)) return
        val line = Say.howWas(p.name, friends = Said.names(p))
        NudgeBook.add("nudge-" + p.id, NotifyKind.howWasIt, p.id, at)
        TripNudge.schedule(line.title, line.body, p, at - now())
    }
    private fun unask(place: String) { TripNudge.cancel(place); NudgeBook.remove("nudge-$place"); MorningAfter.cancel(place) }

    /** You're leaving Chili: new facts are used. */
    fun refresh() = tables.filter { it.start > now() }.forEach(::schedule)

    /** The bookings still in the calendar after a whole look through it. */
    fun keep(ids: Set<String>) { for (t in tables) if (t.id !in ids || t.start <= now()) drop(t) }

    private fun drop(t: Table) {
        tables = tables.filter { it.id != t.id }
        if (t.start <= now()) return
        AlertLine.remove(listOf(prefix + t.id)); NudgeBook.remove(prefix + t.id)
        // Cancelled: nobody went, so nobody's asked, unless there's another table there.
        if (tables.none { it.place.id == t.place.id }) unask(t.place.id)
    }

    private fun schedule(t: Table) {
        val id = prefix + t.id
        AlertLine.remove(listOf(id)); NudgeBook.remove(id)
        val at = t.start - ahead
        if (at <= now() || Notify.quiet(at) || !NudgeBook.may(NotifyKind.table) || ClosedPlaces.isClosed(t.place)) return
        val start = Instant.ofEpochMilli(t.start)
        val line = Say.table(t.place.name, DayText.time(start), start.atZone(ZoneId.systemDefault()).hour >= 17, Said.last(t.place), Said.note(t.place)) ?: return
        AlertLine.add(AlertNote(id, line.title, line.body, "plans", info = mapOf("kind" to "place", "place" to placeInfo(t.place)), at = at))
        NudgeBook.add(id, NotifyKind.table, t.place.id, at)
    }
}

// MARK: - Settled somewhere (WaitingInbox.swift's DwellLog)

/** Places you seem to have gone into, so Home can ask too once the question is due. */
object DwellLog {
    @Serializable data class Stay(val place: Place, val at: Long)
    private const val key = "dwell-stays.v1"
    private const val keep = 3 * day
    var stays: List<Stay>
        get() = defaults.getString(key, null)?.let { runCatching { Api.json.decodeFromString(ListSerializer(Stay.serializer()), it) }.getOrNull() } ?: emptyList()
        private set(v) { defaults.edit().putString(key, Api.json.encodeToString(ListSerializer(Stay.serializer()), v)).apply() }
    fun record(p: Place, at: Long) { stays = listOf(Stay(p, at)) + stays.filter { it.place.id != p.id && now() - it.at <= keep } }
    fun remove(placeId: String) { if (stays.any { it.place.id == placeId }) stays = stays.filter { it.place.id != placeId } }
    /** The ones whose question has come up, and not too long ago. */
    val due: List<Stay> get() = stays.filter { it.at <= now() && now() - it.at < keep }
}

// MARK: - The notes about one place (NotificationArt.swift)

object NudgeNotes {
    private fun minutes(metres: Double?) = metres?.let { maxOf(1, Math.round(it / 80).toInt()) }

    fun postWalkPast(p: Place, metres: Double?) {
        val line = Say.nearby(p.name, minutes(metres), HitSince.month(p.id), Said.note(p))
        AlertLine.add(AlertNote("walk-" + p.id, line.title, line.body, "walk-past", AlertLine.walkCategory,
            subtitle = listOfNotNull(p.realCuisine, p.area.ifEmpty { null }).joinToString(" · "),
            info = mapOf("kind" to "walk", "placeID" to p.id, "place" to placeInfo(p))))
        NudgeBook.add("walk-" + p.id, NotifyKind.walkPast, p.id)
    }

    /** An old favourite, when you're back in its city after a long while. */
    fun postFavourite(p: Place, last: Visit, metres: Double?) {
        val line = Say.favourite(p.name, minutes(metres), Said.last(last))
        AlertLine.add(AlertNote("walk-" + p.id, line.title, line.body, "walk-past", AlertLine.walkCategory, subtitle = p.area,
            info = mapOf("kind" to "walk", "placeID" to p.id, "place" to placeInfo(p))))
        NudgeBook.add("walk-" + p.id, NotifyKind.favourites, p.id)
    }

    /** Still there 45 minutes later: you probably went in. Taken back if you leave sooner or log it. */
    fun scheduleDwell(p: Place, afterMs: Long = 45 * 60_000L) {
        val at = now() + maxOf(60_000L, afterMs)
        // Home asks too, in "Waiting on you", once the question is due.
        DwellLog.record(p, at)
        if (!NudgeBook.may(NotifyKind.howWasIt)) return
        val line = Say.howWas(p.name, friends = Said.names(p))
        AlertLine.add(AlertNote("dwell-" + p.id, line.title, line.body, "nudges", AlertLine.rateCategory,
            info = mapOf("placeID" to p.id, "place" to placeInfo(p)), at = at))
        NudgeBook.add("dwell-" + p.id, NotifyKind.howWasIt, p.id, at)
    }

    fun cancelDwell(placeId: String) { DwellLog.remove(placeId); AlertLine.remove(listOf("dwell-$placeId")); NudgeBook.remove("dwell-$placeId") }
}

// MARK: - Your month, rated (scheduled for the 1st at 10am)

object MonthRecap {
    /** Set again every time you leave the app, so it always carries this month's final numbers. */
    fun schedule(visits: List<Visit>) {
        if (AppConfig.demo) return
        val z = ZoneId.systemDefault()
        val start = LocalDate.now().withDayOfMonth(1)
        val next = start.plusMonths(1)
        val id = "chili-recap-${start.year}-${start.monthValue}"
        AlertLine.remove(listOf(id)); NudgeBook.remove(id)
        if (!Notify.enabled(NotifyKind.recap)) return
        val inMonth = visits.filter { val d = it.visitDate.atZone(z).toLocalDate(); d >= start && d < next }
        // On 1 December the month note makes way for the year's Hot Takes, once there's a year worth recapping.
        val yearSpots = Facts.spots(visits.filter { it.visitDate.atZone(z).year == start.year }).size
        val hotTakes = start.monthValue == 11 && yearSpots >= 3
        if (inMonth.isEmpty() && !hotTakes) return
        var title = ""; var body = ""
        val best = Said.loved(inMonth).firstOrNull()
        // December makes way for the New Year note the server sends that morning.
        if (best != null && start.monthValue != 12) {
            val l = Say.month(DateTimeFormatter.ofPattern("LLLL", Locale.getDefault()).format(start), best.place.name, DayText.text(best.visitDate, "dMMMM"),
                Said.with(best), Facts.spots(inMonth).size)
            title = l.title; body = l.body
        }
        if (hotTakes) { title = L("Your %@ are ready", L("Your %@ Hot Takes", "${start.year}")); body = L("You went to %lld spots this year.", yearSpots) }
        if (title.isEmpty()) return
        val at = next.atTime(10, 0).atZone(z).toInstant().toEpochMilli()
        if (!hotTakes && !NudgeBook.may(NotifyKind.recap, at)) return
        NudgeBook.add(id, NotifyKind.recap, if (hotTakes) null else best?.place?.id, at)
        AlertLine.add(AlertNote(id, title, body, "recap", info = mapOf("kind" to "recap"), at = at))
    }
}
