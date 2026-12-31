package com.adityavaidya.chili.app.trips

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.kit.Days
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import java.time.DayOfWeek
import com.adityavaidya.chili.app.ask.AskDiary
import com.adityavaidya.chili.app.tables.BookedTable
import com.adityavaidya.chili.app.tables.TableRow
import com.adityavaidya.chili.app.tables.Tables
import java.time.Instant
import java.time.ZoneId
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale

/** 1 Sunday … 7 Saturday: the day this phone's weeks start on. */
internal val firstWeekday: Int get() = WeekFields.of(Locale.getDefault()).firstDayOfWeek.value % 7 + 1

/** The month on Trips: the trips and what's booked, and any day a tap away (TripMonth.swift). */
@Composable
fun TripMonth(modifier: Modifier = Modifier) {
    // Nothing to show in it: no page of empty days.
    if (BuiltTrips.coming.isEmpty() && TripDiary.read == null && Tables.all.isEmpty()) return
    val today = TripDay.today; val home = ZoneId.systemDefault()
    // The first day of the month on show, once they've turned the page.
    var turned by remember { mutableStateOf<TripDay?>(null) }; var tapped by remember { mutableStateOf<TripDay?>(null) }
    val trips = BuiltTrips.all.filter { it.cancelled == null }.sortedBy { it.first }
    // Until a day is tapped: the next trip's first day with somewhere to go, or today.
    val picked = tapped ?: BuiltTrips.next?.let { it.upNext?.day ?: maxOf(it.first, today) } ?: Tables.all.firstOrNull { it.ends > Instant.now() }?.want?.day ?: today
    val month = turned ?: TripDay(picked.y, picked.m, 1)
    fun on(d: TripDay) = trips.firstOrNull { it.first <= d && d <= it.last }
    // Days with something booked, or most of the day taken.
    val read = TripDiary.read
    val booked = Tables.all
    val marks = remember(read, trips, booked) {
        val out = booked.mapNotNullTo(HashSet<TripDay>()) { it.want.day }
        if (read != null) {
            for (t in read.tables) out += TripDay.of(t.start, t.city?.zone ?: home)
            // A conference or a workshop, but not every half-hour call.
            for (b in read.busy) if (b.days != null || b.end.epochSecond - b.start.epochSecond >= 3 * 3600) out += b.days ?: listOf(TripDay.of(b.start, on(TripDay.of(b.start, home))?.cities?.firstOrNull()?.zone ?: home))
            for (x in read.rides) if (!x.maybeNotYours) out += TripDay.of(x.leaves, if (x.timed) x.from?.zone ?: home else home)
        }
        out
    }
    Column(modifier, Arrangement.spacedBy(16.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(month.monthName, Modifier.weight(1f).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
                IconCircle("chevron.left", L("The month before"), size = 44.dp) { turned = TripFit.month(month, -1) }
                IconCircle("chevron.right", L("The month after"), size = 44.dp) { turned = TripFit.month(month, 1) }
            }
            Row(Modifier.clearAndSetSemantics { }) {
                for (d in TripFit.weekdays(firstWeekday)) Text(DayOfWeek.of(if (d == 1) 7 else d - 1).getDisplayName(TextStyle.NARROW_STANDALONE, Days.locale), Modifier.weight(1f), style = scaled(13f, cap = 1.6f).copy(textAlign = TextAlign.Center), color = Ember.ink2)
            }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                for (w in TripFit.weeks(month, firstWeekday)) Row {
                    for (i in 0 until 7) { val d = w[i]; if (d == null) Box(Modifier.weight(1f).height(44.dp)) else Cell(d, on(d), d in marks, d == picked, first = i == 0 || w[i - 1] == null, last = i == 6 || w[i + 1] == null) { tapped = d; turned = month } }
                }
            }
        }
        // Another month on show: the day picked isn't in it.
        if (picked.y == month.y && picked.m == month.m) TripMonthDay(picked, on(picked))
    }
}
@Composable
private fun RowScope.Cell(d: TripDay, trip: BuiltTrip?, booked: Boolean, on: Boolean, first: Boolean, last: Boolean, tap: () -> Unit) {
    val today = TripDay.today; val starts = trip?.first == d || first; val ends = trip?.last == d || last
    val a = if (starts) 22.dp else 0.dp; val b = if (ends) 22.dp else 0.dp
    // The trip runs through its days as one band.
    Box(Modifier.weight(1f).height(44.dp).then(if (trip != null) Modifier.background(Ember.deckB, RoundedCornerShape(a, b, b, a)) else Modifier).pressable(feel = Feel.Selection, shrink = false) { tap() }
        .clearAndSetSemantics { contentDescription = listOfNotNull(d.heading, trip?.title, if (booked) L("Something in your calendar") else null).joinToString(", "); selected = on }, Alignment.Center) {
        if (on) Box(Modifier.size(44.dp).background(Ember.selectedFill, CircleShape)) else if (d == today) Box(Modifier.size(44.dp).border(1.5.dp, Ember.ink2, CircleShape))
        Text("${d.d}", style = scaled(17f, if (d == today) FontWeight.Bold else FontWeight.Normal, 1.6f).copy(fontFeatureSettings = "tnum"), color = if (on) Ember.selectedText else if (d < today) Ember.ink2 else Ember.ink)
        if (booked) Box(Modifier.align(Alignment.BottomCenter).padding(bottom = 4.dp).size(4.dp).background(if (on) Ember.selectedText else Ember.ember, CircleShape))
    }
}

private class Item(val at: Instant, val over: String, val name: String, val icon: String? = null, val spot: Pair<TripMeal, TripSpot>? = null, val table: BookedTable? = null)
private fun items(day: TripDay, trip: BuiltTrip?, r: TripCalendar.Read?): List<Item> {
    val out = mutableListOf<Item>(); val ids = HashSet<String>(); val home = ZoneId.systemDefault()
    val plan = trip?.days?.firstOrNull { it.day == day }; val city = plan?.cities?.lastOrNull(); val zone = city?.zone ?: home
    // Booked through Chili. The same table in their calendar isn't a second one.
    val mine = Tables.all.filter { it.want.day == day }
    for (m in plan?.meals ?: emptyList()) {
        // That place is booked now, or that meal is somewhere else: the table takes the plan's row.
        m.spot?.let { s -> val at = m.at ?: day.at(TripFit.window(m.slot).likes, zone); if (mine.none { AskDiary.sameName(it.place.name, s.name) || kotlin.math.abs(it.date.epochSecond - at.epochSecond) < 2 * 3600 }) out += Item(at, TripWords.`when`(m), s.name, spot = m to s) }
        m.booked?.let { b -> ids += b.id; out += Item(b.at, L("Already booked, %@", TripWords.time(b.at, m.city)), b.name, "calendar") }
    }
    for (t in mine) out += Item(t.date, "", t.place.name, table = t)
    if (r != null) {
        for (t in r.tables) if (mine.none { AskDiary.sameName(it.place.name, t.name) } && TripDay.of(t.start, t.city?.zone ?: zone) == day && ids.add(t.id)) out += Item(t.start, L("Already booked, %@", TripWords.time(t.start, t.city ?: city)), t.name, "calendar")
        for (x in r.rides) if (TripDay.of(x.leaves, if (x.timed) x.from?.zone ?: home else home) == day && ids.add(x.id)) {
            val train = x.kind == TripRide.Kind.train
            out += Item(x.leaves, if (x.timed) TripWords.time(x.leaves, x.from) else L("From your calendar"), if (train) L("Train to %@", x.to.shown) else L("Flight to %@", x.to.shown), if (train) "tram.fill" else "airplane")
        }
        for (b in r.busy) if (b.name.isNotEmpty() && (b.days?.contains(day) ?: (TripDay.of(b.start, zone) == day)) && ids.add(b.id))
            out += Item(if (b.days == null) b.start else day.at(0.0, zone), if (b.days == null) L("%@ to %@, from your calendar", TripWords.time(b.start, city), TripWords.time(b.end, city)) else L("All day, from your calendar"), b.name, "calendar")
    }
    return out.sortedBy { it.at }
}

/** The day tapped: where they're eating, what's booked, in the order of the day. A place opens. */
@Composable
private fun TripMonthDay(day: TripDay, trip: BuiltTrip?) {
    val all = items(day, trip, TripDiary.read); val pages = LocalPages.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(if (day == TripDay.today) L("Today") else day.heading, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        if (trip != null) Text(trip.title, style = Typo.secondary, color = Ember.ink2)
        if (all.isEmpty()) Text(if (trip == null) L("Nothing booked.") else L("Nothing planned. You're travelling or busy."), Modifier.padding(top = 4.dp), style = Typo.body, color = Ember.ink2)
        for (i in all) {
            if (i.table != null) { TableRow(i.table); continue }
            val s = i.spot
            Column((if (s != null) Modifier.rowPress { pages.push(Route.Place(s.second.place(s.first.city))) } else Modifier).semantics(mergeDescendants = true) { }) {
                Row(Modifier.fillMaxWidth().heightIn(min = 76.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                    if (s != null) TripFace(s.second, s.first.city) else EventTile(i.icon ?: "calendar")
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(i.over, style = Typo.caption, color = Ember.ink2); Text(i.name, style = Typo.headline, color = Ember.ink) }
                    if (s != null) EmberChevron()
                }
                Hairline(Modifier.padding(start = 68.dp))
            }
        }
    }
}
