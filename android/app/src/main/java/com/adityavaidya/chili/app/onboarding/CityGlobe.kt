package com.adityavaidya.chili.app.onboarding

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.Ember
import java.util.TimeZone
import kotlin.math.*
import kotlin.random.Random

/** The world's land as an even spread of dots, and the cities where people eat out (LandDots.swift and SparkField's cities): assets/globe.txt. */
object GlobeDots {
    class Spark(val lat: Double, val lng: Double, val size: Double, val hot: Boolean)
    private val lines by lazy { ChiliApp.instance.assets.open("globe.txt").bufferedReader().use { it.readLines() } }
    /** Latitude and longitude, in degrees. A row for each latitude, then each dot's longitude as the step from the one before it, in tenths. */
    val land: List<Pair<Double, Double>> by lazy { lines.filter { !it.startsWith("cities") && ':' in it }.flatMap { l -> val (a, b) = l.split(":"); var lng = 0.0; b.trim().split(" ").map { lng += it.toDouble(); a.toDouble() / 10 to lng / 10 } } }
    /** The longitude your clock lives at: the globe faces home. */
    val homeLng: Double get() = TimeZone.getDefault().getOffset(System.currentTimeMillis()) / 1000.0 / 240
    private fun gap(a: Double, b: Double): Double { val d = abs(a - b) % 360; return if (d > 180) 360 - d else d }
    /** Home first, then every city and two small lights beside it. The same sky every time. */
    val sparks: List<Spark> by lazy {
        val c = lines.first { it.startsWith("cities:") }.removePrefix("cities:").split(" ").map { val (a, b) = it.split(","); a.toDouble() to b.toDouble() }; val h = homeLng; val r = Random(7)
        val home = c.minBy { gap(it.second, h) + abs(it.first - 25) / 60 }
        listOf(Spark(home.first, home.second, 2.4, true)) + c.flatMap { (a, b) -> (0..2).map { k -> val o = if (k == 0) 0.0 else 3.2; Spark(a + (r.nextDouble() * 2 - 1) * o, b + (r.nextDouble() * 2 - 1) * o, 0.6 + r.nextDouble() * 0.9, r.nextDouble() > 0.5) } }.shuffled(r).take(459)
    }
}

/** The globe the first screen keeps (CityGlobe in FirstOpenFilm.swift), at rest: the world in dots, home in front, and every city's light. It sits between [top] and [wordsTop], in dp. */
@Composable
fun CityGlobe(top: Float, wordsTop: Float, modifier: Modifier = Modifier, day: Boolean = false) {
    val hi = Ember.emberHi; val lo = Ember.emberLo; val ember = Color(0xFFE04A55)
    val spin = remember { GlobeDots.homeLng - 2 }; val sparks = GlobeDots.sparks; val lean = min(30.0, max(-20.0, sparks[0].lat * 0.8)) * PI / 180
    Canvas(modifier.clearAndSetSemantics {}) {
        val full = minOf(size.width / density * 0.6f, (wordsTop - 20 - top) / 2 * 1.05f, 460f)
        // Hardly any room: no globe rather than a ball.
        if (full <= 90) return@Canvas
        val radius = full.dp.toPx(); val c = Offset(size.width / 2, (wordsTop - 20 - full).dp.toPx())
        fun place(lat: Double, lng: Double): Triple<Float, Float, Double> {
            val a = (lng - spin) * PI / 180; val b = lat * PI / 180; val x = cos(b) * sin(a); val y = sin(b); val z = cos(b) * cos(a); val up = y * cos(lean) - z * sin(lean)
            return Triple((c.x + x * radius).toFloat(), (c.y - up * radius).toFloat(), y * sin(lean) + z * cos(lean))
        }
        val skin = if (day) arrayOf(0f to Color(0xFFFFFDF9), 1f to Color(0xFFF6E4D2)) else arrayOf(0f to Color(0xFF241513), 0.1f to Color(0xFF241513), 0.7f to Color(0xFF170E0C), 1f to Color(0xFF1F1110))
        drawCircle(Brush.radialGradient(colorStops = skin, center = Offset(c.x - radius * 0.2f, c.y - radius * 0.35f), radius = radius * 1.3f), radius, c)
        val edge = if (day) lo else hi
        drawCircle(Brush.verticalGradient(listOf(edge.copy(alpha = if (day) 0.05f else 0.12f), edge.copy(alpha = if (day) 0.3f else 0.75f)), c.y - radius, c.y + radius), radius, c, style = Stroke(1.2.dp.toPx()))
        val dirt = if (day) Color(0xFFC9A48C) else Color(0xFF7A4038)
        for ((lat, lng) in GlobeDots.land) { val (x, y, z) = place(lat, lng); if (z > 0.02) drawCircle(dirt, (0.55 + 0.75 * z).dp.toPx(), Offset(x, y), alpha = 0.25f + 0.6f * (min(4, (z * 5).toInt()) + 0.5f) / 5) }
        val mode = if (day) BlendMode.SrcOver else BlendMode.Plus
        sparks.forEachIndexed { i, s ->
            val (x, y, z) = place(s.lat, s.lng); if (z <= 0.03) return@forEachIndexed
            val r = (s.size * (if (i == 0) 22.0 else 11.2) / 2).dp.toPx(); val core = if (day) lo else if (s.hot) Color(0xFFFFF1E2) else Color(0xFFFFC09A); val g = if (day) lo else if (s.hot) Color(0xFFFF8A4A) else ember
            drawCircle(Brush.radialGradient(0f to core, 0.24f to g.copy(alpha = 0.9f), 0.55f to g.copy(alpha = 0.22f), 1f to g.copy(alpha = 0f), center = Offset(x, y), radius = r), r, Offset(x, y), alpha = (0.35 + 0.65 * z).toFloat(), blendMode = mode)
        }
    }
}
