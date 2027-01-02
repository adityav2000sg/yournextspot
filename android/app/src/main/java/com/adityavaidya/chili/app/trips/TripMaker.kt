package com.adityavaidya.chili.app.trips

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Dietary
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Here
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.ListedName
import com.adityavaidya.chili.core.OpeningHours
import com.adityavaidya.chili.core.OrderItem
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.PlaceDTO
import com.adityavaidya.chili.core.PlaceInfoStore
import com.adityavaidya.chili.core.SearchNames
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.metres
import com.adityavaidya.chili.core.of
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.supervisorScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale
import kotlin.math.max

/**
 * A trip that builds itself: one sentence, their calendar, and places with a vote behind them (TripMaker.swift).
 *
 * One thing differs because Android has to: Apple's places are searched through the map on the page, so [map] is that map. The
 * iPhone's reading of a hard sentence with Apple's own model on the phone has no counterpart, so there plain reading decides, as
 * on an iPhone without that model.
 */
class TripMaker(private val scope: CoroutineScope, private val map: AppleMapControl) {
    sealed interface Step {
        data object Reading : Step; data object Pro : Step; data object Place : Step; data object Calendar : Step; data object Which : Step
        data object Yours : Step; data object Dates : Step; data class Nights(val days: List<TripDay>) : Step; data object Ready : Step
        data object Building : Step; data object Done : Step
    }
    var step by mutableStateOf<Step>(Step.Reading); private set
    private fun to(s: Step) { step = s; if (s != Step.Reading && s != Step.Building && s != Step.Ready) early = false }
    var country by mutableStateOf<String?>(null); private set
    var found by mutableStateOf<TripFound?>(null); private set
    /** Trips the calendar has there, when there are several. */
    var choices by mutableStateOf<List<TripFound>>(emptyList()); private set
    /** Best cities in the country. */
    private var known by mutableStateOf<List<TripCity>>(emptyList())
    var fromCalendar by mutableStateOf(false); private set
    var refused by mutableStateOf(false); private set
    /** The calendar could have had the dates, with Chili Pro. */
    var locked by mutableStateOf(false); private set
    /** Named, and not in this trip: another country. Where they live isn't somewhere they expect it to plan. */
    val leftOut: List<TripCity> get() = ask.others.filter { it.zone?.id != home.id }
    var trip by mutableStateOf<BuiltTrip?>(null); private set
    var problem by mutableStateOf<String?>(null); private set
    /** Votes come from the account's friends and everyone on Chili: with no account it asks for one, and goes on by itself. */
    var needsAccount by mutableStateOf(false); private set
    var first by mutableStateOf<LocalDate>(LocalDate.now())
    var last by mutableStateOf<LocalDate>(LocalDate.now())
    val scene = TripSceneModel(scope)

    private var ask = TripAsk()
    private var calendarRead = false
    /** Everything the calendar said, for a trip whose days they gave themselves. */
    private var read: TripCalendar.Read? = null
    /** What they want found. Their own visits answer first, "Is this right?" lets them change it. */
    var slots by mutableStateOf(TripSlot.everyDay.toSet())
    private val home: ZoneId get() = ZoneId.systemDefault()
    private val now: Instant get() = testHour?.let { today.at(it, home) } ?: Instant.now()
    private val today: TripDay get() = TripDay.today
    /** The days are known without the calendar: from the sentence, or from the trip being changed. */
    val saidWhen: Boolean get() = (ask.first != null && ask.last != null) || carried?.last != null
    private var work: Job? = null

    private var old: BuiltTrip? = null
    private var avoid = emptySet<String>()
    /** A city they named while changing a trip with several: offered first when asked where they are. */
    private var named: TripCity? = null
    private var goes = false
    /** Planned again for something new in the calendar. It isn't one of the changes that are counted. */
    private var around = false
    /** The days it's for. The others stay as they are. */
    private var fresh = emptySet<TripDay>()
    /** A trip that moves to another month, until its days are chosen. */
    private var moving: BuiltTrip? = null
    /** The problem is the place, not the line: trying again finds the same. */
    var sparse = false; private set
    /** Everything was said, so the map starts drawing the moment the page opens. */
    var early by mutableStateOf(false); private set
    var started = false; private set
    /** What they asked for, kept while they sign in. */
    var said: TripOrder? = null; private set
    private var carried: TripFound? = null
    private var datesSet = false

    /** The same trip, said better: they put right what couldn't be read. */
    fun again(sentence: String) {
        val o = said ?: return
        if (TripDesk.draft.trim() == o.sentence) TripDesk.draft = sentence
        work?.cancel()
        country = null; found = null; carried = null; known = emptyList(); calendarRead = false; datesSet = false; fromCalendar = false
        to(Step.Reading)
        start(o.copy(sentence = sentence))
    }

    @Serializable private data class Sentence(val sentence: String, val today: String)
    @Serializable private data class Reading(val trip: TripAsk.Said? = null)
    /** What the server makes of a sentence this phone wasn't sure of. Only the sentence and today's date go. Four seconds, then the phone's own reading stands. */
    private suspend fun online(sentence: String): TripAsk.Said? {
        // Claude reads it there, so only with their yes from Ask. Without one, nothing leaves the phone and nothing more is asked here.
        if (!TripDesk.mayAskOnline()) return null
        return withTimeoutOrNull(4000) { quiet { Api.call<Reading>("POST", "/ask/trip", Api.body(Sentence(sentence.take(300), "$today")), timeoutSeconds = 6) }?.trip }
    }
    /** The trip it changes, unless they named another country. */
    private fun changing(o: TripOrder): BuiltTrip? = BuiltTrips.all.firstOrNull { it.id == o.changes }?.takeIf { !ask.hasPlace || ask.country == it.country }

    fun start(o: TripOrder) {
        started = true; said = o; moving = null
        // Before anything is read or asked.
        if (Api.token == null && !AppConfig.demo) { needsAccount = true; return }
        goes = o.goes; around = o.around; fresh = emptySet()
        ask = TripAsk.read(o.sentence, today)
        o.offer?.let { ask.country = it.country; ask.first = it.first; ask.last = it.last }
        val was = changing(o)
        // Nothing in it that changes a trip: it may name a place this phone doesn't know.
        val lost = was != null && !around && o.sentence.isNotEmpty() && !ask.says && !TripRules.isChange(o.sentence)
        // "Rome" is short, not unclear.
        val vague = was == null && o.offer == null && !ask.isClear && !(ask.hasPlace && !ask.unsure && o.sentence.trim().split(Regex(" +")).size <= 4)
        if (!lost && !vague) return begin(o, was)
        work = scope.launch {
            online(o.sentence)?.let { ask = ask.with(it, today) }
            ensureActive()
            // Still not a word of it understood, and it isn't "again": asked about, never planned over.
            if (lost && !ask.says) { ask = TripAsk(); this@TripMaker.to(Step.Place); return@launch }
            begin(o, changing(o))
        }
    }
    private fun begin(o: TripOrder, was: BuiltTrip?) {
        slots = was?.wants?.toSet() ?: TripDays.usual(outings())
        // Built without being asked: a trip has a dinner in it, unless they've said otherwise before.
        if (goes && was?.wants == null) slots = slots + TripSlot.evening
        if (around && was != null) fresh = TripDiary.news(was).map { it.day }.toSet()
        if (was != null) {
            // "In February instead": the days are asked for first, then the trip moves to them.
            if (ask.around != null && ask.first == null) { moving = was; ask.country = was.country; ask.length = ask.length ?: (was.first.days(was.last) + 1) } else carry(was)
        }
        country = ask.country
        val c = ask.country
        if (goes && leftOut.isEmpty() && c != null && (around || TripRules.allows(c)) && ask.first != null && ask.last != null && (ask.city != null || carried?.gaps?.isEmpty() == true) && CalendarReader.tripAccess != CalendarReader.Access.ask) {
            early = true
            scene.begin(c, (ask.cities.ifEmpty { ask.city?.let { listOf(it) } ?: was?.cities ?: emptyList() }).filter { it.lat != null })
        }
        work = scope.launch { next() }
    }
    fun stop() { work?.cancel() }
    /** Changed their mind while it's being made: back to what they asked for. Nothing is kept, and no change is used up. */
    fun cancel() {
        if (step != Step.Building || trip != null) return
        work?.cancel(); scene.pause()
        problem = null; needsAccount = false
        to(Step.Ready)
    }
    /** Pro came through: on with the country they asked for. */
    suspend fun carryOn() { if (step == Step.Pro) { to(Step.Reading); next() } }

    /** What they didn't say stays as it was. */
    private fun carry(t: BuiltTrip) {
        old = t
        val long = t.first.days(t.last)
        val said = ask.city != null || ask.first != null || ask.length != null || ask.shift != null || ask.grow != null
        // Said nothing else: other places than now. And never yesterday's dinner again tonight.
        avoid = t.days.filter { !(said || around) || it.day < today }.flatMap { it.meals }.mapNotNull { it.spot?.id }.toSet()
        val move = if (ask.first == null) ask.shift ?: 0 else 0; val more = ask.grow ?: 0
        val a = maxOf(ask.first ?: t.first.adding(move), today)
        // Moved, it's as long as it was. One already under way still ends when it did, and "five days" counts the days they've had.
        val end = if (ask.first != null || (move != 0 && t.first >= today)) a.adding(long) else t.last.adding(move)
        val b = maxOf(a, ask.last ?: ask.length?.let { (if (ask.first == null && t.first < today) t.first else a).adding(it - 1) } ?: end.adding(more))
        // Under way, the cities keep their own days: counted from today again, Milan came back in the middle of Rome.
        val along = if (ask.first == null && t.first < today) move else t.first.days(a)
        ask.country = t.country; ask.first = a; ask.last = b
        // "Add a day in Florence": the days they had stay where they were, and the new ones are there.
        val extra = ask.city?.takeIf { more > 0 && t.cities.none { c -> c.name == it.name } }
        if (extra != null) ask.city = null
        // "Rome instead of Milan", with both or more in it: Milan's nights are Rome's.
        val swap = ask.city?.takeIf { t.cities.size > 1 && ask.cities.isEmpty() && t.cities.any { c -> ask.instead.any { it.name == c.name } } }
        if (swap != null) ask.city = null
        val c = ask.city
        if (c == null) {
            if (t.cities.size == 1 && extra == null) { ask.city = t.cities[0]; return }
            // The same nights in the same cities, moved along with the dates. Longer or shorter: the new nights are asked about.
            var f = TripCalendar.place(TripFound(t.country, a, b), home)
            for (d in t.days) if (d.day < t.last) {
                val on = d.day.adding(along); val at = d.cities.lastOrNull() ?: continue
                if (on >= a && on < b) f = TripCalendar.answer(f, listOf(on), swap?.takeIf { ask.instead.any { it.name == at.name } } ?: at)
            }
            if (extra != null) f.gaps.lastOrNull()?.let { f = TripCalendar.answer(f, it, extra) }
            carried = f
            return
        }
        // One city before, one city now. With several, which nights it takes is asked.
        if (t.cities.size > 1 && ask.cities.isEmpty()) { named = c; ask.city = null }
    }

    suspend fun place(c: TripCity) {
        ask.country = c.country.uppercase(); ask.cities = emptyList(); ask.city = c.copy(country = c.country.uppercase())
        country = ask.country
        next()
    }
    suspend fun useCalendar(yes: Boolean) {
        if (yes && CalendarReader.ask()) next() else { calendarRead = true; refused = yes; if (!yes) TripDesk.noCalendar = true; next() }
    }
    suspend fun choose(t: TripFound?) { choices = emptyList(); if (t != null) take(t) else fromCalendar = false; next() }
    suspend fun mine(yes: Boolean) {
        if (yes) found = found?.let { f -> f.copy(rides = f.rides.map { it.copy(maybeNotYours = false) }) } else { found = null; fromCalendar = false }
        next()
    }
    suspend fun setDates() {
        val a = TripDay.of(first); val b = maxOf(a, TripDay.of(last)); val f = found
        if (f != null) found = TripCalendar.place(f.copy(last = b, first = if (!fromCalendar || f.rides.isEmpty()) a else f.first), home)
        else { ask.first = a; ask.last = b; moving?.let { moving = null; carry(it) } }
        datesSet = true
        next()
    }
    /** "Change it" on what was understood: the dates, then the cities again. */
    fun change() {
        fromCalendar = false; datesSet = false; ask.city = null; ask.cities = emptyList(); ask.first = null
        found?.let { first = it.first.local; last = (it.last ?: it.first).local }
        found = null; to(Step.Dates)
    }
    /** They got Pro while choosing the dates: the calendar may have them, so it starts where it would have with it. */
    suspend fun unlocked() {
        if (!locked || step != Step.Dates || CalendarReader.tripAccess == CalendarReader.Access.pro) return
        locked = false; calendarRead = false; to(Step.Reading)
        // They've just asked for it, whatever they answered another time.
        if (CalendarReader.tripAccess == CalendarReader.Access.ask) useCalendar(true) else next()
    }
    suspend fun answer(days: List<TripDay>, c: TripCity) { found?.let { found = TripCalendar.answer(it, days, c) }; next() }
    private fun take(t: TripFound) { found = t; fromCalendar = true }

    private suspend fun next() {
        val country = country ?: return to(Step.Place)
        if (!around && !TripRules.allows(country)) return to(Step.Pro)
        if (known.isEmpty()) known = cities(country)
        if (!calendarRead) {
            when (CalendarReader.tripAccess) {
                CalendarReader.Access.ask -> if (!TripDesk.noCalendar) return to(Step.Calendar)
                CalendarReader.Access.no -> refused = true
                CalendarReader.Access.pro -> locked = true
                CalendarReader.Access.yes -> {
                    val r = TripCalendar.read(CalendarReader.tripEvents(), home, known)
                    read = r
                    var t = TripCalendar.trips(r, country, ask.city, Instant.now(), home)
                    // They said when: only the trip around then counts.
                    val a = ask.first; val m = ask.around
                    if (a != null) t = t.filter { it.first <= (ask.last ?: a) && (it.last ?: it.first.adding(30)) >= a }
                    else if (m != null) t = t.filter { (it.first.y == m.y && it.first.m == m.m) || it.last?.let { l -> l.y == m.y && l.m == m.m } == true }
                    if (t.size > 1) choices = t else t.firstOrNull()?.let(::take)
                }
            }
            calendarRead = true
        }
        if (found == null && carried != null) found = carried
        carried = null
        if (choices.isNotEmpty()) return to(Step.Which)
        if (fromCalendar) found?.let { f ->
            // They said that day themselves, or tapped the trip it's for: the flight is theirs.
            val a = ask.first
            if (a != null) found = f.copy(rides = f.rides.map { r -> if (said?.offer != null || kotlin.math.abs(TripDay.of(r.leaves, r.from?.zone ?: home).days(a)) <= 1) r.copy(maybeNotYours = false) else r })
            // The calendar has the way there, and they said when it ends.
            val b = ask.last
            if (f.last == null && b != null && b >= f.first) found = TripCalendar.place(found!!.copy(last = b), home)
        }
        if (found?.maybeNotYours == true) return to(Step.Yours)
        // The calendar knew the days of the month it moves to: the trip goes along, as when the days are chosen by hand.
        val mv = moving; val fd = found; val fe = fd?.last
        if (mv != null && fd != null && fe != null) { moving = null; ask.first = fd.first; ask.last = fe; carry(mv); carried = null }
        if (found == null) {
            val a = ask.first; val b = ask.last
            if (a == null || b == null) {
                if (!datesSet) { val from = ask.first ?: ask.around ?: today.adding(1); first = from.local; last = from.adding((ask.length ?: 5) - 1).local }
                return to(Step.Dates)
            }
            found = TripCalendar.place(TripFound(country, a, b), home)
        }
        var f = found!!
        val end = f.last
        if (end == null) { first = f.first.local; last = (f.nights.keys.maxOrNull()?.adding(1) ?: f.first.adding(3)).local; return to(Step.Dates) }
        // "Delhi till the 14th, then Bombay till the 18th": what they said is where they are, whatever the calendar left open.
        val each = ask.nights.size == ask.cities.size && ask.nights.isNotEmpty()
        if (each && ask.nights.size > 1) {
            var d = ask.first ?: f.first
            for ((c, long) in ask.cities.zip(ask.nights)) {
                val on = (0 until long).map { d.adding(it) }.filter { it >= f.first && it < end }
                if (on.isNotEmpty()) f = TripCalendar.answer(f, on, c)
                d = d.adding(long)
            }
        }
        // They named several and the calendar has nothing else to say: the nights are shared out in that order.
        if (ask.cities.size > 1 && f.nights.isEmpty() && ask.cities.containsAll(f.cities)) {
            val n = max(1, f.first.days(end)); val k = ask.cities.size; var day = if (each) n else 0
            for ((i, c) in ask.cities.withIndex()) if (day < n) {
                val long = n / k + if (i < n % k) 1 else 0
                f = TripCalendar.answer(f, (day until day + long).map { f.first.adding(it) }, c); day += long
            }
        }
        // They named one city and the calendar has nothing else to say: that's where they are.
        val one = ask.city
        if (one != null && f.nights.isEmpty() && (f.cities.isEmpty() || f.cities == listOf(one))) f = TripCalendar.answer(f, (0 until max(1, f.first.days(end))).map { f.first.adding(it) }, one)
        found = f
        // A day there and back has no nights, but it's still somewhere.
        if (f.first == end && f.cities.isEmpty()) return to(Step.Nights(listOf(f.first)))
        f.gaps.firstOrNull()?.let { return to(Step.Nights(it)) }
        val r = read
        if (!fromCalendar && r != null) f = TripCalendar.attach(r, f, home)
        f = f.copy(placed = TripPlaced.all + f.placed)
        // The flight says Delhi, the hotel New Delhi: one name for it, here and on the finished trip.
        fun at(c: TripCity) = if (c.lat != null) c else known.firstOrNull { it == c && it.lat != null } ?: c
        for (c in f.cities) if (c !in f.nights.values) f.cities.firstOrNull { it != c && it in f.nights.values && TripCities.twins(at(it), at(c)) }?.let { f = f.calling(c, it) }
        found = f
        to(Step.Ready)
        // Said plainly, or answered just now: nothing to confirm. What the calendar said is shown first.
        // A city that isn't in it is said first, too.
        if (goes && leftOut.isEmpty() && !fromCalendar && (old != null || f.tables.isEmpty())) build() else early = false
    }

    /** A night from one city to the next, or back. */
    fun move(after: Int, by: Int) { found?.let { found = TripCalendar.move(it, after, by) } }
    /** Their answer to "Where is it?". */
    fun put(event: String, p: TripPoint) { TripPlaced.keep(event, p); found = found?.let { it.copy(placed = it.placed + (event to p)) } }

    /** The cities to offer: what the calendar already says first, then the country's best. */
    val offers: List<TripCity> get() {
        val mine = listOfNotNull(named) + (found?.cities ?: emptyList()).filter { it != named }
        return (mine + known.filter { it !in mine }).take(max(6, mine.size + 4))
    }

    @Serializable private data class CityRow(val name: String, val country: String? = null, val lat: Double? = null, val lng: Double? = null)
    @Serializable private data class CityRows(val cities: List<CityRow> = emptyList())
    private suspend fun cities(country: String): List<TripCity> {
        val r = if (Api.token == null) null else quiet { Api.call<CityRows>("GET", "/trip/cities", query = mapOf("country" to country), timeoutSeconds = 8) }
        return (r?.cities ?: emptyList()).map { TripCity(it.name, country, it.lat, it.lng) }.ifEmpty { TripCities.all(country) }
    }

    // MARK: Building it

    fun build() {
        val t = found ?: return; val last = t.last ?: return
        problem = null; sparse = false
        to(Step.Building)
        val before = work
        needsAccount = Api.token == null && !AppConfig.demo
        if (needsAccount) { early = false; scene.pause(); before?.cancel(); return }
        work = scope.launch { run(t, last) }
        before?.cancel()
    }
    /** Signed in from the trip's own page: on with what they said, unless this account's free trip is another country. */
    fun signedIn() {
        val o = said
        if (!needsAccount || Api.token == null || o == null) return
        needsAccount = false
        if (step != Step.Building) return start(o)
        val c = country
        if (c != null && TripRules.allows(c)) build() else to(Step.Pro)
    }

    @Serializable private data class Vote(val kind: String, val line: String, val source: String? = null, val url: String? = null)
    @Serializable private data class Hint(val lat: Double, val lng: Double)
    @Serializable private data class GuideSpot(val name: String, val kind: String? = null, val place: PlaceDTO? = null, val hint: Hint? = null, val votes: List<Vote> = emptyList(), val score: Double = 0.0, val dish: String? = null, val starred: Boolean? = null) {
        /** The server says so. Before it did, only the English line told. */
        val hasStar: Boolean get() = starred ?: votes.any { "MICHELIN" in (it.source ?: "") && star.containsMatchIn(it.line) }
    }
    @Serializable private data class Guide(val spots: List<GuideSpot> = emptyList(), val dishes: List<TripDish>? = null)
    /** What a city came back with. `cut`: the line went, so there may be more than this. */
    private class Looked(val guide: Guide?, val spots: List<TripSpot>, val cut: Boolean, val hours: Deferred<Map<String, String>>? = null)
    /** Places already found in a city the map hasn't come to yet. */
    private val ahead = HashMap<TripCity, MutableList<TripSpot>>()

    private suspend fun run(asked: TripFound, last: TripDay) = supervisorScope {
        try { make(this, asked, last) } finally { coroutineContext[Job]?.children?.forEach { it.cancel() } }
    }
    private suspend fun make(all: CoroutineScope, asked: TripFound, last: TripDay) {
        var found = asked
        // Only the cities they're in, in order, each once.
        var order = (found.nights.keys.sorted().mapNotNull { found.nights[it] } + found.cities).distinct()
        if (order.isEmpty()) return
        order = order.map { c ->
            if (c.lat != null) return@map c
            known.firstOrNull { it == c && it.lat != null } ?: town("${c.name}, ${Locale("", c.country).getDisplayCountry(Locale.ENGLISH).ifEmpty { c.country }}")?.let { c.copy(lat = it.lat, lng = it.lng) } ?: c
        }
        currentCoroutineContext().ensureActive()
        if (order.any { it.lat == null }) return fail(L("Couldn't find those cities on the map. Check your connection and try again."))
        // The flight says Delhi, the hotel New Delhi: one city, under the name they sleep in.
        for (c in order.toList()) if (c !in found.nights.values) order.firstOrNull { it != c && it in found.nights.values && TripCities.twins(it, c) }?.let { twin -> found = found.calling(c, twin); order = order - c }
        if (early && problem == null && scene.country == found.country) scene.meet(order) else scene.begin(found.country, order)
        early = false
        val taste = TripTaste.read(history(), found.country)
        val wants = TripDays.Wants(taste = taste.level, thrifty = thrifty(), slots = slots)
        val now = TripFit.there(this.now, home, found.cities.firstOrNull()?.zone, found.lands)
        // Where they are, only if the phone knows already: this never asks.
        val here = if (found.first == today) Here.last?.let { TripPoint(it.first, it.second) } else null
        val pools = LinkedHashMap<TripCity, List<TripSpot>>(); val dishes = mutableListOf<TripDish>(); var looked = 0; var reached = false; var cut = false
        ahead.clear()
        // Every city is looked up at the same time: by the time the map gets to the second, its places are here.
        // Apple Maps slows down after about fifty searches a minute, so the cities share them.
        val most = max(10, 44 / order.size); val trip = found
        val jobs = order.mapIndexed { n, c ->
            val days = max(1, trip.nights.values.count { it == c } + 1)
            all.async {
                val g = guide(c) ?: return@async Looked(null, find(emptyList(), c, days, 0, 1, wants).first, true)
                val f = find(g.spots, c, days, most, if (n == 0) 6 else 3, wants)
                // Opening hours are asked for as soon as its places are known, not when the map gets there.
                val so = TripDays.plan(trip, mapOf(c to f.first), (g.dishes ?: emptyList()).map { it.dish }, wants, now, home, here)
                Looked(g, f.first, f.second, all.async { hours(so, c, 4.0) })
            }
        }
        val waits = mutableListOf<Deferred<Map<String, String>>>()
        for ((n, c) in order.withIndex()) {
            if (n == 0) scene.go(c) else scene.fly(c)
            for (s in ahead[c]?.toList() ?: emptyList()) { scene.drop(s, c); if (!scene.still) delay(25) }
            val got = jobs[n].await()
            reached = reached || got.guide != null
            // The line went before this city had enough: its days would be empty.
            cut = cut || if (got.guide == null) got.spots.isEmpty() else got.cut
            for (d in got.guide?.dishes ?: emptyList()) if (dishes.none { it.dish == d.dish }) dishes += d
            looked += got.spots.size
            pools[c] = if (fresh.isEmpty()) got.spots else TripDays.without(got.spots, fresh, old?.days ?: emptyList())
            val so = TripDays.plan(trip, pools, dishes.map { it.dish }, wants, now, home, here)
            got.hours?.let { waits += it }
            scene.settle(c, so.flatMap { it.meals }.mapNotNull { m -> if (m.city == c) m.spot else null })
        }
        // No answer for a city: only their own hit list to go on, so it would be a trip of empty days.
        if (!reached || cut) return fail(L("No connection. Nothing was lost, so try again when you're back online."))
        var days = TripDays.plan(trip, pools, dishes.map { it.dish }, wants, now, home, here)
        scene.wrapUp()
        // Shut at the time it's planned for, where OpenStreetMap knows: that meal is chosen again.
        val open = HashMap<String, String>()
        // A second and a half more for hours that are slow to come: then the trip is there without them.
        withTimeoutOrNull(1500) { waits.awaitAll() }?.forEach { h -> h.forEach { (k, v) -> open.putIfAbsent(k, v) } }
        // One place a round is found shut, and early in the evening many cafés are: three in a row left no coffee before a
        // booked dinner, with a fourth open round the corner.
        for (i in 0 until 6) {
            // By place, the days of the week it isn't open when they'd be there.
            val wrong = HashMap<String, MutableSet<Int>>()
            for (d in days) for (m in d.meals) { val s = m.spot ?: continue; val h = open[s.id] ?: continue; if (shut(h, d.day, m)) wrong.getOrPut(s.id) { mutableSetOf() } += d.day.weekday }
            if (wrong.isEmpty()) break
            for ((c, s) in pools.toMap()) pools[c] = s.map { x -> wrong[x.id]?.let { x.copy(closed = x.closed + it) } ?: x }
            val again = TripDays.plan(trip, pools, dishes.map { it.dish }, wants, now, home, here)
            if (again == days) break
            days = again
            if (i < 5) for (c in order) hours(days, c, 1.0, open.keys.toSet()).forEach { (k, v) -> open.putIfAbsent(k, v) }
        }
        // Still shut at that time after all that, and nothing else to put there: left out. Known hours are never ignored.
        days = days.map { d -> d.copy(meals = d.meals.filterNot { m -> m.spot?.let { s -> open[s.id] }?.let { shut(it, d.day, m) } ?: false }) }
        currentCoroutineContext().ensureActive()
        // One dinner in four days isn't a trip: it says so, and they choose somewhere else or fewer days.
        if (days.sumOf { it.meals.size } * 3 < days.size || days.none { it.meals.isNotEmpty() }) { sparse = true; return fail(L("There aren't enough recommended places there yet.")) }
        days = days.map { d -> d.copy(meals = d.meals.map { m -> m.spot?.let { m.with(it.copy(hours = open[it.id])) } ?: m }) }
        val o = old
        if (fresh.isNotEmpty() && o != null) days = TripDays.only(days, fresh, o.days)
        var t = BuiltTrip(country = trip.country, first = trip.first, last = last, cities = order, days = days, dishes = dishes, looked = looked, wants = slots.sortedWith(TripSlot.inOrder), others = TripDays.spare(pools, days))
        // Planned again while they're there: the days they've had stay as they were.
        if (o != null && o.first < today && trip.first == today) {
            val had = o.days.filter { it.day < today }; var cs = t.cities
            for (c in had.flatMap { it.cities }.reversed()) if (c !in cs) cs = listOf(c) + cs
            t = t.copy(first = o.first, made = o.made, again = today, days = had + t.days, cities = cs)
        }
        // Free, there's one trip, and this is it now.
        val was = o ?: if (Pro.works) null else BuiltTrips.all.firstOrNull { it.country == t.country && it.last >= today }
        // Only a new plan counts: not one that failed, was left halfway or came back the same.
        t = t.copy(redone = if (around) was?.redone else TripRules.made(t.country, was?.let { !TripDays.same(it.days, t.days) } ?: true) ?: was?.redone)
        if (Pro.notSold || was?.whole == true) t = t.copy(whole = true)
        BuiltTrips.add(t, was?.id)
        keepSeen()
        trip(t)
    }
    private fun trip(t: BuiltTrip) { trip = t; said?.let { TripDesk.made(it) }; TripDiary.find(); to(Step.Done) }
    private fun fail(s: String) { scene.pause(); problem = s }

    private suspend fun guide(c: TripCity): Guide? {
        if (Api.token == null) return null
        // Two goes: a train tunnel shouldn't end a trip.
        for (i in 0 until 2) {
            quiet { Api.call<Guide>("GET", "/trip/guide", query = mapOf("city" to c.name, "country" to c.country, "lat" to "%.4f".format(Locale.ROOT, c.lat ?: 0.0), "lng" to "%.4f".format(Locale.ROOT, c.lng ?: 0.0)), timeoutSeconds = 25) }?.let { return it }
            if (i == 0) delay(1500)
        }
        return null
    }

    /**
     * Names to places on Apple Maps, best first, `width` at a time and at most `most` searches. One that isn't found is dropped,
     * so nothing shown is a guess.
     */
    private suspend fun find(spots: List<GuideSpot>, c: TripCity, days: Int, most: Int, width: Int, wants: TripDays.Wants): Pair<List<TripSpot>, Boolean> {
        val lat = c.lat ?: 0.0; val lng = c.lng ?: 0.0
        fun near(p: Place) = p.lat != 0.0 && TripCalendar.km(p.lat, p.lng, lat, lng) < 25
        val hits = Store.wantToGo.filter(::near)
        val mine = Store.visits.filter { near(it.place) }.groupBy { it.place.id }.values.map { v -> v[0].place to v.maxOf { it.rating.raw } }
        fun same(a: Place, b: Place) = a.id == b.id || (SearchNames.sameName(a.name, b.name) && TripCalendar.km(a.lat, a.lng, b.lat, b.lng) < 0.25)
        var out = mutableListOf<TripSpot>()
        fun add(p: Place, kind: String, votes: List<TripSpot.Vote>, score: Double, dish: String?, starred: Boolean = false) {
            // What they eat, weighed as the picks do: a steakhouse isn't offered to a vegan.
            if (out.any { it.id == p.id } || !near(p) || Dietary.clashes(p)) return
            // Planned again with nothing else said: somewhere else, where there is somewhere else.
            out += TripSpot(id = p.id, name = p.name, kind = kind, lat = p.lat, lng = p.lng, votes = votes, score = score + Dietary.fit(p) - if (p.id in avoid) 8 else 0, dish = dish,
                onHitList = hits.any { same(it, p) }, verdict = mine.firstOrNull { same(it.first, p) }?.second, pricey = p.price.length >= 3 || starred,
                photo = Store.visits.filter { it.place.id == p.id }.flatMap { it.photoFiles }.firstOrNull())
        }
        for (h in hits) add(h, h.experience.raw, listOf(TripSpot.Vote("list", L("On your hit list"))), 6.0, null)
        for ((p, v) in mine) if (v >= 4) add(p, p.experience.raw, listOf(TripSpot.Vote("you", if (v >= 5) L("You're obsessed with it") else L("You'd go back"))), 6.0, null)
        // Enough of each kind to choose from, and no more searches than that.
        val meals = wants.slots.count { it == TripSlot.lunch || it == TripSlot.evening }; val coffee = TripSlot.morning in wants.slots; val late = TripSlot.late in wants.slots
        // Something of their own to be close to: more cafés to choose from. Where it is never goes into a search.
        val busy = found?.fixed?.any { it.at != null && (it.table || TripFit.long(it) || (it.days != null && !it.stay)) } ?: false
        val want = mapOf("restaurant" to days * meals + 3, "coffee" to if (coffee) days + 2 + (if (busy) 4 else 0) else 1, "bar" to if (late) days + 2 else max(2, days / 2))
        val asked = HashMap<String, Int>(); var stars = 0
        // In the server's own order, which already weighs friends, guides and the crowd. A few starred tables are plenty.
        val todo = spots.filter { s ->
            if (s.dish == null && s.hasStar) { stars += 1; return@filter stars <= days + 1 }
            val k = s.kind ?: "restaurant"; asked[k] = (asked[k] ?: 0) + 1
            s.dish != null || asked[k]!! <= (want[k] ?: 4)
        }.take(most)
        val place = HashMap<String, Double>()
        spots.forEachIndexed { i, s -> place[s.name] = max(place[s.name] ?: 0.0, 10 * (1 - i.toDouble() / max(1, spots.size))) }
        val got = java.util.TreeMap<Int, Place>(); val shown = HashSet<String>(); val own = out.toList()
        // Their own places, then the found ones in the server's order, whichever order they came in: the same places always
        // make the same plan. A new one is shown the moment it's here.
        fun sort() {
            out = own.toMutableList()
            for ((i, p) in got) {
                val s = todo[i]; val votes = s.votes.map { TripSpot.Vote(it.kind, it.line, it.source, it.url) }
                val j = out.indexOfFirst { it.id == p.id || SearchNames.sameName(it.name, p.name) || TripDays.twins(it.name, it.lat, it.lng, p.name, p.lat, p.lng) }
                if (j >= 0) out[j] = out[j].let { it.copy(votes = votes + it.votes, score = max(it.score, place[s.name] ?: 0.0), dish = it.dish ?: s.dish) }
                else add(p, s.kind ?: p.experience.raw, votes, place[s.name] ?: 0.0, s.dish, s.hasStar)
            }
            // One they'd never go back to isn't counted as a candidate or shown.
            for (s in out) if ((s.verdict ?: 5) > 2 && shown.add(s.id)) { ahead.getOrPut(c) { mutableListOf() } += s; scene.drop(s, c) }
        }
        sort()
        if (todo.isEmpty()) return out to false
        val began = System.currentTimeMillis(); var missed = 0
        fun have(kind: String) = out.count { it.kind == kind }
        coroutineScope {
            val answers = Channel<Pair<Int, Found>>(Channel.UNLIMITED); val asks = mutableListOf<Job>(); var next = 0; var open = 0
            fun more() {
                if (next >= todo.size) return
                val i = next; val s = todo[i]; next += 1; open += 1
                asks += launch { val given = s.place?.place; answers.send(i to if (given != null && given.lat != 0.0) Found.Here(given) else look(s.name, c, s.hint?.let { TripPoint(it.lat, it.lng) })) }
            }
            // Looked at every half second too: when Apple Maps asks for a pause no answer comes in to look at it.
            asks += launch { while (isActive) { delay(500); answers.send(-1 to Found.Nowhere) } }
            repeat(width) { more() }
            while (open > 0) {
                val (i, f) = answers.receive()
                if (i >= 0) open -= 1
                when (f) { is Found.Here -> { got[i] = f.place; sort() }; Found.Nowhere -> {}; Found.Cut -> missed += 1 }
                // Once there's enough to choose from, the trip goes on with that. On a slow line it waits longer for enough.
                val spent = (System.currentTimeMillis() - began) / 1000.0; val paused = quietUntil > System.currentTimeMillis()
                if (spent > 25 || (spent > 10 && out.size >= days * 2) || (spent > 5 && paused && out.size >= days * 3) ||
                    (spent > 4 && have("restaurant") > days * meals && (!coffee || have("coffee") >= days) && (!late || have("bar") >= days))) break
                if (i >= 0) more()
            }
            asks.forEach { it.cancel() }
        }
        // Most of them unanswered and too few to fill the days: the line went.
        return out to (missed > got.size && out.size < days * 2)
    }

    /** `Cut`: no answer at all, so asking again may well find it. */
    private sealed interface Found { data class Here(val place: Place) : Found; data object Nowhere : Found; data object Cut : Found }

    private suspend fun look(name: String, c: TripCity, hint: TripPoint?): Found {
        val lat = c.lat ?: 0.0; val lng = c.lng ?: 0.0
        val key = "$name|${c.name}|${(lat * 10).toInt()}|${(lng * 10).toInt()}"
        seen[key]?.let { return Found.Here(it) }
        for (i in 0 until 3) {
            val wait = quietUntil - System.currentTimeMillis()
            if (wait > 0) delay(wait)
            // The map on the page has to be there before anything can be looked up on it.
            val from = System.currentTimeMillis()
            while (!map.ready && System.currentTimeMillis() - from < 15_000) delay(60)
            val asked = System.currentTimeMillis()
            val at = hint ?: TripPoint(lat, lng)
            val span = if (hint == null) 0.27 else 0.0135
            val items = withTimeoutOrNull(6_000) { Box(map.search(name, MapRegion(at.lat, at.lng, span, span), span)) } ?: return Found.Cut
            if (items.value == null) {
                // Refused at once: Apple Maps wants a pause (the web map doesn't say which it was). Otherwise the line went.
                if (System.currentTimeMillis() - asked > 5_000) return Found.Cut
                quietUntil = max(quietUntil, System.currentTimeMillis() + 2000 + 2000 * i)
                continue
            }
            // The same name, or a near one standing right where the server says it is.
            val hit = ListedName.pick(items.value, name, c.name, at.lat to at.lng) ?: hint?.let { h -> items.value.take(5).firstOrNull {
                metres(it.lat, it.lng, h.lat, h.lng) < 150 && max(ListedName.similarity(name, it.name), ListedName.similarity(it.name, name)) >= 0.6 } } ?: return Found.Nowhere
            val p = Place.of(hit)
            seen[key] = p
            return Found.Here(p)
        }
        return Found.Cut
    }
    private class Box(val value: List<ApplePlace>?)

    /** Where a town is. Fifteen seconds, then it counts as not found. */
    private suspend fun town(name: String): TripPoint? = withTimeoutOrNull(15_000) {
        while (!map.ready) delay(60)
        val p = map.geocode(name) ?: return@withTimeoutOrNull null
        // Apple answers something for anything: only a town that's called that counts.
        if (max(ListedName.similarity(name, p.name), ListedName.similarity(name, p.city)) >= 0.6) TripPoint(p.lat, p.lng) else null
    }

    /** The hours of each planned place in a city, where they're known. A trip doesn't wait on this. */
    private suspend fun hours(days: List<TripDayPlan>, c: TripCity, most: Double, known: Set<String> = emptySet()): Map<String, String> =
        hours(days.flatMap { it.meals }.filter { it.city == c }.mapNotNull { it.spot }.filter { it.id !in known }, c, most)

    /** What they already know (TripTaste, TripDays.usual). */
    private fun thrifty(): Boolean { val p = Store.visits.map { it.place.price.length }.filter { it > 0 }.sorted(); return p.size >= 8 && p[p.size / 2] <= 1 }

    companion object {
        private val star = Regex("\\bstars?\\b")
        /** `--ef tripNow 17`: as if it were five in the afternoon. */
        var testHour: Double? = null
        /** Apple Maps asked for a pause: every search waits for it, instead of each running into it. */
        private var quietUntil = 0L

        private suspend fun <T> quiet(f: suspend () -> T): T? = try { f() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }

        // What was found, for as long as the app is open: trying again or changing the trip doesn't ask for it twice. And for a week
        // after that, so the next trip there doesn't run into Apple's limit.
        @Serializable private data class Seen(@Serializable(with = InstantSerializer::class) val since: Instant, val places: Map<String, Place>)
        private val seenFile get() = File(ChiliApp.instance.cacheDir, "trip-places.json")
        private var since: Instant = Instant.now()
        private val seen: HashMap<String, Place> by lazy {
            val s = runCatching { Api.json.decodeFromString<Seen>(seenFile.readText()) }.getOrNull()?.takeIf { it.since > Instant.now().minusSeconds(7 * 86_400) }
            since = s?.since ?: Instant.now()
            HashMap(s?.places ?: emptyMap())
        }
        private fun keepSeen() {
            if (seen.isEmpty()) return
            val all = Seen(since, HashMap(seen))
            com.adityavaidya.chili.core.Session.scope.launch(kotlinx.coroutines.Dispatchers.IO) { runCatching { seenFile.writeText(Api.json.encodeToString(all)) } }
        }

        suspend fun hours(spots: List<TripSpot>, c: TripCity, most: Double): Map<String, String> = coroutineScope {
            spots.map { s -> async {
                withTimeoutOrNull((most * 1000).toLong()) { quiet { PlaceInfoStore.info(s.place(c).copy(cuisine = ""))?.hours } }?.takeIf { OpeningHours(it) != null }?.let { s.id to it }
            } }.awaitAll().filterNotNull().toMap()
        }
        /** Not open when they'd be there, or about to close. */
        fun shut(raw: String, d: TripDay, m: TripMeal): Boolean {
            val h = OpeningHours(raw) ?: return false
            if (h.everyDay24) return false
            // OpeningHours counts from Monday, the calendar from Sunday.
            val i = (d.weekday + 5) % 7
            val at = m.at ?: return h.week[i].isEmpty()
            val x = (at.since(d.at(0.0, m.city.zone ?: ZoneId.systemDefault())) / 60).toInt()
            return h.week[i].none { it.first <= x && it.last >= x + 30 } && h.week[(i + 6) % 7].none { it.last >= x + 1440 + 30 }
        }
        fun history(): List<TripTaste.Had> = Store.visits.map { v ->
            val items = OrderItem.decode(v.answers["dishes"]) ?: OrderItem.legacy(v.answers["order"]); val stars = items.filter { it.star }
            TripTaste.Had(v.place.id, v.place.name, v.place.cuisine, v.place.city, v.rating.raw, if (v.rating.raw >= 4) stars.ifEmpty { items }.map { it.name } else emptyList())
        }
        /** What each visit was: coffee, a lunch, a dinner or a drink. Restaurants say which meal. */
        fun outings(): List<TripSlot> = Store.visits.map { v ->
            when (v.place.experience) {
                Experience.Coffee -> TripSlot.morning
                Experience.Bar -> TripSlot.late
                Experience.Restaurant -> if ((v.place.experience.moments.indexOf(v.moment).takeIf { it >= 0 } ?: 4) < 4) TripSlot.lunch else TripSlot.evening
            }
        }
    }
}
