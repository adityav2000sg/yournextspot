package com.adityavaidya.chili.app.log

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.spots.SpotsText
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import java.time.Instant

// MARK: Placing a spot in your ranking (Ranking.swift, RankOrder.swift)

/** "of your 12 restaurants in Singapore". Unchanged when you've only ranked in one country. */
fun String.inCountry(country: String?): String = if (country == null) this else L("rank.in", this, country)

fun Experience.ofYours(n: Int): String = when (this) {
    Experience.Restaurant -> L("of your %lld restaurants", n); Experience.Coffee -> L("of your %lld cafés", n); Experience.Bar -> L("of your %lld bars", n)
}
val Experience.yourFirst: String get() = when (this) {
    Experience.Restaurant -> L("your first restaurant"); Experience.Coffee -> L("your first café"); Experience.Bar -> L("your first bar")
}

/** What a spot being logged is compared with. */
class RankTable(
    /** Your ranking of its kind in its country, without it. */
    val list: List<Place>,
    val country: String?,
    /** The verdict it's placed under: the last you've given it, counting the one being logged. */
    val verdict: Rating,
    /** Positions in `list` of the spots it could be asked about: the same verdict, best first. */
    val pool: List<Int>,
    /** Where it goes with nobody to ask about. */
    val start: Int,
    /** Where it already stands, if you've been before and the verdict hasn't moved. */
    val current: Int?,
) {
    fun position(i: Int): Int = if (i < pool.size) pool[i] else pool.lastOrNull()?.let { it + 1 } ?: start

    companion object {
        /** Who to ask about for this place and verdict. `editing` is the visit being changed: its old verdict doesn't count. */
        fun of(p: Place, verdict: Rating, editing: String?, date: Instant, moment: String): RankTable {
            val e = p.experience; val all = Store.ranked(e, Store.countryKey(p))
            val list = all.filter { !Outlet.same(it, p) }
            val loggedAt = editing?.let { id -> Store.visits.firstOrNull { it.id == id }?.loggedAt } ?: Instant.now()
            val self = Visit(id = editing ?: "new", place = p, visitDate = date, moment = moment, rating = verdict, loggedAt = loggedAt)
            val others = Store.visits.filter { it.id != editing && it.place.experience == e && Outlet.same(it.place, p) }
            val tier = Facts.spots(others + self).firstOrNull()?.rating?.raw ?: verdict.raw
            val tiers = list.map { Store.verdictOrNever(it).raw }
            var pool = list.indices.filter { tiers[it] == tier }
            // A tea, dessert or bakery spot is compared with its own sort (as soon as you have one), not with espresso bars.
            if (e == Experience.Coffee) {
                val mine = KindHints.cafeKind(p.name) == KindHints.CafeKind.Coffee
                val alike = pool.filter { (KindHints.cafeKind(list[it].name) == KindHints.CafeKind.Coffee) == mine }
                if (alike.isNotEmpty()) pool = alike
            }
            val here = all.indexOfFirst { Outlet.same(it, p) }.takeIf { it >= 0 }
            return RankTable(list, Store.countryShown(p, e), Rating.entries.firstOrNull { it.raw == tier } ?: verdict, pool,
                tiers.indexOfFirst { it <= tier }.takeIf { it >= 0 } ?: list.size,
                here?.takeIf { Store.verdictOrNever(p).raw == tier })
        }
    }
}

/** A binary search you answer by tapping: after five questions it settles in the middle of what's left. */
data class RankDuel(val lo: Int = 0, val hi: Int, val asked: Int = 0) {
    enum class Answer { Better, Worse, Same }
    companion object { const val most = 5; fun of(count: Int) = RankDuel(hi = maxOf(0, count)) }
    val settled: Boolean get() = lo >= hi
    val spot: Int get() = lo
    fun rival(alike: (Int) -> Boolean = { false }): Int {
        val mid = (lo + hi) / 2; val slack = (hi - lo) / 5
        if (slack <= 0) return mid
        for (d in 0..slack) {
            if (mid + d < hi && alike(mid + d)) return mid + d
            if (mid - d >= lo && alike(mid - d)) return mid - d
        }
        return mid
    }
    fun answer(a: Answer, i: Int): RankDuel {
        if (settled || i !in lo until hi) return this
        var l = lo; var h = hi
        when (a) { Answer.Better -> h = i; Answer.Worse -> l = i + 1; Answer.Same -> { l = i + 1; h = l } }
        val n = asked + 1
        if (n >= most && l < h) { l = (l + h) / 2; h = l }
        return RankDuel(l, h, n)
    }
}

/**
 * Placing a spot in your ranking: two spots side by side, tap the one that wins. Only spots with the same verdict in
 * the same country are asked about, so it's a couple of taps, and a repeat visit keeps its place without any.
 */
@Composable
fun RankCompare(place: Place, verdict: Rating, editing: String?, date: Instant, moment: String, rank: Int?, onRank: (Int?) -> Unit, compared: Boolean, onCompared: (Boolean) -> Unit) {
    val context = LocalContext.current
    var table by remember(place.experience) { mutableStateOf<RankTable?>(null) }
    var duel by remember(place.experience) { mutableStateOf(RankDuel.of(0)) }
    LaunchedEffect(verdict, date, moment, place.experience) {
        val t = RankTable.of(place, verdict, editing, date, moment)
        val was = table
        if (was != null && was.verdict == t.verdict) return@LaunchedEffect
        table = t
        duel = RankDuel.of(t.pool.size)
        onRank(t.current ?: if (t.pool.isEmpty()) t.start else null)
        onCompared(false)
    }
    val t = table ?: return
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        AnimatedContent(rank to duel, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "rank") { (r, d) ->
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                if (r != null) {
                    val e = place.experience
                    val line = (if (t.list.isEmpty()) e.yourFirst else e.ofYours(t.list.size + 1)).inCountry(t.country)
                    // Only once you've said which one wins, only on the verdict you said it for, and never under a bad verdict.
                    if (compared && t.verdict == verdict && verdict.raw >= Rating.Solid.raw) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom, modifier = Modifier.semantics(mergeDescendants = true) {}) {
                            Text("#${r + 1}", style = TypoStep.Large.style, color = Theme.primaryText)
                            Text(line, style = Typo.body, color = Ember.ink2, modifier = Modifier.padding(bottom = 4.dp))
                        }
                        if (t.pool.isNotEmpty()) Text(L("Redo the ranking"), style = Typo.secondary, color = Ember.link,
                            modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().rowPress { duel = RankDuel.of(t.pool.size); onRank(null) })
                    } else if (t.pool.isNotEmpty() && verdict.raw >= Rating.Solid.raw) {
                        Text(L("Compare it with your others"), style = Typo.secondary, color = Ember.link,
                            modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().rowPress { duel = RankDuel.of(t.pool.size); onRank(null) })
                    }
                } else if (!d.settled && t.pool.isNotEmpty()) {
                    val cuisine = place.realCuisine
                    val i = d.rival { cuisine != null && t.list[t.pool[it]].realCuisine == cuisine }
                    val rival = t.list[t.pool[i]]
                    fun answer(a: RankDuel.Answer) {
                        val n = d.answer(a, i)
                        duel = n
                        if (n.settled) { onRank(t.position(n.spot)); onCompared(true); Haptics.ranked(context) }
                        else Haptics.play(context, Feel.Selection)
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.semantics(mergeDescendants = true) {}) {
                        Text(L("Which one wins?"), style = TypoStep.Section.style, color = Theme.ink)
                        Text(t.verdict.word.inCountry(t.country), style = Typo.secondary, color = Ember.ink2)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.Top) {
                        RankContender(place, place.areaName ?: place.cityName, Modifier.weight(1f)) { answer(RankDuel.Answer.Better) }
                        RankContender(rival, Store.visits(rival).firstOrNull()?.let { SpotsText.lastLine(it.visitDate) } ?: rival.area, Modifier.weight(1f)) { answer(RankDuel.Answer.Worse) }
                    }
                    Text(L("Too close to call"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.link,
                        modifier = Modifier.fillMaxWidth().heightIn(min = 40.dp).wrapContentHeight().rowPress { answer(RankDuel.Answer.Same) },
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    // The first time only: what the taps are for.
                    FirstUseHint("rank-country", L("You're only asked about spots with the same verdict, in the same country."))
                }
            }
        }
    }
}

/** One side of "Which one wins?": its picture, its name, and a line to jog your memory. */
@Composable
private fun RankContender(place: Place, line: String, modifier: Modifier, action: () -> Unit) {
    Column(modifier.pressable { action() }.semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Box(Modifier.fillMaxWidth().height(180.dp).clip(corner(Corner.tile))) {
            PlaceThumb(place, Modifier.fillMaxSize(), side = 340.dp, cornerRadius = Corner.tile, hero = true, words = 0.5f)
            Text(place.name, style = Typo.headline, color = Ember.paper, maxLines = 3, modifier = Modifier.align(Alignment.BottomStart).padding(12.dp))
        }
        if (line.isNotEmpty()) Text(line, style = Typo.caption, color = Ember.ink2)
    }
}

// MARK: Dishes (Dishes.swift)

/** Words people added themselves on "What was it?", remembered so they're offered again next time. */
object OwnWords {
    private const val key = "log.ownOccasions"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    val occasions: List<String> get() = prefs.getString(key, null)?.split('\u0001')?.filter { it.isNotEmpty() } ?: emptyList()
    fun addOccasion(w: String) {
        val all = listOf(w) + occasions.filter { !it.equals(w, ignoreCase = true) }
        prefs.edit().putString(key, all.take(12).joinToString("\u0001")).apply()
    }
}

/** "Add your own": a chip that opens into a field; what you type becomes a chip of its own. */
@Composable
fun AddOwnChip(onAdd: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    var text by remember { mutableStateOf("") }
    val focus = remember { FocusRequester() }
    var had by remember { mutableStateOf(false) }
    fun commit() {
        val t = text.trim()
        if (t.isNotEmpty()) onAdd(t.take(40))
        text = ""; open = false; had = false
    }
    val ink = Ember.ink
    if (open) {
        Box(Modifier.widthIn(min = 120.dp).heightIn(min = 34.dp).border(1.5.dp, ink, CircleShape).padding(horizontal = 16.dp), contentAlignment = Alignment.CenterStart) {
            if (text.isEmpty()) Text(L("Your words"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink3)
            BasicTextField(text, { text = it }, singleLine = true, textStyle = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold, color = ink),
                cursorBrush = SolidColor(Ember.ember), keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { commit() }),
                modifier = Modifier.widthIn(min = 88.dp).focusRequester(focus).onFocusChanged { if (it.isFocused) had = true else if (had) commit() })
        }
        LaunchedEffect(Unit) { focus.requestFocus() }
    } else {
        Row(Modifier.heightIn(min = 34.dp).clip(CircleShape).quiet(CircleShape).pressable(feel = Feel.Selection) { open = true }.padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Icon(sf("plus"), null, tint = ink, modifier = Modifier.size(14.dp))
            Text(L("Add your own"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = ink)
        }
    }
}

/** The order, as rows: dish name, a ×1 stepper on the right, and Add a dish under them. */
@Composable
fun DishListEditor(items: List<OrderItem>, onItems: (List<OrderItem>) -> Unit, placeholder: String, tint: Color = Ember.ember,
                   /** Friends can open this visit, so they see its favourites. */
                   friendsSee: Boolean = false, onTyping: (String) -> Unit = {}) {
    val context = LocalContext.current
    var draft by remember { mutableStateOf("") }
    fun add(typed: String): Boolean {
        val name = typed.trim()
        if (name.isEmpty()) return false
        val i = items.indexOfFirst { it.name.equals(name, ignoreCase = true) }
        onItems(if (i >= 0) items.toMutableList().also { it[i] = it[i].copy(qty = it[i].qty + 1) } else items + OrderItem(name = name))
        Haptics.play(context, Feel.Selection)
        return true
    }
    fun update(id: String, f: (OrderItem) -> OrderItem?) = onItems(items.mapNotNull { if (it.id == id) f(it) else it })
    // What the star is for, and once it's on, where that dish turns up ("I would never know how that would contribute to
    // my passport", Boss, 2 Jan 2027).
    val starLine = run {
        val stars = items.filter { it.star && it.name.isNotEmpty() }.map { it.name }
        when {
            stars.isEmpty() -> L("Tap the star on a dish to make it a favourite.")
            stars.size > 1 -> if (friendsSee) L("Your favourites are in your Passport, under What you order. Friends see them on your visit.")
                else L("Your favourites are in your Passport, under What you order.")
            friendsSee -> L("%@ is a favourite. It's in your Passport, under What you order, and friends see it on your visit.", stars[0])
            else -> L("%@ is a favourite. It's in your Passport, under What you order.", stars[0])
        }
    }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
    Column(Modifier.fillMaxWidth().clip(corner(Corner.small)).quiet(corner(Corner.small))) {
        items.forEach { item ->
            // Each row hugs its text: a long dish wraps to three lines at most, never a tall empty box.
            Row(Modifier.heightIn(min = 44.dp).padding(horizontal = 16.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                BasicTextField(item.name, { n -> update(item.id) { it.copy(name = n) } }, maxLines = 3, textStyle = Typo.body.copy(color = Theme.ink),
                    cursorBrush = SolidColor(Ember.ember), modifier = Modifier.weight(1f))
                val on = item.star
                Box(Modifier.size(36.dp).pressable(feel = Feel.Selection, shrink = false) { update(item.id) { it.copy(star = !it.star) } }
                    .semantics { contentDescription = L("Favourite dish"); stateDescription = if (on) L("On") else L("Off") }, contentAlignment = Alignment.Center) {
                    Icon(sf(if (on) "star.fill" else "star"), null, tint = if (on) Ember.ember else Ember.ink3, modifier = Modifier.size(18.dp))
                }
                Row(Modifier.clip(CircleShape).background(Theme.ink.copy(alpha = 0.06f), CircleShape), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    val more = item.qty > 1
                    Box(Modifier.size(30.dp).pressable(feel = Feel.Selection) { if (more) update(item.id) { it.copy(qty = it.qty - 1) } else update(item.id) { null } }
                        .semantics { contentDescription = if (more) L("One less") else L("Remove %@", item.name) }, contentAlignment = Alignment.Center) {
                        Icon(sf(if (more) "minus" else "xmark"), null, tint = Theme.ink, modifier = Modifier.size(12.dp))
                    }
                    Text("×${item.qty}", style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = Theme.ink, modifier = Modifier.widthIn(min = 28.dp),
                        textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                    Box(Modifier.size(30.dp).pressable(feel = Feel.Selection) { update(item.id) { it.copy(qty = minOf(20, it.qty + 1)) } }
                        .semantics { contentDescription = L("One more") }, contentAlignment = Alignment.Center) {
                        Icon(sf("plus"), null, tint = Theme.ink, modifier = Modifier.size(12.dp))
                    }
                }
            }
            Hairline(Modifier.padding(start = 16.dp))
        }
        Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Icon(sf("plus.circle.fill"), null, tint = tint, modifier = Modifier.size(20.dp))
            val hint = if (items.isEmpty()) placeholder else L("Add a dish")
            Box(Modifier.weight(1f).heightIn(min = 24.dp), contentAlignment = Alignment.CenterStart) {
                if (draft.isEmpty()) Text(hint, style = Typo.body, color = Ember.ink2)
                // Return adds the dish and the keyboard stays up for the next one.
                BasicTextField(draft, { draft = it; onTyping(it) }, singleLine = true, textStyle = Typo.body.copy(color = Theme.ink), cursorBrush = SolidColor(tint),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next), keyboardActions = KeyboardActions(onNext = { if (add(draft)) { draft = ""; onTyping("") } }),
                    modifier = Modifier.fillMaxWidth().semantics { contentDescription = L("Add a dish") }.onFocusChanged { if (!it.isFocused && draft.isNotBlank()) { add(draft); draft = ""; onTyping("") } })
            }
            AnimatedVisibility(draft.isNotBlank(), enter = fadeIn(), exit = fadeOut()) {
                Text(L("Add"), style = Typo.headline, color = tint, modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().rowPress { val n = draft; draft = ""; onTyping(""); add(n) })
            }
        }
    }
    AnimatedVisibility(items.isNotEmpty(), enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
        Text(starLine, style = Typo.subheadline, color = Ember.ink2)
    }
    }
}
