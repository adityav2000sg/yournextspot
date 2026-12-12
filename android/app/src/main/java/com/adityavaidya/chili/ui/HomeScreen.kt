package com.adityavaidya.chili.ui

import androidx.compose.material.icons.outlined.CalendarMonth
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.Casino
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.outlined.Explore
import androidx.compose.material.icons.outlined.FileDownload
import androidx.compose.material.icons.outlined.Flag
import androidx.compose.material.icons.outlined.Group
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.City
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityKey
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.TemporalAdjusters
import java.util.Locale

/** Room between Ember sections. */
private val SECTION = 48.dp
private val MARGIN = 20.dp
const val HERO_HEIGHT = 560

/**
 * Home, in Ember (the iPhone's HomeView): the map is the screen, with search and filters on glass over it; four round
 * actions under it; then each section its own shape. A section with nothing in it isn't there at all.
 */
@Composable
fun HomeScreen(nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val wants by store.wantToGo.collectAsState()
    val cityId by store.cityId.collectAsState()
    val scroll = rememberScrollState()
    val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
    var naming by remember { mutableStateOf(false) }
    val empty = visits.isEmpty() && wants.isEmpty()
    val city = remember(visits, wants, cityId) { store.city(visits, cityId) }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = TabBarClearance)) {
            if (empty) {
                TopBar(if (city.id.isEmpty()) "Your spots" else city.name, LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.getDefault())), nav, Modifier.padding(horizontal = MARGIN).padding(top = top + 8.dp))
                Spacer(Modifier.height(20.dp))
                HomeEmpty(nav, Modifier.padding(horizontal = MARGIN))
                ListsShelf(nav) { naming = true }
            } else {
                HomeHero(top, city, nav)
                HomeActions(nav, Modifier.padding(horizontal = 12.dp).padding(top = 22.dp))
                if (visits.isNotEmpty()) {
                    Column(Modifier.padding(top = SECTION), verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        val cityVisits = visits.filter { it.place.cityKey == city.id }
                        val title = if (cityVisits.isEmpty() || cityVisits.size == visits.size) "Lately" else "Lately in ${city.name}"
                        EmberTitle(title, Modifier.padding(horizontal = MARGIN).rowPress { nav.push(Route.Spots(null, visits = true)) }, count = "${visits.size} ${if (visits.size == 1) "visit" else "visits"}")
                        LatelyCarousel(visits, cityVisits, city, nav)
                        VisitStrip(visits, Modifier.padding(horizontal = MARGIN).padding(top = 14.dp)) { nav.push(Route.Spots(null, visits = true)) }
                    }
                    BestOfCard(visits, city, nav, Modifier.padding(top = SECTION))
                }
                ListsShelf(nav) { naming = true }
                MakeItYours(nav, Modifier.padding(horizontal = MARGIN).padding(top = SECTION))
            }
            Spacer(Modifier.height(32.dp))
        }
        // Once the map has scrolled away, the clock gets a char backdrop so nothing reads under it.
        val under = empty || scroll.value > with(androidx.compose.ui.platform.LocalDensity.current) { (HERO_HEIGHT.dp - top - 60.dp).toPx() }
        if (under) Box(Modifier.fillMaxWidth().height(top).background(E.char))
    }
    if (naming) ListNameDialog(onDismiss = { naming = false }) { name ->
        naming = false
        val id = store.newList(name)
        nav.push(Route.ListDetail(id))
    }
}

/** The empty Home's title bar: the day, your city with a pin, search and your profile. */
@Composable
private fun TopBar(title: String, subtitle: String, nav: Nav, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(subtitle, style = Typo.subheadline, color = E.ink2)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Icon(Icons.Filled.LocationOn, null, tint = E.primaryText, modifier = Modifier.size(20.dp))
                FitText(title, display(34f), color = E.ink)
            }
        }
        IconCircle(Icons.Filled.Search, "Search and add") { nav.push(Route.Search) }
        ProfileCircle(nav, size = 40, ember = true)
    }
}

/** Your initial in a glass circle (ember on the empty Home); opens You. */
@Composable
fun ProfileCircle(nav: Nav, size: Int = 44, ember: Boolean = false) {
    val me by ChiliApp.store.me.collectAsState()
    val n = me?.displayName?.firstOrNull()
    Box(
        Modifier.size(size.dp).press({ nav.push(Route.Settings) }, scale = 0.92f)
            .then(if (ember) Modifier.emberFill(CircleShape, glow = false) else Modifier.glass(CircleShape, dark = false)),
        contentAlignment = Alignment.Center,
    ) {
        if (n != null) Text(n.uppercase(), style = Typo.sys(17f, FontWeight.SemiBold), color = if (ember) Color.White else E.ink)
        else Icon(Icons.Filled.Person, "Profile", tint = if (ember) Color.White else E.ink, modifier = Modifier.size(20.dp))
    }
}

/** The map with search and the filter chips floating on it. The best few spots show their photo. */
@Composable
private fun HomeHero(top: androidx.compose.ui.unit.Dp, city: City, nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val wants by store.wantToGo.collectAsState()
    var kind by rememberSaveable(city.id) { mutableStateOf<Experience?>(null) }
    val best = remember(visits) { store.bestRatings(visits) }
    val visited = remember(visits) { visits.map { it.place }.distinctBy { it.key } }
    val kinds = Experience.entries.filter { e -> visited.any { it.kind == e } }
    val stars = remember(visits, kind, city.id) {
        Experience.entries.flatMap { store.ranked(it, visits) }
            .filter { best[it.key] == Verdict.Obsessed && (it.cityKey == city.id || city.id.isEmpty()) && (kind == null || it.kind == kind) }
            .take(3)
    }
    val starKeys = stars.map { it.key }.toSet()
    val shownVisited = visited.filter { kind == null || it.kind == kind }
    val shownWants = wants.filter { w -> visited.none { it.key == w.key } && (kind == null || w.kind == kind) }
    val pins = buildList {
        shownWants.forEach { p -> if (p.lat != null) add(MapPin("w" + p.key, p.lat, p.lng!!) { EmberPin(p.kind, hollow = true) }) }
        shownVisited.filter { it.key !in starKeys }.forEach { p ->
            if (p.lat != null) add(MapPin("v" + p.key, p.lat, p.lng!!) { EmberPin(p.kind, best[p.key], breathe = shownVisited.size <= 60) })
        }
        stars.forEach { p -> if (p.lat != null) add(MapPin("s" + p.key, p.lat, p.lng!!, bottom = true) { PhotoBubble(p) }) }
    }
    val region = Region(city.lat - city.span * 0.12, city.lng, city.span * 1.25, city.span)
    val shape = RoundedCornerShape(bottomStart = 34.dp, bottomEnd = 34.dp)
    Box(Modifier.fillMaxWidth().height(HERO_HEIGHT.dp)) {
        Box(Modifier.fillMaxSize().clip(shape).press({ nav.push(Route.Map) }, scale = 1f, haptic = false)) {
            ChiliMap(region, Modifier.fillMaxSize(), pins = pins)
            // Night only: a little darkness under the status bar. By day the map runs clean to the top.
            Box(Modifier.fillMaxWidth().height(top + 90.dp).background(Brush.verticalGradient(listOf(E.mapTop, Color.Transparent))))
        }
        Column(Modifier.padding(top = top + 6.dp).padding(horizontal = 14.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                Row(
                    Modifier.weight(1f).height(44.dp).press({ nav.push(Route.Search) }).glass(CircleShape, dark = false).padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Icon(Icons.Filled.Search, null, tint = E.ink2, modifier = Modifier.size(19.dp))
                    Text("Search spots, areas, dishes", style = Typo.body, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
                ProfileCircle(nav)
            }
            Row(Modifier.horizontalScroll(androidx.compose.foundation.rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip("All ${store.spotCount}", kind == null, overImagery = true) { kind = null }
                if (kinds.size > 1) kinds.forEach { e -> Chip(e.title, kind == e, overImagery = true) { kind = if (kind == e) null else e } }
            }
        }
    }
}

/** The four round actions under the map. */
@Composable
private fun HomeActions(nav: Nav, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth(), verticalAlignment = Alignment.Top) {
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { RoundAction(Icons.Filled.Add, "Log it", primary = true) { nav.push(Route.Search) } }
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { RoundAction(Icons.Outlined.Explore, "Recommend") { nav.push(Route.Pick(instant = true)) } }
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { RoundAction(Icons.Filled.Casino, "Surprise") { nav.push(Route.Pick(instant = false)) } }
        Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { RoundAction(Icons.Outlined.Flag, "Showdown") { nav.push(Route.Showdown()) } }
    }
}

/** Recent visits as tall picture cards you swipe through. */
@Composable
private fun LatelyCarousel(visits: List<VisitDto>, cityVisits: List<VisitDto>, city: City, nav: Nav) {
    val shown = (cityVisits.ifEmpty { visits }).take(12)
    LazyRow(contentPadding = PaddingValues(horizontal = MARGIN), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        items(shown, key = { it.clientKey }) { v ->
            val elsewhere = if (v.place.cityKey == city.id || v.place.cityKey == "Elsewhere") null else v.place.cityKey
            LatelyTile(v, elsewhere, Modifier.press({ nav.push(Route.Place(v.place)) }))
        }
    }
}

/** A Lately photo tile: the picture, with the name and verdict on the fade. Looks the same in both modes. */
@Composable
fun LatelyTile(v: VisitDto, elsewhere: String?, modifier: Modifier = Modifier) {
    Box(modifier.size(132.dp, 168.dp).clip(RoundedCornerShape(24.dp)), contentAlignment = Alignment.BottomStart) {
        PlaceThumb(v.place, Modifier.fillMaxSize(), corner = 0.dp, hero = true)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.75f))))
        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            if (elsewhere != null) Text(elsewhere, style = Typo.sys(12f, FontWeight.SemiBold), color = Color.White.copy(alpha = 0.75f), maxLines = 1)
            Text(v.place.name, style = display(17f, -0.4f), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(v.rating.short, style = Typo.sys(13f, FontWeight.SemiBold), color = nightText(v.rating))
        }
    }
}

/** The verdict's word colour at night (photo cards look the same in both modes). */
fun nightText(v: Verdict): Color = when (v) {
    Verdict.Never -> Color(0xFFF7EEE6).copy(alpha = 0.4f)
    Verdict.Meh -> Color(0xFFA89892)
    Verdict.Solid -> Color(0xFFFFC46B)
    Verdict.GoBack -> Color(0xFFFF9A6E)
    Verdict.Obsessed -> Color(0xFFFF6A5A)
}

/** Your weekly run: weeks in a row with a visit, and whether this week has one yet. */
fun streak(visits: List<VisitDto>, now: LocalDate = LocalDate.now()): Pair<Int, Boolean> {
    val starts = visits.map { it.date.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)) }.toSet()
    var week = now.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
    val thisWeek = week in starts
    if (!thisWeek) week = week.minusWeeks(1)
    var n = 0
    while (week in starts) { n++; week = week.minusWeeks(1) }
    return n to thisWeek
}

/** "Every visit, day by day" as a strip of the last 35 days: quiet days short and grey, busy days tall and hot. */
@Composable
private fun VisitStrip(visits: List<VisitDto>, modifier: Modifier = Modifier, onTap: () -> Unit) {
    val today = LocalDate.now()
    val counts = (34 downTo 0).map { back -> val d = today.minusDays(back.toLong()); visits.count { it.date == d } }
    val start = today.minusDays(34)
    val (weeks, thisWeek) = streak(visits)
    Column(modifier.fillMaxWidth().rowPress(onTap), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text("Every visit, day by day", style = Typo.subheadlineBold, color = E.ink, modifier = Modifier.weight(1f))
            Text("${visits.size}", style = Typo.subheadlineBold, color = E.ink2)
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
        }
        Row(Modifier.fillMaxWidth().height(48.dp), verticalAlignment = Alignment.Bottom) {
            counts.forEach { n ->
                Box(Modifier.weight(1f), contentAlignment = Alignment.BottomCenter) {
                    Box(
                        Modifier
                            .then(if (n >= 2) Modifier.shadow(6.dp, CircleShape, ambientColor = Ember.glow.copy(alpha = 0.6f), spotColor = Ember.glow.copy(alpha = 0.6f)) else Modifier)
                            .size(6.dp, if (n == 0) 8.dp else if (n == 1) 28.dp else 48.dp).clip(CircleShape)
                            .then(if (n >= 2) Modifier.background(Ember.fill) else Modifier.background(if (n == 1) Color(0xFFFF6A3D) else E.ink.copy(alpha = 0.16f)))
                    )
                }
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(start.format(DateTimeFormatter.ofPattern("d MMM", Locale.getDefault())), style = Typo.footnote, color = E.ink3)
            Spacer(Modifier.weight(1f))
            if (weeks >= 2) {
                Text(if (thisWeek) "$weeks weeks in a row" else "$weeks weeks in a row. Keep it going", style = Typo.sys(13f, FontWeight.SemiBold), color = E.primary)
                Spacer(Modifier.weight(1f))
            }
            Text("Today", style = Typo.footnote, color = E.ink3)
        }
    }
}

/** Your top three, per kind of spot: number one full-bleed with a giant hot 1, then two and three. */
@Composable
private fun BestOfCard(visits: List<VisitDto>, city: City, nav: Nav, modifier: Modifier = Modifier) {
    val store = ChiliApp.store
    val rankings by store.rankings.collectAsState()
    var kind by rememberSaveable { mutableStateOf<Experience?>(null) }
    fun here(e: Experience) = store.ranked(e, visits, rankings).filter { it.cityKey == city.id || city.id.isEmpty() }
    val kinds = Experience.entries.filter { here(it).isNotEmpty() }
    if (kinds.isEmpty()) return
    val current = if (kinds.size == 1) kinds[0] else kind?.takeIf { it in kinds }
    val best = store.bestRatings(visits)
    val overall: List<PlaceDto> = run {
        val b = HashMap<String, Int>()
        for (v in visits) { val k = Outlet.key(v.place); b[k] = maxOf(b[k] ?: 0, v.verdict) }
        kinds.flatMap { e -> here(e).mapIndexed { i, p -> p to i } }
            .sortedWith(compareByDescending<Pair<PlaceDto, Int>> { b[Outlet.key(it.first)] ?: 0 }.thenBy { it.second }.thenBy { it.first.name })
            .map { it.first }
    }
    val top = (current?.let { here(it) } ?: overall).take(3)
    fun caption(p: PlaceDto) = listOfNotNull(p.kind.single, p.areaName, best[p.key]?.word).filter { it.isNotEmpty() }.joinToString(" · ")
    Column(modifier, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(Modifier.padding(horizontal = MARGIN), verticalAlignment = Alignment.CenterVertically) {
            EmberTitle(if (city.id.isEmpty()) "Your best" else "Your best in ${city.name}", Modifier.weight(1f))
            if (store.spotCount > top.size) TextLink("Full ranking") { nav.push(Route.Spots(current, ranked = true)) }
        }
        if (kinds.size > 1) {
            Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = MARGIN), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip("Overall", current == null) { kind = null }
                kinds.forEach { e -> Chip(e.title, e == current) { kind = e } }
            }
        }
        top.firstOrNull()?.let { first ->
            Box(
                Modifier.padding(horizontal = MARGIN).fillMaxWidth().height(300.dp).press({ nav.push(Route.Place(first)) }).clip(RoundedCornerShape(30.dp)),
                contentAlignment = Alignment.BottomStart,
            ) {
                PlaceThumb(first, Modifier.fillMaxSize(), corner = 0.dp, hero = true)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.35f to Color.Transparent, 0.65f to Color.Black.copy(alpha = 0.45f), 1f to Color.Black.copy(alpha = 0.8f))))
                Row(Modifier.padding(start = 20.dp, end = 20.dp, bottom = 14.dp), verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("1", style = display(96f, -3f).copy(brush = hot(night = true), lineHeight = 96.sp), modifier = Modifier.offset(y = 14.dp))
                    Column(Modifier.padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        FitText(first.name, display(34f, -1.1f), color = Color.White, maxLines = 2)
                        Text(caption(first), style = Typo.sys(13.5f), color = Color.White.copy(alpha = 0.8f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
        Column(Modifier.padding(horizontal = MARGIN)) {
            top.drop(1).forEachIndexed { i, p ->
                Row(Modifier.fillMaxWidth().rowPress { nav.push(Route.Place(p)) }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text("${i + 2}", style = display(40f, -1.2f), color = E.ink.copy(alpha = 0.3f), modifier = Modifier.width(30.dp))
                    PlaceThumb(p, Modifier.size(56.dp), corner = 16.dp)
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(p.name, style = display(21f, -0.6f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        Text(caption(p), style = Typo.sys(13.5f), color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
            }
        }
        Box(Modifier.padding(horizontal = MARGIN)) {
            GlassButton("All ${store.spotCount} of your spots", trailingChevron = true) { nav.push(Route.Spots(null)) }
        }
    }
}

/** Your lists as decks: the Hit list first, then yours. "New list" sits in the heading. */
@Composable
private fun ListsShelf(nav: Nav, onNew: () -> Unit) {
    val store = ChiliApp.store
    val wants by store.wantToGo.collectAsState()
    val lists by store.myLists.collectAsState()
    val cityId by store.cityId.collectAsState()
    Column(Modifier.padding(top = SECTION), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Row(Modifier.padding(horizontal = MARGIN), verticalAlignment = Alignment.CenterVertically) {
            EmberTitle("Your lists", Modifier.weight(1f))
            EmberButton("New list", icon = Icons.Filled.Add, height = 36.dp, onClick = onNew)
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = MARGIN), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
            val hit = wants.filter { it.cityKey == cityId } + wants.filter { it.cityKey != cityId }
            ListDeck("Hit list", hit, Icons.Filled.Bookmark, Modifier.press({ nav.push(Route.ListDetail(com.adityavaidya.chili.data.Store.HIT_LIST)) }))
            lists.forEach { l -> ListDeck(l.name, l.places, Icons.Filled.Folder, Modifier.press({ nav.push(Route.ListDetail(l.id)) })) }
        }
    }
}

/** A list as a deck: its first photo with two darker layers peeking out above. */
@Composable
private fun ListDeck(name: String, places: List<PlaceDto>, icon: androidx.compose.ui.graphics.vector.ImageVector, modifier: Modifier = Modifier) {
    Column(modifier.width(136.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(Modifier.padding(top = 12.dp).width(136.dp).height(150.dp), contentAlignment = Alignment.TopCenter) {
            Box(Modifier.offset(y = (-12).dp).size(112.dp, 140.dp).clip(RoundedCornerShape(24.dp)).background(E.deckA))
            Box(Modifier.offset(y = (-6).dp).size(124.dp, 140.dp).clip(RoundedCornerShape(24.dp)).background(E.deckB))
            val shape = RoundedCornerShape(24.dp)
            Box(
                Modifier.size(136.dp, 150.dp).shadow(12.dp, shape, ambientColor = E.shadow.copy(alpha = 0.16f), spotColor = E.shadow.copy(alpha = 0.16f)).clip(shape).border(1.dp, E.line, shape),
                contentAlignment = Alignment.Center,
            ) {
                val first = places.firstOrNull()
                if (first != null) PlaceThumb(first, Modifier.fillMaxSize(), corner = 24.dp)
                else Box(Modifier.fillMaxSize().background(Ember.fill), contentAlignment = Alignment.Center) {
                    Icon(icon, null, tint = Color.White.copy(alpha = 0.85f), modifier = Modifier.size(30.dp))
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(name, style = Typo.subheadlineBold, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("${places.size} ${if (places.size == 1) "spot" else "spots"}", style = Typo.footnote, color = E.ink2)
        }
    }
}

/** "Make it yours": the set-up steps still worth doing, as full-width rows. Invite friends always stays. */
@Composable
private fun MakeItYours(nav: Nav, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val store = ChiliApp.store
    val me by store.me.collectAsState()
    val visits by store.visits.collectAsState()
    val rows = buildList<@Composable () -> Unit> {
        if (visits.size < 15) add {
            EmberRowLabel(Icons.Outlined.FileDownload, "Bring in your lists", Modifier.rowPress { nav.push(Route.PasteList) }, subtitle = "From Google Maps, Apple Maps or Notes")
        }
        add {
            EmberRowLabel(Icons.Outlined.CalendarMonth, "Find bookings in your calendar", Modifier.rowPress { nav.push(Route.Calendar) }, subtitle = "Chili asks how it was after you go")
        }
        add {
            EmberRowLabel(Icons.Outlined.Group, "Invite friends", Modifier.rowPress { shareInvite(context, me?.inviteUrl) }, subtitle = "See each other's spots and settle where to go")
        }
    }
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        EmberTitle("Make it yours")
        EmberRowGroup(rows)
    }
}

/** Shares your invite link, or the app's own when you're not signed in yet. */
fun shareInvite(context: android.content.Context, url: String?) {
    val link = url ?: "https://play.google.com/store/apps/details?id=com.adityavaidya.chili"
    val text = "I keep my spots on Chili. Add me: $link"
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Invite friends"))
}

/** First launch: nothing logged, nothing saved. A map waiting for its first pins. */
@Composable
private fun HomeEmpty(nav: Nav, modifier: Modifier = Modifier) {
    Column(modifier.emberSurface(RoundedCornerShape(30.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        ChiliMap(Region(1.3, 103.83, 0.5), Modifier.fillMaxWidth().height(220.dp).clip(RoundedCornerShape(20.dp)))
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text("Your map's looking hungry.", style = display(32f), color = E.ink)
            Text("Log the last great place you ate or drank at. Any city, any hour. Takes about 20 seconds.", style = Typo.body, color = E.ink2)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            QuickStart(Experience.Restaurant, "Last meal", "Restaurants", Modifier.weight(1f)) { nav.push(Route.Search) }
            QuickStart(Experience.Coffee, "Last café", "Cafés", Modifier.weight(1f)) { nav.push(Route.Search) }
            QuickStart(Experience.Bar, "Last drink", "Bars", Modifier.weight(1f)) { nav.push(Route.Search) }
        }
        EmberButton("Search any spot", icon = Icons.Filled.Search, wide = true) { nav.push(Route.Search) }
        TextLink("Or bring your list from Notes, Google or Apple Maps", Modifier.fillMaxWidth(), chevron = false, color = E.primaryText) { nav.push(Route.PasteList) }
    }
}

@Composable
private fun QuickStart(e: Experience, title: String, sub: String, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val t = e.tint
    Column(
        modifier.heightIn(min = 118.dp).press(onClick).clip(RoundedCornerShape(20.dp)).background(t.copy(alpha = 0.10f))
            .border(1.dp, t.copy(alpha = 0.15f), RoundedCornerShape(20.dp)).padding(14.dp),
    ) {
        Box(Modifier.size(40.dp).clip(CircleShape).background(t), contentAlignment = Alignment.Center) {
            KindIcon(e, if (e == Experience.Restaurant) Color.White else Color(0xFF1E1A16), Modifier.size(18.dp))
        }
        Spacer(Modifier.weight(1f).heightIn(min = 14.dp))
        Text(title, style = Typo.subheadlineBold, color = E.ink, maxLines = 1)
        Text(sub, style = Typo.footnote, color = E.ink2, maxLines = 1)
    }
}

