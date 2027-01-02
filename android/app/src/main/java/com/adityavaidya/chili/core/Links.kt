package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import java.io.File

/*
 * Where the store, the session and the server client reach the parts of the app that come later. On the iPhone these
 * are calls straight into other singletons (Trips.shared.logged, PhotoSync.shared.run, Chats.shared.drop...). Here each
 * is a slot that does nothing until its part of the app is built, and then that part fills it in when Chili starts
 * (ChiliApp.onCreate). The store's rules stay exactly as on the iPhone; only who answers changes.
 *
 * Every slot names the Swift it stands for, so the thread that ports that file knows what to plug in.
 */
object Links {
    // Api
    /** ChatCountry.known / clock: X-Store-Country and X-Time-Zone on /chats and /crew calls. */
    var chatHeaders: () -> Map<String, String> = { mapOf("X-Time-Zone" to java.util.TimeZone.getDefault().id) }
    /** PlaceInfoStore.shared.cached(p)?.cuisineName (Facts.cuisines). */
    var cachedCuisine: (Place) -> String? = { null }

    // Store
    /** Sample.load(into:): demo mode's visits, lists and friends (Store.seedDemo). */
    var seedDemo: () -> Unit = {}

    // Store.log
    /** Trips.shared.logged(place). */
    var tripLogged: (Place) -> Unit = {}
    /** NudgeBook.logged(place). */
    var nudgeLogged: (Place) -> Unit = {}
    /** OutNow.saved(visit): a new visit, not an edit. */
    var outNowSaved: (Visit) -> Unit = {}
    /** CalendarWatch.shared.sweep(store:). */
    var calendarSweep: () -> Unit = {}

    // Photos (PhotoSync.swift, Videos.swift)
    /** PhotoSync.shared.run(download:). */
    var photoSyncRun: suspend (download: Boolean) -> Unit = {}
    /** PhotoSync.shared.leave(files): what an undone change added goes, on the phone and in the account. */
    var photoSyncLeave: (List<String>) -> Unit = {}
    /** PhotoSync.shared.unsent. */
    var photoSyncUnsent: () -> Boolean = { false }
    /** Videos.discard(clips): clips that never made it onto a visit. */
    var videosDiscard: (List<String>) -> Unit = { Videos.delete(it) }

    // Friends (Follows, Leaderboards, Chats, Social, FriendProfiles, ActivityStore, Reactions, Push)
    var followsDrop: (String) -> Unit = {}
    var followsLoadRequests: suspend () -> Unit = {}
    /** Leaderboards, Chats and Social forgetting someone who isn't a friend any more. */
    var friendGone: (String) -> Unit = {}
    /** FriendProfiles.shared.reset() and Social.shared.refresh() after a block. */
    var afterBlock: suspend () -> Unit = {}
    /** ActivityStore.shared.load(), when Friends comes on screen. */
    var activityLoad: suspend () -> Unit = {}
    /** AppIconBadge.seen / update: requests waiting, on the launcher icon. */
    var requestsBadge: (List<Friend>, seen: Boolean) -> Unit = { _, _ -> }
    /** Reactions.shared.rememberServerIds(...). */
    var rememberServerIds: (List<Pair<String, String>>) -> Unit = {}
    /** Reactions.shared.feedArrived(). */
    var feedArrived: () -> Unit = {}
    /** Push.askForFriends(): asks for alerts once there's a friend request to hear about. */
    var askForPush: () -> Unit = {}
    /** InviteWaiting.clear(code:). */
    var inviteWaitingClear: (String) -> Unit = {}

    // Lists
    /** HitSince.set(ids, on:): when each spot went on the Hit list. */
    var hitSince: (List<String>, Boolean) -> Unit = { _, _ -> }
    /** WantReasons.shared.set(id, friend: nil). */
    var wantReasonClear: (String) -> Unit = {}
    /** WantReasons.shared.set(id, friend:): whose visit a Hit list spot came from. */
    var wantReason: (id: String, friend: String) -> Unit = { _, _ -> }
    /** SavedLists.add(id): a list saved from someone else's. */
    var savedListAdded: (String) -> Unit = {}

    // Session
    /** Pro.shared.accountSaid(user). */
    var proAccountSaid: (MeUser?) -> Unit = {}
    /** Dietary.shared.adopt(user) / forget(). */
    var dietaryAdopt: (MeUser) -> Unit = {}
    var dietaryForget: () -> Unit = {}
    /** Push.stopped() on sign-out, and Push.upload() after signing out everywhere else. */
    var pushStopped: () -> Unit = {}
    var pushUpload: suspend () -> Unit = {}
    /** Push.address: this phone's alert address, sent with a sign-out so alerts stop. */
    var pushAddress: () -> String? = { null }
    /** The age question's answer for a new account (AgeSaid.now). */
    var ageSaid: () -> AgeSaid = { AgeSaid(over16 = true, how = "said") }
}

/** What happens to everything this phone keeps for one person, when they sign out or another signs in (LocalData, Session.save). */
object Account {
    private val wipes = mutableListOf<(String?) -> Unit>()
    private val backs = mutableListOf<(String) -> Unit>()
    /** Sign-out or a new account: `parkFor` is whose things to put aside, or null to drop them. */
    fun onWipe(f: (parkFor: String?) -> Unit) { wipes.add(f) }
    /** Signed in as `id`: whatever was put aside for them comes back. */
    fun onBack(f: (id: String) -> Unit) { backs.add(f) }
    internal fun wipe(parkFor: String?) { wipes.forEach { runCatching { it(parkFor) } } }
    internal fun back(id: String) { backs.forEach { runCatching { it(id) } } }
}

/** Why a report was sent, said back as thanks (ReportReason in ChatView.swift). */
object ReportReason {
    const val showsMe = "shows-me"
    /** A person, or something they posted: what it says, and the word the server knows it by. */
    val all: List<Pair<String, String>> get() = listOf(
        L("Inappropriate") to "inappropriate", L("Spam") to "spam", L("Harassment") to "harassment", L("Misleading") to "misleading",
        L("Shows me without my permission") to showsMe, L("They're under 16") to "under16", L("This is illegal") to "illegal",
        L("A child is being harmed") to "child", L("Something else") to "other")
    /** A comment or a message. */
    val forWords get() = all.filter { it.second != "misleading" && it.second != showsMe }
    /** Said once it's sent. */
    fun thanks(reason: String): String =
        if (reason == "child") L("Thank you. We look at these first. If a child is in danger now, call the police.")
        else L("Thanks. We'll look at it within 24 to 48 hours.")
}

/** Your own photos, kept on this phone (Photos in API.swift). */
object Photos {
    val root: File get() = File(ChiliApp.instance.filesDir, "photos").apply { mkdirs() }
    fun file(name: String) = File(root, name)
    fun has(name: String) = file(name).exists()
    /** Removes the files here and from the account backup. */
    fun delete(names: List<String>) { names.forEach { file(it).delete() }; PhotoSync.forget(names) }
    fun deleteAll() { root.deleteRecursively() }
}

/** Your own short clips (Videos.swift). */
object Videos {
    const val perVisit = 3
    val root: File get() = File(ChiliApp.instance.filesDir, "videos").apply { mkdirs() }
    fun delete(names: List<String>) { names.forEach { File(root, it).delete() } }
    fun deleteAll() { root.deleteRecursively() }
}

/** Which photo and video files belong to which visit. Kept apart from the synced data so sign-out doesn't orphan them. */
object PhotoIndex {
    private class Index(val name: String) {
        private var cache: Map<String, List<String>>? = null
        private val file get() = File(ChiliApp.instance.filesDir, name)
        fun all(): Map<String, List<String>> {
            cache?.let { return it }
            val read = runCatching { Api.json.decodeFromString<Map<String, List<String>>>(file.readText()) }.getOrNull() ?: emptyMap()
            cache = read
            return read
        }
        fun save(visits: List<Visit>, files: (Visit) -> List<String>) {
            val before = all()
            val now = before.toMutableMap()
            for (v in visits) { val f = files(v); if (f.isEmpty()) now.remove(v.id) else now[v.id] = f }
            // Nothing new: no write (this runs after every change to the store).
            if (now == before) return
            cache = now
            runCatching {
                val tmp = File(file.path + ".tmp")
                tmp.writeText(Api.json.encodeToString(now))
                tmp.renameTo(file)
            }
        }
        fun wipe() { cache = emptyMap(); file.delete() }
    }
    private val photos = Index("photo-index.json")
    private val videos = Index("video-index.json")
    fun files(visitID: String): List<String> = photos.all()[visitID] ?: emptyList()
    fun clips(visitID: String): List<String> = videos.all()[visitID] ?: emptyList()
    fun save(visits: List<Visit>) { photos.save(visits) { it.photoFiles }; videos.save(visits) { it.videoFiles } }
    fun wipe() { photos.wipe(); videos.wipe() }
}
