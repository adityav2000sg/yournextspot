package com.adityavaidya.chili.ui

import android.graphics.PointF
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.data.Spot
import org.maplibre.android.MapLibre
import org.maplibre.android.camera.CameraPosition
import org.maplibre.android.camera.CameraUpdateFactory
import org.maplibre.android.geometry.LatLng
import org.maplibre.android.geometry.LatLngBounds
import org.maplibre.android.maps.MapLibreMap
import org.maplibre.android.maps.MapView
import org.maplibre.android.maps.Style
import org.maplibre.android.style.expressions.Expression
import org.maplibre.android.style.layers.CircleLayer
import org.maplibre.android.style.layers.PropertyFactory
import org.maplibre.android.style.sources.GeoJsonSource
import org.maplibre.geojson.Feature
import org.maplibre.geojson.FeatureCollection
import org.maplibre.geojson.Point

/** Free vector maps from OpenFreeMap (OpenStreetMap data), no key and no bill. */
private fun styleUrl(dark: Boolean) =
    if (dark) "https://tiles.openfreemap.org/styles/dark" else "https://tiles.openfreemap.org/styles/positron"

/**
 * Your spots on a map: one glowing pin per place, in its verdict's colour, the best ones biggest. Tapping a pin
 * opens the spot.
 */
@Composable
fun SpotsMap(spots: List<Spot>, dark: Boolean, modifier: Modifier = Modifier, fitPadding: Int = 160, focus: LatLng? = null, interactive: Boolean = true, onSpot: (Spot) -> Unit = {}) {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val latestSpots by rememberUpdatedState(spots)
    val tap by rememberUpdatedState(onSpot)
    var map by remember { mutableStateOf<MapLibreMap?>(null) }
    var loadedStyle by remember { mutableStateOf<Style?>(null) }
    var fitted by remember { mutableStateOf(false) }

    val view = remember {
        MapLibre.getInstance(context)
        MapView(context).apply {
            onCreate(null)
            getMapAsync { m ->
                map = m
                m.uiSettings.isAttributionEnabled = true
                m.uiSettings.isLogoEnabled = false
                m.uiSettings.isCompassEnabled = false
                m.uiSettings.isRotateGesturesEnabled = false
                m.uiSettings.isTiltGesturesEnabled = false
                if (!interactive) m.uiSettings.setAllGesturesEnabled(false)
                m.cameraPosition = CameraPosition.Builder().target(LatLng(20.0, 10.0)).zoom(1.2).build()
                m.addOnMapClickListener { ll ->
                    val pt: PointF = m.projection.toScreenLocation(ll)
                    val hit = m.queryRenderedFeatures(android.graphics.RectF(pt.x - 24, pt.y - 24, pt.x + 24, pt.y + 24), "spots-core").firstOrNull()
                    val key = hit?.getStringProperty("key")
                    val s = latestSpots.firstOrNull { it.place.key == key }
                    if (s != null) { tap(s); true } else false
                }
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

    LaunchedEffect(map, dark) {
        val m = map ?: return@LaunchedEffect
        loadedStyle = null
        m.setStyle(Style.Builder().fromUri(styleUrl(dark))) { st ->
            st.addSource(GeoJsonSource("spots"))
            st.addLayer(
                CircleLayer("spots-glow", "spots").withProperties(
                    PropertyFactory.circleRadius(Expression.product(Expression.get("size"), Expression.literal(2.1f))),
                    PropertyFactory.circleColor(Expression.get("color")),
                    PropertyFactory.circleOpacity(0.28f),
                    PropertyFactory.circleBlur(0.9f),
                )
            )
            st.addLayer(
                CircleLayer("spots-core", "spots").withProperties(
                    PropertyFactory.circleRadius(Expression.get("size")),
                    PropertyFactory.circleColor(Expression.get("color")),
                    PropertyFactory.circleStrokeColor(if (dark) "#0B0807" else "#FFFFFF"),
                    PropertyFactory.circleStrokeWidth(2f),
                )
            )
            loadedStyle = st
        }
    }

    LaunchedEffect(loadedStyle, spots) {
        val st = loadedStyle ?: return@LaunchedEffect
        val m = map ?: return@LaunchedEffect
        val placed = spots.filter { it.place.lat != null && it.place.lng != null }
        val features = placed.map { s ->
            Feature.fromGeometry(Point.fromLngLat(s.place.lng!!, s.place.lat!!)).apply {
                addStringProperty("key", s.place.key)
                addStringProperty("color", String.format("#%06X", 0xFFFFFF and s.best.color.toArgb()).let { if (s.best.value == 1) "#8A827A" else it })
                addNumberProperty("size", 5f + s.best.value * 1.3f)
            }
        }
        st.getSourceAs<GeoJsonSource>("spots")?.setGeoJson(FeatureCollection.fromFeatures(features))
        if (focus != null) {
            m.cameraPosition = CameraPosition.Builder().target(focus).zoom(14.5).build()
        } else if (!fitted && placed.isNotEmpty()) {
            // Fit the city you've logged most in, not every city at once (a world view tells you nothing).
            val city = placed.groupBy { it.place.city ?: "" }.maxBy { it.value.size }.value
            val fit = {
                if (city.size == 1) {
                    m.cameraPosition = CameraPosition.Builder().target(LatLng(city[0].place.lat!!, city[0].place.lng!!)).zoom(13.0).build()
                } else {
                    val b = LatLngBounds.Builder().apply { city.forEach { include(LatLng(it.place.lat!!, it.place.lng!!)) } }.build()
                    m.moveCamera(CameraUpdateFactory.newLatLngBounds(b, fitPadding))
                }
            }
            // The map needs its size before it can fit bounds; wait for layout if it hasn't happened yet.
            if (view.width > 0 && view.height > 0) { if (runCatching(fit).isSuccess) fitted = true }
            else view.post { if (runCatching(fit).isSuccess) fitted = true }
        }
    }

    AndroidView(factory = { view }, modifier = modifier)
}
