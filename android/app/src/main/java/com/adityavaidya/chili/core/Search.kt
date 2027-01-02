package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.text.Normalizer
import java.util.Locale
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

// Finding places (PlaceSearch.swift, KindHints.swift, Place(item:) in SearchAddView.swift). Apple first, through Apple's
// own map on the screen (MapKit JS: Apple's terms let its places show only with its map); Google, through our server, for
// new spots Apple hasn't got yet.

/** Apple files plenty of tea shops, dessert bars and pubs as plain "restaurant": the name breaks the tie. */
object KindHints {
    val cafeWords = listOf("tea", "boba", "bubble", "matcha", "juice", "smoothie", "gelato", "ice cream", "dessert", "desserts",
        "patisserie", "pâtisserie", "bakery", "boulangerie", "donut", "donuts", "doughnut", "waffle", "waffles",
        "crêpe", "crepe", "crêpes", "crepes", "chocolate", "kopi", "teahouse", "cafe", "café", "coffee", "espresso", "roastery",
        "kombucha", "coconut", "teh", "chai", "karak",
        "شاي", "الشاي", "قهوة", "القهوة", "كافيه", "كافي", "كوفي", "مقهى", "كرك", "عصير", "عصائر", "حلويات", "مخبز", "مخابز", "محمصة")
    private val eatWords = listOf("restaurant", "grill", "kitchen", "diner", "bistro", "eatery", "shawarma", "biryani", "pizza", "burger", "burgers",
        "مطعم", "مطبخ", "مشاوي", "شاورما", "برياني", "بيتزا", "برجر", "فلافل")
    val teaChains = listOf("heytea", "hey tea", "chagee", "liho", "koi thé", "koi the", "koi café", "gong cha", "tiger sugar", "each a cup",
        "playmade", "chicha san chen", "mr coconut", "machi machi", "yi fang", "sharetea", "xing fu tang")
    val barWords = listOf("bar", "pub", "taproom", "brewery", "wine", "cocktail", "cocktails", "speakeasy", "beer", "beers", "sake",
        "whisky", "whiskey", "gin", "distillery", "izakaya", "brewpub", "tavern", "bodega")

    /** The whole word, with no letter on either side. */
    fun has(name: String, words: List<String>): Boolean {
        val n = name.lowercase()
        return words.any { w ->
            var from = 0
            while (true) {
                val i = n.indexOf(w, from)
                if (i < 0) break
                val before = i == 0 || !n[i - 1].isLetter()
                val after = i + w.length >= n.length || !n[i + w.length].isLetter()
                if (before && after) return@any true
                from = i + 1
            }
            false
        }
    }
    private fun chain(name: String): Boolean { val n = name.lowercase(); return teaChains.any { n.contains(it) } }
    /** Within cafés: tea, dessert and bakery spots are a different thing from a coffee shop. */
    enum class CafeKind { Coffee, Tea, Sweet }
    fun cafeKind(name: String): CafeKind {
        if (chain(name) || has(name, listOf("tea", "teahouse", "boba", "bubble", "matcha", "kopi", "juice", "smoothie"))) return CafeKind.Tea
        if (has(name, listOf("gelato", "ice cream", "dessert", "desserts", "patisserie", "pâtisserie", "bakery", "boulangerie", "donut", "donuts",
                "doughnut", "waffle", "waffles", "crêpe", "crepe", "crêpes", "crepes", "chocolate"))) return CafeKind.Sweet
        return CafeKind.Coffee
    }
    private val teaWord = Regex("tea(house|room|s)?\\b")

    fun looksLikeCafe(name: String): Boolean =
        chain(name) || has(name, cafeWords) || (name.lowercase().contains("tea") && teaWord.containsMatchIn(name.lowercase()) && !has(name, listOf("steak")))
    fun serves(name: String): Boolean = looksLikeCafe(name) || isBar(name) || has(name, eatWords)
    fun looksLikeBar(name: String): Boolean = has(name, barWords)
    fun isBar(name: String): Boolean = looksLikeBar(name) && !has(name, listOf("bar & grill", "bar and grill", "sushi bar", "salad bar", "noodle bar", "oyster bar",
        "bar & kitchen", "juice bar", "snack bar", "dessert bar", "chocolate bar", "espresso bar", "coffee bar", "tea bar", "milk bar"))

    /** The kind for a place Apple calls a restaurant, or doesn't categorise. Categories are MapKit JS's names. */
    fun experience(name: String, category: String?): Experience = when (category) {
        "Cafe", "Bakery" -> Experience.Coffee
        "Nightlife", "Brewery", "Winery", "Distillery" -> Experience.Bar
        else -> if (isBar(name)) Experience.Bar else if (looksLikeCafe(name)) Experience.Coffee else Experience.Restaurant
    }
}

private val foodCategories = setOf("Restaurant", "Cafe", "Bakery", "Brewery", "Winery", "Distillery", "Nightlife", "FoodMarket")

/** Letters a phone set to English, Polish and so on doesn't use. */
fun unreadable(s: String): Boolean {
    val latin = Locale.getDefault().script.let { it.isEmpty() || it == "Latn" } && Locale.getDefault().language !in setOf("ja", "ko", "zh", "ar", "he", "ru", "uk", "el", "th", "hi")
    return latin && s.codePoints().anyMatch { Character.isAlphabetic(it) && it >= 0x370 && it !in 0x1E00..0x1EFF }
}

/** One of Apple's places as a Chili place. */
fun Place.Companion.of(a: ApplePlace): Place {
    val exp = KindHints.experience(a.name, a.category.ifEmpty { null })
    val id = a.id?.takeIf { it.isNotEmpty() } ?: "${a.name.ifEmpty { "place" }}@${String.format(Locale.ROOT, "%.4f,%.4f", a.lat, a.lng)}"
    val state = Place.cityState(a.country, a.lat, a.lng)
    var area = when {
        // Hong Kong's towns are what Apple has as the city ("Wan Chai"), and the city is Hong Kong itself.
        state != null && a.area.isEmpty() && a.city.isNotEmpty() && !a.city.lowercase().startsWith(state.lowercase()) -> a.city
        else -> listOf(a.area).firstOrNull { it.isNotEmpty() && !it.equals(a.city, true) && !it.equals(a.name, true) } ?: ""
    }
    var city = state ?: a.city.ifEmpty { a.region }
    if (unreadable(area)) area = ""
    if (unreadable(city)) city = ""
    return Place(id = id, name = a.name.ifEmpty { "Place" }, experience = exp, cuisine = exp.single, area = area, lat = a.lat, lng = a.lng, city = city, country = a.country)
}

/** Straight-line metres between two points. */
fun metres(lat1: Double, lng1: Double, lat2: Double, lng2: Double): Double {
    val r = 6_371_000.0
    val p1 = Math.toRadians(lat1); val p2 = Math.toRadians(lat2)
    val dp = p2 - p1; val dl = Math.toRadians(lng2 - lng1)
    val h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
    return 2 * r * atan2(sqrt(h), sqrt(1 - h))
}

object SearchNames {
    fun plain(s: String): String = Normalizer.normalize(s.lowercase(), Normalizer.Form.NFD).replace(Regex("\\p{Mn}+"), "")
    /** "PS.Cafe", "PS Cafe" and "ps café" read the same. */
    fun fold(s: String?): String = plain(s ?: "").filter { it.isLetterOrDigit() }
    /** "Baker & Cook", "Baker and Cook" and "Baker & Cook - Dempsey" are one name. */
    fun core(s: String?): String {
        var n = (s ?: "").replace(Regex(" and ", RegexOption.IGNORE_CASE), " & ")
        for (sep in listOf(" - ", " – ", " — ", " | ", " (", " @ ")) { val i = n.indexOf(sep); if (i >= 0) n = n.substring(0, i) }
        return fold(n)
    }
    fun sameName(a: String?, b: String?): Boolean { val x = core(a); return x.isNotEmpty() && x == core(b) }
    /** Every word typed starts a word of the name. */
    fun nameMatches(name: String, q: String): Boolean {
        val words = plain(name).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        val typed = plain(q).split(Regex("[^\\p{L}\\p{N}]+")).filter { it.isNotEmpty() }
        if (typed.isEmpty()) return false
        if (fold(name).contains(fold(q)) && fold(q).length >= 3) return true
        return typed.all { t -> words.any { it.startsWith(t) } }
    }
}

/** Search as you type, Apple first. Reads Apple through [map]: the screen showing the results shows Apple's map too. */
class PlaceSearch(private val map: AppleMapControl) {
    var query by mutableStateOf("")
        private set
    var items by mutableStateOf<List<Place>>(emptyList())
        private set
    var loading by mutableStateOf(false)
        private set
    /** Still looking after a good few seconds. */
    var slow by mutableStateOf(false)
        private set
    /** Nothing came back because nothing got through, not because there's no such place. */
    var unheard by mutableStateOf(false)
        private set
    /** Where to look first: the city being browsed. */
    var region: MapRegion = fallback
        private set
    /** A typed area ("dishoom shoreditch") narrowed the search here. */
    var zone: Pair<MapRegion, Double>? = null
        private set
    var categories: Map<String, String> = emptyMap()
        private set
    /** The street Apple gave each result, for the row under its name (Place keeps none). */
    val streets = HashMap<String, String>()

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private var live: Job? = null

    fun setRegion(lat: Double, lng: Double, span: Double) { region = MapRegion(lat, lng, span, span) }

    fun type(text: String) {
        query = text
        live?.cancel()
        slow = false; unheard = false
        val q = text.trim()
        if (q.length < 2) { items = emptyList(); loading = false; return }
        loading = true
        live = scope.launch {
            val slowJob = launch { delay(6000); if (loading) slow = true }
            delay(300)
            search(q)
            slowJob.cancel()
        }
    }
    fun clear() = type("")

    private fun eats(p: Place, cat: String?, q: String?): Boolean {
        if (!cat.isNullOrEmpty()) return true
        if (KindHints.serves(p.name)) return true
        return q != null && SearchNames.nameMatches(p.name, q) && !KindHints.has(p.name, services)
    }

    suspend fun search(text: String) {
        loading = true
        val near = scope.async { map.search(text, region, span = region.dLat) }
        val wide = scope.async { map.search(text, region, span = 0.0) }
        val local = scope.async { map.search(text, region, span = 0.03) }
        val a = near.await(); val b = wide.await(); val n = local.await()
        if (text != query.trim()) return
        val heard = a != null || b != null || n != null
        val found = (n.orEmpty() + a.orEmpty() + b.orEmpty())
        val cats = HashMap(categories)
        found.forEach { p -> cats[placeId(p)] = p.category; if (p.street.isNotEmpty()) streets[placeId(p)] = p.street }
        var all = merged(found.map { Place.of(it) })
        fun away(p: Place) = metres(p.lat, p.lng, region.lat, region.lng)
        fun close(p: Place) = away(p) < 50_000
        val namedNearby = all.any { SearchNames.nameMatches(it.name, text) && close(it) }
        // New spots reach Google weeks or months before Apple Maps: when nothing Apple found carries the name typed, ask
        // Google through our server and put its matches first.
        if (text.length >= 3 && !namedNearby && Api.token != null) {
            delay(500)
            if (text != query.trim()) return
            val extra = google(text, region)
            if (text != query.trim()) return
            extra.forEach { cats[it.id] = when (it.experience) { Experience.Coffee -> "Cafe"; Experience.Bar -> "Nightlife"; else -> "Restaurant" } }
            all = merged(extra.filter { SearchNames.nameMatches(it.name, text) } + all + extra)
        }
        categories = cats
        items = ordered(all, text)
        unheard = !heard && all.isEmpty()
        loading = false; slow = false
    }

    private fun placeId(a: ApplePlace) = Place.of(a).id

    /** The places called what was typed go first: nearby, then the exact name, then the nearest. What may not be food goes last. */
    private fun ordered(all: List<Place>, q: String): List<Place> {
        val real = all.filter { eats(it, categories[it.id], q) }
        val doubtful = all.filter { !eats(it, categories[it.id], q) }
        val first = ArrayList<Triple<Int, Double, Place>>(); val rest = ArrayList<Place>()
        for (p in real) {
            val d = metres(p.lat, p.lng, region.lat, region.lng)
            val exact = SearchNames.sameName(p.name, q)
            if (d < 50_000 && (exact || SearchNames.nameMatches(p.name, q))) first += Triple(if (d < 3000) (if (exact) 0 else 1) else (if (exact) 2 else 3), d, p)
            else rest += p
        }
        val grocer = { p: Place -> categories[p.id] == "FoodMarket" && KindHints.has(p.name, grocers) && !KindHints.serves(p.name) }
        return first.sortedWith(compareBy({ it.first }, { it.second })).map { it.third } + rest.filterNot(grocer) + rest.filter(grocer) + doubtful
    }

    companion object {
        /** Before location or a city is known: the main city of the phone's region, else London. */
        val fallback: MapRegion get() {
            val c = regionCities[Locale.getDefault().country] ?: regionCities.getValue("GB")
            return MapRegion(c.first, c.second, 0.35, 0.5)
        }
        val regionCities: Map<String, Pair<Double, Double>> = mapOf(
            "SG" to (1.3521 to 103.8198), "GB" to (51.5072 to -0.1276), "US" to (40.7128 to -74.0060), "CA" to (43.6532 to -79.3832),
            "MX" to (19.4326 to -99.1332), "BR" to (-23.5505 to -46.6333), "AR" to (-34.6037 to -58.3816), "CL" to (-33.4489 to -70.6693),
            "CO" to (4.7110 to -74.0721), "PE" to (-12.0464 to -77.0428), "IE" to (53.3498 to -6.2603), "FR" to (48.8566 to 2.3522),
            "DE" to (52.5200 to 13.4050), "ES" to (40.4168 to -3.7038), "PT" to (38.7223 to -9.1393), "IT" to (41.9028 to 12.4964),
            "NL" to (52.3676 to 4.9041), "BE" to (50.8503 to 4.3517), "LU" to (49.6116 to 6.1319), "CH" to (47.3769 to 8.5417),
            "AT" to (48.2082 to 16.3738), "DK" to (55.6761 to 12.5683), "SE" to (59.3293 to 18.0686), "NO" to (59.9139 to 10.7522),
            "FI" to (60.1699 to 24.9384), "IS" to (64.1466 to -21.9426), "PL" to (52.2297 to 21.0122), "CZ" to (50.0755 to 14.4378),
            "HU" to (47.4979 to 19.0402), "GR" to (37.9838 to 23.7275), "TR" to (41.0082 to 28.9784), "RO" to (44.4268 to 26.1025),
            "HR" to (45.8150 to 15.9819), "UA" to (50.4501 to 30.5234), "RU" to (55.7558 to 37.6173), "IL" to (32.0853 to 34.7818),
            "AE" to (25.2048 to 55.2708), "SA" to (24.7136 to 46.6753), "QA" to (25.2854 to 51.5310), "EG" to (30.0444 to 31.2357),
            "MA" to (31.6295 to -7.9811), "ZA" to (-33.9249 to 18.4241), "NG" to (6.5244 to 3.3792), "KE" to (-1.2921 to 36.8219),
            "IN" to (19.0760 to 72.8777), "PK" to (24.8607 to 67.0011), "LK" to (6.9271 to 79.8612), "BD" to (23.8103 to 90.4125),
            "NP" to (27.7172 to 85.3240), "CN" to (31.2304 to 121.4737), "HK" to (22.3193 to 114.1694), "MO" to (22.1987 to 113.5439),
            "TW" to (25.0330 to 121.5654), "JP" to (35.6762 to 139.6503), "KR" to (37.5665 to 126.9780), "TH" to (13.7563 to 100.5018),
            "MY" to (3.1390 to 101.6869), "ID" to (-6.2088 to 106.8456), "PH" to (14.5995 to 120.9842), "VN" to (10.8231 to 106.6297),
            "KH" to (11.5564 to 104.9282), "AU" to (-33.8688 to 151.2093), "NZ" to (-36.8485 to 174.7633),
        )
        private val services = listOf("bank", "banks", "atm", "pharmacy", "chemist", "hospital", "clinic", "school", "university", "insurance",
            "trust", "banking", "salon", "laundry", "dentist", "dental", "mosque", "church", "petrol", "صيدلية", "بنك", "مستشفى", "مدرسة")
        private val grocers = listOf("mart", "minimart", "mini mart", "supermarket", "supermarkets", "hypermarket", "grocer", "grocers", "grocery", "groceries",
            "foodstuff", "foodstuffs", "butcher", "butchers", "butchery", "meat", "meats", "fishmonger", "convenience", "trading",
            "7-eleven", "gs25", "cu", "emart24", "ministop", "familymart", "lawson", "fairprice", "cold storage", "sheng siong", "carrefour", "spinneys",
            "waitrose", "tesco", "sainsburys", "co-op", "spar", "family mart", "circle k", "lidl", "aldi", "mini market", "minimarket",
            "bakkal", "kasap", "a101", "bim", "migros", "macrocenter", "بقالة", "سوبرماركت", "سوبر ماركت", "هايبرماركت", "هايبر ماركت", "ملحمة", "لحوم", "تموينات")

        /** Apple often has a venue twice: once with an address, once pinned to the building. One of them stays. */
        fun merged(items: List<Place>, within: Double = 200.0): List<Place> {
            val out = ArrayList<Place>()
            for (p in items) {
                val j = out.indexOfFirst { o -> o.id == p.id || (SearchNames.core(o.name).isNotEmpty() && SearchNames.core(o.name) == SearchNames.core(p.name) &&
                    metres(o.lat, o.lng, p.lat, p.lng) < within) }
                if (j < 0) out += p else if (p.id.startsWith("I") && !out[j].id.startsWith("I")) out[j] = p
            }
            return out
        }

        @Serializable private data class GoogleSpot(val id: String, val name: String, val lat: Double, val lng: Double,
            val street: String? = null, val area: String? = null, val city: String? = null, val country: String? = null, val kind: String? = null)
        @Serializable private data class GoogleFound(val places: List<GoogleSpot> = emptyList())

        /** Google's listings for a name, near a point. Signed out, offline or over the day's cap, this is just empty. */
        suspend fun google(text: String, near: MapRegion): List<Place> {
            if (Api.token == null) return emptyList()
            val (status, body) = runCatching {
                Api.sendReading("GET", "/places/find", query = mapOf("q" to text, "lat" to String.format(Locale.ROOT, "%.2f", near.lat), "lng" to String.format(Locale.ROOT, "%.2f", near.lng)))
            }.getOrNull() ?: return emptyList()
            if (status !in 200..299) return emptyList()
            val found = runCatching { Api.json.decodeFromString<GoogleFound>(body) }.getOrNull() ?: return emptyList()
            return found.places.map { s ->
                val kind = when (s.kind) { "cafe", "bakery" -> Experience.Coffee; "bar" -> Experience.Bar; else -> KindHints.experience(s.name, null) }
                Place(id = "g:${s.id}", name = s.name, experience = kind, cuisine = kind.single, area = s.area.orEmpty(), lat = s.lat, lng = s.lng,
                    city = Place.cityState(s.country.orEmpty(), s.lat, s.lng) ?: s.city.orEmpty(), country = s.country.orEmpty())
            }
        }
    }
}
