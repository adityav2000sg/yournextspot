package com.adityavaidya.chili.app.ask

import android.graphics.Bitmap
import android.graphics.Paint
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLifecycleOwner
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.view.WindowCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.friends.FriendBubbles
import com.adityavaidya.chili.app.log.VisitRoute
import com.adityavaidya.chili.app.onboarding.SignInButtons
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.app.search.SearchAddView
import com.adityavaidya.chili.app.tables.TableDetails
import com.adityavaidya.chili.app.tables.TableHands
import com.adityavaidya.chili.app.trips.TripDesk
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.KindLight
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route
import com.adityavaidya.chili.kit.nav.rememberFeel
import java.time.Instant
import kotlin.math.max
import kotlin.math.min
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/*
 * Ask Chili: the screen (AskView.swift).
 *
 * A conversation. At rest there's only the living shape and somewhere to type. Once something is said the shape moves up and gets smaller,
 * still doing the acting, and what was said runs under it: theirs on the right, Chili's answers on the left, newest question at the top of
 * the room with its answer below. The field never leaves the bottom.
 */

/** Ask is dark whatever the phone is set to. The clock and the tab bar lie over it, so they're told. */
object AskPage { var isOpen by mutableStateOf(false); internal set }

/** Tests and pictures: `--es ask "that hummus"` asks as soon as the tab is up; `--ez askPhoto true` draws stripes and dots, so a photo that doesn't line up shows. */
object AskTest { var question: String? = null; var photo = false; var consent = false }

/** What has been seen of the conversation, kept as long as the conversation is. */
private class AskSeen {
    /** The answer that has been let through. Any other that counts waits behind Chili Pro once the free three are gone. */
    var paid by mutableIntStateOf(0)
    /** Lists opened to their full length, by the message they answer. */
    var whole by mutableStateOf<Set<Int>>(emptySet())
    /** The answer a place was opened from; the one the account and prices were read for; told in this visit that the free ones are gone. */
    var opened = 0; var ready = 0; var limited = false; var left: Instant? = null
    /** The answer that has been said aloud and counted. */
    var landed = 0
    companion object { val shared = AskSeen() }
}

@Composable
fun AskView() {
    val talk = AskTalk.shared; val seen = AskSeen.shared; val pages = LocalPages.current; val scope = rememberCoroutineScope(); val c = LocalContext.current; val still = LocalReduceMotion.current
    val isOn = AppRouter.showing == "ask"; val view = LocalView.current; val focus = remember { FocusRequester() }; val focuses = LocalFocusManager.current
    var writing by remember { mutableStateOf(false) }; var text by remember { mutableStateOf("") }; var typed by remember { mutableIntStateOf(0) }
    // Friends picked from the bubbles for this question.
    var named by remember { mutableStateOf<List<Friend>>(emptyList()) }
    // The suitcase is on its way down into the Trips tab. The words go first, so it never falls through them.
    var sinking by remember { mutableStateOf(false) }; var hushed by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }; var signing by remember { mutableStateOf(false) }; var offering by remember { mutableStateOf(false) }; var thanking by remember { mutableStateOf(false) }
    // A pick Apple Maps doesn't have: tapping it says so.
    var unplaced by remember { mutableStateOf<String?>(null) }
    // The picture coming up through the metal, and whether the real one lies on it yet.
    var picture by remember { mutableStateOf<Bitmap?>(null) }; var landed by remember { mutableStateOf(false) }
    val stage = talk.stage; val reply = talk.reply; val resting = stage == AskTalk.Stage.Resting
    val locked = reply?.counts == true && seen.paid != talk.turn && !talk.mayAsk(talk.question)
    // Nothing is on top of it, so the shape may draw.
    val isBare = isOn && pages.isEmpty && !adding && !offering && !thanking && reply?.table?.offering != true
    val naming = writing && FriendTyping.fitting(text, false).isNotEmpty()
    val feel = rememberFeel(); val whole = rememberGraphicsLayer()

    // MARK: Doing things

    fun clear() { talk.clear(); picture = null; landed = false; seen.whole = emptySet() }
    fun send(q: String) {
        if (q.isBlank()) return
        // One whose name was typed away again isn't meant any more.
        val who = named.filter { FriendTyping.fold(it.name) in FriendTyping.fold(q) }
        focuses.clearFocus(); text = ""; landed = false; picture = null; named = emptyList()
        Session.scope.launch { talk.ask(q, who) }
    }
    /** The last one picked of a name is the one meant. */
    fun pick(f: Friend) { named = named.filter { FriendTyping.fold(it.name) != FriendTyping.fold(f.name) } + f }
    /** A field of more than one line writes Return as a new line: here it still sends. Lines pasted in become one. */
    fun returned(t: String, was: String) {
        val lines = t.split('\n').filter { it.isNotEmpty() }; val breaks = t.count { it == '\n' }; val key = breaks == 1 && t.length == was.length + 1
        text = lines.joinToString(if (key) "" else " ").take(300)
        if (breaks == 1 && (t.endsWith('\n') || key)) send(text)
    }
    /** The suitcase falls into the Trips tab, and Trips opens out of it with the trip already on its way. */
    fun handOver(q: String) {
        if (sinking) return
        val turn = talk.turn
        hushed = true; sinking = true
        scope.launch {
            // All the way down before Trips is called: opening it takes the phone a moment, and that would stop it in mid-air.
            delay(if (still) 300 else 620)
            if (talk.turn != turn || AppRouter.showing != "ask") { sinking = false; hushed = false; return@launch }
            TripDesk.take(q, runCatching { whole.toImageBitmap() }.getOrNull())
            // Behind the other tab: at rest again for when they come back.
            delay(700); clear(); sinking = false; hushed = false
        }
    }
    /** Reads what an offer needs while they're on the place's page, so on the way back it's there at once or not at all. */
    fun openedPlace() {
        seen.opened = talk.turn
        if (!ProNudge.mayOffer || ProNudge.used) return
        val turn = talk.turn
        // Pro given to the account since it was last open (First Edition, a free month).
        Session.scope.launch { Session.refresh(); if (!Pro.canBuy) Pro.loadPlans(); if (Pro.canBuy) seen.ready = turn }
    }
    fun act(what: AskReply.Do) { when (what) {
        is AskReply.Do.OpenVisit -> Store.visits.firstOrNull { it.id == what.id }?.let { pages.push(VisitRoute(it.id)); openedPlace() }
        AskReply.Do.AddPlace -> adding = true
        AskReply.Do.SignIn -> signing = true
        is AskReply.Do.TryCity -> { landed = false; picture = null; Session.scope.launch { talk.tryCity(what.city, what.country) } }
        is AskReply.Do.Plan -> handOver(what.sentence)
    } }

    // MARK: What happens around it

    LaunchedEffect(isOn, pages.isEmpty) { AskPage.isOpen = isOn && pages.isEmpty }
    val dark = LocalDark.current
    (c as? android.app.Activity)?.let { a -> DisposableEffect(AskPage.isOpen, dark) {
        val bars = WindowCompat.getInsetsController(a.window, a.window.decorView)
        if (AskPage.isOpen) { bars.isAppearanceLightStatusBars = false; bars.isAppearanceLightNavigationBars = false }
        onDispose { bars.isAppearanceLightStatusBars = !dark; bars.isAppearanceLightNavigationBars = !dark }
    } }
    val owner = LocalLifecycleOwner.current; var front by remember { mutableStateOf(true) }
    DisposableEffect(owner) {
        val o = LifecycleEventObserver { _, e ->
            if (e == Lifecycle.Event.ON_STOP) { seen.left = Instant.now(); front = false }
            // The same visit for as long as ProNudge says so.
            if (e == Lifecycle.Event.ON_RESUME) {
                val gone = seen.left?.let { Instant.now().epochSecond - it.epochSecond } ?: 0; seen.left = null; front = true
                if (gone >= ProTiming.away) seen.limited = false
                // Hours later it's another conversation: "tonight" in the old one isn't tonight. A table on its way stays.
                if (gone >= 4 * 3600 && talk.reply?.table == null && text.isEmpty()) clear()
            }
        }
        owner.lifecycle.addObserver(o); onDispose { owner.lifecycle.removeObserver(o) }
    }
    // A booking page was open when they left: asked about once, when they're back here with nothing else going on.
    LaunchedEffect(isOn && front) { if (isOn && front && text.isEmpty()) talk.resume() }
    // Someone else signed in: the last person's question goes with them. Signed in from here: the question they asked goes again, nothing to type twice.
    val me = Session.user?.id; var was by remember { mutableStateOf(me) }
    LaunchedEffect(me) { val before = was; was = me; if (signing && me != null) { signing = false; send(talk.question) } else if (before != null && before != me) clear() }
    LaunchedEffect(isOn) { if (isOn && AskTest.consent) { AskTest.consent = false; talk.question = AskTest.question.orEmpty(); AskTest.question = null; talk.stage = AskTalk.Stage.Consent }; if (isOn) AskTest.question?.let { AskTest.question = null; send(it) } }

    LaunchedEffect(talk.turn) {
        val r = talk.reply ?: return@LaunchedEffect; val turn = talk.turn
        if (seen.landed != turn) {
            seen.landed = turn; feel(Feel.Medium)
            if (locked) seen.limited = true else { seen.paid = turn; talk.opened(); if (r.counts && (Pro.active || !talk.isPaid)) talk.isPaid = Pro.usedAsk(talk.question) || talk.isPaid }
            val said = if (locked) listOf(L("You've had your three free ones this month.")) else if (r.picks.isEmpty()) listOf(r.title) + r.lines + r.rows.take(5).map { "${it.title}. ${it.line}" } else listOfNotNull(r.before) + r.picks.map { "${it.place.name}. ${it.spot.vote.line}" }
            @Suppress("DEPRECATION") view.announceForAccessibility(said.joinToString(" "))
        }
        // Asked for plainly, so it isn't asked twice: a moment to read the words, and it goes. The button goes sooner.
        val plan = r.action?.first as? AskReply.Do.Plan ?: return@LaunchedEffect
        delay(if ((c.getSystemService(android.content.Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager)?.isTouchExplorationEnabled == true) 4000 else 1900)
        if (talk.turn == turn && AppRouter.showing == "ask" && pages.isEmpty && !adding && !offering && !thanking && !writing && text.isEmpty() && front && talk.reply != null) handOver(plan.sentence)
    }
    // Back from the place they opened: the one time Ask brings up Pro by itself.
    var away by remember { mutableStateOf(false) }
    LaunchedEffect(pages.isEmpty) {
        if (!pages.isEmpty) { away = true; return@LaunchedEffect }
        if (!away) return@LaunchedEffect
        away = false
        val turn = talk.turn; val opened = seen.opened; seen.opened = 0
        if (opened != turn || turn == 0) return@LaunchedEffect
        // Once the page has slid away.
        delay(600)
        val r = talk.reply ?: return@LaunchedEffect; val d = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
        val busy = talk.turn != turn || !isOn || adding || offering || writing || text.isNotEmpty() || !front || SomethingOpen.now
        val last = d.getLong("ask.offered", 0).takeIf { it > 0 }?.let(Instant::ofEpochMilli)
        if (!AskOffer.shows(AskOffer.Moment(r.counts && !locked, r.cautious, opened = true, limited = seen.limited, last = last, allowed = ProNudge.mayOffer && !ProNudge.used, ready = seen.ready == turn, busy = busy), Instant.now())) return@LaunchedEffect
        d.edit().putLong("ask.offered", System.currentTimeMillis()).apply(); ProNudge.use(); thanking = true
    }

    // MARK: The picture

    val visit = reply?.visit; var bare by remember { mutableStateOf<Pair<String, Experience>?>(null) }; val card = rememberGraphicsLayer()
    LaunchedEffect(talk.turn, visit?.id, locked) {
        landed = false
        if (visit == null) { picture = null; return@LaunchedEffect }
        // Their own photo from that visit, or the place's name on its kind's colour. Never anyone else's picture.
        val own = withContext(Dispatchers.IO) { if (AskTest.photo) AskPicture.sample() else visit.photoFiles.firstOrNull()?.let(AskPicture::own) }
        val plain = own ?: run {
            bare = (if (locked) "" else visit.place.name) to visit.place.experience
            repeat(3) { withFrameNanos { } }
            runCatching { card.toImageBitmap().asAndroidBitmap().copy(Bitmap.Config.ARGB_8888, false) }.getOrNull().also { bare = null }
        }
        picture = if (locked) plain?.let { p -> withContext(Dispatchers.Default) { AskPicture.blurred(p) } } else plain
        // The metal takes this long to go still; then the real picture lies exactly on it.
        delay(if (still) 400 else 1250); landed = true
    }

    // A held answer gives nothing away: not the number of cups, not who's bigger.
    val pose: AskPose = when (stage) {
        AskTalk.Stage.Resting -> if (text.isEmpty()) AskPose.Resting else AskPose.Typing(AskWords.form(text))
        AskTalk.Stage.Consent -> AskPose.Resting
        is AskTalk.Stage.Looking -> remember(talk.question) { AskPose.Looking(listOf(AskForm.Pin, AskWords.form(talk.question) ?: AskForm.Fork)) }
        is AskTalk.Stage.Answered -> stage.reply.pose.let { p -> if (!locked) p else when (p) { is AskPose.Count -> AskPose.Holding(p.form); is AskPose.People, is AskPose.Split -> AskPose.Holding(AskForm.Person); else -> p } }
    }
    val spoken = when (stage) { AskTalk.Stage.Resting -> L("Ready for a question"); AskTalk.Stage.Consent -> L("Waiting for your answer"); is AskTalk.Stage.Looking -> L("Looking"); is AskTalk.Stage.Answered -> L("The answer is below") }

    CompositionLocalProvider(LocalDark provides true) {
        BoxWithConstraints(Modifier.fillMaxSize().background(AskGround).drawWithContent { if (sinking) { whole.record { this@drawWithContent.drawContent() }; drawLayer(whole) } else drawContent() }) {
            val density = LocalDensity.current; val head = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
            // The tab bar's own room, or the keyboard's.
            val foot = maxOf(WindowInsets.navigationBars.asPaddingValues().calculateBottomPadding() + 83.dp, WindowInsets.ime.asPaddingValues().calculateBottomPadding())
            val page = max(0f, (maxHeight - head - foot).value); val width = maxWidth.value; val isPhoto = pose is AskPose.Photo
            // How tall the shape's own room is above the conversation. A photo that is the answer gets more. Very large words get most.
            val stand = if (density.fontScale > 1.6f) (if (isPhoto) min(page * 0.24f, 190f) else 92f) else if (isPhoto) min(page * 0.36f, 290f) else min(max(page * 0.24f, 92f), 170f)
            // At rest: where the title ends and where the suggestions begin. Nothing is drawn before they've been laid out.
            var top by remember { mutableStateOf<Float?>(null) }; var bottom by remember { mutableStateOf<Float?>(null) }

            Shape(pose, picture, landed, resting, isPhoto, width, maxHeight.value, if (resting) top ?: 0f else head.value, if (resting) bottom ?: 0f else head.value + stand, width > 1 && (!resting || top != null && bottom != null), sinking, hushed, isBare, typed, spoken) { focuses.clearFocus() }

            val words by animateFloatAsState(if (hushed) 0f else 1f, tween(180), label = "words")
            Column(Modifier.fillMaxSize().padding(top = head, bottom = foot).widthIn(max = 640.dp).align(Alignment.TopCenter).alpha(words)) {
                if (resting) {
                    Text(L("Where to next?"), Modifier.onGloballyPositioned { if (isOn) top = with(density) { (it.positionInRoot().y + it.size.height).toDp().value } }.padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 4.dp).semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
                    Spacer(Modifier.weight(1f))
                } else {
                    Box(Modifier.fillMaxWidth().height(stand.dp)) { Chip(L("New"), Modifier.align(Alignment.TopEnd).padding(horizontal = Theme.margin.dp).padding(top = 4.dp).semantics { contentDescription = L("New question") }) { clear() } }
                    Conversation(Modifier.weight(1f), talk, seen, locked, ::act, { offering = true }, { unplaced = it }, { openedPlace() }) { focuses.clearFocus() }
                }
                Box(Modifier.fillMaxWidth().onGloballyPositioned { if (resting && isOn) bottom = with(density) { it.positionInRoot().y.toDp().value } }) {
                    val more = when (stage) { AskTalk.Stage.Resting -> if (writing || text.isNotEmpty()) emptyList() else AskTalk.starters(); is AskTalk.Stage.Answered -> if (locked) emptyList() else stage.reply.more; else -> emptyList() }
                    if (naming && !resting) FriendBubbles(text, { text = it }, Modifier.padding(vertical = 8.dp)) { pick(it) } else if (more.isNotEmpty()) key(talk.turn, resting) {
                        val sideways = @Composable { Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp, vertical = 4.dp), Arrangement.spacedBy(8.dp)) { for (q in more) Suggestion(q) { send(q) } } }
                        // At rest, three under each other, each read in full: something you had, where to go now, a whole trip.
                        // In a row all but the first were off the screen, and nobody new could tell what to ask.
                        if (resting) WhenItFits({ Column(Modifier.padding(horizontal = Theme.margin.dp, vertical = 4.dp), Arrangement.spacedBy(8.dp)) { for (q in more.take(3)) Suggestion(q) { send(q) } } }, sideways) else sideways()
                    }
                }
                if (stage == AskTalk.Stage.Consent) AskConsentButtons { yes -> Session.scope.launch { talk.consent(yes) } } else Box {
                    Field(text, writing, focus, { writing = it }, { t ->
                        val old = text
                        if ('\n' in t) returned(t, old) else { text = t.take(300); if (t.isNotEmpty() && t != old) typed += 1 }
                    }) { send(text) }
                    // At rest the names float over the foot of the shape, which stays exactly as it was.
                    if (naming && resting) Box(Modifier.layout { m, k -> val p = m.measure(k.copy(minHeight = 0)); layout(p.width, 0) { p.place(0, -p.height) } }) { FriendBubbles(text, { text = it }, Modifier.padding(vertical = 8.dp)) { pick(it) } }
                }
            }
            // The card for a visit without a photo, drawn once out of sight and laid on the metal as its picture.
            bare?.let { (n, k) -> Box(Modifier.wrapContentSize(Alignment.TopStart, unbounded = true).size(320.dp, 290.dp).drawWithContent { card.record { this@drawWithContent.drawContent() } }.clearAndSetSemantics { }) { AskBareCard(n, k) } }
        }
    }
    reply?.table?.let { TableHands(it) }
    FullCover(adding, { adding = false }) { SearchAddView(onClose = { adding = false }) }
    ProCover(offering, { offering = false }, ProFrom.ask, carriesOn = true)
    ProCover(thanking, { thanking = false }, ProFrom.answer)
    Sheet(signing, { signing = false }) { AskSignIn() }
    Alert(unplaced != null, { unplaced = null }, L("Couldn't find it on Maps"), L("%@ didn't turn up on Apple Maps. Try searching for it yourself.", unplaced ?: ""), listOf(DialogButton(L("OK"), ButtonKind.Cancel)))
}

// MARK: - The shape

@Composable
private fun Shape(pose: AskPose, picture: Bitmap?, landed: Boolean, resting: Boolean, isPhoto: Boolean, width: Float, height: Float, from: Float, to: Float, known: Boolean, sinking: Boolean, hushed: Boolean, isBare: Boolean, typed: Int, spoken: String, tapped: () -> Unit) {
    val still = LocalReduceMotion.current
    val w = min(width, 520f); val h = w * AskMotion.HEIGHT / AskMotion.WIDTH; val u = AskShape.unit(w, h)
    // It takes the room the words leave it, and gets smaller before a word does. At rest between the title and the suggestions. In a conversation, in its own room at the top.
    val room = max(0f, to - from); val k0 = min(1f, room / ((if (isPhoto) 318f else 330f) * max(u, 0.01f)))
    val card = AskShape.frame(pose, w, h); val middle = card?.let { it.center.y - h / 2 } ?: 0f; val seen = room > 84
    // Set a moment after the first real layout: only then does a change of place move instead of being there.
    var placed by remember { mutableStateOf(false) }; LaunchedEffect(known) { if (known && !placed) { delay(300); placed = true } }
    val move: AnimationSpec<Float> = if (still || !placed) snap() else Weight.settle()
    val there by animateFloatAsState((from + to) / 2 - h / 2 - middle * k0, move, label = "there"); val k by animateFloatAsState(k0, move, label = "size")
    // Down onto the Trips tab, the middle one, getting smaller as it goes. It stays there in sight until Trips opens. A wide window fades it.
    val falls = !still && width < 600; val fall by animateFloatAsState(if (sinking) 1f else 0f, if (!sinking) snap() else if (still) Weight.fade() else tween(500, 100, CubicBezierEasing(0.5f, 0f, 0.8f, 0.6f)), label = "fall")
    val up = landed && picture != null; val lies by animateFloatAsState(if (up) 1f else 0f, if (up) Weight.fade() else snap(), label = "picture"); val alone by animateFloatAsState(if (hushed) 1f else 0f, tween(180), label = "alone")
    Box(Modifier.fillMaxWidth().wrapContentSize(Alignment.TopCenter, unbounded = true).size(w.dp, h.dp).graphicsLayer {
        val s = max(k, 0.2f); val mid = there + middle * k + h / 2; val shrink = if (falls) 1 - 0.5f * fall else 1f
        // Scaled about its own middle, then about the middle of what it shows, on the way to the tab.
        scaleX = s * shrink; scaleY = s * shrink; val centre = there + h / 2; val now = mid + (centre - mid) * shrink
        translationY = (now - h / 2 + if (falls) fall * (height - 61 - mid) else 0f) * density
        alpha = (if (seen && known) 1f else 0f) * if (falls) 1f else 1 - fall
    }) {
        // The real picture is up: nothing of the metal under it shows past its edges.
        AskShapeView(pose, picture, Store.visits.isEmpty(), typed, isBare && seen && known && !(up && lies > 0.99f), spoken, Modifier.fillMaxSize().alpha(1 - lies), tapped)
        Canvas(Modifier.fillMaxSize()) {
            // Made smaller, the light on the floor would stop in a straight line short of the screen's edge: it fades out sooner.
            if (k0 < 0.98f && !isPhoto) {
                val a = arrayOf(0f to AskGround, 0.25f to AskGround.copy(alpha = 0.86f), 0.55f to AskGround.copy(alpha = 0.42f), 1f to AskGround.copy(alpha = 0f)); val side = size.width * 0.26f
                drawRect(Brush.horizontalGradient(*a, startX = 0f, endX = side), size = Size(side, size.height)); drawRect(Brush.horizontalGradient(*a, startX = size.width, endX = size.width - side), Offset(size.width - side, 0f), Size(side, size.height))
            }
            // Falling, it's alone on the page: a soft pool of light, no edges.
            if (alone > 0) scale(1f, size.height / size.width) { drawRect(Brush.radialGradient(0f to AskGround.copy(alpha = 0f), 0.42f to AskGround.copy(alpha = 0f), 0.9f to AskGround, center = center, radius = size.width / 2), Offset(0f, center.y - size.width / 2), Size(size.width, size.width), alpha = alone) }
        }
        if (picture != null && card != null && lies > 0) Image(picture.asImageBitmap(), null, Modifier.offset(card.left.dp, card.top.dp).size(card.width.dp, card.height.dp).alpha(lies).clip(RoundedCornerShape((26 * u).dp)), contentScale = ContentScale.Crop)
    }
}

// MARK: - The conversation

@Composable
private fun Conversation(modifier: Modifier, talk: AskTalk, seen: AskSeen, locked: Boolean, act: (AskReply.Do) -> Unit, pro: () -> Unit, unplaced: (String) -> Unit, openedPlace: () -> Unit, dragged: () -> Unit) {
    val scroll = rememberScrollState(); val still = LocalReduceMotion.current; var room by remember { mutableIntStateOf(0) }; var now by remember { mutableIntStateOf(0) }; var asking by remember { mutableLongStateOf(0L) }
    val pulls by scroll.interactionSource.collectIsDraggedAsState(); LaunchedEffect(pulls) { if (pulls) dragged() }
    val last = talk.turns.lastOrNull()?.id; val go = with(LocalDensity.current) { 12.dp.roundToPx() }
    LaunchedEffect(last) { asking = System.currentTimeMillis(); repeat(2) { withFrameNanos { } }; if (still) scroll.scrollTo(now) else scroll.animateScrollTo(now, Weight.settle()) }
    // The keyboard going away makes the room taller, and what is said last stays in it. Only right after asking: back from a place's page, they're still where they had read to.
    LaunchedEffect(room) { if (System.currentTimeMillis() - asking < 2000) { withFrameNanos { }; scroll.scrollTo(now) } }
    val tall = with(LocalDensity.current) { max(0, room - 2 * go).toDp() }
    Column(modifier.fillMaxWidth().onSizeChanged { room = it.height }.verticalScroll(scroll).padding(horizontal = Theme.margin.dp, vertical = 12.dp), Arrangement.spacedBy(32.dp)) {
        for (t in talk.turns.dropLast(1)) key(t.id) { Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) { Bubble(t.question); t.reply?.let { Earlier(it, t, seen, unplaced) } } }
        // As tall as the room, so the newest question can come to the top of it however short the answer is.
        Column(Modifier.fillMaxWidth().onGloballyPositioned { now = it.positionInParent().y.toInt() }.heightIn(min = tall), Arrangement.spacedBy(16.dp)) {
            Bubble(talk.question)
            when (val s = talk.stage) {
                AskTalk.Stage.Resting -> {}
                AskTalk.Stage.Consent -> Rise { AskConsentWords() }
                is AskTalk.Stage.Looking -> key(s.steps) { Steps(s.steps) }
                is AskTalk.Stage.Answered -> key(talk.turn) { Rise { if (locked) Held(s.reply, pro) else Answer(s.reply, talk, seen, act, unplaced, openedPlace) } }
            }
        }
    }
}

/** What they said. */
@Composable
private fun Bubble(q: String) = Box(Modifier.fillMaxWidth().padding(start = 48.dp), Alignment.CenterEnd) {
    Text(q, Modifier.background(Ember.ink.copy(alpha = 0.14f), RoundedCornerShape(22.dp)).padding(horizontal = 16.dp, vertical = 12.dp), style = Typo.body, color = Ember.ink)
}

/** An answer from before: its words and its places, still there to open. What it asked for or offered to do is over. */
@Composable
private fun Earlier(r: AskReply, t: AskTalk.Turn, seen: AskSeen, unplaced: (String) -> Unit) {
    if (r.counts && !t.isOpen && !AskTalk.shared.mayAsk(t.question)) Line(L("You've had your three free ones this month."))
    else Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) { Told(r, false); if (r.picks.isNotEmpty()) Picks(r, unplaced) {}; if (r.rows.isNotEmpty()) Rows(r, t.id, seen) {} }
}

@Composable
private fun Answer(r: AskReply, talk: AskTalk, seen: AskSeen, act: (AskReply.Do) -> Unit, unplaced: (String) -> Unit, openedPlace: () -> Unit) = Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
    val pages = LocalPages.current
    Told(r, true)
    if (r.picks.isNotEmpty()) Picks(r, unplaced, openedPlace)
    if (r.rows.isNotEmpty()) Rows(r, talk.turns.lastOrNull()?.id ?: 0, seen, openedPlace)
    r.table?.let { TableDetails(it) }
    // Places to book, or tables they have.
    if (r.options.isNotEmpty()) Listing { r.options.forEachIndexed { i, o -> if (i > 0) Hairline(); OpenRow(o.label, listOf(o.line), true) { Session.scope.launch { talk.choose(o) } } } }
    if (r.choices.isNotEmpty()) Listing {
        r.choices.forEachIndexed { i, v -> if (i > 0) Hairline(); OpenRow(v.place.name, listOf("${v.date}. ${v.rating.word}."), true) { talk.choose(v) } }
        if (!r.isSure) { Hairline(); Plain(if (r.choices.size == 1) L("No") else L("Neither"), Ember.ink2, FontWeight.Normal) { talk.neither() } }
    }
    if (r.faces.isNotEmpty()) Listing {
        for (f in r.faces) Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Person(f.friend)) }.padding(horizontal = 16.dp).heightIn(min = 48.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Avatar(f.friend, 36.dp); Text(f.friend.name, Modifier.weight(1f), style = Typo.body.copy(fontWeight = FontWeight.Medium), color = Ember.ink); Text(L("%lld places", f.count), style = Typo.secondary.copy(fontFeatureSettings = "tnum"), color = Ember.ink2)
        }
    }
    r.action?.let { (what, name) -> EmberButton(name, Modifier.padding(top = 8.dp)) { act(what) } }
}

/** The words of an answer, before anything it lists. */
@Composable
private fun Told(r: AskReply, isLast: Boolean) {
    if (r.picks.isNotEmpty()) { r.before?.let { Text(it, style = Typo.body, color = Ember.ink) }; return }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        if (r.isTalk) Text(r.title, style = Typo.body, color = Ember.ink)
        // With no photo the name is already on the card, big. Never twice.
        else if (!isLast || !(r.choices.isEmpty() && r.visit?.let(AskPicture::isBare) == true)) FullName(r.title, Modifier.semantics { heading() }, step = TypoStep.Section)
        for (l in r.lines) Line(l)
    }
}
@Composable private fun Line(s: String) = Text(s, style = Typo.body, color = Ember.ink.copy(alpha = 0.85f))

/** Rows you can open, on one surface. */
@Composable
private fun Listing(rows: @Composable ColumnScope.() -> Unit) = Column(Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(Ember.ink.copy(alpha = 0.08f)), content = rows)
@Composable
private fun OpenRow(title: String, lines: List<String>, opens: Boolean, go: () -> Unit = {}) = Row(Modifier.fillMaxWidth().then(if (opens) Modifier.rowPress(action = go) else Modifier).padding(horizontal = 16.dp, vertical = 12.dp).heightIn(min = 24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { FullName(title); for (l in lines) if (l.isNotEmpty()) Text(l, style = Typo.secondary, color = Ember.ink2) }
    if (opens) EmberChevron()
}
@Composable
private fun Plain(title: String, color: Color, weight: FontWeight, go: () -> Unit) = Box(Modifier.fillMaxWidth().rowPress(action = go).padding(horizontal = 16.dp).heightIn(min = 48.dp), Alignment.CenterStart) { Text(title, style = Typo.body.copy(fontWeight = weight), color = color) }

/** Best first, each with whose word it is. */
@Composable
private fun Picks(r: AskReply, unplaced: (String) -> Unit, opened: () -> Unit) {
    val pages = LocalPages.current
    Listing { r.picks.forEachIndexed { i, p ->
        if (i > 0) Hairline()
        // One Apple Maps doesn't have opens nothing, and says so when it's tapped.
        val lines = if (p.onMaps) listOf(p.place.subtitle, p.spot.vote.line, p.spot.listed ?: "", if (p.spot.been && p.spot.vote.kind != "own") L("You've been here.") else "") else listOf(p.spot.vote.line, L("%@. Not found on Apple Maps.", p.place.city))
        if (p.onMaps) OpenRow(p.place.name, lines, true) { pages.push(Route.Place(p.place)); opened() } else Box(Modifier.rowPress { unplaced(p.place.name) }) { OpenRow(p.place.name, lines, false) }
    } }
    // The first line is the best one's vote, and it's already beside its name.
    for (l in r.lines.drop(1)) Line(l)
}

/** Every place behind an answer about their own visits. Five, and the rest a tap away. */
@Composable
private fun Rows(r: AskReply, turn: Int, seen: AskSeen, opened: () -> Unit) {
    val pages = LocalPages.current; val few = turn !in seen.whole && r.rows.size > 6
    Listing {
        (if (few) r.rows.take(5) else r.rows).forEachIndexed { i, o ->
            if (i > 0) Hairline()
            val p = o.place
            if (p == null) OpenRow(o.title, listOf(o.line), false) else OpenRow(o.title, listOf(o.line), true) {
                val mine = o.visitId?.let { id -> Store.visits.firstOrNull { it.id == id } }
                if (mine != null) pages.push(VisitRoute(mine.id)) else pages.push(Route.Place(p)); opened()
            }
        }
        if (few) { Hairline(); Plain(L("Show all %lld", r.rows.size), Ember.ink, FontWeight.Medium) { seen.whole = seen.whole + turn } }
    }
}

/** Found, but the three free ones are spent. */
@Composable
private fun Held(r: AskReply, pro: () -> Unit) = Column(Modifier.fillMaxWidth()) {
    Text(if (r.visit != null) L("Chili found the visit") else L("Chili found an answer"), Modifier.semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
    Line(L("You've had your three free ones this month."))
    EmberButton(L("Open with Chili Pro"), Modifier.padding(top = 20.dp)) { pro() }
}

// MARK: - The field, and small parts

/** A box you can see, with its button always in it, so it's plain that this is where you type. It grows with a long question, so all of it can be read, up to four lines. */
@Composable
private fun Field(text: String, writing: Boolean, focus: FocusRequester, onWriting: (Boolean) -> Unit, onText: (String) -> Unit, send: () -> Unit) {
    val empty = text.isBlank(); val edge by animateFloatAsState(if (writing) 0.45f else 0.22f, Weight.fade(), label = "edge"); val on by animateFloatAsState(if (empty) 0f else 1f, Weight.fade(), label = "send"); val box = RoundedCornerShape(26.dp)
    Box(Modifier.fillMaxWidth().background(AskGround).padding(horizontal = Theme.margin.dp, vertical = 8.dp)) {
        // Anywhere on the box starts typing, not only on the words.
        Row(Modifier.fillMaxWidth().background(Ember.ink.copy(alpha = 0.1f), box).border(1.dp, Ember.ink.copy(alpha = edge), box).pointerInput(Unit) { detectTapGestures { runCatching { focus.requestFocus() } } }.padding(start = 20.dp, end = 4.dp), Arrangement.spacedBy(8.dp), Alignment.Bottom) {
            Box(Modifier.weight(1f).heightIn(min = 52.dp), Alignment.CenterStart) {
                PlainField(text, onText, L("Ask Chili a question"), Modifier.fillMaxWidth().padding(vertical = 12.dp).onFocusChanged { onWriting(it.isFocused) }, short = L("Ask"), style = scaled(17f, FontWeight.Medium, 1.6f), lines = 4, action = androidx.compose.ui.text.input.ImeAction.Send, focus = focus, onAction = send)
            }
            Box(Modifier.padding(bottom = 4.dp).then(if (empty) Modifier.clearAndSetSemantics { } else Modifier.semantics { contentDescription = L("Send") }).pressable(enabled = !empty, action = send).size(44.dp), Alignment.Center) {
                Box(Modifier.size(36.dp).background(Ember.ink.copy(alpha = 0.12f + 0.88f * on), CircleShape), Alignment.Center) { Icon(sf("arrow.up"), null, Modifier.size(20.dp), tint = if (empty) Ember.ink2 else AskGround) }
            }
        }
    }
}

/** Something to say next, ready to tap: plainly a button, and never mistaken for a sentence. */
/** [wanted] when it's no wider than the room there is, [other] when it is. */
@Composable
private fun WhenItFits(wanted: @Composable () -> Unit, other: @Composable () -> Unit) = androidx.compose.ui.layout.SubcomposeLayout(Modifier.fillMaxWidth()) { c ->
    val free = androidx.compose.ui.unit.Constraints(maxHeight = c.maxHeight)
    val first = subcompose(0, wanted).map { it.measure(free) }
    val p = if (first.all { it.width <= c.maxWidth }) first else subcompose(1, other).map { it.measure(c.copy(minHeight = 0)) }
    layout(c.maxWidth, p.maxOfOrNull { it.height } ?: 0) { p.forEach { it.place(0, 0) } }
}
@Composable
private fun Suggestion(text: String, go: () -> Unit) = Box(Modifier.pressable(action = go).heightIn(min = 40.dp).background(Ember.ink.copy(alpha = 0.1f), Capsule).border(1.dp, Ember.ink.copy(alpha = 0.22f), Capsule).padding(horizontal = 16.dp), Alignment.Center) {
    Text(text, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
}

/** Words arrive the way everything heavy does: a little late, a little from below, then still. */
@Composable
private fun Rise(content: @Composable () -> Unit) {
    val still = LocalReduceMotion.current; val on = remember { Animatable(0f) }; LaunchedEffect(Unit) { delay(150); on.animateTo(1f, tween(if (still) 300 else 600, easing = CubicBezierEasing(0.3f, 0f, 0.1f, 1f))) }
    Box(Modifier.fillMaxWidth().graphicsLayer { alpha = on.value; translationY = if (still) 0f else (1 - on.value) * 16.dp.toPx() }) { content() }
}

/** What it's doing, one true line at a time. */
@Composable
private fun Steps(steps: List<String>) {
    var at by remember { mutableIntStateOf(0) }; LaunchedEffect(Unit) { while (at < steps.size - 1) { delay(900); at += 1 } }
    AnimatedContent(steps[min(at, steps.size - 1)], transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "steps") { Text(it, style = Typo.body, color = Ember.ink2) }
}

// MARK: - The picture on the card

internal object AskPicture {
    /** No photo of their own: the card carries the name instead. */
    fun isBare(v: Visit) = v.photoFiles.isEmpty() && !AskTest.photo
    fun own(file: String): Bitmap? = runCatching {
        val f = Photos.file(file); if (!f.exists()) return null
        val o = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }; android.graphics.BitmapFactory.decodeFile(f.path, o)
        var s = 1; while (max(o.outWidth, o.outHeight) / (s * 2) >= 1200) s *= 2
        android.graphics.BitmapFactory.decodeFile(f.path, android.graphics.BitmapFactory.Options().apply { inSampleSize = s })
    }.getOrNull()
    /** Tests: stripes and dots, so a photo that doesn't line up shows. */
    fun sample(): Bitmap = Bitmap.createBitmap(900, 1200, Bitmap.Config.ARGB_8888).also { b ->
        val g = android.graphics.Canvas(b); val p = Paint(Paint.ANTI_ALIAS_FLAG)
        for (i in 0 until 12) { p.color = android.graphics.Color.HSVToColor(floatArrayOf(i * 30f, 0.6f, 0.8f)); g.drawRect(0f, i * 100f, 900f, i * 100f + 100, p); p.color = -1; g.drawCircle(75f + i * 65, i * 100f + 50, 35f, p) }
    }
    /** Too soft to make anything out, on the metal and on top of it. */
    fun blurred(b: Bitmap): Bitmap {
        val k = 40f / max(b.width, b.height); val w = max(1, (b.width * k).toInt()); val h = max(1, (b.height * k).toInt())
        // In halves, so no bright dot survives the way down.
        var s = b; while (s.width / 2 > w && s.height / 2 > h) s = Bitmap.createScaledBitmap(s, s.width / 2, s.height / 2, true)
        s = Bitmap.createScaledBitmap(s, w, h, true)
        val px = IntArray(w * h); s.getPixels(px, 0, w, 0, 0, w, h)
        val soft = AskBlur.box(px, w, h, 2, 3)
        return Bitmap.createScaledBitmap(Bitmap.createBitmap(soft, w, h, Bitmap.Config.ARGB_8888), w * 12, h * 12, true)
    }
}

/** Three box blurs one after the other are as good as a Gaussian one. */
internal object AskBlur {
    fun box(px: IntArray, w: Int, h: Int, r: Int, times: Int): IntArray {
        var a = px
        repeat(times) { a = pass(pass(a, w, h, r, 1, w), w, h, r, w, h) }
        return a
    }
    private fun pass(a: IntArray, w: Int, h: Int, r: Int, step: Int, n: Int): IntArray = IntArray(a.size) { i ->
        val at = if (step == 1) i % w else i / w; var red = 0; var g = 0; var b = 0
        for (d in -r..r) { val c = a[i + ((at + d).coerceIn(0, n - 1) - at) * step]; red += c shr 16 and 255; g += c shr 8 and 255; b += c and 255 }
        val m = 2 * r + 1; 255 shl 24 or (red / m shl 16) or (g / m shl 8) or b / m
    }
}

@Composable
private fun AskBareCard(name: String, kind: Experience) = Box(Modifier.fillMaxSize(), Alignment.BottomStart) {
    KindLight(kind, words = Rect(0f, 0.38f, 1f, 1f))
    // Art on the shape, drawn at a fixed size.
    FitText(name, Typo.fixedDisplay(if (name.length > 26) 34f else if (name.length > 14) 42f else 54f).copy(letterSpacing = (-1.2).sp), Modifier.padding(24.dp), color = Color.White)
}

/** "Sign in" on Ask's own answer: it said to, with no way to do it. */
@Composable
private fun AskSignIn() = Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding((Theme.margin + 4).dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp)) {
    Text(L("Sign in first."), style = TypoStep.Title.style, color = Ember.ink)
    Text(L("Picks come from your friends and everyone on Chili."), style = Typo.body, color = Ember.ink2)
    SignInButtons()
}
