package com.adityavaidya.chili.app.showdown

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.add
import kotlinx.serialization.serializer
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.random.Random

// MARK: - Chili Showdown: the group picks where to eat in about two minutes (ShowdownGame.swift)
//
// Lobby (everyone drops in hit-list spots, the host picks a vibe and we top up with nearby places)
// → 30-second swipe round, everyone at once → top 4 go head to head (two semis and a final, live votes)
// → winner. The server keeps the room; phones long-poll for changes. In demo the whole game runs
// on this phone against three friendly bots, for screenshots.

@Serializable
data class SDCard(
    val id: String,
    val name: String,
    val experience: Experience = Experience.Restaurant,
    val cuisine: String? = null,
    val area: String? = null,
    val city: String? = null,
    val country: String? = null,
    val lat: Double = 0.0,
    val lng: Double = 0.0,
    val from: List<String> = emptyList(),
    val rating: Int? = null,
    /** What someone in the group had there, from their own log ("Priya had the laksa"). */
    val had: String? = null,
) {
    val place: Place get() = Place(id = id, name = name, experience = experience, cuisine = cuisine ?: experience.single, area = area ?: "",
        lat = lat, lng = lng, city = city ?: "", country = country ?: "")
    val verdict: Rating? get() = rating?.let { r -> Rating.entries.firstOrNull { it.raw == r } }
    /** The colour a win is celebrated in: the best verdict anyone gave it, else chilli. */
    val colour: Color @Composable @ReadOnlyComposable get() = verdict?.color ?: Theme.primary
    val line: String get() = listOfNotNull(cuisine?.let(::loc), area).joinToString(", ").ifEmpty { city ?: loc(experience.single) }

    companion object {
        fun of(place: Place, from: List<String> = emptyList(), rating: Rating? = null): SDCard {
            // A Just me visit stays yours: anyone with the code sees this card.
            val had = Usual(Store.visits(at = place).filter { !it.isJustMe }).topOrder?.let { o ->
                val dish = o.lowercase()
                from.firstOrNull()?.let { L("%@ had %@", it, dish) } ?: L("Had %@", dish)
            }
            return SDCard(place.id, place.name, place.experience, place.realCuisine, place.area.ifEmpty { null }, place.city.ifEmpty { null },
                place.country.ifEmpty { null }, place.lat, place.lng, from, rating?.raw, had)
        }
    }
}

@Serializable
data class SDPlayer(
    val id: String, val name: String, val swiped: Boolean = false, val offered: Int = 0,
    /** Where their phone is, and whether that's somewhere other than the game's city. */
    val city: String? = null, val away: Boolean? = null,
) {
    val initial: String get() = name.take(1).uppercase()
    /** A steady colour per name. */
    val hue: Double get() = name.codePoints().toArray().fold(7) { acc, v -> (acc * 31 + v) % 997 } / 997.0
}

@Serializable
data class SDMatch(
    val a: String, val b: String, val startsAt: Double = 0.0, val endsAt: Double = 0.0, val winner: String? = null,
    val coinFlip: Boolean = false, val votesA: Int = 0, val votesB: Int = 0, val voters: List<String> = emptyList(), val myVote: String? = null,
)

@Serializable
enum class SDPhase { @SerialName("lobby") Lobby, @SerialName("swipe") Swipe, @SerialName("finals") Finals, @SerialName("done") Done }

/** The city a Showdown is for. */
@Serializable data class SDCity(val name: String, val country: String? = null)

@Serializable
data class SDRoom(
    val code: String,
    val version: Int = 0,
    val phase: SDPhase = SDPhase.Lobby,
    val hostId: String = "",
    val vibe: String = "Anything good",
    val serverNow: Double = 0.0,
    val players: List<SDPlayer> = emptyList(),
    val nearbyCount: Int = 0,
    val deck: List<SDCard> = emptyList(),
    val swipeEndsAt: Double? = null,
    val tally: Map<String, Int> = emptyMap(),
    val finalists: List<String> = emptyList(),
    val matches: List<SDMatch> = emptyList(),
    val winner: String? = null,
    /** What the game is for: the host's city, unless the host picked another (cityByHost). */
    val city: SDCity? = null,
    val cityByHost: Boolean? = null,
    val allHere: Boolean? = null,
) {
    fun card(id: String?): SDCard? = deck.firstOrNull { it.id == id }
    val currentMatchIndex: Int? get() = matches.indexOfFirst { it.winner == null }.takeIf { it >= 0 }
}

/** The vibes a host can pick. Each turns into an Apple Maps search near the group. */
data class SDVibe(val id: String, val query: String, val experience: Experience) {
    companion object {
        val all = listOf(
            SDVibe("Anything good", "restaurant", Experience.Restaurant),
            SDVibe("Comfort food", "comfort food", Experience.Restaurant),
            SDVibe("Something spicy", "spicy food", Experience.Restaurant),
            SDVibe("Noodles", "noodles", Experience.Restaurant),
            SDVibe("Pizza", "pizza", Experience.Restaurant),
            SDVibe("Sushi", "sushi", Experience.Restaurant),
            SDVibe("Healthy", "healthy food", Experience.Restaurant),
            SDVibe("Late night", "late night food", Experience.Restaurant),
            SDVibe("Cafés", "cafe", Experience.Coffee),
            SDVibe("Dessert", "dessert", Experience.Coffee),
            SDVibe("Drinks", "cocktail bar", Experience.Bar),
        )
    }
}

object Showdown {
    /** Room codes are six characters (the server's length), typed into six boxes. */
    const val codeLength = 6

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    var presented by mutableStateOf(false)
    var room by mutableStateOf<SDRoom?>(null); private set
    var meID by mutableStateOf<String?>(null); private set
    var error by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false)
    /** Local idea of what I've swiped so far this round (sent in one go). */
    var myLikes by mutableStateOf(setOf<String>())
    var swipedIDs by mutableStateOf(listOf<String>())
    var vibe by mutableStateOf(SDVibe.all[0])
    var myPicks by mutableStateOf(setOf<String>())
    var nearbyPicks by mutableStateOf(listOf<SDCard>()); private set
    var findingNearby by mutableStateOf(false); private set
    /** "Play for Singapore anyway": asked once per city, until someone else turns out to be away. */
    var awayAccepted by mutableStateOf(setOf<String>())
    /** The middle of the game's city, for nearby places and for which of your spots belong in this deck. */
    var cityCentre by mutableStateOf<Pair<Double, Double>?>(null); private set
    private var centreFor: SDCity? = null
    private var sentHere: HereCity? = null
    /** Opening the lobby on my own code. */
    var opening by mutableStateOf(false); private set
    /** My own code: the same every time, so friends can keep it. Remembered so it shows before the server answers. */
    var myCode: String
        get() = prefs.getString("showdown-my-code", "") ?: ""
        set(v) { prefs.edit().putString("showdown-my-code", v).apply() }

    private var secret: String? = null
    private var clockOffset = 0.0     // server ms minus local ms
    private var poller: Job? = null
    private var bots: Job? = null
    private val demo get() = AppConfig.demo
    /** For demo pictures: which step to jump to, and whether Mei is somewhere else. */
    var demoStage = "lobby"
    var demoAway = false
    var demoHold = false
    /** Whether Chili is on screen: the game's page follows its lifecycle. */
    var inFront = true

    val isHost: Boolean get() = room != null && room?.hostId == meID
    /** True while I'm in the game on my own code. */
    val onMyCode: Boolean get() = room != null && myCode.isNotEmpty() && room?.code == myCode
    val me: SDPlayer? get() = room?.players?.firstOrNull { it.id == meID }
    /** "Your game" when it's yours; the host's name when they've set one. */
    val gameName: String get() {
        if (isHost) return L("Your game")
        val name = host?.name
        if (name.isNullOrEmpty() || name == L("Me") || name == "Me") return L("This game")
        return L("%@'s game", name)
    }
    val host: SDPlayer? get() = room?.let { r -> r.players.firstOrNull { it.id == r.hostId } }
    /** Server time now, in ms. */
    val now: Double get() = System.currentTimeMillis() + clockOffset
    val shareURL: String? get() = room?.let { AppConfig.apiBase + "/showdown/" + it.code }

    var savedName: String
        get() = prefs.getString("showdown-name", "") ?: ""
        set(v) { prefs.edit().putString("showdown-name", v).apply() }
    val myName: String get() {
        val n = Session.user?.displayName?.split(" ")?.firstOrNull()?.takeIf { it.isNotEmpty() } ?: savedName
        return n.ifEmpty { "Me" }
    }

    // MARK: Lifecycle

    /** Asks friends in Chili to join this game. Always "Invite sent": the server pushes to whoever it can. */
    suspend fun invite(friendIDs: List<String>) {
        val r = room ?: return; val s = secret ?: return
        if (friendIDs.isEmpty()) return
        send("POST", "/${r.code}/invite", buildJsonObject { putJsonArray("friendIds") { friendIDs.forEach { add(it) } } }, s, signedIn = true)
    }

    /** Opening Showdown puts you straight into the lobby on your own code, so there's always a code to give. */
    fun open(code: String? = null) {
        presented = true
        if (code != null) scope.launch { join(code) }
        else if (room == null) scope.launch { openMine() }
    }

    /** The lobby on my own code (signed in only; otherwise the start screen offers a one-off game). */
    suspend fun openMine() {
        if (demo || Api.token == null || opening) return
        opening = true
        error = null
        try {
            val here = Whereabouts.current()
            sentHere = here
            val r = decode(send("POST", "/mine", hereBody(myName, vibe.id, here), if (onMyCode) secret else null, signedIn = true), Joined.serializer())
            myCode = r.myCode ?: r.room.code
            adopt(r)
            preparePicks()
        } catch (e: Exception) {
            // The start screen still works (Start a game, Got a code), so only say something if it's not a sign-in hiccup.
            if (e is ApiError.Server && e.said.contains("signed in")) return
            error = said(e)
        } finally { opening = false }
    }

    fun close() {
        val r = room; val s = secret
        if (r != null && s != null && !demo) scope.launch { runCatching { send("POST", "/${r.code}/leave", buildJsonObject {}, s) } }
        reset()
        presented = false
    }

    private fun reset() {
        poller?.cancel(); bots?.cancel()
        room = null; meID = null; secret = null; error = null
        myLikes = emptySet(); swipedIDs = emptyList(); myPicks = emptySet(); nearbyPicks = emptyList()
        awayAccepted = emptySet(); cityCentre = null; centreFor = null; sentHere = null
    }

    // MARK: Actions

    suspend fun create() {
        busy = true
        error = null
        try {
            if (demo) { startDemo(); return }
            val here = Whereabouts.current()
            sentHere = here
            val r = decode(send("POST", "", hereBody(myName, vibe.id, here)), Joined.serializer())
            adopt(r)
            preparePicks()
        } catch (e: Exception) { error = said(e) } finally { busy = false }
    }

    suspend fun join(raw: String) {
        val code = raw.uppercase().filter { it.isLetterOrDigit() }
        if (code.length < 4) { error = L("Codes are six characters."); return }
        if (room?.code == code || busy) return
        if (code == myCode && !demo) { error = L("That's your own code. Give it to friends and they'll land in your game."); return }
        busy = true
        error = null
        try {
            if (demo) { startDemo(); return }
            // Leaving my lobby for theirs: take my seat out so I don't show as waiting in two games.
            val old = room; val s = secret
            if (old != null && s != null) scope.launch { runCatching { send("POST", "/${old.code}/leave", buildJsonObject {}, s) } }
            reset()
            val here = Whereabouts.current()
            sentHere = here
            val r = decode(send("POST", "/$code/join", hereBody(myName, null, here)), Joined.serializer())
            adopt(r)
            preparePicks()
        } catch (e: Exception) { error = said(e) } finally { busy = false }
    }

    private fun hereBody(name: String, vibe: String?, here: HereCity?): JsonElement = buildJsonObject {
        put("name", name)
        if (vibe != null) put("vibe", vibe)
        if (here != null) put("here", Api.json.encodeToJsonElement(HereCity.serializer(), here))
    }

    // MARK: The city this game is for

    /** Tells the game where this phone is, when that's news (the lobby opening, or coming back to it). */
    suspend fun updateHere() {
        if (demo || room?.phase != SDPhase.Lobby) return
        val here = Whereabouts.current() ?: return
        if (here == sentHere) return
        val r = room ?: return; val s = secret ?: return
        sentHere = here
        runCatching { decode(send("POST", "/${r.code}/here", buildJsonObject { put("here", Api.json.encodeToJsonElement(HereCity.serializer(), here)) }, s), Wrapped.serializer()) }
            .getOrNull()?.let { apply(it.room) }
    }

    /** The host's choice: everyone's spread out, but this one's for somewhere in particular. */
    suspend fun setCity(c: HereCity) {
        if (!isHost) return
        val r = room ?: return
        if (demo) { mutate { it.copy(city = SDCity(c.name, c.country), cityByHost = true) }; return }
        val s = secret ?: return
        try {
            val w = decode(send("POST", "/${r.code}/city", buildJsonObject { put("city", Api.json.encodeToJsonElement(HereCity.serializer(), c)) }, s), Wrapped.serializer())
            centreFor = w.room.city; cityCentre = c.lat to c.lng
            apply(w.room)
            preparePicks()
        } catch (e: Exception) { error = said(e) }
    }

    /** The middle of the game's city: where the phone is when that's the city, else looked up by name. */
    private suspend fun locateCity() {
        val city = room?.city
        if (city == null) { cityCentre = null; centreFor = null; return }
        if (centreFor == city && cityCentre != null) return
        centreFor = city
        cityCentre = null
        val here = Whereabouts.city
        if (here != null && here.name == city.name && (city.country == null || here.country == city.country)) {
            cityCentre = Whereabouts.here ?: (here.lat to here.lng)
            return
        }
        val found = Store.cities.firstOrNull { it.name.equals(city.name, ignoreCase = true) }?.let { it.lat to it.lng } ?: withContext(Dispatchers.IO) {
            runCatching {
                val country = city.country?.let { java.util.Locale("", it).getDisplayCountry(java.util.Locale.ENGLISH) }
                @Suppress("DEPRECATION")
                android.location.Geocoder(ChiliApp.instance, java.util.Locale.ENGLISH).getFromLocationName(listOfNotNull(city.name, country).joinToString(", "), 1)
                    ?.firstOrNull()?.let { it.latitude to it.longitude }
            }.getOrNull()
        }
        if (centreFor == city) cityCentre = found
    }

    /** Whether a spot belongs in this game: in its city, or within 60 km of it (the server's rule too). */
    private fun inCity(p: Place): Boolean {
        val city = room?.city ?: return true
        cityCentre?.let { c -> return metres(c.first, c.second, p.lat, p.lng) <= 60_000 }
        return p.cityKey.equals(city.name, ignoreCase = true)
    }

    /** Your hit list in the game's city; without one, in the city Home shows. */
    private val wants: List<Place> get() {
        if (room?.city != null) return Store.wantToGo.filter(::inCity)
        return Store.cityWants.ifEmpty { Store.wantToGo }
    }

    /** Preselects up to five hit-list spots in the game's city. */
    private suspend fun preparePicks() {
        locateCity()
        myPicks = wants.take(5).map { it.id }.toSet()
        if (isHost) findNearby()
        sendPicks()
    }

    val pickable: List<Place> get() {
        val all = ArrayList<Place>(wants)
        // A place you've only been to on Just me visits isn't offered: the whole game would see it as yours.
        val open = Store.openVisits.map { Outlet.key(it.place) }.toSet()
        fun ranked(e: Experience): List<Place> =
            if (room?.city == null) Store.ranked(e).filter { Outlet.key(it) in open }
            else Store.openVisits.map { it.place }.filter { it.experience == e && inCity(it) && Store.verdictOrNever(it) != Rating.Never }
                .sortedByDescending { Store.verdictOrNever(it).raw }
        all += ranked(Experience.Restaurant).take(4)
        all += ranked(Experience.Bar).take(2)
        all += ranked(Experience.Coffee).take(2)
        val seen = HashSet<String>()
        return all.filter { seen.add(it.id) }
    }

    fun togglePick(p: Place) {
        if (p.id in myPicks) myPicks = myPicks - p.id else if (myPicks.size < 8) myPicks = myPicks + p.id
        scope.launch { sendPicks() }
    }

    fun chooseVibe(v: SDVibe) {
        vibe = v
        scope.launch { findNearby(); sendPicks() }
    }

    private fun myCards(): List<SDCard> = pickable.filter { it.id in myPicks }.map { SDCard.of(it, listOf(myName), Store.openVerdict(it)) }

    suspend fun sendPicks() {
        val r = room ?: return; val s = secret ?: return
        if (demo) { demoOffer(); return }
        val body = buildJsonObject {
            put("cards", Api.json.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(SDCard.serializer()), myCards()))
            if (isHost) {
                put("nearby", Api.json.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(SDCard.serializer()), nearbyPicks))
                put("vibe", vibe.id)
            }
        }
        Store.saving { apply(decode(send("POST", "/${r.code}/cards", body, s), Wrapped.serializer()).room) }
    }

    /** Up to ten places near the group that match the vibe, from Apple Maps (free). Needs Apple's map on screen: the lobby lends it. */
    suspend fun findNearby() {
        findingNearby = true
        try {
            locateCity()
            // In the game's city: right where you are when that's the city, else its middle (and a wider look).
            val phone = Here.coordinate(ask = false)
            val cc = cityCentre
            val local = if (cc != null && phone != null) metres(phone.first, phone.second, cc.first, cc.second) <= 60_000 else room?.city == null
            val centre = (if (local) phone ?: cc ?: (Store.city.lat to Store.city.lng) else cc) ?: run { nearbyPicks = emptyList(); return }
            val reach = if (local) 3000.0 else 8000.0
            val span = reach / 111_000
            val items = com.adityavaidya.chili.core.AppleSearch.search(vibe.query, MapRegion(centre.first, centre.second, span, span), span) ?: return
            // Real, characterful venues first: their own website and phone, no chains, no mini marts or food courts,
            // a pleasant distance (not the shop downstairs, not across town).
            fun score(i: com.adityavaidya.chili.kit.map.ApplePlace): Double {
                val d = metres(centre.first, centre.second, i.lat, i.lng)
                var s = (if (i.url.isNotEmpty()) 2.0 else 0.0) + (if (i.phone.isNotEmpty()) 0.5 else 0.0)
                if (Surprise.isChain(i.name)) s -= 4
                s += if (d < 120) -0.5 else if (d < 1800) 1.0 else 0.0
                return s
            }
            nearbyPicks = items.filter { !Surprise.isJunk(it.name) }.sortedByDescending(::score).take(10).map { item ->
                var p = Place.of(item)
                if (vibe.experience != Experience.Restaurant) p = p.copy(experience = vibe.experience)
                SDCard.of(p)
            }
        } finally { findingNearby = false }
    }

    suspend fun start() {
        val r = room ?: return; val s = secret ?: return
        busy = true
        try {
            if (demo) { demoStart(); return }
            apply(decode(send("POST", "/${r.code}/start", buildJsonObject {}, s), Wrapped.serializer()).room)
        } catch (e: Exception) { error = said(e) } finally { busy = false }
    }

    fun swipe(card: SDCard, yes: Boolean) {
        if (card.id in swipedIDs) return
        swipedIDs = swipedIDs + card.id
        if (yes) myLikes = myLikes + card.id
        val r = room
        if (r != null && swipedIDs.size >= r.deck.size) scope.launch { sendSwipes() }
    }

    suspend fun sendSwipes() {
        val r = room ?: return; val s = secret ?: return
        if (r.phase != SDPhase.Swipe || me?.swiped == true) return
        if (demo) { demoSwiped(); return }
        val body = buildJsonObject { putJsonArray("likes") { myLikes.forEach { add(it) } } }
        Store.saving { apply(decode(send("POST", "/${r.code}/swipes", body, s), Wrapped.serializer()).room) }
    }

    fun vote(pick: String) {
        val r = room ?: return
        val i = r.currentMatchIndex ?: return
        if (r.matches[i].myVote != null || now < r.matches[i].startsAt - 400) return
        // Show my vote straight away; the server's copy follows.
        val m = r.matches[i]
        val mine = m.copy(myVote = pick, votesA = m.votesA + if (pick == m.a) 1 else 0, votesB = m.votesB + if (pick == m.a) 0 else 1,
            voters = meID?.let { m.voters + it } ?: m.voters)
        room = r.copy(matches = r.matches.toMutableList().also { it[i] = mine })
        if (demo) return
        val s = secret ?: return
        scope.launch {
            // One retry; if the vote still doesn't land, put the buttons back so you can vote again.
            for (attempt in 0 until 2) {
                val w = runCatching { decode(send("POST", "/${r.code}/vote", buildJsonObject { put("match", i); put("pick", pick) }, s), Wrapped.serializer()) }.getOrNull()
                if (w != null) { apply(w.room); return@launch }
                if (attempt == 0) delay(1000)
            }
            val back = room
            if (back != null && i < back.matches.size && back.matches[i].myVote == pick) {
                val b = back.matches[i]
                val undone = b.copy(myVote = null,
                    votesA = if (pick == b.a) maxOf(0, b.votesA - 1) else b.votesA,
                    votesB = if (pick == b.a) b.votesB else maxOf(0, b.votesB - 1),
                    voters = meID?.let { id -> b.voters.filter { it != id } } ?: b.voters)
                room = back.copy(matches = back.matches.toMutableList().also { it[i] = undone })
            }
            error = L("Your vote didn't go through. Try again.")
        }
    }

    suspend fun playAgain() {
        val r = room ?: return; val s = secret ?: return
        if (busy) return
        busy = true
        try {
            myLikes = emptySet(); swipedIDs = emptyList()
            if (demo) { demoAgain(); return }
            val again = Store.saving { apply(decode(send("POST", "/${r.code}/again", buildJsonObject {}, s), Wrapped.serializer()).room) }
            if (again) sendPicks()
        } finally { busy = false }
    }

    // MARK: Networking

    /** myCode comes back from /mine: my own code, even on the rare day the game had to use a one-off one. */
    @Serializable private data class Joined(val room: SDRoom, val me: Me, val myCode: String? = null)
    @Serializable private data class Me(val id: String, val secret: String)
    @Serializable private data class Wrapped(val room: SDRoom)

    private fun adopt(r: Joined) {
        meID = r.me.id; secret = r.me.secret
        myLikes = emptySet(); swipedIDs = emptyList()
        apply(r.room)
        poll()
    }

    private fun apply(r: SDRoom) {
        clockOffset = r.serverNow - System.currentTimeMillis()
        val old = room
        if (old != null && old.version > r.version && old.code == r.code) return
        if (old?.phase != r.phase && (r.phase == SDPhase.Lobby || r.phase == SDPhase.Swipe)) { myLikes = emptySet(); swipedIDs = emptyList() }
        // Keep my optimistic vote until the server has it.
        var next = r
        val i = next.currentMatchIndex
        if (old != null && i != null && i < old.matches.size && next.matches[i].myVote == null) {
            old.matches[i].myVote?.let { mine -> next = next.copy(matches = next.matches.toMutableList().also { it[i] = it[i].copy(myVote = mine) }) }
        }
        val cityMoved = old != null && old.code == next.code && old.city != next.city && next.phase == SDPhase.Lobby
        room = next
        // The host changed the city: your spots for the new one go in instead.
        if (cityMoved && centreFor != next.city) scope.launch { preparePicks() }
    }

    private fun poll() {
        poller?.cancel()
        poller = scope.launch {
            var failures = 0
            while (isActive) {
                val r = room ?: return@launch
                // In the background, wait to come back rather than polling a room nobody is looking at.
                while (!inFront && isActive) delay(1000)
                val started = System.currentTimeMillis()
                try {
                    val w = get(r.code, r.version)
                    failures = 0
                    val changed = w.room.version != room?.version
                    apply(w.room)
                    // Never hammer the server: at least 300 ms between polls, a full second when nothing moved.
                    val gap = (if (changed) 300 else 1000) - (System.currentTimeMillis() - started)
                    if (gap > 0) delay(gap)
                } catch (e: Ended) {
                    error = L("That game has ended.")
                    return@launch
                } catch (e: kotlinx.coroutines.CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failures++
                    delay(minOf(5, failures) * 1000L)
                }
            }
        }
    }

    /** The server says no in English: here in the phone's own language, where we have it. */
    private fun said(m: String): String =
        if (m.startsWith("Need at least two spots")) "Need at least two spots to play. Add some from your hit list or pick a vibe." else m

    private fun said(e: Exception): String = when (e) {
        is ApiError -> e.text
        is Ended -> L("That game has ended.")
        else -> ApiError.Offline.text
    }

    /** The game isn't there any more. */
    private class Ended : Exception("ended")

    private val http by lazy { OkHttpClient.Builder().connectTimeout(15, TimeUnit.SECONDS).readTimeout(35, TimeUnit.SECONDS).followRedirects(false).build() }

    private fun url(path: String) = AppConfig.apiBase + "/api/native/showdown" + path

    private fun <T> decode(text: String, s: KSerializer<T>): T = try { Api.json.decodeFromString(s, text.ifBlank { "{}" }) } catch (e: Exception) { throw ApiError.Decoding }

    private suspend fun send(method: String, path: String, body: JsonElement?, secret: String? = null, signedIn: Boolean = false): String {
        val rb = body?.let { Api.json.encodeToString(JsonElement.serializer(), it).toRequestBody("application/json".toMediaType()) }
        val req = Request.Builder().url(url(path)).method(method, rb).header("Accept", "application/json").header("X-Chili-Platform", "android").apply {
            if (secret != null) header("X-Showdown-Secret", secret)
            // Joining with a sign-in lets the server tidy up your old seat; My code needs it.
            if (signedIn || path.endsWith("/join")) Api.token?.let { header("Authorization", "Bearer $it") }
        }.build()
        return run(req)
    }

    private suspend fun get(code: String, since: Int): Wrapped {
        val u = url("/$code").toHttpUrl().newBuilder().addQueryParameter("v", since.toString()).build()
        val req = Request.Builder().url(u).header("Accept", "application/json").apply { secret?.let { header("X-Showdown-Secret", it) } }.build()
        return decode(run(req), Wrapped.serializer())
    }

    private suspend fun run(req: Request): String = withContext(Dispatchers.IO) {
        val resp = try { http.newCall(req).execute() } catch (e: IOException) { throw ApiError.Offline }
        resp.use { r ->
            val text = try { r.body.string() } catch (e: IOException) { throw ApiError.Offline }
            if (r.code !in 200..299) {
                val msg = runCatching { Api.json.decodeFromString(MapSerializer(String.serializer(), String.serializer()), text)["error"] }.getOrNull()
                // Only a 404 means there's no such game. A server having a moment never ends one that's being played.
                if (req.method == "GET" && r.code == 404) throw Ended()
                throw ApiError.Server(if (r.code >= 500) ApiError.BUSY else msg?.let(::said) ?: ApiError.BUSY)
            }
            text
        }
    }

    // MARK: Demo: the same game on this phone, with Priya, Arjun and Mei

    private val botNames = listOf("Priya", "Arjun", "Mei")

    private fun demoRoom() = SDRoom(code = "K7MXQ4", version = 1, phase = SDPhase.Lobby, hostId = "me", vibe = vibe.id, serverNow = now,
        players = listOf(SDPlayer("me", myName)), city = SDCity("Singapore", "SG"))

    private fun startDemo() {
        reset()
        meID = "me"; secret = "demo"; clockOffset = 0.0
        room = demoRoom()
        val stage = demoStage
        myPicks = pickable.take(4).map { it.id }.toSet()
        nearbyPicks = demoNearby
        bots = scope.launch {
            if (stage == "lobby") {
                for ((i, n) in botNames.withIndex()) {
                    delay(if (i == 0) 600 else 900)
                    val away = n == "Mei" && demoAway
                    mutate { r -> val ps = r.players + SDPlayer(n, n, offered = 3, city = if (away) "Dubai" else null, away = if (away) true else null); r.copy(players = ps, allHere = ps.none { it.away == true }) }
                }
                return@launch
            }
            mutate { r -> r.copy(players = r.players + botNames.map { SDPlayer(it, it, offered = 3) }) }
            demoOffer()
            demoStart()
            if (stage == "swipe") return@launch
            swipedIDs = room?.deck?.map { it.id } ?: emptyList()
            myLikes = room?.deck?.take(5)?.map { it.id }?.toSet() ?: emptySet()
            demoSwiped(instant = true)
            if (stage == "finals") return@launch
            // Jump to the end: everyone has voted, Bar Cicheti took it.
            bots?.cancel()
            mutate { r ->
                val fin = r.finalists
                if (fin.size != 4) return@mutate r
                r.copy(matches = listOf(
                    SDMatch(fin[0], fin[3], winner = fin[0], votesA = 3, votesB = 1, myVote = fin[0]),
                    SDMatch(fin[1], fin[2], winner = fin[2], votesA = 1, votesB = 3, myVote = fin[2]),
                    SDMatch(fin[0], fin[2], winner = fin[0], votesA = 3, votesB = 1, myVote = fin[0]),
                ), winner = fin[0], phase = SDPhase.Done)
            }
        }
    }

    private fun mutate(f: (SDRoom) -> SDRoom) {
        val r = room ?: return
        room = f(r).copy(version = r.version + 1, serverNow = now)
    }

    private fun demoOffer() {
        val mine = myCards()
        mutate { r -> r.copy(players = r.players.map { if (it.id == "me") it.copy(offered = mine.size) else it }, nearbyCount = nearbyPicks.size, vibe = vibe.id) }
    }

    private val demoNearby: List<SDCard> get() {
        val city = DemoSpots.place("cicheti").city
        return Store.places.filter { it.city == city }.take(10).map { SDCard.of(it, rating = Store.verdict(it)) }
    }

    private fun demoStart() {
        val deck = ArrayList<SDCard>()
        for (c in myCards() + demoNearby) if (deck.none { it.id == c.id }) deck += c
        var d = deck.take(10).toMutableList()
        // Friends saved a couple of the same places.
        d = d.mapIndexed { i, c -> if (i % 3 == 1) c.copy(from = c.from + botNames[i % 3]) else c }.toMutableList()
        // Bar Cicheti leads the deck in demo screenshots.
        val ci = d.indexOfFirst { it.id == "cicheti" }
        if (ci > 0) { val t = d[0]; d[0] = d[ci]; d[ci] = t }
        myLikes = emptySet(); swipedIDs = emptyList()
        mutate { r -> r.copy(deck = d, phase = SDPhase.Swipe, swipeEndsAt = now + 15_000, finalists = emptyList(), matches = emptyList(), winner = null,
            tally = emptyMap(), players = r.players.map { it.copy(swiped = false) }) }
        val previous = bots
        bots = scope.launch {
            if (previous != coroutineContext[Job]) previous?.cancel()
            for ((i, n) in botNames.withIndex()) {
                delay((4000 + i * 3000).toLong())
                mutate { r -> r.copy(players = r.players.map { if (it.id == n) it.copy(swiped = true) else it }) }
            }
            delay(18_000)
            demoSwiped()
        }
    }

    private fun demoSwiped(instant: Boolean = false) {
        val r = room ?: return
        if (r.phase != SDPhase.Swipe) return
        val tally = HashMap<String, Int>()
        for ((i, c) in r.deck.withIndex()) {
            val bots = listOf(0, 1, 2).count { (i * 7 + it * 3) % 4 != 0 }
            tally[c.id] = bots + (if (c.id in myLikes) 1 else 0) + (if (c.id == "cicheti") 1 else 0)
        }
        val order = r.deck.map { it.id }.sortedByDescending { tally[it] ?: 0 }
        val fin = order.take(if (r.deck.size >= 4) 4 else 2)
        // One spot (or none) in the deck: no face-off to run, it simply wins.
        if (fin.size < 2) {
            mutate { it.copy(tally = tally, finalists = fin, winner = fin.firstOrNull(), phase = SDPhase.Done) }
            return
        }
        val start = now + if (instant) 0 else 2600
        mutate { x ->
            x.copy(players = x.players.map { it.copy(swiped = true) }, tally = tally, finalists = fin, phase = SDPhase.Finals,
                matches = if (fin.size == 4) listOf(m(fin[0], fin[3], start), m(fin[1], fin[2], start + 12_600)) else listOf(m(fin[0], fin[1], start)))
        }
        runDemoFinals()
    }

    private fun m(a: String, b: String, s: Double) = SDMatch(a, b, startsAt = s, endsAt = s + 10_000)

    private fun runDemoFinals() {
        val previous = bots
        bots = scope.launch {
            previous?.cancel()
            while (isActive) {
                val r = room ?: break
                if (r.phase != SDPhase.Finals) break
                val i = r.currentMatchIndex ?: break
                val mt = r.matches[i]
                delay(maxOf(0L, (mt.startsAt - now).toLong()))
                for ((k, n) in botNames.withIndex()) {
                    delay((700 + k * 900).toLong())
                    mutate { x ->
                        val pickA = (k + i) % 3 != 2
                        val cur = x.matches[i]
                        x.copy(matches = x.matches.toMutableList().also { it[i] = cur.copy(voters = cur.voters + n, votesA = cur.votesA + if (pickA) 1 else 0, votesB = cur.votesB + if (pickA) 0 else 1) })
                    }
                }
                val wait = if (room?.matches?.getOrNull(i)?.myVote != null) 600.0 else maxOf(0.0, (room?.matches?.getOrNull(i)?.endsAt ?: 0.0) - now)
                delay(wait.toLong())
                if (demoHold) return@launch
                mutate { x ->
                    var cur = x.matches[i]
                    cur = if (cur.votesA == cur.votesB) cur.copy(coinFlip = true, winner = if (Random.nextBoolean()) cur.a else cur.b)
                          else cur.copy(winner = if (cur.votesA > cur.votesB) cur.a else cur.b)
                    cur = cur.copy(endsAt = now)
                    var ms = x.matches.toMutableList().also { it[i] = cur }
                    var y = x.copy(matches = ms)
                    if (y.finalists.size == 4 && ms.size == 2 && ms.all { it.winner != null }) {
                        y = y.copy(matches = ms + m(ms[0].winner!!, ms[1].winner!!, now + 2600))
                    } else {
                        val n = y.currentMatchIndex
                        if (n == null) y = y.copy(winner = cur.winner, phase = SDPhase.Done)
                        else { ms = ms.toMutableList().also { it[n] = it[n].copy(startsAt = now + 2600, endsAt = now + 12_600) }; y = y.copy(matches = ms) }
                    }
                    y
                }
            }
        }
    }

    private fun demoAgain() {
        bots?.cancel()
        mutate { r -> r.copy(phase = SDPhase.Lobby, deck = emptyList(), finalists = emptyList(), matches = emptyList(), winner = null, tally = emptyMap(),
            players = r.players.map { it.copy(swiped = false) }) }
    }
}
