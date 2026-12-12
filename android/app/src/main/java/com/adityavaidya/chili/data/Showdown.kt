package com.adityavaidya.chili.data

import android.content.Context
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.KSerializer
import kotlinx.serialization.Serializable
import kotlinx.serialization.serializer
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlin.random.Random

// Chili Showdown, like ShowdownGame.swift: the group picks where to go in about two minutes.
// Lobby (everyone drops in hit-list spots, the host picks a mood and we top up with nearby places) → a 15-second swipe
// round, everyone at once → the top four go head to head (two semis and a final, live votes) → a winner. The server keeps
// the room; phones long-poll for changes. In demo mode the whole game runs on this phone against three friendly bots.

@Serializable
data class SDCard(
    val id: String, val name: String, val experience: String = "restaurant", val cuisine: String? = null, val area: String? = null,
    val city: String? = null, val country: String? = null, val lat: Double = 0.0, val lng: Double = 0.0,
    val from: List<String> = emptyList(), val rating: Int? = null, val had: String? = null,
) {
    val place get() = PlaceDto(key = id, name = name, experience = experience, cuisine = cuisine, area = area, city = city, country = country, lat = lat, lng = lng)
    val verdict: Verdict? get() = rating?.let { Verdict.of(it) }
    val kind get() = Experience.of(experience)
    val line: String get() = listOfNotNull(cuisine, area).joinToString(" · ").ifEmpty { city ?: kind.single }

    companion object {
        fun of(p: PlaceDto, from: List<String> = emptyList(), rating: Verdict? = null): SDCard {
            val order = ChiliApp.store.visitsAt(p).mapNotNull { it.order }.groupingBy { it.lowercase() }.eachCount().maxByOrNull { it.value }?.key
            return SDCard(
                p.key, p.name, p.experience, p.realCuisine, p.area?.ifEmpty { null }, p.city?.ifEmpty { null }, p.country?.ifEmpty { null },
                p.lat ?: 0.0, p.lng ?: 0.0, from, rating?.value, order?.let { (from.firstOrNull()?.let { f -> "$f had " } ?: "Had ") + it },
            )
        }
    }
}

@Serializable data class SDPlayer(val id: String, val name: String, val swiped: Boolean = false, val offered: Int = 0)

@Serializable
data class SDMatch(
    val a: String, val b: String, val startsAt: Double = 0.0, val endsAt: Double = 0.0, val winner: String? = null, val coinFlip: Boolean = false,
    val votesA: Int = 0, val votesB: Int = 0, val voters: List<String> = emptyList(), val myVote: String? = null,
)

@Serializable
data class SDRoom(
    val code: String, val version: Int = 0, val phase: String = "lobby", val hostId: String = "", val vibe: String = "Anything good",
    val serverNow: Double = 0.0, val players: List<SDPlayer> = emptyList(), val nearbyCount: Int = 0, val deck: List<SDCard> = emptyList(),
    val swipeEndsAt: Double? = null, val tally: Map<String, Int> = emptyMap(), val finalists: List<String> = emptyList(),
    val matches: List<SDMatch> = emptyList(), val winner: String? = null,
) {
    fun card(id: String?) = deck.firstOrNull { it.id == id }
    val currentMatchIndex: Int? get() = matches.indexOfFirst { it.winner == null }.takeIf { it >= 0 }
}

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

@Serializable private data class SDMe(val id: String, val secret: String)
@Serializable private data class SDJoined(val room: SDRoom, val me: SDMe, val myCode: String? = null)
@Serializable private data class SDWrapped(val room: SDRoom)
@Serializable private data class SDNameVibe(val name: String, val vibe: String)
@Serializable private data class SDName(val name: String)
@Serializable private data class SDCards(val cards: List<SDCard>, val nearby: List<SDCard>? = null, val vibe: String? = null)
@Serializable private data class SDLikes(val likes: List<String>)
@Serializable private data class SDVote(val match: Int, val pick: String)
@Serializable private data class SDFriends(val friendIds: List<String>)
@Serializable private class SDEmpty

object Showdown {
    const val CODE_LENGTH = 6
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.showdown", Context.MODE_PRIVATE)

    var room by mutableStateOf<SDRoom?>(null); private set
    var meId by mutableStateOf<String?>(null); private set
    var error by mutableStateOf<String?>(null)
    var busy by mutableStateOf(false); private set
    var opening by mutableStateOf(false); private set
    var vibe by mutableStateOf(SDVibe.all[0]); private set
    var findingNearby by mutableStateOf(false); private set
    var nearbyPicks by mutableStateOf<List<SDCard>>(emptyList()); private set
    val myLikes = mutableStateListOf<String>()
    val swipedIds = mutableStateListOf<String>()
    val myPicks = mutableStateListOf<String>()

    var myCode: String
        get() = prefs.getString("myCode", "") ?: ""
        set(v) { prefs.edit().putString("myCode", v).apply() }
    var savedName: String
        get() = prefs.getString("name", "") ?: ""
        set(v) { prefs.edit().putString("name", v).apply() }

    private var secret: String? = null
    private var clockOffset = 0.0
    private var poller: Job? = null
    private var bots: Job? = null
    private val demo get() = ChiliApp.store.demo

    val isHost get() = room != null && room?.hostId == meId
    val onMyCode get() = room != null && myCode.isNotEmpty() && room?.code == myCode
    val me get() = room?.players?.firstOrNull { it.id == meId }
    val host get() = room?.players?.firstOrNull { it.id == room?.hostId }
    val now get() = System.currentTimeMillis() + clockOffset
    val shareUrl get() = room?.let { BuildConfig.API_BASE + "/showdown/" + it.code }
    val myName: String get() {
        val n = ChiliApp.store.me.value?.displayName?.split(" ")?.firstOrNull() ?: savedName
        return n.ifEmpty { "Me" }
    }

    // ---------- Lifecycle ----------

    fun open(code: String? = null, demoStage: String? = null) {
        if (demo) { startDemo(demoStage ?: "lobby"); return }
        if (code != null) scope.launch { join(code) }
        else if (room == null) scope.launch { openMine() }
    }

    /** The lobby on my own code (signed in only; otherwise the start screen offers a one-off game). */
    private suspend fun openMine() {
        if (ChiliApp.store.signedIn.value.not() || opening) return
        opening = true
        error = null
        try {
            val r = post<SDNameVibe, SDJoined>("/mine", SDNameVibe(myName, vibe.id), if (onMyCode) secret else null)
            myCode = r.myCode ?: r.room.code
            adopt(r)
            preparePicks()
        } catch (e: ApiException) {
            if (e.message?.contains("signed in") != true) error = e.message
        } finally { opening = false }
    }

    fun close() {
        val r = room; val s = secret
        if (r != null && s != null && !demo) scope.launch { runCatching { post<SDEmpty, SDEmpty>("/${r.code}/leave", SDEmpty(), s) } }
        reset()
    }

    private fun reset() {
        poller?.cancel(); bots?.cancel()
        room = null; meId = null; secret = null; error = null
        myLikes.clear(); swipedIds.clear(); myPicks.clear(); nearbyPicks = emptyList()
    }

    // ---------- Actions ----------

    fun create() = scope.launch {
        busy = true; error = null
        try {
            if (demo) { startDemo("lobby"); return@launch }
            adopt(post<SDNameVibe, SDJoined>("", SDNameVibe(myName, vibe.id)))
            preparePicks()
        } catch (e: ApiException) { error = e.message } finally { busy = false }
    }

    suspend fun join(raw: String) {
        val code = raw.uppercase().filter { it.isLetterOrDigit() }
        if (code.length < 4) { error = "Codes are six characters."; return }
        if (room?.code == code || busy) return
        if (code == myCode && !demo) { error = "That's your own code. Give it to friends and they'll land in your game."; return }
        busy = true; error = null
        try {
            if (demo) { startDemo("lobby"); return }
            val old = room; val s = secret
            if (old != null && s != null) scope.launch { runCatching { post<SDEmpty, SDEmpty>("/${old.code}/leave", SDEmpty(), s) } }
            reset()
            adopt(post<SDName, SDJoined>("/$code/join", SDName(myName)))
            preparePicks()
        } catch (e: ApiException) { error = e.message } finally { busy = false }
    }

    suspend fun invite(friendIds: List<String>) {
        val r = room ?: return; val s = secret ?: return
        post<SDFriends, SDEmpty>("/${r.code}/invite", SDFriends(friendIds), s)
    }

    /** Your hit list near the group, then your best spots of each kind. */
    val pickable: List<PlaceDto> get() {
        val store = ChiliApp.store
        val all = store.wantToGo.value + store.ranked(Experience.Restaurant).take(4) + store.ranked(Experience.Bar).take(2) + store.ranked(Experience.Coffee).take(2)
        return all.distinctBy { it.key }
    }

    private suspend fun preparePicks() {
        myPicks.clear(); myPicks.addAll(ChiliApp.store.wantToGo.value.take(5).map { it.key })
        if (isHost) findNearby()
        sendPicks()
    }

    fun togglePick(p: PlaceDto) {
        if (p.key in myPicks) myPicks.remove(p.key) else if (myPicks.size < 8) myPicks.add(p.key)
        scope.launch { sendPicks() }
    }

    fun pickVibe(v: SDVibe) {
        vibe = v
        scope.launch { findNearby(); sendPicks() }
    }

    private fun myCards(): List<SDCard> = pickable.filter { it.key in myPicks }.map { p ->
        SDCard.of(p, listOf(myName), ChiliApp.store.visitsAt(p).maxByOrNull { it.verdict }?.rating)
    }

    private suspend fun sendPicks() {
        val r = room ?: return; val s = secret ?: return
        if (demo) { demoOffer(); return }
        runCatching { post<SDCards, SDWrapped>("/${r.code}/cards", SDCards(myCards(), if (isHost) nearbyPicks else null, if (isHost) vibe.id else null), s) }.getOrNull()?.let { apply(it.room) }
    }

    /** Up to ten places near the group that fit the mood, from OpenStreetMap (free). */
    private suspend fun findNearby() {
        if (demo) return
        findingNearby = true
        try {
            val store = ChiliApp.store
            val here = com.adityavaidya.chili.ui.roughLocation(ChiliApp.instance) ?: store.city().let { it.lat to it.lng }
            val found = runCatching { PlaceSearch.search(vibe.query, here.first, here.second) }.getOrDefault(emptyList())
            nearbyPicks = found.take(10).map { p -> SDCard.of(if (vibe.experience != Experience.Restaurant) p.copy(experience = vibe.experience.key) else p) }
        } finally { findingNearby = false }
    }

    fun start() = scope.launch {
        val r = room ?: return@launch; val s = secret ?: return@launch
        busy = true
        try {
            if (demo) { demoStart(); return@launch }
            apply(post<SDEmpty, SDWrapped>("/${r.code}/start", SDEmpty(), s).room)
        } catch (e: ApiException) { error = e.message } finally { busy = false }
    }

    fun swipe(c: SDCard, yes: Boolean) {
        if (c.id in swipedIds) return
        swipedIds.add(c.id)
        if (yes) myLikes.add(c.id)
        val r = room
        if (r != null && swipedIds.size >= r.deck.size) scope.launch { sendSwipes() }
    }

    suspend fun sendSwipes() {
        val r = room ?: return; val s = secret ?: return
        if (r.phase != "swipe" || me?.swiped == true) return
        if (demo) { demoSwiped(); return }
        runCatching { post<SDLikes, SDWrapped>("/${r.code}/swipes", SDLikes(myLikes.toList()), s) }.getOrNull()?.let { apply(it.room) }
    }

    fun vote(pick: String) {
        val r = room ?: return
        val i = r.currentMatchIndex ?: return
        val m = r.matches[i]
        if (m.myVote != null || now < m.startsAt - 400) return
        // Show my vote straight away; the server's copy follows.
        room = r.copy(matches = r.matches.toMutableList().also {
            it[i] = m.copy(myVote = pick, votesA = m.votesA + if (pick == m.a) 1 else 0, votesB = m.votesB + if (pick == m.b) 1 else 0, voters = m.voters + listOfNotNull(meId))
        })
        if (demo) return
        val s = secret ?: return
        scope.launch {
            repeat(2) { attempt ->
                val back = runCatching { post<SDVote, SDWrapped>("/${r.code}/vote", SDVote(i, pick), s) }.getOrNull()
                if (back != null) { apply(back.room); return@launch }
                if (attempt == 0) delay(1000)
            }
            room?.let { cur ->
                if (cur.matches.indices.contains(i) && cur.matches[i].myVote == pick) {
                    val x = cur.matches[i]
                    room = cur.copy(matches = cur.matches.toMutableList().also {
                        it[i] = x.copy(myVote = null, votesA = if (pick == x.a) maxOf(0, x.votesA - 1) else x.votesA, votesB = if (pick == x.b) maxOf(0, x.votesB - 1) else x.votesB, voters = x.voters - (meId ?: ""))
                    })
                }
            }
            error = "Your vote didn't go through. Try again."
        }
    }

    fun playAgain() = scope.launch {
        val r = room ?: return@launch; val s = secret ?: return@launch
        if (busy) return@launch
        busy = true
        myLikes.clear(); swipedIds.clear()
        try {
            if (demo) { demoAgain(); return@launch }
            runCatching { post<SDEmpty, SDWrapped>("/${r.code}/again", SDEmpty(), s) }.getOrNull()?.let { apply(it.room) }
            sendPicks()
        } finally { busy = false }
    }

    // ---------- Networking ----------

    private fun adopt(r: SDJoined) {
        meId = r.me.id; secret = r.me.secret
        myLikes.clear(); swipedIds.clear()
        apply(r.room)
        poll()
    }

    private fun apply(r: SDRoom) {
        clockOffset = r.serverNow - System.currentTimeMillis()
        val old = room
        if (old != null && old.version > r.version && old.code == r.code) return
        if (old?.phase != r.phase && (r.phase == "lobby" || r.phase == "swipe")) { myLikes.clear(); swipedIds.clear() }
        // Keep my optimistic vote until the server has it.
        var next = r
        val i = next.currentMatchIndex
        if (old != null && i != null && i < old.matches.size && next.matches[i].myVote == null) {
            old.matches[i].myVote?.let { mine -> next = next.copy(matches = next.matches.toMutableList().also { it[i] = it[i].copy(myVote = mine) }) }
        }
        room = next
    }

    private fun poll() {
        poller?.cancel()
        poller = scope.launch {
            var failures = 0
            while (isActive) {
                val r = room ?: return@launch
                val started = System.currentTimeMillis()
                try {
                    val w = get(r.code, r.version)
                    failures = 0
                    val changed = w.room.version != room?.version
                    apply(w.room)
                    // Never hammer the server: at least 300 ms between polls, a full second when nothing moved.
                    val gap = (if (changed) 300 else 1000) - (System.currentTimeMillis() - started)
                    if (gap > 0) delay(gap)
                } catch (e: ApiException) {
                    val m = e.message.orEmpty()
                    if (m.contains("finished") || m.contains("wrong")) { error = "That game has ended."; return@launch }
                    failures++
                    delay(minOf(5, failures) * 1000L)
                }
            }
        }
    }

    private val http by lazy { ChiliApp.store.api.http.newBuilder().readTimeout(40, TimeUnit.SECONDS).build() }

    private suspend inline fun <reified B, reified T> post(path: String, body: B, secret: String? = null): T =
        send(path, "POST", json.encodeToString(serializer<B>(), body), secret, serializer<T>())

    private suspend fun get(code: String, since: Int): SDWrapped {
        val url = (BuildConfig.API_BASE + "/api/native/showdown/$code").toHttpUrl().newBuilder().addQueryParameter("v", since.toString()).build().toString()
        return send(url, "GET", null, secret, serializer<SDWrapped>(), full = true)
    }

    private suspend fun <T> send(path: String, method: String, body: String?, secret: String?, out: KSerializer<T>, full: Boolean = false): T = withContext(Dispatchers.IO) {
        val url = if (full) path else BuildConfig.API_BASE + "/api/native/showdown" + path
        val rb = body?.toRequestBody("application/json".toMediaType())
        val req = Request.Builder().url(url).method(method, rb).apply { if (secret != null) header("X-Showdown-Secret", secret) }.build()
        val resp = try { http.newCall(req).execute() } catch (e: IOException) { throw ApiException("You're offline. Check your connection and try again.") }
        resp.use { r ->
            val text = r.body.string()
            if (!r.isSuccessful) {
                val msg = runCatching { json.decodeFromString<Map<String, String>>(text)["error"] }.getOrNull()
                throw ApiException(msg ?: "Something went wrong (${r.code}). Try again.", r.code)
            }
            json.decodeFromString(out, text.ifBlank { "{}" })
        }
    }

    // ---------- Demo: the same game on this phone, with Priya, Arjun and Mei ----------

    private val botNames = listOf("Priya", "Arjun", "Mei")

    private fun mutate(f: (SDRoom) -> SDRoom) {
        val r = room ?: return
        room = f(r).let { it.copy(version = it.version + 1, serverNow = now) }
    }

    private val demoNearby: List<SDCard> get() {
        val s = ChiliApp.store
        return s.visits.value.map { it.place }.distinctBy { it.key }.filter { it.city == "Singapore" }.take(10)
            .map { p -> SDCard.of(p, emptyList(), s.visitsAt(p).firstOrNull()?.rating) }
    }

    private fun startDemo(stage: String) {
        reset()
        meId = "me"; secret = "demo"; clockOffset = 0.0
        room = SDRoom(code = "K7MX4P", version = 1, hostId = "me", vibe = vibe.id, serverNow = now, players = listOf(SDPlayer("me", myName)))
        myPicks.addAll(pickable.take(4).map { it.key })
        nearbyPicks = demoNearby
        bots = scope.launch {
            if (stage == "lobby") {
                botNames.forEachIndexed { i, n ->
                    delay(if (i == 0) 600 else 900)
                    mutate { it.copy(players = it.players + SDPlayer(n, n, offered = 3)) }
                }
                demoOffer()
                return@launch
            }
            mutate { r -> r.copy(players = r.players + botNames.map { SDPlayer(it, it, offered = 3) }) }
            demoOffer()
            demoStart(keepBots = true)
            if (stage == "swipe") return@launch
            swipedIds.addAll(room?.deck?.map { it.id }.orEmpty())
            myLikes.addAll(room?.deck?.take(5)?.map { it.id }.orEmpty())
            demoSwiped(instant = true, hold = stage == "finals")
            if (stage == "finals") return@launch
            mutate { r ->
                val fin = r.finalists
                if (fin.size != 4) r else r.copy(
                    matches = listOf(
                        SDMatch(fin[0], fin[3], winner = fin[0], votesA = 3, votesB = 1, myVote = fin[0]),
                        SDMatch(fin[1], fin[2], winner = fin[2], votesA = 1, votesB = 3, myVote = fin[2]),
                        SDMatch(fin[0], fin[2], winner = fin[0], votesA = 3, votesB = 1, myVote = fin[0]),
                    ), winner = fin[0], phase = "done",
                )
            }
        }
    }

    private fun demoOffer() {
        val mine = myCards()
        mutate { r -> r.copy(players = r.players.map { if (it.id == "me") it.copy(offered = mine.size) else it }, nearbyCount = nearbyPicks.size, vibe = vibe.id) }
    }

    private fun demoStart(keepBots: Boolean = false) {
        val deck = (myCards() + demoNearby).distinctBy { it.id }.take(10).mapIndexed { i, c -> if (i % 3 == 1) c.copy(from = c.from + botNames[i % 3]) else c }.toMutableList()
        val ci = deck.indexOfFirst { it.id == "cicheti" }
        if (ci > 0) { val t = deck[0]; deck[0] = deck[ci]; deck[ci] = t }
        myLikes.clear(); swipedIds.clear()
        mutate { r -> r.copy(deck = deck, phase = "swipe", swipeEndsAt = now + 15_000, finalists = emptyList(), matches = emptyList(), winner = null, tally = emptyMap(), players = r.players.map { it.copy(swiped = false) }) }
        if (keepBots) return
        bots?.cancel()
        bots = scope.launch {
            botNames.forEachIndexed { i, n ->
                delay(4000L + i * 3000L)
                mutate { r -> r.copy(players = r.players.map { if (it.id == n) it.copy(swiped = true) else it }) }
            }
            delay(18_000)
            demoSwiped()
        }
    }

    private fun m(a: String, b: String, s: Double) = SDMatch(a, b, startsAt = s, endsAt = s + 10_000)

    private fun demoSwiped(instant: Boolean = false, hold: Boolean = false) {
        val r = room ?: return
        if (r.phase != "swipe") return
        val tally = r.deck.mapIndexed { i, c ->
            c.id to (listOf(0, 1, 2).count { (i * 7 + it * 3) % 4 != 0 } + (if (c.id in myLikes) 1 else 0) + (if (c.id == "cicheti") 1 else 0))
        }.toMap()
        val order = r.deck.map { it.id }.sortedByDescending { tally[it] ?: 0 }
        val fin = order.take(if (r.deck.size >= 4) 4 else 2)
        if (fin.size < 2) { mutate { it.copy(tally = tally, finalists = fin, winner = fin.firstOrNull(), phase = "done") }; return }
        val start = now + if (instant) 0.0 else 2600.0
        mutate { x ->
            x.copy(players = x.players.map { it.copy(swiped = true) }, tally = tally, finalists = fin, phase = "finals",
                matches = if (fin.size == 4) listOf(m(fin[0], fin[3], start), m(fin[1], fin[2], start + 12_600)) else listOf(m(fin[0], fin[1], start)))
        }
        if (!hold) runDemoFinals() else runDemoFinals(hold = true)
    }

    private fun runDemoFinals(hold: Boolean = false) {
        bots?.cancel()
        bots = scope.launch {
            while (isActive) {
                val r = room ?: return@launch
                if (r.phase != "finals") return@launch
                val i = r.currentMatchIndex ?: return@launch
                delay(maxOf(0.0, r.matches[i].startsAt - now).toLong())
                botNames.forEachIndexed { k, n ->
                    delay(700L + k * 900L)
                    mutate { x ->
                        val mm = x.matches[i]; val pickA = (k + i) % 3 != 2
                        x.copy(matches = x.matches.toMutableList().also { it[i] = mm.copy(voters = mm.voters + n, votesA = mm.votesA + if (pickA) 1 else 0, votesB = mm.votesB + if (pickA) 0 else 1) })
                    }
                }
                if (hold) return@launch
                val cur = room ?: return@launch
                val wait = if (cur.matches[i].myVote != null) 600.0 else maxOf(0.0, cur.matches[i].endsAt - now)
                delay(wait.toLong())
                mutate { x ->
                    var mm = x.matches[i]
                    mm = if (mm.votesA == mm.votesB) mm.copy(coinFlip = true, winner = if (Random.nextBoolean()) mm.a else mm.b) else mm.copy(winner = if (mm.votesA > mm.votesB) mm.a else mm.b)
                    mm = mm.copy(endsAt = now)
                    val ms = x.matches.toMutableList().also { it[i] = mm }
                    when {
                        x.finalists.size == 4 && ms.size == 2 && ms.all { it.winner != null } -> x.copy(matches = ms + m(ms[0].winner!!, ms[1].winner!!, now + 2600))
                        ms.none { it.winner == null } -> x.copy(matches = ms, winner = mm.winner, phase = "done")
                        else -> {
                            val n = ms.indexOfFirst { it.winner == null }
                            ms[n] = ms[n].copy(startsAt = now + 2600, endsAt = now + 12_600)
                            x.copy(matches = ms)
                        }
                    }
                }
            }
        }
    }

    private fun demoAgain() {
        bots?.cancel()
        mutate { r -> r.copy(phase = "lobby", deck = emptyList(), finalists = emptyList(), matches = emptyList(), winner = null, tally = emptyMap(), players = r.players.map { it.copy(swiped = false) }) }
    }
}
