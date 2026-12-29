package com.adityavaidya.chili.ui

import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Directions
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.NearMe
import androidx.compose.material.icons.filled.Restaurant
import androidx.compose.material.icons.filled.Send
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.collectAsState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.SDCard
import com.adityavaidya.chili.data.SDMatch
import com.adityavaidya.chili.data.SDRoom
import com.adityavaidya.chili.data.SDVibe
import com.adityavaidya.chili.data.Showdown
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.cityName
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.time.LocalTime
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.roundToInt
import kotlin.math.sin

// Chili Showdown, full screen, like ShowdownView.swift. Each phase of the room has its own screen.

@Composable
fun ShowdownScreen(nav: Nav, code: String? = null, demoStage: String? = null) {
    val sd = Showdown
    LaunchedEffect(code) { sd.open(code, demoStage) }
    fun leave() { sd.close(); nav.pop() }
    BackHandler { leave() }
    val room = sd.room
    val phase = when {
        room == null -> if (sd.opening) "loading" else "start"
        room.phase == "swipe" && (sd.me?.swiped == true || sd.swipedIds.size >= room.deck.size) -> "waiting"
        else -> room.phase
    }
    Box(Modifier.fillMaxSize().background(E.char)) {
        AnimatedContent(phase, transitionSpec = { fadeIn(tween(300)) togetherWith fadeOut(tween(300)) }, label = "phase") { p ->
            Box(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding()) {
                when (p) {
                    "loading" -> SDLoading("Shuffling the deck…")
                    "start" -> SDStart()
                    "lobby" -> SDLobby()
                    "swipe" -> SDSwipe()
                    "waiting" -> SDWaiting()
                    "finals" -> SDFinals()
                    "done" -> SDWinner(nav) { leave() }
                }
            }
        }
        if (phase != "done") Box(
            Modifier.statusBarsPadding().align(Alignment.TopEnd).padding(end = 16.dp, top = 6.dp).size(36.dp)
                .glass(CircleShape, dark = false, shadow = false).press({ leave() }, scale = 0.9f),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.Close, "Leave the game", tint = E.ink2, modifier = Modifier.size(18.dp)) }
    }
    sd.error?.let { msg ->
        AlertDialog({ sd.error = null }, containerColor = E.solidGlass, title = { Text("Hmm", color = E.ink) }, text = { Text(msg, color = E.ink2) },
            confirmButton = { TextButton({ sd.error = null }) { Text("OK", color = E.link) } })
    }
}

// ---------- Start: host or join ----------

@Composable
private fun SDStart() {
    val sd = Showdown
    val me = ChiliApp.store.me.collectAsState().value
    var name by remember { mutableStateOf(sd.savedName) }
    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(top = 48.dp, bottom = 120.dp), verticalArrangement = Arrangement.spacedBy(28.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("Showdown", style = Typo.headline, color = E.primaryText)
                Text("Can't decide where to go?", style = display(40f, -1.2f), color = E.ink)
                Text("Everyone swipes, the top four fight it out, and Chili names a winner. About two minutes, no arguments.", style = Typo.body, color = E.ink2)
            }
            FaceOffArt(Modifier.fillMaxWidth().height(210.dp))
            Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(22.dp)).padding(vertical = 6.dp)) {
                Step(1, "Drop in your spots", "Your hit list goes in, plus places nearby that fit the mood.")
                Step(2, "Swipe for 15 seconds", "Everyone at once. Right if you'd go, left if not.")
                Step(3, "Vote in the face-offs", "Top four, head to head, live. Ties go to a coin flip.")
            }
            if (me?.displayName == null) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text("What should we call you?", style = Typo.headline, color = E.ink)
                Field(name, { name = it.take(30); sd.savedName = it.trim() }, "Your first name")
            }
            CodeEntry()
        }
        EmberButton(if (sd.busy) "Shuffling the deck…" else "Start a game", Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(E.char).padding(horizontal = 16.dp).padding(top = 10.dp, bottom = 6.dp),
            enabled = !sd.busy, icon = Icons.Filled.LocalFireDepartment) { sd.create() }
    }
}

/** "Got a code?": six boxes. A full code joins that game straight away, wherever its host is. */
@Composable
private fun CodeEntry() {
    val scope = rememberCoroutineScope()
    var code by remember { mutableStateOf("") }
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text("Got a code?", style = display(24f, -0.5f), color = E.ink)
            Text("Type a friend's code to join their game, from anywhere.", style = Typo.subheadline, color = E.ink2)
        }
        BasicTextField(
            code,
            { c -> val clean = c.uppercase().filter { it.isLetterOrDigit() }.take(Showdown.CODE_LENGTH); code = clean
                if (clean.length == Showdown.CODE_LENGTH) scope.launch { Showdown.join(clean); code = "" } },
            keyboardOptions = KeyboardOptions(capitalization = KeyboardCapitalization.Characters, autoCorrectEnabled = false),
            cursorBrush = SolidColor(Color.Transparent),
            decorationBox = { _ ->
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    repeat(Showdown.CODE_LENGTH) { i ->
                        val ch = code.getOrNull(i)?.toString() ?: ""
                        Box(
                            Modifier.weight(1f).height(58.dp).emberSurface(RoundedCornerShape(14.dp))
                                .border(2.dp, if (i == minOf(code.length, Showdown.CODE_LENGTH - 1)) Color(0xFFFF8E5E) else Color.Transparent, RoundedCornerShape(14.dp)),
                            contentAlignment = Alignment.Center,
                        ) { Text(ch, style = display(30f), color = E.ink) }
                    }
                }
            },
        )
    }
}

@Composable
private fun Step(n: Int, title: String, text: String) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(Modifier.size(34.dp).glass(CircleShape, dark = false, shadow = false), contentAlignment = Alignment.Center) { Text("$n", style = display(18f), color = E.primaryText) }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, style = Typo.headline, color = E.ink)
            Text(text, style = Typo.subheadline, color = E.ink2)
        }
    }
}

/** Two spots facing off, gently bobbing, with a bolt between them. Straight edges only, nothing tilted. */
@Composable
private fun FaceOffArt(modifier: Modifier) {
    val store = ChiliApp.store
    val picks = (store.wantToGo.collectAsState().value + store.visits.collectAsState().value.map { it.place }).distinctBy { it.key }.take(2)
    val bob by rememberInfiniteTransition(label = "bob").animateFloat(-1f, 1f, infiniteRepeatable(tween(1600), RepeatMode.Reverse), label = "b")
    Row(modifier, horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        ArtCard(picks.getOrNull(0), Modifier.offset(y = (bob * -6).dp))
        Box(
            Modifier.offset(x = 0.dp).padding(horizontal = 0.dp).size(60.dp).scale(1f + bob * 0.05f).graphicsLayer { translationX = 0f }
                .border(5.dp, E.char, RoundedCornerShape(18.dp)).clip(RoundedCornerShape(18.dp)).emberFill(RoundedCornerShape(18.dp), glow = false),
            contentAlignment = Alignment.Center,
        ) { Icon(Icons.Filled.Bolt, "versus", tint = Color.White, modifier = Modifier.size(30.dp)) }
        ArtCard(picks.getOrNull(1), Modifier.offset(y = (bob * 6).dp))
    }
}

@Composable
private fun ArtCard(p: PlaceDto?, modifier: Modifier) {
    Column(modifier.width(150.dp).shadow(14.dp, RoundedCornerShape(20.dp)).clip(RoundedCornerShape(20.dp)).background(E.card)) {
        if (p != null) PlaceThumb(p, Modifier.fillMaxWidth().height(130.dp), corner = 0.dp, hero = true)
        else Box(Modifier.fillMaxWidth().height(130.dp).background(Ember.ember.copy(alpha = 0.85f)), contentAlignment = Alignment.Center) { Icon(Icons.Filled.Restaurant, null, tint = Color.White) }
        Text(p?.name ?: "Restaurant", style = Typo.subheadlineBold, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(10.dp))
    }
}

/** A person in the game: their initial on a steady colour. */
@Composable
private fun Face(name: String, size: androidx.compose.ui.unit.Dp, ring: Color? = null) {
    Box(Modifier.size(size + if (ring != null) 10.dp else 0.dp).then(if (ring != null) Modifier.border(3.dp, ring, CircleShape) else Modifier), contentAlignment = Alignment.Center) {
        Avatar(name, name, size)
    }
}

// ---------- Lobby ----------

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SDLobby() {
    val sd = Showdown
    val room = sd.room ?: return SDLoading("Shuffling the deck…")
    val context = LocalContext.current
    val signedIn = ChiliApp.store.signedIn.collectAsState().value
    val friends = ChiliApp.store.friends.collectAsState().value.friends
    var inviting by remember { mutableStateOf(false) }
    val haptic = LocalHapticFeedback.current
    LaunchedEffect(room.players.size) { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
    Box(Modifier.fillMaxSize()) {
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(top = 48.dp, bottom = 140.dp), verticalArrangement = Arrangement.spacedBy(26.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Kicker("Showdown")
                Text(if (room.players.size == 1) "Can't decide where to go?" else "Where are we going?", style = display(38f, -1f), color = E.ink)
                if (room.players.size == 1) Text("Give friends your code, or type theirs. Everyone swipes, the top four face off, and Chili names a winner. About two minutes.", style = Typo.subheadline, color = E.ink2)
            }
            // The code card.
            Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(26.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(16.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(if (sd.onMyCode) "My code" else "${sd.host?.name ?: "This"}'s game", style = Typo.headline, color = E.primaryText)
                    Text(
                        if (sd.onMyCode) "Friends type this under Got a code and land in your game, wherever they are. It never changes."
                        else if (sd.isHost) "Friends type this under Got a code to join, wherever they are." else "Pass this code on to bring more people in.",
                        style = Typo.caption, color = E.ink2, textAlign = TextAlign.Center,
                    )
                }
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    room.code.forEach { ch ->
                        Box(Modifier.weight(1f).height(64.dp).glass(RoundedCornerShape(16.dp), dark = false, shadow = false), contentAlignment = Alignment.Center) {
                            Text("$ch", style = display(44f).copy(brush = hot()))
                        }
                    }
                }
                sd.shareUrl?.let { url ->
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        QrCode(url, Modifier.size(108.dp).clip(RoundedCornerShape(14.dp)).background(Color.White).padding(8.dp))
                        Text("Friends in the room see this game on their Chili. Anyone else can scan, type the code or tap your link, from any city.", style = Typo.subheadline, color = E.ink2)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (signedIn && friends.isNotEmpty()) EmberButton("Invite friends", Modifier.weight(1f), icon = Icons.Filled.Groups, height = 48.dp, wide = true) { inviting = true }
                        GlassButton("Send link", Modifier.weight(1f), icon = Icons.Filled.Send, height = 48.dp, wide = true, dark = false) {
                            context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "Where are we going? Join my Chili Showdown, code ${room.code}: $url"), null))
                        }
                    }
                }
            }
            if (room.players.size == 1) CodeEntry()
            // Who's in.
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Row(verticalAlignment = Alignment.Bottom) {
                    Text(if (room.players.size == 1) "Just you so far" else "${room.players.size} in the game", style = display(24f, -0.5f), color = E.ink, modifier = Modifier.weight(1f))
                    val n = minOf(12, room.players.sumOf { it.offered } + room.nearbyCount)
                    Text(if (n == 0) "Deck's empty" else "$n spots in the deck", style = Typo.subheadline, color = E.ink2)
                }
                Row(Modifier.horizontalScroll(rememberScrollState()).padding(vertical = 6.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
                    room.players.forEach { p ->
                        Column(Modifier.width(68.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Face(p.name, 56.dp, if (p.id == room.hostId) Color(0xFFFF8E5E) else null)
                            Text(if (p.id == sd.meId) "You" else p.name, style = Typo.sys(12f, FontWeight.Medium), color = E.ink, maxLines = 1)
                            Text(if (p.offered == 0) "Picking…" else "${p.offered} in", style = Typo.caption, color = E.ink2)
                        }
                    }
                    Column(Modifier.width(68.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        val dash = E.ink.copy(alpha = 0.25f)
                        Box(Modifier.size(56.dp), contentAlignment = Alignment.Center) {
                            Canvas(Modifier.fillMaxSize()) { drawCircle(dash, style = Stroke(2.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 5.dp.toPx())))) }
                            Icon(Icons.Filled.Add, null, tint = E.primaryText, modifier = Modifier.size(20.dp))
                        }
                        Text("Waiting", style = Typo.caption, color = E.ink2)
                    }
                }
            }
            // The mood.
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text("What's the mood?", style = display(24f, -0.5f), color = E.ink)
                if (sd.isHost) {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        SDVibe.all.forEach { v -> Chip(v.id, sd.vibe == v) { sd.pickVibe(v) } }
                    }
                    Text("We'll add up to ten places near you that fit, on top of everyone's hit lists.", style = Typo.subheadline, color = E.ink2)
                } else Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Chip(room.vibe, true) {}
                    Text("${sd.host?.name ?: "The host"} picks the mood", style = Typo.subheadline, color = E.ink2)
                }
            }
            // Stack the deck.
            val pickable = sd.pickable
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Row(verticalAlignment = Alignment.Bottom) {
                        Text("Stack the deck", style = display(24f, -0.5f), color = E.ink, modifier = Modifier.weight(1f))
                        if (pickable.isNotEmpty()) Text("${sd.myPicks.size} of 8 in", style = Typo.subheadline, color = E.ink2)
                    }
                    if (pickable.isNotEmpty()) Text("Tick spots from your list to sneak them into the game. Everyone still swipes, so no promises.", style = Typo.subheadline, color = E.ink2)
                }
                if (pickable.isEmpty()) Text("Nothing on your list to sneak in yet. Save spots you want to try and you can stack the deck next time.", style = Typo.subheadline, color = E.ink2,
                    modifier = Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(18.dp)).padding(16.dp))
                else Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(18.dp))) {
                    val visited = ChiliApp.store.visits.collectAsState().value.map { it.place.key }.toSet()
                    pickable.forEach { p ->
                        val on = p.key in sd.myPicks
                        Row(Modifier.fillMaxWidth().rowPress { sd.togglePick(p) }.padding(horizontal = 14.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            PlaceThumb(p, Modifier.size(48.dp), corner = 12.dp)
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                                Text(if (p.key in visited) "Been, ${p.subtitle}" else p.subtitle, style = Typo.caption, color = E.ink2, maxLines = 1)
                            }
                            Box(Modifier.size(32.dp).clip(CircleShape).then(if (on) Modifier.background(Ember.fill) else Modifier.background(E.ink.copy(alpha = 0.08f))), contentAlignment = Alignment.Center) {
                                Icon(if (on) Icons.Filled.Check else Icons.Filled.Add, if (on) "Take ${p.name} out of the deck" else "Add ${p.name} to the deck", tint = if (on) Color.White else E.ink, modifier = Modifier.size(16.dp))
                            }
                        }
                    }
                }
            }
        }
        // Bottom: start, or wait for the host.
        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(E.char).padding(horizontal = 16.dp).padding(top = 10.dp, bottom = 6.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (sd.isHost) {
                EmberButton(if (room.players.size == 1) "Start anyway" else "Start the showdown", Modifier.fillMaxWidth(), enabled = !sd.busy, icon = Icons.Filled.LocalFireDepartment) { sd.start() }
                if (room.players.size == 1) Text("Works solo too, but it's better with company.", style = Typo.caption, color = E.ink2)
            } else Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).glass(RoundedCornerShape(50), dark = false, shadow = false), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.Center) {
                Dots(); Spacer(Modifier.width(10.dp))
                Text("Waiting for ${sd.host?.name ?: "the host"} to start", style = Typo.headline, color = E.ink)
            }
        }
    }
    if (inviting) InviteDialog { inviting = false }
}

@Composable
private fun InviteDialog(onDismiss: () -> Unit) {
    val friends = ChiliApp.store.friends.collectAsState().value.friends
    val picked = remember { androidx.compose.runtime.mutableStateListOf<String>() }
    val scope = rememberCoroutineScope()
    var note by remember { mutableStateOf<String?>(null) }
    var sending by remember { mutableStateOf(false) }
    AlertDialog(
        onDismiss, containerColor = E.char,
        title = { Poster("Who's coming?", kicker = "Showdown", size = 30f) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                friends.forEach { f ->
                    val on = f.id in picked
                    Row(Modifier.fillMaxWidth().rowPress { if (on) picked.remove(f.id) else picked.add(f.id) }.padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        Avatar(f.name, f.id, 40.dp)
                        Text(f.name, style = Typo.body, color = E.ink, modifier = Modifier.weight(1f), maxLines = 1)
                        Box(Modifier.size(32.dp).clip(CircleShape).then(if (on) Modifier.background(Ember.fill) else Modifier.background(E.ink.copy(alpha = 0.08f))), contentAlignment = Alignment.Center) {
                            Icon(if (on) Icons.Filled.Check else Icons.Filled.Add, null, tint = if (on) Color.White else E.ink, modifier = Modifier.size(16.dp))
                        }
                    }
                    Hairline()
                }
                note?.let { Text(it, style = Typo.sys(14f), color = E.link, modifier = Modifier.padding(top = 14.dp)) }
            }
        },
        confirmButton = {
            EmberButton(if (sending) "Sending…" else if (picked.isEmpty()) "Pick who to invite" else "Invite ${picked.size}", enabled = picked.isNotEmpty() && !sending) {
                sending = true
                scope.launch {
                    try { Showdown.invite(picked.toList()); onDismiss() } catch (e: com.adityavaidya.chili.data.ApiException) { note = e.message ?: "Couldn't send just now. Try again." }
                    sending = false
                }
            }
        },
    )
}

@Composable
private fun QrCode(text: String, modifier: Modifier) {
    val bmp = remember(text) {
        val m = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, 256, 256)
        Bitmap.createBitmap(m.width, m.height, Bitmap.Config.ARGB_8888).apply {
            for (x in 0 until m.width) for (y in 0 until m.height) setPixel(x, y, if (m[x, y]) android.graphics.Color.BLACK else android.graphics.Color.WHITE)
        }.asImageBitmap()
    }
    Image(bmp, "Scan to join", modifier)
}

/** Three dots that breathe while we wait on someone. */
@Composable
private fun Dots(color: Color = E.primary) {
    val t = rememberInfiniteTransition(label = "dots")
    Row(horizontalArrangement = Arrangement.spacedBy(5.dp)) {
        repeat(3) { i ->
            val a by t.animateFloat(0.25f, 1f, infiniteRepeatable(tween(600, delayMillis = i * 200), RepeatMode.Reverse), label = "d$i")
            Box(Modifier.size(7.dp).alpha(a).clip(CircleShape).background(color))
        }
    }
}

/** A ticking clock in server time, for the swipe round and the face-offs. */
@Composable
private fun rememberNow(stepMs: Long): Double {
    var now by remember { mutableLongStateOf(0L) }
    LaunchedEffect(Unit) { while (true) { now = System.currentTimeMillis(); delay(stepMs) } }
    return if (now == 0L) Showdown.now else Showdown.now
}

// ---------- Swipe round ----------

@Composable
private fun SDSwipe() {
    val sd = Showdown
    val room = sd.room ?: return
    val left = room.deck.filter { it.id !in sd.swipedIds }
    val scope = rememberCoroutineScope()
    val dragX = remember { Animatable(0f) }
    val dragY = remember { Animatable(0f) }
    val haptic = LocalHapticFeedback.current
    var total by remember(room.swipeEndsAt) { mutableStateOf(maxOf(1000.0, (room.swipeEndsAt ?: sd.now) - sd.now)) }
    fun decide(c: SDCard, yes: Boolean) {
        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
        scope.launch {
            dragX.animateTo(if (yes) 1400f else -1400f, tween(220))
            sd.swipe(c, yes)
            dragX.snapTo(0f); dragY.snapTo(0f)
        }
    }
    Column(Modifier.fillMaxSize().padding(top = 52.dp), verticalArrangement = Arrangement.spacedBy(18.dp)) {
        val now = rememberNow(200)
        val leftMs = maxOf(0.0, (room.swipeEndsAt ?: now) - now)
        LaunchedEffect(leftMs <= 0) { if (leftMs <= 0) sd.sendSwipes() }
        Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            val hot = Ember.fill; val inkC = E.ink; val track = E.ink.copy(alpha = 0.1f)
            val frac = (leftMs / maxOf(total, leftMs, 1000.0)).toFloat()
            Box(Modifier.size(54.dp), contentAlignment = Alignment.Center) {
                Canvas(Modifier.fillMaxSize().padding(3.dp)) {
                    drawCircle(track, style = Stroke(6.dp.toPx()))
                    if (leftMs < 8000) drawArc(hot, -90f, 360f * frac, false, style = Stroke(6.dp.toPx(), cap = StrokeCap.Round))
                    else drawArc(inkC, -90f, 360f * frac, false, style = Stroke(6.dp.toPx(), cap = StrokeCap.Round))
                }
                Text("${ceil(leftMs / 1000).toInt()}", style = display(20f), color = E.ink)
            }
            Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text("Would you go?", style = display(26f), color = E.ink)
                Text("${minOf(sd.swipedIds.size + 1, room.deck.size)} of ${room.deck.size} · ${room.vibe}", style = Typo.subheadline, color = E.ink2)
            }
        }
        Box(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 20.dp), contentAlignment = Alignment.Center) {
            left.take(3).withIndex().reversed().forEach { (i, c) ->
                val top = i == 0
                val hint = if (top) (dragX.value / 120f / 2.75f).coerceIn(-1f, 1f) else 0f
                SwipeCard(
                    c, hint, top,
                    Modifier.graphicsLayer {
                        val s = 1f - i * 0.05f; scaleX = s; scaleY = s
                        translationY = i * 16.dp.toPx() + (if (top) dragY.value else 0f)
                        translationX = if (top) dragX.value else 0f
                        alpha = if (i == 2) 0.6f else 1f
                    }.then(if (top) Modifier.pointerInput(c.id) {
                        detectDragGestures(
                            onDragEnd = {
                                if (abs(dragX.value) > 110.dp.toPx()) decide(c, dragX.value > 0)
                                else scope.launch { launch { dragX.animateTo(0f, spring(0.6f)) }; dragY.animateTo(0f, spring(0.6f)) }
                            },
                        ) { change, d -> change.consume(); scope.launch { dragX.snapTo(dragX.value + d.x); dragY.snapTo(dragY.value + d.y * 0.25f) } }
                    } else Modifier),
                )
            }
        }
        Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), horizontalArrangement = Arrangement.spacedBy(22.dp, Alignment.CenterHorizontally)) {
            SwipeButton(Icons.Filled.Close, "Nah", false) { left.firstOrNull()?.let { decide(it, false) } }
            SwipeButton(Icons.Filled.Favorite, "I'd go", true) { left.firstOrNull()?.let { decide(it, true) } }
        }
    }
}

@Composable
private fun SwipeButton(icon: ImageVector, label: String, hot: Boolean, onClick: () -> Unit) {
    Column(Modifier.press(onClick, scale = 0.92f), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(74.dp).then(if (hot) Modifier.emberFill(CircleShape) else Modifier.glass(CircleShape, dark = false, shadow = false)), contentAlignment = Alignment.Center) {
            Icon(icon, label, tint = if (hot) Color.White else E.ink, modifier = Modifier.size(30.dp))
        }
        Text(label, style = Typo.sys(15f, FontWeight.Medium), color = E.ink2)
    }
}

@Composable
private fun SwipeCard(card: SDCard, hint: Float, top: Boolean, modifier: Modifier) {
    val shape = RoundedCornerShape(28.dp)
    Box(
        modifier.fillMaxWidth().aspectRatio(0.72f)
            .shadow(18.dp, shape, ambientColor = if (hint > 0) Ember.glow else Color.Black, spotColor = if (hint > 0) Ember.glow else Color.Black)
            .clip(shape).background(Color(0xFF1E1A16))
            .border(3.dp, Color(0xFFFF8E5E).copy(alpha = maxOf(0f, hint)), shape),
    ) {
        PlaceThumb(card.place, Modifier.fillMaxSize(), corner = 0.dp, hero = true, big = true)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color.Black.copy(alpha = 0.75f))))
        if (top) Column(Modifier.align(Alignment.BottomStart).padding(20.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            val from = if (card.from.isEmpty()) null else if (card.from.size == 1) "On ${card.from[0]}'s hit list" else "On ${card.from.size} hit lists"
            Row(Modifier.glass(RoundedCornerShape(50), dark = true, shadow = false).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(if (from != null) Icons.Filled.Bookmark else Icons.Filled.NearMe, null, tint = Color.White, modifier = Modifier.size(15.dp))
                Text(from ?: "Nearby", style = Typo.sys(14f, FontWeight.SemiBold), color = Color.White)
            }
            FitText(card.name, display(32f), color = Color.White, maxLines = 2)
            card.had?.let { had ->
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                    Icon(Icons.Filled.Restaurant, null, tint = Color.White, modifier = Modifier.size(15.dp))
                    Text(had, style = Typo.subheadline, color = Color.White, maxLines = 2)
                }
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(card.line, style = Typo.sys(15f, FontWeight.Medium), color = Color.White, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
                card.verdict?.let { r ->
                    Row(Modifier.clip(RoundedCornerShape(50)).background(Color.White.copy(alpha = 0.18f)).padding(horizontal = 9.dp, vertical = 4.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(5.dp)) {
                        RatingMark(r, 16.dp)
                        Text(r.word, style = Typo.subheadlineBold, color = Color.White)
                    }
                }
            }
        }
        // What it is, always: the kind of spot and its cuisine, so nobody swipes blind.
        if (top && hint == 0f) Row(
            Modifier.align(Alignment.TopCenter).padding(top = 16.dp).clip(RoundedCornerShape(50)).background(card.kind.color).padding(horizontal = 12.dp, vertical = 7.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Icon(card.kind.icon, null, tint = Color.White, modifier = Modifier.size(14.dp))
            Text(listOfNotNull(card.kind.single, card.cuisine).joinToString(" · "), style = Typo.sys(14f, FontWeight.SemiBold), color = Color.White)
        }
        // Which way you're leaning: an ember pill for yes, a glass one for nah.
        if (hint > 0) Text("I'd go", style = Typo.sys(17f, FontWeight.Bold), color = Color.White,
            modifier = Modifier.padding(20.dp).alpha(hint).height(42.dp).emberFill(RoundedCornerShape(50)).padding(horizontal = 18.dp, vertical = 10.dp))
        if (hint < 0) Text("Nah", style = Typo.sys(17f, FontWeight.Bold), color = Color.White,
            modifier = Modifier.align(Alignment.TopEnd).padding(20.dp).alpha(-hint).height(42.dp).glass(RoundedCornerShape(50), dark = true, shadow = false).padding(horizontal = 18.dp, vertical = 10.dp))
    }
}

/** Done swiping before the clock: watch the others finish. */
@Composable
private fun SDWaiting() {
    val sd = Showdown
    val room = sd.room ?: return
    val now = rememberNow(1000)
    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(26.dp, Alignment.CenterVertically)) {
        Text("Votes are in.", style = display(36f), color = E.ink)
        Text(if (room.players.size <= 1) "Tallying your picks." else "Waiting on the slowpokes.", style = Typo.body, color = E.ink2)
        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(18.dp)) {
            room.players.forEach { p ->
                val done = p.swiped || p.id == sd.meId
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Box(Modifier.alpha(if (done) 1f else 0.55f)) {
                        Avatar(p.name, p.name, 58.dp)
                        Icon(if (done) Icons.Filled.CheckCircle else Icons.Filled.MoreHoriz, null, tint = if (done) E.primary else E.ink3,
                            modifier = Modifier.align(Alignment.BottomEnd).size(22.dp).clip(CircleShape).background(E.char))
                    }
                    Text(if (p.id == sd.meId) "You" else p.name, style = Typo.sys(12f, FontWeight.Medium), color = E.ink)
                }
            }
        }
        val s = ceil(maxOf(0.0, (room.swipeEndsAt ?: now) - now) / 1000).toInt()
        Text(if (s > 0) "Round closes in ${s}s" else "Counting…", style = Typo.subheadline, color = E.ink2)
        Spacer(Modifier.height(80.dp))
    }
}

// ---------- Finals: head to head, live votes ----------

@Composable
private fun SDFinals() {
    val sd = Showdown
    val room = sd.room ?: return
    val now = rememberNow(100)
    val i = room.currentMatchIndex ?: maxOf(0, room.matches.size - 1)
    val m = room.matches.getOrNull(i)
    val waiting = m?.let { now < it.startsAt } ?: true
    Column(Modifier.fillMaxSize().padding(top = 52.dp, start = 16.dp, end = 16.dp, bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        val finalRound = room.matches.size == 1 || i == 2
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(if (waiting && i == 0) "The top four" else if (finalRound) "The final" else "Semi-final ${i + 1}", style = display(30f), color = E.ink)
            Text(if (waiting) "Get ready…" else "Tap the one you want. Everyone's voting live.", style = Typo.subheadline, color = E.ink2)
        }
        val a = m?.let { room.card(it.a) }; val b = m?.let { room.card(it.b) }
        if (m != null && a != null && b != null) {
            val last = if (i > 0) room.matches[i - 1] else null
            when {
                waiting && last != null -> MatchResult(room, last)
                waiting && i == 0 -> Leaderboard(room)
                else -> FaceOff(m, a, b, !waiting, now, Modifier.weight(1f)) { sd.vote(it) }
            }
        }
    }
}

@Composable
private fun Leaderboard(room: SDRoom) {
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        room.finalists.forEachIndexed { i, id ->
            val c = room.card(id) ?: return@forEachIndexed
            Row(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(18.dp)).padding(12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                Text("${i + 1}", style = display(24f, -0.5f), color = E.primaryText, modifier = Modifier.width(26.dp))
                PlaceThumb(c.place, Modifier.size(56.dp), corner = 14.dp)
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(c.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    Text(c.line, style = Typo.caption, color = E.ink2, maxLines = 1)
                }
                val n = room.tally[id] ?: 0
                Text("$n ${if (n == 1) "yes" else "yeses"}", style = Typo.subheadlineBold, color = E.ink)
            }
        }
        val cut = room.deck.size - room.finalists.size
        if (cut > 0) Text("$cut ${if (cut == 1) "spot" else "spots"} didn't make it. Brutal.", style = Typo.subheadline, color = E.ink2, modifier = Modifier.fillMaxWidth().padding(top = 6.dp), textAlign = TextAlign.Center)
    }
}

@Composable
private fun MatchResult(room: SDRoom, match: SDMatch) {
    val w = room.card(match.winner) ?: return
    Column(Modifier.fillMaxWidth().padding(top = 40.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
        PlaceThumb(w.place, Modifier.size(220.dp).shadow(18.dp, RoundedCornerShape(30.dp)), corner = 30.dp, hero = true)
        Text(w.name, style = display(30f), color = E.ink, textAlign = TextAlign.Center)
        Text(if (match.coinFlip) "Dead heat. The coin flip says this one goes through." else "Goes through, ${maxOf(match.votesA, match.votesB)} to ${minOf(match.votesA, match.votesB)}.",
            style = Typo.body, color = E.ink2, textAlign = TextAlign.Center)
    }
}

@Composable
private fun FaceOff(match: SDMatch, a: SDCard, b: SDCard, live: Boolean, now: Double, modifier: Modifier, vote: (String) -> Unit) {
    val total = maxOf(1.0, match.endsAt - match.startsAt)
    val left = maxOf(0.0, match.endsAt - now)
    Column(modifier.fillMaxWidth()) {
        Side(match, a, match.votesA, live, Modifier.weight(1f), vote)
        Box(Modifier.fillMaxWidth().height(34.dp).graphicsLayer { }, contentAlignment = Alignment.Center) {
            BoxWithConstraints(Modifier.fillMaxWidth().height(6.dp).clip(RoundedCornerShape(50)).background(E.ink.copy(alpha = 0.1f))) {
                Box(Modifier.width(maxWidth * (left / total).toFloat()).fillMaxHeight().clip(RoundedCornerShape(50)).background(Ember.fill))
            }
            Box(Modifier.size(54.dp).border(5.dp, E.char, RoundedCornerShape(16.dp)).clip(RoundedCornerShape(16.dp)).emberFill(RoundedCornerShape(16.dp), glow = false), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Bolt, "versus", tint = Color.White, modifier = Modifier.size(26.dp))
            }
        }
        Side(match, b, match.votesB, live, Modifier.weight(1f), vote)
    }
}

@Composable
private fun Side(match: SDMatch, c: SDCard, votes: Int, live: Boolean, modifier: Modifier, vote: (String) -> Unit) {
    val mine = match.myVote == c.id
    val decided = match.winner != null
    val won = match.winner == c.id
    val shape = RoundedCornerShape(26.dp)
    Box(
        modifier.fillMaxWidth().alpha(if (decided && !won) 0.4f else 1f).scale(if (won) 1.02f else 1f)
            .then(if (mine) Modifier.shadow(14.dp, shape, ambientColor = Ember.glow, spotColor = Ember.glow) else Modifier)
            .clip(shape).border(5.dp, if (mine) Color(0xFFFF8E5E) else Color.Transparent, shape)
            .press({ vote(c.id) }, enabled = live && match.myVote == null, scale = 0.98f),
    ) {
        PlaceThumb(c.place, Modifier.fillMaxSize(), corner = 0.dp, hero = true, big = true)
        Box(Modifier.fillMaxSize().background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.7f)))))
        Row(Modifier.align(Alignment.BottomStart).fillMaxWidth().padding(18.dp), verticalAlignment = Alignment.Bottom) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                FitText(c.name, display(26f), color = Color.White, maxLines = 2)
                Text(c.line, style = Typo.subheadline, color = Color.White.copy(alpha = 0.85f), maxLines = 1)
            }
            Column(horizontalAlignment = Alignment.End, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy((-8).dp)) {
                    repeat(minOf(votes, 8)) { Box(Modifier.size(18.dp).clip(CircleShape).background(Color.White).border(3.dp, c.verdict?.color ?: Ember.ember, CircleShape)) }
                }
                Text("$votes", style = display(34f), color = Color.White)
            }
        }
        if (mine) Row(Modifier.align(Alignment.TopEnd).padding(14.dp).emberFill(RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 6.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(14.dp))
            Text("Your vote", style = Typo.sys(14f, FontWeight.SemiBold), color = Color.White)
        }
    }
}

// ---------- Winner ----------

@Composable
private fun SDWinner(nav: Nav, close: () -> Unit) {
    val sd = Showdown
    val room = sd.room
    val w = room?.card(room.winner)
    val context = LocalContext.current
    val store = ChiliApp.store
    val wants = store.wantToGo.collectAsState().value
    if (room == null || w == null) {
        Column(Modifier.fillMaxSize().padding(30.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
            Text("That's a wrap", style = display(36f), color = E.ink)
            Text("We couldn't load the winner. Everyone's phone has it too.", style = Typo.body, color = E.ink2, textAlign = TextAlign.Center)
            GlassButton("Done", Modifier.width(160.dp), dark = false, onClick = close)
        }
        return
    }
    val p = w.place
    var shown by remember { mutableStateOf(false) }
    var fire by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { shown = true; delay(700); fire = true }
    val alpha by androidx.compose.animation.core.animateFloatAsState(if (shown) 1f else 0f, tween(300), label = "in")
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }
    Box(Modifier.fillMaxSize()) {
        // The glow sits behind everything.
        Box(Modifier.align(Alignment.TopCenter).offset(y = 40.dp).size(520.dp).wrapContentSize(unbounded = true)) {
            Canvas(Modifier.size(520.dp)) { drawCircle(Brush.radialGradient(listOf(Ember.glow.copy(alpha = 0.45f), Color.Transparent)), size.minDimension / 2) }
        }
        Column(Modifier.fillMaxSize().padding(bottom = 12.dp).alpha(alpha), horizontalAlignment = Alignment.CenterHorizontally) {
            Spacer(Modifier.weight(1f).heightIn(min = 40.dp))
            Kicker(winnerWhen())
            Box(Modifier.padding(vertical = 22.dp), contentAlignment = Alignment.Center) {
                Celebration(fire, Modifier.size(400.dp))
                PlaceThumb(p, Modifier.size(250.dp, 290.dp).shadow(30.dp, RoundedCornerShape(30.dp), ambientColor = Ember.glow, spotColor = Ember.glow)
                    .border(3.dp, Color(0xFFFF8E5E), RoundedCornerShape(30.dp)), corner = 30.dp, hero = true, big = true)
            }
            FitText(w.name, display(44f, -1.2f).copy(brush = hot(), textAlign = TextAlign.Center), Modifier.padding(horizontal = 20.dp), maxLines = 3, minScale = 0.6f)
            Text(winnerLine(room, w), style = Typo.body, color = E.ink2, textAlign = TextAlign.Center, modifier = Modifier.padding(horizontal = 30.dp).padding(top = 6.dp))
            Spacer(Modifier.weight(1f).heightIn(min = 20.dp))
            Column(Modifier.padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    EmberButton("Directions", Modifier.weight(1f), icon = Icons.Filled.Directions, wide = true) {
                        open(if (p.lat != null && p.lat != 0.0) "geo:${p.lat},${p.lng}?q=" + Uri.encode(p.name) else "geo:0,0?q=" + Uri.encode(p.name + " " + p.cityName))
                    }
                    GlassButton("Book it", Modifier.weight(1f), icon = Icons.Filled.EventAvailable, height = 52.dp, wide = true, dark = false) {
                        open("https://www.google.com/search?q=" + Uri.encode("${p.name} ${p.city.orEmpty()} book a table"))
                    }
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    GlassButton("Share", Modifier.weight(1f), icon = Icons.Filled.IosShare, height = 52.dp, wide = true, dark = false) {
                        context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, "${p.name} won our Chili Showdown."), null))
                    }
                    val saved = wants.any { it.key == p.key }
                    GlassButton(if (saved) "On your list" else "Save it", Modifier.weight(1f), icon = if (saved) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder, height = 52.dp, wide = true, dark = false) {
                        if (!saved) store.setHitList(p, true)
                    }
                }
                Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp).padding(top = 6.dp)) {
                    if (sd.isHost) TextLink("Play again", chevron = false) { sd.playAgain() }
                    Spacer(Modifier.weight(1f))
                    TextLink("Done", chevron = false, onClick = close)
                }
            }
        }
    }
}

private fun winnerWhen(): String {
    val h = LocalTime.now().hour
    return if (h < 11) "This morning, you're going to" else if (h < 17) "This afternoon, you're going to" else "Tonight, you're going to"
}

private fun winnerLine(room: SDRoom, w: SDCard): String {
    val final = room.matches.lastOrNull()
    val score = final?.let { "${maxOf(it.votesA, it.votesB)} to ${minOf(it.votesA, it.votesB)}" } ?: ""
    if (final?.coinFlip == true) return "Won the final on a coin flip. Fate has spoken."
    if (room.players.size <= 1 || (final?.let { it.votesA + it.votesB <= 1 } ?: true)) return "Your call. No take-backs."
    val r = w.verdict
    if (r != null && r.value >= Verdict.GoBack.value) return "Won the final $score. Someone here already rates it ${r.word.lowercase()}."
    return "Won the final $score. No take-backs."
}

/** Embers bursting out from behind the winner: warm sparks that rise, spread and fade. No confetti. */
@Composable
fun Celebration(on: Boolean, modifier: Modifier) {
    val t = remember { Animatable(0f) }
    LaunchedEffect(on) { if (on) t.animateTo(1f, tween(1800)) }
    val sparks = remember { List(46) { Triple(Math.random() * 2 * Math.PI, 0.45 + Math.random() * 0.55, Math.random()) } }
    val colours = listOf(Color(0xFFFFC46B), Color(0xFFFF8E5E), Ember.ember, Color(0xFFFFE6CF))
    Canvas(modifier) {
        val p = t.value
        if (p <= 0f || p >= 1f) return@Canvas
        val c = Offset(size.width / 2, size.height / 2)
        sparks.forEachIndexed { i, (ang, dist, seed) ->
            val r = (size.minDimension / 2) * dist.toFloat() * (1 - (1 - p) * (1 - p))
            val pos = Offset(c.x + cos(ang).toFloat() * r, c.y + sin(ang).toFloat() * r - 40f * p)
            drawCircle(colours[i % colours.size].copy(alpha = (1f - p) * (0.6f + 0.4f * seed.toFloat())), (2.5f + 3f * seed.toFloat()) * density * (1f - p * 0.5f), pos)
        }
    }
}

/** While a game is being set up or joined: the bolt, breathing, and a line saying what's happening. */
@Composable
private fun SDLoading(text: String) {
    val s by rememberInfiniteTransition(label = "load").animateFloat(0.94f, 1.06f, infiniteRepeatable(tween(900), RepeatMode.Reverse), label = "s")
    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterVertically)) {
        Box(Modifier.size(84.dp).scale(s).emberFill(RoundedCornerShape(24.dp)), contentAlignment = Alignment.Center) { Icon(Icons.Filled.Bolt, null, tint = Color.White, modifier = Modifier.size(40.dp)) }
        Text(text, style = Typo.headline, color = E.ink2)
    }
}
