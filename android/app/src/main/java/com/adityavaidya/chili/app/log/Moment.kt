package com.adityavaidya.chili.app.log

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.LineBreak
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.place.PlaceDoors
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.art.MediaItem
import com.adityavaidya.chili.kit.art.MediaPicture
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.art.VibeWords
import com.adityavaidya.chili.kit.art.deep
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/** Parts of the moment that other threads build. */
object MomentParts {
    /** The share poster (ShareComposer). Until it's copied, the spot's own share. */
    var share: (Place, Visit) -> Unit = { p, v -> PlaceDoors.share(p, v) }
    /** "Spot 9 of 27", or the year's goal reached (YearGoalMoment). */
    var yearGoal: @Composable (visit: Visit, go: Boolean) -> Unit = { _, _ -> }
    /** Whether this visit reached the year's goal, for the rare burst. */
    var reachedGoal: (Visit) -> Boolean = { false }
    /** The ask for alerts under the buttons (NudgeAsk). */
    var nudgeAsk: @Composable () -> Unit = {}
}

// MARK: The headline (MomentHeadline.swift)

/** The big line on the "Logged" screen: the best news this log made, not a running count. */
data class MomentHeadline(val kind: Kind, val title: String, val sub: String) {
    enum class Kind { Low, Milestone, Favourite, City, Area, TopThree, Regular, Night }
    class Facts(
        val rating: Rating, val firstTime: Boolean, val newOutlet: Boolean, val spotNumber: Int, val newArea: Boolean, val area: String, val city: String,
        val spotsInCity: Int, val experience: Experience, val rankPos: Int?, val rankedCount: Int, val rankedIn: String?, val here: Int,
        val moment: String, val with: List<String>, val vibes: List<String>,
    )
    companion object {
        fun make(f: Facts): MomentHeadline {
            if (f.rating == Rating.Never) return MomentHeadline(Kind.Low, L("Logged."), f.rating.line)
            if (f.rating == Rating.Meh) return MomentHeadline(Kind.Low, L("Logged."), f.rating.line)
            if (f.firstTime) milestone(f.spotNumber)?.let { return MomentHeadline(Kind.Milestone, it.first, it.second) }
            // Your favourite only if that's everywhere you've ranked; the best of one country is a straight-in No. 1 (below).
            if (f.firstTime && f.rankPos == 0 && f.rankedCount > 1 && f.rankedIn == null) return MomentHeadline(Kind.Favourite, favourite(f.experience), top(f.rankedCount, f.experience))
            if (f.firstTime && !f.newOutlet && f.spotsInCity == 1 && f.city.isNotEmpty())
                return MomentHeadline(Kind.City, L("Your first spot in %@.", locCity(f.city)), L("It's on your map now."))
            if (f.newArea && f.area.isNotEmpty()) return MomentHeadline(Kind.Area, L("Your first spot in %@.", f.area), L("It's on your map now."))
            val p = f.rankPos
            if (f.firstTime && p != null && (p > 0 || f.rankedIn != null) && p < 3 && f.rankedCount >= 4) {
                val out = outOf(f.rankedCount, f.experience)
                return MomentHeadline(Kind.TopThree, L("It's number %lld on your list.", p + 1), if (f.rankedIn == null) out else out.removeSuffix(".").inCountry(f.rankedIn))
            }
            if (f.here >= 3) return MomentHeadline(Kind.Regular, round(f.here), L("You come here a lot."))
            return MomentHeadline(Kind.Night, night(f), f.rating.line)
        }
        private fun milestone(n: Int): Pair<String, String>? = when (n) {
            10 -> L("That's 10 spots.") to L("They're all on your map.")
            25 -> L("That's 25 spots.") to L("They're all on your map.")
            50 -> L("That's 50 spots.") to L("They're all on your map.")
            100 -> L("That's 100 spots.") to L("They're all on your map.")
            250 -> L("That's 250 spots.") to L("They're all on your map.")
            else -> null
        }
        private fun favourite(e: Experience) = when (e) { Experience.Restaurant -> L("Your new favourite restaurant."); Experience.Coffee -> L("Your new favourite café."); Experience.Bar -> L("Your new favourite bar.") }
        private fun top(n: Int, e: Experience) = when (e) {
            Experience.Restaurant -> L("Straight to the top of your %lld restaurants.", n); Experience.Coffee -> L("Straight to the top of your %lld cafés.", n); Experience.Bar -> L("Straight to the top of your %lld bars.", n)
        }
        private fun outOf(n: Int, e: Experience) = when (e) {
            Experience.Restaurant -> L("Out of your %lld restaurants.", n); Experience.Coffee -> L("Out of your %lld cafés.", n); Experience.Bar -> L("Out of your %lld bars.", n)
        }
        private fun round(n: Int) = when (n) {
            3 -> L("Your third visit."); 4 -> L("Your fourth visit."); 5 -> L("Your fifth visit."); 6 -> L("Your sixth visit."); 7 -> L("Your seventh visit."); 8 -> L("Your eighth visit.")
            9 -> L("Your ninth visit."); 10 -> L("Your tenth visit."); else -> L("Visit number %lld.", n)
        }
        /** "A late one with Anousha.", "Dinner with Maya and Dev.", or "Your visit is logged." */
        fun night(f: Facts): String {
            val e = f.experience
            val phrase = when {
                f.moment == "Late night" -> L("A late one")
                f.moment == "Evening" && e == Experience.Bar -> L("Evening drinks")
                f.moment == "Evening" -> L("An evening coffee")
                f.moment == "Afternoon" && e == Experience.Restaurant -> L("A late lunch")
                f.moment == "Afternoon" && e == Experience.Coffee -> L("Afternoon coffee")
                f.moment == "Afternoon" && e == Experience.Bar -> L("Afternoon drinks")
                f.moment == "Midday" && e == Experience.Bar -> L("Midday drinks")
                f.moment == "Midday" -> L("A midday coffee")
                f.moment == "Morning" && e == Experience.Bar -> L("A morning one")
                f.moment == "Morning" -> L("Morning coffee")
                f.moment == "Early morning" && e == Experience.Bar -> L("An early one")
                f.moment == "Early morning" -> L("An early coffee")
                f.moment.isNotEmpty() -> loc(f.moment)
                else -> if (e == Experience.Bar) L("Drinks") else if (e == Experience.Coffee) L("Coffee") else L("A good feed")
            }
            val names = f.with.map { FirstName.of(it) }.filter { it.isNotEmpty() }
            return when (names.size) {
                0 -> if ("Date night" in f.vibes) L("Your date night is logged.") else L("Your visit is logged.")
                1 -> L("%@ with %@.", phrase, names[0])
                2 -> L("%@ with %@ and %@.", phrase, names[0], names[1])
                else -> L("%@ with %@ and %lld others.", phrase, names[0], names.size - 1)
            }
        }
    }
}

object Milestone {
    fun line(spots: Int): String? = when (spots) {
        10 -> L("You've logged 10 spots."); 25 -> L("You've logged 25 spots.")
        50 -> L("You've logged 50 spots."); 100 -> L("You've logged 100 spots.")
        250 -> L("You've logged 250 spots."); else -> null
    }
}

/** "Your favourite of 3 restaurants in Singapore", "Second of your 5 restaurants in Singapore". */
object RankLine {
    fun make(e: Experience, pos: Int, n: Int, country: String?): String {
        val s = if (pos == 0) when (e) {
            Experience.Restaurant -> L("Your favourite of %lld restaurants", n); Experience.Coffee -> L("Your favourite of %lld cafés", n); Experience.Bar -> L("Your favourite of %lld bars", n)
        } else {
            val place = ordinal(pos + 1)
            when (e) { Experience.Restaurant -> L("%@ of your %lld restaurants", place, n); Experience.Coffee -> L("%@ of your %lld cafés", place, n); Experience.Bar -> L("%@ of your %lld bars", place, n) }
        }
        return s.inCountry(country)
    }
    private fun ordinal(n: Int): String = when (n) {
        2 -> L("Second"); 3 -> L("Third"); 4 -> L("Fourth"); 5 -> L("Fifth")
        else -> if (L10n.language.startsWith("en")) "$n" + when { n % 100 in 11..13 -> "th"; n % 10 == 1 -> "st"; n % 10 == 2 -> "nd"; n % 10 == 3 -> "rd"; else -> "th" } else "$n."
    }
}

// MARK: The moment (LogMoment.swift)

private enum class Stage { Start, Card, Badge, Words, Numbers, Done }

private class Entry(val id: String, val label: String = "", val kind: Kind, val value: String = "") { enum class Kind { Value, Note, Covers, Photo } }
private class Stat(val id: String, val n: Int, val from: Int, val words: (Int) -> String)

/**
 * After you save: the visit, finished. The spot's own light behind, the news in a few words, then one cream card with the
 * picture, the verdict landing on it, and everything you put in. Three numbers it moved, one button, and Done.
 */
@Composable
fun MomentView(visit: Visit, result: LogResult, coming: Int = 0, onDone: () -> Unit) = SameInBothModes {
    val context = LocalContext.current
    val still = LocalReduceMotion.current
    val large = LocalDensity.current.fontScale >= 1.6f
    val short = LocalConfiguration.current.screenHeightDp < 700
    val screenH = LocalConfiguration.current.screenHeightDp
    val place = visit.place
    val e = place.experience
    val low = VibeWords.low(visit.rating)
    var stage by remember { mutableStateOf(Stage.Start) }
    var rows by remember { mutableIntStateOf(0) }
    var cover by remember { mutableStateOf<String?>(null) }
    var badgeAt by remember { mutableStateOf(Offset.Zero) }
    var fire by remember { mutableStateOf(false) }
    val wave = remember { Animatable(0f) }
    var waving by remember { mutableStateOf(false) }
    val dip = remember { Animatable(0f) }
    val scope = rememberCoroutineScope()
    // Whether this card ends with the screen that offers to ask by itself next time (LeaveAsk), decided once as it opens.
    val leaveAsk = remember { com.adityavaidya.chili.app.nudges.LeaveAsk.due }
    var asking by remember { mutableStateOf(false) }
    val done: () -> Unit = { if (leaveAsk && com.adityavaidya.chili.app.nudges.LeaveAsk.due) asking = true else onDone() }
    // Answered either way, it's Done: the question, this card and the form go together.
    FullCover(asking, onDone) { com.adityavaidya.chili.app.nudges.LeaveAskView(onClose = onDone) }

    // The visit's photos, and those that came in after it was logged.
    val files = visit.photoFiles + (Store.visits.firstOrNull { it.id == visit.id }?.photoFiles ?: emptyList()).filter { it !in visit.photoFiles }
    val shownFiles = cover?.let { c -> if (c in files) listOf(c) + files.filter { it != c } else files } ?: files

    // Worked out once, so nothing here changes while you look at it.
    val frozen = remember {
        val s = Store.standing(place, e)
        val c = Store.cityFor(place)
        val rs = if (result.compared) s else null
        s to MomentHeadline.make(MomentHeadline.Facts(visit.rating, result.firstTime, result.newOutlet, result.spotNumber, result.newArea, place.area, c.name,
            Store.spots(c), e, rs?.pos, rs?.list?.size ?: 0, rs?.country, Store.visits(place).count { it.id != visit.id } + 1, visit.moment, Store.companyNames(visit), visit.vibes))
    }
    val news = frozen.second
    // The line under the headline. A visit only you can see isn't told to tell everyone.
    val line = if (visit.isJustMe && news.kind == MomentHeadline.Kind.Night) L("This one's just for you.") else news.sub
    val ranking = frozen.first?.takeIf { result.compared && it.list.size >= 3 && news.kind != MomentHeadline.Kind.Favourite && news.kind != MomentHeadline.Kind.TopThree }
        ?.let { RankLine.make(e, it.pos, it.list.size, it.country) }

    // Only what was put in, in the order you'd tell it.
    val entries = buildList {
        val had = visit.orderItems.map { it.label }
        if (had.isNotEmpty()) add(Entry("had", L("You had"), Entry.Kind.Value, Outing.list(had)))
        else visit.answer("order")?.takeIf { it.isNotEmpty() }?.let { add(Entry("had", L("You had"), Entry.Kind.Value, it)) }
        // With company it's your part of the bill: who paid at the table is something else, and may not be said yet.
        visit.answer("cost")?.takeIf { it.isNotEmpty() }?.let { add(Entry("paid", if (Store.companyNames(visit).isEmpty()) L("You paid") else L("Your share"), Entry.Kind.Value, Money.shown(it, place.country))) }
        // The headline has already said who, when it could name them all.
        val came = Store.companyNames(visit)
        if (came.isNotEmpty() && !(news.kind == MomentHeadline.Kind.Night && came.size <= 2)) add(Entry("with", L("With"), Entry.Kind.Value, Outing.list(came)))
        if (visit.vibes.isNotEmpty()) add(Entry("was", L("It was"), Entry.Kind.Value, visit.vibes.joinToString(", ") { loc(it) }))
        val known = setOf("order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage")
        visit.answers.toSortedMap().forEach { (k, v) -> if (k !in known && v.isNotBlank()) add(Entry("a-$k", Experience.answerLabel(k), Entry.Kind.Value, loc(v))) }
        // A milestone that wasn't the headline (a bad night on spot 50) still gets its mention.
        if (result.firstTime && news.kind != MomentHeadline.Kind.Milestone) Milestone.line(result.spotNumber)?.let { add(Entry("milestone", kind = Entry.Kind.Note, value = it)) }
        ranking?.let { add(Entry("rank", kind = Entry.Kind.Note, value = it)) }
        result.ticked?.let { add(Entry("ticked", kind = Entry.Kind.Note, value = it)) }
        if (visit.note.isNotEmpty()) add(Entry("note", kind = Entry.Kind.Note, value = "\u201C${visit.note}\u201D"))
        if (shownFiles.size > 1) add(Entry("covers", kind = Entry.Kind.Covers))
        // Only while one is still coming in.
        if (coming > 0 && shownFiles.isEmpty()) add(Entry("photo", L("Photo"), Entry.Kind.Photo))
    }
    val tight = short && !large && entries.size >= 3

    // Always good news, and never the same number twice.
    val stats = remember {
        val c = Store.cityFor(place); val new = if (result.firstTime) 1 else 0
        val inCity = Store.spots(c); val here = Store.visits(place).count { it.id != visit.id } + 1
        val areas = Store.stamps.size; val kinds = Store.visits.filter { it.place.experience == e }.map { Outlet.key(it.place) }.toSet().size
        val all = Stat("all", result.spotNumber, result.spotNumber - new) { L("%lld spots so far", it) }
        val city = Stat("city", inCity, inCity - new) { L("%lld in %@", it, locCity(c.name)) }
        val times = Stat("here", here, here - 1) { L("%lld times here", it) }
        val area = Stat("areas", areas, areas - if (result.newArea) 1 else 0) { L("%lld areas", it) }
        val kind = Stat("kind", kinds, kinds - new) { n -> when (e) { Experience.Restaurant -> L("%lld restaurants tried", n); Experience.Coffee -> L("%lld cafés tried", n); Experience.Bar -> L("%lld bars tried", n) } }
        val out = mutableListOf(all)
        if (c.name.isNotEmpty() && (inCity != all.n || all.n < 3)) out += city
        val more = if (here >= 3) listOf(times, area, kind) else if (result.newArea || areas >= kinds) listOf(area, kind) else listOf(kind, area)
        for (s in more) if (out.size < 3 && s.n > 0) out += s
        out.toList()
    }

    // How each verdict comes down.
    val landFrom = when (visit.rating) { Rating.Obsessed -> 2.4f; Rating.GoBack -> 1.8f; Rating.Solid -> 1.5f; Rating.Meh -> 1f; Rating.Never -> 1.12f }
    val landDrop = when (visit.rating) { Rating.Obsessed -> -30f; Rating.GoBack -> -20f; Rating.Solid -> -14f; Rating.Meh -> -28f; Rating.Never -> 0f }
    val landDip = when (visit.rating) { Rating.Obsessed -> 9f; Rating.GoBack -> 4f; Rating.Solid -> 2f; else -> 0f }
    val landSpec: androidx.compose.animation.core.FiniteAnimationSpec<Float> = when (visit.rating) {
        Rating.Obsessed -> Weight.swiftSpring(0.24f, 0.62f); Rating.GoBack -> Weight.swiftSpring(0.28f, 0.72f); Rating.Solid -> Weight.swiftSpring(0.3f, 0.8f)
        Rating.Meh -> tween(220, easing = Weight.EaseInSwift); Rating.Never -> tween(140, easing = Weight.EaseOutSwift)
    }
    // Only the rare ones: your first spot ever, the first in a new city, a milestone, the year's goal. Never on a low verdict.
    val rare = !low && result.firstTime && (result.spotNumber == 1 || news.kind == MomentHeadline.Kind.Milestone || news.kind == MomentHeadline.Kind.City || MomentParts.reachedGoal(visit))

    LaunchedEffect(Unit) {
        Store.holdUndo()
        if (still) { stage = Stage.Done; rows = entries.size; Haptics.landed(context, visit.rating.raw); return@LaunchedEffect }
        // Once the screen itself has finished sliding up, so the card's rise is seen.
        delay(420); stage = Stage.Card
        delay(520); stage = Stage.Badge
        delay(if (visit.rating == Rating.Meh) 200 else 110)
        Haptics.landed(context, visit.rating.raw)
        if (landDip > 0) scope.launch { dip.animateTo(landDip, tween(90, easing = Weight.EaseOutSwift)); dip.animateTo(0f, Weight.swiftSpring(0.42f, 0.55f)) }
        if (rare) fire = true
        if (visit.rating == Rating.Obsessed && !rare) scope.launch { waving = true; wave.animateTo(1f, tween(1100, easing = Weight.EaseOutSwift)); waving = false }
        delay(260); stage = Stage.Words
        for (i in 0 until min(entries.size, 6)) { delay(80); rows = i + 1 }
        rows = maxOf(rows, entries.size)
        stage = Stage.Numbers
        delay(240); stage = Stage.Done
    }
    DisposableEffect(Unit) { onDispose { Store.releaseUndo() } }

    val ink = Ember.paper
    Box(Modifier.fillMaxSize().background(e.deep)) {
        // MARK: Behind it all
        Box(Modifier.fillMaxSize()) {
            KindLight(e, words = androidx.compose.ui.geometry.Rect(0f, 0.05f, 1f, 0.3f))
            if (waving) Canvas(Modifier.fillMaxSize()) {
                val r = 300f * Ember.density * (0.2f + wave.value * 2.6f)
                drawCircle(Brush.radialGradient(listOf(Color.Transparent, Ember.glow.copy(alpha = 0.7f), Color.Transparent), badgeAt, r), r, badgeAt, alpha = 1 - wave.value)
            }
            if (fire) VerdictBurst(badgeAt)
            if (visit.rating == Rating.Never) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = if (stage >= Stage.Badge) 0.2f else 0f)))
        }
        Column(Modifier.fillMaxSize()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp)) {
                // MARK: Words
                Row(Modifier.fillMaxWidth().padding(bottom = 16.dp).alpha(0.9f), verticalAlignment = Alignment.CenterVertically) {
                    Row(Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(sf("checkmark"), null, tint = ink, modifier = Modifier.size(12.dp)); Text(L("Logged"), style = Typo.subheadline, color = ink)
                    }
                    Spacer(Modifier.weight(1f).widthIn(min = 16.dp))
                    Text(whenLine(visit), style = Typo.subheadline, color = ink)
                }
                Column(Modifier.alpha(if (stage >= Stage.Words) 1f else 0f)) {
                    com.adityavaidya.chili.kit.PosterText(news.title, if (short) TypoStep.Title else TypoStep.Large, Modifier.semantics { heading() }, color = ink)
                    if (!tight || line != visit.rating.line) Text(line, style = Typo.body.copy(lineBreak = LineBreak.Heading), color = ink.copy(alpha = 0.92f), modifier = Modifier.padding(top = 8.dp))
                }
                // MARK: The card: solid from its first frame, it comes up from below the screen.
                val rise by animateFloatAsState(if (stage >= Stage.Card) 0f else screenH.toFloat(), Weight.swiftSpring(0.7f, 0.84f), label = "rise")
                val artH = if (short) 168.dp else 190.dp
                Box(Modifier.padding(top = 16.dp).graphicsLayer { translationY = (rise + dip.value) * density }) {
                    CompositionLocalProvider(LocalDark provides false) {
                        Column(Modifier.fillMaxWidth().clip(corner(Corner.hero)).background(Ember.paper)) {
                            Box(Modifier.padding(8.dp).fillMaxWidth().height(artH).clip(corner(Corner.hero - 8)).semantics(mergeDescendants = true) { contentDescription = place.name }) {
                                val own = shownFiles.firstOrNull()
                                if (own != null) MediaPicture(MediaItem(own, MediaItem.Kind.Photo, file = own), Modifier.fillMaxSize(), maxSide = 1200)
                                else PlaceThumb(place, Modifier.fillMaxSize(), side = 600.dp, cornerRadius = Corner.hero - 8, hero = true, words = 0.45f)
                                Box(Modifier.matchParentSize().background(Brush.verticalGradient(0.45f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.55f))))
                                Column(Modifier.align(Alignment.BottomStart).padding(start = 16.dp, end = 88.dp, bottom = 14.dp)) {
                                    Text(place.name, style = TypoStep.Title.style, color = Ember.paper, maxLines = 2)
                                    Text(kindLine(place), style = Typo.secondary, color = Color.White.copy(alpha = 0.85f), maxLines = 2)
                                }
                            }
                            Column(Modifier.padding(horizontal = 20.dp).padding(bottom = 8.dp)) {
                                Text(visit.rating.word, style = TypoStep.Section.style, color = Ember.ink, modifier = Modifier.padding(end = 88.dp, top = 8.dp, bottom = 12.dp))
                                entries.forEachIndexed { i, en ->
                                    Column(Modifier.alpha(if (rows > i) 1f else 0f)) { Hairline(); EntryRow(en, shownFiles, cover ?: files.firstOrNull(), large) { f -> cover = f; Store.setCover(f, visit.id) } }
                                }
                            }
                        }
                        // The verdict, landing on the corner of the picture.
                        val badgeScale by animateFloatAsState(if (stage >= Stage.Badge) 1f else landFrom, landSpec, label = "badge")
                        val badgeDrop by animateFloatAsState(if (stage >= Stage.Badge) 0f else landDrop, landSpec, label = "drop")
                        Box(Modifier.align(Alignment.TopEnd).padding(end = 16.dp).offset(y = artH + 8.dp - 36.dp)
                            .graphicsLayer { scaleX = badgeScale; scaleY = badgeScale; translationY = badgeDrop * density; alpha = if (stage >= Stage.Badge) 1f else 0f }
                            .onGloballyPositioned { val b = it.boundsInRoot(); badgeAt = b.center }
                            .background(Ember.paper, CircleShape).padding(4.dp)) { RatingMark(visit.rating, 64.dp) }
                    }
                }
                // MARK: Numbers
                Column(Modifier.alpha(if (stage >= Stage.Numbers) 1f else 0f)) {
                    Numbers(stats, stage >= Stage.Numbers, large, Modifier.padding(top = if (tight) 12.dp else 20.dp))
                    // A new place this year, with a goal set: "Spot 9 of 27", or the goal itself.
                    if (result.firstTime) Box(Modifier.padding(top = 20.dp)) { MomentParts.yearGoal(visit, stage >= Stage.Done) }
                }
                Spacer(Modifier.height(24.dp))
            }
            // MARK: Buttons
            val foot = if (visit.rating == Rating.Never) androidx.compose.ui.graphics.lerp(e.deep, Color.Black, 0.2f) else e.deep
            Column(Modifier.fillMaxWidth().alpha(if (stage >= Stage.Done) 1f else 0f)
                .background(Brush.verticalGradient(0f to foot.copy(alpha = 0f), 0.1f to foot.copy(alpha = 0.85f), 0.2f to foot))
                .padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = if (short) 12.dp else 4.dp).navigationBarsPadding(),
                verticalArrangement = Arrangement.spacedBy(4.dp)) {
                val main = @Composable { t: String, m: Modifier, act: () -> Unit ->
                    Text(t, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = e.deep, textAlign = TextAlign.Center,
                        modifier = m.heightIn(min = 54.dp).clip(CircleShape).background(Ember.paper, CircleShape).pressable { act() }.wrapContentHeight())
                }
                // Just me: nothing here asks you to show it to anyone.
                if (visit.isJustMe) main(L("Done"), Modifier.fillMaxWidth()) { done() }
                else {
                    // It talks about friends, so never after a visit you kept to yourself.
                    // Not when Done leads to the screen that asks for alerts and location together: never both.
                    if (!leaveAsk) MomentParts.nudgeAsk()
                    val share = if (low) (if (Store.friends.isEmpty()) L("Share it") else L("Share with friends")) else L("Share your card")
                    val done = @Composable { m: Modifier -> Text(L("Done"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = ink, textAlign = TextAlign.Center,
                        modifier = m.heightIn(min = 50.dp).pressable { done() }.wrapContentHeight()) }
                    // Side by side on a short phone, which leaves the card a whole button's height.
                    if (short && !large) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                        main(share, Modifier.weight(1f)) { MomentParts.share(place, visit.copy(photoFiles = shownFiles)) }; done(Modifier.width(96.dp))
                    } else { main(share, Modifier.fillMaxWidth()) { MomentParts.share(place, visit.copy(photoFiles = shownFiles)) }; done(Modifier.fillMaxWidth()) }
                }
            }
        }
    }
}


private fun kindLine(p: Place) = listOfNotNull(loc(p.experience.single), p.realCuisine?.let(::loc)?.takeIf { it != loc(p.experience.single) }, (p.areaName ?: p.area).ifEmpty { null }).joinToString(" · ")

/** "Monday dinner", or the date when it was more than a week ago. */
private fun whenLine(v: Visit): String {
    val recent = Duration.between(v.visitDate, Instant.now()).toHours() < 6 * 24
    val lang = Locale.forLanguageTag(L10n.language)
    val day = v.visitDate.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern(if (recent) "EEEE" else "d MMMM", lang))
    val m = loc(v.moment).lowercase()
    return if (m.isEmpty()) day else L("moment.when", day, m)
}

@Composable
private fun EntryRow(e: Entry, files: List<String>, cover: String?, large: Boolean, pick: (String) -> Unit) {
    when (e.kind) {
        Entry.Kind.Value -> Pair(e.label, large) { Text(e.value, style = Typo.body, color = Ember.ink, textAlign = if (large) TextAlign.Start else TextAlign.End) }
        Entry.Kind.Note -> Text(e.value, style = Typo.body, color = Ember.ink, modifier = Modifier.padding(vertical = 12.dp))
        Entry.Kind.Photo -> Pair(e.label, large) { CircularProgressIndicator(Modifier.size(18.dp).semantics { contentDescription = L("Loading") }, color = Ember.ink2, strokeWidth = 2.dp) }
        Entry.Kind.Covers -> Column(Modifier.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            // Several photos: tap the one that leads.
            Text(L("Pick the cover"), style = Typo.body, color = Ember.ink2)
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                files.forEachIndexed { i, f ->
                    val on = f == cover
                    Box(Modifier.size(56.dp).clip(corner(Corner.small)).alpha(if (on) 1f else 0.75f).pressable { pick(f) }
                        .semantics { contentDescription = L("Photo %lld", i + 1) }) {
                        MediaPicture(MediaItem(f, MediaItem.Kind.Photo, file = f), Modifier.fillMaxSize(), maxSide = 200)
                        if (on) Box(Modifier.matchParentSize().border(3.dp, Ember.ink, corner(Corner.small)))
                    }
                }
            }
        }
    }
}

@Composable
private fun Pair(label: String, large: Boolean, value: @Composable () -> Unit) {
    if (large) Column(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(label, style = Typo.body, color = Ember.ink2); value()
    } else Row(Modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(24.dp), verticalAlignment = Alignment.Top) {
        Text(label, style = Typo.body, color = Ember.ink2)
        Box(Modifier.weight(1f), contentAlignment = Alignment.TopEnd) { value() }
    }
}

/** Equal columns across exactly the card's width, everything centred, a hairline on each boundary. Each counts up once. */
@Composable
private fun Numbers(list: List<Stat>, go: Boolean, large: Boolean, modifier: Modifier) {
    val ink = Ember.paper
    val one: @Composable (Stat, Modifier) -> Unit = { s, m ->
        val n = if (go) s.n else s.from
        Column(m.semantics(mergeDescendants = true) { contentDescription = s.words(s.n) }, horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            AnimatedContent(n, transitionSpec = { (fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade())) }, label = "n") { v ->
                FitText("$v", TypoStep.Large.style, color = ink, minScale = 0.6f)
            }
            // "7 in Washington, D.C." without its number.
            val words = s.words(s.n).let { w -> listOf(String.format(Locale.getDefault(), "%,d", s.n), "${s.n}").firstOrNull { w.contains(it) }?.let { w.replaceFirst(it, "") } ?: w }.trim()
            Text(words, style = Typo.subheadline, color = ink.copy(alpha = 0.9f), textAlign = TextAlign.Center)
        }
    }
    if (large) Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(24.dp), horizontalAlignment = Alignment.CenterHorizontally) { list.forEach { one(it, Modifier) } }
    else Row(modifier.fillMaxWidth().height(IntrinsicSize.Min)) {
        list.forEachIndexed { i, s ->
            if (i > 0) Box(Modifier.width(1.dp).fillMaxHeight().background(ink.copy(alpha = 0.25f)))
            one(s, Modifier.weight(1f).padding(horizontal = 8.dp))
        }
    }
}

/**
 * One large burst from the verdict, for the rare ones: cream, honey and chili sparks that shoot out behind the card,
 * slow down, sink a little and go out. Drawn, so it's always centred on the verdict and never runs on.
 */
@Composable
fun VerdictBurst(from: Offset) {
    val t = remember { Animatable(0f) }
    LaunchedEffect(Unit) { t.animateTo(1f, tween(2000, easing = LinearEasing)) }
    val sparks = remember {
        val g = java.util.Random(7)
        fun r(a: Double, b: Double) = a + g.nextDouble() * (b - a)
        (0 until 150).map { i -> floatArrayOf(((i + r(-0.4, 0.4)) / 150 * 2 * Math.PI).toFloat(), r(260.0, 620.0).toFloat(), r(2.5, 5.0).toFloat(), r(0.65, 1.0).toFloat(), (i % 5).toFloat()) }
    }
    val colours = listOf(Ember.paper, Color(0xFFF2A93B), Ember.paper, Color(0xFFFF7A5C), Color(0xFFFFD9A0))
    if (t.value >= 1f) return
    Canvas(Modifier.fillMaxSize()) {
        val pt = Ember.density
        val now = t.value
        for (s in sparks) {
            val p = min(1f, now / s[3])
            if (p >= 1f) continue
            fun at(q: Float): Offset { val d = s[1] * (1 - (1 - q).pow(3)); return Offset(from.x + cos(s[0]) * d * pt, from.y + (sin(s[0]) * d + 70 * q * q) * pt) }
            val a = at(maxOf(0f, p - 0.05f)); val b = at(p)
            // Out before it reaches the clock.
            val clear = ((b.y / pt - 70) / 90).coerceIn(0f, 1f)
            val alpha = (if (p < 0.6f) 0.95f else 0.95f * (1 - p) / 0.4f) * clear
            drawLine(colours[s[4].toInt()], a, b, strokeWidth = s[2] * (1 - p * 0.5f) * pt, cap = StrokeCap.Round, alpha = alpha)
        }
    }
}
