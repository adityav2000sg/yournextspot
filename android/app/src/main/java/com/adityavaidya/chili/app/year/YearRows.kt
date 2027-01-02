package com.adityavaidya.chili.app.year

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.passport.HotTakesSeason
import com.adityavaidya.chili.app.passport.Pairs
import com.adityavaidya.chili.app.passport.photoShade
import com.adityavaidya.chili.app.pro.FreeRules
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.ProPill
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.ownPhotoFile
import com.adityavaidya.chili.kit.nav.*

/*
 * Your years (YourYears.swift): everything that looks back, in one place. The newest year you've logged in, what Chili made of it, then the
 * years before.
 */
object YourYears {
    fun years(vs: List<Visit>): List<Int> = vs.map { it.year }.toSet().sortedDescending()
    /** The one you put first that year. */
    fun best(year: Int): Place? = Store.rankedOverall(Store.visits.filter { it.year == year }).firstOrNull()?.place
    /** Just me visits are never in Hot Takes, so they can't open it either. */
    val recapReady: Boolean get() = Store.openVisits.count { it.isIn(HotTakesSeason.year) } >= 5
    fun counts(vs: List<Visit>) = listOf(L("%lld visits", vs.size), L("%lld spots", Facts.spots(vs).size), L("%lld cities", Facts.cities(vs).size)).joinToString(", ")
    /** Another year to hold this one against, or enough of this one to be worth reading. */
    val toCompare: Boolean get() = Store.visits.size >= 10 || Store.visits.any { it.year < Facts.thisYear }
}

/** Passport's one way in. */
@Composable
fun YourYearsRow(modifier: Modifier) {
    val visits = Store.visits; val y = remember(visits) { YourYears.years(visits).firstOrNull() } ?: return; val pages = LocalPages.current
    val best = remember(visits) { YourYears.best(y) }
    val line = if (HotTakesSeason.on && YourYears.recapReady) L("Your %@ Hot Takes are ready", "${HotTakesSeason.year}") else "$y: ${YourYears.counts(visits.filter { it.year == y })}"
    Box(modifier.rowPress { pages.push(Route.YourYears) }) { LinkRow(L("Your years"), line) { best?.let { PlaceThumb(it, Modifier.size(52.dp), side = 52.dp, cornerRadius = 12f) } } }
}

@Composable
fun YourYearsView() {
    val visits = Store.visits; val years = remember(visits) { YourYears.years(visits) }; val pages = LocalPages.current
    var recap by remember { mutableStateOf(false) }; var video by remember { mutableStateOf(false) }
    val film = remember(visits) { years.firstOrNull { y -> visits.count { it.year == y } >= 5 && YearVideo.available(y) } }
    HideTabBar()
    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar("")
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 48.dp).navigationBarsPadding(), Arrangement.spacedBy(24.dp)) {
            Text(L("Your years"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
            years.firstOrNull()?.let { YearTile(it, 240.dp, TypoStep.Poster, Modifier.fillMaxWidth()) }
            Column {
                @Composable fun row(title: String, line: String?, badge: (@Composable () -> Unit)? = null, open: () -> Unit) = Box(Modifier.rowPress { open() }) { PlainRowLabel(title, line, badge) }
                if (HotTakesSeason.on && YourYears.recapReady) { row(HotTakesSeason.title(HotTakesSeason.year), L("A look back at everywhere you went this year.")) { recap = true }; Hairline() }
                else if (HotTakesSeason.teaser && visits.size >= 3) {
                    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(4.dp)) {
                        Text(HotTakesSeason.title(Facts.thisYear), style = Typo.headline, color = Ember.ink)
                        Text(L("Ready on 1 December, in %lld days. Every spot you log until then counts.", HotTakesSeason.daysToGo), style = Typo.secondary, color = Ember.ink2)
                    }
                    Hairline()
                }
                // The year's top five, when countries' bests are level and waiting for a winner.
                YearFinalRow(Modifier)
                // The newest year with enough in it: in January that's still last year's.
                if (film != null) { row(if (film == Facts.thisYear) L("My year on the map") else L("%@ on the map", "$film"), L("A 15-second video of every city, for Reels, TikTok and Stories")) { video = true }; Hairline() }
                val both = visits.any { it.year < Facts.thisYear }
                if (YourYears.toCompare) { row(if (both) L("This year and last year") else L("Your habits this year"), if (both) L("What changed in how you eat and drink") else null, if (!Pro.works) { { ProPill() } } else null) { pages.push(Route.YearHabits) }; Hairline() }
                if (HotTakesShelf.available) { row(L("More Hot Takes"), L("Any year, and every city you know well"), if (!FreeRules.open) { { ProPill() } } else null) { pages.push(Route.HotTakes) }; Hairline() }
                row(L("Your past"), L("Places you went to before Chili")) { pages.push(Route.YourPast) }
            }
            if (years.size > 1) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                TitleLine(L("Earlier years"))
                Pairs(years.drop(1)) { y, m -> YearTile(y, 128.dp, TypoStep.Title, m) }
            }
        }
    }
    WrappedCover(if (recap) remember { WrappedData.make(HotTakesSeason.year) } else null) { recap = false }
    YearVideoSheet(video, film ?: Facts.thisYear) { video = false }
}

/** A year, over the place you put first in it. Tapped: every visit of that year. */
@Composable
private fun YearTile(y: Int, height: Dp, step: TypoStep, modifier: Modifier) {
    val visits = Store.visits; val vs = remember(visits, y) { visits.filter { it.year == y } }; val best = remember(visits, y) { YourYears.best(y) }; val pages = LocalPages.current
    CompositionLocalProvider(LocalDark provides true) {
        Box(modifier.pressable { pages.push(Route.VisitsIn(y)) }.heightIn(min = height).clip(corner(Corner.card)).semantics(mergeDescendants = true) {}, Alignment.BottomStart) {
            if (best != null) PlaceThumb(best, Modifier.matchParentSize(), side = 390.dp, cornerRadius = 0f, hero = true, words = 0.4f) else Box(Modifier.matchParentSize()) { KindLight(Experience.Restaurant) }
            if (best != null && ownPhotoFile(best) != null) Box(Modifier.matchParentSize().background(photoShade(0.5f)))
            Column(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(4.dp)) {
                Text("$y", style = step.style, color = Ember.paper)
                Text(if (height > 200.dp) YourYears.counts(vs) else L("%lld visits", vs.size), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper)
            }
        }
    }
}
