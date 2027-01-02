package com.adityavaidya.chili.app.nudges

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.os.Build
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.log.Headed
import com.adityavaidya.chili.app.log.LogDoors
import com.adityavaidya.chili.app.log.QuickLogStart
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.launch
import java.time.Instant
import java.util.UUID

/*
 * Trips.swift: after Directions, Chili asks how it was; and what a tapped or answered note opens.
 */
object Trips {
    /** Android 13 and later ask before the first note. Filled by MainActivity, which can put the question up. */
    var askPermission: suspend () -> Boolean = { false }

    suspend fun ask() {
        if (Build.VERSION.SDK_INT >= 33 && !AlertLine.allowed && !defaults.getBoolean("alerts.asked", false)) {
            defaults.edit().putBoolean("alerts.asked", true).apply()
            askPermission()
        }
    }

    /** Called when you tap Directions: "How was it?" a couple of hours later, unless you log it first. */
    fun start(place: Place) {
        if (AppConfig.demo) return
        // Looking up somewhere in another city or country isn't a trip there. Within 50 km counts; if we don't know where you are, we don't guess.
        val here = Here.last ?: return
        if (metres(here.first, here.second, place.lat, place.lng) >= 50_000) return
        // One of the answers to "Where were you?" later on.
        Headed.note(place)
        Store.scope.launch {
            ask()
            if (!NudgeBook.may(NotifyKind.howWasIt)) return@launch
            val after = (2.5 * 3_600_000).toLong()
            NudgeBook.add("nudge-" + place.id, NotifyKind.howWasIt, place.id, System.currentTimeMillis() + after)
            val line = Say.howWas(place.name, friends = Said.names(place))
            TripNudge.schedule(line.title, line.body, place, after)
        }
    }

    /** Logged it: no need to ask, and the trip is over. */
    fun logged(place: Place) {
        TripNudge.cancel(place.id); NudgeBook.remove("nudge-" + place.id)
        NudgeNotes.cancelDwell(place.id)
        MorningAfter.cancel(place.id)
    }

    private fun place(info: Map<String, String>): Place? = info["place"]?.let { runCatching { Api.json.decodeFromString<Place>(it) }.getOrNull() }
    private fun date(info: Map<String, String>): Instant? = info["date"]?.toDoubleOrNull()?.let { Instant.ofEpochSecond(it.toLong()) }

    /** Answered on the note itself (a verdict, Not today): nothing opens. */
    fun answered(id: String, action: String, info: Map<String, String>) {
        NudgeBook.opened(id)
        val p = place(info) ?: return
        when {
            action.startsWith("rate-") -> {
                val r = action.removePrefix("rate-").toIntOrNull()?.let { n -> Rating.entries.firstOrNull { it.raw == n } } ?: return
                quickRate(p, r, if (info["kind"] == "calendar") date(info) ?: Instant.now() else Instant.now())
            }
            action == "snooze" -> WalkPast.snooze(p.id)
        }
    }

    /** A note was tapped: each kind opens its own page. */
    fun opened(id: String, action: String, info: Map<String, String>) {
        NudgeBook.opened(id)
        val kind = info["kind"]
        when (kind) {
            "trip", "arrival" -> { AppRouter.openSearch = true; return }
            "recap" -> { AppRouter.tab = "passport"; AppRouter.openRecap = true; return }
            "friends" -> { AppRouter.tab = "friends"; if (info["event"] == "request") AppRouter.openRequests = true; return }
            "outing" -> { info["outingId"]?.takeIf { it.isNotEmpty() }?.let { AppRouter.openOuting = it }; return }
        }
        val p = place(info)
        if (p == null) { if (kind == "calendar") AppRouter.openCalendar = true; return }
        when {
            kind == "place" || kind == "logged" -> AppRouter.open(Route.Place(p))
            kind == "walk" -> if (action == "go") walk(p) else AppRouter.open(Route.Place(p))
            else -> {
                // A calendar booking logs on the booking's date, so it clears from "From your calendar".
                val d = if (kind == "calendar") date(info) else null
                // Planned in a chat: the question is there, with who went already on it.
                val chat = info["chat"] ?: d?.let { com.adityavaidya.chili.core.ChatPlans.chat(p, it) }
                if (chat != null) {
                    Store.friends.firstOrNull { it.id == chat }?.let { AppRouter.tab = "friends"; AppRouter.openChat = it; return }
                }
                LogDoors.open(QuickLogStart(p, d))
            }
        }
    }

    /** Logs a visit with only its verdict, then says so with a way back in to add photos and dishes. */
    fun quickRate(place: Place, r: Rating, on: Instant, notify: Boolean = true): Visit {
        val v = Visit(id = UUID.randomUUID().toString().lowercase(), place = place, visitDate = on,
            moment = CalendarWatch.moment(place, on) ?: place.experience.moment(on), rating = r)
        Store.log(v, null)
        if (notify) AlertLine.add(AlertNote("logged-${v.id}", "${place.name}: ${r.word}", L("It's on your map. Tap to add photos, dishes and who came."), "nudges",
            info = mapOf("kind" to "logged", "place" to Api.json.encodeToString(Place.serializer(), place))))
        return v
    }

    /** "Take me there" from a walk-past note: walking directions, and "How was it?" after. */
    fun walk(place: Place) {
        val c = ChiliApp.instance
        runCatching { c.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("google.navigation:q=${place.lat},${place.lng}&mode=w")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            .onFailure { runCatching { c.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/dir/?api=1&destination=${place.lat},${place.lng}&travelmode=walking")).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
        start(place)
    }

    private fun metres(a: Double, b: Double, c: Double, d: Double): Double {
        val r = FloatArray(1); android.location.Location.distanceBetween(a, b, c, d, r); return r[0].toDouble()
    }
}
