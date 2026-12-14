package com.adityavaidya.chili.ui

import android.content.Intent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.EmojiEvents
import androidx.compose.material.icons.filled.Map
import androidx.compose.material.icons.filled.NorthEast
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.LogResult
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.cityName
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.util.Locale

/** The big line on the Logged screen: the best news this log made (the iPhone's MomentHeadline). */
data class MomentHeadline(val kind: Kind, val title: String, val sub: String) {
    enum class Kind { Low, Milestone, Favourite, City, Area, TopThree, Regular, Night }

    companion object {
        fun make(
            rating: Verdict, firstTime: Boolean, newOutlet: Boolean, spotNumber: Int, newArea: Boolean, area: String, city: String, spotsInCity: Int,
            e: Experience, rankPos: Int?, rankedCount: Int, here: Int, moment: String, with: List<String>, vibes: List<String>,
        ): MomentHeadline {
            val kind = e.single.lowercase(); val kinds = e.plural.lowercase()
            if (rating == Verdict.Never) return MomentHeadline(Kind.Low, "One and done.", rating.line)
            if (rating == Verdict.Meh) return MomentHeadline(Kind.Low, "Can't win them all.", rating.line)
            if (firstTime) milestone(spotNumber)?.let { return MomentHeadline(Kind.Milestone, it.first, it.second) }
            if (firstTime && rankPos == 0 && rankedCount > 1) return MomentHeadline(Kind.Favourite, "Your new favourite $kind.", "Straight to the top of your $rankedCount $kinds.")
            if (firstTime && !newOutlet && spotsInCity == 1 && city.isNotEmpty()) return MomentHeadline(Kind.City, "Hello, $city.", "Your first spot here. Plenty more where that came from.")
            if (newArea && area.isNotEmpty()) return MomentHeadline(Kind.Area, "$area, unlocked.", "Your first spot in the area.")
            if (firstTime && rankPos != null && rankPos in 1..2 && rankedCount >= 4) return MomentHeadline(Kind.TopThree, "Straight in at #${rankPos + 1}.", "Out of your $rankedCount $kinds.")
            if (here >= 3) return MomentHeadline(Kind.Regular, "Round ${ordinal(here)}.", "Officially a regular.")
            return MomentHeadline(Kind.Night, night(e, moment, with, vibes), rating.line)
        }

        private fun milestone(n: Int) = when (n) {
            10 -> "Double digits." to "You're getting good at this."
            25 -> "25 spots deep." to "Friends should be asking you by now."
            50 -> "Fifty spots." to "You're officially the friend people ask."
            100 -> "A hundred spots." to "Certified local legend."
            250 -> "250 spots." to "Should we be paying you?"
            else -> null
        }

        fun milestoneLine(n: Int) = when (n) {
            10 -> "Double digits. You're getting good at this."
            25 -> "25 spots. Friends should be asking you by now."
            50 -> "50 spots. You're officially the friend people ask."
            100 -> "100 spots. Certified local legend."
            250 -> "250 spots. Should we be paying you?"
            else -> null
        }

        private fun ordinal(n: Int): String {
            val words = listOf("", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten")
            return if (n < words.size) words[n] else "$n"
        }

        fun night(e: Experience, moment: String, with: List<String>, vibes: List<String>): String {
            val phrase = when {
                moment == "Late night" -> "A late one"
                moment == "Evening" && e == Experience.Bar -> "Evening drinks"
                moment == "Evening" -> "An evening coffee"
                moment == "Afternoon" && e == Experience.Restaurant -> "A late lunch"
                moment == "Afternoon" && e == Experience.Coffee -> "Afternoon coffee"
                moment == "Afternoon" -> "Afternoon drinks"
                moment == "Midday" && e == Experience.Bar -> "Midday drinks"
                moment == "Midday" -> "A midday coffee"
                moment == "Morning" && e == Experience.Bar -> "A morning one"
                moment == "Morning" -> "Morning coffee"
                moment == "Early morning" && e == Experience.Bar -> "An early one"
                moment == "Early morning" -> "An early coffee"
                moment.isNotEmpty() -> moment
                else -> if (e == Experience.Bar) "Drinks" else if (e == Experience.Coffee) "Coffee" else "A good feed"
            }
            val names = with.map { it.split(" ").first() }.filter { it.isNotEmpty() }
            return when (names.size) {
                0 -> if ("Date night" in vibes) "Date night, sorted." else if ("Celebration" in vibes) "$phrase, celebrated." else "$phrase, well spent."
                1 -> "$phrase with ${names[0]}."
                2 -> "$phrase with ${names[0]} and ${names[1]}."
                else -> "$phrase with ${names[0]} and ${names.size - 1} others."
            }
        }
    }
}

private data class Tile(val value: String, val label: String, val icon: ImageVector)

/**
 * The celebration (the iPhone's MomentView): the screen fills with the verdict's colour, the picture lands, the count
 * rolls over, and a little scoreboard explains what this visit did to your stats.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun MomentScreen(visit: VisitDto, rank: Int?, result: LogResult, onDone: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val view = LocalView.current
    val place = visit.place
    val bg = visit.rating.color
    var stage by remember { mutableIntStateOf(0) }
    var count by remember { mutableIntStateOf(maxOf(0, result.spotNumber - 1)) }
    BackHandler { onDone() }

    // Worked out once, so the scoreboard never changes under you.
    val frozen = remember {
        val e = place.kind
        val ranked = store.ranked(e)
        val c = store.cityOf(place)
        val pos = ranked.indexOfFirst { Outlet.same(it, place) }.takeIf { it >= 0 }
        val here = store.visitsAt(place).count { it.clientKey != visit.clientKey } + 1
        val headline = MomentHeadline.make(
            visit.rating, result.firstTime, result.newOutlet, result.spotNumber, result.newArea, place.area.orEmpty(), c.name, store.spotsIn(c), e,
            pos ?: rank?.minus(1), ranked.size, here, visit.moment.orEmpty(), visit.withNames, visit.vibes,
        )
        val kinds = e.plural.lowercase()
        val tiles = buildList {
            if (pos != null) add(Tile("#${pos + 1}", if (ranked.size > 1) "of your ${ranked.size} $kinds" else "your first ${e.single.lowercase()}", Icons.Filled.EmojiEvents))
            else if (rank != null) add(Tile("#$rank", "of your $kinds", Icons.Filled.EmojiEvents))
            add(if (here > 1) Tile("$here×", "visits here so far", Icons.Filled.Replay) else Tile("New", if (result.newOutlet) "first time at this location" else "first time here", Icons.Filled.AutoAwesome))
            val d = visit.date
            val monthName = d.format(DateTimeFormatter.ofPattern("MMMM", Locale.getDefault()))
            val same = d.year == LocalDate.now().year && d.month == LocalDate.now().month
            add(Tile("${result.visitsThisMonth}", (if (result.visitsThisMonth == 1) "visit in " else "visits in ") + (if (same) "$monthName so far" else monthName), Icons.Filled.CalendarMonth))
            val spots = store.spotsIn(c)
            val cityName = c.name.ifEmpty { "this city" }
            if (result.newArea && !place.area.isNullOrEmpty() && headline.kind != MomentHeadline.Kind.Area) add(Tile(place.area, "new area unlocked", Icons.Filled.Map))
            else add(Tile("$spots", if (spots == 1) "spot in $cityName" else "spots in $cityName", Icons.Filled.Map))
        }.take(4)
        headline to tiles
    }
    val (headline, tiles) = frozen
    val details = buildList {
        visit.order?.let { o -> add("Had the " + o.take(1).lowercase() + o.drop(1)) }
        if (visit.withNames.isNotEmpty()) add("With " + visit.withNames.joinToString(", "))
        addAll(visit.vibes.take(3))
    }

    LaunchedEffect(Unit) {
        delay(120); stage = 1; view.thump(Verdict.Obsessed)
        delay(380); stage = 2
        delay(250); count = result.spotNumber
        delay(200); stage = 3
    }

    val heroScale by animateFloatAsState(if (stage >= 1) 1f else 0.6f, spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMediumLow), label = "hero")
    val heroAlpha by animateFloatAsState(if (stage >= 1) 1f else 0f, tween(300), label = "heroA")
    val textAlpha by animateFloatAsState(if (stage >= 2) 1f else 0f, tween(350), label = "text")
    val textY by animateFloatAsState(if (stage >= 2) 0f else 16f, spring(dampingRatio = 0.7f), label = "textY")
    val restAlpha by animateFloatAsState(if (stage >= 3) 1f else 0f, tween(400), label = "rest")

    Box(Modifier.fillMaxSize().background(bg)) {
        // The rating's colour, a touch of the place's own light, deepening to the foot.
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.10f), bg.copy(alpha = 0.6f), bg))))
        Column(Modifier.fillMaxSize().statusBarsPadding()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 24.dp)) {
                Row(Modifier.fillMaxWidth().alpha(if (stage >= 1) 1f else 0f), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.18f)).padding(horizontal = 12.dp, vertical = 7.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        Icon(Icons.Filled.CheckCircle, null, tint = Color.White, modifier = Modifier.size(17.dp))
                        Text("Logged" + if (result.firstTime) " · Spot $count" else "", style = Typo.sys(15f, FontWeight.SemiBold), color = Color.White)
                    }
                    Spacer(Modifier.weight(1f).size(8.dp))
                    Text(visit.date.format(DateTimeFormatter.ofPattern("EEE, d MMM", Locale.getDefault())) + " · " + visit.moment.orEmpty(), style = Typo.sys(15f, FontWeight.Medium), color = Color.White.copy(alpha = 0.85f), maxLines = 1)
                }
                // The picture, with the name laid over it like a magazine cover.
                Box(
                    Modifier.padding(top = 14.dp).fillMaxWidth().height(250.dp).scale(heroScale).alpha(heroAlpha)
                        .shadow(24.dp, RoundedCornerShape(30.dp), ambientColor = Color.Black.copy(alpha = 0.25f), spotColor = Color.Black.copy(alpha = 0.25f))
                        .clip(RoundedCornerShape(30.dp)),
                    contentAlignment = Alignment.BottomStart,
                ) {
                    val photo = visit.photoFiles.firstOrNull()
                    if (photo != null) LocalPhoto(photo, Modifier.fillMaxSize()) else PlaceThumb(place, Modifier.fillMaxSize(), corner = 0.dp, hero = true)
                    Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.55f))))
                    Column(Modifier.padding(18.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Row(Modifier.clip(CircleShape).background(Color.White).padding(horizontal = 10.dp, vertical = 5.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                            RatingMark(visit.rating, 16.dp)
                            Text(visit.rating.word, style = Typo.subheadlineBold, color = Color(0xFF1E1A16))
                        }
                        FitText(place.name, display(30f), color = Color.White, maxLines = 2)
                        Text(listOfNotNull(place.realCuisine, place.area?.ifEmpty { null }, place.cityName.ifEmpty { null }).joinToString(" · "), style = Typo.sys(15f), color = Color.White.copy(alpha = 0.85f), maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                Column(
                    Modifier.fillMaxWidth().padding(top = 14.dp).alpha(textAlpha).offset(y = textY.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    FitText(headline.title, display(40f).copy(textAlign = TextAlign.Center), color = Color.White, minScale = 0.75f, maxLines = 3)
                    Text(headline.sub, style = Typo.sys(17f, FontWeight.Medium), color = Color.White.copy(alpha = 0.9f), textAlign = TextAlign.Center)
                    if (result.firstTime && headline.kind != MomentHeadline.Kind.Milestone) MomentHeadline.milestoneLine(result.spotNumber)?.let { m ->
                        Text(m, style = Typo.subheadlineBold, color = Color.White, textAlign = TextAlign.Center, modifier = Modifier.padding(top = 8.dp).clip(CircleShape).background(Color.White.copy(alpha = 0.16f)).padding(horizontal = 14.dp, vertical = 7.dp))
                    }
                }
                Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    tiles.chunked(2).forEachIndexed { row, pair ->
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            pair.forEachIndexed { i, t ->
                                val a by animateFloatAsState(if (stage >= 3) 1f else 0f, tween(400, delayMillis = (row * 2 + i) * 70), label = "tile")
                                MomentTile(t, Modifier.weight(1f).alpha(a).offset(y = ((1 - a) * 18).dp))
                            }
                            if (pair.size == 1) Spacer(Modifier.weight(1f))
                        }
                    }
                }
                if (details.isNotEmpty()) FlowRow(Modifier.fillMaxWidth().padding(top = 12.dp).alpha(restAlpha), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    details.forEach { d -> Text(d, style = Typo.sys(15f, FontWeight.Medium), color = Color.White, modifier = Modifier.clip(CircleShape).background(Color.White.copy(alpha = 0.14f)).padding(horizontal = 12.dp, vertical = 8.dp)) }
                }
            }
            Column(
                Modifier.fillMaxWidth().background(Brush.verticalGradient(listOf(bg.copy(alpha = 0f), bg, bg))).navigationBarsPadding().padding(horizontal = 20.dp).padding(top = 12.dp, bottom = 8.dp).alpha(restAlpha),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                val low = visit.rating == Verdict.Never || visit.rating == Verdict.Meh
                Row(
                    Modifier.fillMaxWidth().press({
                        val text = (if (low) "Skip ${place.name}. " else "${place.name}: ${visit.rating.word}. ") + "I keep my spots on Chili."
                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
                    }).clip(RoundedCornerShape(18.dp)).background(Color.White).padding(horizontal = 14.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box(Modifier.size(36.dp, 64.dp).clip(RoundedCornerShape(6.dp)).background(Brush.verticalGradient(listOf(bg, Color(0xFF2A060C)))))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                        Text(if (low) "Warn your friends" else "Show it off", style = Typo.headline, color = bg)
                        Text(if (low) "A poster, so nobody else makes the same mistake" else "Make a poster for your story", style = Typo.footnote, color = bg.copy(alpha = 0.7f))
                    }
                    Icon(Icons.Filled.NorthEast, null, tint = bg, modifier = Modifier.size(18.dp))
                }
                Box(Modifier.fillMaxWidth().heightIn(min = 50.dp).press(onDone).clip(RoundedCornerShape(16.dp)).background(Color.White.copy(alpha = 0.16f)), contentAlignment = Alignment.Center) {
                    Text("Done", style = Typo.headline, color = Color.White)
                }
            }
        }
    }
}

@Composable
private fun MomentTile(t: Tile, modifier: Modifier = Modifier) {
    Column(modifier.clip(RoundedCornerShape(20.dp)).background(Color.White.copy(alpha = 0.14f)).padding(horizontal = 14.dp, vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            FitText(t.value, display(26f), Modifier.weight(1f), color = Color.White, minScale = 0.5f)
            Icon(t.icon, null, tint = Color.White.copy(alpha = 0.7f), modifier = Modifier.size(15.dp))
        }
        Text(t.label, style = Typo.sys(15f), color = Color.White.copy(alpha = 0.8f), maxLines = 2, minLines = 2)
    }
}
