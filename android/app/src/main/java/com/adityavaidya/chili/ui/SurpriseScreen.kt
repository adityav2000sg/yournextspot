package com.adityavaidya.chili.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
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
import androidx.compose.material.icons.automirrored.filled.ArrowForward
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Casino
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.LocationOn
import androidx.compose.material.icons.filled.Newspaper
import androidx.compose.material.icons.filled.Phone
import androidx.compose.material.icons.filled.Public
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.Pick
import com.adityavaidya.chili.data.PlaceInfo
import com.adityavaidya.chili.data.PlaceInfoStore
import com.adityavaidya.chili.data.Picks
import com.adityavaidya.chili.data.RecentPicks
import com.adityavaidya.chili.data.TastePrefs
import com.adityavaidya.chili.data.cityName
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * The iPhone's SurpriseSheet: how far, what you're after, new or familiar, your taste, then Pick for me. The pick
 * comes up as a full card: photo, facts, why, what to order, the press, and everything you'd do next.
 */
@OptIn(ExperimentalLayoutApi::class, androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun SurpriseScreen(nav: Nav, instant: Boolean, demoPick: Boolean = false) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    var stop by remember { mutableIntStateOf(TastePrefs.reach.coerceIn(0, Picks.stops.size - 1)) }
    var kind by remember { mutableStateOf<Experience?>(null) }
    var familiar by remember { mutableStateOf(false) }
    var working by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    var pick by remember { mutableStateOf<Pick?>(null) }
    var recent by remember { mutableStateOf(RecentPicks.load()) }
    var skipped by remember { mutableStateOf(setOf<String>()) }
    var budget by remember { mutableStateOf(TastePrefs.budget) }
    var style by remember { mutableStateOf(TastePrefs.style) }
    var newcomer by remember { mutableStateOf(TastePrefs.newcomer) }
    var looks by remember { mutableStateOf(TastePrefs.looks) }
    val city = store.city().name

    fun go() {
        working = true; note = null
        scope.launch {
            try {
                val c = store.city()
                val here = if (store.demo) c.lat to c.lng else roughLocation(context)
                if (here == null) { note = "Turn on location in Settings so we know where you're starting from."; return@launch }
                val radius = Picks.stops[stop]
                val found = withTimeoutOrNull(40_000) { runCatching { Picks.pick(here.first, here.second, kind, radius, familiar, skipped) }.getOrNull() ?: Unit }
                when (found) {
                    null -> note = "That took too long. Check your connection and try again."
                    is Pick -> { haptic.performHapticFeedback(HapticFeedbackType.LongPress); pick = found; recent = RecentPicks.remember(found) }
                    else -> note = if (familiar) "None of your favourites are that close. Slide the distance out a bit." else "Nothing new worth it in that range. Slide the distance out a bit."
                }
            } finally { working = false }
        }
    }
    LaunchedEffect(demoPick) { if (demoPick) go() }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).height(48.dp), contentAlignment = Alignment.Center) {
                IconCircle(Icons.Filled.Close, "Close", Modifier.align(Alignment.CenterStart), size = 44.dp) { nav.pop() }
                Text(if (instant) "Recommend me" else "Surprise me", style = Typo.headline, color = E.ink)
            }
            Column(
                Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 24.dp),
                verticalArrangement = Arrangement.spacedBy(24.dp),
            ) {
                Text(
                    if (instant) "Choose how far and what you're after, then press Pick for me." else "Three quick taps and we'll pick for you.",
                    style = Typo.subheadline, color = E.ink2,
                )
                Group("How far will you go?") {
                    val metres = Picks.stops[stop]
                    val anywhere = stop >= Picks.stops.size - 1
                    val sliderColors = SliderDefaults.colors(thumbColor = Color.White, activeTrackColor = Ember.ember, inactiveTrackColor = E.ink.copy(alpha = 0.12f), activeTickColor = Color.Transparent, inactiveTickColor = Color.Transparent)
                    Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(16.dp)).padding(14.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text(if (anywhere) "Anywhere in $city" else "Within ${Picks.label(metres)}", style = Typo.headline, color = E.ink)
                        Slider(
                            value = stop.toFloat(), onValueChange = {
                                val n = Math.round(it)
                                if (n != stop) { stop = n; TastePrefs.reach = n; haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
                            },
                            valueRange = 0f..(Picks.stops.size - 1).toFloat(), steps = Picks.stops.size - 2,
                            colors = sliderColors,
                            // The iPhone's slider: a round white thumb on a thin track, no stops drawn.
                            thumb = { Box(Modifier.size(28.dp).shadow(4.dp, CircleShape).clip(CircleShape).background(Color.White)) },
                            track = { st ->
                                SliderDefaults.Track(
                                    sliderState = st, modifier = Modifier.height(4.dp), colors = sliderColors,
                                    drawStopIndicator = null, drawTick = { _, _ -> }, thumbTrackGapSize = 0.dp,
                                )
                            },
                        )
                        if (!anywhere) {
                            val walk = Math.round(metres / 80).toInt(); val car = Math.round(metres / 350).toInt() + 3
                            Text(if (walk <= 60) "About $walk min on foot · $car min by car" else "About $car min by car", style = Typo.caption, color = E.ink2)
                        } else Text("Wherever the best pick is, across town if need be.", style = Typo.caption, color = E.ink2)
                    }
                }
                Group("What are you after?") {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        FormChip("Anything", kind == null, Modifier.weight(1f)) { kind = null }
                        Experience.entries.forEach { e -> FormChip(e.title, kind == e, Modifier.weight(1f)) { kind = e } }
                    }
                }
                Group("New or familiar?") {
                    FormOption("Somewhere new", "A spot you haven't tried", Icons.Filled.AutoAwesome, !familiar) { familiar = false }
                    FormOption("An old favourite", "One you said you'd go back to", Icons.Filled.Favorite, familiar) { familiar = true }
                }
                if (!familiar) Group("Your taste") {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TastePrefs.Budget.entries.forEach { b -> FormChip(b.title, budget == b, Modifier.weight(1f)) { budget = b; TastePrefs.budget = b } }
                    }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        TastePrefs.Style.entries.forEach { s -> FormChip(s.title, style == s, Modifier.weight(1f)) { style = s; TastePrefs.style = s } }
                    }
                    FormToggle("New in town", "Places worth travelling for first", newcomer) { newcomer = it; TastePrefs.newcomer = it }
                    FormToggle("Good-looking places matter", "Lean towards spots with a look, not just the food", looks) { looks = it; TastePrefs.looks = it }
                }
                note?.let { Text(it, style = Typo.subheadline, color = E.kicker) }
                if (recent.isNotEmpty()) Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text("Recent picks", style = Typo.headline, color = E.ink)
                    Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        recent.forEach { r ->
                            Column(Modifier.width(130.dp).press({ pick = r }), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                                PlaceThumb(r.place, Modifier.width(130.dp).height(90.dp), corner = 12.dp, hero = true)
                                Text(r.place.name, style = Typo.sys(15f, FontWeight.SemiBold), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(r.place.subtitle, style = Typo.caption, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                        }
                    }
                }
            }
            EmberButton(
                if (working) "Picking…" else "Pick for me", Modifier.padding(horizontal = 20.dp, vertical = 12.dp).navigationBarsPadding(),
                enabled = !working, icon = Icons.Filled.Casino, wide = true,
            ) { go() }
        }
        AnimatedVisibility(pick != null, enter = fadeIn(), exit = fadeOut()) {
            val p = pick
            if (p != null) PickCard(
                p,
                onOpen = { nav.pop(); nav.push(Route.Place(p.place)) },
                onAnother = { skipped = skipped + p.place.key; pick = null; go() },
                onNotForMe = { why ->
                    TastePrefs.notForMe(p.place, why)
                    if (why == TastePrefs.NotForMe.Far) { stop = maxOf(0, stop - 1); TastePrefs.reach = stop }
                    pick = null
                    note = "Got it, we'll skip places like that. Change anything, then pick again."
                },
                onClose = { pick = null },
            )
        }
    }
}

@Composable
private fun Group(title: String, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(title, style = Typo.headline, color = E.ink)
        content()
    }
}

@Composable
private fun FormChip(text: String, on: Boolean, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(14.dp)
    Box(
        modifier.heightIn(min = 44.dp).press(onClick).clip(shape)
            .then(if (on) Modifier.emberFill(shape, glow = false) else Modifier.background(E.solidGlass)),
        contentAlignment = Alignment.Center,
    ) { Text(text, style = Typo.subheadlineBold, color = if (on) Color.White else E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 6.dp)) }
}

@Composable
private fun FormOption(title: String, sub: String, icon: ImageVector, on: Boolean, onClick: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        Modifier.fillMaxWidth().press(onClick).emberSurface(shape).border(2.dp, if (on) Ember.ember else Color.Transparent, shape).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier.size(38.dp).clip(CircleShape).then(if (on) Modifier.emberFill(CircleShape, glow = false) else Modifier.background(Ember.ember.copy(alpha = 0.12f))),
            contentAlignment = Alignment.Center,
        ) { Icon(icon, null, tint = if (on) Color.White else Ember.ember, modifier = Modifier.size(18.dp)) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(title, style = Typo.headline, color = E.ink)
            Text(sub, style = Typo.caption, color = E.ink2)
        }
        if (on) Icon(Icons.Filled.Check, null, tint = E.kicker, modifier = Modifier.size(18.dp))
    }
}

@Composable
private fun FormToggle(title: String, sub: String, on: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(16.dp)).padding(12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(title, style = Typo.headline, color = E.ink)
            Text(sub, style = Typo.caption, color = E.ink2)
        }
        Switch(on, onChange, colors = SwitchDefaults.colors(checkedTrackColor = Ember.ember, checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent))
    }
}

/** The pick as a proper card: photo, facts, why, what to order, and everything you'd do next. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun PickCard(pick: Pick, onOpen: () -> Unit, onAnother: () -> Unit, onNotForMe: (TastePrefs.NotForMe) -> Unit, onClose: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val place = pick.place
    var askWhy by remember { mutableStateOf(false) }
    var listing by remember { mutableStateOf(false) }
    var info by remember(place.key) { mutableStateOf<PlaceInfo?>(null) }
    var away by remember(place.key) { mutableStateOf<String?>(null) }
    var saved by remember(place.key) { mutableStateOf(store.onHitList(place)) }
    LaunchedEffect(place.key) {
        info = runCatching { PlaceInfoStore.info(context, place) }.getOrNull()
        val here = if (store.demo) null else roughLocation(context)
        if (here != null && place.lat != null && place.lng != null) {
            val m = Picks.metres(here.first, here.second, place.lat, place.lng)
            val dist = if (m >= 1000) String.format(java.util.Locale.UK, "%.1f km", m / 1000) else "${(m / 10).toInt() * 10} m"
            val walk = (m * 1.3 / 80).toInt(); val car = (m * 1.3 / 350).toInt() + 3
            away = listOfNotNull(dist, if (walk <= 45) "${maxOf(1, walk)} min walk" else null, "$car min drive").joinToString(" · ")
        }
    }
    fun open(u: String) { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) } }
    BackHandler(onBack = onClose)
    val price = pick.priceTier?.let { "$".repeat(it.coerceIn(1, 4)) } ?: when (pick.priceLevel) {
        "PRICE_LEVEL_INEXPENSIVE" -> "$"; "PRICE_LEVEL_MODERATE" -> "$$"; "PRICE_LEVEL_EXPENSIVE" -> "$$$"; "PRICE_LEVEL_VERY_EXPENSIVE" -> "$$$$"; else -> null
    }
    val phone = info?.phone?.filter { it.isDigit() || it == '+' }?.takeIf { it.isNotEmpty() }
    val site = info?.website?.let { if (it.startsWith("http")) it else "https://$it" }

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(20.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(24.dp))) {
                PlaceThumb(place, Modifier.fillMaxSize(), corner = 24.dp, hero = true)
                Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.7f))))
                Text(place.name, style = display(30f), color = Color.White, maxLines = 2, overflow = TextOverflow.Ellipsis, modifier = Modifier.align(Alignment.BottomStart).padding(18.dp).padding(bottom = 4.dp))
                Box(
                    Modifier.align(Alignment.TopEnd).padding(12.dp).size(32.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.35f)).press(onClose, scale = 0.9f),
                    contentAlignment = Alignment.Center,
                ) { Icon(Icons.Filled.Close, "Back to the questions", tint = Color.White, modifier = Modifier.size(15.dp)) }
            }
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(6.dp), itemVerticalAlignment = Alignment.CenterVertically) {
                    Text(
                        place.kind.single.replaceFirstChar { it.uppercase() }, style = Typo.sys(12f, FontWeight.SemiBold), color = place.kind.color,
                        modifier = Modifier.clip(CircleShape).background(place.kind.color.copy(alpha = 0.14f)).padding(horizontal = 10.dp, vertical = 5.dp),
                    )
                    val bits = listOfNotNull(place.realCuisine, price)
                    if (bits.isNotEmpty()) Text(bits.joinToString(" · "), style = Typo.subheadline, color = E.ink)
                    pick.rating?.let { r ->
                        Row(
                            Modifier.then(if (pick.mapsUri != null) Modifier.press({ open(pick.mapsUri) }) else Modifier),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp),
                        ) {
                            Icon(Icons.Filled.Star, null, tint = E.ink, modifier = Modifier.size(14.dp))
                            Text(String.format(java.util.Locale.UK, "%.1f", r) + (pick.ratingCount?.let { " (%,d)".format(it) } ?: ""), style = Typo.subheadline, color = E.ink)
                        }
                    }
                }
                val where = listOfNotNull(place.area?.takeIf { it.isNotBlank() }, place.cityName.ifEmpty { null }).joinToString(", ")
                if (where.isNotEmpty()) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Icon(Icons.Filled.LocationOn, null, tint = E.ink2, modifier = Modifier.size(13.dp))
                    Text(where, style = Typo.caption, color = E.ink2, maxLines = 2)
                }
                away?.let { Text(it, style = Typo.caption, color = E.ink2) }
            }
            Text(pick.reason, style = Typo.body, color = E.ink)
            pick.signature?.let { sig ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Icon(Icons.Filled.Star, null, tint = E.kicker, modifier = Modifier.size(15.dp))
                    Text("Get the $sig", style = Typo.subheadlineBold, color = E.kicker)
                }
            }
            if (pick.buzzLine != null) Column(
                Modifier.fillMaxWidth().glass(RoundedCornerShape(14.dp), shadow = false).then(if (pick.buzzUrl != null) Modifier.press({ open(pick.buzzUrl) }) else Modifier).padding(12.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text("“${pick.buzzLine}”", style = Typo.subheadline, color = E.ink)
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                    Icon(Icons.Filled.Newspaper, null, tint = E.kicker, modifier = Modifier.size(13.dp))
                    Text(pick.buzzSource.orEmpty(), style = Typo.sys(12f, FontWeight.SemiBold), color = E.kicker)
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                PickRound("Directions", Icons.Filled.Directions) {
                    open(if (place.lat != null) "geo:${place.lat},${place.lng}?q=" + Uri.encode(place.name) else "geo:0,0?q=" + Uri.encode(place.name + " " + place.cityName))
                }
                if (phone != null) PickRound("Call", Icons.Filled.Phone) { open("tel:$phone") }
                if (site != null) PickRound("Website", Icons.Filled.Public) { open(site) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(
                    Modifier.weight(1f).heightIn(min = 44.dp).press({ if (!saved) { store.setHitList(place, true); saved = true } }).emberSurface(RoundedCornerShape(12.dp)),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                ) {
                    Icon(if (saved) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder, null, tint = if (saved) E.kicker else E.ink, modifier = Modifier.size(16.dp))
                    Text(if (saved) "On your hit list" else "Save for later", style = Typo.subheadlineBold, color = if (saved) E.kicker else E.ink)
                }
                Row(
                    Modifier.weight(1f).heightIn(min = 44.dp).press({ listing = true }).emberSurface(RoundedCornerShape(12.dp)),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                ) {
                    Icon(Icons.AutoMirrored.Filled.List, null, tint = E.ink, modifier = Modifier.size(16.dp))
                    Text("Add to a list", style = Typo.subheadlineBold, color = E.ink)
                }
            }
            if (askWhy) {
                Text("What was off?", style = Typo.headline, color = E.ink)
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    TastePrefs.NotForMe.entries.forEach { why ->
                        Text(
                            why.title, style = Typo.subheadlineBold, color = E.ink,
                            modifier = Modifier.press({ onNotForMe(why) }).glass(CircleShape, shadow = false).border(1.dp, E.ink.copy(alpha = 0.12f), CircleShape)
                                .padding(horizontal = 14.dp, vertical = 10.dp),
                        )
                    }
                }
            }
        }
        Column(Modifier.fillMaxWidth().background(E.char).padding(horizontal = 20.dp, vertical = 10.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            EmberButton("Open full page", icon = Icons.AutoMirrored.Filled.ArrowForward, wide = true, onClick = onOpen)
            Row(Modifier.fillMaxWidth().heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically) {
                Text("Pick another", style = Typo.headline, color = E.kicker, modifier = Modifier.press(onAnother).padding(vertical = 10.dp))
                Spacer(Modifier.weight(1f))
                Text(if (askWhy) "Never mind" else "Not for me", style = Typo.headline, color = E.kicker, modifier = Modifier.press({ askWhy = !askWhy }).padding(vertical = 10.dp))
            }
        }
    }
    if (listing) SaveToListSheet(place) { listing = false }
}

@Composable
private fun PickRound(title: String, icon: ImageVector, onClick: () -> Unit) {
    Column(Modifier.press(onClick), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(48.dp).emberFill(CircleShape), contentAlignment = Alignment.Center) { Icon(icon, title, tint = Color.White, modifier = Modifier.size(20.dp)) }
        Text(title, style = Typo.caption, color = E.ink)
    }
}
