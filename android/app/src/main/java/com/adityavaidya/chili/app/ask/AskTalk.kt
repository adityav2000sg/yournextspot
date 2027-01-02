package com.adityavaidya.chili.app.ask

import android.location.Geocoder
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.canAsk
import com.adityavaidya.chili.app.passport.GuideProgress
import com.adityavaidya.chili.app.past.PastMap
import com.adityavaidya.chili.app.tables.*
import com.adityavaidya.chili.app.trips.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.app.ask.AskFilters.Intent
import com.adityavaidya.chili.app.ask.AskFilters.Measure
import java.time.LocalDate
import kotlin.math.max
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable

/*
 * Ask Chili: from a question to what's on screen (AskTalk.swift).
 *
 * The server turns the question into filters. The answer comes from your visits, your friends' and real votes (AskAnswers.kt, /ask/places).
 * Claude chooses which of Chili's places suit what was said and writes a line to go with them, or a word back to a hello; it can never add
 * a place. Everything else is Chili's own words.
 *
 * It's a conversation: `turns` is everything said. Only what they typed and the names Chili suggested are ever sent back, never an answer
 * about their own visits.
 */

/** A place to go, with whose vote it is (server/src/routes/ask.ts). [votes]: strongest first, never empty. */
@Serializable
data class AskSpot(val name: String, val kind: String, val place: PlaceDTO? = null, val hint: Spot? = null, val votes: List<Vote> = emptyList(), val been: Boolean = false, val priceKnown: Boolean = false) {
    @Serializable data class Vote(val kind: String, val line: String, val source: String? = null, val url: String? = null)
    @Serializable data class Spot(val lat: Double? = null, val lng: Double? = null)
    val vote: Vote get() = votes.firstOrNull() ?: Vote("", "")
    /** A list it's on, when a friend's word comes first: both are worth knowing. */
    val listed: String? get() = votes.drop(1).firstOrNull { it.kind == "guide" }?.line
}

/** Everything the screen needs for one answer. */
data class AskReply(
    val pose: AskPose, val title: String, val lines: List<String> = emptyList(),
    /** The visit whose photo is the answer. */
    val visit: Visit? = null,
    /** "Was it one of these?", "Which night?" */
    val choices: List<Visit> = emptyList(),
    /** Said above the picks: whether they or their friends have been, and whose votes these are. */
    val before: String? = null,
    /** Somewhere to go, best first. */
    val picks: List<Pick> = emptyList(), val faces: List<Face> = emptyList(),
    /** Where a number comes from, or everywhere that fits: all of them, most first. */
    val rows: List<Row> = emptyList(),
    /** One main thing to do, and its words. */
    val action: Pair<Do, String>? = null,
    /** What they might ask next, sent as they are. */
    val more: List<String> = emptyList(),
    /** It really answered something, so it can count towards the free three. Finding nothing never counts. */
    val counts: Boolean = false,
    /** Something they asked for that Ask can't vouch for. */
    val cautious: Boolean = false,
    /** These fit what was asked. Otherwise they're a guess, and "Neither" is an answer too. */
    val isSure: Boolean = false,
    /** A table on its way. Its own words are on it, and it changes in place. */
    val table: TableTalk? = null,
    /** "Which one?": places to book, or tables they have. */
    val options: List<Option> = emptyList(),
    /** Only talk, or a question back: said in everyday size, not as a headline. */
    val isTalk: Boolean = false,
) {
    sealed interface Do {
        data class OpenVisit(val id: String) : Do; data object AddPlace : Do; data object SignIn : Do; data class Plan(val sentence: String) : Do; data class TryCity(val city: String, val country: String) : Do
    }
    data class Pick(val spot: AskSpot, val place: Place) { val id get() = place.id; val onMaps: Boolean get() = place.lat != 0.0 || place.lng != 0.0 }
    /** One of the places (or cities) an answer about their own visits is made of. */
    data class Row(val id: String, val title: String, val line: String, val place: Place? = null, val visitId: String? = null)
    data class Face(val friend: Friend, val count: Int)
    data class Option(val id: String, val label: String, val line: String, val place: Place? = null, val table: BookedTable? = null)
}

internal fun AskForm(e: Experience): AskForm = when (e) { Experience.Coffee -> AskForm.Cup; Experience.Bar -> AskForm.Coupe; Experience.Restaurant -> AskForm.Fork }

internal fun AskVisit(v: Visit, friends: List<Friend>): AskVisit {
    val names = friends.filter { it.id in v.withIds }.map { it.name }
    // A name typed by hand is a friend's only when it can be nobody else's.
    val typed = v.with.mapNotNull { w -> val f = AskDiary.fold(w); friends.filter { AskDiary.fold(it.name) == f || AskDiary.fold(FirstName.of(it.name)) == f }.singleOrNull()?.id }
    return AskVisit(v.id, v.place.id, v.place.name, if (v.place.experience == Experience.Coffee) "cafe" else v.place.experience.raw, v.place.realCuisine ?: "", v.place.area, v.place.cityKey, v.place.country, v.day ?: Visit.dayKey(v.visitDate),
        v.rating.raw, v.orderItems.map { AskVisit.Dish(it.name, it.qty, it.star) }, (v.withIds + typed).toSet(), v.note, v.with + names, v.vibes + v.vibes.map(::loc), v.moment, v.photoFiles.isNotEmpty(),
        v.answer("cost")?.let(Money::parse)?.let { AskVisit.Paid(it.first, it.second) })
}

class AskTalk {
    /** `Consent`: a first question is waiting for a yes or a no to Claude reading it. */
    sealed interface Stage { data object Resting : Stage; data object Consent : Stage; data class Looking(val steps: List<String>) : Stage; data class Answered(val reply: AskReply) : Stage }
    private var staged by mutableStateOf<Stage>(Stage.Resting)
    var stage: Stage get() = staged; set(v) { staged = v; keep() }
    val reply: AskReply? get() = (stage as? Stage.Answered)?.reply
    var question by mutableStateOf("")
    /** Everything said so far, oldest first. The last one is on screen as `stage` has it. */
    data class Turn(val id: Int, val question: String, val reply: AskReply? = null,
                    /** They wrote it themselves, so it may be sent along with what they say next. */ val isTyped: Boolean = true,
                    /** Shown in full, not held behind Pro. */ val isOpen: Boolean = false)
    var turns by mutableStateOf<List<Turn>>(emptyList()); private set
    /** One of the free three has gone on this conversation: the rest of it is part of that one, until a new one starts. */
    var isPaid by mutableStateOf(false)
    /** A conversation is one of the free three, however many answers are in it. */
    fun mayAsk(q: String): Boolean = isPaid || Pro.canAsk(q)
    private fun last(change: (Turn) -> Turn) { if (turns.isNotEmpty()) turns = turns.dropLast(1) + change(turns.last()) }
    private fun keep() {
        val r = reply ?: return
        if (turns.isEmpty()) turns = listOf(Turn(run, question, isTyped = false))
        last { it.copy(reply = r) }
    }
    /** The answer on screen was let through. */
    fun opened() = last { it.copy(isOpen = true) }
    private fun begin(q: String) {
        // Asked again after the yes to Claude, it's still the same message.
        if (turns.isNotEmpty() && turns.last().reply == null) turns = turns.dropLast(1)
        turns = turns + Turn(run, q)
    }

    /** Their own words in this conversation, and the places suggested in it: what a follow-up is understood by. A place out of their own diary is never in it. */
    private fun said(besidesLast: Boolean): List<String> {
        if (!AskConsent.isYes) return emptyList()
        val all = turns.filter { it.isTyped }.map { it.question }
        return if (besidesLast) all.dropLast(1).takeLast(5) else all.takeLast(6)
    }
    private fun suggested(r: AskReply?) = r?.picks?.filter { it.spot.vote.kind != "own" }?.map { it.spot.name.take(120) } ?: emptyList()
    /** The places "the second one" can mean: the last ones, even with a thank you in between. */
    private val lastSuggested: List<String> get() = turns.dropLast(1).takeLast(3).reversed().map { suggested(it.reply) }.firstOrNull { it.isNotEmpty() } ?: emptyList()
    private val suggested: List<String> get() = turns.flatMap { suggested(it.reply) }.takeLast(60)
    /** Every place suggested in this conversation that they got to see and that suits what they're after now. */
    private val shown: List<AskReply.Pick> get() = turns.filter { it.isOpen }.flatMap { it.reply?.picks ?: emptyList() }.filter { it.spot.vote.kind != "own" && asked?.suits(it.spot.kind) != false }.distinctBy { it.id }

    /** Goes up when an answer lands. */
    var turn by mutableIntStateOf(0)
    private var last: AskFilters? = null
    /** What the answer on screen was asked with, understood or guessed. */
    var asked: AskFilters? = null
    var run = 0
    /** A booking that asked "which place?" or "which one?": what it already knows. */
    internal var halfTable: BookingNote? = null
    /** The answer that was on screen when this question was asked, for "book it" and "make it 8". */
    var before: AskReply? = null; private set
    /** The table that question was asked with. */
    val lastTable: TableWant? get() = last?.takeIf { it.intent == Intent.book }?.let { TableWant(TableWant.day(it.from), it.time?.let(TableWant::minutes), it.party) }
    /** "Make me a food trip", and it asked where: what they say next is the rest of that sentence. */
    private var halfTrip: String? = null
    /** "Book a table", with places on screen: one of those, unless this message asks for something else. */
    fun meansThose(f: AskFilters): Boolean {
        val was = asked?.takeIf { it.intent == Intent.places } ?: return false
        if (before?.picks.isNullOrEmpty()) return false
        fun same(a: String, b: String) = a.isEmpty() || AskDiary.fold(a) == AskDiary.fold(b)
        return f.dishes == was.dishes && f.cuisines == was.cuisines && f.vibes == was.vibes && same(f.where, was.where) && same(f.occasion ?: "", was.occasion ?: "") && (f.kind == "any" || f.kind == was.kind)
    }
    /** Friends they picked by hand in this question. */
    private var chosen: List<Friend> = emptyList()

    /** "New": forget the question before. */
    fun clear() { run += 1; isPaid = false; last = null; asked = null; halfTrip = null; halfTable = null; before = null; question = ""; turns = emptyList(); stage = Stage.Resting }

    suspend fun ask(raw: String, friends: List<Friend> = emptyList()) {
        val q = raw.trim().take(300)
        if (q.isEmpty()) return
        // "Try again" under an answer that didn't come: the same message, not a new one.
        reply?.let { r -> if (q == again && again in r.more && turns.isNotEmpty()) { val t = turns.last(); turns = turns.dropLast(1); stage = Stage.Resting; return ask(t.question, chosen) } }
        run += 1
        val me = run; val started = System.currentTimeMillis()
        // Kept through the yes to Claude: asking again right after must not lose it.
        val on = reply
        if (on != null) { if (!on.isTalk && again !in on.more) before = on } else if (stage == Stage.Resting && turns.isEmpty()) before = null
        question = q; chosen = friends
        begin(q)
        // Offline there's nothing to send, so nothing to ask about yet.
        if (AskConsent.said == null && canSend) { stage = Stage.Consent; return }
        // The two ways on when a list has run out. Chili wrote these words, so there's nothing to work out.
        if (q == those && shown.isNotEmpty()) { stage = Stage.Answered(AskReply(AskPose.Holding(AskForm.Pin), q, before = L("Here's everything I suggested, first to last."), picks = shown)); turn += 1; return }
        stage = Stage.Looking(listOf(L("Reading that")))
        val was = asked
        val understood = if (q == anyPrice && was?.intent == Intent.places) was.copy(price = "any", isNew = false) else understand(q, last, said(true), lastSuggested)
        if (me != run) return
        var f = understood ?: AskFilters()
        val today = TripDay.today
        // A day, an hour or a number they plainly said is never lost, whoever read the rest.
        if (understood?.intent == Intent.book && f.booking != "show") BookingAsk.read(q, today)?.want?.let { b ->
            val d = b.day
            if (f.from.isEmpty() && d != null) f = f.copy(from = d.toString(), to = d.toString())
            if (f.time.isNullOrEmpty()) f = f.copy(time = b.clock)
            if (f.party == 0) f = f.copy(party = b.party)
        }
        if (understood == null) {
            f = f.copy(intent = if (TripRules.isTrip(q)) Intent.trip else AskGuess.intent(q))
            // An allergy wins over everything, a booking over the rest.
            if (f.intent != Intent.safety && Tables.isOn) BookingAsk.read(q, today)?.let { f = filters(it, AskGuess.places(q)) }
            if (f.intent == Intent.places) f = AskGuess.places(q)
            if (f.intent == Intent.friends) f = f.copy(where = AskGuess.city(q))
            // The ones offered under picks mean the ones on screen, tapped or typed, and so does "with my wife".
            fun says(s: String) = AskDiary.fold(q) == AskDiary.fold(s)
            if (was?.intent == Intent.places) f = when {
                says(L("Cheaper")) -> was.copy(price = "cheap"); says(L("Somewhere new")) -> was.copy(isNew = true); says(L("Something else")) -> was
                AskGuess.isCompany(q) && f.intent == Intent.memory -> was.copy(party = AskGuess.party(q)); else -> f
            }
        }
        // "Dinner with Priya" is a visit when there's one that fits, and otherwise somewhere to go.
        if (understood == null && f.intent == Intent.memory && AskGuess.isOuting(q) && HistorySearch.find(q).isEmpty()) f = AskGuess.places(q)
        // "On my own" is read here: it's about them, so the answer starts from their own places.
        if (AskSolo.asks(q)) { if (f.intent == Intent.places) f = f.copy(party = 1) else if (f.intent == Intent.memory && f.vibes.none(AskSolo::isSolo)) f = f.copy(vibes = f.vibes + AskSolo.TAG) }
        // "Zuma", after "Where shall I book?", and "make it 8" while a table is on screen.
        // Only a name, right after Chili asked where, is where: whatever the server made of the name on its own.
        fun words(s: String) = s.split(" ").count { it.isNotEmpty() }
        val named = halfTable != null && f.intent != Intent.book && AskDiary.sameName(f.place, q) && words(q) <= words(f.place) + 1
        if (Tables.isOn && (understood == null || named)) f = heard(q, f)
        val rest = halfTrip; halfTrip = null
        var said = q
        // The other half of a trip, or a word about the one they have.
        if (rest != null && TripAsk.read(q, today).hasPlace) { f = f.copy(intent = Intent.trip); said = "$rest $q" }
        else if (BuiltTrips.next != null && TripRules.isChange(q)) f = f.copy(intent = Intent.trip)
        val steps = steps(f)
        stage = Stage.Looking(steps)
        var r = answer(f, said, understood == null)
        // Searching your own diary by a place's name is free, as it always was.
        val v = r.visit ?: r.choices.firstOrNull()
        if (r.counts && f.intent == Intent.memory && v != null && (f.place.isNotEmpty() && f.dishes.isEmpty() && f.people.isEmpty() || AskDiary.sameName(v.place.name, q))) r = r.copy(counts = false, isSure = true)
        // Long enough to be read, never longer than it takes.
        delay(900L * steps.size - (System.currentTimeMillis() - started))
        if (me != run) return
        // A hello or a thank you in between changes nothing: "cheaper" after it still means the places before it.
        // Nor does one that couldn't be read: the dinner they were planning is still the dinner.
        if (!r.isTalk) { last = if (named) f else understood ?: (if (f.intent == Intent.book || f.intent == Intent.places) f else last); if (understood != null || f.intent != Intent.memory) asked = f }
        stage = Stage.Answered(r); turn += 1
    }

    /** Their yes or no, kept, and straight on with the question they had already typed. */
    suspend fun consent(yes: Boolean) { AskConsent.say(yes); if (stage == Stage.Consent) ask(question, chosen) }

    /** "Try Salzburg": the same question, asked of the nearest city with votes. Nothing to understand again. */
    suspend fun tryCity(city: String, country: String) {
        var f = asked ?: return
        run += 1
        val me = run; val started = System.currentTimeMillis(); val was = f.where
        f = f.copy(where = city, nearMe = false)
        // "Where to eat in Hallstatt" becomes "Where to eat in Salzburg".
        val at = if (was.isEmpty()) -1 else question.indexOf(was, ignoreCase = true)
        question = if (at >= 0) question.replaceRange(at, at + was.length, city) else L("%@, in %@", question, city)
        begin(question)
        stage = Stage.Looking(steps(f))
        val r = places(f, question, country)
        delay(900 - (System.currentTimeMillis() - started))
        if (me != run) return
        last = f; asked = f
        stage = Stage.Answered(r); turn += 1
    }

    /** "Was it one of these?" It was this one. */
    fun choose(v: Visit) {
        val was = reply ?: return
        // Out of a list that was free, this is free as well.
        stage = Stage.Answered(one(v, false).copy(counts = !(was.isSure && !was.counts))); turn += 1
    }
    /** It was none of them. */
    fun neither() {
        stage = Stage.Answered(AskReply(AskPose.Holding(AskForm.Ring), L("I couldn't find that visit."), listOf(L("It may not be logged. Add it now and I'll have it next time.")), action = AskReply.Do.AddPlace to L("Log it now")))
        turn += 1
    }

    @Serializable private data class Understand(val question: String, val today: String, val previous: AskFilters?, val booking: Boolean, val talk: Boolean, val said: List<String>, val shown: List<String>)
    @Serializable private data class Understood(val filters: AskFilters? = null)
    /** Null when the server can't say: offline, slow, or out of allowance. The phone then reads the words itself. Without their yes to Claude it always is null: this is the only place a question leaves the phone to be understood. */
    private suspend fun understand(q: String, previous: AskFilters?, said: List<String>, shown: List<String>): AskFilters? {
        if (!AskConsent.isYes || !canSend) return null
        return quiet { Api.call<Understood>("POST", "/ask/understand", Api.body(Understand(q, LocalDate.now().toString(), previous, Tables.isOn, true, said, shown)), timeoutSeconds = 6) }?.filters
    }

    /** What it's really doing, with the real numbers. */
    private fun steps(f: AskFilters): List<String> = listOf(when (f.intent) {
        Intent.memory, Intent.count, Intent.order -> Store.visits.map { it.place.id }.toSet().size.let { if (it == 0) L("Nothing logged yet") else L("Looking through %lld places", it) }
        Intent.opinion, Intent.friends -> if (Store.friends.isEmpty()) L("No friends on Chili yet") else L("Checking your %lld friends' spots", Store.friends.size)
        Intent.places -> if (f.where.isEmpty()) L("What you love, near you") else L("Looking for recommended places in %@", f.where)
        Intent.trip -> L("Reading your dates")
        Intent.book -> if (f.booking == "show" || f.booking == "cancel") L("Looking at your tables") else L("Finding how they take bookings")
        Intent.safety, Intent.vague, Intent.offtopic, Intent.chat -> L("Reading that")
    })

    // MARK: The answers

    private suspend fun answer(f: AskFilters, q: String, guessed: Boolean): AskReply {
        val say = f.say?.ifEmpty { null }
        return when (f.intent) {
            Intent.safety -> AskReply(AskPose.Declining(AskForm.Drop), L("Please ask them, not me."), listOf(L("I can't promise a kitchen is safe for you. Call before you go, and tell them again when you sit down.")))
            Intent.chat -> AskReply(AskPose.Resting, say ?: if (AskGuess.isThanks(q)) L("Any time. Ask me whenever you're hungry.") else L("Hello. What do you feel like?"), more = if (turns.size > 1) emptyList() else starters(), isTalk = true)
            Intent.offtopic -> if (say != null) AskReply(AskPose.Declining(AskForm.Drop), say, more = starters(), isTalk = true)
                else AskReply(AskPose.Declining(AskForm.Drop), L("I can't help with that."), listOf(L("I know food, drinks and everywhere you've been. Ask me about those.")), more = starters())
            Intent.vague -> if (say != null) AskReply(AskPose.Declining(AskForm.Question), say, more = starters(), isTalk = true)
                else AskReply(AskPose.Declining(AskForm.Question), L("Say a little more?"), listOf(L("A dish, a place, a person or a month is enough for me to go on.")), more = starters())
            Intent.trip -> trip(f, q)
            Intent.places -> places(f, q, guessed = guessed)
            Intent.friends -> friends(f)
            Intent.book -> book(f, q, guessed)
            Intent.opinion -> opinion(f)
            Intent.memory, Intent.count, Intent.order -> own(f, q, guessed)
        }
    }
    private fun trip(f: AskFilters, q: String): AskReply {
        val t = TripAsk.read(q, TripDay.today); val place = f.where.ifEmpty { t.city?.name ?: t.country?.let(TripWords::country) ?: "" }; val mine = BuiltTrips.next
        if (place.isEmpty() && TripRules.isChange(q) && mine != null) return AskReply(AskPose.Holding(AskForm.Suitcase), L("Back to %@.", mine.title), listOf(L("I'll plan it again around what you just said.")), action = AskReply.Do.Plan(q) to L("Plan the trip"))
        if (place.isEmpty()) { halfTrip = q; return AskReply(AskPose.Holding(AskForm.Suitcase), L("Where to?"), listOf(L("Say the city or the country, and when you're going."))) }
        return AskReply(AskPose.Holding(AskForm.Suitcase), L("A trip to %@", place), listOf(L("I'll plan where to eat and drink each day, only in places somebody recommends.")), action = AskReply.Do.Plan(q) to L("Plan the trip"))
    }

    // MARK: Your own visits

    private fun own(f: AskFilters, q: String, guessed: Boolean): AskReply {
        val visits = Store.visits; val byId = visits.associateBy { it.id }; val diary = AskDiary(visits.map { AskVisit(it, Store.friends) }, chosen.map { AskDiary.Someone(it.id, it.name) })
        // Without the server, the search you already have matches the words; it's good at it.
        if (guessed && f.intent == Intent.memory && visits.isNotEmpty()) {
            val hits = HistorySearch.find(q).map { it.visit }.filter { v -> chosen.isEmpty() || AskVisit(v, Store.friends).peopleIds.let { there -> chosen.all { it.id in there } } }.distinctBy { it.place.id }
            if (hits.isEmpty() && !AskGuess.remembers(q)) return unread()
            return if (hits.isEmpty()) missing(f, diary) else if (hits.size == 1) one(hits[0], false) else several(hits, hits.size, true)
        }
        // A count can't be guessed from loose words.
        if (guessed && f.intent == Intent.count) return AskReply(AskPose.Declining(AskForm.Question), L("I can't count that right now."),
            listOf(if (AskConsent.said == false) L("Claude has to read your question for that. You can let it in Profile, under Privacy.") else if (Connectivity.online) L("Ask me again in a moment.") else L("Ask me again when you have a signal.")))
        return when (val a = diary.answer(f, q)) {
            AskFound.NothingLogged -> AskReply(AskPose.Holding(AskForm.Ring), L("Nothing to remember yet."), listOf(L("Log the places you go to and I can find them for you later. I can still suggest where to go.")), action = AskReply.Do.AddPlace to L("Add a place you love"), more = listOf(L("Where should I eat now?")))
            is AskFound.One -> byId[a.visit.id]?.let { one(it, a.photoMayDiffer) } ?: missing(f, diary)
            is AskFound.Several -> several(a.visits.mapNotNull { byId[it.id] }, a.total, true)
            is AskFound.Likely -> several(a.visits.mapNotNull { byId[it.id] }, a.visits.size, false).let { r -> f.dishes.firstOrNull()?.let { r.copy(lines = listOf(L("No visit mentions %@, but these come closest.", it))) } ?: r }
            AskFound.Missing -> missing(f, diary)
            AskFound.NeverBeen -> AskReply(AskPose.Holding(AskForm.Ring), L("You haven't logged %@.", f.place), listOf(L("Once you've been, I'll remember what was good.")))
            is AskFound.Order -> {
                val first = a.best.firstOrNull(); val skip = a.skip.firstOrNull()?.let { L("You weren't sold on the %@.", it) }
                if (first == null) AskReply(AskPose.Holding(AskForm.Fork), if (a.visit.dishes.isEmpty()) L("You didn't write down what you had.") else L("Try something new."), listOfNotNull(skip), counts = skip != null)
                else AskReply(AskPose.Holding(AskWords.form(first) ?: AskForm.Fork), L("Order the %@ again", first), listOfNotNull(if (a.best.size > 1) L("You loved the %@ too.", a.best[1]) else L("It's the one you loved."), skip), counts = true)
            }
            is AskFound.Count -> {
                // Early in January "this year" is empty, and last year is what they'd like to see.
                val was = if (a.count.number == 0) f.lastYear(LocalDate.now()) else null; val l = was?.let { (diary.answer(it, q) as? AskFound.Count)?.count }
                if (was != null && l != null && l.number > 0) counted(l, was).let { it.copy(title = L("None yet this year."), lines = listOf(L("Last year it was %@.", it.title)) + it.lines, more = emptyList()) }
                else counted(a.count, f)
            }
        }
    }
    private val card = AskPose.Photo(320f, 290f, -38f)

    private fun one(v: Visit, mayDiffer: Boolean): AskReply {
        val came = Store.companyNames(v); val city = locCity(v.place.cityKey)
        val `when` = if (came.isEmpty()) L("%@, in %@.", v.date, city) else L("%@, in %@ with %@.", v.date, city, Facts.andList(came))
        val lines = listOfNotNull("$`when` ${v.rating.word}.", v.note.takeIf { it.isNotEmpty() }?.let { "“$it”" }, if (mayDiffer) L("The photo is from that visit, so it may show another dish.") else null)
        return AskReply(card, v.place.name, lines, visit = v, action = AskReply.Do.OpenVisit(v.id) to L("Open the visit"), counts = true)
    }
    private fun several(l: List<Visit>, total: Int, sure: Boolean): AskReply {
        val three = l.take(3)
        if (three.size == 1 && sure) return one(three[0], false)
        // More than a glance can choose from: all of them, each opening its visit.
        if (sure && l.size > 3) {
            val kind = l.map { it.place.experience }.toSet().singleOrNull()
            return AskReply(AskPose.Holding(kind?.let(::AskForm) ?: AskForm.Pin), many(total, kind), rows = l.map { AskReply.Row(it.id, it.place.name, "${it.date}. ${it.rating.word}.", it.place, it.id) }, counts = true)
        }
        return AskReply(card, if (sure) L("Which one?") else if (three.size == 1) L("Was it this one?") else L("Was it one of these?"), visit = three.firstOrNull(), choices = three, counts = sure, isSure = sure)
    }
    private fun missing(f: AskFilters, d: AskDiary): AskReply {
        val what = f.dishes.firstOrNull() ?: f.place.ifEmpty { f.people.firstOrNull() ?: "" }
        val title = if (what.isEmpty()) L("I can't find that one.") else L("No %@ in your %lld places.", what, d.places)
        return if (d.places < 10) AskReply(AskPose.Holding(AskForm.Ring), title, listOf(L("You've logged %lld places. My suggestions get better at around ten.", d.places)), action = AskReply.Do.AddPlace to L("Add a few you remember"))
        else AskReply(AskPose.Holding(AskForm.Ring), title, listOf(L("It may not be logged. Add it now and I'll have it next time.")), action = AskReply.Do.AddPlace to L("Log it now"))
    }
    private fun counted(c: AskCount, f: AskFilters): AskReply {
        if (f.measure == Measure.money) {
            val first = c.money.firstOrNull() ?: return AskReply(AskPose.Holding(AskForm.Ring), L("You haven't written down any prices."), listOf(L("Add what a visit cost and I'll keep the total.")))
            val lines = listOfNotNull(if (c.money.size > 1) L("And %@.", Facts.andList(c.money.drop(1).map { Money.format(it.symbol, it.amount) })) else null,
                // Never pass a part off as the whole.
                if (c.priced < c.visits) L("From the %lld of %lld visits where you wrote the price.", c.priced, c.visits) else null)
            return AskReply(AskPose.Holding(AskForm.Fork), Money.format(first.symbol, first.amount), lines, rows = listed(c, f), counts = true)
        }
        val form = f.dishes.firstOrNull()?.let(AskWords::form) ?: when { f.kind == "cafe" -> AskForm.Cup; f.kind == "bar" -> AskForm.Coupe; f.measure == Measure.visits || f.measure == Measure.none -> AskForm.Fork; else -> AskForm.Pin }
        if (c.number == 0) return AskReply(AskPose.Holding(AskForm.Ring), L("None yet."), unsaid(c))
        val kind = when (f.kind) { "cafe" -> Experience.Coffee; "bar" -> Experience.Bar; "restaurant" -> Experience.Restaurant; else -> null }
        val lines = mutableListOf<String>(); val title: String; val d = f.dishes.firstOrNull()
        if (d != null) { title = "${c.number} × $d"; if (c.places > 1) lines += L("At %lld different places.", c.places) }
        else {
            val visits = L("%lld visits", c.number)
            title = when {
                f.measure == Measure.cities -> L("%lld cities", c.number)
                f.measure == Measure.countries -> L("%lld countries", c.number)
                // "How many cafés" is how many cafés. The visits come with it, so neither number is left to wonder about.
                f.measure == Measure.places || kind != null && f.place.isEmpty() -> many(c.places, kind)
                else -> visits.also { if (c.places > 1) lines += L("At %lld different places.", c.places) }
            }
            if (title != visits && (c.visits > c.places || f.measure == Measure.cities || f.measure == Measure.countries)) lines += L("%lld visits in all.", c.visits)
        }
        return AskReply(AskPose.Holding(form), title, lines + unsaid(c), rows = listed(c, f), more = if (AskConsent.isYes && c.list.size > 1 && f.measure != Measure.cities && f.measure != Measure.countries) listOf(L("Which did I love most?")) else emptyList(), counts = true)
    }
    private fun many(n: Int, kind: Experience?) = when (kind) { Experience.Coffee -> L("%lld cafés", n); Experience.Bar -> L("%lld bars", n); Experience.Restaurant -> L("%lld restaurants", n); null -> L("%lld places", n) }
    /** Every place behind the number: how often, and when last. Or the cities and the countries. */
    private fun listed(c: AskCount, f: AskFilters): List<AskReply.Row> {
        // One place answers "how often do I go to Nylon", and it's in the question.
        if (c.list.size <= 1) return emptyList()
        val byId = Store.visits.associateBy { it.id }
        return c.list.mapNotNull { l ->
            val v = byId[l.visit.id] ?: return@mapNotNull null; val times = L("%lld visits", l.count)
            when (f.measure) {
                Measure.cities -> AskReply.Row(v.place.cityKey, locCity(v.place.cityKey), times)
                Measure.countries -> AskReply.Row(v.place.country, TripWords.country(v.place.country), times)
                else -> AskReply.Row(v.place.id, v.place.name, l.paid?.let { L("%@ in all", Money.format(it.symbol, it.amount)) } ?: if (l.count <= 1) v.date else if (f.dishes.isEmpty()) L("%@, last on %@", times, v.date) else "${l.count} ×, ${v.date}", v.place, v.id)
            }
        }
    }
    private fun unsaid(c: AskCount) = if (c.unsaid > 0) listOf(L("%lld more visits don't say what you had.", c.unsaid)) else emptyList()

    // MARK: Friends

    /** Whose word counts for a city: how many places each friend loves there. */
    private suspend fun friends(f: AskFilters): AskReply {
        if (Store.friends.isEmpty()) return AskReply(AskPose.Holding(AskForm.Ring), L("No friends on Chili yet."), listOf(L("Add a few and I'll tell you who knows what.")), more = listOf(if (f.where.isEmpty()) L("Where should I eat now?") else L("Where should I eat in %@?", f.where)))
        if (f.where.isEmpty()) return AskReply(AskPose.Declining(AskForm.Question), L("In which city?"), listOf(L("Name one and I'll tell you who knows it best.")))
        if (!Connectivity.online) return offline()
        val t = quiet { Api.call<Social.Trip>("GET", "/friends/city", query = mapOf("city" to f.where)) } ?: return trouble()
        val words = f.dishes + f.alsoCalled + f.cuisines
        fun fits(p: Place) = words.isEmpty() || words.any { AskDiary.has(p.name, it) || AskDiary.has(p.cuisine, it) }
        val top = t.places.filter { fits(it.place.place) }.flatMap { it.friends }.groupBy { it.id }.values.map { it[0].friend to it.size }.sortedWith(compareBy({ -it.second }, { it.first.name })).take(4)
        // Never says a friend keeps their visits private: only that there's nothing to show.
        val best = top.firstOrNull() ?: return AskReply(AskPose.Holding(AskForm.Ring), L("Nobody yet."), listOf(L("I don't have a friend's favourite there. I can go by the big lists and people who eat like you.")),
            more = listOf(f.dishes.firstOrNull()?.let { L("Best %@ in %@", it, f.where) } ?: L("Where should I eat in %@?", f.where)))
        val most = max(best.second, 1).toFloat()
        return AskReply(AskPose.People(top.map { it.second / most }), L("Ask %@.", FirstName.of(best.first.name)), listOf(L("%lld places they'd go back to in %@.", best.second, f.where)), faces = top.map { AskReply.Face(it.first, it.second) },
            more = listOf(L("Where should I eat in %@?", f.where)), counts = true)
    }
    /** "What did Priya think of Odette?" is about Priya. */
    private fun isMeant(who: Friend, f: AskFilters) = if (chosen.isEmpty()) f.people.isEmpty() || f.people.any { AskDiary.has(who.name, it) } else chosen.any { it.id == who.id }

    /** What friends made of a place, both sides when they disagree. */
    private fun opinion(f: AskFilters): AskReply {
        val latest = if (f.place.isEmpty()) emptyList() else Store.friendVisits.filter { AskDiary.sameName(it.place.name, f.place) && isMeant(it.friend, f) }.groupBy { it.friend.id }.values.map { l -> l.maxBy { it.visitDate } }.sortedByDescending { it.visitDate }
        val mine = if (f.place.isEmpty()) null else Store.visits.filter { AskDiary.sameName(it.place.name, f.place) }.maxByOrNull { it.visitDate }
        val yes = latest.filter { it.rating.raw >= 4 }; val no = latest.filter { it.rating.raw <= 2 }
        fun says(v: FriendVisit) = if (v.note.isEmpty()) "${v.friend.name}: ${v.rating.word}." else "${v.friend.name}: “${v.note}”"
        val own = listOfNotNull(mine?.let { L("You said %@ on %@.", it.rating.word, it.date) })
        if (yes.isNotEmpty() && no.isNotEmpty()) { val most = max(yes.size, no.size).toFloat(); return AskReply(AskPose.Split(yes.size / most, no.size / most), L("They don't agree."), listOf(says(yes[0]), says(no[0])) + own, counts = true) }
        (yes.firstOrNull() ?: no.firstOrNull() ?: latest.firstOrNull())?.let { v ->
            return AskReply(AskPose.Holding(if (yes.isEmpty()) AskForm.Ring else AskForm(v.place.experience)), if (yes.isNotEmpty()) L("Yes, I'd go.") else if (no.isEmpty()) L("It's fine.") else L("I'd skip it."), listOf(says(v)) + own, counts = true)
        }
        if (mine != null) return one(mine, false)
        return AskReply(AskPose.Holding(AskForm.Ring), L("I don't know that yet."), listOf(if (Store.friends.isEmpty()) L("You haven't logged it, so I can't say. Ask me again once you've been.") else L("None of your friends' visits here mention it.")))
    }

    // MARK: Somewhere to go

    @Serializable private data class PlacesBody(val filters: AskFilters, val city: String, val country: String? = null, val lat: Double? = null, val lng: Double? = null, val not: List<String> = emptyList(), val said: List<String> = emptyList(), val today: String = "")
    @Serializable private data class PlacesOut(val spots: List<AskSpot> = emptyList(), val total: Int = 0, val unproven: List<String> = emptyList(), val nearby: Near? = null, val say: String? = null)
    /** The closest city that has an answer, only when this one has none. */
    @Serializable private data class Near(val city: String, val country: String)

    internal suspend fun places(f0: AskFilters, q: String, country: String? = null, guessed: Boolean = false): AskReply {
        // On their own: what they've logged can answer even when nothing else can.
        val alone = f0.party == 1 || f0.vibes.any(AskSolo::isSolo)
        fun theirs(): AskReply? = if (!alone) null else mine(f0, q, null)?.let { AskReply(AskPose.Holding(AskForm(it.place.experience)), it.place.name, listOf(it.spot.vote.line), picks = listOf(it), counts = true) }
        if (!Connectivity.online) return theirs() ?: offline()
        if (!Session.signedIn) return theirs() ?: AskReply(AskPose.Declining(AskForm.Drop), L("Sign in first."), listOf(L("Picks come from your friends and everyone on Chili.")), action = AskReply.Do.SignIn to L("Sign in"))
        // A table for one isn't something a list can vouch for, so it isn't asked of them.
        var f = if (alone) f0.copy(vibes = f0.vibes.filterNot(AskSolo::isSolo), party = 0) else f0
        var body: PlacesBody
        /** Home's city, looked in because the phone wouldn't say where it is. */
        var homes: String? = null
        if (f.where.isEmpty()) {
            // Nowhere named: where they are, once, when they've allowed it. Otherwise the city Home is showing.
            f = f.copy(nearMe = true)
            val c = Whereabouts.current(); val at = Whereabouts.here; val home = Store.city
            if (c != null && at != null) body = PlacesBody(f, c.name, c.country.ifEmpty { null }, at.first, at.second)
            else if (alone && theirs() != null) return theirs()!!
            else if (home.id.isNotEmpty() && home.id != Facts.nowhere) { f = f.copy(nearMe = false, where = home.name); homes = locCity(home.name); body = PlacesBody(f, home.name, null, home.lat, home.lng) }
            else return AskReply(AskPose.Declining(AskForm.Question), L("Where are you?"), listOf(L("Name a city, or let Chili see where you are in Settings.")))
        } else {
            f = f.copy(nearMe = false)
            // On a slow line a lookup can take minutes to say no. The server knows most cities by name, so it's asked anyway.
            val m = withTimeoutOrNull(8_000) { town(if (country != null) "${f.where}, ${TripWords.country(country)}" else f.where) }
            // A country has many cities, and one is never picked for them.
            if (country == null && m != null && m.isCountry) return AskReply(AskPose.Holding(AskForm.Suitcase), L("Where in %@?", f.where), listOf(L("Tell me the city and I'll look for recommended places there.")))
            body = PlacesBody(f, f.where, country ?: m?.country?.ifEmpty { null }, m?.lat, m?.lng)
        }
        // None of the places already suggested, and what they said so far, so the three suit it.
        body = body.copy(filters = f, not = suggested, said = said(false), today = LocalDate.now().toString())
        val out = quiet { Api.call<PlacesOut>("POST", "/ask/places", Api.body(body), timeoutSeconds = 20) } ?: return theirs() ?: trouble()
        val mine = if (alone) mine(f, q, body) else null
        val picks = listOfNotNull(mine).toMutableList(); val lost = mutableListOf<AskReply.Pick>()
        // In order, and only until there are three: each one has to be a real place on the map.
        for (spot in out.spots) {
            if (picks.size >= 3) break
            if (spot.votes.isEmpty() || !f.suits(spot.kind)) continue
            // One Apple Maps doesn't have keeps its name and its city, and no pin. It's never swapped for another.
            val p = find(spot, body) ?: Place(id = "listed|${spot.name}|${body.city}", name = spot.name, experience = Experience.of(spot.kind), cuisine = "", area = "", lat = 0.0, lng = 0.0, city = body.city, country = body.country ?: "")
            if (picks.any { it.place.id == p.id || Outlet.same(it.place, p) }) continue
            AskReply.Pick(spot, p).let { if (it.onMaps) picks += it else lost += it }
        }
        // One that can't be opened only when there aren't three that can.
        picks += lost.take(max(0, 3 - picks.size))
        val there = f.where.ifEmpty { body.city }; val near = out.nearby?.let { AskReply.Do.TryCity(it.city, it.country) to L("Try %@", it.city) }
        val best = picks.firstOrNull()
        if (best == null) {
            if (body.not.isNotEmpty() && out.spots.none { f.suits(it.kind) }) return AskReply(AskPose.Holding(AskForm.Ring), L("Those were all I'd vouch for."), listOf(L("Anything else would be a guess. Try another dish, another area or another city.")), action = near,
                more = (if (f.price == "any") emptyList() else listOf(anyPrice)) + if (shown.isEmpty()) emptyList() else listOf(those))
            return AskReply(AskPose.Holding(AskForm.Ring), L("No recommended places in %@.", there), listOf(f.dishes.firstOrNull()?.let { L("Nobody I'd trust has vouched for %@ there, so I won't guess.", it) } ?: L("Nobody I'd trust has been yet, so I won't guess.")), action = near,
                more = if (f.dishes.isEmpty()) emptyList() else listOf(L("Where should I eat in %@?", there)))
        }
        val say = out.say?.ifEmpty { null }
        val lines = buildList {
            add(best.spot.vote.line)
            // Read without Claude, a town it doesn't know could have been in the words: say where these are.
            homes?.let { add(L("I can't see where you are, so I looked in %@, the city on Home.", it)) }
            if (guessed && f.nearMe && there.isNotEmpty()) add(L("These are around you, in %@.", there))
            if (mine != null && picks.size == 1) add(L("Nobody else I'd trust has vouched for one near here yet."))
            else if (picks.size < 3 && say == null) add(if (picks.size == 1) L("Just the one. The rest had no real votes, so I left them out.") else L("Just two. The rest had no real votes, so I left them out."))
            if (out.unproven.isNotEmpty()) add(L("I can't vouch for %@. Check with them first.", Facts.andList(out.unproven.take(3))))
            if (f.price != "any" && !best.spot.priceKnown) add(L("I don't know what it costs."))
        }
        val friendsSaid = turns.any { t -> t.reply?.picks?.any { p -> p.spot.votes.any { it.kind == "friend" } } == true }
        return AskReply(AskPose.Holding(f.dishes.firstOrNull()?.let(AskWords::form) ?: AskForm(best.place.experience)), best.place.name, lines, before = say ?: if (mine == null) whose(out.spots, picks, there, body, friendsSaid) else rest(picks), picks = picks,
            more = buildList {
                add(L("Something else")); if (f.price != "cheap") add(L("Cheaper")); if (!f.isNew) add(L("Somewhere new"))
                if (Tables.isOn && picks.any { it.onMaps }) add(L("Book a table")); if (Store.friends.isNotEmpty() && f.where.isNotEmpty()) add(L("Who knows %@ best?", f.where))
            }, counts = true, cautious = out.unproven.isNotEmpty())
    }

    /** On their own: a place of theirs leads, one they've gone to alone when there is one. */
    private fun mine(f: AskFilters, q: String, b: PlacesBody?): AskReply.Pick? {
        // With no place known, the city Home is showing.
        val home = Store.city.takeIf { b == null && f.where.isEmpty() && it.id.isNotEmpty() }
        val lat = b?.lat ?: home?.lat; val lng = b?.lng ?: home?.lng; val at = if (lat != null && lng != null) lat to lng else null
        // Near them, or in the city they named: by the map when it's known, so the city's name in another language still counts.
        val g = if (at != null) f.copy(where = "") else if (f.where.isEmpty()) return null else f
        val near = Store.visits.filter { v -> (at == null || metres(at.first, at.second, v.place.lat, v.place.lng) < (if (f.where.isEmpty()) 15_000 else 40_000)) && !ClosedPlaces.isClosed(v.place) && (Store.verdict(v.place)?.raw ?: 0) >= Rating.GoBack.raw }
        val m = AskSolo.mine(AskDiary(near.map { AskVisit(it, Store.friends) }), g, q) ?: return null; val v = near.firstOrNull { it.id == m.visit.id } ?: return null
        val line = when {
            m.times == 0 -> L("One you already love.")
            !m.allLoved -> L("You've been on your own, and you'd go back.")
            m.times == 1 -> L("You've been on your own, and loved it.")
            m.times == 2 -> L("You've been on your own twice, and loved it both times.")
            else -> L("You've been on your own %lld times, and loved it every time.", m.times)
        }
        return AskReply.Pick(AskSpot(v.place.name, v.place.experience.raw, votes = listOf(AskSpot.Vote("own", line)), been = true, priceKnown = true), v.place)
    }
    private fun voters(kinds: Set<String>, friends: Boolean): List<String> =
        listOfNotNull(if (friends) "friend" to L("your friends") else null, "chili" to L("people on Chili"), "guide" to L("the big lists"), "crowd" to L("people on Google")).filter { it.first in kinds }.map { it.second }
    /** Said above picks that start with one of theirs. */
    private fun rest(picks: List<AskReply.Pick>): String? {
        val who = voters(picks.drop(1).mapNotNull { it.spot.votes.firstOrNull()?.kind }.toSet(), true)
        return if (who.isEmpty()) null else L("The first is yours. The rest come from %@.", Facts.andList(who))
    }
    /** Somewhere new to them, friends who have or haven't, or no friends at all: said plainly. "Logged", never "been", because that's all Chili knows, and nothing here can give away a friend who keeps visits private. */
    private fun whose(spots: List<AskSpot>, picks: List<AskReply.Pick>, city: String, b: PlacesBody, friendsSaid: Boolean): String? {
        if (spots.any { s -> s.votes.any { it.kind == "friend" } }) {
            val lat = b.lat ?: return null; val lng = b.lng ?: return null
            return if (Store.visits.any { metres(it.place.lat, it.place.lng, lat, lng) < 40_000 }) null else L("You haven't logged %@ yet, but your friends have.", city)
        }
        val who = voters(picks.flatMap { p -> p.spot.votes.map { it.kind } }.toSet(), false)
        if (who.isEmpty()) return null
        // A friend's favourite was among the ones already suggested: saying nobody has one wouldn't be true.
        return if (Store.friends.isEmpty() || friendsSaid) L("These come from %@.", Facts.andList(who)) else L("No friend has a favourite in %@ yet. These come from %@.", city, Facts.andList(who))
    }

    private suspend fun find(s: AskSpot, b: PlacesBody): Place? {
        s.place?.place?.let { if (it.lat != 0.0) return it }
        if (MapKitToken.on == false) return null
        // Looked for around the city, as trips do: "Nicole, Istanbul" finds a Nicol House in another country.
        val lat = s.hint?.lat ?: b.lat; val lng = s.hint?.lng ?: b.lng; val exact = s.hint?.lat != null
        var found: Place? = null
        if (lat != null && lng != null) found = withTimeoutOrNull(8_000) { PastMap.use {
            if (!PastMap.ready()) return@use null
            val span = if (exact) 0.0135 else 0.27; val items = PastMap.control.search(s.name, MapRegion(lat, lng, span, span), span) ?: return@use null
            (ListedName.pick(items, s.name, b.city, lat to lng) ?: if (exact) items.take(5).firstOrNull { metres(it.lat, it.lng, lat, lng) < 150 && max(ListedName.similarity(s.name, it.name), ListedName.similarity(it.name, s.name)) >= 0.6 } else null)?.let { Place.of(it) }
        } }
        if (found == null) found = withTimeoutOrNull(8_000) { GuideProgress.find(GuideProgress.Row(s.name, b.city, kind = s.kind)) }
        val p = found ?: return null
        // The same name in another city is another place.
        if (lat != null && lng != null && metres(lat, lng, p.lat, p.lng) > (if (exact) 1_000 else 40_000)) return null
        return p.filed(Experience.of(s.kind))
    }

    /** Only the words were matched, and nothing logged has them. That's all it knows, so that's all it says. */
    private fun unread() = if (!Connectivity.online) AskReply(AskPose.Declining(AskForm.Drop), L("You're offline."), listOf(L("I looked for those words in your visits and found nothing. Ask me again when you have a signal.")), more = listOf(again))
        else AskReply(AskPose.Declining(AskForm.Question), L("I couldn't read that one."), listOf(L("Tell me a dish, a place or a person you remember, or ask me where to eat.")), more = listOf(if (AskConsent.isYes) again else L("Where should I eat now?")))
    private fun offline() = AskReply(AskPose.Declining(AskForm.Drop), L("You're offline."), listOf(L("Picks need a signal. Everything you've logged is on your phone, so ask me about that.")), more = listOf(again))
    private fun trouble() = AskReply(AskPose.Declining(AskForm.Drop), L("That didn't come through."), listOf(L("Ask me again in a moment. This one didn't count.")), more = listOf(again))

    companion object {
        /** One conversation, for as long as Chili is open. */
        val shared = AskTalk()
        val those: String get() = L("Show those again")
        val anyPrice: String get() = L("Any price")
        val again: String get() = L("Try again")
        val canSend: Boolean get() = Session.signedIn && Session.user != null && Connectivity.online

        /** Questions to start with, made from what's really logged so tapping one always finds something. */
        fun starters(): List<String> = buildList {
            Store.visits.sortedByDescending { it.visitDate }.firstNotNullOfOrNull { v -> v.orderItems.firstOrNull { it.name.length in 4..21 } }?.let { add(L("Where did I have %@?", it.name.lowercase())) }
            add(L("Where should I eat now?"))
            if (Store.friends.isEmpty()) add(L("Somewhere good on my own tonight"))
            add(L("Make me a food trip"))
            if (Store.visits.count { it.place.experience == Experience.Coffee } > 2) add(L("How many cafés this year?"))
        }

        /** Where a city is, and its country. */
        internal class Town(val lat: Double, val lng: Double, val country: String, val isCountry: Boolean)
        /** Where a city is. The phone's own address lookup doesn't know every small town or neighbourhood (Hallstatt, Shoreditch); Apple's map does. */
        internal suspend fun town(name: String): Town? {
            @Suppress("DEPRECATION")
            val m = withContext(Dispatchers.IO) { if (!Geocoder.isPresent()) null else runCatching { Geocoder(ChiliApp.instance, Days.locale).getFromLocationName(name, 1)?.firstOrNull() }.getOrNull() }
            if (m != null) {
                val cc = m.countryCode ?: ""
                return Town(m.latitude, m.longitude, cc, m.locality == null && m.subLocality == null && m.adminArea == null && m.subAdminArea == null && Place.cityState(cc, m.latitude, m.longitude) == null)
            }
            val known = TripCities.find(name).firstOrNull()?.city
            if (MapKitToken.on != false) PastMap.use { if (PastMap.ready()) PastMap.control.geocode(name) else null }?.let { p ->
                // Only that town: the map answers a name it doesn't know with something else.
                val asked = name.substringBefore(",")
                if (listOf(p.name, p.city, p.area).any { it.isNotEmpty() && ListedName.similarity(asked, it) >= 0.6 }) return Town(p.lat, p.lng, p.country, p.city.isEmpty() && p.region.isEmpty() && Place.cityState(p.country, p.lat, p.lng) == null)
            }
            val lat = known?.lat; val lng = known?.lng
            return if (lat != null && lng != null) Town(lat, lng, known.country, false) else null
        }
    }
}
