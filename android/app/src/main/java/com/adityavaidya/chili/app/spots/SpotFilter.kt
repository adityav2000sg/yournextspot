package com.adityavaidya.chili.app.spots

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.IsoFields
import java.time.temporal.WeekFields
import java.util.Locale

/** Everything the Filter sheet can narrow your spots by. A copy of SpotFilter in MySpots.swift. */
data class SpotFilter(
    val ratings: Set<Rating> = emptySet(),
    val city: String? = null,
    /** One area (as Passport names it), in one city. */
    val area: String? = null,
    val areaCity: String? = null,
    val `when`: When = When.All,
    val vibes: Set<String> = emptySet(),
    val with: Set<String> = emptySet(),
    val beenBack: Boolean = false,
    val hasPhotos: Boolean = false,
    val cuisines: Set<String> = emptySet(),
    val areas: Set<String> = emptySet(),
    val prices: Set<String> = emptySet(),
    val withNotes: Boolean = false,
    /** One year, opened from Your years. */
    val onlyYear: Int? = null,
    /** One month of it, January is 1, opened from Your habits. */
    val onlyMonth: Int? = null,
    /** Days of the week, 0 for Monday, opened from Passport's busiest day. */
    val onlyDays: Set<Int> = emptySet(),
    /** A time of day, its place in Facts.timeNames. */
    val onlyTime: Int? = null,
) {
    enum class When {
        All, Week, Month, Year;
        val title: String get() = when (this) { All -> L("All time"); Week -> L("This week"); Month -> L("This month"); Year -> L("This year") }
    }

    val isEmpty get() = this == SpotFilter()

    /** The kinds of filter: two cuisines are still one. Free is one kind at a time. */
    enum class Kind { Verdict, Place, When, Vibes, With, BeenBack, Photos, Cuisine, Price, Notes }
    val kinds: Set<Kind> get() = Kind.entries.filter(::has).toSet()
    private fun has(k: Kind): Boolean = when (k) {
        Kind.Verdict -> ratings.isNotEmpty()
        Kind.Place -> city != null || area != null || areas.isNotEmpty()
        Kind.When -> `when` != When.All || onlyYear != null || onlyMonth != null || onlyDays.isNotEmpty() || onlyTime != null
        Kind.Vibes -> vibes.isNotEmpty()
        Kind.With -> with.isNotEmpty()
        Kind.BeenBack -> beenBack
        Kind.Photos -> hasPhotos
        Kind.Cuisine -> cuisines.isNotEmpty()
        Kind.Price -> prices.isNotEmpty()
        Kind.Notes -> withNotes
    }
    private fun clear(k: Kind): SpotFilter = when (k) {
        Kind.Verdict -> copy(ratings = emptySet())
        Kind.Place -> copy(city = null, area = null, areaCity = null, areas = emptySet())
        Kind.When -> copy(`when` = When.All, onlyYear = null, onlyMonth = null, onlyDays = emptySet(), onlyTime = null)
        Kind.Vibes -> copy(vibes = emptySet())
        Kind.With -> copy(with = emptySet())
        Kind.BeenBack -> copy(beenBack = false)
        Kind.Photos -> copy(hasPhotos = false)
        Kind.Cuisine -> copy(cuisines = emptySet())
        Kind.Price -> copy(prices = emptySet())
        Kind.Notes -> copy(withNotes = false)
    }
    /** The one just turned on, by itself. `keep` is what the page was opened with (a city from Passport): never theirs to lose. */
    fun only(k: Kind?, keep: Set<Kind>): SpotFilter {
        var f = this
        for (other in kinds) if (other != k && other !in keep) f = f.clear(other)
        return f
    }
    val count: Int get() = chips.size

    fun admits(v: Visit, verdict: Rating, visitsHere: Int): Boolean {
        if (ratings.isNotEmpty() && verdict !in ratings) return false
        if (city != null && v.place.cityKey != city) return false
        if (area != null && ((v.place.areaName ?: v.place.area) != area || (areaCity?.let { it.isNotEmpty() && v.place.areaCityLine != it } ?: false))) return false
        if (onlyYear != null && v.year != onlyYear) return false
        if (onlyMonth != null && v.month != onlyMonth) return false
        if (onlyDays.isNotEmpty() && v.weekday !in onlyDays) return false
        if (onlyTime != null && Facts.time(v) != onlyTime) return false
        if (`when` != When.All) {
            val d = v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate(); val now = LocalDate.now()
            val same = when (`when`) {
                When.Week -> { val wf = WeekFields.of(Locale.getDefault()); d.get(wf.weekBasedYear()) == now.get(wf.weekBasedYear()) && d.get(wf.weekOfWeekBasedYear()) == now.get(wf.weekOfWeekBasedYear()) }
                When.Month -> d.year == now.year && d.month == now.month
                else -> d.year == now.year
            }
            if (!same) return false
        }
        if (vibes.isNotEmpty() && vibes.none { it in v.vibes }) return false
        if (with.isNotEmpty() && Store.companyNames(v).none { it in with }) return false
        if (beenBack && visitsHere < 2) return false
        if (hasPhotos && v.photos == 0) return false
        if (cuisines.isNotEmpty() && (v.place.realCuisine ?: v.place.experience.single) !in cuisines) return false
        if (areas.isNotEmpty() && (v.place.areaName ?: v.place.area) !in areas) return false
        if (prices.isNotEmpty() && v.place.price !in prices) return false
        if (withNotes && v.note.isBlank()) return false
        return true
    }

    sealed interface Chip {
        data class Rate(val r: Rating) : Chip; data object City : Chip; data object Area : Chip; data object When : Chip; data object OnlyYear : Chip; data object OnlyMonth : Chip; data object OnlyDays : Chip; data object OnlyTime : Chip
        data class Vibe(val v: String) : Chip; data class With(val w: String) : Chip; data object BeenBack : Chip; data object Photos : Chip
        data class Cuisine(val c: String) : Chip; data class AreaPick(val a: String) : Chip; data class Price(val p: String) : Chip; data object Notes : Chip
    }
    data class Shown(val id: Chip, val label: String)

    val chips: List<Shown> get() {
        val out = Rating.entries.reversed().filter { it in ratings }.map { Shown(Chip.Rate(it), it.word) }.toMutableList()
        city?.let { out += Shown(Chip.City, SpotsText.cityShown(it)) }
        area?.let { out += Shown(Chip.Area, it) }
        onlyMonth?.let { out += Shown(Chip.OnlyMonth, java.time.Month.of(it).getDisplayName(java.time.format.TextStyle.FULL_STANDALONE, java.util.Locale.forLanguageTag(L10n.language))) }
        onlyYear?.let { out += Shown(Chip.OnlyYear, "$it") }
        if (onlyDays.isNotEmpty()) out += Shown(Chip.OnlyDays, Facts.andList(onlyDays.sorted().map(Facts::dayName)))
        onlyTime?.let { out += Shown(Chip.OnlyTime, Facts.timeNames[it]) }
        if (`when` != When.All) out += Shown(Chip.When, `when`.title)
        out += vibes.sorted().map { Shown(Chip.Vibe(it), loc(it)) }
        out += with.sorted().map { Shown(Chip.With(it), L("With %@", it)) }
        if (beenBack) out += Shown(Chip.BeenBack, L("Been back"))
        if (hasPhotos) out += Shown(Chip.Photos, L("Has photos"))
        out += cuisines.sorted().map { Shown(Chip.Cuisine(it), loc(it)) }
        out += areas.sorted().map { Shown(Chip.AreaPick(it), it) }
        out += prices.sortedBy { it.length }.map { Shown(Chip.Price(it), it) }
        if (withNotes) out += Shown(Chip.Notes, L("Has a note"))
        return out
    }

    fun remove(c: Chip): SpotFilter = when (c) {
        is Chip.Rate -> copy(ratings = ratings - c.r)
        Chip.City -> copy(city = null)
        Chip.Area -> copy(area = null, areaCity = null)
        Chip.When -> copy(`when` = When.All)
        Chip.OnlyYear -> copy(onlyYear = null)
        Chip.OnlyMonth -> copy(onlyMonth = null)
        Chip.OnlyDays -> copy(onlyDays = emptySet())
        Chip.OnlyTime -> copy(onlyTime = null)
        is Chip.Vibe -> copy(vibes = vibes - c.v)
        is Chip.With -> copy(with = with - c.w)
        Chip.BeenBack -> copy(beenBack = false)
        Chip.Photos -> copy(hasPhotos = false)
        is Chip.Cuisine -> copy(cuisines = cuisines - c.c)
        is Chip.AreaPick -> copy(areas = areas - c.a)
        is Chip.Price -> copy(prices = prices - c.p)
        Chip.Notes -> copy(withNotes = false)
    }
}

/** Most-used first, so the long tail doesn't crowd out what you actually use. */
private fun top(values: List<String>, n: Int): List<String> {
    val counts = values.groupingBy { it }.eachCount()
    return counts.keys.sortedWith(compareByDescending<String> { counts[it] }.thenBy { it }).take(n)
}

private fun <T> Set<T>.flip(x: T) = if (x in this) this - x else this + x

@Composable
fun SpotFilterSheet(
    filter: SpotFilter, onFilter: (SpotFilter) -> Unit, openedWith: Set<SpotFilter.Kind>, visits: List<Visit>,
    /** Spots or visits: they sort differently, and only spots are grouped and ranked. */
    spots: Boolean,
    order: SpotsOrder, onOrder: (SpotsOrder) -> Unit, group: GroupBy, onGroup: (GroupBy) -> Unit,
    visitOrder: VisitOrder, onVisitOrder: (VisitOrder) -> Unit,
    /** What you went for, on the ranking only. */
    occasion: String?, onOccasion: (String?) -> Unit, occasions: List<String>,
    /** The countries you've ranked in, and the one showing ("" for everywhere). */
    countries: List<String>, country: String, onCountry: (String) -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    // Both of these, once they have Pro: what a second filter took the place of.
    var both by remember { mutableStateOf<Pair<SpotFilter, String?>?>(null) }

    // Free is one filter at a time: a second one takes the first one's place, and a row says both together come with Pro.
    fun setFilter(new: SpotFilter) {
        if (SpotsDoors.filtersOpen()) { onFilter(new); return }
        val count = (new.kinds - openedWith).size + (if (occasion == null) 0 else 1)
        val on = (new.kinds - filter.kinds).firstOrNull()
        if (count <= 1 || on == null) { if (count == 0) both = null; onFilter(new); return }
        both = new to occasion
        onOccasion(null)
        onFilter(new.only(on, openedWith))
    }
    fun setOccasion(new: String?) {
        if (!SpotsDoors.filtersOpen() && new != null && (filter.kinds - openedWith).isNotEmpty()) {
            both = filter to new
            onFilter(filter.only(null, openedWith))
        }
        onOccasion(new)
    }

    val cities = top(visits.map { it.place.cityKey }.filter { it.isNotEmpty() }, 30)
    val vibes = top(visits.flatMap { it.vibes }, 24)
    val people = top(visits.flatMap { Store.companyNames(it) }, 24)
    val cuisines = top(visits.map { it.place.realCuisine ?: it.place.experience.single }, 30)
    val areas = top(visits.filter { filter.city == null || it.place.cityKey == filter.city }.map { it.place.areaName ?: it.place.area }.filter { it.isNotEmpty() }, 30)
    val prices = visits.map { it.place.price }.filter { it.isNotEmpty() }.toSet().sortedBy { it.length }
    val verdicts = Rating.entries.reversed()

    Sheet(true, onDismiss, detent = if (both != null) Detent.Large else Detent.Medium) {
        SheetBar(L("Filter and sort"), close = onDismiss) {
            val off = filter.isEmpty && occasion == null
            Text(L("Clear all"), style = Typo.body, color = Ember.link,
                modifier = Modifier.alpha(if (off) 0.4f else 1f).heightIn(min = 44.dp).wrapContentHeight().pressable(enabled = !off) { onFilter(SpotFilter()); onOccasion(null) }.padding(horizontal = 8.dp))
        }
        Box(Modifier.weight(1f)) {
            Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 32.dp)) {
                FormSection(null) {
                    if (spots) {
                        PickerRow(L("Sort by"), order.title, SpotsOrder.entries.map { MenuItem(it.title, checked = it == order) { Haptics.play(context, Feel.Selection); onOrder(it) } })
                        if (order == SpotsOrder.Ranked && countries.size > 1 && filter.city == null && filter.area == null) {
                            PickerRow(L("Country"), if (country.isEmpty()) L("Everywhere") else Store.countryName(country),
                                countries.map { MenuItem(Store.countryName(it), checked = it == country) { onCountry(it) } } + MenuItem(L("Everywhere"), checked = country.isEmpty()) { onCountry("") })
                        }
                        PickerRow(L("Group by"), group.title, GroupBy.entries.map { MenuItem(it.title, checked = it == group) { Haptics.play(context, Feel.Selection); onGroup(it) } })
                    } else {
                        PickerRow(L("Sort by"), visitOrder.title, VisitOrder.entries.map { MenuItem(it.title, checked = it == visitOrder) { Haptics.play(context, Feel.Selection); onVisitOrder(it) } })
                    }
                }
                if (spots && order == SpotsOrder.Ranked && occasions.isNotEmpty()) FormSection(L("Best for")) {
                    Chips(occasions.map(::loc), { occasion == occasions[it] }) { i -> setOccasion(if (occasion == occasions[i]) null else occasions[i]) }
                }
                FormSection(L("Verdict")) {
                    Chips(verdicts.map { r ->
                        val n = if (spots) visits.filter { Store.verdict(it.place) == r }.map { Outlet.key(it.place) }.toSet().size else visits.count { it.rating == r }
                        "${r.word} $n"
                    }, { verdicts[it] in filter.ratings }) { i -> setFilter(filter.copy(ratings = filter.ratings.flip(verdicts[i]))) }
                }
                FormSection(L("When")) {
                    Segment(SpotFilter.When.entries.map { it to it.title }, filter.`when`, { setFilter(filter.copy(`when` = it)) }, Modifier.padding(vertical = 8.dp))
                }
                if (cities.size > 1) FormSection(L("City")) {
                    PickerRow(L("City"), filter.city?.let(SpotsText::cityShown) ?: L("Everywhere"),
                        listOf(MenuItem(L("Everywhere"), checked = filter.city == null) { setFilter(filter.copy(city = null)) }) +
                            cities.map { c -> MenuItem(SpotsText.cityShown(c), checked = filter.city == c) { setFilter(filter.copy(city = c)) } })
                }
                if (areas.size > 1) FormSection(L("Area")) {
                    Chips(areas, { areas[it] in filter.areas }) { i -> setFilter(filter.copy(areas = filter.areas.flip(areas[i]))) }
                }
                if (cuisines.size > 1) FormSection(L("Cuisine")) {
                    Chips(cuisines.map(::loc), { cuisines[it] in filter.cuisines }) { i -> setFilter(filter.copy(cuisines = filter.cuisines.flip(cuisines[i]))) }
                }
                if (prices.size > 1) FormSection(L("Price")) {
                    Chips(prices, { prices[it] in filter.prices }) { i -> setFilter(filter.copy(prices = filter.prices.flip(prices[i]))) }
                }
                if (vibes.isNotEmpty()) FormSection(L("Vibes")) {
                    Chips(vibes.map(::loc), { vibes[it] in filter.vibes }) { i -> setFilter(filter.copy(vibes = filter.vibes.flip(vibes[i]))) }
                }
                if (people.isNotEmpty()) FormSection(L("Who you went with")) {
                    Chips(people, { people[it] in filter.with }) { i -> setFilter(filter.copy(with = filter.with.flip(people[i]))) }
                }
                FormSection(null) {
                    ToggleRow(L("Been back (2+ visits)"), filter.beenBack) { setFilter(filter.copy(beenBack = it)) }
                    ToggleRow(L("Has photos"), filter.hasPhotos) { setFilter(filter.copy(hasPhotos = it)) }
                    ToggleRow(L("Has a note"), filter.withNotes) { setFilter(filter.copy(withNotes = it)) }
                }
            }
        }
        AnimatedVisibility(both != null, enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
            MoreFiltersRow {
                SpotsDoors.askPro {
                    val b = both
                    if (b != null && SpotsDoors.filtersOpen()) { both = null; onOccasion(b.second); onFilter(b.first) }
                }
            }
        }
    }
}

/** A grouped section of the form: its title over a card. */
@Composable
private fun FormSection(title: String?, content: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.padding(top = 16.dp)) {
        if (title != null) Text(title, style = Typo.footnote, color = Ember.ink2, modifier = Modifier.padding(start = 16.dp, bottom = 6.dp))
        Column(Modifier.fillMaxWidth().clip(corner(Theme.radius)).plate(corner(Theme.radius)).padding(horizontal = 16.dp, vertical = 4.dp), content = content)
    }
}

/** A Form Picker: its label, the choice on the right, and a menu of them. */
@Composable
private fun PickerRow(label: String, value: String, items: List<MenuItem>) {
    TapMenu(items, label) {
        Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(vertical = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(label, style = Typo.body, color = Ember.ink, modifier = Modifier.weight(1f))
            Text(value, style = Typo.body, color = Ember.ink2)
            Spacer(Modifier.width(6.dp))
            androidx.compose.material3.Icon(sf("chevron.up.chevron.down"), null, Modifier.size(14.dp), tint = Ember.ink2)
        }
    }
}

@Composable
private fun Chips(labels: List<String>, on: (Int) -> Boolean, toggle: (Int) -> Unit) {
    Flow(Modifier.fillMaxWidth().padding(vertical = 8.dp), spacing = 8.dp) {
        labels.forEachIndexed { i, l -> Chip(l, selected = on(i)) { toggle(i) } }
    }
}

/** Under the filters, when a second one has just taken the first one's place. */
@Composable
private fun MoreFiltersRow(action: () -> Unit) {
    Row(Modifier.padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding().fillMaxWidth().clip(corner(Corner.card)).plate(corner(Corner.card))
        .rowPress { action() }.padding(16.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("Use them together"), style = Typo.headline, color = Ember.ink)
            Text(L("One filter at a time is free. Pro combines as many as you like."), style = Typo.secondary, color = Ember.ink2)
        }
        Text(L("Pro"), style = Typo.footnote.copy(fontWeight = FontWeight.Bold), color = Ember.cream,
            modifier = Modifier.clip(androidx.compose.foundation.shape.CircleShape).emberFill(androidx.compose.foundation.shape.CircleShape).padding(horizontal = 10.dp, vertical = 4.dp))
        EmberChevron()
    }
}

@Suppress("unused") private val keepIso = IsoFields.QUARTER_OF_YEAR
