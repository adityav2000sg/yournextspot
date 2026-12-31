package com.adityavaidya.chili.app.nudges

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.Constraints
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import java.util.concurrent.TimeUnit

/*
 * Notify.swift's FriendWatch: friends, checked in the background a few times a day. New friends, requests, a yes, a tag on a
 * friend's visit, friends rating your hit list: at most one note. Things already seen in the app never come back as a note.
 * The server can't reach Android phones yet, so everything a push would have said is said from here.
 */
object FriendWatch {
    private const val key = "friend-watch"
    private const val work = "chili-friends"

    /** Every three hours or so, when there's a connection. */
    fun schedule() {
        if (AppConfig.demo) return
        val req = PeriodicWorkRequestBuilder<FriendWorker>(3, TimeUnit.HOURS)
            .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build()).build()
        runCatching { WorkManager.getInstance(ChiliApp.instance).enqueueUniquePeriodicWork(work, ExistingPeriodicWorkPolicy.KEEP, req) }
    }
    fun cancel() { runCatching { WorkManager.getInstance(ChiliApp.instance).cancelUniqueWork(work) } }

    @Serializable
    private data class Seen(
        val friends: Set<String> = emptySet(), val incoming: Set<String> = emptySet(), val outgoing: Set<String> = emptySet(),
        val matches: Set<String> = emptySet(), val feed: Set<String> = emptySet(), val invites: Set<String> = emptySet(), val primed: Boolean = false,
    )
    private var seen: Seen
        get() = defaults.getString(key, null)?.let { runCatching { Api.json.decodeFromString<Seen>(it) }.getOrNull() } ?: Seen()
        set(v) { defaults.edit().putString(key, Api.json.encodeToString(v)).apply() }

    /** While the app is open, everything on screen counts as seen. */
    fun markSeen() {
        val s = seen
        seen = Seen(Store.friends.map { it.id }.toSet(), Store.incoming.map { it.id }.toSet(), Store.outgoing.map { it.id }.toSet(),
            Social.bothWant.map { it.id }.toSet(), Store.friendVisits.map { it.id }.toSet(), s.invites + OutingStore.invites.map { it.id }, true)
    }

    fun reset() { defaults.edit().remove(key).apply() }

    private fun first(name: String) = FirstName.of(name)
    private fun placeInfo(p: Place) = Api.json.encodeToString(Place.serializer(), p)

    suspend fun check() {
        if (AppConfig.demo || Api.token == null) return
        NudgeBook.settle()
        runCatching { Store.pullFriends() }
        runCatching { Social.refresh() }
        val s = seen
        try {
            if (!s.primed || !Notify.allowed) return
            // Tagged on a friend's visit in the last week: said here, like a request.
            runCatching { OutingStore.load() }
            val weekAgo = Instant.now().minusSeconds(7 * 86_400)
            OutingStore.invites.firstOrNull { it.id !in s.invites && !OutingInviteNudge.wasOpened(it.id) && !it.accepted && it.visitDate > weekAgo }?.let { o ->
                val at = if (Notify.quiet()) Notify.nextMorning() else null
                if (Notify.mayPost(NotifyKind.friends, at ?: System.currentTimeMillis(), request = true)) {
                    AlertLine.add(AlertNote("outing-${o.id}", L("%@ logged %@ with you", first(o.invitedBy?.name ?: ""), o.place.name),
                        L("Were you there? Say yes, then rate it if you like."), "outings", info = mapOf("kind" to "outing", "outingId" to o.id), at = at))
                    return
                }
            }
            // Someone's waiting on you, said yes to you, or added you through your invite link: these skip the one-a-day limit.
            val newRequest = Store.incoming.firstOrNull { it.id !in s.incoming }
            val saidYes = Store.friends.firstOrNull { it.id in s.outgoing }
            val addedYou = Store.friends.firstOrNull { it.id !in s.friends && it.id !in s.outgoing && it.id !in s.incoming }
            if ((newRequest != null || saidYes != null || addedYou != null) && FriendAlert.requests.on) {
                // Found at 2am: it's said at 8 instead of being lost.
                val at = if (Notify.quiet()) Notify.nextMorning() else null
                if (!Notify.mayPost(NotifyKind.friends, at ?: System.currentTimeMillis(), request = true)) return
                val (title, body, info) = when {
                    newRequest != null -> Triple(L("%@ wants to be friends on Chili", first(newRequest.name)), L("Say yes and you'll see each other's spots."), mapOf("kind" to "friends", "event" to "request"))
                    saidYes != null -> Triple(L("%@ said yes. See their spots.", first(saidYes.name)), L("You can see each other's spots now."), mapOf("kind" to "friends"))
                    else -> Triple(L("%@ added you on Chili", first(addedYou!!.name)), L("You're friends now. You can see where they've been."), mapOf("kind" to "friends"))
                }
                AlertLine.add(AlertNote("friends-" + UUID.randomUUID().toString().take(6), title, body, "friends", info = info, at = at))
                return
            }
            if (!Notify.mayPost(NotifyKind.friends)) return
            val hitList = Store.wantToGo.map { it.id }.toSet()
            val visits = Store.friendVisits
            val home = Social.home()
            val line: Say.Line; val info: Map<String, String>
            val went = visits.firstOrNull { it.id !in s.feed && it.sealed != true && it.place.id in hitList }
            val match = Social.bothWant.firstOrNull { it.id !in s.matches }
            val loved = visits.firstOrNull { v ->
                v.id !in s.feed && v.sealed != true && v.rating.raw >= Rating.GoBack.raw && Store.visits(v.place).isEmpty() &&
                    (home == null || metres(home.lat, home.lng, v.place.lat, v.place.lng) < 50_000)
            }
            when {
                went != null -> {
                    val yesterday = went.visitDate.atZone(ZoneId.systemDefault()).toLocalDate() == LocalDate.now().minusDays(1)
                    line = Say.friendWent(first(went.friend.name), went.place.name, yesterday, went.rating.word, Said.note(went))
                    info = mapOf("kind" to "walk", "place" to placeInfo(went.place))
                }
                match != null -> {
                    val p = match.place.place
                    line = Say.bothWant(match.friends.firstOrNull()?.first, p.name, Said.kind(p.experience), p.area)
                    info = mapOf("kind" to "walk", "place" to placeInfo(p))
                }
                loved != null -> {
                    // A friend loved somewhere near you that you haven't been to.
                    line = Say.friendLoved(first(loved.friend.name), loved.place.name, loved.rating == Rating.Obsessed, Said.kind(loved.place.experience), loved.place.area, Said.note(loved))
                    info = mapOf("kind" to "walk", "place" to placeInfo(loved.place))
                }
                else -> return
            }
            val id = "friends-" + UUID.randomUUID().toString().take(6)
            AlertLine.add(AlertNote(id, line.title, line.body, "friends", info = info))
            NudgeBook.add(id, NotifyKind.friends)
            Notify.didPost(NotifyKind.friends)
        } finally { markSeen() }
    }

    private fun metres(a: Double, b: Double, c: Double, d: Double): Double {
        val r = FloatArray(1); android.location.Location.distanceBetween(a, b, c, d, r); return r[0].toDouble()
    }
}

class FriendWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result { runCatching { FriendWatch.check() }; return Result.success() }
}
