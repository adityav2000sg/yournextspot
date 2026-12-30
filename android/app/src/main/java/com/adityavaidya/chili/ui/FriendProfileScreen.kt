package com.adityavaidya.chili.ui

import android.widget.Toast
import androidx.compose.foundation.Image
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.R
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.FriendProfile
import com.adityavaidya.chili.data.FriendVisit
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.Person
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.cityKey
import com.adityavaidya.chili.data.parseDay
import com.adityavaidya.chili.data.pretty
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.temporal.ChronoUnit

/** What a profile shows: from the server or, until it answers, from the feed already on the phone. */
private data class FriendSummary(
    val sharing: Boolean,
    val spots: Int, val cities: Int, val monthSpots: Int,
    val since: LocalDate?,
    val cityRows: List<FriendProfile.CityRow>,
    val type: FriendProfile.TypeInfo?,
    val favourites: List<PlaceDto>,
    val visits: List<FriendVisit>,
    val bothBeen: List<FriendProfile.BothBeen>,
    val bothCount: Int,
    val partial: Boolean,
) {
    companion object {
        fun of(p: FriendProfile) = FriendSummary(
            p.sharing, p.stats?.spots ?: 0, p.stats?.cities ?: 0, p.stats?.thisMonthSpots ?: 0,
            p.stats?.since?.let { runCatching { parseDay(it) }.getOrNull() },
            p.cities.sortedByDescending { it.spots }, p.type, p.favourites,
            p.visits.sortedByDescending { it.visitDate }, p.bothBeen, maxOf(p.bothBeenCount, p.bothBeen.size), false,
        )

        fun local(id: String): FriendSummary {
            val vs = ChiliApp.store.feed.value.filter { it.friend.id == id }.sortedByDescending { it.visitDate }
                .map { FriendVisit(it.visitId, it.place, it.verdict, it.note, it.visitDate, it.createdAt) }
            val now = LocalDate.now()
            val rows = vs.filter { it.place.cityKey != "Elsewhere" }.groupBy { it.place.cityKey }
                .map { (k, l) -> FriendProfile.CityRow(k, l.first().place.country, l.map { Outlet.key(it.place) }.toSet().size) }
                .sortedByDescending { it.spots }
            return FriendSummary(
                true, vs.map { Outlet.key(it.place) }.toSet().size, rows.size,
                vs.filter { parseDay(it.visitDate).let { d -> d.year == now.year && d.month == now.month } }.map { Outlet.key(it.place) }.toSet().size,
                vs.lastOrNull()?.let { parseDay(it.visitDate) }, rows, null,
                vs.filter { it.verdict == Verdict.Obsessed.value }.map { it.place }.distinctBy { it.key },
                vs, emptyList(), 0, true,
            )
        }
    }
}

/**
 * The iPhone's FriendProfileView: their face and name, their eating type, their numbers, a map of their spots, their
 * cities (tap one to see only that city), what they're obsessed with, where you've both been, and their recent spots.
 */
@Composable
fun FriendProfileScreen(nav: Nav, id: String, name: String) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val friends by store.friends.collectAsState()
    var loaded by remember { mutableStateOf<FriendSummary?>(null) }
    var menu by remember { mutableStateOf(false) }
    var reporting by remember { mutableStateOf(false) }
    var blocking by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    var showAll by remember { mutableStateOf(false) }
    var bothAll by remember { mutableStateOf(false) }
    var city by remember { mutableStateOf<String?>(null) }
    LaunchedEffect(id) { if (!store.demo) runCatching { store.friendProfile(id) }.onSuccess { loaded = FriendSummary.of(it) } }
    val fromFeed = remember(id) { FriendSummary.local(id) }
    val s = loaded ?: fromFeed
    val isFriend = friends.friends.any { it.id == id }
    fun inCity(p: PlaceDto) = city?.let { p.cityKey == it || p.city == it } ?: true
    val first = name.split(" ").firstOrNull() ?: name

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).height(48.dp), contentAlignment = Alignment.Center) {
            IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.align(Alignment.CenterStart), size = 44.dp) { nav.pop() }
            Text(name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 60.dp))
            if (isFriend) Box(Modifier.align(Alignment.CenterEnd)) {
                IconCircle(Icons.Filled.MoreHoriz, "Report or block $name", size = 44.dp) { menu = true }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem({ Text("Report") }, { menu = false; reporting = true })
                    DropdownMenuItem({ Text("Block", color = Ember.emberLo) }, { menu = false; blocking = true })
                    DropdownMenuItem({ Text("Remove friend") }, { menu = false; removing = true })
                }
            }
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding().padding(horizontal = 16.dp).padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(22.dp),
        ) {
            // Header: face, name, since, eating type.
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    Avatar(name, id, 72.dp)
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(name, style = display(28f), color = E.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
                        if (s.since != null && !s.partial) Text(
                            "On Chili since " + s.since.month.getDisplayName(java.time.format.TextStyle.FULL, java.util.Locale.UK) + " ${s.since.year}",
                            style = Typo.subheadline, color = E.ink2,
                        )
                    }
                }
                s.type?.let { t ->
                    val f = CardFinish.of(t.key)
                    Column(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp))
                            .background(Brush.radialGradient(listOf(f.glow.copy(alpha = 0.45f), f.base), radius = 520f))
                            .padding(18.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Image(painterResource(R.drawable.chili_logo), null, Modifier.height(12.dp), colorFilter = ColorFilter.tint(f.sub))
                            Text("Eating type", style = Typo.sys(12f, FontWeight.SemiBold), color = f.sub)
                        }
                        Text(t.name, style = display(24f), color = f.ink)
                    }
                }
            }
            when {
                !isFriend && friends.friends.isNotEmpty() -> ProfileNote("You're not friends any more, so their spots are hidden.")
                !s.sharing -> ProfileNote("Keeps their visits to themselves.")
                else -> {
                    // Numbers.
                    Box {
                        Row(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(22.dp)).padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                            ProfileStat(s.spots, if (s.spots == 1) "spot" else "spots", Modifier.weight(1f))
                            Box(Modifier.width(1.dp).height(34.dp).background(E.line))
                            ProfileStat(s.cities, if (s.cities == 1) "city" else "cities", Modifier.weight(1f))
                            Box(Modifier.width(1.dp).height(34.dp).background(E.line))
                            ProfileStat(s.monthSpots, "this month", Modifier.weight(1f))
                        }
                    }
                    if (s.partial) Text("From their latest posts", style = Typo.sys(11f), color = E.ink3, modifier = Modifier.padding(start = 14.dp).padding(top = 0.dp))
                    // Map of their spots, framed on the picked city or their busiest one.
                    val pins = s.visits.distinctBy { it.place.key }.filter { it.place.lat != null && it.place.lng != null }
                    if (pins.isNotEmpty()) {
                        val main = city?.let { c -> pins.filter { inCity(it.place) } }?.ifEmpty { null }
                            ?: pins.groupBy { it.place.cityKey }.maxBy { it.value.size }.value
                        val region = regionFor(main.map { it.place }, pad = 1.5, min = 0.04)
                        ChiliMap(
                            region, Modifier.fillMaxWidth().height(180.dp).clip(RoundedCornerShape(22.dp)), animate = true, animateMs = 800,
                            pins = pins.map { v -> MapPin(v.place.key, v.place.lat!!, v.place.lng!!) { Box(Modifier.alpha(if (inCity(v.place)) 1f else 0.3f)) { KindPin(v.place.kind) } } },
                        )
                    }
                    if (s.cityRows.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        EmberTitle("Cities")
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            s.cityRows.forEach { c ->
                                val on = city == c.name
                                Row(
                                    Modifier.press({ city = if (on) null else c.name; showAll = false }).clip(CircleShape)
                                        .background(if (on) E.selectedFill else E.solidGlass).heightIn(min = 36.dp).padding(horizontal = 12.dp),
                                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp),
                                ) {
                                    val fl = flagEmoji(c.country.orEmpty())
                                    if (fl.isNotEmpty()) Text(fl)
                                    Text(c.name, style = Typo.subheadlineBold, color = if (on) E.selectedText else E.ink)
                                    Text("${c.spots}", style = Typo.sys(13f, FontWeight.Medium), color = if (on) E.selectedText.copy(alpha = 0.8f) else E.ink2)
                                }
                            }
                        }
                    }
                    val favs = s.favourites.filter { inCity(it) }.take(12)
                    if (favs.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        EmberTitle("Obsessed with")
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            favs.forEach { p ->
                                Column(Modifier.width(150.dp).press({ nav.push(Route.Place(p)) }), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    PlaceThumb(p, Modifier.width(150.dp).height(100.dp), corner = 14.dp)
                                    Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                    Text(p.area?.ifBlank { null } ?: p.city.orEmpty(), style = Typo.caption, color = E.ink2, maxLines = 1)
                                }
                            }
                        }
                    }
                    if (s.bothBeen.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            EmberTitle("You've both been", Modifier.weight(1f))
                            if (s.bothCount > 3 && !bothAll) Text(
                                "See all ${s.bothCount}", style = Typo.subheadlineBold, color = E.kicker,
                                modifier = Modifier.heightIn(min = 44.dp).press({ bothAll = true }).padding(vertical = 12.dp),
                            )
                        }
                        Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(22.dp))) {
                            val rows = if (bothAll) s.bothBeen else s.bothBeen.take(3)
                            rows.forEachIndexed { i, b ->
                                if (i > 0) Hairline(Modifier.padding(start = 70.dp))
                                BothBeenRow(first, b) { nav.push(Route.Place(b.place)) }
                            }
                        }
                    }
                    // Recent spots.
                    val visits = s.visits.filter { inCity(it.place) }
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        EmberTitle(city?.let { "Recent in $it" } ?: "Recent spots")
                        if (visits.isEmpty()) Text(if (city == null) "Nothing logged yet." else "Nothing in $city yet.", style = Typo.subheadline, color = E.ink2)
                        else {
                            Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(22.dp))) {
                                val shown = if (showAll) visits else visits.take(8)
                                shown.forEachIndexed { i, v ->
                                    if (i > 0) Hairline(Modifier.padding(start = 60.dp))
                                    CompactVisitRow(v) { nav.push(Route.Place(v.place, v.visitId)) }
                                }
                            }
                            if (visits.size > 8 && !showAll) Text(
                                "Show all ${visits.size}", style = Typo.subheadlineBold, color = E.kicker,
                                modifier = Modifier.heightIn(min = 44.dp).press({ showAll = true }).padding(vertical = 12.dp),
                            )
                        }
                    }
                }
            }
        }
    }

    if (reporting) ReportDialog(name, onDismiss = { reporting = false }) { reason ->
        reporting = false
        scope.launch {
            runCatching { store.report(id, null, reason, null) }
            Toast.makeText(context, "Thanks. We'll look at it within 24 to 48 hours.", Toast.LENGTH_SHORT).show()
        }
    }
    if (blocking) AlertDialog(
        onDismissRequest = { blocking = false },
        text = { Text("Block $name? You'll stop being friends and won't see each other's visits.") },
        confirmButton = { TextButton({ blocking = false; scope.launch { runCatching { store.block(id) }; nav.pop() } }) { Text("Block", color = Ember.emberLo) } },
        dismissButton = { TextButton({ blocking = false }) { Text("Cancel") } },
        containerColor = E.card,
    )
    if (removing) AlertDialog(
        onDismissRequest = { removing = false },
        title = { Text("Remove $name?") },
        text = { Text("You'll stop seeing each other's spots.") },
        confirmButton = { TextButton({ removing = false; scope.launch { runCatching { store.removeFriend(Person(id, name)) }; nav.pop() } }) { Text("Remove", color = Ember.emberLo) } },
        dismissButton = { TextButton({ removing = false }) { Text("Cancel") } },
        containerColor = E.card,
    )
}

@Composable
private fun ProfileStat(n: Int, label: String, modifier: Modifier) {
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text("%,d".format(n), style = display(26f), color = E.ink)
        Text(label, style = Typo.caption, color = E.ink2)
    }
}

@Composable
private fun ProfileNote(t: String) {
    Text(t, style = Typo.body, color = E.ink2, modifier = Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(22.dp)).padding(18.dp))
}

private fun whenLine(day: String): String {
    val d = parseDay(day)
    val n = ChronoUnit.DAYS.between(d, LocalDate.now())
    return when {
        n <= 0L -> "Today"
        n == 1L -> "Yesterday"
        n < 7L -> "${n}d"
        else -> d.pretty()
    }
}

/** One friend visit as a single line: thumbnail, place, verdict, when. */
@Composable
private fun CompactVisitRow(v: FriendVisit, onClick: () -> Unit) {
    val r = Verdict.of(v.verdict)
    Row(
        Modifier.fillMaxWidth().rowPress(onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        PlaceThumb(v.place, Modifier.size(44.dp), corner = 10.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(v.place.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                RatingMark(r, 14.dp)
                Text(r.word, style = Typo.sys(12f, FontWeight.Medium), color = E.ink)
                Text("· " + (v.place.city?.ifBlank { null } ?: v.place.area.orEmpty()), style = Typo.caption, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        Text(whenLine(v.visitDate), style = Typo.caption, color = E.ink2)
    }
}

/** One place you've both been: both verdicts, and how often when it's more than once. */
@Composable
private fun BothBeenRow(first: String, b: FriendProfile.BothBeen, onClick: () -> Unit) {
    fun part(who: String, v: Int?, n: Int?): String? = v?.let { "$who: ${Verdict.of(it).word}" + if ((n ?: 0) > 1) " ×$n" else "" }
    val line = listOfNotNull(part("You", b.mine, b.myVisits), part(first, b.theirs, b.theirVisits)).joinToString(" · ")
    Row(
        Modifier.fillMaxWidth().rowPress(onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        PlaceThumb(b.place, Modifier.size(44.dp), corner = 12.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(b.place.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(line, style = Typo.caption, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
    }
}

private fun flagEmoji(cc: String): String {
    val c = cc.trim().uppercase()
    if (c.length != 2 || !c.all { it in 'A'..'Z' }) return ""
    return String(Character.toChars(0x1F1E6 + (c[0] - 'A'))) + String(Character.toChars(0x1F1E6 + (c[1] - 'A')))
}

private val reportReasons = listOf("inappropriate" to "Inappropriate", "spam" to "Spam", "harassment" to "Harassment", "misleading" to "Misleading", "other" to "Something else")

/** What's wrong with their account: one tap sends it. */
@Composable
private fun ReportDialog(name: String, onDismiss: () -> Unit, send: (reason: String) -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = E.card,
        title = { Text("What's wrong with $name's account?", style = Typo.headline, color = E.ink) },
        text = {
            Column {
                reportReasons.forEach { (k, label) ->
                    Text(label, style = Typo.body, color = E.ink, modifier = Modifier.fillMaxWidth().rowPress { send(k) }.padding(vertical = 12.dp))
                }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onDismiss) { Text("Cancel", color = E.ink) } },
    )
}
