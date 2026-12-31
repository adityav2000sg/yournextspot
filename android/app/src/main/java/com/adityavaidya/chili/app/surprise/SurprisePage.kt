package com.adityavaidya.chili.app.surprise

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.fadeIn
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.outings.FriendVisitDetail
import com.adityavaidya.chili.app.pro.wasLastFree
import com.adityavaidya.chili.app.pro.willBeLastFree
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceHero
import com.adityavaidya.chili.kit.art.hasStreet
import com.adityavaidya.chili.kit.art.ownPhotoFile
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** What your friends ordered on their last visits here, most ordered first, from the ones who'd eat here again (MenuView.swift's FriendDishes). */
object FriendDishes {
    data class Dish(val name: String, val who: List<String>) {
        val line: String get() = when (who.size) { 1 -> L("%@ had it", who[0]); 2 -> L("%@ and %@ had it", who[0], who[1]); else -> L("%@ and %lld others had it", who[0], who.size - 1) }
    }
    private val kept = HashMap<String, List<String>>()
    suspend fun at(place: Place, visits: List<FriendVisit>): List<Dish> {
        val out = ArrayList<Dish>()
        for (v in FriendVisit.latest(visits.filter { it.place.id == place.id }).filter { it.sealed != true && it.rating.raw >= Rating.Solid.raw }.take(4)) {
            if (kept[v.id] == null) {
                if (AppConfig.demo) kept[v.id] = FriendVisitDetail.demo(v).dishes?.map { it.name } ?: emptyList()
                else runCatching { FriendVisitDetail.load(v.id, v.friend.id) }.getOrNull()?.let { d -> kept[v.id] = if (d.visit.sealed == true) emptyList() else (d.visit.dishes ?: emptyList()).map { it.name } }
            }
            val who = FirstName.of(v.friend.name)
            for (n in kept[v.id] ?: emptyList()) {
                val i = out.indexOfFirst { it.name.trim().lowercase() == n.trim().lowercase() }
                if (i >= 0) { if (who !in out[i].who) out[i] = out[i].copy(who = out[i].who + who) } else out += Dish(n, listOf(who))
            }
        }
        return out.withIndex().sortedWith(compareBy({ -it.value.who.size }, { it.index })).map { it.value }
    }
    fun reset() = kept.clear()
}

/** The room behind the door: your photo of the spot, as big as the screen, until the page settles it to the top. */
@Composable
fun RoomPicture(place: Place, modifier: Modifier = Modifier) {
    Box(modifier.clipToBounds()) {
        KindLight(place.experience)
        if (ownPhotoFile(place) != null) com.adityavaidya.chili.kit.art.PlaceThumb(place, Modifier.fillMaxSize(), side = 400.dp, cornerRadius = 0f, hero = true, noStreet = true)
    }
}

/** Whether the door opens onto a photo: the spot has one of yours. Without one the door opens straight onto the page, with its street. */
fun hasRoomPicture(place: Place) = ownPhotoFile(place) != null

/**
 * Where the door leads: the spot. Its picture to the very top of the screen, whether anybody you know has been, who vouches
 * for it, what to get, and how far it is and how long it's open. A line only shows when it's known.
 */
@Composable
fun SurprisePage(
    pick: Surprise.Pick, through: Boolean = false, open: Boolean = true, onReady: () -> Unit = {},
    onGo: () -> Unit, onOpen: () -> Unit, onAnother: () -> Unit,
) {
    val place = pick.place
    val cream = Ember.cream
    val reduce = LocalReduceMotion.current
    var settled by remember { mutableStateOf(false) }
    var named by remember { mutableStateOf(false) }
    var arrived by remember { mutableStateOf(false) }
    // No photo, so the street is at the top already: under the words, only how far and how long.
    val street = !hasRoomPicture(place) && place.hasStreet && MapKitToken.on != false
    var bar by remember { mutableIntStateOf(0) }
    var words by remember { mutableIntStateOf(0) }
    var dish by remember { mutableStateOf<Pair<String, String>?>(null) }
    var away by remember { mutableStateOf<String?>(null) }
    var hours by remember { mutableStateOf<String?>(null) }
    var learned by remember { mutableStateOf(false) }
    val up = settled || !through
    val d = LocalDensity.current

    LaunchedEffect(open) {
        if (!open || !through || arrived) return@LaunchedEffect
        if (reduce) { settled = true; named = true; arrived = true; return@LaunchedEffect }
        settled = true
        delay(420); named = true
        delay(380); arrived = true
    }
    LaunchedEffect(place.id) {
        if (pick.familiar) FriendDishes.at(place, FriendVisit.stillLoved(Store.friendVisits)).firstOrNull()?.let { dish = it.name to it.line }
        else pick.signature?.trim()?.takeIf { it.isNotEmpty() }?.let { dish = it to L("What it's known for") }
        kotlinx.coroutines.coroutineScope {
            launch { away = howFar(place) }
            launch { hours = howLong(place) }
        }
        learned = true
    }
    LaunchedEffect(learned) { if (learned) onReady() }

    BoxWithConstraints(Modifier.fillMaxSize().background(Ember.night)) {
        val full = maxHeight
        val top = with(d) { WindowInsets.statusBars.getTop(this).toDp() }
        val bottom = with(d) { WindowInsets.navigationBars.getBottom(this).toDp() }
        val footer = if (away == null && hours == null) 0.dp else 46.dp
        val leastMap = 120.dp
        val room = full - bottom - with(d) { bar.toDp() }
        val wordsDp = with(d) { words.toDp() }
        val below = wordsDp + 16.dp + leastMap + footer + 24.dp
        val hero = if (street) maxOf(240.dp, room - wordsDp - 16.dp - footer - 24.dp) else maxOf(240.dp, minOf(full * 0.45f, room - below))
        val map = minOf(240.dp, maxOf(leastMap, room - hero - wordsDp - 16.dp - footer - 24.dp))
        val roomHeight by animateDpAsState(if (settled) hero else full, spring(dampingRatio = 0.9f, stiffness = 130f), label = "room")

        if (through && !arrived) RoomPicture(place, Modifier.fillMaxWidth().height(roomHeight))
        Column(Modifier.fillMaxSize().padding(bottom = bottom)) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp)) {
                // The picture, to the very top of the screen. Room at the top for the clock and the X.
                val shown by animateFloatAsState(if (named || !through) 1f else 0f, tween(300), label = "named")
                Box(Modifier.padding(horizontal = (-Theme.margin).dp).requiredWidth(this@BoxWithConstraints.maxWidth).height(hero).graphicsLayer { alpha = shown }
                    .pressable(feel = Feel.Medium, shrink = false, action = onOpen).semantics { contentDescription = place.name }) {
                    PlaceHero(place, place.name, place.kindLine, Modifier.fillMaxSize(), height = hero, topInset = top + 52.dp)
                    if (!street) Box(Modifier.fillMaxWidth().height(top + 60.dp).background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.4f), Color.Transparent))))
                }
                Column(Modifier.onSizeChanged { words = it.height }) {
                    Rise(up, 0) {
                        Column(Modifier.padding(top = 16.dp).fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
                            val headline = if (pick.familiar) pick.reason else if (pick.unseen) L("Nobody you know has been") else L("New to you")
                            Text(headline, style = Typo.headline, color = cream)
                            if (!pick.familiar) Text(pick.reason, style = Typo.secondary, color = cream.copy(alpha = 0.75f))
                        }
                    }
                    dish?.let { (name, line) ->
                        Rise(up, 1) {
                            Column(Modifier.fillMaxWidth()) {
                                Box(Modifier.padding(vertical = 12.dp).fillMaxWidth().height(1.dp).background(cream.copy(alpha = 0.13f)))
                                Text(L("Get the %@", name), style = Typo.headline, color = cream)
                                Spacer(Modifier.height(4.dp))
                                Text(line, style = Typo.secondary, color = cream.copy(alpha = 0.75f))
                            }
                        }
                    }
                    if (Pro.wasLastFree(place) || Pro.willBeLastFree(place)) Rise(up, 1) {
                        Text(L("That was your last free pick this month."), Modifier.padding(top = 12.dp), style = Typo.secondary, color = cream.copy(alpha = 0.65f))
                    }
                }
                if (!street || footer > 0.dp) Rise(up, 2) { Whereabouts(place, map, street, away, hours, onGo, Modifier.padding(top = 16.dp, bottom = 24.dp)) }
                else Spacer(Modifier.height(24.dp))
            }
            Rise(up, 3) { Actions(place, onGo, onAnother, Modifier.onSizeChanged { bar = it.height }) }
        }
    }
}

/** One of the page's rows, coming up into place after the picture, each a beat behind the last. */
@Composable
private fun Rise(up: Boolean, place: Int, content: @Composable () -> Unit) {
    val p by animateFloatAsState(if (up) 1f else 0f, tween(420, delayMillis = 250 + place * 60, easing = FastOutSlowInEasing), label = "rise")
    val d = LocalDensity.current
    Box(Modifier.graphicsLayer { alpha = p; translationY = (1 - p) * with(d) { 24.dp.toPx() } }) { content() }
}

@Composable
private fun Whereabouts(place: Place, height: Dp, street: Boolean, away: String?, hours: String?, onGo: () -> Unit, modifier: Modifier) {
    val cream = Ember.cream
    Column(modifier.fillMaxWidth().clip(RoundedCornerShape(Corner.card.dp)).pressable(feel = Feel.Medium, shrink = false, action = onGo)
        .semantics { contentDescription = listOfNotNull(L("Map"), away, hours).joinToString(", ") }) {
        if (!street) Box(Modifier.fillMaxWidth().height(height).background(Ember.nightCard)) {
            if (MapKitToken.on != false) AppleMap(listOf(MapPin(place.id, place.lat, place.lng, PinFace.Been(place.experience), cluster = false)), true, Modifier.fillMaxSize(),
                start = MapRegion(place.lat, place.lng, 0.0063, 0.0063), still = true)
        }
        if (away != null || hours != null) {
            Row(Modifier.fillMaxWidth().background(Ember.nightCard).padding(horizontal = 16.dp, vertical = 12.dp)) {
                val style = Typo.secondary.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold)
                if (away != null) Text(away, style = style, color = cream)
                if (away != null) Spacer(Modifier.weight(1f))
                if (hours != null) Text(hours, style = style, color = cream)
            }
        }
    }
}

@Composable
private fun Actions(place: Place, onGo: () -> Unit, onAnother: () -> Unit, modifier: Modifier) {
    val cream = Ember.cream
    val saved = Store.wantToGo.any { it.id == place.id }
    Column(modifier.fillMaxWidth().background(Ember.night).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp), Arrangement.spacedBy(12.dp)) {
        EmberButton(L("Go"), icon = "arrow.triangle.turn.up.right.diamond.fill", action = onGo)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            CapsuleButton(if (saved) L("Saved") else L("Save"), if (saved) "bookmark.fill" else "bookmark", Modifier.weight(1f)) { Store.setHitList(place, !saved) }
            CapsuleButton(L("Another"), "arrow.clockwise", Modifier.weight(1f), onAnother)
        }
    }
}

@Composable
private fun CapsuleButton(title: String, icon: String, modifier: Modifier, action: () -> Unit) {
    Row(modifier.heightIn(min = 44.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.08f)).pressable(action = action).semantics { contentDescription = title },
        Arrangement.Center, Alignment.CenterVertically) {
        Icon(sf(icon), null, Modifier.size(18.dp), tint = Ember.cream)
        Spacer(Modifier.width(6.dp))
        Text(title, style = Typo.headline, color = Ember.cream)
    }
}

/** From where you are, never from the middle of town: with no fix there's no telling, so nothing is said. */
private suspend fun howFar(place: Place): String? {
    val me = if (AppConfig.demo) TotalSurprise.here() else Here.coordinate(ask = false)?.let { Origin(it.first, it.second) } ?: return null
    val m = me.distance(place)
    if (m >= 60_000) return null
    val drive = m > 1500
    val mins = Surprise.minutes(me, place, if (drive) Surprise.Transport.Automobile else Surprise.Transport.Walking) ?: (m / if (drive) 350 else 65)
    val n = max(1, mins.roundToInt())
    return if (drive) L("About %lld min by car", n) else L("About %lld min on foot", n)
}

private suspend fun howLong(place: Place): String? {
    val raw = PlaceInfoStore.info(place)?.hours ?: return null
    val week = OpeningHours(raw) ?: return null
    val zone = CityClock.known(place) ?: return null
    return week.status(zone = zone)?.second
}
