package com.adityavaidya.chili.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.spots
import kotlinx.coroutines.launch
import com.adityavaidya.chili.data.pretty

/** A pushed page: back button, a big Bricolage title, then the content scrolling under it. */
@Composable
fun PageScaffold(nav: Nav, title: String, kicker: String? = null, content: @Composable () -> Unit) {
    Column(Modifier.fillMaxSize().background(E.char).verticalScroll(rememberScrollState()).statusBarsPadding().navigationBarsPadding().padding(bottom = 40.dp)) {
        Row(Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) { IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back") { nav.pop() } }
        Column(Modifier.padding(horizontal = 24.dp).padding(top = 12.dp, bottom = 18.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            if (kicker != null) Kicker(kicker)
            Text(title, style = display(36f, -1f), color = E.ink)
        }
        content()
    }
}

/** One spot in a list: rank or photo, name, where, your verdict. */
@Composable
fun SpotRow(p: PlaceDto, rank: Int? = null, sub: String? = null, onClick: () -> Unit) {
    val best = ChiliApp.store.bestRatings()[p.key]
    Column(Modifier.fillMaxWidth().rowPress(onClick).padding(horizontal = 20.dp)) {
        Row(Modifier.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            if (rank != null) Text("$rank", style = display(if (rank <= 3) 30f else 22f, -0.5f).let { if (rank == 1) it.copy(brush = hot()) else it.copy(color = if (rank <= 3) E.ink else E.ink3) }, modifier = Modifier.width(36.dp))
            PlaceThumb(p, Modifier.size(58.dp), corner = 14.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1)
                Text(sub ?: p.subtitle, style = Typo.subheadline, color = E.ink2, maxLines = 1)
            }
            if (best != null) RatingMark(best, 26.dp)
        }
        Hairline()
    }
}

/** The full ranking for one kind, or every spot you've been to. */
@Composable
fun SpotsScreen(nav: Nav, kind: Experience?, ranked: Boolean, visitsMode: Boolean = false) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val rankings by store.rankings.collectAsState()
    var k by remember { mutableStateOf(kind ?: Experience.Restaurant) }
    if (visitsMode) {
        PageScaffold(nav, "Every visit", "${visits.size} ${if (visits.size == 1) "visit" else "visits"}") {
            visits.sortedByDescending { it.visitDate }.forEach { v -> SpotRow(v.place, sub = v.date.pretty() + " · " + v.rating.word) { nav.push(Route.Place(v.place)) } }
        }
    } else if (ranked) {
        PageScaffold(nav, "Your ranking", "Best first") {
            Row(Modifier.padding(horizontal = 20.dp).padding(bottom = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Experience.entries.forEach { e -> Chip(e.title, e == k) { k = e } }
            }
            val list = store.ranked(k, visits, rankings)
            if (list.isEmpty()) Text("Nothing here yet. Log a ${k.single.lowercase()} and it lands in your ranking.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
            list.forEachIndexed { i, p -> SpotRow(p, i + 1) { nav.push(Route.Place(p)) } }
        }
    } else {
        val spots = remember(visits) { visits.spots() }
        PageScaffold(nav, "All ${spots.size} of your spots") {
            spots.forEach { s -> SpotRow(s.place, sub = listOfNotNull(s.place.subtitle, if (s.count > 1) "${s.count} visits" else null).joinToString(" · ")) { nav.push(Route.Place(s.place)) } }
        }
    }
}

/** A list: Want to try, or one of yours. */
@Composable
fun ListDetailScreen(nav: Nav, id: String) {
    val store = ChiliApp.store
    val lists by store.myLists.collectAsState()
    val wants by store.wantToGo.collectAsState()
    val hit = id == Store.HIT_LIST
    val l = lists.firstOrNull { it.id == id }
    val places = if (hit) wants else l?.places.orEmpty()
    PageScaffold(nav, if (hit) "Want to try" else l?.name ?: "List", "${places.size} ${if (places.size == 1) "spot" else "spots"}") {
        if (places.isEmpty()) Text("Empty for now. Tap the bookmark on any spot to add it here.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
        places.forEach { p -> SpotRow(p) { nav.push(Route.Place(p)) } }
    }
}

/** Bring in your lists: paste one, then log the ones you've been to. */
@Composable
fun PasteListScreen(nav: Nav) {
    var found by remember { mutableStateOf<List<PlaceDto>>(emptyList()) }
    var asking by remember { mutableStateOf(true) }
    PageScaffold(nav, "Bring in your lists", if (found.isEmpty()) null else "We found ${found.size}") {
        if (found.isEmpty()) {
            Column(Modifier.padding(horizontal = 24.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("Notes, a message, Google Maps: paste the names, one per line, and they land here to log.", style = Typo.body, color = E.ink2)
                EmberButton("Paste a list", wide = true) { asking = true }
            }
        } else {
            Text("Tap the ones you've been to and give them a verdict.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(horizontal = 24.dp).padding(bottom = 8.dp))
            found.forEach { p -> SpotRow(p) { nav.push(Route.Log(p)) } }
        }
    }
    if (asking) PasteSheet(onDismiss = { asking = false }) { found = it; asking = false }
}

/** Recommend me and Surprise me: a pick from what you love and what you've saved. */
@Composable
fun PickScreen(nav: Nav, instant: Boolean) {
    val store = ChiliApp.store
    val wants by store.wantToGo.collectAsState()
    val visits by store.visits.collectAsState()
    val loved = remember(visits) { visits.spots().filter { it.best.value >= 4 }.map { it.place } }
    var seed by remember { mutableStateOf(0) }
    val pool = if (instant) (wants + loved).distinctBy { it.key } else (wants.ifEmpty { loved })
    val pick = remember(seed, pool.size) { pool.shuffled().firstOrNull() }
    PageScaffold(nav, if (instant) "Tonight's pick" else "Surprise me", if (instant) "Recommend me" else "Feeling lucky") {
        if (pick == null) {
            Text("Save a few spots to Want to try, or log some you love, and Chili picks from them.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
        } else {
            Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Box(Modifier.fillMaxWidth().height(300.dp).clip(RoundedCornerShape(28.dp)).press({ nav.push(Route.Place(pick)) }, scale = 0.98f)) {
                    PlaceThumb(pick, Modifier.fillMaxSize(), corner = 28.dp, hero = true)
                }
                Text(pick.name, style = display(32f, -0.8f), color = E.ink)
                Text(pick.subtitle, style = Typo.body, color = E.ink2)
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    EmberButton("Let's go", Modifier.weight(1f)) { nav.push(Route.Place(pick)) }
                    GlassButton("Another", Modifier.weight(1f), height = 52.dp) { seed++ }
                }
            }
        }
    }
}

/** Showdown: settle where to go, live, with friends. */
@Composable
fun ShowdownScreen(nav: Nav) {
    PageScaffold(nav, "Showdown", "Settle it") {
        Column(Modifier.padding(horizontal = 20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(28.dp)).background(Ember.band).padding(24.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("Where are we going?", style = display(30f, -0.8f), color = Ember.cream)
                    Text("Everyone swipes the shortlist, then it's head to head until one spot wins.", style = Typo.body, color = Ember.cream.copy(alpha = 0.8f))
                    Spacer(Modifier.height(4.dp))
                    Text("Live rooms arrive in the next Android build.", style = Typo.footnote, color = Ember.cream.copy(alpha = 0.7f))
                }
            }
        }
    }
}

/** Bookings found in your calendar: tap one to log how it was. */
@Composable
fun CalendarScreen(nav: Nav) {
    val context = androidx.compose.ui.platform.LocalContext.current
    var finds by remember { mutableStateOf<List<com.adityavaidya.chili.data.Booking>?>(null) }
    var off by remember { mutableStateOf(false) }
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    fun scan() { scope.launch { finds = com.adityavaidya.chili.data.CalendarFinds.scan(context, null) } }
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) { ok -> if (ok) scan() else off = true }
    androidx.compose.runtime.LaunchedEffect(Unit) {
        if (androidx.core.content.ContextCompat.checkSelfPermission(context, android.Manifest.permission.READ_CALENDAR) == android.content.pm.PackageManager.PERMISSION_GRANTED) scan()
        else ask.launch(android.Manifest.permission.READ_CALENDAR)
    }
    val logged = ChiliApp.store.visits.collectAsState().value.map { it.place.key }.toSet()
    PageScaffold(nav, "Your bookings", "From your calendar") {
        val list = finds
        when {
            off -> Text("Calendar's off for Chili. You can switch it on in Settings.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
            list == null -> Text("Looking through your calendar.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
            list.isEmpty() -> Text("No bookings found in the last year. Bookings you make from now on turn up here.", style = Typo.body, color = E.ink2, modifier = Modifier.padding(24.dp))
            else -> list.forEach { b ->
                SpotRow(b.place, sub = b.date.pretty() + if (b.place.key in logged) " · Logged" else " · How was it?") { nav.push(Route.Log(b.place)) }
            }
        }
    }
}

