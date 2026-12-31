package com.adityavaidya.chili.app.onboarding

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.CrewLinkInfo
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.InviteAsk
import com.adityavaidya.chili.core.InviteWaiting
import com.adityavaidya.chili.core.Links
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.PlaceSearch
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.core.SearchNames
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.SetupSteps
import com.adityavaidya.chili.core.StarterModel
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.core.areaName
import com.adityavaidya.chili.core.inviterName
import com.adityavaidya.chili.core.loc
import com.adityavaidya.chili.core.metres
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.Feel
import com.adityavaidya.chili.kit.FitText
import com.adityavaidya.chili.kit.GlassButton
import com.adityavaidya.chili.kit.Haptics
import com.adityavaidya.chili.kit.IconCircle
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.LocalReduceMotion
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.Weight
import com.adityavaidya.chili.kit.art.ExperienceIcon
import com.adityavaidya.chili.kit.art.MetalCard
import com.adityavaidya.chili.kit.art.MetalCardSize
import com.adityavaidya.chili.kit.art.PinFace
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingSlider
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.emberFill
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.iosShadow
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapKitToken
import com.adityavaidya.chili.kit.map.MapPin
import com.adityavaidya.chili.kit.map.MapRegion
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.scaled
import com.adityavaidya.chili.kit.sf
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.ZoneId
import java.util.UUID
import kotlin.math.max
import kotlin.math.min

// The first open, in six beats (OnboardingView.swift): your eating type inside a minute.
//   1 the opening (the lit globe, the mark, the line; your friend's face if their invite brought you)
//   2 name three places you love (search, or tap ones you know; three slots fill in)
//   3 a verdict each (one at a time, let go and it moves on)
//   4 reveal (your card lights from inside)
//   5 keep it (email, Google or later; the camera pulls back into Home's map)
//   6 your username (only a new account)
// Nothing here guesses where you've been. No photo library, no microphone and no location question anywhere in it.

enum class OnboardStep(val raw: String) {
    Welcome("welcome"), Name("name"), Rate("rate"), Reveal("reveal"), Save("save"), Username("username"), Share("share");
    val progress: Float get() = ordinal.toFloat()
    val counted: SetupSteps.Step get() = when (this) {
        Welcome -> SetupSteps.Step.Opening; Name -> SetupSteps.Step.Places; Rate -> SetupSteps.Step.Verdicts
        Reveal -> SetupSteps.Step.Reveal; Save -> SetupSteps.Step.Keep; Username -> SetupSteps.Step.Username; Share -> SetupSteps.Step.Share
    }
}

/** What you'd said when setup was left halfway. On this phone only, gone once you're in. */
@Serializable
private data class SetupDraft(val step: String, val places: List<Place>, val ratings: Map<String, Int>, val visitIDs: Map<String, String>) {
    companion object {
        private const val KEY = "setup.draft"
        private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        fun load(): SetupDraft? = prefs.getString(KEY, null)?.let { runCatching { Api.json.decodeFromString<SetupDraft>(it) }.getOrNull() }
        fun clear() = prefs.edit().remove(KEY).apply()
    }
    fun save() = prefs.edit().putString(KEY, Api.json.encodeToString(serializer(), this)).apply()
}

private const val SAID_YES = "invite.saidYes"

/** [onFinish]: true when they went all the way through, false for "Sign in" on the first screen. */
@Composable
fun OnboardingView(onFinish: (Boolean) -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    var step by remember { mutableStateOf(OnboardStep.Welcome) }
    val history = remember { mutableStateListOf<OnboardStep>() }
    val places = remember { mutableStateListOf<Place>() }
    val ratings = remember { mutableStateMapOf<String, Rating>() }
    val committed = remember { mutableSetOf<String>() }
    val visitIDs = remember { mutableStateMapOf<String, String>() }
    var finished by remember { mutableStateOf(false) }
    var signIn by remember { mutableStateOf(false) }
    var leaving by remember { mutableStateOf(false) }
    var settling by remember { mutableStateOf(false) }
    val starter = remember { StarterModel() }
    // Apple's map for setup's searches and maps: Apple's terms let its places show only with its map.
    val map = remember { AppleMapControl() }

    fun keep() {
        if (AppConfig.demo || finished || (step == OnboardStep.Welcome && places.isEmpty())) return
        SetupDraft(step.raw, places.toList(), ratings.mapValues { it.value.raw }, visitIDs.toMap()).save()
    }
    fun go(next: OnboardStep) { history.add(step); step = next; keep() }
    fun back() {
        // Past the reveal your spots are logged: going back would log them twice.
        if (step != OnboardStep.Name && step != OnboardStep.Rate) return
        history.removeLastOrNull()?.let { step = it }
    }

    /** Puts what you named on your map with the verdicts you gave: best first, and in the order you said them where two tie. */
    fun commit() {
        val rankedNext = HashMap<String, Int>()
        val ordered = places.withIndex().sortedWith { a, b ->
            val x = (ratings[a.value.id] ?: Rating.GoBack).raw; val y = (ratings[b.value.id] ?: Rating.GoBack).raw
            if (x != y) y - x else a.index - b.index
        }.map { it.value }
        for (p in ordered) {
            if (!committed.add(p.id) || AppConfig.demo || Store.visits.any { it.id == visitIDs[p.id] }) continue
            // Only a verdict you gave is ever saved.
            val verdict = ratings[p.id] ?: continue
            // Each kind ranks apart, country by country.
            val shelf = p.experience.raw + "|" + Store.countryKey(p)
            val position = rankedNext[shelf] ?: 0
            rankedNext[shelf] = position + 1
            val v = Visit(id = visitIDs[p.id] ?: UUID.randomUUID().toString().lowercase(), place = p,
                visitDate = LocalDate.now().atStartOfDay(ZoneId.systemDefault()).toInstant(), rating = verdict)
            Store.log(v, rankPosition = position)
        }
        places.filter { it.city.isNotEmpty() }.groupBy { it.city }.maxByOrNull { it.value.size }?.key?.let { busiest ->
            Store.cities.firstOrNull { it.name == busiest || it.id == busiest }?.let { Store.cityID = it.id }
        }
    }

    fun finish(through: Boolean) {
        SetupDraft.clear()
        finished = true
        SetupSteps.reached(SetupSteps.Step.Done)
        onFinish(through)
    }
    /** The camera pulls back, then the cover fades into Home's map. */
    fun leave() {
        if (leaving) return
        if (step == OnboardStep.Username || step == OnboardStep.Share) { finish(true); return }   // no map behind these to pull back into
        leaving = true
        scope.launch { delay(900); finish(true) }
    }
    /** In. "Join Ana" was the button you came in on, so that happens now. */
    fun arrive() {
        scope.launch {
            val ask = InviteWaiting.ask
            if (ask != null && prefs.getBoolean(SAID_YES, false)) {
                if (ask.crew == null && Store.acceptInvite(ask.code, ask.key)) com.adityavaidya.chili.kit.nav.AppRouter.tab = "friends"
            }
            prefs.edit().remove(SAID_YES).apply()
            leave()
        }
    }
    /** The places you named that you'd go back to, to share once there's an account. The server can switch it off. */
    fun toShare(): List<Place> {
        if (!AppConfig.demo && Session.user?.shareThree != true) return emptyList()
        return places.filter { (ratings[it.id] ?: Rating.GoBack).raw >= Rating.GoBack.raw }
    }
    /** Spots that didn't come from this setup mean the account isn't new. */
    fun needsUsername(): Boolean {
        val u = Session.user ?: return false
        if (Api.token == null || u.hasFinalUsername) return false
        val named = visitIDs.values.toSet()
        return u.username != null || Store.visits.none { it.id !in named }
    }
    /** Signed in on the last screen: a new account picks its username, anyone else goes straight in. */
    fun signedIn() {
        if (settling) return
        settling = true
        scope.launch {
            InviteWaiting.ask?.let { ask ->
                if (ask.crew == null && prefs.getBoolean(SAID_YES, false) && !ask.code.equals(Session.user?.inviteCode ?: "", true)) Store.acceptInvite(ask.code, ask.key)
            }
            repeat(40) { if (Session.busy) delay(100) }
            if (!needsUsername()) { arrive(); return@launch }
            finished = true
            SetupDraft.clear()
            prefs.edit().putBoolean("onboarded", true).apply()
            go(OnboardStep.Username)
        }
    }

    // Closed or killed partway: the same screen again, with the places and verdicts still there.
    LaunchedEffect(Unit) {
        if (AppConfig.demo) return@LaunchedEffect
        val d = SetupDraft.load() ?: return@LaunchedEffect
        val s = OnboardStep.entries.firstOrNull { it.raw == d.step } ?: return@LaunchedEffect
        if (s == OnboardStep.Welcome) return@LaunchedEffect
        places.addAll(d.places); visitIDs.putAll(d.visitIDs)
        d.ratings.forEach { (k, v) -> Rating.entries.firstOrNull { it.raw == v }?.let { ratings[k] = it } }
        history.addAll(if (s == OnboardStep.Rate) listOf(OnboardStep.Welcome, OnboardStep.Name) else listOf(OnboardStep.Welcome))
        step = s
        if (s == OnboardStep.Reveal || s == OnboardStep.Save) commit()
    }
    LaunchedEffect(step) {
        SetupSteps.reached(step.counted)
        Haptics.play(context, Feel.Selection)
    }
    LaunchedEffect(Unit) {
        snapshotFlow { Session.user }.collect { u ->
            if (u == null) return@collect
            signIn = false
            if (step == OnboardStep.Save) signedIn() else if (step == OnboardStep.Welcome) finish(false)
        }
    }
    LaunchedEffect(Unit) {
        snapshotFlow { places.toList() }.collect { list ->
            list.forEach { p -> if (visitIDs[p.id] == null) visitIDs[p.id] = UUID.randomUUID().toString().lowercase() }
            keep()
        }
    }
    // The city's spots are looked up during the opening, so the next screen has them waiting.
    LaunchedEffect(Unit) { starter.load(map) }
    BackHandler(enabled = step == OnboardStep.Name || step == OnboardStep.Rate) { back() }

    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        // Setup's own Apple map: there from the first frame so its searches can run, seen where a step shows a map.
        Column(Modifier.fillMaxSize().alpha(if (leaving) 0f else 1f)) {
            if (step == OnboardStep.Name || step == OnboardStep.Rate) TopBar(step) { back() }
            AnimatedContent(step, transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(300)) }, label = "step",
                modifier = Modifier.weight(1f).fillMaxWidth()) { s ->
                when (s) {
                    OnboardStep.Welcome -> HookStep(start = { prefs.edit().putBoolean(SAID_YES, InviteWaiting.ask != null).apply(); go(OnboardStep.Name) }, signIn = { signIn = true })
                    OnboardStep.Name -> NameStep(places, starter, map) { go(if (places.isEmpty()) OnboardStep.Save else OnboardStep.Rate) }
                    OnboardStep.Rate -> RateStep(places, ratings) { commit(); go(OnboardStep.Reveal) }
                    OnboardStep.Reveal -> RevealStep(places, ratings) { go(OnboardStep.Save) }
                    OnboardStep.Save -> SaveStep(places.size, if (places.isEmpty()) Store.visits.map { it.place } else places.toList(), leaving,
                        Session.user != null, settling) { if (Session.user != null) signedIn() else leave() }
                    OnboardStep.Username -> com.adityavaidya.chili.app.friends.UsernameStep { if (toShare().isEmpty()) arrive() else go(OnboardStep.Share) }
                    OnboardStep.Share -> ShareThreeStep(toShare()) { arrive() }
                }
            }
        }
        if (signIn) SignInSheet { signIn = false }
    }
}

@Composable
private fun TopBar(step: OnboardStep, back: () -> Unit) {
    val w by animateFloatAsState(step.progress / OnboardStep.Save.progress, tween(400), label = "progress")
    Row(Modifier.statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        IconCircle("chevron.left", L("Back"), size = 40.dp) { back() }
        BoxWithConstraints(Modifier.weight(1f).height(6.dp)) {
            Box(Modifier.fillMaxSize().background(Ember.ink.copy(alpha = 0.12f), CircleShape))
            Box(Modifier.width(max(10f, maxWidth.value * w).dp).fillMaxHeight()
                .iosShadow(Ember.glow.copy(alpha = 0.6f), 6.dp, shape = CircleShape).emberFill(CircleShape, glow = false))
        }
        Spacer(Modifier.size(40.dp))
    }
}

// MARK: - 1. The opening, then the way in

@Composable
private fun HookStep(start: () -> Unit, signIn: () -> Unit) {
    val context = LocalContext.current
    val still = LocalReduceMotion.current
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    val invite by InviteWaiting.changes.collectAsState()
    var inviter by remember { mutableStateOf<String?>(null) }
    var crew by remember { mutableStateOf<CrewLinkInfo?>(null) }
    val guest = remember { prefs.getString("outing.waiting", null) != null }
    val appearance = prefs.getInt("appearance", 2)
    val day = !LocalDark.current
    var words by remember { mutableStateOf(false) }
    var way by remember { mutableStateOf(false) }
    val seenKey = "film.seen"

    LaunchedEffect(invite) {
        crew = null
        val i = invite ?: return@LaunchedEffect
        val t = i.crew
        if (t != null) { val c = CrewLinkInfo.load(t); if (c != null) { inviter = c.first; crew = c } } else inviter = inviterName(i.code)
    }
    // The opening film (FirstOpenFilm.swift) lands here; until it does, the words come up as they do at its end.
    LaunchedEffect(Unit) {
        val seen = prefs.getBoolean(seenKey, false)
        if (!still && !seen) delay(400)
        words = true
        if (!still && !seen) delay(500)
        way = true
        prefs.edit().putBoolean(seenKey, true).apply()
    }
    val startTitle = crew?.crew?.let { L("Join %@", it.name) }
        ?: if (invite == null) L("Log my first place") else inviter?.let { L("Join %@", it) } ?: L("Join them")
    val wordsAlpha by animateFloatAsState(if (words) 1f else 0f, Weight.settle(), label = "words")
    val wordsY by animateDpAsState(if (words || still) 0.dp else 14.dp, Weight.settle(), label = "wordsY")
    val wayAlpha by animateFloatAsState(if (way) 1f else 0f, Weight.settle(), label = "way")
    val wayY by animateDpAsState(if (way || still) 0.dp else 26.dp, Weight.settle(), label = "wayY")

    Box(Modifier.fillMaxSize()) {
        OpeningStill(day)
        Row(Modifier.statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 4.dp).fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Spacer(Modifier.size(40.dp))
            Spacer(Modifier.weight(1f))
            GlassButton(L("Sign in"), dark = false, modifier = Modifier.alpha(wayAlpha)) { signIn() }
        }
        Column(Modifier.align(Alignment.BottomStart).navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(bottom = 12.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (invite != null) {
                Row(Modifier.alpha(wayAlpha).glass(CircleShape).padding(start = 8.dp, end = 16.dp, top = 8.dp, bottom = 8.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    InviterFace(inviter, 40.dp)
                    Text(inviter?.let { L("%@ invited you to Chili", it) } ?: L("A friend invited you to Chili"), style = Typo.headline, color = Ember.ink)
                }
            }
            Column(Modifier.alpha(wordsAlpha).offset(y = wordsY), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.semantics(mergeDescendants = true) { heading() }, verticalArrangement = Arrangement.spacedBy((-4).dp)) {
                    FitText(L("Never forget"), TypoStep.Large.style, color = Ember.ink, minScale = 0.6f)
                    FitText(L("a good spot."), TypoStep.Large.style, color = Ember.ink, minScale = 0.6f)
                }
                Text(L("Every restaurant, café and bar you've been to, and what you thought of each."), style = Typo.body, color = Ember.ink2)
            }
            Column(Modifier.padding(top = 8.dp).alpha(wayAlpha).offset(y = wayY), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                // Somebody a friend sent goes straight in on the main button. Anybody else is asked to look round first.
                // ("Take a look", the eight cards of HowChiliWorks.swift, opens setup until those are copied.)
                if (invite == null) {
                    EmberButton(L("Take a look"), height = 52.dp) { start() }
                    SecondWay(startTitle) { start() }
                } else {
                    EmberButton(startTitle, height = 52.dp) { start() }
                    SecondWay(L("Take a look")) { start() }
                }
                if (guest) Text(L("Your invite is in. Make your account and the visit will be waiting."), style = Typo.secondary, color = Ember.ink2,
                    textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().heightIn(min = 50.dp))
            }
        }
    }
}

/** The opening's last frame: night, the lit mark, the room for the words. FirstOpenFilm.swift plays into this. */
@Composable
private fun OpeningStill(day: Boolean) {
    Box(Modifier.fillMaxSize().background(if (day) Theme.ground else Ember.night)) {
        Box(Modifier.fillMaxSize().background(Brush.radialGradient(
            listOf(Ember.glow.copy(alpha = if (day) 0.18f else 0.34f), Color.Transparent),
            center = androidx.compose.ui.geometry.Offset.Unspecified, radius = 900f)))
    }
}

@Composable
private fun SecondWay(title: String, act: () -> Unit) {
    Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).rowPress { act() }, contentAlignment = Alignment.Center) {
        Text(title, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, textAlign = TextAlign.Center)
    }
}

/** The friend who invited you: their initial in an ember circle. */
@Composable
fun InviterFace(name: String?, size: Dp = 48.dp) {
    Box(Modifier.size(size).emberFill(CircleShape), contentAlignment = Alignment.Center) {
        Text((name ?: "").take(1).uppercase().ifEmpty { "+" }, color = Ember.paper,
            style = scaled(size.value * 0.42f, FontWeight.Bold, cap = 1f))
    }
}

// MARK: - 2. Name three places you love

private const val GOAL = 3

/** Search and the tiles can hand back the same place under two ids. */
private fun same(a: Place, b: Place) = a.id == b.id || (SearchNames.sameName(a.name, b.name) && metres(a.lat, a.lng, b.lat, b.lng) < 200)

private fun whereabouts(p: Place): String {
    val parts = listOf(p.areaName ?: p.area, p.city).filter { it.isNotEmpty() }.toMutableList()
    if (parts.size == 2 && parts[0] == parts[1]) parts.removeAt(1)
    return if (parts.isEmpty()) loc(p.experience.single) else parts.joinToString(", ")
}

@Composable
private fun NameStep(places: MutableList<Place>, starter: StarterModel, map: AppleMapControl, next: () -> Unit) {
    val context = LocalContext.current
    val focus = LocalFocusManager.current
    val search = remember { PlaceSearch(map) }
    var typing by remember { mutableStateOf(false) }
    val full = places.size >= GOAL
    val searching = search.query.isNotBlank()
    val shortPhone = LocalConfiguration.current.screenHeightDp < 700
    val tight = typing && searching && shortPhone
    var count by remember { mutableIntStateOf(places.size) }
    LaunchedEffect(places.size) { if (places.size > count) Haptics.play(context, Feel.Medium); count = places.size }
    LaunchedEffect(starter.centre) { starter.centre?.let { search.setRegion(it.lat, it.lng, 0.1) } }

    fun toggle(p: Place) {
        val i = places.indexOfFirst { same(it, p) }
        if (i >= 0) { places.removeAt(i); return }
        if (full) return
        places.add(p)
        search.clear()
        if (places.size >= GOAL) { typing = false; focus.clearFocus() }
    }

    Column(Modifier.fillMaxSize().imePadding()) {
        Column(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (!tight) {
                Text(L("Name three places you love."), style = TypoStep.Large.style, color = Ember.ink, maxLines = 2,
                    modifier = Modifier.padding(horizontal = 4.dp).semantics { heading() })
                if (places.isEmpty()) Text(L("One is enough to start."), style = Typo.body, color = Ember.ink2, modifier = Modifier.padding(horizontal = 4.dp).offset(y = (-12).dp))
            }
            Slots(places) { toggle(it) }
            if (!full) Field(search, typing, { typing = it })
        }
        // Apple's map of what's found: Apple's terms let its places be listed only beside its own map. All three, once named.
        val pins = (if (full) places.toList() else search.items.take(12)).mapIndexed { i, p ->
            MapPin(p.id, p.lat, p.lng, PinFace.Been(p.experience), size = if (full) 34f else 26f, title = p.name, cluster = false)
        }
        val showMap = MapKitToken.on != false && (full || (searching && search.items.isNotEmpty()))
        Box(Modifier.padding(horizontal = Theme.margin.dp).fillMaxWidth().then(if (full) Modifier.weight(1f).padding(bottom = 16.dp) else Modifier.height(if (showMap) 120.dp else 1.dp))
            .clip(RoundedCornerShape(24.dp)).alpha(if (showMap) 1f else 0f)) {
            AppleMap(pins, LocalDark.current, Modifier.fillMaxSize(), control = map, still = true,
                start = framing(if (full) places.toList() else search.items.take(12)) ?: starter.centre)
        }
        if (!full) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 4.dp, bottom = 16.dp)) {
                if (searching) Results(search, places) { toggle(it) } else Tiles(starter, places) { toggle(it) }
            }
        }
        Box(Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp).navigationBarsPadding()) {
            if (places.isEmpty()) {
                if (!typing) TextLink(L("Skip for now"), Modifier.fillMaxWidth().heightIn(min = 44.dp)) { next() }
            } else if (!(typing && searching)) {
                EmberButton(if (places.size == 1) L("Rate it") else L("Rate these %lld", places.size)) { typing = false; focus.clearFocus(); next() }
            }
        }
    }
}

/** A frame round some places, with room for their pins. */
private fun framing(ps: List<Place>): MapRegion? {
    if (ps.isEmpty()) return null
    val lats = ps.map { it.lat }; val lngs = ps.map { it.lng }
    val dLat = max(0.01, (lats.max() - lats.min()) * 1.8); val dLng = max(0.01, (lngs.max() - lngs.min()) * 1.8)
    return MapRegion((lats.max() + lats.min()) / 2, (lngs.max() + lngs.min()) / 2, dLat, dLng)
}

@Composable
private fun Slots(places: List<Place>, toggle: (Place) -> Unit) {
    val stacked = LocalDensity.current.fontScale >= 1.6f
    val content: @Composable (Modifier) -> Unit = { m ->
        for (i in 0 until GOAL) Slot(places.getOrNull(i), m) { places.getOrNull(i)?.let(toggle) }
    }
    if (stacked) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { content(Modifier.fillMaxWidth()) }
    else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { content(Modifier.weight(1f)) }
}

@Composable
private fun Slot(p: Place?, modifier: Modifier, tap: () -> Unit) {
    val shape = RoundedCornerShape(18.dp)
    Box(modifier.heightIn(min = 88.dp).clip(shape).background(Ember.ink.copy(alpha = 0.045f)).border(1.dp, Ember.line, shape)) {
        AnimatedVisibility(p != null, enter = scaleIn(initialScale = 0.86f) + fadeIn(), exit = scaleOut(targetScale = 0.86f) + fadeOut()) {
            if (p != null) Column(Modifier.fillMaxWidth().heightIn(min = 88.dp).emberFill(shape, glow = false).rowPress { tap() }.padding(12.dp)) {
                Row {
                    ExperienceIcon(p.experience, Color.White, Modifier.size(15.dp))
                    Spacer(Modifier.weight(1f))
                    Icon(sf("xmark"), null, tint = Color.White.copy(alpha = 0.75f), modifier = Modifier.size(11.dp))
                }
                Spacer(Modifier.weight(1f).heightIn(min = 4.dp))
                Text(p.name, style = Typo.headline, color = Color.White, maxLines = 3)
            }
        }
    }
}

@Composable
private fun Field(search: PlaceSearch, typing: Boolean, setTyping: (Boolean) -> Unit) {
    val req = remember { FocusRequester() }
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).glass(CircleShape).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(sf("magnifyingglass"), null, tint = Ember.ink2, modifier = Modifier.size(18.dp))
        BasicTextField(search.query, { search.type(it) }, singleLine = true, textStyle = Typo.body.copy(color = Ember.ink),
            cursorBrush = SolidColor(Ember.ember), keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, autoCorrectEnabled = false),
            modifier = Modifier.weight(1f).focusRequester(req).onFocusChanged { setTyping(it.isFocused) },
            decorationBox = { inner -> if (search.query.isEmpty()) Text(L("Search any spot"), style = Typo.body, color = Ember.ink3); inner() })
        if (search.loading) CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp, color = Ember.ink2)
        else if (search.query.isNotBlank()) Icon(sf("xmark.circle.fill"), L("Clear"), tint = Ember.ink3, modifier = Modifier.size(20.dp).clickable { search.clear() })
    }
}

@Composable
private fun Results(search: PlaceSearch, places: List<Place>, toggle: (Place) -> Unit) {
    val found = search.items.take(12)
    if (found.isEmpty() && !search.loading) {
        Text(L("Nothing by that name. Try the area too, like “Monmouth Borough”."), style = Typo.secondary, color = Ember.ink2, modifier = Modifier.padding(horizontal = 4.dp))
    }
    found.forEachIndexed { i, p ->
        val on = places.any { same(it, p) }
        if (i > 0) Box(Modifier.fillMaxWidth().height(1.dp).background(Ember.line))
        Row(Modifier.fillMaxWidth().heightIn(min = 58.dp).rowPress { toggle(p) }.padding(horizontal = 8.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
            Box(Modifier.size(36.dp).background(p.experience.color.copy(alpha = 0.14f), CircleShape), contentAlignment = Alignment.Center) {
                ExperienceIcon(p.experience, Ember.ink, Modifier.size(18.dp))
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(p.name, style = Typo.headline, color = Ember.ink)
                Text(whereabouts(p), style = Typo.secondary, color = Ember.ink2, maxLines = 1)
            }
            Icon(sf(if (on) "checkmark.circle.fill" else "plus.circle"), null, tint = if (on) Ember.ember else Ember.ink3, modifier = Modifier.size(22.dp))
        }
    }
}

@Composable
private fun Tiles(starter: StarterModel, places: List<Place>, toggle: (Place) -> Unit) {
    if (starter.tiles.isEmpty()) return
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Text(if (starter.city.isEmpty()) L("Or tap ones you love") else L("Or tap ones you love in %@", L10n.city(starter.city)),
            style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2, modifier = Modifier.padding(horizontal = 4.dp))
        val across = if (LocalDensity.current.fontScale >= 1.6f) 1 else 2
        starter.tiles.take(12).chunked(across).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                row.forEach { t -> StarterTile(t.place, places.any { same(it, t.place) }, Modifier.weight(1f)) { toggle(t.place) } }
                repeat(across - row.size) { Spacer(Modifier.weight(1f)) }
            }
        }
    }
}

/** One well-known spot to tap: its kind, its name, its area. */
@Composable
fun StarterTile(place: Place, on: Boolean, modifier: Modifier = Modifier, tap: () -> Unit) {
    val shape = RoundedCornerShape(Corner.tile.dp)
    Column(modifier.heightIn(min = 118.dp).clip(shape)
        .then(if (on) Modifier.emberFill(shape, glow = false) else Modifier.background(Ember.ink.copy(alpha = 0.045f)).border(1.dp, Ember.line, shape))
        .rowPress { tap() }.padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row {
            ExperienceIcon(place.experience, if (on) Color.White else Ember.ink2, Modifier.size(18.dp))
            Spacer(Modifier.weight(1f))
            Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, tint = if (on) Color.White else Ember.ink3, modifier = Modifier.size(22.dp))
        }
        Spacer(Modifier.weight(1f).heightIn(min = 4.dp))
        Text(place.name, style = Typo.headline, color = if (on) Color.White else Ember.ink)
        Text((place.areaName ?: place.area).ifEmpty { loc(place.experience.single) }, style = Typo.caption,
            color = if (on) Color.White.copy(alpha = 0.85f) else Ember.ink2)
    }
}

// MARK: - 3. A verdict each

/** One place, the whole screen: its picture, its name and the heat slider. Let go and the next one comes. */
@Composable
private fun RateStep(pool: List<Place>, ratings: MutableMap<String, Rating>, next: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    // Back after leaving halfway: on to the first one without a verdict.
    var i by remember { mutableIntStateOf(pool.indexOfFirst { ratings[it.id] == null }.takeIf { it >= 0 } ?: 0) }
    var moving by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    val p = pool.getOrNull(i) ?: return
    fun settled(p: Place) {
        if (ratings[p.id] == null) return
        moving?.cancel()
        moving = scope.launch {
            // Long enough to see the word land, and to grab it again.
            delay(650)
            Haptics.verdictSaved(context)
            if (i + 1 < pool.size) i += 1 else next()
        }
    }
    AnimatedContent(p, transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(300)) }, label = "rate") { place ->
        Column(Modifier.fillMaxSize().padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 16.dp).navigationBarsPadding()) {
            Box(Modifier.weight(1f).heightIn(min = 60.dp).fillMaxWidth()) {
                PlaceThumb(place, Modifier.fillMaxSize(), side = 700.dp, cornerRadius = 28f, hero = true)
                if (pool.size > 1) Text(L("%lld of %lld", pool.indexOf(place) + 1, pool.size), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink,
                    modifier = Modifier.align(Alignment.TopEnd).padding(12.dp).glass(CircleShape, shadow = false).padding(horizontal = 16.dp, vertical = 7.dp))
            }
            Column(Modifier.padding(horizontal = 4.dp).padding(vertical = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(place.name, style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                Text(listOf(loc(place.experience.single), place.areaName ?: place.area, place.city).fold(listOf<String>()) { acc, s -> if (s.isNotEmpty() && s !in acc) acc + s else acc }.joinToString(", "),
                    style = Typo.secondary, color = Ember.ink2)
            }
            RatingSlider(ratings[place.id], { r -> if (r == null) ratings.remove(place.id) else ratings[place.id] = r },
                onTouch = { moving?.cancel() }, onSettle = { settled(place) })
            Text(L("Slide to choose a rating."), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth().padding(top = 16.dp))
        }
    }
}

// MARK: - 4. Your type so far

private fun earlyType(places: List<Place>): Pair<String, String> {
    val n = max(1, places.size).toDouble()
    fun share(e: Experience) = places.count { it.experience == e } / n
    if (places.size >= 2 && share(Experience.Bar) >= 0.5) return L("The Night Owl") to L("You mostly go to bars.")
    if (places.size >= 2 && share(Experience.Coffee) >= 0.5) return L("The Café Regular") to L("You mostly go to cafés.")
    if (share(Experience.Restaurant) >= 0.7) return L("The Table Hunter") to L("You mostly go to restaurants.")
    // The line only claims what you named: no nightcap for someone who said no bar.
    val every = share(Experience.Bar) > 0 && share(Experience.Coffee) > 0 && share(Experience.Restaurant) > 0
    return L("The All-Rounder") to (if (every) L("You like cafés, restaurants and bars.") else if (places.size < 2) L("This is a first guess, from one place.") else L("You like more than one kind of place."))
}

/** The metal card's colour for the early read, from the server's own palette. */
private fun archetypeKey(places: List<Place>): String {
    val t = earlyType(places).first
    return when (t) { L("The Night Owl") -> "night"; L("The Café Regular") -> "cafe"; L("The Table Hunter") -> "street"; else -> "cocktail" }
}

/** Your card is there from the first frame, dark. It warms, catches, lights from inside, and it's your eating type. */
@Composable
private fun RevealStep(places: List<Place>, ratings: Map<String, Rating>, next: () -> Unit) {
    val context = LocalContext.current
    val still = LocalReduceMotion.current
    val light = remember { Animatable(0f) }
    val heat = remember { Animatable(0f) }
    var words by remember { mutableStateOf(false) }
    var rest by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val type = earlyType(places)
    val name = Session.user?.displayName?.split(" ")?.firstOrNull() ?: ""
    val gather = 1450L

    fun settle() {
        scope.launch { launch { light.animateTo(1f, tween(500)) }; launch { heat.animateTo(0f, tween(500)) } }
        words = true; rest = true
    }
    LaunchedEffect(Unit) {
        if (still) { settle(); return@LaunchedEffect }
        Haptics.goingPro(context, 0.0, gather / 1000.0)
        // It warms as they land, then catches.
        launch { delay(350); launch { light.animateTo(0.35f, tween((gather - 350).toInt(), easing = Weight.EaseInSwift)) }; heat.animateTo(0.5f, tween((gather - 350).toInt(), easing = Weight.EaseInSwift)) }
        delay(gather)
        if (rest) return@LaunchedEffect
        launch { light.animateTo(1f, tween(300, easing = Weight.EaseOutSwift)) }
        launch { heat.animateTo(0f, tween(900, easing = Weight.EaseOutSwift)) }
        delay(450)
        words = true
        delay(600)
        rest = true
    }
    val wordsAlpha by animateFloatAsState(if (words) 1f else 0f, Weight.settle(), label = "w")
    val wordsY by animateDpAsState(if (words || still) 0.dp else 14.dp, Weight.settle(), label = "wy")
    val restAlpha by animateFloatAsState(if (rest) 1f else 0f, tween(400), label = "r")

    BoxWithConstraints(Modifier.fillMaxSize()) {
        val h = maxHeight.value
        val w = min(min(maxWidth.value - 2 * Theme.margin - 8, 300f), h * (if (h < 760) 0.28f else 0.32f))
        Column(Modifier.fillMaxSize()) {
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(bottom = 20.dp),
                verticalArrangement = Arrangement.spacedBy(20.dp)) {
                Box(Modifier.fillMaxWidth().padding(top = max(28f, h * 0.07f).dp), contentAlignment = Alignment.Center) {
                    Box(Modifier.width(w.dp).aspectRatio(MetalCardSize.RATIO)) {
                        MetalCard(archetypeKey(places), type.first, name, places.size, Modifier.fillMaxSize(), glow = light.value)
                        val shape = RoundedCornerShape((MetalCardSize.CORNER * w / MetalCardSize.WIDTH).dp)
                        // The dark lies over the art, the lettering and the edge alike, so they all come up together.
                        Box(Modifier.fillMaxSize().clip(shape).background(Color.Black.copy(alpha = 0.84f * (1 - light.value))))
                        Box(Modifier.fillMaxSize().clip(shape).graphicsLayer { alpha = heat.value }.drawWithContent {
                            drawRect(Brush.radialGradient(listOf(Color(0xF2FFF1E2), Ember.emberHi.copy(alpha = 0.75f), Ember.emberHi.copy(alpha = 0.3f)), radius = 200 * density), blendMode = BlendMode.Plus)
                        })
                    }
                }
                Column(Modifier.padding(horizontal = 4.dp).alpha(wordsAlpha).offset(y = wordsY), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(L("Your type so far"), style = Typo.caption.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    FitText(type.first, TypoStep.Hero.style, color = Ember.ember, minScale = 0.6f, maxLines = if (type.first.contains("-")) 1 else 2)
                    Text(type.second, style = Typo.body, color = Ember.ink2)
                }
                Text(if (places.size < 3) L("An early read. Every spot you add sharpens it.") else L("From %lld spots. Every one you add sharpens it.", places.size),
                    style = Typo.secondary, color = Ember.ink2, modifier = Modifier.padding(horizontal = 4.dp).alpha(restAlpha))
            }
            Box(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp).navigationBarsPadding()) {
                // Takes touches from the first frame, under a cover that fades. Tapped early, the card just lights at once.
                EmberButton(L("See my map")) { if (rest) next() else settle() }
                Box(Modifier.matchParentSize().background(Theme.ground.copy(alpha = 1 - restAlpha)))
            }
        }
    }
}

// MARK: - 5. Keep it

/** Your spots on the map, with the sign-in buttons or Later under them. */
@Composable
private fun SaveStep(count: Int, places: List<Place>, leaving: Boolean, signedIn: Boolean, settling: Boolean, done: () -> Unit) {
    // The busiest city, so one trip abroad doesn't zoom the map out to the whole planet.
    val main = places.groupBy { it.city }.maxByOrNull { it.value.size }?.value ?: places
    val cover by animateFloatAsState(if (leaving) 0f else 1f, tween(900), label = "cover")
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val frame = framing(main)?.let { f -> MapRegion(f.lat - f.dLat * 0.6, f.lng, f.dLat * 2.6, f.dLng * 1.4) }
        val pins = places.take(40).map { MapPin(it.id, it.lat, it.lng, PinFace.Been(it.experience), size = 26f, cluster = false) }
        if (MapKitToken.on != false) AppleMap(pins, LocalDark.current, Modifier.fillMaxSize(), still = true, start = frame)
        Box(Modifier.fillMaxSize().alpha(cover).background(Brush.verticalGradient(0.36f to Color.Transparent, 0.56f to Theme.ground.copy(alpha = 0.94f), 1f to Theme.ground)))
        Column(Modifier.align(Alignment.BottomStart).navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp).alpha(cover),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(if (count > 0) L("Keep your %lld spots.", count) else L("Keep your spots."), style = TypoStep.Large.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
            Text(L("Backed up, back on any phone you pick up next, and ready to swap with friends."), style = Typo.body, color = Ember.ink2)
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                when {
                    settling -> Box(Modifier.fillMaxWidth().heightIn(min = 58.dp), contentAlignment = Alignment.Center) { CircularProgressIndicator(Modifier.size(24.dp), color = Ember.ink2, strokeWidth = 2.dp) }
                    signedIn -> EmberButton(L("Show me my map")) { done() }
                    else -> {
                        SignInButtons()
                        TextLink(L("Later"), Modifier.fillMaxWidth().heightIn(min = 44.dp)) { done() }
                    }
                }
            }
        }
    }
}

/** "Sign in" from the first screen. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SignInSheet(onDismiss: () -> Unit) {
    ModalBottomSheet(onDismissRequest = onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = Theme.ground) {
        Column(Modifier.padding(horizontal = (Theme.margin + 4).dp).padding(bottom = 24.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(L("Welcome back."), style = TypoStep.Title.style, color = Ember.ink)
            Text(L("Sign in and your map comes straight back."), style = Typo.body, color = Ember.ink2)
            SignInButtons(returning = true)
        }
    }
}


