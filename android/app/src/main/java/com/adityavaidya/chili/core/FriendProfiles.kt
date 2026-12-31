package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import java.time.Instant
import java.time.LocalDate
import java.util.TimeZone

/*
 * A friend's profile (FriendProfile.swift): who they are as an eater, their numbers, their cities, favourites and recent
 * spots. From GET /friends/:id/profile. Until that answers (or if it can't), we build what we can from the feed on this phone.
 */
@Serializable
data class FriendProfile(
    /** /people/:id says person. */
    val friend: Friend? = null, val person: Friend? = null,
    val sharing: Boolean, val stats: Stats? = null, val cities: List<CityRow>? = null, val type: TypeInfo? = null, val favourites: List<PlaceDTO>? = null,
    val visits: List<Item>? = null, val bothBeenCount: Int? = null,
    /** Places you've both logged: both-loved first, then most recent. */
    val bothBeen: List<Both>? = null,
    val taste: JsonElement? = null,
    /** Public: you can open their friends list. Private: only how many they have. */
    val publicProfile: Boolean? = null, val friendCount: Int? = null,
) {
    @Serializable data class Stats(val spots: Int = 0, val visits: Int = 0, val cities: Int = 0, val thisMonthSpots: Int = 0, @Serializable(with = InstantSerializer::class) val since: Instant? = null)
    @Serializable data class CityRow(val name: String, val country: String? = null, val spots: Int = 0)
    /** Their eating type. `card` (its art) and `creds` stay as the server sent them, for the type's own screens to read. */
    @Serializable data class TypeInfo(val key: String, val name: String, val card: JsonElement? = null, val creds: JsonElement? = null)
    @Serializable
    data class Item(
        val visitId: String, val place: PlaceDTO, val verdict: Int, val note: String? = null,
        @Serializable(with = InstantSerializer::class) val visitDate: Instant? = null, @Serializable(with = InstantSerializer::class) val createdAt: Instant? = null,
        /** In place of both dates for anyone who isn't a friend. */
        val month: String? = null,
        /** You were there and haven't rated it: not shown until you have. */
        val sealed: Boolean? = null,
    )
    @Serializable
    data class Both(val place: PlaceDTO, val mine: Int? = null, val theirs: Int? = null, val myVisits: Int? = null, val theirVisits: Int? = null,
                    @Serializable(with = InstantSerializer::class) val lastAt: Instant? = null)
    /** How alike your verdicts are on places you've both been. agreement is null under three shared places. */
    data class Taste(val shared: Int, val agreement: Int?, val bothLoved: List<TasteTwin.Spot>, val splits: List<TasteTwin.Split>)

    val who: Friend get() = friend ?: person ?: Friend("", "")
    val tasteRead: Taste? get() {
        val t = taste ?: return null
        fun int(k: String) = runCatching { Api.json.decodeFromJsonElement(kotlinx.serialization.serializer<Int?>(), t.field(k)!!) }.getOrNull()
        if (t !is kotlinx.serialization.json.JsonObject) return null
        return Taste(int("shared") ?: 0, int("agreement"), lossyList(t.field("bothLoved")), lossyList(t.field("splits")))
    }
    /** The visits as the app's own type. */
    fun friendVisits(): List<FriendVisit> = (visits ?: emptyList()).filter { it.sealed != true }.map {
        val day = it.visitDate ?: it.month?.let(VisitMonth::date) ?: Instant.now()
        FriendVisit(id = it.visitId, friend = who, place = it.place.place, visitDate = day, createdAt = it.createdAt ?: day,
            rating = Rating.of(it.verdict), note = it.note ?: "", month = if (it.visitDate == null) it.month else null)
    }
}

/** The person whose verdicts match yours best, and one place in it (TasteTwin.swift). */
object TasteTwin {
    @Serializable data class Spot(val name: String, val city: String? = null)
    @Serializable data class Split(val name: String, val city: String? = null, val mine: Int = 0, val theirs: Int = 0)
}

/** What a profile screen shows, from the server or, failing that, from the feed already on the phone. */
data class FriendSummary(
    val friend: Friend, val sharing: Boolean, val spots: Int, val cities: Int, val monthSpots: Int, val since: Instant?,
    val cityRows: List<FriendProfile.CityRow>, val type: FriendProfile.TypeInfo?, val favourites: List<Place>, val visits: List<FriendVisit>,
    val bothBeen: List<FriendProfile.Both>, val taste: FriendProfile.Taste?, val publicProfile: Boolean,
    /** null until the server has said (or from an older one): then nothing is shown. */
    val friendCount: Int?,
    /** True when this came from the feed on the phone, which only holds their latest few. */
    val partial: Boolean,
) {
    companion object {
        fun of(p: FriendProfile): FriendSummary {
            // Told only the month, the server's order is all there is to go by.
            val theirs = p.friendVisits()
            return FriendSummary(p.who, p.sharing, p.stats?.spots ?: 0, p.stats?.cities ?: 0, p.stats?.thisMonthSpots ?: 0, p.stats?.since,
                (p.cities ?: emptyList()).sortedByDescending { it.spots }, p.type?.let { it.copy(name = loc(it.name)) }, (p.favourites ?: emptyList()).map { it.place },
                if (theirs.any { it.month != null }) theirs else theirs.sortedByDescending { it.visitDate },
                p.bothBeen ?: emptyList(), p.tasteRead, p.publicProfile ?: false, p.friendCount, false)
        }
        fun local(friend: Friend): FriendSummary {
            val common = if (AppConfig.demo && friend.id == "f-priya") demoCommon() else emptyList()
            val seen0 = Store.friendVisits.filter { it.friend.id == friend.id }
            // What she's been to with you is part of what she's been to.
            val vs = (seen0 + common.mapIndexedNotNull { i, b -> if (seen0.any { it.place.id == b.place.place.id }) null else { val day = Instant.now().minusSeconds(86_400L * (5 + i * 4)); FriendVisit(id = "fv-both-$i", friend = friend, place = b.place.place, visitDate = day, createdAt = day, rating = Rating.of(b.theirs ?: 4), note = "") } }).sortedByDescending { it.visitDate }
            fun spots(l: List<FriendVisit>) = l.map { Outlet.key(it.place) }.toSet().size
            val cities = vs.filter { it.place.cityKey != "Elsewhere" }.groupBy { it.place.cityKey }
                .map { FriendProfile.CityRow(it.key, it.value.first().place.country, spots(it.value)) }.sortedWith(compareByDescending<FriendProfile.CityRow> { it.spots }.thenBy { it.name })
            val now = LocalDate.now(); val seen = HashSet<String>()
            return FriendSummary(friend, true, spots(vs), cities.size,
                spots(vs.filter { val d = it.visitDate.atZone(java.time.ZoneId.systemDefault()); d.year == now.year && d.monthValue == now.monthValue }),
                vs.lastOrNull()?.visitDate, cities, if (AppConfig.demo && friend.id == "f-priya") demoType else null,
                FriendVisit.stillLoved(vs).filter { it.rating == Rating.Obsessed && seen.add(it.place.id) }.map { it.place }, vs, common,
                if (!AppConfig.demo) null else if (friend.id == "f-priya") demoMatch(common) else demoTaste[friend.id], AppConfig.demo && friend.id == "f-priya",
                if (AppConfig.demo) (if (friend.id == "f-priya") 6 else 14) else null, true)
        }
        /** Demo: Priya's type, with a cred to show under it. */
        private val demoType get() = FriendProfile.TypeInfo("cocktail", "The Cocktail Scout",
            Api.json.parseToJsonElement("""{"name":"Negroni","background":"#150206","foreground":"#FFF0E8","label":"#F0A096","hero":"${AppConfig.apiBase}/brand/cards/cocktail-hero@3x.jpg","heroLight":"${AppConfig.apiBase}/brand/cards/cocktail-herolight@3x.jpg"}"""),
            Api.json.parseToJsonElement("""[{"key":"bars","level":2,"title":"Cocktail critic","fact":"6 bars off the best-of lists, 4 from Asia's 50 Best Bars 2026.","quip":"You've started judging garnishes.","count":6}]"""))
        /** Demo: the places you and Priya have both been, with what she thought and how often she went. Yours come from your own visits. */
        private fun demoCommon(): List<FriendProfile.Both> = listOf(Triple("cicheti", 5, 2), Triple("atlas-bar", 5, 1), Triple("kiln", 5, 1), Triple("jigger", 4, 1), Triple("atlas-coffee", 5, 7), Triple("bao", 5, 1), Triple("common-man", 5, 1), Triple("maxwell", 5, 1)).mapNotNull { (id, verdict, times) ->
            val p = DemoSpots.place(id); val mine = Store.visits.filter { it.place.id == p.id }.sortedByDescending { it.visitDate }; val last = mine.firstOrNull() ?: return@mapNotNull null
            FriendProfile.Both(PlaceDTO.of(p), last.rating.raw, verdict, mine.size, times, last.visitDate)
        }
        /** The server's own sum (tasteTwin.ts), for the demo. */
        private fun demoMatch(both: List<FriendProfile.Both>) = FriendProfile.Taste(both.size, if (both.size < TasteMatch.threshold) null else Math.round(both.sumOf { 1 - kotlin.math.abs((it.mine ?: 0) - (it.theirs ?: 0)) / 4.0 } / both.size * 100).toInt(),
            both.filter { it.mine == 5 && it.theirs == 5 }.take(3).map { TasteTwin.Spot(it.place.name, it.place.city) }, emptyList())
        /** Demo: Arjun is one place short of a match. */
        private val demoTaste = mapOf(
            "f-arjun" to FriendProfile.Taste(2, null, listOf(TasteTwin.Spot("Dishoom Shoreditch", "London")), emptyList()),
        )
    }
}

object FriendProfiles {
    var loaded by mutableStateOf(mapOf<String, FriendSummary>()); private set
    private val fetchedAt = HashMap<String, Long>()
    private val bothCounts = HashMap<String, Int>()
    fun bothCount(f: Friend): Int? = bothCounts[f.id]
    fun summary(f: Friend): FriendSummary = loaded[f.id] ?: FriendSummary.local(f)

    /** Sign-out: these were the last person's friends. */
    fun reset() { loaded = emptyMap(); fetchedAt.clear(); pages = emptyMap(); gone = emptySet() }

    /** Anyone's page: who they are to you and their numbers, beside the summary above. */
    var pages by mutableStateOf(mapOf<String, PersonPage>()); private set
    /** The server says there's nobody there: deleted, or one of you blocked the other. */
    var gone by mutableStateOf(setOf<String>()); private set
    fun forget(id: String) { loaded = loaded - id; fetchedAt.remove(id) }
    private val zone get() = mapOf("tz" to TimeZone.getDefault().id)

    /** The same for anyone, friend or not (GET /people/:id). Says whether it worked. */
    suspend fun loadPage(f: Friend): Boolean {
        if (Api.token == null) return false
        return try {
            val who = Store.owner
            val (status, text) = Api.sendReading("GET", "/people/${f.id}", query = zone)
            if (Store.owner != who || Api.token == null) return false
            if (status == 404) { gone = gone + f.id; return true }
            if (status !in 200..299) return false
            val page = Api.json.decodeFromString<PersonPage>(text)
            val profile = runCatching { Api.json.decodeFromString<FriendProfile>(text) }.getOrNull()
            Follows.learn(f.id, page.relation)
            gone = gone - f.id
            pages = pages + (f.id to page)
            if (profile != null && page.open) { loaded = loaded + (f.id to FriendSummary.of(profile)); profile.bothBeenCount?.let { bothCounts[f.id] = it } } else loaded = loaded - f.id
            fetchedAt[f.id] = System.currentTimeMillis()
            true
        } catch (e: CancellationException) { throw e } catch (e: Exception) { false }
    }

    /** Something about your friends changed on the server: whatever is on screen is asked for again, the rest when it's opened. */
    var news by mutableIntStateOf(0); private set
    fun changed() { fetchedAt.clear(); news += 1 }

    suspend fun load(f: Friend, force: Boolean = false) {
        if (Api.token == null || AppConfig.demo) return
        val t = fetchedAt[f.id]
        if (!force && t != null && System.currentTimeMillis() - t < 300_000) return
        try {
            val who = Store.owner
            val p = Api.call<FriendProfile>("GET", "/friends/${f.id}/profile", query = zone)
            if (Store.owner != who || Api.token == null) return
            loaded = loaded + (f.id to FriendSummary.of(p))
            p.bothBeenCount?.let { bothCounts[f.id] = it }
            fetchedAt[f.id] = System.currentTimeMillis()
        } catch (e: CancellationException) { throw e } catch (_: Exception) {
            // Offline, not friends any more, or a server without profiles yet: the screen shows what the feed has.
        }
    }

    /** Everyone at once, for the league's all-time numbers. */
    suspend fun loadAll(friends: List<Friend>, force: Boolean = false) = coroutineScope { friends.map { f -> async { load(f, force) } }.awaitAll(); Unit }
}

/** The named verdict on a taste match (TasteMatch.swift). */
object TasteMatch {
    /** Shared places it takes before there's a number (the server's threshold too). */
    const val threshold = 3
    data class Verdict(val name: String, val line: String)
    fun verdict(a: Int): Verdict = when {
        a >= 90 -> Verdict(L("Very similar taste"), L("You like almost all the same places."))
        a >= 75 -> Verdict(L("Similar taste"), L("You like most of the same places."))
        a >= 60 -> Verdict(L("Fairly similar taste"), L("You agree more often than not."))
        a >= 40 -> Verdict(L("Mixed taste"), L("You agree about half the time."))
        else -> Verdict(L("Different taste"), L("You usually like different places."))
    }
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val key = "tasteMatch.counted"
    fun hasCounted(id: String) = id in (prefs.getString(key, null)?.split("\n") ?: emptyList())
    fun markCounted(id: String) {
        val all = prefs.getString(key, null)?.split("\n")?.filter { it.isNotEmpty() } ?: emptyList()
        if (id !in all) prefs.edit().putString(key, (all + id).takeLast(500).joinToString("\n")).apply()
    }
}
