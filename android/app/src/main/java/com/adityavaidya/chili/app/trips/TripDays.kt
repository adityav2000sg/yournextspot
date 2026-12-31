package com.adityavaidya.chili.app.trips

import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.max
import kotlin.math.min

/* TripDays.swift: laying out the days. Pure. */

/** A place that could be in a trip, already found on Apple Maps, so its position is real. */
@Serializable
data class TripSpot(
    val id: String, val name: String,
    /** "restaurant", "coffee" or "bar", as Experience writes them. */
    val kind: String, val lat: Double, val lng: Double, val votes: List<Vote> = emptyList(), val score: Double = 0.0,
    /** One of their most loved dishes, when this is a place for it. */
    val dish: String? = null,
    val onHitList: Boolean = false,
    /** Their own best verdict here, 1 to 5. */
    val verdict: Int? = null,
    /** 1 Sunday … 7 Saturday, when the days it's shut are known. */
    val closed: Set<Int> = emptySet(),
    val pricey: Boolean = false,
    /** Their own photo of it, by its file on this phone. */
    val photo: String? = null,
    /** Its hours as OpenStreetMap writes them, when they're known. */
    val hours: String? = null,
) { @Serializable data class Vote(val kind: String, val line: String, val source: String? = null, val url: String? = null) }

/** The numbers are in saved trips, so the later two follow the first three. `order` is their place in a day. */
@Serializable(with = TripSlotSerializer::class)
enum class TripSlot(val raw: Int, val order: Int) {
    morning(0, 0), lunch(1, 1), evening(2, 3), afternoon(3, 2), late(4, 4);
    companion object {
        /** The ones every day has. A stop in the afternoon and one late are only there beside something already booked. */
        val everyDay = listOf(morning, lunch, evening)
        val inOrder = compareBy<TripSlot> { it.order }
        fun of(raw: Int) = entries.first { it.raw == raw }
    }
}
object TripSlotSerializer : KSerializer<TripSlot> {
    override val descriptor = PrimitiveSerialDescriptor("TripSlot", PrimitiveKind.INT)
    override fun serialize(encoder: Encoder, value: TripSlot) = encoder.encodeInt(value.raw)
    override fun deserialize(decoder: Decoder) = TripSlot.of(decoder.decodeInt())
}

@Serializable
data class TripMeal(
    val slot: TripSlot, val what: What, val city: TripCity,
    /** When to be there. Null in trips from before 1.3.7, and for a table, which has its own time. */
    @Serializable(with = TripInstant::class) val at: Instant? = null,
    /** What it's close to. Off this phone it's left out. */
    val near: TripNear? = null,
) {
    /** Exactly one of the two, written the way Swift writes an enum with a value: {"spot":{"_0":{…}}} or {"booked":{…}}. */
    @Serializable data class What(val spot: Box? = null, val booked: Booked? = null)
    @Serializable data class Box(@SerialName("_0") val value: TripSpot)
    @Serializable data class Booked(val id: String, val name: String, @Serializable(with = TripInstant::class) val at: Instant)
    val id: String get() = what.spot?.let { "${slot.raw}-${it.value.id}" } ?: "${slot.raw}-b-${what.booked?.id}"
    val spot: TripSpot? get() = what.spot?.value
    val booked: Booked? get() = what.booked
    fun with(s: TripSpot) = copy(what = What(Box(s)))
    companion object {
        fun of(slot: TripSlot, s: TripSpot, city: TripCity, at: Instant? = null, near: TripNear? = null) = TripMeal(slot, What(Box(s)), city, at, near)
        fun booked(slot: TripSlot, id: String, name: String, at: Instant, city: TripCity) = TripMeal(slot, What(booked = Booked(id, name, at)), city)
    }
}

@Serializable
data class TripDayPlan(
    val day: TripDay, val cities: List<TripCity>, val meals: List<TripMeal>,
    /** What the calendar has on this day. Off this phone it's left out. */
    val fixed: List<TripFixed>? = null,
) { val id: String get() = day.toString() }

object TripDays {
    data class Wants(
        val taste: TripTaste.Level = TripTaste.Level.none, val thrifty: Boolean = false,
        /** What they want found for them: coffee, lunch, dinner, a drink after it. Nobody gets three meals a day by rule. */
        val slots: Set<TripSlot> = TripSlot.everyDay.toSet(),
    )
    /**
     * What this person goes out for, from their own visits, as the first answer on "Is this right?". One in eight visits is a habit.
     * Under ten visits says nothing yet, so it's coffee, lunch and dinner. Lunch and dinner are always found.
     */
    fun usual(visits: List<TripSlot>): Set<TripSlot> {
        if (visits.size < 10) return TripSlot.everyDay.toSet()
        // Coffee is coffee, whether it's at ten or at four.
        val n = visits.map { if (it == TripSlot.afternoon) TripSlot.morning else it }.groupingBy { it }.eachCount()
        return n.filter { it.value * 8 >= visits.size }.keys + setOf(TripSlot.lunch, TripSlot.evening)
    }

    /** Which city a meal is in. Before noon on a day they move, they're still where they slept, unless a train says otherwise. */
    fun city(t: TripFound, d: TripDay, s: TripSlot, at: Instant): TripCity? {
        val here = ZoneId.systemDefault()
        t.rides.filter { it.timed && it.to.country == t.country && it.lands <= at && TripDay.of(it.lands, it.to.zone ?: here) == d }.maxByOrNull { it.lands }?.let { return it.to }
        if (d != t.last) t.rides.filter { it.timed && it.from?.country == t.country && it.leaves > at && TripDay.of(it.leaves, it.from.zone ?: here) == d }.minByOrNull { it.leaves }?.let { return it.from }
        if (d == t.last) t.rides.lastOrNull { it.from?.country == t.country && it.to.country != t.country }?.from?.let { f -> return if (s == TripSlot.morning) t.nights[d.adding(-1)] ?: f else f }
        if (s == TripSlot.morning) t.nights[d.adding(-1)]?.let { return it }
        return t.nights[d] ?: t.nights[d.adding(-1)]
    }

    data class Free(val at: Instant, val late: Boolean)
    /**
     * When to sit down for this meal, or null when there's no room. Two hours after landing, three before taking off, half an hour
     * from now, and not over a meeting. `late`: it's for a bar, the kitchens are closing.
     */
    fun free(t: TripFound, d: TripDay, s: TripSlot, zone: ZoneId, now: Instant, fixed: List<TripFixed>): Free? {
        val (after, before) = room(t, now); val taken = taken(t, fixed)
        TripFit.start(TripFit.window(s), d, zone, after, before, taken)?.let { return Free(it, s == TripSlot.evening && hour(it, zone) >= 21) }
        if (s != TripSlot.evening) return null
        // Something fills the evening: dinner before it.
        if (fixed.any { it.days == null && hour(it.start, zone) >= 18 }) TripFit.start(TripFit.early, d, zone, after, before, taken)?.let { return Free(it, false) }
        // It's late already, or a show has just ended: a drink.
        return TripFit.start(TripFit.window(TripSlot.late), d, zone, after, before, taken)?.let { Free(it, true) }
    }
    private fun room(t: TripFound, now: Instant): Pair<Instant, Instant?> =
        maxOf(now.adding(1800.0), t.lands?.adding(2.0 * 3600) ?: distantPast) to t.leaves?.adding(-3.0 * 3600)
    private fun taken(t: TripFound, fixed: List<TripFixed>): List<Span> =
        // On a train at lunch is not lunch.
        fixed.filter { it.days == null }.map(TripFit::takes) + t.rides.filter { it.timed && it.from?.country == t.country && it.to.country == t.country }.map { it.leaves.adding(-1800.0) to it.lands.adding(1800.0) }
    private fun hour(d: Instant, zone: ZoneId): Double { val z = ZonedDateTime.ofInstant(d, zone); return z.hour + z.minute / 60.0 }

    /** The slot a booked table takes. */
    fun slot(d: Instant, zone: ZoneId): TripSlot { val h = ZonedDateTime.ofInstant(d, zone).hour; return if (h < 11) TripSlot.morning else if (h < 17) TripSlot.lunch else TripSlot.evening }

    /** One place under two names: "Trippa" in a guide is "Trattoria Trippa" to a friend. Close together, and the same once the kind is set aside. */
    fun twins(a: TripSpot, b: TripSpot) = twins(a.name, a.lat, a.lng, b.name, b.lat, b.lng)
    fun twins(a: String, alat: Double, alng: Double, b: String, blat: Double, blng: Double): Boolean {
        fun own(s: String): Set<String> { val w = TripCities.words(s).toSet(); return (w - kinds).ifEmpty { w } }
        return TripCalendar.km(alat, alng, blat, blng) < 0.4 && own(a) == own(b)
    }
    private val kinds = setOf("the", "restaurant", "restaurante", "ristorante", "trattoria", "osteria", "pizzeria", "taverna", "tavern", "bistro", "brasserie", "cafe", "caffe", "coffee", "bar", "bakery", "roasters", "roastery", "da", "la", "le", "il", "el")

    fun worth(s: TripSpot, w: Wants): Double {
        var n = s.score
        if (s.onHitList) n += 20
        val kinds = s.votes.map { it.kind }.toSet()
        when (w.taste) {
            TripTaste.Level.deep -> { if ("friend" in kinds) n += 4; if (s.dish != null) n += 3; if (setOf("guide", "crowd").containsAll(kinds)) n -= 2 }   // they've done the famous ones
            TripTaste.Level.some -> { if ("friend" in kinds) n += 1; if (s.dish != null) n += 1 }
            TripTaste.Level.taste, TripTaste.Level.none -> if ("guide" in kinds) n += 2
        }
        if (w.thrifty && s.pricey) n -= 1
        return n
    }

    private class Open(val day: TripDay, val slot: TripSlot, val city: TripCity, val at: Instant, val late: Boolean, val by: TripFit.By?) { val key get() = "$day|${slot.raw}" }

    fun plan(t: TripFound, spots: Map<TripCity, List<TripSpot>>, loved: List<String> = emptyList(), wants: Wants = Wants(), now: Instant, home: ZoneId, here: TripPoint? = null): List<TripDayPlan> {
        val last = t.last ?: return emptyList()
        val used = HashSet<String>(); val had = mutableListOf<TripSpot>(); val dishes = HashSet<String>(); var again = false
        /** Days that already have an expensive meal: no second one that day, unless they put it on their own hit list. */
        val splurged = HashSet<TripDay>()
        val out = mutableListOf<TripDayPlan>()
        // One place on Apple Maps is one place, and one they rated Never or Not again isn't offered.
        val pool = spots.mapValues { (_, v) -> v.filter { (it.verdict ?: 5) > 2 }.sortedByDescending { worth(it, wants) } }
        val booked = t.tables.map { TripCities.fold(it.name) }.toSet() - ""

        /**
         * `beside`: something they're already going to, which counts for more than staying close to the day's other places.
         * `within`: only this close to it, or nothing.
         */
        fun pick(kinds: List<String>, c: TripCity, d: TripDay, near: TripSpot?, dish: String? = null, beside: TripPoint? = null, within: Double? = null): TripSpot? {
            fun ok(s: TripSpot): Boolean = s.kind in kinds && s.id !in used && had.none { twins(it, s) } && TripCities.fold(s.name) !in booked && d.weekday !in s.closed &&
                !(s.pricey && !s.onHitList && d in splurged) && !((s.verdict ?: 0) >= 4 && again) && (if (dish == null) s.dish?.let { it !in dishes } ?: true else s.dish == dish)
            val every = (pool[c] ?: emptyList()).filter { s -> ok(s) && (within == null || (beside != null && TripCalendar.km(beside.lat, beside.lng, s.lat, s.lng) <= within)) }
            // A tasting menu two nights running only when there's nothing else to eat.
            val calm = if (d.adding(-1) in splurged || d.adding(1) in splurged) every.filter { !it.pricey || it.onHitList } else every
            // A kilometre costs about as much as half a vote, so a day stays together without passing up the best place.
            val best = lastMax(calm.ifEmpty { every }) { s ->
                if (beside != null) worth(s, wants) - min(30.0, 2 * TripCalendar.km(beside.lat, beside.lng, s.lat, s.lng))
                else worth(s, wants) - (near?.let { min(8.0, 0.6 * TripCalendar.km(it.lat, it.lng, s.lat, s.lng)) } ?: 0.0)
            }
            if (best != null) { used += best.id; had += best; best.dish?.let { dishes += it }; if ((best.verdict ?: 0) >= 4) again = true; if (best.pricey) splurged += d }
            return best
        }

        val open = mutableListOf<Open>(); val fixed = HashMap<TripDay, MutableList<TripMeal>>(); val known = java.util.TreeMap<TripDay, List<TripFixed>>(); val stops = HashMap<TripDay, TripMeal>()
        fun base(d: TripDay) = t.nights[d] ?: t.nights[d.adding(-1)] ?: t.cities.firstOrNull()
        var d = t.first
        while (d <= last) {
            val base = base(d); val zone = base?.zone ?: home
            val today = TripFit.on(t, d, zone, base?.point)
            known[d] = today
            for (s in TripSlot.everyDay) {
                val b = today.firstOrNull { it.table && slot(it.start, zone) == s }
                if (b != null) {
                    (t.tables.firstOrNull { it.id == b.id }?.city ?: city(t, d, s, b.start) ?: base)?.let { fixed.getOrPut(d) { mutableListOf() } += TripMeal.booked(s, b.id, b.name, b.start, it) }
                    continue
                }
                if (s !in wants.slots) continue
                val f = free(t, d, s, zone, now, today) ?: continue; val c = city(t, d, s, f.at) ?: continue
                open += Open(d, s, c, f.at, f.late, TripFit.anchor(f.at, TripFit.window(s).length, today, s))
            }
            // A drink after dinner, when they want one and dinner isn't already a drink.
            if (TripSlot.late in wants.slots) {
                val dinner = open.lastOrNull { it.day == d && it.slot == TripSlot.evening }; val (after, before) = room(t, now); val w = TripFit.window(TripSlot.late)
                val from = maxOf(after, dinner?.at?.adding(TripFit.window(TripSlot.evening).length * 3600) ?: distantPast)
                if (dinner?.late != true) TripFit.start(w, d, zone, from, before, taken(t, today))?.let { at ->
                    city(t, d, TripSlot.late, at)?.let { open += Open(d, TripSlot.late, it, at, true, TripFit.anchor(at, w.length, today, TripSlot.late)) }
                }
            }
            d = d.adding(1)
        }
        val chosen = HashMap<String, TripSpot>()
        // A table they already have, or a day at a conference: coffee close to it first, while the best one there is still free.
        // One a day, a table's before a conference's, dinner's before lunch's.
        for ((day, today) in known) {
            val base = base(day); val zone = base?.zone ?: home; val (after, before) = room(t, now)
            for (e in today.filter { it.table || TripFit.long(it) }.sortedWith(compareByDescending<TripFixed> { if (it.table) 1 else 0 }.thenByDescending { it.start })) {
                // Coffee near the conference is already the morning's.
                if (!e.table && open.any { it.day == day && it.slot == TripSlot.morning && it.by?.event?.id == e.id }) continue
                if (TripSlot.morning !in wants.slots || stops[day] != null) continue
                val (slot, at) = TripFit.beside(e, day, zone, after, before, taken(t, today)) ?: continue
                val c = city(t, day, slot, at) ?: base ?: continue; val p = e.at ?: continue
                val s = pick(listOf("coffee"), c, day, null, beside = p, within = TripFit.close) ?: pick(listOf("coffee"), c, day, null, beside = p, within = TripFit.near) ?: continue
                stops[day] = TripMeal.of(slot, s, c, at, TripNear(e.id, TripCalendar.km(p.lat, p.lng, s.lat, s.lng), at < e.start))
            }
        }
        fun fits(dish: String, o: Open): Boolean {
            val kind = (pool[o.city] ?: emptyList()).firstOrNull { it.dish == dish }?.kind
            return if (kind == "coffee") o.slot == TripSlot.morning else o.slot != TripSlot.morning
        }
        // The dishes they love first, each at the best place for it, at dinner if there's one free.
        for (x in loved) {
            val places = open.filter { chosen[it.key] == null && it.by == null && !it.late && fits(x, it) }.sortedWith(compareBy({ if (it.slot == TripSlot.evening) 0 else 1 }, { it.day.toString() }))
            for (o in places) { val s = pick(listOf("restaurant", "coffee", "bar"), o.city, o.day, null, dish = x); if (s != null) { chosen[o.key] = s; break } }
        }
        // Then each day: dinner, lunch near it, coffee near lunch.
        for (day in open.map { it.day }.toSet().sorted()) {
            val mine = open.filter { it.day == day }
            var near = mine.firstNotNullOfOrNull { chosen[it.key] }
            for (s in listOf(TripSlot.evening, TripSlot.late, TripSlot.lunch, TripSlot.morning)) {
                val o = mine.firstOrNull { it.slot == s } ?: continue
                if (chosen[o.key] != null) continue
                val same = near?.takeIf { n -> (pool[o.city] ?: emptyList()).any { it.id == n.id } }
                // Today's next meal starts from where they are, when the phone knows and it's in this city.
                val first = mine.first().key == o.key
                val c = o.city.point
                val start = if (here != null && c != null && first && same == null && o.at.since(now) < 2.5 * 3600 && TripCalendar.km(here.lat, here.lng, c.lat, c.lng) < 40) here else null
                val by = o.by?.event?.at ?: start
                fun of(vararg k: String) = pick(k.toList(), o.city, day, same, beside = by)
                val p = when {
                    s == TripSlot.morning -> of("coffee")
                    s == TripSlot.late -> of("bar")
                    o.late -> of("bar") ?: of("restaurant")
                    else -> of("restaurant") ?: if (s == TripSlot.evening) of("bar") else null
                }
                if (p != null) { chosen[o.key] = p; near = p }
            }
        }
        d = t.first
        while (d <= last) {
            val picked = open.filter { it.day == d }.mapNotNull { o ->
                chosen[o.key]?.let { s ->
                    val near = o.by?.let { by -> by.event.at?.let { TripNear(by.event.id, TripCalendar.km(it.lat, it.lng, s.lat, s.lng), by.before) } }
                    TripMeal.of(o.slot, s, o.city, o.at, near?.takeIf { it.km <= TripFit.near })
                }
            }
            val meals = ((fixed[d] ?: emptyList<TripMeal>()) + picked + listOfNotNull(stops[d])).sortedBy { it.slot.order }
            val cities = meals.map { it.city }.distinct().ifEmpty { listOfNotNull(t.nights[d] ?: t.nights[d.adding(-1)]) }
            if (meals.isNotEmpty() || cities.isNotEmpty()) out += TripDayPlan(d, cities, meals, known[d]?.ifEmpty { null })
            d = d.adding(1)
        }
        return out
    }
    /** Swift's max(by:) gives the last of equals; Kotlin's gives the first. */
    private fun <T> lastMax(all: List<T>, n: (T) -> Double): T? { var best: T? = null; var top = 0.0; for (x in all) { val v = n(x); if (best == null || v >= top) { best = x; top = v } }; return best }

    // MARK: Swapping one place, without planning anything again

    /**
     * What to offer instead of one planned place, the best first: the same kind, nowhere else in the trip, not shut that day
     * and in that city. Only out of what was already found, so nothing is searched for.
     */
    fun swaps(m: TripMeal, day: TripDay, days: List<TripDayPlan>, pool: List<TripSpot>): List<TripSpot> {
        val now = m.spot ?: return emptyList()
        val had = days.flatMap { it.meals }.mapNotNull { it.spot }; val used = had.map { it.id }.toSet()
        // Beside something they're going to, close to that. Otherwise close to the place it stands in for.
        val from = m.near?.let { n -> days.firstOrNull { it.day == day }?.fixed?.firstOrNull { it.id == n.event }?.at } ?: TripPoint(now.lat, now.lng)
        return pool.filter { s ->
            s.kind == now.kind && s.id !in used && had.none { twins(it, s) } && day.weekday !in s.closed && (s.verdict ?: 5) > 2 &&
                TripCalendar.km(m.city.lat ?: now.lat, m.city.lng ?: now.lng, s.lat, s.lng) < 25
        }.sortedWith(compareByDescending<TripSpot> { worth(it, Wants()) - min(12.0, TripCalendar.km(from.lat, from.lng, it.lat, it.lng)) }.thenBy { it.id })
    }
    /** The same days with that one place changed. Everything else stays, its time too. */
    fun swapped(days: List<TripDayPlan>, day: TripDay, meal: String, s: TripSpot): List<TripDayPlan> = days.map { d ->
        val i = d.meals.indexOfFirst { it.id == meal && it.spot != null }
        if (d.day != day || i < 0) return@map d
        val near = d.meals[i].near?.let { n ->
            d.fixed?.firstOrNull { it.id == n.event }?.at?.let { e -> TripCalendar.km(e.lat, e.lng, s.lat, s.lng).let { k -> if (k <= TripFit.near) TripNear(n.event, k, n.before) else null } }
        }
        d.copy(meals = d.meals.toMutableList().also { it[i] = it[i].with(s).copy(near = near) })
    }
    /** What was found and not used, kept with the trip so a place can be swapped later: a few of every kind in every city. */
    fun spare(pools: Map<TripCity, List<TripSpot>>, days: List<TripDayPlan>, most: Int = 24): List<TripSpot> {
        val used = days.flatMap { it.meals }.mapNotNull { it.spot?.id }.toSet(); val each = max(4, most / max(1, pools.size))
        return pools.entries.sortedBy { it.key.key }.flatMap { (_, all) ->
            val left = all.filter { it.id !in used && (it.verdict ?: 5) > 2 }.sortedByDescending { worth(it, Wants()) }
            fun some(k: String, n: Int) = left.filter { it.kind == k }.take(n)
            some("restaurant", each / 2) + some("coffee", max(1, each / 4)) + some("bar", max(1, each / 4))
        }.map { it.copy(votes = it.votes.take(2)) }
    }
    /** Planned again for some days only: every other day is as it was, with its own places. */
    fun only(new: List<TripDayPlan>, days: Set<TripDay>, old: List<TripDayPlan>): List<TripDayPlan> = new.map { d -> if (d.day in days) d else old.firstOrNull { it.day == d.day } ?: d }
    /** The places those other days have: not to be picked a second time. */
    fun without(pool: List<TripSpot>, days: Set<TripDay>, old: List<TripDayPlan>): List<TripSpot> {
        val had = old.filter { it.day !in days }.flatMap { it.meals }.mapNotNull { it.spot }; val ids = had.map { it.id }.toSet()
        return pool.filter { s -> s.id !in ids && had.none { twins(it, s) } }
    }
    /** Whether two plans send them to the same places. The clock moves, and a new time is not a new plan. */
    fun same(a: List<TripDayPlan>, b: List<TripDayPlan>): Boolean {
        fun places(p: List<TripDayPlan>) = p.flatMap { d -> d.meals.mapNotNull { m -> m.spot?.let { "${d.day}|${it.id}" } } }
        return places(a) == places(b)
    }
}
