package com.adityavaidya.chili.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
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
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.spots
import java.time.LocalDate
import java.time.format.TextStyle
import java.util.Locale

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PassportScreen(nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val me by store.me.collectAsState()
    val spots = remember(visits) { visits.spots() }

    Column(Modifier.fillMaxSize().background(E.char).verticalScroll(rememberScrollState()).statusBarsPadding().padding(bottom = TabBarClearance)) {
        // The Chili card: a metal wine card, no map on it.
        Box(
            Modifier.padding(20.dp).fillMaxWidth().height(200.dp).clip(RoundedCornerShape(26.dp))
                .background(Brush.linearGradient(listOf(Color(0xFF5A0A14), Ember.wine, Color(0xFFB3202C), Color(0xFF6A0C16))))
                .padding(22.dp)
        ) {
            Column {
                Text("Chili", fontFamily = Bricolage, fontSize = 22.sp, color = Ember.cream)
                Text(me?.displayName ?: "Your passport", color = Ember.cream.copy(alpha = 0.8f), style = MaterialTheme.typography.bodyMedium)
            }
            Column(Modifier.align(Alignment.BottomStart)) {
                Text("Member since", color = Ember.cream.copy(alpha = 0.6f), style = MaterialTheme.typography.labelSmall)
                Text(me?.memberSince?.take(4) ?: LocalDate.now().year.toString(), color = Ember.cream, fontFamily = Bricolage, fontSize = 18.sp)
            }
            Text(me?.inviteCode ?: "", color = Ember.cream.copy(alpha = 0.85f), fontFamily = Bricolage, fontSize = 18.sp, modifier = Modifier.align(Alignment.BottomEnd))
        }

        Column(Modifier.padding(horizontal = 20.dp)) {
            HotNumber("${spots.size}", size = 120)
            Text(if (spots.size == 1) "spot, and counting" else "spots, and counting", style = MaterialTheme.typography.titleLarge, color = E.ink)
            val cities = spots.mapNotNull { it.place.city }.distinct()
            val countries = spots.mapNotNull { it.place.country }.distinct()
            Spacer(Modifier.height(18.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(28.dp)) {
                Stat("${visits.size}", if (visits.size == 1) "visit" else "visits")
                Stat("${cities.size}", if (cities.size == 1) "city" else "cities")
                Stat("${countries.size.coerceAtLeast(if (cities.isEmpty()) 0 else 1)}", if (countries.size == 1) "country" else "countries")
            }
        }

        if (visits.isEmpty()) {
            Text("Log a few spots and your passport fills itself in: how you rate, your cities, your number ones.", color = E.ink2, modifier = Modifier.padding(20.dp))
            return@Column
        }

        // How you rate: one heat bar, hottest first.
        Kicker("How you rate", Modifier.padding(start = 20.dp, top = 34.dp, bottom = 10.dp))
        val counts = Verdict.entries.reversed().map { v -> v to visits.count { it.verdict == v.value } }
        Row(Modifier.padding(horizontal = 20.dp).fillMaxWidth().height(18.dp).clip(RoundedCornerShape(9.dp))) {
            counts.filter { it.second > 0 }.forEach { (v, n) -> Box(Modifier.weight(n.toFloat()).fillMaxHeight().background(v.color)) }
        }
        Column(Modifier.padding(horizontal = 20.dp, vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
            counts.forEach { (v, n) ->
                Row(verticalAlignment = Alignment.CenterVertically) {
                    VerdictMark(v, 20.dp); Spacer(Modifier.width(10.dp))
                    Text(v.word, color = E.ink, modifier = Modifier.weight(1f))
                    Text("$n", color = E.ink2, fontFamily = Bricolage)
                }
            }
        }

        // Number ones.
        val top = spots.take(3)
        Kicker("Your number ones", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 10.dp))
        top.firstOrNull()?.let { s ->
            Box(Modifier.padding(horizontal = 20.dp).fillMaxWidth().height(240.dp).press({ nav.push(Route.Place(s.place)) })) {
                SpotPhoto(s.place, Modifier.fillMaxSize(), corner = 24.dp, iconSize = 48.dp)
                Box(Modifier.fillMaxSize().clip(RoundedCornerShape(24.dp)).background(Brush.verticalGradient(0.4f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.8f))))
                Column(Modifier.align(Alignment.BottomStart).padding(18.dp)) {
                    HotNumber("No. 1", size = 30, night = true)
                    Text(s.place.name, style = MaterialTheme.typography.headlineMedium, color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(s.place.subtitle, color = Color.White.copy(alpha = 0.75f))
                }
            }
        }
        top.drop(1).forEachIndexed { i, s -> RankRow(i + 2, s) { nav.push(Route.Place(s.place)) } }

        // What you go for.
        Kicker("What you go for", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 10.dp))
        Row(Modifier.padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(24.dp)) {
            Experience.entries.forEach { e ->
                val n = spots.count { it.place.kind == e }
                Column {
                    Text("$n", fontFamily = Bricolage, fontSize = 34.sp, color = e.color)
                    Text(e.plural, color = E.ink2, style = MaterialTheme.typography.bodyMedium)
                }
            }
        }

        val most = spots.maxByOrNull { it.count }
        if (most != null && most.count > 1) {
            Kicker("Most returned to", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 4.dp))
            LineRow(most.place.name, subtitle = "${most.count} visits", leading = { SpotPhoto(most.place, Modifier.size(48.dp), corner = 12.dp, iconSize = 18.dp) }) { nav.push(Route.Place(most.place)) }
        }
        val favMoment = visits.mapNotNull { it.moment }.groupingBy { it }.eachCount().maxByOrNull { it.value }?.key
        if (favMoment != null) {
            Kicker("Your hour", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 4.dp))
            Text(favMoment, style = MaterialTheme.typography.headlineMedium, color = E.ink, modifier = Modifier.padding(horizontal = 20.dp))
        }

        // This year, month by month.
        val year = LocalDate.now().year
        val byMonth = (1..12).map { m -> visits.count { it.date.year == year && it.date.monthValue == m } }
        val maxM = (byMonth.maxOrNull() ?: 0).coerceAtLeast(1)
        Kicker("$year, month by month", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 10.dp))
        Row(Modifier.padding(horizontal = 20.dp).fillMaxWidth().height(110.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.Bottom) {
            byMonth.forEachIndexed { i, n ->
                Column(Modifier.weight(1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(Modifier.fillMaxWidth().height((6 + 80f * n / maxM).dp).clip(RoundedCornerShape(6.dp)).background(if (n == 0) androidx.compose.ui.graphics.SolidColor(E.wash) else Ember.fill))
                    Text(java.time.Month.of(i + 1).getDisplayName(TextStyle.NARROW, Locale.getDefault()), color = E.ink3, style = MaterialTheme.typography.labelSmall)
                }
            }
        }

        // Cities.
        val cityCounts = spots.groupBy { it.place.city ?: "Somewhere" }.mapValues { it.value.size }.entries.sortedByDescending { it.value }
        Kicker("Your cities", Modifier.padding(start = 20.dp, top = 30.dp, bottom = 10.dp))
        FlowRow(Modifier.padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            cityCounts.forEach { (c, n) -> Chip("$c  $n", false) {} }
        }
    }
}

@Composable
private fun Stat(n: String, label: String) {
    Column {
        Text(n, fontFamily = Bricolage, fontSize = 30.sp, color = E.ink)
        Text(label, color = E.ink2, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun RankRow(rank: Int, s: com.adityavaidya.chili.data.Spot, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().press(onClick, haptic = false).padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("$rank", fontFamily = Bricolage, fontSize = if (rank <= 3) 30.sp else 22.sp, color = if (rank <= 3) Ember.ember else E.ghost, modifier = Modifier.width(44.dp))
        PlaceThumb(s.place, Modifier.size(58.dp), corner = 14.dp)
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f)) {
            Text(s.place.name, style = MaterialTheme.typography.titleMedium, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(s.place.subtitle, style = MaterialTheme.typography.bodyMedium, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        VerdictMark(s.best, 28.dp)
    }
}
