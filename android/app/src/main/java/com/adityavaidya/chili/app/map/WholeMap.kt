package com.adityavaidya.chili.app.map

import androidx.compose.animation.*
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.*
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.map.*
import com.adityavaidya.chili.kit.nav.*

// A small map on a page is a picture. This is the way into it: tapped anywhere, it fills the screen, and every pin opens (WholeMap.swift).

/** One place on a small map of where somebody goes, and the page a tap on it opens. `line`: "Loved it, 12 December", or who from the crew went. */
class WholePin(val place: Place, val line: String, val route: Page)

@Composable
fun OpensWhole(title: String, pins: List<WholePin>, start: () -> MapRegion, modifier: Modifier = Modifier, map: @Composable BoxScope.() -> Unit) {
    var opened by remember { mutableStateOf(false) }
    Box(modifier) {
        map()
        // Over the map: a web view keeps every touch it's given.
        Box(Modifier.matchParentSize().pressable(shrink = false) { opened = true }.semantics { contentDescription = L("Full screen") })
        Box(Modifier.align(Alignment.TopEnd).padding(12.dp).size(44.dp).glass(CircleShape, dark = false), Alignment.Center) { Icon(sf("arrow.up.left.and.arrow.down.right"), null, Modifier.size(15.dp), tint = Ember.ink) }
    }
    FullCover(opened, { opened = false }) { SheetPages { WholeMapPage(title, pins, remember { start() }) } }
}

@Composable
private fun WholeMapPage(title: String, pins: List<WholePin>, start: MapRegion) {
    val c = LocalContext.current; val pages = LocalPages.current; val control = remember { AppleMapControl() }; val close = LocalDismiss.current
    var region by remember { mutableStateOf<MapRegion?>(null) }
    // What was tapped: one place, or a few that stand on the same spot.
    var picked by remember { mutableStateOf(listOf<String>()) }
    val width = LocalConfiguration.current.screenWidthDp.toFloat()
    val scale = (region ?: start).let { MapPoints.WORLD * it.dLng / 360.0 / maxOf(1f, width) }
    val bunches = PinBunch.make(pins.map { it.place }, scale) { 32f }
    Column(Modifier.fillMaxSize().background(Theme.ground).navigationBarsPadding()) {
        Spacer(Modifier.statusBarsPadding())
        SheetBar(title, close)
        Box(Modifier.weight(1f).fillMaxWidth()) {
            AppleMap(bunches.map { b -> val p = b.only
                if (p == null) MapPin(b.id, b.lat, b.lng, PinFace.Count(b.places.size), 32f, cluster = false)
                else MapPin(p.id, p.lat, p.lng, PinFace.Been(p.experience), 32f, if (pins.size <= 24) p.name else "", on = p.id in picked, cluster = false)
            }, LocalDark.current, Modifier.fillMaxSize(), control, start, onTap = { id ->
                Haptics.play(c, Feel.Selection)
                val b = bunches.firstOrNull { it.id == id || it.only?.id == id } ?: return@AppleMap; val p = b.only
                val la = b.places.map { it.lat }; val lo = b.places.map { it.lng }
                if (p != null) picked = if (picked == listOf(p.id)) emptyList() else listOf(p.id)
                else if (maxOf(la.max() - la.min(), lo.max() - lo.min()) < 0.0004) picked = b.places.map { it.id }
                else { picked = emptyList(); control.show(MapRegion(b.lat, b.lng, b.span, b.span), animated = true) }
            }, onRegion = { region = it })
        }
        AnimatedVisibility(picked.isNotEmpty(), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            Column(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp)) {
                pins.filter { it.place.id in picked }.take(4).forEachIndexed { i, p ->
                    if (i > 0) Hairline()
                    Row(Modifier.fillMaxWidth().rowPress { pages.push(p.route) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                        PlaceThumb(p.place, Modifier.size(52.dp), side = 52.dp, cornerRadius = 12f)
                        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                            Text(p.place.name, style = Typo.headline, color = Ember.ink, maxLines = 2)
                            if (p.line.isNotEmpty()) Text(p.line, style = Typo.secondary, color = Ember.ink2, maxLines = 2)
                        }
                        EmberChevron()
                    }
                }
            }
        }
    }
}
