package com.adityavaidya.chili.core

import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/** {"switches": {"chats": true}} as names and answers. Null unless every one is true or false. */
internal fun switchesIn(e: JsonElement?): Map<String, Boolean>? {
    val all = (e as? JsonObject)?.get("switches") as? JsonObject ?: return null
    return all.mapValues { (_, v) -> (v as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull ?: return null }
}

/**
 * Features Chili's server can switch off without an app update (Switches.swift; server/src/lib/switches.ts). Asked as the app
 * opens and when it's come back to, signed in or not, at most every ten minutes. The last answer is kept for when there's no
 * signal. Until there has been one, and for a name the server doesn't give, each is as this version ships it.
 */
object Switches {
    private const val KEY = "switches"
    private const val EVERY = 10 * 60_000L
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var said by mutableStateOf(read(prefs.getString(KEY, null)))
    private var askedAt = 0L

    /** Asking Chili for a table, and the Book button's own page. Off: the plain list of ways to book. */
    val booking: Boolean get() = said["booking"] ?: true
    /** Off hides chats. On never opens them where they're closed (ChatCountry). */
    val chats: Boolean get() = said["chats"] ?: true
    /** Working out where old photos were taken. */
    val pastPlaces: Boolean get() = said["pastPlaces"] ?: true
    /** Making and changing a trip (TripMakeView). Trips already made stay, and so does the Trips tab. */
    val trips: Boolean get() = said["trips"] ?: true
    /** Pick for me: one place behind a door (SurpriseReveal). Find a spot and Pick with friends stay. */
    val pickForMe: Boolean get() = said["pickForMe"] ?: true

    /** Test builds: as if these had been switched off, "booking,chats". Kept nowhere. */
    fun test(off: String) { said = off.split(",").associateWith { false } }
    private fun read(kept: String?): Map<String, Boolean> = kept?.let { runCatching { switchesIn(Api.json.parseToJsonElement(it)) }.getOrNull() } ?: emptyMap()

    suspend fun ask() {
        val now = android.os.SystemClock.elapsedRealtime()
        if (AppConfig.demo || (askedAt != 0L && now - askedAt < EVERY)) return
        askedAt = now
        val answer = runCatching { Api.call<JsonElement>("GET", "/switches", timeoutSeconds = 8) }.getOrNull()
        val new = switchesIn(answer)
        // No signal, or an answer that makes no sense: the last one stands, and it's asked again the next time.
        if (new == null) { askedAt = 0L; return }
        val chatted = chats
        prefs.edit().putString(KEY, answer.toString()).apply()
        said = new
        if (chats != chatted) Chats.load(force = true)
    }

    /** At the root of the app: asks now, and each time Chili comes back to the front. */
    @Composable
    fun Watch() {
        val owner = LocalLifecycleOwner.current
        DisposableEffect(owner) {
            val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_START) Session.scope.launch { ask() } }
            owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
        }
    }
}
