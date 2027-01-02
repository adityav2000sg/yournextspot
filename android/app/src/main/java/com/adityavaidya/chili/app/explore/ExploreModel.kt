package com.adityavaidya.chili.app.explore

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.AppleSuggestion
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlin.math.max
import kotlin.math.min

val ExploreVouch.icon: String get() = when (kind) {
    ExploreVouch.Kind.Mine -> "heart.fill"; ExploreVouch.Kind.Friend -> "person.2.fill"; ExploreVouch.Kind.Guide -> "book.closed.fill"
    ExploreVouch.Kind.HitList -> "bookmark.fill"; ExploreVouch.Kind.Press -> "newspaper.fill"; ExploreVouch.Kind.People -> "person.3.fill"
    ExploreVouch.Kind.Chili -> "flame.fill"; ExploreVouch.Kind.Crowd -> "chart.line.uptrend.xyaxis"; ExploreVouch.Kind.Taste -> "fork.knife"
}

data class ExploreSpot(
    val place: Place, val item: ApplePlace? = null, val vouches: List<ExploreVouch> = emptyList(),
    /** Where the server's ranking put it (0 is its favourite). */
    val rank: Int? = null, val ranked: SmartPicks.Ranked? = null, val website: Boolean = false,
    /** Your own latest verdict, when you've been. */
    val mine: Rating? = null,
    /** How well it suits you and the friends you've picked (0 with nobody picked). */
    val group: Double = 0.0,
) {
    val id: String get() = place.id
    /** A vote behind it. Your hit list alone doesn't count: you saved it, nobody's been yet. */
    val vouched: Boolean get() = vouches.any { it.kind != ExploreVouch.Kind.HitList && it.kind != ExploreVouch.Kind.Taste }
    /** 1 to 4, when Google or our own tags know it. */
    val price: Int? get() = when (ranked?.google?.priceLevel) {
        "PRICE_LEVEL_INEXPENSIVE" -> 1; "PRICE_LEVEL_MODERATE" -> 2; "PRICE_LEVEL_EXPENSIVE" -> 3; "PRICE_LEVEL_VERY_EXPENSIVE" -> 4
        else -> ranked?.tags?.priceTier?.takeIf { it in 1..4 }
    }
    val strength: Double get() = vouches.maxOfOrNull { it.strength } ?: 0.0
    val friends: List<Friend> get() = vouches.flatMap { it.friends }
}

/** Recommend with friends in: places that suit all of you (POST /friends/together). Nothing is stored and nothing is sent to them. */
object Together {
    data class Love(val id: String, val verdict: Int?)
    data class Pick(val place: Place, val why: String, val wants: List<String> = emptyList(), val loved: List<Love> = emptyList(), val been: Boolean = false) {
        val people: List<String> get() { val seen = HashSet<String>(); return (wants + loved.map { it.id }).filter { seen.add(it) } }
    }
    private fun id(e: kotlinx.serialization.json.JsonElement?): String? = (e as? JsonPrimitive)?.contentOrNull
    /** What the server would pick for you and these friends, best first. Null when it can't answer. */
    suspend fun picks(friends: List<String>, kind: Experience?, lat: Double, lng: Double): List<Pick>? {
        if (friends.isEmpty() || Api.token == null || AppConfig.demo) return null
        val body = buildJsonObject {
            putJsonArray("friendIds") { friends.take(8).forEach { add(JsonPrimitive(it)) } }
            kind?.let { put("kind", it.raw) }
            put("lat", Math.round(lat * 100) / 100.0); put("lng", Math.round(lng * 100) / 100.0)
        }
        val out = runCatching { Api.call("POST", "/friends/together", JsonObject.serializer(), body, timeoutSeconds = 20) }.getOrNull() ?: return null
        return (out["picks"] as? JsonArray)?.mapNotNull { e ->
            runCatching {
                val o = e as JsonObject
                val place = Api.json.decodeFromJsonElement(PlaceDTO.serializer(), o["place"]!!).place
                Pick(place, (o["why"] as? JsonPrimitive)?.contentOrNull ?: "",
                    (o["wants"] as? JsonArray)?.mapNotNull { id(it) } ?: emptyList(),
                    (o["loved"] as? JsonArray)?.mapNotNull { l -> (l as? JsonObject)?.let { Love(id(it["id"]) ?: "", (it["verdict"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull()) } }?.filter { it.id.isNotEmpty() } ?: emptyList(),
                    (o["been"] as? JsonPrimitive)?.contentOrNull == "true")
            }.getOrNull()
        }
    }
}

/** Recommend me: the model behind the screen. Apple's places come through [map], which the screen shows. */
class ExploreModel(val map: AppleMapControl) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    // What you typed, and what Apple Maps suggests for it: areas, addresses and spots, worldwide.
    var query by mutableStateOf(""); private set
    var completions by mutableStateOf<List<AppleSuggestion>>(emptyList()); private set
    private var completing: Job? = null
    fun type(q: String) {
        if (q == query) return
        query = q
        completing?.cancel()
        if (q.isBlank()) { completions = emptyList(); return }
        completing = scope.launch { delay(150); val r = map.complete(q, MapRegion(center.first, center.second, 0.36, 0.36)).take(10); if (query.isNotBlank()) completions = r }
    }

    var kind by mutableStateOf(RightNow.order(RightNow.hour).firstOrNull() ?: Experience.Restaurant); private set
    /** A typed search ("ramen") in place of a kind. */
    var text by mutableStateOf<String?>(null); private set
    /** No location to go by: this is around your spots, so nothing says "near you". */
    var unplaced by mutableStateOf(false); private set
    /** The area chip ("Orchard"). Null is Near me. */
    var areaName by mutableStateOf<String?>(null); private set
    var center by mutableStateOf(1.2903 to 103.8519); private set
    var radius by mutableStateOf(1500.0); private set
    /** Bumped whenever the map should move to `center` and `radius`. */
    var framing by mutableIntStateOf(0); private set

    var openNow by mutableStateOf(false)
    var hitListOnly by mutableStateOf(false)
    var friendsOnly by mutableStateOf(false)
    /** The dearest you'll go, 1 to 4. Null is any price. */
    var maxPrice by mutableStateOf<Int?>(null)
    var cuisine by mutableStateOf<String?>(null); private set
    /** Friends picked to come along: their spots and what they like go into the picks. */
    var withFriends by mutableStateOf<List<Friend>>(emptyList()); private set
    private var groupCuisines = HashMap<String, Double>()
    private var groupLoved = listOf<Place>()
    private var lastTogether = listOf<Together.Pick>()

    var spots by mutableStateOf<List<ExploreSpot>>(emptyList()); private set
    var loading by mutableStateOf(false); private set
    /** The server is still ranking: the top pick waits for it. */
    var ranking by mutableStateOf(false); private set
    var skipped by mutableStateOf<Set<String>>(emptySet()); private set
    var note by mutableStateOf<String?>(null)
    /** Nothing here has a vote: the closest place someone does vouch for, past the edge of the area. */
    var nearest by mutableStateOf<Surprise.Nearest?>(null); private set
    /** Opening this is one look, and Another (or Not for me) is the next. */
    var look by mutableIntStateOf(0); private set
    var counted by mutableIntStateOf(-1)

    /** Where you are, when the phone knows. */
    var here: Pair<Double, Double>? = null; private set
    var cityName = ""; private set
    private var cityKey = ""; private var country = ""
    private var generation = 0
    private var task: Job? = null
    private var lastItems = listOf<ApplePlace>()
    private var lastFriends = listOf<Social.CityPlace>()
    private var lastRanked = listOf<SmartPicks.Ranked>()

    companion object {
        val foodCategories = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Distillery", "Nightlife")
        private val grocers = listOf("mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "groceries")
        val neverFood = setOf("Airport", "ATM", "Bank", "CarRental", "EVCharger", "FireStation", "FitnessCenter", "GasStation", "Hospital", "Laundry", "Library",
            "Parking", "Pharmacy", "Police", "PostOffice", "PublicTransport", "Restroom", "School", "University")
        fun isGrocer(i: ApplePlace) = i.category == "FoodMarket" && KindHints.has(i.name, grocers) && !KindHints.serves(i.name)
        /** Somewhere to eat or drink. Apple files some cafés as a "food market": those count, plain grocers don't. */
        fun isFood(i: ApplePlace): Boolean = i.category in foodCategories || (i.category == "FoodMarket" && !isGrocer(i))
        fun friendLine(fs: List<Friend>, r: Rating): String {
            val first = fs.firstOrNull()?.let { FirstName.of(it.name) } ?: return ExploreVouch.says(L("A friend"), r)
            return ExploreVouch.says(if (fs.size == 1) first else L("%@ and %lld more", first, fs.size - 1), r)
        }
        private fun vouch(v: SmartPicks.Vouch): ExploreVouch? {
            // Google's rating may not stand beside Apple's map, and Explore is one.
            if (v.kind == "crowd") return null
            val k = when (v.kind) { "favourite" -> ExploreVouch.Kind.Mine; "friend" -> ExploreVouch.Kind.Friend; "guide" -> ExploreVouch.Kind.Guide
                "press", "instagram" -> ExploreVouch.Kind.Press; "chili" -> ExploreVouch.Kind.Chili; else -> ExploreVouch.Kind.People }
            return ExploreVouch(k, v.line, source = v.source, url = v.url)
        }
    }
    private fun categories(k: Experience) = when (k) { Experience.Restaurant -> listOf("Restaurant"); Experience.Coffee -> listOf("Cafe", "Bakery"); Experience.Bar -> listOf("Nightlife", "Brewery", "Winery", "Distillery") }
    private fun queries(k: Experience) = when (k) {
        Experience.Restaurant -> listOf("restaurant", "best restaurants", "popular restaurant")
        Experience.Coffee -> listOf("specialty coffee", "cafe", "brunch cafe")
        Experience.Bar -> listOf("cocktail bar", "wine bar", "bar")
    }

    // MARK: Where

    /** Near me: your location, or in demo builds the city they were launched for. */
    suspend fun start() {
        unplaced = false
        val c = if (AppConfig.demo) null else Here.coordinate()
        if (c != null) { here = c; center = c }
        else {
            center = fallbackCentre()
            if (!AppConfig.demo) { unplaced = true; note = L("Turn on location for spots near you, or search an area.") }
        }
        framing++
        // Something may have been chosen already, while this waited for your location.
        val before = chose
        reload()
        chose = before
    }
    private fun fallbackCentre(): Pair<Double, Double> { val c = Store.city; return if (c.id.isEmpty()) center else c.lat to c.lng }

    sealed interface Choice { data class Spot(val place: Place) : Choice; object Done : Choice; object Nothing : Choice }

    /** A suggestion was tapped: a food spot opens its page; an area, address or landmark becomes the area chip; a plain search looks around the area. */
    suspend fun choose(c: AppleSuggestion): Choice {
        val title = c.lines.firstOrNull() ?: return Choice.Nothing
        val subtitle = c.lines.getOrNull(1) ?: ""
        val plain = subtitle.isEmpty() || subtitle.contains("search", ignoreCase = true)
        val near = c.lat?.let { MapRegion(it, c.lng ?: center.second, 0.02, 0.02) } ?: MapRegion(center.first, center.second, 0.36, 0.36)
        val found = map.search(listOf(title, subtitle).filter { it.isNotEmpty() }.joinToString(" "), near, if (c.lat != null) 0.02 else 0.36, food = false) ?: emptyList()
        val first = found.firstOrNull()
        if (plain && (found.size > 1 || c.lat == null)) { query = ""; completions = emptyList(); text = title; reload(); return Choice.Done }
        // You named it, so a food market opens too: some cafés are filed as one.
        if (first != null && (isFood(first) || first.category == "FoodMarket") && ListedName.similarity(title, first.name) >= 0.6) return Choice.Spot(Place.of(first))
        val lat = c.lat ?: first?.lat ?: return Choice.Nothing
        val lng = c.lng ?: first?.lng ?: return Choice.Nothing
        query = ""; completions = emptyList()
        setArea(title, lat, lng, if (first?.category.isNullOrEmpty()) 1000.0 else 900.0)
        return Choice.Done
    }

    private fun setArea(name: String, lat: Double, lng: Double, r: Double) {
        areaName = name
        center = lat to lng
        radius = min(4000.0, max(700.0, r))
        framing++
        reload()
    }

    /** Back to Near me. */
    suspend fun nearMe() {
        areaName = null
        val c = if (AppConfig.demo) null else Here.coordinate()
        if (c != null) { here = c; center = c; unplaced = false } else { center = fallbackCentre(); unplaced = !AppConfig.demo }
        radius = 1500.0
        framing++
        reload()
    }

    /** "Search this area": wherever the map has been panned to. */
    fun searchMap(r: MapRegion) {
        center = r.lat to r.lng
        radius = min(40_000.0, max(400.0, min(r.dLat, r.dLng) * 111_000 / 2))
        areaName = "This area"
        reload()
    }
    fun chooseKind(k: Experience) {
        if (k == kind && text == null) return
        kind = k; text = null
        if (k != Experience.Restaurant) cuisine = null
        reload()
    }
    fun chooseCuisine(c: String?) {
        if (c == cuisine) return
        cuisine = c
        if (c != null) { text = null; kind = Experience.Restaurant }
        reload()
    }
    fun chooseRadius(r: Double) { if (r == radius) return; radius = r; framing++; reload() }

    // MARK: With friends

    /** Tap a friend in or out. Their logged spots say what they like; the picks are worked out again for all of you. */
    fun toggle(f: Friend) {
        withFriends = if (withFriends.any { it.id == f.id }) withFriends.filter { it.id != f.id } else if (withFriends.size < 8) withFriends + f else return
        lastTogether = emptyList(); lastRanked = emptyList(); skipped = emptySet()
        blend(); assemble()
        generation++
        val gen = generation
        ranking = true
        task?.cancel()
        loading = false
        task = scope.launch {
            for (x in withFriends) FriendProfiles.load(x)
            if (gen != generation) return@launch
            blend()
            if (lastItems.isEmpty()) { run(gen); return@launch }
            assemble()
            rank(gen)
        }
    }

    /** What you and the friends you've picked go back for: a weight per cuisine, and the spots they loved. */
    private fun blend() {
        groupCuisines = HashMap(); groupLoved = emptyList()
        if (withFriends.isEmpty()) return
        fun tally(vs: List<Pair<Place, Rating>>): Map<String, Double> {
            val w = HashMap<String, Double>()
            for ((p, r) in vs) {
                val c = p.realCuisine?.lowercase() ?: continue
                w[c] = (w[c] ?: 0.0) + when { r == Rating.Obsessed -> 1.5; r == Rating.GoBack -> 1.0; r.raw <= Rating.Meh.raw -> -1.0; else -> 0.25 }
            }
            // Each person counts the same, however much they log.
            val top = max(1.0, w.values.maxOrNull() ?: 1.0)
            return w.mapValues { max(-1.0, it.value / top) }
        }
        val people = mutableListOf(tally(Store.visits.map { it.place to it.rating }))
        val loved = ArrayList<Place>()
        for (f in withFriends) {
            val s = FriendProfiles.summary(f)
            people += tally(s.visits.map { it.place to it.rating })
            loved += s.favourites + FriendVisit.stillLoved(s.visits).map { it.place }
        }
        for (w in people) for ((c, v) in w) groupCuisines[c] = (groupCuisines[c] ?: 0.0) + v / people.size
        val seen = HashSet<String>()
        groupLoved = loved.filter { seen.add(it.id) }
    }

    /** Who it's for, as whole sentences: "Thai for you and Priya", "Thai suits you, Priya and Arjun", "Picking for all 4 of you". */
    sealed interface GroupLine { data class Title(val what: String) : GroupLine; data class Suits(val what: String) : GroupLine; object Picking : GroupLine }
    fun groupLine(line: GroupLine): String {
        val n = withFriends.map { FirstName.of(it.name) }
        return when (line) {
            is GroupLine.Title -> when (n.size) { 0 -> L("%@ for you", line.what); 1 -> L("%@ for you and %@", line.what, n[0]); 2 -> L("%@ for you, %@ and %@", line.what, n[0], n[1]); else -> L("%@ for all %lld of you", line.what, n.size + 1) }
            is GroupLine.Suits -> when (n.size) { 0 -> L("%@ suits you", line.what); 1 -> L("%@ suits you and %@", line.what, n[0]); 2 -> L("%@ suits you, %@ and %@", line.what, n[0], n[1]); else -> L("%@ suits all %lld of you", line.what, n.size + 1) }
            GroupLine.Picking -> when (n.size) { 0 -> L("Picking for you"); 1 -> L("Picking for you and %@", n[0]); 2 -> L("Picking for you, %@ and %@", n[0], n[1]); else -> L("Picking for all %lld of you", n.size + 1) }
        }
    }
    fun clearText() { text = null; reload() }
    fun widen() { radius = min(40_000.0, radius * 2); framing++; reload() }

    // MARK: Loading

    fun reload() {
        chose = true
        task?.cancel()
        generation++
        val gen = generation
        loading = true; ranking = true
        skipped = emptySet(); spots = emptyList(); nearest = null
        lastRanked = emptyList(); lastTogether = emptyList()
        task = scope.launch { run(gen) }
    }

    private suspend fun run(gen: Int) {
        val c = center; val r = radius; val k = kind; val t = text
        val (found, mark) = coroutineScope {
            val a = async { apple(k, t, c, r) }
            val b = async { map.reverse(c.first, c.second) }
            a.await() to b.await()
        }
        if (gen != generation) return
        if (mark != null) {
            country = mark.country
            cityName = Place.cityState(country, c.first, c.second) ?: mark.city.ifEmpty { mark.region }
            cityKey = cityName
        }
        lastItems = found
        lastFriends = emptyList()
        assemble()
        loading = false
        // Friends' favourites in this city, from the server (signed in only).
        if (!AppConfig.demo && Api.token != null && cityName.isNotEmpty()) {
            val q = mapOf("city" to cityName) + (if (country.isNotEmpty()) mapOf("country" to country) else emptyMap())
            runCatching { Api.call("GET", "/friends/city", Social.Trip.serializer(), query = q) }.getOrNull()?.let { if (gen == generation) { lastFriends = it.places; assemble() } }
        }
        // The guide lists for this city and kind: whatever's resolved counts now, the rest when it lands.
        val city = guideCity
        if (t == null && !AppConfig.demo && city.id.isNotEmpty()) scope.launch {
            val was = AppleSearch.control; if (was == null) AppleSearch.control = map
            GuidePicks.load(city, listOf(k))
            if (gen == generation) assemble()
        }
        rank(gen)
        if (gen != generation || spots.any { it.vouched }) return
        val n = Surprise.nearestVouched(Origin(c.first, c.second), if (t == null) k else null, r, skipped)
        if (gen == generation && spots.none { it.vouched }) nearest = n
    }

    private val guideCity: City get() = City(cityKey, cityName, "", center.first, center.second, 0.1)

    private val asked = HashMap<String, Pair<Long, List<ApplePlace>>>()

    /** Apple Maps: points of interest of the kind in the area, and a few searches that find the places people seek out. */
    private suspend fun apple(k: Experience, t: String?, c: Pair<Double, Double>, r: Double): List<ApplePlace> {
        val span = r * 2 / 111_000
        val region = MapRegion(c.first, c.second, span, span)
        val cats = categories(k); val style = if (t == null) cuisine else null
        val qs = t?.let { listOf(it) } ?: style?.let { listOf("$it restaurant", "best $it restaurant") } ?: queries(k)
        // Apple counts every ask: back to a kind just seen gets the same answer.
        val key = String.format(java.util.Locale.US, "%.4f,%.4f,%.0f|", c.first, c.second, r) + "$k|${t ?: ""}|${style ?: ""}"
        var items = asked[key]?.takeIf { System.currentTimeMillis() - it.first < 600_000 }?.second ?: emptyList()
        var busy = false; var whole = true
        // Apple turns a phone away when it asks too often. That isn't "nothing here": wait a little and ask again.
        for (wait in listOf(0L, 3L, 8L)) {
            if (items.isNotEmpty() || (wait > 0 && !busy)) break
            if (wait > 0) delay(wait * 1000)
            busy = false; whole = true
            val answers = coroutineScope {
                val near = if (t == null && style == null) listOf(async { map.nearby(c.first, c.second, min(r, 8000.0), if (k == Experience.Bar) cats else cats + "FoodMarket") }) else emptyList()
                (near + qs.map { q -> async { map.search(q, region, span, food = false) } }).awaitAll()
            }
            for (a in answers) { if (a == null) { whole = false; busy = true } else items = items + a }
        }
        if (whole && items.isNotEmpty() && (asked[key]?.let { System.currentTimeMillis() - it.first >= 600_000 } != false)) asked[key] = System.currentTimeMillis() to items
        val seen = HashSet<String>()
        return items.filter { i ->
            val name = i.name
            if (name.isEmpty() || metres(c.first, c.second, i.lat, i.lng) > r * 1.15) return@filter false
            val cat = i.category.ifEmpty { null }
            // Apple files some real spots as a shop, a hotel or nothing at all: the name you typed, or a name that says it serves, is enough.
            if (!(isFood(i) || ((cat?.let { it !in neverFood } ?: true) && (KindHints.serves(name) || (t?.let { SearchNames.nameMatches(name, it) } ?: false))))) return@filter false
            if (t == null && !(cat != null && cat in cats) && KindHints.experience(name, cat) != k) return@filter false
            seen.add(i.id ?: name)
        }
    }

    private fun within(p: Place) = metres(p.lat, p.lng, center.first, center.second) <= radius * 1.15
    private fun suits(p: Place): Boolean {
        text?.let { t -> return p.name.contains(t, true) || p.cuisine.contains(t, true) }
        if (p.experience != kind) return false
        val c = cuisine ?: return true
        return p.cuisine.contains(c, true) || p.name.contains(c, true)
    }

    /** Everything found, merged by place: Apple's results, your visits and hit list, friends, guides, the ranking. */
    private fun assemble() {
        val byID = HashMap<String, ExploreSpot>()
        val order = ArrayList<String>()
        val rejected = TastePrefs.rejected
        fun key(p: Place): String? {
            if (byID[p.id] != null) return p.id
            val n = p.name.lowercase()
            return order.firstOrNull { id -> val s = byID[id] ?: return@firstOrNull false; s.place.name.lowercase() == n && metres(s.place.lat, s.place.lng, p.lat, p.lng) < 200 }
        }
        fun add(p: Place, item: ApplePlace? = null, website: Boolean = false, vouch: ExploreVouch? = null, mine: Rating? = null) {
            if (p.id in rejected) return
            val id = key(p) ?: p.id
            var s = byID[id] ?: ExploreSpot(p)
            if (byID[id] == null) order += id
            if (s.item == null && item != null) s = s.copy(item = item)
            s = s.copy(website = s.website || website)
            if (mine != null) s = s.copy(mine = mine)
            if (vouch != null) {
                val i = s.vouches.indexOfFirst { it.kind == ExploreVouch.Kind.Friend }
                if (vouch.kind == ExploreVouch.Kind.Friend && i >= 0) {
                    val old = s.vouches[i]
                    val names = old.friends.map { it.id }.toSet()
                    val fs = old.friends + vouch.friends.filter { it.id !in names }
                    // Together they say what all of them would: the lower of the two.
                    val both = listOfNotNull(old.rating, vouch.rating).minByOrNull { it.raw } ?: Rating.GoBack
                    val rating = if (fs.size > 1) both else old.rating
                    s = s.copy(vouches = s.vouches.toMutableList().also { it[i] = old.copy(friends = fs, rating = rating, line = friendLine(fs, rating ?: both)) })
                } else if (s.vouches.none { it.kind == vouch.kind }) s = s.copy(vouches = s.vouches + vouch)
            }
            byID[id] = s
        }
        val k = kind
        for (i in lastItems) {
            var p = Place.of(i)
            if (text == null) p = p.copy(experience = k)
            // Found by asking for the cuisine: say so when Apple doesn't.
            val c = cuisine
            if (text == null && c != null && p.realCuisine == null) p = p.copy(cuisine = c)
            add(p, i, i.url.isNotEmpty())
        }
        // Yours: the latest verdict on each place, a vote when you'd go back.
        val latest = LinkedHashMap<String, Visit>()
        for (v in Store.visits) if (latest[v.place.id] == null) latest[v.place.id] = v
        for (v in latest.values) if (within(v.place) && suits(v.place)) {
            val now = Store.verdict(v.place) ?: v.rating
            add(v.place, vouch = if (now.raw >= Rating.GoBack.raw) ExploreVouch(ExploreVouch.Kind.Mine, ExploreVouch.says(L("You"), now), rating = now) else null, mine = now)
        }
        for (p in Store.wantToGo) if (within(p) && suits(p)) add(p, vouch = ExploreVouch(ExploreVouch.Kind.HitList, L("On your hit list")))
        // Friends: their latest from the feed, and every favourite of theirs in this city from the server.
        for (fv in FriendVisit.stillLoved(Store.friendVisits)) if (within(fv.place) && suits(fv.place))
            add(fv.place, vouch = ExploreVouch(ExploreVouch.Kind.Friend, friendLine(listOf(fv.friend), fv.rating), listOf(fv.friend), rating = fv.rating))
        for (cp in lastFriends) {
            val p = cp.place.place
            if (p.lat == 0.0 || !within(p) || !suits(p)) continue
            val fs = cp.friends.map { Friend(it.id, it.name) }
            val best = Rating.entries.firstOrNull { it.raw == cp.best } ?: Rating.GoBack
            add(p, vouch = ExploreVouch(ExploreVouch.Kind.Friend, friendLine(fs, best), fs, rating = best))
        }
        // Guides: the city's best lists, matched to this area.
        if (text == null) for (f in GuidePicks.places(guideCity, k)) if (within(f.place) && suits(f.place))
            add(f.place, website = f.website, vouch = ExploreVouch(ExploreVouch.Kind.Guide, f.line, source = f.source, url = f.url))
        // The friends you've picked: their favourites here, what the server would pick for you all, and the cuisines you share.
        if (withFriends.isNotEmpty()) {
            for (f in withFriends) for (v in FriendVisit.stillLoved(FriendProfiles.summary(f).visits)) if (within(v.place) && suits(v.place))
                add(v.place, vouch = ExploreVouch(ExploreVouch.Kind.Friend, friendLine(listOf(f), v.rating), listOf(f), rating = v.rating))
            for ((n, t) in lastTogether.withIndex()) {
                if (!within(t.place) || !suits(t.place)) continue
                val ids = t.loved.map { it.id }.toSet()
                val fans = withFriends.filter { it.id in ids }
                add(t.place, vouch = if (fans.isEmpty()) null else ExploreVouch(ExploreVouch.Kind.Friend, friendLine(fans, Rating.GoBack), fans, rating = Rating.GoBack))
                val id = key(t.place) ?: t.place.id
                byID[id]?.let { s -> byID[id] = s.copy(group = s.group + max(0.5, 3 - 0.4 * n), vouches = if (t.why.isNotEmpty()) s.vouches + ExploreVouch(ExploreVouch.Kind.Taste, t.why) else s.vouches) }
            }
            val picked = withFriends.map { it.id }.toSet()
            for (id in order) {
                val s = byID[id] ?: continue
                val w = s.place.realCuisine?.let { groupCuisines[it.lowercase()] } ?: 0.0
                var n = s.copy(group = s.group + 2 * w + (if (s.friends.any { it.id in picked }) 1.5 else 0.0))
                val c = s.place.realCuisine
                if (w >= 0.4 && c != null && n.vouches.none { it.kind == ExploreVouch.Kind.Taste }) n = n.copy(vouches = n.vouches + ExploreVouch(ExploreVouch.Kind.Taste, groupLine(GroupLine.Suits(com.adityavaidya.chili.core.loc(c)))))
                byID[id] = n
            }
        }
        if (AppConfig.demo) demoVouches(byID, order)
        // The server's ranking: its order, its vote, and places its area search found.
        for ((n, r) in lastRanked.withIndex()) {
            val s = byID[r.key]
            if (s != null) {
                var x = s.copy(rank = n, ranked = r)
                r.vouch?.let(::vouch)?.let { v -> if (x.vouches.none { it.kind == v.kind }) x = x.copy(vouches = x.vouches + v) }
                byID[x.id] = x
            } else r.place?.let { f ->
                val exp = when (f.kind) { "coffee" -> Experience.Coffee; "bar" -> Experience.Bar; else -> Experience.Restaurant }
                val p = Place(r.key, f.name, exp, exp.single, areaName ?: "", lat = f.lat, lng = f.lng, city = cityName, country = country)
                byID[p.id] = ExploreSpot(p, rank = n, ranked = r, vouches = listOfNotNull(r.vouch?.let(::vouch))); order += p.id
            }
        }
        spots = sorted(order.mapNotNull { byID[it] })
    }

    /** Vouched first (strongest vote, then the ranking, then nearer); the rest by the ranking, a site of their own, distance. */
    private fun sorted(all: List<ExploreSpot>): List<ExploreSpot> {
        val o = distanceOrigin
        fun d(s: ExploreSpot) = metres(s.place.lat, s.place.lng, o.first, o.second)
        fun score(s: ExploreSpot) = s.strength + 0.4 * max(0, s.vouches.size - 1) + (s.rank?.let { 3 - 0.4 * it } ?: 0.0) + s.group - d(s) / max(1500.0, radius / 2) + Dietary.fit(s.place)
        val vouched = all.filter { it.vouched }.sortedByDescending { score(it) }
        // Chains go, and so does anywhere you said never again.
        val rest = all.filter { !it.vouched && !Surprise.isChain(it.place.name) && it.mine != Rating.Never }.sortedWith(
            compareBy<ExploreSpot>({ Dietary.clashes(it.place) }, { -it.group }, { it.rank ?: 99 }, { !it.website }, { d(it) }))
        return vouched + rest.take(40)
    }

    /** Distances are from you when you're in the area, else from the middle of the area. */
    val distanceOrigin: Pair<Double, Double> get() { val h = here; return if (h != null && metres(h.first, h.second, center.first, center.second) < 30_000) h else center }

    private suspend fun rank(gen: Int) {
        try {
            if (AppConfig.demo || Api.token == null || spots.isEmpty()) return
            // With friends picked, the server's own answer for all of you comes in beside the ranking.
            if (withFriends.isNotEmpty() && lastTogether.isEmpty()) {
                Together.picks(withFriends.map { it.id }, if (text == null) kind else null, center.first, center.second)?.let { if (gen == generation) { lastTogether = it; assemble() } }
            }
            val vouched = spots.filter { it.vouched }.take(25)
            val rest = spots.filter { !it.vouched }.take(40 - vouched.size)
            val cands = (vouched + rest).filter { !it.place.id.startsWith("g:") }.map { it.place to it.website }
            val want = if (text == null) (if (kind == Experience.Coffee) "coffee" else if (kind == Experience.Bar) "bar" else "restaurant") else ""
            val picks = SmartPicks.rank(cands, want, openNow = openNow, alsoSkip = skipped.toList(), here = center, radius = min(40_000.0, max(100.0, radius)),
                includeFound = false, strict = true, alsoLoved = groupLoved)
            if (gen != generation || picks == null) return
            lastRanked = picks
            assemble()
        } finally { if (gen == generation) ranking = false }
    }

    // MARK: The top pick

    // MARK: Pick for me

    /** A kind, an area, a distance, a search or who's coming was picked here, not only what the page opens with. */
    private var chose = false
    val narrowed: Boolean get() = chose || openNow || hitListOnly || friendsOnly || maxPrice != null

    /** Pick for me, out of what this page shows: any of its best five you haven't been to, with a vote or on your hit list. */
    suspend fun pick(skipping: Set<String>, shown: () -> List<ExploreSpot>): TotalSurprise.Outcome {
        val by = System.currentTimeMillis() + 6000
        while ((loading || ranking) && System.currentTimeMillis() < by) kotlinx.coroutines.delay(100)
        val all = shown()
        val voted = candidates(all).map { it.id }.toSet()
        var open = all.filter { s ->
            val saved = s.vouches.any { it.kind == ExploreVouch.Kind.HitList } && s.id !in skipped && !ClosedPlaces.isClosed(s.place)
            (saved || s.id in voted) && s.vouches.isNotEmpty() && s.id !in skipping && !Store.visited(s.place)
        }
        open = if (withFriends.isEmpty()) open.sortedBy { it.rank ?: 99 } else open.sortedByDescending { it.group + it.strength }
        val s = open.take(5).randomOrNull()
        val v = s?.vouches?.maxByOrNull { it.strength }
        if (s == null || v == null) return TotalSurprise.Outcome.Nothing(nearest?.takeIf { it.pick.place.id !in skipping })
        val kind = when (v.kind) {
            ExploreVouch.Kind.Friend -> "friend"
            ExploreVouch.Kind.Mine, ExploreVouch.Kind.HitList -> "favourite"
            ExploreVouch.Kind.Guide -> "guide"
            ExploreVouch.Kind.Press -> "press"
            else -> "chili"
        }
        val r = s.ranked
        val pick = Surprise.Pick(s.place, v.line, r?.rating, r?.ratingCount, r?.tags, r?.signature, r?.buzz, r?.google?.mapsUri, r?.google?.priceLevel,
            SmartPicks.Vouch(kind, v.line, v.source, v.url), familiar = s.friends.isNotEmpty() || Store.wantToGo.contains(s.place))
        return TotalSurprise.Outcome.Found(pick, emptyList())
    }

    /** The pick: the ranking's favourite that has a vote behind it, else the strongest vote. Never one without a vote. */
    fun top(shown: List<ExploreSpot>): ExploreSpot? {
        val open = candidates(shown)
        if (withFriends.isNotEmpty()) return open.maxByOrNull { it.group + it.strength }
        return open.filter { it.rank != null }.minByOrNull { it.rank!! } ?: open.firstOrNull()
    }
    private fun candidates(shown: List<ExploreSpot>) = shown.filter { (it.vouched || (withFriends.isNotEmpty() && it.group > 0.5)) && it.id !in skipped && !ClosedPlaces.isClosed(it.place) }

    /** Another: the next one with a vote. Out of those, ask the ranking again for more, then start over. */
    fun another(after: ExploreSpot, shown: List<ExploreSpot>) {
        look++
        skipped = skipped + after.id
        val left = candidates(shown)
        if (left.size < 2 && !AppConfig.demo && Api.token != null) { val gen = generation; scope.launch { rank(gen) } }
        if (left.isEmpty()) { skipped = emptySet(); note = L("That's every spot with a vote here. Starting again.") }
    }
    fun notForMe(s: ExploreSpot, why: TastePrefs.NotForMe, shown: List<ExploreSpot>) {
        TastePrefs.notForMe(s.place, why)
        Store.banner = L("%@ won't be suggested again. Your next picks take this into account.", s.place.name)
        another(s, shown)
        spots = spots.filter { it.id != s.id }
    }
    fun close() = scope.cancel()

    // MARK: Demo

    /** Demo builds have no account: a few of Apple's real results get votes from the demo friends and guides, the same ones every launch. */
    private fun demoVouches(byID: HashMap<String, ExploreSpot>, order: List<String>) {
        val friends = Store.friends.ifEmpty { listOf(Friend("f-priya", "Priya"), Friend("f-arjun", "Arjun"), Friend("f-mei", "Mei")) }
        val o = distanceOrigin
        val byDistance = order.mapNotNull { byID[it] }.sortedBy { metres(it.place.lat, it.place.lng, o.first, o.second) }
        val city = if (cityName.isEmpty()) "the city" else locCity(cityName)
        for ((n, s) in byDistance.take(24).withIndex()) {
            if (s.vouched || Surprise.isChain(s.place.name)) continue
            val h = stableHash(s.id)
            if (n < 2 || h % 4 == 0) {
                val fs = if (h % 3 == 0) friends.take(2) else listOf(friends[h % friends.size])
                val r = if (h % 2 == 0) Rating.Obsessed else Rating.GoBack
                byID[s.id] = s.copy(vouches = listOf(ExploreVouch(ExploreVouch.Kind.Friend, friendLine(fs, r), fs, rating = r)))
            } else if (n == 2 || h % 5 == 1) {
                byID[s.id] = s.copy(vouches = listOf(ExploreVouch(ExploreVouch.Kind.Guide, "On $city's best ${if (kind == Experience.Coffee) "coffee" else if (kind == Experience.Bar) "bar" else "restaurant"} lists", source = "Chili guides")))
            }
        }
    }
    private fun stableHash(s: String): Int { var h = 5381L; for (c in s) h = (h * 33 + c.code) and 0xFFFFFFFFL; return (h % 10_000).toInt() }
}
