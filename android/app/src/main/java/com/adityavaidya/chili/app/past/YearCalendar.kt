package com.adityavaidya.chili.app.past

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.ui.composed
import androidx.compose.ui.input.pointer.pointerInput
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
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.TextStyle as DayName
import java.time.temporal.WeekFields
import kotlin.math.hypot

/*
 * A year, and a month, as a calendar on a wall (YearCalendar.swift). Where you went is told on the days themselves: a day you went
 * somewhere wears that place's colour, and while the calendar is being read, the days not reached yet are faint.
 */

/** A day somebody went somewhere. */
data class LitDay(val day: LocalDate, val kind: Experience)

/** The squares of a month: null before the 1st, then each day. */
internal fun squares(m: YearMonth): List<Int?> {
    val lead = (m.atDay(1).dayOfWeek.value - WeekFields.of(Days.locale).firstDayOfWeek.value + 7) % 7
    return List<Int?>(lead) { null } + (1..m.lengthOfMonth())
}

private const val GAP = 20f; private const val ROW_GAP = 16f; private const val HEAD = 22f

/** Twelve small months, three across, the size a phone's own year is. [readTo]: read back to here, and days before it are faint. [tap]: a day that's lit, or the nearest lit one in the month that was tapped. */
@Composable
fun YearPage(year: Int, lit: List<LitDay>, modifier: Modifier = Modifier, readTo: LocalDate? = null, tap: ((LitDay) -> Unit)? = null) {
    val mine = remember(lit, year) { lit.filter { it.day.year == year } }; val ink = Ember.ink; val faint = ink.copy(alpha = 0.26f); val paper = Ember.paper
    val measure = rememberTextMeasurer(140); val said = mine.map { it.day }.distinct().joinToString(", ") { Days.say(it, "dMMMM") }
    BoxWithConstraints(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = "$year"; stateDescription = said }) {
        val width = maxWidth.value; val w = (width - GAP * 2) / 3; val cell = w / 7; val step = HEAD + cell * 6 + ROW_GAP
        fun hit(x: Float, y: Float): LitDay? {
            val m = (y / step).toInt().coerceIn(0, 3) * 3 + (x / (w + GAP)).toInt().coerceIn(0, 2) + 1
            val there = mine.filter { it.day.monthValue == m }; val first = squares(YearMonth.of(year, m)).takeWhile { it == null }.size
            return there.minByOrNull { l -> val i = first + l.day.dayOfMonth - 1
                hypot((m - 1) % 3 * (w + GAP) + cell * (i % 7 + 0.5f) - x, (m - 1) / 3 * step + HEAD + cell * (i / 7 + 0.5f) - y) }
        }
        // Drawn in one go: 365 small texts laid out one by one stutter while they're being read.
        val sp = LocalDensity.current; fun size(p: Float) = with(sp) { p.dp.toSp() }
        val name = androidx.compose.ui.text.TextStyle(fontSize = size(13f), fontWeight = FontWeight.SemiBold); val on = androidx.compose.ui.text.TextStyle(fontSize = size(cell * 0.58f), fontWeight = FontWeight.Bold); val off = androidx.compose.ui.text.TextStyle(fontSize = size(cell * 0.62f), fontWeight = FontWeight.Medium)
        Canvas(Modifier.fillMaxWidth().height((step * 4 - ROW_GAP).dp).then(if (tap == null) Modifier else Modifier.pointerInputTap { hit(it.x / sp.density, it.y / sp.density)?.let(tap) })) {
            fun put(t: String, s: androidx.compose.ui.text.TextStyle, c: Color, x: Float, y: Float) { val l = measure.measure(t, s); drawText(l, c, Offset(x.dp.toPx() - l.size.width / 2f, y.dp.toPx() - l.size.height / 2f)) }
            for (n in 0 until 12) {
                val m = YearMonth.of(year, n + 1); val ox = n % 3 * (w + GAP); val oy = n / 3 * step
                drawText(measure.measure(Days.say(m.atDay(1), "LLL"), name), if (readTo == null || m.atEndOfMonth() >= readTo) ink else faint, Offset((ox + 2).dp.toPx(), oy.dp.toPx()))
                val kinds = HashMap<Int, Experience>(); mine.forEach { if (it.day.monthValue == n + 1) kinds.putIfAbsent(it.day.dayOfMonth, it.kind) }
                squares(m).forEachIndexed { i, d ->
                    if (d == null) return@forEachIndexed
                    val x = ox + cell * (i % 7 + 0.5f); val y = oy + HEAD + cell * (i / 7 + 0.5f); val there = readTo == null || m.atDay(d) >= readTo; val k = kinds[d]
                    // Two days side by side touch, and never overlap.
                    if (k != null && there) { drawCircle(k.flat, (cell * 0.48f).dp.toPx(), Offset(x.dp.toPx(), y.dp.toPx())); put("$d", on, paper, x, y) } else put("$d", off, if (there) ink else faint, x, y)
                }
            }
        }
    }
}
private fun Modifier.pointerInputTap(f: (Offset) -> Unit) = composed { val now by rememberUpdatedState(f); pointerInput(Unit) { detectTapGestures { now(it) } } }

/** What the colours on the year mean: only the kinds that are on it. */
@Composable
fun YearKey(kinds: List<Experience>) = Flow(Modifier.clearAndSetSemantics {}, 16.dp) {
    kinds.forEach { k -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Box(Modifier.size(12.dp).background(k.flat, CircleShape)); Text(k.title, style = Typo.subheadline, color = Ember.ink2) } }
}

/** One month, big enough to read, with the day in question lit. [short]: only that day's week. */
@Composable
fun MonthPage(day: LocalDate, kind: Experience, short: Boolean = false) {
    val all = squares(YearMonth.from(day)); val weeks = all.chunked(7).filter { !short || day.dayOfMonth in it }; val first = WeekFields.of(Days.locale).firstDayOfWeek
    val side = minOf(38.dp * LocalDensity.current.fontScale, 46.dp)
    Column(Modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = Days.say(day, "EEEEdMMMMyyyy") }) {
        Row(Modifier.fillMaxWidth().padding(bottom = 4.dp)) { repeat(7) { i -> Text(first.plus(i.toLong()).getDisplayName(DayName.NARROW_STANDALONE, Days.locale), Modifier.weight(1f), style = scaled(13f, FontWeight.Medium, 1.3f).copy(textAlign = TextAlign.Center), color = Ember.ink2) } }
        weeks.forEach { w -> Row(Modifier.fillMaxWidth()) { repeat(7) { i ->
            val d = w.getOrNull(i); val on = d == day.dayOfMonth
            Box(Modifier.weight(1f), Alignment.Center) { Box(Modifier.size(side).clip(CircleShape), Alignment.Center) {
                if (on) KindLight(kind, Modifier.matchParentSize())
                if (d != null) Text("$d", style = scaled(17f, if (on) FontWeight.SemiBold else FontWeight.Normal, 1.3f), color = if (on) Ember.paper else Ember.ink2)
            } }
        } } }
    }
}

/** A day torn off a calendar: its month over its number. */
@Composable
fun DayLeaf(day: LocalDate) = Column(Modifier.background(Ember.wash, corner(Corner.small)).defaultMinSize(52.dp, 56.dp).clearAndSetSemantics { contentDescription = Days.say(day, "dMMMMyyyy") }, Arrangement.Center, Alignment.CenterHorizontally) {
    Text(Days.say(day, "LLL"), style = scaled(13f, FontWeight.SemiBold, 1.2f), color = Ember.mark, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); Text("${day.dayOfMonth}", style = TypoStep.Section.style, color = Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
}

/** A day in its place's colour, with its month and year: several side by side say "these days". [on]: whether you were there that day; null, only a picture. */
@Composable
fun DayTile(day: LocalDate, kind: Experience, modifier: Modifier = Modifier, big: Boolean = false, on: Boolean? = null) {
    val c = if (on == false) Ember.ink2 else Ember.paper
    Box(modifier.fillMaxWidth().clip(corner(if (big) Corner.card else Corner.small)).clearAndSetSemantics { contentDescription = Days.say(day, "dMMMMyyyy") }, Alignment.Center) {
        if (on == false) Box(Modifier.matchParentSize().background(Ember.wash)) else KindLight(kind, Modifier.matchParentSize())
        Column(Modifier.heightIn(min = if (big) 168.dp else 100.dp).padding(horizontal = 4.dp, vertical = 12.dp), Arrangement.spacedBy(4.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) {
            FitText(Days.say(day, "MMMyyyy"), scaled(if (big) 15f else 13f, FontWeight.SemiBold, 1.2f).copy(textAlign = TextAlign.Center), color = c, minScale = 0.87f)
            Text("${day.dayOfMonth}", style = (if (big) TypoStep.Hero else TypoStep.Large).style, color = c, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
            if (on != null) Box(Modifier.height(24.dp), Alignment.Center) { androidx.compose.animation.Crossfade(on, label = "there") { Icon(sf(if (it) "checkmark" else "xmark"), null, Modifier.size(20.dp), tint = c) } }
        }
    }
}
