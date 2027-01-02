package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonObject
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.util.concurrent.TimeUnit

/*
 * Who is signed in (Session in API.swift): the account as the server last described it, signing in and out, and what
 * happens to this phone's data when the person changes. Sign-in itself (email code, Google, Apple) is its own screen;
 * whatever way it goes, the answer ends in `adopt`.
 */

@Serializable
data class MeUser(
    val id: String,
    val email: String? = null,
    val displayName: String? = null,
    val inviteCode: String? = null,
    val inviteUrl: String? = null,
    val shareVisits: Boolean = true,
    /** Friends can find you by your (text-checked) phone number. */
    val phoneVerified: Boolean? = null,
    val homeCity: String? = null,
    val avatarVersion: Long? = null,
    /** Editors can hand-pick venue cover photos for everyone. */
    val admin: Boolean? = null,
    /** Your top ten spots on a public web page, names and areas only. Off unless you turn it on. */
    val publicList: Boolean? = null,
    val publicListUrl: String? = null,
    /** What friends see of a visit beyond the verdict and note. All off unless you turn them on. */
    val sharePhotos: Boolean? = null,
    /** Public: friends see your visit photos and can open your friends list. Null from an older server. */
    val publicProfile: Boolean? = null,
    /** "public" or "private", the way Instagram's are. Null: not chosen yet, so only friends see anything. */
    val account: String? = null,
    /** Following is on. Null or false: friends only, as before. */
    val follows: Boolean? = null,
    /** Setup ends by sharing the places you named (ShareThree). The server switches it off by itself. */
    val shareThree: Boolean? = null,
    val followerCount: Int? = null,
    val followingCount: Int? = null,
    val shareCompany: Boolean? = null,
    val shareSpend: Boolean? = null,
    /** "Tell friends when you both want to try a place?" Null: not asked yet, so lists stay private. */
    val tellMatches: Boolean? = null,
    /** The server has that setting. Null from an older one: then nobody is asked. */
    val asksMatches: Boolean? = null,
    /** On friends' leaderboards (counts only). Null: treated as on. */
    val leaderboards: Boolean? = null,
    /** The server's AI extras are on. Off unless it says so. */
    val ai: Boolean? = null,
    /** Set by the server when versions older than this must update to keep working. */
    val minVersion: String? = null,
    /** The Pro card on Home: off, or in other words. Null: on, in its own. Read by the Pro screens. */
    val proBanner: JsonObject? = null,
    /** The account was made before free had limits (FreeRules). */
    val early: Boolean? = null,
    /** The country their free trip went to. */
    val tripCountry: String? = null,
    /** Changes made to the free trip. */
    val tripChanges: Int? = null,
    /** The ways in to this account: apple, google, email. */
    val signIns: List<String>? = null,
    /** What Chili has to tell you: something of yours was taken down, or your account can't share. Only GET /me says. */
    val notices: List<Notice>? = null,
    /** The order you joined in. Kept, not shown. */
    val memberNo: Int? = null,
    /** What people can find you by, when you've picked one. */
    val username: String? = null,
    /** Confirmed on "yours for good". */
    val usernameLocked: Boolean? = null,
    /** Chili's founder: every invite perk is theirs. */
    val founder: Boolean? = null,
    /** Set for the people with First Edition, else null. It has no number and no limit. */
    val edition: String? = null,
    /** First Edition and the free Pro with it are still to be opened: once per person, on any phone. */
    val gift: Boolean? = null,
    /** How often Chili may bring up Pro when it opens: 1 every time, 5 every fifth, 0 never. Null: every time. */
    val proAskEvery: Int? = null,
    /** Photos from places' own websites may be shown. Only true turns them on. */
    val sitePhotos: Boolean? = null,
    val sitePhotosNotIn: List<String>? = null,
    /** People who joined Chili through you. */
    val invitedCount: Int? = null,
    /** How many times a friend has loved a spot they first saw on yours. */
    val ledCount: Int? = null,
    /** What you don't eat or drink. */
    val dietary: List<String>? = null,
    /** Chili Pro on this account, from any phone. */
    val pro: Boolean? = null,
    /** The finish on the Wallet card: another type's key, or null for your type's own. */
    val cardFinish: String? = null,
) {
    @Serializable data class Notice(val id: String, val title: String, val text: String)
    val isPublic: Boolean get() = publicProfile ?: sharePhotos ?: false
    val photosShown: Boolean get() = sharePhotos ?: false
    val hasFinalUsername: Boolean get() = username != null && usernameLocked == true
}

/** What goes with a sign-in: whether they're 16 or over, and how we know. Never an age. */
@Serializable
data class AgeSaid(val over16: Boolean, val how: String)

@Serializable
data class AuthResponse(val token: String, val user: MeUser)

@Serializable private data class MeAnswer(val user: MeUser, val token: String? = null)
@Serializable private data class UserAnswer(val user: MeUser)
@Serializable private data class SignInsAnswer(val signIns: List<String>)
@Serializable private data class TokenAnswer(val token: String)

object Session {
    internal val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    var user by mutableStateOf<MeUser?>(null)
        private set
    var busy by mutableStateOf(false)
    var error by mutableStateOf<String?>(null)
    /** They said they had an account, there was none, and they're under 16: the server made no new one. */
    var tooYoung by mutableStateOf(false)

    val signedIn: Boolean get() = user != null || AppConfig.demo

    /** "No. 0001", for share cards: only Chili's founder has a number that shows. */
    val memberNumberText: String? get() {
        val u = user ?: return null
        return if (u.founder == true && u.memberNo == 1) memberNumber(1) else null
    }
    fun memberNumber(n: Int): String = "No. " + String.format(java.util.Locale.ROOT, "%04d", n)

    /** On launch: whoever was signed in, as this phone last heard. A reinstall asks the server (refresh). */
    fun start() {
        val saved = prefs.getString("me", null)
        if (saved != null && Api.token != null) {
            runCatching { Api.json.decodeFromString<MeUser>(saved) }.getOrNull()?.let { u ->
                takeUser(u)
                Store.claim(u.id)
            }
        }
    }

    private fun takeUser(u: MeUser?) {
        user = u
        PersonColour.me = u?.id
        if (u != null) prefs.edit().putBoolean("age.hadAccount", true).apply()
        prefs.edit().putBoolean("place.sitePhotos", u?.sitePhotos == true)
            .putStringSet("place.sitePhotosNotIn", (u?.sitePhotosNotIn ?: emptyList()).toSet()).apply()
    }

    /** Signed in: whatever way it went, the answer comes here. */
    suspend fun adopt(r: AuthResponse) {
        // Someone else's data on this phone? Put their unsynced changes aside for them and start this account clean.
        Store.owner?.let { previous -> if (previous != r.user.id) LocalData.wipeAccount(parkFor = previous) }
        Keychain.set(r.token, "token")
        Store.adopt(r.user.id)
        save(r.user)
        // What you said in onboarding goes up now; otherwise your account's copy comes down.
        Links.dietaryAdopt(r.user)
        Store.pullEverything()
        // A sign-in's answer leaves out who joined through you (your perks), so the whole profile is asked for too.
        scope.launch { refresh() }
    }

    /** Runs a sign-in call and adopts its answer, with the busy state and the error said where the buttons are. */
    suspend fun run(call: suspend () -> AuthResponse) {
        busy = true; error = null; tooYoung = false
        try { adopt(call()) } catch (e: ApiError) {
            if (!Links.ageSaid().over16 && e is ApiError.Server && e.said.startsWith("Accounts are for people aged 16")) tooYoung = true
            else error = e.text
        } catch (e: Exception) {
            error = ApiError.Decoding.text
        } finally { busy = false }
    }

    @Serializable private data class EmailStart(val email: String)
    @Serializable private data class EmailVerify(val email: String, val code: String, val age: AgeSaid)
    @Serializable private data class GoogleBody(val idToken: String, val age: AgeSaid)

    /**
     * Android's way in where the iPhone has Sign in with Apple: a six-digit code by email (server: /auth/email/start and
     * /verify). True when the code went out; otherwise [error] says why.
     */
    suspend fun startEmail(email: String): Boolean {
        busy = true; error = null
        return try { Api.empty("POST", "/auth/email/start", Api.body(EmailStart(email.trim()))); true }
        catch (e: ApiError) { error = e.text; false }
        catch (e: Exception) { error = ApiError.Decoding.text; false }
        finally { busy = false }
    }
    suspend fun verifyEmail(email: String, code: String) =
        run { Api.call<AuthResponse>("POST", "/auth/email/verify", Api.body(EmailVerify(email.trim(), code.trim(), Links.ageSaid()))) }
    suspend fun signInWithGoogle(idToken: String) =
        run { Api.call<AuthResponse>("POST", "/auth/google", Api.body(GoogleBody(idToken, Links.ageSaid()))) }

    fun save(new: MeUser?) {
        var u = new
        // Only GET /me counts these. The answer to a changed setting leaves them out: the ones we have stay.
        val was = user
        if (was != null && u != null && was.id == u.id) {
            u = u.copy(
                invitedCount = u.invitedCount ?: was.invitedCount, ledCount = u.ledCount ?: was.ledCount,
                signIns = u.signIns ?: was.signIns, notices = u.notices ?: was.notices,
                followerCount = u.followerCount ?: was.followerCount, followingCount = u.followingCount ?: was.followingCount,
            )
        }
        takeUser(u)
        // The founder's card starts in the Scoville finish. Another can be picked under Card finish.
        if (u?.founder == true && u.edition == null && !prefs.contains("card.finish")) prefs.edit().putString("card.finish", "scoville").apply()
        // First Edition people start in First Edition: an earlier Scoville default is cleared, once.
        if (u?.edition != null && !prefs.getBoolean("card.firstStart", false)) {
            prefs.edit().putBoolean("card.firstStart", true).apply()
            if (prefs.getString("card.finish", null) == "scoville") prefs.edit().putString("card.finish", "").apply()
        }
        prefs.edit().apply { if (u == null) remove("me") else putString("me", Api.json.encodeToString(MeUser.serializer(), u)) }.apply()
        Links.proAccountSaid(u)
        if (u != null) { Parked.tasteBack(u.id); Account.back(u.id) }
    }

    /** Signed in, and the connection went before the whole profile came: asked for again. */
    suspend fun refreshIfHalf() { if (user != null && user?.invitedCount == null) refresh() }

    suspend fun refresh() {
        if (Api.token == null) return
        try {
            // A week-old sign-in comes back renewed, so nobody who keeps using Chili gets signed out by the clock.
            val r = Api.call<MeAnswer>("GET", "/me")
            if (!r.token.isNullOrEmpty()) Keychain.set(r.token, "token")
            Store.owner?.let { o -> if (o != r.user.id) LocalData.wipeAccount(parkFor = o) }
            Store.claim(r.user.id)
            save(r.user)
            Links.dietaryAdopt(r.user)
        } catch (_: Exception) {}   // a sign-in that no longer counts has already been signed out (Api.raw)
    }

    fun sawNotice(id: String) {
        val u = user ?: return
        save(u.copy(notices = u.notices?.filter { it.id != id }))
        if (AppConfig.demo) return
        scope.launch { runCatching { Api.send("POST", "/me/notices/$id/seen") } }
    }

    /** Links Apple or Google to the signed-in account. Throws the server's own words for the page to show inline. */
    suspend fun link(provider: String, idToken: String) {
        val r = Api.call<SignInsAnswer>("POST", "/me/link", Api.body(mapOf("provider" to provider, "idToken" to idToken)))
        user?.let { save(it.copy(signIns = r.signIns)) }
    }

    suspend fun update(displayName: String? = null, shareVisits: Boolean? = null, publicList: Boolean? = null,
                       publicProfile: Boolean? = null, shareCompany: Boolean? = null, shareSpend: Boolean? = null,
                       leaderboards: Boolean? = null, account: String? = null, tellMatches: Boolean? = null) {
        // Show the switch moved straight away; the server's answer settles it.
        val before = user
        user?.let { u0 ->
            var u = u0
            if (publicProfile != null) u = u.copy(publicProfile = publicProfile, sharePhotos = publicProfile)
            if (shareCompany != null) u = u.copy(shareCompany = shareCompany)
            if (shareSpend != null) u = u.copy(shareSpend = shareSpend)
            if (leaderboards != null) u = u.copy(leaderboards = leaderboards)
            if (account != null) u = u.copy(account = account)
            if (tellMatches != null) u = u.copy(tellMatches = tellMatches)
            save(u)
        }
        val body = buildMap<String, Any?> {
            put("displayName", displayName); put("shareVisits", shareVisits); put("publicList", publicList)
            put("publicProfile", publicProfile); put("shareCompany", shareCompany); put("shareSpend", shareSpend)
            put("leaderboards", leaderboards); put("account", account); put("tellMatches", tellMatches)
        }.filterValues { it != null }
        val json = kotlinx.serialization.json.buildJsonObject {
            for ((k, v) in body) when (v) {
                is String -> put(k, kotlinx.serialization.json.JsonPrimitive(v))
                is Boolean -> put(k, kotlinx.serialization.json.JsonPrimitive(v))
            }
        }
        val ok = Store.saving {
            val r = Api.call<UserAnswer>("PATCH", "/me", json)
            save(r.user)
        }
        // Didn't land: the switch goes back to where the account has it (Retry on the toast sends it again).
        if (!ok && before != null && user?.id == before.id) save(before)
    }

    /**
     * Changes that hadn't synced yet are put aside for this account (not deleted) and come back when it signs in again.
     * `cancel`: tell the server this sign-in is over. Not when the server ended it.
     */
    fun signOut(keepUnsynced: Boolean = true, cancel: Boolean = true) {
        val id = user?.id ?: Store.owner
        if (cancel) Api.token?.let { SignOutQueue.add(it) }
        Links.pushStopped()
        com.adityavaidya.chili.app.nudges.NudgeSetup.signedOut()
        // A visit's link this person opened with no signal is theirs, not the next account's.
        prefs.edit().remove("outing.waiting").apply()
        Keychain.set(null, "token")
        save(null)
        Links.dietaryForget()
        LocalData.wipeAccount(parkFor = if (keepUnsynced) id else null)
        // Half-filled forms stay for that person; a deleted account's all go.
        com.adityavaidya.chili.app.log.FormDrafts.reset(keepFor = if (keepUnsynced) id else null)
        com.adityavaidya.chili.app.home.FirstPicks.reset()
        com.adityavaidya.chili.app.home.BeenThere.reset()
        com.adityavaidya.chili.app.place.MenuStore.reset()
    }

    /** The server says this sign-in is over. Only if it's still the one in use. */
    fun signedOutByServer(token: String) {
        if (replacingToken || token != Api.token) return
        signOut(cancel = false)
        Store.banner = ApiError.Unauthorized.text
    }
    private var replacingToken = false

    /** Every other phone is signed out on its next call to the server; this one gets a new sign-in. */
    suspend fun signOutEverywhere(): Boolean {
        if (Api.token == null || replacingToken) return false
        replacingToken = true
        return try {
            val r = Api.call<TokenAnswer>("POST", "/auth/sign-out-everywhere")
            Keychain.set(r.token, "token")
            save(user)
            Links.pushUpload()     // the server forgot every phone's address for alerts, this one's included
            true
        } catch (e: ApiError) { error = e.text; false } finally { replacingToken = false }
    }

    suspend fun deleteAccount(): Boolean = try {
        Api.empty("DELETE", "/me")
        (user?.id ?: Store.owner)?.let { id -> Store.discardParked(id); Parked.discard(id) }
        Photos.deleteAll()
        Videos.deleteAll()
        PhotoSync.reset()
        signOut(keepUnsynced = false, cancel = false)
        true
    } catch (e: ApiError) { error = e.text; false }
}

/**
 * Sign-ins ended on this phone that the server hasn't cancelled yet (signed out with no signal, say). Kept and tried again
 * when Chili opens or the connection comes back, so signing out always counts in the end.
 */
object SignOutQueue {
    private const val key = "signout.pending"
    private var busy = false
    private val client by lazy { OkHttpClient.Builder().callTimeout(15, TimeUnit.SECONDS).followRedirects(false).build() }

    fun add(token: String) {
        Keychain.set((waiting + token).takeLast(5).joinToString("\n"), key)
        Session.scope.launch { flush() }
    }
    private val waiting: List<String> get() = (Keychain.get(key) ?: "").split("\n").filter { it.isNotEmpty() }

    suspend fun flush() {
        if (busy) return
        busy = true
        try {
            for (token in waiting) {
                // This phone's alerts stop with it, unless someone is signed in here again by now.
                val address = if (Api.token == null) Links.pushAddress() else null
                val body = Api.json.encodeToString(if (address != null) mapOf("pushToken" to address) else emptyMap())
                val ok = withContext(Dispatchers.IO) {
                    runCatching {
                        val req = Request.Builder().url(AppConfig.apiBase + "/api/native/auth/sign-out")
                            .header("Authorization", "Bearer $token")
                            .post(body.toRequestBody("application/json".toMediaType())).build()
                        client.newCall(req).execute().use { it.code == 200 || it.code == 401 }
                    }.getOrDefault(false)
                }
                if (!ok) continue
                // Done, or already over.
                val left = waiting.filter { it != token }
                Keychain.set(if (left.isEmpty()) null else left.joinToString("\n"), key)
            }
        } finally { busy = false }
    }
}

/** What only this phone knows about someone who signs out: their taste and every "Not for me". Put aside by account. */
object Parked {
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    val tasteKeys = listOf("taste.budget", "taste.style", "taste.newcomer", "taste.looks", "taste.rejectedNames", "taste.notForMe", "taste.rejected", "money.home")
    private fun key(id: String) = "parked.taste.$id"

    /** Kept as JSON of the values as strings: every taste setting is a string or a string set. */
    fun taste(id: String) {
        if (AppConfig.demo) return
        val kept = tasteKeys.mapNotNull { k -> prefs.all[k]?.let { v -> k to v } }.toMap()
        if (kept.isEmpty()) return
        val asJson = kotlinx.serialization.json.buildJsonObject {
            for ((k, v) in kept) when (v) {
                is String -> put(k, kotlinx.serialization.json.JsonPrimitive(v))
                is Boolean -> put(k, kotlinx.serialization.json.JsonPrimitive(v))
                is Number -> put(k, kotlinx.serialization.json.JsonPrimitive(v))
                is Set<*> -> put(k, kotlinx.serialization.json.JsonArray(v.map { kotlinx.serialization.json.JsonPrimitive(it.toString()) }))
            }
        }
        prefs.edit().putString(key(id), asJson.toString()).apply()
    }
    fun tasteBack(id: String) {
        if (AppConfig.demo) return
        val raw = prefs.getString(key(id), null) ?: return
        val obj = runCatching { Api.json.parseToJsonElement(raw) as JsonObject }.getOrNull() ?: return
        val e = prefs.edit()
        for ((k, v) in obj) {
            if (prefs.contains(k)) continue
            when (v) {
                is kotlinx.serialization.json.JsonArray -> e.putStringSet(k, v.map { (it as kotlinx.serialization.json.JsonPrimitive).content }.toSet())
                is kotlinx.serialization.json.JsonPrimitive -> when {
                    v.isString -> e.putString(k, v.content)
                    v.content == "true" || v.content == "false" -> e.putBoolean(k, v.content == "true")
                    v.content.contains('.') -> e.putFloat(k, v.content.toFloat())
                    else -> e.putLong(k, v.content.toLong())
                }
                else -> {}
            }
        }
        e.remove(key(id)).apply()
    }
    /** The account is gone: nothing of it is kept. */
    fun discard(id: String) { prefs.edit().remove(key(id)).apply() }
}

/** Everything this phone keeps for the person signed in, cleared together so the next account starts clean. */
object LocalData {
    fun wipeAccount(parkFor: String?) {
        if (parkFor != null) Store.park(parkFor)
        Store.wipeLocal()
        OutingStore.reset()
        Account.wipe(parkFor)
        // Things learned about this person, not this phone: taste and every "Not for me", their Showdown code and name,
        // searches, setup progress. The next account starts fresh; looks and theme stay with the phone.
        if (parkFor != null) Parked.taste(parkFor)
        val prefs = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        val e = prefs.edit()
        for (key in listOf("taste.budget", "taste.style", "taste.newcomer", "taste.looks", "taste.rejectedNames", "taste.notForMe",
            "taste.rejected", "showdown-my-code", "showdown-name", "recentSearches", "setup.skipped", "setup.closed",
            "friends.phoneCardHidden", "league.month", "leaderboard.period", "leaderboard.metric", "interests", "trackHabit", "surprise.recent",
            "surprise.mix", "friends.findableCardHidden", "money.home",
            "ladder.best", "friend-watch", "log-last", "log-minutes",
            "share.last", "share.note.at", "share.note.place", "share.note.told", "share.note.ignored",
            "account.asked", "phone.last4")) e.remove(key)
        e.apply()
    }
}

