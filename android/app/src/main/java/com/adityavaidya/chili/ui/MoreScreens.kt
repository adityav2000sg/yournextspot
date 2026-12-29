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

