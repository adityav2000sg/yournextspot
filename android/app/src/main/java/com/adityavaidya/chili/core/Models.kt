package com.adityavaidya.chili.core

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.ui.graphics.Color
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Theme
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/*
 * The iPhone app's data, type for type (Models.swift, Brand.swift's Rating, Outlets.swift). Field names match the Swift ones,
 * so what one phone saves and the server sends read the same everywhere. Reading is forgiving: a missing or unknown value
 * falls back to a default instead of failing the whole file.
 */

// MARK: - Three experiences

@Serializable(with = ExperienceSerializer::class)
enum class Experience(val raw: String) {
    Restaurant("restaurant"), Coffee("coffee"), Bar("bar");

    val id get() = raw
    val title: String get() = when (this) { Restaurant -> L("Restaurants"); Coffee -> L("Cafés"); Bar -> L("Bars") }
    /** Never translated: it's also what a cuisine says when Apple gives only the kind. */
    val single: String get() = when (this) { Restaurant -> "Restaurant"; Coffee -> "Café"; Bar -> "Bar" }
    val icon: String get() = when (this) { Restaurant -> "fork.knife"; Coffee -> "cup.and.saucer.fill"; Bar -> "wineglass.fill" }
    val color: Color @Composable @ReadOnlyComposable get() = when (this) { Restaurant -> Theme.restaurant; Coffee -> Theme.coffee; Bar -> Theme.bar }
    /** Text and small icons in the kind's colour, straight on the page. */
    val textColor: Color @Composable @ReadOnlyComposable get() = when (this) { Restaurant -> Theme.restaurant; Coffee -> Theme.coffeeText; Bar -> Theme.barText }
    /** The glyph or text colour on a fill of `color`: honey and lime are too bright for white, so they get ink. */
    val onColor: Color get() = when (this) { Coffee, Bar -> Theme.inkOnLight; Restaurant -> Color.White }
    /** Tags that make sense anywhere in the world, at any hour. Stored in English, shown translated. */
    val vibes: List<String> get() = when (this) {
        Restaurant -> listOf("Date night", "With family", "With friends", "Solo", "Work meal", "Celebration", "Hidden gem", "Worth the wait", "Great service", "Great value", "Splurge", "Takeaway")
        Coffee -> listOf("Great coffee", "Good food", "Quiet", "Buzzy", "Good for working", "Grab and go", "Drive-thru", "Outdoor seats", "Open late", "Great value")
        Bar -> listOf("Cocktails", "Wine", "Beer", "Alcohol-free options", "Good food", "Rooftop", "Live music", "Buzzy", "Quiet", "Open late", "Great value")
    }

    data class Question(val key: String, val label: String, val placeholder: String, val legacy: List<String> = emptyList())

    /** The two questions every visit asks. */
    val questions: List<Question> get() {
        val cost = Question("cost", L("What did it cost?"), L("Roughly, in whatever you paid in"), listOf("The damage"))
        return when (this) {
            Restaurant -> listOf(Question("order", L("What did you order?"), L("The dish you'd fight someone for"), listOf("The dish")), cost)
            Coffee -> listOf(Question("order", L("What did you order?"), L("Flat white, iced latte, karak"), listOf("Your order")), cost)
            Bar -> listOf(Question("order", L("What were you drinking?"), L("Negroni, a pint, a soda"), listOf("Your poison")), cost)
        }
    }

    /** Six slots that cover the whole day. Restaurants name them by meal. Stored in English, shown translated. */
    val moments: List<String> get() = when (this) {
        Restaurant -> listOf("Breakfast", "Brunch", "Lunch", "Afternoon", "Dinner", "Late night")
        Coffee, Bar -> listOf("Early morning", "Morning", "Midday", "Afternoon", "Evening", "Late night")
    }

    /** 5–9, 9–12, 12–3, 3–6, 6–10, then late night until 5am. */
    fun moment(hour: Int): String {
        val slot = when { hour in 5..8 -> 0; hour in 9..11 -> 1; hour in 12..14 -> 2; hour in 15..17 -> 3; hour in 18..21 -> 4; else -> 5 }
        return moments[slot]
    }
    fun moment(at: Instant): String = moment(ZonedDateTime.ofInstant(at, ZoneId.systemDefault()).hour)
    val defaultMoment: String get() = moment(Instant.now())

    companion object {
        fun of(raw: String?): Experience = entries.firstOrNull { it.raw == raw } ?: Restaurant
        /** A readable label for an answer key, including ones saved by older builds. */
        fun answerLabel(key: String): String = when (key) {
            "order", "The dish", "Your order", "Your poison" -> L("Ordered")
            "cost", "The damage" -> L("Cost")
            "costTable" -> L("Whole table")
            else -> if (key.endsWith("?")) key.dropLast(1) else key
        }
    }
}

object ExperienceSerializer : KSerializer<Experience> {
    override val descriptor = PrimitiveSerialDescriptor("Experience", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Experience) = encoder.encodeString(value.raw)
    override fun deserialize(decoder: Decoder) = Experience.of(runCatching { decoder.decodeString() }.getOrNull())
}

/** `loc(...)` on the iPhone: a stored English word, shown in the reader's language. */
fun loc(s: String): String = L(s)

// MARK: - Rating: five playful steps

@Serializable(with = RatingSerializer::class)
enum class Rating(val raw: Int) {
    Never(1), Meh(2), Solid(3), GoBack(4), Obsessed(5);

    val id get() = raw
    val word: String get() = when (this) { Never -> L("Never again"); Meh -> L("Meh"); Solid -> L("Solid"); GoBack -> L("Would go back"); Obsessed -> L("Obsessed") }
    /** The verdict in an exported file: the same word in every language. */
    val exported: String get() = when (this) { Never -> "Never again"; Meh -> "Meh"; Solid -> "Solid"; GoBack -> "Would go back"; Obsessed -> "Obsessed" }
    val short: String get() = when (this) { Never -> L("Never"); Meh -> L("Meh"); Solid -> L("Solid"); GoBack -> L("Go back"); Obsessed -> L("Obsessed") }
    /** The verdict's badge symbol (SF name, see Sf). */
    val symbol: String get() = when (this) { Never -> "xmark"; Meh -> "minus"; Solid -> "hand.thumbsup.fill"; GoBack -> "arrow.uturn.backward"; Obsessed -> "heart.fill" }
    val line: String get() = when (this) {
        Never -> L("Life's too short."); Meh -> L("Fine. Forgettable."); Solid -> L("Did the job, happily.")
        GoBack -> L("Already planning round two."); Obsessed -> L("Tell everyone. Or no one.")
    }
    /** A chili ripening: ash, pale straw, honey, hot red, deep red. None is green: green reads as good. */
    val color: Color @Composable @ReadOnlyComposable get() {
        val dark = LocalDark.current
        return when (this) {
            Never -> if (dark) Color(0xFF7B736B) else Color(0xFF6B645C)
            Meh -> Color(0xFFE8CFA0)
            Solid -> Color(0xFFE09A2A)
            GoBack -> if (dark) Color(0xFFCC4039) else Color(0xFFC8332A)
            Obsessed -> if (dark) Color(0xFFB0142E) else Color(0xFF8E0F1E)
        }
    }
    /** Straw and honey are pale: what sits on them is dark ink. White on the rest. */
    val pale get() = this == Meh || this == Solid
    val on: Color get() = if (pale) Theme.inkOnLight else Color.White
    val markInk: Color @Composable @ReadOnlyComposable get() = if (pale) Theme.inkOnLight else color

    companion object {
        fun of(raw: Int?): Rating = entries.firstOrNull { it.raw == raw } ?: Solid
        /** The old 1 to 10 sample scores onto the five steps. */
        fun fromScore(score: Double): Rating = when { score >= 9 -> Obsessed; score >= 8 -> GoBack; score >= 7 -> Solid; score >= 5 -> Meh; else -> Never }
    }
}

object RatingSerializer : KSerializer<Rating> {
    override val descriptor = PrimitiveSerialDescriptor("Rating", PrimitiveKind.INT)
    override fun serialize(encoder: Encoder, value: Rating) = encoder.encodeInt(value.raw)
    override fun deserialize(decoder: Decoder) = Rating.of(runCatching { decoder.decodeInt() }.getOrNull())
}

/** Dates as the iPhone writes them to JSON: ISO 8601 instants. */
object InstantSerializer : KSerializer<Instant> {
    override val descriptor = PrimitiveSerialDescriptor("Instant", PrimitiveKind.STRING)
    override fun serialize(encoder: Encoder, value: Instant) = encoder.encodeString(value.toString())
    override fun deserialize(decoder: Decoder): Instant = Dates.parse(decoder.decodeString()) ?: Instant.EPOCH
}

object Dates {
    fun parse(s: String?): Instant? = s?.let { runCatching { Instant.parse(it) }.getOrNull() ?: runCatching { ZonedDateTime.parse(it).toInstant() }.getOrNull() }
}

// MARK: - Places and visits

@Serializable
data class Place(
    val id: String,
    val name: String = "",
    val experience: Experience = Experience.Restaurant,
    val cuisine: String = "",
    val area: String = "",
    val price: String = "",
    val lat: Double = 0.0,
    val lng: Double = 0.0,
    /** City name as Apple Maps gives it, e.g. "London". Cities group by this. */
    val city: String = "",
    /** ISO country code, for the flag. */
    val country: String = "",
) {
    // Two places are the same place when their ids are, as on the iPhone.
    override fun equals(other: Any?) = other is Place && other.id == id
    override fun hashCode() = id.hashCode()

    /** A cuisine worth showing (Apple's generic category isn't one). */
    val realCuisine: String? get() {
        val c = cuisine.trim()
        return if (c.isEmpty() || Experience.entries.any { it.single == c }) null else c
    }
    val subtitle: String get() = listOfNotNull(realCuisine?.let(::loc), area.ifEmpty { null }).joinToString(", ").ifEmpty { city }

    /** Which city a spot belongs to; area only as a last resort. */
    val cityKey: String get() = cityName.ifEmpty { area.ifEmpty { "Elsewhere" } }

    /** The city to show and group by. In a city-state the country is the city. */
    val cityName: String get() {
        cityState(country, lat, lng)?.let { return it }
        if (country.uppercase() == "ID") {
            listOf("Kabupaten ", "Kota ").firstOrNull { city.startsWith(it) }?.let { kind -> if (city.length > kind.length) return city.drop(kind.length) }
        }
        return city
    }

    /** The line under an area's name: its city, or the country where there's no city to name. */
    val areaCityLine: String get() {
        val name = cityName
        if (name.isNotEmpty() && name != (Areas.name(this) ?: area)) return name
        return if (country.isEmpty()) "" else Locale("", country.uppercase()).getDisplayCountry(Locale.forLanguageTag(L10n.language))
    }

    /** The same place under another kind. A cuisine that only repeated the old kind changes with it. */
    fun filed(e: Experience): Place = if (e == experience) this else copy(experience = e, cuisine = if (cuisine == experience.single) e.single else cuisine)

    companion object {
        /** Countries that are one city. */
        val cityStates = mapOf("SG" to "Singapore", "HK" to "Hong Kong", "MO" to "Macau", "MC" to "Monaco", "VA" to "Vatican City", "GI" to "Gibraltar")
        private val cityStateBoxes = listOf(
            Triple("Singapore", 1.15..1.48, 103.59..104.10),
            Triple("Hong Kong", 22.13..22.57, 113.82..114.45),
        )
        fun cityState(country: String, lat: Double, lng: Double): String? {
            val cc = country.uppercase()
            cityStates[cc]?.let { return it }
            // Nobody says they went to Kabupaten Badung. Seminyak, Ubud and the rest are Bali.
            if (cc == "ID" && lat in -8.95..-8.05 && lng in 114.43..115.75) return "Bali"
            if (cc.isNotEmpty() || (lat == 0.0 && lng == 0.0)) return null
            return cityStateBoxes.firstOrNull { lat in it.second && lng in it.third }?.first
        }
    }
}

/** A spot's neighbourhood name, when it has one worth showing (MapName.swift / Precincts.swift fill this in). */
object Areas {
    /** Set by the area-names port; until then the stored area is the name. */
    @Volatile var resolver: (Place) -> String? = { p -> p.area.trim().ifEmpty { null } }
    fun name(p: Place): String? = resolver(p)
}

val Place.areaName: String? get() = Areas.name(this)

@Serializable
data class Visit(
    /** Our client key, stable across devices. */
    val id: String,
    val place: Place,
    @Serializable(with = InstantSerializer::class) val visitDate: Instant,
    val moment: String = "",
    val rating: Rating = Rating.Solid,
    val rank: Int? = null,
    val vibes: List<String> = emptyList(),
    val answers: Map<String, String> = emptyMap(),
    val note: String = "",
    val with: List<String> = emptyList(),
    val photoFiles: List<String> = emptyList(),
    /** Short clips, stored like photos. */
    val videoFiles: List<String> = emptyList(),
    /** A shared visit: the outing everyone who came is in. */
    val outingId: String? = null,
    /** Chili friends tagged on this visit by id. */
    val withIds: List<String> = emptyList(),
    /** Who you took off a shared visit, until the server has heard. */
    val takenOff: List<String>? = null,
    val namesOff: List<String>? = null,
    /** The table's bill and how it's split. */
    val bill: OutingBill? = null,
    val clearBill: Boolean? = null,
    val newBill: Boolean? = null,
    /** The calendar day it was where you were ("2026-12-14"). */
    val day: String? = null,
    /** "Just me": friends never see this visit. */
    val justMe: Boolean? = null,
    /** Logging this visit ticked the place off your Hit list. */
    val fromHitList: Boolean? = null,
    /** When it was written down. */
    @Serializable(with = InstantSerializer::class) val loggedAt: Instant? = null,
) {
    val isJustMe get() = justMe == true

    /** Changing the date moves `day` with it, in the time zone you're in now (the iPhone's `didSet`). */
    fun withDate(date: Instant): Visit = copy(visitDate = date, day = dayKey(date))
    /** Puts it on this day, keeping the time of day. */
    fun pinned(d: String): Visit = copy(visitDate = anchored(visitDate, d), day = d)
    /** After a time zone change: back onto its own day; null if it didn't move. */
    fun reanchored(): Visit? {
        val d = day ?: return null
        val moved = anchored(visitDate, d)
        return if (moved == visitDate) null else copy(visitDate = moved, day = dayKey(moved))
    }
    /** Read from a file or the server: the day is checked and the instant put on it. */
    fun settled(): Visit {
        val d = day?.let(::validDay) ?: dayKey(visitDate)
        return copy(day = d, visitDate = anchored(visitDate, d))
    }

    /** "Sat 6 Dec" this year; "6 Dec 2025" for anything older. */
    val date: String get() {
        val z = ZonedDateTime.ofInstant(visitDate, ZoneId.systemDefault())
        val loc = Locale.forLanguageTag(L10n.language)
        return if (z.year == ZonedDateTime.now().year) DateTimeFormatter.ofPattern("EEE d MMM", loc).format(z)
        else DateTimeFormatter.ofPattern("d MMM yyyy", loc).format(z)
    }
    /** "Sat 6 Dec, Dinner". */
    val dayAndMeal: String get() = listOf(date, loc(moment)).filter { it.isNotEmpty() }.joinToString(", ")
    /** The answer to one of the experience's questions, wherever an older build may have saved it. */
    fun answer(key: String): String? {
        val q = place.experience.questions.firstOrNull { it.key == key }
        for (k in listOf(key) + (q?.legacy ?: emptyList())) answers[k]?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
        return null
    }
    val order: String? get() = answer("order")
    val photos: Int get() = photoFiles.size

    /** In this calendar month of this year (Facts' calendar). */
    fun isIn(year: Int, month: Int): Boolean {
        val d = (day ?: dayKey(visitDate)).split("-").mapNotNull { it.toIntOrNull() }
        return d.size == 3 && d[0] == year && d[1] == month
    }

    /** This edit put onto the visit as it is now: what it left as it was in `base` stays as `now` has it. */
    fun edited(since: Visit, onto: Visit): Visit {
        val base = since; val now = onto
        var v = this
        if (PlaceDTO.of(place).same(PlaceDTO.of(base.place))) v = v.copy(place = now.place)
        if (visitDate == base.visitDate && day == base.day) v = v.copy(visitDate = now.visitDate, day = now.day)
        if (rating == base.rating) v = v.copy(rating = now.rating)
        if (rank == base.rank) v = v.copy(rank = now.rank)
        if (moment == base.moment) v = v.copy(moment = now.moment)
        if (vibes == base.vibes) v = v.copy(vibes = now.vibes)
        if (note == base.note) v = v.copy(note = now.note)
        if (justMe == base.justMe) v = v.copy(justMe = now.justMe)
        if (outingId == base.outingId) v = v.copy(outingId = now.outingId)
        if (fromHitList == base.fromHitList) v = v.copy(fromHitList = now.fromHitList)
        // Your part and the table's total go together, as on the server.
        val billKeys = listOf("cost", "costTable"); val paid = billKeys.any { answers[it] != base.answers[it] }
        val merged = v.answers.toMutableMap()
        for (k in base.answers.keys + now.answers.keys) {
            if (answers[k] == base.answers[k] && !(paid && k in billKeys)) { val n = now.answers[k]; if (n == null) merged.remove(k) else merged[k] = n }
        }
        v = v.copy(answers = merged)
        val mine = with.toSet(); val had = base.with.toSet(); val there = now.with.toSet()
        v = v.copy(with = now.with.filter { it in mine || it !in had } + with.filter { it !in had && it !in there })
        return v
    }

    /** Every field that a list row shows counts as a change (the iPhone's ==). */
    fun sameAs(b: Visit): Boolean {
        val a = this
        if (a.id != b.id || a.rating != b.rating || a.visitDate != b.visitDate || a.day != b.day || a.moment != b.moment || a.rank != b.rank) return false
        if (a.note != b.note || a.vibes != b.vibes || a.answers != b.answers || a.with != b.with || a.photoFiles != b.photoFiles ||
            a.videoFiles != b.videoFiles || a.fromHitList != b.fromHitList) return false
        val p = a.place; val q = b.place
        return p.id == q.id && p.name == q.name && p.area == q.area && p.city == q.city && p.cuisine == q.cuisine && p.experience == q.experience
    }

    companion object {
        /** "2026-12-14" for an instant, in the time zone you're in now. Always Gregorian years. */
        fun dayKey(date: Instant): String {
            val d = ZonedDateTime.ofInstant(date, ZoneId.systemDefault())
            return "%04d-%02d-%02d".format(Locale.ROOT, d.year, d.monthValue, d.dayOfMonth)
        }
        /** A day key as it was stored, or null if it isn't one (another calendar's years among them). */
        fun validDay(s: String): String? {
            val p = s.split("-").mapNotNull { it.toIntOrNull() }
            return if (p.size == 3 && p[0] in 1900..2200 && p[1] in 1..12 && p[2] in 1..31) s else null
        }
        /** The same time of day, moved onto `day` where you are now. */
        fun anchored(date: Instant, day: String): Instant {
            val p = day.split("-").mapNotNull { it.toIntOrNull() }
            if (p.size != 3 || dayKey(date) == day) return date
            val z = ZonedDateTime.ofInstant(date, ZoneId.systemDefault())
            return runCatching { z.withYear(p[0]).withMonth(p[1]).withDayOfMonth(p[2]).toInstant() }.getOrDefault(date)
        }
        /** Makes a visit as the iPhone's initialiser does: the day checked and the instant put on it. */
        fun make(
            id: String, place: Place, visitDate: Instant, moment: String, rating: Rating, rank: Int? = null, vibes: List<String>,
            answers: Map<String, String>, note: String, with: List<String>, photoFiles: List<String> = emptyList(), videoFiles: List<String> = emptyList(),
            outingId: String? = null, withIds: List<String> = emptyList(), bill: OutingBill? = null, clearBill: Boolean? = null, day: String? = null,
        ): Visit {
            val d = day?.let(::validDay) ?: dayKey(visitDate)
            return Visit(id, place, anchored(visitDate, d), moment, rating, rank, vibes, answers, note, with, photoFiles, videoFiles,
                outingId, withIds, bill = bill, clearBill = clearBill, day = d)
        }
    }
}

/** What a friend is called: "Ana", or "Ana W" when two people you know share the first name. */
object FirstName {
    private val lock = Any()
    private var friends: Map<String, String> = emptyMap()
    private var met: Map<String, String> = emptyMap()

    fun know(list: List<Friend>) = synchronized(lock) {
        friends = list.associate { it.id to it.name }
        if (list.isEmpty()) met = emptyMap()
    }
    fun meet(people: List<Friend>) = synchronized(lock) { met = met + people.associate { it.id to it.name } }
    private fun all(): Set<String> = synchronized(lock) { (met + friends).values.toSet() }

    fun of(name: String): String = of(name, all())
    fun of(name: String, beside: List<String>): String = of(name, all() + beside)
    fun alike(name: String): List<String> {
        val first = name.split(" ").firstOrNull()?.lowercase()
        return synchronized(lock) { friends.filter { it.value.split(" ").firstOrNull()?.lowercase() == first }.keys.toList() }
    }
    fun of(name: String, among: Set<String>): String {
        val words = name.split(" ").filter { it.isNotEmpty() }
        val first = words.firstOrNull() ?: return name
        val initial = words.lastOrNull()?.firstOrNull()
        if (words.size <= 1 || initial == null || !initial.isLetter()) return first
        fun same(a: String, b: String) = fold(a) == fold(b)
        val others = among.map { it.split(" ").filter { w -> w.isNotEmpty() } }
            .filter { it.firstOrNull()?.let { f -> same(f, first) } == true && !same(it.joinToString(" "), words.joinToString(" ")) }
        if (others.isEmpty()) return first
        val taken = others.any { it.size > 1 && it.last().firstOrNull()?.let { c -> same(c.toString(), initial.toString()) } == true }
        return if (taken) name else "$first ${initial.uppercaseChar()}"
    }
    /** Case- and accent-blind, as the iPhone's compare with .caseInsensitive and .diacriticInsensitive. */
    fun fold(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "").lowercase()
}

@Serializable
data class Friend(
    val id: String,
    val name: String,
    /** Set when they've added a profile photo; changes whenever they change it. */
    val avatarVersion: Long? = null,
    /** On a request only: friends you share, and spots they've logged. */
    val mutualFriends: Int? = null,
    val spots: Int? = null,
    /** Muted by you: out of your feed, and their alerts stop. */
    val muted: Boolean? = null,
    /** "@maya", when they've picked one. */
    val username: String? = null,
) {
    val initials: String get() = name.take(1).uppercase()
    val hue: Double get() = PersonColour.hue(id)
}

@Serializable
data class FriendVisit(
    val id: String,
    val friend: Friend,
    val place: Place,
    @Serializable(with = InstantSerializer::class) val visitDate: Instant,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    val rating: Rating,
    val note: String = "",
    /** A shared visit you were at too. */
    val withYou: Boolean? = null,
    val outingId: String? = null,
    /** You were there and haven't rated it: their verdict waits for yours. */
    val sealed: Boolean? = null,
    val social: VisitSocial? = null,
    /** "2026-12": somebody who isn't a friend, so only the month is known. */
    val month: String? = null,
) {
    val `when`: String get() {
        month?.let { return VisitMonth.text(it) ?: "" }
        val days = ChronoUnit.DAYS.between(createdAt, Instant.now())
        val loc = Locale.forLanguageTag(L10n.language)
        val z = ZonedDateTime.ofInstant(createdAt, ZoneId.systemDefault())
        return when {
            days < 1 -> android.text.format.DateUtils.getRelativeTimeSpanString(createdAt.toEpochMilli(), System.currentTimeMillis(), android.text.format.DateUtils.MINUTE_IN_MILLIS).toString()
            days < 7 -> DateTimeFormatter.ofPattern("EEE", loc).format(z)
            else -> DateTimeFormatter.ofPattern("d MMM", loc).format(z)
        }
    }

    companion object {
        private fun spot(v: FriendVisit) = v.friend.id + "|" + Outlet.key(v.place)
        /** Each friend's last visit to each spot: what they think of it now. */
        fun latest(vs: List<FriendVisit>): List<FriendVisit> {
            val seen = HashSet<String>()
            return vs.sortedWith(compareByDescending<FriendVisit> { it.visitDate }.thenByDescending { it.createdAt }).filter { seen.add(spot(it)) }
        }
        /** The visits friends loved, at spots they still love. */
        fun stillLoved(vs: List<FriendVisit>): List<FriendVisit> {
            val loves = latest(vs).filter { it.rating.raw >= Rating.GoBack.raw }.map(::spot).toSet()
            return vs.filter { it.rating.raw >= Rating.GoBack.raw && spot(it) in loves }
        }
    }
}

/** "December 2026" for a month key, in the reader's language. */
object VisitMonth {
    /** The middle of the month, so it's the same month in every time zone. */
    fun date(key: String): Instant? {
        val p = key.split("-").mapNotNull { it.toIntOrNull() }
        if (p.size != 2) return null
        return runCatching { ZonedDateTime.of(p[0], p[1], 15, 12, 0, 0, 0, ZoneId.of("UTC")).toInstant() }.getOrNull()
    }
    /** "December", or "December 2025" once it's another year. Capitalised as in English, as on the iPhone. */
    fun text(key: String): String? {
        val p = key.split("-").mapNotNull { it.toIntOrNull() }
        if (p.size != 2) return null
        val d = runCatching { LocalDate.of(p[0], p[1], 1) }.getOrNull() ?: return null
        val loc = Locale.forLanguageTag(L10n.language)
        val t = if (d.year == LocalDate.now().year) DateTimeFormatter.ofPattern("LLLL", loc).format(d) else DateTimeFormatter.ofPattern("LLLL yyyy", loc).format(d)
        return t.replaceFirstChar { it.uppercase() }
    }
}

/** Your own collections, like saved folders on Instagram. */
@Serializable
data class SpotList(
    val id: String,
    val name: String,
    val emoji: String = "",
    val places: List<Place> = emptyList(),
    val serverId: String? = null,
    /** Public: anyone with `shareUrl` sees it on the web. */
    val shared: Boolean? = null,
    val shareUrl: String? = null,
    /** "owner" or "editor". */
    val role: String? = null,
    val owner: Friend? = null,
    val collaborators: List<Friend>? = null,
    /** The server's version this phone last saw, and its spots and name then. */
    val version: Long? = null,
    val baseIDs: List<String>? = null,
    val baseName: String? = null,
) {
    val placeIDs: List<String> get() = places.map { it.id }
    val isShared get() = shared == true && shareUrl != null
    val isEditor get() = role == "editor"
    fun people(except: String?): List<Friend> {
        val seen = HashSet<String>()
        return (listOfNotNull(owner) + (collaborators ?: emptyList())).filter { it.id != except && seen.add(it.id) }
    }
    /** "With Priya", "With Priya and Sam", "With Priya and 2 others". */
    fun withLine(except: String?): String? {
        val names = people(except).map { FirstName.of(it.name) }
        return when (names.size) {
            0 -> null
            1 -> L("With %@", names[0])
            2 -> L("With %@ and %@", names[0], names[1])
            else -> L("With %@ and %lld others", names[0], names.size - 1)
        }
    }
}

data class AreaStamp(
    val area: String, val city: String, val date: String, val earned: Instant, val spots: Int, val visits: Int, val last: Instant, val experience: Experience,
) { val id get() = city + area }

/** Food and drink spots in a city, from our index. */
@Serializable
data class CityIndex(val restaurant: Int = 0, val coffee: Int = 0, val bar: Int = 0) {
    val total get() = restaurant + coffee + bar
    fun count(e: Experience?) = when (e) { null -> total; Experience.Restaurant -> restaurant; Experience.Coffee -> coffee; Experience.Bar -> bar }
}

/** A city you eat in. */
data class City(val id: String, val name: String, val flag: String, val lat: Double, val lng: Double, val span: Double) {
    override fun equals(other: Any?) = other is City && other.id == id
    override fun hashCode() = id.hashCode()
    companion object {
        val anywhere get() = City("", L("Anywhere"), "", 25.0, 10.0, 90.0)
        fun flag(code: String): String {
            if (code.length != 2) return ""
            return code.uppercase().map { String(Character.toChars(127397 + it.code)) }.joinToString("")
        }
    }
}

/** Hyphenated words stay whole at the end of a line. */
val String.unbroken: String get() = replace("-", "\u2060-\u2060")

// MARK: - Outlets: one brand with several locations counts once

object Outlet {
    fun key(p: Place): String = p.cityKey.lowercase() + "|" + brandName(p.name)

    fun brandName(name: String): String {
        var n = name.lowercase()
        for (sep in listOf(" @ ", "@", " - ", " – ", " — ", " | ")) {
            val i = n.indexOf(sep)
            if (i > 0) n = n.substring(0, i)
        }
        n = n.replace(Regex("""\s*\([^)]*\)\s*"""), " ")
        if (n.startsWith("the ")) n = n.drop(4)
        n = n.filter { it.isLetterOrDigit() || it == ' ' }
        return n.split(" ").filter { it.isNotEmpty() }.joinToString(" ")
    }

    fun same(a: Place, b: Place): Boolean = a.id == b.id || key(a) == key(b)
}

/** People's disc colours (Monogram.swift's PersonColour): the same every launch, and not one another friend wears. */
object PersonColour {
    private const val KEY = "person.colours"
    @Volatile private var kept: Map<String, Int> = emptyMap()
    @Volatile var me: String? = null
    private var prefs: android.content.SharedPreferences? = null

    fun load(context: android.content.Context) {
        prefs = context.getSharedPreferences("chili.defaults", 0)
        kept = prefs?.getString(KEY, null)?.let { s -> s.split(",").mapNotNull { e -> e.split("=").takeIf { it.size == 2 }?.let { it[0] to (it[1].toIntOrNull() ?: 1) } }.toMap() } ?: emptyMap()
    }

    fun hue(id: String): Double {
        if (id == me || id == "me") return 0.1
        kept[id]?.let { return (it + 0.5) / 5 }
        if (id.startsWith("contact-")) {
            val taken = FirstName.alike(id.drop(8)).map { kept[it] ?: own(it) }.toSet()
            val k = (0 until 4).map { 1 + (own(id) - 1 + it) % 4 }.firstOrNull { it !in taken } ?: own(id)
            return (k + 0.5) / 5
        }
        return (own(id) + 0.5) / 5
    }

    /** 1 to 4: chili, honey, green, brown. Swift's wrapping UInt32 hash, bit for bit. */
    private fun own(id: String): Int {
        var h = 7u
        for (cp in id.codePoints().toArray()) h = h * 31u + cp.toUInt()
        return 1 + (h % 4u).toInt()
    }

    /** Those with a colour keep it, unless somebody before them has the same letter on it. */
    fun settle(friends: List<Friend>) {
        val had = kept.filter { k -> friends.any { it.id == k.key } }
        val next = HashMap<String, Int>(); val letters = HashMap<String, HashMap<Int, Int>>()
        for (f in friends.sortedWith(compareBy<Friend>({ if (had[it.id] == null) 1 else 0 }, { it.id }))) {
            val letter = f.name.take(1).lowercase()
            var disc = had[f.id]
            if (disc == null || letters[letter]?.get(disc) != null) {
                val used = (next.values + friends.mapNotNull { if (next[it.id] == null && it.id != f.id) had[it.id] else null }).groupingBy { it }.eachCount()
                val same = letters[letter] ?: emptyMap<Int, Int>()
                val turns = (0 until 4).map { 1 + (own(f.id) - 1 + it) % 4 }
                // Lowest (same letter, used) pair; the first such in turn order, as Swift's min keeps the first.
                val fresh = turns.minWith(compareBy<Int>({ same[it] ?: 0 }, { used[it] ?: 0 }))
                // All four taken by that letter: whoever had a colour keeps it.
                disc = if (disc != null && (same[fresh] ?: 0) > 0) disc else fresh
            }
            next[f.id] = disc
            letters.getOrPut(letter) { HashMap() }.merge(disc, 1, Int::plus)
        }
        if (next == kept) return
        kept = next
        prefs?.edit()?.putString(KEY, next.entries.joinToString(",") { "${it.key}=${it.value}" })?.apply()
    }
}
