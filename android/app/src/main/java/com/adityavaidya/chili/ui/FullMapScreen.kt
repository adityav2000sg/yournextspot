package com.adityavaidya.chili.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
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
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Public
import androidx.compose.material3.Icon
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.pretty
import kotlinx.coroutines.launch
import java.time.LocalDate

/**
 * The iPhone's FullMapView: every spot you have on one map. Back, "Your spots" and the kind pills on the ground
 * up top; Everywhere floats top left and your location top right; a tapped pin flies in and shows a solid card;
 * a held pin asks "How was it?".
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun FullMapScreen(nav: Nav) {
    val store = ChiliApp.store
    val allVisits by store.visits.collectAsState()
    val allWants by store.wantToGo.collectAsState()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val haptic = LocalHapticFeedback.current
    var filter by remember { mutableStateOf<Experience?>(null) }
    var selected by remember { mutableStateOf<PlaceDto?>(null) }
    var rating by remember { mutableStateOf<PlaceDto?>(null) }
    val cities = remember(allVisits, allWants) { store.cities() }
    var region by remember {
        val c = store.city()
        mutableStateOf(Region(c.lat, c.lng, c.span * 1.6))
    }

    val visits = allVisits.filter { filter == null || it.place.kind == filter }
    val wants = allWants.filter { filter == null || it.kind == filter }
    val kinds = Experience.entries.filter { e -> allVisits.any { it.place.kind == e } || allWants.any { it.kind == e } }
    val visited = remember(visits) { visits.sortedByDescending { it.visitDate }.distinctBy { it.place.key }.map { it.place } }
    val visitedKeys = visited.map { it.key }.toSet()

    fun focus(p: PlaceDto) {
        val lat = p.lat ?: return; val lng = p.lng ?: return
        haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        rating = null
        selected = p
        region = Region(lat, lng, 0.012)
    }
    fun hold(p: PlaceDto) {
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        selected = null
        rating = p
    }

    val pins = buildList {
        (visited + wants.filter { it.key !in visitedKeys }).filter { it.lat != null && it.lng != null }.forEach { p ->
            val hollow = p.key !in visitedKeys
            add(MapPin(p.key, p.lat!!, p.lng!!) {
                val big by animateFloatAsState(if (selected?.key == p.key) 1.5f else 1f, tween(300), label = "pin")
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Box(
                        Modifier.scale(big).combinedClickable(
                            interactionSource = remember { MutableInteractionSource() }, indication = null,
                            onClick = { focus(p) }, onLongClick = { hold(p) },
                        )
                    ) { KindPin(p.kind, hollow) }
                    if (selected?.key == p.key) {
                        Text(
                            p.name, style = Typo.sys(12f, FontWeight.SemiBold), color = E.ink, maxLines = 1,
                            modifier = Modifier.padding(top = 10.dp).width(140.dp), textAlign = TextAlign.Center, overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            })
        }
    }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize()) {
            // Back, the title, and the kind pills on the Ember ground, always there.
            Column(
                Modifier.fillMaxWidth().background(E.char).statusBarsPadding().padding(top = 4.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Box(Modifier.fillMaxWidth().padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                    Text(
                        if (cities.size > 1) "Your spots" else cities.first().name,
                        style = display(20f, -0.5f), color = E.ink, maxLines = 1, modifier = Modifier.padding(horizontal = 60.dp),
                    )
                    IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.align(Alignment.CenterStart), size = 44.dp) { nav.pop() }
                }
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 14.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Chip("All", filter == null) { filter = null; selected = null }
                    if (kinds.size > 1) kinds.forEach { e ->
                        Chip(e.title, filter == e) { filter = if (filter == e) null else e; selected = null }
                    }
                }
            }
            Box(Modifier.fillMaxWidth().height(1.dp).background(E.line))
            Box(Modifier.weight(1f).fillMaxWidth()) {
                ChiliMap(region, Modifier.fillMaxSize(), pins = pins, interactive = true, animate = true, animateMs = 800)
                // Everywhere floats on the map, top left.
                if (cities.size > 1) {
                    Row(
                        Modifier.padding(start = 12.dp, top = 12.dp)
                            .press({
                                selected = null
                                val ps = (allVisits.map { it.place } + allWants)
                                region = regionFor(ps, pad = 1.3, min = 0.05)
                            })
                            .glass(CircleShape, shadow = false).height(32.dp).padding(horizontal = 12.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp),
                    ) {
                        Icon(Icons.Filled.Public, null, tint = E.ink, modifier = Modifier.size(14.dp))
                        Text("Everywhere", style = Typo.subheadlineBold, color = E.ink)
                    }
                }
                // Your location, where Apple's own button sits.
                IconCircle(Icons.Filled.NearMe, "Show my location", Modifier.align(Alignment.TopEnd).padding(top = 12.dp, end = 12.dp), size = 44.dp) {
                    scope.launch {
                        val here = roughLocation(context) ?: return@launch
                        selected = null
                        region = Region(here.first, here.second, 0.03)
                    }
                }
                Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().navigationBarsPadding()) {
                    AnimatedContent(
                        targetState = rating?.let { "r" + it.key } ?: selected?.let { "s" + it.key } ?: "",
                        transitionSpec = { fadeIn(tween(250)) togetherWith fadeOut(tween(250)) }, label = "foot",
                    ) { k ->
                        val r = rating
                        val s = selected
                        when {
                            k.startsWith("r") && r != null -> PinVerdictBar(r) { rating = null }
                            k.startsWith("s") && s != null -> MapPlaceCard(s, allVisits, onOpen = { nav.push(Route.Place(s)) }) { selected = null }
                            else -> Spacer(Modifier.height(0.dp))
                        }
                    }
                }
            }
        }
    }
}

/** The iPhone's Pin: the kind's glyph on its colour, ringed in white; hollow for the hit list. */
@Composable
fun KindPin(e: Experience, hollow: Boolean = false) {
    val on = if (e == Experience.Restaurant) Color.White else Color(0xFF1E1A16)
    Box(
        Modifier.shadow(4.dp, CircleShape, ambientColor = E.shadow.copy(alpha = 0.22f), spotColor = E.shadow.copy(alpha = 0.22f))
            .size(30.dp).clip(CircleShape).background(if (hollow) E.solidGlass else e.color)
            .border(2.dp, if (hollow) e.color else Color.White, CircleShape),
        contentAlignment = Alignment.Center,
    ) { KindIcon(e, if (hollow) e.color else on, Modifier.size(14.dp)) }
}

/** A tapped pin's solid card: photo, name, where, and your last verdict (or that it's on your hit list). */
@Composable
private fun MapPlaceCard(p: PlaceDto, visits: List<VisitDto>, onOpen: () -> Unit, onClose: () -> Unit) {
    val last = visits.filter { it.place.key == p.key }.maxByOrNull { it.visitDate }
    val shape = RoundedCornerShape(20.dp)
    Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 8.dp)) {
        Row(
            Modifier.fillMaxWidth()
                .shadow(16.dp, shape, ambientColor = E.shadow.copy(alpha = 0.18f), spotColor = E.shadow.copy(alpha = 0.18f))
                .clip(shape).background(E.card).border(1.dp, E.line, shape)
                .press(onOpen, scale = 0.98f)
                .padding(12.dp).padding(end = 24.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            PlaceThumb(p, Modifier.size(56.dp), corner = 14.dp)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(p.subtitle, style = Typo.caption, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (last != null) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        RatingMark(last.rating, 15.dp)
                        Text("${last.rating.word} · ${dayLine(last.date)}", style = Typo.caption, color = E.ink2, maxLines = 1)
                    }
                } else Text("On your hit list", style = Typo.caption, color = E.ink2)
            }
            Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink2, modifier = Modifier.size(20.dp))
        }
        Box(
            Modifier.align(Alignment.TopEnd).size(44.dp).press(onClose, scale = 0.9f),
            contentAlignment = Alignment.Center,
        ) {
            Box(Modifier.size(26.dp).clip(CircleShape).background(E.ink.copy(alpha = 0.08f)), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Close, "Close", tint = E.ink2, modifier = Modifier.size(13.dp))
            }
        }
    }
}

private fun dayLine(d: LocalDate): String =
    d.dayOfWeek.getDisplayName(java.time.format.TextStyle.SHORT, java.util.Locale.UK) + ", " + d.pretty()

/** Held a pin: "How was it?" and the five verdicts, one tap logs a visit for today. */
@Composable
fun PinVerdictBar(place: PlaceDto, close: () -> Unit) {
    var logged by remember(place.key) { mutableStateOf<Verdict?>(null) }
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(28.dp)
    Column(
        Modifier.fillMaxWidth().padding(horizontal = 12.dp).padding(bottom = 8.dp)
            .shadow(16.dp, shape, ambientColor = E.shadow.copy(alpha = 0.18f), spotColor = E.shadow.copy(alpha = 0.18f))
            .clip(shape).background(E.card).border(1.dp, E.line, shape).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(logged?.let { "Logged: ${it.word}" } ?: "How was it?", style = Typo.subheadlineBold, color = E.kicker)
                Text(place.name, style = display(24f, -0.6f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            IconCircle(Icons.Filled.Close, "Close", size = 34.dp, onClick = close)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(Verdict.Never, Verdict.Meh, Verdict.Solid, Verdict.GoBack, Verdict.Obsessed).forEach { r ->
                Column(
                    Modifier.weight(1f).heightIn(min = 58.dp).clip(RoundedCornerShape(16.dp))
                        .background(E.wash.copy(alpha = (E.wash.alpha * if (logged == r) 3f else 1f).coerceAtMost(1f)))
                        .press({
                            if (logged != null) return@press
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            logged = r
                            val today = LocalDate.now()
                            ChiliApp.store.log(
                                VisitDto(
                                    clientKey = Store.newKey(), place = place, visitDate = Store.isoDay(today), verdict = r.value,
                                    moment = place.kind.defaultMoment,
                                ),
                                null,
                            )
                        }, scale = 0.92f)
                        .padding(vertical = 8.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
                ) {
                    Box(
                        Modifier.size(22.dp).clip(CircleShape)
                            .then(if (r == Verdict.Obsessed) Modifier.emberFill(CircleShape) else Modifier.background(r.emberText))
                    )
                    Text(r.short, style = Typo.sys(12f, FontWeight.SemiBold), color = E.ink, maxLines = 1)
                }
            }
        }
    }
}
