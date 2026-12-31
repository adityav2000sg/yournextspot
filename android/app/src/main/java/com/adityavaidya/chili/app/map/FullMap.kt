package com.adityavaidya.chili.app.map

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.search.SearchAddCover
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.art.RatingSlider
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapPoints
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.map.PinBunch
import com.adityavaidya.chili.kit.nav.Destinations
import com.adityavaidya.chili.kit.nav.HideTabBar
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.plate
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.sf
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max

/** Where you are, for the map's Near me: null when the phone can't say (or location is off). Filled by the location code. */
object MapHere {
    var coordinate: suspend (ask: Boolean) -> Pair<Double, Double>? = { null }
}

object MapPages {
    fun register() {
        Destinations.show<Route.Map> { FullMapView() }
        Destinations.show<Route.MapAt> { FullMapView(MapRegion(it.lat, it.lng, it.span, it.span)) }
    }
}

/** Every spot you have, wherever it is: the one place that never hides a city (FullMapView in HomeView.swift). */
@Composable
fun FullMapView(opening: MapRegion? = null) {
    HideTabBar()
    val context = LocalContext.current
    val pages = LocalPages.current
    val scope = rememberCoroutineScope()
    val dark = LocalDark.current
    val control = remember { AppleMapControl() }
    var filter by remember { mutableStateOf<Experience?>(null) }
    var selected by remember { mutableStateOf<Place?>(null) }
    var rating by remember { mutableStateOf<Place?>(null) }
    var region by remember { mutableStateOf<MapRegion?>(null) }
    var searching by remember { mutableStateOf(false) }
    var aroundYou by remember { mutableStateOf(false) }
    val widthDp = LocalConfiguration.current.screenWidthDp.toFloat()
    val city = Store.city
    val start = remember { opening ?: MapRegion(city.lat, city.lng, city.span * 1.6, city.span * 1.6) }

    val visits = Store.visits.filter { filter == null || it.place.experience == filter }
    val seen = HashSet<String>()
    val placesVisited = visits.sortedByDescending { it.visitDate }.mapNotNull { if (seen.add(it.place.id)) it.place else null }
    val wants = Store.wantToGo.filter { (filter == null || it.experience == filter) && it.id !in seen }
    val kinds = Experience.entries.filter { e -> Store.visits.any { it.place.experience == e } || Store.wantToGo.any { it.experience == e } }
    val picked = selected?.id
    // Map points per dp, as the map last came to rest.
    val scale = region?.let { r -> MapPoints.WORLD * r.dLng / 360.0 / max(1f, widthDp) } ?: 0.0
    val bunches = PinBunch.make((placesVisited + wants).filter { it.id != picked }, scale) { 30f }
    val alone = bunches.count { it.only != null } + (if (picked != null) 1 else 0)
    val names = alone <= 24
    val wantIDs = wants.map { it.id }.toSet()
    val pins = bunches.map { b ->
        val p = b.only
        if (p == null) MapPin(b.id, b.lat, b.lng, PinFace.Count(b.places.size), cluster = false)
        else MapPin(p.id, p.lat, p.lng, if (p.id in wantIDs) PinFace.Want(p.experience) else PinFace.Been(p.experience), title = if (names) p.name else "", cluster = false)
    } + listOfNotNull(selected?.let { MapPin(it.id, it.lat, it.lng, if (it.id in wantIDs) PinFace.Want(it.experience) else PinFace.Been(it.experience), title = it.name, on = true, cluster = false) })

    LaunchedEffect(Unit) {
        if (opening == null) MapHere.coordinate(false)?.let { (la, lo) -> aroundYou = true; control.show(MapRegion(la, lo, 0.0099, 0.0099 / cos(Math.toRadians(la))), animated = false) }
    }
    fun focus(p: Place) {
        selected = p; rating = null
        control.show(MapRegion(p.lat, p.lng, 0.011, 0.011), animated = true)
    }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        AppleMap(pins, dark, Modifier.fillMaxSize(), control = control, start = start,
            onTap = { id ->
                Haptics.play(context, Feel.Selection)
                val b = bunches.firstOrNull { it.id == id }
                val p = b?.only ?: (placesVisited + wants).firstOrNull { it.id == id }
                when {
                    p != null -> focus(p)
                    b != null -> {
                        val la = b.places.map { it.lat }; val lo = b.places.map { it.lng }
                        if (maxOf(la.max() - la.min(), lo.max() - lo.min()) < 0.0004) focus(b.places[0])
                        else control.show(MapRegion(b.lat, b.lng, b.span, b.span), animated = true)
                    }
                }
            },
            onHold = { lat, lng ->
                // The nearest of your own pins under the finger: How was it?
                val near = (placesVisited + wants).minByOrNull { abs(it.lat - lat) + abs(it.lng - lng) }
                val r = region
                if (near != null && r != null && abs(near.lat - lat) < r.dLat * 0.04 && abs(near.lng - lng) < r.dLng * 0.06) {
                    Haptics.play(context, Feel.Medium); rating = near; selected = null
                }
            },
            onRegion = { region = it })

        // Back, the title and the kind pills, each on its own glass over the map.
        Column(Modifier.statusBarsPadding().padding(top = 4.dp, bottom = 8.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp)) {
                Text(if (opening != null || city.id.isEmpty()) L("Your spots") else L10n.city(city.name), style = TypoStep.Group.style, color = Ember.ink,
                    textAlign = TextAlign.Center, maxLines = 1, modifier = Modifier.align(Alignment.Center).padding(horizontal = 56.dp))
                GlassCircle("chevron.left", L("Back"), Modifier.align(Alignment.CenterStart)) { pages.pop() }
                GlassCircle("magnifyingglass", L("Search for a spot"), Modifier.align(Alignment.CenterEnd)) { searching = true }
            }
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip(L("All"), selected = filter == null, overImagery = true) { filter = null; selected = null }
                if (kinds.size > 1) kinds.forEach { e -> Chip(e.title, selected = filter == e, overImagery = true) { filter = if (filter == e) null else e; selected = null } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp), verticalAlignment = Alignment.Top) {
                // Everywhere floats on the map, top left.
                if (Store.cities.size > 1 || (aroundYou && Store.cities.isNotEmpty())) {
                    Row(Modifier.glass(CircleShape, shadow = false).pressable {
                        val w = Store.worldFrame; selected = null
                        control.show(MapRegion(w.first, w.second, w.third, w.third), animated = true)
                    }.padding(horizontal = 12.dp).heightIn(min = 32.dp).semantics { contentDescription = L("Fit every city") },
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                        Icon(sf("globe.europe.africa.fill"), null, tint = Ember.ink, modifier = Modifier.size(12.dp))
                        Text(L("Everywhere"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                    }
                }
                Spacer(Modifier.weight(1f))
                GlassCircle("location.fill", L("Near me"), tint = Ember.link) {
                    scope.launch {
                        val here = MapHere.coordinate(true)
                        if (here == null) { Store.fail(L("Your phone can't tell where you are right now. Try again in a moment.")); return@launch }
                        selected = null
                        control.show(MapRegion(here.first, here.second, 0.0099, 0.0099 / cos(Math.toRadians(here.first))), animated = true)
                    }
                }
            }
        }

        Box(Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(bottom = 24.dp)) {
            val r = rating; val s = selected
            if (r != null) PinVerdictBar(r) { rating = null }
            else if (s != null) PlaceCard(s, close = { selected = null }) { pages.push(Route.Place(s)) }
        }
    }
    SearchAddCover(searching, { searching = false })
}

@Composable
private fun GlassCircle(icon: String, label: String, modifier: Modifier = Modifier, tint: androidx.compose.ui.graphics.Color = Ember.ink, tap: () -> Unit) {
    Box(modifier.size(44.dp).glass(CircleShape, dark = false).pressable { tap() }.semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
        Icon(sf(icon), null, tint = tint, modifier = Modifier.size(17.dp))
    }
}

/** The spot you tapped, at the foot of the map. */
@Composable
private fun PlaceCard(p: Place, close: () -> Unit, open: () -> Unit) {
    val last = Store.visits(at = p).firstOrNull()
    val shape = RoundedCornerShape(Corner.card.dp)
    Box(Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp)) {
        Row(Modifier.fillMaxWidth().iosShadow(Ember.shadow.copy(alpha = 0.18f), 16.dp, y = 6.dp, shape = shape).plate(shape).pressable { open() }
            .padding(12.dp).padding(end = 24.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            PlaceThumb(p, Modifier.size(56.dp), side = 120.dp, cornerRadius = 14f)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                Text(listOf(loc(p.experience.single), p.area).filter { it.isNotEmpty() }.joinToString(", "), style = Typo.secondary, color = Ember.ink2, maxLines = 1)
                if (last != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    RatingMark(last.rating, 15.dp)
                    Text("${last.rating.word}, ${last.visitDate.atZone(ZoneId.systemDefault()).toLocalDate().format(DateTimeFormatter.ofPattern("d MMM yyyy", Locale.forLanguageTag(L10n.language)))}",
                        style = Typo.caption, color = Ember.ink2)
                } else if (Store.wantToGo.any { it.id == p.id }) Text(L("On your hit list"), style = Typo.caption, color = Ember.ink2)
            }
            Icon(sf("chevron.right"), null, tint = Ember.ink2, modifier = Modifier.size(14.dp))
        }
        Box(Modifier.align(Alignment.TopEnd).size(44.dp).pressable { close() }.semantics { contentDescription = L("Close") }, contentAlignment = Alignment.Center) {
            Box(Modifier.size(26.dp).background(Ember.ink.copy(alpha = 0.08f), CircleShape), contentAlignment = Alignment.Center) {
                Icon(sf("xmark"), null, tint = Ember.ink2, modifier = Modifier.size(11.dp))
            }
        }
    }
}

/** Held a pin: How was it? A verdict logs a visit for now, as on the iPhone (PinVerdict.swift). */
@Composable
private fun PinVerdictBar(p: Place, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var logged by remember(p.id) { mutableStateOf<Rating?>(null) }
    LaunchedEffect(p.id) { Haptics.play(context, Feel.Medium) }
    fun log(r: Rating) {
        if (logged != null) return
        val v = Visit(id = java.util.UUID.randomUUID().toString().lowercase(), place = p, visitDate = java.time.Instant.now(),
            moment = p.experience.moment(java.time.Instant.now()), rating = r)
        Store.undoable(L("Logged %@: %@", p.name, r.word)) { Store.log(v, rankPosition = null) }
        logged = r
        Haptics.verdictSaved(context)
        scope.launch { delay(900); close() }
    }
    val shape = RoundedCornerShape(Corner.hero.dp)
    Column(Modifier.padding(horizontal = 12.dp).padding(bottom = 8.dp).fillMaxWidth().plate(shape).padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(logged?.let { L("Logged: %@", it.word) } ?: L("How was it?"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
                Text(p.name, style = TypoStep.Section.style, color = Ember.ink, maxLines = 4)
            }
            com.adityavaidya.chili.kit.IconCircle("xmark", L("Close"), size = 34.dp) { close() }
        }
        // The five verdicts, hottest last, as VerdictButtons lays them out.
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Rating.entries.forEach { r ->
                val on = logged == r
                Column(Modifier.weight(1f).heightIn(min = 64.dp).background(if (on) r.color.copy(alpha = 0.22f) else Ember.wash, RoundedCornerShape(Corner.small.dp))
                    .pressable { log(r) }.padding(vertical = 8.dp).semantics { contentDescription = r.word },
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    RatingMark(r, 22.dp)
                    Text(r.short, style = Typo.caption2.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1)
                }
            }
        }
    }
}
