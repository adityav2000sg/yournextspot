package com.adityavaidya.chili.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.windowInsetsTopHeight
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.statusBars
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CreditCard
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.outlined.CalendarMonth
import androidx.compose.material.icons.outlined.WbSunny
import androidx.compose.material.icons.outlined.Wifi
import androidx.compose.material.icons.outlined.DirectionsCar
import androidx.compose.material.icons.outlined.ShoppingBag
import androidx.compose.material.icons.outlined.DeliveryDining
import androidx.compose.material.icons.automirrored.outlined.DirectionsWalk
import androidx.compose.material.icons.outlined.Eco
import androidx.compose.material.icons.outlined.Verified
import androidx.compose.material.icons.automirrored.outlined.Accessible
import androidx.compose.material.icons.outlined.AcUnit
import androidx.compose.material.icons.outlined.SmokeFree
import androidx.compose.material.icons.outlined.SmokingRooms
import androidx.compose.material.icons.outlined.Pets
import androidx.compose.material.icons.outlined.Payments
import androidx.compose.material.icons.outlined.Contactless
import androidx.compose.material.icons.outlined.IosShare
import androidx.compose.material.icons.outlined.Language
import androidx.compose.material.icons.outlined.Phone
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.OpeningHours
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.PlaceInfo
import com.adityavaidya.chili.data.PlaceInfoStore
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityName
import com.adityavaidya.chili.data.pretty
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

private const val HERO = 470
private val M = 20.dp

/**
 * The spot page, as on the iPhone (Ember): the photo edge to edge with the name where it fades, plain round actions,
 * then rows with fine lines, Good to know, Details with a small map, and your visits as posters.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun PlaceScreen(nav: Nav, place: PlaceDto, take: String? = null) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val visits by store.visits.collectAsState()
    val wants by store.wantToGo.collectAsState()
    val lists by store.myLists.collectAsState()
    val feed by store.feed.collectAsState()
    val history = remember(visits, place) { visits.filter { it.place.key == place.key }.sortedByDescending { it.visitDate } }
    var info by remember { mutableStateOf<PlaceInfo?>(null) }
    var loading by remember { mutableStateOf(true) }
    var showWeek by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf(false) }
    var menu by remember { mutableStateOf(false) }
    LaunchedEffect(place.key) { info = PlaceInfoStore.info(context, place); loading = false }
    val saved = wants.any { it.key == place.key } || lists.any { l -> l.places.any { it.key == place.key } }
    val cuisine = place.realCuisine ?: info?.cuisineName
    val hours = OpeningHours.parse(info?.hours)
    val scroll = rememberScrollState()
    val pastHero = with(LocalDensity.current) { scroll.value > (HERO - 140).dp.toPx() }

    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    fun directions() { open(if (place.lat != null) "geo:${place.lat},${place.lng}?q=" + Uri.encode(place.name) else "geo:0,0?q=" + Uri.encode(place.name + " " + place.cityName)) }
    fun share() {
        val v = history.firstOrNull()?.rating?.let { " My verdict: ${it.word}." } ?: ""
        val text = "${place.name}${place.cityName.takeIf { it.isNotEmpty() }?.let { ", $it" } ?: ""}.$v On Chili: https://play.google.com/store/apps/details?id=com.adityavaidya.chili"
        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Share"))
    }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize().verticalScroll(scroll).padding(bottom = 110.dp)) {
            // The hero: the photo, darker under the status bar, fading into char where the name sits.
            Box(Modifier.fillMaxWidth().height(HERO.dp)) {
                PlaceThumb(place, Modifier.fillMaxSize(), corner = 0.dp, hero = true)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0f to Color.Black.copy(alpha = 0.45f), 0.22f to Color.Transparent, 0.45f to Color.Transparent, 0.82f to E.char.copy(alpha = 0.8f), 1f to E.char)))
                Column(Modifier.align(Alignment.BottomStart).padding(horizontal = M).padding(bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    FitText(place.name, display(40f, -1.2f), color = E.ink, minScale = 0.6f, maxLines = 2)
                    Text(listOfNotNull(place.kind.single, cuisine, place.area?.ifEmpty { null } ?: place.cityName.ifEmpty { null }).joinToString(" · "), style = Typo.subheadline, color = E.ink2, maxLines = 1)
                    history.firstOrNull()?.let { v ->
                        Row(Modifier.padding(top = 2.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Box(Modifier.size(8.dp).clip(CircleShape).then(if (v.rating == Verdict.Obsessed) Modifier.background(Ember.fill) else Modifier.background(v.rating.emberText)))
                            Text(v.rating.word, style = Typo.sys(15f, FontWeight.Medium), color = E.ink)
                            Text("· " + if (history.size == 1) "been once" else "been ${history.size} times", style = Typo.sys(15f, FontWeight.Medium), color = E.ink2)
                        }
                    }
                }
            }
            // Plain round actions.
            Row(Modifier.fillMaxWidth().padding(horizontal = M).padding(top = 22.dp)) {
                Box(Modifier.weight(1f), contentAlignment = Alignment.Center) { RoundAction(Icons.Filled.Directions, "Directions") { directions() } }
                if (place.kind != Experience.Coffee) Box(Modifier.weight(1f), contentAlignment = Alignment.Center) {
                    RoundAction(Icons.Outlined.CalendarMonth, "Book") {
                        val site = info?.website
                        if (site != null && info?.tags?.get("reservation") != "no") open(if (site.startsWith("http")) site else "https://$site")
                        else open("https://www.google.com/search?q=" + Uri.encode("book a table ${place.name} ${place.area ?: place.cityName}"))
                    }
                }
                val phone = info?.phone
                Box(Modifier.weight(1f).alpha(if (phone == null) 0.45f else 1f), contentAlignment = Alignment.Center) {
                    RoundAction(Icons.Outlined.Phone, "Call") { phone?.let { open("tel:" + it.filter { c -> c in "+0123456789" }) } }
                }
                val site = info?.website
                val host = site?.lowercase().orEmpty()
                Box(Modifier.weight(1f).alpha(if (site == null) 0.45f else 1f), contentAlignment = Alignment.Center) {
                    RoundAction(Icons.Outlined.Language, if ("facebook" in host) "Facebook" else if ("instagram" in host) "Instagram" else "Website") {
                        site?.let { open(if (it.startsWith("http")) it else "https://$it") }
                    }
                }
            }
            // A friend's visit this page was opened from: their take first.
            feed.firstOrNull { it.visitId == take }?.let { v -> FriendTake(v, nav, Modifier.padding(horizontal = M).padding(top = 30.dp)) }
            // Rows with fine lines, not boxes.
            Column(Modifier.padding(horizontal = M).padding(top = 26.dp)) {
                Hairline()
                if (hours != null) {
                    val st = hours.status()
                    val turn by animateFloatAsState(if (showWeek) 180f else 0f, label = "week")
                    Row(Modifier.fillMaxWidth().rowPress { showWeek = !showWeek }.padding(vertical = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Hours", style = Typo.body, color = E.ink2)
                        Spacer(Modifier.weight(1f))
                        Text(st?.second ?: "See the week", style = Typo.body, color = if (st?.first == false) E.link else E.ink)
                        Icon(Icons.Filled.KeyboardArrowDown, null, tint = E.ink3, modifier = Modifier.size(18.dp).rotate(turn))
                    }
                    AnimatedVisibility(showWeek) {
                        val today = LocalDate.now().dayOfWeek.value - 1
                        Column(Modifier.padding(bottom = 14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            hours.rows.forEachIndexed { i, (day, h) ->
                                val on = i == today
                                Row {
                                    Text(day, style = Typo.sys(15f, if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) E.link else E.ink2, modifier = Modifier.width(48.dp))
                                    Spacer(Modifier.weight(1f))
                                    Text(h, style = Typo.sys(15f, if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) E.link else if (h == "Closed") E.ink3 else E.ink)
                                }
                            }
                            Text("Hours from OpenStreetMap. Worth a check before a long trip.", style = Typo.sys(13f), color = E.ink3, modifier = Modifier.padding(top = 2.dp))
                        }
                    }
                } else if (info?.hours != null) {
                    Line("Hours", info!!.hours!!.replace("; ", "\n"))
                } else {
                    Line("Hours", if (loading) "Checking…" else "Not listed")
                }
                usualOrder(history)?.let { (label, text) -> Hairline(); Line(label, text) }
                history.firstNotNullOfOrNull { it.cost }?.let { Hairline(); Line(if (history.size > 1) "You spend about" else "You spent", it) }
                history.firstOrNull()?.let { Hairline(); Line("Last went", it.date.pretty()) }
                info?.facts?.firstOrNull { it.text in setOf("Google Pay", "Contactless", "Card only", "Cash only") }?.let { Hairline(); Line("Pay", it.text) }
                feed.filter { it.place.key == place.key && it.visitId != take }.distinctBy { it.friend.id }.forEachIndexed { i, f ->
                    Hairline()
                    Row(Modifier.fillMaxWidth().rowPress { nav.push(Route.Friend(f.friend.id, f.friend.name)) }.padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Text(if (i == 0) "Friends" else "", style = Typo.body, color = E.ink2)
                        Spacer(Modifier.weight(1f))
                        Avatar(f.friend.name, f.friend.id, 28.dp)
                        Text("${f.friend.name.split(" ").first()} · ${f.rating.word}", style = Typo.body, color = E.ink, maxLines = 1)
                    }
                }
                Hairline()
            }
            // Other outlets of the same name you've been to or saved.
            val others = remember(visits, wants) { (visits.map { it.place } + wants).filter { it.key != place.key && Outlet.same(it, place) }.distinctBy { it.key } }
            if (others.isNotEmpty()) Column(Modifier.padding(horizontal = M).padding(top = 28.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("Also at", style = Typo.sys(12f, FontWeight.SemiBold), color = E.ink2)
                others.forEach { o ->
                    val n = visits.count { it.place.key == o.key }
                    Row(Modifier.fillMaxWidth().press({ nav.push(Route.Place(o)) }, scale = 0.98f).emberSurface(RoundedCornerShape(16.dp)).padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Filled.LocationOn, null, tint = place.kind.tint, modifier = Modifier.size(20.dp))
                        Column(Modifier.weight(1f)) {
                            Text(o.area?.ifEmpty { null } ?: o.name, style = Typo.headline, color = E.ink)
                            Text(if (n == 0) "On your list" else if (n == 1) "You've been once" else "You've been $n×", style = Typo.caption, color = E.ink2)
                        }
                        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
                    }
                }
            }
            // Good to know: mapped by people on OpenStreetMap.
            val facts = info?.facts.orEmpty()
            if (facts.isNotEmpty()) Column(Modifier.padding(horizontal = M).padding(top = 40.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                EmberTitle("Good to know")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    facts.forEach { f ->
                        Row(Modifier.heightIn(min = 34.dp).glass(CircleShape, shadow = false).padding(horizontal = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            Icon(factIcon(f.icon), null, tint = E.ink, modifier = Modifier.size(15.dp))
                            Text(f.text, style = Typo.sys(14f, FontWeight.Medium), color = E.ink)
                        }
                    }
                }
            }
            // Details: a small map and the address.
            Column(Modifier.padding(horizontal = M).padding(top = 40.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                EmberTitle("Details")
                if (place.lat != null && place.lng != null) {
                    Box(Modifier.fillMaxWidth().height(150.dp).clip(RoundedCornerShape(24.dp)).press({ directions() }, scale = 0.98f)) {
                        ChiliMap(Region(place.lat, place.lng, 0.006), Modifier.fillMaxSize(), pins = listOf(MapPin(place.key, place.lat, place.lng) { EmberPin(place.kind, history.firstOrNull()?.rating ?: Verdict.GoBack) }))
                    }
                }
                Column {
                    InfoRow("Address", info?.address ?: listOfNotNull(place.area?.ifEmpty { null }, place.cityName.ifEmpty { null }).joinToString(", ").ifEmpty { "Open in Maps" }) { directions() }
                    info?.instagram?.let { ig -> Hairline(); InfoRow("Instagram", "@" + ig.trimEnd('/').substringAfterLast("/")) { open(ig) } }
                }
            }
            // Your visits, newest first, as posters.
            if (history.isNotEmpty()) Column(Modifier.padding(horizontal = M).padding(top = 44.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                EmberTitle("Your visits")
                history.forEach { v -> VisitPoster(v, onEdit = { nav.push(Route.Log(place, v)) }, onDelete = { store.deleteVisit(v) }) }
            }
        }

        // The bar: round glass buttons straight on the photo; a char backdrop with the name once it's scrolled away.
        Column(Modifier.fillMaxWidth()) {
            Box(Modifier.fillMaxWidth().background(if (pastHero) E.char else Color.Transparent)) {
                Row(Modifier.statusBarsPadding().padding(horizontal = 16.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", overImagery = !pastHero) { nav.pop() }
                    Text(place.name, style = Typo.headline, color = E.ink, maxLines = 1, textAlign = TextAlign.Center, modifier = Modifier.weight(1f).alpha(if (pastHero) 1f else 0f))
                    IconCircle(Icons.Outlined.IosShare, "Share", overImagery = !pastHero) { share() }
                    IconCircle(if (saved) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder, if (saved) "Saved. Change lists" else "Save to a list", overImagery = !pastHero) { saving = true }
                }
            }
        }
        // Log it, on a fade.
        Box(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                .background(Brush.verticalGradient(0f to E.char.copy(alpha = 0f), 0.35f to E.char, 1f to E.char))
                .navigationBarsPadding().padding(horizontal = M).padding(top = 28.dp, bottom = 6.dp)
        ) {
            EmberButton(if (history.isEmpty()) "I've been! Log it" else "Log round ${history.size + 1}", icon = if (history.isEmpty()) Icons.Filled.Add else null, wide = true) { nav.push(Route.Log(place)) }
        }
    }
    if (saving) SaveToListSheet(place) { saving = false }
}

@Composable
private fun Line(label: String, value: String) {
    Row(Modifier.fillMaxWidth().padding(vertical = 16.dp), horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(label, style = Typo.body, color = E.ink2)
        Spacer(Modifier.weight(1f))
        Text(value, style = Typo.body, color = E.ink, textAlign = TextAlign.End, maxLines = 3)
    }
}

@Composable
private fun InfoRow(label: String, value: String, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().rowPress(onClick).padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(label, style = Typo.sys(13f), color = E.ink2)
            Text(value, style = Typo.body, color = E.ink)
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
    }
}

/** What you had here: a dish you keep coming back for is "your usual"; otherwise what you had last time. */
private fun usualOrder(history: List<VisitDto>): Pair<String, String>? {
    val orders = history.mapNotNull { it.order }
    if (orders.isEmpty()) return null
    val top = orders.groupingBy { it.lowercase() }.eachCount().maxByOrNull { it.value }
    return if (top != null && top.value > 1) "Your usual" to orders.first { it.lowercase() == top.key } else "You had" to orders.first()
}

private fun factIcon(k: String): androidx.compose.ui.graphics.vector.ImageVector = when (k) {
    "sun" -> Icons.Outlined.WbSunny
    "wifi" -> Icons.Outlined.Wifi
    "car" -> Icons.Outlined.DirectionsCar
    "bag" -> Icons.Outlined.ShoppingBag
    "scooter" -> Icons.Outlined.DeliveryDining
    "calendar" -> Icons.Outlined.CalendarMonth
    "walk" -> Icons.AutoMirrored.Outlined.DirectionsWalk
    "leaf" -> Icons.Outlined.Eco
    "seal" -> Icons.Outlined.Verified
    "access" -> Icons.AutoMirrored.Outlined.Accessible
    "snow" -> Icons.Outlined.AcUnit
    "nosmoke" -> Icons.Outlined.SmokeFree
    "smoke" -> Icons.Outlined.SmokingRooms
    "pet" -> Icons.Outlined.Pets
    "cash" -> Icons.Outlined.Payments
    "tap" -> Icons.Outlined.Contactless
    else -> Icons.Filled.CreditCard
}

/** One visit as a poster: the photo (or the spot's tile) with your verdict and the date, then what you had and said. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun VisitPoster(v: VisitDto, onEdit: () -> Unit, onDelete: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    var confirm by remember { mutableStateOf(false) }
    val dishes = v.order?.split(Regex("[,\\n]|\\s\\+\\s")).orEmpty().map { it.trim() }.filter { it.isNotEmpty() }
    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(E.ink.copy(alpha = 0.045f)).press(onEdit, scale = 0.99f)) {
        Box(Modifier.fillMaxWidth().height(210.dp)) {
            val photo = v.photoFiles.firstOrNull()
            if (photo != null) LocalPhoto(photo, Modifier.fillMaxSize()) else PlaceThumb(v.place, Modifier.fillMaxSize(), corner = 0.dp, hero = true)
            Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.6f))))
            Column(Modifier.align(Alignment.BottomStart).padding(14.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(Modifier.clip(CircleShape).background(Color.White).padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    RatingMark(v.rating, 16.dp)
                    Text(v.rating.word, style = Typo.subheadlineBold, color = Color(0xFF1E1A16))
                }
                Text(listOfNotNull(v.date.pretty(), v.moment?.ifEmpty { null }).joinToString(" · "), style = Typo.subheadlineBold, color = Color.White)
            }
            Box(Modifier.align(Alignment.TopEnd).padding(10.dp)) {
                Box(Modifier.size(34.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.35f)).press({ menu = true }), contentAlignment = Alignment.Center) {
                    Icon(Icons.Filled.MoreHoriz, "Visit options", tint = Color.White, modifier = Modifier.size(18.dp))
                }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem({ Text("Edit") }, { menu = false; onEdit() })
                    DropdownMenuItem({ Text("Delete", color = Ember.ember) }, { menu = false; confirm = true })
                }
            }
        }
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            if (dishes.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(if (dishes.size == 1) "You had" else "You had ${dishes.size} things", style = Typo.sys(12f, FontWeight.SemiBold), color = E.ink2)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    dishes.forEach { d -> Text(d, style = Typo.sys(15f, FontWeight.Medium), color = E.ink, modifier = Modifier.clip(CircleShape).background(v.rating.color.copy(alpha = 0.12f)).padding(horizontal = 11.dp, vertical = 7.dp)) }
                }
            }
            if (v.cost != null || v.withNames.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                v.cost?.let { Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Filled.CreditCard, null, tint = E.ink2, modifier = Modifier.size(15.dp)); Text(it, style = Typo.subheadline, color = E.ink2) } }
                if (v.withNames.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Filled.Group, null, tint = E.ink2, modifier = Modifier.size(15.dp)); Text("With ${v.withNames.joinToString(", ")}", style = Typo.subheadline, color = E.ink2, maxLines = 2) }
            }
            v.note?.takeIf { it.isNotBlank() }?.let { Text("“$it”", style = Typo.body.copy(fontStyle = FontStyle.Italic), color = E.ink) }
            if (v.vibes.isNotEmpty()) Text(v.vibes.joinToString(" · "), style = Typo.caption, color = v.place.kind.tint)
        }
    }
    if (confirm) androidx.compose.material3.AlertDialog(
        onDismissRequest = { confirm = false },
        title = { Text("Delete this visit and its photos?") },
        confirmButton = { androidx.compose.material3.TextButton({ confirm = false; onDelete() }) { Text("Delete", color = Ember.ember) } },
        dismissButton = { androidx.compose.material3.TextButton({ confirm = false }) { Text("Cancel") } },
        containerColor = E.char,
    )
}

/** Save to a list: Want to try, then yours, each a tick; a new list at the bottom. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SaveToListSheet(place: PlaceDto, onDismiss: () -> Unit) {
    val store = ChiliApp.store
    val wants by store.wantToGo.collectAsState()
    val lists by store.myLists.collectAsState()
    var naming by remember { mutableStateOf(false) }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(), containerColor = E.char) {
        Column(Modifier.padding(horizontal = 24.dp).padding(bottom = 24.dp).navigationBarsPadding()) {
            Text("Save to a list", style = display(28f, -0.7f), color = E.ink, modifier = Modifier.padding(bottom = 10.dp))
            val rows = listOf(Triple(Store.HIT_LIST, "Want to try", wants.any { it.key == place.key })) + lists.map { l -> Triple(l.id, l.name, l.places.any { it.key == place.key }) }
            rows.forEach { (id, name, on) ->
                Row(Modifier.fillMaxWidth().rowPress { if (id == Store.HIT_LIST) store.setHitList(place, !on) else store.setInList(id, place, !on) }.padding(vertical = 14.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(name, style = Typo.body, color = E.ink, modifier = Modifier.weight(1f))
                    Box(Modifier.size(28.dp).clip(CircleShape).then(if (on) Modifier.background(Ember.fill) else Modifier.background(E.ink.copy(alpha = 0.08f))), contentAlignment = Alignment.Center) {
                        if (on) Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(16.dp))
                    }
                }
                Hairline()
            }
            TextLink("New list", Modifier.padding(top = 12.dp)) { naming = true }
        }
    }
    if (naming) ListNameDialog(onDismiss = { naming = false }) { name -> naming = false; val id = store.newList(name); store.setInList(id, place, true) }
}

@Suppress("unused")
private val dayFmt = DateTimeFormatter.ofPattern("d MMMM", Locale.getDefault())

/** One friend's visit, up top: who and when (tap for their Passport), their verdict, then what they said. */
@Composable
private fun FriendTake(v: com.adityavaidya.chili.data.FeedItem, nav: Nav, modifier: Modifier) {
    val name = v.friend.name.split(" ").first()
    val d = com.adityavaidya.chili.data.parseDay(v.visitDate)
    val date = d.format(DateTimeFormatter.ofPattern(if (d.year == LocalDate.now().year) "d MMMM" else "d MMMM yyyy", Locale.getDefault()))
    val hot = v.rating == Verdict.Obsessed
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Row(Modifier.fillMaxWidth().rowPress { nav.push(Route.Friend(v.friend.id, v.friend.name)) }.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Avatar(v.friend.name, v.friend.id, 44.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                FitText("$name's take", display(24f, -0.7f), color = E.ink, minScale = 0.8f)
                Text("Went $date", style = Typo.subheadline, color = E.ink2, maxLines = 1)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(18.dp))
        }
        Row(
            Modifier.heightIn(min = 34.dp).clip(CircleShape).then(if (hot) Modifier.background(Ember.fill) else Modifier.background(E.wash)).padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp),
        ) {
            Box(Modifier.size(8.dp).clip(CircleShape).background(if (hot) Color.White else v.rating.emberText))
            Text(v.rating.word, style = Typo.subheadlineBold, color = if (hot) Color.White else E.ink)
        }
        v.note?.takeIf { it.isNotBlank() }?.let { Text("\u201C$it\u201D", style = Typo.body, color = E.ink) }
    }
}
