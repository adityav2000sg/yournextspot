package com.adityavaidya.chili.app.passport

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.spots.SpotsScope
import com.adityavaidya.chili.app.spots.VisitsOf
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.ListPage
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.kit.nav.Route

/*
 * When you go out: what "You go out most on Thursdays" opens (GoingOut.swift). Days, times of day and months, every bar opening its
 * visits, and where you go on your busiest day.
 */

/** [filter]: one kind of place, when Passport is narrowed to it. */
data class GoingOutPage(val filter: Experience?) : Page

@Composable
fun GoingOutView(filter: Experience?) {
    val pages = LocalPages.current; val all = Store.visits; val vs = remember(all, filter) { all.filter { filter == null || it.place.experience == filter } }
    val peak = Facts.peak(vs); val week = weekOrder(); val days = Facts.days(vs); val usual = peak?.let { Facts.usual(vs, it) } ?: emptyList()
    val times = Facts.times(vs); val months = Facts.lastMonths(vs, 6)
    ListPage(L("When you go out"), hidesTabBar = false, spacing = 32.dp) {
        // The day itself is the headline they've just tapped on Passport: not again here.
        item { Text(L("Tap a bar to see those visits."), style = Typo.body, color = Ember.ink2) }
        item { Part(L("Visits by day")) {
            CountBars(week.map { days[it] }, week.map { shortDay(it) }, L("Visits by day"), full = week.map(Facts::dayName), on = { peak?.weekdays?.contains(week[it]) == true }, height = 120f) { VisitsOf(SpotsScope(filter, days = setOf(week[it]))) }
        } }
        // The places you've been to more than once on your busiest day.
        if (peak != null && usual.isNotEmpty()) item { Part(L("Where you go on %@", peak.often)) { Column { usual.forEachIndexed { i, r ->
            if (i > 0) Hairline()
            Box(Modifier.rowPress { pages.push(Route.Place(r.place)) }) { PlainRowLabel(r.place.name, L("%lld visits", r.visits)) }
        } } } }
        if (times.any { it > 0 }) item { val most = times.max(); Part(L("Visits by time of day")) {
            CountBars(times, Facts.timeNames, L("Visits by time of day"), on = { times[it] == most }, height = 120f) { VisitsOf(SpotsScope(filter, time = it)) }
        } }
        // The last six months, this one last.
        if (months.any { it.second > 0 }) item { val most = months.maxOf { it.second }; Part(L("The last six months")) {
            CountBars(months.map { it.second }, months.map { Days.say(it.first.date, "MMM") }, L("The last six months"), full = months.map { Days.say(it.first.date, "MMMMy") }, on = { months[it].second == most }, height = 120f) {
                VisitsOf(SpotsScope(filter, year = months[it].first.year, month = months[it].first.month)) }
        } }
    }
}
@Composable
private fun Part(title: String, content: @Composable () -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) { TitleLine(title); content() }
