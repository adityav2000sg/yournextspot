package com.adityavaidya.chili.app.passport

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.ui.input.pointer.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.spots.SpotsText
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.withTimeoutOrNull
import java.text.NumberFormat
import java.time.Instant
import java.time.YearMonth
import java.time.ZoneId
import kotlin.math.abs
import kotlin.math.max

/*
 * Your verdicts, opened from Passport's critic card: the spread, scrubbable like Health's steps, the spots behind each bar, and how your
 * taste differs by kind and over time (Verdicts.swift).
 */

private fun percent(x: Double) = NumberFormat.getPercentInstance(Days.locale).apply { maximumFractionDigits = 0 }.format(x)
private fun counts(vs: List<Visit>) = Rating.entries.map { r -> vs.count { it.rating == r } }
private fun average(vs: List<Visit>) = if (vs.isEmpty()) 0.0 else vs.sumOf { it.rating.raw }.toDouble() / vs.size

private class VerdictSpot(val id: String, var place: Place, var visits: Int, var last: Instant)

@Composable
fun VerdictsView(start: Experience?) {
    var kind by remember { mutableStateOf(start) }
    // The bar under your finger while you scrub, or the one you tapped to lock.
    var scrubbed by remember { mutableStateOf<Rating?>(null) }; var locked by remember { mutableStateOf<Rating?>(null) }; val focus = scrubbed ?: locked
    val all = Store.visits; val kinds = remember(all) { Experience.entries.filter { e -> all.any { it.place.experience == e } } }
    val vs = remember(all, kind) { all.filter { kind == null || it.place.experience == kind } }; val n = remember(vs) { counts(vs) }
    val spots = remember(vs, focus) { focus?.let { r -> spotsBehind(vs, r) } ?: emptyList() }
    // One poster line, then each part straight on the page with a hairline between. No boxes.
    ListPage("") {
        item { Poster(if (vs.isEmpty()) L("Nothing judged yet") else loc(Facts.critic(n))) }
        if (kinds.size > 1) item { Row(Modifier.padding(top = 20.dp).horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) {
            Chip(L("Overall"), selected = kind == null) { kind = null; locked = null }; kinds.forEach { e -> Chip(loc(e.title), selected = kind == e) { kind = e; locked = null } } } }
        item { Spread(vs, n, focus, held = locked != null && scrubbed == null, { scrubbed = it }) { locked = if (locked == it) null else it } }
        if (focus != null) behind(focus, spots)
        if (kind == null && kinds.size > 1) item { ByKind(kinds, all) }
        item { Trend(vs, kind?.color ?: Theme.primary) }
        item { FirstImpressions(vs) }
    }
}

@Composable private fun Small(t: String) = Text(t, style = Typo.subheadline, color = Ember.ink2)
@Composable private fun Under(t: String) = Text(t, style = Typo.secondary, color = Ember.ink2)

// MARK: The chart

@Composable
private fun Spread(vs: List<Visit>, n: List<Int>, focus: Rating?, held: Boolean, scrub: (Rating?) -> Unit, tap: (Rating) -> Unit) = Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(12.dp)) {
    val feel = rememberFeel(); val total = max(1, vs.size); val c = focus?.let { n[it.raw - 1] } ?: vs.size
    // The callout: what's under your finger, or the overall line when nothing is.
    Column(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
        Text(focus?.word ?: L("All verdicts"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            CompositionLocalProvider(androidx.compose.material3.LocalContentColor provides Ember.ink) {
                Text("$c", Modifier.alignByBaseline(), style = TypoStep.Hero.style, color = if (focus == null) Ember.ember else if (focus.pale) Ember.ink else focus.color)
                Text(countLabel(L("%lld visits", c)), Modifier.alignByBaseline(), style = Typo.headline, color = Ember.ink)
                if (focus != null) Text(percent(c / total.toDouble()), Modifier.alignByBaseline(), style = Typo.headline, color = Ember.ink2)
            }
        }
    }
    val tapped by rememberUpdatedState(tap); val scrubbing by rememberUpdatedState(scrub); val said = Rating.entries.joinToString(", ") { "${it.word}: ${n[it.raw - 1]}" }
    val d = LocalDensity.current
    // Five words side by side: any bigger and they touch.
    CompositionLocalProvider(LocalDensity provides Density(d.density, minOf(d.fontScale, 1f))) {
        Row(Modifier.fillMaxWidth().height(220.dp).pointerInput(Unit) {
            fun at(x: Float) = Rating.entries[(x / (size.width / 5f)).toInt().coerceIn(0, 4)]
            // Press and hold, then slide: the bar under the finger lights up. A tap keeps a bar.
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false); var early = false; var up: PointerInputChange? = null
                withTimeoutOrNull(200) { up = waitForUpOrCancellation(); early = true }
                if (early) { up?.let { it.consume(); feel(Feel.Selection); tapped(at(it.position.x)) }; return@awaitEachGesture }
                var on = at(down.position.x); feel(Feel.Selection); scrubbing(on)
                try {
                    while (true) { val e = awaitPointerEvent(); val p = e.changes.firstOrNull { it.id == down.id } ?: break; if (!p.pressed) { p.consume(); break }
                        p.consume(); val r = at(p.position.x); if (r != on) { on = r; feel(Feel.Selection); scrubbing(r) } }
                } finally { scrubbing(null) }
            }
        }.clearAndSetSemantics { contentDescription = said }, Arrangement.spacedBy(0.dp), Alignment.Bottom) {
            val top = max(1, n.max())
            Rating.entries.forEach { r -> val k = n[r.raw - 1]
                Column(Modifier.weight(1f).fillMaxHeight(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
                        Text("$k", style = TypoStep.Section.style.copy(fontFeatureSettings = "tnum"), color = if (k == 0) Ember.ink2 else Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                        val h by animateFloatAsState(150f * k / top, Weight.settle(), label = "bar")
                        Box(Modifier.fillMaxWidth(0.62f).height(h.dp).background(if (focus == null || focus == r) r.color else r.color.copy(alpha = 0.25f), corner(8f)))
                    }
                    Text(r.short, style = Typo.footnote, color = Ember.ink2, maxLines = 1, softWrap = false)
                }
            }
        }
    }
    Under(if (focus == null) L("Hold and slide along the bars, or tap one to keep it.") else if (held) L("Tap the bar again to see everything.") else " ")
}

// MARK: The spots behind the bar

private fun spotsBehind(vs: List<Visit>, r: Rating): List<VerdictSpot> {
    val by = LinkedHashMap<String, VerdictSpot>()
    vs.filter { it.rating == r }.forEach { v -> val k = Outlet.key(v.place); val s = by[k]
        if (s == null) by[k] = VerdictSpot(k, v.place, 1, v.visitDate) else { s.visits += 1; if (v.visitDate > s.last) { s.last = v.visitDate; s.place = v.place } } }
    return by.values.sortedWith(compareByDescending<VerdictSpot> { it.last }.thenBy { it.place.name }.thenBy { it.id })
}

private fun LazyListScope.behind(r: Rating, list: List<VerdictSpot>) {
    item { Column(Modifier.padding(top = 20.dp), Arrangement.spacedBy(8.dp)) { Small(L("%lld spots you called %@", list.size, r.word)); if (list.isEmpty()) Under(L("None yet.")) } }
    items(list.size) { i -> val s = list[i]; val pages = LocalPages.current
        Row(Modifier.fillMaxWidth().pressable { pages.push(Route.Place(s.place)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            PlaceThumb(s.place, Modifier.size(52.dp), 104.dp, 12f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(s.place.name, style = Typo.headline, color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); Under(s.place.kindLine); Under(L("%lld visits", s.visits) + ", " + SpotsText.lastLine(s.last)) }
            Icon(sf("chevron.right"), null, Modifier.size(13.dp), tint = Ember.ink3)
        }
        if (i < list.lastIndex) Box(Modifier.padding(start = 16.dp)) { Hairline() }
    }
}

// MARK: By kind

@Composable
private fun ByKind(kinds: List<Experience>, all: List<Visit>) = Column(Modifier.padding(top = 20.dp)) {
    Hairline()
    Column(Modifier.padding(top = 24.dp), Arrangement.spacedBy(12.dp)) {
        val rows = kinds.map { e -> val vs = all.filter { it.place.experience == e }; Triple(e, counts(vs), average(vs)) }; val rated = rows.filter { it.second.sum() >= 3 }
        val generous = rated.maxByOrNull { it.third }; val harsh = rated.minByOrNull { it.third }
        Small(L("By kind"))
        rows.forEach { (e, c, _) ->
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) { Text(loc(e.title), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); Text(L("%lld visits", c.sum()), style = Typo.caption, color = Ember.ink2) }
                Row(Modifier.fillMaxWidth().height(12.dp).clip(Capsule), Arrangement.spacedBy(4.dp)) { Rating.entries.forEach { r -> val k = c[r.raw - 1]; if (k > 0) Box(Modifier.weight(k.toFloat()).fillMaxHeight().background(r.color)) } }
                // A verdict's colour never stands alone: its mark and count sit under the bar.
                Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) { Rating.entries.forEach { r -> val k = c[r.raw - 1]
                    if (k > 0) Row(Modifier.clearAndSetSemantics { contentDescription = "${r.word}, $k" }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { RatingMark(r, 16.dp); Text("$k", style = Typo.caption.copy(fontFeatureSettings = "tnum"), color = Ember.ink2) } } }
            }
        }
        if (generous != null && harsh != null && generous.first != harsh.first) Under(L("Most generous with %@, harshest on %@.", loc(generous.first.title).lowercase(Days.locale), loc(harsh.first.title).lowercase(Days.locale)))
    }
}

// MARK: Over time

@Composable
private fun Trend(vs: List<Visit>, lead: Color) {
    val points = remember(vs) { val by = vs.groupBy { YearMonth.from(it.visitDate.atZone(ZoneId.systemDefault())) }; val now = YearMonth.now(); (11 downTo 0).mapNotNull { m -> now.minusMonths(m.toLong()).let { k -> by[k]?.let { k to average(it) } } } }
    if (points.size < 2) return
    Column(Modifier.padding(top = 20.dp)) {
        Hairline()
        Column(Modifier.padding(top = 12.dp), Arrangement.spacedBy(12.dp)) {
            Small(L("Your average, month by month"))
            val measure = androidx.compose.ui.text.rememberTextMeasurer(); val small = Typo.caption2.copy(color = Ember.ink2); val names = listOf(1, 3, 5).associateWith { v -> Rating.entries.first { it.raw == v }.short }
            val grid = Ember.ink.copy(alpha = 0.1f); val pattern = if (points.size > 6) "LLLLL" else "LLL"
            // Months counted from the first: a name sits right under its dot, the last one too.
            Canvas(Modifier.fillMaxWidth().height(160.dp).clearAndSetSemantics {}) {
                val said = names.mapValues { measure.measure(it.value, small) }; val left = said.values.maxOf { it.size.width } + 8.dp.toPx(); val foot = measure.measure("M", small).size.height + 6.dp.toPx(); val head = 8.dp.toPx(); val h = size.height - foot - head
                val from = points[0].first
                fun at(m: YearMonth) = java.time.temporal.ChronoUnit.MONTHS.between(from, m).toFloat()
                val span = at(points.last().first) + 0.8f
                fun x(m: YearMonth) = left + (at(m) + 0.4f) / span * (size.width - left)
                fun y(v: Double) = head + h * (1 - ((v - 1) / 4).toFloat())
                said.forEach { (v, t) -> val yy = y(v.toDouble()); drawLine(grid, Offset(left, yy), Offset(size.width, yy), 1f); drawText(t, topLeft = Offset(0f, (yy - t.size.height / 2f).coerceAtLeast(0f))) }
                val pts = points.map { Offset(x(it.first), y(it.second)) }; val line = Path().apply { moveTo(pts[0].x, pts[0].y); smooth(pts).forEach { (a, b, c) -> cubicTo(a.x, a.y, b.x, b.y, c.x, c.y) } }
                drawPath(line, lead, style = Stroke(2.dp.toPx(), cap = StrokeCap.Round, join = StrokeJoin.Round)); pts.forEach { drawCircle(lead, 4.dp.toPx(), it) }
                // Every month with a point has its name under it: its first letter once there are too many to fit.
                points.forEachIndexed { i, (m, _) -> val t = measure.measure(m.format(java.time.format.DateTimeFormatter.ofPattern(pattern, Days.locale)), small); drawText(t, topLeft = Offset(pts[i].x - t.size.width / 2f, size.height - t.size.height)) }
            }
            val delta = points.last().second - points.first().second
            Under(if (abs(delta) < 0.25) L("Your ratings have stayed about the same.") else if (delta > 0) L("Your ratings have gone up.") else L("Your ratings have gone down."))
        }
    }
}

/** The curve through the points that never goes past them (monotone cubic): two handles and an end for each stretch. */
internal fun smooth(p: List<Offset>): List<Triple<Offset, Offset, Offset>> {
    if (p.size < 2) return emptyList()
    val slope = (0 until p.lastIndex).map { (p[it + 1].y - p[it].y) / (p[it + 1].x - p[it].x) }
    val m = p.indices.map { i -> if (i == 0) slope[0] else if (i == p.lastIndex) slope.last() else { val a = slope[i - 1]; val b = slope[i]; if (a * b <= 0) 0f else 2 * a * b / (a + b) } }
    return (0 until p.lastIndex).map { i -> val d = (p[i + 1].x - p[i].x) / 3; Triple(Offset(p[i].x + d, p[i].y + m[i] * d), Offset(p[i + 1].x - d, p[i + 1].y - m[i + 1] * d), p[i + 1]) }
}

// MARK: First visits

@Composable
private fun FirstImpressions(vs: List<Visit>) {
    val firsts = remember(vs) { YearGoal.firsts(vs) }; if (firsts.size < 3) return
    val share = firsts.count { it.rating == Rating.GoBack || it.rating == Rating.Obsessed } / firsts.size.toDouble()
    Column(Modifier.padding(top = 20.dp)) {
        Hairline()
        Column(Modifier.padding(top = 12.dp), Arrangement.spacedBy(8.dp)) {
            Small(L("First impressions"))
            Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) { Text(percent(share), Modifier.alignByBaseline(), style = TypoStep.Hero.style, color = Ember.ember); Text(L("of first visits were a Go back or Obsessed"), Modifier.weight(1f).alignByBaseline(), style = Typo.secondary, color = Ember.ink2) }
            Under(if (share >= 0.5) L("You'd go back to at least half of the places you tried.") else L("You'd go back to fewer than half of the places you tried."))
        }
    }
}
