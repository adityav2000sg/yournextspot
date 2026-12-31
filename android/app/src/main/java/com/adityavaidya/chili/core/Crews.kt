package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.AppRouter
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

/** Crews (Crews.swift, CrewLinks.swift): small groups of friends who eat out together. */
@Serializable
data class CrewSummary(val id: String, val name: String, val members: List<Friend> = emptyList(), val places: Int = 0, val nextPicker: Friend? = null)

data class CrewDetail(
    val id: String, val name: String, val members: List<Friend>, val nextPicker: Friend? = null, val list: List<Item> = emptyList(), val map: List<Pin> = emptyList(),
    val match: Match? = null, /** You started it, so you may take somebody out. */ val yours: Boolean = false,
) {
    data class Item(val placeKey: String, val place: Place, val addedBy: String?)
    data class Pin(val by: String, val place: Place)
    @Serializable data class Match(val agreement: Int, val pairs: Int = 0)

    companion object {
        /** Every field of a place may be missing, so one odd row never sinks the whole crew. */
        fun place(e: JsonElement?): Place? {
            val o = e as? JsonObject ?: return null; val name = o.str("name")?.takeIf { it.isNotEmpty() } ?: return null
            val kind = Experience.entries.firstOrNull { it.raw == o.str("experience") } ?: Experience.Restaurant
            fun num(k: String) = (o[k] as? JsonPrimitive)?.content?.toDoubleOrNull() ?: 0.0
            return Place(id = o.str("applePlaceId") ?: o.str("key") ?: name, name = name, experience = kind, cuisine = o.str("cuisine") ?: kind.single, area = o.str("area") ?: "",
                lat = num("lat"), lng = num("lng"), city = o.str("city") ?: "", country = o.str("country") ?: "")
        }
        private inline fun <reified T> read(e: JsonElement?): T? = if (e == null || e is JsonNull) null else runCatching { Api.json.decodeFromJsonElement<T>(e) }.getOrNull()
        fun of(e: JsonElement): CrewDetail {
            fun rows(k: String) = e.field(k) as? JsonArray ?: JsonArray(emptyList())
            return CrewDetail(e.str("id") ?: throw ApiError.Decoding, e.str("name") ?: throw ApiError.Decoding, lossyList(e.field("members")), read(e.field("nextPicker")),
                rows("list").mapNotNull { r -> val k = r.str("placeKey"); val p = place(r.field("place")); if (k != null && p != null) Item(k, p, r.str("addedBy")) else null },
                rows("map").mapNotNull { r -> val by = r.str("by"); val p = place(r.field("place")); if (by != null && p != null && (p.lat != 0.0 || p.lng != 0.0)) Pin(by, p) else null },
                read(e.field("match")), read<Boolean>(e.field("yours")) == true)
        }
    }
}

object Crews {
    const val maxMembers = 20
    var all by mutableStateOf(listOf<CrewSummary>()); private set
    var loadFailed by mutableStateOf(false); private set
    var details by mutableStateOf(mapOf<String, CrewDetail>()); private set
    var detailFailed by mutableStateOf(setOf<String>()); private set
    /** A crew just started with nobody picked: its page opens the share sheet with its link, once. */
    var shareOnOpen: String? = null

    /** You, as a crew member. */
    val me: Friend get() = Session.user?.let { Friend(it.id, it.displayName ?: L("You"), it.avatarVersion) } ?: Friend("me", L("You"))
    fun isMe(f: Friend?) = f?.id == me.id
    fun reset() { all = emptyList(); details = emptyMap(); loadFailed = false; detailFailed = emptySet(); shareOnOpen = null; seeded = false }

    suspend fun load() {
        if (AppConfig.demo) { seedDemo(); return }
        if (Session.user == null) return
        val who = Store.owner
        try {
            val r = lossyList<CrewSummary>(Api.call<JsonElement>("GET", "/crews").field("crews"))
            if (Store.owner == who) { all = r; loadFailed = false }
        } catch (e: CancellationException) { throw e } catch (_: Exception) { if (Store.owner == who) loadFailed = true }
    }

    suspend fun loadDetail(id: String) {
        if (AppConfig.demo) { seedDemo(); return }
        val who = Store.owner
        try {
            val d = CrewDetail.of(Api.call<JsonElement>("GET", "/crews/$id"))
            if (Store.owner != who) return
            details = details + (id to d); detailFailed = detailFailed - id; row(d)
        } catch (e: CancellationException) { throw e } catch (_: Exception) { if (Store.owner == who) detailFailed = detailFailed + id }
    }
    private fun row(d: CrewDetail) { all = all.map { if (it.id == d.id) it.copy(name = d.name, members = d.members, places = d.list.size, nextPicker = d.nextPicker) else it } }
    /** Changes the crew here, and its row in Friends to match. */
    private fun patch(id: String, change: (CrewDetail) -> CrewDetail) { val d = change(details[id] ?: return); details = details + (id to d); row(d) }
    private val nothing get() = buildJsonObject { }
    private fun ids(k: String, l: List<String>) = buildJsonObject { putJsonArray(k) { l.forEach { add(it) } } }

    /** Returns the new crew's id. */
    suspend fun create(name: String, memberIds: List<String>): String? {
        val n = name.trim()
        if (AppConfig.demo) {
            val id = "demo-crew-" + java.util.UUID.randomUUID().toString().take(6); val m = listOf(me) + Store.friends.filter { it.id in memberIds }
            details = details + (id to CrewDetail(id, n, m, me)); all = listOf(CrewSummary(id, n, m, 0, me)) + all
            return id
        }
        var made: String? = null
        val ok = Store.saving(L("Couldn't start the crew.")) {
            made = Api.call<JsonElement>("POST", "/crews", buildJsonObject { put("name", n); putJsonArray("memberIds") { memberIds.forEach { add(it) } }; if (memberIds.isEmpty()) put("link", true) }).str("id") ?: throw ApiError.Decoding
            load()
        }
        return if (ok) made else null
    }
    suspend fun rename(id: String, name: String) {
        val n = name.trim(); if (n.isEmpty()) return
        if (AppConfig.demo) { patch(id) { it.copy(name = n) }; return }
        Store.saving(L("Couldn't rename the crew.")) { Api.empty("PUT", "/crews/$id", buildJsonObject { put("name", n) }); loadDetail(id) }
    }
    suspend fun add(id: String, people: List<String>) {
        if (people.isEmpty()) return
        if (AppConfig.demo) { patch(id) { d -> d.copy(members = d.members + Store.friends.filter { f -> f.id in people && d.members.none { it.id == f.id } }) }; return }
        Store.saving(L("Couldn't add them to the crew.")) { Api.empty("PUT", "/crews/$id", ids("addIds", people)); loadDetail(id) }
    }
    suspend fun addPlace(id: String, p: Place) {
        val before = details[id]; if (before?.list?.any { it.placeKey == p.id } == true) return
        patch(id) { it.copy(list = listOf(CrewDetail.Item(p.id, p, me.id)) + it.list) }
        if (AppConfig.demo) return
        val ok = Store.saving(L("Couldn't add %@ to the crew list.", p.name)) {
            Api.empty("POST", "/crews/$id/list", buildJsonObject { put("placeKey", p.id); put("place", Api.json.encodeToJsonElement(PlaceDTO.serializer(), PlaceDTO.of(p))) }); loadDetail(id)
        }
        if (!ok && before != null) details = details + (id to before)
    }
    suspend fun removePlace(id: String, item: CrewDetail.Item) {
        val before = details[id]
        patch(id) { d -> d.copy(list = d.list.filter { it.placeKey != item.placeKey }) }
        if (AppConfig.demo) return
        val ok = Store.saving(L("Couldn't take %@ off the list.", item.place.name)) { Api.empty("DELETE", "/crews/$id/list/" + android.net.Uri.encode(item.placeKey)); loadDetail(id) }
        if (!ok && before != null) details = details + (id to before)
    }
    /** Whoever's turn it was has picked: the turn moves on. */
    suspend fun picked(id: String) {
        if (AppConfig.demo) { patch(id) { d -> val i = d.members.indexOfFirst { it.id == d.nextPicker?.id }; d.copy(nextPicker = if (d.members.isEmpty()) null else d.members[(i + 1) % d.members.size]) }; return }
        // Whose turn it says here: if somebody else at the table tapped it first, that turn is over and nobody is skipped.
        val was = details[id]?.nextPicker?.id
        Store.saving(L("Couldn't pass the turn on.")) {
            val r = Api.call<JsonElement>("POST", "/crews/$id/picked", buildJsonObject { if (was != null) put("was", was) })
            val next = (r.field("nextPicker") as? JsonObject)?.let { Api.json.decodeFromJsonElement(Friend.serializer(), it) }
            patch(id) { it.copy(nextPicker = next) }
        }
    }
    /** Returns whether you're out. */
    suspend fun leave(id: String): Boolean {
        if (AppConfig.demo) { drop(id); return true }
        return Store.saving(L("Couldn't leave the crew.")) { Api.empty("POST", "/crews/$id/leave", nothing); drop(id) }
    }
    /** Somebody else out of it, by whoever started it. */
    suspend fun takeOut(id: String, who: String) {
        if (AppConfig.demo) { patch(id) { d -> d.copy(members = d.members.filter { it.id != who }) }; return }
        Store.saving { Api.empty("PUT", "/crews/$id", ids("removeIds", listOf(who))); loadDetail(id) }
    }
    private fun drop(id: String) { Chats.drop("crew:$id"); all = all.filter { it.id != id }; details = details - id }

    // MARK: Links

    /**
     * Says yes to a crew link: friends with whoever sent it, and in the crew. Returns the crew's id once you're in. A link
     * that's run out, or a full crew, still makes you friends. With no connection the invite keeps waiting.
     */
    suspend fun join(ask: InviteAsk, mine: Boolean = false): String? {
        val token = ask.crew ?: return null
        if (AppConfig.demo) { load(); return all.firstOrNull()?.id }
        InviteWaiting.save(ask)
        try {
            val (status, text) = Api.sendReading("POST", "/crew-links/$token/join", nothing)
            val r = runCatching { Api.json.parseToJsonElement(text) }.getOrNull()
            if (status in 200..299) {
                val id = r?.str("crewId") ?: throw ApiError.Decoding
                InviteWaiting.clear(ask.code)
                if (r.field("joined")?.toString() != "false") Store.banner = L("You're in the %@ crew.", r.str("name") ?: "")
                load(); loadDetail(id); Store.pullFriends()
                return id
            }
            if (status >= 500 || status == 429) throw ApiError.Server(L(ApiError.BUSY))
            val words = r?.str("error")?.let(::loc) ?: L("That link has run out. Ask for a new one.")
            // The crew part is settled either way: what's left is a plain invite.
            InviteWaiting.clear(ask.code)
            if (!mine && status in listOf(403, 404, 409)) {
                InviteWaiting.save(InviteAsk(ask.code, ask.key))
                if (Store.acceptInvite(ask.code, ask.key)) Store.banner = listOfNotNull(words, Store.banner).joinToString(" ")
            } else Store.fail(words)
        } catch (e: CancellationException) { throw e } catch (e: Exception) {
            // Signed out: it waits for the next sign-in.
            if (e is ApiError && !e.retryable && e !is ApiError.Server) Store.fail(e.text)
            else Store.couldntSave(L("Couldn't join the crew.")) { val id = join(ask, mine); if (id != null) { show(id); true } else InviteWaiting.ask == null }
        }
        return null
    }
    /** Friends, then that crew on top. */
    fun show(id: String) { AppRouter.tab = "friends"; AppRouter.openCrew = id }

    /** The crew's link and the words that go with it. The same link until it runs out (30 days). */
    suspend fun link(id: String): String? {
        if (AppConfig.demo) return "Join Thursday dinner lot on Chili: ${AppConfig.apiBase}/invite/DEMO?k=demo&c=demodemodemodemo"
        var out: String? = null
        Store.saving(L("Couldn't get the crew's link.")) {
            val r = Api.call<JsonElement>("POST", "/crews/$id/link", nothing); val url = r.str("url") ?: throw ApiError.Decoding; val words = (r.str("text") ?: "").trim()
            // Messages and WhatsApp show the link's preview when it comes last.
            out = if (words.endsWith(url)) words else listOf(words.replace(url, "").trim(), url).filter { it.isNotEmpty() }.joinToString(" ")
        }
        return out
    }
    suspend fun turnOffLink(id: String) {
        val done = L("The link's off. Anyone already in stays in.")
        if (AppConfig.demo) { Store.banner = done; return }
        Store.saving(L("Couldn't turn off the link.")) { Api.empty("DELETE", "/crews/$id/link"); Store.banner = done }
    }

    // Demo: one crew of you and three friends, four places on its list, Priya to pick.
    private var seeded = false
    private fun seedDemo() {
        if (seeded || Store.friends.isEmpty()) return
        seeded = true
        val m = listOf(me) + Store.friends.take(3)
        val picks = (Store.wantToGo + Store.friendVisits.map { it.place }).distinctBy { it.id }.take(4)
        val pins = Store.visits.map { CrewDetail.Pin(me.id, it.place) } + Store.friendVisits.map { CrewDetail.Pin(it.friend.id, it.place) }
        val d = CrewDetail("demo-crew", "Thursday dinner lot", m, m.getOrNull(1) ?: me, picks.mapIndexed { i, p -> CrewDetail.Item(p.id, p, m[i % m.size].id) }, pins, CrewDetail.Match(78, 6), true)
        details = details + (d.id to d); all = listOf(CrewSummary(d.id, d.name, m, d.list.size, d.nextPicker))
    }
}
