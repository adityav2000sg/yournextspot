package com.adityavaidya.chili.data

import android.content.Context
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import java.time.LocalDate
import java.util.TimeZone
import java.util.UUID

/**
 * Everything the screens show, in one place. Your visits are kept on the phone too, so the app opens instantly
 * and works offline for reading; writes go straight to the server (the same account as the iPhone app).
 */
class Store(context: Context) {
    val session = Session(context)
    val api = Api(session)
    private val cache = context.getSharedPreferences("chili.cache", Context.MODE_PRIVATE)
    private val photoPrefs = context.getSharedPreferences("chili.photos", Context.MODE_PRIVATE)

    private val _me = MutableStateFlow<Me?>(null)
    val me: StateFlow<Me?> = _me.asStateFlow()
    private val _signedIn = MutableStateFlow(session.token != null)
    val signedIn: StateFlow<Boolean> = _signedIn.asStateFlow()
    private val _visits = MutableStateFlow(loadCachedVisits())
    val visits: StateFlow<List<VisitDto>> = _visits.asStateFlow()
    private val _friends = MutableStateFlow(FriendsResult())
    val friends: StateFlow<FriendsResult> = _friends.asStateFlow()
    private val _feed = MutableStateFlow<List<FeedItem>>(emptyList())
    val feed: StateFlow<List<FeedItem>> = _feed.asStateFlow()
    private val _lists = MutableStateFlow<List<SpotListDto>>(emptyList())
    val lists: StateFlow<List<SpotListDto>> = _lists.asStateFlow()
    private val _syncError = MutableStateFlow<String?>(null)
    val syncError: StateFlow<String?> = _syncError.asStateFlow()

    init {
        api.onSignedOut = { clearLocal() }
    }

    /** Screenshots and the emulator check: sample data, no account, no network writes. */
    var demo = false
        private set

    fun loadDemo() {
        demo = true
        _me.value = Demo.me
        _visits.value = Demo.visits.sortedByDescending { it.visitDate }
        _friends.value = Demo.friends
        _feed.value = Demo.feed
        _signedIn.value = true
    }

    private fun loadCachedVisits(): List<VisitDto> =
        cache.getString("visits", null)?.let { runCatching { json.decodeFromString(ListSerializer(VisitDto.serializer()), it) }.getOrNull() } ?: emptyList()

    private fun saveVisits(v: List<VisitDto>) {
        _visits.value = v.sortedByDescending { it.visitDate }
        cache.edit().putString("visits", json.encodeToString(ListSerializer(VisitDto.serializer()), _visits.value)).apply()
    }

    // ---------- Sign-in ----------

    suspend fun startEmail(email: String) {
        api.send<EmailStart, EmailStarted>("POST", "/auth/email/start", EmailStart(email.trim()))
    }

    suspend fun verifyEmail(email: String, code: String) {
        signedIn(api.send<EmailVerify, AuthResult>("POST", "/auth/email/verify", EmailVerify(email.trim(), code.trim())))
    }

    suspend fun signInWithGoogle(idToken: String) {
        signedIn(api.send<GoogleToken, AuthResult>("POST", "/auth/google", GoogleToken(idToken)))
    }

    private suspend fun signedIn(r: AuthResult) {
        session.token = r.token
        _me.value = r.user
        _signedIn.value = true
        refreshAll()
    }

    fun signOut() {
        session.token = null
        clearLocal()
    }

    private fun clearLocal() {
        _signedIn.value = false
        _me.value = null
        _friends.value = FriendsResult()
        _feed.value = emptyList()
        _lists.value = emptyList()
        cache.edit().clear().apply()
        _visits.value = emptyList()
    }

    suspend fun deleteAccount() {
        api.sendNoReply("DELETE", "/me")
        signOut()
    }

    // ---------- Loading ----------

    suspend fun refreshAll() {
        if (demo || session.token == null) return
        try {
            val m = api.get<MeResult>("/me")
            m.token?.let { session.token = it }
            _me.value = m.user
            saveVisits(api.get<VisitsResult>("/visits").visits)
            _syncError.value = null
        } catch (e: ApiException) {
            _syncError.value = e.message
        }
        refreshSocial()
        runCatching { _lists.value = api.get<ListsResult>("/lists").lists }
    }

    suspend fun refreshSocial() {
        if (demo || session.token == null) return
        val tz = TimeZone.getDefault().id
        runCatching { _friends.value = api.get("/friends", mapOf("tz" to tz)) }
        runCatching { _feed.value = api.get<FeedResult>("/feed").items }
    }

    // ---------- Visits ----------

    suspend fun saveVisit(clientKey: String?, input: VisitInput): VisitDto {
        val key = clientKey ?: ("a-" + UUID.randomUUID().toString())
        val saved = api.send<VisitInput, VisitResult>("PUT", "/visits/$key", input).visit
        saveVisits(_visits.value.filterNot { it.clientKey == key } + saved)
        return saved
    }

    suspend fun deleteVisit(v: VisitDto) {
        api.sendNoReply("DELETE", "/visits/${v.clientKey}")
        saveVisits(_visits.value.filterNot { it.clientKey == v.clientKey })
    }

    // ---------- Profile ----------

    suspend fun updateProfile(displayName: String? = null, shareVisits: Boolean? = null) {
        val r = api.send<ProfilePatch, MeResult>("PATCH", "/me", ProfilePatch(displayName, shareVisits))
        _me.value = r.user
    }

    // ---------- Friends ----------

    suspend fun addByCode(code: String): InviteResult {
        val raw = code.trim()
        // A whole invite link works too: .../invite/MAYA4821?k=...
        val k = Regex("[?&]k=([^&]+)").find(raw)?.groupValues?.get(1)
        val r = api.send<InviteCode, InviteResult>("POST", "/friends/invite", InviteCode(raw.substringBefore("?"), k))
        refreshSocial()
        return r
    }

    suspend fun accept(p: Person) { api.sendNoReply("POST", "/friends/${p.id}/accept"); refreshSocial() }
    suspend fun removeFriend(p: Person) { api.sendNoReply("DELETE", "/friends/${p.id}"); refreshSocial() }
    suspend fun block(userId: String) { api.sendNoReply("POST", "/blocks/$userId"); refreshSocial() }
    suspend fun report(userId: String?, visitId: String?, reason: String, details: String?) {
        api.sendNoReply("POST", "/reports", json.encodeToString(ReportBody.serializer(), ReportBody(visitId, userId, reason, details)))
    }
    suspend fun friendProfile(id: String): FriendProfile = api.get("/friends/$id/profile", mapOf("tz" to TimeZone.getDefault().id))

    // ---------- Lists (Want to try) ----------

    suspend fun toggleWant(place: PlaceDto) {
        val existing = _lists.value.firstOrNull { it.name == WANT_LIST }
        val items = existing?.items ?: emptyList()
        val next = if (items.any { it.placeKey == place.key }) items.filterNot { it.placeKey == place.key } else items + ListItemDto(place.key, place)
        val list = SpotListDto(existing?.clientKey ?: ("l-" + UUID.randomUUID()), WANT_LIST, existing?.emoji, next)
        api.sendNoReply("PUT", "/lists/${list.clientKey}", json.encodeToString(ListBody.serializer(), ListBody(list.name, list.emoji, list.items)))
        _lists.value = _lists.value.filterNot { it.clientKey == list.clientKey } + list
    }

    fun wants(place: PlaceDto) = _lists.value.any { l -> l.name == WANT_LIST && l.items.any { it.placeKey == place.key } }

    // ---------- Venue photos (paid per photo, so each place is fetched once per phone) ----------

    fun cachedPhotoUrl(key: String): String? = photoPrefs.getString(key, null)

    suspend fun photoUrl(place: PlaceDto): String? {
        cachedPhotoUrl(place.key)?.let { return it }
        if (demo || session.token == null) return null
        if (photoPrefs.getBoolean("none:" + place.key, false)) return null
        val lat = place.lat ?: return null
        val lng = place.lng ?: return null
        return try {
            val p = api.get<PlacePhoto>("/place-photo", mapOf("key" to place.key, "name" to place.name, "lat" to "$lat", "lng" to "$lng", "w" to "900"))
            photoPrefs.edit().putString(place.key, p.url).apply()
            p.url
        } catch (e: ApiException) {
            if (e.status == 404) photoPrefs.edit().putBoolean("none:" + place.key, true).apply()
            null
        }
    }

    companion object {
        const val WANT_LIST = "Want to try"
        fun today(): String = LocalDate.now().toString()
    }
}

@Serializable data class EmailStart(val email: String)
@Serializable data class EmailStarted(val sent: Boolean = true, val devCode: String? = null)
@Serializable data class EmailVerify(val email: String, val code: String)
@Serializable data class GoogleToken(val idToken: String)
@Serializable data class ProfilePatch(val displayName: String? = null, val shareVisits: Boolean? = null)
@Serializable data class InviteCode(val code: String, val key: String? = null)
@Serializable data class ReportBody(val visitId: String? = null, val userId: String? = null, val reason: String, val details: String? = null)
@Serializable data class ListBody(val name: String, val emoji: String? = null, val items: List<ListItemDto>)
