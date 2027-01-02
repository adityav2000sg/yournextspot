package com.adityavaidya.chili.app.log

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.search.SearchAddView
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.InstantSerializer
import com.adityavaidya.chili.core.LogResult
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.kit.Chip
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.FullCover
import com.adityavaidya.chili.kit.Hairline
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.SheetBar
import com.adityavaidya.chili.kit.SheetPages
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingSlider
import com.adityavaidya.chili.kit.art.SmallPill
import com.adityavaidya.chili.kit.pressable
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.sf
import com.adityavaidya.chili.core.kindLine
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

// Log it, in two taps (QuickLog.swift). Log it already knows where you are and when it is, so it opens on the one thing left to
// say: how it was. The verdict saves it, and everything else waits on the finished card, to add or to skip. A place is only
// named when there's no real doubt (WhereYouAre). Otherwise it asks which one, or where you were.

/** Opens Log it. With no place it works out where you are. */
data class QuickLogStart(val place: Place? = null, val date: Instant? = null, val id: String = UUID.randomUUID().toString())

/** Where you are, for Log it: the places around you and the guess. Filled from the location code; null means no fix. */
object PlacesHere {
    class Found(val guess: WhereYouAre.Guess = WhereYouAre.Guess.None, val places: Map<String, Place> = emptyMap(), val hasFix: Boolean = false, val unanswered: Boolean = false)
    var look: suspend () -> Found? = { null }
}

/** What else Log it opens: the full form on the visit its verdict made (LogVisitView), and Log it from anywhere. */
object LogDoors {
    /** The rest of the visit, after the verdict saved it. `undo` takes the whole visit back. */
    var form: @Composable (visit: Visit, result: LogResult?, undo: (() -> Unit)?, close: () -> Unit) -> Unit = { v, r, undo, close ->
        val f = androidx.compose.runtime.remember(v.id) { LogForm(v.place, editing = v, fresh = undo?.let { LogForm.Fresh(r, it) }) }
        LogFormView(f, close)
    }
    /** Opens Log it, over whatever is showing. */
    var open: (QuickLogStart) -> Unit = {}
}

/** Which place you're at, when you tap Log it. A wrong pin is worse than one more tap (WhereYouAre.swift). */
object WhereYouAre {
    data class Near(val id: String, val metres: Double, val known: Boolean = false, val expected: Boolean = false)
    sealed class Guess {
        data class Sure(val id: String, val others: List<String>) : Guess()
        data class Which(val ids: List<String>) : Guess()
        data object None : Guess()
    }
    fun guess(near: List<Near>, accuracy: Double): Guess {
        val off = max(0.0, accuracy); val reach = min(150.0, 75 + off)
        val there = near.filter { it.metres <= reach }.sortedWith(compareBy({ it.metres }, { it.id }))
        val first = there.firstOrNull() ?: return Guess.None
        val asked = (there.filter { it.known } + there.filter { !it.known }).map { it.id }.take(6)
        fun sure(id: String) = Guess.Sure(id, there.map { it.id }.filter { it != id }.take(3))
        val expected = there.filter { it.expected }
        if (expected.size == 1) return sure(expected[0].id)
        if (off > 65) return Guess.Which(asked)
        if (there.size <= 1) return if (first.metres <= 60) sure(first.id) else Guess.Which(asked)
        return if (first.metres <= 45 && there[1].metres - first.metres >= max(25.0, off)) sure(first.id) else Guess.Which(asked)
    }
    /** There now, it's now. Picked in the small hours or the morning from somewhere else, a restaurant or a bar was last night. */
    fun day(now: Instant, there: Boolean, evenings: Boolean): Instant {
        val z = ZonedDateTime.ofInstant(now, ZoneId.systemDefault())
        if (there || !evenings || z.hour >= 11) return now
        return z.minusDays(1).withHour(20).withMinute(0).withSecond(0).withNano(0).toInstant()
    }
}

/** Places you asked the way to in the last day and a half: likely answers to "Where were you?". On this phone only. */
object Headed {
    @Serializable private data class Trip(val place: Place, @Serializable(with = InstantSerializer::class) val at: Instant)
    private const val KEY = "log.headed.v1"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var all: List<Trip>
        get() = prefs.getString(KEY, null)?.let { runCatching { Api.json.decodeFromString<List<Trip>>(it) }.getOrNull() } ?: emptyList()
        set(v) { prefs.edit().putString(KEY, Api.json.encodeToString(kotlinx.serialization.builtins.ListSerializer(Trip.serializer()), v)).apply() }
    fun note(p: Place) { all = (listOf(Trip(p, Instant.now())) + all.filter { it.place.id != p.id }).take(6) }
    fun forget(p: Place) { if (all.any { it.place.id == p.id }) all = all.filter { it.place.id != p.id } }
    fun reset() { prefs.edit().remove(KEY).apply() }
    /** Half an hour after setting off at the soonest: before that you're still on your way. */
    val recent: List<Pair<Place, Instant>> get() {
        val now = Instant.now().epochSecond
        return all.filter { (now - it.at.epochSecond) in 1800 until 36 * 3600 }.map { it.place to it.at }
    }
}

/** Hosts Log it for the whole app: Home's Log it, the spot page's button and Trips all open it through LogDoors.open. */
@Composable
fun LogHost() {
    var start by remember { mutableStateOf<QuickLogStart?>(null) }
    androidx.compose.runtime.SideEffect { LogDoors.open = { start = it } }
    QuickLogCover(start) { start = null }
    // Asked for from outside: Your past's "Add a place by hand" and a trip's note open Search, and the log link opens Log it.
    com.adityavaidya.chili.app.search.SearchAddCover(com.adityavaidya.chili.kit.nav.AppRouter.openSearch, { com.adityavaidya.chili.kit.nav.AppRouter.openSearch = false })
    val asked = com.adityavaidya.chili.kit.nav.AppRouter.quickLog
    androidx.compose.runtime.LaunchedEffect(asked) { if (asked) { start = QuickLogStart(); com.adityavaidya.chili.kit.nav.AppRouter.quickLog = false } }
    LogFormHost()
    VisitHost()
    com.adityavaidya.chili.app.surprise.SurpriseHost()
    com.adityavaidya.chili.app.explore.ExploreHost()
    com.adityavaidya.chili.app.showdown.ShowdownHost()
    com.adityavaidya.chili.app.spots.ListSheetsHost()
    com.adityavaidya.chili.app.search.AddPlaceHost()
    // Save to a list, from any page that offers it (PlaceDoors.lists).
    com.adityavaidya.chili.app.spots.SpotsParts.saving?.let { p -> com.adityavaidya.chili.app.spots.SaveToListSheet(p) { com.adityavaidya.chili.app.spots.SpotsParts.saving = null } }
}

/** Log it over everything, as the iPhone's sheet. */
@Composable
fun QuickLogCover(start: QuickLogStart?, onDismiss: () -> Unit) {
    FullCover(start != null, onDismiss) {
        if (start != null) SheetPages { QuickLogView(start, onDismiss) }
    }
}

private enum class Step { Finding, Ask, Which, Earlier, Search }

private fun dayWord(d: Instant): String {
    val day = d.atZone(ZoneId.systemDefault()).toLocalDate(); val today = LocalDate.now()
    return when (day) {
        today -> L("Today"); today.minusDays(1) -> L("Yesterday")
        else -> day.format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.forLanguageTag(L10n.language)))
    }
}
private fun sameDay(a: Instant, b: Instant) = a.atZone(ZoneId.systemDefault()).toLocalDate() == b.atZone(ZoneId.systemDefault()).toLocalDate()

@OptIn(ExperimentalLayoutApi::class, androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun QuickLogView(start: QuickLogStart, dismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var step by remember { mutableStateOf(Step.Finding) }
    var before by remember { mutableStateOf<Step?>(null) }
    var place by remember { mutableStateOf<Place?>(null) }
    var near by remember { mutableStateOf<List<Place>>(emptyList()) }
    var hasFix by remember { mutableStateOf(false) }
    var there by remember { mutableStateOf(false) }
    var date by remember { mutableStateOf(Instant.now()) }
    var moment by remember { mutableStateOf("") }
    var momentTouched by remember { mutableStateOf(false) }
    var pickingDate by remember { mutableStateOf(false) }
    var picked by remember { mutableStateOf<Rating?>(null) }
    var now by remember { mutableStateOf<Rating?>(null) }
    var separate by remember { mutableStateOf(false) }
    var logged by remember { mutableStateOf(false) }
    var cityBefore by remember { mutableStateOf<String?>(null) }
    var saved by remember { mutableStateOf<Visit?>(null) }
    var result by remember { mutableStateOf<LogResult?>(null) }
    var editing by remember { mutableStateOf<Visit?>(null) }
    val spot = place?.let { p -> p.filed(Store.visits(at = p).firstOrNull()?.place?.experience ?: p.experience) }
    val earlier = Headed.recent.filter { h -> Store.visits.none { it.place.id == h.first.id && it.visitDate > h.second.minusSeconds(3600) } }.take(5)

    fun choose(p: Place, on: Instant?) {
        place = p
        val kind = p.filed(Store.visits(at = p).firstOrNull()?.place?.experience ?: p.experience).experience
        date = minOf(Instant.now(), on ?: WhereYouAre.day(Instant.now(), there, kind != com.adityavaidya.chili.core.Experience.Coffee))
        if (!momentTouched || moment !in kind.moments) moment = on?.let { com.adityavaidya.chili.app.past.CalendarWatch.moment(p, it) } ?: kind.moment(date)
        separate = false; picked = null; now = null; before = null
        step = Step.Ask
    }
    fun land(found: PlacesHere.Found?) {
        hasFix = found?.hasFix == true
        when (val g = found?.guess ?: WhereYouAre.Guess.None) {
            is WhereYouAre.Guess.Sure -> { near = (listOf(g.id) + g.others).mapNotNull { found!!.places[it] }; there = true; found!!.places[g.id]?.let { choose(it, null) } }
            is WhereYouAre.Guess.Which -> { near = g.ids.mapNotNull { found!!.places[it] }; step = Step.Which }
            WhereYouAre.Guess.None -> step = if (earlier.isNotEmpty()) Step.Earlier else Step.Search
        }
    }
    fun log(r: Rating) {
        val s = spot ?: return
        if (logged) return
        logged = true
        val v = Visit(id = UUID.randomUUID().toString().lowercase(), place = s, visitDate = minOf(date, Instant.now()), moment = moment, rating = r)
        result = Store.undoable(L("Logged %@", s.name), held = true) { Store.log(v, rankPosition = null) }
        Haptics.verdictSaved(context)
        Headed.forget(s)
        // Logged today in another city: you're there, so Home follows you.
        if (sameDay(v.visitDate, Instant.now()) && Store.city.id != s.cityKey) { cityBefore = Store.cityID; Store.cityID = s.cityKey }
        scope.launch { delay(520); if (logged) saved = v }
    }
    fun undo() {
        Store.undoHeld()
        cityBefore?.let { Store.cityID = it }
        saved = null; result = null; logged = false; cityBefore = null
        picked = null; now = null; step = Step.Ask
    }

    LaunchedEffect(Unit) {
        val p = start.place
        if (p != null) { choose(p, start.date ?: Instant.now()); return@LaunchedEffect }
        land(PlacesHere.look())
    }

    val sv = saved
    if (sv != null) { LogDoors.form(sv, result, { undo() }, dismiss); return }
    val ed = editing
    if (ed != null) { LogDoors.form(ed, null, null, dismiss); return }
    if (step == Step.Search) {
        SearchAddView(pick = { p -> there = false; choose(p, null) }, onClose = { val b = before; if (b == null) dismiss() else { before = null; step = b } })
        return
    }

    Column(Modifier.fillMaxSize()) {
        SheetBar(L("Log it"), close = dismiss)
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp)) {
            val findAnother: @Composable () -> Unit = {
                Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).quiet(RoundedCornerShape(Corner.tile.dp)).pressable { before = step; step = Step.Search }
                    .padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Icon(sf("magnifyingglass"), null, tint = Ember.ink2, modifier = Modifier.size(17.dp))
                    Text(L("Find another place"), style = Typo.body, color = Ember.ink2)
                }
            }
            val title: @Composable (String) -> Unit = { t -> Text(t, style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() }) }
            val row: @Composable (Place, String, () -> Unit) -> Unit = { p, line, tap ->
                Column(Modifier.fillMaxWidth().rowPress { tap() }) {
                    Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        PlaceThumb(p, Modifier.size(56.dp), side = 168.dp, cornerRadius = Corner.small)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            Text(p.name, style = Typo.headline, color = Ember.ink)
                            Text(line, style = Typo.secondary, color = Ember.ink2)
                        }
                        Icon(sf("chevron.right"), null, Modifier.size(13.dp), tint = Ember.ink3)
                    }
                    Hairline()
                }
            }
            when (step) {
                Step.Finding -> {
                    Row(Modifier.heightIn(min = 44.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp, color = Ember.ink2)
                        Text(L("Finding where you are"), style = Typo.body, color = Ember.ink2)
                    }
                    findAnother()
                }
                Step.Which -> {
                    if (near.isNotEmpty()) {
                        title(L("Which one are you at?"))
                        Column { near.forEach { p -> row(p, p.kindLine) { there = true; choose(p, null) } } }
                    }
                    findAnother()
                }
                Step.Earlier -> {
                    title(L("Where were you?"))
                    Column { earlier.forEach { (p, at) -> row(p, L("%@, you asked the way", dayWord(at))) { there = false; choose(p, at) } } }
                    findAnother()
                }
                Step.Ask -> spot?.let { s ->
                    val shortPhone = LocalConfiguration.current.screenHeightDp < 700
                    Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(Corner.hero.dp))) {
                        Box(Modifier.fillMaxWidth().height(if (shortPhone) 176.dp else 240.dp)) {
                            PlaceThumb(s, Modifier.fillMaxSize(), side = 600.dp, cornerRadius = Corner.hero, hero = true, words = 0.5f)
                            Column(Modifier.align(Alignment.BottomStart).padding(16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(s.name, style = TypoStep.Title.style, color = Ember.paper)
                                Text(listOf(loc(s.experience.single), s.area, s.city).filter { it.isNotEmpty() }.distinct().joinToString(", "), style = Typo.secondary,
                                    color = androidx.compose.ui.graphics.Color.White.copy(alpha = 0.8f))
                            }
                        }
                        Column(Modifier.padding(horizontal = 12.dp).padding(top = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                            // The day and the part of it, always written out. Change opens both.
                            Column(Modifier.padding(horizontal = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    val m = loc(moment).lowercase()
                                    Text(if (m.isEmpty()) dayWord(date) else "${dayWord(date)}, $m", style = Typo.body, color = Ember.ink, modifier = Modifier.weight(1f))
                                    Box(Modifier.pressable { pickingDate = !pickingDate }.semantics(mergeDescendants = true) { contentDescription = if (pickingDate) L("Done") else L("Change the day") }) {
                                        if (pickingDate) SmallPill(L("Done")) else SmallPill(L("Change"), icon = "pencil")
                                    }
                                }
                                AnimatedVisibility(pickingDate) {
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        val state = rememberDatePickerState(initialSelectedDateMillis = date.atZone(ZoneId.systemDefault()).toLocalDate().atStartOfDay(ZoneId.of("UTC")).toInstant().toEpochMilli(),
                                            selectableDates = object : SelectableDates { override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= System.currentTimeMillis() })
                                        LaunchedEffect(state.selectedDateMillis) {
                                            state.selectedDateMillis?.let { ms ->
                                                val d = Instant.ofEpochMilli(ms).atZone(ZoneId.of("UTC")).toLocalDate()
                                                val picked0 = if (d == LocalDate.now()) Instant.now() else d.atTime(12, 0).atZone(ZoneId.systemDefault()).toInstant()
                                                if (!sameDay(picked0, date)) { date = picked0; there = there && d == LocalDate.now(); separate = false }
                                            }
                                        }
                                        DatePicker(state, title = null, headline = null, showModeToggle = false,
                                            colors = DatePickerDefaults.colors(containerColor = Theme.ground, selectedDayContainerColor = s.experience.color, todayDateBorderColor = s.experience.color))
                                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                            s.experience.moments.forEach { mo -> Chip(loc(mo), selected = moment == mo) { momentTouched = true; moment = mo } }
                                        }
                                    }
                                }
                            }
                            val v = Store.visits.firstOrNull { it.place.id == s.id && sameDay(it.visitDate, date) }
                            if (v != null && !separate && picked == null && !logged) {
                                // Logged here that day already: before a verdict, so nobody rates it twice by accident.
                                val today = LocalDate.now(); val d = v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate()
                                val ask = when (d) { today -> L("You logged this today. Add to that visit?"); today.minusDays(1) -> L("You logged this yesterday. Add to that visit?")
                                    else -> L("You logged this on %@. Add to that visit?", dayWord(v.visitDate)) }
                                Column(Modifier.padding(horizontal = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                    Text(ask, style = TypoStep.Group.style, color = Ember.ink)
                                    EmberButton(L("Add to that visit")) { editing = v }
                                    TextLink(L("Log separately"), Modifier.heightIn(min = 44.dp), chevron = false) { separate = true }
                                }
                            } else {
                                // The slider, as everywhere else a visit is rated: tap where you mean, or slide and let go.
                                RatingSlider(now ?: picked, { if (picked == null) now = it }, onSettle = {
                                    val r = now; if (r != null && picked == null && !logged) { picked = r; log(r) }
                                }, cornerRadius = Corner.tile)
                            }
                        }
                    }
                    // Only when it was Chili's guess: a place you picked yourself is the right one.
                    if (there && start.place == null && near.any { it.id != s.id }) {
                        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            Text(L("Not there?"), style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                            Column { near.filter { it.id != s.id }.forEach { p -> row(p, loc(p.experience.single)) { there = true; choose(p, null) } } }
                        }
                    }
                    if (start.place == null) findAnother()
                }
                Step.Search -> {}
            }
        }
    }
}

