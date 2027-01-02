package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.time.Instant
import java.util.UUID

/*
 * Likes and comments on visits (Reactions.swift): a heart, and a short conversation under a visit. The server and the code
 * still call a like a "chili", its first name; nobody using the app sees that.
 */
@Serializable
data class VisitComment(val id: String, val by: Friend, val text: String, @Serializable(with = InstantSerializer::class) val createdAt: Instant, val mine: Boolean = false, val canDelete: Boolean? = null) {
    val deletable get() = canDelete ?: mine
}

object Reactions {
    /** Visits opened from "… commented": there's a comment to come, so the page says so while it's on its way. */
    var expected by mutableStateOf(setOf<String>()); private set
    fun expectComments(visitId: String) { expected = expected + visitId }
    /** Counts changed on this phone since the feed last came in (a like given, a comment sent), so every row agrees. */
    var counts by mutableStateOf(mapOf<String, VisitSocial>()); private set
    var comments by mutableStateOf(mapOf<String, List<VisitComment>>()); private set
    var chiliPeople by mutableStateOf(mapOf<String, List<Friend>>()); private set
    /** Visits whose comments couldn't be loaded (shown as a retry row, not as "no comments"). */
    var failed by mutableStateOf(setOf<String>()); private set
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private const val idsKey = "visit.serverIds"
    /** Your own visits' server ids, by client key: comments and pushes name the server's id. */
    var serverIds by mutableStateOf(runCatching { Api.json.decodeFromString<Map<String, String>>(prefs.getString(idsKey, null) ?: "{}") }.getOrDefault(emptyMap())); private set
    private val busy = HashSet<String>()

    fun social(visitId: String, fallback: VisitSocial?): VisitSocial = counts[visitId] ?: fallback ?: VisitSocial()
    /** The feed came in fresh: its counts win again, except for a like still on its way. */
    fun feedArrived() { counts = counts.filter { it.key in busy } }
    fun seed(visitId: String, s: VisitSocial) { if (visitId !in busy) counts = counts + (visitId to s) }

    fun rememberServerIds(pairs: List<Pair<String, String>>) {
        if (pairs.isEmpty()) return
        val m = serverIds + pairs
        if (m == serverIds) return
        serverIds = m
        prefs.edit().putString(idsKey, Api.json.encodeToString(m)).apply()
    }
    fun clientKey(forServerId: String): String? = serverIds.entries.firstOrNull { it.value == forServerId }?.key
    fun reset() {
        counts = emptyMap(); comments = emptyMap(); chiliPeople = emptyMap(); failed = emptySet(); expected = emptySet(); serverIds = emptyMap()
        prefs.edit().remove(idsKey).apply()
    }

    @Serializable private data class Liked(val chilis: Int, val chilied: Boolean)

    /** Gives or takes back your like. Shows at once; if the server doesn't take it, it goes back and says so. */
    suspend fun toggleChili(visitId: String, s: VisitSocial) {
        if (visitId in busy) return
        val on = !s.chilied
        counts = counts + (visitId to VisitSocial(maxOf(0, s.chilis + if (on) 1 else -1), on, s.comments))
        Session.user?.let { me ->
            chiliPeople[visitId]?.let { p ->
                val rest = p.filter { it.id != me.id }
                chiliPeople = chiliPeople + (visitId to if (on) listOf(Friend(me.id, L("You"), me.avatarVersion)) + rest else rest)
            }
        }
        if (AppConfig.demo) return
        busy.add(visitId)
        try {
            val r = Api.call<Liked>(if (on) "POST" else "DELETE", "/visits/$visitId/chili")
            counts = counts + (visitId to (counts[visitId] ?: s).copy(chilis = r.chilis, chilied = r.chilied))
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            val back = (counts[visitId] ?: s).copy(chilis = s.chilis, chilied = s.chilied)
            counts = counts + (visitId to back)
            Store.couldntSave(L("Couldn't save your like.")) { toggleChili(visitId, back); counts[visitId]?.chilied == on }
        } finally { busy.remove(visitId) }
    }

    suspend fun loadChiliPeople(visitId: String) {
        if (AppConfig.demo) {
            val pool = listOf(Friend("f-priya", "Priya Nair"), Friend("f-arjun", "Arjun Mehta"), Friend("f-mei", "Mei Tan"), Friend("f-sam", "Sam Okafor"))
            chiliPeople = chiliPeople + (visitId to pool.take(counts[visitId]?.chilis ?: 0)); return
        }
        try {
            val r = Api.call<JsonElement>("GET", "/visits/$visitId/chilis"); val me = Session.user?.id
            chiliPeople = chiliPeople + (visitId to lossyList<Friend>(r.field("people")).map { if (it.id == me) Friend(it.id, L("You"), it.avatarVersion) else it })
        } catch (e: CancellationException) { throw e } catch (_: Exception) { }
    }

    suspend fun loadComments(visitId: String) {
        if (AppConfig.demo) { if (comments[visitId] == null) comments = comments + (visitId to demoComments(visitId, counts[visitId]?.comments ?: 0)); return }
        try {
            val list = lossyList<VisitComment>(Api.call<JsonElement>("GET", "/visits/$visitId/comments").field("comments"))
            comments = comments + (visitId to list)
            failed = failed - visitId
            counts[visitId]?.let { counts = counts + (visitId to it.copy(comments = list.size)) }
        } catch (e: CancellationException) { throw e } catch (e: Exception) { if (comments[visitId] == null) failed = failed + visitId }
    }

    /** Sends a comment. Returns null when it's posted, else what to say under the box. The text stays in the box until it lands. */
    suspend fun post(text: String, visitId: String): String? {
        val t = text.trim()
        if (t.isEmpty()) return null
        if (t.length > 280) return L("Keep it to 280 characters.")
        val added = if (AppConfig.demo) {
            val me = Session.user
            VisitComment(UUID.randomUUID().toString(), Friend(me?.id ?: "me", me?.displayName ?: L("You"), me?.avatarVersion), t, Instant.now(), true, true)
        } else try {
            Api.json.decodeFromJsonElement(VisitComment.serializer(), Api.call<JsonElement>("POST", "/visits/$visitId/comments", buildJsonObject { put("text", t) }).field("comment")!!)
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            return if (e is ApiError && !e.retryable) e.text else L("Couldn't send that. Check your connection and try again.")
        }
        val now = (comments[visitId] ?: emptyList()) + added
        comments = comments + (visitId to now)
        counts = counts + (visitId to (counts[visitId] ?: VisitSocial()).copy(comments = now.size))
        return null
    }

    private fun take(c: VisitComment, visitId: String) {
        comments[visitId]?.let { comments = comments + (visitId to it.filter { x -> x.id != c.id }) }
        counts[visitId]?.let { counts = counts + (visitId to it.copy(comments = maxOf(0, it.comments - 1))) }
    }

    suspend fun delete(c: VisitComment, visitId: String) {
        val before = comments[visitId] ?: emptyList()
        take(c, visitId)
        if (AppConfig.demo) return
        try { Api.empty("DELETE", "/comments/${c.id}") } catch (e: CancellationException) { throw e } catch (e: Exception) {
            comments = comments + (visitId to before)
            counts[visitId]?.let { counts = counts + (visitId to it.copy(comments = before.size)) }
            Store.couldntSave(L("Couldn't delete that comment.")) { delete(c, visitId); (comments[visitId] ?: emptyList()).none { it.id == c.id } }
        }
    }

    /** Reported comments disappear for you straight away; two reports hide them for everyone until we look. */
    suspend fun report(c: VisitComment, visitId: String, reason: String) {
        val ok = AppConfig.demo || Store.saving(L("Couldn't send your report.")) { Api.empty("POST", "/reports", buildJsonObject { put("commentId", c.id); put("reason", reason) }) }
        if (!ok) return
        take(c, visitId)
        Store.banner = ReportReason.thanks(reason)
    }

    private fun demoComments(visitId: String, count: Int): List<VisitComment> = listOf(
        Triple(Friend("f-arjun", "Arjun Mehta"), "Was it busy? Thinking Friday.", false),
        Triple(Friend("me", L("You")), "Book ahead. The counter goes first.", true),
        Triple(Friend("f-mei", "Mei Tan"), "Adding it to my list. Thank you.", false),
    ).take(count).mapIndexed { i, l -> VisitComment("$visitId-c$i", l.first, l.second, Instant.now().plusSeconds((i - 3) * 3600L), l.third, l.third) }
}

/** Asks again when a page's first question got no answer. Opened from a notification with Chili closed, the phone may still be finding its signal: the page asked once, got nothing, and stayed without its comments and its tab. */
object AskAgain {
    suspend fun until(there: suspend () -> Boolean) {
        for (wait in listOf(0L, 1500L, 4000L, 10_000L, 30_000L)) { if (wait > 0) kotlinx.coroutines.delay(wait); if (there()) return }
    }
}
