package com.adityavaidya.chili.app.passport

import androidx.compose.runtime.*
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import java.io.File

/** Your guides: what's out, what you chose, and keeping the two in step (GuideStore.swift). */
object GuideStore {
    /** A guide people can open, as it was last sent. `whole`: made where Pro isn't on sale, so every place and photo stays in it. */
    @Serializable
    data class Out(val city: String, val country: String? = null, val slug: String, val url: String, val live: Boolean, val intro: String? = null, val places: List<GuidePlace> = emptyList(),
                   val opens: Int = 0, val gets: Int? = null, val saves: Int? = null, val whole: Boolean? = null)
    @Serializable
    private data class Saved(val out: List<Out> = emptyList(), val choices: Map<String, GuideChoices> = emptyMap(), val known: Set<String> = emptySet())

    private val file get() = File(ChiliApp.instance.filesDir, "guides.json")
    private fun parked(id: String) = File(ChiliApp.instance.filesDir, "guides-parked-${id.filter { it.isLetterOrDigit() }.take(64)}.json")
    private fun read(f: File) = runCatching { Api.json.decodeFromString<Saved>(f.readText()) }.getOrNull()
    private fun write(f: File, s: Saved) { runCatching { val t = File(f.path + ".tmp"); t.writeText(Api.json.encodeToString(s)); t.renameTo(f) } }
    private var state by mutableStateOf<Saved?>(null)
    private var saved: Saved
        get() = state ?: Saved()
        set(v) { state = v; if (!AppConfig.demo) write(file, v) }

    /** Your backed-up photos: the id a photo on this phone has on the account, and the file behind an id (PhotoSync). Filled where photos go up. */
    var photoId: (file: String) -> String? = { null }
    var photoFile: (id: String) -> String? = { null }

    fun start() {
        if (!AppConfig.demo) state = read(file)
        // Sign-out: what you chose is put aside for you, and back when you sign in again.
        Account.onWipe { who -> if (who != null && saved.choices.isNotEmpty() && !AppConfig.demo) write(parked(who), saved); state = Saved(); file.delete() }
        Account.onBack { who -> read(parked(who))?.let { s -> saved = saved.copy(choices = s.choices + saved.choices); parked(who).delete() } }
        Store.scope.launch { snapshotFlow { Store.visits }.collect { visitsChanged() } }
        // Anything taken back while offline, or on another phone, leaves the open page.
        Store.scope.launch { snapshotFlow { Session.user?.id }.collect { if (it != null) load() } }
    }

    val out: List<Out> get() = saved.out
    fun out(city: String): Out? = saved.out.firstOrNull { it.city.equals(city, ignoreCase = true) }
    fun choices(city: String): GuideChoices = saved.choices[city] ?: GuideChoices()
    fun set(c: GuideChoices, city: String) { if (choices(city) != c) saved = saved.copy(choices = saved.choices + (city to c)) }

    // MARK: From your visits

    private val praise = setOf("Hidden gem", "Worth the wait", "Great service", "Great value", "Great coffee", "Good food", "Splurge")
    private val occasions = setOf("Date night", "With friends", "With family", "Solo", "Work", "Celebration", "Work meal")
    fun visits(city: String? = null): List<GuideVisit> {
        val own = ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getString("log.ownOccasions", null)?.split("\u001F")?.toSet() ?: emptySet()
        return Store.visits.filter { city == null || it.place.cityKey == city }.map { v ->
            val p = v.place
            GuideVisit(p.id, p.name, p.experience.raw, p.realCuisine, p.areaName ?: p.area, p.lat, p.lng, v.rating.raw, v.visitDate, v.isJustMe, v.orderItems.map { it.name to it.star },
                v.vibes.filter { it in occasions || it in own || it in praise }, v.note, p.price.length.takeIf { it > 0 }, v.photoFiles.mapNotNull(photoId))
        }
    }
    fun draft(city: String): List<GuidePlace> {
        val rank = HashMap<String, Int>()
        for (e in Experience.entries) Store.ranked(e).forEachIndexed { i, p -> rank[Outlet.key(p)] = i }
        // Each outlet stands on its own here: the reader is going to one of them. Your ranking counts the brand.
        val byPlace = HashMap<String, Int>(); for (v in Store.visits) rank[Outlet.key(v.place)]?.let { byPlace.putIfAbsent(v.place.id, it) }
        return GuideDraft.places(visits(city), choices(city), byPlace)
    }
    /** Cities with enough to send, fullest first. */
    fun cities(): List<String> = Store.visits.filter { !it.isJustMe && it.rating.raw >= GuideDraft.lowest && it.place.cityKey != Facts.nowhere }.groupBy { it.place.cityKey }
        .mapValues { e -> e.value.map { it.place.id }.toSet().size }.filter { it.value >= 3 }.toList().sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first }).map { it.first }

    // MARK: The account

    @Serializable private data class Mine(val guides: List<G>)
    @Serializable private data class G(val city: String, val country: String? = null, val slug: String, val live: Boolean, val intro: String? = null, val url: String, val opens: Int = 0, val gets: Int? = null,
                                       val saves: Int? = null, val whole: Boolean? = null, val places: List<GuidePlace> = emptyList())
    suspend fun load() {
        if (Api.token == null || AppConfig.demo) return
        val who = Store.owner; val r = quiet { Api.call<Mine>("GET", "/my-guides") } ?: return
        if (Store.owner != who) return
        var kept = saved.choices
        for (g in r.guides) if (g.city !in kept) {
            // Made on another phone: the choices are read back off the guide itself.
            kept = kept + (g.city to GuideChoices(photos = g.places.any { it.photoId != null }, intro = g.intro ?: "", sequence = g.places.map { it.key },
                lines = g.places.mapNotNull { p -> p.note?.let { p.key to it } }.toMap(), orders = g.places.mapNotNull { p -> p.order?.let { p.key to it } }.toMap()))
        }
        saved = saved.copy(out = r.guides.map { Out(it.city, it.country, it.slug, it.url, it.live, it.intro, it.places, it.opens, it.gets, it.saves, it.whole) }, choices = kept)
        tidy()
    }
    private suspend fun <T> quiet(f: suspend () -> T): T? = try { f() } catch (e: CancellationException) { throw e } catch (_: Exception) { null }

    sealed interface Sent { data class Ok(val url: String) : Sent; data object NeedsPro : Sent; data class Failed(val why: String) : Sent }
    @Serializable private data class Body(val city: String, val country: String?, val intro: String?, val live: Boolean, val places: List<GuidePlace>, val noShop: Boolean?)
    @Serializable private data class Made(val slug: String, val live: Boolean, val url: String, val whole: Boolean? = null)
    @Serializable private data class Refused(val error: String)

    suspend fun send(city: String, places: List<GuidePlace>, live: Boolean = true): Sent {
        val country = Store.visits.firstOrNull { it.place.cityKey == city }?.place?.country; val intro = choices(city).intro.trim()
        val body = Body(city, country?.takeIf { it.length == 2 } ?: out(city)?.country, intro.ifEmpty { null }?.take(240), live, places, if (Pro.notSold) true else null)
        val (status, said) = try { Api.sendReading("PUT", "/my-guides", Api.body(body)) } catch (e: CancellationException) { throw e } catch (_: Exception) { return Sent.Failed(L("No connection. Try again when you're back online.")) }
        if (status == 402) return Sent.NeedsPro
        val m = if (status in 200..299) runCatching { Api.json.decodeFromString<Made>(said) }.getOrNull() else null
        if (m == null) return Sent.Failed(runCatching { L(Api.json.decodeFromString<Refused>(said).error) }.getOrNull() ?: L("That didn't work. Try again."))
        val o = (out(city) ?: Out(city, country, m.slug, m.url, m.live)).copy(slug = m.slug, url = m.url, live = m.live, places = places, whole = m.whole, intro = intro.ifEmpty { null })
        saved = saved.copy(out = listOf(o) + saved.out.filter { it.slug != m.slug }); learn()
        return Sent.Ok(m.url)
    }
    private suspend fun drop(slug: String): Boolean {
        if ((quiet { Api.send("DELETE", "/my-guides/$slug") } ?: 500) >= 300) return false
        saved = saved.copy(out = saved.out.filter { it.slug != slug }); return true
    }
    suspend fun stop(city: String): Boolean {
        val o = out(city) ?: return true; if (o.places.isEmpty()) return true
        // Without Pro there's one city: stopping frees it for another. What you chose stays on this phone.
        return if (!Pro.works) drop(o.slug) else send(city, o.places, live = false) is Sent.Ok
    }

    // MARK: In step

    private fun learn() { val v = visits(); val k = saved.known + v.map { it.key } + v.flatMap { it.photoIds }; if (k != saved.known) saved = saved.copy(known = k) }
    private var tidying = false
    /** A visit deleted, turned to Just me, or with its photo taken off leaves the open page too. Offline, the next look does it. */
    suspend fun tidy() {
        if (tidying || Api.token == null || AppConfig.demo || saved.out.isEmpty()) return
        tidying = true
        try {
            for (o in saved.out) {
                val now = GuideDraft.trimmed(o.places, visits(), choices(o.city), saved.known)
                if (now == o.places) continue
                if (now.isEmpty()) drop(o.slug) else send(o.city, now, o.live)
            }
            learn()
        } finally { tidying = false }
    }
    private var soon: Job? = null
    /** Visits changed: a moment later, once, so an Undo in between costs nothing. */
    private fun visitsChanged() { if (saved.out.isEmpty()) return; soon?.cancel(); soon = Store.scope.launch { delay(6_000); tidy() } }
}
