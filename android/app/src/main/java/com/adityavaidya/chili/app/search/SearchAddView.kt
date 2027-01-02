package com.adityavaidya.chili.app.search

import android.content.ClipboardManager
import android.content.Context
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.PlaceSearch
import com.adityavaidya.chili.core.SearchNames
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.areaName
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.core.metres
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.FullCover
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.SheetBar
import com.adityavaidya.chili.kit.SheetPages
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.emberFill
import com.adityavaidya.chili.kit.emberSurface
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import kotlin.math.max

/** What Find a spot opens that other parts build: Surprise me, adding a spot by hand. Filled by whoever ports them. */
object SearchDoors {
    var surprise: () -> Unit = {}
    var addByHand: (name: String, done: (Place) -> Unit) -> Unit = { _, _ -> }
}

/** Find a spot over everything, as `.fullScreenCover(SearchAddView)`. `pick`: a place you tap comes back, its page stays shut. */
@Composable
fun SearchAddCover(show: Boolean, onDismiss: () -> Unit, startFilter: Experience? = null, pick: ((Place) -> Unit)? = null) {
    FullCover(show, onDismiss) {
        SheetPages { SearchAddView(startFilter, pick, onDismiss) }
    }
}

private const val RECENT = "recentSearches"

/** Search your own spots first, then Apple's (SearchAddView.swift). Every way to add a place lives here. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun SearchAddView(startFilter: Experience? = null, pick: ((Place) -> Unit)? = null, onClose: () -> Unit) {
    val context = LocalContext.current
    val pages = LocalPages.current
    val focus = LocalFocusManager.current
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    val map = remember { AppleMapControl() }
    val apple = remember { PlaceSearch(map) }
    var filter by remember { mutableStateOf(startFilter) }
    var focused by remember { mutableStateOf(false) }
    var recentRaw by remember { mutableStateOf(prefs.getString(RECENT, "") ?: "") }
    var note by remember { mutableStateOf<String?>(null) }
    var expanded by remember { mutableStateOf(setOf<String>()) }
    var allVisits by remember { mutableStateOf(false) }
    val req = remember { FocusRequester() }
    val recent = recentRaw.split("\n").filter { it.isNotEmpty() }
    fun remember(q: String) {
        val t = q.trim(); if (t.length <= 1) return
        recentRaw = (listOf(t) + recent.filter { !it.equals(t, true) }).take(5).joinToString("\n")
        prefs.edit().putString(RECENT, recentRaw).apply()
    }
    fun go(p: Place) { if (pick != null) pick(p) else pages.push(Route.Place(p)) }
    fun badge(p: Place) = if (Store.visited(p)) L("Been") else if (Store.wantToGo.any { it.id == p.id }) L("Hit list") else null

    LaunchedEffect(Unit) {
        apple.setRegion(Store.city.lat, Store.city.lng, Store.city.span)
        req.requestFocus()
    }
    LaunchedEffect(apple.query) { if (allVisits) allVisits = false }

    Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding()) {
        SheetBar(L("Search"), close = onClose)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.margin.dp).padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp)) {
            // The field.
            val shape = RoundedCornerShape(Corner.tile.dp)
            Row(Modifier.padding(top = 8.dp).fillMaxWidth().heightIn(min = 54.dp).emberSurface(shape).border(1.5.dp, if (focused) Ember.ink else Color.Transparent, shape)
                .padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Icon(sf("magnifyingglass"), null, tint = if (focused) Ember.ink else Ember.ink2, modifier = Modifier.size(18.dp))
                BasicTextField(apple.query, { apple.type(it) }, singleLine = true, textStyle = Typo.body.copy(color = Ember.ink), cursorBrush = SolidColor(Ember.ember),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false),
                    keyboardActions = KeyboardActions(onSearch = { remember(apple.query); apple.type(apple.query) }),
                    modifier = Modifier.weight(1f).focusRequester(req).onFocusChanged { focused = it.isFocused },
                    decorationBox = { inner -> if (apple.query.isEmpty()) Text(L("A spot, a city, or a dish you had"), style = Typo.body, color = Ember.ink3); inner() })
                if (apple.loading) CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = Ember.ink2)
                else if (apple.query.isNotEmpty()) Icon(sf("xmark.circle.fill"), L("Clear search"), tint = Ember.ink3, modifier = Modifier.size(20.dp).clickable { apple.clear() })
            }
            // The kinds. Every word written out in full: when they don't all fit, the row wraps.
            FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip(L("All"), selected = filter == null) { filter = null }
                Experience.entries.forEach { e -> Chip(e.title, selected = filter == e) { filter = e } }
            }
            note?.let { Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(sf("info.circle"), null, tint = Ember.ink2, modifier = Modifier.size(16.dp)); Text(it, style = Typo.secondary, color = Ember.ink2)
            } }
            if (apple.query.isBlank()) {
                WaysIn(pick == null && com.adityavaidya.chili.core.Switches.pickForMe, onSurprise = { note = null; focus.clearFocus(); SearchDoors.surprise() }, onLink = {
                    val clip = (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).primaryClip?.getItemAt(0)?.coerceToText(context)?.toString()?.trim()
                    when { clip.isNullOrEmpty() -> note = L("Copy a link first, then tap Paste a link."); clip.startsWith("http") -> note = L("Couldn't read a place from that link. Type the name instead."); else -> apple.type(clip) }
                })
                if (recent.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(L("You were after"), style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.weight(1f))
                        Text(L("Clear"), style = Typo.secondary, color = Ember.ink2, modifier = Modifier.clickable { recentRaw = ""; prefs.edit().remove(RECENT).apply() })
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        recent.forEach { r ->
                            Row(Modifier.glass(CircleShape, shadow = false).pressable { apple.type(r) }.padding(horizontal = 16.dp, vertical = 8.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                                Icon(sf("arrow.counterclockwise"), null, tint = Ember.ink, modifier = Modifier.size(14.dp))
                                Text(r, style = scaled(15f, FontWeight.Medium), color = Ember.ink)
                            }
                        }
                    }
                }
                if (Store.cityWants.isNotEmpty()) ResultGroup(L("On your hit list")) {
                    Store.cityWants.take(4).forEach { p -> PlaceResultRow(p, null) { go(p) } }
                }
            } else {
                Results(apple, filter, expanded, { id -> expanded = if (id in expanded) expanded - id else expanded + id }, allVisits, { allVisits = true },
                    map, ::badge, { p -> remember(apple.query); go(p) }, { focus.clearFocus(); SearchDoors.addByHand(apple.query.trim()) { p -> remember(p.name); go(p) } })
            }
        }
    }
}

// MARK: - Results

private class Section(val title: String, val groups: List<Pair<String, List<Place>>>)

/** Yours, then friends' spots, that match what's typed (SearchAddView.indexMatches). */
private fun indexMatches(raw: String, filter: Experience?): List<Place> {
    val q = raw.trim().lowercase(); if (q.isEmpty()) return emptyList()
    val seen = HashSet<String>()
    val mine = Store.places.map { it.id }.toSet()
    val pool = (Store.places + Store.friendVisits.map { it.place }).filter { seen.add(it.id) }
    val hits = pool.filter { p ->
        (filter == null || p.experience == filter) && (SearchNames.nameMatches(p.name, raw) || p.name.lowercase().contains(q)
            || (p.id in mine && (p.cuisine.lowercase().contains(q) || p.area.lowercase().contains(q) || p.city.lowercase().contains(q))))
    }
    val out = ArrayList<Place>()
    for (p in hits) if (out.none { o -> SearchNames.sameName(o.name, p.name) && metres(o.lat, o.lng, p.lat, p.lng) < 200 }) out.add(p)
    return out
}

/** One of your spots that Apple found too: the same id, or the same name close by. */
internal fun isSame(p: Place, i: Place): Boolean {
    if (p.id == i.id) return true
    return SearchNames.sameName(p.name, i.name) && metres(p.lat, p.lng, i.lat, i.lng) < 200
}

/** Every outlet of a chain under one name: "Saddle Cafe - Grove Mall", "Saddle Al Wasl" and "Saddle" are one. */
private fun outletGroups(items: List<Place>): List<Pair<String, List<Place>>> {
    fun base(name: String): String {
        var n = SearchNames.fold(name)
        for (sep in listOf(" - ", " – ", " — ", " | ", " (", " @ ")) { val i = n.indexOf(sep); if (i >= 0) n = n.substring(0, i) }
        return n.trim()
    }
    val keys = items.map { base(it.name) }; val plain = keys.toSet()
    val order = ArrayList<String>(); val by = HashMap<String, MutableList<Place>>()
    items.forEachIndexed { i, item ->
        var k = keys[i]
        plain.filter { it != k && k.startsWith("$it ") && it.length >= 3 }.minByOrNull { it.length }?.let { k = it }
        if (by[k] == null) order.add(k)
        by.getOrPut(k) { mutableListOf() }.add(item)
    }
    return order.map { it to by[it]!! }
}

@Composable
private fun Results(apple: PlaceSearch, filter: Experience?, expanded: Set<String>, toggle: (String) -> Unit, allVisits: Boolean, showAll: () -> Unit,
                    map: AppleMapControl, badge: (Place) -> String?, go: (Place) -> Unit, add: () -> Unit) {
    val known = indexMatches(apple.query, filter)
    val own = Store.places.map { it.id }.toSet()
    val items = apple.items.filter { i -> (filter == null || i.experience == filter) && known.none { isSame(it, i) } }
    // Apple's results by city: the city you're browsing first, then the busiest.
    val byCity = LinkedHashMap<String, MutableList<Place>>()
    for (i in items) byCity.getOrPut(i.city.ifEmpty { i.country }) { mutableListOf() }.add(i)
    val cities = byCity.keys.sortedWith(compareByDescending<String> { it == Store.city.name || it == Store.city.id }.thenByDescending { byCity[it]!!.size })
    val sections = cities.map { c -> Section(if (c.isEmpty()) L("Elsewhere") else L("In %@", L10n.city(c)), outletGroups(byCity[c]!!)) }
    val groups = sections.flatMap { it.groups }

    // Apple's terms let its places be listed only beside its own map: what's found, on Apple's map.
    if (MapKitToken.on != false && items.isNotEmpty()) {
        val shown = items.take(12)
        val lats = shown.map { it.lat }; val lngs = shown.map { it.lng }
        val frame = MapRegion((lats.max() + lats.min()) / 2, (lngs.max() + lngs.min()) / 2, max(0.01, (lats.max() - lats.min()) * 1.6), max(0.01, (lngs.max() - lngs.min()) * 1.6))
        LaunchedEffect(shown.map { it.id }) { map.show(frame, animated = false) }
        Box(Modifier.fillMaxWidth().height(140.dp).clip(RoundedCornerShape(Corner.card.dp))) {
            AppleMap(shown.map { MapPin(it.id, it.lat, it.lng, PinFace.Been(it.experience), size = 26f, title = it.name, cluster = false) }, LocalDark.current,
                Modifier.fillMaxSize(), control = map, start = frame, onTap = { id -> shown.firstOrNull { it.id == id }?.let(go) })
        }
    }

    known.filter { it.id in own }.takeIf { it.isNotEmpty() }?.let { list -> ResultGroup(L("Your spots")) { list.forEach { p -> PlaceResultRow(p, badge(p)) { go(p) } } } }
    known.filter { it.id !in own }.takeIf { it.isNotEmpty() }?.let { list -> ResultGroup(L("From your friends")) { list.forEach { p -> PlaceResultRow(p, badge(p)) { go(p) } } } }

    if (apple.loading && groups.isEmpty()) {
        Row(Modifier.fillMaxWidth().padding(vertical = 16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp, color = Ember.ink2)
            Text(if (Store.city.id.isEmpty()) L("Searching") else L("Searching %@", L10n.city(Store.city.name)), style = Typo.secondary, color = Ember.ink2)
        }
    } else if (groups.isNotEmpty()) {
        sections.forEach { s ->
            ResultGroup(s.title) {
                s.groups.forEach { (key, list) ->
                    if (list.size == 1) PlaceResultRow(list[0], badge(list[0]), street = apple.streets[list[0].id] ?: "") { go(list[0]) }
                    else {
                        OutletGroupRow(list, key in expanded) { toggle(key) }
                        if (key in expanded) list.forEach { p -> PlaceResultRow(p, badge(p), outlet = true, street = apple.streets[p.id] ?: "") { go(p) } }
                    }
                }
            }
        }
    } else if (!apple.loading && apple.query.trim().length >= 2 && known.isEmpty() && apple.items.isEmpty()) {
        Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (apple.unheard) {
                // Offline, Apple's map can't search: don't pretend the place doesn't exist.
                Text(L("You're offline"), style = TypoStep.Section.style, color = Ember.ink)
                Text(L("Until you're back, only your own spots show here."), style = Typo.secondary, color = Ember.ink2)
            } else {
                Text(L("We couldn't find a place with that name."), style = TypoStep.Section.style, color = Ember.ink)
                Text(L("Try the name plus the city, like “%@ Dubai”.", apple.query), style = Typo.secondary, color = Ember.ink2)
            }
        }
    }
    // A filter shouldn't make a spot vanish: "Dishoom" with Cafés on still finds it, just flagged as not a café.
    if (filter != null && !apple.loading) {
        val q = apple.query.trim().lowercase()
        val hidden = apple.items.filter { it.experience != filter }
        val strong = hidden.filter { it.name.lowercase().contains(q) || SearchNames.nameMatches(it.name, q) }
        val show = if (groups.isEmpty()) hidden else strong
        val mine = Store.places.filter { it.experience != filter && (it.name.lowercase().contains(q) || SearchNames.nameMatches(it.name, q)) }
        if (show.isNotEmpty() || mine.isNotEmpty()) ResultGroup(filter.notThese) {
            mine.forEach { p -> PlaceResultRow(p, badge(p)) { go(p) } }
            show.take(5).forEach { p -> PlaceResultRow(p, null) { go(p) } }
        }
    }
    // Always there once a search is done, or takes too long: whatever the maps are missing can still be logged.
    if ((!apple.loading || apple.slow) && apple.query.trim().length >= 2) {
        ResultGroup(L("Can't find it?")) { AddPlaceRow(add) }
    }
}

private val Experience.notThese: String get() = when (this) {
    Experience.Restaurant -> L("Not restaurants, but did you mean"); Experience.Coffee -> L("Not cafés, but did you mean"); Experience.Bar -> L("Not bars, but did you mean")
}

@Composable
internal fun ResultGroup(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(Theme.inside.dp)) {
        Text(title, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
        Column(Modifier.clip(RoundedCornerShape(Corner.card.dp)).emberSurface(RoundedCornerShape(Corner.card.dp))) { content() }
    }
}

/** A place in the results: its picture, name, area and street, and Been or Hit list. */
@Composable
fun PlaceResultRow(place: Place, badge: String?, outlet: Boolean = false, street: String = "", tap: () -> Unit) {
    val area = place.areaName ?: place.area
    val bits = if (street.isEmpty()) listOf(area, place.city) else listOf(area.ifEmpty { place.city }, street)
    val line = bits.filter { it.isNotEmpty() }.distinct().joinToString(", ").ifEmpty { loc(place.experience.single) }
    Column(Modifier.fillMaxWidth().pressable { tap() }) {
        Row(Modifier.padding(start = if (outlet) 24.dp else 16.dp, end = 16.dp, top = 12.dp, bottom = 12.dp), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            PlaceThumb(place, Modifier.size(56.dp), side = 120.dp, cornerRadius = 12f, badge = true)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(place.name, style = Typo.headline, color = Ember.ink)
                Text(line, style = Typo.secondary, color = Ember.ink2, maxLines = 2)
            }
            if (badge != null) Text(badge, style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink,
                modifier = Modifier.quiet(CircleShape).padding(horizontal = 10.dp, vertical = 4.dp))
        }
        Hairline(Modifier.padding(start = if (outlet) 96.dp else 88.dp))
    }
}

@Composable
private fun OutletGroupRow(list: List<Place>, open: Boolean, tap: () -> Unit) {
    val cities = list.map { it.city }.filter { it.isNotEmpty() }.distinct().joinToString(", ") { L10n.city(it) }
    Column(Modifier.fillMaxWidth().pressable { tap() }) {
        Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            PlaceThumb(list[0], Modifier.size(56.dp), side = 120.dp, cornerRadius = 12f)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(list[0].name.substringBefore(" - ").substringBefore(" ("), style = Typo.headline, color = Ember.ink)
                Text(if (cities.isEmpty()) L("%lld spots", list.size) else L("%lld spots in %@", list.size, cities), style = Typo.secondary, color = Ember.ink2)
            }
            Icon(sf(if (open) "chevron.up" else "chevron.down"), null, tint = Ember.ink2, modifier = Modifier.size(14.dp))
        }
        Hairline(Modifier.padding(start = 88.dp))
    }
}

@Composable
private fun AddPlaceRow(tap: () -> Unit) {
    Row(Modifier.fillMaxWidth().pressable { tap() }.padding(16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Box(Modifier.size(38.dp).quiet(CircleShape), contentAlignment = Alignment.Center) { Icon(sf("mappin.and.ellipse"), null, tint = Ember.ink, modifier = Modifier.size(15.dp)) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("Add a spot"), style = Typo.headline, color = Ember.ink)
            Text(L("Put it on the map yourself"), style = Typo.secondary, color = Ember.ink2)
        }
        Icon(sf("chevron.right"), null, tint = Ember.ink3, modifier = Modifier.size(14.dp))
    }
}

// MARK: - Ways in

/** Surprise me is the big one; a link is the quieter way in. */
@Composable
private fun WaysIn(surprise: Boolean, onSurprise: () -> Unit, onLink: () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (surprise) Row(Modifier.fillMaxWidth().emberFill(RoundedCornerShape(Corner.card.dp)).pressable { onSurprise() }.padding(16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.size(46.dp).background(Color.White, CircleShape), contentAlignment = Alignment.Center) {
                Icon(sf("dice.fill"), null, tint = Ember.ember, modifier = Modifier.size(20.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(L("Pick for me"), style = TypoStep.Group.style, color = Color.White)
                Text(L("Near you, with a vote behind it"), style = Typo.secondary, color = Color.White.copy(alpha = 0.85f))
            }
            Icon(sf("arrow.right"), null, tint = Color.White, modifier = Modifier.size(17.dp))
        }
        Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            WayTile("link", L("Paste a link"), L("Maps, Google"), Modifier.weight(1f).fillMaxHeight(), onLink)
        }
    }
}

@Composable
private fun WayTile(icon: String, title: String, sub: String, modifier: Modifier, tap: () -> Unit) {
    Column(modifier.quiet(RoundedCornerShape(Corner.card.dp)).pressable { tap() }.padding(16.dp).semantics(mergeDescendants = true) {},
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Icon(sf(icon), null, tint = Ember.ink, modifier = Modifier.size(20.dp))
        Text(title, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
        Text(sub, style = Typo.caption, color = Ember.ink2)
    }
}
