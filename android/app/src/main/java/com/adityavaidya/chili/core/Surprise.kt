package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import java.time.Duration
import java.time.Instant
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

/** A point on the map you're asking from. */
data class Origin(val lat: Double, val lng: Double) {
    fun distance(p: Place) = metres(lat, lng, p.lat, p.lng)
    fun distance(lat2: Double, lng2: Double) = metres(lat, lng, lat2, lng2)
}

/**
 * "Surprise me", done properly. Apple Maps gives no ratings, so we score what we can know for free:
 * - it's a real restaurant, café or bar (not a mini mart, grocer, petrol station or food court),
 * - it isn't a global chain,
 * - it looks like a real venue (its own website, a phone number) and we can find a real photo of it,
 * - it fits what you rate highly (kind of spot, cuisine), or a friend or your hit list vouches for it,
 * - it's a short walk, not next door and not across town.
 * Then we pick from the top few so it still feels like a surprise.
 */
object Surprise {
    data class Pick(
        val place: Place, val reason: String, val rating: Double? = null, val ratingCount: Int? = null, val tags: SmartPicks.Tags? = null,
        val signature: String? = null, val buzz: SmartPicks.Buzz? = null, val mapsUri: String? = null, val priceLevel: String? = null,
        val vouch: SmartPicks.Vouch? = null,
        /** Somewhere a friend has been or you'd saved, rather than a find (Surprise me's mix counts these). */
        val familiar: Boolean = false,
        /** Asked about, and none of your friends has logged it. */
        val unseen: Boolean = false,
    )
    enum class Transport { Walking, Automobile }
    data class Limit(val minutes: Double, val transport: Transport)

    private val junk = listOf("mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "provision", "provisions", "convenience", "7-eleven", "7 eleven",
        "cheers", "fairprice", "giant", "cold storage", "sheng siong", "petrol", "shell", "esso", "caltex", "spc",
        "food court", "foodcourt", "kopitiam", "koufu", "food republic", "canteen", "hawker centre", "market",
        "vending", "kiosk", "pharmacy", "hotel lobby", "catering", "wholesale", "carrefour", "spinneys", "lulu",
        "waitrose", "tesco", "sainsbury", "sainsburys", "co-op", "spar", "family mart", "familymart", "lawson", "circle k",
        "insta chef", "instachef", "vending machine")
    private val chains = listOf("mcdonald", "kfc", "subway", "burger king", "starbucks", "pizza hut", "domino", "jollibee", "popeyes",
        "texas chicken", "dunkin", "tim hortons", "costa coffee", "the coffee bean", "long john", "a&w",
        "mos burger", "4fingers", "carl's jr", "wendy", "taco bell", "papa john", "nando", "five guys",
        "shake shack", "gong cha", "koi th", "llao llao", "old chang kee", "toast box", "ya kun", "killiney",
        "pret a manger", "greggs", "caffe nero", "itsu", "wagamama", "hardee", "baskin", "krispy kreme",
        "luckin", "cotti coffee", "flash coffee", "heytea", "hey tea", "chagee", "mixue", "the alley", "liho",
        "koi the", "playmade", "boost juice", "paris baguette", "coffee academics", "tim ho wan", "din tai fung",
        "crystal jade", "saizeriya", "sushiro", "genki sushi", "pastamania", "swensen", "fish & co", "astons")
    /** Apple's kinds that make a pick (MapKit JS spells them as here). */
    private val allowed = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Nightlife")

    fun isChain(name: String): Boolean { val n = name.lowercase(); return chains.any { it in n } }
    /** "#B1-46", "#03-12": a unit in a basement or on an upper floor, which in Singapore means a mall. */
    fun isMallUnit(item: ApplePlace): Boolean = Regex("#\\s?(B\\d|0[2-9]|[1-9]\\d)-").containsMatchIn(item.address.uppercase())
    /** Whole words: "Smart", "Martha's" and "Lulus" aren't marts. */
    fun isJunk(name: String): Boolean = KindHints.has(name, junk)

    private fun skipped(p: Place) = p.id in TastePrefs.rejected || p.name in TastePrefs.rejectedNames

    /**
     * Nothing vouched-for in range: the closest place someone does vouch for, past the edge. Your hit list first
     * (you already chose those), then a guide's or a friend's, then the food press. Rules only: who vouched, then distance.
     */
    data class Nearest(val pick: Pick, val metres: Double, val minutes: Int)
    suspend fun nearestVouched(here: Origin, filter: Experience?, beyond: Double, skipping: Set<String>): Nearest? {
        val hour = RightNow.hour
        val suits = { p: Place -> if (filter == null) p.experience in RightNow.order(hour) else p.experience == filter }
        val reach = 40_000.0   // the city, not the next one over
        fun ok(p: Place): Boolean {
            val d = here.distance(p)
            return d > beyond && d <= reach && suits(p) && p.id !in skipping && RightNow.today(p) != OpenToday.Shut && !skipped(p)
        }
        fun nearest(c: List<Triple<Place, SmartPicks.Vouch, String>>) = c.filter { ok(it.first) }.minByOrNull { here.distance(it.first) }
        val hitList = Store.wantToGo.map { Triple(it, SmartPicks.Vouch("favourite", L("On your hit list")), L("You saved it")) }
        val others = ArrayList<Triple<Place, SmartPicks.Vouch, String>>()
        val kinds = filter?.let { listOf(it) } ?: RightNow.order(hour).take(2)
        for (k in kinds) for (f in GuidePicks.places(Store.city, k)) if (!Store.visited(f.place))
            others += Triple(f.place, SmartPicks.Vouch("guide", f.line, f.source, f.url), f.line)
        for (v in FriendVisit.stillLoved(Store.friendVisits)) if (!Store.visited(v.place))
            others += Triple(v.place, SmartPicks.Vouch("friend", ExploreVouch.says(v.friend.name, v.rating)), L("%@ would go back", v.friend.name))
        for (f in TalkedAbout.places(Store.city)) if (!Store.visited(f.place)) {
            val why = f.item.why ?: L("People in %@ are talking about it", locCity(Store.city.name))
            others += Triple(f.place, SmartPicks.Vouch("press", why), why)
        }
        val best = nearest(hitList) ?: nearest(others) ?: return null
        val (place, vouch, reason) = best
        val m = here.distance(place)
        // Further than a walk: say it by car, the way most people would get there.
        val mins = minutes(here, place, if (m > 1500) Transport.Automobile else Transport.Walking) ?: (m / 350)
        return Nearest(Pick(place, reason, vouch = vouch), m, max(1, mins.roundToInt()))
    }

    /**
     * Real travel time from Apple Maps. Apple answers in a second, or not at all when it's busy or rate-limited. Wait
     * 3 s at most, then estimate from the straight-line distance (a little longer than the crow flies).
     */
    suspend fun minutes(here: Origin, p: Place, by: Transport): Double? {
        withTimeoutOrNull(3000) { AppleSearch.eta(here.lat, here.lng, p.lat, p.lng, by == Transport.Walking) }?.let { return it }
        val m = here.distance(p) * 1.3
        return m / (if (by == Transport.Walking) 80 else 350)
    }

    private data class Scored(val item: ApplePlace?, val place: Place, val score: Double, val reason: String)

    suspend fun pick(here: Origin, filter: Experience?, radius: Double = 1500.0, favourite: Boolean = false, within: Limit? = null,
                     skipHitList: Boolean = false, alsoSkip: Set<String> = emptySet(), tier: ListTier? = null): Pick? {
        // When you don't say what you're after, only kinds of place that suit the hour: cafés by day, bars from 5 pm.
        val hour = RightNow.hour
        val suits = { p: Place -> if (filter == null) p.experience in RightNow.order(hour) else p.experience == filter }
        // An old favourite: one of your own would-go-backs within reach, the ones you haven't been to lately first.
        if (favourite) {
            val mine = Store.visits.filter { Store.verdictOrNever(it.place).raw >= Rating.GoBack.raw && suits(it.place) && it.place.id !in alsoSkip
                && RightNow.today(it.place) != OpenToday.Shut && here.distance(it.place) < radius }
            val latest = HashMap<String, Visit>()
            for (v in mine) if ((latest[v.place.id]?.visitDate ?: Instant.MIN) < v.visitDate) latest[v.place.id] = v
            val pool = ArrayList<Visit>()
            for (v in latest.values.sortedBy { it.visitDate }.take(8)) {
                if (within != null) { val m = minutes(here, v.place, within.transport); if (m == null || m > within.minutes) continue }
                pool += v
                if (pool.size == 4) break
            }
            val v = pool.randomOrNull() ?: return null
            val weeks = max(1, (Duration.between(v.visitDate, Instant.now()).seconds / 604_800).toInt())
            return Pick(v.place, if (weeks > 3) L("You loved it, and it's been %lld weeks", weeks) else L("One of your favourites, close by"))
        }
        // Your own list leads: you already vetted these. Your own picks skip the chain filter.
        val rejected = TastePrefs.rejected + alsoSkip
        val tiers = ListTiers
        val saved = Store.wantToGo.filter { p ->
            !Store.visited(p) && suits(p) && p.id !in rejected && RightNow.today(p) != OpenToday.Shut && here.distance(p) < radius
                && (tier == null || tiers.tier(p.id)?.let { tier.covers(it) } == true)
        }
        if (!skipHitList && saved.isNotEmpty()) {
            // The tiered ones (from your own sheet) first, nearer ones a little more often.
            val tiered = saved.filter { tiers.tier(it.id) != null }
            val pool = (tiered.ifEmpty { saved }).sortedBy { here.distance(it) }
            val p = pool.take(max(6, pool.size / 2)).random()
            val close = here.distance(p) < 1500
            val t = tiers.tier(p.id)
            val reason = t?.let { L("From your list, %@", it.label) } ?: if (close) L("It's on your hit list, and it's close") else L("It's on your hit list")
            return Pick(p, reason, vouch = t?.let { SmartPicks.Vouch("favourite", L("You did: on your own list as a %@", it.label)) } ?: SmartPicks.Vouch("favourite", reason))
        }
        // Asked for a tier and none of your own fit: say so rather than guess at someone else's idea of a treat.
        if (tier != null) return null

        // Candidates: a wider net than "next door", one request per kind so restaurants don't crowd out bars.
        val items: List<ApplePlace> = coroutineScope {
            val near = listOf(listOf("Restaurant"), listOf("Cafe", "Bakery"), listOf("Nightlife", "Brewery", "Winery")).map { cats ->
                async { AppleSearch.nearby(here.lat, here.lng, min(radius, 8000.0), cats) ?: emptyList() }
            }
            // Searches as well as "whatever's nearby": the kinds of place you rate well, and the well-reviewed spots.
            val reach = min(radius, 25000.0)
            val span = reach * 2 / 111_000
            val searched = queries(filter).map { q ->
                async { (AppleSearch.search(q, MapRegion(here.lat, here.lng, span, span), span) ?: emptyList()).filter { here.distance(it.lat, it.lng) < reach * 1.1 } }
            }
            (near + searched).awaitAll().flatten()
        }

        val taste = Taste.of()
        val friendIDs = FriendVisit.stillLoved(Store.friendVisits).map { it.place.id }.toSet()
        val scored = ArrayList<Scored>()
        val seen = HashSet<String>()
        for (item in items) {
            val name = item.name
            if (item.category !in allowed || name.isEmpty() || isJunk(name)) continue
            val place = Place.of(item)
            if (!seen.add(place.id) || Store.visited(place) || !suits(place)) continue
            val chain = isChain(name)
            val d = here.distance(item.lat, item.lng)
            var score = 0.0; var reason = L("Highly specific, close by, and new to you")
            if (item.url.isNotEmpty()) score += 2            // a real venue usually has its own site
            if (item.phone.isNotEmpty()) score += 0.5
            if (chain) score -= 6
            // A unit in a mall rarely makes a sit-down pick. Out entirely once you've said "Mall food" to one.
            if (isMallUnit(item)) { if (TastePrefs.counts.mall > 0) continue; score -= 2 }
            // Like the places you love: same cuisine as one you'd go back to, or the same kind of spot.
            val cz = place.realCuisine?.lowercase()
            if (cz != null && cz in taste.lovedCuisines) { score += 2.5; reason = L("Like the %@ spots you keep going back to", loc(place.realCuisine ?: cz).lowercase()) }
            if (place.area.isNotEmpty() && place.area.lowercase() in taste.lovedAreas) score += 0.75
            score += if (d < 150) -1.0 else if (d < radius * 0.8) 1.0 else 0.0   // not the place downstairs, not at the very edge
            taste.experience[place.experience]?.takeIf { it > 0 }?.let { w ->
                score += w
                reason = when (place.experience) { Experience.Restaurant -> L("You rate restaurants highly"); Experience.Coffee -> L("You rate cafés highly"); Experience.Bar -> L("You rate bars highly") }
            }
            taste.cuisine[place.cuisine.lowercase()]?.takeIf { it > 0 }?.let { w -> score += w * 1.5; reason = L("You keep rating %@ well", loc(place.cuisine).lowercase()) }
            if (place.id in friendIDs) { score += 3; reason = L("A friend would go back") }
            score += Dietary.fit(place)   // what you eat, weighed as the server does
            scored += Scored(item, place, score, reason)
        }
        scored.removeAll { it.place.id in rejected }
        scored.sortByDescending { it.score }

        // What the city's food press is talking about, when it's within reach: up to 10 more for the server to weigh.
        val talked = ArrayList<Scored>()
        val site = HashMap<String, Boolean>()
        for (f in TalkedAbout.places(Store.city)) {
            if (talked.size >= 10) break
            val p = f.place
            if (p.id in seen || Store.visited(p) || !suits(p) || p.id in rejected) continue
            if (here.distance(p) >= max(radius, 1500.0) * 1.2) continue
            talked += Scored(null, p, 1.0, f.item.why ?: L("People in %@ are talking about it", locCity(Store.city.name)))
            site[p.id] = f.website
        }
        // Places a guide vouches for, within reach: up to 20, ahead of whatever Apple lists nearby.
        val guide = ArrayList<Scored>()
        val guideVouch = HashMap<String, SmartPicks.Vouch>()
        for (k in filter?.let { listOf(it) } ?: RightNow.order(hour).take(2)) for (f in GuidePicks.places(Store.city, k)) {
            if (guide.size >= 20) break
            val p = f.place
            if (Store.visited(p) || !suits(p) || p.id in rejected || guide.any { it.place.id == p.id }) continue
            if (here.distance(p) > radius) continue
            guide += Scored(null, p, 5.0, f.line)
            site[p.id] = f.website
            guideVouch[p.id] = SmartPicks.Vouch("guide", f.line, f.source, f.url)
        }
        val guideIDs = guide.map { it.place.id }.toSet()
        scored.removeAll { it.place.id in guideIDs }; talked.removeAll { it.place.id in guideIDs }
        val candidates = guide + scored.take(max(0, 40 - talked.size - guide.size)) + talked
        if (candidates.isEmpty()) return null

        // The smart way: our server knows what each place really is, weighs it against your taste, and checks the final few.
        val want = filter?.let { if (it == Experience.Coffee) "coffee" else if (it == Experience.Bar) "bar" else "restaurant" } ?: ""
        val smart = SmartPicks.rank(candidates.map { it.place to ((it.item?.url?.isNotEmpty() == true) || site[it.place.id] == true) }, want = want, openNow = true,
            alsoSkip = alsoSkip.toList(), here = here.lat to here.lng, radius = radius, strict = true)
        if (smart != null) {
            val byID = candidates.associateBy { it.place.id }
            // Vouched only: never an unknown. A place nobody vouches for is a gamble, not a recommendation.
            val good = ArrayList<Pick>()
            for (r in smart) {
                val c = byID[r.key] ?: continue
                val vouch = r.vouch ?: guideVouch[c.place.id] ?: continue
                if (within != null) { val m = minutes(here, c.place, within.transport); if (m == null || m > within.minutes) continue }
                if (here.distance(c.place) > radius) continue
                good += Pick(c.place, vouch.line, r.rating, r.ratingCount, r.tags, r.signature, r.buzz, r.google?.mapsUri, r.google?.priceLevel, vouch)
                if (good.size == 3) break
            }
            // The best three vouched ones, then one of them at random: the same question shouldn't get the same answer.
            good.randomOrNull()?.let { return it }
        }
        // No unvouched fallback. Without the server, only a guide's pick within reach may be shown.
        val vouched = ArrayList<Pick>()
        for (g in guide) {
            if (Dietary.clashes(g.place)) continue
            if (within != null) { val m = minutes(here, g.place, within.transport); if (m == null || m > within.minutes) continue }
            vouched += Pick(g.place, g.reason, vouch = guideVouch[g.place.id])
            if (vouched.size == 3) break
        }
        return vouched.randomOrNull()
    }

    /** What to search for around you: what you'd go back to, plus the well-reviewed, good-looking places for the kind asked. */
    fun queries(filter: Experience?): List<String> {
        val kinds = filter?.let { listOf(it) } ?: RightNow.order(RightNow.hour)
        val q = ArrayList<String>()
        for (k in kinds.take(2)) q += when (k) {
            Experience.Coffee -> listOf("specialty coffee", "aesthetic cafe", "brunch cafe")
            Experience.Bar -> listOf("cocktail bar", "rooftop bar", "wine bar")
            else -> listOf("best restaurants", "fine dining", "popular restaurant")
        }
        // Your favourite cuisines, most loved first.
        val t = Taste.of()
        val top = t.cuisine.filter { it.value > 0 && it.key.isNotEmpty() && it.key in t.lovedCuisines }.entries.sortedByDescending { it.value }.take(3)
        if (filter == null || filter == Experience.Restaurant) q += top.map { "${it.key} restaurant" }
        return q.take(8)
    }

    /** What you like, from your own verdicts: positive for things you rate well, negative for things you don't. */
    class Taste(val experience: Map<Experience, Double>, val cuisine: Map<String, Double>, val lovedCuisines: Set<String>, val lovedAreas: Set<String>) {
        companion object {
            fun of(): Taste {
                val e = HashMap<Experience, Double>(); val c = HashMap<String, Double>(); val lc = HashSet<String>(); val la = HashSet<String>()
                for (v in Store.visits) {
                    val w = v.rating.raw - 3.0   // never -2 … obsessed +2
                    e[v.place.experience] = (e[v.place.experience] ?: 0.0) + w * 0.25
                    val k = v.place.cuisine.lowercase(); c[k] = (c[k] ?: 0.0) + w * 0.5
                    if (Store.verdictOrNever(v.place).raw >= Rating.GoBack.raw) { v.place.realCuisine?.lowercase()?.let { lc += it }; la += v.place.area.lowercase() }
                }
                return Taste(e.mapValues { min(2.0, it.value) }, c.mapValues { min(2.0, it.value) }, lc, la)
            }
        }
    }
}

// MARK: - Recent picks

@Serializable
data class RecentPick(val place: Place, val reason: String, @Serializable(with = InstantSerializer::class) val at: Instant? = null) {
    val id: String get() = place.id
    companion object {
        private const val key = "surprise.recent"
        private val ser = ListSerializer(serializer())
        fun load(): List<RecentPick> = runCatching { Api.json.decodeFromString(ser, prefs.getString(key, null) ?: "[]") }.getOrDefault(emptyList())
        /** Newest first, ten at most, each spot once. */
        fun remember(p: Surprise.Pick): List<RecentPick> {
            val list = (listOf(RecentPick(p.place, p.reason, Instant.now())) + load().filter { it.place.id != p.place.id }).take(10)
            prefs.edit().putString(key, Api.json.encodeToString(ser, list)).apply()
            return list
        }
    }
}

/**
 * Whose idea a surprise is. Most surprises are places nobody you know has been to and you haven't saved. A friend's
 * favourite, or one off your own hit list, comes round about one time in five: never first, and never within three
 * picks of the last one.
 */
object SurpriseMix {
    /** [history]: what the last picks were, newest first, true for one you or a friend already had. [roll]: 0 to 1. */
    fun familiar(history: List<Boolean>, roll: Double): Boolean = history.size >= 3 && true !in history.take(3) && roll < 0.5
    const val key = "surprise.mix"
    val history: List<Boolean> get() = prefs.getString(key, "")!!.split(",").filter { it.isNotEmpty() }.map { it == "1" }
    fun remember(familiar: Boolean) { prefs.edit().putString(key, (listOf(familiar) + history).take(6).joinToString(",") { if (it) "1" else "0" }).apply() }
}
