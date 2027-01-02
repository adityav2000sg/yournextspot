package com.adityavaidya.chili.app.spots

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.nav.HideTabBar
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.app.place.PlaceDoors
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DateStyle
import java.util.Locale

/**
 * The master list: every spot you've been (one row each), or every visit you've logged, day by day. Kind pills,
 * search, and one Filter sheet for everything else (sort, group, country, verdict, when, vibes, who with, and more).
 * A copy of MySpots.swift.
 */
enum class SpotsMode(val raw: String) { Spots("Spots"), Visits("Visits") }

/** Spots broken down by one thing at a time, each section with its count. */
enum class GroupBy {
    None, Verdict, Kind, City, Area, Cuisine, Month;
    val title: String get() = when (this) {
        None -> L("No groups"); Verdict -> L("Verdict"); Kind -> L("Restaurant, café, bar"); City -> L("City")
        Area -> L("Area"); Cuisine -> L("Cuisine"); Month -> L("Month you last went")
    }
}

enum class SpotsOrder {
    Ranked, Recent, Most, Name;
    val title: String get() = when (this) { Ranked -> L("Your ranking"); Recent -> L("Most recent"); Most -> L("Most visited"); Name -> L("A to Z") }
}

enum class VisitOrder {
    Recent, Oldest, Best;
    val title: String get() = when (this) { Recent -> L("Newest first"); Oldest -> L("Oldest first"); Best -> L("Best verdict first") }
}

/** Where Passport sends you into your spots: a kind, a city or an area. */
data class SpotsScope(val kind: Experience? = null, val city: String? = null, val area: String? = null, val areaCity: String? = null, val with: Set<String> = emptySet(), val year: Int? = null, /** January is 1. */ val month: Int? = null,
    /** 0 is Monday. */ val days: Set<Int> = emptySet(), /** Its place in Facts.timeNames. */ val time: Int? = null, val ratings: Set<Rating> = emptySet(),
    /** A word you gave them: "Date night", "Loud". */ val vibes: Set<String> = emptySet(), /** A section for each area. */ val byArea: Boolean = false)

/** Your spots from Passport: one kind, city, area or cuisine. Push SpotsIn(SpotsScope(city = key)). */
data class SpotsIn(val scope: SpotsScope, val cuisine: String? = null) : com.adityavaidya.chili.kit.nav.Page

/** The visits a number counted: the same scope, opened on visits. */
data class VisitsOf(val scope: SpotsScope) : com.adityavaidya.chili.kit.nav.Page

object SpotsPages {
    fun register() {
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.Spots> { MySpotsView() }
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.Visits> { MySpotsView(startMode = SpotsMode.Visits) }
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.Ranking> { MySpotsView(startOrder = SpotsOrder.Ranked, startKind = it.kind) }
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.ListOf> { ListDetailView(it.id) }
        com.adityavaidya.chili.kit.nav.Destinations.show<ListWhereNow> { ListDetailView(it.id, whereNow = true) }
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.VisitsWith> { MySpotsView(startMode = SpotsMode.Visits, startKind = it.kind, scope = SpotsScope(with = setOf(it.name))) }
        com.adityavaidya.chili.kit.nav.Destinations.show<Route.VisitsIn> { MySpotsView(startMode = SpotsMode.Visits, scope = SpotsScope(year = it.year)) }
        com.adityavaidya.chili.kit.nav.Destinations.show<VisitsOf> { MySpotsView(startMode = SpotsMode.Visits, startKind = it.scope.kind, scope = it.scope) }
        com.adityavaidya.chili.kit.nav.Destinations.show<SpotsIn> { MySpotsView(startKind = it.scope.kind, scope = it.scope, cuisine = it.cuisine) }
    }
}

/** What the pages around this one plug in: Pro's limit on filters lives with the Pro screens. */
object SpotsDoors {
    /** True when more than one filter at a time is allowed (Pro, or an early account). */
    var filtersOpen: () -> Boolean = { true }
    /** Shows the Pro screen from the filter sheet; `done` runs when it closes. */
    var askPro: (done: () -> Unit) -> Unit = { it() }
}

/** The occasion words the log offers (VibeWords.occasionWords), and the older ones still counted. */
internal object Occasions {
    val words = listOf("Date night", "With friends", "With family", "Solo", "Work", "Celebration")
    private val old = setOf("Work meal")
    fun own(): List<String> = com.adityavaidya.chili.ChiliApp.instance.getSharedPreferences("chili.defaults", 0).getString("log.ownOccasions", null)?.split("\u001F")?.filter { it.isNotEmpty() } ?: emptyList()
    fun isOccasion(w: String) = w in words || w in old || w in own()
}

data class SpotRow(val id: String, val place: Place, val rating: Rating, val visits: Int, val last: java.time.Instant)

object SpotsText {
    private fun day(i: java.time.Instant): LocalDate = i.atZone(ZoneId.systemDefault()).toLocalDate()
    private val locale get() = Locale.forLanguageTag(L10n.language)

    /** "Last 12 Nov", with the year only when it isn't this one. */
    fun lastLine(d: java.time.Instant) = L("Last %@", shortDay(d))
    /** "12 Nov", with the year only when it isn't this one. */
    fun shortDay(i: java.time.Instant): String {
        val d = day(i)
        return d.format(DateTimeFormatter.ofPattern(if (d.year == LocalDate.now().year) "d MMM" else "d MMM yyyy", locale))
    }
    /** A city as it's shown: its name in your language ("Singapur"), or "Elsewhere". */
    fun cityShown(key: String) = locCity(key)

    fun dayTitle(d: LocalDate): String {
        val today = LocalDate.now()
        if (d == today) return L("Today")
        if (d == today.minusDays(1)) return L("Yesterday")
        return d.format(DateTimeFormatter.ofPattern(if (d.year == today.year) "EEEE d MMMM" else "EEE d MMMM yyyy", locale))
    }

    /** "Best for date night", "Best with friends", "Best solo". */
    fun bestFor(word: String): String {
        when (word) {
            "Date night" -> return L("Best for date night")
            "With friends" -> return L("Best with friends")
            "With family" -> return L("Best with family")
            "Work" -> return L("Best for work")
            "Work meal" -> return L("Best for work meal")
        }
        val first = word.split(" ").firstOrNull() ?: ""
        val shouted = first.length > 1 && first == first.uppercase()
        val w = if (shouted) word else word.take(1).lowercase() + word.drop(1)
        if (w.startsWith("with ")) return L("Best %@", w)
        if (w == "solo") return L("Best solo")
        if (w == "celebration") return L("Best for a celebration")
        return L("Best for %@", w)
    }

    /** "Dinner in Keong Saik". */
    fun momentLine(v: Visit): String {
        val m = loc(v.moment); val at = v.place.area.ifEmpty { v.place.city }
        if (m.isEmpty() || at.isEmpty()) return m + at
        return L("moment.where", m, at)
    }

    fun monthYear(i: java.time.Instant): String {
        val d = day(i)
        return d.month.getDisplayName(DateStyle.FULL_STANDALONE, locale).replaceFirstChar { it.titlecase(locale) } + " " + d.year
    }
}

private fun kindLine(p: Place): String = listOfNotNull(loc(p.experience.single), p.realCuisine?.let(::loc)?.takeIf { it != loc(p.experience.single) },
    p.area.ifEmpty { null }).joinToString(", ")

@Composable
fun MySpotsView(
    startMode: SpotsMode = SpotsMode.Spots, startOrder: SpotsOrder = SpotsOrder.Recent, startKind: Experience? = null,
    scope: SpotsScope? = null, cuisine: String? = null,
) {
    val pages = LocalPages.current
    val context = LocalContext.current
    var mode by rememberSaveable { mutableStateOf(startMode) }
    var kind by remember { mutableStateOf(startKind) }
    var order by rememberSaveable { mutableStateOf(startOrder) }
    var visitOrder by rememberSaveable { mutableStateOf(VisitOrder.Recent) }
    val opened = remember {
        SpotFilter(city = scope?.city, area = scope?.area, areaCity = scope?.areaCity, with = scope?.with ?: emptySet(), onlyYear = scope?.year, onlyMonth = scope?.month, onlyDays = scope?.days ?: emptySet(), onlyTime = scope?.time, ratings = scope?.ratings ?: emptySet(), vibes = scope?.vibes ?: emptySet(), cuisines = cuisine?.let { setOf(it) } ?: emptySet())
    }
    var filter by remember { mutableStateOf(opened) }
    val openedWith = remember { opened.kinds }
    var filtering by remember { mutableStateOf(false) }
    var query by rememberSaveable { mutableStateOf("") }
    var adding by remember { mutableStateOf(false) }
    var group by rememberSaveable { mutableStateOf(if (scope?.byArea == true) GroupBy.Area else GroupBy.None) }
    var searching by remember { mutableStateOf(false) }
    var occasion by rememberSaveable { mutableStateOf<String?>(null) }
    var countryPick by rememberSaveable { mutableStateOf<String?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var ticked by remember { mutableStateOf(setOf<String>()) }
    var moving by remember { mutableStateOf(false) }
    if (selecting) HideTabBar()

    val visitsAll = Store.visits
    fun verdictOf(v: Visit): Rating = if (mode == SpotsMode.Spots) Store.verdict(v.place) ?: v.rating else v.rating

    // Visits that pass the pills, the filter sheet and the search.
    fun matching(): List<Visit> {
        val q = query.trim()
        val counts = HashMap<String, Int>()
        for (v in visitsAll) counts.merge(Outlet.key(v.place), 1, Int::plus)
        val pool = visitsAll.filter { v -> (kind == null || v.place.experience == kind) && filter.admits(v, verdictOf(v), counts[Outlet.key(v.place)] ?: 1) }
        return HistorySearch.matching(q, pool, Store.friends.associate { it.id to it.name })
    }

    // One row per spot: its verdict, every visit counted, and the outlet you went to last.
    fun rows(visits: List<Visit>): List<SpotRow> {
        val byKey = LinkedHashMap<String, SpotRow>()
        for (v in visits.sortedWith { a, b -> if (Facts.newer(a, b)) -1 else if (Facts.newer(b, a)) 1 else 0 }) {
            val k = Outlet.key(v.place)
            val r = byKey[k]
            byKey[k] = r?.copy(visits = r.visits + 1) ?: SpotRow(k, v.place, Store.verdict(v.place) ?: v.rating, 1, v.visitDate)
        }
        val named = Comparator<SpotRow> { a, b -> val c = a.place.name.compareTo(b.place.name, true); if (c != 0) c else a.id.compareTo(b.id) }
        val list = byKey.values.toList()
        return when (order) {
            SpotsOrder.Ranked -> {
                // One kind reads exactly as its list; All goes by verdict first, then each list's own order.
                val pos = HashMap<String, Int>()
                val k = kind
                if (k != null) Store.ranked(k).forEachIndexed { i, p -> pos[Outlet.key(p)] = i } else Store.rankedOverall.forEachIndexed { i, r -> pos[r.key] = i }
                list.sortedWith { a, b ->
                    if (k == null && a.rating != b.rating) b.rating.raw.compareTo(a.rating.raw)
                    else { val pa = pos[a.id] ?: Int.MAX_VALUE; val pb = pos[b.id] ?: Int.MAX_VALUE; if (pa != pb) pa.compareTo(pb) else named.compare(a, b) }
                }
            }
            SpotsOrder.Recent -> list.sortedWith(compareByDescending<SpotRow> { it.last }.then(named))
            SpotsOrder.Most -> list.sortedWith(compareByDescending<SpotRow> { it.visits }.thenByDescending { it.last }.then(named))
            SpotsOrder.Name -> list.sortedWith(named)
        }
    }

    val kinds = Experience.entries.filter { e -> visitsAll.any { it.place.experience == e } }

    // Occasions you've tagged on spots of the kind showing, each with those spots (by brand).
    val occasionsHere: List<Pair<String, Set<String>>> = run {
        val spots = HashMap<String, MutableSet<String>>()
        for (v in visitsAll) if (kind == null || v.place.experience == kind) for (w in v.vibes) if (Occasions.isOccasion(w)) spots.getOrPut(w) { mutableSetOf() } += Outlet.key(v.place)
        val own = spots.keys.filter { it !in Occasions.words }.sorted()
        (Occasions.words + own).mapNotNull { w -> spots[w]?.let { w to it } }
    }
    // The occasion cutting the ranking, if it still has spots of this kind. Only the ranking is cut.
    val picked = if (mode == SpotsMode.Spots && order == SpotsOrder.Ranked && occasion != null) occasionsHere.firstOrNull { it.first == occasion } else null

    // The country the ranking shows. A ranking is per country, so with spots in several it opens on where you are.
    val country: String? = run {
        if (mode != SpotsMode.Spots || order != SpotsOrder.Ranked || filter.city != null || filter.area != null) return@run null
        val all = Store.rankedCountries(kind)
        if (all.size <= 1 || countryPick == "") return@run null
        countryPick?.let { if (it in all) return@run it }
        val here = visitsAll.firstOrNull { it.place.cityKey == Store.city.id }?.let { Store.countryKey(it.place) }
        here?.takeIf { it in all } ?: all[0]
    }

    val bestTitle = if (order == SpotsOrder.Ranked) when (kind) {
        Experience.Restaurant -> L("Best restaurants"); Experience.Coffee -> L("Best cafés"); Experience.Bar -> L("Best bars"); null -> null
    } else null
    val heading = if (mode == SpotsMode.Spots) picked?.let { SpotsText.bestFor(it.first) } ?: bestTitle ?: L("Your spots") else L("Your visits")

    fun summary(n: Int, spots: Int = 0): String {
        // "13 visits to 12 spots": what the two sides of the switch are.
        if (mode == SpotsMode.Visits) return if (n > 1 && spots > 1) L("%lld visits to %lld spots", n, spots) else L("%lld visits", n)
        return country?.let { L("%lld spots in %@", n, Store.countryName(it)) } ?: L("%lld spots", n)
    }

    // Select mode
    fun toggle(id: String) { ticked = if (id in ticked) ticked - id else ticked + id }
    fun endSelecting() { selecting = false; ticked = emptySet() }
    fun pickedVisits(): List<Visit> =
        if (mode == SpotsMode.Visits) visitsAll.filter { it.id in ticked } else visitsAll.filter { Outlet.key(it.place) in ticked }
    fun pickedPlaces(): List<Place> { val seen = HashSet<String>(); return pickedVisits().mapNotNull { if (seen.add(Outlet.key(it.place))) it.place else null } }
    fun addPicked(id: String, name: String) {
        val places = pickedPlaces()
        if (places.isEmpty()) return
        Store.undoable(if (places.size == 1) L("Added %@ to %@", places[0].name, name) else L("Added %lld spots to %@", places.size, name)) {
            for (p in places) Store.set(p, id, true)
        }
        endSelecting()
    }
    // Ticked visits go, or every visit to the ticked spots. One Undo brings them all back.
    fun deletePicked() {
        val gone = pickedVisits()
        if (gone.isEmpty()) return
        val spots = gone.map { Outlet.key(it.place) }.toSet().size
        val place = gone[0].place.name
        val text = if (mode == SpotsMode.Visits) {
            if (gone.size == 1) L("Deleted your visit to %@", place) else L("Deleted %lld visits", gone.size)
        } else if (spots == 1) {
            if (gone.size > 1) L("Deleted %@ and its %lld visits", place, gone.size) else L("Deleted %@", place)
        } else {
            val deleted = L("Deleted %lld spots", spots)
            if (gone.size > spots) L("%@ and their %lld visits", deleted, gone.size) else deleted
        }
        Store.undoable(text) { for (v in gone) Store.deleteVisit(v) }
        endSelecting()
    }

    val visits = matching(); val filtersOn = filter.count + (if (picked == null) 0 else 1)
    val numbered = order == SpotsOrder.Ranked && filter.isEmpty && query.isEmpty()

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(heading, center = {
            // "Best restaurants" in large text gets a little smaller instead of losing its end.
            FitText(heading, Typo.headline.copy(fontWeight = FontWeight.SemiBold), Modifier.semantics { heading() }, Ember.ink, minScale = 0.77f)
        }) {
            if (selecting) {
                Text(L("Done"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink,
                    modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().pressable { endSelecting() }.padding(horizontal = 8.dp))
            } else {
                Text(L("Select"), style = Typo.body, color = Ember.ink,
                    modifier = Modifier.alpha(if (visitsAll.isEmpty()) 0.45f else 1f).heightIn(min = 44.dp).wrapContentHeight().pressable(enabled = visitsAll.isNotEmpty()) { selecting = true }.padding(horizontal = 8.dp))
            }
        }
        Box(Modifier.weight(1f)) {
            PullToRefresh({ Store.refresh() }) {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 32.dp)) {
                    // Nothing yet: nothing to search, sort or count.
                    if (visitsAll.isNotEmpty()) item("search") {
                        SpotsSearchField(query, { query = it }, mode, onFocus = { searching = it })
                        Spacer(Modifier.height(16.dp))
                    }
                    if (kinds.size > 1) item("pills") {
                        Flow(Modifier.fillMaxWidth(), spacing = 8.dp) {
                            Chip(L("All"), selected = kind == null, modifier = Modifier.semantics { selected = kind == null }) { kind = null }
                            for (e in kinds) Chip(e.title, selected = kind == e, modifier = Modifier.semantics { selected = kind == e }) { kind = if (kind == e) null else e }
                        }
                        Spacer(Modifier.height(16.dp))
                    }
                    if (!filter.isEmpty || picked != null) item("chips") {
                        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                            picked?.let { OnChip(loc(it.first)) { occasion = null } }
                            for (c in filter.chips) OnChip(c.label) { filter = filter.remove(c.id) }
                            Text(L("Clear all"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.link,
                                modifier = Modifier.heightIn(min = 34.dp).wrapContentHeight().pressable { Haptics.play(context, Feel.Selection); filter = SpotFilter(); occasion = null }.padding(horizontal = 8.dp))
                        }
                        Spacer(Modifier.height(16.dp))
                    }
                    if (mode == SpotsMode.Spots) {
                        val cut = picked
                        val list = rows(visits).filter { r -> (cut?.second?.contains(r.id) ?: true) && (country == null || Store.countryKey(r.place) == country) }
                        if (visitsAll.isNotEmpty()) item("header") { Header(summary(list.size), mode, filtersOn, { Haptics.play(context, Feel.Light); filtering = true }) { mode = it; ticked = emptySet() }; Spacer(Modifier.height(16.dp)) }
                        if (cut != null) item("cut-${cut.first}") {
                            Text(SpotsText.bestFor(cut.first), style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                            Spacer(Modifier.height(16.dp))
                        }
                        if (list.isEmpty()) item("empty") { Empty(query, filter, { adding = true }, { query = "" }) }
                        else if (group == GroupBy.None) spotList(list, numbered, selecting, ticked, ::toggle) { pages.push(Route.Place(it)) }
                        else for (s in sections(list, group)) {
                            item("g-${s.first}") {
                                Row(Modifier.fillMaxWidth().padding(top = 8.dp, bottom = 4.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(s.first, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.weight(1f))
                                    Text(L("%lld spots", s.second.size), style = Typo.secondary, color = Ember.ink2)
                                }
                            }
                            spotList(s.second, numbered, selecting, ticked, ::toggle, key = s.first) { pages.push(Route.Place(it)) }
                            item("gap-${s.first}") { Spacer(Modifier.height(16.dp)) }
                        }
                    } else {
                        if (visitsAll.isNotEmpty()) item("header") { Header(summary(visits.size, visits.map { Outlet.key(it.place) }.toSet().size), mode, filtersOn, { Haptics.play(context, Feel.Light); filtering = true }) { mode = it; ticked = emptySet() }; Spacer(Modifier.height(16.dp)) }
                        if (visits.isEmpty()) item("empty") { Empty(query, filter, { adding = true }, { query = "" }) }
                        else visitList(visits, visitOrder, selecting, ticked, ::toggle) { pages.push(com.adityavaidya.chili.app.log.VisitRoute(it.id)) }
                    }
                }
            }
        }
        AnimatedVisibility(selecting, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            SelectBar(ticked.size, if (mode == SpotsMode.Spots) "spots" else "visits", L("Add to list"), onMove = { moving = true }, onDelete = ::deletePicked)
        }
    }

    // Out here, where it outlives the empty page: the first log ends that one.
    com.adityavaidya.chili.app.search.SearchAddCover(adding, { adding = false })
    if (moving) {
        val n = pickedPlaces().size
        ListPickerSheet(L("Add %lld spots to…", n), onDismiss = { moving = false }) { id, name -> addPicked(id, name) }
    }
    if (filtering) {
        SpotFilterSheet(
            filter = filter, onFilter = { filter = it }, openedWith = openedWith,
            visits = visitsAll.filter { kind == null || it.place.experience == kind }, spots = mode == SpotsMode.Spots,
            order = order, onOrder = { order = it }, group = group, onGroup = { group = it }, visitOrder = visitOrder, onVisitOrder = { visitOrder = it },
            occasion = occasion, onOccasion = { occasion = it }, occasions = occasionsHere.map { it.first },
            countries = Store.rankedCountries(kind), country = country ?: "", onCountry = { countryPick = it },
            onDismiss = { filtering = false },
        )
    }
    LaunchedEffect(searching) { if (searching) Haptics.play(context, Feel.Light) }
}

/** Search, as a glass capsule like Home's. */
@Composable
private fun SpotsSearchField(query: String, onQuery: (String) -> Unit, mode: SpotsMode, onFocus: (Boolean) -> Unit) {
    val focus = remember { FocusRequester() }
    Row(
        Modifier.fillMaxWidth().heightIn(min = 46.dp).quiet(CircleShape).clickable(remember { androidx.compose.foundation.interaction.MutableInteractionSource() }, null) { focus.requestFocus() }
            .padding(start = 16.dp, end = if (query.isEmpty()) 16.dp else 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(sf("magnifyingglass"), null, Modifier.size(18.dp), tint = Ember.ink2)
        Box(Modifier.weight(1f)) {
            if (query.isEmpty()) Text(if (mode == SpotsMode.Spots) L("Try \u201Cthe bar with Sam\u201D") else L("Try \u201Cdinner last month\u201D"),
                style = Typo.body, color = Ember.ink3, maxLines = 1, overflow = TextOverflow.Ellipsis)
            BasicTextField(query, onQuery, Modifier.fillMaxWidth().focusRequester(focus).onFocusChanged { onFocus(it.isFocused) },
                textStyle = Typo.body.copy(color = Ember.ink), singleLine = true, cursorBrush = SolidColor(Ember.ember),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false), keyboardActions = KeyboardActions(onSearch = { }))
        }
        if (query.isNotEmpty()) Box(Modifier.size(30.dp).pressable { onQuery("") }.semantics { contentDescription = L("Clear search") }, Alignment.Center) {
            Icon(sf("xmark.circle.fill"), null, Modifier.size(19.dp), tint = Ember.ink3)
        }
    }
}

/** Spots or visits, the filters, then how many. */
@Composable
private fun Header(count: String, mode: SpotsMode, on: Int, onFilters: () -> Unit, onMode: (SpotsMode) -> Unit) = Column(Modifier.fillMaxWidth().padding(top = 4.dp), Arrangement.spacedBy(12.dp)) {
    // Large text: the filters go under the switch.
    TidyRowOrColumn(Modifier, { Segment(SpotsMode.entries.map { it to loc(it.raw) }, mode, onMode) }, { FiltersChip(on, onFilters) })
    Text(count, style = Typo.subheadline, color = Ember.ink2)
}
/** The same button as on Find a spot, with its name on it. Three lines alone in the corner said nothing. */
@Composable
private fun FiltersChip(on: Int, open: () -> Unit) { val said = if (on == 0) L("Filter and sort") else L("Filter and sort, %lld on", on); val ink = if (on > 0) Ember.selectedText else Ember.ink
    Box(Modifier.pressable { open() }.heightIn(min = 44.dp).clearAndSetSemantics { contentDescription = said; role = Role.Button }, Alignment.Center) {
        Row(Modifier.heightIn(min = 34.dp).background(if (on > 0) Ember.selectedFill else Ember.wash, Capsule).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Icon(sf("line.3.horizontal.decrease"), null, Modifier.size(15.dp), tint = ink)
            Text(L("Filters"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink, maxLines = 1)
        }
    }
}

/** One line if both fit side by side, the second under the first if not. */
@Composable
private fun TidyRowOrColumn(modifier: Modifier, first: @Composable () -> Unit, second: @Composable () -> Unit) {
    androidx.compose.ui.layout.Layout({ Box { first() }; Box { second() } }, modifier.fillMaxWidth()) { ms, c ->
        val a = ms[0].measure(c.copy(minWidth = 0))
        val b = ms[1].measure(c.copy(minWidth = 0))
        val gap = 12.dp.roundToPx()
        if (a.width + gap + b.width <= c.maxWidth) {
            val h = maxOf(a.height, b.height)
            layout(c.maxWidth, h) { a.place(0, (h - a.height) / 2); b.place(c.maxWidth - b.width, (h - b.height) / 2) }
        } else {
            val g = 8.dp.roundToPx()
            layout(c.maxWidth, a.height + g + b.height) { a.place(0, 0); b.place(0, a.height + g) }
        }
    }
}

@Composable
private fun OnChip(label: String, off: () -> Unit) {
    val context = LocalContext.current
    Row(
        Modifier.heightIn(min = 34.dp).background(Ember.selectedFill, CircleShape).pressable { Haptics.play(context, Feel.Selection); off() }
            .semantics { contentDescription = L("Remove filter: %@", label) }.padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(label, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.selectedText)
        Icon(sf("xmark"), null, Modifier.size(10.dp), tint = Ember.selectedText)
    }
}

@Composable
private fun Empty(query: String, filter: SpotFilter, add: () -> Unit, clear: () -> Unit) {
    Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(
            if (Store.visits.isEmpty()) L("No spots yet. The first one takes about 20 seconds.")
            else if (query.isNotEmpty() && filter.isEmpty) L("Nothing of yours matches \u201C%@\u201D.", query)
            else L("Nothing matches that. Loosen a filter or two."),
            style = Typo.body, color = Ember.ink2,
        )
        if (Store.visits.isEmpty()) EmberButton(L("Log your first spot")) { add() }
        else if (query.isNotEmpty() && filter.isEmpty) TextLink(L("Clear search")) { clear() }
    }
}

private fun sections(list: List<SpotRow>, group: GroupBy): List<Pair<String, List<SpotRow>>> {
    fun key(r: SpotRow): String = when (group) {
        GroupBy.None -> ""
        GroupBy.Verdict -> r.rating.word
        GroupBy.Kind -> r.place.experience.title
        GroupBy.City -> SpotsText.cityShown(r.place.cityKey)
        GroupBy.Area -> (r.place.areaName ?: r.place.area).ifEmpty { SpotsText.cityShown(r.place.cityKey) }
        GroupBy.Cuisine -> loc(r.place.realCuisine ?: r.place.experience.single)
        GroupBy.Month -> SpotsText.monthYear(r.last)
    }
    val by = LinkedHashMap<String, MutableList<SpotRow>>()
    for (r in list) by.getOrPut(key(r)) { mutableListOf() } += r
    val order = by.keys.toMutableList()
    when (group) {
        GroupBy.Verdict -> { val rank = Rating.entries.associate { it.word to it.raw }; order.sortByDescending { rank[it] ?: 0 } }
        GroupBy.Month -> { val latest = order.associateWith { k -> by[k]!!.maxOf { it.last } }; order.sortByDescending { latest[it] } }
        GroupBy.Kind -> { val pos = Experience.entries.withIndex().associate { it.value.title to it.index }; order.sortBy { pos[it] ?: 9 } }
        else -> order.sortWith(compareByDescending<String> { by[it]!!.size }.thenBy { it })
    }
    return order.map { it to by[it]!! }
}

/** Wide enough for the longest numeral in the list. */
private fun numeral(n: Int): Dp = if (n >= 100) 58.dp else if (n >= 10) 42.dp else 26.dp

/** Rows straight on the page, hairlines between. Ranked: a hot No. 1, the rest ghost numerals, like Home's Your best. */
private fun LazyListScope.spotList(
    rows: List<SpotRow>, numbered: Boolean, selecting: Boolean, ticked: Set<String>, toggle: (String) -> Unit, key: String = "", open: (Place) -> Unit,
) {
    val gutter = if (numbered) numeral(rows.size) else 0.dp
    itemsIndexed(rows, key = { _, r -> "s-$key-${r.id}" }) { i, r ->
        Lined(below = i < rows.size - 1) {
            if (selecting) SelectableRow(r.id in ticked, { toggle(r.id) }) { SpotRowView(r, if (numbered) i + 1 else null, gutter) }
            else SwipeRow("spot-${r.id}", listOf(
                SwipeAction.share { PlaceDoors.share(r.place, Store.visits(r.place).firstOrNull()) },
                SwipeAction.addToList { SpotsParts.saving = r.place },
            )) {
                // A spot is every visit to it, so there's no delete here: that lives on each visit.
                Box(Modifier.rowPress { open(r.place) }) { SpotRowView(r, if (numbered) i + 1 else null, gutter) }
            }
        }
    }
}

@Composable
private fun SpotRowView(r: SpotRow, number: Int?, gutter: Dp) {
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        if (number != null) {
            FitText("$number", TypoStep.Title.style, Modifier.width(gutter).semantics { contentDescription = L("Number %lld", number) }, if (number == 1) Ember.ember else Ember.ink2, minScale = 0.5f)
        }
        PlaceThumb(r.place, Modifier.size(56.dp), side = 120.dp, cornerRadius = 16f)
        Column(Modifier.weight(1f).words(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(r.place.name, style = TypoStep.Group.style, color = Ember.ink)
            Text(kindLine(r.place), style = Typo.secondary, color = Ember.ink2)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                RatingMark(r.rating, size = 15.dp)
                Text(listOfNotNull(r.rating.word, if (r.visits > 1) L("%lld visits", r.visits) else null, L("last went %@", SpotsText.shortDay(r.last))).joinToString(", "),
                    style = Typo.footnote, color = Ember.ink2)
            }
        }
        EmberChevron()
    }
}

/** Visits by day (Today, Yesterday, then the date), or one block when sorted by verdict. */
private fun days(visits: List<Visit>, order: VisitOrder): List<Pair<String, List<Visit>>> {
    val newer = Comparator<Visit> { a, b -> if (Facts.newer(a, b)) -1 else if (Facts.newer(b, a)) 1 else 0 }
    if (order == VisitOrder.Best) return listOf("" to visits.sortedWith(compareByDescending<Visit> { it.rating.raw }.then(newer)))
    val newest = order == VisitOrder.Recent
    val grouped = visits.groupBy { it.visitDate.atZone(ZoneId.systemDefault()).toLocalDate() }
    val keys = if (newest) grouped.keys.sortedDescending() else grouped.keys.sorted()
    return keys.map { d -> SpotsText.dayTitle(d) to grouped[d]!!.sortedWith(if (newest) newer else newer.reversed()) }
}

private fun LazyListScope.visitList(visits: List<Visit>, order: VisitOrder, selecting: Boolean, ticked: Set<String>, toggle: (String) -> Unit, open: (Visit) -> Unit) {
    val all = days(visits, order)
    all.forEachIndexed { di, (title, day) ->
        if (title.isNotEmpty()) item("d-$title") {
            Row(Modifier.fillMaxWidth().padding(top = if (di == 0) 0.dp else 16.dp, bottom = 4.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(title, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.weight(1f))
                if (day.size > 1) Text(L("%lld visits", day.size), style = Typo.secondary, color = Ember.ink2)
            }
        }
        itemsIndexed(day, key = { _, v -> "v-${v.id}" }) { i, v ->
            Lined(below = i < day.size - 1) {
                if (selecting) SelectableRow(v.id in ticked, { toggle(v.id) }) { VisitRowView(v, title.isEmpty()) }
                else SwipeRow("visit-${v.id}", listOf(
                    SwipeAction.share { PlaceDoors.share(v.place, v) },
                    SwipeAction.addToList { SpotsParts.saving = v.place },
                    SwipeAction.delete { Store.undoable(L("Deleted your visit to %@", v.place.name)) { Store.deleteVisit(v) } },
                )) { Box(Modifier.rowPress { open(v) }) { VisitRowView(v, title.isEmpty()) } }
            }
        }
    }
}

/** Under a day heading the date would only repeat it, so it shows only in the one undated block. */
@Composable
private fun VisitRowView(v: Visit, dated: Boolean) {
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(56.dp)) {
            VisitPhoto(v, Modifier.fillMaxSize())
            if (v.photos > 1) Text("${v.photos}", style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Color.White,
                modifier = Modifier.align(Alignment.BottomEnd).padding(4.dp).background(Color.Black.copy(alpha = 0.4f), CircleShape).padding(horizontal = 8.dp, vertical = 4.dp))
        }
        Column(Modifier.weight(1f).words(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(v.place.name, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.weight(1f))
                SpotsParts.faces(v)
            }
            Text(listOf(if (dated) v.date else "", SpotsText.momentLine(v)).filter { it.isNotEmpty() }.joinToString(", "), style = Typo.secondary, color = Ember.ink2)
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                RatingMark(v.rating, size = 15.dp)
                Text((listOf(v.rating.word) + v.vibes.take(2).map(::loc)).joinToString(", "), style = Typo.footnote, color = Ember.ink2)
            }
        }
        EmberChevron()
    }
}

/** Parts other pages draw, plugged in once they exist. */
object SpotsParts {
    /** Who was there, as faces (VisitFaces). */
    var faces: @Composable (Visit) -> Unit = {}
    /** The spot a swipe is putting on a list. */
    var saving by mutableStateOf<Place?>(null)
}

/** Your own photo of a visit, or the spot's picture. */
@Composable
fun VisitPhoto(visit: Visit, modifier: Modifier = Modifier, corner: Float = 16f) {
    PlaceThumb(visit.place, modifier, side = 200.dp, cornerRadius = corner)
}
