package com.adityavaidya.chili.app.home

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route

// MARK: - Hot right now (HotRightNow.swift): what people on Chili logged most in this city in the last two weeks.

/** One section on Home: a title, then a row per place (up to five), hairlines between. Hidden when there's nothing. */
@Composable
fun HotRightNowShelf(modifier: Modifier = Modifier) {
    val city = Store.city
    LaunchedEffect(city.id) { HotRightNow.load(city) }
    val spots = HotRightNow.spots(city).filter { !ClosedPlaces.isClosed(it.place.place) }.take(5)
    AnimatedVisibility(spots.isNotEmpty(), modifier, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) {
            EmberTitle(L("Hot right now"), Modifier.padding(bottom = 8.dp), count = L("last two weeks"))
            spots.forEachIndexed { i, s ->
                if (i > 0) Hairline()
                HotRow(s)
            }
        }
    }
}

private fun hotLine(s: HotRightNow.Spot): String {
    val who = L("%lld people logged it", s.count)
    val f = (s.friends ?: emptyList()).map { FirstName.of(it) }
    if (f.isEmpty()) return who
    val names = when (f.size) { 1 -> f[0]; 2 -> L("%@ and %@", f[0], f[1]); else -> L("%@, %@ and %lld more", f[0], f[1], f.size - 2) }
    return L("%@, %@ went", who, names)
}

@Composable
private fun HotRow(s: HotRightNow.Spot) {
    val pages = LocalPages.current
    val p = s.place.place
    Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(p)) }.padding(vertical = 12.dp)
        .clearAndSetSemantics { contentDescription = "${p.name}, ${p.kindLine}, ${hotLine(s)}" }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        PlaceThumb(p, Modifier.size(64.dp), side = 160.dp, cornerRadius = 14f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            FitText(p.name, TypoStep.Group.style, color = Ember.ink, minScale = 0.75f, maxLines = 4)
            Text(p.kindLine, style = Typo.subheadline, color = Ember.ink2)
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(painterResource(R.drawable.chili_glyph), null, Modifier.size(12.dp), tint = Ember.ember)
                Text(hotLine(s), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker, maxLines = 2, overflow = TextOverflow.Ellipsis)
            }
        }
        EmberChevron()
    }
}

// MARK: - Talked about (TalkedAbout.swift): what the city's food press is writing about.

/** Home: a shelf of places the city's food press is talking about. Hidden when there's nothing for this city. */
@Composable
fun TalkedAboutShelf(modifier: Modifier = Modifier) {
    val city = Store.city
    LaunchedEffect(city.id, AppleSearch.ready) { TalkedAbout.load(city) }
    val items = TalkedAbout.places(city)
    if (items.isEmpty()) return
    Column(modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(8.dp)) {
        EmberTitle(L("%@'s talking about", locCity(city.name)), Modifier.padding(bottom = 8.dp))
        items.take(5).forEachIndexed { i, f ->
            if (i > 0) Hairline()
            TalkedRow(f)
        }
    }
}

/** A headline row: who wrote it and when, the headline in the brand face, and the spot's photo. */
@Composable
private fun TalkedRow(f: TalkedAbout.Found) {
    val pages = LocalPages.current
    val context = LocalContext.current
    Row(Modifier.fillMaxWidth().padding(vertical = 16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            val credit = TalkedAbout.credit(f.item.top); val url = f.item.top?.url
            if (credit != null && !url.isNullOrEmpty()) {
                Text(credit, Modifier.pressable { Leave.web(context, url) }.semantics { contentDescription = "$credit. " + L("Opens the article") },
                    style = Typo.footnote.copy(fontSize = 13.sp, fontWeight = FontWeight.SemiBold), color = Ember.link, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
            Column(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(f.place)) }, Arrangement.spacedBy(4.dp)) {
                Text(f.item.top?.title ?: f.place.name, style = TypoStep.Group.style, color = Ember.ink, maxLines = 3, overflow = TextOverflow.Ellipsis)
                if (f.item.top != null) Text(f.place.name, style = Typo.secondary, color = Ember.ink2, maxLines = 4)
            }
        }
        PlaceThumb(f.place, Modifier.size(80.dp, 72.dp).pressable { pages.push(Route.Place(f.place)) }, side = 180.dp, cornerRadius = 16f)
    }
}
