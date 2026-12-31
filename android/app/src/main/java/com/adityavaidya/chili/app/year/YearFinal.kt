package com.adityavaidya.chili.app.year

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
import androidx.compose.animation.togetherWith
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/* The year's top five, 1 November to 31 December (YearFinal.swift). Your rankings stay inside a country all year. Once a year the best of
 * each country meet: tap the one that wins until there's a top five. The order it gives is the one Hot Takes uses. */

/** Each country's best, head to head, until there are five (FinalRun in RankOrder.swift). */
class FinalRun private constructor(private val shelves: List<List<Entry>>, val picks: List<String>, val contenders: List<String>) {
    data class Entry(val id: String, val tier: Int)
    val over: Boolean get() = contenders.isEmpty()
    fun pick(id: String): FinalRun = if (id !in contenders) this else settle(take(shelves, id), picks + id)
    companion object {
        const val size = 5
        fun of(shelves: List<List<Entry>>) = settle(shelves.filter { it.isNotEmpty() }, emptyList())
        private fun take(s: List<List<Entry>>, id: String) = s.map { if (it.first().id == id) it.drop(1) else it }.filter { it.isNotEmpty() }
        private fun settle(from: List<List<Entry>>, got: List<String>): FinalRun {
            var s = from; var p = got
            while (p.size < size) {
                val heads = s.map { it.first() }; val top = heads.maxOfOrNull { it.tier } ?: break; val level = heads.filter { it.tier == top }
                if (level.size > 1) return FinalRun(s, p, level.map { it.id })
                p = p + level[0].id; s = take(s, level[0].id)
            }
            return FinalRun(s, p, emptyList())
        }
    }
}

object YearFinal {
    /** `--ez final true` in a test build. */
    var test = false
    val open: Boolean get() = test || Facts.thisMonth >= 11
    val year: Int get() = Facts.thisYear
    fun title(year: Int) = L("Your %@ top five", "$year")
    /** This year's spots worth a place (Solid or better), each country's best five in your order. */
    fun run(e: Experience): FinalRun {
        val here = Store.visits.filter { it.place.experience == e && it.year == year }.map { Outlet.key(it.place) }.toSet()
        val spots = Store.ranked(e).filter { Store.countryKey(it).isNotEmpty() && Outlet.key(it) in here && Store.verdictOrNever(it).raw >= Rating.Solid.raw }
        return FinalRun.of(Store.rankedCountries(e).map { c -> spots.filter { Store.countryKey(it) == c }.take(FinalRun.size).map { FinalRun.Entry(it.id, Store.verdictOrNever(it).raw) } })
    }
    /** The kinds with something to settle. One country, or no two level on verdict: nothing to ask. */
    fun kinds(): List<Experience> = if (!open) emptyList() else Experience.entries.filter { !run(it).over }
}

/** Passport, under Hot Takes: the way in. Nothing to settle: draws nothing. */
@Composable
fun YearFinalRow(modifier: Modifier) {
    val visits = Store.visits; val kinds = remember(visits) { YearFinal.kinds() }; var on by remember { mutableStateOf(false) }
    FullCover(on, { on = false }) { YearFinalView() }
    if (kinds.isEmpty()) return
    Column(modifier) { Box(Modifier.rowPress { on = true }) { PlainRowLabel(YearFinal.title(YearFinal.year), L("Your best from each country, head to head")) }; Hairline() }
}

@Composable
fun YearFinalView() {
    val close = LocalDismiss.current; val feel = rememberFeel(); val scope = rememberCoroutineScope(); val kinds = remember { YearFinal.kinds() }
    var at by remember { mutableIntStateOf(0) }; var run by remember { mutableStateOf(kinds.firstOrNull()?.let(YearFinal::run)) }; var tapped by remember { mutableStateOf<String?>(null) }
    // Every step so far, so a slip can be taken back.
    val history = remember { mutableStateListOf<Pair<Int, FinalRun>>() }; val done = remember { mutableStateListOf<Pair<Experience, List<String>>>() }
    LaunchedEffect(Unit) { if (kinds.isEmpty()) close() }
    val kind = kinds.getOrNull(at); val r = run ?: return
    fun choose(id: String, e: Experience) {
        if (tapped != null) return
        tapped = id; feel(Feel.Medium)
        scope.launch {
            delay(320); tapped = null; history += at to r; val now = r.pick(id); run = now
            if (!now.over) return@launch
            done += e to now.picks; at += 1; val next = kinds.getOrNull(at)
            // Nothing is saved until the last answer, so closing halfway changes nothing.
            if (next != null) run = YearFinal.run(next) else { done.forEach { (k, p) -> Store.settleTopFive(k, p) }; feel(Feel.Success) }
        }
    }
    Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding()) {
        Row(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 16.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) {
            CloseButton { close() }
            if (kind != null && history.isNotEmpty()) IconCircle("arrow.uturn.backward", L("Undo the last pick"), size = 44.dp) { val l = history.removeAt(history.lastIndex); if (l.first < at) done.removeAt(done.lastIndex); at = l.first; run = l.second }
        }
        Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 32.dp), Arrangement.spacedBy(24.dp)) {
            if (kind != null) {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    // The kind is in the question: the best restaurant in a country isn't always the best spot there.
                    Big(when (kind) { Experience.Restaurant -> L("Which restaurant wins?"); Experience.Coffee -> L("Which café wins?"); Experience.Bar -> L("Which bar wins?") })
                    Text(L("Your best from each country, head to head."), style = Typo.body, color = Ember.ink2)
                }
                androidx.compose.animation.AnimatedContent(Triple(at, history.size, r.contenders), transitionSpec = { androidx.compose.animation.fadeIn(Weight.fade()) togetherWith androidx.compose.animation.fadeOut(Weight.fade()) }, label = "final") { (_, _, ids) ->
                    Column { ids.forEachIndexed { i, id -> Store.place(id)?.let { p ->
                        FinalRow(p, listOf(Store.countryName(Store.countryKey(p)), Store.verdictOrNever(p).word), Modifier.rowPress(tapped == null) { choose(id, kind) }) { Icon(sf(if (tapped == id) "checkmark.circle.fill" else "circle"), null, Modifier.size(26.dp), tint = if (tapped == id) Ember.ember else Ember.ink3) }
                        if (i < ids.size - 1) Hairline()
                    } } }
                }
            } else if (done.isNotEmpty()) {
                Big(YearFinal.title(YearFinal.year))
                done.forEach { (k, picks) -> Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(k.title, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
                    picks.forEachIndexed { i, id -> Store.place(id)?.let { p ->
                        FinalRow(p, listOf(Store.countryName(Store.countryKey(p)))) { Text("${i + 1}", style = (if (i == 0) TypoStep.Large else TypoStep.Title).style, color = if (i == 0) Ember.ember else Ember.ink2) }
                        if (i < picks.size - 1) Hairline()
                    } }
                } }
            }
        }
        if (kind == null && done.isNotEmpty()) Box(Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp).navigationBarsPadding()) { EmberButton(L("Done")) { close() } }
    }
}
@Composable private fun Big(s: String) = Text(s, Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
@Composable
private fun FinalRow(p: Place, line: List<String>, modifier: Modifier = Modifier, end: @Composable () -> Unit) = Row(modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
    PlaceThumb(p, Modifier.size(64.dp), side = 64.dp, cornerRadius = 16f)
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = TypoStep.Group.style, color = Ember.ink, maxLines = 4, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis); Text(line.filter { it.isNotEmpty() }.joinToString(", "), style = Typo.subheadline, color = Ember.ink2, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis) }
    end()
}
