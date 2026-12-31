package com.adityavaidya.chili.app.friends

import android.Manifest
import android.net.Uri
import android.os.Build
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.*
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.TextStyle
import com.adityavaidya.chili.R
import com.google.android.gms.nearby.Nearby
import com.google.android.gms.nearby.connection.*
import kotlinx.serialization.Serializable
import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*

// Clink (Clink.swift): hold two phones together at the table and you're friends.
//
// Both people open Clink. The phones find each other over Google's Nearby Connections (Android's own Multipeer: Bluetooth
// and Wi-Fi between the two phones, no internet), connect encrypted, and swap their signed invite links, which never go out
// in the open. Few Android phones can measure the gap, so each one shows the "Clink with Anousha" button the iPhone shows
// when it can't. An iPhone doesn't speak Nearby: there, its camera on the QR does the same job.

class ClinkLink {
    sealed interface Stage { data object Looking : Stage; data class Found(val name: String) : Stage; data object Touching : Stage; data object Done : Stage }
    var stage: Stage by mutableStateOf(Stage.Looking); private set
    /** How close the other phone is, 0 (far) to 1 (touching), when it can be told. Drives the glow. */
    var closeness by mutableFloatStateOf(0f); private set
    var canMeasure by mutableStateOf(false); private set
    /** What the other phone sent: their first name and their invite link. */
    var theirs: Hello? = null; private set

    @Serializable data class Hello(val name: String, val code: String, val key: String? = null)

    private val me = java.util.UUID.randomUUID().toString().take(8)
    private var client: ConnectionsClient? = null
    private var other: String? = null
    private var started = false

    private val mine: Hello? get() {
        val u = Session.user?.inviteUrl?.let(Uri::parse) ?: return null
        val code = u.lastPathSegment ?: return null
        return Hello((Session.user?.displayName ?: "").trim().split(" ").first(), code, u.getQueryParameter("k"))
    }

    fun start(context: Context) {
        if (started || AppConfig.demo) return
        started = true
        val c = Nearby.getConnectionsClient(context.applicationContext); client = c
        c.startAdvertising(me, SERVICE, joining, AdvertisingOptions.Builder().setStrategy(Strategy.P2P_POINT_TO_POINT).build())
        c.startDiscovery(SERVICE, object : EndpointDiscoveryCallback() {
            override fun onEndpointFound(id: String, info: DiscoveredEndpointInfo) {
                // Only one side invites, or the two invitations cross and neither connects.
                if (other == null && me < info.endpointName) c.requestConnection(me, id, joining)
            }
            override fun onEndpointLost(id: String) {}
        }, DiscoveryOptions.Builder().setStrategy(Strategy.P2P_POINT_TO_POINT).build())
    }

    fun stop() {
        client?.run { stopAdvertising(); stopDiscovery(); stopAllEndpoints() }
        client = null; other = null; started = false
    }

    /** The button, once the other phone is here: clink now. */
    fun clinkNow() { if (stage is Stage.Found) touched() }

    private fun touched() {
        if (stage == Stage.Touching || stage == Stage.Done) return
        stage = Stage.Touching
        // Tell the other phone, so it clinks at the same moment.
        other?.let { client?.sendPayload(it, Payload.fromBytes("clink".encodeToByteArray())) }
    }

    fun finished() { stage = Stage.Done; stop() }
    /** It didn't go through: the button works again. */
    fun again() { theirs?.let { stage = Stage.Found(it.name) } }

    private val joining = object : ConnectionLifecycleCallback() {
        override fun onConnectionInitiated(id: String, info: ConnectionInfo) {
            // One table, one friend: the first phone to ask is the one.
            if (other != null && other != id) { client?.rejectConnection(id); return }
            client?.acceptConnection(id, heard)
        }
        override fun onConnectionResult(id: String, result: ConnectionResolution) {
            if (!result.status.isSuccess) return
            other = id
            mine?.let { client?.sendPayload(id, Payload.fromBytes(Api.json.encodeToString(Hello.serializer(), it).encodeToByteArray())) }
        }
        override fun onDisconnected(id: String) { if (other == id) other = null }
    }
    private val heard = object : PayloadCallback() {
        override fun onPayloadReceived(id: String, payload: Payload) {
            val text = payload.asBytes()?.decodeToString() ?: return
            if (text == "clink") { if (theirs != null) touched(); return }
            val h = runCatching { Api.json.decodeFromString(Hello.serializer(), text) }.getOrNull() ?: return
            theirs = h
            if (stage == Stage.Looking) stage = Stage.Found(h.name)
        }
        override fun onPayloadTransferUpdate(id: String, update: PayloadTransferUpdate) {}
    }

    /** `hold` stops at "Anousha is here", for a picture of it. */
    suspend fun demo(hold: Boolean) {
        canMeasure = !hold
        delay(1600)
        theirs = Hello("Anousha", "DEMO")
        stage = Stage.Found("Anousha")
        if (hold) return
        for (i in 1..10) { delay(120); closeness = i / 10f }
        touched()
    }

    companion object {
        private const val SERVICE = "com.adityavaidya.chili.clink"
        /** What Nearby needs asked for, by Android version. */
        val permissions: Array<String> get() = when {
            Build.VERSION.SDK_INT >= 33 -> arrayOf(Manifest.permission.BLUETOOTH_ADVERTISE, Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.NEARBY_WIFI_DEVICES)
            Build.VERSION.SDK_INT >= 31 -> arrayOf(Manifest.permission.BLUETOOTH_ADVERTISE, Manifest.permission.BLUETOOTH_CONNECT, Manifest.permission.BLUETOOTH_SCAN, Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)
            else -> arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION, Manifest.permission.ACCESS_FINE_LOCATION)
        }
    }
}

object Clinking { var open by mutableStateOf(false); var hold = false }

/** Clink's cover, over whatever page is showing. */
@Composable
fun ClinkCover() { FullCover(Clinking.open, { Clinking.open = false }, dark = true) { SameInBothModes { ClinkView { Clinking.open = false } } } }

@Serializable private data class ClinkAnswer(val friend: Friend, val status: String? = null)

@Composable
private fun ClinkView(close: () -> Unit) {
    val context = LocalContext.current; val still = LocalReduceMotion.current; val scope = rememberCoroutineScope()
    val link = remember { ClinkLink() }
    val wave = remember { Animatable(0f) }
    var friend by remember { mutableStateOf<Friend?>(null) }; var match by remember { mutableStateOf<Int?>(null) }
    var shown by remember { mutableIntStateOf(0) }; var both by remember { mutableStateOf<Int?>(null) }; var failed by remember { mutableStateOf(false) }
    val theirName = (link.stage as? ClinkLink.Stage.Found)?.name ?: link.theirs?.name.takeIf { link.stage != ClinkLink.Stage.Looking }

    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { got -> if (got.values.all { it }) link.start(context) }
    LaunchedEffect(Unit) {
        if (AppConfig.demo) { link.demo(Clinking.hold); return@LaunchedEffect }
        val need = ClinkLink.permissions
        if (need.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) link.start(context) else ask.launch(need)
    }
    DisposableEffect(Unit) { onDispose { link.stop() } }
    LaunchedEffect(theirName) { if (theirName != null) Haptics.play(context, Feel.Light, 0.5f) }

    suspend fun befriend(): Friend? {
        if (AppConfig.demo) return Friend("demo-anousha", "Anousha Rao")
        val h = link.theirs ?: return null
        val r = try { Api.call<ClinkAnswer>("POST", "/friends/invite", buildJsonObject { put("code", h.code); h.key?.let { put("key", it) } }) }
            catch (e: CancellationException) { throw e } catch (_: Exception) { return null }
        Store.pullFriends()
        return r.friend
    }
    suspend fun loadTaste(f: Friend) {
        val t: FriendProfile.Taste?
        if (AppConfig.demo) { t = FriendProfile.Taste(7, 82, emptyList(), emptyList()); both = 7 }
        else {
            val p = try { Api.call<FriendProfile>("GET", "/friends/${f.id}/profile", query = mapOf("tz" to java.util.TimeZone.getDefault().id)) }
                catch (e: CancellationException) { throw e } catch (_: Exception) { null }
            t = p?.tasteRead; both = p?.bothBeenCount
        }
        val a = t?.agreement ?: return
        if (t.shared < TasteMatch.threshold) return
        match = a
        TasteMatch.markCounted(f.id)
        if (still) { shown = a; return }
        // Count up fast, then ease into the number.
        for (i in 1..24) { delay(18L + i * 3); shown = a * i / 24 }
        Haptics.ranked(context)
    }
    LaunchedEffect(link.stage) {
        if (link.stage != ClinkLink.Stage.Touching) return@LaunchedEffect
        // In a scope of its own: finishing changes the stage, which would end this one half way.
        scope.launch {
            failed = false
            Haptics.unlocked(context)
            val rise = launch { wave.animateTo(1f, tween(if (still) 200 else 900, easing = LinearOutSlowInEasing)) }
            val f = befriend()
            if (f == null) { rise.join(); failed = true; wave.animateTo(0f, tween(400)); link.again(); return@launch }
            link.finished()
            delay(450)
            launch { wave.animateTo(0.36f, tween(800)) }
            friend = f
            loadTaste(f)
        }
    }

    BoxWithConstraints(Modifier.fillMaxSize().background(Ember.night)) {
        // On all but the largest phones the rings are smaller and higher, clear of the words under them.
        val h = maxHeight; val small = h < 850.dp
        val y = if (small) maxOf(170.dp, h - 476.dp) else h / 2 - 60.dp
        Box(Modifier.align(Alignment.TopCenter).offset(y = y - 180.dp).size(360.dp).scale(if (small) 0.75f else 1f)) { ClinkRings(link.closeness, friend == null, still) }
        // Flat chili, rising from the top edge where the other phone touched.
        val yes = Ember.yes
        Canvas(Modifier.fillMaxSize()) { drawRect(yes, size = Size(size.width, size.height * 1.3f * wave.value)) }
        Column(Modifier.fillMaxSize().navigationBarsPadding().padding(bottom = 24.dp), Arrangement.spacedBy(16.dp, Alignment.Bottom), Alignment.CenterHorizontally) {
            val f = friend
            if (f != null) ClinkResult(f, match, shown, both, close)
            else {
                val wide = Modifier.padding(horizontal = 32.dp)
                Crossfade(theirName, label = "who") { n ->
                    Text(n?.let { L("%@ is here", it) } ?: L("Hold your phones together"), wide.fillMaxWidth(), style = TypoStep.Title.style, color = Ember.cream, textAlign = TextAlign.Center)
                }
                val sub = when { theirName == null -> L("They open Clink on their Chili too. Top edges together, and you're friends."); link.canMeasure -> L("Hold the tops of your phones together."); else -> L("Tap to add each other as friends.") }
                Text(sub, wide, style = Typo.body, color = Color.White.copy(0.7f), textAlign = TextAlign.Center)
                if (theirName != null && !link.canMeasure) EmberButton(L("Clink with %@", theirName), Modifier.padding(horizontal = 48.dp).padding(top = 8.dp), icon = "hand.wave.fill") { link.clinkNow() }
                if (failed) Text(L("That didn't go through. Try once more."), wide, style = Typo.secondary, color = Ember.saffronText, textAlign = TextAlign.Center)
                val url = Session.user?.inviteUrl
                if (theirName == null && url != null) NoChiliYet(url)
            }
        }
        Box(Modifier.statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 8.dp)) { IconCircle("xmark", L("Close"), size = 44.dp) { link.stop(); close() } }
    }
}

/** Rings that breathe while looking, and pull together as the other phone comes close. */
@Composable
private fun ClinkRings(closeness: Float, on: Boolean, still: Boolean) {
    val near by animateFloatAsState(closeness, Weight.swiftSpring(0.3f, 0.825f), label = "near")
    val seen by animateFloatAsState(if (on) 1f else 0f, tween(300), label = "seen")
    val breath = rememberInfiniteTransition(label = "rings")
    val pulses = (0..2).map { i ->
        breath.animateFloat(0f, 1f, infiniteRepeatable(tween(1600, easing = FastOutSlowInEasing), RepeatMode.Reverse, StartOffset(i * 250)), label = "ring$i")
    }
    val yes = Ember.yes
    Canvas(Modifier.fillMaxSize()) {
        for (i in 0..2) {
            val s = (if (still) 0.94f else 0.94f + 0.14f * pulses[i].value) - near * 0.3f
            drawCircle(yes, (180 + i * 90).dp.toPx() / 2 * s - 0.75.dp.toPx(), alpha = (0.55f - i * 0.15f) * seen, style = Stroke(1.5.dp.toPx()))
        }
    }
    Box(Modifier.fillMaxSize(), Alignment.Center) {
        Box(Modifier.scale(1 + near * 0.15f).alpha(seen).size(120.dp).background(yes, CircleShape).padding(32.dp)) {
            Image(painterResource(R.drawable.ios_chili_glyph), null, Modifier.fillMaxSize(), colorFilter = ColorFilter.tint(Ember.cream))
        }
    }
}

/** Not on Chili yet (or on an iPhone): your link as a QR, for their camera. */
@Composable
private fun NoChiliYet(url: String) {
    Row(Modifier.padding(horizontal = 24.dp).padding(top = 16.dp).fillMaxWidth().background(Color.White.copy(0.08f), RoundedCornerShape(20.dp)).padding(16.dp).semantics(mergeDescendants = true) {},
        Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Box(Modifier.background(Color.White, RoundedCornerShape(12.dp)).padding(8.dp)) { QRCode(url, Modifier.size(64.dp).clearAndSetSemantics {}) }
        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(L("Not on Chili yet?"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Color.White)
            Text(L("Their camera opens your invite."), style = Typo.secondary, color = Color.White.copy(0.65f))
        }
    }
}

@Composable
private fun ClinkResult(f: Friend, match: Int?, shown: Int, both: Int?, close: () -> Unit) {
    val enter = remember { Animatable(0f) }
    LaunchedEffect(Unit) { enter.animateTo(1f, Weight.swiftSpring(0.5f, 0.8f)) }
    val pale = Color.White.copy(0.75f); val wide = Modifier.padding(horizontal = 32.dp)
    Column(Modifier.graphicsLayer { alpha = enter.value.coerceIn(0f, 1f); scaleX = 0.9f + 0.1f * enter.value; scaleY = scaleX }, Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        val ring = Modifier.border(2.dp, Ember.cream, CircleShape)
        Row(horizontalArrangement = Arrangement.spacedBy((-16).dp)) { Box(ring) { MyFace(84.dp) }; Box(ring) { Avatar(f, 84.dp) } }
        if (match != null) {
            Text("$shown%", style = TypoStep.Poster.style.copy(fontFeatureSettings = "tnum"), color = Ember.cream)
            Text(TasteMatch.verdict(match).name, style = TypoStep.Title.style, color = Color.White)
            Text(TasteMatch.verdict(match).line, wide, style = Typo.body, color = pale, textAlign = TextAlign.Center)
        } else {
            Text(L("You and %@", FirstName.of(f.name)), wide, style = TypoStep.Large.style, color = Color.White, textAlign = TextAlign.Center)
            Text(if (both != null && both > 0) L("Friends now. You've both been to %lld of the same spots.", both) else L("You're friends now. You can log a spot together."), wide, style = Typo.body, color = pale, textAlign = TextAlign.Center)
        }
        EmberButton(L("Done"), Modifier.padding(horizontal = 48.dp).padding(top = 12.dp)) { close() }
    }
}

/** Clink's way in, under your friends: phones together, one more friend. */
@Composable
fun ClinkEntry(modifier: Modifier = Modifier, action: () -> Unit) {
    val hint = L("Becomes friends with someone whose phone is next to yours")
    Row(modifier.fillMaxWidth().pressable(feel = Feel.Primary, action = action).background(Ember.yes, RoundedCornerShape(Corner.hero.dp)).heightIn(min = 100.dp).padding(20.dp)
        .semantics(mergeDescendants = true) { onClick(hint, null) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(L("Clink phones"), style = TypoStep.Section.style, color = Ember.paper)
            Text(L("Hold together to add a friend."), style = Typo.secondary, color = Ember.paper.copy(0.9f))
        }
        ClinkMark()
    }
}

/** Two phones touching, one yours, with the clink above them. */
@Composable
fun ClinkMark() {
    val c = Ember.paper
    Canvas(Modifier.size(49.dp, 51.dp)) {
        val u = 1.dp.toPx(); val w = 2.5f * u
        drawRoundRect(c, Offset(1.5f * u, 13 * u), Size(20 * u, 36 * u), CornerRadius(5 * u), Stroke(w))
        drawRoundRect(c, Offset(25.5f * u, 11.75f * u), Size(22.5f * u, 38.5f * u), CornerRadius(6 * u))
        listOf(Offset(11f, 1.5f) to Offset(15f, 6.5f), Offset(24f, 1f) to Offset(24f, 6.5f), Offset(37f, 1.5f) to Offset(33f, 6.5f))
            .forEach { (a, b) -> drawLine(c, a * u, b * u, w, StrokeCap.Round) }
    }
}
