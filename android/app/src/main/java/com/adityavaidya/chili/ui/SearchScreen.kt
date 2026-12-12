package com.adityavaidya.chili.ui

import android.Manifest
import android.annotation.SuppressLint
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.PlaceSearch
import com.adityavaidya.chili.data.spots
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import com.google.android.gms.tasks.CancellationTokenSource
import kotlinx.coroutines.delay
import kotlinx.coroutines.tasks.await

/** Where you are, roughly, to rank nearby places first. Null without permission. */
@SuppressLint("MissingPermission")
suspend fun roughLocation(context: android.content.Context): Pair<Double, Double>? {
    val ok = ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
    if (!ok) return null
    return try {
        val client = LocationServices.getFusedLocationProviderClient(context)
        val loc = client.lastLocation.await() ?: client.getCurrentLocation(Priority.PRIORITY_BALANCED_POWER_ACCURACY, CancellationTokenSource().token).await()
        loc?.let { it.latitude to it.longitude }
    } catch (_: Exception) { null }
}

@Composable
fun SearchScreen(nav: Nav) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val visits by store.visits.collectAsState()
    var text by remember { mutableStateOf("") }
    var results by remember { mutableStateOf<List<PlaceDto>>(emptyList()) }
    var loading by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var here by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var addingCustom by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    val perm = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { }

    LaunchedEffect(Unit) {
        focus.requestFocus()
        here = roughLocation(context)
        if (here == null) perm.launch(arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION))
    }
    LaunchedEffect(here) { if (here == null) { delay(4000); here = roughLocation(context) } }
    LaunchedEffect(text, here) {
        error = null
        if (text.trim().length < 2) { results = emptyList(); return@LaunchedEffect }
        delay(350)
        loading = true
        try { results = PlaceSearch.search(text, here?.first, here?.second) } catch (e: ApiException) { error = e.message }
        loading = false
    }
    val mine = remember(text, visits) {
        val q = text.trim().lowercase()
        if (q.length < 2) emptyList() else visits.spots().filter { it.place.name.lowercase().contains(q) }.take(5)
    }

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding().imePadding()) {
        Row(Modifier.padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            RoundAction(Icons.AutoMirrored.Filled.ArrowBack, "Back") { nav.pop() }
            Spacer(Modifier.width(10.dp))
            Field(text, { text = it }, "Restaurant, café or bar", modifier = Modifier.weight(1f).focusRequester(focus))
        }
        if (addingCustom) {
            CustomPlace(text.trim(), here) { nav.pop(); nav.push(Route.Log(it)) }
            return@Column
        }
        LazyColumn(contentPadding = PaddingValues(bottom = 40.dp)) {
            if (text.isBlank()) {
                item {
                    Text(
                        "Search any restaurant, café or bar, in any city. Nearby ones come first.",
                        color = E.ink2, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(20.dp),
                    )
                }
                val recent = visits.spots().sortedByDescending { it.latest.visitDate }.take(8)
                if (recent.isNotEmpty()) {
                    item { Kicker("Log round 2", Modifier.padding(start = 20.dp, top = 8.dp, bottom = 4.dp)) }
                    items(recent, key = { "r" + it.place.key }) { s -> PlaceRow(s.place, "Been ${s.count}×") { nav.push(Route.Place(s.place)) } }
                }
            }
            if (mine.isNotEmpty()) {
                item { Kicker("Already yours", Modifier.padding(start = 20.dp, top = 14.dp, bottom = 4.dp)) }
                items(mine, key = { "m" + it.place.key }) { s -> PlaceRow(s.place, "Been ${s.count}×") { nav.push(Route.Place(s.place)) } }
            }
            if (loading && results.isEmpty()) item { Row(Modifier.fillMaxWidth().padding(24.dp), horizontalArrangement = Arrangement.Center) { CircularProgressIndicator(color = Ember.ember, modifier = Modifier.size(26.dp)) } }
            if (error != null) item { Text(error!!, color = Ember.ember, modifier = Modifier.padding(20.dp)) }
            if (results.isNotEmpty()) item { Kicker(if (here != null) "Nearby first" else "Places", Modifier.padding(start = 20.dp, top = 14.dp, bottom = 4.dp)) }
            items(results, key = { it.key }) { p -> PlaceRow(p, null) { nav.pop(); nav.push(Route.Place(p)) } }
            if (text.trim().length >= 2 && !loading) {
                item {
                    LineRow(
                        "Add \"${text.trim()}\" yourself", subtitle = "Not on the map? Log it anyway.",
                        leading = { Icon(Icons.Filled.Add, null, tint = Ember.ember, modifier = Modifier.size(26.dp)) },
                        titleColor = E.link,
                    ) { addingCustom = true }
                }
            }
        }
    }
}

@Composable
fun PlaceRow(p: PlaceDto, trailing: String?, onClick: () -> Unit) {
    LineRow(
        p.name,
        subtitle = listOfNotNull(p.kind.single, p.area, p.city).distinct().joinToString(" · "),
        value = trailing,
        leading = {
            androidx.compose.foundation.layout.Box(Modifier.size(40.dp).clip(CircleShape).background(p.kind.color.copy(alpha = 0.2f)), contentAlignment = Alignment.Center) {
                Icon(p.kind.icon, null, tint = p.kind.color, modifier = Modifier.size(20.dp))
            }
        },
        onClick = onClick,
    )
}

@Composable
private fun CustomPlace(name: String, here: Pair<Double, Double>?, done: (PlaceDto) -> Unit) {
    var kind by remember { mutableStateOf(Experience.Restaurant) }
    var city by remember { mutableStateOf("") }
    Column(Modifier.padding(20.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Text(name, style = MaterialTheme.typography.headlineMedium, color = E.ink)
        Kicker("What kind of spot?")
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Experience.entries.forEach { e -> Chip(e.single, kind == e) { kind = e } } }
        Kicker("Which city?")
        Field(city, { city = it }, "City")
        EmberButton("Next", Modifier.fillMaxWidth(), enabled = name.isNotBlank() && city.isNotBlank()) {
            done(PlaceSearch.custom(name, kind, city.trim(), here?.first, here?.second))
        }
    }
}
