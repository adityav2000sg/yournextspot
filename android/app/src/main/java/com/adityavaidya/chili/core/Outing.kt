package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.serialization.Serializable
import java.time.Instant

/*
 * Shared visits (Outings.swift). Shared by everyone who was there: the place, the day, who came, the ratings and the bill.
 * Each person's own: their rating, rank, vibes, what they had and their note. Server: server/src/routes/outings.ts.
 * The model is here because the store needs it; the screens and the rest of OutingStore come with the Friends work.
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
        /** Their verdict is in, whether or not you may see it yet. */
        val rated: Boolean? = null,
    ) {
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
    /** First names of whoever has rated it already, for "Priya's rating is in". */
    val alreadyRated: List<String> get() = people.filter { it.rated == true || it.rating != null }.map { it.first }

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

/** The shared visits you're in and the ones waiting on you. The part the store needs; the rest comes with the Friends work. */
object OutingStore {
    /** Tagged by a friend, not rated yet. */
    var invites by mutableStateOf(listOf<Outing>())
    var byId by mutableStateOf(mapOf<String, Outing>())
        private set
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private fun mine(id: String) = (Session.user?.id ?: "") + "|" + id
    fun saidYes(id: String): Boolean = prefs.getStringSet("outing.invites.yes", emptySet())!!.contains(mine(id))

    fun reset() { invites = emptyList(); byId = emptyMap() }
    fun patch(id: String, change: (Outing) -> Outing) { byId[id]?.let { byId = byId + (id to change(it)) } }
    fun forget(id: String) { byId = byId - id }

    /** The shared visit as the server has it now, with what follows from it on this phone. */
    suspend fun get(id: String): Outing? {
        if (AppConfig.demo) return byId[id]
        val asked = Store.changeMark; val who = Store.owner
        val r = runCatching { Api.call<OutingAnswer>("GET", "/outings/$id") }.getOrNull()
        if (r == null || Store.owner != who) return byId[id]
        FirstName.meet(r.outing.faces)
        byId = byId + (id to r.outing)
        Store.nameGuests(r.outing)
        Store.takeShare(r.outing, asked)
        if (!r.outing.invited) invites = invites.filter { it.id != id }
        return r.outing
    }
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
