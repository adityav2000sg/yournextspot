package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import java.time.Instant
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/*
 * Activity (Activity.swift): what friends did about you, newest first (GET /activity). Likes, comments and replies, friend
 * requests and yeses, who joined, and who logged somewhere with you. Opening the page marks it all seen.
 */
@Serializable
data class ActivityItem(
    val id: String, val kind: String, val by: Friend, val visitId: String? = null, val visitOwnerId: String? = null, val placeName: String? = null, val text: String? = null,
    @Serializable(with = InstantSerializer::class) val createdAt: Instant,
    /** Where you stand now, on who followed you and who said yes. */
    val relation: Relation? = null,
) {
    enum class Kind(val raw: String) {
        Like("like"), Comment("comment"), Reply("reply"), Request("request"), Yes("yes"), Added("added"), Joined("joined"), Outing("outing"), Because("because"),
        Followed("followed"), FollowRequest("followRequest"), FollowYes("followYes")
    }
    /** null for something this version doesn't know yet: the row is left out. */
    val what: Kind? get() = Kind.entries.firstOrNull { it.raw == kind }
}

internal fun JsonElement.str(name: String): String? = (field(name) as? kotlinx.serialization.json.JsonPrimitive)?.takeIf { it.isString }?.content
internal fun JsonElement.int(name: String): Int? = (field(name) as? kotlinx.serialization.json.JsonPrimitive)?.content?.toDoubleOrNull()?.toInt()

/** A date as the server's `before` reads it, to the millisecond. */
object FeedDate {
    private val f = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", java.util.Locale.ROOT).withZone(ZoneOffset.UTC)
    fun text(d: Instant): String = f.format(d)
}

object ActivityStore {
    var items by mutableStateOf<List<ActivityItem>?>(null); private set
    /** How many came in since you last opened the page: the number on the heart. */
    var unseen by mutableIntStateOf(0); private set
    var failed by mutableStateOf(false); private set
    /** There are older ones: "Show more" at the end. */
    var more by mutableStateOf(false); private set
    var loading by mutableStateOf(false); private set
    private var before: String? = null
    private var loadedAt: Long? = null

    fun reset() { items = null; unseen = 0; failed = false; more = false; before = null; loadedAt = null }

    /** What this version understands, so the server doesn't count anything it can't show. */
    private val asks get() = if (Follows.on) mapOf("because" to "1", "follows" to "1") else mapOf("because" to "1")

    /** Friends is on screen: at most every 20 seconds, unless you pulled to refresh or opened the page. */
    suspend fun load(force: Boolean = false) {
        if (AppConfig.demo) { if (items == null) { items = demo; unseen = 2 }; return }
        if (Api.token == null || loading || !(force || loadedAt?.let { System.currentTimeMillis() - it > 20_000 } != false)) return
        loading = true
        val who = Store.owner
        try {
            val p = Api.call<JsonElement>("GET", "/activity", query = asks)
            if (Store.owner != who) return
            val got = lossyList<ActivityItem>(p.field("items"))
            items = got.filter { it.what != null }
            for (i in got) Follows.learn(i.by.id, i.relation)
            unseen = p.int("unseen") ?: 0
            before = p.str("nextBefore"); more = before != null
            failed = false; loadedAt = System.currentTimeMillis()
        } catch (e: CancellationException) { throw e } catch (e: Exception) { if (Store.owner == who) failed = true } finally { loading = false }
    }

    suspend fun loadMore() {
        val from = before
        if (loading || AppConfig.demo || from == null) return
        loading = true
        val who = Store.owner
        try {
            val p = Api.call<JsonElement>("GET", "/activity", query = asks + ("before" to from))
            if (Store.owner != who) return
            val have = (items ?: emptyList()).map { it.id }.toSet()
            val new = lossyList<ActivityItem>(p.field("items")).filter { it.what != null && it.id !in have }
            items = (items ?: emptyList()) + new
            for (i in new) Follows.learn(i.by.id, i.relation)
            before = p.str("nextBefore"); more = before != null
        } catch (e: CancellationException) { throw e } catch (_: Exception) { } finally { loading = false }
    }

    suspend fun markSeen() {
        if (unseen <= 0) return
        unseen = 0
        if (!AppConfig.demo) runCatching { Api.send("POST", "/activity/seen") }
    }

    private val demo: List<ActivityItem> get() {
        fun at(hours: Long) = Instant.now().minusSeconds(hours * 3600)
        val priya = Friend("f-priya", "Priya"); val arjun = Friend("f-arjun", "Arjun"); val mei = Friend("f-mei", "Mei")
        return listOf(
            ActivityItem("a1", "like", priya, null, "me", "Burnt Ends", null, at(1)),
            ActivityItem("a2", "comment", arjun, null, "me", "Burnt Ends", "Counter or table?", at(3)),
            ActivityItem("a4", "because", arjun, null, "f-arjun", "Cicheti", null, at(26)),
            ActivityItem("a3", "yes", mei, null, null, null, null, at(30)),
        )
    }
}
