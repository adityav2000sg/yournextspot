package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlin.math.max
import kotlin.math.min
import kotlin.random.Random

/**
 * Surprise me, as a total surprise. One tap, no questions. The pick always has a vote behind it (a friend's Obsessed or
 * Go back, your own hit list, or a best-of list), is somewhere you haven't logged, and is near you or in the city you're
 * in. The server ranks the vouched ones the same way Recommend me's are ranked (`/recs/rank`); without it, a local score does.
 */
object TotalSurprise {
    /** One reason someone vouches for a place. */
    data class Vote(val kind: Kind, val who: String? = null, val rating: Rating? = null, val source: String? = null, val line: String = "", val url: String? = null) {
        enum class Kind { Friend, Mine, Guide, Other }
    }
    data class Candidate(val place: Place, val votes: List<Vote>, val metres: Double)
    sealed interface Outcome {
        data class Found(val pick: Surprise.Pick, val votes: List<Vote>) : Outcome
        /** Nothing vouched in reach: the nearest vouched place anywhere, when there is one. */
        data class Nothing(val nearest: Surprise.Nearest?) : Outcome
    }
    /** Home's three for somebody new (FirstPicks), each vouched for, so a first tap still finds something. */
    var firstPicks: () -> List<Pair<Place, String>> = { emptyList() }
    var loadFirstPicks: suspend () -> Unit = {}
    var firstPicksEmpty: () -> Boolean = { true }

    /** Demo builds have no server, so no guide lists: the demo city's best-of lists, for a real-looking reason. */
    private val demoGuides = mapOf("odette" to "Asia's 50 Best Restaurants", "burnt-ends" to "Asia's 50 Best Restaurants",
        "tippling" to "Asia's 50 Best Bars", "candlenut" to "the MICHELIN Guide", "chye-seng" to "the city's best coffee lists")

    /** Where to start from: you, when you're in the city Home is showing, else its centre. */
    suspend fun here(): Origin {
        val c = Store.city
        val me = Here.coordinate(ask = true)
        if (c.id.isEmpty()) return me?.let { Origin(it.first, it.second) } ?: Origin(c.lat, c.lng)
        if (me != null && metres(me.first, me.second, c.lat, c.lng) < 60_000) return Origin(me.first, me.second)
        return Origin(c.lat, c.lng)
    }

    /** Every vouched place you haven't been to, in reach of `here`, with all its votes merged. */
    fun candidates(here: Origin, skipping: Set<String>): List<Candidate> {
        val votes = LinkedHashMap<String, Pair<Place, MutableList<Vote>>>()
        fun add(p: Place, v: Vote) {
            if (Store.visited(p)) return
            val e = votes.getOrPut(p.id) { p to ArrayList() }
            if (v !in e.second) e.second += v
        }
        for (p in Store.wantToGo) add(p, Vote(Vote.Kind.Mine, line = "On your hit list"))
        for (v in FriendVisit.stillLoved(Store.friendVisits)) add(v.place, Vote(Vote.Kind.Friend, v.friend.name, v.rating, line = "${v.friend.name}: ${v.rating.short}"))
        for (k in Experience.entries) for (f in GuidePicks.places(Store.city, k)) add(f.place, Vote(Vote.Kind.Guide, source = f.source, line = f.line, url = f.url))
        // What people on Chili are logging here lately, what the city's press is on about, and friends' favourites in this
        // city from before the feed began: fewer, quieter votes, but they keep the surprises coming.
        for (s in HotRightNow.spots(Store.city)) add(s.place.place, Vote(Vote.Kind.Other, line = L("%lld people on Chili logged it lately", s.count)))
        for (f in TalkedAbout.places(Store.city)) add(f.place, Vote(Vote.Kind.Other, source = f.item.top?.source,
            line = f.item.top?.let { L("%@ wrote about it", it.source) } ?: L("People are talking about it"), url = f.item.top?.url))
        for ((city, places) in cityFavourites) if (city == Store.city.id) for (p in places) if ((p.place.lat ?: 0.0) != 0.0) for (f in p.friends) {
            if (Store.friendVisits.any { it.friend.id == f.id && it.place.id == p.place.place.id }) continue
            val r = Rating.entries.firstOrNull { it.raw == p.best } ?: Rating.GoBack
            add(p.place.place, Vote(Vote.Kind.Friend, f.name, r, line = ExploreVouch.says(f.name, r)))
        }
        // Nothing else in reach: Home's three for somebody new.
        val inReach = votes.values.any { (p, _) -> p.id !in skipping && here.distance(p) <= 40_000 }
        if (!inReach) for ((p, why) in firstPicks()) add(p, Vote(Vote.Kind.Other, line = why))
        if (AppConfig.demo) {
            for (id in listOf("find-one", "find-two")) add(DemoSpots.place(id), Vote(Vote.Kind.Other, line = L("%lld people on Chili logged it lately", 6)))
            for ((id, e) in votes) demoGuides[id]?.let { g -> e.second += Vote(Vote.Kind.Guide, source = g, line = "On $g") }
        }
        return votes.values.mapNotNull { (p, v) ->
            val m = here.distance(p)
            if (m > 40_000 || p.id in skipping || p.id in TastePrefs.rejected || p.name in TastePrefs.rejectedNames || RightNow.today(p) == OpenToday.Shut) null
            else Candidate(p, v.toList(), m)
        }
    }

    /** Everywhere you or your friends already have. Any outlet counts. A find is somewhere outside all of it. */
    private class Circle {
        private val ids = HashSet<String>(); private val brands = HashSet<String>()
        init {
            Store.wantToGo.forEach(::add); Store.friendVisits.forEach { add(it.place) }
            for ((_, ps) in cityFavourites) ps.forEach { add(it.place.place) }
            for (s in HotRightNow.spots(Store.city)) if (!s.friends.isNullOrEmpty()) add(s.place.place)
        }
        private fun add(p: Place) { ids += p.id; brands += Outlet.key(p) }
        fun has(p: Place) = p.id in ids || Outlet.key(p) in brands
    }

    @Serializable private data class NearSpot(val place: PlaceDTO)
    @Serializable private data class Near(val places: List<NearSpot> = emptyList())
    /** Whether a friend has logged this place, whenever that was. Nil when there's no telling, or nobody to ask about. */
    private suspend fun friendsBeen(p: Place): Boolean? {
        if (Store.friends.isEmpty()) return null
        if (AppConfig.demo) return Circle().has(p)
        if (Api.token == null) return null
        val r = runCatching { Api.call("GET", "/friends/nearby", Near.serializer(), query = mapOf("lat" to "${p.lat}", "lng" to "${p.lng}", "km" to "0.2")) }.getOrNull() ?: return null
        return r.places.any { val q = it.place.place; q.id == p.id || Outlet.key(q) == Outlet.key(p) }
    }

    /** Friends' favourites per city, from the server: asked once, kept while the app runs. */
    private var cityFavourites: List<Pair<String, List<Social.CityPlace>>> = emptyList()
    private suspend fun loadFavourites(city: City) {
        if (AppConfig.demo || Api.token == null || city.id.isEmpty() || cityFavourites.any { it.first == city.id }) return
        runCatching { Api.call("GET", "/friends/city", Social.Trip.serializer(), query = mapOf("city" to city.name)) }.getOrNull()?.let { cityFavourites = cityFavourites + (city.id to it.places) }
    }
    /** Sign-out: these were the last person's friends. */
    fun reset() { cityFavourites = emptyList() }

    /** Races `work` against a deadline; null when the deadline wins. */
    suspend fun <T> capped(seconds: Double, work: suspend () -> T?): T? = if (seconds <= 0.05) null else withTimeoutOrNull((seconds * 1000).toLong()) { work() }

    /** Spots Apple Maps lists nearby (real venues, no chains or junk, new to you), for the server to find votes for. */
    private suspend fun nearby(here: Origin, radius: Double): List<Place> {
        val items = coroutineScope {
            listOf(listOf("Restaurant"), listOf("Cafe", "Bakery"), listOf("Nightlife", "Brewery", "Winery")).map { cats ->
                async { AppleSearch.nearby(here.lat, here.lng, min(radius, 8000.0), cats) ?: emptyList() }
            }.awaitAll().flatten()
        }
        val seen = HashSet<String>()
        return items.mapNotNull { item ->
            val name = item.name
            if (name.isEmpty() || Surprise.isJunk(name) || Surprise.isChain(name) || Surprise.isMallUnit(item)) return@mapNotNull null
            val p = Place.of(item)
            if (!seen.add(p.id) || Store.visited(p)) null else p
        }
    }

    private suspend fun loadGuides(city: City, first: List<Experience>, then: List<Experience>) {
        coroutineScope {
            launch { GuidePicks.load(city, first.take(1)) }
            launch { GuidePicks.load(city, first.drop(1)) }
        }
        GuidePicks.load(city, then)
    }
    private val background = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    /**
     * Gather, rank, pick. `names` gets the real candidate names straight away. Answers within about 6 s of the tap: past
     * that, the best of what's vouched on the phone.
     */
    suspend fun find(skipping: Set<String>, names: (List<String>) -> Unit): Outcome {
        val began = System.currentTimeMillis()
        fun left() = 6 - (System.currentTimeMillis() - began) / 1000.0
        val hour = RightNow.hour
        val city = Store.city
        // The kinds that suit the hour side by side, then the rest.
        val now = RightNow.order(hour).take(2); val later = Experience.entries.filter { it !in now }
        var ready = false
        val loader = background.launch {
            coroutineScope {
                launch { loadGuides(city, now, later) }
                launch { HotRightNow.load(city) }
                launch { TalkedAbout.load(city) }
                launch { loadFavourites(city) }
                // Somebody new may get here before Home has its three.
                if (Store.justStarted && Store.friends.isEmpty() && firstPicksEmpty()) launch { loadFirstPicks() }
            }
            ready = true
        }
        capped(1.0) { loader.join(); true }
        val here = here()
        // Places you were shown in the last few days sit out, unless that leaves nothing.
        val cutoff = java.time.Instant.now().minusSeconds(4 * 86_400)
        val recent = RecentPick.load().filter { (it.at ?: java.time.Instant.MIN) > cutoff }.map { it.place.id }.toSet()
        // Somewhere nobody you know has been, four times in five; a friend's favourite or one off your hit list otherwise.
        val familiar = SurpriseMix.familiar(SurpriseMix.history, Random.nextDouble())
        fun gather(): List<Candidate> { val c = Circle(); return candidates(here, skipping + recent).filter { c.has(it.place) == familiar } }
        // Asked for now, while the lists come in.
        val around = background.async { capped(4.0) { nearby(here, 8_000.0) } ?: emptyList() }
        var all = gather()
        while (all.size < (if (familiar) 1 else 5) && !ready && left() > 3.6) { delay(200); all = gather() }
        val circle = Circle()
        names(all.map { it.place.name }.shuffled())

        // The kinds of place that suit the hour first; anything if none do.
        val suits = RightNow.order(hour)
        val timely = all.filter { it.place.experience in suits }
        val pool0 = timely.ifEmpty { all }.sortedBy { it.metres }
        // Near you first, but with a real choice: wide enough to hold a handful.
        var radius = 40_000.0
        for (r in listOf(3_000.0, 8_000.0, 20_000.0)) if (pool0.count { it.metres <= r } >= 6) { radius = r; break }
        if (pool0.size < 6) radius = max(8_000.0, min(40_000.0, (pool0.lastOrNull()?.metres ?: 0.0) * 1.1))
        val pool = pool0.filter { it.metres <= radius }.take(28)

        // The same ranking Recommend me uses, in surprise mode.
        val out = TastePrefs.rejected + skipping + recent
        val found = capped(min(2.0, left())) { around.await() } ?: emptyList()
        val extras = found.filter { p -> p.id !in out && p.name !in TastePrefs.rejectedNames && p.experience in suits
            && pool.none { it.place.id == p.id } && !circle.has(p) && here.distance(p) <= radius }
        if (all.size < 6 && extras.isNotEmpty()) names((all.map { it.place.name } + extras.take(8).map { it.name }).shuffled())
        val sent = pool.map { it.place to false } + (if (familiar && pool.isNotEmpty()) emptyList() else extras.take(max(0, 40 - pool.size)).map { it to false })
        val ranked = if (sent.isEmpty()) null else capped(left()) {
            SmartPicks.rank(sent, openNow = true, alsoSkip = skipping.toList(), here = here.lat to here.lng, radius = radius, surprise = true)
        }

        val byID = HashMap(pool.associateBy { it.place.id })
        for (p in extras) if (byID[p.id] == null) byID[p.id] = Candidate(p, emptyList(), here.distance(p))
        // The server's order; only ones with a vote, from it or us.
        var chosen: Pair<Candidate, SmartPicks.Ranked?>? = null
        var unseen = false; var asked = 0
        for (r in ranked ?: emptyList()) {
            val c = byID[r.key] ?: continue
            if (Store.visited(c.place) || (r.vouch == null && c.votes.isEmpty())) continue
            if (!familiar && r.vouch?.kind in listOf("friend", "favourite")) continue
            if (!familiar && (asked == 0 || (asked == 1 && left() > 0.5))) {
                asked++
                val been = capped(max(1.0, min(1.2, left()))) { friendsBeen(c.place) }
                if (been == true) continue
                unseen = been == false
            }
            chosen = c to r; break
        }
        // No answer in time (or no server, as in demo): the best of the phone's own vouched places.
        if (chosen == null) {
            val others = candidates(here, skipping + recent)
            val seen = candidates(here, skipping)
            val p = listOf(pool, pool0, all, others, seen.filter { !circle.has(it.place) }, seen).firstOrNull { it.isNotEmpty() } ?: emptyList()
            val r = max(radius, p.maxOfOrNull { it.metres } ?: 0.0)
            val taste = Surprise.Taste.of()
            val local = p.map { c ->
                var s = 0.0
                for (v in c.votes) s += when (v.kind) { Vote.Kind.Friend -> if (v.rating == Rating.Obsessed) 3.0 else 2.0; Vote.Kind.Mine -> 2.5; Vote.Kind.Guide -> 2.0; Vote.Kind.Other -> 1.0 }
                c.place.realCuisine?.lowercase()?.let { if (it in taste.lovedCuisines) s += 1 }
                taste.experience[c.place.experience]?.takeIf { it > 0 }?.let { s += it }
                s -= c.metres / r * 1.5
                s += Dietary.fit(c.place)
                c to s
            }.sortedByDescending { it.second }
            local.take(5).randomOrNull()?.first?.let { chosen = it to null }
        }
        val pickd = chosen ?: return Outcome.Nothing(capped(4.0) { Surprise.nearestVouched(here, null, 0.0, skipping) })
        val (c, r) = pickd
        val votes = c.votes.toMutableList()
        // What the server knows about who vouched, when it's a vote we didn't already have.
        r?.vouch?.let { v ->
            val kind = when (v.kind) { "friend" -> Vote.Kind.Friend; "favourite" -> Vote.Kind.Mine; "guide" -> Vote.Kind.Guide; else -> Vote.Kind.Other }
            if ((kind == Vote.Kind.Guide || kind == Vote.Kind.Other) && votes.none { it.kind == kind }) votes += Vote(kind, source = v.source, line = v.line, url = v.url)
        }
        if (votes.isEmpty()) return Outcome.Nothing(null)
        val line = reason(votes)
        val lead = votes.minByOrNull { it.kind.ordinal }
        val vouch = lead?.let {
            SmartPicks.Vouch(r?.vouch?.kind ?: when (it.kind) { Vote.Kind.Friend -> "friend"; Vote.Kind.Mine -> "favourite"; Vote.Kind.Other -> "chili"; else -> "guide" }, line, it.source, it.url)
        }
        var familiarPick = circle.has(c.place)
        if (!familiarPick && !unseen && asked == 0) {
            val been = capped(max(1.0, min(1.2, left()))) { friendsBeen(c.place) }
            unseen = been == false
            familiarPick = been == true
        }
        val pick = Surprise.Pick(c.place, line, r?.rating, r?.ratingCount, r?.tags, r?.signature, r?.buzz, r?.google?.mapsUri, r?.google?.priceLevel, vouch,
            familiar = familiarPick, unseen = unseen && !familiarPick)
        return Outcome.Found(pick, votes)
    }

    /**
     * One line for why: a friend's verdict leads, then where it's listed, then any other vote in its own words.
     * "Priya is Obsessed, and it's on Asia's 50 Best Bars"; "On your hit list, and in the MICHELIN Guide".
     */
    fun reason(votes: List<Vote>): String {
        val friends = votes.filter { it.kind == Vote.Kind.Friend }.sortedByDescending { it.rating?.raw ?: 0 }
        var lead: String? = null
        val f = friends.firstOrNull(); val who = f?.who
        if (who != null) {
            val other = friends.getOrNull(1)?.who
            lead = if (other != null) {
                if (friends.take(2).all { it.rating == Rating.Obsessed }) L("%@ and %@ are Obsessed", who, other) else L("%@ and %@ would go back", who, other)
            } else if (f.rating == Rating.Obsessed) L("%@ is Obsessed", who) else L("%@ would go back", who)
        }
        val guide = votes.firstOrNull { it.kind == Vote.Kind.Guide }
        val list = guide?.source?.takeIf { it.isNotEmpty() }
        val inGuide = list?.contains("guide", ignoreCase = true) == true
        val mine = votes.any { it.kind == Vote.Kind.Mine }
        val own = (if (guide?.source.isNullOrEmpty()) guide?.line else null) ?: votes.firstOrNull { it.kind == Vote.Kind.Other }?.line
        fun lower(s: String): String {
            val c = s.firstOrNull() ?: return s
            if (!c.isUpperCase() || s.startsWith("Chili") || s.getOrNull(1)?.isUpperCase() == true) return s
            return c.lowercase() + s.drop(1)
        }
        if (lead != null) {
            if (list != null) return if (inGuide) L("%@, and it's in %@", lead, list) else L("%@, and it's on %@", lead, list)
            if (mine) return L("%@, and it's on your hit list", lead)
            if (own != null) return L("%@, and %@", lead, lower(own))
            return lead
        }
        if (list != null) {
            if (mine) return if (inGuide) L("In %@, and on your hit list", list) else L("On %@, and on your hit list", list)
            return if (inGuide) L("In %@", list) else L("On %@", list)
        }
        return if (mine) L("On your hit list") else own ?: L("Someone you trust vouches for it")
    }
}
