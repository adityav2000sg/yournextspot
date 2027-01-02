package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

/*
 * Following people, the way Instagram does it (Follows.swift). You follow someone: a public account at once, a private one
 * when they say yes. Two people who follow each other are friends, and only friends split bills, tag each other and see the
 * day. The rules live on the server (lib/follows.ts); this is what the phone knows and shows.
 */

/** Where the two of you stand. */
@Serializable
data class Relation(val youFollow: Step = Step.None, val followsYou: Step = Step.None, val friends: Boolean = false) {
    @Serializable enum class Step { @SerialName("none") None, @SerialName("requested") Requested, @SerialName("following") Following }
    companion object { val friend = Relation(Step.Following, Step.Following, true) }
}

/** A friend's friend: "none", "incoming" (they asked you), "requested" (you asked) or "friend". */
@Serializable
data class FriendOfFriend(
    val id: String, val name: String, val avatarVersion: Long? = null, val status: String = "none", val username: String? = null,
    /** "public", "private", or null when they haven't chosen. */
    val account: String? = null, val relation: Relation? = null,
) { val person get() = Friend(id = id, name = name, avatarVersion = avatarVersion, username = username) }

/** Someone in a list of people. */
@Serializable
data class PersonCard(
    val id: String, val name: String, val avatarVersion: Long? = null, val username: String? = null, val mutualFriends: Int? = null, val spots: Int? = null,
    /** "public" or "private"; null: not chosen yet. */
    val account: String? = null, val relation: Relation? = null,
    /** You, in somebody else's list. */
    val you: Boolean = false,
) {
    val person get() = Friend(id = id, name = name, avatarVersion = avatarVersion, username = username, mutualFriends = mutualFriends, spots = spots)
    companion object { fun of(p: FriendOfFriend) = PersonCard(p.id, p.name, p.avatarVersion, p.username, account = p.account, relation = p.relation) }
}

/** The top of anyone's page: who they are to you, and their numbers (GET /people/:id). */
@Serializable
data class PersonPage(
    val person: Friend, val account: String? = null,
    /** friend, follower, anyone, or none. */
    val sees: String, val relation: Relation, val muted: Boolean? = null, val followerCount: Int? = null, val followingCount: Int? = null,
    val followedBy: Known? = null,
    /** How many spots, said even when you can't see them. */
    val spots: Int? = null,
) {
    @Serializable data class Known(val count: Int, val people: List<Friend> = emptyList())
    val open get() = sees != "none"
    /** Their lists of people open for whoever sees their visits, unless they closed them in an older version. */
    val listsOpen get() = open && account != null && followedBy != null
}

@Serializable internal data class StatusSaid(val status: String)
internal val noBody = JsonObject(emptyMap())

object Follows {
    /** The server can switch following off for everyone. Then all of this is hidden, and friends work as they always have. */
    val on: Boolean get() = !AppConfig.demo && Session.user?.follows == true

    private var known by mutableStateOf(mapOf<String, Relation>())
    /** Everyone waiting for your yes to follow you. Friend requests from before are in Store.incoming. */
    var asking by mutableStateOf(listOf<PersonCard>()); private set

    /** The ones you said yes to while looking. The server no longer lists them, but their row stays, so Follow back can't vanish under your thumb. They go when you leave. */
    private var answered = setOf<String>()
    private var looking = setOf<String>()

    fun reset() { known = emptyMap(); asking = emptyList(); answered = emptySet() }
    /** Friends' card and the requests page both show these rows. Going from one to the other isn't leaving. */
    fun opened(page: String) { looking = looking + page }
    fun left(page: String) {
        looking = looking - page; if (looking.isNotEmpty() || answered.isEmpty()) return
        asking = asking.filter { it.id !in answered }; answered = emptySet()
    }

    /** Friends are known best by the friends list; anyone else as last heard. */
    fun relation(id: String): Relation? = if (Store.friends.any { it.id == id }) Relation.friend else known[id]
    fun learn(id: String, r: Relation?) { if (r != null && known[id] != r) known = known + (id to r) }
    fun learn(people: List<PersonCard>) { for (p in people) learn(p.id, p.relation) }
    fun drop(id: String) { known = known - id; answered = answered - id; asking = asking.filter { it.id != id } }

    /** Still waiting for an answer. One just answered stays in `asking`, so its row can offer Follow back. */
    val waiting: List<PersonCard> get() = asking.filter { relation(it.id)?.followsYou == Relation.Step.Requested }

    suspend fun loadRequests() {
        if (!on || Api.token == null) return
        val who = Store.owner
        // One lost answer would hide a question from you until the next look, minutes later: asked again first.
        var got: JsonElement? = null
        for (n in 0 until 3) {
            if (got != null || Store.owner != who) break
            if (n > 0) delay(2000)
            got = try { Api.call<JsonElement>("GET", "/follow-requests") } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
        }
        val r = got ?: return
        if (Store.owner != who) return
        // An answer that left the server before your yes reached it still calls them waiting: your yes is newer.
        val people = lossyList<PersonCard>(r.field("people")).filter { it.id !in answered }
        val old = Store.incoming.map { it.id }.toSet(); val gone = Store.hiddenPeople
        learn(people)
        val now = people.filter { it.id !in old && it.id !in gone }.toMutableList()
        asking.forEachIndexed { i, p -> if (p.id in answered && p.id !in gone) now.add(minOf(i, now.size), p) }
        asking = now
    }

    /** Follow, or ask to. Says where that left the two of you, null when it didn't go through. */
    suspend fun follow(p: Friend): Relation? {
        val ok = Store.saving(L("That didn't go through.")) {
            val r = Api.call<StatusSaid>("POST", "/follow/${p.id}", noBody)
            var now = (known[p.id] ?: Relation()).copy(youFollow = if (r.status == "requested") Relation.Step.Requested else Relation.Step.Following, friends = r.status == "friends")
            if (now.friends) now = now.copy(followsYou = Relation.Step.Following)
            known = known + (p.id to now)
            if (r.status == "requested") Links.askForPush()
            // A yes makes you friends, and someone who hasn't chosen an account gets a friend request: both are in the friends list.
            if (r.status != "following") Store.pullFriends()
            Session.refresh()
        }
        return if (ok) relation(p.id) else null
    }

    /** Stop following, or take the request back. They aren't told. */
    suspend fun unfollow(p: Friend) {
        Store.saving(L("That didn't go through.")) {
            Api.empty("DELETE", "/follow/${p.id}")
            var now = relation(p.id) ?: Relation()
            // They go on following you, unless you've never chosen an account: then nobody was ever told you had followers.
            if (now.friends && Session.user?.account == null) now = now.copy(followsYou = Relation.Step.None)
            ended(p, now.friends, now.copy(youFollow = Relation.Step.None, friends = false))
        }
    }

    /** They stop following you. They aren't told, and you go on following them. */
    suspend fun remove(p: Friend, account: String?) {
        Store.saving(L("That didn't go through.")) {
            Api.empty("DELETE", "/followers/${p.id}")
            var now = relation(p.id) ?: Relation()
            if (now.friends && account == null) now = now.copy(youFollow = Relation.Step.None)
            ended(p, now.friends, now.copy(followsYou = Relation.Step.None, friends = false))
        }
    }

    private suspend fun ended(p: Friend, wereFriends: Boolean, now: Relation) {
        known = known + (p.id to now)
        if (wereFriends) Store.friendEnded(p) else Store.outgoingEnded(p)
        FriendProfiles.forget(p.id)
        Session.refresh()
        if (wereFriends) Store.pullFriends()
    }

    suspend fun answer(p: Friend, yes: Boolean) {
        val was = known[p.id] ?: Relation(followsYou = Relation.Step.Requested)
        known = known + (p.id to was.copy(followsYou = if (yes) Relation.Step.Following else Relation.Step.None))
        if (yes && looking.isNotEmpty()) answered = answered + p.id
        val ok = Store.saving(L("That didn't go through.")) {
            if (yes) {
                val r = Api.call<StatusSaid>("POST", "/followers/${p.id}/accept", noBody)
                if (r.status == "friends") { known = known + (p.id to Relation.friend); Store.pullFriends() }
            } else {
                Api.empty("DELETE", "/followers/${p.id}")
                asking = asking.filter { it.id != p.id }
            }
            Session.refresh()
        }
        if (!ok) { known = known + (p.id to was); answered = answered - p.id }
    }

    /** "Your 2 waiting requests will be accepted." Going public says yes to everyone waiting. Empty when nobody is. */
    val waitingLine: String get() {
        val n = Store.incoming.size + waiting.size
        return if (n == 0) "" else L("Your %lld waiting requests will be accepted.", n)
    }
}

/** What each kind of account means, in the same words everywhere it's chosen. */
object AccountWords {
    val isPublic get() = L("Anyone on Chili can follow you and see your spots, photos and verdicts.")
    val isPrivate get() = L("Only people you say yes to see your spots, photos and verdicts.")
    /** Never shown to anyone but friends, whatever you choose. */
    val closer get() = L("Friends are people who follow each other. Only they see the exact day. \"Just me\" visits never show.")
}
