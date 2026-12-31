package com.adityavaidya.chili.app.home

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer

// MARK: - Something good back on day one (FirstPicks.swift)
//
// No friends and no visits yet: one restaurant, one café and one bar near you, each with who vouches for it. The names
// come from GET /starter; each has to be a real place on Apple Maps. One nobody vouches for is never shown.

object FirstPicks {
    @Serializable data class Pick(val place: Place, val why: String) { val id: String get() = place.id }
    @Serializable private data class Kept(val day: String, val city: String, val lang: String, val picks: List<Pick>)

    var city by mutableStateOf(""); private set
    var picks by mutableStateOf(listOf<Pick>()); private set
    /** The load that counts. Signing out ends one still going. */
    private var run = 0
    private const val saved = "firstPicks"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    /** Sign-out: the next person gets their own. */
    fun reset() { run++; city = ""; picks = emptyList(); prefs.edit().remove(saved).apply() }

    /** Still worth offering: not been to, not saved. */
    fun open(): List<Pick> {
        val mine = (Store.visits.map { it.place } + Store.wantToGo).map { Outlet.key(it) }.toSet()
        return picks.filter { Outlet.key(it.place) !in mine && !ClosedPlaces.isClosed(it.place) }
    }

    @Serializable private data class Out(val places: List<Item> = emptyList()) {
        @Serializable data class Item(val name: String, val kind: String? = null, val why: String? = null, val by: String? = null)
    }

    suspend fun load() {
        if (Api.token == null && !AppConfig.demo) return
        val me = ++run
        if (AppConfig.demo) { city = DemoSpots.homeCity; picks = demo; return }
        val today = Visit.dayKey(java.time.Instant.now()); val lang = L10n.language
        val kept = runCatching { Api.json.decodeFromString(Kept.serializer(), prefs.getString(saved, null) ?: "") }.getOrNull()?.takeIf { it.day == today && it.lang == lang }
        fun show(k: Kept) { if (picks != k.picks) { city = k.city; picks = k.picks } }
        // Offline the city can't be named from where they are: today's are still today's.
        if (!Connectivity.online) { kept?.let(::show); return }
        val (name, at) = StarterModel.whereabouts()
        if (me != run || name.isEmpty()) return
        if (kept != null && kept.city == name) { show(kept); return }
        // Without knowing where the city is, a place of the same name on the other side of the world would do.
        val centre = at ?: Store.cities.firstOrNull { it.name == name }?.let { MapRegion(it.lat, it.lng, 0.1, 0.1) } ?: return
        if (!AppleSearch.ready) return
        val who = Store.owner
        val out = runCatching { Api.call<Out>("GET", "/starter", query = mapOf("city" to name), timeoutSeconds = 12) }.getOrNull() ?: return
        val mine = (Store.visits.map { it.place } + Store.wantToGo).map { Outlet.key(it) }.toSet()
        // A published list before "Popular on Chili", which is thin in a young city.
        val vouched = out.places.filter { !it.why.isNullOrEmpty() }
        val order = vouched.filter { it.by == "guide" } + vouched.filter { it.by != "guide" }
        suspend fun first(kind: Experience): Pick? {
            for (it in order.filter { (it.kind ?: "restaurant") == kind.raw }.take(4)) {
                val items = AppleSearch.search(it.name, centre, 0.22, food = false).orEmpty()
                val hit = items.take(5).firstOrNull { a -> SearchNames.sameName(a.name, it.name) || a.name.contains(it.name, ignoreCase = true) || it.name.contains(a.name, ignoreCase = true) } ?: continue
                val p = Place.of(hit).filed(kind)
                if (Outlet.key(p) in mine || metres(centre.lat, centre.lng, p.lat, p.lng) >= 40_000) continue
                return Pick(p, it.why ?: "")
            }
            return null
        }
        val found = coroutineScope {
            listOf(Experience.Restaurant, Experience.Coffee, Experience.Bar).map { async { first(it) } }.map { it.await() }.filterNotNull()
        }
        if (me != run || Store.owner != who || found.isEmpty()) return
        city = name; picks = found
        prefs.edit().putString(saved, Api.json.encodeToString(Kept.serializer(), Kept(today, name, lang, found))).apply()
    }

    /** Made up for the demo. */
    private val demo: List<Pick> get() =
        listOf("odette" to "Asia's 50 Best Restaurants 2026", "chye-seng" to "Singapore's best coffee 2026", "tippling" to "Asia's 50 Best Bars 2026")
            .map { Pick(DemoSpots.place(it.first), it.second) }
}

/** Home, for someone just starting with nobody on Chili yet. */
@Composable
fun FirstPicksShelf(modifier: Modifier = Modifier) {
    val open = FirstPicks.open()
    val pages = LocalPages.current
    // Again after signing in, back online, or with a new city.
    LaunchedEffect(Store.city.id, Session.user?.id, Connectivity.online, AppleSearch.ready) { if (Store.friends.isEmpty()) FirstPicks.load() }
    if (Store.friends.isNotEmpty() || open.isEmpty()) return
    Column(modifier.padding(horizontal = Theme.margin.dp)) {
        Text(L("Good places to start in %@", locCity(FirstPicks.city)), Modifier.padding(bottom = 8.dp).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        open.forEachIndexed { i, p ->
            if (i > 0) Hairline()
            Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(p.place)) }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                PlaceThumb(p.place, Modifier.size(64.dp), side = 64.dp, cornerRadius = 16f)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(p.place.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                    Text(p.why, style = Typo.secondary, color = Ember.ink2)
                }
                EmberChevron()
            }
        }
    }
}
