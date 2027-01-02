package com.adityavaidya.chili.app.trips

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.HereCity
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Whereabouts
import com.adityavaidya.chili.app.pro.ProAsk
import com.adityavaidya.chili.app.pro.ProAsking
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.GlassButton
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalDismiss
import com.adityavaidya.chili.kit.SearchField
import com.adityavaidya.chili.kit.SheetBar
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.ApplePlace
import com.adityavaidya.chili.kit.map.AppleSuggestion
import com.adityavaidya.chili.kit.plate
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json

/** What a trip's pages open that other parts of the app own. Each is filled in by whoever has the screen. */
object TripParts {
    /** Trips.shared.logPlace = p: Log it, on this place. */
    var log: (Place) -> Unit = {}
    /** The city's spots, from "Your cities". */
    var openCity: ((String) -> Unit)? = null
    /** TripTabRow: the money of this trip, split. */
    var tabRow: @Composable (BuiltTrip) -> Unit = {}
    /** TripAddedByFriends: places friends put in from a chat. */
    var addedByFriends: @Composable (BuiltTrip) -> Unit = {}
    /** "Send it in a chat", when there's anyone to send it to. */
    var canSend: () -> Boolean = { false }
    var sendSheet: @Composable (BuiltTrip, show: Boolean, close: () -> Unit) -> Unit = { _, _, _ -> }
    /** ChiliProView(carriesOn: true, from: .trip). */
    var pro: @Composable (close: () -> Unit) -> Unit = {}
}

/** An icon that grows with the text, up to `cap` times (`.scaledFont` on an Image). */
@Composable
internal fun Glyph(icon: ImageVector, points: Float, tint: androidx.compose.ui.graphics.Color, modifier: Modifier = Modifier, cap: Float = 1.35f) {
    val d = androidx.compose.ui.platform.LocalDensity.current
    Icon(icon, null, modifier.size(with(d) { scaled(points, cap = cap).fontSize.toDp() } + 2.dp), tint = tint)
}

/** A place's own photo or its picture, 52 square (TripFace). */
@Composable
internal fun TripFace(s: TripSpot, city: TripCity? = null) {
    val p = s.place(city ?: TripCity("", "", null, null))
    com.adityavaidya.chili.kit.art.PlaceThumb(p, Modifier.size(52.dp), side = 52.dp, cornerRadius = com.adityavaidya.chili.kit.Corner.small)
}

/** Two lines that wrap: a name and what's under it. */
@Composable
internal fun TwoLines(title: String, line: String?, modifier: Modifier = Modifier) = Column(modifier, Arrangement.spacedBy(4.dp)) {
    Text(title, style = Typo.headline, color = Ember.ink)
    if (line != null) Text(line, style = Typo.secondary, color = Ember.ink2)
}
/** A title and what it means, at the top of a question or a sheet. */
@Composable
internal fun TripHead(title: String, line: String? = null) = Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Text(title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
    if (line != null) Text(line, style = Typo.body, color = Ember.ink2)
}
/** A plate with its words and one button: TripConnectCard and TripNewsCard. */
@Composable
private fun TripCard(title: String, line: String, button: String, pro: Boolean = false, go: () -> Unit) = Column(Modifier.fillMaxWidth().plate(corner(com.adityavaidya.chili.kit.Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp)) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { Text(title, Modifier.weight(1f), style = Typo.headline, color = Ember.ink); if (pro) com.adityavaidya.chili.app.money.ProPill() }
        Text(line, style = Typo.body, color = Ember.ink2) }
    GlassButton(button, wide = true) { go() }
}

/** The calendar isn't connected: what it would do here, and the way to it. Gone once it is. */
@Composable
fun TripConnectCard(modifier: Modifier = Modifier) {
    if (TripDiary.access == CalendarReader.Access.yes) return
    val scope = rememberCoroutineScope(); val context = LocalContext.current; val no = TripDiary.access == CalendarReader.Access.no; val pro = TripDiary.access == CalendarReader.Access.pro
    var asking by remember { mutableStateOf<ProAsk?>(null) }
    // Just got Pro, and the phone had said yes before: nothing left to ask.
    fun connect() { scope.launch { if (CalendarReader.tripAccess == CalendarReader.Access.ask) CalendarReader.ask() else if (CalendarReader.tripAccess == CalendarReader.Access.no) openSettings(context); TripDiary.look() } }
    Box(modifier) {
        TripCard(L("Plan around your calendar"), L("Chili sees the flights, hotels and dinners you've booked, and finds somewhere good around them. Your calendar stays on your phone."),
            if (no) L("Allow it in Settings") else L("Use my calendar"), pro) { if (pro) asking = ProAsk.calendar(trip = true) else connect() }
    }
    ProAsking(asking, { asking = null }) { connect() }
}
internal fun openSettings(context: android.content.Context) {
    context.startActivity(android.content.Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.fromParts("package", context.packageName, null)))
}

/** Booked since the trip was made: said once, with a way to fit the days to it. It doesn't use up a change. */
@Composable
fun TripNewsCard(trip: BuiltTrip, modifier: Modifier = Modifier) {
    val news = TripDiary.news(trip); val n = news.firstOrNull() ?: return
    val name = n.event.name; val day = n.day.weekdayName
    Box(modifier) {
        TripCard(if (news.size == 1) L("%@ on %@ is in your calendar too.", name, day) else L("%@ on %@ and %lld more are in your calendar too.", name, day, news.size - 1),
            if (news.map { it.day }.toSet().size == 1) L("Chili can plan that day around it. The rest stays, and it doesn't use up a change.") else L("Chili can plan those days around them. The rest stays, and it doesn't use up a change."),
            L("Plan around it")) { TripDesk.change(trip.id, "", around = true) }
    }
}
/** The calendar as it is now: when this opens, and when they come back to the app (readsCalendar). */
@Composable
internal fun ReadsCalendar() {
    var n by remember { mutableIntStateOf(0) }
    val owner = androidx.compose.ui.platform.LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_RESUME) n += 1 }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    // Again when Pro comes or goes: it opens and closes the calendar.
    LaunchedEffect(n, com.adityavaidya.chili.app.pro.FreeRules.calendar) { TripDiary.look() }
}

// MARK: - Asking Apple's map about towns and streets

private var asked = -1
private suspend fun AppleMapControl.asks(js: (Int) -> String): String? {
    val n = asked--; val d = CompletableDeferred<String>(); asks[n] = d
    run(Stage.script); run(js(n))
    return try { withTimeoutOrNull(12_000) { d.await() } } finally { asks.remove(n) }
}
private fun quoted(s: String) = Json.encodeToString(String.serializer(), s)
internal suspend fun AppleMapControl.towns(text: String): List<AppleSuggestion> = asks { "chiliTrip.cities($it,${quoted(text)})" }?.let { runCatching { AppleMapControl.json.decodeFromString<List<AppleSuggestion>>(it) }.getOrNull() } ?: emptyList()
internal suspend fun AppleMapControl.town(i: Int): HereCity? = asks { "chiliTrip.city($it,$i)" }?.let { runCatching { AppleMapControl.json.decodeFromString<List<ApplePlace>>(it) }.getOrNull() }?.firstOrNull()?.let { p ->
    val name = Place.cityState(p.country, p.lat, p.lng) ?: p.city.ifEmpty { p.region.ifEmpty { p.name } }
    if (name.isEmpty()) null else HereCity.at(name, p.country, p.lat, p.lng, if (p.country == "US" && p.region.isNotEmpty()) p.region else null)
}
internal suspend fun AppleMapControl.find(text: String, near: TripPoint?): List<ApplePlace> =
    asks { "chiliTrip.find($it,${quoted(text)},${near?.lat ?: 0},${near?.lng ?: 0},${if (near == null) 0.0 else 0.36})" }?.let { runCatching { AppleMapControl.json.decodeFromString<List<ApplePlace>>(it) }.getOrNull() } ?: emptyList()

/** Where you are, your cities, or any in the world (CityPicker in ShowdownCity.swift). Inside a Sheet. `map`: the map on the page it's opened from. */
@Composable
fun ColumnScope.CityPicker(map: AppleMapControl, title: String = L("Which city?"), current: String? = null, onPick: suspend (HereCity) -> Unit) {
    var query by remember { mutableStateOf("") }; var results by remember { mutableStateOf<List<AppleSuggestion>>(emptyList()) }
    var busy by remember { mutableStateOf(false) }; var missed by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope(); val dismiss = LocalDismiss.current
    val here = Whereabouts.city
    val mine = remember(here) {
        Store.cities.take(8).filter { it.id.isNotEmpty() && it.name != here?.name && it.name != "Elsewhere" }.map { c ->
            HereCity.at(c.name, (Store.visits.map { it.place } + Store.wantToGo).firstOrNull { it.cityKey == c.id && it.country.isNotEmpty() }?.country ?: "", c.lat, c.lng)
        }
    }
    LaunchedEffect(query) { val q = query.trim(); if (q.isEmpty()) { results = emptyList(); return@LaunchedEffect }; delay(200); results = map.towns(q) }
    fun choose(find: suspend () -> HereCity?) { missed = false; if (busy) return; scope.launch { busy = true; val c = find(); if (c == null) missed = true else { onPick(c); dismiss() }; busy = false } }
    SheetBar(title)
    SearchField(query, { query = it }, L("Any city"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp))
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.margin.dp).padding(bottom = 32.dp).navigationBarsPadding(), Arrangement.spacedBy(8.dp)) {
        if (results.isEmpty()) {
            if (here != null) CityRow(here.label, "location.fill", L("Where you are"), here.label == current) { choose { here } }
            for (c in mine) CityRow(com.adityavaidya.chili.kit.L10n.city(c.name), "mappin", null, c.name == current) { choose { c } }
        } else results.forEachIndexed { i, r -> CityRow(r.lines.firstOrNull() ?: "", "mappin", r.lines.drop(1).joinToString(", ").ifEmpty { null }, r.lines.firstOrNull() == current) { choose { map.town(i) } } }
        if (missed) Text(L("Couldn't find that one. Try the city's full name."), Modifier.padding(top = 8.dp), style = Typo.secondary, color = Ember.ink2)
    }
}
@Composable
private fun CityRow(title: String, icon: String, detail: String?, on: Boolean, tap: () -> Unit) = Column {
    Row(Modifier.fillMaxWidth().rowPress { tap() }.heightIn(min = 56.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(24.dp), Alignment.Center) { Glyph(sf(icon), 15f, Ember.link) }
        TwoLines(title, detail, Modifier.weight(1f))
        if (on) Glyph(sf("checkmark"), 14f, Ember.link)
    }
    Hairline()
}

/** Tells how big it came out, in points. */
@Composable
internal fun Measured(tell: (Room) -> Unit): Modifier {
    val d = androidx.compose.ui.platform.LocalDensity.current.density
    return Modifier.then(androidx.compose.ui.Modifier.onSizeChanged { tell(Room(it.width / d, it.height / d)) })
}
