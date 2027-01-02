package com.adityavaidya.chili.app.trips

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.ask.AskDiary
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

/** One day of a trip by the hour, the way a calendar shows it: where they're eating beside what's already in it (TripHours.swift). */
@Composable
fun TripHours(trip: BuiltTrip, day: TripDayPlan, went: Map<String, Visit>, modifier: Modifier = Modifier) {
    // An hour, taller with bigger text so a name still fits in its place.
    val scale = LocalDensity.current.fontScale; val hour = 64f * scale; val side = 52f * scale; val pages = LocalPages.current
    val zone = day.cities.lastOrNull()?.zone ?: ZoneId.systemDefault(); val city = day.cities.lastOrNull()
    // As the calendar is now, or as it was when the trip was made.
    val theirs = (TripDiary.on(trip)[day.day] ?: day.fixed ?: emptyList()).filter { !it.stay }
    // Booked through Chili, or agreed in a chat. The same table in their calendar isn't a second one, and the meal it takes the place of goes.
    val mine = if (trip.cancelled != null) emptyList() else Ahead.on(day.day)
    val events = theirs.filter { e -> !(e.table && mine.any { AskDiary.sameName(it.place.name, e.name) }) }
    fun clock(d: Instant) = (d.toEpochMilli() - day.day.at(0.0, zone).toEpochMilli()) / 3_600_000.0
    data class Block(val id: String, val name: String, val line: String, val from: Double, val to: Double, val spot: Pair<TripMeal, TripSpot>? = null, val ahead: Ahead? = null)
    val blocks = remember(theirs, day, mine, went) {
        val known = theirs.map { it.id }.toSet()
        (events.filter { it.days == null }.map { e -> Block("e-" + e.id, e.name, "${TripWords.time(e.start, city)} – ${TripWords.time(e.end, city)}", clock(e.start), clock(e.end)) } + day.meals.mapNotNull { m ->
            val b = m.booked; val s = m.spot
            if (b != null) (if (b.id in known || mine.any { AskDiary.sameName(it.place.name, b.name) }) null else Block("e-" + b.id, b.name, TripWords.time(b.at, m.city), clock(b.at), clock(b.at) + 2))
            else s?.let { val w = TripFit.window(m.slot); val a = m.at?.let(::clock) ?: w.likes
                if (s.id !in went && mine.any { it.takes(s.name, m.at ?: day.day.at(w.likes, zone), zone) }) null else Block(m.id, s.name, TripWords.`when`(m), a, a + w.length, m to s) }
        } + mine.map { a -> Block(a.id, a.place.name, a.label, clock(a.at(zone)), clock(a.at(zone)) + 2, ahead = a) }).map { it.copy(from = max(0.0, min(23.5, it.from)), to = max(0.5, min(24.0, it.to))) }.sortedWith(compareBy({ it.from }, { it.id }))
    }
    val first = min(9.0, blocks.minOfOrNull { it.from } ?: 9.0).toInt(); val last = ceil(max(22.0, blocks.maxOfOrNull { it.to } ?: 22.0)).toInt()
    // Nothing thinner than its own name.
    val least = 44.0 / hour; val lanes = TripFit.lanes(blocks.map { it.from to max(it.to, it.from + least) })
    Column(modifier, Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(day.day.heading, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
            for (e in events) if (e.days != null) Text(e.name, style = Typo.secondary, color = Ember.ink2)
            if (blocks.isEmpty()) Text(L("Nothing planned. You're travelling or busy."), style = Typo.body, color = Ember.ink2)
        }
        BoxWithConstraints(Modifier.fillMaxWidth().height(((last - first) * hour + 24).dp)) {
            val room = max(80f, maxWidth.value - side - 8)
            for (h in first..last) Row(Modifier.offset(y = ((h - first) * hour).dp).height(16.dp).clearAndSetSemantics { }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                Text(hourName(h), Modifier.width(side.dp), style = Typo.caption, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); Hairline(Modifier.weight(1f))
            }
            blocks.forEachIndexed { i, b ->
                val l = lanes[i]; val w = room / l.of; val at = b.spot
                Box(Modifier.offset((side + 8 + w * l.lane).dp, ((b.from - first) * hour + 10).dp).size((w - if (l.lane < l.of - 1) 4 else 0).dp, max(44.0, (b.to - b.from) * hour - 4).dp)
                    .then(if (at != null) Modifier.pressable { pages.push(Route.Place(went[at.second.id]?.place ?: at.second.place(at.first.city))) } else if (b.ahead != null) Modifier.pressable { pages.push(b.ahead.page) } else Modifier)) { Face(b.name, b.line, mine = at == null) }
            }
        }
    }
}
private fun hourName(h: Int): String {
    val at = Instant.ofEpochSecond(h % 24 * 3600L).atOffset(ZoneOffset.UTC)
    val p = android.text.format.DateFormat.getBestDateTimePattern(Days.locale, if (android.text.format.DateFormat.is24HourFormat(com.adityavaidya.chili.ChiliApp.instance)) "HH" else "ha")
    return DateTimeFormatter.ofPattern(p.replace('\u202f', ' '), Days.locale).format(at)
}
/** Chili's picks are filled. What was theirs already is only outlined. Solid under the wash, or the hour lines run through the words. */
@Composable
private fun Face(name: String, line: String, mine: Boolean) = Row(Modifier.fillMaxSize().clip(corner(Corner.small)).background(Theme.ground).background(if (mine) Ember.wash else Ember.deckB).semantics(mergeDescendants = true) { }) {
    Box(Modifier.width(4.dp).fillMaxHeight().background(if (mine) Ember.ink3 else Ember.ember))
    BoxWithConstraints(Modifier.weight(1f).fillMaxHeight().padding(horizontal = 12.dp), Alignment.CenterStart) {
        val both = with(LocalDensity.current) { maxHeight >= (Typo.headline.lineHeight.toPx() + Typo.caption.lineHeight.toPx()).toDp() }
        Column {
            Text(name, style = Typo.headline, color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (both) Text(line, style = Typo.caption, color = Ember.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}
