package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters
import java.util.UUID

/*
 * Chats: you and a friend, or you and a crew (Chats.swift, with the store's parts of ChatCrews, ChatVotes and ChatTrips.swift).
 * Server: server/src/routes/chats.ts.
 */

internal fun JsonElement?.obj(): JsonObject? = this as? JsonObject
internal fun JsonElement.yes(name: String): Boolean = (field(name) as? JsonPrimitive)?.booleanOrNull == true
internal fun JsonElement.num(name: String): Double? = (field(name) as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull
internal fun JsonElement.at(name: String): Instant? = Dates.parse(str(name))
internal fun JsonElement.rows(name: String): List<JsonElement> = (field(name) as? JsonArray) ?: emptyList()
private fun JsonElement.words(name: String): List<String> = rows(name).mapNotNull { (it as? JsonPrimitive)?.contentOrNull }

data class ChatReaction(val by: String? = null, val mine: Boolean, /** ChatFeeling's raw value. One this version doesn't know is left out. */ val kind: String)

data class ChatMessage(
    val id: String,
    val mine: Boolean,
    /** Who said it, by id. An older server leaves it out: with two of you, `mine` says enough. */
    val by: String? = null,
    val kind: String,
    /** Your words, or the place's name on a `stop` or `list` line. */
    val text: String? = null,
    val cardId: String? = null,
    val voteId: String? = null,
    val tripId: String? = null,
    val createdAt: Instant,
    /** The message this answers, by id. It may have been taken back since. */
    val replyTo: String? = null,
    val edited: Boolean = false,
    val reactions: List<ChatReaction> = emptyList(),
) {
    /** tripnew: the trip changed; stop: a place was added to it; list: one went on the crew's list; in: somebody came into the crew's chat;
     *  off: the day was taken off again: the plan is off, the place stays. */
    enum class Kind(val raw: String) { Text("text"), Place("place"), Want("want"), Day("day"), Vote("vote"), Trip("trip"), TripNew("tripnew"), Stop("stop"), OnList("list"), In("in"), Off("off");
        companion object { fun of(s: String) = entries.firstOrNull { it.raw == s } } }
    /** Null for something this version doesn't know yet: left out. */
    val what: Kind? get() = Kind.of(kind)
    companion object {
        fun of(e: JsonElement): ChatMessage? {
            return ChatMessage(e.str("id") ?: return null, e.yes("mine"), e.str("by"), e.str("kind") ?: return null, e.str("text"), e.str("cardId"), e.str("voteId"), e.str("tripId"),
                e.at("createdAt") ?: return null, e.str("replyTo"), e.yes("edited"), e.rows("reactions").mapNotNull { r -> r.str("kind")?.let { ChatReaction(r.str("by"), r.yes("mine"), it) } })
        }
    }
}

/** How far your friend has got with what you've said. */
data class ChatSeen(
    val typing: Boolean = false, val got: Instant? = null,
    /** Null when either of you keeps it to yourself. */
    val read: Instant? = null,
    /** A crew: who's writing, and how far each of them has read, of those who share it. */
    val typers: List<String> = emptyList(), val reads: Map<String, Instant> = emptyMap(),
)

/** A place in a chat, and how far the two of you have got with it. */
data class ChatCard(
    val id: String, val placeKey: String, val place: Place, val link: String? = null,
    /** "2027-01-08", the same day wherever either of you is. `time` is "20:00", or null when only the day is picked. */
    val day: String? = null, val time: String? = null,
    /** Who wants to go, by id. */
    val wants: List<String> = emptyList(),
) {
    companion object {
        fun of(e: JsonElement): ChatCard? = ChatCard(e.str("id") ?: "", e.str("placeKey") ?: "", CrewDetail.place(e.field("place")) ?: Place(""),
            // Only ever a web page: nothing a friend sends can open anything else on this phone.
            e.str("link")?.takeIf { it.startsWith("https://") }, e.str("day"), e.str("time"), e.words("wants")).takeIf { it.id.isNotEmpty() && it.placeKey.isNotEmpty() && it.place.id.isNotEmpty() }
    }
}

/** A day agreed on in a chat: which chat, and the place in it. */
data class ChatPlan(
    /** A friend's id, or "crew:<id>". */
    val chat: String, val card: ChatCard,
) {
    val id: String get() = card.id
    /** Changes when anything shown about it does. */
    val key: String get() = listOf(chat, card.id, card.day ?: "", card.time ?: "", card.wants.sorted().joinToString(",")).joinToString("|")
}

/** A long chat is read a part at a time: a plan further back stays, one that was here and has gone doesn't. */
internal fun plansNow(chat: String, cards: Map<String, ChatCard>, was: List<ChatPlan>, noted: Set<String>, me: String): List<ChatPlan> =
    cards.values.filter { it.day != null && me in it.wants }.map { ChatPlan(chat, it) } + was.filter { it.card.id !in cards && it.card.id !in noted }

/** A plan's day and time, as they're kept: plain words with no time zone, always in the everyday calendar. */
object ChatDay {
    fun key(i: Instant): String = key(DayText.day(i))
    fun key(d: LocalDate): String = fmt("%04d-%02d-%02d", d.year, d.monthValue, d.dayOfMonth)
    fun time(t: LocalTime): String = fmt("%02d:%02d", t.hour, t.minute)
    /** The plan as a moment here. With no time picked, when people usually go to a place like that. */
    fun date(day: String, time: String?, kind: Experience): Instant? {
        val d = runCatching { LocalDate.parse(day) }.getOrNull() ?: return null
        val t = (time ?: "").split(":").mapNotNull { it.toIntOrNull() }
        val at = if (t.size == 2) LocalTime.of(t[0].coerceIn(0, 23), t[1].coerceIn(0, 59)) else LocalTime.of(when (kind) { Experience.Coffee -> 11; Experience.Bar -> 20; else -> 19 }, 0)
        return LocalDateTime.of(d, at).atZone(ZoneId.systemDefault()).toInstant()
    }
    /** "Friday, 8 January, 8 pm", in the phone's own way of writing it. */
    fun words(day: String, time: String?, kind: Experience): String {
        val d = date(day, time, kind) ?: return day
        return if (time == null) DayText.full(d) else "${DayText.full(d)}, ${DayText.time(d)}"
    }
    /** Time to ask how it was: an hour and a half after it started, or the next morning when no time was picked. */
    fun over(c: ChatCard, now: Instant = Instant.now()): Boolean {
        val day = c.day ?: return false; val at = date(day, c.time, c.place.experience) ?: return false
        return if (c.time != null) now.epochSecond - at.epochSecond > 90 * 60 else key(now) > day
    }
}

/** Something you've said that the server hasn't answered yet. Kept on the phone, so closing Chili with no signal loses nothing. */
@Serializable
data class ChatOutgoing(
    val id: String, val friendId: String,
    /** Whose it is: someone else signing in here never sends it. */
    val owner: String,
    val text: String? = null, val place: PlaceDTO? = null, val link: String? = null, val want: Boolean = true, val replyTo: String? = null,
    val vote: VoteAsk? = null, val trip: ChatTrip.Plan? = null, val tripId: String? = null,
    @Serializable(with = InstantSerializer::class) val at: Instant,
    /** Tried and didn't get through. Tap to try again; it also goes by itself once there's a connection. */
    val failed: Boolean = false,
) {
    @Serializable data class VoteAsk(val places: List<PlaceDTO>, val day: String? = null)
    /** What it is, in a word or two, while it's on its way. */
    val words: String get() = text ?: place?.name ?: trip?.title ?: vote?.places?.joinToString(", ") { it.name } ?: ""
}

/**
 * Where this phone is, for one reason: whether chats are open there. The iPhone asks the App Store for its country; here it's
 * Google Play's, and until Play has said, the SIM card's.
 */
object ChatCountry {
    /** The stores with no chats. Jersey, Guernsey and the Isle of Man use the UK's. */
    private val closed = setOf("GBR")
    /** And somebody only visiting: the phone keeps the UK's time. */
    private val closedClocks = setOf("Europe/London", "Europe/Jersey", "Europe/Guernsey", "Europe/Isle_of_Man", "Europe/Belfast", "GB", "GB-Eire")
    val clock: String get() = java.util.TimeZone.getDefault().id
    val clockClosed: Boolean get() = clock in closedClocks
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var state by mutableStateOf<String?>(null)
    /** Test builds: "GBR", or "none" for a phone that hasn't heard yet. */
    var testing: String? = null
    /** Google Play's country for this account, as two letters ("AE"). The billing part fills it in. */
    var play: suspend () -> String? = { null }
    /** Null until something has said. Kept, so it's there with no signal. */
    val known: String? get() = testing?.let { if (it == "none") null else it } ?: if (AppConfig.demo) "SGP" else state ?: prefs.getString("store.country", null)
    val isClosed: Boolean get() = clockClosed || known?.let { it in closed } ?: true

    private fun three(two: String?): String? = two?.takeIf { it.length == 2 }?.let { runCatching { java.util.Locale("", it.uppercase()).isO3Country }.getOrNull() }?.takeIf { it.length == 3 }
    private fun sim(): String? = runCatching {
        val t = ChiliApp.instance.getSystemService(android.telephony.TelephonyManager::class.java)
        t?.simCountryIso?.takeIf { it.isNotEmpty() } ?: t?.networkCountryIso
    }.getOrNull()
    /** When Chili comes forward: the country, and the clock, which may have moved. */
    suspend fun look() {
        if (AppConfig.demo) return
        val said = three(quiet { play() })
        if (said != null) prefs.edit().putString("store.country.play", said).apply()
        val now = said ?: prefs.getString("store.country.play", null) ?: three(sim()); val zone = clock
        val moved = (now != null && now != known) || prefs.getString("store.clock", null) != zone
        if (now != null) { prefs.edit().putString("store.country", now).apply(); state = now }
        prefs.edit().putString("store.clock", zone).apply()
        if (moved) Chats.load(force = true)
    }
    fun headers(): Map<String, String> = buildMap { known?.let { put("X-Store-Country", it) }; put("X-Time-Zone", clock) }
}

/** Somebody in a crew, and whether they're in its chat. */
data class ChatPerson(
    val id: String, val name: String, val avatarVersion: Long? = null,
    /** In the chat. Not: they haven't joined it, their Chili is older, or chats aren't open where they are. */
    val isIn: Boolean,
    /** Wrote something here and has left the crew. */
    val left: Boolean = false,
) {
    val friend: Friend get() = Friend(id, name, avatarVersion)
    val first: String get() = FirstName.of(name)
    companion object { fun of(e: JsonElement): ChatPerson? { return ChatPerson(e.str("id") ?: return null, e.str("name") ?: return null, e.num("avatarVersion")?.toLong(), e.yes("in"), e.yes("left")) } }
}

data class CrewChat(val id: String, val name: String, val people: List<ChatPerson>, /** You've come into it. */ val joined: Boolean, /** Its alerts are off for you. */ val muted: Boolean) {
    val others: List<ChatPerson> get() = people.filter { it.id != Chats.myId && !it.left }
    val inIt: List<ChatPerson> get() = others.filter { it.isIn }
}

/** A chat is known by a friend's id, or by "crew:<id>". A crew's chat is held as a Friend with that id and the crew's name. */
fun crewFriend(id: String, name: String) = Friend("crew:$id", name)
val Friend.crewId: String? get() = Chats.crewId(id)
/** What to call this chat in a line: a first name, or the whole of a crew's. */
val Friend.short: String get() = if (crewId == null) FirstName.of(name) else name

/** "Where on Thursday?": two to five places, one voice each, and the winner becomes the plan. */
data class ChatVote(val id: String, val by: String, val mine: Boolean, val day: String? = null, val time: String? = null, val winner: String? = null, val options: List<Option>) {
    data class Option(val placeKey: String, val place: Place, val voices: List<String>)
    fun mine(me: String): String? = options.firstOrNull { me in it.voices }?.placeKey
    /** The ones with the most, when anyone has voted. */
    val best: List<Option> get() { val top = options.maxOfOrNull { it.voices.size } ?: 0; return if (top == 0) emptyList() else options.filter { it.voices.size == top } }
    companion object {
        fun of(e: JsonElement): ChatVote? { return ChatVote(e.str("id") ?: return null, e.str("by") ?: return null, e.yes("mine"), e.str("day"), e.str("time"), e.str("winner"),
            e.rows("options").map { o -> Option(o.str("placeKey") ?: return null, CrewDetail.place(o.field("place")) ?: return null, o.words("voices")) }) }
    }
}

/** A trip in a chat: its days and places, and what your friends add to it. Whose tip a place was, and anything read from the calendar, never leaves the phone it's on. */
data class ChatTrip(
    val id: String, val by: String, val mine: Boolean, /** Your own trip's id, on your own card only. */ val tripId: String? = null,
    /** Called off, or deleted by whoever planned it. */ val off: Boolean, val trip: Plan, val stops: List<Added>,
) {
    @Serializable
    data class Stop(val placeKey: String, val name: String, val kind: String, val slot: Int? = null, val city: String, val country: String, val lat: Double, val lng: Double) {
        val place: Place get() { val e = Experience.of(kind); return Place(id = placeKey, name = name, experience = e, cuisine = e.single, area = "", lat = lat, lng = lng, city = city, country = country) }
    }
    @Serializable data class Day(val day: String, val stops: List<Stop>)
    @Serializable data class Plan(val title: String, val first: String, val last: String, val days: List<Day>) { val places: Int get() = days.flatMap { it.stops }.map { it.placeKey }.toSet().size }
    /** A place a friend put in. `name`: only in the answer for the trip's own page, which isn't in a chat. */
    data class Added(val placeKey: String, val place: Place, val day: String?, val by: String, val name: String? = null) {
        companion object { fun of(e: JsonElement): Added? { return Added(e.str("placeKey") ?: return null, CrewDetail.place(e.field("place")) ?: return null, e.str("day"), e.str("by") ?: return null, e.str("name")) } }
    }
    val places: Int get() = trip.places + stops.size
    /** "4 to 8 March" */
    val dates: String get() {
        val a = ChatDay.date(trip.first, null, Experience.Restaurant) ?: return ""; val b = ChatDay.date(trip.last, null, Experience.Restaurant) ?: return ""
        if (a >= b) return DayText.dayMonth(a)
        val f = java.util.Formatter(StringBuilder(), DayText.locale)
        return android.text.format.DateUtils.formatDateRange(ChiliApp.instance, f, a.toEpochMilli(), b.toEpochMilli(), android.text.format.DateUtils.FORMAT_SHOW_DATE or android.text.format.DateUtils.FORMAT_NO_YEAR).toString()
    }
    companion object {
        fun words(day: String): String = ChatDay.date(day, null, Experience.Restaurant)?.let { DayText.full(it) } ?: day
        fun of(e: JsonElement): ChatTrip? { return ChatTrip(e.str("id") ?: return null, e.str("by") ?: return null, e.yes("mine"), e.str("tripId"), e.yes("off"),
            runCatching { Api.json.decodeFromJsonElement(Plan.serializer(), e.field("trip")!!) }.getOrNull() ?: return null, e.rows("stops").mapNotNull(Added::of)) }
    }
}

object Chats {
    /**
     * The one switch for chats: false, and nobody finds a way into one, nothing is asked of the server, and friends' phones
     * send them a link instead. Off in the UK (Boss, 30 Dec 2026), and until the country is known. The server keeps the same
     * rule for every chat address (lib/chatDoor.ts); this only decides what's shown.
     */
    val isOn: Boolean get() = Switches.chats && !ChatCountry.isClosed

    data class Last(val mine: Boolean, val by: String? = null, val kind: String, val text: String? = null, val createdAt: Instant, val placeName: String? = null,
                    /** They said yes to a day that was picked already. */
                    val coming: Boolean = false) {
        companion object { fun of(e: JsonElement?): Last? { val o = e.obj() ?: return null; return Last(o.yes("mine"), o.str("by"), o.str("kind") ?: return null, o.str("text"), o.at("createdAt") ?: return null, o.str("placeName"), o.yes("coming")) } }
    }
    data class Row(val friend: Friend, val unread: Int, val last: Last)
    data class Room(val rev: Int, val canChat: Boolean, val messages: List<ChatMessage>, val cards: Map<String, ChatCard> = emptyMap(), val votes: Map<String, ChatVote> = emptyMap(), val trips: Map<String, ChatTrip> = emptyMap(), val more: Boolean)
    data class Refused(val friendId: String, val text: String, val why: String)
    class Said(val words: String, val new: Boolean)

    /** Every crew you're in, by "crew:<id>": who's in its chat, and whether you are. Its newest thing is in `rows`, like a friend's. */
    var crews by mutableStateOf(mapOf<String, CrewChat>()); private set
    /** The newest thing in each chat, by friend. */
    var rows by mutableStateOf(mapOf<String, Row>()); private set
    /** Friends whose Chili can show a chat. Null until the server has said. */
    var canChat by mutableStateOf<Set<String>?>(null); private set
    var rooms by mutableStateOf(mapOf<String, Room>()); private set
    /** Typing, delivered and read, by friend. */
    var seen by mutableStateOf(mapOf<String, ChatSeen>()); private set
    /** You both see when a message has been read. Off, and neither of you does. */
    var receipts by mutableStateOf(true); private set
    var failed by mutableStateOf(setOf<String>()); private set
    var outbox by mutableStateOf(listOf<ChatOutgoing>()); private set
    /** Days you've agreed on in any chat, still to come. The server lists them all, and a chat you've opened keeps its own up to date. */
    var agreed by mutableStateOf(listOf<ChatPlan>()); private set
    /** Cards seen in each chat since Chili opened. */
    private val noted = HashMap<String, Set<String>>()
    /** Words the server wouldn't take: they go back in the box, with why. */
    var refused by mutableStateOf<Refused?>(null)
    /** "Make a plan" was tapped: the place waits above the box in that chat, and goes when you send it. */
    var ready by mutableStateOf(mapOf<String, Place>())
    /** Opens the chat with a friend about a place. */
    fun plan(p: Place, f: Friend) {
        offer(p, f)
        com.adityavaidya.chili.kit.nav.AppRouter.tab = "friends"; com.adityavaidya.chili.kit.nav.AppRouter.openChat = f
    }

    /** The place above the box in that chat. One they've already got in there isn't offered again. */
    fun offer(p: Place, to: Friend) {
        val there = rooms[to.id]?.cards?.values?.any { it.place.id == p.id && !ChatDay.over(it) } == true
        ready = if (there) ready - to.id else ready + (to.id to p)
    }
    /** Soonest first, and gone once it's over. */
    val coming: List<ChatPlan> get() = agreed.filter { !ChatDay.over(it.card) }.sortedWith(compareBy({ it.card.day ?: "" }, { it.card.time ?: "" }, { it.id }))
    /** The plan you're in for this place, the soonest, and whose chat it's in. */
    fun planned(p: Place): Pair<ChatCard, Friend>? = coming.filter { it.card.place.id == p.id }.firstNotNullOfOrNull { a -> partner(a.chat)?.let { a.card to it } }

    /** Messages reported from this phone: gone from view at once, and they don't come back with the next answer. */
    private var reported: Set<String> = prefs.getStringSet("chats.reported", null)?.toSet() ?: emptySet()
    private fun shown(all: List<JsonElement>) = all.mapNotNull(ChatMessage::of).filter { it.what != null && it.id !in reported }

    /** That chat's plans, as its room has them now. */
    private fun keepPlans(chat: String) {
        val cards = rooms[chat]?.cards ?: emptyMap(); val now = plansNow(chat, cards, agreed.filter { it.chat == chat }, noted[chat] ?: emptySet(), me)
        noted[chat] = (noted[chat] ?: emptySet()) + cards.keys
        if (now.map { it.key }.toSet() != agreed.filter { it.chat == chat }.map { it.key }.toSet()) agreed = agreed.filter { it.chat != chat } + now
    }

    /** The friend whose chat is on screen: their alerts stay quiet, because you're reading them. */
    var onScreen: String? = null

    /** What the phone does around a chat: alerts taken down, one put up ("Your answer didn't go"), and the share row's faces. */
    var clearAlerts: (String) -> Unit = {}
    var alert: (id: String, title: String, body: String, friendId: String) -> Unit = { _, _, _, _ -> }
    var offerFace: (Friend) -> Unit = {}
    var forgetFace: (String?) -> Unit = {}

    private const val boxKey = "chats.outbox"
    private const val draftKey = "chats.drafts"
    private const val outKey = "chats.closedFor"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** Typed and not sent, by friend: still there after a swipe back, a call or a restart. */
    private var drafts: Map<String, String> = emptyMap()
    private var opened = false
    private var sending = setOf<String>()
    /** The last message the server knows you've read, by friend, so it's said once. */
    private val readUpTo = HashMap<String, String>()
    private val typedAt = HashMap<String, Instant>()
    private var loadedAt: Instant? = null
    val myId: String get() = if (AppConfig.demo) "me" else Session.user?.id ?: "me"
    private val me get() = myId

    private inline fun <reified T> kept(key: String): T? = prefs.getString(key, null)?.let { runCatching { Api.json.decodeFromString<T>(it) }.getOrNull() }
    /** Once, when Chili starts: what was half-written, and whatever was on its way when Chili closed. */
    fun start() {
        if (opened) return
        opened = true
        drafts = kept<Map<String, String>>(draftKey) ?: emptyMap()
        outbox = (kept<List<ChatOutgoing>>(boxKey) ?: emptyList()).map { it.copy(failed = true) }
    }
    fun draft(friendId: String): String = drafts[friendId] ?: ""
    fun keepDraft(text: String, friendId: String) {
        if (draft(friendId) == text) return
        drafts = if (text.isEmpty()) drafts - friendId else drafts + (friendId to text)
        saveDrafts()
    }
    private fun saveDrafts() { if (!AppConfig.demo) prefs.edit().putString(draftKey, Api.json.encodeToString(drafts)).apply() }

    /** Sign-out: nothing said on the last account stays here. What you'd written and not sent is put aside for you. */
    fun reset(parkFor: String? = null) {
        if (parkFor != null) {
            val mine = outbox.filter { it.owner == parkFor }; val e = prefs.edit()
            if (mine.isNotEmpty()) e.putString("chats.parked.box.$parkFor", Api.json.encodeToString(mine))
            if (drafts.isNotEmpty()) e.putString("chats.parked.drafts.$parkFor", Api.json.encodeToString(drafts))
            e.apply()
        }
        rows = emptyMap(); canChat = null; ready = emptyMap(); rooms = emptyMap(); agreed = emptyList(); noted.clear(); crews = emptyMap(); failed = emptySet(); outbox = emptyList(); refused = null; onScreen = null; loadedAt = null; sending = emptySet()
        seen = emptyMap(); receipts = true; readUpTo.clear(); typedAt.clear(); drafts = emptyMap()
        prefs.edit().remove(boxKey).remove(draftKey).apply()
        Store.chatsWaiting = 0
        forgetFace(null)
    }
    /** Signed in again: half-written words are in their chats, and unsent messages wait to go, as after a restart. */
    fun back(id: String) {
        val d = kept<Map<String, String>>("chats.parked.drafts.$id"); val o = kept<List<ChatOutgoing>>("chats.parked.box.$id")
        prefs.edit().remove("chats.parked.drafts.$id").remove("chats.parked.box.$id").apply()
        if (d != null) { drafts = d + drafts; saveDrafts() }
        if (o != null) keep(o.filter { p -> outbox.none { it.id == p.id } }.map { it.copy(failed = true) } + outbox)
    }

    /** Blocked or removed: gone from here straight away. The server hides it from both sides too. */
    fun drop(id: String) {
        rows = rows - id; rooms = rooms - id; agreed = agreed.filter { it.chat != id }; seen = seen - id; crews = crews - id; canChat = canChat?.minus(id)
        keepDraft("", id)
        keep(outbox.filter { it.friendId != id })
        count(); forgetFace(id)
    }
    private fun keep(all: List<ChatOutgoing>) { outbox = all; if (!AppConfig.demo) prefs.edit().putString(boxKey, Api.json.encodeToString(all)).apply() }
    private fun count() {
        // Who's muted is on the friends list, not in the chat.
        val quiet = Store.friends.filter { it.muted == true }.map { it.id }.toSet() + crews.filter { it.value.muted }.keys
        Store.chatsWaiting = rows.values.count { it.unread > 0 && it.friend.id !in quiet }
    }
    /** How many are new in it, unless its alerts are off. */
    fun unread(id: String): Int = if (crews[id]?.muted == true) 0 else rows[id]?.unread ?: 0

    // MARK: Where there are no chats

    /** Nothing of a chat is left on this phone, and the server hears once that this person can't get one, so friends send a link. Their chats stay on the server, and come back if they do. */
    private suspend fun stayOut() {
        val sure = ChatCountry.known != null || ChatCountry.clockClosed
        // What you'd written and not sent waits: a week in London isn't a reason to lose it.
        if (sure && (rows.isNotEmpty() || rooms.isNotEmpty() || crews.isNotEmpty() || outbox.isNotEmpty() || drafts.isNotEmpty())) reset(Session.user?.id)
        if (canChat != emptySet<String>()) canChat = emptySet()
        val id = Session.user?.id
        if (AppConfig.demo || !sure || Api.token == null || id == null || prefs.getString(outKey, null) == id) return
        val r = quiet { Api.call<JsonElement>("GET", "/chats") }
        if (r != null && r.yes("closed")) prefs.edit().putString(outKey, id).apply()
    }

    // MARK: Reading

    /** Friends is on screen, or Chili has just come forward. */
    suspend fun load(force: Boolean = false) {
        start()
        if (ChatCountry.isClosed) { stayOut(); return }
        // Switched off for everyone for a while: out of sight, and all still here when it's back on.
        if (!Switches.chats) { Store.chatsWaiting = 0; return }
        if (prefs.contains(outKey)) { prefs.edit().remove(outKey).apply(); Session.user?.id?.let { back(it) } }
        if (AppConfig.demo) { seedDemo(); return }
        if (Api.token == null || !(force || loadedAt?.let { Instant.now().epochSecond - it.epochSecond > 10 } != false)) return
        val who = Store.owner
        val r = quiet { Api.call<JsonElement>("GET", "/chats") } ?: return
        if (Store.owner != who || Api.token == null) return
        loadedAt = Instant.now()
        val hidden = Store.hiddenPeople; val now = LinkedHashMap<String, Row>()
        for (c in r.rows("chats")) {
            val f = c.field("friend")?.let { runCatching { Api.json.decodeFromJsonElement(Friend.serializer(), it) }.getOrNull() } ?: continue; val last = Last.of(c.field("last")) ?: continue
            if (f.id !in hidden) now.putIfAbsent(f.id, Row(f, c.num("unread")?.toInt() ?: 0, last))
        }
        val known = HashMap<String, CrewChat>()
        for (c in r.rows("crews")) {
            val id = c.field("crew")?.str("id") ?: continue; val name = c.field("crew")?.str("name") ?: continue; val f = crewFriend(id, name)
            known[f.id] = CrewChat(id, name, c.rows("people").mapNotNull(ChatPerson::of), c.yes("joined"), c.yes("muted"))
            Last.of(c.field("last"))?.takeIf { c.yes("joined") }?.let { now[f.id] = Row(f, c.num("unread")?.toInt() ?: 0, it) }
        }
        // The one being read isn't waiting on you.
        onScreen?.let { on -> now[on]?.let { now[on] = it.copy(unread = 0) } }
        rows = now; crews = known
        FirstName.meet(known.values.flatMap { it.people }.map { it.friend })
        // Out of a crew, on another phone or by whoever runs it: nothing of its chat stays here.
        val out = rooms.keys.filter { crewId(it) != null && known[it]?.joined != true }.toSet()
        if (out.isNotEmpty()) { rooms = rooms - out; seen = seen - out }
        canChat = r.rows("canChat").mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet()
        if (r.field("receipts") is JsonPrimitive) receipts = r.yes("receipts")
        // An older server doesn't say: then only the chats you've opened are known.
        if (r.field("plans") is JsonArray) r.rows("plans").mapNotNull { p -> ChatPlan(p.str("chat") ?: return@mapNotNull null, p.field("card")?.let(ChatCard::of) ?: return@mapNotNull null) }
            .let { p -> if (p.map { it.key }.toSet() != agreed.map { it.key }.toSet()) agreed = p }
        count()
        flush(); ChatTrips.flush()
    }

    private fun Room.add(p: JsonElement, new: Boolean): Room {
        fun <T> join(have: Map<String, T>, came: List<Pair<String, T>>) = if (new) have + came else came.toMap() + have
        return copy(cards = join(cards, p.rows("places").mapNotNull(ChatCard::of).map { it.id to it }), votes = join(votes, p.rows("votes").mapNotNull(ChatVote::of).map { it.id to it }),
            trips = join(trips, p.rows("trips").mapNotNull(ChatTrip::of).map { it.id to it }))
    }

    /** One chat, brought up to date. Asks with the last number it saw, so nothing new costs next to nothing. True when something changed. */
    suspend fun refresh(friendId: String): Boolean {
        if (!isOn) return false
        if (AppConfig.demo) { seedDemo(); return false }
        if (Api.token == null) return false
        val who = Store.owner
        val p = try { Api.call<JsonElement>("GET", "/chats/with/$friendId", query = rooms[friendId]?.let { mapOf("rev" to "${it.rev}") } ?: emptyMap()) }
        catch (e: ApiError) {
            if (Store.owner == who) {
                failed = failed + friendId
                // Not in the crew any more: what was said in it goes from this phone too.
                if (crewId(friendId) != null && !e.retryable) { rooms = rooms - friendId; crews = crews - friendId; rows = rows - friendId; count() }
            }
            return false
        }
        if (Store.owner != who || Api.token == null) return false
        failed = failed - friendId
        val named = p.field("crew").obj()
        if (named != null && p.field("joined") is JsonPrimitive) {
            // People who've left are only sent with a whole page; a short answer keeps them.
            val came = p.rows("people").mapNotNull(ChatPerson::of); val people = came + (crews[friendId]?.people ?: emptyList()).filter { was -> was.left && came.none { it.id == was.id } }
            val now = CrewChat(named.str("id") ?: "", named.str("name") ?: "", people, p.yes("joined"), p.yes("muted"))
            if (crews[friendId] != now) crews = crews + (friendId to now)
            FirstName.meet(people.map { it.friend })
            if (!now.joined) { rooms = rooms - friendId; rows = rows - friendId; seen = seen - friendId; count(); return true }
        }
        val s = ChatSeen(p.yes("typing"), p.at("got"), p.at("read"), p.words("typers"), p.rows("reads").mapNotNull { r -> val by = r.str("by"); val at = r.at("at"); if (by != null && at != null) by to at else null }.toMap())
        if (seen[friendId] != s) seen = seen + (friendId to s)
        if (p.yes("same")) return false
        val new = shown(p.rows("messages")); val more = p.yes("more")
        val room = rooms[friendId] ?: Room(0, true, emptyList(), more = more)
        // The newest page replaces what was there; anything older that was scrolled to stays above it.
        val older = if (more) room.messages.filter { m -> new.firstOrNull()?.let { m.createdAt < it.createdAt } == true } else emptyList()
        val now = room.copy(rev = p.num("rev")?.toInt() ?: 0, canChat = p.field("canChat") !is JsonPrimitive || p.yes("canChat"), messages = older + new, more = if (older.isEmpty()) more else room.more).add(p, true)
        // They called it off: nothing here asks how it was.
        rooms[friendId]?.cards?.values?.filter { !ChatDay.over(it) && now.cards[it.id]?.day == null }?.forEach(ChatPlans::forget)
        rooms = rooms + (friendId to now); keepPlans(friendId)
        now.trips.values.forEach { t -> if (t.mine) t.tripId?.let(ChatTrips::wasSent) }
        // A crew's plan is only yours when you're going.
        now.cards.values.forEach { if (crewId(friendId) == null || me in it.wants) ChatPlans.remind(it) }
        if (onScreen == friendId) read(friendId)
        return true
    }

    /** False when nothing older could be brought in. */
    suspend fun older(friendId: String): Boolean {
        val room = rooms[friendId] ?: return false; val first = room.messages.firstOrNull() ?: return false
        if (!room.more || AppConfig.demo) return false
        val who = Store.owner
        val p = quiet { Api.call<JsonElement>("GET", "/chats/with/$friendId", query = mapOf("before" to first.id)) } ?: return false
        val now = rooms[friendId] ?: return false
        if (Store.owner != who) return false
        val have = now.messages.map { it.id }.toSet()
        rooms = rooms + (friendId to now.copy(messages = p.rows("messages").mapNotNull(ChatMessage::of).filter { it.what != null && it.id !in have } + now.messages, more = p.yes("more")).add(p, false))
        return true
    }
    /** Goes back through the chat until that message is here. False when it isn't in it any more. */
    suspend fun reach(id: String, friendId: String): Boolean {
        repeat(40) { if (rooms[friendId]?.messages?.any { it.id == id } == true) return true; if (!older(friendId)) return false }
        return false
    }

    /** Seen, up to the newest thing on screen: something that lands this second is still new. Your friend sees "Seen" unless one of you has turned that off. */
    suspend fun read(friendId: String) {
        val last = rooms[friendId]?.messages?.lastOrNull() ?: return
        rows[friendId]?.let { rows = rows + (friendId to it.copy(unread = 0)) }
        count()
        if (AppConfig.demo || readUpTo[friendId] == last.id) return
        clearAlerts(friendId)
        told(friendId, last.id)
    }
    private suspend fun told(friendId: String, id: String) {
        val s = quiet { Api.send("POST", "/chats/with/$friendId/read", buildJsonObject { put("upTo", id) }) }
        if (s != null && s < 300) readUpTo[friendId] = id
    }
    /** Your friend sees the dots for a few seconds. Said at most every four, and never worth an error. */
    fun typing(friendId: String) {
        if (AppConfig.demo || Api.token == null || typedAt[friendId]?.let { Instant.now().epochSecond - it.epochSecond <= 4 } == true) return
        typedAt[friendId] = Instant.now()
        Store.scope.launch { quiet { Api.send("POST", "/chats/with/$friendId/typing") } }
    }
    suspend fun changeReceipts(on: Boolean) {
        val was = receipts; receipts = on
        if (AppConfig.demo) return
        if (!Store.saving { Api.empty("PUT", "/chats/settings", buildJsonObject { put("receipts", on) }) }) receipts = was
    }
    /** Your words and theirs, newest first. Null when it couldn't look. */
    suspend fun search(words: String, friendId: String): List<ChatMessage>? {
        val q = words.trim(); if (q.length < 2) return emptyList()
        if (AppConfig.demo) return (rooms[friendId]?.messages ?: emptyList()).filter { it.text?.let { t -> FriendTyping.fold(q) in FriendTyping.fold(t) } == true }.reversed()
        return quiet { Api.call<JsonElement>("GET", "/chats/with/$friendId/search", query = mapOf("q" to q.take(80))) }?.rows("messages")?.mapNotNull(ChatMessage::of)?.filter { it.id !in reported }
    }

    // MARK: Saying things

    private fun newId() = UUID.randomUUID().toString()
    fun say(text: String, friendId: String, replyTo: String? = null) {
        val t = text.trim(); if (t.isEmpty()) return
        typedAt.remove(friendId)
        put(ChatOutgoing(newId(), friendId, me, text = t, replyTo = replyTo, at = Instant.now()))
    }
    /** Written on the alert itself, with Chili closed: this waits until the words are gone. If they didn't get through they stay in the chat, and an alert says so. */
    suspend fun answer(text: String, friendId: String, name: String, after: String?) {
        start()
        val t = text.trim().take(1000)
        if (!isOn || t.isEmpty() || Api.token == null) return
        val o = ChatOutgoing(newId(), friendId, me, text = t, at = Instant.now())
        keep(outbox.map { if (it.friendId == friendId) it.copy(failed = false) else it } + o)
        if (after != null) told(friendId, after)
        pump(friendId)
        // Something else was sending already: that one takes this along.
        for (n in 0 until 40) { if (friendId !in sending) break; delay(250) }
        val no = refused?.takeIf { it.friendId == friendId }
        if (outbox.none { it.id == o.id } && no == null) return
        alert("chat-unsent-$friendId", L("Your answer to %@ didn't go", name), no?.why ?: L("It's in your chat, ready to send again."), friendId)
    }
    /** Sends a place, with the Reel or page it came from. You want to go too, unless you've been: then it's a tip, and it isn't put on your Hit list. */
    fun send(place: Place, link: String?, friend: Friend) {
        val been = Store.visited(place)
        offerFace(friend)
        put(ChatOutgoing(newId(), friend.id, me, place = PlaceDTO.of(place), link = link, want = !been, at = Instant.now()))
        if (!been && place !in Store.wantToGo) Store.setHitList(place, true)
    }
    /** "Where on Thursday?", to a crew. */
    fun ask(places: List<Place>, day: LocalDate?, chat: Friend) = put(ChatOutgoing(newId(), chat.id, me, vote = ChatOutgoing.VoteAsk(places.map(PlaceDTO::of), day?.let(ChatDay::key)), at = Instant.now()))
    fun send(trip: ChatTrip.Plan, tripId: String, chat: Friend) = put(ChatOutgoing(newId(), chat.id, me, trip = trip, tripId = tripId, at = Instant.now()))

    private fun room(id: String, change: (Room) -> Room) { rooms[id]?.let { rooms = rooms + (id to change(it)) } }
    private fun set(v: ChatVote, chat: String) = room(chat) { it.copy(votes = it.votes + (v.id to v)) }
    private fun set(t: ChatTrip, chat: String) = room(chat) { it.copy(trips = it.trips + (t.id to t)) }
    private fun quietly(chat: String, on: Boolean) { crews[chat]?.let { crews = crews + (chat to it.copy(muted = on)) }; count() }

    fun retry(friendId: String) { keep(outbox.map { if (it.friendId == friendId) it.copy(failed = false) else it }); Store.scope.launch { pump(friendId) } }
    fun discard(id: String) = keep(outbox.filter { it.id != id })
    private fun put(o: ChatOutgoing) {
        refused = null
        // Anything stuck before it goes again first, so nothing arrives out of order.
        keep(outbox.map { if (it.friendId == o.friendId) it.copy(failed = false) else it } + o)
        Store.scope.launch { pump(o.friendId) }
    }
    /** Back online, or Chili has just opened: anything that didn't get through goes again. */
    suspend fun flush() {
        if (!isOn) return
        for (id in outbox.filter { it.owner == me }.map { it.friendId }.toSet()) { keep(outbox.map { if (it.friendId == id) it.copy(failed = false) else it }); pump(id) }
    }
    /** One at a time and in order, so a chat never arrives jumbled. */
    private suspend fun pump(friendId: String) {
        if (friendId in sending) return
        sending = sending + friendId
        try {
            while (true) {
                val o = outbox.firstOrNull { it.friendId == friendId && it.owner == me } ?: break
                if (o.failed) return
                when (val a = post(o)) {
                    Answer.Sent -> { keep(outbox.filter { it.id != o.id }); load(force = true) }
                    is Answer.No -> {
                        keep(outbox.filter { it.id != o.id })
                        if (o.text != null) refused = Refused(friendId, o.text, a.why) else Store.fail(a.why)
                    }
                    Answer.Later -> { keep(outbox.map { if (it.friendId == friendId) it.copy(failed = true) else it }); return }
                }
            }
        } finally { sending = sending - friendId }
    }
    private sealed interface Answer { data object Sent : Answer; class No(val why: String) : Answer; data object Later : Answer }
    /** Test builds: nothing gets through. */
    var testLost = false
    private suspend fun post(o: ChatOutgoing): Answer {
        if (testLost) return Answer.Later
        if (AppConfig.demo) { demoPost(o); return Answer.Sent }
        val at = "/chats/with/${o.friendId}"
        fun spot(p: PlaceDTO): JsonObjectBuilder.() -> Unit = { put("placeKey", p.key); put("place", Api.body(p)) }
        val (status, data) = quiet {
            when {
                o.place != null -> Api.sendReading("POST", "$at/places", buildJsonObject { put("id", o.id); spot(o.place)(); o.link?.let { put("link", it) }; put("want", o.want) })
                o.vote != null -> Api.sendReading("POST", "$at/votes", buildJsonObject { put("id", o.id); putJsonArray("options") { o.vote.places.forEach { p -> addJsonObject { spot(p)() } } }; o.vote.day?.let { put("day", it) } })
                o.trip != null && o.tripId != null -> Api.sendReading("POST", "$at/trips", buildJsonObject { put("id", o.id); put("tripId", o.tripId); put("trip", Api.body(o.trip)) })
                else -> Api.sendReading("POST", "$at/messages", buildJsonObject { put("id", o.id); put("text", o.text ?: ""); o.replyTo?.let { put("replyTo", it) } })
            }
        } ?: return Answer.Later
        val r = runCatching { Api.json.parseToJsonElement(data) }.getOrNull()
        // Too fast or the server busy: it waits and goes again. Anything else is a no, with a reason.
        if (status >= 500 || status == 429) return Answer.Later
        if (status !in 200..299) return Answer.No(r?.str("error")?.let(::loc) ?: L("That didn't work. Try again."))
        // On screen the moment it lands. The number stays as it was, so the next look still brings whatever they said meanwhile.
        val m = r?.field("message")?.let(ChatMessage::of)
        if (m?.what != null) {
            val was = rooms[o.friendId] ?: Room(-1, true, emptyList(), more = false)
            rooms = rooms + (o.friendId to was.copy(messages = if (was.messages.any { it.id == m.id }) was.messages else was.messages + m,
                cards = r.field("place").obj()?.let(ChatCard::of)?.let { was.cards + (it.id to it) } ?: was.cards, votes = r.field("vote").obj()?.let(ChatVote::of)?.let { was.votes + (it.id to it) } ?: was.votes,
                trips = r.field("trip").obj()?.let(ChatTrip::of)?.let { was.trips + (it.id to it) } ?: was.trips))
        }
        return Answer.Sent
    }

    // MARK: The place's own state

    suspend fun want(card: ChatCard, on: Boolean, friend: Friend) {
        if (on && card.place !in Store.wantToGo) {
            val who = if (friend.crewId == null) friend else others(friend).firstOrNull { it.id in card.wants }
            if (who != null) Links.wantReason(card.place.id, FirstName.of(who.name))
            Store.setHitList(card.place, true)
        }
        val new = card.copy(wants = card.wants.filter { it != me } + if (on) listOf(me) else emptyList())
        change(card, new, friend, if (on) ChatMessage.Kind.Want else null) { Api.empty("PUT", "/chats/places/${card.id}/want", buildJsonObject { put("want", on) }) }
    }
    /** `at` null takes the day off again. */
    suspend fun pick(card: ChatCard, at: LocalDateTime?, timed: Boolean, friend: Friend) {
        val day = at?.toLocalDate()?.let(ChatDay::key); val time = if (timed) at?.toLocalTime()?.let(ChatDay::time) else null
        val new = card.copy(day = day, time = time, wants = if (at != null && me !in card.wants) card.wants + me else card.wants)
        ChatPlans.forget(card)
        // Null, not left out: that's what takes a day off.
        change(card, new, friend, if (at != null) ChatMessage.Kind.Day else if (ChatDay.over(card)) null else ChatMessage.Kind.Off) { Api.empty("PUT", "/chats/places/${card.id}/day", buildJsonObject { put("day", day); put("time", time) }) }
        // What's kept, not what was asked for: if it didn't save, the old day stands.
        rooms[friend.id]?.cards?.get(card.id)?.let(ChatPlans::remind)
    }
    private suspend fun change(old: ChatCard, new: ChatCard, friend: Friend, note: ChatMessage.Kind?, work: suspend () -> Unit) {
        room(friend.id) { it.copy(cards = it.cards + (old.id to new)) }; keepPlans(friend.id)
        if (AppConfig.demo) { if (note != null) room(friend.id) { it.copy(messages = it.messages + ChatMessage(newId(), true, me, note.raw, cardId = old.id, createdAt = Instant.now())) }; return }
        if (!Store.saving(work = work)) { room(friend.id) { it.copy(cards = it.cards + (old.id to old)) }; keepPlans(friend.id) }
        refresh(friend.id)
    }

    /** Yours, and written in the last quarter of an hour. */
    fun canEdit(m: ChatMessage): Boolean = m.mine && m.what == ChatMessage.Kind.Text && Instant.now().epochSecond - m.createdAt.epochSecond < 15 * 60
    private fun replace(id: String, friendId: String, change: (ChatMessage) -> ChatMessage) = room(friendId) { r -> r.copy(messages = r.messages.map { if (it.id == id) change(it) else it }) }
    /** New words for something you said. Returns why not, when the server says no. */
    suspend fun edit(m: ChatMessage, to: String, friendId: String): String? {
        val t = to.trim(); if (t.isEmpty() || t == m.text) return null
        replace(m.id, friendId) { it.copy(text = t, edited = true) }
        if (AppConfig.demo) return null
        return try { Api.empty("PUT", "/chats/messages/${m.id}", buildJsonObject { put("text", t) }); refresh(friendId); null }
        catch (e: ApiError) { replace(m.id, friendId) { it.copy(text = m.text, edited = m.edited) }; e.text }
    }
    /** One each. The same one again takes it off. */
    suspend fun react(m: ChatMessage, feeling: String, friendId: String) {
        val new = if (m.reactions.firstOrNull { it.mine }?.kind == feeling) null else feeling
        replace(m.id, friendId) { x -> x.copy(reactions = x.reactions.filter { !it.mine } + listOfNotNull(new?.let { ChatReaction(me, true, it) })) }
        if (AppConfig.demo) return
        // Null takes it off.
        if (!Store.saving { Api.empty("PUT", "/chats/messages/${m.id}/reaction", buildJsonObject { put("kind", new) }) }) replace(m.id, friendId) { it.copy(reactions = m.reactions) }
        refresh(friendId)
    }
    /** Takes back something you said, for both of you. */
    suspend fun unsend(m: ChatMessage, friendId: String) {
        val before = rooms[friendId]?.messages
        room(friendId) { r -> r.copy(messages = r.messages.filter { it.id != m.id }) }
        if (AppConfig.demo) return
        val ok = Store.saving(L("Couldn't take that back.")) { Api.empty("DELETE", "/chats/messages/${m.id}") }
        if (!ok && before != null) room(friendId) { it.copy(messages = before) }
        refresh(friendId); load(force = true)
    }
    private suspend fun sendReport(reason: String, what: JsonObject): Boolean {
        val ok = AppConfig.demo || Store.saving(L("Couldn't send your report.")) { Api.empty("POST", "/reports", JsonObject(what + ("reason" to JsonPrimitive(reason)))) }
        if (ok) Store.banner = ReportReason.thanks(reason)
        return ok
    }
    suspend fun report(m: ChatMessage, reason: String) {
        if (!sendReport(reason, buildJsonObject { put("messageId", m.id) })) return
        reported = reported + m.id
        if (!AppConfig.demo) prefs.edit().putStringSet("chats.reported", reported).apply()
        rooms = rooms.mapValues { (_, r) -> if (r.messages.any { it.id == m.id }) r.copy(messages = r.messages.filter { it.id != m.id }) else r }
    }
    /** The whole crew: its name, who's in it and what's been said lately go to Chili's editors. */
    suspend fun report(crew: String, reason: String) { sendReport(reason, buildJsonObject { put("crewId", crew) }) }

    // MARK: On Friends

    /** What their row says when the chat is the newest thing about them; null when it isn't. `since` is their last visit. */
    fun line(friendId: String, since: Instant?, always: Boolean = false): Said? {
        val r = rows[friendId] ?: return null; val new = r.unread > 0
        // Read already: it stays for a week, unless they've been somewhere since.
        if (!(new || always || (Instant.now().epochSecond - r.last.createdAt.epochSecond < 7 * 86_400 && (since == null || r.last.createdAt > since)))) return null
        return (if (crewId(friendId) == null) pairWords(r.last) else crewWords(r.last, friendId))?.let { Said(it, new) }
    }
    private fun pairWords(l: Last): String? {
        val at = l.placeName ?: L("a place"); val m = l.mine; val t = l.text ?: ""
        return when (ChatMessage.Kind.of(l.kind)) {
            ChatMessage.Kind.Text -> if (m) L("You: %@", t) else "\u201C$t\u201D"
            ChatMessage.Kind.Place -> if (m) L("You sent %@", at) else L("Sent you %@", at)
            ChatMessage.Kind.Want -> if (l.coming) (if (m) L("You're going to %@", at) else L("Is coming to %@", at)) else if (m) L("You want to go to %@ too", at) else L("Wants to go to %@ too", at)
            ChatMessage.Kind.Day -> if (m) L("You picked a day for %@", at) else L("Picked a day for %@", at)
            ChatMessage.Kind.Off -> if (m) L("You called off %@", at) else L("Called off %@", at)
            ChatMessage.Kind.Trip -> if (m) L("You sent the trip to %@", at) else L("Sent you a trip to %@", at)
            ChatMessage.Kind.TripNew -> if (m) L("You changed the trip to %@", at) else L("Changed the trip to %@", at)
            ChatMessage.Kind.Stop -> if (m) L("You added %@", at) else L("Added %@", at)
            else -> null
        }
    }
    private fun crewWords(l: Last, key: String): String? {
        val who = crews[key]?.people?.firstOrNull { it.id == l.by }?.first ?: L("Someone"); val kind = ChatMessage.Kind.of(l.kind) ?: return null
        if (kind == ChatMessage.Kind.Text) return if (l.mine) L("You: %@", l.text ?: "") else "$who: ${l.text ?: ""}"
        return happened(kind, l.mine, who, l.placeName ?: L("a place"), l.coming)
    }
    /** One line saying what somebody did, in a chat or on a row. */
    fun happened(kind: ChatMessage.Kind, mine: Boolean, who: String, at: String, coming: Boolean = false): String = when (kind) {
        ChatMessage.Kind.Text -> ""
        ChatMessage.Kind.Place -> if (mine) L("You sent %@", at) else L("%@ sent %@", who, at)
        ChatMessage.Kind.Want -> if (coming) (if (mine) L("You're going to %@", at) else L("%@ is coming to %@", who, at)) else if (mine) L("You want to go to %@ too", at) else L("%@ wants to go to %@ too", who, at)
        ChatMessage.Kind.Day -> if (mine) L("You picked a day for %@", at) else L("%@ picked a day for %@", who, at)
        ChatMessage.Kind.Off -> if (mine) L("You called off %@", at) else L("%@ called off %@", who, at)
        ChatMessage.Kind.Vote -> if (mine) L("You asked where to go") else L("%@ asked where to go", who)
        ChatMessage.Kind.Trip -> if (mine) L("You sent the trip to %@", at) else L("%@ sent a trip to %@", who, at)
        ChatMessage.Kind.TripNew -> if (mine) L("You changed the trip to %@", at) else L("%@ changed the trip to %@", who, at)
        ChatMessage.Kind.Stop -> if (mine) L("You added %@", at) else L("%@ added %@", who, at)
        ChatMessage.Kind.OnList -> if (mine) L("You put %@ on the crew's list", at) else L("%@ put %@ on the crew's list", who, at)
        ChatMessage.Kind.In -> if (mine) L("You joined the chat") else L("%@ joined the chat", who)
    }

    // MARK: Crews

    fun crewId(id: String): String? = if (id.startsWith("crew:")) id.removePrefix("crew:") else null
    /** The other people a place in this chat is about: your friend, or whoever in the crew is in the chat. */
    fun others(chat: Friend): List<Friend> = if (chat.crewId == null) listOf(chat) else (crews[chat.id]?.people ?: emptyList()).filter { it.id != myId }.map { it.friend }
    fun face(id: String, chat: Friend): Friend? = if (chat.crewId == null) chat.takeIf { it.id == id } else crews[chat.id]?.people?.firstOrNull { it.id == id }?.friend
    /** Whoever a chat is with, by its id: a friend, or a crew whose chat you're in. */
    fun partner(id: String): Friend? {
        crews[id]?.let { return if (it.joined) Friend(id, it.name) else null }
        return if (canChat?.contains(id) == true) Store.friends.firstOrNull { it.id == id } else null
    }
    /** Every chat with something in it, newest first. */
    val talks: List<Friend> get() = rows.values.sortedByDescending { it.last.createdAt }.map { r -> crews[r.friend.id]?.let { Friend(r.friend.id, it.name) } ?: Store.friends.firstOrNull { it.id == r.friend.id } ?: r.friend }
    /** Chats with something you haven't read, without the ones you've muted: the number the Friends tab and the app icon count too. How many messages that is stands on each chat's own row. */
    val unreadCount: Int get() { val quiet = Store.friends.filter { it.muted == true }.map { it.id }.toSet() + crews.filter { it.value.muted }.keys; return rows.values.count { it.unread > 0 && it.friend.id !in quiet } }
    /** Friends and crews you could write to and haven't. */
    val fresh: List<Friend> get() = (Store.friends.filter { rows[it.id] == null && canChat?.contains(it.id) != false } + crews.filter { rows[it.key] == null }.map { Friend(it.key, it.value.name) }).sortedBy { FirstName.fold(it.name) }
    /** Friends whose Chili can't show a chat. Nobody until the server has said. */
    val without: List<Friend> get() { val can = canChat ?: return emptyList(); return Store.friends.filter { rows[it.id] == null && it.id !in can }.sortedBy { FirstName.fold(it.name) } }
    /** Whether this friend can be written to. Not known counts as yes: the server has the last word. */
    fun reaches(f: Friend): Boolean = rooms[f.id]?.canChat ?: canChat?.contains(f.id) ?: true
    /** Everyone and every crew a place can go to in Chili: whoever you talk to most lately first, then by name. */
    val partners: List<Friend> get() = (Store.friends.filter { canChat?.contains(it.id) == true } + crews.filter { it.value.joined }.map { Friend(it.key, it.value.name) })
        .sortedWith(compareByDescending<Friend> { rows[it.id]?.last?.createdAt ?: Instant.EPOCH }.thenBy { FirstName.fold(it.name) })

    suspend fun join(chat: Friend) {
        val id = chat.crewId ?: return
        if (AppConfig.demo) { demoJoin(chat.id); return }
        Store.saving(L("Couldn't join the chat.")) { Api.empty("POST", "/chats/crews/$id/join", buildJsonObject { }); refresh(chat.id); load(force = true) }
    }
    /** Out of the chat, still in the crew. Returns whether you are. */
    suspend fun leaveChat(chat: Friend): Boolean {
        val id = chat.crewId ?: return false
        if (AppConfig.demo) { crews[chat.id]?.let { crews = crews + (chat.id to it.copy(joined = false)) }; rooms = rooms - chat.id; rows = rows - chat.id; count(); return true }
        return Store.saving(L("Couldn't leave the chat.")) { Api.empty("POST", "/chats/crews/$id/leave", buildJsonObject { }); drop(chat.id); load(force = true) }
    }
    suspend fun mute(chat: Friend, on: Boolean) {
        val id = chat.crewId ?: return
        quietly(chat.id, on)
        if (AppConfig.demo) return
        if (!Store.saving { Api.empty("PUT", "/chats/crews/$id/mute", buildJsonObject { put("muted", on) }) }) quietly(chat.id, !on)
    }

    // MARK: Votes

    suspend fun vote(v: ChatVote, key: String?, chat: Friend) {
        set(v.copy(options = v.options.map { o -> o.copy(voices = o.voices.filter { it != me } + if (o.placeKey == key) listOf(me) else emptyList()) }), chat.id)
        if (AppConfig.demo) return
        // Null takes it back.
        if (!Store.saving { Api.empty("PUT", "/chats/votes/${v.id}", buildJsonObject { put("placeKey", key) }) }) set(v, chat.id)
        refresh(chat.id)
    }
    /** The winner becomes the plan. `pick` is only needed for a tie. */
    suspend fun settle(v: ChatVote, pick: String?, chat: Friend) {
        if (AppConfig.demo) { demoSettle(v, pick ?: v.best.firstOrNull()?.placeKey, chat); return }
        Store.saving { Api.empty("POST", "/chats/votes/${v.id}/settle", buildJsonObject { if (pick != null) put("placeKey", pick) }) }
        refresh(chat.id)
    }

    // MARK: Trips

    suspend fun add(p: Place, day: String?, t: ChatTrip, chat: Friend) {
        if (t.trip.days.any { d -> d.stops.any { it.placeKey == p.id } } || t.stops.any { it.placeKey == p.id }) { Store.banner = L("%@ is in it already.", p.name); return }
        set(t.copy(stops = t.stops + ChatTrip.Added(p.id, p, day, myId)), chat.id)
        if (AppConfig.demo) { room(chat.id) { it.copy(messages = it.messages + ChatMessage(newId(), true, me, "stop", p.name, tripId = t.id, createdAt = Instant.now())) }; return }
        val kept = Store.saving(L("Couldn't add %@ to the trip.", p.name)) { Api.empty("POST", "/chats/trips/${t.id}/stops", buildJsonObject { put("placeKey", p.id); put("place", Api.body(PlaceDTO.of(p))); if (day != null) put("day", day) }) }
        if (!kept) set(t, chat.id)
        refresh(chat.id)
    }
    suspend fun takeOff(s: ChatTrip.Added, t: ChatTrip, chat: Friend) {
        set(t.copy(stops = t.stops.filter { it.placeKey != s.placeKey }), chat.id)
        if (AppConfig.demo) return
        if (!Store.saving { Api.empty("DELETE", "/chats/trips/${t.id}/stops/${s.placeKey}") }) set(t, chat.id)
        refresh(chat.id)
    }

    // MARK: Demo. "plan": a day is picked; "after": it was last night; "typing"; "door": you haven't joined the crew's chat; "old": Mei's Chili is too old for chats.

    val demoFlags = mutableSetOf<String>()
    fun demoAgain() { rooms = emptyMap(); rows = emptyMap(); crews = emptyMap(); seedDemo() }
    private fun seedDemo() {
        if (rooms.isNotEmpty() || Store.friends.isEmpty()) return
        val old = "old" in demoFlags; canChat = if (old) setOf("f-priya", "f-arjun") else setOf("f-priya", "f-arjun", "f-mei")
        val place = DemoSpots.place("atlas-bar"); val after = "after" in demoFlags; val planned = after || "plan" in demoFlags; val now = Instant.now()
        val night = LocalDate.now().plusDays(if (after) -1 else 2)
        val card = ChatCard("demo-card", place.id, place, "https://www.instagram.com/reel/abc/", if (planned) ChatDay.key(night) else null, if (planned) "20:00" else null, if (planned) listOf("f-priya", me) else listOf("f-priya"))
        fun m(id: String, mine: Boolean, kind: ChatMessage.Kind, ago: Long, text: String? = null) =
            ChatMessage(id, mine, kind = kind.raw, text = text, cardId = if (kind == ChatMessage.Kind.Text) null else card.id, createdAt = now.minusSeconds(ago * 60))
        val said = listOf(m("d1", false, ChatMessage.Kind.Place, 50), m("d2", false, ChatMessage.Kind.Text, 49, "We're going. I'm not asking.")) +
            if (planned) listOf(m("d3", true, ChatMessage.Kind.Want, 40), m("d4", true, ChatMessage.Kind.Text, 39, "Only if you're buying the first round"), m("d5", false, ChatMessage.Kind.Day, 30)) else emptyList()
        val last = said.last()
        // Nobody has written to Arjun and Mei yet: an empty chat, as the server would answer.
        rooms = mapOf("f-priya" to Room(1, true, said, mapOf(card.id to card), more = false), "f-arjun" to Room(1, true, emptyList(), more = false), "f-mei" to Room(1, !old, emptyList(), more = false)); keepPlans("f-priya")
        rows = mapOf("f-priya" to Row(Friend("f-priya", "Priya"), if (planned) 0 else 2, Last(last.mine, kind = last.kind, text = last.text, createdAt = last.createdAt, placeName = place.name)))
        seen = mapOf("f-priya" to ChatSeen("typing" in demoFlags, now, if (planned) now else null))
        seedCrew(); count()
    }
    private fun seedCrew() {
        val friends = Store.friends; if (friends.size < 3) return
        val key = "crew:demo-crew"; val (a, b, c) = friends.take(3).map { it.id }; val joined = "door" !in demoFlags; val now = Instant.now()
        crews = mapOf(key to CrewChat("demo-crew", "Thursday dinner lot", listOf(ChatPerson(me, Crews.me.name, isIn = joined)) + friends.take(3).map { ChatPerson(it.id, it.name, it.avatarVersion, true) }, joined, false))
        if (!joined) return
        fun m(id: String, by: String, kind: ChatMessage.Kind, ago: Long, text: String? = null, vote: String? = null, trip: String? = null) =
            ChatMessage(id, by == me, by, kind.raw, text, voteId = vote, tripId = trip, createdAt = now.minusSeconds(ago * 60))
        val spots = listOf("odette", "burnt-ends", "candlenut").map { DemoSpots.place(it) }; val thursday = LocalDate.now().with(TemporalAdjusters.next(DayOfWeek.THURSDAY))
        val vote = ChatVote("demo-vote", a, false, ChatDay.key(thursday), options = listOf(ChatVote.Option(spots[0].id, spots[0], listOf(a, b)), ChatVote.Option(spots[1].id, spots[1], listOf(c)), ChatVote.Option(spots[2].id, spots[2], emptyList())))
        val days = (0L..2L).map { ChatDay.key(LocalDate.now().plusDays(40 + it)) }
        val stops = listOf("atlas-bar", "tippling", "odette", "candlenut").map { DemoSpots.place(it) }.map { ChatTrip.Stop(it.id, it.name, it.experience.raw, null, it.city, it.country, it.lat, it.lng) }
        val trip = ChatTrip("demo-trip", b, false, null, false, ChatTrip.Plan("Singapore", days[0], days[2], listOf(ChatTrip.Day(days[0], stops.take(2)), ChatTrip.Day(days[1], stops.takeLast(2)), ChatTrip.Day(days[2], emptyList()))),
            listOf(ChatTrip.Added(spots[1].id, spots[1], days[2], c)))
        val K = ChatMessage.Kind.Text
        val said = listOf(m("c1", a, K, 90, "Who's free this week?"), m("c2", b, K, 88, "Me. Somewhere loud."), m("c3", a, ChatMessage.Kind.Vote, 80, vote = vote.id), m("c4", b, ChatMessage.Kind.Trip, 60, trip = trip.id),
            m("c5", c, ChatMessage.Kind.Stop, 55, spots[1].name, trip = trip.id), m("c6", c, K, 54, "Added the steak place. Don't argue."))
        rooms = rooms + (key to Room(1, true, said, votes = mapOf(vote.id to vote), trips = mapOf(trip.id to trip), more = false))
        rows = rows + (key to Row(Friend(key, "Thursday dinner lot"), 1, Last(false, c, "text", said.last().text, said.last().createdAt)))
        seen = seen + (key to ChatSeen("typing" in demoFlags, now, typers = if ("typing" in demoFlags) listOf(a, b) else emptyList(), reads = mapOf(a to now, b to now)))
    }
    private fun demoJoin(key: String) {
        crews[key]?.let { c -> crews = crews + (key to c.copy(joined = true, people = c.people.map { if (it.id == me) it.copy(isIn = true) else it })) }
        rooms = rooms + (key to Room(1, true, listOf(ChatMessage("in", true, me, "in", createdAt = Instant.now())), more = false))
    }
    private fun demoSettle(v: ChatVote, pick: String?, chat: Friend) {
        val o = v.options.firstOrNull { it.placeKey == pick } ?: return
        set(v.copy(winner = o.placeKey), chat.id)
        val card = ChatCard("won", o.placeKey, o.place, null, v.day, v.time, o.voices)
        room(chat.id) { it.copy(cards = it.cards + (card.id to card), messages = it.messages + ChatMessage("won", true, me, "place", cardId = card.id, createdAt = Instant.now())) }
    }
    private fun demoPost(o: ChatOutgoing) {
        var room = rooms[o.friendId] ?: Room(1, true, emptyList(), more = false); var card: ChatCard? = null; var kind = ChatMessage.Kind.Text
        if (o.place != null) {
            kind = ChatMessage.Kind.Place
            card = room.cards.values.firstOrNull { it.placeKey == o.place.key } ?: ChatCard("demo-" + o.id, o.place.key, o.place.place, o.link, wants = if (o.want) listOf(me) else emptyList())
            room = room.copy(cards = room.cards + (card.id to card))
        } else if (o.vote != null) {
            kind = ChatMessage.Kind.Vote
            room = room.copy(votes = room.votes + (o.id to ChatVote(o.id, me, true, o.vote.day, options = o.vote.places.map { ChatVote.Option(it.key, it.place, emptyList()) })))
        } else if (o.trip != null) {
            kind = ChatMessage.Kind.Trip
            room = room.copy(trips = room.trips + (o.id to ChatTrip(o.id, me, true, o.tripId, false, o.trip, emptyList())))
        }
        val m = ChatMessage(o.id, true, me, kind.raw, o.text, card?.id, if (o.vote == null) null else o.id, if (o.trip == null) null else o.id, o.at, o.replyTo)
        rooms = rooms + (o.friendId to room.copy(messages = room.messages + m))
        (partner(o.friendId) ?: Store.friends.firstOrNull { it.id == o.friendId })?.let { rows = rows + (it.id to Row(it, 0, Last(true, me, kind.raw, o.text, o.at, card?.place?.name ?: o.trip?.title))) }
    }
}

// MARK: - A picked day: the reminder the morning after, and what each of you made of it

object ChatPlans {
    /** MorningAfter.schedule and cancel: "How was X last night?" the next morning, the same alert a calendar booking gets. Logging the place takes it back. */
    var schedule: (place: Place, at: Instant, booking: String) -> Unit = { _, _, _ -> }
    var cancel: (placeId: String) -> Unit = {}
    fun remind(c: ChatCard) {
        if (AppConfig.demo) return
        val at = ChatDay.date(c.day ?: return, c.time, c.place.experience) ?: return
        if (at > Instant.now() && visit(c) == null) schedule(c.place, at, "chat-" + c.id)
    }
    fun forget(c: ChatCard) { if (c.day != null && !AppConfig.demo) cancel(c.place.id) }

    /** The day itself or the two after it: dinner runs past midnight, and some people log on Sunday. */
    private fun fits(d: Instant, c: ChatCard): Boolean {
        val day = runCatching { LocalDate.parse(c.day ?: return false) }.getOrNull() ?: return false
        return DayText.day(d) in day..day.plusDays(2)
    }
    /** Your visit from that plan. */
    fun visit(c: ChatCard): Visit? = Store.visits(c.place).firstOrNull { fits(it.visitDate, c) }
    /** The chat where a day was picked for this place around then. Its card asks how it was, with whoever went on it already. */
    fun chat(place: Place, on: Instant): String? = Chats.rooms.entries.firstOrNull { (_, r) -> r.cards.values.any { it.place.id == place.id && fits(on, it) && visit(it) == null } }?.key
    /** Theirs, once you may see it. */
    fun theirs(c: ChatCard, friend: Friend): Rating? =
        visit(c)?.outingId?.let { OutingStore.byId[it] }?.people?.firstOrNull { it.id == friend.id }?.rating
            ?: Store.friendVisits.firstOrNull { it.friend.id == friend.id && it.place.id == c.place.id && fits(it.visitDate, c) }?.rating
    /** One of them logged it with you first: that visit, waiting for your verdict. */
    fun invite(c: ChatCard, with: List<Friend>): Outing? {
        val ids = with.map { it.id }.toSet()
        return OutingStore.invites.firstOrNull { o -> o.place.place.id == c.place.id && fits(o.visitDate, c) && (o.invitedBy?.id in ids || o.people.any { it.id in ids }) }
    }
    /** Who went, of the people in this chat: whoever wanted to. A visit can only be shared with friends. */
    fun company(c: ChatCard, chat: Friend): List<Friend> = if (chat.crewId == null) listOf(chat) else Chats.others(chat).filter { it.id in c.wants }

    /** Your verdict: one shared visit, so theirs and yours turn over together once both are in. */
    fun rate(c: ChatCard, r: Rating, with0: List<Friend>) {
        invite(c, with0)?.let { OutingStore.rate(it, r); return }
        val at = ChatDay.date(c.day ?: return, c.time, c.place.experience) ?: return
        if (visit(c) != null) return
        val friends = Store.friends.map { it.id }.toSet(); val with = with0.filter { AppConfig.demo || it.id in friends }
        val v = Visit.make(UUID.randomUUID().toString(), c.place, minOf(at, Instant.now()), c.place.experience.moment(at), r, null, emptyList(), emptyMap(), "", with.map { it.name }, withIds = with.map { it.id })
        Store.undoable(L("Logged %@", c.place.name)) { Store.log(v, null) }
        if (with.isNotEmpty()) Store.shareOuting(v.id)
    }
}

/** Trips that changed here and that the chats they're in haven't heard about yet: a trip is told once there's a connection. */
object ChatTrips {
    /** What a chat gets of one of your trips; null when it's off or gone. Trips fills it in. */
    var plan: (tripId: String) -> ChatTrip.Plan? = { null }
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** The id the server knows it by, and the one it has now. */
    private var waiting: Map<String, String>
        get() = prefs.getString("chats.trips." + Chats.myId, null)?.let { runCatching { Api.json.decodeFromString<Map<String, String>>(it) }.getOrNull() } ?: emptyMap()
        set(v) { prefs.edit().putString("chats.trips." + Chats.myId, Api.json.encodeToString(v)).apply() }
    /** Those you've sent from this phone, by any id they've had. A trip nobody was sent costs no request. */
    private var sent: Set<String>
        get() = prefs.getStringSet("chats.tripsSent." + Chats.myId, emptySet())!!.toSet()
        set(v) { prefs.edit().putStringSet("chats.tripsSent." + Chats.myId, v).apply() }
    fun wasSent(id: String) { if (!AppConfig.demo && id !in sent) sent = sent + id }
    fun isSent(id: String) = id in sent
    fun changed(id: String, now: String? = null) {
        if (AppConfig.demo || Api.token == null || id !in sent) return
        val new = now ?: id
        sent = sent + new
        waiting = waiting + ((waiting.entries.firstOrNull { it.value == id }?.key ?: id) to new)
        Store.scope.launch { flush() }
    }
    private var busy = false
    suspend fun flush() {
        if (!Chats.isOn || busy || Api.token == null || waiting.isEmpty()) return
        busy = true
        try {
            val me = Chats.myId
            while (true) {
                val (old, new) = waiting.entries.firstOrNull()?.toPair() ?: break
                val p = plan(new)
                // Null: it's off.
                val s = quiet { Api.send("PUT", "/chats/my-trips/$old", buildJsonObject { put("trip", p?.let { Api.body(it) } ?: JsonNull); put("tripId", new) }) } ?: return
                if (s >= 500 || s == 429 || Chats.myId != me) return
                // Changed again while it was on its way: once more, under the id it now has there.
                val now = waiting[old]; var left = waiting - old
                if (now != null && (now != new || plan(now) != p)) left = left + (new to now)
                waiting = left
            }
        } finally { busy = false }
    }
    /** What friends added to a trip of yours, in every chat it's in. */
    suspend fun added(id: String): List<ChatTrip.Added> {
        if (!Chats.isOn || id !in sent || Api.token == null) return emptyList()
        return quiet { Api.call<JsonElement>("GET", "/chats/my-trips/$id") }?.rows("stops")?.mapNotNull(ChatTrip.Added::of) ?: emptyList()
    }
}
