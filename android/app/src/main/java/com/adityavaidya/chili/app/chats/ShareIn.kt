package com.adityavaidya.chili.app.chats

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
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
import com.adityavaidya.chili.app.friends.*
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon as Picture
import com.adityavaidya.chili.app.log.LogDoors
import com.adityavaidya.chili.app.log.QuickLogStart
import com.adityavaidya.chili.kit.map.AppleMapControl
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.tasks.await

/* Something shared into Chili from another app: find the place, confirm it, then keep it, log it or send it on (ShareIn.swift). On Android the
   app itself opens for it, where the iPhone shows a card over the other app first. */

object ShareIn {
    sealed interface Phase { data object Reading : Phase; data class Found(val places: List<Place>) : Phase; data object Nothing : Phase }
    /** What's on screen now. */
    var current by mutableStateOf<SharedThing?>(null)
    var phase by mutableStateOf<Phase>(Phase.Reading)
    var source by mutableStateOf("Shared with Chili")
    /** The caption or the screenshot's best line, shown small under the title. */
    var caption by mutableStateOf<String?>(null)
    /** Only a link came, from an app that keeps the words to itself: the name has to come from you. */
    var linkOnly by mutableStateOf(false)
    /** The Reel, post or page itself, sent along with the place. */
    val link: String? get() = current?.url?.takeIf { it.startsWith("https://") }
    /** Who it's for, when they were chosen in the phone's share row. */
    val to: Friend? get() = current?.to?.let { Chats.partner(it) }
    private var queue = listOf<SharedThing>()
    /** What opens once this has closed: the log card for "I've been", or the chat after sending it to a friend. */
    private var logNext: Place? = null; private var talkNext: Friend? = null

    /** From the phone's share row. */
    fun open(i: Intent) {
        if (i.action != Intent.ACTION_SEND) return
        val text = i.getStringExtra(Intent.EXTRA_TEXT); val u = text?.let { MapsLink.firstLink(it) }
        @Suppress("DEPRECATION") val pic = if (i.type?.startsWith("image/") == true) (if (Build.VERSION.SDK_INT >= 33) i.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java) else i.getParcelableExtra(Intent.EXTRA_STREAM)) else null
        if (text.isNullOrBlank() && pic == null) return
        take(listOf(SharedThing(url = u, text = text, image = pic, to = if (Build.VERSION.SDK_INT >= 29) i.getStringExtra(Intent.EXTRA_SHORTCUT_ID) else null)))
        i.action = Intent.ACTION_MAIN   // turning the phone doesn't ask again
    }
    fun take(things: List<SharedThing>) { queue = queue + things.filter { t -> t.reel == null || (t.reel != current?.reel && queue.none { it.reel == t.reel }) }; if (current == null) next() }
    private fun next() { val t = queue.firstOrNull() ?: return; queue = queue.drop(1); phase = Phase.Reading; caption = null; linkOnly = false; source = if (t.reel != null) "From Instagram" else SpotFinder.source(t.url, image = t.image != null); current = t }
    /** Its place is settled: it stops waiting. */
    fun settled() { current?.reel?.let { ReelInbox.done(it) } }
    /** "I've been": the log card for it, once this sheet is out of the way. */
    fun log(p: Place) { logNext = p; LinkPlaces.say(link, p); settled() }
    /** Sent to them: their chat, once this sheet is out of the way. */
    fun talk(f: Friend) { talkNext = f; settled() }
    fun finished() {
        current = null
        Store.scope.launch {
            logNext?.let { logNext = null; delay(450); LogDoors.open(QuickLogStart(it)); while (SomethingOpen.now) delay(500) }
            talkNext?.let { talkNext = null; delay(300); AppRouter.tab = "friends"; AppRouter.openChat = it }
            // The next one after the sheet has gone.
            delay(600); if (current == null) next()
        }
    }

    suspend fun find(t: SharedThing, map: AppleMapControl, c: Context) {
        if (AppConfig.demo) return
        val url = t.url; var names = emptyList<String>(); var near: Pair<Double, Double>? = null; var city = t.city
        if (url != null) {
            if (!MapsLink.isMaps(url)) LinkPlaces.find(url, map)?.let { phase = Phase.Found(listOf(it)); return }
            val f = if (MapsLink.isMaps(url)) MapsLink.read(url, map) else null
            if (f?.name != null) { MapsLink.spot(f, map)?.let { phase = Phase.Found(listOf(it)); return }; names = listOf(f.name); near = f.coord }
            else if (Api.token != null) try { withTimeoutOrNull(15_000) { Api.call<LinkRead>("POST", "/links/read", buildJsonObject { put("url", url) }) }?.let { r ->
                source = SpotFinder.source(url, r.kind); caption = r.caption.ifEmpty { null }; names = r.names + SpotFinder.names(r.caption); city = r.city ?: t.city
            } } catch (e: CancellationException) { throw e } catch (_: Exception) { }
        }
        if (names.isEmpty()) {
            // No reader: the words that came with the link, the page's title, or the screenshot's lines.
            var text = t.text ?: ""; if (url != null) { text = text.replace(url, " "); if (text.isBlank()) SpotFinder.pageTitle(url)?.let { text = it } }
            t.image?.let { text += "\n" + lines(it, c).take(12).joinToString("\n") }
            if (caption == null && text.isNotBlank() && t.image == null) caption = text.trim()
            names = SpotFinder.names(text)
        }
        names = names.distinctBy { it.lowercase() }
        if (names.isEmpty()) { linkOnly = t.image == null && caption.isNullOrEmpty() && url != null && SpotFinder.isMeta(url); phase = Phase.Nothing; return }
        val found = SpotFinder.search(names, near ?: SpotFinder.centre(city, map), map)
        phase = if (found.isEmpty()) Phase.Nothing else Phase.Found(found)
    }
    /** The lines in a screenshot, biggest text first: a shopfront's or a post's name is usually the largest thing on it. Read on the phone. */
    private suspend fun lines(u: Uri, c: Context): List<String> {
        val r = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        return try { r.process(withContext(Dispatchers.IO) { InputImage.fromFilePath(c, u) }).await().textBlocks.flatMap { it.lines }.filter { it.confidence == 0f || it.confidence > 0.4f }.sortedByDescending { it.boundingBox?.height() ?: 0 }.map { it.text } } catch (e: CancellationException) { throw e } catch (_: Exception) { emptyList() } finally { r.close() }
    }

    fun seedDemo(one: Boolean) { val s = listOf("burnt-ends", "atlas-bar", "candlenut").map { DemoSpots.place(it) }; source = "From TikTok"; caption = "The smoked pulled pork brioche at 📍Burnt Ends is worth the queue. Then drinks at Atlas."; phase = Phase.Found(if (one) s.take(1) else s); current = SharedThing(url = "https://www.tiktok.com/@eats/video/1") }
}

/** Friends you've sent a place to stand in the phone's own share row, next to everyone else you write to. */
object ShareRowFaces {
    private const val kind = "com.adityavaidya.chili.SHARE"
    fun offer(f: Friend) {
        if (AppConfig.demo || Build.VERSION.SDK_INT < 30) return
        val c = com.adityavaidya.chili.ChiliApp.instance; val side = 216; val b = android.graphics.Bitmap.createBitmap(side, side, android.graphics.Bitmap.Config.ARGB_8888); val g = android.graphics.Canvas(b); val p = android.graphics.Paint(3)
        val face = AvatarStore.image(f.id, f.avatarVersion)?.asAndroidBitmap()
        if (face != null) g.drawBitmap(face, null, android.graphics.Rect(0, 0, side, side), p)
        else { g.drawColor(android.graphics.Color.rgb(179, 32, 47)); p.color = android.graphics.Color.rgb(247, 236, 220); p.textAlign = android.graphics.Paint.Align.CENTER; p.textSize = 90f; p.isFakeBoldText = true; g.drawText(f.name.take(1).uppercase(), side / 2f, side / 2f + 32f, p) }
        runCatching { c.getSystemService(ShortcutManager::class.java).pushDynamicShortcut(ShortcutInfo.Builder(c, f.id).setShortLabel(f.short).setLongLabel(f.name).setIcon(Picture.createWithAdaptiveBitmap(b)).setCategories(setOf(kind)).setLongLived(true).setIntent(Intent(Intent.ACTION_VIEW).setClassName(c, "com.adityavaidya.chili.MainActivity")).build()) }
    }
    /** Null: everyone, at sign-out. */
    fun forget(id: String?) { if (Build.VERSION.SDK_INT < 30) return; val m = com.adityavaidya.chili.ChiliApp.instance.getSystemService(ShortcutManager::class.java); runCatching { val all = if (id == null) m.dynamicShortcuts.map { it.id } else listOf(id); m.removeDynamicShortcuts(all); m.removeLongLivedShortcuts(all) } }
}

/** What was shared, turned into a place: keep it, log it or send it on. Sure of it, it says so; not sure, it asks. */
@Composable
fun ShareInSheet() = SheetFor(ShareIn.current, { ShareIn.finished() }, Detent.Medium) { t ->
    val c = LocalContext.current; val close = LocalDismiss.current; val map = remember(t.id) { AppleMapControl() }; val search = remember(t.id) { PlaceSearch(map).apply { Store.cities.firstOrNull()?.let { setRegion(it.lat, it.lng, 0.3) } } }
    /** Chosen from the list, or found by typing. */
    var chosen by remember(t.id) { mutableStateOf<Place?>(null) }; var searching by remember(t.id) { mutableStateOf(false) }; val phase = ShareIn.phase; val typed = search.query.trim().length >= 2; val focus = remember { androidx.compose.ui.focus.FocusRequester() }
    LaunchedEffect(t.id) { ShareIn.find(t, map, c) }
    val asks = searching || (chosen == null && phase == ShareIn.Phase.Nothing); val several = (phase as? ShareIn.Phase.Found)?.places ?: emptyList()
    val sure = if (searching) null else chosen ?: several.singleOrNull(); val shown = if (asks) (if (typed) search.items.take(6) else emptyList()) else if (sure == null) several else emptyList()
    @Composable fun title(s: String) = Text(s, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
    @Composable fun said() { ShareIn.caption?.takeIf { it.isNotEmpty() }?.let { Text(it, style = Typo.subheadline, color = Ember.ink2, maxLines = 3, overflow = TextOverflow.Ellipsis) } }
    @Composable fun rows(all: List<Place>) = Column(Modifier.fillMaxWidth().emberSurface().padding(horizontal = 16.dp)) { all.forEachIndexed { i, p -> key(p.id) { Lined(above = i > 0) { Row(Modifier.fillMaxWidth().rowPress { searching = false; chosen = p }.heightIn(min = 56.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4); Text(p.kindLine, style = Typo.subheadline, color = Ember.ink2) }; EmberChevron()
    } } } } }
    @Composable fun another() = Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) { TextLink(L("Another place"), chevron = false) { chosen = null; searching = true } }
    Column(Modifier.fillMaxWidth().imePadding().verticalScroll(rememberScrollState()).padding(top = 20.dp, bottom = 24.dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp)) {
        Row(Modifier.padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { IconCircle("xmark", L("Close"), size = 44.dp) { close() }; Text(SpotFinder.shown(ShareIn.source), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker) }
        // Apple's places are listed beside Apple's own map.
        FoundMap(shown, map)
        Column(Modifier.fillMaxWidth().padding(horizontal = Theme.margin.dp), Arrangement.spacedBy(16.dp)) {
            if (sure != null) { val saved = sure in Store.wantToGo
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { FullName(sure.name, step = TypoStep.Large); Text(sure.kindLine, style = Typo.body, color = Ember.ink2); said() }
                Spacer(Modifier.height(0.dp))
                ShareIn.to?.let { f -> EmberButton(L("Send it to %@", FirstName.of(f.name)), icon = "paperplane.fill") { Chats.send(sure, ShareIn.link, f); ShareIn.talk(f); close() } }
                val keep: @Composable (Modifier) -> Unit = { m -> EmberButton(if (saved) L("On your Hit list") else L("Add to Hit list"), m, icon = if (saved) "checkmark" else null, enabled = !saved) {
                    // The row says where it came from, like a friend's: "From TikTok".
                    Links.wantReason(sure.id, ShareIn.source.removePrefix("From ")); Store.undoable(L("Added %@ to your Hit list", sure.name)) { Store.setHitList(sure, true) }; LinkPlaces.say(ShareIn.link, sure); ShareIn.settled(); close()
                } }
                val been: @Composable (Modifier) -> Unit = { m -> QuietButton(L("I've been"), m) { ShareIn.log(sure); close() } }
                // Side by side, or one under the other when the words are large.
                if (LocalDensity.current.fontScale >= 1.2f) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) { keep(Modifier.fillMaxWidth()); been(Modifier.fillMaxWidth()) } else Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { keep(Modifier.weight(1f)); been(Modifier.weight(1f)) }
                Box(Modifier.padding(top = 8.dp)) { SendRow(sure, ShareIn.link) { f -> ShareIn.talk(f); close() } }
                another()
            } else if (asks) { val online = SpotFinder.online || AppConfig.demo
                title(if (searching || ShareIn.linkOnly || !online) L("Which place is it?") else L("Couldn't spot a place in that.")); said()
                val help = if (searching) null else if (!online) L("You're offline, and looking it up needs a signal.") else if (ShareIn.linkOnly) L("Only the link came across, not the words. Type the name here, or share a screenshot of the post and Chili reads it off that.") else L("Type the name and we'll look it up.")
                if (help != null) Text(help, style = Typo.body, color = Ember.ink2)
                LaunchedEffect(searching) { if (searching) { delay(100); runCatching { focus.requestFocus() } } }
                Box(Modifier.fillMaxWidth().heightIn(min = 48.dp).quiet(Capsule).padding(horizontal = 16.dp), Alignment.CenterStart) { PlainField(search.query, { search.type(it) }, L("Restaurant, café or bar"), Modifier.fillMaxWidth().padding(vertical = 12.dp), correct = false, action = ImeAction.Search, focus = focus) }
                if (typed) { if (search.items.isNotEmpty()) rows(shown) else if (search.loading) Spinner() else if (search.unheard || !online) { if (online || help == null) Quiet(L("You're offline, and looking it up needs a signal.")) } else Quiet(L("No restaurants, cafés or bars by that name. Try fewer words.")) }
            } else if (phase == ShareIn.Phase.Reading) { title(L("Finding the spot…")); said(); Spinner() }
            else { title(L("Which one is it?")); said(); rows(several); another() }
        }
    }
}

/** You, Instagram: connect it, see what's waiting, disconnect it (ReelInbox.swift). Shown only while ReelInbox.on. `close`: the sheet it's in goes first, the place opens on what's under it. */
@Composable
fun ReelInboxView(close: () -> Unit) {
    val c = LocalContext.current; val inbox = ReelInbox; var busy by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope()
    fun act(what: suspend () -> Unit) { busy = true; scope.launch { what(); busy = false } }
    LaunchedEffect(ChatStage.on) { if (ChatStage.on) inbox.load() }
    @Composable fun row(icon: String, title: String, line: String? = null, tap: (() -> Unit)? = null) = Row(Modifier.fillMaxWidth().then(if (tap != null && !busy) Modifier.rowPress { tap() } else Modifier).heightIn(min = 52.dp).padding(vertical = 10.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Icon(sf(icon), null, Modifier.size(24.dp), tint = Ember.ink); Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.body, color = Ember.ink); if (line != null) Text(line, style = Typo.subheadline, color = Ember.ink2) }
    }
    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(L("Instagram"))
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp, vertical = 16.dp).navigationBarsPadding(), Arrangement.spacedBy(12.dp)) {
            FormCard { if (inbox.connected) { Lined(below = true) { row("checkmark.circle", L("Connected")) }; row("xmark.circle", L("Disconnect")) { act { inbox.disconnect() } } } else row("link", L("Connect Instagram")) { act { inbox.connect()?.let { Leave.app(c, it) } } } }
            Text(if (inbox.connected) L("Send a Reel to @chili.app as a message and it turns up here. Disconnecting deletes the Reels still waiting.") else L("Instagram opens on a message to @chili.app. Send it, and Reels you send there turn up in Chili."), Modifier.padding(horizontal = 16.dp), style = Typo.footnote, color = Ember.ink2)
            if (inbox.failed) Text(L("That didn't work. Try again."), Modifier.padding(horizontal = 16.dp), style = Typo.footnote, color = Ember.kicker)
            if (inbox.reels.isNotEmpty()) { Spacer(Modifier.height(8.dp)); Kicker(L("Which place is it?")); FormCard { inbox.reels.forEachIndexed { i, r -> key(r.id) { Lined(below = i < inbox.reels.size - 1) { HoldMenu(listOf(MenuItem(L("Remove"), "trash", destructive = true) { inbox.done(r.id) })) {
                row("play.rectangle", r.names.firstOrNull() ?: L("A Reel"), DayText.text(r.createdAt, "EEEE") + ", " + DayText.time(r.createdAt)) { close(); Store.scope.launch { delay(600); ShareIn.take(listOf(inbox.thing(r))) } }
            } } } } } }
        }
    }
}
