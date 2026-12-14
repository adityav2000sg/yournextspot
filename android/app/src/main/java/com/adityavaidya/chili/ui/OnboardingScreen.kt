package com.adityavaidya.chili.ui

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.ContentPaste
import androidx.compose.material.icons.filled.HowToReg
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Tag
import androidx.compose.material.icons.outlined.Share
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.data.CalendarFinds
import com.adityavaidya.chili.data.ContactFinds
import com.adityavaidya.chili.data.ContactMatch
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.PastedList
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.PlaceSearch
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityKey
import com.adityavaidya.chili.data.cityName
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.util.TimeZone

// Onboarding, in Ember: seven beats, the magic first, questions never. A port of the iPhone's OnboardingView.
//   1 hook (an ember map with spots igniting)   2 bring them in (calendar, a pasted list, name a few)
//   3 rate (the heat slider)   4 which one wins?   5 reveal (counts, eating type, the metal card, your top three)
//   6 your people   7 keep it safe (sign in or later; the camera pulls back into Home's map)

enum class OnboardStep { Welcome, Bring, Rate, Rank, Reveal, Friends, Save }

/** A spot brought in during onboarding: from a calendar booking (with its date), a pasted list or a search. */
data class OnboardFind(val id: String, val place: PlaceDto, val date: LocalDate = LocalDate.now(), val logged: Boolean = false)

private val Margin = 20.dp

@Composable
fun OnboardingScreen(invite: String?, startStep: String? = null, onFinish: () -> Unit) {
    val store = ChiliApp.store
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val signedIn by store.signedIn.collectAsState()
    var step by remember { mutableStateOf(OnboardStep.entries.firstOrNull { it.name.equals(startStep, true) } ?: OnboardStep.Welcome) }
    val history = remember { mutableStateListOf<OnboardStep>() }
    val found = remember { mutableStateListOf<OnboardFind>() }
    var podium by remember { mutableStateOf<List<PlaceDto>>(emptyList()) }
    val ratings = remember { mutableStateMapOf<String, Verdict>() }
    val committed = remember { HashSet<String>() }
    var mapped by remember { mutableStateOf<List<PlaceDto>>(emptyList()) }
    var signIn by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    val wasSignedIn = remember { signedIn }

    // One entry per place, the ones you've been to most first.
    val places: List<PlaceDto> = run {
        val count = HashMap<String, Int>(); val first = LinkedHashMap<String, PlaceDto>()
        found.forEach { f -> count[f.place.key] = (count[f.place.key] ?: 0) + 1; first.getOrPut(f.place.key) { f.place } }
        first.keys.withIndex().sortedWith(compareByDescending<IndexedValue<String>> { count[it.value] }.thenBy { it.index }).map { first[it.value]!! }
    }

    fun finish() { store.finishOnboarding(); onFinish() }
    fun leave() {
        if (leaving) return
        leaving = true
        scope.launch { delay(if (store.demo) 0 else 1100); finish() }
    }
    fun go(next: OnboardStep) { history.add(step); step = next; view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK) }
    fun back() {
        if (step == OnboardStep.Reveal) return
        val prev = history.removeLastOrNull() ?: OnboardStep.entries.getOrNull(step.ordinal - 1) ?: return
        step = if (prev == OnboardStep.Reveal) OnboardStep.Friends else prev
    }

    // What you brought in goes on your map. The ones you rated keep your verdicts; the rest Solid (you went, it was fine).
    fun commit() {
        val rankedNext = HashMap<Experience, Int>()
        val placedRank = HashSet<String>()
        val onPod = { f: OnboardFind -> podium.any { it.key == f.place.key } }
        val ordered = found.filterNot(onPod) + found.filter(onPod).sortedBy { f -> podium.indexOfFirst { it.key == f.place.key } }
        for (f in ordered) {
            if (f.logged || !committed.add(f.id)) continue
            val on = onPod(f)
            val r = ratings[f.place.key] ?: if (on) Verdict.GoBack else Verdict.Solid
            var position: Int? = null
            if (on && placedRank.add(f.place.key)) {
                position = rankedNext[f.place.kind] ?: 0
                rankedNext[f.place.kind] = position + 1
            }
            store.log(VisitDto(clientKey = Store.newKey(), place = f.place, visitDate = Store.isoDay(f.date), verdict = r.value), position)
        }
        mapped = places
        mapped.filter { it.cityName.isNotEmpty() }.groupBy { it.cityKey }.maxByOrNull { it.value.size }?.key?.let(store::setCity)
    }

    // Screenshots: fill in what the earlier steps would have produced.
    LaunchedEffect(Unit) {
        if (!store.demo || step == OnboardStep.Welcome) return@LaunchedEffect
        val mine = store.visits.value.map { it.place }.filter { it.cityName == "Singapore" }.distinctBy { it.key }
        found.addAll(mine.take(if (step == OnboardStep.Bring) 9 else 6).map { OnboardFind(it.key, it, logged = true) })
        if (step.ordinal > OnboardStep.Rank.ordinal) {
            val ps = found.map { it.place }.distinctBy { it.key }
            podium = ps.take(3); mapped = ps
        }
    }
    LaunchedEffect(signedIn) {
        if (!signedIn || wasSignedIn) return@LaunchedEffect
        signIn = false
        // From the last step, or "I already have an account" on the first: your map comes back from the account.
        if (step == OnboardStep.Save) leave() else if (step == OnboardStep.Welcome) finish()
    }
    BackHandler(enabled = step != OnboardStep.Welcome && step != OnboardStep.Reveal) { back() }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize()) {
            if (step != OnboardStep.Welcome && step != OnboardStep.Save) TopBar(step) { back() }
            AnimatedContent(step, transitionSpec = { fadeIn(tween(350)) togetherWith fadeOut(tween(350)) }, label = "onboard", modifier = Modifier.weight(1f)) { s ->
                when (s) {
                    OnboardStep.Welcome -> HookStep(invite, start = { go(OnboardStep.Bring) }, signIn = { signIn = true })
                    OnboardStep.Bring -> BringStep(found, places) { if (places.isEmpty()) go(OnboardStep.Friends) else go(OnboardStep.Rate) }
                    OnboardStep.Rate -> RateStep(places.take(3), ratings) {
                        if (places.size > 1) go(OnboardStep.Rank) else { podium = places.take(1); commit(); go(OnboardStep.Reveal) }
                    }
                    OnboardStep.Rank -> RankStep(places.take(3)) { podium = it; commit(); go(OnboardStep.Reveal) }
                    OnboardStep.Reveal -> RevealStep(mapped, podium) { go(OnboardStep.Friends) }
                    OnboardStep.Friends -> FriendsStep(invite, next = { go(OnboardStep.Save) }, signIn = { signIn = true })
                    OnboardStep.Save -> SaveStep(mapped.size, mapped.ifEmpty { store.visits.value.map { it.place }.distinctBy { it.key } }, leaving, signedIn) { leave() }
                }
            }
        }
        if (signIn) SignInSheet { signIn = false }
    }
}

@Composable
private fun TopBar(step: OnboardStep, back: () -> Unit) {
    val p by animateFloatAsState(step.ordinal.toFloat() / (OnboardStep.entries.size - 1), tween(400), label = "progress")
    Row(Modifier.statusBarsPadding().padding(horizontal = Margin).padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        // The passport is built by then: going back would log the same spots twice.
        Box(Modifier.alpha(if (step == OnboardStep.Reveal) 0f else 1f)) {
            IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back") { if (step != OnboardStep.Reveal) back() }
        }
        BoxWithConstraints(Modifier.weight(1f).height(6.dp)) {
            Box(Modifier.fillMaxSize().clip(CircleShape).background(E.ink.copy(alpha = 0.12f)))
            Box(
                Modifier.width(maxOf(10.dp, maxWidth * p)).fillMaxHeight6()
                    .shadow(6.dp, CircleShape, ambientColor = Ember.glow.copy(alpha = 0.6f), spotColor = Ember.glow.copy(alpha = 0.6f))
                    .clip(CircleShape).background(Ember.fill)
            )
        }
        Spacer(Modifier.size(40.dp))
    }
}

private fun Modifier.fillMaxHeight6() = this.height(6.dp)

// ---------- Layout shared by the steps ----------

@Composable
private fun StepScaffold(kicker: String?, title: String, text: String, content: @Composable ColumnScope.() -> Unit, footer: @Composable ColumnScope.() -> Unit) {
    Column(Modifier.fillMaxSize()) {
        Column(
            Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Margin).padding(top = 20.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            Column(Modifier.padding(horizontal = 4.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                if (kicker != null) Kicker(kicker)
                Text(title, style = display(36f, -1f), color = E.ink)
                Text(text, style = Typo.body, color = E.ink2)
            }
            content()
        }
        Column(Modifier.navigationBarsPadding().padding(horizontal = Margin).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) { footer() }
    }
}

/** The main button on a step. When it can't be used yet it turns into a quiet glass placeholder. */
@Composable
private fun StepButton(title: String, enabled: Boolean, onClick: () -> Unit) {
    if (enabled) EmberButton(title, wide = true, onClick = onClick)
    else Box(Modifier.fillMaxWidth().heightIn(min = 52.dp).glass(CircleShape, shadow = false), contentAlignment = Alignment.Center) {
        Text(title, style = Typo.headline, color = E.ink3)
    }
}

@Composable
private fun LinkRow(title: String, onClick: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), contentAlignment = Alignment.Center) { TextLink(title, onClick = onClick) }
}

/** The soft ember glow behind a hero (the iPhone's .aura). */
private fun Modifier.aura(strength: Float, diameter: Dp): Modifier = this.drawBehind {
    val r = diameter.toPx() / 2
    drawCircle(
        Brush.radialGradient(listOf(Ember.glow.copy(alpha = strength), Ember.glow.copy(alpha = strength * 0.3f), Color.Transparent), center = Offset(this.size.width / 2, this.size.height * 0.15f), radius = r),
        radius = r, center = Offset(this.size.width / 2, this.size.height * 0.15f),
    )
}

// ---------- 1. The hook ----------

private data class HookSpot(val name: String, val lat: Double, val lng: Double, val e: Experience, val r: Verdict)

private val hookSpots: List<HookSpot> = run {
    val tz = TimeZone.getDefault().id
    if (tz.startsWith("Asia/") || tz.startsWith("Australia/")) listOf(
        HookSpot("Burnt Ends", 1.3053, 103.8103, Experience.Restaurant, Verdict.Obsessed),
        HookSpot("Atlas", 1.3005, 103.8590, Experience.Bar, Verdict.Obsessed),
        HookSpot("Tiong Bahru Bakery", 1.2840, 103.8326, Experience.Coffee, Verdict.GoBack),
        HookSpot("Jigger & Pony", 1.2770, 103.8460, Experience.Bar, Verdict.GoBack),
        HookSpot("Labyrinth", 1.2897, 103.8555, Experience.Restaurant, Verdict.Obsessed),
        HookSpot("Common Man", 1.2905, 103.8380, Experience.Coffee, Verdict.Solid),
    ) else listOf(
        HookSpot("Kiln", 51.5126, -0.1357, Experience.Restaurant, Verdict.Obsessed),
        HookSpot("Bar Termini", 51.5140, -0.1316, Experience.Bar, Verdict.Obsessed),
        HookSpot("Monmouth", 51.5055, -0.0910, Experience.Coffee, Verdict.GoBack),
        HookSpot("Prufrock", 51.5197, -0.1095, Experience.Coffee, Verdict.Obsessed),
        HookSpot("Satan's Whiskers", 51.5303, -0.0556, Experience.Bar, Verdict.GoBack),
        HookSpot("Brat", 51.5246, -0.0769, Experience.Restaurant, Verdict.Obsessed),
        HookSpot("St. JOHN", 51.5203, -0.1016, Experience.Restaurant, Verdict.GoBack),
    )
}

@Composable
private fun HookStep(invite: String?, start: () -> Unit, signIn: () -> Unit) {
    // The hook is a poster: night in both modes.
    CompositionLocalProvider(LocalEmber provides Ember.Night) {
        val store = ChiliApp.store
        var focus by remember { mutableIntStateOf(0) }
        var inviter by remember { mutableStateOf<String?>(null) }
        LaunchedEffect(invite) {
            val code = invite?.substringBefore("?")?.substringAfterLast("/invite/")?.takeIf { it.isNotBlank() } ?: return@LaunchedEffect
            inviter = store.inviterName(code)
        }
        LaunchedEffect(Unit) {
            if (store.demo) return@LaunchedEffect
            // The pins light first, then the verdicts start.
            delay(3600)
            while (true) { delay(2600); focus++ }
        }
        Box(Modifier.fillMaxSize().background(E.char)) {
            IgnitingMap(focus % hookSpots.size, Modifier.fillMaxSize())
            // Night falls from the top and pools under the words; an ember glow sits behind the card.
            Box(
                Modifier.fillMaxSize().drawBehind {
                    drawRect(Brush.radialGradient(listOf(Ember.glow.copy(alpha = 0.18f), Color.Transparent), center = Offset(size.width / 2, size.height * 0.62f), radius = 300 * density))
                    drawRect(Brush.verticalGradient(0f to Ember.Night.char.copy(alpha = 0.85f), 0.16f to Color.Transparent, 0.42f to Color.Transparent, 0.64f to Ember.Night.char.copy(alpha = 0.94f), 1f to Ember.Night.char))
                }
            )
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(horizontal = Margin + 4.dp).padding(bottom = 8.dp)) {
                Row(Modifier.padding(top = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(9.dp)) {
                    Image(painterResource(R.drawable.chili_logo), null, Modifier.size(28.dp).clip(RoundedCornerShape(8.dp)))
                    Text("Chili", style = display(20f), color = E.ink)
                }
                Spacer(Modifier.weight(1f).heightIn(min = 12.dp))
                Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    if (invite != null) {
                        Row(
                            Modifier.height(56.dp).glass(CircleShape).padding(start = 6.dp, end = 18.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            InviterFace(inviter, 44.dp)
                            Text("${inviter ?: "A friend"} saved you a seat", style = Typo.headline, color = E.ink)
                        }
                    }
                    Column {
                        FitText("Never forget", display(56f, -2f), color = E.ink, minScale = 0.8f)
                        FitText("a good spot.", display(56f, -2f).copy(brush = hot(true)), Modifier.offset(y = (-6).dp), minScale = 0.8f)
                    }
                    Text("The restaurants, cafés and bars you loved, ranked by you, in every city you've been.", style = Typo.body, color = E.ink2)
                    Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        EmberButton(if (invite == null) "Start my list" else "Join ${inviter ?: "them"}", height = 58.dp, wide = true, onClick = start)
                        LinkRow("I already have an account", signIn)
                    }
                }
            }
        }
    }
}

/** The friend who invited you: their initial in an ember circle. */
@Composable
fun InviterFace(name: String?, size: Dp = 48.dp) {
    Box(Modifier.size(size).emberFill(CircleShape, glow = false), contentAlignment = Alignment.Center) {
        Text((name ?: "").take(1).uppercase().ifEmpty { "+" }, style = Typo.sys(size.value * 0.42f, FontWeight.Bold), color = E.ink)
    }
}

/** A dark map of real spots, igniting one by one into ember pins, with a verdict hanging over the one in focus. */
@Composable
private fun IgnitingMap(focus: Int, modifier: Modifier) {
    val store = ChiliApp.store
    val view = LocalView.current
    val spots = hookSpots
    var lit by remember { mutableIntStateOf(if (store.demo) spots.size else 0) }
    LaunchedEffect(Unit) {
        if (store.demo) return@LaunchedEffect
        delay(500)
        for (i in 1..spots.size) { lit = i; view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK); delay(420) }
    }
    val lats = spots.map { it.lat }; val lngs = spots.map { it.lng }
    val region = remember {
        Region(
            (lats.max() + lats.min()) / 2 - (lats.max() - lats.min()) * 0.55, (lngs.max() + lngs.min()) / 2,
            maxOf(lats.max() - lats.min(), lngs.max() - lngs.min()) * 2.3,
        )
    }
    BoxWithConstraints(modifier) {
        val w = minOf(270.dp, maxWidth - 40.dp)
        val pins = spots.mapIndexed { i, s ->
            MapPin("s$i", s.lat, s.lng) {
                val on = i < lit
                val a by animateFloatAsState(if (on) 1f else 0f, spring(dampingRatio = 0.65f, stiffness = Spring.StiffnessLow), label = "lit")
                val f by animateFloatAsState(if (focus == i) 1f else 0f, tween(500), label = "focus")
                Box(Modifier.size(60.dp).alpha(a).scale(0.6f + 0.4f * a), contentAlignment = Alignment.Center) {
                    // The spot the card is talking about: a soft ring of heat around its pin.
                    Box(Modifier.size(54.dp).alpha(f).drawBehind { drawCircle(Brush.radialGradient(listOf(Ember.glow.copy(alpha = 0.45f), Color.Transparent))) })
                    Box(Modifier.size(34.dp).alpha(f).border(2.dp, Color(0xFFFF8E5E), CircleShape))
                    EmberPin(s.e, s.r, scale = 1.25f)
                }
            }
        } + if (focus < lit) listOf(
            MapPin("callout$focus", spots[focus].lat, spots[focus].lng, clamp = true, dy = (-66).dp) {
                val a = remember { Animatable(0f) }
                LaunchedEffect(Unit) { a.animateTo(1f, tween(500)) }
                Box(Modifier.width(w).alpha(a.value).scale(0.96f + 0.04f * a.value)) { VerdictCallout(spots[focus]) }
            }
        ) else emptyList()
        ChiliMap(region, Modifier.fillMaxSize(), palette = MapPalette.Ember, pins = pins)
    }
}

/** A spot and its verdict, in glass: the whole app in one glance. */
@Composable
private fun VerdictCallout(s: HookSpot) {
    Row(
        Modifier.fillMaxWidth()
            .shadow(26.dp, RoundedCornerShape(24.dp), ambientColor = Ember.glow.copy(alpha = 0.35f), spotColor = Ember.glow.copy(alpha = 0.35f))
            .glass(RoundedCornerShape(24.dp)).padding(start = 12.dp, end = 16.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        RatingMark(s.r, 44.dp)
        Column(Modifier.weight(1f)) {
            Text("${s.name} · ${s.e.single}", style = Typo.sys(13f, FontWeight.SemiBold), color = E.ink2, maxLines = 1)
            FitText(s.r.word, display(30f, -1f).copy(brush = hot(true)), minScale = 0.6f)
        }
    }
}

// ---------- 2. Bring your spots in ----------

private enum class BringMode { Choose, Calendar, Search }

@Composable
private fun BringStep(found: MutableList<OnboardFind>, places: List<PlaceDto>, next: () -> Unit) {
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    var mode by remember { mutableStateOf(BringMode.Choose) }
    var calendarOff by remember { mutableStateOf(false) }
    var scanning by remember { mutableStateOf(false) }
    var pasting by remember { mutableStateOf(false) }

    fun scan() {
        mode = BringMode.Calendar; calendarOff = false; scanning = true
        scope.launch {
            val got = CalendarFinds.scan(context, null)
            val have = found.map { it.id }.toSet()
            found.addAll(got.filter { "cal-" + it.id !in have }.map { OnboardFind("cal-" + it.id, it.place, it.date) })
            scanning = false
        }
    }
    val askCalendar = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok ->
        if (ok) scan() else { calendarOff = true; mode = BringMode.Choose }
    }
    val calendarLine = when {
        calendarOff -> "Calendar's off for Chili. Try a list, or name a few."
        scanning -> "Looking through your calendar."
        mode == BringMode.Calendar -> if (places.isEmpty()) "No bookings found. Try a list, or name a few." else "Done. The rest turn up on Home as we find them."
        else -> "Bookings you've made, found on your phone. Nothing leaves it."
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        Column(Modifier.padding(horizontal = Margin + 4.dp).padding(top = 18.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Kicker("Bring them in")
            Text(if (mode == BringMode.Search) "Name a few you love." else "Where are your spots now?", style = display(36f, -1f), color = E.ink)
            Text(
                if (mode == BringMode.Search) "Anywhere in the world. The first ones that come to mind are usually the right ones." else "Chili works out what's a restaurant, a café or a bar.",
                style = Typo.body, color = E.ink2,
            )
        }
        if (found.isNotEmpty()) {
            FindsMap(places, Modifier.padding(horizontal = Margin).padding(top = 16.dp).fillMaxWidth().height(if (mode == BringMode.Search) 150.dp else 210.dp))
        }
        if (mode == BringMode.Search) {
            SearchPanel(found, Modifier.weight(1f))
        } else {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Margin, vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                // Three glass doors, side by side: each one a way in.
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Door(Icons.Filled.CalendarMonth, "My calendar", scanning, Modifier.weight(1f)) {
                        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED) scan()
                        else askCalendar.launch(Manifest.permission.READ_CALENDAR)
                    }
                    Door(Icons.Filled.ContentPaste, "Paste a list", false, Modifier.weight(1f)) { pasting = true }
                    Door(Icons.Filled.Search, "Name a few", false, Modifier.weight(1f)) { mode = BringMode.Search }
                }
                Text(calendarLine, style = Typo.sys(14f), color = E.ink2, modifier = Modifier.padding(horizontal = 4.dp))
            }
        }
        Column(Modifier.navigationBarsPadding().padding(horizontal = Margin).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            StepButton(if (places.isEmpty()) "Bring in at least one" else "Put ${places.size} on my map", places.isNotEmpty()) {
                view.performHapticFeedback(HapticFeedbackConstants.CONFIRM); next()
            }
            LinkRow(if (mode == BringMode.Search) "Other ways to bring them in" else "Skip for now") {
                if (mode == BringMode.Search) mode = BringMode.Choose else next()
            }
        }
    }
    if (pasting) PasteSheet(onDismiss = { pasting = false }) { ps ->
        val have = found.map { it.place.key }.toSet()
        found.addAll(ps.filter { it.key !in have }.map { OnboardFind("imp-" + it.key, it) })
        pasting = false
    }
}

/** A tall glass door: icon on top, the way in under it. */
@Composable
private fun Door(icon: androidx.compose.ui.graphics.vector.ImageVector, title: String, busy: Boolean, modifier: Modifier, onClick: () -> Unit) {
    Column(
        modifier.height(150.dp).press(onClick).glass(RoundedCornerShape(24.dp)).padding(14.dp),
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        Box(Modifier.size(44.dp).emberFill(CircleShape, glow = false), contentAlignment = Alignment.Center) {
            if (busy) CircularProgressIndicator(Modifier.size(20.dp), color = E.ink, strokeWidth = 2.dp)
            else Icon(icon, null, tint = E.ink, modifier = Modifier.size(20.dp))
        }
        Text(title, style = Typo.subheadlineBold, color = E.ink)
    }
}

/** Your spots landing on a small map: the first few as their photos, the rest as pins, with the running count. */
@Composable
private fun FindsMap(places: List<PlaceDto>, modifier: Modifier) {
    Box(modifier.clip(RoundedCornerShape(24.dp))) {
        val busiest = places.groupBy { it.cityKey }.maxByOrNull { it.value.size }?.value ?: places
        ChiliMap(
            regionFor(busiest), Modifier.fillMaxSize(), animate = true,
            pins = places.filter { it.lat != null && it.lng != null }.mapIndexed { i, p ->
                MapPin(p.key, p.lat!!, p.lng!!) { if (i < 6) PhotoPin(p) else EmberPin(p.kind, Verdict.GoBack, breathe = false) }
            },
        )
        Row(
            Modifier.align(Alignment.BottomStart).padding(12.dp).height(40.dp).glass(CircleShape).padding(horizontal = 14.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text("We found", style = Typo.sys(15f, FontWeight.Medium), color = E.ink2)
            Text("${places.size}", style = display(22f).copy(brush = hot()))
            Text(if (places.size == 1) "place" else "places", style = Typo.sys(15f, FontWeight.Medium), color = E.ink2)
        }
    }
}

@Composable
private fun PhotoPin(p: PlaceDto) {
    val a = remember { Animatable(0f) }
    LaunchedEffect(Unit) { a.animateTo(1f, tween(500)) }
    Box(
        Modifier.alpha(a.value)
            .shadow(8.dp, CircleShape, ambientColor = Ember.glow.copy(alpha = 0.55f), spotColor = Ember.glow.copy(alpha = 0.55f))
            .size(40.dp).clip(CircleShape).background(p.kind.tint).border(2.5.dp, Color(0xFFFF8E5E), CircleShape)
    ) { PlaceThumb(p, Modifier.fillMaxSize(), corner = 20.dp, hero = true) }
}

@Composable
private fun SearchPanel(found: MutableList<OnboardFind>, modifier: Modifier) {
    var query by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }
    var items by remember { mutableStateOf<List<PlaceDto>>(emptyList()) }
    val view = LocalView.current
    LaunchedEffect(query) {
        if (query.trim().length < 2) { items = emptyList(); return@LaunchedEffect }
        delay(300); loading = true
        items = runCatching { PlaceSearch.search(query, null, null) }.getOrDefault(items)
        loading = false
    }
    Column(modifier) {
        Row(
            Modifier.padding(horizontal = Margin).padding(top = 14.dp).fillMaxWidth().height(50.dp).glass(CircleShape).padding(horizontal = 18.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(Icons.Filled.Search, null, tint = E.ink2, modifier = Modifier.size(20.dp))
            Box(Modifier.weight(1f)) {
                if (query.isEmpty()) Text("Search restaurants, cafés, bars", style = Typo.body, color = E.ink3)
                BasicTextField(query, { query = it }, singleLine = true, textStyle = Typo.body.copy(color = E.ink), cursorBrush = SolidColor(Ember.ember), modifier = Modifier.fillMaxWidth())
            }
            if (loading) CircularProgressIndicator(Modifier.size(16.dp), color = E.ink2, strokeWidth = 2.dp)
        }
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Margin, vertical = 12.dp)) {
            items.take(12).forEach { p ->
                val on = found.any { it.place.key == p.key }
                Column(Modifier.press({
                    view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    if (on) found.removeAll { it.place.key == p.key && !it.logged } else found.add(OnboardFind("s-" + p.key, p))
                }, scale = 0.98f)) {
                    Row(Modifier.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        PlaceThumb(p, Modifier.size(48.dp), corner = 10.dp)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1)
                            Text(listOf(p.subtitle, p.cityName).filter { it.isNotEmpty() }.distinct().joinToString(", "), style = Typo.caption, color = E.ink2, maxLines = 1)
                        }
                        Box(
                            Modifier.size(34.dp).clip(CircleShape).then(if (on) Modifier.background(Ember.fill) else Modifier.background(E.ink.copy(alpha = 0.08f))),
                            contentAlignment = Alignment.Center,
                        ) { Icon(if (on) Icons.Filled.Check else Icons.Filled.Add, null, tint = E.ink, modifier = Modifier.size(17.dp)) }
                    }
                    Hairline()
                }
            }
        }
    }
}

/** Paste a list: one spot per line, from Notes, a message or Google Maps. Each line is looked up on the map. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PasteSheet(onDismiss: () -> Unit, onFound: (List<PlaceDto>) -> Unit) {
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
        Column(Modifier.padding(horizontal = 24.dp).padding(bottom = 24.dp).navigationBarsPadding().imePadding(), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Kicker("Bring in your lists")
            Text("Paste a list.", style = display(32f, -0.8f), color = E.ink)
            Text("One spot per line, from Notes, a message or Google Maps. We'll find each one.", style = Typo.body, color = E.ink2)
            Field(text, { text = it }, "Burnt Ends\nAtlas\nTiong Bahru Bakery", singleLine = false, minLines = 6)
            if (note != null) Text(note!!, style = Typo.footnote, color = E.ink2)
            val n = PastedList.lines(text).size
            EmberButton(if (n == 0) "Find them" else "Find $n", enabled = n > 0, busy = busy, wide = true) {
                busy = true; note = null
                scope.launch {
                    val ps = PastedList.find(text, null)
                    busy = false
                    if (ps.isEmpty()) note = "Couldn't find those on the map. Try the names as they're written on the door." else onFound(ps)
                }
            }
        }
    }
}

// ---------- 3. Rate them ----------

@Composable
private fun RateStep(pool: List<PlaceDto>, ratings: MutableMap<String, Verdict>, next: () -> Unit) {
    var i by remember { mutableIntStateOf(0) }
    val view = LocalView.current
    val p = pool.getOrNull(i) ?: return
    StepScaffold(
        if (pool.size > 1) "${i + 1} of ${pool.size}" else "Your verdict", "How good is ${p.name}?", "Every spot gets a verdict. Slide it.",
        content = {
            AnimatedContent(p, transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(300)) }, label = "rate") { q ->
                Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    Box(Modifier.fillMaxWidth().height(230.dp).clip(RoundedCornerShape(28.dp))) {
                        PlaceThumb(q, Modifier.fillMaxSize(), corner = 28.dp, hero = true)
                        Box(Modifier.align(Alignment.BottomStart).padding(12.dp).height(30.dp).glass(CircleShape, shadow = false).padding(horizontal = 12.dp), contentAlignment = Alignment.Center) {
                            Text(listOfNotNull(q.kind.single, q.areaName ?: q.cityName.ifEmpty { null }).joinToString(" · "), style = Typo.sys(13f, FontWeight.SemiBold), color = E.ink)
                        }
                    }
                    RatingSlider(ratings[q.key] ?: Verdict.GoBack, { ratings[q.key] = it })
                }
            }
        },
        footer = {
            EmberButton(if (i + 1 < pool.size) "Next" else if (pool.size > 1) "Which one wins?" else "Build my passport", wide = true) {
                view.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
                if (ratings[p.key] == null) ratings[p.key] = Verdict.GoBack
                if (i + 1 < pool.size) i++ else next()
            }
        },
    )
}

// ---------- 4. Which one wins? ----------

@Composable
private fun RankStep(pool: List<PlaceDto>, done: (List<PlaceDto>) -> Unit) {
    val scope = rememberCoroutineScope()
    val view = LocalView.current
    var sorted by remember { mutableStateOf(pool.take(1)) }
    var waiting by remember { mutableStateOf(pool.drop(1)) }
    var lo by remember { mutableIntStateOf(0) }
    var hi by remember { mutableIntStateOf(sorted.size) }
    var started by remember { mutableStateOf(pool.isNotEmpty()) }
    // The pool can arrive a moment late (screenshots fill it in after the first frame): start once it's here.
    LaunchedEffect(pool.map { it.key }) {
        if (started || pool.isEmpty()) return@LaunchedEffect
        started = true
        sorted = pool.take(1); waiting = pool.drop(1); lo = 0; hi = sorted.size
    }
    var picked by remember { mutableStateOf<String?>(null) }
    var round by remember { mutableIntStateOf(1) }
    val challenger = waiting.firstOrNull()
    val rival = if (lo < hi) sorted.getOrNull((lo + hi) / 2) else null
    val deciding = challenger != null && rival != null

    fun choose(p: PlaceDto) {
        val a = challenger ?: return
        if (rival == null || picked != null) return
        view.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        picked = p.key
        scope.launch {
            delay(380)
            val mid = (lo + hi) / 2
            if (p.key == a.key) hi = mid else lo = mid + 1
            if (lo >= hi) {
                sorted = sorted.toMutableList().also { it.add(lo, a) }
                waiting = waiting.drop(1)
                lo = 0; hi = sorted.size
            }
            picked = null
            val r = if (lo < hi) sorted.getOrNull((lo + hi) / 2) else null
            if (waiting.isNotEmpty() && r != null) round++
        }
    }

    if (deciding) {
        val a = challenger!!
        val b = rival!!
        StepScaffold(
            "Round $round of ${maxOf(round, if (pool.size == 3) 3 else pool.size - 1)}", "Which one wins?",
            "Tap the one you'd go back to first. This is how Chili ranks your spots.",
            content = {
                AnimatedContent(a.key + b.key, transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(300)) }, label = "round") { _ ->
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Contender(b, picked, Modifier.weight(1f)) { choose(b) }
                        Contender(a, picked, Modifier.weight(1f)) { choose(a) }
                    }
                }
            },
            footer = {},
        )
    } else if (sorted.size == pool.size && pool.isNotEmpty()) {
        // Settled: the podium, then on.
        StepScaffold(
            "Your top ${sorted.size}", "That's the order.", "You can always change it later, a round at a time.",
            content = {
                Column {
                    sorted.forEachIndexed { i, p ->
                        val a = remember { Animatable(0f) }
                        LaunchedEffect(Unit) { delay(80L * i); a.animateTo(1f, tween(400)) }
                        Column(Modifier.alpha(a.value).offset(y = (12 * (1 - a.value)).dp)) {
                            Row(Modifier.padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                Text(
                                    "${i + 1}", modifier = Modifier.width(40.dp),
                                    style = display(if (i == 0) 44f else 30f, -1f).let { if (i == 0) it.copy(brush = hot()) else it.copy(color = E.ink3) },
                                )
                                PlaceThumb(p, Modifier.size(52.dp), corner = 14.dp)
                                Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1, modifier = Modifier.weight(1f))
                            }
                            if (i < sorted.size - 1) Hairline()
                        }
                    }
                }
            },
            footer = {
                EmberButton("Build my passport", wide = true) { view.performHapticFeedback(HapticFeedbackConstants.CONFIRM); done(sorted) }
            },
        )
    }
}

@Composable
private fun Contender(p: PlaceDto, picked: String?, modifier: Modifier, onClick: () -> Unit) {
    val on = picked == p.key
    val ring by animateDpAsState(if (on) 3.dp else 0.dp, tween(200), label = "ring")
    Column(modifier.alpha(if (picked != null && !on) 0.45f else 1f).press(onClick, enabled = picked == null).padding(bottom = 6.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Box(
            Modifier.fillMaxWidth().height(260.dp)
                .then(if (on) Modifier.shadow(16.dp, RoundedCornerShape(22.dp), ambientColor = Ember.glow.copy(alpha = 0.8f), spotColor = Ember.glow.copy(alpha = 0.8f)) else Modifier)
                .clip(RoundedCornerShape(22.dp))
        ) {
            PlaceThumb(p, Modifier.fillMaxSize(), corner = 22.dp, hero = true)
            if (ring > 0.dp) Box(Modifier.fillMaxSize().border(ring, Color(0xFFFF8E5E), RoundedCornerShape(22.dp)))
        }
        FitText(p.name, display(21f, -0.4f), color = E.ink, minScale = 0.8f, maxLines = 2)
        Text(listOfNotNull(p.kind.single, p.areaName ?: p.cityName.ifEmpty { null }).joinToString(" · "), style = Typo.caption, color = E.ink2, maxLines = 1)
    }
}

// ---------- 5. Your passport builds itself ----------

/** A first guess from the mix, before there's enough to name your real eating type. */
private fun earlyType(places: List<PlaceDto>): Pair<String, String> {
    val n = maxOf(1, places.size).toDouble()
    fun share(e: Experience) = places.count { it.kind == e } / n
    if (places.size >= 2 && share(Experience.Bar) >= 0.5) return "The Night Owl" to "Always knows where the second round is."
    if (places.size >= 2 && share(Experience.Coffee) >= 0.5) return "The Café Regular" to "On first-name terms with a barista or three."
    if (share(Experience.Restaurant) >= 0.7) return "The Table Hunter" to "Has the booking before anyone asks."
    return "The All-Rounder" to "Coffee at nine, a table at eight, a nightcap after."
}

private fun typeKey(t: String) = when {
    t.contains("Night") -> "night"; t.contains("Café") -> "cafe"; t.contains("Table") -> "street"; else -> "cocktail"
}

private val mixColor = mapOf(Experience.Restaurant to Color(0xFFF0433A), Experience.Coffee to Color(0xFFFFB25E), Experience.Bar to Color(0xFF9E1B2C))

@Composable
private fun RevealStep(places: List<PlaceDto>, podium: List<PlaceDto>, next: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val view = LocalView.current
    val me by store.me.collectAsState()
    val signedIn by store.signedIn.collectAsState()
    val cities = places.map { it.cityName }.filter { it.isNotEmpty() }.toSet().size
    val areas = places.mapNotNull { p -> p.areaName?.let { p.cityKey + "|" + it } }.toSet().size
    val mix = Experience.entries.map { e -> e to places.count { it.kind == e } }.filter { it.second > 0 }
    val type = earlyType(places)
    var count by remember { mutableIntStateOf(0) }
    var cityCount by remember { mutableIntStateOf(0) }
    var areaCount by remember { mutableIntStateOf(0) }
    var mixOn by remember { mutableStateOf(false) }
    var typeOn by remember { mutableStateOf(false) }
    var cardOn by remember { mutableStateOf(false) }
    LaunchedEffect(places.size) {
        if (store.demo) { count = places.size; cityCount = cities; areaCount = areas; mixOn = true; typeOn = true; cardOn = true; return@LaunchedEffect }
        val n = places.size
        for (i in 0..n) { count = i; if (i > 0) view.performHapticFeedback(HapticFeedbackConstants.CLOCK_TICK); delay(if (n > 20) 35 else 80) }
        for (i in 0..cities) { cityCount = i; delay(120) }
        for (i in 0..areas) { areaCount = i; delay(70) }
        mixOn = true
        delay(600)
        typeOn = true
        view.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        delay(500)
        cardOn = true
    }
    val typeA by animateFloatAsState(if (typeOn) 1f else 0f, tween(600), label = "type")
    val cardA by animateFloatAsState(if (cardOn) 1f else 0f, tween(600), label = "card")
    val mixP by animateFloatAsState(if (mixOn) 1f else 0.02f, tween(800), label = "mix")

    Box(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).aura(0.5f, 460.dp)
                .padding(horizontal = Margin + 4.dp).padding(top = 18.dp, bottom = 120.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Kicker("Your passport")
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("$count", style = display(96f, -3f).copy(brush = hot(), lineHeight = 96.sp))
                Text(if (count == 1) "spot on\nyour map" else "spots on\nyour map", style = display(24f).copy(lineHeight = 24.sp), color = E.ink, modifier = Modifier.padding(bottom = 14.dp))
            }
            Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) {
                Stat(cityCount, if (cities == 1) "city" else "cities")
                Stat(areaCount, if (areas == 1) "neighbourhood" else "neighbourhoods")
            }
            // The mix: one bar, split by kind.
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                BoxWithConstraints(Modifier.fillMaxWidth().height(10.dp)) {
                    val total = maxOf(1, places.size)
                    val mw = maxWidth
                    Row(horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                        mix.forEach { (e, n) ->
                            Box(
                                Modifier.width(maxOf(8.dp, (mw - 6.dp) * (n.toFloat() / total * mixP))).fillMaxHeight10().clip(CircleShape)
                                    .then(if (e == Experience.Restaurant) Modifier.background(Ember.fill) else Modifier.background(mixColor[e]!!))
                            )
                        }
                    }
                }
                Row(Modifier.alpha(if (mixOn) 1f else 0f), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    mix.forEach { (e, n) ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                            Box(Modifier.size(8.dp).clip(CircleShape).background(mixColor[e]!!))
                            Text("$n ${if (n == 1) e.single.lowercase() else e.plural.lowercase()}", style = Typo.caption, color = E.ink.copy(alpha = 0.8f))
                        }
                    }
                }
            }
            Column(Modifier.alpha(typeA), verticalArrangement = Arrangement.spacedBy(14.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Kicker("Your eating type, so far")
                    Text(type.first, style = display(30f, -0.8f), color = E.ink)
                    Text(type.second, style = Typo.body, color = E.ink2)
                }
                // Drawn at full size and scaled down, like the iPhone.
                Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(340.dp * 0.72f, 340.dp / 1.586f * 0.72f), contentAlignment = Alignment.Center) {
                        MetalCard(
                            typeKey(type.first), type.first, me?.displayName?.split(" ")?.firstOrNull().orEmpty(),
                            "${places.size} ${if (places.size == 1) "spot" else "spots"}",
                            Modifier.requiredSize(340.dp, 340.dp / 1.586f).scale(0.72f),
                        )
                    }
                }
                Text(
                    if (signedIn) "It's on your Passport, with your real eating type as you log more." else "It's yours once you're signed in, on your Passport.",
                    style = Typo.sys(13f), color = E.ink3, modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
            }
            if (podium.isNotEmpty()) {
                Column(Modifier.alpha(cardA), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    TopThreeCard(podium)
                    GlassButton("Share my top three", icon = Icons.Outlined.Share, height = 50.dp, wide = true) {
                        val text = "My top three, so far:\n" + podium.take(3).mapIndexed { i, p -> "${i + 1}. ${p.name}" }.joinToString("\n") +
                            "\n\nRanked on Chili: https://play.google.com/store/apps/details?id=com.adityavaidya.chili"
                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Share my top three"))
                    }
                }
            }
        }
        // What's below scrolls softly under the button.
        Box(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                .background(Brush.verticalGradient(0f to E.char.copy(alpha = 0f), 0.4f to E.char))
                .navigationBarsPadding().padding(horizontal = Margin).padding(top = 48.dp, bottom = 8.dp)
        ) { EmberButton("Keep going", wide = true) { view.performHapticFeedback(HapticFeedbackConstants.CONFIRM); next() } }
    }
}

private fun Modifier.fillMaxHeight10() = this.height(10.dp)

@Composable
private fun Stat(n: Int, label: String) {
    Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("$n", style = display(26f), color = E.ink)
        Text(label, style = Typo.subheadline, color = E.ink.copy(alpha = 0.7f), modifier = Modifier.padding(bottom = 3.dp))
    }
}

/** "My top three, so far": char with an ember glow, cream type, the winner in hot ember. */
@Composable
fun TopThreeCard(podium: List<PlaceDto>, modifier: Modifier = Modifier) {
    val cream = Color(0xFFF6EEE6)
    val shape = RoundedCornerShape(28.dp)
    Column(
        modifier.fillMaxWidth().clip(shape).background(Ember.Night.char)
            .drawBehind { drawCircle(Brush.radialGradient(listOf(Ember.glow.copy(alpha = 0.45f), Color.Transparent), center = Offset(size.width - 50 * density, size.height - 50 * density), radius = 200 * density), radius = 200 * density, center = Offset(size.width - 50 * density, size.height - 50 * density)) }
            .border(1.dp, Ember.Night.line, shape).padding(22.dp),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Image(painterResource(R.drawable.chili_logo), null, Modifier.size(26.dp).clip(RoundedCornerShape(7.dp)))
            Text("chili", style = display(18f), color = cream)
        }
        Text("My top three,\nso far", style = display(30f).copy(lineHeight = 30.sp), color = cream)
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            podium.take(3).forEachIndexed { i, p ->
                Row(verticalAlignment = Alignment.Top, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text("${i + 1}", modifier = Modifier.width(30.dp), style = display(if (i == 0) 34f else 26f).let { if (i == 0) it.copy(brush = Ember.hotNight) else it.copy(color = cream.copy(alpha = 0.5f)) })
                    Column(Modifier.padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        FitText(p.name, display(21f), color = cream)
                        Text(listOfNotNull(p.kind.single, p.areaName ?: p.cityName.ifEmpty { null }).joinToString(" · "), style = Typo.caption, color = cream.copy(alpha = 0.65f), maxLines = 1)
                    }
                }
            }
        }
    }
}

// ---------- 6. Your people ----------

private enum class ContactsState { Idle, Loading, Denied, Failed, Ready }

@Composable
private fun FriendsStep(invite: String?, next: () -> Unit, signIn: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val view = LocalView.current
    val signedIn by store.signedIn.collectAsState()
    val me by store.me.collectAsState()
    var code by remember { mutableStateOf("") }
    var codeNote by remember { mutableStateOf<String?>(null) }
    var wantContacts by remember { mutableStateOf(false) }
    var state by remember { mutableStateOf(ContactsState.Idle) }
    var onChili by remember { mutableStateOf<List<Pair<String, ContactMatch>>>(emptyList()) }
    var inviter by remember { mutableStateOf<String?>(null) }
    var befriended by remember { mutableStateOf(false) }

    fun lookUp() {
        state = ContactsState.Loading
        scope.launch {
            val book = ContactFinds.read(context)
            val r = runCatching { store.matchContacts(book.keys.take(3000)) }
            r.onSuccess { people -> onChili = people.map { m -> (book[m.emailHash ?: ""] ?: m.name) to m }; state = ContactsState.Ready }
            r.onFailure { state = ContactsState.Failed }
        }
    }
    val askContacts = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) lookUp() else state = ContactsState.Denied }
    fun startContacts() {
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) lookUp()
        else askContacts.launch(Manifest.permission.READ_CONTACTS)
    }
    LaunchedEffect(signedIn) { if (signedIn && wantContacts && state == ContactsState.Idle) startContacts() }

    fun sendCode() {
        val c = code.trim()
        if (c.isEmpty()) return
        view.performHapticFeedback(HapticFeedbackConstants.CONFIRM)
        code = ""
        if (signedIn) { scope.launch { runCatching { store.addByCode(c) } }; codeNote = "Request sent to ${c.uppercase()}." }
        else { store.waitingCode = c; codeNote = "Saved. It goes through the moment you sign in." }
    }

    val codeCard: @Composable () -> Unit = {
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            Row(
                Modifier.fillMaxWidth().height(50.dp).glass(CircleShape).padding(start = 18.dp, end = 6.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Icon(Icons.Filled.Tag, null, tint = E.ink2, modifier = Modifier.size(18.dp))
                Box(Modifier.weight(1f)) {
                    if (code.isEmpty()) Text("Got a friend's code?", style = Typo.body, color = E.ink3)
                    BasicTextField(
                        code, { code = it }, singleLine = true, textStyle = Typo.body.copy(color = E.ink), cursorBrush = SolidColor(Ember.ember),
                        keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters), modifier = Modifier.fillMaxWidth(),
                    )
                }
                if (code.isNotBlank()) EmberButton("Add", height = 36.dp) { sendCode() }
            }
            if (codeNote != null) Note(codeNote!!)
        }
    }

    if (invite != null) {
        LaunchedEffect(invite, signedIn) {
            val c = invite.substringBefore("?").substringAfterLast("/invite/")
            inviter = store.inviterName(c)
            if (signedIn && !befriended) { runCatching { store.addByCode(invite) }; befriended = true }
            else if (!signedIn) store.waitingCode = invite
        }
        StepScaffold(
            "Your people", "${inviter ?: "Your friend"}'s already here.",
            if (!signedIn) "You'll be friends the moment you're signed in. Their spots, verdicts and the where-should-we-go debate, all here."
            else if (befriended) "You're friends now. Their spots are on your map." else "Making you friends…",
            content = {
                Box(Modifier.fillMaxWidth().aura(0.6f, 300.dp).padding(vertical = 20.dp), contentAlignment = Alignment.Center) {
                    Row(horizontalArrangement = Arrangement.spacedBy((-16).dp)) {
                        InviterFace(inviter, 84.dp)
                        Box(Modifier.size(84.dp).border(4.dp, E.char, CircleShape).padding(4.dp)) {
                            Avatar(me?.displayName ?: "You", me?.id ?: "me", 76.dp)
                        }
                    }
                }
                codeCard()
            },
            footer = { EmberButton("Continue", wide = true) { view.performHapticFeedback(HapticFeedbackConstants.CONFIRM); next() } },
        )
    } else {
        StepScaffold(
            "Your people", "Bring your people.", "See their spots, swap verdicts, settle the where-should-we-go debate.",
            content = {
                Column(verticalArrangement = Arrangement.spacedBy(18.dp)) {
                    codeCard()
                    GlassButton("Send my invite", icon = Icons.AutoMirrored.Filled.Send, height = 50.dp, wide = true) { shareInvite(context, me?.inviteUrl) }
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Row(
                            Modifier.fillMaxWidth().press({ wantContacts = true; if (!signedIn) signIn() else startContacts() }, scale = 0.98f).padding(vertical = 6.dp),
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
                        ) {
                            Box(Modifier.size(44.dp).glass(CircleShape, shadow = false), contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.HowToReg, null, tint = E.ink, modifier = Modifier.size(20.dp))
                            }
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                Text("Who's already here?", style = Typo.headline, color = E.ink)
                                Text(
                                    if (!signedIn) "Sign in, then we'll check your contacts. Only a scrambled code leaves your phone."
                                    else "We'll check your contacts. Only a scrambled code leaves your phone.",
                                    style = Typo.caption, color = E.ink2,
                                )
                            }
                            if (state == ContactsState.Loading) CircularProgressIndicator(Modifier.size(16.dp), color = E.ink2, strokeWidth = 2.dp)
                        }
                        when (state) {
                            ContactsState.Denied -> Note("Contacts are off for Chili. You can switch them on in Settings, or use a code.")
                            ContactsState.Failed -> Note("Couldn't check just now. Try again in a moment.")
                            ContactsState.Ready -> if (onChili.isEmpty()) Note("Nobody yet. You could be the one who brings them.") else {
                                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    onChili.take(8).forEach { (name, m) ->
                                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            Avatar(m.name, m.id, 38.dp)
                                            Text(name, style = Typo.headline, color = E.ink, maxLines = 1, modifier = Modifier.weight(1f))
                                            if (m.status == "none") EmberButton("Add", height = 34.dp) {
                                                onChili = onChili.map { if (it.second.id == m.id) it.first to it.second.copy(status = "requested") else it }
                                                scope.launch {
                                                    val s = runCatching { store.requestFriend(m.id) }.getOrNull() ?: "none"
                                                    onChili = onChili.map { if (it.second.id == m.id) it.first to it.second.copy(status = s) else it }
                                                }
                                            } else Box(Modifier.height(34.dp).glass(CircleShape, shadow = false).padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                                                Text(if (m.status == "friends") "Friends" else "Sent", style = Typo.subheadlineBold, color = E.ink2)
                                            }
                                        }
                                    }
                                }
                            }
                            else -> {}
                        }
                    }
                }
            },
            footer = {
                EmberButton("Continue", wide = true) { view.performHapticFeedback(HapticFeedbackConstants.CONFIRM); next() }
                LinkRow("Skip for now", next)
            },
        )
    }
}

@Composable
private fun Note(t: String) { Text(t, style = Typo.caption, color = E.ink2, modifier = Modifier.padding(horizontal = 6.dp)) }

// ---------- 7. Keep it safe ----------

@Composable
private fun SaveStep(count: Int, places: List<PlaceDto>, leaving: Boolean, signedIn: Boolean, done: () -> Unit) {
    val full = remember(places) { regionFor(places.groupBy { it.cityKey }.maxByOrNull { it.value.size }?.value ?: places) }
    // Close in on your best spot to start, so pulling back reveals the rest.
    val close = remember(places) {
        val p = places.firstOrNull { it.lat != null }
        if (p == null) full else Region(p.lat!!, p.lng!!, full.latSpan / 4)
    }
    val fade by animateFloatAsState(if (leaving) 0f else 1f, tween(1100), label = "leave")
    Box(Modifier.fillMaxSize()) {
        ChiliMap(
            if (leaving) full else close, Modifier.fillMaxSize(), animate = true, animateMs = 1100,
            pins = places.take(40).filter { it.lat != null && it.lng != null }.map { p -> MapPin(p.key, p.lat!!, p.lng!!) { EmberPin(p.kind, Verdict.GoBack) } },
        )
        Box(Modifier.fillMaxSize().alpha(fade).background(Brush.verticalGradient(0.25f to Color.Transparent, 0.55f to E.char.copy(alpha = 0.9f), 1f to E.char)))
        Column(
            Modifier.align(Alignment.BottomStart).alpha(fade).navigationBarsPadding().padding(horizontal = Margin + 4.dp).padding(bottom = 8.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Kicker("Keep it safe")
            Text(if (count > 0) "Keep your $count ${if (count == 1) "spot" else "spots"}." else "Keep your spots.", style = display(40f, -1.2f), color = E.ink)
            Text("Backed up, private to you, back on any phone you pick up next, and ready to swap with friends.", style = Typo.body, color = E.ink2)
            Column(Modifier.padding(top = 6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                if (signedIn) EmberButton("Show me my map", wide = true, onClick = done)
                else {
                    SignInButtons()
                    LinkRow("Later", done)
                }
            }
        }
    }
}
