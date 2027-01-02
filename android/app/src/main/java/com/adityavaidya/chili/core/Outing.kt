package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant

/*
 * Shared visits (Outings.swift). Shared by everyone who was there: the place, the day, who came, the ratings and the bill.
 * Each person's own: their rating, rank, vibes, what they had and their note. Server: server/src/routes/outings.ts.
 */

@Serializable
data class Outing(
    val id: String,
    val place: PlaceDTO,
    @Serializable(with = InstantSerializer::class) val visitDate: Instant,
    val moment: String? = null,
    val guests: List<String>? = null,
    val you: You,
    val invitedBy: Friend? = null,
    val people: List<Member> = emptyList(),
    val media: List<Media>? = null,
    val bill: OutingBill? = null,
    val shares: List<Share>? = null,
    val yourShare: Double? = null,
    val yourMatch: String? = null,
    val edited: Edited? = null,
    @Serializable(with = InstantSerializer::class) val updatedAt: Instant? = null,
    val guestVerdicts: List<GuestVerdict>? = null,
    /** Who paid the bill, who has paid them back, and who says they have (TheTab keys). */
    val paidBy: String? = null,
    val paid: List<String>? = null,
    val claimed: List<String>? = null,
    /** What you said on the web page before you had Chili: where your rating starts. */
    val yourVerdict: Int? = null,
) {
    @Serializable
    data class You(val status: String, val clientKey: String? = null, val accepted: Boolean? = null)

    @Serializable
    data class Member(
        val id: String,
        val name: String,
        val avatarVersion: Long? = null,
        val status: String,
        val visitId: String? = null,
        val verdict: Int? = null,
        /** The name they were typed in under, when they came through a link: "Zed", who turned out to be Cleo. */
        val was: String? = null,
        /** They've rated it. */
        val rated: Boolean? = null,
        /** What they had and wrote down, when their visit is open to everyone on it. */
        val dishes: List<Dish>? = null,
        val ordered: String? = null,
        val note: String? = null,
    ) {
        @Serializable data class Dish(val name: String, val qty: Int? = null)
        /** "Burrata, 2 Negroni" */
        val had: String? get() = (dishes ?: emptyList()).joinToString(", ") { if ((it.qty ?: 1) > 1) "${it.qty} ${it.name}" else it.name }.ifEmpty { ordered?.ifEmpty { null } }
        val wrote: String? get() = note?.takeIf { it.isNotBlank() }
        /** For TalkBack: "Ana: Obsessed. Had Burrata. Sit by the window" */
        val saidAloud: String get() = listOfNotNull(rating?.let { "$first: ${it.word}" } ?: first, had?.let { L("Had %@", it) }, wrote).joinToString(". ")
        /** A name typed on the visit that means them. */
        fun answers(typed: String): Boolean = PastVisits.sameName(typed, name) || (was != null && was.equals(typed.trim(), ignoreCase = true))
        val friend: Friend get() = Friend(id = id, name = name, avatarVersion = avatarVersion)
        val first: String get() = FirstName.of(name)
        val rating: Rating? get() = verdict?.let { v -> Rating.entries.firstOrNull { it.raw == v } }
        val joined: Boolean get() = status == "joined"
    }

    /** Somebody who rated it on the web page their link opens, without Chili. */
    @Serializable data class GuestVerdict(val name: String, val verdict: Int)
    @Serializable data class Media(val id: String, val userId: String, val kind: String, val url: String, val mine: Boolean? = null)
    @Serializable data class Share(val userId: String? = null, val name: String? = null, val amount: Double)
    @Serializable
    data class Edited(val by: Friend, @Serializable(with = InstantSerializer::class) val at: Instant, val what: List<String>? = null) {
        /** "the date", "the date and the bill"; "the shared details" when the server didn't say. */
        val words: String get() {
            val w = (what ?: emptyList()).mapNotNull { k ->
                when (k) {
                    "place" -> L("the place"); "date" -> L("the date"); "time" -> L("the time of day")
                    "bill" -> L("the bill"); "who" -> L("who came"); else -> null
                }
            }
            return if (w.isEmpty()) L("the shared details") else list(w)
        }
    }

    val youSaid: Rating? get() = yourVerdict?.let { v -> Rating.entries.firstOrNull { it.raw == v } }
    fun ratingOfGuest(name: String): Rating? =
        guestVerdicts?.firstOrNull { it.name.equals(name, ignoreCase = true) }?.let { g -> Rating.entries.firstOrNull { it.raw == g.verdict } }

    val invited: Boolean get() = you.status == "invited"
    /** You've said you were there: all that's left is your rating, if you want to give one. */
    val accepted: Boolean get() = !invited || you.accepted == true || OutingStore.saidYes(id)
    /** Everyone who came, by first name: Chili friends, then the names typed in. */
    val names: List<String> get() = people.map { it.first } + guestNames
    /** The typed-in names that aren't someone already here: the person wins over a name. */
    val guestNames: List<String> get() {
        val me = Session.user?.displayName
        val out = mutableListOf<String>()
        for (g in guests ?: emptyList()) {
            if (people.any { it.answers(g) }) continue
            if (me != null && PastVisits.sameName(g, me)) continue
            if (out.any { it.equals(g, ignoreCase = true) }) continue
            out.add(g)
        }
        return out
    }
    /** Everyone but you, as faces: people on Chili, then the names typed in. */
    val faces: List<Friend> get() = people.map { it.friend } + guestNames.map { Friend(id = "contact-$it", name = it) }
    val inviterName: String get() = invitedBy?.let { FirstName.of(it.name) } ?: L("A friend")

    companion object {
        /** "Priya and Arjun", "Priya, Arjun and Mei". */
        fun list(names: List<String>): String = Facts.andList(names)

        /** A friend's own list of who came, once each: "Ben" typed beside "Ben Tan" is Ben Tan. */
        fun once(names: List<String>): List<String> {
            val out = mutableListOf<String>()
            for (n in names) {
                if (out.any { it.equals(n, ignoreCase = true) }) continue
                if (!n.contains(" ") && names.count { it.contains(" ") && PastVisits.sameName(n, it) } == 1) continue
                out.add(n)
            }
            return out
        }
    }
}

@Serializable data class OutingAnswer(val outing: Outing)

/** "Is Meera Shah “mshah99”?": a name you typed on a visit, and the friend whose username it is. Only you can say. */
@Serializable
data class WhoQuestion(val clientKey: String, val place: String, @Serializable(with = InstantSerializer::class) val visitDate: Instant, val name: String, val person: Friend) {
    val id: String get() = "$clientKey|$name|${person.id}"
    /** Their first name, or all of it when that's the name you typed: "Is Meera Shah “Meera”?" */
    val who: String get() = if (name.trim().split(" ").first().equals(person.name.split(" ").first(), ignoreCase = true)) person.name else FirstName.of(person.name)
}

/** The shared visits you're in and the ones waiting on you. */
object OutingStore {
    /** Tagged by a friend, not rated yet: "were you there?" first, and after a yes your rating. */
    var invites by mutableStateOf(listOf<Outing>())
    var byId by mutableStateOf(mapOf<String, Outing>())
        private set
    /** Names you typed that may be a new friend: yours to say. */
    var who by mutableStateOf(listOf<WhoQuestion>()); private set
    /** Answered here, the answer still on its way. */
    private var whoSent = setOf<String>()

    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private class Kept(val key: String) {
        private val state = mutableStateOf<Set<String>?>(null)
        var all: Set<String>
            get() = state.value ?: (prefs.getStringSet(key, emptySet())!!.toSet())
            set(v) { state.value = v; prefs.edit().putStringSet(key, v).apply() }
    }
    /** The ones you've said yes to on this phone, and the ones you don't want to rate. Each with whose account it was. */
    private val yes = Kept("outing.invites.yes")
    private val skipped = Kept("outing.invites.skipped")
    private fun mine(id: String) = (Session.user?.id ?: "") + "|" + id
    fun saidYes(id: String): Boolean = mine(id) in yes.all

    /** Sign-out: visits the last person was tagged on. What they answered stays, under their own account. */
    fun reset() { invites = emptyList(); byId = emptyMap(); who = emptyList(); whoSent = emptySet() }
    /** Shown at once; the server's copy follows. */
    fun patch(id: String, change: (Outing) -> Outing) { byId[id]?.let { byId = byId + (id to change(it)) } }
    fun forget(id: String) { byId = byId - id }

    suspend fun load() {
        if (AppConfig.demo) { loadDemo(); return }
        if (Api.token == null) return
        val asked = Store.changeMark; val account = Store.owner
        val r = quiet { Api.call<JsonElement>("GET", "/outings") } ?: return
        if (Store.owner != account) return
        val ins = lossyList<Outing>(r.field("invites")); val outs = lossyList<Outing>(r.field("outings"))
        // Answered here and still on its way up: done, whatever the server's copy says.
        val answered = Store.visits.mapNotNull { it.outingId }.toSet()
        invites = ins.filter { mine(it.id) !in skipped.all && it.id !in answered }
        take(r.field("who"))
        // A yes the server missed (you were offline) goes up again.
        for (o in ins) if (o.you.accepted == false && saidYes(o.id)) sendYes(o.id)
        FirstName.meet((ins + outs).flatMap { it.faces })
        byId = byId + (ins + outs).associateBy { it.id }
        for (o in ins + outs) { Store.nameGuests(o); Store.takeShare(o, asked) }
    }

    /** The shared visit as the server has it now, with what follows from it on this phone. */
    suspend fun get(id: String): Outing? {
        if (AppConfig.demo) { loadDemo(); return byId[id] }
        val asked = Store.changeMark; val who = Store.owner
        val r = quiet { Api.call<OutingAnswer>("GET", "/outings/$id") }
        if (r == null || Store.owner != who) return byId[id]
        FirstName.meet(r.outing.faces)
        byId = byId + (id to r.outing)
        Store.nameGuests(r.outing)
        Store.takeShare(r.outing, asked)
        if (!r.outing.invited) invites = invites.filter { it.id != id }
        return r.outing
    }

    /** The bill on a visit you've said yes to, for the form. The yes goes along again: until it's there the bill isn't shown. */
    suspend fun billAfterYes(id: String): OutingBill? = afterYes(id)?.bill
    /** The visit as the server shows it once you've said yes. */
    suspend fun afterYes(id: String): Outing? {
        if (AppConfig.demo) return byId[id]
        val account = Store.owner
        return quiet { Api.call<OutingAnswer>("POST", "/outings/$id/accept") }?.takeIf { Store.owner == account }?.outing
    }
    private fun sendYes(id: String) { if (!AppConfig.demo) Store.scope.launch { quiet { Api.send("POST", "/outings/$id/accept") } } }

    /** "Yes, I was there." True when there's a rating to add. Logged it yourself that day already: yours is linked and keeps its rating, and this is false. */
    fun accept(o: Outing): Boolean {
        val own = o.yourMatch?.let { m -> Store.visits.firstOrNull { it.id == m && it.outingId == null } }
        if (own != null) {
            Store.link(own.id, o); joined(o.id)
            Store.banner = L("Linked with %@'s visit.", o.inviterName)
            return false
        }
        yes.all = yes.all + mine(o.id)
        sendYes(o.id)
        return true
    }

    /** Your verdict and nothing else: the place, the day, the time of day and who came are already known. */
    fun rate(o: Outing, r: Rating) {
        // Rated twice (a second tap, or the form saved it first): one visit is enough.
        if (Store.visits.any { it.outingId == o.id }) { joined(o.id); return }
        // Friends by the name you know them by, as the form saves them.
        val names = o.people.map { m -> Store.friends.firstOrNull { it.id == m.id }?.name ?: m.name } + o.guestNames
        val place = o.place.place
        Store.log(Visit.make(java.util.UUID.randomUUID().toString(), place, o.visitDate, o.moment?.takeIf { it.isNotEmpty() } ?: place.experience.moment(o.visitDate),
            r, null, emptyList(), emptyMap(), "", names, outingId = o.id, withIds = o.people.map { it.id }).copy(openTable = true /* the page they rate it on says so */), null)
        joined(o.id)
    }

    private fun take(questions: JsonElement?) {
        who = lossyList<WhoQuestion>(questions).filter { it.id !in whoSent }
        FirstName.meet(who.map { it.person })
    }

    /** Yes: they take that name's place on your visit, with its part of the bill, and are asked if they were there. No: it isn't asked again. */
    suspend fun answer(q: WhoQuestion, yes: Boolean) {
        who = who.filter { it.id != q.id }
        if (AppConfig.demo) return
        whoSent = whoSent + q.id
        val account = Store.owner
        Store.saving {
            val (status, data) = Api.sendReading("POST", "/outings/who", buildJsonObject { put("clientKey", q.clientKey); put("name", q.name); put("personId", q.person.id); put("yes", yes) })
            if (Store.owner != account) return@saving
            if (status !in 200..299 && status != 409) throw ApiError.Offline
            whoSent = whoSent - q.id
            val r = runCatching { Api.json.parseToJsonElement(data) }.getOrNull() ?: return@saving
            take(r.field("who"))
            val o = r.field("outing")?.let { e -> runCatching { Api.json.decodeFromJsonElement(Outing.serializer(), e) }.getOrNull() } ?: return@saving
            byId = byId + (o.id to o)
            Store.nowShared(q.clientKey, o)
            Store.banner = L("%@ will be asked if they were there.", q.who)
        }
    }

    /** You were there but don't want to rate it: it stops waiting on you. Your yes stands. */
    fun skip(id: String) { skipped.all = skipped.all + mine(id); invites = invites.filter { it.id != id } }

    /** "Wasn't me": the tag goes, and nobody can tag you on this one again. */
    suspend fun decline(id: String) {
        invites = invites.filter { it.id != id }; forget(id)
        if (AppConfig.demo) return
        Store.saving { val s = Api.send("POST", "/outings/$id/decline"); if (s >= 500 || s == 429) throw ApiError.Offline }
    }

    /** You added your rating (or linked your own visit): it's yours now, no longer waiting. */
    fun joined(id: String) {
        invites = invites.filter { it.id != id }; forget(id)
        if (AppConfig.demo) return
        // Once yours is sent, the page and the feed have the two of you on it.
        Store.scope.launch {
            for (n in 0 until 16) {
                val v = Store.visits.firstOrNull { it.outingId == id } ?: return@launch
                if (!Store.visitWaiting(v.id)) break
                delay(500)
            }
            get(id)
            Store.pullFriends()
        }
    }

    // MARK: Guest links

    private fun message(data: String, fallback: String) = runCatching { Api.json.parseToJsonElement(data).str("error") }.getOrNull()?.let(::loc) ?: fallback

    class GuestLink(val text: String? = null, val url: String? = null, val error: String? = null)
    /** A link that puts someone who isn't one of your friends yet on the visit, on Chili already or not. Made before the visit is saved, it waits, and joins it then. */
    suspend fun guestLink(visitID: String, name: String, place: String): GuestLink {
        if (AppConfig.demo) { val url = AppConfig.apiBase + "/o/demoGuestLink0001"; return GuestLink("I logged this with you on Chili. Add your own rating here: $url", url) }
        val (status, data) = quiet { Api.sendReading("POST", "/outings/by-visit/$visitID/guest-link", buildJsonObject { put("name", name); putJsonObject("place") { put("name", place) } }) }
            ?: return GuestLink(error = L("Couldn't make the link. Check your connection and try again."))
        val r = runCatching { Api.json.parseToJsonElement(data) }.getOrNull(); val text = r?.str("text"); val url = r?.str("url")
        if (status !in 200..299 || text == null || url == null) return GuestLink(error = message(data, L("Couldn't make the link. Try again in a moment.")))
        (r.field("outing") as? JsonObject)?.let { o -> o.str("id")?.let { id ->
            forget(id)
            val v = Store.visits.firstOrNull { it.id == visitID }
            if (v != null && v.outingId == null) {
                Store.link(visitID, id)
                // Shared by this link, and until now the split was only on this phone: it goes along.
                if ((o["bill"] == null || o["bill"] is JsonNull) && v.bill != null) Store.shareOuting(visitID)
            }
        } }
        return GuestLink(text, url)
    }
    private val guest = Regex("""https?://[^\s/]+/o/([A-Za-z0-9_-]{16})(?![A-Za-z0-9_-])""")
    /** The guest link in a message or on the clipboard: https://…/o/TOKEN. */
    fun guestLinkIn(text: String): String? = guest.find(text)?.value

    class Claimed(val outingId: String? = null, val error: String? = null, /** No signal: the link is still good and goes up again later. */ val unsent: Boolean = false)
    /** A guest link opened in Chili, signed in: you're friends with whoever sent it and tagged on the visit. */
    suspend fun claim(token: String): Claimed {
        if (AppConfig.demo) { loadDemo(); return Claimed("demo-invite") }
        val lost = L("Couldn't open the invite. Check your connection and try again.")
        val (status, data) = quiet { Api.sendReading("POST", "/outings/claim/$token", buildJsonObject { }) } ?: return Claimed(error = lost, unsent = true)
        if (status >= 500 || status == 429) return Claimed(error = lost, unsent = true)
        val r = runCatching { Api.json.parseToJsonElement(data) }.getOrNull()
        // Opened before they'd saved the visit: friends already, and it turns up here by itself.
        if (r?.field("pending")?.toString() == "true") {
            Store.pullFriends()
            Store.banner = L("You and %@ are friends now. Their visit shows up here once they've saved it.", FirstName.of(r.field("friend")?.str("name") ?: ""))
            return Claimed()
        }
        val id = r?.field("outing")?.str("id")
        if (status !in 200..299 || id == null) return Claimed(error = message(data, L("Couldn't open that invite.")))
        forget(id); load()
        return Claimed(id)
    }

    // MARK: Demo

    /** The demo invite comes with a bill (-inviteBill). */
    var inviteBill = false
    private fun loadDemo() {
        if (byId.isNotEmpty()) return
        fun place(id: String) = PlaceDTO.of(DemoSpots.place(id))
        val day = Instant.now().minusSeconds(86_400)
        val invite = Outing("demo-invite", place("burnt-ends"), day, "Dinner", listOf("Sam"), Outing.You("invited"), Friend("f-arjun", "Arjun"),
            listOf(Outing.Member("f-arjun", "Arjun", status = "joined"), Outing.Member("f-mei", "Mei", status = "invited")))
            .let { if (inviteBill) it.copy(bill = OutingBill(DemoSpots.money, 90.0, OutingBill.Mode.Even, listOf(OutingBill.Part("me"), OutingBill.Part("f-arjun"))), yourShare = 45.0, paidBy = "u:f-arjun") else it }
        val shared = Outing("demo-outing", place("cicheti"), day.minusSeconds(86_400), "Dinner", listOf("Sam"), Outing.You("joined", "demo-cicheti-2"),
            people = listOf(Outing.Member("f-priya", "Priya", status = "joined", visitId = "fv-priya", verdict = 5, dishes = listOf(Outing.Member.Dish("Burrata", 1), Outing.Member.Dish("Negroni", 2)), note = "Ask for the table by the window."), Outing.Member("f-arjun", "Arjun", status = "joined", visitId = "fv-arjun", verdict = 4)),
            media = emptyList(), bill = OutingBill(DemoSpots.money, 186.0, OutingBill.Mode.Percent, listOf(OutingBill.Part("me", value = 40.0), OutingBill.Part("f-priya", value = 30.0), OutingBill.Part("f-arjun", value = 30.0))),
            shares = listOf(Outing.Share("me", amount = 74.4), Outing.Share("f-priya", amount = 55.8), Outing.Share("f-arjun", amount = 55.8)), yourShare = 74.4,
            edited = Outing.Edited(Friend("f-priya", "Priya"), day, listOf("date")))
        invites = listOf(invite); byId = mapOf(invite.id to invite, shared.id to shared)
    }
}

/** Null when it didn't go through; a cancelled job still stops. */
suspend fun <T> quiet(work: suspend () -> T): T? = try { work() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

/** Asked before deleting your visit to a shared one: yours goes, theirs stay (Outing.deleteQuestion). */
fun deleteQuestion(v: Visit): String {
    val plain = L("Delete this visit and its photos?")
    val id = v.outingId ?: return plain
    // Not loaded yet: who else has it isn't known, so nobody is named.
    val o = OutingStore.byId[id] ?: return L("Delete your visit? Everyone else keeps theirs.")
    // Only invited so far: they have nothing to keep, and the invitation goes with your visit.
    val others = o.people.filter { it.joined }.map { it.first }
    if (others.isEmpty()) return plain
    val q = if (others.size == 1) L("Delete your visit? %@ keeps theirs.", others[0]) else L("Delete your visit? %@ keep theirs.", Outing.list(others))
    // The server keeps a bill somebody paid on both tabs until it's settled, whoever deletes their visit.
    return if (o.bill != null && o.paidBy != null) q + " " + L("The bill stays on your tab until it's settled.") else q
}

/** Shared-visit tags that have already opened by themselves, so each one does it only once. */
object OutingInviteNudge {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val seen: List<String> get() = prefs.getString("outing.invites.opened", null)?.split(",")?.filter { it.isNotEmpty() } ?: emptyList()
    /** The newest tag from the last week that hasn't opened yet. Older ones wait quietly in Waiting on you. */
    fun next(invites: List<Outing>): Outing? { val done = seen.toSet(); val week = Instant.now().minusSeconds(7 * 86_400); return invites.filter { it.id !in done && !it.accepted && it.visitDate > week }.maxByOrNull { it.visitDate } }
    fun opened(id: String) { prefs.edit().putString("outing.invites.opened", (seen + id).takeLast(200).joinToString(",")).apply() }
    fun wasOpened(id: String) = id in seen
}

/** Asks the server every few seconds, while Chili is open, whether anything about your people changed. One short answer, and only a change fetches the rest. */
object Pulse {
    private var stamp: String? = null
    private var whose: String? = null
    class Beat(val changed: Boolean, val first: Boolean, val wait: Double)
    suspend fun beat(): Beat {
        if (AppConfig.demo || Api.token == null) return Beat(false, false, 6.0)
        val who = Store.owner
        val r = quiet { withTimeout(8_000) { Api.call<JsonElement>("GET", "/pulse") } } ?: return Beat(false, false, 8.0)
        if (Store.owner != who) return Beat(false, false, 1.0)   // signed in meanwhile: asked again as them
        val now = r.str("stamp") ?: return Beat(false, false, 8.0)
        val first = stamp == null || whose != who; val changed = first || stamp != now
        stamp = now; whose = who
        return Beat(changed, first, (r.field("every")?.toString()?.toDoubleOrNull() ?: 6.0).coerceIn(3.0, 120.0))
    }
}

/** Everyone on a visit but you, once each, with their photo when we have it. A shared visit can have people your own copy doesn't name yet. */
fun companyFaces(v: Visit, outing: Outing?): List<Friend> {
    val members = outing?.people ?: emptyList(); val out = mutableListOf<Friend>()
    fun add(f: Friend) { if (out.none { it.id == f.id }) out.add(f) }
    for ((key, name) in Store.company(v)) {
        val f = if (key.startsWith("u:")) Store.friends.firstOrNull { "u:" + it.id == key } else null
        add(f ?: members.firstOrNull { it.answers(name) }?.friend ?: Friend("contact-$name", name))
    }
    members.forEach { add(it.friend) }
    // A guest a friend added. Not while yours is on its way up: you may have just taken them off.
    if (outing != null && !v.isJustMe && !Store.sharedPartWaiting(v.id)) for (g in outing.guestNames) if (out.none { it.name.equals(g, true) }) add(Store.friend(g) ?: Friend("contact-$g", g))
    return out
}

object PastVisits {
    /**
     * "Priya", "priya s" and "Priya Shah" are the same person. "Priya Kumar" isn't, though she shares the first name.
     * The server's rule is the same (friendForName in server/src/lib/outings.ts).
     */
    fun sameName(typed: String, full: String): Boolean {
        val t = typed.trim().lowercase(); val f = full.trim().lowercase()
        if (t.isEmpty() || f.isEmpty()) return false
        if (t == f) return true
        val a = t.split(" ").filter { it.isNotEmpty() }; val b = f.split(" ").filter { it.isNotEmpty() }
        if (a.firstOrNull() != b.firstOrNull()) return false
        if (a.size > 1 && b.size > 1 && a.last() == b.last()) return true   // a middle name only one of them has
        // Word by word as far as the shorter one goes, "S" and "S." standing for "Shah".
        return a.zip(b).drop(1).all { (x0, y0) ->
            val x = x0.removeSuffix("."); val y = y0.removeSuffix(".")
            x.startsWith(y) || y.startsWith(x)
        }
    }
}
