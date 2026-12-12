package com.adityavaidya.chili.ui

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapLibreMapOptions
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.layers.BackgroundLayer
import org.maplibre.android.style.layers.FillLayer
import org.maplibre.android.style.layers.LineLayer
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.layers.SymbolLayer

/**
 * The map's colours. The iPhone app uses Apple's standard map, muted; we draw OpenStreetMap (OpenFreeMap tiles,
 * free, no key) and recolour every layer to Apple's palette, so the two look alike. `ember` is the onboarding's
 * city at night: Apple's dark map turned to charcoal and warmed.
 */
data class MapPalette(
    val land: Color, val park: Color, val water: Color, val building: Color,
    val road: Color, val majorRoad: Color, val label: Color, val halo: Color,
) {
    companion object {
        val Night = MapPalette(
            land = Color(0xFF1D2E43), park = Color(0xFF0D4047), water = Color(0xFF16265F), building = Color(0xFF243650),
            road = Color(0xFF38475C), majorRoad = Color(0xFF42536C), label = Color(0xFF8A97AB), halo = Color(0xFF1D2E43),
        )
        val Day = MapPalette(
            land = Color(0xFFF9F8F2), park = Color(0xFFDFECD7), water = Color(0xFFB9E6F9), building = Color(0xFFE9E7E0),
            road = Color(0xFFFFFFFF), majorRoad = Color(0xFFFFFFFF), label = Color(0xFF7A7A80), halo = Color(0xFFFFFFFF),
        )
        /** SwiftUI's .saturation(0).contrast(1.25).brightness(-0.04).colorMultiply(#FFA77E), done to each colour. */
        private fun ember(c: Color): Color {
            val l = 0.2126f * c.red + 0.7152f * c.green + 0.0722f * c.blue
            val v = ((l - 0.5f) * 1.25f + 0.5f - 0.04f).coerceIn(0f, 1f)
            return Color(v * 1f, v * (0xA7 / 255f), v * (0x7E / 255f))
        }
        val Ember: MapPalette = Night.let { n ->
            MapPalette(ember(n.land), ember(n.park), ember(n.water), ember(n.building), ember(n.road), ember(n.majorRoad), ember(n.label), ember(n.halo))
        }
    }
}

private const val STYLE = "https://tiles.openfreemap.org/styles/positron"

private fun hex(c: Color) = String.format("#%06X", 0xFFFFFF and c.toArgb())

/** Recolours an OpenMapTiles style (positron) to a palette, layer by layer. */
private fun recolour(st: Style, p: MapPalette) {
    for (layer in st.layers) {
        val id = layer.id.lowercase()
        when (layer) {
            is BackgroundLayer -> layer.setProperties(PropertyFactory.backgroundColor(hex(p.land)))
            is FillLayer -> when {
                "water" in id -> layer.setProperties(PropertyFactory.fillColor(hex(p.water)), PropertyFactory.fillOpacity(1f))
                listOf("park", "wood", "grass", "forest", "landcover", "cemetery", "pitch", "golf", "garden").any { it in id } ->
                    layer.setProperties(PropertyFactory.fillColor(hex(p.park)), PropertyFactory.fillOpacity(1f))
                "building" in id -> layer.setProperties(PropertyFactory.fillColor(hex(p.building)), PropertyFactory.fillOpacity(0.9f))
                "aeroway" in id || "landuse" in id -> layer.setProperties(PropertyFactory.fillColor(hex(p.land)))
            }
            is LineLayer -> when {
                "water" in id -> layer.setProperties(PropertyFactory.lineColor(hex(p.water)))
                "boundary" in id || "admin" in id -> layer.setProperties(PropertyFactory.lineColor(hex(p.road)), PropertyFactory.lineOpacity(0.5f))
                listOf("motorway", "trunk", "primary").any { it in id } -> layer.setProperties(PropertyFactory.lineColor(hex(p.majorRoad)))
                listOf("road", "highway", "street", "bridge", "tunnel", "path", "transport", "rail", "minor", "secondary", "tertiary", "service").any { it in id } ->
                    layer.setProperties(PropertyFactory.lineColor(hex(p.road)))
            }
            is SymbolLayer -> {
                // Apple's muted map has no shop or restaurant pins; keep the names of places and streets only.
                if ("poi" in id) layer.setProperties(PropertyFactory.visibility("none"))
                else layer.setProperties(PropertyFactory.textColor(hex(p.label)), PropertyFactory.textHaloColor(hex(p.halo)), PropertyFactory.iconOpacity(0f))
            }
        }
    }
}

/** Something drawn over the map at a coordinate. `bottom` anchors it by its foot (a photo bubble's point). */
class MapPin(val key: String, val lat: Double, val lng: Double, val bottom: Boolean = false, val clamp: Boolean = false, val dy: Dp = 0.dp, val content: @Composable () -> Unit)

/** A region, like MapKit's: a centre and a span in degrees of latitude (longitude scaled to match). */
data class Region(val lat: Double, val lng: Double, val latSpan: Double, val lngSpan: Double = latSpan)

/**
 * A map with Compose drawn on top: pins, photo bubbles, callouts. The camera fits `region` and moves when it
 * changes (`animate` glides there). Not interactive unless asked.
 */
@Composable
fun ChiliMap(
    region: Region,
    modifier: Modifier = Modifier,
    palette: MapPalette = if (E.dark) MapPalette.Night else MapPalette.Day,
    pins: List<MapPin> = emptyList(),
    interactive: Boolean = false,
    animate: Boolean = false,
    animateMs: Int = 600,
) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var map by remember { mutableStateOf<MapLibreMap?>(null) }
    var style by remember { mutableStateOf<Style?>(null) }
    var tick by remember { mutableIntStateOf(0) }
    var sized by remember { mutableStateOf(false) }

    val view = remember {
        MapLibre.getInstance(context)
        // TextureView, so the map clips to rounded corners and fades like any other view.
        MapView(context, MapLibreMapOptions.createFromAttributes(context).textureMode(true)).apply {
            onCreate(null)
            addOnLayoutChangeListener { v, _, _, _, _, _, _, _, _ -> if (v.width > 0 && v.height > 0) { sized = true; tick++ } }
            getMapAsync { m ->
                m.uiSettings.isAttributionEnabled = true
                m.uiSettings.isLogoEnabled = false
                m.uiSettings.isCompassEnabled = false
                m.uiSettings.isRotateGesturesEnabled = false
                m.uiSettings.isTiltGesturesEnabled = false
                m.uiSettings.setAllGesturesEnabled(interactive)
                m.uiSettings.isRotateGesturesEnabled = false
                m.addOnCameraMoveListener { tick++ }
                m.addOnCameraIdleListener { tick++ }
                map = m
            }
        }
    }

    DisposableEffect(lifecycle) {
        val obs = LifecycleEventObserver { _, e ->
            when (e) {
                Lifecycle.Event.ON_START -> view.onStart()
                Lifecycle.Event.ON_RESUME -> view.onResume()
                Lifecycle.Event.ON_PAUSE -> view.onPause()
                Lifecycle.Event.ON_STOP -> view.onStop()
                else -> {}
            }
        }
        lifecycle.addObserver(obs)
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) view.onStart()
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) view.onResume()
        onDispose {
            lifecycle.removeObserver(obs)
            view.onPause(); view.onStop(); view.onDestroy()
        }
    }

    LaunchedEffect(map, palette) {
        val m = map ?: return@LaunchedEffect
        m.setStyle(Style.Builder().fromUri(STYLE)) { st -> runCatching { recolour(st, palette) }; style = st; tick++ }
    }

    var placed by remember { mutableStateOf<Region?>(null) }
    LaunchedEffect(map, sized, region) {
        val m = map ?: return@LaunchedEffect
        if (!sized) return@LaunchedEffect
        val b = LatLngBounds.Builder()
            .include(LatLng(region.lat + region.latSpan / 2, region.lng - region.lngSpan / 2))
            .include(LatLng(region.lat - region.latSpan / 2, region.lng + region.lngSpan / 2))
            .build()
        val u = CameraUpdateFactory.newLatLngBounds(b, 0)
        runCatching { if (animate && placed != null) m.animateCamera(u, animateMs) else m.moveCamera(u) }
        placed = region
        tick++
    }

    Box(modifier) {
        AndroidView(factory = { view }, modifier = Modifier.fillMaxSize())
        val m = map
        if (m != null && style != null) {
            // Read so a camera move re-places the pins.
            val t = tick
            Layout(content = { pins.forEach { p -> key(p.key) { Box { p.content() } } } }, modifier = Modifier.fillMaxSize()) { measurables, c ->
                val ps = measurables.map { it.measure(c.copy(minWidth = 0, minHeight = 0)) }
                layout(c.maxWidth, c.maxHeight) {
                    if (t < 0) return@layout
                    ps.forEachIndexed { i, pl ->
                        val pin = pins[i]
                        val pt = m.projection.toScreenLocation(LatLng(pin.lat, pin.lng))
                        var x = pt.x.toInt() - pl.width / 2
                        if (pin.clamp) { val m = 20.dp.roundToPx(); x = x.coerceIn(m, maxOf(m, c.maxWidth - pl.width - m)) }
                        val y = (if (pin.bottom) pt.y.toInt() - pl.height else pt.y.toInt() - pl.height / 2) + pin.dy.roundToPx()
                        pl.place(x, y)
                    }
                }
            }
        }
    }
}

/** Frames places like MapKit's region for them: centre of the box, span with room around it. */
fun regionFor(places: List<PlaceDto>, pad: Double = 1.6, min: Double = 0.03): Region {
    val ps = places.filter { it.lat != null && it.lng != null }
    if (ps.isEmpty()) return Region(51.51, -0.12, 0.2)
    val lats = ps.map { it.lat!! }; val lngs = ps.map { it.lng!! }
    val span = maxOf(min, maxOf(lats.max() - lats.min(), lngs.max() - lngs.min()) * pad)
    return Region((lats.max() + lats.min()) / 2, (lngs.max() + lngs.min()) / 2, span)
}

/** A glowing map pin in the kind's colour. The better you rated it, the more it glows; it breathes. */
@Composable
fun EmberPin(e: Experience, rating: Verdict? = null, hollow: Boolean = false, breathe: Boolean = true, scale: Float = 1f) {
    if (hollow) {
        Box(Modifier.scale(scale).size(14.dp).clip(CircleShape).background(Color(0xFF0B0807).copy(alpha = 0.6f)).border(2.5.dp, e.pinGlow, CircleShape))
        return
    }
    val heat = when (rating) { Verdict.Obsessed -> 0.7f; Verdict.GoBack -> 0.5f; Verdict.Solid -> 0.35f; else -> 0.22f }
    val lit = if (breathe) {
        val tr = rememberInfiniteTransition(label = "breathe")
        val start = remember { (0..1200).random() }
        tr.animateFloat(0f, 1f, infiniteRepeatable(tween(2400, delayMillis = 0), RepeatMode.Reverse, initialStartOffset = androidx.compose.animation.core.StartOffset(start)), label = "lit").value
    } else 0f
    val glow = (heat + 0.25f * lit).coerceAtMost(1f)
    val s = scale * (1f + 0.08f * lit)
    Box(Modifier.size(40.dp * scale), contentAlignment = androidx.compose.ui.Alignment.Center) {
        // The glow: a soft halo in the kind's colour.
        Box(
            Modifier.size(34.dp * scale).drawBehind {
                drawCircle(Brush.radialGradient(listOf(e.pinGlow.copy(alpha = glow), Color.Transparent), center = Offset(size.width / 2, size.height / 2), radius = size.minDimension / 2))
            }
        )
        Box(
            Modifier.scale(s).size(18.dp).clip(CircleShape)
                .background(Brush.radialGradient(e.pinStops, center = Offset(0.35f * 18 * Ember.density, 0.3f * 18 * Ember.density), radius = 12 * Ember.density))
                .border(2.dp, Color.White.copy(alpha = 0.85f), CircleShape)
        )
    }
}

/** The best few spots on the map: their photo in an ember ring, with a small point. */
@Composable
fun PhotoBubble(place: PlaceDto) {
    Column(horizontalAlignment = androidx.compose.ui.Alignment.CenterHorizontally) {
        Box(
            Modifier.shadow(12.dp, CircleShape, ambientColor = Ember.glow.copy(alpha = 0.55f), spotColor = Ember.glow.copy(alpha = 0.55f))
                .size(56.dp).clip(CircleShape).background(Ember.fill).padding(3.dp)
        ) { PlaceThumb(place, Modifier.fillMaxSize().clip(CircleShape), corner = 28.dp) }
        Box(Modifier.offset(y = (-6).dp).size(10.dp).rotate(45f).background(Ember.ember))
    }
}

/** A map marker for the Hit list or a hollow spot, used by older screens. */
@Composable
fun MapDot(color: Color, size: Dp = 12.dp) { Box(Modifier.size(size).clip(RoundedCornerShape(size)).background(color)) }
