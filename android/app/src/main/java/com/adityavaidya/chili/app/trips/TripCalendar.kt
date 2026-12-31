package com.adityavaidya.chili.app.trips

import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.temporal.ChronoUnit
import java.util.Locale
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

/*
 * TripCalendar.swift: what a calendar says about a trip. Pure functions over plain classes.
 * Nothing in this file talks to a server, to Apple or to the calendar itself: CalendarWatch hands it the events.
 */

/** Trip dates to the thousandth, as both phones and the server read them. */
object TripInstant : KSerializer<Instant> {
    override val descriptor = PrimitiveSerialDescriptor("TripInstant", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Instant) = encoder.encodeString(value.truncatedTo(ChronoUnit.MILLIS).toString())
    override fun deserialize(decoder: Decoder): Instant = com.adityavaidya.chili.core.Dates.parse(decoder.decodeString()) ?: Instant.EPOCH
}

internal val distantPast: Instant = Instant.parse("0001-01-01T00:00:00Z")
internal val distantFuture: Instant = Instant.parse("4001-01-01T00:00:00Z")
/** Seconds, as Swift's Date adds them. */
internal fun Instant.adding(seconds: Double): Instant = plusMillis(Math.round(seconds * 1000))
/** Seconds from `o` to this one (timeIntervalSince). */
internal fun Instant.since(o: Instant): Double = Duration.between(o, this).toMillis() / 1000.0

/** One calendar event, copied off the phone's calendar. */
data class TripEvent(
    val id: String, val title: String, val location: String = "", val notes: String = "", val start: Instant, val end: Instant, val allDay: Boolean = false,
    /** Where it happens, when the event has a map pin. */
    val lat: Double? = null, val lng: Double? = null,
    /** On a calendar other people write in too, or an invitation somebody else made: the flight may be theirs. */
    val shared: Boolean = false,
    /** Marked "free" in the calendar: it's a note, not somewhere to be. */
    val free: Boolean = false,
    /** Comes back every week or month. */
    val repeats: Boolean = false,
)

/** A flight or a train. */
data class TripRide(
    val id: String, val kind: Kind, val from: TripCity?, val to: TripCity, val leaves: Instant, val lands: Instant,
    /** False for one written as an all-day event: the day is known, the hour isn't. */
    val timed: Boolean,
    /** Whose it is isn't clear, so it's asked about. */
    val maybeNotYours: Boolean,
) { enum class Kind { flight, train } }

data class TripStay(
    val id: String, val title: String,
    /** null: a hotel whose city the event doesn't say. */
    val city: TripCity?,
    /** First night, and the morning they leave. `checkOut` null: only the check-in is in the calendar. */
    val checkIn: TripDay, val checkOut: TripDay?, val lat: Double? = null, val lng: Double? = null,
    /** A place to sleep by its words. "Web Summit, Lisbon" for three days places the nights too, but it's where they spend the days. */
    val sleeps: Boolean = true,
)
data class TripTable(val id: String, val name: String, val start: Instant, val end: Instant, val city: TripCity?, val lat: Double?, val lng: Double?)
data class TripBusy(
    val id: String, val start: Instant, val end: Instant, val name: String = "", val lat: Double? = null, val lng: Double? = null,
    /** Set when it has no hours: the days it's on. */
    val days: List<TripDay>? = null,
)

/** A day with no time and no zone: "2027-01-03". */
@Serializable
data class TripDay(val y: Int, val m: Int, val d: Int) : Comparable<TripDay> {
    /** As the calendar rolls it: 31 February is 3 March. */
    private val date: LocalDate get() = LocalDate.of(y, 1, 1).plusMonths(m - 1L).plusDays(d - 1L)
    fun adding(n: Int): TripDay = of(date.plusDays(n.toLong()))
    fun days(to: TripDay): Int = ChronoUnit.DAYS.between(date, to.date).toInt()
    /** 1 Sunday … 7 Saturday. */
    val weekday: Int get() = date.dayOfWeek.value % 7 + 1
    fun at(hour: Double, zone: ZoneId): Instant {
        // Rounded: 8:20 as a part of an hour is a hair under, and came out as 8:19.
        val mins = Math.round(hour * 60)
        return ZonedDateTime.of(date.atStartOfDay().plusMinutes(mins), zone).toInstant()
    }
    val local: LocalDate get() = date
    override fun compareTo(other: TripDay): Int = compareValuesBy(this, other, { it.y }, { it.m }, { it.d })
    override fun toString(): String = String.format(Locale.ROOT, "%04d-%02d-%02d", y, m, d)

    companion object {
        fun of(l: LocalDate) = TripDay(l.year, l.monthValue, l.dayOfMonth)
        fun of(date: Instant, zone: ZoneId): TripDay = of(ZonedDateTime.ofInstant(date, zone).toLocalDate())
        val today: TripDay get() = of(Instant.now(), ZoneId.systemDefault())
        /** "2026-12-14", as visits keep their day. */
        fun of(key: String): TripDay? { val p = key.split("-").mapNotNull { it.toIntOrNull() }; return if (p.size == 3) TripDay(p[0], p[1], p[2]) else null }
    }
}

/** A trip as the calendar tells it. Nights it can't place are in `gaps`, to be asked about, never filled in. */
data class TripFound(
    val country: String, val first: TripDay,
    /** null: a one-way flight, or nothing that says when it ends. Asked. */
    val last: TripDay?,
    /** When they land and when they take off again, if the calendar has the hours. */
    val lands: Instant? = null, val leaves: Instant? = null,
    /** The city each night is in, keyed by the day the night starts. */
    val nights: Map<TripDay, TripCity> = emptyMap(),
    /** Runs of nights nobody can place. */
    val gaps: List<List<TripDay>> = emptyList(),
    /** Every city the calendar puts them in, in the order they get there. */
    val cities: List<TripCity> = emptyList(),
    val rides: List<TripRide> = emptyList(), val stays: List<TripStay> = emptyList(), val tables: List<TripTable> = emptyList(), val busy: List<TripBusy> = emptyList(),
    /** Where an event is, when they said so themselves because the event doesn't. By the event's id, and never off this phone. */
    val placed: Map<String, TripPoint> = emptyMap(),
) {
    val maybeNotYours: Boolean get() = rides.any { it.maybeNotYours }
    /** Everything with a time in it: what the days are planned around. */
    val fixed: List<TripFixed> get() {
        fun at(id: String, a: Double?, b: Double?): TripPoint? = placed[id] ?: a?.let { x -> b?.let { TripPoint(x, it) } }
        return tables.map { TripFixed(it.id, it.name, it.start, it.end, at(it.id, it.lat, it.lng), table = true) } +
            busy.map { TripFixed(it.id, it.name, it.start, it.end, at(it.id, it.lat, it.lng), days = it.days) } +
            stays.mapNotNull { s ->
                // Woken up there: from the morning after the first night to the morning they leave.
                val p = at(s.id, s.lat, s.lng)
                if (!s.sleeps || p == null) return@mapNotNull null
                val n = max(1, s.checkIn.days(s.checkOut ?: s.checkIn.adding(1)))
                TripFixed(s.id, s.title, distantPast, distantPast, p, days = (1..n).map { s.checkIn.adding(it) }, stay = true)
            }
    }

    /** The same trip, with one city under another's name. */
    fun calling(old: TripCity, new: TripCity): TripFound {
        fun f(c: TripCity) = if (c == old) new else c
        return copy(nights = nights.mapValues { f(it.value) }, cities = cities.map(::f).distinct(),
            rides = rides.map { it.copy(to = f(it.to), from = it.from?.let(::f)) }, stays = stays.map { it.copy(city = it.city?.let(::f)) }, tables = tables.map { it.copy(city = it.city?.let(::f)) })
    }
}

object TripCalendar {
    data class Read(val rides: List<TripRide> = emptyList(), val stays: List<TripStay> = emptyList(), val tables: List<TripTable> = emptyList(), val busy: List<TripBusy> = emptyList())

    // MARK: Reading one event

    private val flightWords = setOf("flight", "fly", "flying", "vuelo", "vuelos", "voo", "voos", "volo", "samolot", "flights")
    private val trainWords = setOf("train", "tren", "trem", "comboio", "treno", "pociag", "frecciarossa", "trenitalia", "italo", "eurostar", "renfe", "ave", "tgv", "shinkansen", "thalys", "intercity", "pendolino")
    private val stayWords = setOf("hotel", "airbnb", "hostel", "resort", "booking.com", "apartment", "apartamento", "alojamiento", "alojamento", "hospedagem", "hospedaje", "estancia", "estadia", "pousada", "hostal", "pensao", "agriturismo", "ryokan", "riad", "albergo", "nocleg", "villa")
    private val stayPhrases = listOf("stay at", "staying at", "stay in", "staying in", "check in", "checkin", "check out", "checkout")
    private val mealWords = setOf("dinner", "lunch", "brunch", "breakfast", "supper", "drinks", "cena", "almuerzo", "comida", "desayuno", "copas", "jantar", "almoco", "pequeno almoco", "obiad", "kolacja", "sniadanie", "aperitivo", "pranzo", "coffee", "table", "mesa", "tavolo", "stolik", "reservation", "reserva", "rezerwacja", "prenotazione", "restaurant", "restaurante", "ristorante", "trattoria", "osteria", "opentable", "resy", "thefork", "sevenrooms")
    private val checkOutWords = listOf("check out", "checkout", "salida del hotel", "saida do hotel", "wymeldowanie")

    private fun Set<String>.meets(o: Set<String>) = any { it in o }

    fun read(events: List<TripEvent>, home: ZoneId, also: List<TripCity> = emptyList()): Read {
        val rides = mutableListOf<TripRide>(); val stays = mutableListOf<TripStay>(); val tables = mutableListOf<TripTable>(); val busy = mutableListOf<TripBusy>()
        val outs = mutableListOf<Pair<TripDay, TripCity?>>()
        for (e in events) {
            val ride = ride(e, home, also)
            if (ride != null) { rides += ride; continue }
            if (isCheckOut(e)) { val c = cityOf(e, also); outs += TripDay.of(e.start, if (e.allDay) home else c?.zone ?: home) to c; continue }
            val s = stay(e, home, also)
            if (s != null) {
                stays += s
                if (!s.sleeps && e.allDay && !e.shared) wholeDays(e, home)?.let { busy += it }
                continue
            }
            // A conference with no hours says where they'll be. Phones mark every all-day event "free", so that isn't read here;
            // one with no pin is a birthday or a note.
            if (e.allDay && !e.shared) { val d = wholeDays(e, home); if (d != null) { busy += d; continue } }
            if (e.allDay || e.free || e.end <= e.start || e.end.since(e.start) >= 16 * 3600) continue
            // Drinks and coffee leave the meal beside them open; dinner is dinner.
            val name = tableName(e)
            if (name != null && !isDrinks(e.title)) {
                // "Lunch with Sam" every Friday, with no word of where: that's at home, and nobody has it in Lisbon.
                if (e.repeats && e.lat == null && cityOf(e, also) == null) continue
                tables += TripTable(e.id, name, e.start, e.end, cityOf(e, also), e.lat, e.lng)
            }
            // The match on a fixtures calendar and a partner's dentist don't take up this person's lunch.
            else if (!e.shared) busy += TripBusy(e.id, e.start, e.end, name ?: e.title.trim(), e.lat, e.lng)
        }
        // "Check out" is its own event for some hotels: it closes the latest stay still open.
        for ((day, city) in outs.sortedBy { it.first }) {
            val i = stays.indices.filter { stays[it].checkOut == null && stays[it].checkIn < day && (city == null || stays[it].city == null || city == stays[it].city) }.maxByOrNull { stays[it].checkIn }
            if (i != null) stays[i] = stays[i].copy(checkOut = day)
        }
        // The same flight on two calendars is one flight.
        val seen = HashSet<String>()
        val once = rides.sortedWith(compareBy({ it.leaves }, { if (it.maybeNotYours) 1 else 0 })).filter { seen.add("${it.to.key}|${it.leaves.epochSecond / 900}") }
        return Read(once, stays.sortedBy { it.checkIn }, tables, busy)
    }

    private fun wholeDays(e: TripEvent, home: ZoneId): TripBusy? {
        if (e.lat == null || e.lng == null) return null
        val a = TripDay.of(e.start, home); val b = maxOf(a, TripDay.of(e.end.adding(-1.0), home)); val n = min(30, a.days(b))
        return TripBusy(e.id, e.start, e.end, e.title.trim(), e.lat, e.lng, (0..n).map { a.adding(it) })
    }

    private fun words(s: String) = TripCities.words(s)

    /** Where an event is, from its place and then its title. A pin is matched to the nearest city we have a position for. */
    private fun cityOf(e: TripEvent, also: List<TripCity>): TripCity? {
        // An address reads from the street to the country, so the last city in it is the city.
        TripCities.find(e.location, also).lastOrNull()?.let { return it.city }
        TripCities.find(e.title, also).lastOrNull { it.sure }?.let { return it.city }
        val lat = e.lat ?: return null; val lng = e.lng ?: return null
        return also.mapNotNull { c -> c.point?.let { c to km(lat, lng, it.lat, it.lng) } }.minByOrNull { it.second }?.takeIf { it.second < 25 }?.first
    }

    fun km(a: Double, b: Double, c: Double, d: Double): Double {
        val r = PI / 180; val x = (d - b) * r * cos((a + c) / 2 * r); val y = (c - a) * r
        return 6371 * sqrt(x * x + y * y)
    }

    private val flightNumber = Regex("""\b([A-Z]{2}|[A-Z][0-9]|[0-9][A-Z]) ?[0-9]{1,4}\b""")
    private fun ride(e: TripEvent, home: ZoneId, also: List<TripCity>): TripRide? {
        val title = words(e.title); val set = title.toSet()
        val codes = TripCities.codes(e.title)
        val number = flightNumber.containsMatchIn(e.title)
        val plane = "✈" in e.title || set.meets(flightWords) || (title.firstOrNull() == "lot" && title.getOrNull(1) == "do")
        // "Leg day / train" isn't a train: it needs to name a city too.
        val train = set.meets(trainWords)
        // A check-in reminder isn't the flight, and "delayed flight claim" names no route.
        if (!(plane || train || codes.size >= 2 || (number && (codes.isNotEmpty() || TripCities.codes(e.notes).size >= 2)))) return null
        val f = TripCities.fold(e.title)
        if ("check in" in f || "checkin" in f) return null

        var from: TripCity? = null; var to: TripCity? = null
        if (codes.size >= 2) { from = codes[0]; to = codes[1] }
        else {
            val hits = TripCities.find(e.title, also)
            val marks = setOf("to", "a", "para", "do", "till", "until"); val sources = setOf("from", "de", "desde", "da", "z", "ze")
            for (h in hits) {
                val before = title.getOrNull(h.start - 1) ?: ""
                if (before in sources) from = from ?: h.city else if (before in marks) to = h.city
            }
            // "Milan - Rome", "Dubai Milan EK 91": first is from, second is to.
            val rest = hits.map { it.city }.filter { it != from && it != to }
            if (to == null && from == null && rest.size >= 2) { from = rest[0]; to = rest[1] }
            else if (to == null && rest.isNotEmpty()) to = rest.last()
            else if (from == null && rest.isNotEmpty()) from = rest.first()
            if (to == null) to = codes.firstOrNull()
        }
        // What the title leaves out is often in the place ("Dubai (DXB)") or the notes ("DXB 08:55 – MXP 12:40").
        if (from == null || to == null) {
            val more = TripCities.codes(e.notes)
            if (more.size >= 2) { from = from ?: more[0]; to = to ?: more.drop(1).firstOrNull { it != from } }
            val place = TripCities.codes(e.location) + TripCities.find(e.location, also).map { it.city }
            if (from == null) from = place.firstOrNull { it != to }
            if (to == null && from != null) to = place.firstOrNull { it != from }
        }
        if (to == null || to == from) return null
        val timed = !e.allDay && e.end > e.start && e.end.since(e.start) < 24 * 3600
        return TripRide(e.id, if (train && !plane) TripRide.Kind.train else TripRide.Kind.flight, from, to, e.start, if (timed) e.end else e.start, timed, e.shared || someoneElse(e.title))
    }

    private val theirs = Regex("""\p{L}['’]s? (flight|train|hotel|trip)\b""", RegexOption.IGNORE_CASE)
    private val named = Regex("""\b(?:[Vv]uelo|[Vv]oo|[Tt]ren|[Tt]rem|[Cc]omboio|[Ll]ot|[Vv]olo) (?:de|do|da|di) (\p{Lu}\p{L}+)""")
    /** "Ana's flight to Milan", "Vuelo de Ana a Milán", "Mum lands": named after somebody. */
    private fun someoneElse(t: String): Boolean {
        if (theirs.containsMatchIn(t)) return true
        named.find(t)?.let { return TripCities.named(it.groupValues[1]) == null && TripCities.find(t).firstOrNull()?.start != 2 }
        return words(t).firstOrNull() in setOf("mum", "mom", "dad", "mama", "papa", "mae", "pai", "tata")
    }

    private fun isCheckOut(e: TripEvent): Boolean {
        val t = TripCities.fold(e.title)
        return checkOutWords.any { it in t } && !("check in" in t || "checkin" in t)
    }

    private fun stay(e: TripEvent, home: ZoneId, also: List<TripCity>): TripStay? {
        val t = TripCities.fold(e.title); val set = words(e.title).toSet()
        // "Online check-in, flight EK 91" is for the plane, and dinner at a hotel is dinner.
        if (set.meets(flightWords) || "online check in" in t) return null
        val named = set.meets(stayWords) || stayPhrases.any { t.startsWith(it) || " $it" in t }
        val long = e.end.since(e.start) > 16 * 3600
        if (!long && set.meets(mealWords)) return null
        val city = cityOf(e, also)
        // Two days or more in a city, whatever it's called: "Milan", "Rome offsite". One all-day event isn't a night there.
        val nightsAway = if (e.allDay) e.end.since(e.start) > 36 * 3600 else long
        if (!(named || (nightsAway && city != null && TripCities.find(e.title + " " + e.location, also).any { it.sure }))) return null
        // All-day events carry no zone: they're the days as written, in the phone's own.
        val zone = if (e.allDay) home else city?.zone ?: home
        val first = TripDay.of(e.start, zone)
        var last: TripDay? = null
        if (e.allDay) {
            // An all-day event ends just before midnight on its last day. A stay written as "3 to 6 January" is left on the 6th.
            val l = TripDay.of(e.end.adding(-1.0), zone)
            last = if (l > first) l else if (named && "check" !in t) first.adding(1) else null
        } else if (long) last = TripDay.of(e.end, zone)
        return TripStay(e.id, e.title, city, first, last, e.lat, e.lng, named)
    }

    private val drinkWords = setOf("drinks", "copas", "coffee", "cafe", "drinki", "kawa", "aperitivo")
    private val sitDownWords = setOf("dinner", "lunch", "brunch", "breakfast", "supper", "cena", "almuerzo", "comida", "desayuno", "jantar", "almoco", "obiad", "kolacja", "sniadanie", "pranzo",
        // "Table at Café Kitsuné" is a table.
        "table", "mesa", "tavolo", "stolik", "reservation", "reserva", "rezerwacja", "prenotazione", "restaurant", "restaurante", "ristorante")
    fun isDrinks(title: String): Boolean { val w = words(title).toSet(); return w.meets(drinkWords) && !w.meets(sitDownWords) }

    /** A table: a meal word, or a place in the title the way booking emails write it. */
    private fun tableName(e: TripEvent): String? {
        if (!words(e.title).toSet().meets(mealWords)) return null
        (placeInTitle(e.title) ?: tableIn(e.title))?.let { return it }
        // "Dinner" with the restaurant in its place.
        val first = e.location.split('\n', ',').first().trim()
        return first.ifEmpty { e.title.trim() }
    }

    private val edges = Regex("""^[\s\p{P}]+|[\s\p{P}]+$""")
    /** "Dinner at Burnt Ends", "Drinks @ Atlas", "Reservation at X", "Reservation: X", "X reservation" → the place. */
    fun placeInTitle(title: String?): String? {
        var t = title?.trim()?.ifEmpty { null } ?: return null
        fun clean(s: String): String? = edges.replace(s, "").takeIf { it.length >= 3 }
        for (prefix in listOf("reservation:", "reservation -", "booking:", "booking -", "table at", "table:"))
            if (t.lowercase().startsWith(prefix)) return clean(t.drop(prefix.length))?.let { placeInTitle("at $it") ?: it }
        for (suffix in listOf(" reservation", " booking", " table"))
            if (t.lowercase().endsWith(suffix)) { t = t.dropLast(suffix.length); if (" at " !in t.lowercase() && "@" !in t) return clean(t) }
        for (sep in listOf(" @ ", "@", " at ")) {
            val i = t.lastIndexOf(sep, ignoreCase = true)
            // "Dinner at 8" isn't a place.
            if (i >= 0) clean(t.substring(i + sep.length))?.let { n -> if (n.any { it.isLetter() } && !n.lowercase().endsWith("pm") && !n.lowercase().endsWith("am")) return n }
        }
        return null
    }
    private val tableHere = Regex("""^(?:cena|almuerzo|comida|jantar|almoço|pranzo|mesa|reserva)\s+(?:en|em|no|na|da|a)\s+""", RegexOption.IGNORE_CASE)
    /** The same in Spanish, Portuguese and Italian: "Cena en Roscioli", "Jantar no Belcanto". */
    fun tableIn(title: String): String? {
        val r = tableHere.find(title) ?: return null
        val n = title.substring(r.range.last + 1).trim()
        return if (n.length >= 3 && n.any { it.isLetter() }) n else null
    }

    // MARK: Putting a trip together

    /** Trips the calendar has a flight or a train for, soonest first: to somewhere they don't live. Flying home isn't a trip. */
    fun ahead(r: Read, now: Instant, home: ZoneId): List<TripFound> {
        val today = TripDay.of(now, home); val rides = r.rides.sortedBy { it.leaves }
        // Where the phone's own clock is.
        val here = rides.flatMap { listOfNotNull(it.from, it.to) }.filter { it.zone?.id == home.id }.map { it.country }.toSet()
        // They flew here lately: they live where that flight left from, and going back there isn't a trip either.
        val from = rides.lastOrNull { it.leaves <= now && it.to.country in here && it.from != null && it.from.country !in here }?.from?.country
        val lives = here + listOfNotNull(from)
        return (rides.filter { it.leaves > now }.map { it.to.country }.toSet() - lives).flatMap { c ->
            trips(r, c, now = now, home = home).filter { t -> t.first >= today && t.rides.any { it.to.country == c && it.from?.country != c } }
        }.sortedBy { it.first }
    }
    /** Every trip to a country (or to one city of it) that isn't over, soonest first. Two of them means asking which. */
    fun trips(r: Read, country: String, city: TripCity? = null, now: Instant, home: ZoneId): List<TripFound> {
        val rides = r.rides.filter { it.to.country == country || it.from?.country == country }.sortedBy { it.leaves }
        val stays = r.stays.filter { it.city?.country == country }
        var out = mutableListOf<TripFound>()
        var open: TripFound? = null
        fun close() { open?.let { out += it }; open = null }
        for (x in rides) {
            val o = open
            if (x.to.country == country && x.from?.country != country) {
                // Landing while already there: the way home isn't in the calendar, so that one ended somewhere before this.
                // Two people's flights on one day are one trip, asked about.
                val l = o?.rides?.firstOrNull()
                if (o != null && l != null && x.leaves.since(l.leaves) < 36 * 3600) { open = o.copy(rides = o.rides + x); continue }
                close()
                val z = x.to.zone ?: home
                open = TripFound(country, TripDay.of(x.lands, if (x.timed) z else home), null, lands = if (x.timed) x.lands else null, rides = listOf(x))
            } else if (x.from?.country == country && x.to.country != country) {
                val z = x.from.zone ?: home; val day = TripDay.of(x.leaves, if (x.timed) z else home)
                val t = o ?: run {
                    // Only the way home is there. The stays before it say when it began, or it's asked.
                    val before = stays.firstOrNull { it.checkIn < day && it.checkIn.days(day) < 60 }
                    TripFound(country, before?.checkIn ?: day, null)
                }
                open = t.copy(last = day, leaves = if (x.timed) x.leaves else null, rides = t.rides + x)
                close()
            } else open = o?.copy(rides = o.rides + x) ?: TripFound(country, TripDay.of(x.leaves, if (x.timed) x.from?.zone ?: home else home), null, rides = listOf(x))
        }
        close()
        // Stays with no flight: driving there, or the flight is in an email. Ones close together are one trip.
        for (s in stays) {
            val firsts = out.map { it.first }
            val i = out.indexOfFirst { t ->
                if (t.rides.isEmpty()) return@indexOfFirst false
                val to = t.last ?: firsts.filter { it > t.first }.minOrNull()?.adding(-1) ?: t.first.adding(45)
                s.checkIn.adding(1) >= t.first && s.checkIn <= to
            }
            if (i >= 0) {
                var t = out[i].copy(stays = out[i].stays + s)
                if (t.lands == null && t.rides.none { it.to.country == country && it.from?.country != country }) t = t.copy(first = minOf(t.first, s.checkIn))
                out[i] = t; continue
            }
            val j = out.indexOfFirst { it.rides.isEmpty() && (it.last ?: it.first).days(s.checkIn) <= 4 }
            if (j >= 0) out[j] = out[j].copy(stays = out[j].stays + s, last = s.checkOut?.let { maxOf(out[j].last ?: it, it) } ?: out[j].last)
            else out += TripFound(country, s.checkIn, s.checkOut, stays = listOf(s))
        }
        out = out.filter { t -> (t.last ?: t.stays.mapNotNull { it.checkOut }.maxOrNull() ?: t.first.adding(1)) >= TripDay.of(now, home) }.map { t0 ->
            // A one-way flight with a hotel after it: the hotel says when it ends only as far as it goes, so it's still asked.
            val until = t0.last ?: t0.stays.map { it.checkOut ?: it.checkIn.adding(1) }.maxOrNull()
            val zone = t0.rides.firstOrNull()?.to?.zone ?: t0.stays.firstOrNull()?.city?.zone ?: home
            place(around(t0, r) { d -> val x = TripDay.of(d, zone); x >= t0.first && x <= (until ?: t0.first.adding(60)) }, home)
        }.toMutableList()
        return out.filter { city == null || city in it.cities || it.cities.isEmpty() }.sortedBy { it.first }
    }

    private fun around(t: TripFound, r: Read, inside: (Instant) -> Boolean): TripFound = t.copy(
        tables = r.tables.filter { inside(it.start) && (it.city == null || it.city.country == t.country) },
        busy = r.busy.filter { b -> b.days?.any { it >= t.first && it <= (t.last ?: t.first.adding(60)) } ?: inside(b.start) })

    /** A trip whose days they said themselves, with what the calendar has on those days. */
    fun attach(r: Read, to: TripFound, home: ZoneId): TripFound {
        val last = to.last ?: return to
        val zone = to.nights.minByOrNull { it.key }?.value?.zone ?: to.cities.firstOrNull()?.zone ?: home
        val t = around(to, r) { val x = TripDay.of(it, zone); x >= to.first && x <= last }
        // Their hotel, when it has a pin: the nights are as they said, and the mornings start from there.
        return if (t.stays.isNotEmpty()) t else t.copy(stays = r.stays.filter { s -> s.sleeps && s.lat != null && s.checkIn < last && (s.checkOut ?: s.checkIn.adding(1)) > t.first && (s.city?.let { it in t.nights.values } ?: true) })
    }

    data class Leg(val city: TripCity, val from: TripDay, val nights: Int)
    /** The nights in a row, each city with its first night and how many. */
    fun legs(t: TripFound): List<Leg> {
        val out = mutableListOf<Leg>()
        for (d in t.nights.keys.sorted()) {
            val c = t.nights[d]!!; val l = out.lastOrNull()
            if (l != null && l.city == c && l.from.adding(l.nights) == d) out[out.size - 1] = l.copy(nights = l.nights + 1) else out += Leg(c, d, 1)
        }
        return out
    }
    /** The night a city gives to the next one, or takes from it: nobody loses their last night. */
    fun move(t: TripFound, after: Int, by: Int): TripFound {
        val l = legs(t)
        if (after !in l.indices || after + 1 !in l.indices || by == 0) return t
        val n = max(1 - l[after].nights, min(l[after + 1].nights - 1, by)); val edge = l[after + 1].from
        val nights = t.nights.toMutableMap()
        if (n > 0) for (k in 0 until n) nights[edge.adding(k)] = l[after].city else if (n < 0) for (k in 1..-n) nights[edge.adding(-k)] = l[after + 1].city
        return t.copy(nights = nights)
    }

    /** Which city each night is in, by what the calendar says and nothing else. */
    fun place(t: TripFound, home: ZoneId): TripFound {
        /** Being somewhere: from a day, and (for a hotel) until one. */
        data class Mark(val day: TripDay, val city: TripCity, val arrives: Boolean, val at: Instant)
        var marks = mutableListOf<Mark>()
        val nights = LinkedHashMap<TripDay, TripCity>(); val gaps = mutableListOf<List<TripDay>>(); val cities = mutableListOf<TripCity>()
        for (x in t.rides) {
            if (x.to.country == t.country) marks += Mark(TripDay.of(x.lands, if (x.timed) x.to.zone ?: home else home), x.to, true, x.lands)
            if (x.from?.country == t.country) marks += Mark(TripDay.of(x.leaves, if (x.timed) x.from.zone ?: home else home), x.from, false, x.leaves)
        }
        marks = marks.sortedBy { it.at }.toMutableList()
        for (s in t.stays) {
            val c = s.city ?: continue
            var d = s.checkIn
            // Only the check-in is known: one night, or on to the next thing that says they're still in that city.
            val next = marks.firstOrNull { !it.arrives && it.day > s.checkIn }
            val out = s.checkOut ?: if (next != null && next.city == c && t.stays.none { it.checkIn > s.checkIn && it.checkIn < next.day }) next.day else s.checkIn.adding(1)
            while (d < out) { if (t.last == null || d < t.last) nights[d] = c; d = d.adding(1) }
        }
        val end = t.last ?: nights.keys.maxOrNull()?.adding(1) ?: t.first
        // With no hotel at all, arriving in a city and leaving from the same one places the nights between.
        // A hotel that covers only some of the nights doesn't place the others: those are asked about.
        for ((a, b) in marks.zipWithNext()) if (a.arrives && !b.arrives && a.city == b.city) {
            val between = (0 until max(0, a.day.days(b.day))).map { a.day.adding(it) }
            if (between.all { nights[it] == null }) for (d in between) nights[d] = a.city
        }
        // The last thing it says is that they get somewhere, and no hotel says otherwise: that's where they are from then on.
        marks.lastOrNull()?.let { l -> if (l.arrives && t.last != null && t.stays.none { it.city != null && it.checkIn >= l.day.adding(-1) }) {
            var x = l.day; while (x < end) { if (nights[x] == null) nights[x] = l.city; x = x.adding(1) }
        } }
        var run = mutableListOf<TripDay>(); var d = t.first
        while (d < end) {
            if (nights[d] == null) run += d else if (run.isNotEmpty()) { gaps += run; run = mutableListOf() }
            d = d.adding(1)
        }
        if (run.isNotEmpty()) gaps += run
        val seen = marks.map { it.day to it.city } + nights.map { it.key to it.value } + t.tables.mapNotNull { b -> b.city?.let { TripDay.of(b.start, it.zone ?: home) to it } }
        for ((_, c) in seen.sortedBy { it.first }) if (c !in cities) cities += c
        return t.copy(nights = nights, gaps = gaps, cities = cities)
    }

    /** Their answer to "Where are you on Thursday and Friday?". */
    fun answer(t: TripFound, days: List<TripDay>, city: TripCity): TripFound {
        val nights = t.nights + days.associateWith { city }
        val gaps = t.gaps.flatMap { g ->
            val r = mutableListOf<MutableList<TripDay>>()
            for (d in g) { if (nights[d] != null) continue; val l = r.lastOrNull(); if (l != null && l.last().adding(1) == d) l += d else r += mutableListOf(d) }
            r
        }
        return t.copy(nights = nights, gaps = gaps, cities = if (city in t.cities) t.cities else t.cities + city)
    }
}
