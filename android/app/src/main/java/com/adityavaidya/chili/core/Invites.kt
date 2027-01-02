package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

// Invites waiting for after setup (CrewLinks.swift InviteWaiting, ByLink, CrewLinkInfo; Growth.swift InviteAsk). The
// friends thread builds the screens on these; setup only needs to know who sent you.

data class InviteAsk(val code: String, val key: String? = null, val crew: String? = null) {
    val id: String get() = code + (crew ?: "")
}

object InviteWaiting {
    private const val KEY = "invite.waiting"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val flow = MutableStateFlow(read())
    /** Changes when a link lands after the first screen is already up. */
    val changes: StateFlow<InviteAsk?> get() = flow

    private fun read(): InviteAsk? {
        val s = ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getString(KEY, null)?.split("\u001F") ?: return null
        val code = s.firstOrNull()?.takeIf { it.isNotEmpty() } ?: return null
        return InviteAsk(code, s.getOrNull(1)?.ifEmpty { null }, s.getOrNull(2)?.ifEmpty { null })
    }
    val ask: InviteAsk? get() = read()
    fun save(a: InviteAsk) {
        prefs.edit().putString(KEY, listOf(a.code, a.key ?: "", a.crew ?: "").joinToString("\u001F")).apply()
        flow.value = a
    }
    fun clear() { prefs.edit().remove(KEY).apply(); flow.value = null }
    /** Clears it once that code has been dealt with; someone else's waiting invite stays. */
    fun clear(code: String) { if (ask?.code.equals(code, ignoreCase = true)) clear() }
}

/** Came in on somebody's link before setup was done: no offer at the end of it. */
object ByLink {
    private const val KEY = "setup.byLink"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    fun note() { if (!prefs.getBoolean("onboarded", false)) prefs.edit().putBoolean(KEY, true).apply() }
    val came: Boolean get() = prefs.getBoolean(KEY, false)
}

/** What a crew link leads to, before you say yes. No sign-in needed. */
@Serializable
data class CrewLinkInfo(val crew: Crew, val inviter: String? = null) {
    @Serializable data class Crew(val name: String, val count: Int = 0)
    val first: String? get() = inviter?.split(" ")?.firstOrNull()

    companion object {
        /** Null when the link has run out or been turned off, or there's no connection. */
        suspend fun load(token: String): CrewLinkInfo? {
            if (AppConfig.demo) return CrewLinkInfo(Crew("Thursday dinner lot", 6), "Aditya")
            return runCatching { Api.call<CrewLinkInfo>("GET", "/crew-links/$token") }.getOrNull()
        }
    }
}

/** The first name behind an invite code, or null (offline, or the server doesn't say yet). Asked again on a slow line. */
suspend fun inviterName(code: String): String? {
    for (wait in listOf(1000L, 2000L, 4000L, 0L)) {
        val r = runCatching { Api.call<InviterAnswer>("GET", "/invite/" + java.net.URLEncoder.encode(code, "UTF-8")) }.getOrNull()
        if (r != null) return r.name?.split(" ")?.firstOrNull()
        if (wait > 0) kotlinx.coroutines.delay(wait)
    }
    return null
}
@Serializable data class InviterAnswer(val name: String? = null)

/**
 * A private count of how far first opens get (SetupSteps.swift): one more phone reached this screen. No account, no
 * device id; each screen is sent once per install and never waits, retries or shows an error.
 */
object SetupSteps {
    enum class Step(val raw: String) { Opening("opening"), Places("places"), Verdicts("verdicts"), Reveal("reveal"), Keep("keep"), Username("username"), Share("share"), Shared("shared"), Done("done") }
    private const val KEY = "firstOpen.counted"
    @Serializable private data class Body(val flow: String, val step: String)

    fun reached(step: Step) {
        if (AppConfig.demo || com.adityavaidya.chili.BuildConfig.DEBUG) return
        val prefs = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        val sent = prefs.getStringSet(KEY, emptySet())!!.toMutableSet()
        if (!sent.add(step.raw)) return
        prefs.edit().putStringSet(KEY, sent).apply()
        Session.scope.launch(Dispatchers.IO) {
            // Not with the sign-in: nothing about who.
            val body = Api.json.encodeToString(Body.serializer(), Body("first-open", step.raw)).toRequestBody("application/json".toMediaTypeOrNull())
            runCatching { OkHttpClient().newCall(Request.Builder().url(AppConfig.apiBase + "/api/native/setup-step").post(body).build()).execute().close() }
        }
    }
}
