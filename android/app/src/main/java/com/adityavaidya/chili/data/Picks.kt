package com.adityavaidya.chili.data

import android.content.Context
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/** The iPhone's TastePrefs: what you've told Recommend me, kept on the phone. */
object TastePrefs {
    enum class Budget(val key: String, val title: String) { Everyday("everyday", "Everyday"), Mix("mix", "Bit of both"), Treat("treat", "Treat me") }
    enum class Style(val key: String, val title: String) { Gems("gems", "Hidden gems"), Mix("mix", "Both"), Classics("classics", "The classics") }
    enum class NotForMe(val title: String) { TooCasual("Too casual"), Mall("Mall food"), Cuisine("Not my cuisine"), Pricey("Too pricey"), Far("Too far") }

    @Serializable data class Counts(val tooCasual: Int = 0, val mall: Int = 0, val pricey: Int = 0, val far: Int = 0, val cuisines: List<String> = emptyList())

    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.taste", Context.MODE_PRIVATE)
    private val json = Json { ignoreUnknownKeys = true }
    private val strings = ListSerializer(String.serializer())

    var budget: Budget
        get() = Budget.entries.firstOrNull { it.key == prefs.getString("budget", "mix") } ?: Budget.Mix
        set(v) { prefs.edit().putString("budget", v.key).apply() }
    var style: Style
        get() = Style.entries.firstOrNull { it.key == prefs.getString("style", "mix") } ?: Style.Mix
        set(v) { prefs.edit().putString("style", v.key).apply() }
    var newcomer: Boolean
        get() = prefs.getBoolean("newcomer", false)
        set(v) { prefs.edit().putBoolean("newcomer", v).apply() }
    var looks: Boolean
        get() = prefs.getBoolean("looks", true)
        set(v) { prefs.edit().putBoolean("looks", v).apply() }
    var reach: Int
        get() = prefs.getInt("reach", 2)
        set(v) { prefs.edit().putInt("reach", v).apply() }

    private fun list(k: String): List<String> = prefs.getString(k, null)?.let { runCatching { json.decodeFromString(strings, it) }.getOrNull() } ?: emptyList()
    private fun putList(k: String, v: List<String>) { prefs.edit().putString(k, json.encodeToString(strings, v.takeLast(200))).apply() }

    val rejected: Set<String> get() = list("rejected").toSet()
    val rejectedNames: List<String> get() = list("rejectedNames")
    var counts: Counts
        get() = prefs.getString("counts", null)?.let { runCatching { json.decodeFromString(Counts.serializer(), it) }.getOrNull() } ?: Counts()
        private set(v) { prefs.edit().putString("counts", json.encodeToString(Counts.serializer(), v)).apply() }

    fun notForMe(p: PlaceDto, why: NotForMe) {
        putList("rejected", (list("rejected") - p.key) + p.key)
        if (p.name !in rejectedNames) putList("rejectedNames", rejectedNames + p.name)
        val c = counts
        counts = when (why) {
            NotForMe.TooCasual -> c.copy(tooCasual = c.tooCasual + 1)
            NotForMe.Mall -> c.copy(mall = c.mall + 1)
            NotForMe.Pricey -> c.copy(pricey = c.pricey + 1)
            NotForMe.Far -> c.copy(far = c.far + 1)
            NotForMe.Cuisine -> p.realCuisine?.let { cz -> if (cz in c.cuisines) c else c.copy(cuisines = (c.cuisines + cz).takeLast(12)) } ?: c
        }
    }
}

/** A pick and why, with what the server knows about it (Google's rating, the press, what to order). */
@Serializable
data class Pick(
    val place: PlaceDto,
    val reason: String,
    val rating: Double? = null,
    val ratingCount: Int? = null,
    val priceTier: Int? = null,
    val signature: String? = null,
    val buzzLine: String? = null,
    val buzzSource: String? = null,
    val buzzUrl: String? = null,
    val mapsUri: String? = null,
    val priceLevel: String? = null,
)

/** The last few picks, so closing the card never loses a spot. Newest first, ten at most. */
object RecentPicks {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.taste", Context.MODE_PRIVATE)
    private val ser = ListSerializer(Pick.serializer())
    private val json = Json { ignoreUnknownKeys = true }
    fun load(): List<Pick> = prefs.getString("recent", null)?.let { runCatching { json.decodeFromString(ser, it) }.getOrNull() } ?: emptyList()
    fun remember(p: Pick): List<Pick> {
        val l = (listOf(p) + load().filterNot { it.place.key == p.place.key }).take(10)
        prefs.edit().putString("recent", json.encodeToString(ser, l)).apply()
        return l
    }
}

/** "Surprise me" and "Recommend me", the iPhone's way: your favourites, then your hit list, then the best fit nearby. */
object Picks {
    /** How far you'll go, as the crow flies: the slider's stops. The last one is anywhere in the city. */
    val stops = listOf(500.0, 1000.0, 2000.0, 3000.0, 5000.0, 8000.0, 12000.0, 20000.0, 40000.0)
    fun label(m: Double) = if (m >= 1000) "${(m / 1000).toInt()} km" else "${m.toInt()} m"

    private val junk = listOf("mart", "minimart", "supermarket", "grocer", "provision", "convenience", "7-eleven", "fairprice", "giant",
        "cold storage", "sheng siong", "petrol", "food court", "foodcourt", "kopitiam", "koufu", "food republic", "canteen", "hawker centre",
        "market", "vending", "kiosk", "pharmacy", "catering", "wholesale", "carrefour", "tesco", "sainsbury", "family mart", "lawson", "circle k", "insta chef")
    private val chains = listOf("mcdonald", "kfc", "subway", "burger king", "starbucks", "pizza hut", "domino", "jollibee", "popeyes",
        "texas chicken", "dunkin", "tim hortons", "costa coffee", "coffee bean", "long john", "a&w", "mos burger", "4fingers", "wendy",
        "taco bell", "papa john", "nando", "five guys", "shake shack", "gong cha", "koi th", "llao llao", "old chang kee", "toast box",
        "ya kun", "killiney", "pret a manger", "greggs", "caffe nero", "itsu", "wagamama", "baskin", "krispy kreme")

    fun metres(aLat: Double, aLng: Double, bLat: Double, bLng: Double): Double {
        val r = 6_371_000.0
        val dLat = Math.toRadians(bLat - aLat); val dLng = Math.toRadians(bLng - aLng)
        val h = sin(dLat / 2) * sin(dLat / 2) + cos(Math.toRadians(aLat)) * cos(Math.toRadians(bLat)) * sin(dLng / 2) * sin(dLng / 2)
        return 2 * r * atan2(sqrt(h), sqrt(1 - h))
    }
    private fun PlaceDto.within(lat: Double, lng: Double, m: Double) = this.lat != null && this.lng != null && metres(lat, lng, this.lat, this.lng) < m

    @Serializable private data class Cand(val key: String, val name: String, val lat: Double, val lng: Double, val kind: String, val cuisine: String, val area: String, val website: Boolean = false)
    @Serializable private data class Prefs(val budget: String, val newcomer: Boolean, val style: String, val looks: String)
    @Serializable private data class NotForMeBody(val tooCasual: Int, val mall: Int, val pricey: Int, val cuisines: List<String>)
    @Serializable private data class Here(val lat: Double, val lng: Double, val radius: Double)
    @Serializable private data class Body(
        val city: String, val candidates: List<Cand>, val loved: List<Cand>, val disliked: List<Cand>, val prefs: Prefs,
        val notForMe: NotForMeBody, val rejected: List<String>, val rejectedNames: List<String>, val want: String,
        val occasion: String = "", val openNow: Boolean, val hour: Int, val here: Here, val includeFound: Boolean = true,
    )
    @Serializable private data class Tags(val priceTier: Int = 0)
    @Serializable private data class Buzz(val line: String = "", val source: String = "", val url: String = "")
    @Serializable private data class Google(val priceLevel: String? = null, val mapsUri: String? = null)
    @Serializable private data class FoundPlace(val name: String, val lat: Double, val lng: Double, val kind: String = "restaurant")
    @Serializable private data class Ranked(
        val key: String, val reason: String = "", val rating: Double? = null, val ratingCount: Int? = null, val tags: Tags? = null,
        val signature: String? = null, val buzz: Buzz? = null, val google: Google? = null, val place: FoundPlace? = null,
    )
    @Serializable private data class Out(val picks: List<Ranked> = emptyList())

    private fun PlaceDto.cand() = Cand(key, name, lat ?: 0.0, lng ?: 0.0, experience, realCuisine.orEmpty(), area.orEmpty())

    private fun queries(filter: Experience?): List<String> {
        val h = java.time.LocalTime.now().hour
        val kinds = filter?.let { listOf(it) } ?: when (h) {
            in 5..10 -> listOf(Experience.Coffee, Experience.Restaurant)
            in 11..14 -> listOf(Experience.Restaurant, Experience.Coffee)
            in 15..17 -> listOf(Experience.Coffee, Experience.Restaurant)
            in 18..21 -> listOf(Experience.Restaurant, Experience.Bar)
            else -> listOf(Experience.Bar, Experience.Restaurant)
        }
        return kinds.flatMap {
            when (it) {
                Experience.Coffee -> listOf("specialty coffee", "cafe", "brunch")
                Experience.Bar -> listOf("cocktail bar", "wine bar", "bar")
                Experience.Restaurant -> listOf("restaurant", "bistro", "fine dining")
            }
        }
    }

    /**
     * Picks one. Null when nothing fits that range. `skip` is the spots already shown this time.
     */
    suspend fun pick(lat: Double, lng: Double, filter: Experience?, radius: Double, familiar: Boolean, skip: Set<String>): Pick? {
        val store = ChiliApp.store
        val visits = store.visits.value
        val rejected = TastePrefs.rejected + skip
        fun suits(p: PlaceDto) = filter == null || p.kind == filter
        if (familiar) {
            val mine = visits.filter { it.rating.value >= Verdict.GoBack.value && suits(it.place) && it.place.key !in skip && it.place.within(lat, lng, radius) }
            val latest = mine.groupBy { it.place.key }.mapValues { e -> e.value.maxBy { it.visitDate } }.values.sortedBy { it.visitDate }.take(4)
            val v = latest.randomOrNull() ?: return null
            val weeks = maxOf(1L, java.time.temporal.ChronoUnit.WEEKS.between(v.date, java.time.LocalDate.now()))
            return Pick(v.place, if (weeks > 3) "You loved it, and it's been $weeks weeks" else "One of your favourites, close by")
        }
        val been = visits.map { it.place.key }.toSet()
        val saved = store.wantToGo.value.filter { it.key !in been && suits(it) && it.key !in rejected && it.within(lat, lng, minOf(radius, 2500.0)) }
        saved.randomOrNull()?.let { return Pick(it, "It's on your hit list, and it's close") }
        // Sample data has no live location: pick from the sample hit list, like a demo iPhone does from the city centre.
        if (store.demo) return store.wantToGo.value.filter { it.key !in been && suits(it) && it.key !in skip }.firstOrNull()
            ?.let { Pick(it, "It's on your hit list, and it's close", rating = 4.6, ratingCount = 1240, priceTier = 3, signature = "tasting menu") }

        // Candidates nearby from OpenStreetMap, then the server ranks them for you (and adds what Google knows nearby).
        val found = coroutineScope {
            queries(filter).take(6).map { q -> async { runCatching { PlaceSearch.search(q, lat, lng) }.getOrDefault(emptyList()) } }.awaitAll().flatten()
        }
        val names = TastePrefs.rejectedNames.map { it.lowercase() }.toSet()
        val cands = found.distinctBy { it.key }.filter { p ->
            val n = " " + p.name.lowercase() + " "
            p.key !in been && p.key !in rejected && suits(p) && p.within(lat, lng, minOf(radius, 8000.0) * 1.1) &&
                junk.none { n.contains(it) } && chains.none { n.contains(it) } && p.name.lowercase() !in names
        }.take(40)

        if (store.signedIn.value) {
            val byRating = visits.sortedWith(compareByDescending<VisitDto> { it.verdict }.thenByDescending { it.visitDate })
            val seen = HashSet<String>()
            val loved = byRating.filter { it.verdict >= 4 && seen.add(it.place.key) }.take(8).map { it.place.cand() }
            val disliked = byRating.reversed().filter { it.verdict <= 2 && seen.add(it.place.key) }.take(6).map { it.place.cand() }
            val c = TastePrefs.counts
            val sendCands = cands.ifEmpty { listOf(PlaceDto("here", "Here", lat = lat, lng = lng).copy(experience = filter?.key ?: "restaurant")) }.map { it.cand() }
            val body = Body(
                city = store.city().name, candidates = sendCands, loved = loved, disliked = disliked,
                prefs = Prefs(TastePrefs.budget.key, TastePrefs.newcomer, TastePrefs.style.key, if (TastePrefs.looks) "aesthetic" else "any"),
                notForMe = NotForMeBody(c.tooCasual, c.mall, c.pricey, c.cuisines), rejected = rejected.toList().takeLast(200),
                rejectedNames = TastePrefs.rejectedNames, want = filter?.key ?: "", openNow = true,
                hour = java.time.LocalTime.now().hour, here = Here(lat, lng, radius.coerceIn(100.0, 40_000.0)),
            )
            val out = runCatching { store.api.send<Body, Out>("POST", "/recs/rank", body) }.getOrNull()
            val byKey = cands.associateBy { it.key }
            val ranked = out?.picks.orEmpty().filter { it.key != "here" }
            val proven = ranked.filter { (it.rating ?: 0.0) >= 4.2 && (it.ratingCount ?: 0) >= 40 }
            val unknown = ranked.filter { it.rating == null }
            for (r in proven + unknown) {
                val p = byKey[r.key] ?: r.place?.let { f -> PlaceDto(r.key, f.name, f.kind, lat = f.lat, lng = f.lng, city = store.city().name) } ?: continue
                if (!p.within(lat, lng, radius)) continue
                return Pick(
                    p, r.reason.ifEmpty { "Close by, and new to you" }, r.rating, r.ratingCount, r.tags?.priceTier?.takeIf { it > 0 },
                    r.signature?.takeIf { it.isNotBlank() }, r.buzz?.line?.takeIf { it.isNotBlank() }, r.buzz?.source, r.buzz?.url,
                    r.google?.mapsUri, r.google?.priceLevel,
                )
            }
        }
        // Signed out or the server's busy: the best of what's nearby, from what you rate highly.
        val lovedKinds = visits.filter { it.verdict >= 4 }.groupingBy { it.place.kind }.eachCount()
        val lovedCuisines = visits.filter { it.verdict >= 4 }.mapNotNull { it.place.realCuisine?.lowercase() }.toSet()
        val scored = cands.filter { it.within(lat, lng, radius) }.map { p ->
            var s = 0.0; var why = "Highly specific, close by, and new to you"
            val d = metres(lat, lng, p.lat!!, p.lng!!)
            s += if (d < 150) -1.0 else if (d < radius * 0.8) 1.0 else 0.0
            lovedKinds[p.kind]?.let { s += minOf(2.0, it * 0.25); why = "You rate ${p.kind.plural.lowercase()} highly" }
            p.realCuisine?.lowercase()?.let { if (it in lovedCuisines) { s += 2.5; why = "Like the $it spots you keep going back to" } }
            Triple(p, s, why)
        }.sortedByDescending { it.second }.take(3)
        return scored.randomOrNull()?.let { Pick(it.first, it.third) }
    }
}
