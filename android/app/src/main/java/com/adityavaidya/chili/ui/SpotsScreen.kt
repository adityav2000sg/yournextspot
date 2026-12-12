package com.adityavaidya.chili.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.SwapVert
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Shadow
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityKey
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

// Your spots, like MySpots.swift: search, kind pills, verdict chips, Spots or Visits, then rows straight on the page.
// Sorted by your ranking (a hot No. 1, ghost numerals after), most recent, most visited or A to Z; grouped if you like.

private enum class SpotOrder(val title: String) { Ranked("Your ranking"), Recent("Most recent"), Most("Most visited"), Name("A to Z") }
private enum class VisitOrder(val title: String) { Recent("Newest first"), Oldest("Oldest first"), Best("Best verdict first") }
private enum class GroupBy(val title: String) { None("No groups"), Verdict("Verdict"), Kind("Restaurant, café, bar"), City("City"), Area("Area"), Cuisine("Cuisine"), Month("Month you last went") }

private data class SpotLine(val key: String, val place: PlaceDto, val rating: Verdict, val visits: Int, val last: String)

private val shortDay = DateTimeFormatter.ofPattern("d MMM", Locale.getDefault())
private val shortDayYear = DateTimeFormatter.ofPattern("d MMM yyyy", Locale.getDefault())
private fun lastLine(d: LocalDate) = "Last " + d.format(if (d.year == LocalDate.now().year) shortDay else shortDayYear)
private fun dayTitle(d: LocalDate): String {
    val now = LocalDate.now()
    return when (d) {
        now -> "Today"
        now.minusDays(1) -> "Yesterday"
        else -> d.format(DateTimeFormatter.ofPattern(if (d.year == now.year) "EEEE d MMMM" else "EEE d MMMM yyyy", Locale.getDefault()))
    }
}

@Composable
fun SpotsScreen(nav: Nav, kind0: Experience?, ranked: Boolean, visitsMode: Boolean = false) {
    val store = ChiliApp.store
    val all by store.visits.collectAsState()
    val rankings by store.rankings.collectAsState()
    var visitsTab by rememberSaveable { mutableStateOf(visitsMode) }
    var kindKey by rememberSaveable { mutableStateOf(kind0?.key) }
    val kind = kindKey?.let { Experience.of(it) }
    var order by rememberSaveable { mutableStateOf(if (ranked) SpotOrder.Ranked else SpotOrder.Recent) }
    var visitOrder by rememberSaveable { mutableStateOf(VisitOrder.Recent) }
    var group by rememberSaveable { mutableStateOf(GroupBy.None) }
    var query by rememberSaveable { mutableStateOf("") }
    val verdicts = remember { mutableStateListOf<Int>() }
    var city by rememberSaveable { mutableStateOf<String?>(null) }
    var sortOpen by remember { mutableStateOf(false) }
    var filterOpen by remember { mutableStateOf(false) }

    val counts = all.groupingBy { Outlet.key(it.place) }.eachCount()
    fun lines(vs: List<VisitDto>): List<SpotLine> {
        val by = LinkedHashMap<String, SpotLine>()
        for (v in vs) {
            val k = Outlet.key(v.place)
            val r = by[k]
            by[k] = if (r == null) SpotLine(k, v.place, v.rating, 1, v.visitDate)
            else r.copy(visits = r.visits + 1, rating = if (v.verdict > r.rating.value) v.rating else r.rating,
                place = if (v.visitDate > r.last) v.place else r.place, last = maxOf(r.last, v.visitDate))
        }
        return by.values.toList()
    }
    // Verdict counts for the chips: per spot, for the kind on show.
    val chipCounts = lines(all.filter { kind == null || it.place.kind == kind }).groupingBy { it.rating }.eachCount()
    val q = query.trim()
    val matching = all.filter { v ->
        (kind == null || v.place.kind == kind) && (city == null || v.place.cityKey == city) &&
            (q.isEmpty() || listOfNotNull(v.place.name, v.place.area, v.place.city, v.place.cuisine, v.note).any { it.contains(q, true) } ||
                v.vibes.any { it.contains(q, true) } || v.withNames.any { it.contains(q, true) })
    }
    val spots = lines(matching).filter { verdicts.isEmpty() || it.rating.value in verdicts }.let { list ->
        when (order) {
            SpotOrder.Ranked -> {
                val pos = HashMap<String, Int>()
                Experience.entries.forEach { e -> store.ranked(e, all, rankings).forEachIndexed { i, p -> pos[Outlet.key(p)] = i } }
                list.sortedWith(compareBy<SpotLine>({ if (kind == null) -it.rating.value else 0 }, { pos[it.key] ?: Int.MAX_VALUE }, { it.place.name }))
            }
            SpotOrder.Recent -> list.sortedByDescending { it.last }
            SpotOrder.Most -> list.sortedWith(compareByDescending<SpotLine> { it.visits }.thenByDescending { it.last })
            SpotOrder.Name -> list.sortedBy { it.place.name.lowercase() }
        }
    }
    val visitList = matching.filter { verdicts.isEmpty() || (Verdict.of(lines(all.filter { o -> Outlet.key(o.place) == Outlet.key(it.place) }).firstOrNull()?.rating?.value).value in verdicts) }
    val kinds = Experience.entries.filter { e -> all.any { it.place.kind == e } }
    val numbered = order == SpotOrder.Ranked && verdicts.isEmpty() && city == null && q.isEmpty()

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding()) {
        // The bar: back, the title in the middle, filter and sort on the right.
        Box(Modifier.fillMaxWidth().height(56.dp).padding(horizontal = 16.dp)) {
            IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.align(Alignment.CenterStart)) { nav.pop() }
            Text(if (visitsTab) "Your visits" else "Your spots", style = Typo.headline, color = E.ink, modifier = Modifier.align(Alignment.Center))
            Row(Modifier.align(Alignment.CenterEnd), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Box {
                    IconCircle(Icons.Filled.FilterList, if (city == null) "Filter" else "Filter, 1 on") { filterOpen = true }
                    DropdownMenu(filterOpen, { filterOpen = false }, containerColor = E.solidGlass) {
                        DropdownMenuItem({ Text("Everywhere", color = if (city == null) E.link else E.ink) }, { city = null; filterOpen = false })
                        all.map { it.place.cityKey }.filter { it.isNotEmpty() && it != "Elsewhere" }.distinct().sorted().forEach { c ->
                            DropdownMenuItem({ Text(c, color = if (city == c) E.link else E.ink) }, { city = c; filterOpen = false })
                        }
                    }
                }
                Box {
                    IconCircle(Icons.Filled.SwapVert, "Sort") { sortOpen = true }
                    DropdownMenu(sortOpen, { sortOpen = false }, containerColor = E.solidGlass) {
                        if (!visitsTab) {
                            SpotOrder.entries.forEach { o -> DropdownMenuItem({ Text(o.title, color = if (order == o) E.link else E.ink) }, { order = o; sortOpen = false }) }
                            HorizontalDivider(color = E.line)
                            Text("Group by", style = Typo.footnote, color = E.ink3, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
                            GroupBy.entries.forEach { g -> DropdownMenuItem({ Text(g.title, color = if (group == g) E.link else E.ink) }, { group = g; sortOpen = false }) }
                        } else VisitOrder.entries.forEach { o -> DropdownMenuItem({ Text(o.title, color = if (visitOrder == o) E.link else E.ink) }, { visitOrder = o; sortOpen = false }) }
                    }
                }
            }
        }
        LazyColumn(Modifier.fillMaxSize(), contentPadding = androidx.compose.foundation.layout.PaddingValues(start = 20.dp, end = 20.dp, top = 8.dp, bottom = 40.dp)) {
            item {
                Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    // Search, as a glass capsule like Home's.
                    Row(Modifier.fillMaxWidth().heightIn(min = 46.dp).glass(RoundedCornerShape(50), dark = false, shadow = false).padding(start = 16.dp, end = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Filled.Search, null, tint = E.ink2, modifier = Modifier.size(18.dp))
                        BasicTextField(query, { query = it }, Modifier.weight(1f), singleLine = true, textStyle = Typo.body.copy(color = E.ink), cursorBrush = SolidColor(Ember.ember),
                            decorationBox = { inner -> Box { if (query.isEmpty()) Text(if (visitsTab) "Search your visits" else "Search your spots", style = Typo.body, color = E.ink2); inner() } })
                        if (query.isNotEmpty()) Icon(Icons.Filled.Cancel, "Clear search", tint = E.ink3, modifier = Modifier.size(28.dp).press({ query = "" }).padding(4.dp))
                    }
                    if (kinds.size > 1) Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Chip("All", kind == null) { kindKey = null }
                        kinds.forEach { e -> Chip(e.plural, kind == e) { kindKey = if (kind == e) null else e.key } }
                    }
                    // Every verdict with its count: tap to show only those, tap more to add them.
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Verdict.entries.sortedByDescending { it.value }.forEach { r ->
                            val on = r.value in verdicts
                            Row(
                                Modifier.heightIn(min = 34.dp).then(if (on) Modifier.background(E.selectedFill, RoundedCornerShape(50)) else Modifier.glass(RoundedCornerShape(50), dark = false, shadow = false))
                                    .press({ if (on) verdicts.remove(r.value) else verdicts.add(r.value) }).padding(horizontal = 12.dp),
                                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                RatingMark(r, 16.dp)
                                Text("${r.word} ${chipCounts[r] ?: 0}", style = Typo.sys(14f, FontWeight.SemiBold), color = if (on) E.selectedText else E.ink)
                            }
                        }
                    }
                    if (city != null) Row(Modifier.heightIn(min = 34.dp).glass(RoundedCornerShape(50), dark = false, shadow = false).press({ city = null }).padding(horizontal = 14.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(city!!, style = Typo.subheadlineBold, color = E.ink); Icon(Icons.Filled.Close, "Remove filter", tint = E.ink2, modifier = Modifier.size(12.dp))
                    }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Segment(listOf(false to "Spots", true to "Visits"), visitsTab, { visitsTab = it })
                        Spacer(Modifier.weight(1f))
                        val n = if (visitsTab) visitList.size else spots.size
                        val sort = if (visitsTab) visitOrder.takeIf { it != VisitOrder.Recent }?.title else order.takeIf { it != SpotOrder.Ranked }?.title
                        Text(listOfNotNull(if (n == 1) "1 ${if (visitsTab) "visit" else "spot"}" else "$n ${if (visitsTab) "visits" else "spots"}", sort).joinToString(" · "), style = Typo.subheadline, color = E.ink2)
                    }
                    if ((visitsTab && visitList.isEmpty()) || (!visitsTab && spots.isEmpty()))
                        Text(if (all.isEmpty()) "No spots yet. Log your first one from Search." else "Nothing matches that. Loosen a filter or two.", style = Typo.body, color = E.ink2)
                }
            }
            if (!visitsTab) {
                if (group == GroupBy.None) {
                    val gutter = if (spots.size >= 100) 58.dp else if (spots.size >= 10) 42.dp else 26.dp
                    items(spots.size) { i -> SpotLineRow(spots[i], if (numbered) i + 1 else null, gutter, i < spots.size - 1) { nav.push(Route.Place(spots[i].place)) } }
                } else {
                    val sections = sections(spots, group)
                    sections.forEach { (title, rows) ->
                        item {
                            Row(Modifier.padding(top = 18.dp), verticalAlignment = Alignment.Bottom) {
                                Text(title, style = display(22f, -0.6f), color = E.ink, maxLines = 1, modifier = Modifier.weight(1f))
                                Text(if (rows.size == 1) "1 spot" else "${rows.size} spots", style = Typo.subheadline, color = E.ink2)
                            }
                        }
                        items(rows.size) { i -> SpotLineRow(rows[i], null, 0.dp, i < rows.size - 1) { nav.push(Route.Place(rows[i].place)) } }
                    }
                }
            } else {
                val days: List<Pair<String, List<VisitDto>>> = if (visitOrder == VisitOrder.Best) listOf("" to visitList.sortedWith(compareByDescending<VisitDto> { it.verdict }.thenByDescending { it.visitDate }))
                else visitList.groupBy { it.date }.toSortedMap(if (visitOrder == VisitOrder.Recent) reverseOrder() else naturalOrder()).map { (d, l) -> dayTitle(d) to l }
                days.forEachIndexed { di, (title, list) ->
                    if (title.isNotEmpty()) item {
                        Row(Modifier.padding(top = if (di == 0) 18.dp else 24.dp, bottom = 2.dp), verticalAlignment = Alignment.Bottom) {
                            Text(title, style = display(22f, -0.6f), color = E.ink, maxLines = 1, modifier = Modifier.weight(1f))
                            if (list.size > 1) Text("${list.size} visits", style = Typo.subheadline, color = E.ink2)
                        }
                    }
                    items(list.size) { i -> VisitLineRow(list[i], title.isEmpty(), i < list.size - 1) { nav.push(Route.Place(list[i].place)) } }
                }
            }
        }
    }
}

private fun sections(list: List<SpotLine>, group: GroupBy): List<Pair<String, List<SpotLine>>> {
    fun key(r: SpotLine) = when (group) {
        GroupBy.None -> ""
        GroupBy.Verdict -> r.rating.word
        GroupBy.Kind -> r.place.kind.plural
        GroupBy.City -> r.place.cityKey
        GroupBy.Area -> r.place.areaName ?: r.place.cityKey
        GroupBy.Cuisine -> r.place.realCuisine ?: r.place.kind.single
        GroupBy.Month -> com.adityavaidya.chili.data.parseDay(r.last).let { it.month.getDisplayName(java.time.format.TextStyle.FULL_STANDALONE, Locale.getDefault()) + " " + it.year }
    }
    val by = list.groupBy { key(it) }
    val keys = when (group) {
        GroupBy.Verdict -> by.keys.sortedByDescending { k -> Verdict.entries.first { it.word == k }.value }
        GroupBy.Month -> by.keys.sortedByDescending { k -> by[k]!!.maxOf { it.last } }
        GroupBy.Kind -> by.keys.sortedBy { k -> Experience.entries.indexOfFirst { it.plural == k } }
        else -> by.keys.sortedWith(compareByDescending<String> { by[it]!!.size }.thenBy { it })
    }
    return keys.map { it to by[it]!! }
}

@Composable
private fun SpotLineRow(r: SpotLine, number: Int?, gutter: androidx.compose.ui.unit.Dp, divider: Boolean, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().rowPress(onClick)) {
        Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            if (number != null) Box(Modifier.width(gutter), contentAlignment = Alignment.Center) {
                if (number == 1) Text("1", style = display(40f, -1.2f).copy(brush = hot(), shadow = Shadow(Ember.glow.copy(alpha = 0.55f), blurRadius = 30f)))
                else Text("$number", style = display(if (number >= 100) 30f else 40f, -1.2f), color = E.ink.copy(alpha = 0.3f), maxLines = 1)
            }
            Row(Modifier.weight(1f), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                PlaceThumb(r.place, Modifier.size(56.dp), corner = 16.dp)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                    Text(r.place.name, style = display(21f, -0.6f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(listOf(r.place.realCuisine ?: r.place.kind.single, r.place.area?.ifEmpty { null } ?: r.place.city.orEmpty()).filter { it.isNotEmpty() }.joinToString(" · "),
                        style = Typo.subheadline, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        RatingMark(r.rating, 15.dp)
                        Text(listOfNotNull(r.rating.word, if (r.visits > 1) "${r.visits} visits" else null, lastLine(com.adityavaidya.chili.data.parseDay(r.last))).joinToString(" · "),
                            style = Typo.sys(13f, FontWeight.Medium), color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(20.dp))
            }
        }
        if (divider) Box(Modifier.padding(start = (if (number != null) gutter + 14.dp else 0.dp) + 72.dp).fillMaxWidth().height(1.dp).background(E.line))
    }
}

@Composable
private fun VisitLineRow(v: VisitDto, dated: Boolean, divider: Boolean, onClick: () -> Unit) {
    Column(Modifier.fillMaxWidth().rowPress(onClick)) {
        Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            PlaceThumb(v.place, Modifier.size(64.dp), corner = 16.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(v.place.name, style = display(21f, -0.6f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(listOfNotNull(if (dated) com.adityavaidya.chili.data.parseDay(v.visitDate).format(shortDay) else null, v.moment, v.place.area).filter { it.isNotEmpty() }.joinToString(" · "),
                    style = Typo.subheadline, color = E.ink2, maxLines = 1)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    RatingMark(v.rating, 15.dp)
                    Text((listOf(v.rating.word) + v.vibes.take(2)).joinToString(" · "), style = Typo.sys(13f, FontWeight.Medium), color = E.ink2, maxLines = 1)
                }
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(20.dp))
        }
        if (divider) Box(Modifier.padding(start = 80.dp).fillMaxWidth().height(1.dp).background(E.line))
    }
}
