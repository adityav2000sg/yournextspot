package com.adityavaidya.chili.app.ask

import com.adityavaidya.chili.app.ask.AskFilters.Intent
import com.adityavaidya.chili.app.past.PastMap
import com.adityavaidya.chili.app.tables.*
import com.adityavaidya.chili.app.trips.TripAsk
import com.adityavaidya.chili.app.trips.TripDay
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/* Ask Chili: "book Zuma for 4 tomorrow at 7" (AskBook.swift). */

/** What a booking already knows while Ask waits for the place. */
internal data class BookingNote(val want: TableWant, val also: String, val step: TableTalk.Step = TableTalk.Step.details)

/** The phone's own reading, in the shape the server gives. */
internal fun filters(b: BookingAsk, guess: AskFilters): AskFilters {
    val day = b.want.day?.toString() ?: ""
    // "in Rome" isn't part of a name, and a name that is only the city isn't one.
    val place = if (guess.where.isNotEmpty() && AskDiary.fold(b.place) == AskDiary.fold(guess.where)) "" else b.place
    return AskFilters(intent = Intent.book, booking = b.what.name, place = place, where = guess.where, kind = guess.kind, dishes = guess.dishes, from = day, to = day, time = b.want.clock, party = b.want.party)
}

/** Without the server, a bare answer to what Ask just asked, or a small change to the table on screen. */
internal fun AskTalk.heard(q: String, f: AskFilters): AskFilters {
    if (f.intent == Intent.safety || f.intent == Intent.book) return f
    val words = q.split(" ").count { it.isNotEmpty() }
    if (halfTable != null && words <= 6) return AskFilters(intent = Intent.book, booking = "new", place = BookingAsk.name(" " + q.replaceFirstChar { it.lowercase() }).ifEmpty { q.trim { !it.isLetterOrDigit() } })
    if (before?.table == null || words > 8) return f
    val rest = BookingAsk.Rest(" $q "); val m = BookingAsk.clock(rest); val n = BookingAsk.party(rest); val d = TripAsk.read(rest.s, TripDay.today).first
    if (m == null && n == 0 && d == null) return f
    return AskFilters(intent = Intent.book, booking = "new", time = TableWant(minutes = m).clock, party = n, from = d?.toString() ?: "")
}

internal suspend fun AskTalk.book(f: AskFilters, q: String, guessed: Boolean): AskReply {
    val want = TableWant(TableWant.day(f.from), f.time?.let(TableWant::minutes), f.party); val also = Facts.andList(f.diets); val half = halfTable
    halfTable = null
    if (f.booking in listOf("show", "cancel", "change")) return mine(f, want)
    // Still about the table on screen.
    val on = before; val t = on?.table
    if (t != null && (f.place.isEmpty() && f.dishes.isEmpty() && f.where.isEmpty() || AskDiary.sameName(t.place.name, f.place))) {
        // The server sends the whole of it again: only what's different from what it knew was said now.
        t.hear(changed(want)); if (also.isNotEmpty()) t.also = also
        return reply(t)
    }
    var note = BookingNote(want, also)
    if (half != null) note = BookingNote(TableWant(want.day ?: half.want.day, want.minutes ?: half.want.minutes, if (want.party > 0) want.party else half.want.party), also.ifEmpty { half.also })
    // "Book a table" under places for a New Year's dinner for two: that's the night, and that's how many.
    val was = asked
    if (half == null && was?.intent == Intent.places && on != null && (f.place.isEmpty() || on.picks.any { AskDiary.sameName(it.place.name, f.place) })) {
        val known = plan(was); note = note.copy(want = TableWant(note.want.day ?: known.day, note.want.minutes, if (note.want.party > 0) note.want.party else known.party))
    }
    if (f.place.isEmpty()) {
        val plain = f.dishes.isEmpty() && f.cuisines.isEmpty() && f.where.isEmpty() && f.vibes.isEmpty() && f.kind == "any"
        // "Book it": the one thing on screen, or which of them.
        if (on != null && (meansThose(f) || plain)) {
            if (on.visit != null && on.choices.isEmpty()) return start(on.visit.place, note)
            val there = on.picks.filter { it.onMaps }.map { it.place }
            if (there.size == 1) return start(there[0], note)
            if (there.size > 1) return which(there.map { it to it.subtitle }, note)
        }
        // "Book somewhere quiet for sushi on Friday": places with a vote behind them, then which one.
        if (!plain) {
            val found = places(f.copy(intent = Intent.places, booking = null, time = null), q, guessed = guessed); val there = found.picks.filter { it.onMaps }
            return if (there.isEmpty()) found else which(there.map { it.place to it.spot.vote.line }, note)
        }
        halfTable = note
        return AskReply(AskPose.Declining(AskForm.Question), L("Where shall I book?"), listOf(L("Name the place. If there are a few, add the area or the city.")))
    }
    // On the map only: looking a place up needs a signal, and so does their page.
    if (!Connectivity.online) return AskReply(AskPose.Declining(AskForm.Drop), L("You're offline."), listOf(L("Booking needs a signal. Ask me again when you have one.")))
    val there = named(f.place, f.where)
    if (there.isEmpty()) { halfTable = note; return AskReply(AskPose.Declining(AskForm.Question), L("I can't find %@.", f.place), listOf(L("Check the name, or add the city it's in."))) }
    return if (there.size == 1) start(there[0], note) else which(there.map { it to it.subtitle }, note)
}

/** The one night the places on screen are for, if there is one, and how many are going. */
private fun plan(f: AskFilters): TableWant {
    val today = TripDay.today
    var day = if (f.to.isEmpty() || f.to == f.from) TableWant.day(f.from) else null
    if (day == null && f.from.isEmpty() && today.m == 12 && f.occasion == AskGuess.NEW_YEAR) day = TripDay(today.y, 12, 31)
    return TableWant(day?.takeIf { it >= today }, null, f.party)
}
/** What they said now, without what the table on screen already knew. */
private fun AskTalk.changed(w: TableWant): TableWant { val was = lastTable ?: return w; return TableWant(w.day.takeIf { it != was.day }, w.minutes.takeIf { it != was.minutes }, if (w.party == was.party) 0 else w.party) }
private fun AskTalk.which(l: List<Pair<Place, String>>, note: BookingNote): AskReply {
    halfTable = note
    return AskReply(AskPose.Holding(AskForm.Pin), L("Which one?"), options = l.take(4).map { AskReply.Option(it.first.id, it.first.name, it.second, place = it.first) })
}
private suspend fun AskTalk.start(p: Place, note: BookingNote): AskReply {
    // Both at once: how many are left this month, and how the place takes bookings.
    val ways = coroutineScope { val left = async { BookCount.refresh() }; BookingWays.of(p).also { left.await() } }
    // One they already have there: that's the one they mean, unless it's for another day.
    Tables.at(p)?.let { t -> if (note.want.day == null || note.want.day == t.want.day) {
        val talk = TableTalk(t, ways, true); if (note.want.minutes != null || note.want.party > 0) talk.hear(note.want)
        return reply(talk)
    } }
    // Started before and not finished: still the same booking.
    val was = Tables.tried?.takeIf { Outlet.same(it.place, p) }?.id
    return reply(TableTalk(p, note.want, ways, true, note.also, was ?: java.util.UUID.randomUUID().toString()))
}

/** A table they have: to see, change or cancel. */
private suspend fun AskTalk.mine(f: AskFilters, want: TableWant): AskReply {
    Tables.turnOver()
    val change = f.booking == "change"; val cancel = f.booking == "cancel"; val from = TableWant.day(f.from)
    var fit = if (f.place.isEmpty()) Tables.all else Tables.all.filter { AskDiary.sameName(it.place.name, f.place) }
    // For a change the day said is the new one.
    if (!change && from != null) { val to = TableWant.day(f.to) ?: from; fit = fit.filter { t -> t.want.day?.let { it in from..to } ?: false } }
    if (f.place.isEmpty() && (change || cancel)) before?.table?.held?.let { fit = listOf(it) }
    val note = BookingNote(if (change) want else TableWant(), "", if (cancel) TableTalk.Step.cancelling else if (change) TableTalk.Step.changing else TableTalk.Step.booked)
    if (fit.isEmpty()) return AskReply(AskPose.Holding(AskForm.Ring), if (f.place.isEmpty()) L("No tables to come.") else L("I don't have a table at %@.", f.place), listOf(L("I only know the ones you told me about. For any other, their confirmation has the way to change it.")))
    if (fit.size == 1) return open(fit[0], note)
    halfTable = note
    return AskReply(AskPose.Holding(AskForm.Pin), if (f.booking == "show") L("Your tables.") else L("Which one?"), options = fit.take(5).map { AskReply.Option(it.id, it.place.name, TableTalk.whenIs(it), table = it) })
}
private suspend fun AskTalk.open(t: BookedTable, note: BookingNote): AskReply {
    val talk = TableTalk(t, BookingWays.of(t.place), true)
    when (note.step) { TableTalk.Step.cancelling -> talk.cancel(); TableTalk.Step.changing -> { talk.change(); talk.hear(note.want) }; else -> {} }
    return reply(talk)
}

/** One of the places or tables offered. */
internal suspend fun AskTalk.choose(o: AskReply.Option) {
    run += 1
    val me = run; val note = halfTable ?: BookingNote(TableWant(), "")
    halfTable = null
    stage = AskTalk.Stage.Looking(listOf(L("Finding how they take bookings")))
    val r = if (o.place != null) start(o.place, note) else o.table?.let { open(it, note) } ?: return
    if (me != run) return
    stage = AskTalk.Stage.Answered(r); turn += 1
}

/** Their page was open when Chili closed, or they were on the phone: asked once, the next time they open Ask. */
internal suspend fun AskTalk.resume() {
    val o = Tables.open
    if (!Tables.isOn || stage != AskTalk.Stage.Resting || o == null || o.asked || o.table.ends <= java.time.Instant.now()) return
    Tables.askedOnce()
    run += 1
    val me = run; val ways = BookingWays.of(o.table.place)
    if (me != run || stage != AskTalk.Stage.Resting) return
    val t = TableTalk(o.table, ways, true, TableTalk.Step.details); t.ask()
    question = o.table.place.name
    stage = AskTalk.Stage.Answered(reply(t)); turn += 1
}

private fun AskTalk.reply(t: TableTalk): AskReply {
    // The table on screen changed: the words and the shape go with it, once that change has been made.
    t.onChange = { Session.scope.launch { kotlinx.coroutines.yield(); if (reply?.table === t) stage = AskTalk.Stage.Answered(said(t)) } }
    return said(t)
}
private fun said(t: TableTalk): AskReply {
    val form = AskForm(t.place.experience)
    val pose = when (t.step) {
        TableTalk.Step.details -> if (t.want.isWhole || t.ways.walkIns) AskPose.Holding(form) else AskPose.Declining(AskForm.Question)
        TableTalk.Step.booked -> AskPose.Holding(form); TableTalk.Step.full -> AskPose.Holding(AskForm.Pin); TableTalk.Step.gone -> AskPose.Holding(AskForm.Ring)
        else -> AskPose.Resting
    }
    return AskReply(pose, t.title, t.lines, table = t)
}

/** Every place of that name they could mean, nearest first: their own spots and their friends', then the map. */
private suspend fun named(name: String, city: String): List<Place> {
    val here = if (Whereabouts.current() != null) Whereabouts.here else null
    var centre = here ?: Store.city.takeIf { it.id.isNotEmpty() }?.let { it.lat to it.lng }
    fun far(p: Place, c: Pair<Double, Double>) = metres(p.lat, p.lng, c.first, c.second)
    var known = (Store.visits.map { it.place } + Store.wantToGo + Store.friendVisits.map { it.place }).filter { AskDiary.sameName(it.name, name) && it.lat != 0.0 && !ClosedPlaces.isClosed(it) }
    if (city.isNotEmpty()) { withTimeoutOrNull(8_000) { AskTalk.town(city) }?.let { centre = it.lat to it.lng }; centre?.let { c -> known = known.filter { far(it, c) < 60_000 } } }
    else centre?.let { c -> known = known.filter { far(it, c) < 100_000 } }
    val out = mutableListOf<Place>()
    fun add(p: Place) { if (out.none { it.id == p.id || it.name == p.name && metres(it.lat, it.lng, p.lat, p.lng) < 400 }) out += p }
    known.forEach(::add)
    val c = centre
    // One they know already is most likely the one they mean: the map gets less time to add another.
    if (MapKitToken.on != false) withTimeoutOrNull(if (known.isEmpty()) 8_000 else 3_000) { PastMap.use {
        if (!PastMap.ready()) null else PastMap.control.search(if (city.isEmpty()) name else "$name, $city", if (c != null) MapRegion(c.first, c.second, 0.36, 0.36) else PlaceSearch.fallback, if (c != null) 0.36 else 0.0)
    } }?.forEach { i ->
        if (!AskDiary.sameName(i.name, name) && ListedName.similarity(name, i.name) < 0.6) return@forEach
        val p = Place.of(i)
        // The map answers a name it doesn't have nearby with one on another continent.
        if (c == null || far(p, c) <= 100_000) add(p)
    }
    // One they've logged with exactly that name, and no other branch: no question to ask.
    return (if (c != null) out.sortedBy { far(it, c) } else out).take(4)
}
