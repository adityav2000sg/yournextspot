package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

/**
 * Apple's search for the picks (Surprise me, Recommend me, guides and the press list). Apple's places may only be shown
 * with Apple's map, so this answers only while a page that shows one has lent its map here.
 */
object AppleSearch {
    var control: AppleMapControl? = null
    val ready: Boolean get() = control != null
    suspend fun search(text: String, near: MapRegion, span: Double, food: Boolean = true): List<ApplePlace>? = control?.search(text, near, span, food)
    /** What's around a point, by kind (MKLocalPointsOfInterestRequest). */
    suspend fun nearby(lat: Double, lng: Double, radius: Double, cats: List<String>): List<ApplePlace>? = control?.nearby(lat, lng, radius, cats)
    suspend fun eta(lat: Double, lng: Double, toLat: Double, toLng: Double, walk: Boolean): Double? = control?.eta(lat, lng, toLat, toLng, walk)
}

// MARK: - Your taste (SmartPicks.swift's TastePrefs)

/** What you've told us about your taste, plus every "Not for me". Kept on the phone, sent with each Surprise. */
object TastePrefs {
    enum class Budget(val raw: String) { Everyday("everyday"), Mix("mix"), Treat("treat");
        val title: String get() = when (this) { Everyday -> L("Everyday"); Mix -> L("Bit of both"); Treat -> L("Treat me") } }
    enum class Style(val raw: String) { Gems("gems"), Mix("mix"), Classics("classics");
        val title: String get() = when (this) { Gems -> L("Hidden gems"); Mix -> L("Both"); Classics -> L("The classics") } }
    enum class NotForMe(val raw: String) { TooCasual("tooCasual"), Mall("mall"), Cuisine("cuisine"), Pricey("pricey"), Far("far");
        val title: String get() = when (this) { TooCasual -> L("Too casual"); Mall -> L("Mall food"); Cuisine -> L("Not my cuisine"); Pricey -> L("Too pricey"); Far -> L("Too far") } }
    @Serializable data class Counts(val tooCasual: Int = 0, val mall: Int = 0, val pricey: Int = 0, val far: Int = 0, val cuisines: List<String> = emptyList())

    private var version by mutableStateOf(0)
    private fun <T> read(f: () -> T): T { version; return f() }
    var budget: Budget get() = read { Budget.entries.firstOrNull { it.raw == prefs.getString("taste.budget", "mix") } ?: Budget.Mix }
        set(v) { prefs.edit().putString("taste.budget", v.raw).apply(); version++ }
    var style: Style get() = read { Style.entries.firstOrNull { it.raw == prefs.getString("taste.style", "mix") } ?: Style.Mix }
        set(v) { prefs.edit().putString("taste.style", v.raw).apply(); version++ }
    var newcomer: Boolean get() = read { prefs.getBoolean("taste.newcomer", false) }
        set(v) { prefs.edit().putBoolean("taste.newcomer", v).apply(); version++ }
    /** Good-looking, design-led places matter a lot. */
    var looks: Boolean get() = read { prefs.getBoolean("taste.looks", true) }
        set(v) { prefs.edit().putBoolean("taste.looks", v).apply(); version++ }
    private fun list(key: String): List<String> = runCatching { Api.json.decodeFromString(ListSerializer(String.serializer()), prefs.getString(key, null) ?: "[]") }.getOrDefault(emptyList())
    private fun put(key: String, l: List<String>) { prefs.edit().putString(key, Api.json.encodeToString(ListSerializer(String.serializer()), l.takeLast(200))).apply(); version++ }
    /** Names behind "Not for me", so every outlet of that place stays hidden. */
    var rejectedNames: List<String> get() = read { list("taste.rejectedNames") }; set(v) = put("taste.rejectedNames", v)
    var rejected: Set<String> get() = read { list("taste.rejected").toSet() }; set(v) = put("taste.rejected", v.toList())
    var counts: Counts get() = read { runCatching { Api.json.decodeFromString(Counts.serializer(), prefs.getString("taste.notForMe", null) ?: "{}") }.getOrDefault(Counts()) }
        set(v) { prefs.edit().putString("taste.notForMe", Api.json.encodeToString(Counts.serializer(), v)).apply(); version++ }

    /** One tap on "Not for me": never show this place again, and lean the profile away from what was wrong. */
    fun notForMe(place: Place, why: NotForMe) {
        rejected = rejected + place.id
        if (place.name !in rejectedNames) rejectedNames = rejectedNames + place.name
        val c = counts
        counts = when (why) {
            NotForMe.TooCasual -> c.copy(tooCasual = c.tooCasual + 1); NotForMe.Mall -> c.copy(mall = c.mall + 1)
            NotForMe.Pricey -> c.copy(pricey = c.pricey + 1); NotForMe.Far -> c.copy(far = c.far + 1)
            NotForMe.Cuisine -> place.realCuisine?.takeIf { it !in c.cuisines }?.let { c.copy(cuisines = (c.cuisines + it).takeLast(12)) } ?: c
        }
    }
}

// MARK: - The tiers people sort their spots into (SheetImport.swift)

enum class ListTier(val raw: String) {
    Everyday("everyday"), Treat("treat"), Occasion("occasion"), Celebration("celebration"), Crown("crown");
    val label: String get() = when (this) { Everyday -> L("Everyday Delight"); Treat -> L("Thoughtful Treat"); Occasion -> L("Memorable Occasion"); Celebration -> L("Landmark Celebration"); Crown -> L("Crown Jewel") }
    val short: String get() = when (this) { Everyday -> L("Everyday"); Treat -> L("Treat"); Occasion -> L("Occasion"); Celebration -> L("Celebrate"); Crown -> L("Crown Jewel") }
    /** The tiers a "What's it for?" chip covers: Celebration includes your crown jewels. */
    fun covers(other: ListTier) = this == other || (this == Celebration && other == Crown)
    companion object {
        fun of(text: String): ListTier? {
            val t = text.lowercase()
            return when {
                "everyday" in t || "delight" in t -> Everyday
                "treat" in t || "thoughtful" in t -> Treat
                "memorable" in t || "occasion" in t || "ocassion" in t || "occassion" in t -> Occasion
                "landmark" in t || "celebration" in t -> Celebration
                "crown" in t || "jewel" in t -> Crown
                else -> null
            }
        }
    }
}

/** The tier you gave each place in your own sheet, kept on the phone by place ID. */
object ListTiers {
    private const val key = "list.tiers"
    private val ser = MapSerializer(String.serializer(), String.serializer())
    var tiers: Map<String, ListTier> = runCatching { Api.json.decodeFromString(ser, prefs.getString(key, null) ?: "{}") }.getOrDefault(emptyMap())
        .mapNotNull { (k, v) -> ListTier.entries.firstOrNull { it.raw == v }?.let { k to it } }.toMap(); private set
    fun tier(placeID: String): ListTier? = tiers[placeID]
    val isEmpty: Boolean get() = tiers.isEmpty()
    fun set(tier: ListTier?, placeID: String) {
        tiers = if (tier == null) tiers - placeID else tiers + (placeID to tier)
        prefs.edit().putString(key, Api.json.encodeToString(ser, tiers.mapValues { it.value.raw })).apply()
    }
}

// MARK: - What suits right now (HomeParts.swift's RightNow)

/** Which kinds of place fit the hour, whether a place is open, and a line that matches the pick. */
object RightNow {
    enum class Slot { Morning, Lunch, Afternoon, Evening, Late }
    /** The time zone of the city Home is showing. */
    @Volatile var zone: ZoneId = ZoneId.systemDefault()
    val hour: Int get() = ZonedDateTime.now(zone).hour

    /** The meal or drink it's time for in the city Home shows, or null between them. */
    fun window(now: Instant = Instant.now()): String? {
        val z = now.atZone(zone); val m = z.hour * 60 + z.minute
        return when (m) { in 420 until 630 -> L("Breakfast"); in 690 until 870 -> L("Lunch"); in 1080 until 1290 -> L("Dinner"); in 1020 until 1410 -> L("Drinks"); else -> null }
    }
    fun slot(h: Int): Slot = when (h) { in 5 until 11 -> Slot.Morning; in 11 until 15 -> Slot.Lunch; in 15 until 18 -> Slot.Afternoon; in 18 until 23 -> Slot.Evening; else -> Slot.Late }
    /** Kinds of place that suit the hour, best first. Cafés only 6 am to 6 pm, bars only 5 pm to 3 am. */
    fun order(h: Int): List<Experience> = when (slot(h)) {
        Slot.Morning -> if (h >= 6) listOf(Experience.Coffee, Experience.Restaurant) else listOf(Experience.Restaurant)
        Slot.Lunch -> listOf(Experience.Restaurant, Experience.Coffee)
        Slot.Afternoon -> if (h >= 17) listOf(Experience.Coffee, Experience.Bar, Experience.Restaurant) else listOf(Experience.Coffee, Experience.Restaurant)
        Slot.Evening -> listOf(Experience.Restaurant, Experience.Bar)
        Slot.Late -> if (h < 3) listOf(Experience.Bar, Experience.Restaurant) else listOf(Experience.Restaurant)
    }
    fun today(p: Place, now: Instant = Instant.now()): OpenToday = WantNow.today(p, now)
    /** Lower is better. Null when it doesn't suit the hour or it's closed for the rest of today. */
    fun rank(p: Place, h: Int): Int? {
        val kind = order(h).indexOf(p.experience).takeIf { it >= 0 } ?: return null
        return when (today(p)) { OpenToday.Shut -> null; OpenToday.Open -> kind * 20; OpenToday.Unknown -> kind * 20 + 3; is OpenToday.OpensAt -> kind * 20 + 6 }
    }
    fun line(p: Place, h: Int, raining: Boolean = false, cold: Boolean = false): String {
        val t = today(p)
        if (t is OpenToday.OpensAt) {
            val at = OpeningHours.clock(t.minutes)
            return when (p.experience) {
                Experience.Coffee -> L("Opens at %@. Café run, sorted.", at); Experience.Bar -> L("Opens at %@. First round, sorted.", at)
                Experience.Restaurant -> if (t.minutes < 15 * 60) L("Opens at %@. Lunch, sorted.", at) else L("Opens at %@. Dinner, sorted.", at)
            }
        }
        if (raining) return L("Raining out. Stay dry somewhere good.")
        if (cold && p.experience != Experience.Bar) return L("Cold out. Something warm, then.")
        val e = p.experience
        return when (slot(h)) {
            Slot.Morning -> when (e) { Experience.Coffee -> L("Good morning. Café first."); Experience.Restaurant -> if (t == OpenToday.Open) L("Morning. Breakfast's on.") else L("Lunch plans, sorted early."); Experience.Bar -> L("Tonight, sorted early.") }
            Slot.Lunch -> if (e == Experience.Coffee) L("Café after lunch?") else L("Lunch plans?")
            Slot.Afternoon -> when (e) { Experience.Coffee -> L("Afternoon slump? Fix it."); Experience.Bar -> L("Early drinks? Go on."); Experience.Restaurant -> L("Dinner, sorted early.") }
            Slot.Evening -> when (e) { Experience.Bar -> L("One drink. Maybe two."); Experience.Restaurant -> L("Where's dinner tonight?"); Experience.Coffee -> L("Tomorrow's café run, sorted.") }
            Slot.Late -> when (e) { Experience.Bar -> L("Still up? So are they."); Experience.Restaurant -> if (t == OpenToday.Open) L("Still open. Late bite?") else L("Tomorrow's lunch, sorted."); Experience.Coffee -> L("Tomorrow's café run, sorted.") }
        }
    }
}

// MARK: - Who vouches (Explore.swift's ExploreVouch)

data class ExploreVouch(val kind: Kind, val line: String, val friends: List<Friend> = emptyList(), val source: String? = null, val url: String? = null, val rating: Rating? = null) {
    enum class Kind { Mine, Friend, Guide, HitList, Press, People, Chili, Crowd, Taste }
    val strength: Double get() = when (kind) {
        Kind.Mine -> 5.0; Kind.Friend -> 4 + 0.3 * min(3, max(0, friends.size - 1)); Kind.Guide -> 3.5; Kind.HitList -> 2.5
        Kind.Chili -> 3.0; Kind.Press -> 2.0; Kind.Crowd -> 1.8; Kind.People -> 1.5; Kind.Taste -> 1.2
    }
    companion object {
        /** "Mei, obsessed": who, then their verdict. One form wherever a person vouches. */
        fun says(who: String, r: Rating) = "$who, ${r.word.lowercase()}"
    }
}

// MARK: - The server's ranking (SmartPicks.swift)

object SmartPicks {
    @Serializable data class Tags(val setting: String = "", val priceTier: Int = 0, val vibes: List<String> = emptyList(), val aesthetic: Int? = null, val bestFor: List<String>? = null)
    @Serializable data class Buzz(val line: String = "", val source: String = "", val title: String = "", val url: String = "", val publishedAt: String? = null)
    @Serializable data class Google(val priceLevel: String? = null, val openNow: Boolean? = null, val mapsUri: String? = null)
    @Serializable data class Found(val name: String, val lat: Double, val lng: Double, val kind: String)
    @Serializable data class Vouch(val kind: String, val line: String, val source: String? = null, val url: String? = null)
    @Serializable data class Ranked(
        val key: String, val reason: String = "", val rating: Double? = null, val ratingCount: Int? = null, val tags: Tags? = null,
        val signature: String? = null, val buzz: Buzz? = null, val google: Google? = null, val vouch: Vouch? = null, val place: Found? = null,
    )
    @Serializable private data class Here(val lat: Double, val lng: Double, val radius: Double)
    @Serializable private data class Cand(val key: String, val name: String, val lat: Double, val lng: Double, val kind: String, val cuisine: String, val area: String, val website: Boolean) {
        companion object { fun of(p: Place, website: Boolean = false) = Cand(p.id, p.name, p.lat, p.lng, p.experience.raw, p.realCuisine ?: "", p.area, website) }
    }
    @Serializable private data class Prefs(val budget: String, val newcomer: Boolean, val style: String, val looks: String)
    @Serializable private data class NotForMe(val tooCasual: Int, val mall: Int, val pricey: Int, val cuisines: List<String>)
    @Serializable private data class Body(
        val city: String, val candidates: List<Cand>, val loved: List<Cand>, val disliked: List<Cand>, val prefs: Prefs, val notForMe: NotForMe,
        val rejected: List<String>, val rejectedNames: List<String>, val want: String, val occasion: String, val openNow: Boolean,
        val here: Here? = null, val includeFound: Boolean? = null, val strict: Boolean? = null, val surprise: Boolean? = null,
    )
    @Serializable private data class Out(val picks: List<Ranked> = emptyList())

    /** Null when signed out, offline or switched off: the phone's own pick stands. */
    suspend fun rank(candidates: List<Pair<Place, Boolean>>, want: String = "", occasion: String = "", openNow: Boolean = false, alsoSkip: List<String> = emptyList(),
                     here: Pair<Double, Double>? = null, radius: Double? = null, includeFound: Boolean = false, strict: Boolean = false, surprise: Boolean = false,
                     alsoLoved: List<Place> = emptyList()): List<Ranked>? {
        if (Api.token == null || AppConfig.demo || candidates.isEmpty()) return null
        val seen = HashSet<String>(); val brands = HashSet<String>()
        val last = Store.visits.filter { brands.add(Outlet.key(it.place)) }
        val byRating = last.sortedWith { a, b -> if (a.rating != b.rating) b.rating.raw.compareTo(a.rating.raw) else if (Facts.newer(a, b)) -1 else 1 }
        val loved = byRating.filter { it.rating.raw >= Rating.GoBack.raw && seen.add(it.place.id) }.take(8).map { Cand.of(it.place) }
        val disliked = byRating.reversed().filter { it.rating.raw <= Rating.Meh.raw && seen.add(it.place.id) }.take(6).map { Cand.of(it.place) }
        val theirs = alsoLoved.filter { seen.add(it.id) }.take(8).map { Cand.of(it) }
        val c = TastePrefs.counts
        val body = Body(candidates.first().first.city, candidates.map { Cand.of(it.first, it.second) },
            if (theirs.isEmpty()) loved else loved.take(6) + theirs.take(6), disliked,
            Prefs(TastePrefs.budget.raw, TastePrefs.newcomer, TastePrefs.style.raw, if (TastePrefs.looks) "aesthetic" else "any"),
            NotForMe(c.tooCasual, c.mall, c.pricey, c.cuisines), TastePrefs.rejected.toList() + alsoSkip, TastePrefs.rejectedNames, want, occasion, openNow,
            here?.let { Here(Math.round(it.first * 1000) / 1000.0, Math.round(it.second * 1000) / 1000.0, min(40_000.0, max(100.0, radius ?: 1500.0))) },
            if (includeFound) true else null, if (strict || surprise) true else null, if (surprise) true else null)
        val out = runCatching { Api.call("POST", "/recs/rank", Out.serializer(), Api.json.encodeToJsonElement(Body.serializer(), body), timeoutSeconds = 20) }.getOrNull() ?: return null
        // Strict: an empty answer means nothing nearby has a vote, which is an answer, not a failure.
        if (out.picks.isEmpty() && !(strict || surprise)) return null
        return out.picks
    }
}

// MARK: - Guide picks (GuidePicks.swift)

/**
 * Places someone trustworthy vouches for (the 50 Best lists, MICHELIN, the best coffee lists, Chili's own picks). The
 * server sends names; the phone finds each on Apple Maps and keeps them for a day per city.
 */
object GuidePicks {
    @Serializable data class Item(val name: String, val kind: String? = null, val line: String? = null, val source: String? = null, val url: String? = null, val lists: List<String>? = null)
    @Serializable private data class Out(val city: String? = null, val covered: Boolean? = null, val places: List<Item> = emptyList())
    @Serializable data class Found(val place: Place, val line: String, val source: String? = null, val url: String? = null, val website: Boolean = false)
    @Serializable private data class Cache(val at: Long, val found: List<Found>, val tried: List<String>, val old: List<Found>? = null, val oldAt: Long? = null)
    private val ser = MapSerializer(String.serializer(), Cache.serializer())
    private var cache: MutableMap<String, Cache> = runCatching { Api.json.decodeFromString(ser, prefs.getString("guide.cache", null) ?: "{}").toMutableMap() }.getOrDefault(HashMap())
    private val loading = HashSet<String>()
    private const val ttl = 24 * 3600L
    private const val keep = 14 * 24 * 3600L
    private fun save() = prefs.edit().putString("guide.cache", Api.json.encodeToString(ser, cache)).apply()
    private fun key(city: City, kind: Experience) = "${city.id}|${kind.raw}"
    private fun now() = Instant.now().epochSecond

    fun places(city: City, kind: Experience): List<Found> {
        val c = cache[key(city, kind)] ?: return emptyList()
        val n = now()
        if (n - c.at >= ttl) return if (n - c.at < keep) c.found else emptyList()
        val old = c.old; val at = c.oldAt
        if (old == null || at == null || n - at >= keep) return c.found
        val ids = c.found.map { it.place.id }.toSet()
        return c.found + old.filter { it.place.id !in ids }
    }

    /** Fetch the guide list and find the names on Apple Maps, strongest first, a few at a time. */
    suspend fun load(city: City, kinds: List<Experience>) {
        if (city.id.isEmpty() || Api.token == null || AppConfig.demo || !AppleSearch.ready) return
        for (kind in kinds) {
            val k = key(city, kind)
            val had = cache[k]
            if (had != null && now() - had.at < ttl && (had.tried.size >= 60 || had.found.size >= 40)) continue
            if (!loading.add(k)) continue
            try {
                val kw = if (kind == Experience.Coffee) "coffee" else if (kind == Experience.Bar) "bar" else "restaurant"
                val out = runCatching { Api.call("GET", "/recs/guide", Out.serializer(), query = mapOf("city" to city.name, "kind" to kw, "limit" to "60")) }.getOrNull() ?: continue
                if (out.covered == false) { cache[k] = Cache(now(), emptyList(), emptyList()); save(); continue }
                var c = cache[k]?.takeIf { now() - it.at < ttl } ?: run {
                    val last = cache[k]
                    if (last == null || now() - last.at >= keep || last.found.isEmpty()) Cache(now(), emptyList(), emptyList())
                    else Cache(now(), emptyList(), emptyList(), last.found, last.at)
                }
                val span = max(city.span * 3, 0.3)
                val region = MapRegion(city.lat, city.lng, span, span)
                val todo = out.places.filter { it.name !in c.tried }
                for (chunk in todo.chunked(4)) {
                    val found = coroutineScope { chunk.map { it to async { resolve(it.name, region) } }.map { (it, d) -> it to d.await() } }
                    for ((it, m) in found) {
                        c = c.copy(tried = c.tried + it.name)
                        if (m == null) continue
                        val p = Place.of(m).copy(experience = kind)
                        if (p.cityKey != city.id || c.found.any { f -> f.place.id == p.id }) continue
                        c = c.copy(found = c.found + Found(p, it.line ?: it.source ?: L("On %@'s best lists", locCity(city.name)), it.source, it.url, m.url.isNotEmpty()))
                    }
                    cache[k] = c; save()
                }
                if (c.old != null) { cache[k] = c.copy(old = null, oldAt = null); save() }
            } finally { loading.remove(k) }
        }
    }

    private suspend fun resolve(name: String, region: MapRegion): ApplePlace? {
        repeat(3) { attempt ->
            val items = AppleSearch.search(name, region, region.dLat, food = false)
            if (items == null) { delay(3000L * (attempt + 1)); return@repeat }
            val named = items.take(8).filter { m -> ListedName.similarity(name, m.name) >= 0.6 || ListedName.similarity(m.name, name) >= 0.6 }
            // The one in this city, when Apple also knows the name somewhere else.
            return named.firstOrNull { abs(it.lat - region.lat) <= region.dLat / 2 && abs(it.lng - region.lng) <= region.dLng / 2 } ?: named.firstOrNull()
        }
        return null
    }
}

// MARK: - Talked about (TalkedAbout.swift)

/** What a city's food press has been writing about lately: the server reads the press, the phone finds each on Apple Maps. */
object TalkedAbout {
    @Serializable data class Top(val source: String, val title: String, val url: String, val publishedAt: String? = null)
    @Serializable data class Item(
        val name: String, val area: String? = null, val kind: String? = null, val why: String? = null, val signature: String? = null,
        val aesthetic: Int? = null, val articles: Int? = null, val sources: Int? = null, val line: String? = null, val top: Top? = null,
    )
    @Serializable private data class Out(val city: String = "", val covered: Boolean = false, val places: List<Item> = emptyList())
    data class Found(val place: Place, val item: Item, val website: Boolean)
    var found by mutableStateOf(mapOf<String, List<Found>>()); private set
    private val fetchedAt = HashMap<String, Long>()
    private val loading = HashSet<String>()

    /** Places for a city, found on Apple Maps. Kept for 6 hours. */
    suspend fun load(city: City, force: Boolean = false) {
        val key = city.id
        if (key.isEmpty() || Api.token == null || AppConfig.demo || !AppleSearch.ready || key in loading) return
        fetchedAt[key]?.let { if (Instant.now().epochSecond - it < if (force) 60 else 6 * 3600) return }
        loading.add(key)
        try {
            val out = runCatching { Api.call("GET", "/recs/buzz", Out.serializer(), query = mapOf("city" to city.name, "limit" to "20")) }.getOrNull() ?: return
            fetchedAt[key] = Instant.now().epochSecond
            if (!out.covered) { found = found + (key to emptyList()); return }
            val span = max(city.span * 3, 0.3)
            val region = MapRegion(city.lat, city.lng, span, span)
            val been = Store.visits.map { Outlet.key(it.place) }.toSet()
            val list = ArrayList<Found>()
            for (it in out.places) {
                val q = listOf(it.name, it.area ?: "").filter { s -> s.isNotEmpty() }.joinToString(" ")
                val m = AppleSearch.search(q, region, region.dLat, food = false)?.take(5)
                    ?.firstOrNull { a -> ListedName.similarity(it.name, a.name) >= 0.6 || ListedName.similarity(a.name, it.name) >= 0.6 } ?: continue
                val p = Place.of(m)
                if (!(p.cityKey == city.id || city.id.isEmpty()) || Outlet.key(p) in been || list.any { f -> Outlet.same(f.place, p) }) continue
                list += Found(p, it, m.url.isNotEmpty())
            }
            found = found + (key to list)
        } finally { loading.remove(key) }
    }
    fun places(city: City): List<Found> = found[city.id] ?: emptyList()
    /** "Eatbook, 3 days ago" */
    fun credit(t: Top?): String? {
        t ?: return null
        val d = runCatching { Instant.parse(t.publishedAt ?: return t.source).toEpochMilli() }.getOrNull() ?: return t.source
        return "${t.source}, ${android.text.format.DateUtils.getRelativeTimeSpanString(d, System.currentTimeMillis(), android.text.format.DateUtils.DAY_IN_MILLIS)}"
    }
}
