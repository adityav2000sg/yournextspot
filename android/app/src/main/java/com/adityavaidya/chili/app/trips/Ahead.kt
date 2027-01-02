package com.adityavaidya.chili.app.trips

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.ask.AskDiary
import com.adityavaidya.chili.app.chats.ChatAt
import com.adityavaidya.chili.app.tables.BookedTable
import com.adityavaidya.chili.app.tables.TableTalk
import com.adityavaidya.chili.app.tables.Tables
import com.adityavaidya.chili.core.ChatDay
import com.adityavaidya.chili.core.ChatPlan
import com.adityavaidya.chili.core.Chats
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.FirstName
import com.adityavaidya.chili.core.Friend
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.crewId
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberChevron
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.rowPress
import java.time.Instant
import java.time.ZoneId
import kotlin.math.abs

/**
 * What's agreed already: a table booked in Chili, or a day picked with a friend in a chat (Ahead.swift). Trips, its month and a
 * trip's own page all show these, the same way. A table opens its place, a plan opens its chat, at its own card.
 */
data class Ahead(
    val table: BookedTable?, val plan: ChatPlan?, val friend: Friend?, val day: TripDay,
    /** Minutes into the day. Null: only the day is picked. */
    val minutes: Int?,
) {
    val id: String get() = table?.let { "t-" + it.id } ?: ("p-" + plan!!.id)
    val place: Place get() = table?.place ?: plan!!.card.place
    val page: Page get() = if (table != null) Route.Place(table.place) else ChatAt(friend!!, plan!!.card.id)
    /** Whose it is, above its name. */
    val label: String get() = if (table != null) L("Your table") else friend!!.let { f ->
        // A crew goes by its own name.
        val name = if (f.crewId != null) f.name else FirstName.of(f.name)
        if (waiting) L("Your plan with %@, no answer yet", name) else L("Your plan with %@", name)
    }
    /** The friend hasn't said yes to it. */
    private val waiting: Boolean get() = plan != null && friend != null && friend.crewId == null && friend.id !in plan.card.wants
    /** "Friday 8 January, 20:00", or the day alone. */
    val whenIs: String get() = minutes?.let { "${TableTalk.day(day)}, ${TableTalk.clock(it)}" } ?: TableTalk.day(day)
    /** The moment, by the clock on the wall there. With no time picked, when people usually go to a place like that. */
    fun at(zone: ZoneId): Instant = table?.date ?: day.at(minutes?.let { it / 60.0 } ?: when (place.experience) { Experience.Coffee -> 11.0; Experience.Bar -> 20.0; else -> 19.0 }, zone)
    /** It stands in for a meal of a trip: the same place, or that meal's time is spent here. */
    fun takes(name: String, then: Instant, zone: ZoneId): Boolean = AskDiary.sameName(place.name, name) || abs(at(zone).epochSecond - then.epochSecond) < 2 * 3600

    companion object {
        internal fun of(p: ChatPlan, f: Friend): Ahead? {
            val day = TripDay.of(p.card.day ?: return null) ?: return null; val t = (p.card.time ?: "").split(":").mapNotNull { it.toIntOrNull() }
            return Ahead(null, p, f, day, if (t.size == 2) t[0] * 60 + t[1] else null)
        }
        /** Soonest first. A plan with a table booked for it that day is the table. */
        internal fun merge(tables: List<Ahead>, plans: List<Ahead>): List<Ahead> =
            (tables + plans.filter { p -> tables.none { it.day == p.day && AskDiary.sameName(it.place.name, p.place.name) } }).sortedWith(compareBy({ it.day }, { it.minutes ?: 1440 }, { it.id }))
        /** Everything still to come and earlier today. */
        val all: List<Ahead> get() = merge(
            if (!Tables.isOn) emptyList() else Tables.all.mapNotNull { t -> t.want.day?.let { Ahead(t, null, null, it, t.want.minutes) } },
            if (!Chats.isOn) emptyList() else Chats.agreed.mapNotNull { p -> Chats.partner(p.chat)?.let { of(p, it) } })
        fun on(day: TripDay): List<Ahead> = all.filter { it.day == day }
        /** Not over yet. */
        val coming: List<Ahead> get() = all.filter { a -> a.table?.let { it.ends > Instant.now() } ?: !ChatDay.over(a.plan!!.card) }
    }
}

/** One of them on Trips: its picture, when and with whom, and the name. */
@Composable
internal fun AheadRow(a: Ahead) {
    val pages = LocalPages.current
    Column(Modifier.rowPress { pages.push(a.page) }.semantics(mergeDescendants = true) { }) {
        AheadLine(a, a.whenIs, a.label, Modifier.padding(vertical = 12.dp))
        Hairline(Modifier.padding(start = 68.dp))
    }
}
/** The same on a trip's own day, where the day is said already by the page. */
@Composable
internal fun AheadStop(a: Ahead) {
    val pages = LocalPages.current
    AheadLine(a, a.label, a.whenIs, Modifier.rowPress { pages.push(a.page) }.heightIn(min = 72.dp).semantics(mergeDescendants = true) { }, Alignment.Top)
}
@Composable
private fun AheadLine(a: Ahead, over: String, under: String, modifier: Modifier, align: Alignment.Vertical = Alignment.CenterVertically) =
    Row(modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), align) {
        PlaceThumb(a.place, Modifier.size(52.dp), side = 52.dp, cornerRadius = 12f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(over, style = Typo.caption, color = Ember.ink2)
            Text(a.place.name, style = Typo.headline, color = Ember.ink)
            Text(under, style = Typo.secondary, color = Ember.ink2)
        }
        EmberChevron()
    }

/** Tables booked and days agreed with friends, soonest first. */
@Composable
internal fun ComingUp() {
    var all by remember { mutableStateOf(false) }
    // Days agreed since Friends was last open.
    LaunchedEffect(Unit) { Chats.load() }
    val soon = Ahead.coming; if (soon.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(L("Your plans"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        for (a in if (all) soon else soon.take(3)) AheadRow(a)
        if (soon.size > 3 && !all) SeeAll(soon.size) { all = true }
    }
}
