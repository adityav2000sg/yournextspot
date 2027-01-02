package com.adityavaidya.chili.app.trips

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Account
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.FirstName
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.HereCity
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.PlaceDTO
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.metres
import com.adityavaidya.chili.core.of
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.TitleLine
import com.adityavaidya.chili.kit.FaceStack
import com.adityavaidya.chili.kit.GlassButton
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.IconCircleLabel
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Leave
import com.adityavaidya.chili.kit.Lined
import com.adityavaidya.chili.kit.MenuItem
import com.adityavaidya.chili.kit.PullToRefresh
import com.adityavaidya.chili.kit.Spinner
import com.adityavaidya.chili.kit.TapMenu
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.words
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.io.File
import java.time.Instant

/** A friend and what they said of a place (Social.Person, Social.CityPlace). */
@Serializable
data class CityFriend(val id: String, val name: String, val avatarVersion: Long? = null, val verdict: Int? = null) {
    val friend: Friend get() = Friend(id, name, avatarVersion)
    val first: String get() = FirstName.of(name)
    val rating: Rating? get() = Rating.entries.firstOrNull { it.raw == verdict }
}
@Serializable
data class CityPlace(val place: PlaceDTO, val friends: List<CityFriend> = emptyList(), val best: Int = 0, val note: String? = null) { val id: String get() = place.applePlaceId ?: place.key }

/** A city they saved: friends' spots, the hit list and the big lists there, kept on the phone (TripPlan.swift). */
@Serializable
data class TripPlan(
    val city: HereCity, val friendCount: Int = 0, val friends: List<CityPlace> = emptyList(), val guides: List<Guide> = emptyList(),
    @Serializable(with = InstantSerializer::class) val fetched: Instant? = null,
) {
    @Serializable data class Guide(val name: String, val kind: String? = null, val line: String? = null, val source: String? = null, val url: String? = null)
    val id: String get() = id(city.name, city.country)
    /** Under its city in the list. */
    val line: String get() = if (friends.isNotEmpty()) L("%lld spots friends love", friends.size) else if (guides.isEmpty()) L("Your hit list there") else L("%lld from the big lists", guides.size)
    companion object { fun id(name: String, country: String) = "${name.lowercase()}|${country.lowercase()}" }
}

object TripPlans {
    /** Newest first. */
    var plans by mutableStateOf<List<TripPlan>>(emptyList()); private set
    var loading by mutableStateOf<Set<String>>(emptySet()); private set
    var failed by mutableStateOf<Set<String>>(emptySet()); private set
    private val file get() = File(ChiliApp.instance.filesDir, "trip-plans.json")
    private fun parked(id: String) = File(ChiliApp.instance.filesDir, "trip-plans-parked-${id.filter { it.isLetterOrDigit() }.take(64)}.json")
    private fun read(f: File) = runCatching { Api.json.decodeFromString<List<TripPlan>>(f.readText()) }.getOrNull()

    fun start() {
        if (!AppConfig.demo) read(file)?.let { plans = it }
        // Sign-out: these were the last person's trips and friends. Put aside for them, and back when they sign in again.
        Account.onWipe { who -> if (plans.isNotEmpty() && who != null) file.copyTo(parked(who), overwrite = true); plans = emptyList(); loading = emptySet(); failed = emptySet(); file.delete() }
        Account.onBack { who -> read(parked(who))?.let { p -> parked(who).delete(); plans = plans + p.filter { x -> plans.none { it.id == x.id } }; save() } }
    }
    private fun save() { if (!AppConfig.demo) runCatching { val t = File(file.path + ".tmp"); t.writeText(Api.json.encodeToString(plans)); t.renameTo(file) } }
    fun plan(id: String): TripPlan? = plans.firstOrNull { it.id == id }
    fun add(c: HereCity): String { val p = plan(TripPlan.id(c.name, c.country)) ?: TripPlan(c); plans = listOf(p) + plans.filter { it.id != p.id }; save(); return p.id }
    fun remove(id: String) { plans = plans.filter { it.id != id }; save() }
    private fun put(id: String, f: (TripPlan) -> TripPlan) { plans = plans.map { if (it.id == id) f(it) else it }; save() }

    @Serializable private data class Full(val friendCount: Int = 0, val friends: List<CityPlace> = emptyList(), val guides: List<TripPlan.Guide> = emptyList())
    @Serializable private data class City(val city: String = "", val friends: Int = 0, val places: List<CityPlace> = emptyList())
    /** Brings it up to date, at most every ten minutes. Without a connection, what was saved stays. */
    suspend fun refresh(id: String, force: Boolean = false) {
        val p = plan(id) ?: return
        if (id in loading || (!force && p.fetched?.isAfter(Instant.now().minusSeconds(600)) == true)) return
        if (AppConfig.demo) {
            val here = Store.friendVisits.filter { it.place.cityKey.equals(p.city.name, true) && it.rating.raw >= 4 }
            val spots = here.distinctBy { it.place.id }.map { v -> CityPlace(PlaceDTO.of(v.place), listOf(CityFriend(v.friend.id, v.friend.name, v.friend.avatarVersion, v.rating.raw)), v.rating.raw, v.note.ifEmpty { null }) }
            put(id) { it.copy(friends = spots, friendCount = here.map { v -> v.friend.id }.toSet().size, fetched = Instant.now()) }
            return
        }
        if (Api.token == null) return
        loading = loading + id
        try {
            val who = Store.owner; val q = buildMap { put("city", p.city.name); if (p.city.country.isNotEmpty()) put("country", p.city.country) }
            suspend fun <T> quiet(f: suspend () -> T): T? = try { f() } catch (e: CancellationException) { throw e } catch (e: Exception) { null }
            val r = quiet { Api.call<Full>("GET", "/trip", query = q) } ?: quiet { Api.call<City>("GET", "/friends/city", query = q) }?.let { Full(it.friends, it.places, p.guides) }
            if (r == null) { failed = failed + id; return }
            if (Store.owner != who || Api.token == null) return
            put(id) { it.copy(friends = r.friends, friendCount = r.friendCount, guides = r.guides, fetched = Instant.now()) }
            failed = failed - id
        } finally { loading = loading - id }
    }
    /** Friends' places there as a list of yours (Social.saveTrip). */
    fun saveAsList(p: TripPlan) {
        val places = p.friends.map { it.place.place }; if (places.isEmpty()) return
        val name = "${p.city.name}, from friends"
        Store.undoable(L("Saved %lld spots to %@", places.size, name)) {
            if (Store.lists.none { it.name == name }) Store.addList(name, "✨", places.first())
            for (x in places) Store.lists.firstOrNull { it.name == name }?.let { l -> if (l.places.none { it.id == x.id }) Store.toggle(x, l) }
        }
    }
}

@Composable
fun TripPlanView(id: String) {
    val pages = LocalPages.current; val context = LocalContext.current; val scope = rememberCoroutineScope(); val map = remember { AppleMapControl() }
    var finding by remember { mutableStateOf<String?>(null) }; var allGuides by remember { mutableStateOf(false) }; var allFriends by remember { mutableStateOf(false) }
    LaunchedEffect(id) { TripPlans.refresh(id) }
    /** The lists give a name and who vouched for it: tapping finds the place itself on Apple Maps. */
    fun find(g: TripPlan.Guide, c: HereCity) {
        if (finding != null) return
        finding = g.name
        scope.launch {
            val a = map.search("${g.name} ${c.name}", MapRegion(c.lat, c.lng, 0.45, 0.45), 0.45, food = false)?.firstOrNull(); finding = null
            if (a != null) { val e = Experience.entries.firstOrNull { it.raw == g.kind }; pages.push(Route.Place(Place.of(a).let { if (e != null) it.copy(experience = e) else it })) }
            else if (g.url?.startsWith("http") == true) Leave.web(context, g.url)
            else Store.banner = L("Couldn't find %@ on the map. Try again with a connection.", g.name)
        }
    }
    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar("") { TapMenu(listOf(MenuItem(L("Remove trip"), "trash", destructive = true) { TripPlans.remove(id); pages.pop() }), L("More")) { IconCircleLabel("ellipsis", 44.dp) } }
        val p = TripPlans.plan(id) ?: return@Column
        // Apple's places are asked for through Apple's map, so there is one on the page.
        PullToRefresh({ TripPlans.refresh(id, force = true) }, Modifier.weight(1f)) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = underTabs), Arrangement.spacedBy(32.dp)) {
                val hits = Store.wantToGo.filter { it.cityKey.equals(p.city.name, true) || it.city.equals(p.city.name, true) || (it.lat != 0.0 && metres(it.lat, it.lng, p.city.lat, p.city.lng) < 25_000) }
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(p.city.label, style = TypoStep.Large.style, color = Ember.ink)
                    // Not before it's been looked up: "none" turning into "4" reads as a mistake.
                    if (p.friendCount > 0 || p.fetched != null) Text(if (p.friendCount > 0) L("%lld friends have favourites here.", p.friendCount) else L("None of your friends have a favourite here yet."), style = Typo.body, color = Ember.ink2)
                    if (id in TripPlans.failed) Text(if (p.fetched == null) L("No connection. We'll fill this in when you're back online.") else L("No connection. Showing what's saved on your phone."), style = Typo.secondary, color = Ember.kicker)
                }
                if (p.guides.isNotEmpty()) AppleMap(emptyList(), com.adityavaidya.chili.kit.LocalDark.current, Modifier.size(1.dp), map, still = true)
                if (id in TripPlans.loading && p.fetched == null) Box(Modifier.fillMaxWidth().padding(vertical = 24.dp), Alignment.Center) { Spinner() }
                if (p.friends.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    TitleLine(L("Friends love"), "${p.friends.size}")
                    RowsOf(p.friends.take(if (allFriends) p.friends.size else 6)) { c ->
                        PlaceRow(c.place.place, c.place.place.subtitle) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                FaceStack(c.friends.map { it.friend }, 22.dp)
                                Text(if (c.friends.size == 1) L("%@: %@", c.friends[0].first, (c.friends[0].rating ?: Rating.GoBack).word) else L("%lld friends love it", c.friends.size), style = Typo.caption, color = Ember.kicker)
                            }
                        }
                    }
                    if (p.friends.size > 6 && !allFriends) SeeAll(p.friends.size) { allFriends = true }
                    GlassButton(L("Save them as a list"), Modifier.padding(top = 12.dp), icon = "bookmark", height = 52.dp, wide = true) { TripPlans.saveAsList(p) }
                }
                if (hits.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { TitleLine(L("On your hit list"), "${hits.size}"); RowsOf(hits) { PlaceRow(it, it.subtitle) } }
                if (p.guides.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    TitleLine(L("From the big lists"), "${p.guides.size}")
                    RowsOf(p.guides.take(if (allGuides) p.guides.size else 8)) { g ->
                        Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                            Box(Modifier.weight(1f).rowPress { find(g, p.city) }) { TwoLines(g.name, listOfNotNull(g.source, g.line).joinToString(", ")) }
                            if (finding == g.name) Spinner() else if (g.url?.startsWith("http") == true) IconCircle("doc.text", L("Read about %@", g.name), size = 44.dp) { Leave.web(context, g.url) }
                        }
                    }
                    if (p.guides.size > 8 && !allGuides) SeeAll(p.guides.size) { allGuides = true }
                }
                if (p.friends.isEmpty() && hits.isEmpty() && p.guides.isEmpty() && p.fetched != null) Text(L("Nothing here yet. Save spots to your hit list as you hear about them and they'll show up on this page."), style = Typo.body, color = Ember.ink2)
            }
        }
    }
}
/** A line between two rows, from where the words start (EmberRowGroup). */
@Composable
private fun <T> RowsOf(all: List<T>, row: @Composable (T) -> Unit) = Column { all.forEachIndexed { i, x -> Lined(below = i < all.size - 1) { row(x) } } }
@Composable
internal fun SeeAll(n: Int, weight: FontWeight = FontWeight.SemiBold, go: () -> Unit) = Box(Modifier.fillMaxWidth().rowPress { go() }.heightIn(min = 48.dp), Alignment.CenterStart) { Text(L("See all %lld", n), style = Typo.body.copy(fontWeight = weight), color = Ember.link) }
/** The row every other list of spots uses: 56 picture, name, one line, chevron, and a line from where the words start. */
@Composable
private fun PlaceRow(p: Place, sub: String, extra: @Composable () -> Unit = {}) {
    val pages = LocalPages.current
    Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(p)) }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(p, Modifier.size(56.dp), side = 56.dp, cornerRadius = 16f)
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(p.name, style = TypoStep.Group.style, color = Ember.ink); Text(sub, style = Typo.subheadline, color = Ember.ink2); extra() }
        EmberChevron()
    }
}
