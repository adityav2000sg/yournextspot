package com.adityavaidya.chili.app.search

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.app.home.EmberTitle
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.nav.PageBar
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.util.Locale

/** Where a place gets added by hand from: the name typed and where to start. `exact`: `near` is where it was, from a photo. */
data class PlaceToAdd(val name: String, val near: Pair<Double, Double>? = null, val exact: Boolean = false)

/** Fills SearchDoors.addByHand: the sheet over whatever asked. Lives in LogHost. */
@Composable
fun AddPlaceHost() {
    var start by remember { mutableStateOf<Pair<PlaceToAdd, (Place) -> Unit>?>(null) }
    SideEffect { SearchDoors.addByHand = { name, done -> start = PlaceToAdd(name) to done } }
    var shown by remember { mutableStateOf<Pair<PlaceToAdd, (Place) -> Unit>?>(null) }
    if (start != null) shown = start
    Sheet(start != null, { start = null }) {
        shown?.let { (s, done) -> key(s) { AddPlaceSheet(s, close = { start = null }) { p -> start = null; done(p) } } }
    }
}

private val aroundKinds = listOf("Restaurant", "Cafe", "Bakery", "Nightlife", "Brewery", "Winery", "Distillery", "FoodMarket")

/**
 * Add a place no map has: its name, what it is, and a pin you put on the spot. Anything the map already has right
 * under the pin is offered first, which also finds a place whose name you can't type.
 */
@Composable
fun AddPlaceSheet(start: PlaceToAdd, close: () -> Unit, onDone: (Place) -> Unit) {
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val naming = remember { FocusRequester() }
    var name by remember { mutableStateOf(start.name) }
    var kind by remember { mutableStateOf(KindHints.experience(start.name, null)) }
    var picked by remember { mutableStateOf(false) }
    var pin by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    var beside by remember { mutableStateOf(listOf<Place>()) }
    var saving by remember { mutableStateOf(false) }
    val control = remember { AppleMapControl() }
    val title = name.trim()
    val ready = title.isNotEmpty() && pin != null && !saving

    LaunchedEffect(Unit) {
        // At your feet when the phone knows, else over the area being looked at.
        val here = if (start.exact) start.near else Here.coordinate(ask = false)
        val c = here ?: start.near ?: (Store.city.lat to Store.city.lng)
        pin = c
        val span = (if (here == null) 1500.0 else 250.0) / 111_000.0
        control.show(MapRegion(c.first, c.second, span, span / kotlin.math.cos(Math.toRadians(c.first)).coerceAtLeast(0.2)), animated = false)
    }
    // Once the map has rested a moment: what's already there, on the exact spot.
    val pinKey = pin?.let { String.format(Locale.ROOT, "%.5f,%.5f", it.first, it.second) }
    LaunchedEffect(pinKey) {
        val p = pin ?: return@LaunchedEffect
        delay(700)
        val found = control.nearby(p.first, p.second, 60.0, aroundKinds) ?: return@LaunchedEffect
        beside = found.take(5).map { a -> val i = Place.of(a); Store.places.firstOrNull { isSame(it, i) } ?: i }
    }

    suspend fun add() {
        val c = pin ?: return
        if (!ready) return
        saving = true
        try {
            // Offline it's still added; the area and city are blank until the phone can ask.
            val mark = runCatching { control.reverse(c.first, c.second) }.getOrNull()
            val id = "$title@${String.format(Locale.ROOT, "%.4f,%.4f", c.first, c.second)}"
            val p = if (mark != null) Place.of(mark.copy(id = null, name = title, lat = c.first, lng = c.second)).copy(id = id, experience = kind, cuisine = kind.single)
                else Place(id = id, name = title, experience = kind, cuisine = kind.single, area = "", lat = c.first, lng = c.second, city = "", country = "")
            onDone(p)
        } finally { saving = false }
    }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(L("Add a spot"), leading = { IconCircle("xmark", L("Close"), size = 44.dp) { close() } }, back = null)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(24.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                EmberTitle(L("Name"), Modifier.semantics { heading() })
                val shape = RoundedCornerShape(Corner.tile.dp)
                Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).quiet(shape).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
                    if (name.isEmpty()) Text(L("Name"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink3)
                    BasicTextField(name, { n -> name = n.take(80); if (!picked) kind = KindHints.experience(name, null) }, Modifier.fillMaxWidth().focusRequester(naming),
                        singleLine = true, textStyle = Typo.body.copy(fontWeight = FontWeight.SemiBold, color = Ember.ink), cursorBrush = SolidColor(Ember.ember),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Words, autoCorrectEnabled = false, imeAction = ImeAction.Done),
                        keyboardActions = KeyboardActions(onDone = { focus.clearFocus() }))
                }
                Flow(spacing = 8.dp) {
                    for (e in Experience.entries) Chip(loc(e.single), Modifier.heightIn(min = 44.dp), selected = kind == e) { picked = true; kind = e }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                EmberTitle(L("Where is it?"), Modifier.semantics { heading() })
                Text(L("Move the map until the pin sits on the spot."), style = Typo.subheadline, color = Ember.ink2)
                Box(Modifier.fillMaxWidth().height(300.dp).clip(RoundedCornerShape(Corner.card.dp)).semantics { contentDescription = L("Where is it?") }) {
                    AppleMap(emptyList(), LocalDark.current, Modifier.fillMaxSize(), control = control,
                        onRegion = { r -> if (pin != null) pin = r.lat to r.lng })
                    // The tip of the pin is the centre of the map.
                    Icon(sf("mappin"), null, Modifier.align(Alignment.Center).offset(y = (-17).dp).size(34.dp), tint = Ember.kicker)
                }
            }
            AnimatedVisibility(beside.isNotEmpty(), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
                ResultGroup(L("Is it one of these?")) {
                    for (p in beside) PlaceResultRow(p, null) { onDone(p) }
                }
            }
        }
        Column(Modifier.background(Theme.ground).navigationBarsPadding().imePadding()) {
            Hairline()
            EmberButton(L("Add"), Modifier.padding(16.dp, 12.dp).alpha(if (ready) 1f else 0.5f), icon = "mappin.and.ellipse", enabled = ready) { scope.launch { add() } }
        }
    }
}
