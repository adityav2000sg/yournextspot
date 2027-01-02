package com.adityavaidya.chili.app.explore

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.home.EmberTitle
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.app.friends.fillBleed
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceHero
import com.adityavaidya.chili.kit.art.PlaceThumb
import kotlin.math.max
import kotlin.math.roundToInt

private fun go(context: android.content.Context, p: Place) {
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/dir/?api=1&destination=${p.lat},${p.lng}"))) }
}

/** The top pick card: the ranking's favourite with a vote behind it, who vouches, and what to do about it. */
@Composable
fun ExploreTopPick(
    spot: ExploreSpot, origin: Pair<Double, Double>, working: Boolean, lastFree: Boolean, turns: Int, turn: () -> Unit,
    onOpen: () -> Unit, onAnother: () -> Unit, onNotForMe: (TastePrefs.NotForMe) -> Unit, modifier: Modifier = Modifier,
    /** Told whether the picture and the line under it are above the bottom of the screen. */
    onSeen: (Boolean) -> Unit = {},
) {
    val context = LocalContext.current
    val screen = androidx.compose.ui.platform.LocalView.current
    val place = spot.place
    Column(modifier.fillMaxWidth().emberSurface(RoundedCornerShape(Corner.card.dp)).padding(16.dp), Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f).pressable(action = onOpen).semantics { onClick(L("Opens the spot's page")) { onOpen(); true } }, Arrangement.spacedBy(4.dp)) {
                Text(L("Best match"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
                Text(place.name, style = TypoStep.Group.style, color = Ember.ink, maxLines = 2)
            }
            val angle by animateFloatAsState(turns * 360f, spring(dampingRatio = 0.7f, stiffness = 130f), label = "turn")
            Box(Modifier.size(44.dp).quiet(CircleShape).graphicsLayer { alpha = if (working) 0.5f else 1f }
                .pressable(enabled = !working) { turn(); onAnother() }.semantics { contentDescription = if (working) L("Picking") else L("Another pick") }, Alignment.Center) {
                Icon(sf("arrow.clockwise"), null, Modifier.size(17.dp).rotate(angle), tint = Ember.ink)
            }
        }
        if (lastFree) Text(L("That was your last free pick this month."), style = Typo.secondary, color = Ember.ink2)
        Column(Modifier.fillMaxWidth().pressable(action = onOpen).onGloballyPositioned { onSeen(it.boundsInWindow().bottom <= screen.height + 1) }, Arrangement.spacedBy(12.dp)) {
            // The name already stands above the picture, so it isn't written on it as well.
            PlaceThumb(place, Modifier.fillMaxWidth().height(160.dp).clip(RoundedCornerShape(Corner.tile.dp)), side = 260.dp, cornerRadius = 0f, hero = true)
            Text(ExploreRowText.meta(spot, origin), style = Typo.secondary, color = Ember.ink2, maxLines = 2)
        }
        for (v in spot.vouches.sortedByDescending { it.strength }) VouchLine(v)
        spot.mine?.let { mine -> if (spot.vouches.none { it.kind == ExploreVouch.Kind.Mine }) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(sf(mine.symbol), null, Modifier.size(12.dp), tint = Ember.ink2); Text(ExploreVouch.says(L("You"), mine), style = Typo.caption, color = Ember.ink2)
        } }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            EmberButton(L("Directions"), Modifier.weight(1f), height = 44.dp) { go(context, place) }
            val saved = Store.wantToGo.any { it.id == place.id }
            GlassButton(L("Hit list"), icon = if (saved) "bookmark.fill" else "bookmark", height = 44.dp) { Store.setHitList(place, !saved) }
            TapMenu(TastePrefs.NotForMe.entries.map { why -> MenuItem(why.title) { onNotForMe(why) } }, L("Not for me")) { IconCircleLabel("hand.thumbsdown", size = 46.dp) }
        }
    }
}

@Composable
private fun VouchLine(v: ExploreVouch) {
    val context = LocalContext.current
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        if (v.friends.isNotEmpty()) Faces(v.friends, 26)
        else Icon(sf(v.icon), null, Modifier.width(26.dp).height(16.dp), tint = Ember.link)
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(v.line, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                if (v.friends.isNotEmpty()) v.rating?.let { Icon(sf(it.symbol), null, Modifier.size(13.dp), tint = Ember.ink2) }
            }
            val u = v.url
            if (u != null) Row(Modifier.pressable(feel = Feel.Light) { Leave.web(context, u) }, horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(v.source ?: Uri.parse(u).host ?: L("Source"), style = Typo.secondary, color = Ember.link)
                Icon(sf("arrow.up.right"), null, Modifier.size(10.dp), tint = Ember.link)
            } else v.source?.let { Text(it, style = Typo.caption, color = Ember.ink2) }
        }
    }
}

@Composable
private fun Faces(fs: List<Friend>, size: Int) {
    Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
        for (f in fs.take(3)) Avatar(f, size.dp, Modifier.border(if (size > 20) 2.dp else 1.5.dp, Theme.ground, CircleShape))
    }
}

object ExploreRowText {
    fun distance(p: Place, o: Pair<Double, Double>): String {
        val m = metres(p.lat, p.lng, o.first, o.second)
        return if (m >= 1000) String.format(java.util.Locale.getDefault(), "%.1f km", m / 1000) else "${max(10, (m / 10).toInt() * 10)} m"
    }
    fun meta(s: ExploreSpot, o: Pair<Double, Double>): String {
        val area = s.place.area
        return listOfNotNull(loc(s.place.realCuisine ?: s.place.experience.single), area.ifEmpty { null }, distance(s.place, o)).joinToString(", ")
    }
}

/** A row: its picture, name, where and how far, open or not, and who vouches. */
@Composable
fun ExploreRow(spot: ExploreSpot, origin: Pair<Double, Double>, saved: Boolean, onOpen: () -> Unit, onSave: () -> Unit) {
    var open by remember(spot.id) { mutableStateOf<OpenToday>(OpenToday.Unknown) }
    LaunchedEffect(spot.id) {
        CityClock.known(spot.place)
        open = RightNow.today(spot.place)
        // Hours for the spots with a vote, which are the ones you'll most likely open.
        if (!spot.vouched || open != OpenToday.Unknown || AppConfig.demo) return@LaunchedEffect
        PlaceInfoStore.info(spot.place)
        open = RightNow.today(spot.place)
    }
    val closed = ClosedPlaces.isClosed(spot.place)
    val openText: Pair<String, Boolean>? = spot.ranked?.google?.openNow?.let { if (it) L("Open now") to true else L("Closed now") to false } ?: when (val o = open) {
        OpenToday.Open -> L("Open now") to true
        is OpenToday.OpensAt -> L("Opens %@", OpeningHours.clock(o.minutes)) to false
        OpenToday.Shut -> L("Closed today") to false
        else -> null
    }
    Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(Modifier.weight(1f).rowPress(action = onOpen).graphicsLayer { alpha = if (closed) 0.5f else 1f }.padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.Top) {
            PlaceThumb(spot.place, Modifier.size(60.dp), side = 60.dp, cornerRadius = 12f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(spot.place.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                Text(ExploreRowText.meta(spot, origin), style = Typo.secondary, color = Ember.ink2, maxLines = 2)
                if (closed) Text(L("Closed for good"), style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                else openText?.let { (t, on) -> Text(t, style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = if (on) Theme.green else Ember.ink2) }
                for (v in spot.vouches.sortedByDescending { it.strength }) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    if (v.friends.isNotEmpty()) Faces(v.friends, 18) else Icon(sf(v.rating?.symbol ?: v.icon), null, Modifier.size(11.dp), tint = Ember.ink2)
                    Text(v.line, style = Typo.caption, color = Ember.ink2, maxLines = 2)
                    if (v.friends.isNotEmpty()) v.rating?.let { Icon(sf(it.symbol), null, Modifier.size(11.dp), tint = Ember.ink2) }
                }
                spot.mine?.let { mine -> if (spot.vouches.none { it.kind == ExploreVouch.Kind.Mine }) Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                    Icon(sf(mine.symbol), null, Modifier.size(12.dp), tint = Ember.ink2); Text(ExploreVouch.says(L("You"), mine), style = Typo.caption, color = Ember.ink2)
                } }
            }
        }
        Box(Modifier.padding(top = 8.dp).size(44.dp).pressable(feel = Feel.Light, action = onSave).semantics { contentDescription = if (saved) L("Take off your hit list") else L("Save to your hit list") }, Alignment.Center) {
            Icon(sf(if (saved) "bookmark.fill" else "bookmark"), null, Modifier.size(20.dp), tint = if (saved) Ember.ink else Ember.ink2)
        }
    }
}

object ExploreFilterRules {
    val stops = listOf(500.0, 1000.0, 1500.0, 2000.0, 3000.0, 5000.0, 8000.0, 12_000.0, 20_000.0, 40_000.0)
    val prices = listOf("$", "$$", "$$$", "$$$$")
    fun label(m: Double): String = if (m < 1000) "${(m / 50).roundToInt() * 50} m" else {
        val k = m / 1000; if (k == Math.floor(k)) "${k.toInt()} km" else String.format(java.util.Locale.getDefault(), "%.1f km", k)
    }
}

/** Tap who's coming: their spots and tastes go into the picks. */
@Composable
private fun Coming(m: ExploreModel) {
    val sharing = Store.friends.filter { com.adityavaidya.chili.core.FriendProfiles.summary(it).sharing }
    if (sharing.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        EmberTitle(L("Who's coming?"))
        Text(if (m.withFriends.isEmpty()) L("Tap a friend to get places that suit you both.") else m.groupLine(ExploreModel.GroupLine.Picking), style = Typo.secondary, color = Ember.ink2)
        // The faces sit in the middle of wider columns: drawn in by that much, so the first starts on the margin.
        Row(Modifier.fillBleed().horizontalScroll(rememberScrollState()).padding(start = (Theme.margin - 6).dp, end = Theme.margin.dp), Arrangement.spacedBy(8.dp), Alignment.Top) {
            for (f in sharing) com.adityavaidya.chili.app.friends.FriendPickFace(f, m.withFriends.any { it.id == f.id }, 46.dp) { m.toggle(f) }
        }
    }
}

/** Filters: who's coming, how far, what kind, what cuisine, what price. */
@Composable
fun ExploreFilters(m: ExploreModel, dismiss: () -> Unit) {
    var stop by remember { mutableFloatStateOf(ExploreFilterRules.stops.withIndex().minByOrNull { kotlin.math.abs(it.value - m.radius) }?.index?.toFloat() ?: 2f) }
    val metres = ExploreFilterRules.stops[stop.roundToInt().coerceIn(0, ExploreFilterRules.stops.size - 1)]
    val context = LocalContext.current
    val cuisines = remember {
        val n = HashMap<String, Int>()
        for (v in Store.visits) if (v.place.experience == Experience.Restaurant) v.place.realCuisine?.let { n[it] = (n[it] ?: 0) + 1 }
        val mine = n.entries.sortedWith(compareBy({ -it.value }, { it.key })).take(8).map { it.key }
        val usual = listOf("Japanese", "Italian", "Chinese", "Indian", "Thai", "Korean", "Mexican", "French", "Vietnamese", "Spanish", "Greek", "Middle Eastern", "American", "Seafood", "Steak", "Vegetarian")
        mine + usual.filter { u -> mine.none { it.equals(u, true) } }
    }
    Sheet(true, dismiss) {
        Column(Modifier.fillMaxWidth()) {
            Row(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                CloseButton(action = dismiss)
                Text(L("Filters"), Modifier.weight(1f), style = Typo.headline, color = Ember.ink, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                Spacer(Modifier.width(44.dp))
            }
            Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 32.dp), Arrangement.spacedBy(24.dp)) {
                Coming(m)
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    EmberTitle(L("How far"), count = ExploreFilterRules.label(metres))
                    Slider(stop, { v -> if (v.roundToInt() != stop.roundToInt()) Haptics.play(context, Feel.Selection); stop = v }, valueRange = 0f..(ExploreFilterRules.stops.size - 1).toFloat(),
                        steps = ExploreFilterRules.stops.size - 2, onValueChangeFinished = { m.chooseRadius(metres) },
                        colors = SliderDefaults.colors(thumbColor = Ember.ember, activeTrackColor = Ember.ember))
                    val walk = (metres / 80).roundToInt(); val car = (metres / 350).roundToInt() + 3
                    Text(if (walk <= 60) L("About %lld min on foot, %lld by car", walk, car) else L("About %lld min by car", car), style = Typo.secondary, color = Ember.ink2)
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    EmberTitle(L("What kind"))
                    Flow { for (e in Experience.entries) Chip(e.title, selected = m.text == null && m.kind == e) { m.chooseKind(e) } }
                }
                if (m.kind == Experience.Restaurant) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    EmberTitle(L("Cuisine"))
                    Flow {
                        Chip(L("Any"), selected = m.cuisine == null) { m.chooseCuisine(null) }
                        for (c in cuisines) Chip(loc(c), selected = m.cuisine == c) { m.chooseCuisine(if (m.cuisine == c) null else c) }
                    }
                }
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    EmberTitle(L("Price"))
                    Flow {
                        Chip(L("Any"), selected = m.maxPrice == null) { m.maxPrice = null }
                        for (n in 1..4) Chip(if (n == 1) "$" else L("Up to %@", ExploreFilterRules.prices[n - 1]), selected = m.maxPrice == n) { m.maxPrice = n }
                    }
                    if (m.maxPrice != null) Text(L("Shows only spots whose price we know."), style = Typo.secondary, color = Ember.ink2)
                }
            }
            EmberButton(L("Show spots"), Modifier.padding(horizontal = Theme.margin.dp, vertical = 12.dp), action = dismiss)
        }
    }
}
