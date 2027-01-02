package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable

/*
 * Friend matches and travel lists (Social.swift): "You and Priya both want to try Burnt Ends", "You've both been to
 * Candlenut", and friends' favourites in the city you've just landed in. All from the server, which only uses friends who
 * share their visits.
 */
object Social {
    @Serializable
    data class Person(val id: String, val name: String, val avatarVersion: Long? = null, val verdict: Int? = null) {
        val friend get() = Friend(id = id, name = name, avatarVersion = avatarVersion)
        val first get() = FirstName.of(name)
        val rating get() = verdict?.let { v -> Rating.entries.firstOrNull { it.raw == v } }
    }
    @Serializable data class Want(val place: PlaceDTO, val friends: List<Person> = emptyList(), val list: String = "") { val id get() = place.applePlaceId ?: place.key }
    @Serializable
    data class Been(val place: PlaceDTO, val mine: Int = 0, val friends: List<Person> = emptyList()) {
        val id get() = place.applePlaceId ?: place.key
        val bothLoved get() = mine >= 4 && friends.any { (it.verdict ?: 0) >= 4 }
    }
    @Serializable data class CityPlace(val place: PlaceDTO, val friends: List<Person> = emptyList(), val best: Int = 0, val note: String? = null) { val id get() = place.applePlaceId ?: place.key }
    @Serializable data class Trip(val city: String, val friends: Int = 0, val places: List<CityPlace> = emptyList())
    @Serializable private data class Matches(val bothWant: List<Want> = emptyList(), val bothBeen: List<Been> = emptyList())

    var bothWant by mutableStateOf(listOf<Want>()); private set
    /** Demo only (-askMatches, -bothWant): the question, and a match, which the demo otherwise has neither of. */
    var demoAsk by mutableStateOf(false)
    fun demoMatch() { bothWant = listOf(Want(PlaceDTO.of(DemoSpots.place("odette")), listOf(Person("f-mei", "Mei")), "want")) }
    var bothBeen by mutableStateOf(listOf<Been>()); private set
    /** Friends' favourites where you are right now, when that isn't your home city. */
    var trip by mutableStateOf<Trip?>(null); private set
    var showTrip by mutableStateOf(false)

    /** Sign-out: nothing about the last person's friends stays on screen for the next one. */
    fun reset() { bothWant = emptyList(); bothBeen = emptyList(); trip = null; showTrip = false }

    /** Blocked or removed: out of what you both want and love, and off the city you're in, straight away. */
    fun drop(id: String) {
        fun others(p: List<Person>) = p.filter { it.id != id }
        bothWant = bothWant.map { it.copy(friends = others(it.friends)) }.filter { it.friends.isNotEmpty() }
        bothBeen = bothBeen.map { it.copy(friends = others(it.friends)) }.filter { it.friends.isNotEmpty() }
        val t = trip ?: return
        if (t.places.any { p -> p.friends.any { it.id == id } }) {
            // A note or a best rating may be theirs, so any place they were part of goes until the next look.
            val left = t.places.filter { p -> p.friends.none { it.id == id } }
            trip = if (left.isEmpty()) null else Trip(t.city, maxOf(1, t.friends - 1), left)
        }
    }

    suspend fun refresh() {
        if (AppConfig.demo || Api.token == null) return
        val who = Store.owner
        try {
            val r = Api.call<Matches>("GET", "/friends/matches")
            if (Store.owner != who || Api.token == null) return
            bothWant = r.bothWant; bothBeen = r.bothBeen
            Store.hiddenPeople.forEach(::drop)
        } catch (e: CancellationException) { throw e } catch (_: Exception) { }
    }

    /** "Plan it" message for a match. */
    fun planMessage(m: Want): String = L("We both want to try %@. When are you free?", m.place.name)

    /** Your home city: the one you've logged most in. */
    fun home(): City? = Store.cities.firstOrNull()?.takeIf { it.id.isNotEmpty() }

    private var lastCheck = 0L
    private var lastCity: String? = null

    /**
     * Called when the app opens. `city` and `country` are where the phone is, as its geocoder names it. More than 50 km from
     * home and a different city counts as travelling; the server is asked for friends' favourites by the city's name only.
     */
    suspend fun checkCity(lat: Double, lng: Double, name: suspend () -> Pair<String, String?>?) {
        if (AppConfig.demo) return
        val home = home() ?: return
        if (System.currentTimeMillis() - lastCheck < 15 * 60_000 && lastCity != null) return
        lastCheck = System.currentTimeMillis()
        val (city, country) = name() ?: return
        lastCity = city
        val r = FloatArray(1)
        android.location.Location.distanceBetween(lat, lng, home.lat, home.lng, r)
        if (r[0] <= 50_000 || city.equals(home.id, ignoreCase = true)) { trip = null; return }
        var found: Trip? = null
        if (Api.token != null) {
            val q = mapOf("city" to city) + (country?.let { mapOf("country" to it) } ?: emptyMap())
            found = try { Api.call<Trip>("GET", "/friends/city", query = q).takeIf { it.places.isNotEmpty() } } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        }
        trip = found
    }

    /** Keeps the whole trip as one of your lists: "London, from friends". */
    fun saveTrip(t: Trip) {
        val places = t.places.map { it.place.place }
        val first = places.firstOrNull() ?: return
        val name = "${t.city}, from friends"
        Store.undoable(L("Saved %lld spots to %@", places.size, name)) {
            val existing = Store.lists.firstOrNull { it.name == name }
            if (existing != null) places.filter { it !in existing.places }.forEach { Store.toggle(it, existing) }
            else {
                Store.addList(name, "✨", first)
                Store.lists.firstOrNull { it.name == name }?.let { l -> places.drop(1).forEach { p -> Store.toggle(p, l) } }
            }
        }
    }
}
