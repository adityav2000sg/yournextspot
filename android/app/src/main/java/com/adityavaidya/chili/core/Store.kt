package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.File
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/*
 * Everything you've logged and saved, on this phone first and then on the server (Store in Models.swift, with its
 * extensions in Facts.swift, Ranking.swift and Models.swift). The rules that keep it safe are the iPhone's, word for word:
 * - A change leaves the queue only once the server has it (a 2xx from our server, not a hotel wifi page).
 * - The server busy or down (5xx, 429): the change stays queued and is tried again with a growing pause.
 * - The server refusing it (400, 403, 413, 422...): it stays on this phone, never wiped by a sync, and is offered again.
 * - While anything is still on its way up, your copy wins over the server's.
 * Everything here runs on the main thread, as the iPhone's @MainActor store does; the network waits off it.
 */
object Store {
    val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    // MARK: State

    private val _visits = mutableStateOf(listOf<Visit>())
    /** Newest first. */
    var visits: List<Visit>
        get() = _visits.value
        private set(v) { _visits.value = v; memo.visitsChanged() }
    private val _wantToGo = mutableStateOf(listOf<Place>())
    var wantToGo: List<Place>
        get() = _wantToGo.value
        private set(v) { _wantToGo.value = v; memo.placesChanged() }
    private val _lists = mutableStateOf(listOf<SpotList>())
    var lists: List<SpotList>
        get() = _lists.value
        private set(v) { _lists.value = v; memo.placesChanged() }
    private val _friends = mutableStateOf(listOf<Friend>())
    var friends: List<Friend>
        get() = _friends.value
        private set(v) { _friends.value = v; PersonColour.settle(v); FirstName.know(v) }
    private val _incoming = mutableStateOf(listOf<Friend>())
    var incoming: List<Friend>
        get() = _incoming.value
        private set(v) { _incoming.value = v; requestsChanged() }
    /** Friends is on screen, so a request that arrives now has been seen. */
    var friendsOpen = false
        set(v) { field = v; if (v) { requestsChanged(); scope.launch { Links.activityLoad() } } }
    private fun requestsChanged() { Links.requestsBadge(incoming, friendsOpen) }
    /** Requests you've sent that they haven't said yes to yet. */
    var outgoing by mutableStateOf(listOf<Friend>()); private set
    var friendVisits by mutableStateOf(listOf<FriendVisit>()); private set
    var blocked by mutableStateOf(listOf<Friend>()); private set
    /** The last try at your friends list didn't come back: Friends shows Retry instead of "No friends yet". */
    var friendsLoadFailed by mutableStateOf(false); private set
    /** The server has said who your friends are since Chili opened. Until then an empty list means nothing. */
    var friendsLoaded by mutableStateOf(false); private set
    var indexes by mutableStateOf(mapOf<String, CityIndex>()); private set
    /** Cities whose count couldn't be had this launch. */
    var indexUnavailable by mutableStateOf(setOf<String>()); private set
    private val _rankings = mutableStateOf(mapOf<String, List<String>>())
    /** Experience → place ids, best first. */
    var rankings: Map<String, List<String>>
        get() = _rankings.value
        private set(v) { _rankings.value = v; memo.ranked.clear(); memo.overall = null }

    /** Worked out once per change, not on every read. */
    class Memo {
        var byPlace: Map<String, List<Visit>>? = null
        var cities: List<City>? = null
        var places: List<Place>? = null
        var placeByID: Map<String, Place>? = null
        val ranked = HashMap<Experience, List<Place>>()
        var stamps: List<AreaStamp>? = null
        var firsts: List<Visit>? = null
        var verdicts: Map<String, Rating>? = null
        var overall: List<Facts.Ranked>? = null
        var latest: Map<String, Visit>? = null
        val progress = HashMap<String, ListProgress>()
        var cityCountry: Map<String, String>? = null
        fun visitsChanged() { verdicts = null; overall = null; latest = null; progress.clear(); cityCountry = null; firsts = null; byPlace = null; cities = null; places = null; placeByID = null; ranked.clear(); stamps = null }
        fun placesChanged() { progress.clear(); cities = null; places = null; placeByID = null }
    }
    val memo = Memo()

    private val _cityID = mutableStateOf("")
    var cityID: String
        get() = _cityID.value
        set(v) { _cityID.value = v; prefs.edit().putString("city", v).apply() }
    var syncing by mutableStateOf(false); private set
    /** Friends with something in their chat you haven't read: counted on the Friends tab. */
    var chatsWaiting by mutableStateOf(0)
    private val _banner = mutableStateOf<String?>(null)
    /** A short message at the top of the screen. A new one replaces the last and gets its own few seconds. */
    var banner: String?
        get() = _banner.value
        set(v) { _banner.value = v; bannerIsError = false }
    /** The banner is something that went wrong: shown with a warning mark, not a tick. */
    var bannerIsError by mutableStateOf(false); private set
    fun fail(message: String) { banner = message; bannerIsError = true }

    // MARK: Couldn't save: one error toast, with Retry, for any change that didn't reach the server

    data class RetryOffer(val text: String, val id: String = UUID.randomUUID().toString())
    var retryOffer by mutableStateOf<RetryOffer?>(null); private set
    private var retryWork: (suspend () -> Unit)? = null

    /** "Couldn't save. Retry". `again` runs the change once more and says whether it landed; if it didn't, the toast comes back. */
    fun couldntSave(text: String = L("Couldn't save."), again: suspend () -> Boolean) {
        retryWork = { if (again()) banner = L("Saved.") else couldntSave(text, again) }
        retryOffer = RetryOffer(text)
    }

    /**
     * Runs a change that talks to the server straight away. On failure it shows "Couldn't save. Retry", and Retry runs the
     * same change again. Signed out is said plainly instead. Returns whether it saved.
     */
    suspend fun saving(text: String = L("Couldn't save."), work: suspend () -> Unit): Boolean = try {
        work(); true
    } catch (e: ApiError) {
        if (!e.retryable) { fail(e.text); false }   // signed out, or refused with a reason
        else { couldntSave(text) { try { work(); true } catch (_: Exception) { false } }; false }
    } catch (e: Exception) {
        couldntSave(text) { try { work(); true } catch (_: Exception) { false } }; false
    }

    fun retrySave() {
        val w = retryWork ?: return
        retryWork = null; retryOffer = null
        scope.launch { w() }
    }
    fun dropRetry(offer: RetryOffer) {
        if (retryOffer != offer) return
        retryOffer = null; retryWork = null
    }

    // MARK: Undo: five seconds to take back a log, a delete or a list change

    data class UndoOffer(val text: String, val id: String = UUID.randomUUID().toString())
    var undoOffer by mutableStateOf<UndoOffer?>(null); private set
    private var undoRevert: (() -> Unit)? = null
    /** The Undo for a log while the after-log screen is up: offered when the screen closes, however it closes. */
    private data class Held(val offer: UndoOffer, val revert: () -> Unit, var onScreen: Boolean)
    private var heldUndo: Held? = null
    /** Visits and lists deleted while Undo is on offer: their deletes stay queued until it goes. */
    private var heldDeletes: Set<String> = emptySet()

    /** Holds these back until Undo goes, and lets go of any held for the offer before it. Never for long. */
    private fun holdDeletes(targets: Set<String>) {
        val had = heldDeletes.isNotEmpty()
        heldDeletes = targets
        if (had) scope.launch { flush() }
        if (targets.isEmpty()) return
        scope.launch {
            delay(10_000)
            if (heldDeletes == targets) holdDeletes(emptySet())
        }
    }

    /** Leaving Chili with a delete held back: it goes up now, and its Undo goes with it. Closed first, it goes at the next opening. */
    fun sendHeldDeletes() {
        if (heldDeletes.isEmpty()) return
        undoOffer = null; undoRevert = null
        heldDeletes = emptySet()
        scope.launch {
            while (syncing) delay(100)   // one already going takes it along
            flush()
        }
    }

    private data class Person(val id: String, val name: String, val was: String?)
    private class Snap(
        val visits: List<Visit>, val wantToGo: List<Place>, val lists: List<SpotList>, val rankings: Map<String, List<String>>,
        /** The bill on each shared visit as everyone saw it then; null inside: it had none. */
        val bills: Map<String, OutingBill?> = emptyMap(),
        /** Who was on it then, as everyone saw it. */
        val people: Map<String, List<Person>> = emptyMap(),
        val guests: Map<String, List<String>> = emptyMap(),
        val id: String = UUID.randomUUID().toString(),
    )

    /** Runs a change and offers to take it back for five seconds. `held`: the after-log screen comes up next. */
    fun <T> undoable(text: String, held: Boolean = false, change: () -> T): T {
        // A change of yours still on its way up is newer than what the others see: this phone's copy is the one to go back to.
        val me = Session.user?.id
        val waiting = visits.filter { sharedPartWaiting(it.id) }.mapNotNull { it.outingId }.toSet()
        val seen = OutingStore.byId.filterKeys { it !in waiting }
        val snap = Snap(visits, wantToGo, lists, rankings, bills = seen.mapValues { it.value.bill },
            people = seen.mapValues { (_, o) -> o.people.filter { it.id != me }.map { Person(it.id, it.name, it.was) } },
            guests = seen.mapValues { it.value.guestNames })
        newestChange = snap.id
        val deleting = queuedDeletes
        val out = change()
        holdDeletes(queuedDeletes - deleting)
        val after = Snap(visits, wantToGo, lists, rankings)
        val revert: () -> Unit = { restore(snap, after) }
        if (!held) { undoRevert = revert; undoOffer = UndoOffer(text); return out }
        // Whatever was on offer before this log goes: Undo takes back the newest change.
        undoRevert = null; undoOffer = null
        val offer = UndoOffer(text)
        heldUndo = Held(offer, revert, false)
        // The form was closed while its photos were still being saved: no screen came up to wait for.
        scope.launch {
            delay(4_000)
            val h = heldUndo
            if (h != null && h.offer == offer && !h.onScreen) releaseUndo()
        }
        return out
    }

    /** The after-log screen is up: a held Undo waits for it to close. */
    fun holdUndo() { heldUndo?.onScreen = true }
    /** The after-log screen closed: the Undo that waited is offered now, for its own five seconds. */
    fun releaseUndo() {
        val h = heldUndo ?: return
        heldUndo = null
        undoRevert = h.revert
        undoOffer = h.offer
    }
    /** Undo on the after-log screen itself: the log goes, and nothing is offered afterwards. */
    fun undoHeld() {
        val h = heldUndo ?: return
        heldUndo = null
        undoRevert = h.revert
        undo()
    }
    /** Undo for a change that isn't your visits or lists (a place flagged as closed): `revert` takes it back. */
    fun offerUndo(text: String, revert: () -> Unit) {
        holdDeletes(emptySet())
        undoRevert = revert
        undoOffer = UndoOffer(text)
    }
    fun undo() {
        val r = undoRevert ?: return
        undoRevert = null; undoOffer = null
        r()   // takes the held deletes off the queue
        holdDeletes(emptySet())
    }
    fun dropUndo(offer: UndoOffer) {
        if (undoOffer != offer) return
        undoOffer = null; undoRevert = null
        holdDeletes(emptySet())
    }

    /** The newest change that can be undone, and the ones that were: photos still loading for an undone change stay off. */
    var newestChange: String = UUID.randomUUID().toString(); private set
    private val undone = HashSet<String>()
    /** What came in late for the newest change, for Undo to take off again. */
    private var lateFiles: Triple<String, String, Set<String>>? = null

    private fun <K, V> byId(list: List<V>, key: (V) -> K): Map<K, V> { val m = LinkedHashMap<K, V>(); for (x in list) m.putIfAbsent(key(x), x); return m }

    /** Puts back what the change touched, and syncs only what differs. Anything that arrived since stays. */
    private fun restore(snap: Snap, after: Snap) {
        undone.add(snap.id)
        val late = lateFiles?.takeIf { it.first == snap.id }?.third ?: emptySet()
        lateFiles?.second?.let { id ->
            val i = visits.indexOfFirst { it.id == id }
            if (late.isNotEmpty() && i >= 0) {
                visits = visits.toMutableList().also { it[i] = it[i].copy(photoFiles = it[i].photoFiles.filter { f -> f !in late }, videoFiles = it[i].videoFiles.filter { f -> f !in late }) }
                save()
            }
        }
        val now = byId(visits) { it.id }
        val then = byId(snap.visits) { it.id }
        val made = byId(after.visits) { it.id }
        val touched = (then.keys + made.keys).filter { then[it] != made[it] }.toSet()
        val retag = HashSet<String>()
        val back = snap.visits.filter { it.id in touched }.map { v0 ->
            // Photos that reached it since, from the library or another phone, aren't part of what's undone.
            val n = now[v0.id]; val m = made[v0.id]
            if (n == null || m == null) return@map v0
            // Only what the change did goes back: a rating your other phone saved meanwhile isn't part of it.
            var v = v0.edited(since = m, onto = n)
            v = v.copy(photoFiles = v.photoFiles + n.photoFiles.filter { it !in m.photoFiles && it !in v.photoFiles },
                videoFiles = v.videoFiles + n.videoFiles.filter { it !in m.videoFiles && it !in v.videoFiles })
            // Right after signing in, this phone's copy knows only some of who came.
            val oid = v.outingId
            val there = oid?.let { snap.people[it] }
            if (!v.isJustMe && oid != null && there != null) {
                val kept = m.withIds.toSet() + ((m.takenOff ?: emptyList()).toSet() - (then[v.id]?.takenOff ?: emptyList()).toSet())
                val named = m.with.toSet() + ((m.namesOff ?: emptyList()).toSet() - (then[v.id]?.namesOff ?: emptyList()).toSet())
                val withIds = v.withIds.toMutableList(); val with = v.with.toMutableList()
                // Taken off by somebody before that: Undo doesn't invite them again.
                for (w in v.withIds) if (w !in m.withIds && there.none { it.id == w }) {
                    withIds.remove(w)
                    friends.firstOrNull { it.id == w }?.let { f -> with.removeAll { it == f.name } }
                }
                for (p in there) if (p.id in kept && p.id !in withIds) {
                    withIds.add(p.id)
                    if (with.none { PastVisits.sameName(it, p.name) || it == p.was }) with.add(friends.firstOrNull { it.id == p.id }?.name ?: p.name)
                }
                for (g in snap.guests[oid] ?: emptyList()) if (g in named && with.none { it.equals(g, ignoreCase = true) }) with.add(g)
                v = v.copy(withIds = withIds, with = with)
            }
            // Shared by the change: the server has it by now, so what's undone goes to everyone there too.
            if (v.isJustMe || (v.withIds.toSet() == n.withIds.toSet() && v.with.toSet() == n.with.toSet() && v.bill == n.bill)) return@map v
            if (v.outingId == null) v = v.copy(outingId = n.outingId)
            if (v.outingId == null && !sharedPartWaiting(v.id)) return@map v
            // Off goes who the change put on, and nobody else.
            v = v.copy(
                takenOff = (((n.takenOff ?: emptyList()).toSet() + (m.withIds.toSet() - (then[v.id]?.withIds ?: emptyList()).toSet())) - v.withIds.toSet()).toList(),
                namesOff = (((n.namesOff ?: emptyList()).toSet() + (m.with.toSet() - (then[v.id]?.with ?: emptyList()).toSet())) - v.with.toSet()).toList(),
            )
            // The bill it had, as everyone saw it. It only comes off when it's sure there was none.
            var none = then[v.id]?.outingId == null
            val sid = v.outingId
            if (sid != null && snap.bills.containsKey(sid)) { val was = snap.bills[sid]; v = v.copy(bill = was); none = was == null }
            v = v.copy(clearBill = if (v.bill == null && ((none && n.bill != null) || then[v.id]?.clearBill == true)) true else null, newBill = null)
            retag.add(v.id)
            v
        }
        visits = (visits.filter { it.id !in touched } + back).sortedWith(Facts.newestFirst)
        // What the undone change had added goes, on the phone and in the account.
        Links.photoSyncLeave(late.toList() + touched.flatMap { id ->
            val m = made[id] ?: return@flatMap emptyList<String>()
            val had = ((then[id]?.photoFiles ?: emptyList()) + (then[id]?.videoFiles ?: emptyList())).toSet()
            (m.photoFiles + m.videoFiles).filter { it !in had }
        })
        for (id in touched) if (then[id] == null && now[id] != null) enqueue(PendingOp.DeleteVisit(id))
        for (id in touched) {
            val v = visits.firstOrNull { it.id == id }
            if (then[id] != null && v != null && now[id] != v) {
                // Its delete never went up: the account has it as it was.
                enqueueVisit(id, now[id] ?: if (PendingOp.DeleteVisit(id) in pending) v else null)
            }
        }
        for (id in retag) enqueue(PendingOp.TagOuting(id))
        if (snap.wantToGo != after.wantToGo) {
            val had = snap.wantToGo.map { it.id }.toSet(); val got = after.wantToGo.map { it.id }.toSet(); val have = wantToGo.map { it.id }.toSet()
            // In both before and after, but gone now: taken off since, so it stays off.
            val b = wantToGo.filter { it.id !in had && it.id !in got } + snap.wantToGo.filter { it.id !in got || it.id in have }
            if (b.map { it.id } != wantToGo.map { it.id }) { wantToGo = b; enqueue(PendingOp.PutList(HIT_LIST_KEY)) }
        }
        val nowL = byId(lists) { it.id }
        // The spots and name go back; what the server knows (version, people, link) stays current.
        val listsThen = byId(snap.lists) { it.id }
        val listsMade = byId(after.lists) { it.id }
        val moved = (listsThen.keys + listsMade.keys).filter { listsThen[it] != listsMade[it] }.toSet()
        val snapLists = lists.filter { listsThen[it.id] == null && it.id !in moved } + snap.lists.mapNotNull { l0 ->
            if (l0.id !in moved) return@mapNotNull nowL[l0.id]   // not this change's: as it is now
            val n = nowL[l0.id] ?: return@mapNotNull l0
            var l = l0.copy(serverId = n.serverId, shared = n.shared, shareUrl = n.shareUrl, role = n.role, owner = n.owner,
                collaborators = n.collaborators, version = n.version, baseIDs = n.baseIDs, baseName = n.baseName)
            // Changed on another phone or by a friend meanwhile: that stays.
            listsMade[l.id]?.let { m ->
                if (n.name != m.name) l = l.copy(name = n.name)
                if (n.placeIDs != m.placeIDs) l = l.copy(places = merge(m.placeIDs, l.places, n.places))
            }
            l
        }
        val thenL = byId(snapLists) { it.id }
        lists = snapLists
        for (id in nowL.keys) if (thenL[id] == null) enqueue(PendingOp.DeleteList(id))
        for ((id, l) in thenL) if (nowL[id] != l) enqueue(PendingOp.PutList(id))
        if (rankings != snap.rankings) { rankings = snap.rankings; enqueue(PendingOp.PutRankings) }
        save()
    }

    // MARK: The queue

    /** One change on its way to the server. Kept in the file as "kind|id". */
    sealed class PendingOp(val kind: String, val id: String) {
        class PutVisit(id: String) : PendingOp("putVisit", id)
        class DeleteVisit(id: String) : PendingOp("deleteVisit", id)
        class PutList(id: String) : PendingOp("putList", id)
        class DeleteList(id: String) : PendingOp("deleteList", id)
        class Block(id: String) : PendingOp("block", id)
        class Unblock(id: String) : PendingOp("unblock", id)
        class Unfriend(id: String) : PendingOp("unfriend", id)
        /** Who came along (friends tagged by id, other names) and the bill, for a visit: sent after the visit itself. */
        class TagOuting(id: String) : PendingOp("tagOuting", id)
        /** Your ranking's order, whole. */
        object PutRankings : PendingOp("putRankings", "")
        /** A visit's place tidied (its area, city or kind): only that goes, never the rest of this phone's copy. */
        class PutPlace(id: String) : PendingOp("putPlace", id)

        override fun equals(other: Any?) = other is PendingOp && other.kind == kind && other.id == id
        override fun hashCode() = kind.hashCode() * 31 + id.hashCode()
        val saved: String get() = "$kind|$id"

        val target: String get() = when (this) {
            is PutVisit, is DeleteVisit, is PutPlace -> "v:$id"
            is TagOuting -> "o:$id"
            PutRankings -> "r:order"
            is PutList, is DeleteList -> "l:$id"
            is Block, is Unblock, is Unfriend -> "f:$id"
        }
        val isDelete: Boolean get() = this is DeleteVisit || this is DeleteList || this is Unblock || this is Unfriend
        val isPut: Boolean get() = this is PutVisit || this is PutList
        /** Someone you've blocked or removed while it's still on its way to the server. */
        val hidesFriend: String? get() = if (this is Block || this is Unfriend) id else null

        companion object {
            fun read(s: String): PendingOp? {
                val k = s.substringBefore("|"); val id = s.substringAfter("|", "")
                return when (k) {
                    "putVisit" -> PutVisit(id); "deleteVisit" -> DeleteVisit(id); "putList" -> PutList(id); "deleteList" -> DeleteList(id)
                    "block" -> Block(id); "unblock" -> Unblock(id); "unfriend" -> Unfriend(id); "tagOuting" -> TagOuting(id)
                    "putRankings" -> PutRankings; "putPlace" -> PutPlace(id); else -> null
                }
            }
        }
    }

    private var pending by mutableStateOf(listOf<PendingOp>())
    /** How often the server has tripped over each one since the app opened. */
    private val failures = HashMap<String, Int>()
    /** Changes saved on this phone that the server hasn't got yet. */
    val unsynced: Int get() = pending.size
    /** Changes the server refused as they were. Kept on this phone and offered again next launch. */
    private var rejected: Set<String> = emptySet()
    /** Bumped every time a change is queued, so a send that finishes after a newer edit doesn't clear the newer one. */
    private val generation = HashMap<String, Int>()
    private var retryDelay = 5.0
    private var retryTask: Job? = null
    /** The account this data belongs to (null when signed out). Another account signing in gets a clean phone. */
    var owner: String? = null; private set
    /** The data file exists but couldn't be read: nothing is saved until it can be. */
    var loadBlocked = false; private set
    private val demo get() = AppConfig.demo

    const val HIT_LIST_KEY = "hit-list"
    /** Lists you edit but someone else owns go by "with-<server id>" on this phone. */
    const val EDITOR_PREFIX = ListDTO.EDITOR_PREFIX
    fun editorServerId(id: String): String? = if (id.startsWith(EDITOR_PREFIX)) id.removePrefix(EDITOR_PREFIX) else null

    /** On launch, after L10n and PersonColour. */
    fun start() {
        _cityID.value = prefs.getString("city", "") ?: ""
        if (demo) Links.seedDemo() else load()
    }

    /** Landed somewhere else: every visit stays on the day it was, wherever you are now. Nothing to send. */
    fun timeZoneChanged() {
        var moved = false
        val out = visits.map { v -> v.reanchored()?.also { moved = true } ?: v }
        if (!moved) return
        visits = out.sortedWith(Facts.newestFirst)
        save()
    }

    // MARK: Reading

    val places: List<Place> get() {
        memo.places?.let { return it }
        val seen = HashSet<String>(); val out = mutableListOf<Place>()
        for (p in visits.map { it.place } + wantToGo + lists.flatMap { it.places }) if (seen.add(p.id)) out.add(p)
        memo.places = out
        return out
    }
    fun place(id: String): Place? {
        if (memo.placeByID == null) memo.placeByID = byId(places) { it.id }
        return memo.placeByID?.get(id)
    }
    /** Each place's visits, newest first. */
    private val byPlace: Map<String, List<Visit>> get() {
        memo.byPlace?.let { return it }
        val b = LinkedHashMap<String, MutableList<Visit>>()
        for (v in visits) b.getOrPut(v.place.id) { mutableListOf() }.add(v)
        memo.byPlace = b
        return b
    }
    fun visits(at: Place): List<Visit> = byPlace[at.id] ?: emptyList()
    fun visited(p: Place): Boolean = byPlace[p.id] != null
    fun isSaved(p: Place): Boolean = wantToGo.contains(p) || lists.any { p.id in it.placeIDs }
    /** Spots you've been, counting a brand with several outlets once. */
    val spotCount: Int get() = visits.map { Outlet.key(it.place) }.toSet().size

    /** Cities you've logged or saved spots in, busiest first. */
    val cities: List<City> get() {
        memo.cities?.let { return it }
        val all = visits.map { it.place } + wantToGo
        val groups = all.groupBy { it.cityKey }
        val counts = HashMap<String, Int>(); val latest = HashMap<String, Instant>()
        for (v in visits) { val k = v.place.cityKey; counts[k] = (counts[k] ?: 0) + 1; latest.putIfAbsent(k, v.visitDate) }
        data class Made(val city: City, val count: Int, val last: Instant)
        val made = groups.map { (name, ps) ->
            val lats = ps.map { it.lat }; val lngs = ps.map { it.lng }
            val span = max(0.05, min(0.6, max(lats.max() - lats.min(), lngs.max() - lngs.min()) * 1.3))
            val c = City(name, name, City.flag(ps.firstOrNull { it.country.isNotEmpty() }?.country ?: ""),
                (lats.max() + lats.min()) / 2, (lngs.max() + lngs.min()) / 2, span)
            Made(c, counts[name] ?: 0, latest[name] ?: Instant.MIN)
        }
        // Busiest first; a tie goes to the one you went out in most recently, then by name.
        val sorted = made.sortedWith { a, b ->
            when {
                a.count != b.count -> b.count.compareTo(a.count)
                a.last != b.last -> b.last.compareTo(a.last)
                else -> a.city.name.compareTo(b.city.name)
            }
        }.map { it.city }
        val out = sorted.ifEmpty { listOf(City.anywhere) }
        memo.cities = out
        return out
    }
    val city: City get() = cities.firstOrNull { it.id == cityID } ?: cities[0]
    /** The first handful of spots: Home stays down to the map, the four actions and one next step until there's more. */
    val justStarted: Boolean get() = visits.size < 5 && wantToGo.size < 5
    val cityVisits: List<Visit> get() = visits.filter { it.place.cityKey == city.id }
    val cityWants: List<Place> get() = wantToGo.filter { it.cityKey == city.id || city.id.isEmpty() }
    fun cityFor(p: Place): City = cities.firstOrNull { it.id == p.cityKey } ?: City(p.cityKey, p.cityKey, City.flag(p.country), p.lat, p.lng, 0.1)
    fun spots(c: City): Int = visits.filter { it.place.cityKey == c.id }.map { Outlet.key(it.place) }.toSet().size

    /** Places first logged this calendar month, a brand with several outlets once. */
    val newThisMonth: Int get() = firstVisits.count { it.isIn(Facts.thisYear, Facts.thisMonth) }
    /** Your first ever visit to each place, oldest first (the yearly goal counts these). */
    val firstVisits: List<Visit> get() {
        memo.firsts?.let { return it }
        val out = YearGoal.firsts(visits)
        memo.firsts = out
        return out
    }
    /** The cities Home isn't framed on, busiest first: what the strip under the map offers. */
    val otherCities: List<City> get() = cities.filter { it.id != city.id }
    /** One pin per place, everywhere you've been or want to go: what the maps draw. */
    val allPins: Pair<List<Place>, List<Place>> get() {
        val seen = HashSet<String>()
        val v = visits.mapNotNull { if (seen.add(it.place.id)) it.place else null }
        return v to wantToGo.filter { it.id !in seen }
    }
    /** A frame that holds every spot you have, for the whole-world view: centre (lat, lng) and span. */
    val worldFrame: Triple<Double, Double, Double> get() {
        val ps = visits.map { it.place } + wantToGo
        val lngs = ps.map { it.lng }.sorted()
        val latMin = ps.minOfOrNull { it.lat }; val latMax = ps.maxOfOrNull { it.lat }
        if (latMin == null || latMax == null || lngs.isEmpty()) return Triple(City.anywhere.lat, City.anywhere.lng, City.anywhere.span)
        val west = lngs.first(); val east = lngs.last()
        // Longitude wraps round: frame the shortest arc that holds every spot.
        var gapStart = east; var gap = west + 360 - east
        for ((a, b) in lngs.zip(lngs.drop(1))) if (b - a > gap) { gapStart = a; gap = b - a }
        val width = 360 - gap
        var mid = gapStart + gap + width / 2
        while (mid > 180) mid -= 360
        while (mid < -180) mid += 360
        val span = max(0.08, min(140.0, max(latMax - latMin, width) * 1.4))
        return Triple((latMax + latMin) / 2, mid, span)
    }

    /** Area stamps: earned with your first spot in a neighbourhood. */
    val stamps: List<AreaStamp> get() {
        memo.stamps?.let { return it }
        val s = stamps(visits)
        memo.stamps = s
        return s
    }
    /** The areas you've been to for one kind of spot. */
    fun stamps(e: Experience?): List<AreaStamp> = if (e == null) stamps else stamps(visits.filter { it.place.experience == e })

    private fun stamps(vs: List<Visit>): List<AreaStamp> {
        val fmt = DateTimeFormatter.ofPattern("MMM yyyy", Locale.forLanguageTag(com.adityavaidya.chili.kit.L10n.language))
        val groups = vs.filter { it.place.areaName != null }.groupBy { Facts.Area(it.place.cityKey, it.place.areaName ?: "") }
        return groups.mapNotNull { (area, list) ->
            val first = list.minWithOrNull { a, b -> if (Facts.newer(b, a)) -1 else if (Facts.newer(a, b)) 1 else 0 } ?: return@mapNotNull null
            AreaStamp(area = area.name, city = first.place.areaCityLine,
                date = fmt.format(first.visitDate.atZone(ZoneId.systemDefault())), earned = first.visitDate,
                spots = list.map { Outlet.key(it.place) }.toSet().size, visits = list.size, last = list.maxOf { it.visitDate },
                experience = first.place.experience)
        }.sortedWith { a, b -> if (a.earned != b.earned) b.earned.compareTo(a.earned) else a.id.compareTo(b.id) }
    }

    /** Your latest visit to a place, at any of its outlets. Null when you haven't been. */
    fun latestVisit(p: Place): Visit? {
        if (memo.latest == null) memo.latest = byId(visits) { Outlet.key(it.place) }
        return byPlace[p.id]?.firstOrNull() ?: memo.latest?.get(Outlet.key(p))
    }

    /** A list's spots, the Hit list included: still to do, and done. */
    fun progress(id: String): ListProgress {
        memo.progress[id]?.let { return it }
        val out = if (id == HIT_LIST_KEY) {
            // Everything on it is still to do; what you've ticked off is remembered on the visit that did it.
            val seen = wantToGo.map { Outlet.key(it) }.toHashSet()
            ListProgress(wantToGo, visits.filter { it.fromHitList == true && seen.add(Outlet.key(it.place)) }.map { it.place })
        } else {
            val all = places(id)
            ListProgress(all.filter { latestVisit(it) == null }, all.filter { latestVisit(it) != null })
        }
        memo.progress[id] = out
        return out
    }

    /** Takes a spot out of the Hit list's Ticked off section. The visits stay. */
    fun forgetTicked(p: Place) {
        for (i in visits.indices) {
            val was = visits[i]
            if (was.fromHitList == true && Outlet.same(was.place, p)) {
                setVisit(i, was.copy(fromHitList = null))
                enqueueVisit(was.id, was)
            }
        }
    }

    /** The country a spot ranks in, as a code ("GB"); "" when there's no telling, and those rank among themselves. */
    fun countryKey(p: Place): String {
        val c = p.country.trim().uppercase()
        if (c.isNotEmpty()) return c
        Place.cityState("", p.lat, p.lng)?.let { state -> Place.cityStates.entries.firstOrNull { it.value == state }?.key?.let { return it } }
        if (memo.cityCountry == null) {
            memo.cityCountry = byId(visits.filter { it.place.country.isNotEmpty() && it.place.cityName.isNotEmpty() }) { it.place.cityName }
                .mapValues { it.value.place.country.uppercase() }
        }
        return if (p.cityName.isEmpty()) "" else memo.cityCountry?.get(p.cityName) ?: ""
    }

    /** Your places of one kind, best first: by verdict, then in the order you gave them. */
    fun ranked(e: Experience): List<Place> {
        memo.ranked[e]?.let { return it }
        val r = workOutRanked(e)
        memo.ranked[e] = r
        return r
    }

    private fun workOutRanked(e: Experience): List<Place> {
        // One entry per brand: several outlets of the same place rank once, shown as the one you went to last.
        val mine = visits.filter { it.place.experience == e }.sortedWith(Facts.newestFirst)
        val latestPlace = HashMap<String, Place>()
        for (v in mine) latestPlace.putIfAbsent(v.place.id, v.place)
        // Its verdict is the last one you gave it (see Facts).
        val now = LinkedHashMap<String, Pair<Place, Rating>>()
        for (v in mine) now.putIfAbsent(Outlet.key(v.place), v.place to v.rating)
        val order = rankings[e.raw] ?: emptyList()
        val placed = HashSet<String>(); val ranked = mutableListOf<Place>()
        for (id in order) {
            val p = latestPlace[id] ?: continue
            val k = Outlet.key(p)
            if (placed.add(k)) now[k]?.let { ranked.add(it.first) }
        }
        // Same verdict? Then by name, so the order is the same every time.
        val rest = now.filter { it.key !in placed }.values
            .sortedWith { a, b -> if (a.second.raw != b.second.raw) b.second.raw.compareTo(a.second.raw) else a.first.name.compareTo(b.first.name) }
            .map { it.first }
        return RankOrder.byVerdict(ranked + rest) { now[Outlet.key(it)]?.second?.raw ?: 0 }
    }

    /** The year's top five, answered: the picks take the order you chose, and each country keeps its own. */
    fun settleTopFive(e: Experience, picks: List<String>) {
        rankings = rankings + (e.raw to RankOrder.settle(ranked(e).map { it.id to countryKey(it) }, picks))
        enqueue(PendingOp.PutRankings)
    }

    // MARK: Facts about you (Facts.swift's extension)

    /** The visits anyone may see: everything made to be shared is made from these. */
    val openVisits: List<Visit> get() = visits.filter { !it.isJustMe }
    /** All your spots, best first, every kind together. */
    val rankedOverall: List<Facts.Ranked> get() {
        memo.overall?.let { return it }
        val place = HashMap<String, Int>()
        for (e in Experience.entries) ranked(e).forEachIndexed { i, p -> val k = Outlet.key(p); place[k] = min(place[k] ?: i, i) }
        val r = Facts.overall(visits, place)
        memo.overall = r
        return r
    }
    fun rankedOverall(vs: List<Visit>): List<Facts.Ranked> = Facts.overall(vs, rankedOverall)
    /** What you think of a place: the last verdict you gave it, at any of its outlets. */
    fun verdict(p: Place): Rating? {
        if (memo.verdicts == null) memo.verdicts = byId(Facts.spots(visits)) { it.key }.mapValues { it.value.rating }
        return memo.verdicts?.get(Outlet.key(p))
    }
    /** Your verdict as other people may see it: from the visits that aren't Just me. */
    fun openVerdict(p: Place): Rating? { val k = Outlet.key(p); return Facts.spots(openVisits.filter { Outlet.key(it.place) == k }).firstOrNull()?.rating }
    fun verdictOrNever(p: Place): Rating = verdict(p) ?: Rating.Never
    /** Cities you've been to. Saved ones don't count until you go. */
    val cityCount: Int get() = Facts.cities(visits).size
    fun countryCount(vs: List<Visit>): Int = (vs.map { countryKey(it.place) }.toSet() - "").size
    /** Where you always end up: your regular, or your number one until there is one. */
    val goTo: Place? get() = Facts.regular(visits)?.first ?: rankedOverall.firstOrNull()?.let { if (it.rating.raw >= Rating.Solid.raw) it.place else null }
    /** How many times a friend has loved a spot they first saw on yours. */
    val ledCount: Int get() = Session.user?.ledCount ?: 0
    fun crew(vs: List<Visit>): List<Facts.Person> = Facts.crew(vs) { company(it) }
    /** Spots logged this month. */
    val spotsThisMonth: Int get() = Facts.spots(visits.filter { it.isIn(Facts.thisYear, Facts.thisMonth) }).size

    // MARK: Who a name means (Models.swift's extension)

    /** "Anousha", "anousha" and "Anousha Rao" are all your friend Anousha Rao. A first name two friends share matches nobody. */
    fun friend(named: String): Friend? {
        val t = named.trim()
        if (t.isEmpty()) return null
        friends.firstOrNull { it.name.trim().equals(t, ignoreCase = true) }?.let { return it }
        val firsts = friends.filter { PastVisits.sameName(t, it.name) }
        return if (firsts.size == 1) firsts[0] else null
    }
    /** Everyone on a visit, once each: friends by id ("u:"), then the other names ("n:"). */
    fun company(v: Visit): List<Pair<String, String>> {
        val out = mutableListOf<Pair<String, String>>()
        fun add(k: String, n: String) { if (out.none { it.first == k }) out.add(k to n) }
        for (id in v.withIds) friends.firstOrNull { it.id == id }?.let { add("u:$id", it.name) }
        for (raw in v.with) {
            val t = raw.trim()
            if (t.isEmpty()) continue
            val f = friends.firstOrNull { it.id in v.withIds && PastVisits.sameName(t, it.name) } ?: friend(t)
            if (f != null) add("u:" + f.id, f.name) else add("n:" + t.lowercase(), t)
        }
        return out
    }
    fun companyNames(v: Visit): List<String> = company(v).map { it.second }
    /** The names on a visit that aren't a friend: the people to send a link to. */
    fun guestNames(names: List<String>, tagged: List<String> = emptyList()): List<String> {
        val t0 = friends.filter { it.id in tagged }
        val out = mutableListOf<String>()
        for (n in names) {
            val t = n.trim()
            if (t.isEmpty()) continue
            if (t0.any { PastVisits.sameName(t, it.name) } || friend(t) != null) continue
            if (out.any { it.equals(t, ignoreCase = true) }) continue
            out.add(t)
        }
        return out
    }

    // MARK: Ranking per country (Ranking.swift's extension)

    fun countryName(code: String): String = if (code.isEmpty()) "" else Locale("", code).getDisplayCountry(Locale.forLanguageTag(com.adityavaidya.chili.kit.L10n.language)).ifEmpty { code }
    /** Your places of one kind in one country, best first. */
    fun ranked(e: Experience, country: String): List<Place> = ranked(e).filter { countryKey(it) == country }
    /** The countries you've ranked this kind in (every kind for null), the one with the most spots first. */
    fun rankedCountries(e: Experience? = null): List<String> {
        val all = (e?.let { listOf(it) } ?: Experience.entries).flatMap { ranked(it) }.map { countryKey(it) }.filter { it.isNotEmpty() }
        val counts = all.groupingBy { it }.eachCount()
        return counts.keys.sortedWith { a, b -> if (counts[a] != counts[b]) counts[b]!!.compareTo(counts[a]!!) else a.compareTo(b) }
    }
    fun countryShown(p: Place, e: Experience): String? {
        val c = countryKey(p)
        if (c.isEmpty() || rankedCountries(e).none { it != c }) return null
        return countryName(c)
    }
    fun standing(p: Place, e: Experience): Standing? {
        val list = ranked(e, countryKey(p))
        val pos = list.indexOfFirst { Outlet.same(it, p) }
        if (pos < 0) return null
        return Standing(pos, list, countryShown(p, e))
    }

    // MARK: Writing (always local first, then queued for sync)

    private fun setVisit(i: Int, v: Visit) { visits = visits.toMutableList().also { it[i] = v } }
    private fun index(id: String) = visits.indexOfFirst { it.id == id }

    /**
     * Saves a visit. Returns facts for the celebration screen. `rankPosition` is its place, from 0, among your other spots
     * of its kind in its country. `base`: the visit as the form that edited it opened with.
     */
    fun log(visit0: Visit, rankPosition: Int?, base: Visit? = null): LogResult {
        val area = visit0.place.areaName
        val newArea = area != null && visits.none { it.place.cityKey == visit0.place.cityKey && it.place.areaName == area && it.id != visit0.id }
        // Another outlet of a place you've been is "back again", at a new location, not a new spot.
        val firstTime = visits.none { Outlet.same(it.place, visit0.place) && it.id != visit0.id }
        val newOutlet = !firstTime && visits.none { it.place.id == visit0.place.id && it.id != visit0.id }
        val old = visits.firstOrNull { it.id == visit0.id }
        // On your lists before this visit: worked out now, as logging takes it off the Hit list.
        val brand = Outlet.key(visit0.place); val cityKey = visit0.place.cityKey
        fun isIt(p: Place) = p.id == visit0.place.id || (p.cityKey == cityKey && Outlet.key(p) == brand)
        val wanted = if (old == null) wantToGo.filter(::isIt) else emptyList()
        val onLists = if (old == null && firstTime) lists.filter { l -> l.places.any(::isIt) } else emptyList()
        var visit = visit0
        if (old != null && base != null) visit = visit.edited(since = base, onto = old)
        // Been here before: it stays the kind you have it as.
        if (old == null) visits.firstOrNull { it.place.id == visit.place.id }?.let { known -> visit = visit.copy(place = visit.place.filed(known.place.experience)) }
        // Editing a visit keeps what it ticked off.
        visit = visit.copy(fromHitList = if (wanted.isEmpty()) old?.fromHitList else true,
            loggedAt = if (old != null) old.loggedAt else visit.loggedAt ?: Instant.now())
        val before = verdict(visit.place)
        visits = (visits.filter { it.id != visit.id } + visit).sortedWith(Facts.newestFirst)
        if (rankPosition != null) {
            val e = visit.place.experience; val country = countryKey(visit.place)
            val others = ranked(e).filter { !Outlet.same(it, visit.place) }
            val home = others.indices.filter { countryKey(others[it]) == country }
            // Right before the spot it beat, or right after the last one in its country.
            val at = if (rankPosition < home.size) home[max(0, rankPosition)] else home.lastOrNull()?.let { it + 1 } ?: others.size
            val order = others.map { it.id }.toMutableList()
            order.add(at, visit.place.id)
            rankings = rankings + (e.raw to order)
            val i = index(visit.id)
            val s = standing(visit.place, e)
            if (i >= 0 && s != null) setVisit(i, visits[i].copy(rank = s.pos + 1))
        }
        for (p in wanted) setHitList(p, on = false)
        if (cityID.isEmpty() || cities.none { it.id == cityID }) cityID = visit.place.cityKey
        enqueueVisit(visit.id, old)
        if (rankPosition != null) enqueue(PendingOp.PutRankings) else if (before != null) verdictMoved(visit.place, before)
        Links.tripLogged(visit.place)
        Links.nudgeLogged(visit.place)
        if (old == null) Links.outNowSaved(visit)
        // Logged from anywhere: a calendar booking it matches is done too.
        Links.calendarSweep()
        // Visits in the month this visit was in, which isn't always this month.
        val y = visit.year; val m = visit.month
        val thisMonth = visits.count { it.isIn(y, m) }
        return LogResult(spotNumber = spotCount, newArea = newArea, firstTime = firstTime, visitsThisMonth = thisMonth, newOutlet = newOutlet,
            ticked = ListTick.line(wanted.isNotEmpty(), onLists.map { l -> val p = progress(l.id); ListTick(l.name, p.done.size, p.total) }))
    }

    /** A new verdict without a comparison: the spot gives up its old place and joins the end of its new verdict's group. */
    private fun verdictMoved(p: Place, before: Rating) {
        val now = verdict(p) ?: return
        if (now == before) return
        val gone = visits.filter { Outlet.same(it.place, p) }.map { it.place.id }.toSet(); val k = p.experience.raw
        val order = rankings[k] ?: return
        if (order.none { it in gone }) return
        rankings = rankings + (k to order.filter { it !in gone })
        enqueue(PendingOp.PutRankings)
    }

    /** Makes one of a visit's photos its cover (the first), the one on its card and its poster. */
    fun setCover(file: String, visitID: String) {
        val i = index(visitID); if (i < 0) return
        val photos = visits[i].photoFiles.toMutableList()
        val j = photos.indexOf(file); if (j <= 0) return
        photos.removeAt(j); photos.add(0, file)
        setVisit(i, visits[i].copy(photoFiles = photos))
        save()
    }

    /** Sends who came along and the bill for a saved visit (after the visit itself). */
    fun shareOuting(visitID: String) { if (visits.any { it.id == visitID }) enqueue(PendingOp.TagOuting(visitID)) }

    /** Links a visit you logged yourself to the shared visit a friend tagged you on. */
    fun link(visitID: String, outingId: String) {
        val i = index(visitID); if (i < 0) return
        val was = visits[i]
        setVisit(i, was.copy(outingId = outingId))
        enqueueVisit(visitID, was)
    }
    /** The same, taking the shared day and time of day with it (the server does too). */
    fun link(visitID: String, o: Outing) {
        val i = index(visitID); if (i < 0) return
        setVisit(i, visits[i].copy(visitDate = o.visitDate, moment = o.moment ?: ""))
        link(visitID, o.id)
    }

    /** Somebody you typed in opened their link: on your own copy the typed name becomes them, on the bill too. */
    fun nameGuests(o: Outing) {
        val came = o.people.filter { it.was != null }
        val i = visits.indexOfFirst { it.outingId == o.id }
        if (came.isEmpty() || i < 0) return
        val with = visits[i].with.toMutableList(); val ids = visits[i].withIds.toMutableList(); var bill = visits[i].bill
        for (m in came) {
            val typed = { n: String -> n.equals(m.was ?: "", ignoreCase = true) }
            if (with.none(typed)) continue
            with.removeAll { typed(it) || it == m.name }
            with.add(m.name)
            if (m.id !in ids) ids.add(m.id)
            bill?.let { b ->
                val j = b.parts.indexOfFirst { it.userId == null && typed(it.name ?: "") }
                if (j >= 0 && b.parts.none { it.userId == m.id }) {
                    bill = b.copy(parts = b.parts.toMutableList().also { it[j] = it[j].copy(userId = m.id, name = null) })
                }
            }
        }
        if (with == visits[i].with && ids == visits[i].withIds) return
        setVisit(i, visits[i].copy(with = with, withIds = ids, bill = bill))
        // Kept here only: the server put their name on your visit when they opened the link.
        save()
        // Opening the link made you friends: their name and photo come with that.
        if (came.any { m -> friends.none { it.id == m.id } }) scope.launch { pullFriends() }
    }

    /** A visit of yours that the server made a shared one, and the people on it by name. Kept here only. */
    fun nowShared(visitID: String, o: Outing) {
        val i = index(visitID)
        if (i >= 0 && visits[i].outingId != o.id) { setVisit(i, visits[i].copy(outingId = o.id)); save() }
        nameGuests(o)
    }

    /** What you spent is your part of the bill, whoever last changed it. An amount you typed that never came from a bill stays. */
    fun takeShare(o: Outing, asked: Mark) {
        val bill = o.bill ?: return; val mine = o.yourShare ?: return
        if (o.invited || loadBlocked) return
        val i = visits.indexOfFirst { it.outingId == o.id }; if (i < 0) return
        val v = visits[i]; val cost = v.answer("cost") ?: ""; val table = v.answer("costTable") ?: ""
        if (cost.isNotEmpty() && table.isEmpty()) return
        // Yours on its way up, or changed since we asked: newer than this answer.
        val newer = changed(asked)
        if (onItsWay(v.id) || sharedPartWaiting(v.id) || "v:" + v.id in newer || "o:" + v.id in newer) return
        fun same(saved: String, amount: Double) = Money.parse(saved)?.let { it.first == bill.currency && abs(it.second - amount) < 0.005 } ?: false
        if (same(cost, mine) && same(table, bill.total)) return
        val spent = Money.precise(bill.currency, mine); val whole = Money.precise(bill.currency, bill.total)
        if (cost == spent && table == whole) return
        setVisit(i, v.copy(answers = v.answers + mapOf("cost" to spent, "costTable" to whole)))
        // Never sent: every phone works it out itself.
        save()
    }

    /** Links friends to a past visit: they're tagged, and their typed name comes off so nobody shows twice. */
    fun tagPastFriends(visitID: String, friends: List<Friend>, joining: Outing? = null): Boolean {
        val i = index(visitID); if (i < 0) return false
        var v = visits[i]
        if (joining != null && v.outingId == null) {
            val me = Session.user?.id
            val ids = v.withIds.toMutableList(); val with = v.with.toMutableList()
            for (p in joining.people) if (p.id != me && p.id !in ids) ids.add(p.id)
            for (g in joining.guestNames) if (with.none { it.equals(g, ignoreCase = true) }) with.add(g)
            v = v.copy(outingId = joining.id, visitDate = joining.visitDate, moment = joining.moment ?: "", withIds = ids, with = with)
        }
        val ids = v.withIds.toMutableList()
        for (f in friends) if (f.id !in ids) ids.add(f.id)
        val named = v.with
        val with = v.with.toMutableList()
        for (f in friends) {
            fun first(n: String) = n.split(" ").firstOrNull()?.lowercase() ?: ""
            // You've just said it's them, so a different surname is them too when it's the only one.
            val alike = with.filter { first(it) == first(f.name) }
            with.removeAll { PastVisits.sameName(it, f.name) || alike == listOf(it) }
        }
        v = v.copy(withIds = ids, with = with, namesOff = (((v.namesOff ?: emptyList()).toSet() + named.toSet()) - with.toSet()).toList())
        val was = visits[i]
        setVisit(i, v)
        enqueueVisit(visitID, was)
        enqueue(PendingOp.TagOuting(visitID))
        return true
    }

    fun deleteVisit(v: Visit) {
        // It ticked a spot off your Hit list: a later visit keeps the tick, otherwise the spot is still to do.
        val gone = visits.firstOrNull { it.id == v.id }
        if (gone != null && gone.fromHitList == true) {
            val i = visits.indexOfFirst { it.id != gone.id && it.visitDate >= gone.visitDate && Outlet.same(it.place, gone.place) }
            if (i >= 0) {
                if (visits[i].fromHitList != true) { val was = visits[i]; setVisit(i, was.copy(fromHitList = true)); enqueueVisit(was.id, was) }
            } else if (wantToGo.none { Outlet.same(it, gone.place) }) setHitList(gone.place, on = true)
        }
        val before = verdict(v.place)
        visits = visits.filter { it.id != v.id }
        enqueue(PendingOp.DeleteVisit(v.id))
        if (before != null) verdictMoved(v.place, before)
        // The photos go once Undo has had its chance, and only if the visit didn't come back.
        val files = v.photoFiles; val clips = v.videoFiles; val id = v.id
        scope.launch {
            delay(8_000)
            if (visits.any { it.id == id }) return@launch
            Photos.delete(files)
            Videos.delete(clips)
        }
    }

    /** Changes one place everywhere it's saved, and syncs what changed. */
    private fun everywhere(id: String, fix: (Place) -> Place?) {
        visits.forEachIndexed { i, v -> if (v.place.id == id) fix(v.place)?.let { setVisit(i, v.copy(place = it)); enqueue(PendingOp.PutPlace(v.id)) } }
        val w = wantToGo.indexOfFirst { it.id == id }
        if (w >= 0) fix(wantToGo[w])?.let { p -> wantToGo = wantToGo.toMutableList().also { it[w] = p }; enqueue(PendingOp.PutList(HIT_LIST_KEY)) }
        lists.forEachIndexed { i, l ->
            val j = l.places.indexOfFirst { it.id == id }
            if (j >= 0) fix(l.places[j])?.let { p ->
                lists = lists.toMutableList().also { it[i] = l.copy(places = l.places.toMutableList().also { ps -> ps[j] = p }) }
                enqueue(PendingOp.PutList(l.id))
            }
        }
    }

    /** Gives a place a better neighbourhood name everywhere it's saved. */
    fun setArea(area: String, placeId: String) = everywhere(placeId) { if (it.area != area) it.copy(area = area) else null }

    /** Gives a place its city (and country, if it had none) everywhere it's saved. */
    fun setCity(city: String, country: String, placeId: String) = everywhere(placeId) { p ->
        var q = p; var changed = false
        if (q.city != city) { q = q.copy(city = city); changed = true }
        if (q.country.isEmpty() && country.isNotEmpty()) { q = q.copy(country = country); changed = true }
        if (changed) q else null
    }

    /** Re-files a place under another kind everywhere it's saved: it leaves the old ranking and joins the end of the new one. */
    fun setExperience(e: Experience, placeId: String) {
        var old: Experience? = null
        visits.forEachIndexed { i, v ->
            if (v.place.id == placeId && v.place.experience != e) {
                old = v.place.experience
                val cuisine = if (v.place.cuisine == v.place.experience.single) e.single else v.place.cuisine
                setVisit(i, v.copy(place = v.place.copy(experience = e, cuisine = cuisine)))
                enqueue(PendingOp.PutPlace(v.id))
            }
        }
        val w = wantToGo.indexOfFirst { it.id == placeId }
        if (w >= 0 && wantToGo[w].experience != e) { wantToGo = wantToGo.toMutableList().also { it[w] = it[w].copy(experience = e) }; enqueue(PendingOp.PutList(HIT_LIST_KEY)) }
        lists.forEachIndexed { i, l ->
            val j = l.places.indexOfFirst { it.id == placeId }
            if (j >= 0 && l.places[j].experience != e) {
                lists = lists.toMutableList().also { it[i] = l.copy(places = l.places.toMutableList().also { ps -> ps[j] = ps[j].copy(experience = e) }) }
                enqueue(PendingOp.PutList(l.id))
            }
        }
        old?.let { o ->
            val r = rankings.toMutableMap()
            r[o.raw]?.let { r[o.raw] = it.filter { x -> x != placeId } }
            r[e.raw]?.let { if (placeId !in it) r[e.raw] = it + placeId }
            rankings = r
            enqueue(PendingOp.PutRankings)
        }
    }

    fun setHitList(p: Place, on: Boolean) {
        Links.hitSince(listOf(p.id), on)
        if (on) { if (!wantToGo.contains(p)) wantToGo = listOf(p) + wantToGo } else { wantToGo = wantToGo.filter { it != p }; Links.wantReasonClear(p.id) }
        enqueue(PendingOp.PutList(HIT_LIST_KEY))
    }

    fun toggle(p: Place, list: SpotList) {
        val i = lists.indexOfFirst { it.id == list.id }; if (i < 0) return
        val ps = lists[i].places.toMutableList()
        val j = ps.indexOf(p)
        if (j >= 0) ps.removeAt(j) else ps.add(p)
        lists = lists.toMutableList().also { it[i] = it[i].copy(places = ps) }
        enqueue(PendingOp.PutList(list.id))
    }

    private fun newListId() = "list-" + UUID.randomUUID().toString().uppercase().take(12).lowercase()

    /** A friend's trip, kept as a list. */
    fun addList(name: String, emoji: String, p: Place) {
        val l = SpotList(id = newListId(), name = name, emoji = emoji, places = listOf(p))
        Links.savedListAdded(l.id)
        lists = listOf(l) + lists
        enqueue(PendingOp.PutList(l.id))
    }
    /** A new, empty list (from Home's New list); returns its ID so the app can open it. */
    fun newList(name: String, p: Place? = null): String {
        val l = SpotList(id = newListId(), name = name, emoji = "", places = listOfNotNull(p))
        lists = listOf(l) + lists
        enqueue(PendingOp.PutList(l.id))
        return l.id
    }
    /** "Save all to Chili" from someone's shared list: a new list of yours with all of it. Returns its ID. */
    fun newList(name: String, places: List<Place>): String {
        val seen = HashSet<String>()
        val l = SpotList(id = newListId(), name = name, emoji = "", places = places.filter { seen.add(it.id) })
        Links.savedListAdded(l.id)
        lists = listOf(l) + lists
        enqueue(PendingOp.PutList(l.id))
        return l.id
    }
    /** Several spots onto the Hit list in one change (one sync, not one per spot). Returns how many were new. */
    fun addToHitList(ps: List<Place>): Int {
        val have = wantToGo.map { it.id }.toHashSet()
        val more = ps.filter { have.add(it.id) }
        if (more.isEmpty()) return 0
        wantToGo = more + wantToGo
        Links.hitSince(more.map { it.id }, true)
        enqueue(PendingOp.PutList(HIT_LIST_KEY))
        return more.size
    }

    /** Your shared list with the most spots: the "Steal my list" story card links to it. */
    val bestSharedList: SpotList? get() = lists.filter { it.isShared }.maxByOrNull { it.places.size }

    /** Turns a list's public page on or off. Shows "Couldn't save. Retry" when it doesn't land. */
    suspend fun setShared(id: String, on: Boolean): Boolean {
        val i = lists.indexOfFirst { it.id == id }; if (i < 0) return false
        if (demo) {
            var l = lists[i].copy(shared = on)
            if (on && l.shareUrl == null) l = l.copy(shareUrl = AppConfig.apiBase + "/l/demo-$id")
            lists = lists.toMutableList().also { it[i] = l }
            return true
        }
        if (lists[i].isEditor) return false
        return saving(if (on) L("Couldn't share the list.") else L("Couldn't stop sharing it.")) {
            putOwnNow(id) { it.copy(shared = on) }
        }
    }

    /** What the server said about a list (its id, link, people and version), kept without touching the spots. */
    private fun adoptServer(out: ListDTO.Out, id: String) {
        if (id == HIT_LIST_KEY) { hitVersion = out.version; hitBase = out.items.map { it.place.place.id }; save(); return }
        val i = lists.indexOfFirst { it.id == id }; if (i < 0) return
        var l = lists[i]
        l = l.copy(serverId = out.listId ?: l.serverId, shared = out.shared, shareUrl = out.shareUrl, role = out.role ?: l.role,
            owner = out.owner ?: l.owner, collaborators = out.collaborators ?: l.collaborators)
        out.version?.let { v -> l = l.copy(version = v, baseIDs = out.items.map { it.place.place.id }, baseName = out.name) }
        lists = lists.toMutableList().also { it[i] = l }
        save()
    }

    /** A refused list change as an error `saving` can show: the server's own words, or busy for a 5xx. */
    fun listError(status: Int, data: String): ApiError {
        if (status >= 500 || status == 429) return ApiError.Server(ApiError.BUSY)
        val said = runCatching { Api.json.parseToJsonElement(data).field("error")?.let { (it as? kotlinx.serialization.json.JsonPrimitive)?.content } }.getOrNull()
        return ApiError.Server(said ?: "That didn't work. Try again.")
    }

    fun renameList(id: String, name: String) {
        val i = lists.indexOfFirst { it.id == id }; if (i < 0 || name.isEmpty()) return
        lists = lists.toMutableList().also { it[i] = it[i].copy(name = name) }
        enqueue(PendingOp.PutList(id))
    }
    /** Adds or takes away a spot on any list, the Hit list included. */
    fun set(p: Place, listId: String, on: Boolean) {
        if (listId == HIT_LIST_KEY) { setHitList(p, on); return }
        val l = lists.firstOrNull { it.id == listId } ?: return
        if ((p.id in l.placeIDs) != on) toggle(p, l)
    }
    /** The spots on a list, the Hit list included. */
    fun places(listId: String): List<Place> = if (listId == HIT_LIST_KEY) wantToGo else (lists.firstOrNull { it.id == listId }?.places ?: emptyList())
    fun deleteList(l: SpotList) {
        lists = lists.filter { it.id != l.id }
        enqueue(PendingOp.DeleteList(l.id))
    }

    // MARK: Friends and safety

    @Serializable private data class InviteAnswer(val friend: Friend, val status: String? = null)
    @Serializable private data class StatusAnswer(val status: String)

    /** Sends a friend request by code (or says yes, if they'd already asked you) and says how it went. */
    suspend fun acceptInvite(code: String, key: String? = null): Boolean = saving {
        val r = try {
            Api.call<InviteAnswer>("POST", "/friends/invite", buildJsonObject { put("code", code); key?.let { put("key", it) } })
        } catch (e: ApiError) {
            // Refused with a reason: asking again won't change it.
            if (e is ApiError.Server && !e.retryable) Links.inviteWaitingClear(code)
            throw e
        }
        Links.inviteWaitingClear(code)
        pullFriends()
        val name = FirstName.of(r.friend.name)
        if (r.status == "requested") Links.askForPush()
        banner = if (r.status == "requested") L("Request sent. %@ gets it in Chili and just says yes.", name) else L("You and %@ are now friends.", name)
    }

    /** Asks someone to be friends. "requested", "friends" (they'd already asked you), or null when it didn't go through. */
    suspend fun requestFriend(id: String): String? {
        var status: String? = null
        saving(L("Couldn't send the request.")) {
            val r = Api.call<StatusAnswer>("POST", "/friends/$id/request", JsonObject(emptyMap()))
            status = r.status
            if (r.status == "requested") Links.askForPush()
            pullFriends()
        }
        return status
    }

    /** "Not now" on a request, or taking back one you sent: the request goes, nobody is told. */
    fun dropRequest(f: Friend) {
        incoming = incoming.filter { it.id != f.id }
        outgoing = outgoing.filter { it.id != f.id }
        enqueue(PendingOp.Unfriend(f.id))
    }

    suspend fun acceptRequest(f: Friend): Boolean {
        // Off the requests list at once, so a second tap has nothing to accept.
        if (incoming.none { it.id == f.id }) return false
        incoming = incoming.filter { it.id != f.id }
        if (demo) { if (friends.none { it.id == f.id }) friends = friends + f; return true }
        val ok = saving {
            Api.empty("POST", "/friends/${f.id}/accept")
            pullFriends()
        }
        // Didn't go through: the request stays where it was.
        if (!ok && incoming.none { it.id == f.id }) incoming = incoming + f
        return ok
    }

    // Removing, blocking and unblocking go through the same queue as visits.
    fun removeFriend(f: Friend) {
        enqueue(PendingOp.Unfriend(f.id))
        friendEnded(f)
        Links.followsDrop(f.id)
    }
    /** Not friends any more: what only friends share goes from this phone. */
    fun friendEnded(f: Friend) {
        friends = friends.filter { it.id != f.id }
        friendVisits = friendVisits.filter { it.friend.id != f.id }
        Links.friendGone(f.id)
    }
    fun outgoingEnded(f: Friend) { outgoing = outgoing.filter { it.id != f.id } }

    /** Blocked, or removed and the server hasn't heard yet: what it sends back may still have them. */
    val hiddenPeople: Set<String> get() = pending.mapNotNull { it.hidesFriend }.toSet() + blocked.map { it.id }

    /** Keeps a friend, without their visits in your feed or alerts about them. */
    suspend fun setMuted(f: Friend, on: Boolean) {
        saving {
            Api.empty(if (on) "PUT" else "DELETE", "/friends/${f.id}/mute")
            val i = friends.indexOfFirst { it.id == f.id }
            if (i >= 0) friends = friends.toMutableList().also { it[i] = it[i].copy(muted = on) }
            val name = FirstName.of(f.name)
            if (on) {
                friendVisits = friendVisits.filter { it.friend.id != f.id }
                save()
                banner = L("Muted %@. Their visits stay out of your feed, and they aren't told.", name)
            } else {
                pullFriends()
                banner = L("%@ is back in your feed.", name)
            }
        }
    }

    fun block(f: Friend) {
        friends = friends.filter { it.id != f.id }
        incoming = incoming.filter { it.id != f.id }
        friendVisits = friendVisits.filter { it.friend.id != f.id }
        if (blocked.none { it.id == f.id }) blocked = blocked + f
        enqueue(PendingOp.Block(f.id))
        Links.followsDrop(f.id)
        Links.friendGone(f.id)
        scope.launch { Links.afterBlock() }
        banner = L("Blocked %@. They can't see your visits and you won't see theirs.", f.name)
    }
    fun unblock(f: Friend) {
        blocked = blocked.filter { it.id != f.id }
        enqueue(PendingOp.Unblock(f.id))
    }

    /** Reported from this phone since Chili opened: the server leaves these out of the next feed page. */
    var reportedVisits by mutableStateOf(setOf<String>()); private set
    suspend fun report(visit: FriendVisit?, user: Friend?, reason: String) {
        saving {
            Api.empty("POST", "/reports", buildJsonObject { visit?.let { put("visitId", it.id) }; user?.let { put("userId", it.id) }; put("reason", reason) })
            if (visit != null) { reportedVisits = reportedVisits + visit.id; friendVisits = friendVisits.filter { it.id != visit.id } }
            banner = ReportReason.thanks(reason)
        }
    }

    // MARK: City index (how much of a city you've covered)

    @Serializable private data class IndexAnswer(val index: CityIndex)
    suspend fun loadIndex(c: City) {
        if (demo || c.id.isEmpty() || indexes[c.id] != null || c.id in indexUnavailable) return
        val r = runCatching { Api.call<IndexAnswer>("GET", "/index", query = mapOf("name" to c.name, "lat" to "${c.lat}", "lng" to "${c.lng}")) }.getOrNull()
        if (r != null && r.index.total > 0) { indexes = indexes + (c.id to r.index); save() }
        // No count this time: say so plainly instead of "Counting…" forever; the next launch tries again.
        else indexUnavailable = indexUnavailable + c.id
    }

    // MARK: Sync

    /** Visits changed here and not on the server yet, as they were before: only what's different goes up. */
    private val bases = HashMap<String, Visit>()
    /** The Hit list as the server last had it: see `SpotList.version`. */
    private var hitVersion: Long? = null
    private var hitBase: List<String>? = null

    /** A changed visit on its way up. `was`: how it was before; null for a new one, which goes whole. */
    private fun enqueueVisit(id: String, was0: Visit?) {
        var was = was0
        if (was != null && bases[id] == null && "v:$id" !in rejected && PendingOp.PutVisit(id) !in pending) {
            // Its place was tidied and that hasn't gone yet: it goes with this.
            if (PendingOp.PutPlace(id) in pending) was = was.copy(place = was.place.copy(area = was.place.area + " "))
            bases[id] = was
        }
        enqueue(PendingOp.PutVisit(id))
    }

    private fun enqueue(op0: PendingOp) {
        // The whole visit is going up already, or was refused and is offered again whole: the place goes with it.
        var op = op0
        if (op is PendingOp.PutPlace && (op.target in rejected || PendingOp.PutVisit(op.id) in pending)) op = PendingOp.PutVisit(op.id)
        val p = pending.filter { it.target != op.target }.toMutableList()
        p.add(op)
        // The tags on a visit go after the visit itself, or the server hasn't got it to tag.
        if (op is PendingOp.PutVisit) { val i = p.indexOf(PendingOp.TagOuting(op.id)); if (i >= 0) p.add(p.removeAt(i)) }
        pending = p
        rejected = rejected - op.target
        generation[op.target] = (generation[op.target] ?: 0) + 1
        save()
        scope.launch { flush() }
    }

    /** Visits and lists whose delete is still queued. */
    private val queuedDeletes: Set<String> get() = pending.filter { it is PendingOp.DeleteVisit || it is PendingOp.DeleteList }.map { it.target }.toSet()

    /** A moment in the queue: how many times each thing had been changed, and what was still on its way. */
    data class Mark(val count: Map<String, Int>, val waiting: Set<String>)
    /** What was changed on this phone since `before` was noted, even if it has gone up in the meantime. */
    fun changed(before: Mark): Set<String> = before.waiting + generation.filter { (before.count[it.key] ?: 0) != it.value }.keys
    val changeMark: Mark get() = Mark(HashMap(generation), pending.map { it.target }.toSet())

    /** A visit that isn't on the server yet (still queued, or refused): photo backup waits for it. */
    fun onItsWay(visitID: String): Boolean { val t = "v:$visitID"; return t in rejected || pending.any { it.target == t } }

    /** Pushes queued changes. Safe to call any time; does nothing offline or signed out. */
    suspend fun flush() {
        if (demo || loadBlocked || Api.token == null || syncing) return
        syncing = true
        val who = owner
        try {
            while (true) {
                val op = pending.firstOrNull { !(it.isDelete && it.target in heldDeletes) } ?: break
                if (owner != who || Api.token == null) return
                val sentAt = generation[op.target] ?: 0
                val status = try { send(op) } catch (e: ApiError.Offline) {
                    // No answer: tried again, every half minute at most.
                    retryLater(atMost = 30.0)
                    return
                } catch (e: Exception) { return }   // signed out: signing in tries again
                if (owner != who) return   // signed out while it was sending
                if (status in 200..299 || (op.isDelete && (status == 404 || status == 410))) {
                    finished(op, sentAt)
                    if (op is PendingOp.PutVisit && op !in pending) {
                        bases.remove(op.id)
                        // Your part of the bill, worked out here, on the copy that came back.
                        visits.firstOrNull { it.id == op.id }?.outingId?.let { OutingStore.byId[it] }?.let { o -> nameGuests(o); takeShare(o, changeMark) }
                    } else if (op is PendingOp.DeleteVisit && op !in pending) bases.remove(op.id)
                } else if (status in listOf(400, 403, 404, 409, 410, 413, 422)) {
                    // The server won't take it as it is. Keep it here rather than lose it, and offer it again next launch.
                    if (op.isPut) rejected = rejected + op.target
                    finished(op, sentAt)
                } else {
                    // 5xx, 429, 408: busy or down. Keep it queued and try again after a pause.
                    if (status == 500 && passOver(op)) continue
                    retryLater()
                    return
                }
            }
            retryDelay = 5.0
            scope.launch { Links.photoSyncRun(false) }
        } finally { syncing = false; save() }
    }

    /** Takes a sent change off the queue, unless it was changed again while it was sending (then the newer copy stays). */
    private fun finished(op: PendingOp, sentAt: Int) {
        failures.remove(op.target)
        if ((generation[op.target] ?: 0) != sentAt) return
        pending = pending.filter { it.target != op.target }
    }

    /** One the server trips over every time: after three tries it goes to the back, and the rest go on. */
    private fun passOver(op: PendingOp): Boolean {
        failures[op.target] = (failures[op.target] ?: 0) + 1
        if ((failures[op.target] ?: 0) < 3) return false
        val own = mutableListOf(op)
        if (op is PendingOp.PutVisit && PendingOp.TagOuting(op.id) in pending) own.add(PendingOp.TagOuting(op.id))
        if (pending.none { it !in own && (failures[it.target] ?: 0) < 3 && !(it.isDelete && it.target in heldDeletes) }) {
            scope.launch { Links.photoSyncRun(false) }   // photos of the visits that did get there
            return false
        }
        pending = pending.filter { it !in own } + own
        return true
    }

    private fun retryLater(atMost: Double = 300.0) {
        if (retryTask != null) return
        val wait = min(retryDelay, atMost)
        retryDelay = min(retryDelay * 2, 300.0)
        retryTask = scope.launch {
            delay((wait * 1000).toLong())
            retryTask = null
            flush()
        }
    }

    /** Your own visit is still on its way to the server. */
    fun visitWaiting(visitID: String): Boolean = pending.any { it.target == "v:$visitID" }
    /** Who came or the bill, changed here and not on the server yet. */
    fun sharedPartWaiting(visitID: String): Boolean = pending.any { it.target == "o:$visitID" }

    @Serializable private data class VisitAnswer(val visit: VisitDTO.Out)
    @Serializable private data class TagAnswer(val outing: O? = null, val billKept: Boolean? = null) { @Serializable data class O(val id: String) }
    @Serializable private data class RankingsBody(val rankings: Map<String, List<String>>? = null)

    private suspend fun send(op: PendingOp): Int = when (op) {
        is PendingOp.PutVisit -> {
            val id = op.id
            val v = visits.firstOrNull { it.id == id }
            if (v == null) 200 else {   // gone since; nothing to send
                val base = bases[id]
                val (status, data) = Api.sendReading("PUT", "/visits/$id", Api.body(VisitDTO.of(v, base)))
                // What your other phone saved comes back with the answer. Not over anything changed here while it was sending.
                if (status in 200..299 && base != null) {
                    val r = runCatching { Api.json.decodeFromString<VisitAnswer>(data) }.getOrNull()
                    val i = index(id)
                    if (r != null && i >= 0 && visits[i] == v) {
                        val l = visits[i]
                        setVisit(i, fresh(r.visit, l, l.photoFiles).copy(videoFiles = l.videoFiles))
                        visits = visits.sortedWith(Facts.newestFirst)
                    }
                }
                status
            }
        }
        is PendingOp.PutPlace -> {
            val v = visits.firstOrNull { it.id == op.id }
            if (v == null) 200 else Api.send("PUT", "/visits/${op.id}", Api.body(VisitDTO.of(v).copy(placeOnly = true)))
        }
        is PendingOp.TagOuting -> sendTags(op.id)
        PendingOp.PutRankings -> Api.send("PUT", "/rankings", Api.body(RankingsBody(rankings)))
        is PendingOp.DeleteVisit -> Api.send("DELETE", "/visits/${op.id}")
        is PendingOp.PutList -> sendList(op.id)
        // Someone else's list isn't yours to delete: you step off it.
        is PendingOp.DeleteList -> editorServerId(op.id)?.let { Api.send("POST", "/lists/by-id/$it/leave") } ?: Api.send("DELETE", "/lists/${op.id}")
        is PendingOp.Block -> Api.send("POST", "/blocks/${op.id}")
        is PendingOp.Unblock -> Api.send("DELETE", "/blocks/${op.id}")
        is PendingOp.Unfriend -> Api.send("DELETE", "/friends/${op.id}")
    }

    private suspend fun sendTags(id: String): Int {
        // Made Just me since: there's nobody to tag.
        val v = visits.firstOrNull { it.id == id } ?: return 200
        if (v.isJustMe) return 200
        // Friends go by id; only the names that aren't a friend go as guests, so nobody shows up twice.
        val body = OutingTagBody(friendIds = v.withIds, guests = guestNames(v.with, v.withIds), bill = v.bill,
            clearBill = if (v.bill == null && v.clearBill == true) true else null, newBill = if (v.bill != null && v.newBill == true) true else null,
            takenOff = (v.takenOff ?: emptyList()).filter { it !in v.withIds }, namesOff = v.namesOff ?: emptyList())
        val (status, data) = Api.sendReading("PUT", "/outings/by-visit/$id", Api.body(body))
        if (status !in 200..299) return status
        val r = runCatching { Api.json.decodeFromString<TagAnswer>(data) }.getOrNull()
        var i = index(id)
        if (v.newBill == true && i >= 0 && visits[i].bill == v.bill) {
            setVisit(i, visits[i].copy(newBill = null))
            // Somebody had split it already, and this phone hadn't heard: theirs stays.
            if (r?.billKept == true) {
                setVisit(i, visits[i].copy(bill = null))
                banner = L("The bill was split already, so that one stays.")
            }
        }
        i = index(id)
        if (i >= 0 && visits[i].clearBill != null) setVisit(i, visits[i].copy(clearBill = null))
        // Gone from the server: said once, so a friend putting them back later isn't undone from here.
        i = index(id)
        if (i >= 0 && (visits[i].takenOff != null || visits[i].namesOff != null)) {
            val ids = (visits[i].takenOff ?: emptyList()).toSet() - (v.takenOff ?: emptyList()).toSet()
            val names = (visits[i].namesOff ?: emptyList()).toSet() - (v.namesOff ?: emptyList()).toSet()
            setVisit(i, visits[i].copy(takenOff = ids.toList().ifEmpty { null }, namesOff = names.toList().ifEmpty { null }))
        }
        i = index(id)
        val o = r?.outing
        if (o != null && i >= 0 && visits[i].outingId != o.id) {
            setVisit(i, visits[i].copy(outingId = o.id))
            OutingStore.forget(o.id)
        }
        // The faces on the visit's card follow who's on it now.
        visits.firstOrNull { it.id == id }?.outingId?.let { shared -> scope.launch { OutingStore.get(shared) } }
        return status
    }

    /** Photos that came back from the account backup (a new phone or a reinstall). */
    fun attachPhotos(byVisit: Map<String, List<String>>) {
        for ((id, files) in byVisit) { val i = index(id); if (i >= 0) setVisit(i, visits[i].copy(photoFiles = visits[i].photoFiles + files.filter { it !in visits[i].photoFiles })) }
        save()
    }
    fun attachVideos(byVisit: Map<String, List<String>>) {
        for ((id, files) in byVisit) { val i = index(id); if (i >= 0) setVisit(i, visits[i].copy(videoFiles = visits[i].videoFiles + files.filter { it !in visits[i].videoFiles })) }
        save()
    }

    /** Photos and clips that were still coming in when the visit was logged. Undone since: the files go. */
    fun addLate(photos: List<String>, clips: List<String>, id: String, change: String?) {
        val i = index(id)
        if ((change != null && change in undone) || i < 0) { Photos.delete(photos); Links.videosDiscard(clips); return }
        val room = max(0, 10 - visits[i].photoFiles.size); val clipRoom = max(0, Videos.perVisit - visits[i].videoFiles.size)
        setVisit(i, visits[i].copy(photoFiles = visits[i].photoFiles + photos.take(room), videoFiles = visits[i].videoFiles + clips.take(clipRoom)))
        if (change != null && change == newestChange) {
            val had = lateFiles?.takeIf { it.first == change }?.third ?: emptySet()
            lateFiles = Triple(change, id, had + photos + clips)
        }
        Photos.delete(photos.drop(room)); Links.videosDiscard(clips.drop(clipRoom))
        save()
        scope.launch { Links.photoSyncRun(false) }
    }

    private fun listBody(id: String): ListDTO? {
        if (id == HIT_LIST_KEY) {
            return ListDTO(name = "Hit list", emoji = "📌", items = wantToGo.map { ListDTO.Item(it.id, PlaceDTO.of(it)) },
                baseVersion = hitVersion, checkVersion = if (hitVersion == null) null else true)
        }
        val l = lists.firstOrNull { it.id == id } ?: return null
        // Always with the version it started from. Not known: 0, which a list with collaborators turns away with the latest.
        return ListDTO(name = l.name, emoji = l.emoji, items = l.places.map { ListDTO.Item(it.id, PlaceDTO.of(it)) },
            baseVersion = if (l.serverId == null && l.version == null) null else (l.version ?: 0),
            // One only you edit is checked too: your other phone may have changed it.
            checkVersion = if (l.version == null || l.baseIDs == null) null else true)
    }

    /** The list a push or link names by its server id. */
    fun list(serverId: String): SpotList? = lists.firstOrNull { it.serverId == serverId }

    /** Both sides' changes since `base`: everything either added stays; what either took off stays off. Their order first. */
    fun merge(base: List<String>?, mine: List<Place>, theirs: List<Place>): List<Place> {
        val mineIDs = mine.map { it.id }.toSet()
        val baseIDs = base?.toSet() ?: mineIDs.intersect(theirs.map { it.id }.toSet())
        val takenOffByMe = baseIDs - mineIDs
        val out = theirs.filter { it.id !in takenOffByMe }.toMutableList()
        val have = out.map { it.id }.toHashSet()
        for (p in mine) if (p.id !in baseIDs && have.add(p.id)) out.add(p)
        return out
    }

    /** A 409: the list as it is now on the server, with this phone's changes laid over it. */
    private fun mergeConflict(id: String, latest: ListDTO.Out) {
        if (id == HIT_LIST_KEY) {
            val theirs = latest.items.map { it.place.place }; val ids = theirs.map { it.id }.toSet()
            val merged = merge(hitBase, wantToGo, theirs)
            // Newest first, as it's added to.
            val list = merged.filter { it.id !in ids } + merged.filter { it.id in ids }
            if (list.map { it.id } != wantToGo.map { it.id }) wantToGo = list
            hitVersion = latest.version; hitBase = theirs.map { it.id }
            save()
            return
        }
        val i = lists.indexOfFirst { it.id == id }; if (i < 0) return
        val merged = merge(lists[i].baseIDs, lists[i].places, latest.items.map { it.place.place })
        val was = lists[i].baseName
        if (was != null && was == lists[i].name) lists = lists.toMutableList().also { it[i] = it[i].copy(name = latest.name) }
        adoptServer(latest, id)
        val j = lists.indexOfFirst { it.id == id }
        if (j >= 0) lists = lists.toMutableList().also { it[j] = it[j].copy(places = merged) }
        save()
    }

    @Serializable private data class ConflictAnswer(val list: ListDTO.Out)

    /** One list up to the server, from the sync queue. A 409 is merged and sent once more; never written over. */
    private suspend fun sendList(id: String): Int {
        for (attempt in 0 until 2) {
            val body = listBody(id) ?: return 200   // gone since; nothing to send
            val editing = editorServerId(id)
            val path = editing?.let { "/lists/by-id/$it/items" } ?: "/lists/$id"
            val (status, data) = Api.sendReading("PUT", path, Api.body(body))
            if (status in 200..299) {
                runCatching { Api.json.decodeFromString<ListDTO.Out>(data) }.getOrNull()?.let { adoptServer(it, id) }
                return status
            }
            if (status == 409) {
                val c = runCatching { Api.json.decodeFromString<ConflictAnswer>(data) }.getOrNull()
                if (c != null) {
                    mergeConflict(id, c.list)
                    if (attempt == 0) continue
                    return 503
                }
            }
            // Taken off a list you were editing (or it was deleted): it goes from this phone too.
            if (editing != null && (status == 404 || status == 403)) { lists = lists.filter { it.id != id }; return 200 }
            return status
        }
        return 503
    }

    /** Owner only: who can edit the list with you (your friends). */
    suspend fun setEditors(id: String, ids: List<String>): Boolean {
        val i = lists.indexOfFirst { it.id == id }
        if (i < 0 || lists[i].isEditor) return false
        if (demo) {
            lists = lists.toMutableList().also { it[i] = it[i].copy(collaborators = friends.filter { f -> f.id in ids }, role = "owner") }
            return true
        }
        return saving(L("Couldn't update who edits it.")) { putOwnNow(id) { it.copy(collaboratorIds = ids) } }
    }

    /** Steps off a list someone else owns. It goes from this phone now and from the server when the queue sends it. */
    fun leaveList(l: SpotList) {
        if (!l.isEditor) return
        lists = lists.filter { it.id != l.id }
        enqueue(PendingOp.DeleteList(l.id))
    }

    /** Your own list, sent now (not queued) with one change to the body. A 409 is merged and sent once more. */
    private suspend fun putOwnNow(id: String, change: (ListDTO) -> ListDTO) {
        for (attempt in 0 until 2) {
            val body = change(listBody(id) ?: return)
            val (status, data) = Api.sendReading("PUT", "/lists/$id", Api.body(body))
            if (status in 200..299) {
                runCatching { Api.json.decodeFromString<ListDTO.Out>(data) }.getOrNull()?.let { adoptServer(it, id) }
                return
            }
            if (status == 409 && attempt == 0) {
                val c = runCatching { Api.json.decodeFromString<ConflictAnswer>(data) }.getOrNull()
                if (c != null) { mergeConflict(id, c.list); continue }
            }
            throw listError(status, data)
        }
    }

    /** Pull to refresh: push what's waiting, take the server's copy, and let photos follow on their own. */
    suspend fun refresh() = pullEverything(waitForPhotos = false)

    /** The server's copy of a visit, with what only this phone knows: who was tagged by id, and the split as you set it. */
    private fun fresh(o: VisitDTO.Out, l: Visit?, photos: List<String>): Visit {
        var v = o.visit(photos)
        if (l == null) return v
        v = v.copy(withIds = l.withIds, bill = l.bill, takenOff = l.takenOff, namesOff = l.namesOff, clearBill = l.clearBill,
            newBill = l.newBill, loggedAt = l.loggedAt ?: v.loggedAt)
        // A server that doesn't say: what you chose on this phone stands.
        if (o.justMe == null) v = v.copy(justMe = l.justMe)
        // Logged before the day went up with visits: this phone's day stands over one read from the instant.
        if (o.answers?.get(DAY_ANSWER) == null && l.day != null) v = v.pinned(l.day)
        return v
    }

    /** When the server's copy last came down. */
    private var pulledAt: Instant? = null
    private var pulling = false

    /** Back in Chili after a while: whatever your other phone saved meanwhile comes down before you change anything here. */
    suspend fun pullIfStale() {
        if (pulling) return
        val at = pulledAt
        if (at != null && Instant.now().epochSecond - at.epochSecond <= 30) return
        pullEverything(waitForPhotos = false)
    }

    /** Before anything is tidied without being asked: this phone has the server's copy (or nobody's signed in). */
    suspend fun caughtUp(): Boolean {
        repeat(60) {
            if (demo || Api.token == null || pulledAt != null) return true
            delay(1_000)
        }
        return false
    }

    @Serializable private data class VisitsAnswer(val visits: JsonElement? = null)
    @Serializable private data class ListsAnswer(val lists: JsonElement? = null)

    /** After sign-in and on launch: push local changes, then take the server's copy. */
    suspend fun pullEverything(waitForPhotos: Boolean = true) {
        if (demo || loadBlocked || Api.token == null) return
        pulling = true
        try {
            flush()
            val who = owner; val asked = changeMark
            val vr = Api.call<VisitsAnswer>("GET", "/visits")
            val lr = Api.call<ListsAnswer>("GET", "/lists")
            // Not there on an older server: this phone's order stands.
            val order = runCatching { Api.call<RankingsBody>("GET", "/rankings") }.getOrNull()
            if (owner != who) return   // signed out or switched account while this was loading
            // What's still on its way up, and what went up during the wait: kept as this phone has it.
            val waiting = pending.map { it.target }.toSet() + rejected + changed(asked)
            val serverVisits = lossyList<VisitDTO.Out>(vr.visits)
            val serverLists = lossyList<ListDTO.Out>(lr.lists)

            val photoIndex = byId(visits) { it.id }.mapValues { it.value.photoFiles }
            val localIndex = byId(visits) { it.id }
            val videoIndex = byId(visits) { it.id }.mapValues { it.value.videoFiles }
            Links.rememberServerIds(serverVisits.mapNotNull { o -> o.id?.let { o.clientKey to it } })
            val merged = mutableListOf<Visit>(); val have = HashSet<String>()
            for (o in serverVisits) if ("v:" + o.clientKey !in waiting && have.add(o.clientKey)) {
                merged.add(fresh(o, localIndex[o.clientKey], photoIndex[o.clientKey] ?: PhotoIndex.files(o.clientKey))
                    .copy(videoFiles = videoIndex[o.clientKey] ?: PhotoIndex.clips(o.clientKey)))
            }
            // Yours wins for anything still on its way up. A delete on its way up isn't here, so the old copy doesn't come back.
            for (v in visits) if ("v:" + v.id in waiting && have.add(v.id)) merged.add(v)
            visits = merged.sortedWith(Facts.newestFirst)
            // Worked out on the phone from the shared visit: again on the fresh copy, so totals don't step back and forth.
            for (o in OutingStore.byId.values) { nameGuests(o); takeShare(o, asked) }

            if ("l:$HIT_LIST_KEY" !in waiting) {
                serverLists.firstOrNull { it.clientKey == HIT_LIST_KEY && !it.isEditor }?.let { hit ->
                    wantToGo = hit.items.map { it.place.place }
                    hitVersion = hit.version; hitBase = hit.items.map { it.place.place.id }
                }
            }
            // A list with a change still on its way up stays as this phone has it, version and all.
            val local = lists.filter { "l:" + it.id in waiting }
            lists = serverLists.filter { !(it.clientKey == HIT_LIST_KEY && !it.isEditor) && "l:" + it.localID !in waiting }.map { it.spotList } + local
            pullFriends()
            if (owner != who) return
            if (order != null && PendingOp.PutRankings.target !in waiting) takeRankings(order.rankings ?: emptyMap())
            rebuildRankings()
            // The server has never had your order (or lost it): it gets this phone's.
            if (order != null && order.rankings == null && rankings.values.any { it.isNotEmpty() }) enqueue(PendingOp.PutRankings)
            save()
            pulledAt = Instant.now()
            if (waitForPhotos) Links.photoSyncRun(true) else scope.launch { Links.photoSyncRun(true) }
        } catch (_: Exception) {   // signed out on the server: already dealt with (Api.raw)
        } finally { pulling = false }
    }

    @Serializable private data class FriendsAnswer(val friends: List<Friend> = emptyList(), val incoming: List<Friend> = emptyList(), val outgoing: List<Friend>? = null)
    @Serializable private data class FeedAnswer(val items: JsonElement? = null)
    @Serializable private data class BlocksAnswer(val blocked: List<Friend> = emptyList())

    suspend fun pullFriends() {
        if (demo || Api.token == null) return
        val who = owner; val asked = changeMark
        val fr = runCatching { Api.call<FriendsAnswer>("GET", "/friends") }.getOrNull()
        val feed = runCatching { Api.call<FeedAnswer>("GET", "/feed") }.getOrNull()
        val br = runCatching { Api.call<BlocksAnswer>("GET", "/blocks") }.getOrNull()
        // Signed out or switched account while these were loading: they belong to someone else now.
        if (owner != who || Api.token == null) return
        friendsLoadFailed = fr == null
        if (fr != null && !friendsLoaded) friendsLoaded = true
        // Someone you've just blocked or removed stays gone, even if the server hasn't heard yet.
        val meanwhile = changed(asked).filter { it.startsWith("f:") }.map { it.drop(2) }.toSet()
        val gone = pending.mapNotNull { it.hidesFriend }.toSet() + (br?.blocked ?: blocked).map { it.id } +
            meanwhile.filter { id -> friends.none { it.id == id } }
        if (fr != null) {
            friends = fr.friends.filter { it.id !in gone }
            incoming = fr.incoming.filter { it.id !in gone }
            outgoing = (fr.outgoing ?: emptyList()).filter { it.id !in gone }
        }
        if (feed != null) {
            friendVisits = lossyList<FeedItem>(feed.items).filter { it.sealed != true }.map { it.friendVisit }.filter { it.friend.id !in gone }
            Links.feedArrived()
        }
        if (br != null) {
            val unblocking = pending.filterIsInstance<PendingOp.Unblock>().map { it.id }.toSet() + meanwhile.filter { id -> blocked.none { it.id == id } }
            val blocking = blocked.filter { f -> (PendingOp.Block(f.id) in pending || f.id in meanwhile) && br.blocked.none { it.id == f.id } }
            blocked = br.blocked.filter { it.id !in unblocking } + blocking
        }
        save()
        Links.followsLoadRequests()
    }

    /** The order from the server, from whichever phone you ranked on last. Spots only this phone has placed go on the end. */
    private fun takeRankings(theirs: Map<String, List<String>>) {
        val r = rankings.toMutableMap()
        for ((k, order) in theirs) {
            if (order.isEmpty()) continue
            val known = order.toSet()
            val next = order + (r[k] ?: emptyList()).filter { it !in known }
            if (r[k] != next) r[k] = next
        }
        if (r != rankings) rankings = r
    }

    /** An account from before the order was kept: ranks come back as numbers on each visit; turn them into an order. */
    private fun rebuildRankings() {
        val r = rankings.toMutableMap()
        for (e in Experience.entries) {
            if (!(r[e.raw]?.isEmpty() ?: true)) continue
            val ranked = visits.filter { it.place.experience == e && it.rank != null }.sortedBy { it.rank!! }
            val seen = HashSet<String>()
            r[e.raw] = ranked.map { it.place.id }.filter { seen.add(it) }
        }
        if (r != rankings) rankings = r
    }

    // MARK: Whose data this is

    /** On launch, for data saved before builds kept an owner: it belongs to whoever is signed in. */
    fun claim(id: String) {
        if (demo || owner != null) return
        owner = id
        unpark(id)   // Chili was closed in the middle of signing in: what was put aside still comes back
        save()
    }
    /** Before an account's data comes down. Spots you logged before signing in join the account. */
    fun adopt(id: String) {
        if (demo) return
        owner = id
        unpark(id)
        save()
    }

    /** Sign-out: forget this account's data on this phone (photos stay, in case you sign back in). */
    fun wipeLocal() {
        retryTask?.cancel(); retryTask = null
        // A save still being written belongs to the account going away: let it land, then remove the file.
        runCatching { writer.submit {}.get() }
        undoOffer = null; undoRevert = null; heldUndo = null; heldDeletes = emptySet()
        visits = emptyList(); wantToGo = emptyList(); lists = emptyList(); friends = emptyList(); incoming = emptyList()
        outgoing = emptyList(); friendVisits = emptyList(); blocked = emptyList()
        friendsLoaded = false; friendsLoadFailed = false
        bases.clear(); hitVersion = null; hitBase = null
        rankings = emptyMap(); pending = emptyList(); rejected = emptySet(); generation.clear(); failures.clear(); cityID = ""; owner = null
        prefs.edit().remove("home.lastName").apply()
        loadBlocked = false
        file.delete()
    }

    /** Something here isn't in the account yet, so nothing may say it's backed up. */
    val unsent: Boolean get() = pending.isNotEmpty() || rejected.isNotEmpty() || Links.photoSyncUnsent()

    /** Signing out with changes the server hasn't got yet: they're put aside for this account and come back next sign-in. */
    fun park(id: String) {
        if (demo || loadBlocked || (pending.isEmpty() && rejected.isEmpty())) return
        runCatching { write(parked(id), snapshot()) }
    }
    /** After deleting the account: nothing of it is kept. */
    fun discardParked(id: String) { parked(id).delete() }

    private fun unpark(id: String) {
        val f = parked(id)
        val s = runCatching { read(f.readText()) }.getOrNull() ?: return
        val targets = s.pending.map { it.target }.toSet() + s.rejected
        var vs = visits
        for (v in s.visits) if ("v:" + v.id in targets) {
            vs = vs.filter { it.id != v.id } + v
            s.bases[v.id]?.let { bases[v.id] = it }
        }
        visits = vs.sortedWith(Facts.newestFirst)
        if (PendingOp.PutRankings.target in targets) rankings = s.rankings
        if ("l:$HIT_LIST_KEY" in targets) { wantToGo = s.wantToGo + wantToGo.filter { it !in s.wantToGo }; hitVersion = s.hitVersion; hitBase = s.hitBase }
        for (l in s.lists) if ("l:" + l.id in targets) lists = lists.filter { it.id != l.id } + l
        for (b in s.blocked) if (PendingOp.Block(b.id) in s.pending && blocked.none { it.id == b.id }) blocked = blocked + b
        for (op in s.pending) if (pending.none { it.target == op.target }) {
            pending = pending + op
            generation[op.target] = (generation[op.target] ?: 0) + 1
        }
        for (t in s.rejected) if (pending.none { it.target == t }) rejected = rejected + t
        f.delete()
    }

    private fun parked(id: String): File {
        val safe = id.filter { it.isLetterOrDigit() }.take(64)
        return File(ChiliApp.instance.filesDir, "parked-$safe.json")
    }

    // MARK: Persistence (a JSON file in the app's private storage)

    /** Forgiving: a field this build can't read is left empty instead of losing the whole file. */
    private class Saved(
        val visits: List<Visit> = emptyList(), val wantToGo: List<Place> = emptyList(), val lists: List<SpotList> = emptyList(),
        val friends: List<Friend> = emptyList(), val incoming: List<Friend> = emptyList(), val friendVisits: List<FriendVisit> = emptyList(),
        val blocked: List<Friend> = emptyList(), val indexes: Map<String, CityIndex> = emptyMap(), val rankings: Map<String, List<String>> = emptyMap(),
        val pending: List<PendingOp> = emptyList(), val owner: String? = null, val rejected: List<String> = emptyList(),
        val bases: Map<String, Visit> = emptyMap(), val hitVersion: Long? = null, val hitBase: List<String>? = null,
    )

    private val file: File get() = File(ChiliApp.instance.filesDir, "store.json")
    private val writer = Executors.newSingleThreadExecutor()

    private fun read(text: String): Saved {
        val o = Api.json.parseToJsonElement(text) as JsonObject
        fun <T> one(name: String, s: kotlinx.serialization.KSerializer<T>): T? = o[name]?.let { runCatching { Api.json.decodeFromJsonElement(s, it) }.getOrNull() }
        return Saved(
            visits = lossyList(o["visits"], Visit.serializer()).map { it.settled() },
            wantToGo = lossyList(o["wantToGo"], Place.serializer()),
            lists = lossyList(o["lists"], SpotList.serializer()),
            friends = lossyList(o["friends"], Friend.serializer()),
            incoming = lossyList(o["incoming"], Friend.serializer()),
            friendVisits = lossyList(o["friendVisits"], FriendVisit.serializer()),
            blocked = lossyList(o["blocked"], Friend.serializer()),
            indexes = one("indexes", kotlinx.serialization.builtins.MapSerializer(kotlinx.serialization.builtins.serializer<String>(), CityIndex.serializer())) ?: emptyMap(),
            rankings = one("rankings", kotlinx.serialization.builtins.MapSerializer(kotlinx.serialization.builtins.serializer<String>(), kotlinx.serialization.builtins.ListSerializer(kotlinx.serialization.builtins.serializer<String>()))) ?: emptyMap(),
            pending = (one("pending", kotlinx.serialization.builtins.ListSerializer(kotlinx.serialization.builtins.serializer<String>())) ?: emptyList()).mapNotNull { PendingOp.read(it) },
            owner = one("owner", kotlinx.serialization.builtins.serializer<String>()),
            rejected = one("rejected", kotlinx.serialization.builtins.ListSerializer(kotlinx.serialization.builtins.serializer<String>())) ?: emptyList(),
            bases = one("bases", kotlinx.serialization.builtins.MapSerializer(kotlinx.serialization.builtins.serializer<String>(), Visit.serializer())) ?: emptyMap(),
            hitVersion = one("hitVersion", kotlinx.serialization.builtins.serializer<Long>()),
            hitBase = one("hitBase", kotlinx.serialization.builtins.ListSerializer(kotlinx.serialization.builtins.serializer<String>())),
        )
    }

    private fun encode(s: Saved): String {
        val j = Api.json
        return buildJsonObject {
            put("visits", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Visit.serializer()), s.visits))
            put("wantToGo", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Place.serializer()), s.wantToGo))
            put("lists", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(SpotList.serializer()), s.lists))
            put("friends", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Friend.serializer()), s.friends))
            put("incoming", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Friend.serializer()), s.incoming))
            put("friendVisits", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(FriendVisit.serializer()), s.friendVisits))
            put("blocked", j.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Friend.serializer()), s.blocked))
            put("indexes", j.encodeToJsonElement(s.indexes))
            put("rankings", j.encodeToJsonElement(s.rankings))
            put("pending", j.encodeToJsonElement(s.pending.map { it.saved }))
            s.owner?.let { put("owner", it) }
            if (s.rejected.isNotEmpty()) put("rejected", j.encodeToJsonElement(s.rejected))
            if (s.bases.isNotEmpty()) put("bases", j.encodeToJsonElement(kotlinx.serialization.builtins.MapSerializer(kotlinx.serialization.builtins.serializer<String>(), Visit.serializer()), s.bases))
            s.hitVersion?.let { put("hitVersion", it) }
            s.hitBase?.let { put("hitBase", j.encodeToJsonElement(it)) }
        }.toString()
    }

    private fun write(f: File, s: Saved) {
        val tmp = File(f.path + ".tmp")
        tmp.writeText(encode(s))
        if (!tmp.renameTo(f)) { f.delete(); tmp.renameTo(f) }
    }

    private fun load() {
        val f = file
        if (!f.exists()) return
        val text = runCatching { f.readText() }.getOrNull()
        if (text == null) { loadBlocked = true; return }
        val s = runCatching { read(text) }.getOrNull()
        if (s == null) {
            // Damaged beyond reading: keep a copy instead of quietly writing an empty store over it.
            runCatching { f.copyTo(File(f.parentFile, "store-damaged-${Instant.now().epochSecond}.json")) }
            return
        }
        visits = s.visits.sortedWith(Facts.newestFirst); wantToGo = s.wantToGo; lists = s.lists; friends = s.friends; incoming = s.incoming
        friendVisits = s.friendVisits; blocked = s.blocked; indexes = s.indexes; rankings = s.rankings; pending = s.pending
        owner = s.owner; bases.clear(); bases.putAll(s.bases); hitVersion = s.hitVersion; hitBase = s.hitBase
        // Anything the server refused last time is offered again: a newer build or server may take it now.
        for (t in s.rejected) if (pending.none { it.target == t }) {
            val id = t.drop(2)
            if (t.startsWith("v:") && visits.any { it.id == id }) pending = pending + PendingOp.PutVisit(id)
            else if (t.startsWith("l:") && (id == HIT_LIST_KEY || lists.any { it.id == id })) pending = pending + PendingOp.PutList(id)
        }
    }

    private fun snapshot() = Saved(visits, wantToGo, lists, friends, incoming, friendVisits, blocked, indexes, rankings, pending, owner,
        rejected.toList(), HashMap(bases), hitVersion, hitBase)

    private var saveScheduled = false
    /** Several changes in one go are written once, after this turn, off the main thread and in order. */
    fun save() {
        if (demo || loadBlocked || saveScheduled) return
        saveScheduled = true
        android.os.Handler(android.os.Looper.getMainLooper()).post {
            saveScheduled = false
            if (demo || loadBlocked) return@post
            val snap = snapshot(); val f = file
            writer.execute { runCatching { write(f, snap) } }
            PhotoIndex.save(visits)
        }
    }

    /** The app is going to the background: whatever is waiting is written first. */
    fun saveNow() {
        if (demo || loadBlocked) return
        val snap = snapshot(); val f = file
        runCatching { writer.submit { runCatching { write(f, snap) } }.get() }
        PhotoIndex.save(visits)
    }

    /** For demo mode only. */
    fun seedDemo(visits: List<Visit>, wants: List<Place>, lists: List<SpotList>, friends: List<Friend>, feed: List<FriendVisit>, indexes: Map<String, CityIndex>, homeCity: String) {
        this.visits = visits.sortedWith(Facts.newestFirst); wantToGo = wants; this.lists = lists
        this.friends = friends; friendVisits = feed; this.indexes = indexes
        if (cityID.isEmpty()) cityID = homeCity
    }

    data class Restored(val visits: Int, val lists: Int, val wants: Int)
    /** A backup coming back. Visits this phone hasn't got are added; lists merged by ID; everything queued and saved once. */
    fun restore(new: List<Visit>, wants: List<Place>, incomingLists: List<SpotList>, ranks: Map<String, List<String>>): Restored {
        val ops = mutableListOf<PendingOp>()
        val have = visits.map { it.id }.toSet()
        val seen = HashSet<String>()
        val freshOnes = new.filter { it.id !in have && seen.add(it.id) }
        if (freshOnes.isNotEmpty()) {
            visits = (visits + freshOnes).sortedWith(Facts.newestFirst)
            ops += freshOnes.map { PendingOp.PutVisit(it.id) }
        }
        val haveW = wantToGo.map { it.id }.toSet()
        val addW = wants.filter { it.id !in haveW && !visited(it) }
        if (addW.isNotEmpty()) { wantToGo = wantToGo + addW; ops.add(PendingOp.PutList(HIT_LIST_KEY)) }
        var newLists = 0
        // Someone else's list you edited isn't yours to bring back.
        for (l0 in incomingLists) {
            if (l0.id == HIT_LIST_KEY || (editorServerId(l0.id) != null && lists.none { it.id == l0.id })) continue
            val i = lists.indexOfFirst { it.id == l0.id }
            if (i >= 0) {
                val ids = lists[i].placeIDs.toSet()
                val more = l0.places.filter { it.id !in ids }
                if (more.isNotEmpty()) { lists = lists.toMutableList().also { it[i] = it[i].copy(places = it[i].places + more) }; ops.add(PendingOp.PutList(l0.id)) }
            } else {
                // Comes back as yours alone: the old public link and server id belonged to the list as it was.
                val l = l0.copy(serverId = null, shared = null, shareUrl = null, role = null, owner = null, collaborators = null, version = null, baseIDs = null, baseName = null)
                lists = lists + l; newLists += 1; ops.add(PendingOp.PutList(l.id))
            }
        }
        val before = rankings
        val r = rankings.toMutableMap()
        for ((k, order) in ranks) {
            val mine = r[k] ?: emptyList(); val known = mine.toSet()
            val more = order.filter { it !in known }
            if (more.isNotEmpty()) r[k] = mine + more
        }
        if (r != before) { rankings = r; ops.add(PendingOp.PutRankings) }
        val targets = ops.map { it.target }.toSet()
        pending = pending.filter { it.target !in targets } + ops
        for (t in targets) { rejected = rejected - t; generation[t] = (generation[t] ?: 0) + 1 }
        save()
        scope.launch { flush() }
        return Restored(freshOnes.size, newLists, addW.size)
    }

    /** A summary of everything you've logged, for "Export everything". */
    fun exportFile(): File? = runCatching {
        val f = File(ChiliApp.instance.cacheDir, "Chili export.json")
        val pretty = kotlinx.serialization.json.Json { prettyPrint = true; encodeDefaults = true; explicitNulls = false }
        f.writeText(pretty.encodeToString(JsonObject.serializer(), buildJsonObject {
            put("visits", pretty.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Visit.serializer()), visits))
            put("hitList", pretty.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(Place.serializer()), wantToGo))
            put("lists", pretty.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(SpotList.serializer()), lists))
        }))
        f
    }.getOrNull()

    @Suppress("unused") private suspend fun io(block: () -> Unit) = withContext(Dispatchers.IO) { block() }
}
