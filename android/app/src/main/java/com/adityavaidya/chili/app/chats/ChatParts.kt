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
import android.net.Uri
import androidx.compose.animation.core.*
import androidx.compose.foundation.gestures.*
import androidx.compose.ui.input.pointer.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.text.*
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

/* The parts of a chat that aren't about a place: answers, marks, links, typing, search (ChatParts.swift). */

/** What you can put on a message without writing one. `raw` is the server's (REACTIONS in server/src/routes/chats.ts). */
enum class ChatFeeling(val raw: String) {
    Heart("heart"), Yes("yes"), Ha("ha"), Spicy("spicy");
    /** Read aloud, and never shown. */
    val word: String get() = when (this) { Heart -> L("Love it"); Yes -> L("Yes to that"); Ha -> L("Ha"); Spicy -> L("Spicy") }
    /** Null: the word "Ha" itself is the mark. */
    val symbol: String? get() = when (this) { Heart -> "heart.fill"; Yes -> "hand.thumbsup.fill"; Ha -> null; Spicy -> "flame.fill" }
    @Composable fun Mark(points: Float = 13f, color: Color = Ember.ember) {
        val s = symbol
        if (s != null) { val size = with(LocalDensity.current) { scaled(points, cap = 1.35f).fontSize.toDp() } + 3.dp; Icon(sf(s), null, Modifier.size(size), tint = color) }
        else Text(L("Ha"), style = scaled(points, FontWeight.Black, 1.35f), color = color)
    }
    companion object { fun of(raw: String) = entries.firstOrNull { it.raw == raw } }
}

/** The row of marks on top of a message's menu. */
@Composable
fun FeelingRow(mine: ChatFeeling?, pick: (ChatFeeling) -> Unit) {
    Row(Modifier.padding(horizontal = 12.dp).padding(bottom = 4.dp), Arrangement.spacedBy(4.dp)) {
        ChatFeeling.entries.forEach { f ->
            Box(Modifier.pressable(feel = Feel.Light) { pick(f) }.size(56.dp, 44.dp).background(if (f == mine) Ember.wash else Color.Transparent, Capsule).semantics { contentDescription = f.word; selected = f == mine }, Alignment.Center) { f.Mark(18f, if (f == mine) Ember.ember else Ember.ink) }
        }
    }
}

/** The marks on a message's corner. Tapping takes yours off. */
@Composable
fun ReactionMarks(all: List<ChatReaction>, name: (String?) -> String, modifier: Modifier = Modifier, takeOff: (ChatFeeling) -> Unit) {
    val known = all.mapNotNull { r -> ChatFeeling.of(r.kind)?.let { r to it } }; val mine = known.firstOrNull { it.first.mine }?.second
    val said = known.joinToString(", ") { (r, f) -> (if (r.mine) L("You") else name(r.by)) + ": " + f.word }
    Row(modifier.pressable(mine != null, Feel.Light) { mine?.let(takeOff) }.heightIn(min = 28.dp).background(Ember.solidGlass, Capsule).border(1.dp, Ember.line, Capsule).padding(horizontal = 12.dp)
        .clearAndSetSemantics { contentDescription = said }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
        // The same one from several of you shows once, with how many.
        ChatFeeling.entries.forEach { f ->
            val n = known.count { it.second == f }
            if (n > 0) Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) { f.Mark(); if (n > 1) Text("$n", style = scaled(13f, FontWeight.SemiBold, 1.35f), color = Ember.ink) }
        }
    }
}

/** The message being answered or edited, above the box, with a way out. */
@Composable
fun ChatStrip(title: String, words: String, close: () -> Unit) {
    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        val bar = Ember.ember
        Column(Modifier.weight(1f).drawBehind { drawRoundRect(bar, Offset.Zero, Size(4.dp.toPx(), size.height), CornerRadius(2.dp.toPx())) }.padding(start = 16.dp, top = 2.dp, bottom = 2.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) {
            Text(title, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
            Text(words, style = Typo.footnote, color = Ember.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        Box(Modifier.pressable(feel = null) { close() }.size(44.dp).semantics { contentDescription = L("Cancel") }, Alignment.Center) { Icon(sf("xmark"), null, Modifier.size(17.dp), tint = Ember.ink2) }
    }
}

/** The place a plan is about, above the box: nothing goes to your friend until you send it. */
@Composable
fun ReadyPlace(place: Place, first: String, send: () -> Unit, close: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 4.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        PlaceThumb(place, Modifier.size(52.dp).clearAndSetSemantics { }, side = 52.dp, cornerRadius = 12f)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(place.name, style = Typo.headline, color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(L("Send it to %@, then pick a day together.", first), style = Typo.secondary, color = Ember.ink2)
        }
        CreamButton(L("Send"), action = send)
        Box(Modifier.pressable(feel = null) { close() }.size(44.dp).semantics { contentDescription = L("Cancel") }, Alignment.Center) { Icon(sf("xmark"), null, Modifier.size(13.dp), tint = Ember.ink2) }
    }
}

/** Your friend is writing: three dots, lit one after the other. */
@Composable
fun TypingBubble(first: String) {
    val still = LocalReduceMotion.current; val c = Ember.ink2
    val t = if (still) null else rememberInfiniteTransition(label = "typing").animateFloat(0f, 3f, infiniteRepeatable(tween(1200, easing = LinearEasing)), label = "typing")
    Box(Modifier.background(Ember.wash, corner(Corner.tile)).padding(horizontal = 16.dp).height(44.dp).clearAndSetSemantics { contentDescription = L("%@ is typing", first) }, Alignment.Center) {
        Box(Modifier.size(24.dp, 8.dp).drawBehind {
            val r = 2.6.dp.toPx(); val at = t?.value ?: -9f
            for (i in 0..2) { val away = kotlin.math.abs(at - i - 0.5f); val on = if (t == null) 1f else if (away < 0.75f) 1f else 0.35f; drawCircle(c.copy(alpha = c.alpha * on), r, Offset(size.width * (i * 2 + 1) / 6, size.height / 2)) }
        })
    }
}

// MARK: - Links

/** A page someone put in a message: its name when there is one, and whose page it is. */
@Composable
fun ChatLinkRow(url: String, open: () -> Unit) {
    var title by remember(url) { mutableStateOf<String?>(null) }
    LaunchedEffect(url) { title = LinkTitles.title(url) }
    Row(Modifier.widthIn(max = 280.dp).plate(corner(Corner.tile)).pressable { open() }.padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(40.dp).background(Ember.wash, CircleShape), Alignment.Center) { Icon(sf(if (LinkTitles.isVideo(url)) "play.fill" else "link"), null, Modifier.size(19.dp), tint = Ember.ink) }
        Column(Modifier.weight(1f, fill = false), Arrangement.spacedBy(4.dp)) {
            Text(title ?: LinkTitles.plain(url), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(LinkTitles.site(url), style = Typo.secondary, color = Ember.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
    }
}

/** What a page calls itself, asked for once. Never from Instagram, Facebook or Threads: Meta doesn't allow it. */
object LinkTitles {
    private val known = HashMap<String, String?>()
    fun site(u: String): String = (Uri.parse(u).host ?: "").lowercase().removePrefix("www.")
    private fun on(u: String, vararg sites: String): Boolean { val h = site(u); return sites.any { h == it || h.endsWith(".$it") } }
    fun isVideo(u: String): Boolean { val p = Uri.parse(u).path ?: ""; return on(u, "tiktok.com", "youtube.com", "youtu.be") || (on(u, "instagram.com") && listOf("/reel", "/reels", "/share/r").any { p.startsWith(it) }) }
    /** What it's called before we know better, or when we're not allowed to ask. */
    fun plain(u: String): String = if (on(u, "instagram.com")) (if (isVideo(u)) L("A Reel") else L("An Instagram page")) else if (on(u, "tiktok.com")) L("A TikTok") else L("A page")
    /** Only a named site on the open web: never a number, a machine on the same Wi-Fi, or Meta. */
    fun mayAsk(u: String): Boolean {
        val x = Uri.parse(u); val h = site(u); val last = h.substringAfterLast(".")
        return x.scheme == "https" && x.port == -1 && x.userInfo == null && "." in h && last.length > 1 && last.all { it.isLetter() } && last !in setOf("local", "internal", "localhost", "lan", "home") &&
            !on(u, "instagram.com", "facebook.com", "fb.com", "fb.watch", "threads.net", "threads.com", "meta.com")
    }
    /** No cookies and nothing kept: the page learns only that someone opened it. A page that sends you on to somewhere we wouldn't ask isn't followed. */
    private val web by lazy { OkHttpClient.Builder().followRedirects(false).callTimeout(8, TimeUnit.SECONDS).build() }
    suspend fun title(u: String): String? {
        if (known.containsKey(u)) return known[u]
        if (AppConfig.demo || !mayAsk(u)) return null
        val got = withContext(Dispatchers.IO) { runCatching {
            var at = u
            repeat(6) {
                web.newCall(Request.Builder().url(at).header("Accept", "text/html").build()).execute().use { r ->
                    if (r.isRedirect) { val to = r.header("Location")?.let { r.request.url.resolve(it) }?.toString(); if (to == null || !mayAsk(to)) return@runCatching Result.success<String?>(null); at = to }
                    else if (r.code != 200 || r.header("Content-Type")?.contains("html") != true) return@runCatching Result.success<String?>(null)
                    else { val src = r.body.source(); src.request(200_000); return@runCatching Result.success(read(src.buffer.snapshot(minOf(200_000L, src.buffer.size).toInt()).utf8())) }
                }
            }
            Result.success<String?>(null)
        }.getOrNull() } ?: return null   // no signal: asks again next time
        return got.getOrNull().also { known[u] = it }
    }
    private val tries = listOf(Regex("""<meta[^>]+property=["']og:title["'][^>]+content="([^"]+)"""", RegexOption.IGNORE_CASE), Regex("""<meta[^>]+content="([^"]+)"[^>]+property=["']og:title["']""", RegexOption.IGNORE_CASE), Regex("""<title[^>]*>([^<]+)</title>""", RegexOption.IGNORE_CASE))
    fun read(html: String): String? {
        var t = tries.firstNotNullOfOrNull { it.find(html)?.groupValues?.get(1) } ?: return null
        for ((a, b) in listOf("&quot;" to "\"", "&#39;" to "'", "&#x27;" to "'", "&rsquo;" to "\u2019", "&nbsp;" to " ", "&lt;" to "<", "&gt;" to ">", "&amp;" to "&")) t = t.replace(a, b)
        return t.split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ").take(140).ifEmpty { null }
    }
}

/** A message's words with its links to tap. */
object ChatWords {
    /** Web pages only: nothing a friend writes can ring, mail or open anything else. */
    fun links(t: String): List<Pair<IntRange, String>> {
        if ("." !in t) return emptyList()
        val m = android.util.Patterns.WEB_URL.matcher(t); val out = mutableListOf<Pair<IntRange, String>>()
        while (m.find()) {
            val s = m.group(); val from = m.start()
            // Part of an email address isn't a page.
            if (from > 0 && t[from - 1] == '@' || t.getOrNull(m.end()) == '@') continue
            val low = s.lowercase(); val rest = when { low.startsWith("https://") -> s.drop(8); low.startsWith("http://") -> s.drop(7); "://" in low -> continue; else -> s }
            out.add((from until m.end()) to "https://$rest")
        }
        return out
    }
    fun styled(t: String, open: (String) -> Unit): AnnotatedString = buildAnnotatedString {
        append(t)
        for ((r, u) in links(t)) addLink(LinkAnnotation.Clickable(u, TextLinkStyles(SpanStyle(textDecoration = TextDecoration.Underline))) { open(u) }, r.first, r.last + 1)
    }
}

// MARK: - Swipe to answer

/** Swipe a message to the right to answer it. Never from the screen's edge: that's the way back. */
@Composable
fun SwipeToAnswer(answer: () -> Unit, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    val x = remember { Animatable(0f) }; var ready by remember { mutableStateOf(false) }; val scope = rememberCoroutineScope(); val feel = rememberFeel(); val go by rememberUpdatedState(answer)
    val far = with(LocalDensity.current) { 56.dp.toPx() }; val edge = with(LocalDensity.current) { 32.dp.toPx() }; var left by remember { mutableFloatStateOf(0f) }
    Box(modifier.fillMaxWidth().onGloballyPositioned { left = it.positionInWindow().x }.pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            if (left + down.position.x <= edge) return@awaitEachGesture
            var moved = 0f
            val first = awaitHorizontalTouchSlopOrCancellation(down.id) { c, over -> if (over > 0) { moved = over; c.consume() } } ?: return@awaitEachGesture
            var done = false
            fun show() { val s = if (moved < far) maxOf(0f, moved) else far + (moved - far) * 0.2f; scope.launch { x.snapTo(s) }; val r = moved >= far; if (r != ready) { ready = r; if (r) feel(Feel.Medium) } }
            show()
            done = horizontalDrag(first.id) { c -> moved += c.positionChange().x; c.consume(); show() }
            if (done && ready) go()
            ready = false
            scope.launch { x.animateTo(0f, Weight.settle()) }
        }
    }) {
        Icon(sf("arrowshape.turn.up.left.fill"), null, Modifier.align(Alignment.CenterStart).size(19.dp).graphicsLayer { alpha = minOf(1f, x.value / far) }, tint = if (ready) Ember.link else Ember.ink2)
        Box(Modifier.fillMaxWidth().graphicsLayer { translationX = x.value }) { content() }
    }
}

// MARK: - Finding something in it

@Composable
fun ChatSearch(show: Boolean, onDismiss: () -> Unit, friend: Friend, pick: (ChatMessage) -> Unit) = Sheet(show, onDismiss) {
    var words by remember { mutableStateOf("") }; var found by remember { mutableStateOf(listOf<ChatMessage>()) }
    /** What `found` is the answer to. */
    var answered by remember { mutableStateOf<String?>(null) }; var failed by remember { mutableStateOf(false) }; var tries by remember { mutableIntStateOf(0) }
    val q = words.trim(); val close = LocalDismiss.current
    LaunchedEffect(q, tries) {
        failed = false
        if (q.length < 2) { found = emptyList(); answered = null; return@LaunchedEffect }
        delay(300)
        val r = Chats.search(q, friend.id)
        if (r != null) { found = r; answered = q } else failed = true
    }
    Column(Modifier.fillMaxSize().imePadding()) {
        SheetBar(L("Search"), close)
        SearchField(words, { words = it }, if (friend.crewId == null) L("Search your chat with %@", FirstName.of(friend.name)) else L("Search this chat"), Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp), start = true)
        LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, bottom = 32.dp)) {
            if (failed) item { LoadFailedRow(Modifier.padding(top = 24.dp), L("Couldn't search this chat.")) { tries += 1 } }
            else if (q.length > 1 && answered == q && found.isEmpty()) item { Text(L("Nothing with those words"), Modifier.padding(top = 24.dp), style = Typo.body, color = Ember.ink2) }
            if (q.length > 1) items(found, { it.id }) { m -> Lined(below = true) {
                Column(Modifier.fillMaxWidth().rowPress { close(); pick(m) }.padding(vertical = 12.dp), Arrangement.spacedBy(4.dp)) {
                    Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
                        Text(if (m.mine) L("You") else FirstName.of((m.by?.let { Chats.face(it, friend) } ?: friend).name), Modifier.weight(1f).alignByBaseline(), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                        Text(DayText.text(m.createdAt, "dMMMy"), Modifier.alignByBaseline(), style = Typo.footnote, color = Ember.ink2)
                    }
                    Text(m.text ?: "", style = Typo.body, color = Ember.ink, maxLines = 3, overflow = TextOverflow.Ellipsis)
                }
            } }
        }
    }
}

/** Who a chat is with, as a face: theirs, or the crew's first few. */
@Composable
fun ChatFace(chat: Friend, size: Dp = 40.dp) {
    val people = if (chat.crewId == null) emptyList() else Chats.crews[chat.id]?.others?.map { it.friend } ?: emptyList()
    if (people.size > 1) CrewPair(people, size, Theme.ground) else Avatar(people.firstOrNull() ?: chat, size)
}
