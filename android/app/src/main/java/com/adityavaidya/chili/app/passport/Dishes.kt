package com.adityavaidya.chili.app.passport

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.text.Normalizer
import java.time.Instant

/*
 * What you order: every dish you've had, grouped across every visit, each with why it's where it is (BestDishes.swift). How often you've
 * had it comes first. Had as often as each other: one you starred, then your verdict on the place, then your ranking.
 */

/** One place you had a dish at. [id]: the brand (outlets of one place count once). [rank]: where the place sits in your ranking of its kind; lower is better. */
data class BestDishSpot(val id: String, val place: Place, val star: Boolean, val rating: Rating, val rank: Int, val last: Instant) {
    companion object {
        /** Best first: starred, then the higher verdict, then your ranking, then the more recent. */
        val better: Comparator<BestDishSpot> = compareByDescending<BestDishSpot> { it.star }.thenByDescending { it.rating.raw }.thenBy { it.rank }.thenByDescending { it.last }.thenBy(String.CASE_INSENSITIVE_ORDER) { it.place.name }
    }
}

/** One dish, however you spelled it, and every place you had it, best first. */
data class BestDish(val id: String, val name: String, val times: Int, val spots: List<BestDishSpot>) {
    val starred: Boolean get() = spots.any { it.star }
    /** Why it's here, in words: how often, and where. */
    val reason: String get() { val first = spots.firstOrNull() ?: return ""
        return if (times < 2) L("Once, at %@", first.place.name) else if (spots.size == 1) L("%lld times at %@", times, first.place.name) else L("%lld times at %lld places", times, spots.size) }

    companion object {
        /** The order the list promises: most often first, then what you starred, then the best place. */
        val before = Comparator<BestDish> { a, b ->
            if (a.times != b.times) return@Comparator b.times - a.times
            val x = a.spots.firstOrNull(); val y = b.spots.firstOrNull()
            if (x != null && y != null) {
                if (x.star != y.star) return@Comparator if (x.star) -1 else 1
                if (x.rating != y.rating) return@Comparator y.rating.raw - x.rating.raw
                if (x.rank != y.rank) return@Comparator x.rank.compareTo(y.rank)
                if (x.last != y.last) return@Comparator y.last.compareTo(x.last)
            }
            String.CASE_INSENSITIVE_ORDER.compare(a.name, b.name)
        }

        private val marks = Regex("\\p{M}+"); private val between = Regex("[^\\p{L}\\p{N}]+")
        /** Case- and plural-insensitive: "Crab spaghettini" and "crab spaghettinis" are one dish. */
        fun key(s: String): String {
            val words = Normalizer.normalize(s, Normalizer.Form.NFD).replace(marks, "").lowercase().split(between).filter { it.isNotEmpty() }.toMutableList()
            var last = words.lastOrNull() ?: return ""
            if (last.length > 3) {
                if (last.endsWith("s") && !last.endsWith("ss")) last = last.dropLast(1)
                // "-es" and a word's own "-e" both drop, so "tomatoes"/"tomato" and "lattes"/"latte" meet.
                if (last.length > 3 && last.endsWith("e")) last = last.dropLast(1)
            }
            words[words.lastIndex] = last
            return words.joinToString(" ")
        }

        /** One typed line into its dishes: split on commas, " + " and new lines. "Mac & cheese" stays one dish. */
        fun split(line: String): List<String> = line.split(',', '+', '\n').map { it.trim() }.filter { it.isNotEmpty() }

        /** [ranked]: your ranking of a kind, best first. [verdict]: the one a place has now. */
        fun make(visits: List<Visit>, ranked: (Experience) -> List<Place> = Store::ranked, verdict: (Place) -> Rating? = Store::verdict): List<BestDish> {
            val rankOf = HashMap<String, Int>(); visits.map { it.place.experience }.toSet().forEach { e -> ranked(e).forEachIndexed { i, p -> rankOf.putIfAbsent(Outlet.key(p), i) } }
            val spellings = HashMap<String, HashMap<String, Int>>(); val times = HashMap<String, Int>(); val spots = LinkedHashMap<String, LinkedHashMap<String, BestDishSpot>>()
            // Latest first, so a spot comes with the last verdict you gave it and the outlet you went to last.
            for (v in visits.sortedWith { a, b -> if (Facts.newer(a, b)) -1 else if (Facts.newer(b, a)) 1 else 0 }) {
                val brand = Outlet.key(v.place)
                // Twice on one visit's list is still one time you had it.
                val counted = HashSet<String>()
                // "Tawa Sea Bream, Chicken Lollipop, Okra Fries" typed as one line is three dishes, each on its own row.
                for (item in v.orderItems) for (name in split(item.name)) {
                    val k = key(name); if (k.isEmpty()) continue
                    spellings.getOrPut(k) { HashMap() }.merge(name, 1, Int::plus)
                    if (counted.add(k)) times.merge(k, 1, Int::plus)
                    val by = spots.getOrPut(k) { LinkedHashMap() }; val s = by[brand]
                    by[brand] = s?.copy(star = s.star || item.star) ?: BestDishSpot(brand, v.place, item.star, verdict(v.place) ?: v.rating, rankOf[brand] ?: Int.MAX_VALUE, v.visitDate)
                }
            }
            return spots.map { (k, by) ->
                // The spelling you use most; a tie goes alphabetically, so it reads the same every time.
                val spelled = spellings.getValue(k).entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).first().key
                BestDish(k, spelled.replaceFirstChar { it.uppercase(Days.locale) }, times[k] ?: 0, by.values.sortedWith(BestDishSpot.better))
            }.sortedWith(before)
        }
    }
}

data class DishesPage(val filter: Experience?) : Page
data class DishPage(val dish: BestDish) : Page

/** The Passport section: what you have most, the first one large, each opening the places you had it, and a way to all of them. [early]: too soon to say what you usually order. */
@Composable
fun EmberDishes(dishes: List<BestDish>, filter: Experience?, early: Boolean, modifier: Modifier = Modifier) = Column(modifier, Arrangement.spacedBy(4.dp)) {
    val pages = LocalPages.current
    Text(if (early) L("What you've had") else L("What you order"), Modifier.padding(bottom = 8.dp).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
    Column {
        dishes.take(3).forEachIndexed { i, d -> if (i > 0) Hairline(); DishRow(d, large = !early && i == 0 && d.times > 1) }
        if (dishes.size > 3) { Hairline(); Box(Modifier.rowPress { pages.push(DishesPage(filter)) }) { PlainRowLabel(L("See all %lld dishes", dishes.size)) } }
    }
}

/** A dish: its name, how often and where, and that it's your favourite when it is. [stars]: off in a list that's only favourites. */
@Composable
private fun DishRow(d: BestDish, large: Boolean, stars: Boolean = true) {
    val pages = LocalPages.current
    Row(Modifier.fillMaxWidth().rowPress { pages.push(DishPage(d)) }.heightIn(min = 60.dp).padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            if (large) FullName(d.name, step = TypoStep.Title) else Text(d.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            Text(d.reason, style = if (large) Typo.body else Typo.subheadline, color = Ember.ink2)
            if (d.starred && stars) StarredLine()
        }
        EmberChevron()
    }
}

/** The star with its meaning beside it, never on its own. [mine]: not one of a friend's. */
@Composable
fun StarredLine(mine: Boolean = true) = Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("star.fill"), null, Modifier.size(13.dp), tint = Ember.ember); Text(if (mine) L("Your favourite") else L("Favourite"), style = Typo.subheadline, color = Ember.ink2) }

/** A place and the dishes you've had once, there. */
class OncePlace(val id: String, val place: Place, val dishes: List<String>) {
    companion object {
        /** In the order the list has the dishes: the place with the first of them first. */
        fun make(all: List<BestDish>): List<OncePlace> = all.filter { it.times < 2 && it.spots.isNotEmpty() }.groupBy { it.spots[0].id }.map { (id, d) -> OncePlace(id, d[0].spots[0].place, d.map { it.name }) }
    }
}
/** The place's picture and name, and what you had there. */
@Composable
private fun OnceRow(o: OncePlace) { val pages = LocalPages.current
    Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(o.place)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(o.place, Modifier.size(56.dp), 112.dp, 14f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(o.place.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); Text(o.dishes.joinToString(", "), style = Typo.subheadline, color = Ember.ink2) }
        EmberChevron()
    }
}

/** Everything you've had, most often first: all of it, or food, café orders and drinks on their own. */
@Composable
fun DishesView(start: Experience?) {
    var filter by remember { mutableStateOf(start) }; var query by remember { mutableStateOf("") }; val visits = Store.visits
    val kinds = remember(visits) { Experience.entries.filter { e -> visits.any { it.place.experience == e && it.orderItems.isNotEmpty() } } }
    // Worked out when the kind or your visits change, not while you scroll.
    val all by produceState<List<BestDish>?>(null, filter, visits) { value = withContext(Dispatchers.Default) { BestDish.make(visits.filter { filter == null || it.place.experience == filter }) } }
    val list = all ?: emptyList(); val shown = if (query.isBlank()) list else list.filter { it.name.contains(query.trim(), ignoreCase = true) }
    val again = list.filter { it.times > 1 }; val loved = list.filter { it.times < 2 && it.starred }; val rest = list.filter { it.times < 2 && !it.starred }; val once = remember(all) { OncePlace.make(rest) }
    ListPage(L("What you order"), hidesTabBar = false) {
        item { SearchField(query, { query = it }, L("Find a dish or drink"), Modifier.padding(bottom = 16.dp)) }
        if (kinds.size > 1) item { Segment(listOf<Pair<Experience?, String>>(null to L("All")) + kinds.map { it to when (it) { Experience.Restaurant -> L("Food"); Experience.Coffee -> L("Café"); else -> L("Drinks") } }, filter, { filter = it }, Modifier.fillMaxWidth().padding(bottom = 16.dp)) }
        if (all != null) {
            if (shown.isEmpty()) item { Text(if (query.isBlank()) L("Nothing yet. Add what you had when you log a visit.") else L("Nothing called \"%@\".", query), style = Typo.body, color = Ember.ink2) }
            else if (query.isNotBlank()) items(shown.size, key = { shown[it].id }) { i -> Column { if (i > 0) Hairline(); DishRow(shown[i], large = false) } }
            else {
                // What you've had again is the list. The rest, each had once, goes under the place it was at: 37 dishes one under another were a wall of names.
                if (again.isNotEmpty()) {
                    item { TitleLine(L("More than once"), "${again.size}", Modifier.padding(bottom = 4.dp)) }
                    items(again.size, key = { again[it].id }) { i -> Column { if (i > 0) Hairline(); DishRow(again[i], large = i == 0) } }
                }
                if (loved.isNotEmpty()) {
                    item { TitleLine(L("Your favourites"), "${loved.size}", Modifier.padding(top = if (again.isEmpty()) 0.dp else 32.dp, bottom = 4.dp)) }
                    items(loved.size, key = { loved[it].id }) { i -> Column { if (i > 0) Hairline(); DishRow(loved[i], large = false, stars = false) } }
                }
                if (once.isNotEmpty()) {
                    item { TitleLine(L("Had once"), "${rest.size}", Modifier.padding(top = if (again.isEmpty() && loved.isEmpty()) 0.dp else 32.dp, bottom = 4.dp)) }
                    items(once.size, key = { "at:" + once[it].id }) { i -> Column { if (i > 0) Hairline(); OnceRow(once[i]) } }
                }
            }
        }
    }
}

/** One dish: every place you had it, best first. Each opens the place. */
@Composable
fun DishPlacesView(d: BestDish) {
    val pages = LocalPages.current
    // The name is right below, big: the bar doesn't say it again.
    ListPage("", hidesTabBar = false) {
        item {
            Text(d.name, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
            Text((if (d.times == 1) L("Had once") else L("Had %lld times", d.times)) + ", " + L("at %lld places", d.spots.size), Modifier.padding(top = 4.dp, bottom = 12.dp), style = Typo.subheadline, color = Ember.ink2)
        }
        items(d.spots.size) { i -> val s = d.spots[i]; Column { if (i > 0) Hairline()
            Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(s.place)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                PlaceThumb(s.place, Modifier.size(56.dp), 112.dp, 14f)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(s.place.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                    Text(listOf(s.rating.word, s.place.area).filter { it.isNotEmpty() }.joinToString(", "), style = Typo.subheadline, color = Ember.ink2)
                    if (s.star) StarredLine()
                }
                EmberChevron()
            } } }
    }
}
