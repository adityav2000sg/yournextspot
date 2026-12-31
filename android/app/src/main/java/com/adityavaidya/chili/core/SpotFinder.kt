package com.adityavaidya.chili.core

import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import okhttp3.OkHttpClient
import okhttp3.Request
import java.time.Instant
import java.util.concurrent.TimeUnit

/* What Chili reads out of a link, a caption or a screenshot (SpotWords.swift, ShareIn.swift), and Reels sent to @chili.app (ReelInbox.swift). */

/** POST /links/read: the server reads a TikTok or web page and pulls out what look like place names. */
@Serializable data class LinkRead(val kind: String? = null, val caption: String = "", val author: String? = null, val thumbnail: String? = null, val names: List<String> = emptyList(), val city: String? = null)

/** Something shared into Chili from another app: a TikTok, Instagram or any link, some text, or a screenshot. */
data class SharedThing(val id: String = java.util.UUID.randomUUID().toString(), val url: String? = null, val text: String? = null, val image: Uri? = null, /** A friend chosen in the phone's share row, by id. */ val to: String? = null,
    /** A Reel sent to @chili.app as a message: its id there, and the city its title names. */ val reel: String? = null, val city: String? = null)

object SpotFinder {
    /** "From TikTok", "From Instagram", "From eater.com", "From a screenshot". In English: it's kept with the spot. */
    fun source(url: String?, kind: String? = null, image: Boolean = false): String {
        if (kind == "tiktok") return "From TikTok"; if (kind == "instagram") return "From Instagram"
        val h = url?.let { Uri.parse(it).host?.lowercase() } ?: return if (image) "From a screenshot" else "From a note"
        return if ("tiktok" in h) "From TikTok" else if ("instagram" in h || h == "instagr.am") "From Instagram" else if ("google" in h || "goo.gl" in h) "From Google Maps" else if ("maps.apple" in h) "From Apple Maps" else "From " + h.replace("www.", "").removePrefix("m.")
    }
    /** A source as it's shown. */
    fun shown(s: String): String = when { s == "From a screenshot" -> L("From a screenshot"); s == "From a note" -> L("From a note"); s.startsWith("From ") -> L("From %@", s.drop(5)); else -> loc(s) }
    /** Instagram, Facebook and Threads don't let apps read their pages, so Chili never opens one: from there, it goes by the words that came with the link, a screenshot, or the name you type. */
    fun isMeta(u: String): Boolean { val h = Uri.parse(u).host?.lowercase() ?: ""; return listOf("instagram.com", "instagr.am", "ig.me", "facebook.com", "fb.com", "fb.watch", "fb.me", "threads.net", "threads.com").any { h == it || h.endsWith(".$it") } }

    /** Words a caption uses that are never a place's name. */
    private val stop = setOf("the", "a", "best", "top", "my", "new", "this", "food", "foodie", "eats", "date night", "must try", "hidden gem", "brunch", "coffee", "cafe", "café", "bar", "bars", "restaurant", "restaurants", "spot", "spots", "fyp", "foryou",
        "viral", "tiktok", "reels", "instagram", "menu", "open", "hours", "follow", "like", "share", "comment", "save", "link in bio", "delivery", "order", "book", "reservations", "today", "tonight", "welcome", "thank you", "thanks")
    private val emoji = Regex("[\\x{2190}-\\x{21FF}\\x{2300}-\\x{27BF}\\x{2B00}-\\x{2BFF}\\x{FE0F}\\x{1F000}-\\x{1FAFF}]"); private val edges = Regex("""^(?:(?![&'])[\p{P}\s])+|(?:(?![&'])[\p{P}\s])+$""")
    private fun tidy(s: String): String? {
        val t = s.replace(emoji, "").replace('#', ' ').replace('_', ' ').split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ").replace(edges, "")
        // A sentence isn't a name.
        return t.takeIf { it.length in 2..48 && it.any(Char::isLetter) && it.lowercase() !in stop && it.count { c -> c == ' ' } < 6 }
    }
    private val breaks = Regex("[\\n|•·,;!?()\\[\\]]"); private val afterAt = Regex("""(?:\bat|@)\s+((?:[A-Z0-9][\p{L}\p{N}_'&.-]*\s?){1,5})"""); private val handle = Regex("@([A-Za-z0-9_.]{3,30})")
    /** Likely place names in a caption or a page title, best first: after a pin, after "at", @handles, then short lines. */
    fun names(raw: String): List<String> {
        val out = ArrayList<String>(); fun add(s: String) { val t = tidy(s) ?: return; if (out.none { it.equals(t, ignoreCase = true) }) out.add(t) }
        raw.split("📍").drop(1).forEach { p -> add(p.split(breaks).first()) }
        afterAt.findAll(raw).forEach { add(it.groupValues[1]) }
        handle.findAll(raw).forEach { m -> var h = m.groupValues[1].replace('.', ' '); for (t in listOf(" sg", " ldn", " nyc", " official", " restaurant", " bar", " cafe")) if (h.lowercase().endsWith(t)) h = h.dropLast(t.length); add(h) }
        raw.split(breaks).forEach(::add)
        return out.take(6)
    }

    private val web by lazy { OkHttpClient.Builder().callTimeout(6, TimeUnit.SECONDS).build() }
    private val titles = listOf(Regex("""<meta[^>]+property="og:title"[^>]+content="([^"]+)"""", RegexOption.IGNORE_CASE), Regex("""<title>([^<]+)</title>""", RegexOption.IGNORE_CASE))
    /** When the server's reader can't help: the page's own title. */
    suspend fun pageTitle(u: String): String? {
        if (isMeta(u)) return null
        val html = withContext(Dispatchers.IO) { runCatching { web.newCall(Request.Builder().url(u).header("User-Agent", "Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko)").build()).execute().use { r -> val s = r.body.source(); s.request(300_000); s.buffer.snapshot(minOf(300_000L, s.buffer.size).toInt()).utf8() } }.getOrNull() } ?: return null
        var t = titles.firstNotNullOfOrNull { it.find(html)?.groupValues?.get(1) } ?: return null
        for (cut in listOf(" • Instagram", " | TikTok", " on Instagram", " - Google Maps", " | ")) t = t.substringBefore(cut)
        return t.replace("&amp;", "&").replace("&#39;", "'").replace("&quot;", "\"")
    }

    /** Where to look: the city the post names, else the city Home shows. */
    suspend fun centre(city: String?, map: AppleMapControl): Pair<Double, Double>? {
        if (!city.isNullOrEmpty()) map.geocode(city)?.let { return it.lat to it.lng }
        here()?.let { return it }
        return Store.cities.firstOrNull()?.let { it.lat to it.lng }
    }
    val online: Boolean get() = runCatching { val m = ChiliApp.instance.getSystemService(android.net.ConnectivityManager::class.java); m.getNetworkCapabilities(m.activeNetwork)?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true }.getOrDefault(true)
    /** Where the phone is now, when it's allowed to say (Here.shared.coordinate). */
    var here: suspend () -> Pair<Double, Double>? = { null }

    /** Up to three restaurants, cafés or bars on Apple Maps for the names, near the centre. Names that match well first. */
    suspend fun search(names: List<String>, near: Pair<Double, Double>?, map: AppleMapControl): List<Place> {
        var found = emptyList<Place>(); val r = near?.let { MapRegion(it.first, it.second, 0.27, 0.27) }
        for (n in names.take(4)) {
            val all = (map.search(n.take(80), r ?: PlaceSearch.fallback, if (r == null) 0.0 else 0.27) ?: emptyList()).map { Place.of(it) }; val (same, rest) = all.partition { SearchNames.sameName(it.name, n) }
            // The one that carries the name, then Apple's order.
            found = PlaceSearch.merged(found + same + rest.take(1)); if (found.size >= 3) break
        }
        return found.take(3)
    }
}

/** Which place a post is about. Instagram hands over the link and nothing else, so the first person types the name; the server keeps which place it was, and the next one who shares that post has it filled in. Only the id is used: Apple Maps says the rest. */
object LinkPlaces {
    suspend fun find(url: String, map: AppleMapControl): Place? {
        if (Api.token == null || AppConfig.demo) return null
        val r = try { withTimeoutOrNull(6000) { Api.call<JsonElement>("POST", "/links/place/find", buildJsonObject { put("url", url) }) } } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        val key = ((r as? JsonObject)?.get("place") as? JsonObject)?.get("key")?.let { (it as? JsonPrimitive)?.contentOrNull } ?: return null
        return if (key.startsWith("I")) map.lookup(key)?.let { Place.of(it) } else null
    }
    fun say(url: String?, p: Place) {
        if (url == null || Api.token == null || AppConfig.demo || !p.id.startsWith("I")) return
        Store.scope.launch { runCatching { Api.empty("POST", "/links/place", buildJsonObject { put("url", url); putJsonObject("place") { put("key", p.id); put("name", p.name); put("lat", p.lat); put("lng", p.lng) } }) } }
    }
}

/**
 * Instagram passes messages sent to @chili.app to Chili's server, which keeps the Reel until its place is picked. Each one opens the same sheet as a shared
 * link, once, by itself; after that it waits on its page. The server says whether any of it is switched on, and until it is nothing here shows.
 */
object ReelInbox {
    @Serializable data class Reel(val id: String, val names: List<String> = emptyList(), val city: String? = null, val link: String? = null, @Serializable(with = InstantSerializer::class) val createdAt: Instant)
    var on by mutableStateOf(false); private set
    var connected by mutableStateOf(false); private set
    var reels by mutableStateOf(listOf<Reel>()); private set
    var failed by mutableStateOf(false); private set
    /** Opens them on the share sheet (ShareIn.take). */
    var take: (List<SharedThing>) -> Unit = {}
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    suspend fun load() {
        if (Api.token == null || AppConfig.demo) return
        val who = Store.owner; val s = try { Api.call<JsonElement>("GET", "/instagram") as? JsonObject } catch (e: CancellationException) { throw e } catch (_: Exception) { null } ?: return
        if (Store.owner != who || Api.token == null) return
        fun yes(k: String) = (s[k] as? JsonPrimitive)?.booleanOrNull == true
        on = yes("on"); connected = yes("connected"); reels = (s["reels"] as? JsonArray)?.mapNotNull { runCatching { Api.json.decodeFromJsonElement(Reel.serializer(), it) }.getOrNull() } ?: emptyList()
        // Asked about once already: they don't open by themselves again.
        val asked = prefs.getStringSet("reels.asked", null) ?: emptySet(); val fresh = reels.filter { it.id !in asked }; if (fresh.isEmpty()) return
        prefs.edit().putStringSet("reels.asked", reels.map { it.id }.toSet()).apply()
        take(fresh.take(3).map(::thing))
    }
    fun thing(r: Reel) = SharedThing(url = r.link, text = r.names.takeIf { it.isNotEmpty() }?.joinToString("\n"), reel = r.id, city = r.city)
    /** Its place is picked, or it isn't wanted. */
    fun done(id: String) { reels = reels.filter { it.id != id }; if (Api.token != null && !AppConfig.demo) Store.scope.launch { runCatching { Api.empty("POST", "/instagram/reels/${Uri.encode(id)}/done") } } }
    /** The address that opens @chili.app's messages in Instagram, tied to this account. */
    suspend fun connect(): String? {
        failed = false
        val u = try { ((Api.call<JsonElement>("POST", "/instagram/link") as? JsonObject)?.get("url") as? JsonPrimitive)?.contentOrNull } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
        if (u?.startsWith("https://") == true) return u
        failed = true; return null
    }
    suspend fun disconnect() { failed = false; try { Api.empty("DELETE", "/instagram/link"); connected = false; reels = emptyList() } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true } }
    fun reset() { on = false; connected = false; reels = emptyList(); failed = false; prefs.edit().remove("reels.asked").apply() }
}
