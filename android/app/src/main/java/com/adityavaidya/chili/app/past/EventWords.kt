package com.adityavaidya.chili.app.past

import com.adityavaidya.chili.app.trips.TripCalendar
import java.time.Instant
import java.time.ZoneId

/**
 * What a calendar entry says it was, with nothing of the phone's in it (EventWords.swift).
 *
 * "Study Corp Finance @ library" became a meal at a restaurant called The Library, because the only question asked was
 * whether some restaurant has that name. An entry is read in this order:
 *  1. What were you doing? The words before "at" or "@". A meal or a drink is a yes, whatever else is said ("Client dinner").
 *  2. Studying, the gym, a flight, the dentist, the cinema: never a visit, wherever it was. Only a booking site's link says otherwise.
 *  3. A meeting or an interview: a visit only when its place was picked on a map, because people do meet in cafés.
 *  4. A plain word for a room ("library", "office", "home") isn't a restaurant's name. "Dinner at The Library" is.
 */
object EventWords {
    enum class Doing { meal, meeting, errand, unsaid }

    private val meals = setOf(
        "breakfast", "brunch", "lunch", "lunches", "luncheon", "dinner", "dinners", "supper", "meal", "drinks", "drink", "cocktails", "cocktail", "aperitif", "aperitivo",
        "beer", "beers", "pint", "pints", "wine", "coffee", "coffees", "tea", "dessert", "bbq", "buffet", "omakase", "tapas", "sushi", "ramen", "pizza", "iftar", "suhoor", "sehri",
        "desayuno", "almuerzo", "comida", "cena", "copas", "cerveza", "cervezas", "almoco", "jantar", "cerveja", "sniadanie", "obiad", "kolacja", "kawa", "piwo", "drinki", "colazione", "pranzo",
    )
    /** Getting food ready, or paying for it, isn't going out for it. */
    private val chores = listOf("cook", "cooking", "prep", "preparation", "make", "buy", "order", "pay", "plan", "deliver", "delivery", "machine", "leftovers")

    private val errands = listOf(
        // Learning
        "study", "studying", "reading", "read", "tuition", "practice", "rehearsal", "recital", "hackathon", "podcast", "revision", "revise", "homework", "coursework", "assignment", "assignments", "lecture", "lectures", "seminar", "tutorial", "tutoring", "tutor", "class", "classes", "lesson",
        "lessons", "exam", "exams", "midterm", "midterms", "finals", "quiz", "thesis", "dissertation", "group project", "webinar", "workshop", "training", "orientation", "graduation",
        "estudiar", "clase", "clases", "examen", "estudar", "aula", "exame", "nauka", "zajecia", "egzamin", "wyklad", "lezione", "esame",
        // Moving
        "gym", "pt session", "training session", "workout", "dance", "yoga", "pilates", "crossfit", "hyrox", "spin class", "run", "running", "parkrun", "marathon", "swim", "swimming", "tennis", "padel", "pickleball", "football", "soccer", "basketball",
        "cricket", "golf", "badminton", "squash", "boxing", "climbing", "hike", "gimnasio", "academia", "silownia", "trening", "palestra",
        // Health and looks
        "dentist", "doctor", "doctors", "gp", "physio", "physiotherapy", "clinic", "hospital", "checkup", "check up", "vaccine", "vaccination", "blood test", "mri", "therapy", "therapist", "optician", "vet",
        "massage", "haircut", "hair cut", "barber", "hairdresser", "salon", "nails", "manicure", "facial", "dentista", "medico", "peluqueria", "cabeleireiro", "lekarz", "dentysta", "fryzjer", "parrucchiere",
        // Getting about
        "flight", "flights", "fly", "flying", "boarding", "check in", "checkin", "check out", "checkout", "train to", "bus to", "taxi", "uber", "airport", "pick up", "pickup", "drop off", "dropoff", "visa", "passport",
        "vuelo", "voo", "volo", "wylot",
        // Out, but not to eat
        "movie", "cinema", "film", "concert", "theatre", "theater", "musical", "museum", "church", "mass", "mosque", "prayer", "prayers", "funeral", "cine", "kino",
        // Life
        "groceries", "grocery", "laundry", "cleaning", "cleaner", "rent", "rent due", "bill due", "renew", "renewal", "viewing", "movers", "moving", "dry cleaning", "repair", "repairs", "plumber", "electrician", "maintenance",
        "car service", "bank", "errands", "delivery", "parents evening", "school run",
        // Work with no table in it
        "call", "conference", "career fair", "offsite", "presentation", "deadline", "shift", "standup", "stand up", "all hands", "town hall", "townhall", "sprint", "retro", "demo", "zoom",
    )
    private val meetings = listOf(
        "meeting", "meetings", "mtg", "sync", "interview", "review", "kickoff", "kick off", "networking", "discussion", "1 1", "121", "one on one", "office hours", "appointment", "viewings",
        "reuniao", "entrevista", "spotkanie", "riunione", "lunch and learn", "lunch learn",
    )
    /** Bars and restaurants whose names sound like something else. */
    private val names = listOf("flight club", "the gym kitchen", "swingers crazy golf", "the exam room")
    /** A room or a building, and which one isn't said. */
    private val rooms = setOf(
        "library", "gym", "office", "home", "house", "school", "college", "university", "uni", "campus", "classroom", "class", "studio", "lab", "work", "hotel", "airport", "station", "hospital", "clinic", "church",
        "mosque", "temple", "park", "beach", "pool", "mall", "cinema", "theatre", "theater", "museum", "bank", "salon", "club", "clubhouse", "lobby", "reception", "canteen", "kitchen", "garden", "terrace", "rooftop",
        "mine", "yours", "ours", "town", "city", "downtown", "tbc", "tbd", "biblioteca", "casa", "oficina", "escritorio", "escuela", "escola", "biblioteka", "dom", "biuro", "szkola", "ufficio", "scuola",
    )
    /** "a cafe", "wine bar": a kind of place, and which one isn't said. */
    private val kinds = setOf("cafe", "caffe", "coffee", "shop", "restaurant", "restaurante", "ristorante", "bar", "pub", "bistro", "bakery", "wine", "cocktail", "hawker", "centre", "center", "food", "court", "place")

    /** Lower case, no accents, one space between words, one at each end. */
    private fun plain(s: String) = " " + NameMatch.words(s.replace("ł", "l").replace("Ł", "l")).joinToString(" ") + " "
    private fun has(text: String, any: List<String>) = any.any { " $it " in text }

    private val atPart = Regex("""(\s@\s?|@|\sat\s)(?!.*(@|\sat\s))""", RegexOption.IGNORE_CASE)
    /** The part that says what you were doing: "Study Corp Finance @ library" is "Study Corp Finance". */
    fun activity(title: String): String = atPart.find(title)?.let { title.take(it.range.first) } ?: title

    /** "Reservation: The Study" says a table, then its name. */
    private val table = Regex("""^\s*(reservation|table|booking)\s*[:\-]\s*\S|^\s*table (at|for)\b|\bfor \d{1,2}( people| pax)?\s*$|\b\d{1,2} ?(pax|covers)\b""", RegexOption.IGNORE_CASE)
    private fun isTable(title: String) = table.containsMatchIn(title)

    fun doing(title: String?): Doing {
        if (title.isNullOrEmpty()) return Doing.unsaid
        var t = plain(activity(title))
        for (n in names) t = t.replace(" $n ", " ")
        if (has(t, listOf("lunch and learn", "lunch learn"))) return Doing.meeting
        if (t.split(' ').any { it in meals }) return if (has(t, chores)) Doing.errand else Doing.meal
        // "Booking: Haircut" books a haircut, not a table.
        val c = title.indexOf(':'); if (c >= 0 && plain(title.substring(c + 1)).trim() in errands) return Doing.errand
        if (has(t, errands)) return if (isTable(title) && !has(t, listOf("flight", "flights", "vuelo", "voo", "volo", "airport", "class", "taxi"))) Doing.unsaid else Doing.errand
        return if (has(t, meetings) && !isTable(title)) Doing.meeting else Doing.unsaid
    }

    private val capitalThe = Regex("""^(The|the) \p{Lu}""")
    private val numbered = setOf("room", "level", "floor", "gate", "terminal", "block", "seat", "building")
    private val small = setOf("the", "my", "our", "a", "in", "at")
    /** "library", "the office", "Meeting room 4": somewhere, but not a name. "The Library" with capitals is one, after a meal. */
    fun isRoom(whole: String, after: Doing): Boolean {
        // "Library, Main Street" is still only a library.
        val said = whole.split(',').firstOrNull { it.isNotEmpty() } ?: whole
        val w = NameMatch.words(said).filter { it !in small }
        if (w.isEmpty()) return true
        if (w.size <= 4 && w.any { it in numbered } && w.any { it.first().isDigit() } || w.last() == "room") return true
        if (!(w.size == 1 && w[0] in rooms || w.all { it in kinds })) return false
        return !(capitalThe.containsMatchIn(said.trim()) && after == Doing.meal)
    }

    /**
     * The meal the title names, as a place in Experience.moments: 0 breakfast, 1 brunch, 2 lunch, 3 afternoon, 4 dinner.
     * null when it names none, or two ("Lunch or dinner?"). [place] is where it was: "Breakfast Club, 8pm" doesn't name a meal.
     */
    fun meal(title: String?, place: String = ""): Int? {
        if (title.isNullOrEmpty()) return null
        var t = plain(activity(title))
        val name = NameMatch.words(place).filter { it != "the" }.joinToString(" ")
        if (name.isNotEmpty()) t = t.replace(" $name ", " ")
        val said = HashSet<Int>()
        for ((words, slot) in listOf(listOf("pequeno almoco", "cafe da manha") to 0, listOf("afternoon tea", "high tea") to 3))
            for (w in words) if (" $w " in t) { said += slot; t = t.replace(" $w ", " ") }
        for ((words, slot) in listOf(listOf("breakfast", "desayuno", "sniadanie", "colazione") to 0, listOf("brunch") to 1, listOf("lunch", "luncheon", "almuerzo", "comida", "almoco", "obiad", "pranzo") to 2,
            listOf("dinner", "supper", "cena", "jantar", "kolacja") to 4)) if (has(t, words)) said += slot
        return said.singleOrNull()
    }

    /** What an entry says, copied out of the calendar. [location]: the first line of it. [pinned]: its place was picked on a map. [link]: any links it carries. */
    class Entry(val title: String? = null, val location: String = "", val pinned: Boolean = false, val notes: String? = null, val link: String = "")
    data class Name(val name: String, val isLocation: Boolean)

    /** The names worth looking up, most likely first. None: it wasn't somewhere to eat or drink, or it doesn't say where. [isSomebody]: "Dinner Ben" is who, not where. */
    fun names(e: Entry, isSomebody: (String) -> Boolean = { false }): List<Name> {
        val what = doing(e.title); val out = ArrayList<Name>()
        fun add(n: String, location: Boolean = false) { if (out.none { it.name.equals(n, true) }) out += Name(n, location) }
        fun sites() = PlainBooking.names(null, "${e.link} ${e.notes ?: ""}").forEach { add(it) }
        when (what) {
            Doing.errand -> sites()
            Doing.meeting -> { if (e.pinned && !isRoom(e.location, what)) add(e.location, true); sites() }
            Doing.meal, Doing.unsaid -> {
                val tidy = TripCalendar.placeInTitle(e.title)
                if (tidy != null && !isRoom(tidy, what)) add(tidy)
                if (e.location.isNotEmpty() && !isRoom(e.location, what)) add(e.location, true)
                // Less tidy ones: "Zuma 8pm", then what a booking site wrote in the notes or the link.
                if (tidy == null) PlainBooking.name(e.title)?.let { if (!isSomebody(it) && !isRoom(it, what)) add(it) }
                PlainBooking.names(e.notes, e.link).filter { !isRoom(it, what) }.forEach { add(it) }
            }
        }
        return out
    }

    private val universal = setOf("UTC", "GMT", "Etc/UTC", "Etc/GMT", "GMT+0000")
    /**
     * The time as it was written, on this phone's clock. Lunch at 12:30 in Singapore is 8:30 on a phone in Dubai, and a late dinner in
     * New York is the next day: both kept the wrong meal or the wrong day. An entry sent in universal time doesn't say where it was.
     */
    fun asWritten(date: Instant, zone: String?, here: ZoneId = ZoneId.systemDefault()): Instant {
        if (zone == null || zone in universal) return date
        val there = runCatching { ZoneId.of(zone) }.getOrNull() ?: return date
        if (there.rules.getOffset(date) == here.rules.getOffset(date)) return date
        return date.atZone(there).toLocalDateTime().atZone(here).toInstant()
    }
}
