package com.adityavaidya.chili.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.pretty
import kotlinx.coroutines.launch

@Composable
fun PlaceScreen(nav: Nav, place: PlaceDto) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val visits by store.visits.collectAsState()
    val lists by store.lists.collectAsState()
    val mine = remember(visits, place) { visits.filter { it.place.key == place.key }.sortedByDescending { it.visitDate } }
    val wanted = remember(lists, place) { store.wants(place) }
    var busy by remember { mutableStateOf(false) }
    val best = mine.maxByOrNull { it.verdict }?.rating

    Box(Modifier.fillMaxSize().background(E.char)) {
        LazyColumn(contentPadding = PaddingValues(bottom = 120.dp)) {
            item {
                Box(Modifier.fillMaxWidth().height(430.dp)) {
                    SpotPhoto(place, Modifier.fillMaxSize(), corner = 0.dp, iconSize = 64.dp)
                    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.85f))))
                    Column(Modifier.align(Alignment.BottomStart).padding(20.dp)) {
                        Text(place.name, style = MaterialTheme.typography.headlineLarge, color = Color.White)
                        Text(listOfNotNull(place.subtitle, place.city?.takeIf { it != place.subtitle }).joinToString(" · "), style = MaterialTheme.typography.bodyLarge, color = Color.White.copy(alpha = 0.78f))
                    }
                }
            }
            item {
                Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    if (place.lat != null) RoundAction(Icons.Filled.Directions, "Directions", size = 52.dp) {
                        val uri = Uri.parse("geo:${place.lat},${place.lng}?q=" + Uri.encode(place.name))
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, uri)) }
                    }
                    RoundAction(if (wanted) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder, "Want to try", size = 52.dp) {
                        scope.launch { runCatching { store.toggleWant(place) } }
                    }
                    RoundAction(Icons.Filled.Share, "Share", size = 52.dp) {
                        val verdict = best?.let { " My verdict: ${it.word}." } ?: ""
                        val text = "${place.name}${place.city?.let { ", $it" } ?: ""}.$verdict Found on Chili."
                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
                    }
                }
                Hairline()
            }
            if (best != null) {
                item {
                    Row(Modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically) {
                        VerdictMark(best, 44.dp)
                        Spacer(Modifier.padding(6.dp))
                        Column {
                            Text(best.word, style = MaterialTheme.typography.headlineMedium, color = E.ink)
                            Text(if (mine.size == 1) "Been once" else "Been ${mine.size} times", color = E.ink2)
                        }
                    }
                    Hairline()
                }
                item { Kicker("Your visits", Modifier.padding(start = 20.dp, top = 18.dp, bottom = 4.dp)) }
                items(mine, key = { it.clientKey }) { v ->
                    LineRow(
                        v.rating.word,
                        subtitle = listOfNotNull(v.date.pretty() + (v.moment?.let { " · $it" } ?: ""), v.order, v.note?.takeIf { it.isNotBlank() }).joinToString("\n"),
                        leading = { VerdictMark(v.rating, 30.dp) },
                    ) { nav.push(Route.Log(place, v)) }
                }
            } else {
                item {
                    Text("Not logged yet. Been? Tell Chili how it went.", color = E.ink2, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(20.dp))
                }
            }
        }
        RoundAction(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.statusBarsPadding().padding(14.dp)) { nav.pop() }
        EmberButton(
            if (mine.isEmpty()) "Log it" else "Log round ${mine.size + 1}",
            Modifier.align(Alignment.BottomCenter).navigationBarsPadding().padding(20.dp).fillMaxWidth(), busy = busy,
        ) { nav.push(Route.Log(place)) }
    }
}
