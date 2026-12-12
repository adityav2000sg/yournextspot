package com.adityavaidya.chili.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Spot
import com.adityavaidya.chili.data.pretty
import com.adityavaidya.chili.data.spots

@Composable
fun HomeScreen(nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val me by store.me.collectAsState()
    var filter by remember { mutableStateOf<Experience?>(null) }
    val all = remember(visits) { visits.spots() }
    val shown = remember(all, filter) { if (filter == null) all else all.filter { it.place.kind == filter } }

    LazyColumn(Modifier.fillMaxSize().background(E.char), contentPadding = PaddingValues(bottom = TabBarClearance)) {
        item {
            Box(Modifier.fillMaxWidth().height(520.dp)) {
                SpotsMap(shown, E.dark, Modifier.fillMaxSize(), onSpot = { nav.push(Route.Place(it.place)) })
                // The top veil so the status bar reads over the map.
                Box(Modifier.fillMaxWidth().height(120.dp).background(Brush.verticalGradient(listOf(E.char.copy(alpha = if (E.dark) 0.7f else 0.5f), Color.Transparent))))
                Column(Modifier.statusBarsPadding().padding(horizontal = 16.dp, vertical = 8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Glass(Modifier.weight(1f).height(50.dp).press({ nav.push(Route.Search) }), corner = 25.dp, padding = PaddingValues(horizontal = 16.dp)) {
                            Row(Modifier.fillMaxHeight(), verticalAlignment = Alignment.CenterVertically) {
                                Icon(Icons.Filled.Search, null, tint = E.ink2, modifier = Modifier.size(20.dp))
                                Spacer(Modifier.width(10.dp))
                                Text("Find a spot or log one", color = E.ink2, style = MaterialTheme.typography.bodyLarge)
                            }
                        }
                        Spacer(Modifier.width(10.dp))
                        RoundAction(Icons.Filled.Settings, "Settings", size = 50.dp) { nav.push(Route.Settings) }
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        GlassChip("All", filter == null) { filter = null }
                        Experience.entries.forEach { e -> GlassChip(e.plural, filter == e) { filter = if (filter == e) null else e } }
                    }
                }
                EmberButton("Log it", Modifier.align(Alignment.BottomEnd).padding(18.dp), icon = Icons.Filled.Add) { nav.push(Route.Search) }
                Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(40.dp).background(Brush.verticalGradient(listOf(Color.Transparent, E.char))))
            }
        }
        item {
            Column(Modifier.padding(horizontal = 20.dp, vertical = 6.dp)) {
                val name = me?.displayName?.substringBefore(" ")
                Text(if (name.isNullOrBlank()) "Your spots" else "$name's spots", style = MaterialTheme.typography.headlineLarge, color = E.ink)
                val cities = all.mapNotNull { it.place.city }.distinct().size
                Text(
                    if (all.isEmpty()) "Log the first place you loved. It lands on your map."
                    else "${all.size} ${if (all.size == 1) "spot" else "spots"} · ${visits.size} ${if (visits.size == 1) "visit" else "visits"} · $cities ${if (cities == 1) "city" else "cities"}",
                    color = E.ink2, style = MaterialTheme.typography.bodyMedium,
                )
            }
        }
        if (visits.isNotEmpty()) {
            item { Kicker("Lately", Modifier.padding(start = 20.dp, top = 22.dp, bottom = 10.dp)) }
            item {
                LazyRow(contentPadding = PaddingValues(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    items(visits.take(12), key = { it.clientKey }) { v ->
                        Column(Modifier.width(150.dp).press({ nav.push(Route.Place(v.place)) })) {
                            Box {
                                SpotPhoto(v.place, Modifier.size(150.dp, 190.dp), corner = 20.dp)
                                Box(Modifier.align(Alignment.TopStart).padding(8.dp)) { VerdictMark(v.rating, 26.dp) }
                            }
                            Spacer(Modifier.height(8.dp))
                            Text(v.place.name, style = MaterialTheme.typography.titleMedium, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(v.date.pretty(), style = MaterialTheme.typography.labelSmall, color = E.ink2)
                        }
                    }
                }
            }
        }
        if (shown.isNotEmpty()) {
            item { Kicker(if (filter == null) "Your ranking" else "Your ${filter!!.plural.lowercase()}", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 4.dp)) }
            itemsIndexed(shown, key = { _, s -> s.place.key }) { i, s -> RankRow(i + 1, s) { nav.push(Route.Place(s.place)) } }
        }
    }
}

@Composable
fun GlassChip(text: String, on: Boolean, onClick: () -> Unit) {
    Box(
        Modifier.clip(RoundedCornerShape(17.dp)).background(if (on) E.selectedFill else E.glass).press(onClick).padding(horizontal = 13.dp, vertical = 8.dp)
    ) { Text(text, style = MaterialTheme.typography.labelMedium, color = if (on) E.selectedText else E.ink) }
}

@Composable
fun RankRow(rank: Int, s: Spot, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().press(onClick, haptic = false).padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("$rank", fontFamily = Bricolage, fontSize = if (rank <= 3) 30.sp else 22.sp, color = if (rank <= 3) Ember.ember else E.ghost, modifier = Modifier.width(44.dp))
        SpotPhoto(s.place, Modifier.size(58.dp), corner = 14.dp, iconSize = 20.dp)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(s.place.name, style = MaterialTheme.typography.titleMedium, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                listOf(s.place.subtitle, if (s.count > 1) "${s.count} visits" else null).filterNotNull().joinToString(" · "),
                style = MaterialTheme.typography.bodyMedium, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis,
            )
        }
        VerdictMark(s.best, 28.dp)
    }
}
