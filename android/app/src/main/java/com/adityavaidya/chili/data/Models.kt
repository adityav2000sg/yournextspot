package com.adityavaidya.chili.data

import androidx.compose.ui.graphics.Color
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Restaurants, cafés and bars: the three kinds of spot, same keys the server and the iPhone app use. */
enum class Experience(val key: String, val plural: String, val single: String) {
    Restaurant("restaurant", "Restaurants", "Restaurant"),
    Coffee("coffee", "Cafés", "Café"),
    Bar("bar", "Bars", "Bar");

    /** The iPhone app's `name`: Restaurants, Cafés, Bars. */
    val title get() = plural

    /** The moment a new visit starts on, before you pick: the one for now. */
    val defaultMoment: String get() = momentAt(java.time.LocalTime.now().hour)

    val color: Color
        get() = when (this) {
            Restaurant -> Color(0xFFF0433A)
            Coffee -> Color(0xFFE8A33D)
            Bar -> Color(0xFF9CC44A)
        }

    val moments: List<String>
        get() = when (this) {
            Restaurant -> listOf("Breakfast", "Brunch", "Lunch", "Afternoon", "Dinner", "Late night")
            else -> listOf("Early morning", "Morning", "Midday", "Afternoon", "Evening", "Late night")
        }

    /** The moment for an hour of the day: 5–9, 9–12, 12–3, 3–6, 6–10, then late night until 5am. */
    fun momentAt(hour: Int): String {
        val slot = when (hour) {
            in 5..8 -> 0; in 9..11 -> 1; in 12..14 -> 2; in 15..17 -> 3; in 18..21 -> 4; else -> 5
        }
        return moments[slot]
    }

    val vibes: List<String>
        get() = when (this) {
            Restaurant -> listOf("Date night", "With family", "With friends", "Solo", "Work meal", "Celebration", "Hidden gem", "Worth the wait", "Great service", "Great value", "Splurge", "Takeaway")
            Coffee -> listOf("Great coffee", "Good food", "Quiet", "Buzzy", "Good for working", "Grab and go", "Drive-thru", "Outdoor seats", "Open late", "Great value")
            Bar -> listOf("Cocktails", "Wine", "Beer", "Alcohol-free options", "Good food", "Rooftop", "Live music", "Buzzy", "Quiet", "Open late", "Great value")
        }

    val orderLabel: String
        get() = if (this == Bar) "What were you drinking?" else "What did you order?"
    val orderHint: String
        get() = when (this) {
            Restaurant -> "The dish you'd fight someone for"
            Coffee -> "Flat white, iced latte, karak, a croissant…"
            Bar -> "Negroni, a pint, something alcohol-free…"
        }

    companion object {
        fun of(key: String?) = entries.firstOrNull { it.key == key } ?: Restaurant
    }
}

/** The five-step verdict, worst to best. Stored as 1–5. */
enum class Verdict(val value: Int, val word: String, val short: String, val line: String, val color: Color) {
    Never(1, "Never again", "Never", "Life's too short.", Color(0xFF6B645C)),
    Meh(2, "Meh", "Meh", "Fine. Forgettable.", Color(0xFF557D27)),
    Solid(3, "Solid", "Solid", "Did the job, happily.", Color(0xFF9A7412)),
    GoBack(4, "Would go back", "Go back", "Already planning round two.", Color(0xFFC8332A)),
    Obsessed(5, "Obsessed", "Obsessed", "Tell everyone. Or no one.", Color(0xFF8E0F1E));

    companion object {
        fun of(v: Int?) = entries.firstOrNull { it.value == v } ?: Solid
    }
}

@Serializable
data class PlaceDto(
    val key: String,
    val name: String,
    val experience: String = "restaurant",
    val cuisine: String? = null,
    val area: String? = null,
    val city: String? = null,
    val country: String? = null,
    val lat: Double? = null,
    val lng: Double? = null,
    val applePlaceId: String? = null,
) {
    val kind get() = Experience.of(experience)
    val realCuisine: String?
        get() = cuisine?.trim()?.takeIf { c -> c.isNotEmpty() && Experience.entries.none { it.single == c } }
    val subtitle: String
        get() = listOfNotNull(realCuisine, area?.takeIf { it.isNotBlank() }).joinToString(" · ").ifEmpty { city ?: kind.single }
    /** Same place across visits, even if the key came from another phone. */
    val identity: String get() = key
}

/** Countries that are one city: their spots file under the country, whatever the city field says. */
private val cityStates = mapOf("SG" to "Singapore", "HK" to "Hong Kong", "MO" to "Macau", "MC" to "Monaco", "VA" to "Vatican City", "GI" to "Gibraltar")

/** Which city a spot belongs to, the same way the iPhone app works it out. */
val PlaceDto.cityName: String
    get() {
        val cc = country?.uppercase().orEmpty()
        cityStates[cc]?.let { return it }
        if (cc.isEmpty() && lat != null && lng != null) {
            if (lat in 1.15..1.48 && lng in 103.59..104.10) return "Singapore"
            if (lat in 22.13..22.57 && lng in 113.82..114.45) return "Hong Kong"
        }
        return city.orEmpty()
    }
val PlaceDto.cityKey: String get() = cityName.ifEmpty { area?.ifEmpty { null } ?: "Elsewhere" }
/** The neighbourhood, unless it's just the city again. */
val PlaceDto.areaName: String? get() = area?.trim()?.takeIf { it.isNotEmpty() && it != cityName }

/** A city you've logged or saved spots in, framed on its spots. */
data class City(val id: String, val name: String, val lat: Double, val lng: Double, val span: Double) {
    companion object { val anywhere = City("", "Anywhere", 25.0, 10.0, 90.0) }
}

@Serializable
data class VisitDto(
    val id: String? = null,
    val clientKey: String,
    val place: PlaceDto,
    val visitDate: String,
    val verdict: Int,
    val rank: Int? = null,
    val moment: String? = null,
    val vibes: List<String> = emptyList(),
    val answers: Map<String, String> = emptyMap(),
    val withNames: List<String> = emptyList(),
    val note: String? = null,
    val updatedAt: String? = null,
    /** Photo files on this phone, newest build only. */
    val photoFiles: List<String> = emptyList(),
) {
    val placeId get() = place.key
    val rating get() = Verdict.of(verdict)
    val date: LocalDate get() = parseDay(visitDate)
    val order: String? get() = (answers["order"] ?: answers["The dish"] ?: answers["Your order"] ?: answers["Your poison"])?.trim()?.takeIf { it.isNotEmpty() }
    val cost: String? get() = (answers["cost"] ?: answers["The damage"])?.trim()?.takeIf { it.isNotEmpty() }
}

/** What we send: the same shape as the iPhone app's PUT /visits/:clientKey. */
@Serializable
data class VisitInput(
    val place: PlaceDto,
    val visitDate: String,
    val verdict: Int,
    val rank: Int? = null,
    val moment: String?,
    val vibes: List<String>,
    val answers: Map<String, String>,
    val withNames: List<String>,
    val note: String?,
)

@Serializable
data class Me(
    val id: String,
    val email: String? = null,
    val displayName: String? = null,
    val inviteCode: String? = null,
    val inviteUrl: String? = null,
    val shareVisits: Boolean = true,
    val publicList: Boolean = false,
    val publicListUrl: String? = null,
    val homeCity: String? = null,
    val avatarVersion: Long? = null,
    val memberSince: String? = null,
)

@Serializable data class AuthResult(val token: String, val user: Me)
@Serializable data class MeResult(val user: Me, val token: String? = null)
@Serializable data class VisitsResult(val visits: List<VisitDto>)
@Serializable data class VisitResult(val visit: VisitDto)

@Serializable
data class Person(val id: String, val name: String = "Friend", val avatarVersion: Long? = null, val since: String? = null, val spots: Int? = null, val thisMonthSpots: Int? = null) {
    val initial get() = name.take(1).uppercase()
}

@Serializable data class FriendsResult(val friends: List<Person> = emptyList(), val incoming: List<Person> = emptyList(), val outgoing: List<Person> = emptyList())

@Serializable
data class FeedItem(val visitId: String, val friend: Person, val place: PlaceDto, val verdict: Int, val note: String? = null, val visitDate: String, val createdAt: String) {
    val rating get() = Verdict.of(verdict)
}
@Serializable data class FeedResult(val items: List<FeedItem> = emptyList())

@Serializable
data class FriendVisit(val visitId: String, val place: PlaceDto, val verdict: Int, val note: String? = null, val visitDate: String, val createdAt: String? = null)

@Serializable
data class FriendProfile(
    val friend: Person,
    val sharing: Boolean = false,
    val favourites: List<PlaceDto> = emptyList(),
    val bothBeenCount: Int = 0,
    val visits: List<FriendVisit> = emptyList(),
    val stats: ProfileStats? = null,
    val cities: List<CityRow> = emptyList(),
    val type: TypeInfo? = null,
    val bothBeen: List<BothBeen> = emptyList(),
) {
    @Serializable data class ProfileStats(val spots: Int = 0, val visits: Int = 0, val cities: Int = 0, val thisMonthSpots: Int = 0, val since: String? = null)
    @Serializable data class CityRow(val name: String, val country: String? = null, val spots: Int = 0)
    @Serializable data class TypeInfo(val key: String, val name: String)
    @Serializable data class BothBeen(val place: PlaceDto, val mine: Int? = null, val theirs: Int? = null, val myVisits: Int? = null, val theirVisits: Int? = null, val lastAt: String? = null)
}

@Serializable data class InviteResult(val friend: Person, val status: String)
@Serializable data class PlacePhoto(val url: String, val attribution: String? = null, val rank: Int? = null)

@Serializable
data class ListItemDto(val placeKey: String, val place: PlaceDto)
@Serializable
data class SpotListDto(val clientKey: String, val name: String, val emoji: String? = null, val items: List<ListItemDto> = emptyList())
@Serializable data class ListsResult(val lists: List<SpotListDto> = emptyList())

fun parseDay(s: String): LocalDate = try {
    if (s.length == 10) LocalDate.parse(s) else Instant.parse(s).atZone(ZoneId.systemDefault()).toLocalDate()
} catch (_: Exception) {
    LocalDate.now()
}

fun parseInstant(s: String?): Instant = try { Instant.parse(s) } catch (_: Exception) { Instant.EPOCH }

private val thisYear = DateTimeFormatter.ofPattern("EEE d MMM", Locale.getDefault())
private val otherYear = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.getDefault())
fun LocalDate.pretty(): String = if (year == LocalDate.now().year) format(thisYear) else format(otherYear)

/** A spot you've been to, with every visit, best first. */
data class Spot(val place: PlaceDto, val visits: List<VisitDto>) {
    val best: Verdict get() = Verdict.of(visits.maxOf { it.verdict })
    val latest: VisitDto get() = visits.maxBy { it.visitDate }
    val count get() = visits.size
}

fun List<VisitDto>.spots(): List<Spot> =
    groupBy { it.place.identity }
        .map { (_, vs) -> Spot(vs.maxBy { it.visitDate }.place, vs.sortedByDescending { it.visitDate }) }
        .sortedWith(compareByDescending<Spot> { it.best.value }.thenByDescending { it.count }.thenByDescending { it.latest.visitDate })
