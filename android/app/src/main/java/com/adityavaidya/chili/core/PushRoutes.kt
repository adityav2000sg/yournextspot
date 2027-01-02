package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import java.time.Instant

/** Where a notification or a row in Activity leads (PushRoutes.swift). */
object PushRoutes {
    /** Handles the server's push kinds. false for anything it doesn't know. */
    fun open(kind: String?, info: Map<String, String>, title: String): Boolean {
        fun has(k: String) = info[k]?.takeIf { it.isNotEmpty() }
        val go: (suspend () -> Unit) -> Unit = { f -> Store.scope.launch { f() } }
        when (kind) {
            "chili", "comment" -> {
                val id = has("visitId") ?: run { AppRouter.tab = "friends"; return true }
                if (kind == "comment") Reactions.expectComments(id)
                // Someone you follow who isn't a friend: this phone doesn't keep their visits, so the push says whose it is.
                val owner = has("ownerId")
                if (Follows.on && owner != null && owner != Session.user?.id) { AppRouter.tab = "friends"; go { openFriendsVisit(id, owner) } } else go { openVisit(id) }
            }
            "because", "visit" -> { AppRouter.tab = "friends"; val id = has("visitId"); val owner = has("userId"); if (id != null && owner != null) go { openFriendsVisit(id, owner) } }
            "chat" -> {
                AppRouter.tab = "friends"
                val id = has("friendId") ?: return true
                AppRouter.openChat = Store.friends.firstOrNull { it.id == id } ?: Friend(id, if (Chats.crewId(id) == null) title else info["crewName"] ?: title)
            }
            "joined" -> { AppRouter.tab = "friends"; has("userId")?.let { AppRouter.openJoined = AppRouter.Joined(it, info["name"] ?: joinedName(title)) } }
            "friends" -> when {
                info["event"] == "followRequest" -> { AppRouter.tab = "friends"; AppRouter.openRequests = true; go { Follows.loadRequests() } }
                info["event"] == "followed" || info["event"] == "followYes" -> {
                    AppRouter.tab = "friends"
                    // The push says who by id: their name and face come with their page.
                    has("userId")?.let { id -> go { FriendProfiles.loadPage(Friend(id, "")); val p = FriendProfiles.pages[id]?.person; if (p != null) AppRouter.openPerson = p else AppRouter.openActivity = true } }
                }
                info["event"] == "request" || title.contains("wants to be friends", true) -> { AppRouter.tab = "friends"; AppRouter.openRequests = true; go { Store.pullFriends() } }
                else -> return false
            }
            "digest" -> AppRouter.tab = "friends"
            "crew" -> { AppRouter.tab = "friends"; has("crewId")?.let { AppRouter.openCrew = it } }
            "tab" -> { AppRouter.tab = "friends"; AppRouter.openTab = true }
            "hottakes" -> { AppRouter.tab = "passport"; AppRouter.openRecap = true }
            "newyear" -> { if (has("crewId") != null) return open("crew", info, title); AppRouter.tab = "home" }
            "list" -> {
                // A list you edit with friends: the push names its server id. Not here yet: catch up first, then open it.
                val id = has("listId") ?: run { AppRouter.tab = "home"; return true }
                val l = Store.list(id) ?: Store.lists.firstOrNull { it.id == id }
                if (l != null) AppRouter.openList = l.id else { AppRouter.tab = "home"; go { Store.refresh(); Store.list(id)?.let { AppRouter.openList = it.id } } }
            }
            else -> return false
        }
        return true
    }

    /** "Sam just joined Chili" → "Sam". */
    fun joinedName(title: String) = if (title.endsWith(" just joined Chili")) title.removeSuffix(" just joined Chili").trim() else ""

    /** The visit a like or comment is about: yours (its place page, then the visit) or a friend's (their take). */
    suspend fun openVisit(serverId: String) {
        if (openOwn(serverId) || openFriends(serverId)) return
        // Not on this phone yet: catch up, then try again.
        Store.pullFriends()
        if (openFriends(serverId)) return
        Store.refresh()
        if (openOwn(serverId)) return
        AppRouter.tab = "friends"
    }

    /** A friend's visit that may be older than the feed on this phone: asked for by itself when it isn't here. */
    suspend fun openFriendsVisit(id: String, owner: String) {
        if (openFriends(id)) return
        try {
            val friends = !Follows.on || Store.friends.any { it.id == owner }
            val r = Api.call<JsonElement>("GET", "/${if (friends) "friends" else "people"}/$owner/visits/$id")
            val who = Api.json.decodeFromJsonElement(Friend.serializer(), r.field("friend")?.takeIf { it is kotlinx.serialization.json.JsonObject } ?: r.field("person") ?: throw ApiError.Decoding)
            val v = Api.json.decodeFromJsonElement(FriendProfile.Item.serializer(), r.field("visit") ?: throw ApiError.Decoding)
            val day = v.visitDate ?: v.month?.let(VisitMonth::date) ?: Instant.now()
            AppRouter.openFriendVisit = FriendVisit(id = v.visitId, friend = who, place = v.place.place, visitDate = day, createdAt = day, rating = Rating.of(v.verdict), note = v.note ?: "",
                withYou = r.field("visit")?.field("withYou")?.toString()?.toBooleanStrictOrNull(), outingId = r.field("visit")?.str("outingId"), sealed = v.sealed, month = if (v.visitDate == null) v.month else null)
        } catch (e: kotlinx.coroutines.CancellationException) { throw e }
        catch (e: Exception) { Store.banner = if (e is ApiError && e.retryable) e.text else L("That visit isn't there any more.") }
    }

    private fun openOwn(serverId: String): Boolean {
        val key = Reactions.clientKey(serverId) ?: return false
        val v = Store.visits.firstOrNull { it.id == key } ?: return false
        AppRouter.ownVisitToOpen = key
        AppRouter.open(Route.Place(v.place))
        return true
    }

    private fun openFriends(serverId: String): Boolean {
        val v = Store.friendVisits.firstOrNull { it.id == serverId } ?: return false
        AppRouter.tab = "friends"; AppRouter.openFriendVisit = v
        return true
    }
}
