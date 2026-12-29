package com.adityavaidya.chili.data

import android.content.Context
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.time.LocalDate
import java.time.ZoneId
import java.util.TimeZone
import java.util.UUID

/** One of your lists: Date night, Laptop cafés… (the Hit list is kept apart, as on iPhone). */
@Serializable
data class SpotList(val id: String, val name: String, val emoji: String? = null, val places: List<PlaceDto> = emptyList())

/** What a log did, for the celebration screen. */
data class LogResult(val spotNumber: Int, val newArea: Boolean, val firstTime: Boolean, val visitsThisMonth: Int, val newOutlet: Boolean = false)

/** Several outlets of one brand count once (the iPhone app's Outlet). */
object Outlet {
    fun key(p: PlaceDto): String = p.cityKey.lowercase() + "|" + brandName(p.name)
    fun brandName(name: String): String {
        var n = name.lowercase()
        for (sep in listOf(" @ ", "@", " - ", " – ", " — ", " | ")) {
            val i = n.indexOf(sep)
            if (i > 0) n = n.substring(0, i)
        }
        n = n.replace(Regex("\\s*\\([^)]*\\)\\s*"), " ")
        if (n.startsWith("the ")) n = n.substring(4)
        n = n.filter { it.isLetterOrDigit() || it == ' ' }
        return n.split(' ').filter { it.isNotEmpty() }.joinToString(" ")
    }
    fun same(a: PlaceDto, b: PlaceDto) = a.key == b.key || key(a) == key(b)
}

/**
 * Everything the screens show, in one place, and phone-first like the iPhone app: you can log without an account,
 * every change is saved here at once and queued, and the queue goes up to the server whenever you're signed in.
 */
class Store(context: Context) {
    val session = Session(context)
    val api = Api(session)
    private val cache = context.getSharedPreferences("chili.cache", Context.MODE_PRIVATE)
    private val photoPrefs = context.getSharedPreferences("chili.photos", Context.MODE_PRIVATE)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val flushing = Mutex()

    private val _me = MutableStateFlow<Me?>(null)
    val me: StateFlow<Me?> = _me.asStateFlow()
    /** Whether there's an account on this phone. The app works either way. */
    private val _signedIn = MutableStateFlow(session.token != null)
    val signedIn: StateFlow<Boolean> = _signedIn.asStateFlow()
    private val _visits = MutableStateFlow(read("visits", ListSerializer(VisitDto.serializer())) ?: emptyList())
    val visits: StateFlow<List<VisitDto>> = _visits.asStateFlow()
    /** Experience key → place keys, best first. */
    private val _rankings = MutableStateFlow(read("rankings", MapSerializer(String.serializer(), ListSerializer(String.serializer()))) ?: emptyMap())
    val rankings: StateFlow<Map<String, List<String>>> = _rankings.asStateFlow()
    private val _wantToGo = MutableStateFlow(read("wants", ListSerializer(PlaceDto.serializer())) ?: emptyList())
    val wantToGo: StateFlow<List<PlaceDto>> = _wantToGo.asStateFlow()
    private val _myLists = MutableStateFlow(read("lists", ListSerializer(SpotList.serializer())) ?: emptyList())
    val myLists: StateFlow<List<SpotList>> = _myLists.asStateFlow()
    private val _cityId = MutableStateFlow(cache.getString("city", "") ?: "")
    val cityId: StateFlow<String> = _cityId.asStateFlow()
    private val _onboarded = MutableStateFlow(cache.getBoolean("onboarded", false) || session.token != null)
    val onboarded: StateFlow<Boolean> = _onboarded.asStateFlow()
    private val _friends = MutableStateFlow(FriendsResult())
    val friends: StateFlow<FriendsResult> = _friends.asStateFlow()
    private val _feed = MutableStateFlow<List<FeedItem>>(emptyList())
    val feed: StateFlow<List<FeedItem>> = _feed.asStateFlow()
    private val _syncError = MutableStateFlow<String?>(null)
    val syncError: StateFlow<String?> = _syncError.asStateFlow()
    /** A one-line note at the top of the screen ("Updated Atlas."). */
    val banner = MutableStateFlow<String?>(null)
    /** Things still on their way up: "v:<key>" a visit to save, "d:<key>" one to delete, "l:<key>" a list. */
    private var pending: List<String> = read("pending", ListSerializer(String.serializer())) ?: emptyList()

    /** Older screens' view of the lists: the Hit list as "Want to try" plus yours. */
    private val _lists = MutableStateFlow<List<SpotListDto>>(emptyList())
    val lists: StateFlow<List<SpotListDto>> = _lists.asStateFlow()

    init {
        api.onSignedOut = { clearLocal() }
        if (_rankings.value.isEmpty()) rebuildRankings()
        syncOldLists()
    }

    private fun <T> read(key: String, s: kotlinx.serialization.KSerializer<T>): T? =
        cache.getString(key, null)?.let { runCatching { json.decodeFromString(s, it) }.getOrNull() }

    private fun save() {
        if (demo) return
        cache.edit()
            .putString("visits", json.encodeToString(ListSerializer(VisitDto.serializer()), _visits.value))
            .putString("rankings", json.encodeToString(MapSerializer(String.serializer(), ListSerializer(String.serializer())), _rankings.value))
            .putString("wants", json.encodeToString(ListSerializer(PlaceDto.serializer()), _wantToGo.value))
            .putString("lists", json.encodeToString(ListSerializer(SpotList.serializer()), _myLists.value))
            .putString("pending", json.encodeToString(ListSerializer(String.serializer()), pending))
            .putString("city", _cityId.value)
            .apply()
    }

    /** Screenshots and the emulator check: the iPhone app's own sample data, no account, nothing sent. */
    var demo = false
        private set

    fun loadDemo() {
        demo = true
        _me.value = Demo.me
        _visits.value = Demo.visits.sortedByDescending { it.visitDate }
        _wantToGo.value = Demo.wants
        _myLists.value = Demo.lists
        _friends.value = Demo.friends
        _feed.value = Demo.feed
        _rankings.value = emptyMap()
        _cityId.value = "Singapore"
        _onboarded.value = true
        syncOldLists()
    }

    fun finishOnboarding() {
        _onboarded.value = true
        if (!demo) cache.edit().putBoolean("onboarded", true).apply()
    }

    /** Demo only: start the onboarding again, for its screenshots. */
    fun demoOnboarding() { _onboarded.value = false }

    // ---------- Reading ----------

    val spotCount: Int get() = _visits.value.map { Outlet.key(it.place) }.toSet().size

    /** Cities you've logged or saved spots in, busiest first. */
    fun cities(visits: List<VisitDto> = _visits.value, wants: List<PlaceDto> = _wantToGo.value): List<City> {
        val all = visits.map { it.place } + wants
        val made = all.filter { it.lat != null && it.lng != null }.groupBy { it.cityKey }.map { (name, ps) ->
            val lats = ps.map { it.lat!! }; val lngs = ps.map { it.lng!! }
            val span = maxOf(0.05, minOf(0.6, maxOf(lats.max() - lats.min(), lngs.max() - lngs.min()) * 1.3))
            val here = visits.filter { it.place.cityKey == name }
            Triple(City(name, name, (lats.max() + lats.min()) / 2, (lngs.max() + lngs.min()) / 2, span), here.size, here.maxOfOrNull { it.visitDate } ?: "")
        }
        val sorted = made.sortedWith(compareByDescending<Triple<City, Int, String>> { it.second }.thenByDescending { it.third }.thenBy { it.first.name }).map { it.first }
        return sorted.ifEmpty { listOf(City.anywhere) }
    }

    fun city(visits: List<VisitDto> = _visits.value, id: String = _cityId.value): City {
        val cs = cities(visits)
        return cs.firstOrNull { it.id == id } ?: cs[0]
    }

    fun cityOf(p: PlaceDto): City = cities().firstOrNull { it.id == p.cityKey } ?: City(p.cityKey, p.cityKey, p.lat ?: 0.0, p.lng ?: 0.0, 0.1)
    fun spotsIn(c: City): Int = _visits.value.filter { it.place.cityKey == c.id }.map { Outlet.key(it.place) }.toSet().size
    fun visitsAt(p: PlaceDto) = _visits.value.filter { it.place.key == p.key }

    /** Each place's best verdict, by place key. */
    fun bestRatings(visits: List<VisitDto> = _visits.value): Map<String, Verdict> {
        val best = HashMap<String, Int>()
        for (v in visits) if ((best[v.place.key] ?: 0) < v.verdict) best[v.place.key] = v.verdict
        return best.mapValues { Verdict.of(it.value) }
    }

    /** Your places of one kind, best first: your own order where you've placed them, then by verdict. */
    fun ranked(e: Experience, visits: List<VisitDto> = _visits.value, rankings: Map<String, List<String>> = _rankings.value): List<PlaceDto> {
        val mine = visits.filter { it.place.kind == e }.sortedByDescending { it.visitDate }
        val best = LinkedHashMap<String, Pair<PlaceDto, Int>>()
        for (v in mine) {
            val k = Outlet.key(v.place)
            val b = best[k]
            if (b == null) best[k] = v.place to v.verdict else if (b.second < v.verdict) best[k] = b.first to v.verdict
        }
        val placed = HashSet<String>()
        val out = ArrayList<PlaceDto>()
        for (id in rankings[e.key] ?: emptyList()) {
            val p = mine.firstOrNull { it.place.key == id }?.place ?: continue
            val k = Outlet.key(p)
            if (placed.add(k)) best[k]?.let { out.add(it.first) }
        }
        val rest = best.filterKeys { it !in placed }.values.sortedWith(compareByDescending<Pair<PlaceDto, Int>> { it.second }.thenBy { it.first.name }).map { it.first }
        return out + rest
    }

    // ---------- Writing: here first, then queued ----------

    fun log(visit: VisitDto, rankPosition: Int?): LogResult {
        val all = _visits.value
        val area = visit.place.areaName
        val newArea = area != null && all.none { it.place.cityKey == visit.place.cityKey && it.place.areaName == area && it.clientKey != visit.clientKey }
        val firstTime = all.none { Outlet.same(it.place, visit.place) && it.clientKey != visit.clientKey }
        val newOutlet = !firstTime && all.none { it.place.key == visit.place.key && it.clientKey != visit.clientKey }
        val next = (all.filterNot { it.clientKey == visit.clientKey } + visit).sortedByDescending { it.visitDate }
        _visits.value = next
        if (rankPosition != null) {
            val order = ranked(visit.place.kind).filterNot { Outlet.same(it, visit.place) }.map { it.key }.toMutableList()
            order.add(minOf(rankPosition, order.size), visit.place.key)
            _rankings.value = _rankings.value + (visit.place.kind.key to order)
        }
        if (_wantToGo.value.any { it.key == visit.place.key }) setHitList(visit.place, false)
        if (_cityId.value.isEmpty() || cities().none { it.id == _cityId.value }) _cityId.value = visit.place.cityKey
        enqueue("v:" + visit.clientKey)
        val d = visit.date
        val month = next.count { it.date.year == d.year && it.date.month == d.month }
        return LogResult(spotCount, newArea, firstTime, month, newOutlet)
    }

    fun deleteVisit(v: VisitDto) {
        _visits.value = _visits.value.filterNot { it.clientKey == v.clientKey }
        enqueue("d:" + v.clientKey)
    }

    /** Older screens: save straight away (here, then up). */
    suspend fun saveVisit(clientKey: String?, input: VisitInput): VisitDto {
        val v = VisitDto(
            clientKey = clientKey ?: newKey(), place = input.place, visitDate = input.visitDate, verdict = input.verdict, rank = input.rank,
            moment = input.moment, vibes = input.vibes, answers = input.answers, withNames = input.withNames, note = input.note,
        )
        log(v, null)
        return v
    }

    suspend fun deleteVisitNow(v: VisitDto) = deleteVisit(v)

    fun setCity(id: String) { _cityId.value = id; save() }

    fun setHitList(p: PlaceDto, on: Boolean) {
        _wantToGo.value = if (on) (_wantToGo.value.filterNot { it.key == p.key } + p) else _wantToGo.value.filterNot { it.key == p.key }
        enqueue("l:" + HIT_LIST)
    }

    fun onHitList(p: PlaceDto) = _wantToGo.value.any { it.key == p.key }

    fun newList(name: String): String {
        val id = "l-" + UUID.randomUUID().toString().lowercase()
        _myLists.value = _myLists.value + SpotList(id, name.trim(), "✨")
        enqueue("l:$id")
        return id
    }

    fun setInList(listId: String, p: PlaceDto, on: Boolean) {
        _myLists.value = _myLists.value.map { l ->
            if (l.id != listId) l else l.copy(places = if (on) l.places.filterNot { it.key == p.key } + p else l.places.filterNot { it.key == p.key })
        }
        enqueue("l:$listId")
    }

    fun renameList(listId: String, name: String) {
        if (name.isBlank()) return
        _myLists.value = _myLists.value.map { if (it.id == listId) it.copy(name = name.trim()) else it }
        enqueue("l:$listId")
    }

    /** The list goes; its spots stay in your history. */
    fun deleteList(listId: String) {
        _myLists.value = _myLists.value.filterNot { it.id == listId }
        pending = pending.filterNot { it == "l:$listId" }
        enqueue("x:$listId")
    }

    private fun enqueue(target: String) {
        // A save and a delete of the same visit: only the latest counts.
        val clash: (String) -> Boolean = { it == target || (target[0] != 'l' && it[0] != 'l' && it.substring(2) == target.substring(2)) }
        pending = pending.filterNot(clash) + target
        syncOldLists()
        save()
        if (!demo && session.token != null) scope.launch { flush() }
    }

    /** Sends everything still waiting. Stops at the first network problem and tries again next time. */
    suspend fun flush() {
        if (demo || session.token == null) return
        flushing.withLock {
            for (t in pending.toList()) {
                val key = t.substring(2)
                try {
                    when (t[0]) {
                        'v' -> _visits.value.firstOrNull { it.clientKey == key }?.let { v ->
                            api.send<VisitInput, VisitResult>("PUT", "/visits/$key", v.input())
                        }
                        'x' -> runCatching { api.sendNoReply("DELETE", "/lists/$key") }.onFailure { e -> if (e is ApiException && e.status != 404) throw e }
                        'd' -> runCatching { api.sendNoReply("DELETE", "/visits/$key") }.onFailure { e -> if (e is ApiException && e.status != 404) throw e }
                        'l' -> {
                            val body = if (key == HIT_LIST) ListBody("Hit list", "📌", _wantToGo.value.map { ListItemDto(it.key, it) })
                            else _myLists.value.firstOrNull { it.id == key }?.let { l -> ListBody(l.name, l.emoji, l.places.map { ListItemDto(it.key, it) }) }
                            if (body != null) api.sendNoReply("PUT", "/lists/$key", json.encodeToString(ListBody.serializer(), body))
                        }
                    }
                    pending = pending.filterNot { it == t }
                    save()
                } catch (e: ApiException) {
                    // Refused for good (bad data): drop it rather than block everything behind it.
                    if (e.status in 400..499 && e.status != 401 && e.status != 429) { pending = pending.filterNot { it == t }; save() } else return
                } catch (e: Exception) {
                    return
                }
            }
        }
    }

    private fun VisitDto.input() = VisitInput(
        place = place, visitDate = isoDay(date), verdict = verdict, rank = rank, moment = moment, vibes = vibes,
        answers = answers, withNames = withNames, note = note?.ifBlank { null },
    )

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

    /** What you logged before signing in goes up with you, then your account's spots come down. */
    private suspend fun signedIn(r: AuthResult) {
        session.token = r.token
        _me.value = r.user
        _signedIn.value = true
        val mine = _visits.value.map { "v:" + it.clientKey } + _myLists.value.map { "l:" + it.id } + (if (_wantToGo.value.isNotEmpty()) listOf("l:$HIT_LIST") else emptyList())
        pending = (pending + mine).distinct()
        save()
        refreshAll()
        // A friend's code typed before you had an account goes through now.
        waitingCode?.let { c -> waitingCode = null; runCatching { addByCode(c) } }
    }

    /** A friend's code or invite link from before sign-in: it lands the moment you're in. */
    var waitingCode: String?
        get() = cache.getString("invite.waiting", null)
        set(v) { cache.edit().putString("invite.waiting", v).apply() }

    /** Changes waiting to go up to your account. */
    val unsynced: Int get() = pending.size

    fun signOut() {
        session.token = null
        clearLocal()
    }

    private fun clearLocal() {
        _signedIn.value = false
        _me.value = null
        _friends.value = FriendsResult()
        _feed.value = emptyList()
        _visits.value = emptyList()
        _rankings.value = emptyMap()
        _wantToGo.value = emptyList()
        _myLists.value = emptyList()
        pending = emptyList()
        _cityId.value = ""
        syncOldLists()
        cache.edit().clear().putBoolean("onboarded", true).apply()
    }

    suspend fun deleteAccount() {
        api.sendNoReply("DELETE", "/me")
        signOut()
    }

    // ---------- Loading ----------

    suspend fun refreshAll() {
        if (demo || session.token == null) return
        flush()
        try {
            val m = api.get<MeResult>("/me")
            m.token?.let { session.token = it }
            _me.value = m.user
            val server = api.get<VisitsResult>("/visits").visits
            val lists = runCatching { api.get<ListsResult>("/lists").lists }.getOrNull()
            val waiting = pending.toSet()
            val merged = ArrayList<VisitDto>()
            val have = HashSet<String>()
            for (v in server) if ("v:${v.clientKey}" !in waiting && "d:${v.clientKey}" !in waiting && have.add(v.clientKey)) merged.add(v)
            for (v in _visits.value) if ("v:${v.clientKey}" in waiting && have.add(v.clientKey)) merged.add(v)
            _visits.value = merged.sortedByDescending { it.visitDate }
            if (lists != null) {
                if ("l:$HIT_LIST" !in waiting) lists.firstOrNull { it.clientKey == HIT_LIST || it.name == WANT_LIST }?.let { h -> _wantToGo.value = h.items.map { it.place } }
                val local = _myLists.value.filter { "l:${it.id}" in waiting }
                _myLists.value = lists.filter { it.clientKey != HIT_LIST && it.name != WANT_LIST && "l:${it.clientKey}" !in waiting && "x:${it.clientKey}" !in waiting }
                    .map { SpotList(it.clientKey, it.name, it.emoji, it.items.map { i -> i.place }) } + local
            }
            if (_rankings.value.isEmpty()) rebuildRankings()
            if (_cityId.value.isEmpty() || cities().none { it.id == _cityId.value }) _cityId.value = cities()[0].id
            syncOldLists()
            save()
            _syncError.value = null
        } catch (e: ApiException) {
            _syncError.value = e.message
        }
        refreshSocial()
    }

    /** Rankings come back as numbers on each visit; turn them into an order. */
    private fun rebuildRankings() {
        val out = HashMap(_rankings.value)
        for (e in Experience.entries) {
            if (!out[e.key].isNullOrEmpty()) continue
            val seen = HashSet<String>()
            out[e.key] = _visits.value.filter { it.place.kind == e && it.rank != null }.sortedBy { it.rank }.map { it.place.key }.filter { seen.add(it) }
        }
        _rankings.value = out
    }

    private fun syncOldLists() {
        _lists.value = listOf(SpotListDto(HIT_LIST, WANT_LIST, null, _wantToGo.value.map { ListItemDto(it.key, it) })) +
            _myLists.value.map { l -> SpotListDto(l.id, l.name, l.emoji, l.places.map { ListItemDto(it.key, it) }) }
    }

    suspend fun refreshSocial() {
        if (demo || session.token == null) return
        val tz = TimeZone.getDefault().id
        runCatching { _friends.value = api.get("/friends", mapOf("tz" to tz)) }
        runCatching { _feed.value = api.get<FeedResult>("/feed").items }
    }

    // ---------- Profile ----------

    suspend fun updateProfile(displayName: String? = null, shareVisits: Boolean? = null, publicList: Boolean? = null) {
        val r = api.send<ProfilePatch, MeResult>("PATCH", "/me", ProfilePatch(displayName, shareVisits, publicList))
        _me.value = r.user
    }

    // ---------- Friends ----------

    suspend fun addByCode(code: String): InviteResult {
        val raw = code.trim()
        // A whole invite link works too: .../invite/MAYA4821?k=...
        val k = Regex("[?&]k=([^&]+)").find(raw)?.groupValues?.get(1)
        val c = raw.substringBefore("?").substringAfterLast("/invite/").substringAfterLast("/")
        val r = api.send<InviteCode, InviteResult>("POST", "/friends/invite", InviteCode(c.uppercase(), k))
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

    /** Who's already here: hashed contacts in, people on Chili out. */
    suspend fun matchContacts(hashes: List<String>): List<ContactMatch> =
        if (hashes.isEmpty()) emptyList() else api.send<MatchBody, MatchResult>("POST", "/friends/match", MatchBody(hashes)).people
    suspend fun requestFriend(id: String): String {
        val s = api.send<Map<String, String>, RequestStatus>("POST", "/friends/$id/request", emptyMap()).status
        if (s == "friends") runCatching { refreshSocial() }
        return s
    }

    /** The first name behind an invite code, or null. */
    suspend fun inviterName(code: String): String? = runCatching { api.get<InviterName>("/invite/$code").name?.split(" ")?.firstOrNull() }.getOrNull()

    // ---------- Older screens' Want to try ----------

    suspend fun toggleWant(place: PlaceDto) = setHitList(place, !onHitList(place))
    fun wants(place: PlaceDto) = onHitList(place)

    // ---------- Venue photos (paid per photo, so each place is fetched once per phone) ----------

    fun cachedPhotoUrl(key: String): String? = photoPrefs.getString(key, null)

    suspend fun photoUrl(place: PlaceDto): String? {
        cachedPhotoUrl(place.key)?.let { return it }
        if (demo) return null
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
        } catch (e: Exception) {
            null
        }
    }

    companion object {
        const val WANT_LIST = "Want to try"
        const val HIT_LIST = "hit-list"
        fun today(): String = LocalDate.now().toString()
        fun newKey(): String = UUID.randomUUID().toString().lowercase()
        /** A day as the iPhone app sends it: midday that day, as an instant. */
        fun isoDay(d: LocalDate): String = d.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant().toString()
    }
}

@Serializable data class EmailStart(val email: String)
@Serializable data class EmailStarted(val sent: Boolean = true, val devCode: String? = null)
@Serializable data class EmailVerify(val email: String, val code: String)
@Serializable data class GoogleToken(val idToken: String)
@Serializable data class ProfilePatch(val displayName: String? = null, val shareVisits: Boolean? = null, val publicList: Boolean? = null)
@Serializable data class InviteCode(val code: String, val key: String? = null)
@Serializable data class InviterName(val name: String? = null)
@Serializable data class ReportBody(val visitId: String? = null, val userId: String? = null, val reason: String, val details: String? = null)
@Serializable data class ListBody(val name: String, val emoji: String? = null, val items: List<ListItemDto>)
