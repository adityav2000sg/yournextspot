package com.adityavaidya.chili.app.ask

import com.adityavaidya.chili.app.trips.TripAsk
import com.adityavaidya.chili.app.trips.TripCities
import java.text.Normalizer
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlinx.serialization.Serializable

/*
 * Ask Chili: finding the answer in what you've logged (AskAnswers.swift).
 *
 * The server only turns a question into AskFilters. Everything here runs on the phone, on your own visits, and says only what's written
 * there. No AI, no guessing: when something isn't written down, the answer says that. Plain Kotlin, so it's tested without a phone.
 */

/** What the server understood (server/src/lib/askChili.ts, `filtersSchema`). Sent back as `previous` for a follow-up. */
@Serializable
data class AskFilters(
    val intent: Intent = Intent.memory, val kind: String = "any",
    val dishes: List<String> = emptyList(), val alsoCalled: List<String> = emptyList(), val cuisines: List<String> = emptyList(),
    val place: String = "", val people: List<String> = emptyList(), val where: String = "", val nearMe: Boolean = false,
    /** Days as "2026-12-14", or empty. */
    val from: String = "", val to: String = "", val month: Int = 0,
    val vibes: List<String> = emptyList(), val diets: List<String> = emptyList(), val party: Int = 0,
    val price: String = "any", val verdict: String = "any", val isNew: Boolean = false, val measure: Measure = Measure.none,
    /** The hour, "19:00", and what kind of booking: "new", "change", "cancel" or "show". Null from a server that doesn't say. */
    val time: String? = null, val booking: String? = null,
    /** What the outing is for ("New Year's Eve dinner"), and what to say back when they're only talking. */
    val occasion: String? = null, val say: String? = null,
) {
    @Serializable enum class Intent { memory, places, count, order, opinion, friends, trip, safety, vague, offtopic, book, chat }
    @Serializable enum class Measure { none, visits, places, cities, countries, money }

    /**
     * Whether a kind of place ("restaurant", "coffee", "bar") can be what they asked for: a dinner is never a café, whoever loves it and
     * whatever the server sends. The server holds to the same rule (askPick.ts, suitsOccasion).
     */
    fun suits(spot: String): Boolean {
        if (kind == "restaurant" || kind == "bar") return spot == kind
        val o = occasion?.lowercase() ?: return true
        if (kind != "any" || dishes.isNotEmpty() || cuisines.isNotEmpty() || o.isEmpty()) return true
        fun says(vararg words: String) = words.any { it in o }
        if (says("dinner", "lunch")) return spot == "restaurant"
        if (says("coffee", "breakfast", "brunch", "afternoon tea", "cake", "study", "work")) return spot != "bar"
        if (says("drink", "cocktail", "party", "night out", "toast")) return spot != "coffee"
        return spot == "restaurant"
    }
}

/** A visit as Ask sees it: words only. */
data class AskVisit(
    val id: String, val placeId: String, val name: String,
    /** "restaurant", "cafe" or "bar", as the filters say it. */
    val kind: String,
    val cuisine: String = "", val area: String = "", val city: String = "", val country: String = "",
    /** "2026-12-14": the day it was where they were. */
    val day: String,
    /** 1 never again … 5 obsessed. */
    val rating: Int,
    val dishes: List<Dish> = emptyList(),
    /** Friends who were there, by who they are: a name can be two people's. */
    val peopleIds: Set<String> = emptySet(),
    val note: String = "", val people: List<String> = emptyList(), val vibes: List<String> = emptyList(), val moment: String = "",
    val hasPhoto: Boolean = false,
    /** What they paid, when they wrote it: the symbol and the number. */
    val paid: Paid? = null,
) {
    data class Dish(val name: String, val count: Int = 1, val isStandout: Boolean = false)
    data class Paid(val symbol: String, val amount: Double)
}

sealed interface AskFound {
    /** Nothing has been logged yet. */
    data object NothingLogged : AskFound
    /** It's this one. [photoMayDiffer]: they asked about a dish and the photo could be of something else they had. */
    data class One(val visit: AskVisit, val photoMayDiffer: Boolean) : AskFound
    /** It's one of these, best first; [total] places fit. */
    data class Several(val visits: List<AskVisit>, val total: Int) : AskFound
    /** The dish was never written down, but these fit everything else. */
    data class Likely(val visits: List<AskVisit>) : AskFound
    /** Not logged. Under ten places it's worth saying why. */
    data object Missing : AskFound
    data class Count(val count: AskCount) : AskFound
    /** What they had there: the standouts and what they rated highest first, and what to skip. */
    data class Order(val visit: AskVisit, val best: List<String>, val skip: List<String>) : AskFound
    /** They've never logged this place. */
    data object NeverBeen : AskFound
}

/** "How many cafés this year?", asked of the year before. Null when they didn't ask about this whole year. */
fun AskFilters.lastYear(today: java.time.LocalDate): AskFilters? =
    if (intent != AskFilters.Intent.count || measure == AskFilters.Measure.money || from != "${today.year}-01-01") null
    else copy(from = "${today.year - 1}-01-01", to = "${today.year - 1}-12-31")

data class AskCount(
    val number: Int = 0,
    /** The place, or the city, that comes up most, when there's a clear winner. */
    val top: String? = null, val topCount: Int = 0,
    /** Visits that fit but don't say what was had, so they aren't in the number. */
    val unsaid: Int = 0,
    /** Money, one total per currency, biggest first. Never added together. */
    val money: List<AskVisit.Paid> = emptyList(),
    /** How many of the visits said what they cost. */
    val priced: Int = 0, val visits: Int = 0,
    /** Different places among those visits. */
    val places: Int = 0,
    /** Where the number comes from, most first: each place (or city, or country) with its latest visit. All of them, up to MOST. */
    val list: List<Line> = emptyList(),
) {
    data class Line(val visit: AskVisit, val count: Int, val paid: AskVisit.Paid? = null)
    companion object { const val MOST = 60 }
}

class AskDiary(val visits: List<AskVisit>, /** Friends picked by hand for this question. Their name then means only them. */ val chosen: List<Someone> = emptyList()) {
    data class Someone(val id: String, val name: String)
    val places: Int get() = visits.map { it.placeId }.toSet().size

    fun answer(f: AskFilters, question: String = ""): AskFound = if (visits.isEmpty()) AskFound.NothingLogged else when (f.intent) {
        AskFilters.Intent.count -> AskFound.Count(count(f, question))
        AskFilters.Intent.order -> order(f)
        else -> memory(f, question)
    }

    // MARK: Remembering

    private fun memory(f: AskFilters, question: String): AskFound {
        val rest = visits.filter { fits(it, f, question, setOf(Part.Dishes)) }
        val hits = if (f.dishes.isEmpty()) rest else rest.filter { had(it, f) }
        if (hits.isNotEmpty()) return shown(hits, f)
        // Not everyone tags the mood. Everything else fitting is worth showing, as a maybe.
        if (f.vibes.isNotEmpty()) {
            val loose = visits.filter { fits(it, f, question, setOf(Part.Vibes)) && (f.dishes.isEmpty() || had(it, f)) }
            if (loose.isNotEmpty() && says(f, Part.Vibes)) return AskFound.Likely(best(loose, f))
        }
        if (f.dishes.isEmpty()) return AskFound.Missing
        // The dish isn't written anywhere. A kitchen that would make it, or the rest of the question, narrows it down.
        val kitchens = (f.dishes + f.alsoCalled).flatMap(::kitchens).toSet()
        val cooked = rest.filter { v -> kitchens.any { has(v.cuisine, it) } }
        if (cooked.isNotEmpty()) return AskFound.Likely(best(cooked, f))
        // With no kitchen to go by, only a question that says something else too can point anywhere.
        if (kitchens.isEmpty() && says(f, Part.Dishes) && rest.size in 1..6) return AskFound.Likely(best(rest, f))
        return AskFound.Missing
    }

    private fun shown(hits: List<AskVisit>, f: AskFilters): AskFound {
        // Once per place: the visit that answers best.
        val each = sorted(hits, f).distinctBy { it.placeId }
        if (each.size == 1) return AskFound.One(each[0], each[0].hasPhoto && f.dishes.isNotEmpty() && each[0].dishes.size != 1)
        return AskFound.Several(each.take(AskCount.MOST), each.size)
    }

    private fun best(v: List<AskVisit>, f: AskFilters) = sorted(v, f).distinctBy { it.placeId }.take(3)

    /** Favourites by how much they were loved; everything else, newest first. */
    private fun sorted(v: List<AskVisit>, f: AskFilters): List<AskVisit> {
        val newest = compareByDescending<AskVisit> { it.day }.thenBy { it.id }
        return v.sortedWith(when (f.verdict) { "loved" -> compareByDescending<AskVisit> { it.rating }.then(newest); "disliked" -> compareBy<AskVisit> { it.rating }.then(newest); else -> newest })
    }

    // MARK: Counting

    private val later = compareBy<AskVisit>({ it.day }, { it.id })

    private fun count(f: AskFilters, question: String): AskCount {
        val rest = visits.filter { fits(it, f, question, setOf(Part.Dishes)) }
        val hits = if (f.dishes.isEmpty()) rest else rest.filter { had(it, f) }
        var c = AskCount(visits = hits.size, places = hits.map { it.placeId }.toSet().size)
        if (f.dishes.isNotEmpty()) c = c.copy(unsaid = rest.count { it.dishes.isEmpty() && !had(it, f) && couldHaveHad(it, f) })
        /** Most first, then the one they were at last. */
        fun lines(c: AskCount, key: (AskVisit) -> String, worth: (AskVisit) -> Int): AskCount = c.copy(list = hits.groupBy(key).filterKeys { it.isNotEmpty() }
            .map { (_, vs) -> AskCount.Line(vs.maxWith(later), vs.sumOf(worth)) }
            .sortedWith(compareByDescending<AskCount.Line> { it.count }.thenComparing({ it.visit }, later.reversed())).take(AskCount.MOST))
        fun top(c: AskCount, key: (AskVisit) -> String, worth: (AskVisit) -> Int): AskCount {
            val order = hits.groupBy(key).filterKeys { it.isNotEmpty() }.map { (k, vs) -> k to vs.sumOf(worth) }.sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first })
            // A tie has no winner, and once is nobody's favourite.
            val a = order.firstOrNull() ?: return c
            return if (a.second > 1 && (order.size < 2 || order[1].second < a.second)) c.copy(top = a.first, topCount = a.second) else c
        }
        return when (f.measure) {
            AskFilters.Measure.places -> lines(top(c.copy(number = c.places), { it.city }) { 1 }, { it.placeId }) { 1 }
            AskFilters.Measure.cities -> lines(top(c.copy(number = hits.map { it.city }.filter { it.isNotEmpty() }.map(::fold).toSet().size), { it.city }) { 1 }, { fold(it.city) }) { 1 }
            AskFilters.Measure.countries -> lines(top(c.copy(number = hits.map { it.country }.filter { it.isNotEmpty() }.map { it.uppercase() }.toSet().size), { countryNames(it.country).lastOrNull() ?: "" }) { 1 }, { it.country.uppercase() }) { 1 }
            AskFilters.Measure.money -> {
                val paid = hits.mapNotNull { it.paid }; val sums = paid.groupBy { it.symbol.uppercase() }
                val money = sums.values.map { AskVisit.Paid(it[0].symbol, it.sumOf { p -> p.amount }) }.sortedWith(compareByDescending<AskVisit.Paid> { sums[it.symbol.uppercase()]?.size ?: 0 }.thenByDescending { it.symbol })
                // Where most of it went, in the currency they pay in most.
                val main = money.firstOrNull()
                val list = if (main == null) emptyList() else hits.filter { it.paid?.symbol?.uppercase() == main.symbol.uppercase() }.groupBy { it.placeId }.values
                    .map { vs -> AskCount.Line(vs.maxWith(later), vs.size, AskVisit.Paid(main.symbol, vs.sumOf { it.paid?.amount ?: 0.0 })) }
                    .sortedWith(compareByDescending<AskCount.Line> { it.paid?.amount ?: 0.0 }.thenComparing({ it.visit }, later.reversed())).take(AskCount.MOST)
                c.copy(priced = paid.size, money = money, number = hits.size, list = list)
            }
            AskFilters.Measure.visits, AskFilters.Measure.none -> {
                // Two lattes are two, but one note about a coffee is one.
                fun many(v: AskVisit) = if (f.dishes.isEmpty()) 1 else max(1, v.dishes.filter { isDish(it.name, f) }.sumOf { it.count })
                lines(top(c.copy(number = hits.sumOf(::many)), { it.name }, ::many), { it.placeId }, ::many)
            }
        }
    }

    /** Where a visit that says nothing about the order could well have had it: a café for coffee, a bar for a cocktail. */
    private fun couldHaveHad(v: AskVisit, f: AskFilters) = f.dishes.any { d -> families.any { it.kind == v.kind && it.kind.isNotEmpty() && names(it, d) } }

    // MARK: What to order

    private fun order(f: AskFilters): AskFound {
        val there = visits.filter { f.place.isNotEmpty() && sameName(it.name, f.place) }.sortedByDescending { it.day }
        val last = there.firstOrNull() ?: return AskFound.NeverBeen
        class Score(val name: String, val points: Double, val last: String)
        val score = LinkedHashMap<String, Score>()
        for (v in there) for (d in v.dishes) {
            val k = fold(d.name); if (k.isEmpty()) continue
            val was = score[k]; score[k] = Score(was?.name ?: d.name, (was?.points ?: 0.0) + (v.rating - 3) + (if (d.isStandout) 3 else 0), maxOf(was?.last ?: "", v.day))
        }
        val list = score.values.sortedWith(compareByDescending<Score> { it.points }.thenByDescending { it.last }.thenBy { it.name })
        return AskFound.Order(last, list.filter { it.points > 0 }.take(2).map { it.name }, list.filter { it.points < 0 }.takeLast(1).map { it.name })
    }

    // MARK: Does a visit fit?

    /** Every visit that fits, the dish included. */
    fun matching(f: AskFilters, question: String) = visits.filter { fits(it, f, question, emptySet()) && (f.dishes.isEmpty() || had(it, f)) }

    private enum class Part { Dishes, Vibes }

    /** The question says something other than this. */
    private fun says(f: AskFilters, besides: Part) = f.place.isNotEmpty() || f.people.isNotEmpty() || f.where.isNotEmpty() || f.from.isNotEmpty() || f.to.isNotEmpty() || f.month > 0 || f.cuisines.isNotEmpty() ||
        (besides != Part.Dishes && f.dishes.isNotEmpty()) || (besides != Part.Vibes && f.vibes.isNotEmpty())

    private fun fits(v: AskVisit, f: AskFilters, question: String, ignoring: Set<Part>): Boolean {
        if (f.kind != "any" && v.kind != f.kind) return false
        if (f.place.isNotEmpty() && !sameName(v.name, f.place)) return false
        if (f.from.isNotEmpty() && v.day < f.from) return false
        if (f.to.isNotEmpty() && v.day > f.to) return false
        if (f.month > 0 && v.day.drop(5).take(2).toIntOrNull() != f.month) return false
        if (f.verdict == "loved" && v.rating < 4) return false
        if (f.verdict == "disliked" && v.rating > 2) return false
        if (!f.people.all { p ->
                val meant = chosen.filter { fold(it.name) == fold(p) }.ifEmpty { chosen.filter { has(it.name, p) || has(p, it.name) } }
                if (meant.isEmpty()) v.people.any { has(it, p) } || has(v.note, p) else meant.any { it.id in v.peopleIds }
            }) return false
        if (f.where.isNotEmpty() && !isIn(v, f.where, question)) return false
        if (f.cuisines.isNotEmpty() && f.cuisines.none { has(v.cuisine, it) || has(v.note, it) }) return false
        if (Part.Vibes !in ignoring && f.vibes.isNotEmpty() && f.vibes.none { w -> v.vibes.any { has(it, w) } || has(v.note, w) || has(v.moment, w) || (AskSolo.isSolo(w) && v.vibes.any(AskSolo::isSolo)) }) return false
        return true
    }

    /** The server names a place in English; what's logged is in whatever language the maps gave. */
    private fun isIn(v: AskVisit, place: String, question: String): Boolean {
        val named = listOf(v.city, v.area) + countryNames(v.country); val asked = otherNames(place) + place
        if (named.any { n -> n.isNotEmpty() && asked.any { fold(n) == fold(it) || has(n, it) } }) return true
        // Asked in the diary's own words: "en Sevilla", "w Krakowie" won't match, "Kraków" will.
        return named.any { n -> fold(n).length > 3 && has(question, n) }
    }

    private fun had(v: AskVisit, f: AskFilters) = v.dishes.any { isDish(it.name, f) } || (f.dishes + f.alsoCalled).any { has(v.note, it) }
    private fun isDish(name: String, f: AskFilters) = (f.dishes + f.alsoCalled).any { d -> has(name, d) || families.any { fam -> names(fam, d) && fam.members.any { has(name, it) } } }

    companion object {
        /** The country's name for a code, in English and in the phone's language. */
        fun countryNames(code: String): List<String> = if (code.isEmpty()) emptyList() else listOf(Locale.ENGLISH, Locale.getDefault()).map { Locale("", code.uppercase()).getDisplayCountry(it) }.filter { it.isNotEmpty() }

        /** "Café" and "cafe", "Kraków" and "krakow": the same letters. */
        fun fold(s: String): String = Normalizer.normalize(s, Normalizer.Form.NFKD).replace(marks, "").lowercase(Locale.ROOT).replace("ł", "l").split(gaps).filter { it.isNotEmpty() }.joinToString(" ")
        private val marks = Regex("\\p{Mn}+"); private val gaps = Regex("[^\\p{L}\\p{N}]+")

        /** The words are in there, each from its start: "negroni" is in "Negronis", "bar" isn't in "rhubarb". A plural finds its single. */
        fun has(text: String, words: String): Boolean {
            val hay = " " + fold(text); val w = fold(words)
            if (w.isEmpty() || hay.length <= 1) return false
            if (w.length <= 3) return " $w " in "$hay " || " ${w}s " in "$hay "
            if (" $w" in hay) return true
            for (end in listOf("es", "s")) if (w.length > 4 && w.endsWith(end) && !w.endsWith("ss") && " " + w.dropLast(end.length) in hay) return true
            // Written without a space on one side: 雲吞麺 inside a longer name. Letters like these have no word starts.
            return w.any { it.code > 0x2E80 } && w in hay
        }
        /** The same place: one name starts with, or is, the other. "Odette" is "Odette Restaurant"; "Bar" isn't "Bar Snack". */
        fun sameName(a: String, b: String): Boolean {
            val x = fold(a).removePrefix("the "); val y = fold(b).removePrefix("the ")
            if (x.isEmpty() || y.isEmpty()) return false
            if (x == y || x.replace(" ", "") == y.replace(" ", "")) return true
            val short = if (x.length < y.length) x else y; val long = if (x.length < y.length) y else x
            return short.length >= 4 && short !in generic && (" $short " in " $long ")
        }
        private val generic = setOf("cafe", "coffee", "restaurant", "pizza", "pizzeria", "ramen", "bistro", "bakery", "kitchen", "grill", "house", "sushi")

        /** Asking for "coffee" means a flat white too. */
        private class Family(val names: List<String>, val kind: String, val members: List<String>)
        private val families = listOf(
        Family(listOf("coffee", "cafe", "kawa"), "cafe", listOf("latte", "flat white", "espresso", "cappuccino", "americano", "cortado", "macchiato", "mocha", "cold brew", "v60", "pour over", "filter", "piccolo", "long black", "kopi", "affogato", "cafe", "coffee", "kawa")),
        Family(listOf("cocktail", "coctel", "koktajl", "drink"), "bar", listOf("negroni", "martini", "margarita", "old fashioned", "spritz", "mojito", "daiquiri", "manhattan", "highball", "whisky sour", "whiskey sour", "sidecar", "paloma", "gimlet", "boulevardier", "cocktail", "coctel", "gin and tonic", "g t")),
        Family(listOf("wine", "vino", "vinho", "wino"), "bar", listOf("wine", "vino", "vinho", "riesling", "pinot", "chardonnay", "malbec", "rioja", "prosecco", "champagne", "sauvignon", "syrah", "shiraz", "merlot", "cava", "chablis", "barolo")),
        Family(listOf("beer", "cerveza", "cerveja", "piwo"), "bar", listOf("beer", "pint", "lager", "ipa", "stout", "pilsner", "pale ale", "guinness", "cerveza", "piwo")),
        Family(listOf("tea", "te", "cha", "herbata"), "", listOf("tea", "matcha", "karak", "chai", "oolong", "earl grey", "hojicha")),
        Family(listOf("dessert", "postre", "sobremesa", "deser"), "", listOf("tiramisu", "cake", "gelato", "ice cream", "cheesecake", "panna cotta", "creme brulee", "brownie", "sorbet", "souffle", "pudding", "tart", "baklava", "churro")),
    
        )
        private fun names(f: Family, dish: String): Boolean { val d = fold(dish); return f.names.any { d == it || d == it + "s" } }

        /** Whose kitchen makes it. Only used to say "it may have been one of these", never as an answer. */
        private fun kitchens(dish: String): List<String> = cooks.filter { has(dish, it.first) }.flatMap { it.second }
        private val cooks: List<Pair<String, List<String>>> = listOf(
        "ramen" to listOf("japanese"), "sushi" to listOf("japanese"), "udon" to listOf("japanese"), "soba" to listOf("japanese"), "tonkatsu" to listOf("japanese"), "yakitori" to listOf("japanese"), "omakase" to listOf("japanese"), "gyoza" to listOf("japanese"),
        "pizza" to listOf("italian", "pizza"), "pasta" to listOf("italian"), "carbonara" to listOf("italian"), "risotto" to listOf("italian"), "tiramisu" to listOf("italian"), "lasagne" to listOf("italian"), "lasagna" to listOf("italian"), "gnocchi" to listOf("italian"), "burrata" to listOf("italian"),
        "hummus" to listOf("lebanese", "middle eastern", "israeli", "turkish"), "falafel" to listOf("lebanese", "middle eastern", "israeli", "egyptian"), "shawarma" to listOf("lebanese", "middle eastern"), "manakish" to listOf("lebanese", "middle eastern"), "tabbouleh" to listOf("lebanese", "middle eastern"), "kebab" to listOf("turkish", "middle eastern", "persian"),
        "taco" to listOf("mexican"), "burrito" to listOf("mexican"), "quesadilla" to listOf("mexican"), "guacamole" to listOf("mexican"), "ceviche" to listOf("peruvian"),
        "pho" to listOf("vietnamese"), "banh mi" to listOf("vietnamese"), "pad thai" to listOf("thai"), "tom yum" to listOf("thai"), "green curry" to listOf("thai"), "som tam" to listOf("thai"),
        "curry" to listOf("indian", "thai", "japanese"), "dosa" to listOf("indian"), "biryani" to listOf("indian", "pakistani"), "naan" to listOf("indian"), "butter chicken" to listOf("indian"), "tikka" to listOf("indian"),
        "dim sum" to listOf("chinese", "cantonese"), "dumpling" to listOf("chinese"), "mapo tofu" to listOf("chinese", "sichuan"), "peking duck" to listOf("chinese"), "xiao long bao" to listOf("chinese"),
        "bibimbap" to listOf("korean"), "bulgogi" to listOf("korean"), "kimchi" to listOf("korean"), "paella" to listOf("spanish"), "tapas" to listOf("spanish"), "jamon" to listOf("spanish"), "croquetas" to listOf("spanish"),
        "laksa" to listOf("malaysian", "singaporean", "peranakan"), "satay" to listOf("malaysian", "indonesian", "singaporean"), "chicken rice" to listOf("singaporean", "chinese"), "nasi lemak" to listOf("malaysian"), "rendang" to listOf("indonesian", "malaysian"),
        "steak" to listOf("steak", "argentinian"), "burger" to listOf("american", "burger"), "ribs" to listOf("barbecue", "bbq", "american"), "pierogi" to listOf("polish"), "zurek" to listOf("polish"), "pastel de nata" to listOf("portuguese"), "bacalhau" to listOf("portuguese"), "souvlaki" to listOf("greek"), "gyros" to listOf("greek"), "moussaka" to listOf("greek"),
    
        )

        /** Cities the maps name in their own language. */
        private val cityNames: List<List<String>> = listOf(
        listOf("Lisbon", "Lisboa"), listOf("Porto", "Oporto"), listOf("Warsaw", "Warszawa"), listOf("Krakow", "Kraków", "Cracow"), listOf("Wroclaw", "Wrocław"), listOf("Rome", "Roma"), listOf("Milan", "Milano"), listOf("Florence", "Firenze"),
        listOf("Venice", "Venezia"), listOf("Naples", "Napoli"), listOf("Turin", "Torino"), listOf("Munich", "München"), listOf("Cologne", "Köln"), listOf("Vienna", "Wien"), listOf("Prague", "Praha"), listOf("Copenhagen", "København"), listOf("Seville", "Sevilla"),
        listOf("San Sebastian", "Donostia"), listOf("Geneva", "Genève"), listOf("Brussels", "Bruxelles", "Brussel"), listOf("Athens", "Athina", "Αθήνα"), listOf("Gothenburg", "Göteborg"), listOf("Bucharest", "București"), listOf("Mexico City", "Ciudad de México"),
        listOf("Tokyo", "東京", "東京都"), listOf("Osaka", "大阪", "大阪市"), listOf("Kyoto", "京都", "京都市"), listOf("Seoul", "서울", "서울특별시"), listOf("Bangkok", "กรุงเทพมหานคร", "Krung Thep Maha Nakhon"), listOf("Ho Chi Minh City", "Saigon"), listOf("Taipei", "台北", "臺北市"), listOf("Dubai", "دبي"),
        listOf("New York", "New York City", "NYC", "Manhattan", "Brooklyn"), listOf("United Kingdom", "UK", "England"), listOf("United States", "USA", "America"), listOf("United Arab Emirates", "UAE"),
    
        )
        /** 東京都 is "Tokyo", for a phone that doesn't read Japanese. Null when the list hasn't got it. */
        fun english(city: String): String? = cityNames.firstOrNull { city in it }?.first()
        private fun otherNames(place: String): List<String> = cityNames.firstOrNull { l -> l.any { fold(it) == fold(place) } } ?: emptyList()
    }
}

// MARK: - A table for one

/** "Somewhere good on my own tonight", in the app's languages, read on the phone. */
object AskSolo {
    /** The tag on a visit. Chili only offers it for restaurants. */
    const val TAG = "Solo"
    private val phrases = listOf("on my own", "by myself", "alone", "table for one", "party of one", "just me tonight", "just for me", "a solas", "por mi cuenta", "mesa para uno", "mesa para una persona", "sozinho", "sozinha", "por minha conta", "mesa para um", "mesa para uma pessoa", "samotnie", "w pojedynke", "dla jednej osoby", "zjesc sam", "zjesc sama", "ide sam", "ide sama", "pojsc sam", "pojsc sama", "jestem sam", "jestem sama")
    /** "Solo dinner" and "cenar solo en Madrid" are alone. "Solo cafés cerca" only wants cafés. */
    private val after = setOf("dinner", "dinners", "lunch", "breakfast", "brunch", "coffee", "drink", "drinks", "meal", "meals", "dining", "diner", "night", "tonight", "today", "table", "date", "spot", "trip", "in", "near", "esta", "hoy", "manana")
    private val before = setOf("comer", "cenar", "desayunar", "almorzar", "ir", "voy", "salir", "salgo", "estoy", "como", "ceno", "tomar", "beber", "eat", "eating", "dine", "dining", "go", "going", "went", "good", "travelling", "traveling")

    fun asks(question: String): Boolean {
        val flat = AskDiary.fold(question); if (phrases.any { " $it " in " $flat " }) return true
        val words = flat.split(" ").filter { it.isNotEmpty() }
        return words.indices.any { i -> (words[i] == "solo" || words[i] == "sola") && (i == words.size - 1 || words[i + 1] in after || i > 0 && words[i - 1] in before) }
    }
    fun isSolo(vibe: String) = asks(vibe)

    /** Somewhere of theirs to send them back to. [times]: visits there tagged Solo, and whether every one of them was loved. */
    data class Mine(val visit: AskVisit, val times: Int, val allLoved: Boolean)

    /** Where they've gone alone and loved it, else a place they love. */
    fun mine(d: AskDiary, f: AskFilters, question: String): Mine? {
        // Nothing they've logged can answer for a diet, and somewhere new isn't somewhere they've been.
        if (f.isNew || f.price != "any" || f.diets.isNotEmpty()) return null
        val g = f.copy(intent = AskFilters.Intent.memory, vibes = f.vibes.filterNot(::isSolo), verdict = "any", party = 0, from = "", to = "", month = 0, people = emptyList())
        return d.matching(g, question).map { it.placeId }.toSet().mapNotNull { id ->
            // Every visit to the place counts, not only the ones that match: the last verdict is the one that stands.
            val every = d.visits.filter { it.placeId == id }; val last = every.maxWith(compareBy({ it.day }, { it.id })); if (last.rating < 4) return@mapNotNull null
            val solo = every.filter { v -> v.vibes.any(::isSolo) }; Mine(last, solo.size, solo.all { it.rating >= 4 })
        }.sortedWith(compareByDescending<Mine> { it.times > 0 }.thenByDescending { it.visit.rating }.thenByDescending { it.times }.thenByDescending { it.visit.day }.thenBy { it.visit.id }).firstOrNull()
    }
}

// MARK: - When the server can't be asked

/**
 * Offline, or the month's AI allowance is spent: the simplest reading of the words, on the phone. It only has to pick the right road;
 * HistorySearch then matches the words themselves.
 */
object AskGuess {
    private fun names(q: String, words: List<String>) = words.any { AskDiary.has(q, it) }
    /** It's plainly about something they already did. */
    fun remembers(q: String) = names(q, listOf("last", "that", "did", "had", "was", "were", "went", "remember", "pasado", "aquel", "ese", "passado", "aquele", "ostatnio", "tamten"))
    private val dinner = listOf("dinner", "lunch", "supper", "cena", "cenar", "almuerzo", "almorzar", "comida", "jantar", "almoco", "almocar", "kolacja", "kolacje", "obiad")
    private val partner = listOf("my wife", "my husband", "my partner", "my girlfriend", "my boyfriend", "mi mujer", "mi marido", "mi esposa", "mi esposo", "mi pareja", "mi novia", "mi novio", "minha mulher", "meu marido", "minha esposa", "minha namorada", "meu namorado", "o meu marido", "a minha mulher", "moja zona", "z zona", "z mezem", "z partnerem", "z partnerka")
    /** Going out, with nothing that says it's a memory: "dinner", "drinks with Sam". Somewhere to go when nothing logged fits. */
    fun isOuting(q: String) = !remembers(q) && names(q, dinner + listOf("breakfast", "brunch", "drinks", "coffee", "date", "eat", "food", "hungry", "birthday", "anniversary", "new year", "desayuno", "copas", "cafe", "cita", "comer", "cumpleanos", "aniversario", "nochevieja", "cafe da manha", "pequeno-almoco", "bebidas", "encontro", "aniversário", "ano novo", "réveillon", "sniadanie", "drinki", "kawa", "kawe", "randka", "randke", "urodziny", "rocznica", "rocznice", "sylwester", "sylwestra"))
    /** "With my wife", right after places to go: the same outing, with company. */
    fun isCompany(q: String): Boolean { val w = AskDiary.fold(q).split(" "); return w.size <= 6 && w.first() in listOf("with", "for", "con", "para", "com", "z", "ze", "dla") && !remembers(q) }
    const val NEW_YEAR = "New Year's Eve dinner"
    fun party(q: String) = if (names(q, partner)) 2 else 0

    /** "Hi", "thanks" and the like: the whole message, not a word in it. */
    fun isHello(q: String) = AskDiary.fold(q) in listOf("hi", "hello", "hey", "hiya", "hi chili", "hello chili", "hey chili", "good morning", "good evening", "good afternoon", "hola", "buenas", "buenos dias", "ola", "bom dia", "boa noite", "oi", "czesc", "hej", "dzien dobry")
    fun isThanks(q: String) = AskDiary.fold(q) in listOf("thanks", "thank you", "thank you so much", "thanks a lot", "thx", "ty", "cheers", "great", "perfect", "nice", "ok", "okay", "cool", "gracias", "muchas gracias", "obrigado", "obrigada", "dzieki", "dziekuje")

    fun intent(question: String): AskFilters.Intent {
        fun says(vararg words: String) = names(question, words.toList())
        return when {
            isHello(question) || isThanks(question) -> AskFilters.Intent.chat
            says("allergy", "allergic", "allergies", "safe for", "coeliac", "celiac", "pregnant", "alergia", "alérgico", "alérgica", "celíaco", "embarazada", "grávida", "alergię", "uczulenie", "ciąża") -> AskFilters.Intent.safety
            says("how many", "how much", "how often", "cuántos", "cuántas", "cuánto", "quantos", "quantas", "quanto", "ile") -> AskFilters.Intent.count
            remembers(question) -> AskFilters.Intent.memory
            says("who", "quién", "quem", "kto") -> AskFilters.Intent.friends
            says("where", "need", "want", "looking for", "place to", "place for", "recommend", "suggest", "craving", "hungry", "necesito", "quiero", "busco", "recomienda", "recomiendame", "preciso", "quero", "procuro", "recomenda", "potrzebuje", "chce", "szukam", "polec", "near me", "nearby", "best", "somewhere", "tonight", "dónde", "cerca", "mejor", "algún sitio", "onde", "algum lugar", "gdzieś", "perto", "melhor", "gdzie", "blisko", "najlepszy", "najlepsza") -> AskFilters.Intent.places
            else -> AskFilters.Intent.memory
        }
    }

    /** Somewhere to go, as far as the words say it by themselves: the city, a café or a bar, and the dish. */
    fun places(question: String): AskFilters {
        // What it's for, as far as the words say: enough that a dinner never gets a café.
        val occasion = if (names(question, listOf("new year", "new years", "nochevieja", "ano novo", "reveillon", "passagem de ano", "sylwester", "sylwestra"))) NEW_YEAR else if (names(question, listOf("birthday", "cumpleanos", "urodziny"))) "birthday" else if (names(question, listOf("anniversary", "rocznica", "rocznice"))) "anniversary" else null
        val words = TripCities.fold(question).split(" ").filter { it.isNotEmpty() }
        val dish = words.firstOrNull { it in listOf("ramen", "sushi", "pizza", "pasta", "burger", "burgers", "taco", "tacos", "curry", "laksa", "pho", "noodles", "falafel", "shawarma", "hummus", "paella", "gelato", "tiramisu", "croissant", "croissants", "matcha") }
        var kind = "any"
        if (dish == null) { if (words.any { it in listOf("coffee", "cafe", "cafes", "kawa", "kawe", "kawiarnia", "kawiarnie") }) kind = "cafe" else if (words.any { it in listOf("bar", "bars", "bares", "cocktail", "cocktails", "coctel", "cocteles", "drinks", "copas", "drinki", "koktajle") }) kind = "bar" else if (names(question, dinner)) kind = "restaurant" }
        return AskFilters(intent = AskFilters.Intent.places, where = city(question), party = party(question), occasion = occasion, dishes = listOfNotNull(dish), kind = kind)
    }

    private val into = setOf("in", "en", "em", "w", "we", "around", "near", "cerca", "perto", "kolo")
    private val cuts = Regex("[^\\p{L}\\p{N}'-]+")
    /**
     * The city or country they named, or "" when it's wherever they are. Without it "Where should I eat in Rome" was answered with places
     * around the person asking.
     */
    fun city(question: String): String {
        val words = question.split(cuts).filter { it.isNotEmpty() }
        // One Chili knows, wherever it stands. "Nice" and "Bath" only after "in": "somewhere nice" isn't a city.
        val folded = words.map(TripCities::fold)
        // Cut the very way find cuts it, as its places in the sentence are looked up here.
        val flat = TripCities.fold(question).split(" ").filter { it.isNotEmpty() }
        val here = listOf("near me", "near here", "nearby", "around here", "around me", "cerca de mi", "cerca de aqui", "aqui cerca", "perto de mim", "aqui perto", "blisko mnie", "w poblizu", "niedaleko").any { " $it " in " ${flat.joinToString(" ")} " }
        val hits = TripCities.find(question)
        (hits.lastOrNull { it.start > 0 && flat.getOrNull(it.start - 1) in into } ?: if (here) null else hits.lastOrNull { it.sure })?.let { return it.city.name }
        for (i in 0 until words.size - 1) if (folded[i] in into) {
            // "In Italy": which city is asked next.
            for (n in min(3, words.size - i - 1) downTo 1) {
                val said = words.subList(i + 1, i + 1 + n).joinToString(" ")
                val c = TripAsk.countryIn(said) ?: continue
                if (TripAsk.countryIn(words[i + 1]) != null || n > 1) return Locale("", c).getDisplayCountry(Locale.ENGLISH).ifEmpty { said }
            }
            // A town it doesn't know, written as a name: "in Hallstatt".
            val name = words.drop(i + 1).takeWhile { it.first().isUpperCase() && it.length > 1 && TripCities.fold(it) !in days }
            if (name.isNotEmpty()) return name.joinToString(" ")
        }
        return ""
    }
    private val days = setOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "christmas", "ramadan", "easter")
}
