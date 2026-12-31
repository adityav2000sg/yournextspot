package com.adityavaidya.chili.app.showdown

import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.*
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.zIndex
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.app.place.PlaceDoors
import com.adityavaidya.chili.app.trips.CityPicker
import com.adityavaidya.chili.app.trips.Stage
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.art.RatingMark
import com.adityavaidya.chili.kit.map.AppleMap
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.adityavaidya.chili.kit.map.MapRegion
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlin.random.Random

/** Opens Showdown from anywhere: Home's round button, Friends' card, a code, a link. */
object ShowdownDoors {
    fun open(code: String? = null) = Showdown.open(code)
}

/** Showdown over everything, as the iPhone's full-screen cover. Lives beside the other pages (LogHost). */
@Composable
fun ShowdownHost() {
    FullCover(Showdown.presented, { Showdown.close() }) { ShowdownView() }
}

/** A clock in server time, ticking every `step` ms while the screen shows it. */
@Composable
private fun rememberNow(step: Long): Double {
    var now by remember { mutableDoubleStateOf(Showdown.now) }
    LaunchedEffect(step) { while (isActive) { now = Showdown.now; delay(step) } }
    return now
}

/** Chili Showdown, full screen. Each phase of the room has its own screen. */
@Composable
fun ShowdownView() {
    val sd = Showdown
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_START) sd.inFront = true else if (e == Lifecycle.Event.ON_STOP) sd.inFront = false }
        owner.lifecycle.addObserver(o)
        onDispose { owner.lifecycle.removeObserver(o); sd.inFront = true }
    }
    val room = sd.room
    val screen = when (room?.phase) {
        null -> if (sd.opening) "loading" else "start"
        SDPhase.Lobby -> "lobby"
        SDPhase.Swipe -> if (sd.me?.swiped == true || sd.swipedIDs.size >= room.deck.size) "waiting" else "swipe"
        SDPhase.Finals -> "finals"
        SDPhase.Done -> "done"
    }
    Box(Modifier.fillMaxSize().background(Theme.ground)) {
        // A plain, quick fade between steps: a slide plus fade made the winner screen lag mid-way.
        Crossfade(screen, animationSpec = tween(300, easing = Weight.EaseOutSwift), label = "phase") { s ->
            when (s) {
                "loading" -> SDLoading(L("Shuffling the deck…"))
                "start" -> SDStartScreen()
                "lobby" -> SDLobbyScreen()
                "waiting" -> SDWaitingScreen()
                "swipe" -> SDSwipeScreen()
                "finals" -> SDFinalsScreen()
                else -> SDWinnerScreen()
            }
        }
        if (room?.phase != SDPhase.Done) {
            Box(Modifier.statusBarsPadding().padding(start = Theme.margin.dp, top = 8.dp)) {
                IconCircle("xmark", L("Leave the game"), size = 44.dp) { sd.close() }
            }
        }
    }
    Alert(sd.error != null, { sd.error = null }, L("Hmm"), sd.error ?: "", listOf(DialogButton(L("OK"), ButtonKind.Cancel) { sd.error = null }))
}

/** The title between the close button and the edge; what scrolls under is gone before it reaches it. */
@Composable
private fun SDBar() {
    val ground = Theme.ground
    Box(Modifier.fillMaxWidth().background(ground).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().height(52.dp), Alignment.Center) {
            Text(L("Showdown"), Modifier.semantics { heading() }, style = Typo.headline, color = Ember.ink)
        }
        Box(Modifier.fillMaxWidth().height(16.dp).offset(y = 52.dp).background(Brush.verticalGradient(listOf(ground, ground.copy(alpha = 0f)))))
    }
}

/** `.staggerIn(i, step:)`: fades in after the ones before it. */
@Composable
private fun Modifier.staggerIn(index: Int, step: Double = 0.05): Modifier {
    var shown by rememberSaveable { mutableStateOf(false) }
    val a by animateFloatAsState(if (shown) 1f else 0f, tween(450, delayMillis = (min(index, 10) * step * 1000).toInt(), easing = Weight.EaseOutSwift), label = "in")
    LaunchedEffect(Unit) { shown = true }
    return this.graphicsLayer { alpha = a }
}

// MARK: - Start: host or join

@Composable
private fun SDStartScreen() {
    val sd = Showdown
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf(sd.savedName) }
    Column(Modifier.fillMaxSize()) {
        SDBar()
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp),
            Arrangement.spacedBy(24.dp)) {
            Column(Modifier.staggerIn(0), Arrangement.spacedBy(12.dp)) {
                Text(L("Can't decide where to go?"), style = TypoStep.Large.style, color = Ember.ink)
                Text(L("Everyone swipes, the top four fight it out, and Chili names a winner. About two minutes, no arguments."), style = Typo.body, color = Ember.ink2)
            }
            SDFaceOffArt(Modifier.height(210.dp).staggerIn(1))
            Column(Modifier.staggerIn(2).emberSurface(corner(Theme.radius)).padding(vertical = 8.dp)) {
                SDStep(1, L("Drop in your spots"), L("Your hit list goes in, plus places nearby that fit the mood."))
                SDStep(2, L("Swipe for 15 seconds"), L("Everyone at once. Right if you'd go, left if not."))
                SDStep(3, L("Vote in the face-offs"), L("Top four, head to head, live. Ties go to a coin flip."))
            }
            if (Session.user?.displayName == null) {
                Column(Modifier.staggerIn(3), Arrangement.spacedBy(8.dp)) {
                    Text(L("What should we call you?"), style = TypoStep.Group.style, color = Ember.ink)
                    BoxField(name, { name = it; sd.savedName = it.trim() }, L("Your first name"), caps = KeyboardCapitalization.Words, correct = false)
                }
            }
            SDCodeEntry(Modifier.staggerIn(4))
        }
        Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp).navigationBarsPadding()) {
            EmberButton(if (sd.busy) L("Shuffling the deck…") else L("Start a game"), icon = "flame.fill", enabled = !sd.busy) { scope.launch { sd.create() } }
        }
    }
}

/** "Got a code?": six boxes. A full code joins that game straight away, wherever its host is. */
@Composable
private fun SDCodeEntry(modifier: Modifier = Modifier) {
    val sd = Showdown
    val scope = rememberCoroutineScope()
    var code by remember { mutableStateOf("") }
    var focused by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }
    val focusManager = androidx.compose.ui.platform.LocalFocusManager.current
    Column(modifier, Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("Got a code?"), style = TypoStep.Group.style, color = Ember.ink)
            Text(L("Type a friend's code to join their game, from anywhere."), style = Typo.secondary, color = Ember.ink2)
        }
        Box(Modifier.fillMaxWidth().pressable(feel = null, shrink = false) { focus.requestFocus() }) {
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
                for (i in 0 until Showdown.codeLength) {
                    val ch = code.getOrNull(i)?.toString() ?: ""
                    val ring = focused && i == min(code.length, Showdown.codeLength - 1)
                    Box(Modifier.weight(1f).height(58.dp).emberSurface(corner(Corner.small)).border(2.dp, if (ring) Ember.ember else Color.Transparent, corner(Corner.small)), Alignment.Center) {
                        Text(ch, style = TypoStep.Title.style, color = Ember.ink)
                    }
                }
            }
            BasicTextField(code, { c ->
                val clean = c.uppercase().filter { it.isLetterOrDigit() }.take(Showdown.codeLength)
                code = clean
                if (clean.length == Showdown.codeLength) { focusManager.clearFocus(); scope.launch { sd.join(clean); code = "" } }
            }, Modifier.matchParentSize().alpha(0f).focusRequester(focus).onFocusChanged { focused = it.isFocused }.semantics { contentDescription = L("Friend's code") },
                keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false, keyboardType = KeyboardType.Ascii), singleLine = true)
        }
    }
}

@Composable
private fun SDStep(n: Int, title: String, text: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(34.dp).glass(CircleShape, shadow = false), Alignment.Center) { Text("$n", style = TypoStep.Group.style, color = Theme.primaryText) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(title, style = Typo.headline, color = Ember.ink)
            Text(text, style = Typo.secondary, color = Ember.ink2)
        }
    }
}

/** Two spots facing off, gently bobbing, with a VS seal between them. Straight edges only, nothing tilted. */
@Composable
private fun SDFaceOffArt(modifier: Modifier = Modifier) {
    val still = LocalReduceMotion.current
    var bob by remember { mutableStateOf(false) }
    val t by animateFloatAsState(if (bob) 1f else 0f, if (still) snap() else Weight.settle(), label = "bob")
    LaunchedEffect(Unit) { bob = true }
    val picks = (Store.wantToGo + Store.visits.map { it.place }).take(2)
    val ground = Theme.ground
    Box(modifier.fillMaxWidth(), Alignment.Center) {
        Row(horizontalArrangement = Arrangement.spacedBy((-16).dp), verticalAlignment = Alignment.CenterVertically) {
            ArtCard(picks.getOrNull(0), Experience.Restaurant, Modifier.offset(y = (8 * (1 - t)).dp))
            Box(Modifier.zIndex(2f).scale(0.96f + 0.04f * t).size(60.dp).emberFill(corner(Corner.tile), glow = false).border(5.dp, ground, corner(Corner.tile))
                .semantics { contentDescription = L("versus") }, Alignment.Center) {
                Icon(sf("bolt.fill"), null, Modifier.size(28.dp), tint = Color.White)
            }
            ArtCard(picks.getOrNull(1), Experience.Bar, Modifier.offset(y = (-8 * (1 - t)).dp))
        }
    }
}

@Composable
private fun ArtCard(p: Place?, fallback: Experience, modifier: Modifier) {
    Box(modifier.width(150.dp).height(180.dp).iosShadow(Ember.shadow.copy(alpha = 0.12f), 14.dp, 8.dp, shape = corner(Corner.card)).clip(corner(Corner.card)).background(Ember.ink.copy(alpha = 0.045f))) {
        if (p != null) PlaceThumb(p, Modifier.fillMaxSize(), side = 180.dp, cornerRadius = 0f, hero = true) else KindLight(fallback)
    }
}

/** A person in the game: their photo or own colour when they're a friend, else their initial on a steady colour. */
@Composable
private fun SDFace(name: String, size: Dp = 52.dp, ring: Color? = null) {
    val p = SDPlayer(name, name)
    Box(Modifier.size(size).then(if (ring != null) Modifier.padding(0.dp) else Modifier), Alignment.Center) {
        val f = Store.friend(named = name)
        if (f != null) Avatar(f, size) else Monogram(p.initial, p.hue, size)
        if (ring != null) Box(Modifier.requiredSize(size + 8.dp).border(3.dp, ring, CircleShape))
    }
}

// MARK: - Lobby: the code, who's in, the vibe, your picks

@Composable
private fun SDLobbyScreen() {
    val sd = Showdown
    val room = sd.room ?: run { SDLoading(L("Shuffling the deck…")); return }
    val scope = rememberCoroutineScope()
    var inviting by remember { mutableStateOf(false) }
    var pickingCity by remember { mutableStateOf(false) }
    var askingStart by remember { mutableStateOf(false) }
    // Apple's places come with Apple's map: a still one sits under the lobby, and the nearby look and the city search use it.
    val control = remember { AppleMapControl() }
    DisposableEffect(control) { AppleSearch.control = control; onDispose { if (AppleSearch.control === control) AppleSearch.control = null } }
    LaunchedEffect(control) { control.run(Stage.script) }
    LaunchedEffect(Unit) { sd.updateHere() }
    // The map is up now: the host's nearby look can run if it couldn't before.
    LaunchedEffect(sd.isHost) { if (sd.isHost && sd.nearbyPicks.isEmpty()) { delay(800); sd.findNearby(); sd.sendPicks() } }
    val owner = LocalLifecycleOwner.current
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e -> if (e == Lifecycle.Event.ON_RESUME) scope.launch { sd.updateHere() } }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    val dark = LocalDark.current

    fun awayKey(c: SDCity) = (listOf(c.name) + room.players.filter { it.away == true }.map { it.id }.sorted()).joinToString("|")
    /** Someone in the game is somewhere else, and nobody has said "play anyway" yet. */
    val unsettled = room.allHere == false && (room.city?.let { awayKey(it) !in sd.awayAccepted } ?: false)
    fun playAnyway() { val c = room.city ?: return; sd.awayAccepted = sd.awayAccepted + awayKey(c) }

    Box(Modifier.fillMaxSize()) {
        AppleMap(emptyList(), dark, Modifier.size(1.dp).alpha(0f), control = control, start = MapRegion(Store.city.lat, Store.city.lng, 0.1, 0.1), still = true)
        Column(Modifier.fillMaxSize()) {
            SDBar()
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).imePadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp),
                Arrangement.spacedBy(24.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Text(if (room.players.size == 1) L("Can't decide where to go?") else L("Where are we going?"), style = TypoStep.Large.style, color = Ember.ink)
                    if (room.players.size == 1) Text(L("Give friends your code, or type theirs. Everyone swipes, the top four face off, and Chili names a winner. About two minutes."),
                        style = Typo.secondary, color = Ember.ink2)
                }
                CityCard(room, unsettled, { pickingCity = true }, ::playAnyway)
                CodeCard(room) { inviting = true }
                AnimatedVisibility(room.players.size == 1, enter = fadeIn(tween(250)), exit = fadeOut(tween(250))) { SDCodeEntry() }
                Players(room)
                Vibes(room)
                Picks()
            }
            LobbyBottom(room) { if (unsettled) askingStart = true else scope.launch { sd.start() } }
        }
    }
    val cityName = room.city?.name
    Alert(askingStart, { askingStart = false }, cityName?.let { L("Not everyone's in %@. Play for %@ anyway?", it, it) } ?: L("Not everyone's in the same city. Play for it anyway?"), null, listOf(
        DialogButton(L("Play anyway")) { askingStart = false; playAnyway(); scope.launch { sd.start() } },
        DialogButton(L("Change city")) { askingStart = false; pickingCity = true },
        DialogButton(L("Cancel"), ButtonKind.Cancel) { askingStart = false },
    ))
    Sheet(pickingCity, { pickingCity = false }, Detent.Medium) { CityPicker(control, current = cityName) { c -> sd.setCity(c) } }
    Sheet(inviting, { inviting = false }) { SDInviteSheet { inviting = false } }
}

/** "Mei is in Dubai", "You're in Dubai", "Mei and Arjun are somewhere else". */
private fun awayLine(room: SDRoom): String {
    val sd = Showdown
    val away = room.players.filter { it.away == true }
    val p = away.singleOrNull()
    if (p == null) {
        val names = away.take(2).joinToString(", ") { if (it.id == sd.meID) L("you") else it.name }
        return if (away.size > 2) L("%@ and %lld more are somewhere else.", names, away.size - 2) else L("Elsewhere right now: %@.", names)
    }
    p.city?.let { city -> return if (p.id == sd.meID) L("You're in %@.", city) else L("%@ is in %@.", p.name, city) }
    return if (p.id == sd.meID) L("You're somewhere else.") else L("%@ is somewhere else.", p.name)
}

@Composable
private fun CityCard(room: SDRoom, unsettled: Boolean, pick: () -> Unit, playAnyway: () -> Unit) {
    val sd = Showdown
    val city = room.city
    if (city != null) {
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                Box(Modifier.size(40.dp).emberFill(CircleShape, glow = false), Alignment.Center) { Icon(sf("mappin.and.ellipse"), null, Modifier.size(18.dp), tint = Color.White) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(L("This Showdown is for"), style = Typo.secondary, color = Ember.ink2)
                    FitText(locCity(city.name), TypoStep.Section.style, color = Ember.ink)
                }
                if (sd.isHost) TextLink(L("Change city"), chevron = false, action = pick)
            }
            if (unsettled) {
                Hairline()
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(L("Not everyone's in %@", locCity(city.name)), style = Typo.headline, color = Ember.ink)
                    Text(L("%@ Every spot will be in %@. Play for %@ anyway?", awayLine(room), locCity(city.name), locCity(city.name)), style = Typo.secondary, color = Ember.ink2)
                }
                EmberButton(L("Continue"), height = 44.dp, action = playAnyway)
            }
        }
    } else if (sd.isHost) {
        // No location: the host can still say where.
        GlassButton(L("Pick the city"), icon = "mappin.and.ellipse", dark = false, action = pick)
    }
}

@Composable
private fun CodeCard(room: SDRoom, invite: () -> Unit) {
    val sd = Showdown
    val context = LocalContext.current
    Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.card)).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            if (sd.onMyCode) {
                Text(L("My code"), style = Typo.headline, color = Ember.link)
                Text(L("Friends type this under Got a code and land in your game, wherever they are. It never changes."), style = Typo.caption, color = Ember.ink2, textAlign = TextAlign.Center)
            } else {
                Text(sd.gameName, style = Typo.headline, color = Ember.link)
                Text(if (sd.isHost) L("Friends type this under Got a code to join, wherever they are.") else L("Pass this code on to bring more people in."),
                    style = Typo.caption, color = Ember.ink2, textAlign = TextAlign.Center)
            }
        }
        // Flexible: six fixed boxes would be wider than a small phone.
        Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
            room.code.forEachIndexed { i, ch ->
                Box(Modifier.weight(1f).height(64.dp).staggerIn(i, 0.07).glass(corner(Corner.tile), dark = false, shadow = false), Alignment.Center) {
                    FitText(ch.toString(), TypoStep.Large.style, color = Ember.ember, minScale = 0.5f)
                }
            }
        }
        sd.shareURL?.let { url ->
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                Box(Modifier.background(Color.White, corner(Corner.small)).padding(8.dp)) { QRCode(url, Modifier.size(92.dp)) }
                Text(L("Friends in the room see this game on their Chili. Anyone else can scan, type the code or tap your link."), Modifier.weight(1f), style = Typo.secondary, color = Ember.ink2)
            }
            // Invite friends gets the full width, so it never breaks onto two lines beside the others.
            if (Session.user != null && Store.friends.isNotEmpty()) EmberButton(L("Invite friends"), icon = "person.2.fill", action = invite)
            GlassButton(L("Send link"), icon = "paperplane.fill", height = 52.dp, wide = true, dark = false) {
                Leave.share(context, L("Where are we going? Join my Chili Showdown, code %@", room.code) + "\n" + url)
            }
        }
    }
}

@Composable
private fun Players(room: SDRoom) {
    val sd = Showdown
    val context = LocalContext.current
    var last by remember { mutableIntStateOf(room.players.size) }
    LaunchedEffect(room.players.size) { if (room.players.size != last) { Haptics.play(context, Feel.Light); last = room.players.size } }
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(if (room.players.size == 1) L("Just you so far") else L("%lld in the game", room.players.size), Modifier.weight(1f), style = TypoStep.Section.style, color = Ember.ink)
            Text(deckLine(room), style = Typo.secondary, color = Ember.ink2)
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(vertical = 8.dp, horizontal = 4.dp), Arrangement.spacedBy(16.dp), Alignment.Top) {
            for (p in room.players) {
                Column(Modifier.widthIn(min = 68.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    SDFace(p.name, 56.dp, if (p.id == room.hostId) Ember.ember else null)
                    Text(if (p.id == sd.meID) L("You") else p.name, style = Typo.caption.copy(fontWeight = FontWeight.Medium), color = Ember.ink, maxLines = 1)
                    Text(if (p.away == true) (p.city?.let(::locCity) ?: L("Away")) else if (p.offered == 0) L("Picking…") else L("%lld in", p.offered), style = Typo.caption, color = Ember.ink2, maxLines = 1)
                }
            }
            Column(Modifier.widthIn(min = 68.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Box(Modifier.size(56.dp).background(Ember.wash, CircleShape), Alignment.Center) { Icon(sf("plus"), null, Modifier.size(20.dp), tint = Ember.ink2) }
                Text(L("Waiting"), style = Typo.secondary, color = Ember.ink2, maxLines = 1)
            }
        }
    }
}

private fun deckLine(room: SDRoom): String {
    val n = min(12, room.players.sumOf { it.offered } + room.nearbyCount)
    return if (n == 0) L("Deck's empty") else L("%lld spots in the deck", n)
}

@Composable
private fun Vibes(room: SDRoom) {
    val sd = Showdown
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(L("What's the mood?"), style = TypoStep.Section.style, color = Ember.ink)
            if (sd.findingNearby) Spinner(Modifier.padding(start = 8.dp))
        }
        if (sd.isHost) {
            Flow(spacing = 8.dp) {
                for (v in SDVibe.all) Chip(loc(v.id), selected = sd.vibe == v) { sd.chooseVibe(v) }
            }
            Text(room.city?.let { L("We'll add up to ten places in %@ that fit, on top of everyone's hit lists.", it.name) } ?: L("We'll add up to ten places near you that fit, on top of everyone's hit lists."),
                style = Typo.secondary, color = Ember.ink2)
        } else {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip(loc(room.vibe), selected = true)
                Text(sd.host?.let { L("%@ picks the mood", it.name) } ?: L("The host picks the mood"), style = Typo.secondary, color = Ember.ink2)
            }
        }
    }
}

@Composable
private fun Picks() {
    val sd = Showdown
    val pickable = sd.pickable
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Row(verticalAlignment = Alignment.Bottom) {
                Text(L("Stack the deck"), Modifier.weight(1f), style = TypoStep.Section.style, color = Ember.ink)
                if (pickable.isNotEmpty()) Text(L("%lld of 8 in", sd.myPicks.size), style = Typo.secondary, color = Ember.ink2)
            }
            if (pickable.isNotEmpty()) Text(L("Tick spots from your list to sneak them into the game. Everyone still swipes, so no promises."), style = Typo.secondary, color = Ember.ink2)
        }
        if (pickable.isEmpty()) {
            Text(L("Nothing on your list to sneak in yet. Save spots you want to try and you can stack the deck next time."),
                Modifier.fillMaxWidth().emberSurface(corner(Corner.tile)).padding(16.dp), style = Typo.secondary, color = Ember.ink2)
        } else {
            Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) {
                for (p in pickable) {
                    val on = p.id in sd.myPicks
                    Row(Modifier.fillMaxWidth().pressable(feel = Feel.Selection, shrink = false) { sd.togglePick(p) }
                        .semantics { contentDescription = if (on) L("Take %@ out of the deck", p.name) else L("Add %@ to the deck", p.name) }
                        .padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        PlaceThumb(p, Modifier.size(48.dp), side = 48.dp, cornerRadius = 12f)
                        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                            Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                            Text(if (Store.visited(p)) L("Been, %@", p.subtitle) else p.subtitle, style = Typo.secondary, color = Ember.ink2)
                        }
                        Crossfade(on, label = "tick") { o ->
                            Box(Modifier.size(32.dp).background(if (o) Ember.yes else Ember.ink.copy(alpha = 0.08f), CircleShape), Alignment.Center) {
                                Icon(sf(if (o) "checkmark" else "plus"), null, Modifier.size(15.dp), tint = if (o) Color.White else Ember.ink)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun LobbyBottom(room: SDRoom, start: () -> Unit) {
    val sd = Showdown
    Column(Modifier.bottomGround().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp).navigationBarsPadding(),
        Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
        if (sd.isHost) {
            EmberButton(if (room.players.size == 1) L("Start anyway") else L("Start the showdown"), icon = "flame.fill", enabled = !sd.busy, action = start)
            if (room.players.size == 1) Text(L("Works solo too, but it's better with company."), style = Typo.caption, color = Ember.ink2)
        } else {
            Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).glass(Capsule, dark = false, shadow = false), Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) {
                SDDots()
                Text(sd.host?.let { L("Waiting for %@ to start", it.name) } ?: L("Waiting for the host to start"), style = Typo.headline, color = Ember.ink)
            }
        }
    }
}

/** Three dots that fade in and out while we wait on someone. Nothing moves, so Reduce Motion keeps them. */
@Composable
private fun SDDots(color: Color = Theme.primary) {
    val t = rememberInfiniteTransition(label = "dots")
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
        for (i in 0 until 3) {
            val a by t.animateFloat(0.25f, 1f, infiniteRepeatable(tween(600, easing = Weight.EaseInOutSwift), RepeatMode.Reverse, StartOffset(i * 200)), label = "d$i")
            Box(Modifier.size(7.dp).alpha(a).background(color, CircleShape))
        }
    }
}

// MARK: - Swipe round: 15 seconds, everyone at once

@Composable
private fun SDSwipeScreen() {
    val sd = Showdown
    val room = sd.room ?: return
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val left = room.deck.filter { it.id !in sd.swipedIDs }
    val dragX = remember { Animatable(0f) }
    val dragY = remember { Animatable(0f) }
    var leaving by remember { mutableStateOf<Pair<String, Boolean>?>(null) }
    val leaveX = remember { Animatable(0f) }
    val hint = (dragX.value / 120f / context.resources.displayMetrics.density).coerceIn(-1f, 1f)

    fun decide(c: SDCard, yes: Boolean) {
        if (leaving != null) return
        Haptics.play(context, Feel.Medium)
        scope.launch {
            leaving = c.id to yes
            leaveX.snapTo(dragX.value)
            launch { dragX.snapTo(0f); dragY.snapTo(0f) }
            sd.swipe(c, yes)
            leaveX.animateTo(if (yes) 1500f else -1500f, tween(400, easing = Weight.EaseOutSwift))
            leaving = null
        }
    }

    Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 4.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
        SwipeHeader(room)
        Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 20.dp), Alignment.Center) {
            // The card on its way out, over the rest.
            val gone = leaving?.let { (id, _) -> room.deck.firstOrNull { it.id == id } }
            val stack = left.take(3)
            stack.withIndex().reversed().forEach { (i, c) ->
                key(c.id) {
                    val s by animateFloatAsState(1f - i * 0.05f, Weight.bounce(0.4f, 0.15f), label = "s")
                    val y by animateDpAsState((i * 16).dp, Weight.bounce(0.4f, 0.15f), label = "y")
                    SDSwipeCard(c, if (i == 0) hint else 0f, i == 0, Modifier
                        .zIndex((10 - i).toFloat())
                        .offset(y = y)
                        .scale(s)
                        .alpha(if (i == 2) 0.6f else 1f)
                        .then(if (i == 0) Modifier
                            .offset { IntOffset(dragX.value.roundToInt(), dragY.value.roundToInt()) }
                            .pointerInput(c.id) {
                                var velocity = 0f; var lastT = 0L; var lastX = 0f
                                detectDragGestures(
                                    onDragStart = { velocity = 0f; lastT = System.nanoTime(); lastX = dragX.value },
                                    onDragEnd = {
                                        val w = dragX.value / density
                                        val predicted = w + velocity / density * 0.25f
                                        if (abs(w) > 110 || abs(predicted) > 260) decide(c, w > 0)
                                        else scope.launch { launch { dragX.animateTo(0f, Weight.bounce(0.35f, 0.4f)) }; dragY.animateTo(0f, Weight.bounce(0.35f, 0.4f)) }
                                    },
                                    onDragCancel = { scope.launch { dragX.animateTo(0f); dragY.animateTo(0f) } },
                                ) { change, amount ->
                                    change.consume()
                                    scope.launch { dragX.snapTo(dragX.value + amount.x); dragY.snapTo(dragY.value + amount.y * 0.25f) }
                                    val t = System.nanoTime(); val dt = (t - lastT) / 1e9f
                                    if (dt > 0) velocity = (dragX.value - lastX) / dt
                                    lastT = t; lastX = dragX.value
                                }
                            } else Modifier))
                }
            }
            if (gone != null) SDSwipeCard(gone, 0f, true, Modifier.zIndex(20f).offset { IntOffset(leaveX.value.roundToInt(), 0) }.alpha((1f - abs(leaveX.value) / 1500f).coerceIn(0f, 1f)))
        }
        Row(Modifier.fillMaxWidth().padding(bottom = 12.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp, Alignment.CenterHorizontally)) {
            SwipeButton("xmark", L("Nah"), false) { left.firstOrNull()?.let { decide(it, false) } }
            SwipeButton("heart.fill", L("I'd go"), true) { left.firstOrNull()?.let { decide(it, true) } }
        }
    }
}

@Composable
private fun SwipeHeader(room: SDRoom) {
    val sd = Showdown
    val now = rememberNow(200)
    var total by remember(room.swipeEndsAt) { mutableDoubleStateOf(max(1000.0, (room.swipeEndsAt ?: sd.now) - sd.now)) }
    val leftMs = max(0.0, (room.swipeEndsAt ?: now) - now)
    val whole = max(max(total, leftMs), 1000.0)
    val frac by animateFloatAsState((leftMs / whole).toFloat(), tween(200, easing = LinearEasing), label = "ring")
    var sent by remember(room.swipeEndsAt) { mutableStateOf(false) }
    LaunchedEffect(leftMs <= 0) { if (leftMs <= 0 && !sent) { sent = true; sd.sendSwipes() } }
    val ringOff = Ember.ink.copy(alpha = 0.1f)
    val ringOn = if (leftMs < 8000) Ember.ember else Ember.ink
    // Beside the X, which floats over the top left corner.
    Row(Modifier.fillMaxWidth().padding(start = (Theme.margin + 44 + 12).dp, end = Theme.margin.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(L("Would you go?"), style = TypoStep.Section.style, color = Ember.ink)
            Text(L("%lld of %lld, %@", min(sd.swipedIDs.size + 1, room.deck.size), room.deck.size, loc(room.vibe)), style = Typo.secondary, color = Ember.ink2)
        }
        Box(Modifier.size(54.dp), Alignment.Center) {
            Canvas(Modifier.fillMaxSize()) {
                val w = 6.dp.toPx()
                drawCircle(ringOff, size.minDimension / 2 - w / 2, style = Stroke(w))
                drawArc(ringOn, -90f, 360f * frac, false, topLeft = Offset(w / 2, w / 2), size = androidx.compose.ui.geometry.Size(size.width - w, size.height - w), style = Stroke(w, cap = StrokeCap.Round))
            }
            Text("${ceil(leftMs / 1000).toInt()}", style = TypoStep.Group.style, color = Ember.ink)
        }
    }
}

@Composable
private fun SwipeButton(icon: String, label: String, hot: Boolean, action: () -> Unit) {
    Column(Modifier.pressable(feel = null, action = action), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        // "I'd go" is the hot one: an ember circle that glows. "Nah" is glass.
        if (hot) Box(Modifier.size(74.dp).emberFill(CircleShape), Alignment.Center) { Icon(sf(icon), null, Modifier.size(28.dp), tint = Color.White) }
        else Box(Modifier.size(74.dp).glass(CircleShape, dark = false, shadow = false), Alignment.Center) { Icon(sf(icon), null, Modifier.size(28.dp), tint = Ember.ink) }
        Text(label, style = Typo.secondary.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
    }
}

@Composable
private fun SDSwipeCard(card: SDCard, hint: Float, top: Boolean, modifier: Modifier = Modifier) {
    val shape = corner(Corner.hero)
    Box(modifier.aspectRatio(0.72f).iosShadow(Ember.shadow.copy(alpha = 0.18f), 18.dp, 10.dp, shape = shape).clip(shape).background(Theme.inkOnLight)
        .border(3.dp, Ember.ember.copy(alpha = max(0f, hint)), shape)) {
        PlaceThumb(card.place, Modifier.fillMaxSize(), side = 350.dp, cornerRadius = 0f, hero = true, words = 0.5f)
        SameInBothModes {
            Column(Modifier.align(Alignment.BottomStart).padding(20.dp).alpha(if (top) 1f else 0f), Arrangement.spacedBy(8.dp)) {
                val fromLine = if (card.from.size == 1) L("On %@'s hit list", card.from[0]) else L("On %lld hit lists", card.from.size)
                Row(Modifier.glass(Capsule, dark = true, shadow = false).padding(horizontal = 12.dp, vertical = 8.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                    Icon(sf(if (card.from.isNotEmpty()) "bookmark.fill" else "location.fill"), null, Modifier.size(14.dp), tint = Color.White)
                    Text(if (card.from.isNotEmpty()) fromLine else L("Nearby"), style = scaled(15f, FontWeight.SemiBold), color = Color.White)
                }
                FullName(card.name, step = TypoStep.Large, color = Color.White)
                card.had?.let { had ->
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(sf("fork.knife"), null, Modifier.size(14.dp), tint = Color.White)
                        Text(had, style = Typo.secondary, color = Color.White, maxLines = 2)
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(card.line, Modifier.weight(1f, fill = false), style = Typo.secondary.copy(fontWeight = FontWeight.Medium), color = Color.White, maxLines = 2)
                    card.verdict?.let { r ->
                        Row(Modifier.background(Color.White.copy(alpha = 0.18f), Capsule).padding(horizontal = 8.dp, vertical = 4.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
                            RatingMark(r, 16.dp)
                            Text(r.word, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Color.White, maxLines = 1)
                        }
                    }
                }
            }
        }
        // What it is, always: the kind of spot and its cuisine, so nobody swipes blind.
        Row(Modifier.align(Alignment.TopCenter).padding(top = 16.dp).alpha(if (top && hint == 0f) 1f else 0f).background(card.experience.color, Capsule)
            .padding(horizontal = 12.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
            Icon(sf(card.experience.icon), null, Modifier.size(14.dp), tint = card.experience.onColor)
            Text(listOfNotNull(card.experience.single, card.cuisine).joinToString(", ") { loc(it) }, style = scaled(15f, FontWeight.SemiBold), color = card.experience.onColor)
        }
        // Which way you're leaning: an ember pill for yes, a dark one for nah. Level, never stamped on.
        Box(Modifier.align(Alignment.TopStart).padding(20.dp).alpha(max(0f, hint)).height(42.dp).emberFill(Capsule).padding(horizontal = 16.dp), Alignment.Center) {
            Text(L("I'd go"), style = scaled(17f, FontWeight.Bold, 1.8f), color = Color.White)
        }
        Box(Modifier.align(Alignment.TopEnd).padding(20.dp).alpha(max(0f, -hint)).height(42.dp).background(Color.Black.copy(alpha = 0.62f), Capsule).padding(horizontal = 16.dp), Alignment.Center) {
            Text(L("Nah"), style = scaled(17f, FontWeight.Bold, 1.8f), color = Color.White)
        }
    }
}

/** Done swiping before the clock: watch the others finish. */
@Composable
private fun SDWaitingScreen() {
    val sd = Showdown
    val room = sd.room ?: return
    val context = LocalContext.current
    val now = rememberNow(1000)
    val done = room.players.count { it.swiped }
    var last by remember { mutableIntStateOf(done) }
    LaunchedEffect(done) { if (done > last) Haptics.play(context, Feel.Success); last = done }
    val width = LocalConfiguration.current.screenWidthDp.dp
    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Spacer(Modifier.weight(1f))
        Text(L("Votes are in."), style = TypoStep.Large.style, color = Ember.ink)
        Spacer(Modifier.height(24.dp))
        Text(if (room.players.size <= 1) L("Tallying your picks.") else L("Waiting on the slowpokes."), style = Typo.body, color = Ember.ink2)
        Spacer(Modifier.height(24.dp))
        // Scrolls sideways when the group is big, so six faces never push past a small phone's edge.
        Row(Modifier.horizontalScroll(rememberScrollState()).widthIn(min = width - 40.dp).padding(horizontal = 4.dp), Arrangement.spacedBy(16.dp, Alignment.CenterHorizontally)) {
            for (p in room.players) {
                val ok = p.swiped || p.id == sd.meID
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.alpha(if (ok) 1f else 0.55f)) {
                        SDFace(p.name, 58.dp)
                        Box(Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp).background(Theme.ground, CircleShape)) {
                            Crossfade(ok, label = "ok") { o -> Icon(sf(if (o) "checkmark.circle.fill" else "ellipsis.circle.fill"), null, Modifier.size(24.dp), tint = if (o) Theme.primary else Ember.ink3) }
                        }
                    }
                    Text(if (p.id == sd.meID) L("You") else p.name, style = Typo.secondary.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
                }
            }
        }
        Spacer(Modifier.height(24.dp))
        val s = ceil(max(0.0, (room.swipeEndsAt ?: now) - now) / 1000).toInt()
        Text(if (s > 0) L("Round closes in %llds", s) else L("Counting…"), style = Typo.secondary, color = Ember.ink2)
        Spacer(Modifier.weight(2f))
    }
}

// MARK: - Finals: head to head, live votes

@Composable
private fun SDFinalsScreen() {
    val sd = Showdown
    val room = sd.room ?: return
    val now = rememberNow(100)
    val i = room.currentMatchIndex ?: max(0, room.matches.size - 1)
    val m = room.matches.getOrNull(i)
    val waiting = m?.let { now < it.startsAt } ?: true
    Column(Modifier.fillMaxSize().statusBarsPadding().padding(top = 48.dp, start = Theme.margin.dp, end = Theme.margin.dp, bottom = 12.dp).navigationBarsPadding(),
        verticalArrangement = Arrangement.spacedBy(16.dp)) {
        val finalRound = room.matches.size == 1 || i == 2
        val name = if (finalRound) L("The final") else L("Semi-final %lld", i + 1)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (waiting && i == 0) L("The top four") else name, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
            Text(if (waiting) L("Get ready…") else L("Tap the one you want. Everyone's voting live."), style = Typo.secondary, color = Ember.ink2)
        }
        val a = m?.let { room.card(it.a) }; val b = m?.let { room.card(it.b) }
        if (m != null && a != null && b != null) {
            val step = when {
                waiting && i > 0 -> "result"
                waiting && i == 0 -> "board"
                else -> "faceoff$i"
            }
            Crossfade(step, Modifier.weight(1f), tween(450), label = "finals") { s ->
                when {
                    s == "result" -> SDMatchResult(room, room.matches[i - 1])
                    s == "board" -> SDLeaderboard(room)
                    else -> SDFaceOff(m, a, b, !waiting, now) { sd.vote(it) }
                }
            }
        }
    }
}

/** After the swipes: who made the cut, by how many likes. */
@Composable
private fun SDLeaderboard(room: SDRoom) {
    Column(Modifier.fillMaxSize(), verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        room.finalists.forEachIndexed { i, id ->
            val c = room.card(id) ?: return@forEachIndexed
            Row(Modifier.fillMaxWidth().staggerIn(i, 0.12).emberSurface(corner(Corner.tile)).padding(12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                Text("${i + 1}", Modifier.width(26.dp), style = TypoStep.Section.style, color = Theme.primaryText)
                PlaceThumb(c.place, Modifier.size(56.dp), side = 56.dp, cornerRadius = 14f)
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(c.name, style = Typo.headline, color = Ember.ink, maxLines = 3)
                    Text(c.line, style = Typo.secondary, color = Ember.ink2, maxLines = 2)
                }
                Text(L("%lld yeses", room.tally[id] ?: 0), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            }
        }
        val cut = room.deck.size - room.finalists.size
        if (cut > 0) Text(L("%lld spots didn't make it. Brutal.", cut), Modifier.padding(top = 8.dp), style = Typo.secondary, color = Ember.ink2)
    }
}

/** Who went through, and by how much. */
@Composable
private fun SDMatchResult(room: SDRoom, match: SDMatch) {
    val context = LocalContext.current
    LaunchedEffect(match.winner) { if (match.winner != null) Haptics.play(context, Feel.Success) }
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Spacer(Modifier.weight(1f))
        room.card(match.winner)?.let { w ->
            Box(Modifier.size(250.dp, 290.dp).iosShadow(Ember.shadow.copy(alpha = 0.15f), 18.dp, 10.dp, shape = corner(Corner.hero)).clip(corner(Corner.hero))) {
                PlaceThumb(w.place, Modifier.fillMaxSize(), side = 290.dp, cornerRadius = 0f, hero = true)
            }
            Text(if (match.coinFlip) L("Dead heat. The coin flip says this one goes through.") else L("Goes through, %lld to %lld.", max(match.votesA, match.votesB), min(match.votesA, match.votesB)),
                style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
        }
        Spacer(Modifier.weight(2f))
    }
}

@Composable
private fun SDFaceOff(match: SDMatch, a: SDCard, b: SDCard, live: Boolean, now: Double, vote: (String) -> Unit) {
    val context = LocalContext.current
    val total = max(1.0, match.endsAt - match.startsAt)
    val left = max(0.0, match.endsAt - now)
    val votes = match.votesA + match.votesB
    LaunchedEffect(votes) { if (votes > 0) Haptics.play(context, Feel.Light) }
    val ground = Theme.ground
    Column(Modifier.fillMaxSize()) {
        FaceOffSide(match, a, match.votesA, live, vote, Modifier.weight(1f))
        Box(Modifier.fillMaxWidth().height(30.dp).zIndex(2f), Alignment.Center) {
            Box(Modifier.fillMaxWidth().height(6.dp).background(Ember.ink.copy(alpha = 0.1f), Capsule)) {
                Box(Modifier.fillMaxWidth((left / total).toFloat().coerceIn(0f, 1f)).fillMaxHeight().background(Ember.ember, Capsule))
            }
            Box(Modifier.requiredSize(54.dp).emberFill(corner(Corner.tile), glow = false).border(5.dp, ground, corner(Corner.tile)).semantics { contentDescription = L("versus") }, Alignment.Center) {
                Icon(sf("bolt.fill"), null, Modifier.size(24.dp), tint = Color.White)
            }
        }
        FaceOffSide(match, b, match.votesB, live, vote, Modifier.weight(1f))
    }
}

@Composable
private fun FaceOffSide(match: SDMatch, c: SDCard, votes: Int, live: Boolean, vote: (String) -> Unit, modifier: Modifier) {
    val mine = match.myVote == c.id
    val decided = match.winner != null
    val won = match.winner == c.id
    // Not switched off once you've voted: a button that's off is drawn pale, and so were your choice and the winner.
    val open = live && match.myVote == null
    val shape = corner(Corner.card)
    val scale by animateFloatAsState(if (won) 1.02f else 1f, Weight.bounce(0.35f, 0.35f), label = "won")
    val ring by animateFloatAsState(if (mine) 1f else 0f, Weight.bounce(0.35f, 0.35f), label = "mine")
    val colour = c.colour
    Box(modifier.fillMaxWidth().scale(scale).alpha(if (decided && !won) 0.4f else 1f).clip(shape)
        .then(if (open) Modifier.pressable(feel = Feel.Firm) { vote(c.id) } else Modifier)
        .semantics { contentDescription = "${c.name}, ${c.line}, " + if (decided) (if (won) L("%lld votes, winner", votes) else L("%lld votes, out", votes)) else L("%lld votes", votes) }) {
        PlaceThumb(c.place, Modifier.fillMaxSize(), side = 360.dp, cornerRadius = 0f, hero = true, words = 0.4f)
        Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(16.dp), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                FullName(c.name, step = TypoStep.Title, color = Color.White)
                Text(c.line, Modifier.alpha(0.85f), style = Typo.secondary, color = Color.White, maxLines = 2)
            }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
                    repeat(min(votes, 8)) { Box(Modifier.size(18.dp).background(Color.White, CircleShape).border(3.dp, colour, CircleShape)) }
                }
                Text("$votes", style = TypoStep.Title.style, color = Color.White)
            }
        }
        if (ring > 0f) {
            Box(Modifier.matchParentSize().alpha(ring).border(5.dp, Ember.ember, shape))
            // A cream line inside the red one: on a red card without a photo, red alone doesn't show.
            Box(Modifier.matchParentSize().padding(5.dp).alpha(ring).border(2.dp, Ember.cream, corner(Corner.card - 5)))
            Row(Modifier.align(Alignment.TopEnd).padding(16.dp).alpha(ring).background(Ember.cream, Capsule).padding(horizontal = 12.dp, vertical = 8.dp),
                Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
                Icon(sf("checkmark"), null, Modifier.size(14.dp), tint = Ember.emberLo)
                Text(L("Your vote"), style = scaled(15f, FontWeight.SemiBold), color = Ember.emberLo)
            }
        }
    }
}

// MARK: - Winner

/** "Tonight" only after 5 pm. */
private fun winnerWhen(): String {
    val h = LocalTime.now().hour
    return if (h < 11) L("This morning, you're going to") else if (h < 17) L("This afternoon, you're going to") else L("Tonight, you're going to")
}

private fun subline(room: SDRoom, w: SDCard): String {
    val final = room.matches.lastOrNull()
    val score = final?.let { L("%lld to %lld", max(it.votesA, it.votesB), min(it.votesA, it.votesB)) } ?: ""
    if (final?.coinFlip == true) return L("Won the final on a coin flip. Fate has spoken.")
    // One voter: no score to speak of.
    if (room.players.size <= 1 || (final?.let { it.votesA + it.votesB <= 1 } ?: true)) return L("Your call. No take-backs.")
    val r = w.verdict
    if (r != null && r.raw >= Rating.GoBack.raw) return L("Won the final %@. Someone here already rates it %@.", score, r.word.lowercase())
    return L("Won the final %@. No take-backs.", score)
}

@Composable
private fun SDWinnerScreen() {
    val sd = Showdown
    val room = sd.room
    val w = room?.card(room.winner)
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    if (room == null || w == null) {
        // The room came back without its winner card: never leave people stuck on a blank screen.
        Box(Modifier.fillMaxSize().background(Ember.char), Alignment.Center) {
            Column(Modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(L("That's a wrap"), style = TypoStep.Large.style, color = Ember.ink)
                Text(L("We couldn't load the winner. Everyone's phone has it too."), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
                GlassButton(L("Done"), Modifier.width(160.dp), dark = false, wide = true) { sd.close() }
            }
        }
        return
    }
    val place = w.place
    var shown by remember { mutableStateOf(false) }
    var fire by remember { mutableStateOf(false) }
    val a by animateFloatAsState(if (shown) 1f else 0f, tween(300, easing = Weight.EaseOutSwift), label = "shown")
    LaunchedEffect(Unit) {
        // A quick fade in; the fireworks only once the screen has settled, so the two never compete.
        shown = true
        delay(700)
        fire = true
        Haptics.play(context, Feel.Success)
    }
    /** An iPhone SE: the photo gives up room so the words never do. */
    val short = LocalConfiguration.current.screenHeightDp < 700
    var saved by remember { mutableStateOf(Store.isSaved(place)) }
    Box(Modifier.fillMaxSize().background(Ember.char)) {
        Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            Spacer(Modifier.heightIn(min = 48.dp).weight(1f))
            Text(winnerWhen(), Modifier.alpha(a), style = Typo.secondary, color = Ember.ink2)
            Box(Modifier.padding(vertical = 20.dp), Alignment.Center) {
                // Fireworks behind the photo, never part of the layout or in the way of a tap.
                Fireworks(fire, Modifier.requiredSize(400.dp, 420.dp))
                Box(Modifier.alpha(a).size(if (short) 260.dp else 320.dp, if (short) 240.dp else 340.dp).clip(corner(Corner.hero)).border(3.dp, Ember.ember, corner(Corner.hero))) {
                    com.adityavaidya.chili.kit.art.PlaceHero(place, place.name, place.subtitle, Modifier.fillMaxSize(), height = if (short) 240.dp else 340.dp)
                }
            }
            Text(subline(room, w), Modifier.padding(horizontal = 32.dp).padding(top = 8.dp).alpha(a), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
            Spacer(Modifier.heightIn(min = 20.dp).weight(1f))
            Column(Modifier.alpha(a).padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    EmberButton(L("Directions"), Modifier.weight(1f), icon = "arrow.triangle.turn.up.right.diamond.fill") {
                        runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://www.google.com/maps/dir/?api=1&destination=${place.lat},${place.lng}"))) }
                    }
                    GlassButton(L("Book it"), Modifier.weight(1f), icon = "calendar.badge.plus", height = 52.dp, wide = true, dark = false) { scope.launch { book(context, place) } }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    GlassButton(L("Share"), Modifier.weight(1f), icon = "square.and.arrow.up", height = 52.dp, wide = true, dark = false) { PlaceDoors.share(place, null) }
                    GlassButton(if (saved) L("On your list") else L("Save it"), Modifier.weight(1f), icon = if (saved) "bookmark.fill" else "bookmark", height = 52.dp, wide = true, dark = false) {
                        if (!saved) { Store.setHitList(place, true); saved = true }
                    }
                }
                Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(12.dp)) {
                    if (sd.isHost) QuietButton(L("Play again"), height = 44.dp) { scope.launch { sd.playAgain() } }
                    QuietButton(L("Done"), height = 44.dp) { sd.close() }
                }
            }
        }
    }
}

/** The place's own website if Apple Maps has one, otherwise a search for booking it. */
private suspend fun book(context: android.content.Context, p: Place) {
    val found = AppleSearch.search(p.name, MapRegion(p.lat, p.lng, 0.004, 0.004), 0.004)?.firstOrNull { it.name == p.name }
    val url = found?.url?.takeIf { it.isNotEmpty() } ?: ("https://www.google.com/search?q=" + Uri.encode("${p.name} ${p.city} book a table"))
    runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
}

/**
 * Fireworks behind the winner, as the iPhone's (Vortex's fireworks): rockets rise from the bottom, burst into sparks that
 * start white and turn pink, blue, green, orange or cyan, fall a little, and shrink away. Four seconds, then they fade.
 */
@Composable
private fun Fireworks(on: Boolean, modifier: Modifier = Modifier) {
    class Spark(var x: Float, var y: Float, var vx: Float, var vy: Float, var age: Float, val life: Float, val size: Float, val hue: Int, val rocket: Boolean)
    val ramp = remember { listOf(Color(0xFFFF2D92), Color(0xFF0A84FF), Color(0xFF30D158), Color(0xFFFF9F0A), Color(0xFF64D2FF)) }
    val sparks = remember { ArrayList<Spark>() }
    var frame by remember { mutableLongStateOf(0L) }
    var visible by remember { mutableStateOf(false) }
    val fade by animateFloatAsState(if (visible) 1f else 0f, if (visible) tween(300, easing = Weight.EaseInSwift) else tween(1200, easing = Weight.EaseOutSwift), label = "fw")
    LaunchedEffect(on) {
        if (!on) return@LaunchedEffect
        visible = true
        var last = 0L; var sinceRocket = 1f; val began = System.nanoTime()
        while (isActive) {
            val t = withFrameNanos { it }
            val dt = if (last == 0L) 0f else ((t - last) / 1e9f).coerceAtMost(0.05f)
            last = t
            val running = (t - began) / 1e9f
            if (running > 4f) visible = false
            if (running < 4f) { sinceRocket += dt; if (sinceRocket >= 0.5f) { sinceRocket = 0f
                val ang = Math.toRadians(-90.0 + Random.nextDouble(-30.0, 30.0)); val sp = 1.5f + Random.nextFloat() * 1.5f - 0.75f
                sparks += Spark(0.5f, 1f, (cos(ang) * sp).toFloat(), (sin(ang) * sp).toFloat(), 0f, 1f, 0.15f, 0, true) } }
            val born = ArrayList<Spark>()
            val it = sparks.iterator()
            while (it.hasNext()) {
                val s = it.next()
                s.age += dt
                if (s.age >= s.life) {
                    it.remove()
                    if (s.rocket) { val hue = Random.nextInt(ramp.size); repeat(110) {
                        val a = Random.nextDouble(0.0, Math.PI * 2); val sp = 0.5f * Random.nextFloat() * 2f
                        born += Spark(s.x, s.y, (cos(a) * sp).toFloat(), (sin(a) * sp).toFloat(), 0f, 1f, 0.15f + (Random.nextFloat() - 0.5f) * 0.1f, hue, false) } }
                    continue
                }
                val damping = if (s.rocket) 2f else 4f
                s.vx *= (1f - damping * dt).coerceAtLeast(0f); s.vy *= (1f - damping * dt).coerceAtLeast(0f)
                if (!s.rocket) s.vy += 1.5f * dt
                s.x += s.vx * dt; s.y += s.vy * dt
            }
            sparks += born
            frame = t
            if (running > 5.3f && sparks.isEmpty()) break
        }
    }
    Canvas(modifier.alpha(fade)) {
        frame
        val unit = 32.dp.toPx()
        for (s in sparks) {
            val p = s.age / s.life
            val c = if (s.rocket) Color.White else androidx.compose.ui.graphics.lerp(Color.White, ramp[s.hue], (p * 2f).coerceAtMost(1f))
            val r = unit * s.size / 2 * (if (s.rocket) 1f else 1f - p)
            if (s.rocket) {
                // Stretched along its way up, as Vortex's stretch factor draws it.
                val len = r * 4
                val mag = kotlin.math.sqrt(s.vx * s.vx + s.vy * s.vy).coerceAtLeast(0.001f)
                drawLine(c, Offset(s.x * size.width, s.y * size.height), Offset(s.x * size.width - s.vx / mag * len, s.y * size.height - s.vy / mag * len), r * 2, StrokeCap.Round, blendMode = BlendMode.Plus)
            } else drawCircle(c, r, Offset(s.x * size.width, s.y * size.height), blendMode = BlendMode.Plus)
        }
    }
}

// MARK: - Invite friends: a push to the friends you pick

@Composable
private fun ColumnScope.SDInviteSheet(done: () -> Unit) {
    val sd = Showdown
    val scope = rememberCoroutineScope()
    var picked by remember { mutableStateOf(setOf<String>()) }
    var sending by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf<String?>(null) }
    SheetBar("")
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(vertical = 12.dp)) {
        Poster(L("Who's coming?"), Modifier.padding(bottom = 16.dp))
        for (f in Store.friends) {
            val on = f.id in picked
            Row(Modifier.fillMaxWidth().rowPress { picked = if (on) picked - f.id else picked + f.id }.padding(vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Avatar(f, 40.dp)
                Text(f.name, Modifier.weight(1f), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
                Crossfade(on, label = "tick") { o ->
                    Box(Modifier.size(32.dp).background(if (o) Ember.yes else Ember.ink.copy(alpha = 0.08f), CircleShape), Alignment.Center) {
                        Icon(sf(if (o) "checkmark" else "plus"), null, Modifier.size(15.dp), tint = if (o) Color.White else Ember.ink)
                    }
                }
            }
            Hairline()
        }
        note?.let { Text(it, Modifier.padding(top = 16.dp), style = scaled(15f, cap = 1.8f), color = Ember.mark) }
    }
    Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
        EmberButton(if (sending) L("Sending…") else if (picked.isEmpty()) L("Pick who to invite") else L("Invite %lld", picked.size), enabled = picked.isNotEmpty() && !sending) {
            sending = true
            scope.launch {
                try {
                    sd.invite(picked.toList())
                    Store.banner = L("Invite sent")
                    done()
                } catch (e: Exception) {
                    // The server's own words: "Join the game first.", "The game's already started.", or too many.
                    note = (e as? ApiError.Server)?.text ?: L("Couldn't send just now. Try again.")
                }
                sending = false
            }
        }
    }
}

// MARK: - The way in, from Friends

/** Friends: the Showdown as a card like Clink's, with a faint giant "VS". */
@Composable
fun ShowdownEntryCard(onCode: (() -> Unit)? = null) = SameInBothModes {
    Box(Modifier.fillMaxWidth().clip(corner(Corner.hero)).background(Ember.yes)) {
        Text("VS", Modifier.align(Alignment.TopEnd).offset(x = 30.dp, y = (-10).dp).semantics { contentDescription = "" }, style = Typo.fixedDisplay(170f), color = Color.White.copy(alpha = 0.06f), maxLines = 1, softWrap = false)
        Column(Modifier.fillMaxWidth().padding(24.dp), Arrangement.spacedBy(16.dp)) {
            Text(L("Showdown"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Color.White.copy(alpha = 0.82f))
            Text(L("Can't decide where to go?"), style = TypoStep.Large.style, color = Color.White)
            Text(L("Everyone swipes, the top four fight it out, and Chili names a winner."), style = Typo.body, color = Color.White.copy(alpha = 0.82f))
            Row(Modifier.padding(top = 8.dp), Arrangement.spacedBy(12.dp)) {
                CreamButton(L("Start one")) { Showdown.open() }
                if (onCode != null) GlassButton(L("Got a code?"), height = 44.dp, dark = true, action = onCode)
            }
        }
    }
}

/** While a game is being set up or joined: the bolt, breathing, and a line saying what's happening. */
@Composable
private fun SDLoading(text: String) {
    val still = LocalReduceMotion.current
    val s by rememberInfiniteTransition(label = "load").animateFloat(if (still) 1f else 0.94f, if (still) 1f else 1.06f, infiniteRepeatable(tween(900, easing = Weight.EaseInOutSwift), RepeatMode.Reverse), label = "s")
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
        Box(Modifier.size(84.dp).scale(s).emberFill(corner(Corner.card)), Alignment.Center) { Icon(sf("bolt.fill"), null, Modifier.size(38.dp), tint = Color.White) }
        Text(text, style = Typo.headline, color = Ember.ink2)
    }
}
