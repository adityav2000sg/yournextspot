package com.adityavaidya.chili.app.pro

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import com.adityavaidya.chili.app.profile.AppIconPicker
import com.adityavaidya.chili.app.profile.CurrentIcon
import com.adityavaidya.chili.app.profile.SettingsButton
import com.adityavaidya.chili.app.profile.SettingsPage
import com.adityavaidya.chili.app.profile.SettingsValue
import java.time.Instant
import java.time.ZoneId
import kotlin.math.max
import kotlin.math.min

/* Chili Pro's own screens: the offer, the welcome after it, and its page in settings (ProViews.swift). */

internal fun dayMonth(i: Instant) = Days.say(i.atZone(ZoneId.systemDefault()).toLocalDate(), "dMMMM")

/**
 * The offer (ChiliProView). Opened by tapping something Pro, and now and then by itself (ProNudge).
 * `onBought`: straight after buying. `fromPicker`: "Next: your card" goes back to it. `carriesOn`: opened on the way to something; once bought it closes.
 */
@Composable
fun ProCover(show: Boolean, onDismiss: () -> Unit, from: ProFrom, fromPicker: Boolean = false, carriesOn: Boolean = false, onBought: () -> Unit = {}) {
    val busy = remember { mutableStateOf(false) }
    DarkCover(show, { if (!busy.value) onDismiss() }) { ChiliProView(from, fromPicker, carriesOn, onBought, busy, onDismiss) }
}

private enum class Step { offer, moment, welcome, finishes }

@Composable
fun ChiliProView(from: ProFrom, fromPicker: Boolean = false, carriesOn: Boolean = false, onBought: () -> Unit = {}, busyState: MutableState<Boolean> = remember { mutableStateOf(false) }, close: () -> Unit) {
    val c = LocalContext.current; val scope = rememberCoroutineScope(); val config = LocalConfiguration.current; val scale = LocalDensity.current.fontScale
    val big = scale > 1.5f
    /** A small phone: everything a little closer together, so it all fits. */
    val short = config.screenHeightDp < 700
    /** Text too big for the prices to stay pinned: the whole page scrolls instead. */
    val flows = big || short && scale > 1.2f
    var step by remember { mutableStateOf(Step.offer) }; var picked by remember { mutableStateOf(Pro.yearlyID) }; var busy by busyState
    var asked by remember { mutableStateOf(false) }; var restored by remember { mutableStateOf(false) }; var problem by remember { mutableStateOf<String?>(null) }
    val plan = Pro.plans.firstOrNull { it.id == picked } ?: Pro.plans.firstOrNull()
    val underway = FriendsOffer.underway
    fun restore() { scope.launch { busy = true; restored = true; problem = Pro.restore(); restored = Pro.active; busy = false } }

    LaunchedEffect(Unit) { if (step == Step.offer) { ProNudge.priceShown(); if (from != ProFrom.open) ProSeen.count(ProSeen.Did.seen, from) } }
    LaunchedEffect(Unit) { FriendsOffer.load(); if (FriendsOffer.shows) ProNudge.discountShown() }
    LaunchedEffect(Unit) { if (Pro.plans.isEmpty()) Pro.loadPlans() }
    // Bought here, restored, or a yes that came in while this was open.
    var was by remember { mutableStateOf(Pro.active) }
    LaunchedEffect(Pro.active) {
        val on = Pro.active; if (on == was) return@LaunchedEffect
        was = on
        if (!on || step != Step.offer) return@LaunchedEffect
        // Whatever went wrong before it came through no longer matters, and would keep this screen from closing.
        problem = null; onBought()
        // Pro they already had, back on this phone, is no surprise.
        if (restored) { Haptics.play(c, Feel.Success); if (carriesOn) close() else step = Step.welcome; return@LaunchedEffect }
        GoingPro.saw(GoingPro.Kind.bought); step = Step.moment
    }

    /** The moment's one button: back to what they were buying. */
    val after = if (!carriesOn) (if (fromPicker) L("Back to your card") else L("Choose your card and icon")) else when (from) {
        ProFrom.trip -> L("Back to my trip"); ProFrom.picks -> L("Get my pick"); ProFrom.guide -> L("Back to the guide"); ProFrom.ask -> L("Show me the answer")
        ProFrom.receipt -> L("Read my receipt"); ProFrom.list -> L("Name my list"); ProFrom.hottakes -> L("Show me"); else -> L("Carry on")
    }

    val nearly: @Composable () -> Unit = {
        val said = if (underway != null) L("%lld more friends take 25%% off.", underway.second - underway.first) else if (FriendsOffer.coming) L("You got 25% off. We'll send it to you soon.") else null
        if (said != null) Row(Modifier.fillMaxWidth().semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            FriendSlots(underway?.first ?: 3, underway?.second ?: 3, 28f)
            Text(said, style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.82f))
        }
    }
    val tiles: @Composable () -> Unit = {
        if (Pro.plans.isEmpty()) {
            if (Pro.loadingPlans) Box(Modifier.fillMaxWidth().height(if (big) 96.dp else if (short) 176.dp else 240.dp), Alignment.Center) { Spinner() }
            else Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
                Text(L("Google Play isn't answering, so there's no price to show."), style = Typo.subheadline, color = Ember.ink2)
                TextLink(L("Try again"), Modifier.heightIn(min = 44.dp).wrapContentHeight(), chevron = false) { scope.launch { Pro.loadPlans() } }
            }
        } else Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            fun pick(p: Pro.Plan) { if (picked != p.id) Haptics.play(c, Feel.Selection); picked = p.id }
            Pro.plans.firstOrNull { it.yearly }?.let { YearTile(it, it.id == plan?.id, short, big, !busy) { pick(it) } }
            val others = Pro.plans.filter { !it.yearly }
            if (others.isNotEmpty()) {
                if (big) for (p in others) PlanTile(p, p.id == plan?.id, short, !busy, Modifier.fillMaxWidth()) { pick(p) }
                else Row(Modifier.height(IntrinsicSize.Max), Arrangement.spacedBy(12.dp)) { for (p in others) PlanTile(p, p.id == plan?.id, short, !busy, Modifier.weight(1f).fillMaxHeight()) { pick(p) } }
            }
            if (!short && !big) nearly()
        }
    }
    val buy: @Composable () -> Unit = {
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            if (asked) Box(Modifier.fillMaxWidth().heightIn(min = 52.dp), Alignment.Center) { Text(L("Asked. Pro turns on by itself once they say yes."), style = Typo.headline, color = Ember.ink, textAlign = TextAlign.Center) }
            else if (plan != null) {
                EmberButton(word(plan), enabled = !busy) {
                    if (!busy) scope.launch {
                        busy = true
                        when (val o = Pro.buy(plan, from)) { Pro.Outcome.Waiting -> asked = true; is Pro.Outcome.Failed -> problem = o.why; else -> {} }
                        busy = false
                    }
                }
                Text(terms(plan), style = Typo.subheadline, color = Ember.ink2, textAlign = TextAlign.Center)
            }
            val links: @Composable () -> Unit = {
                val s = Typo.footnote.copy(fontWeight = FontWeight.SemiBold)
                @Composable fun link(t: String, on: Boolean = true, go: () -> Unit) = Box(Modifier.defaultMinSize(44.dp, 44.dp).rowPress(on, go), Alignment.Center) { Text(t, style = s, color = Ember.ink2) }
                link(L("Restore"), !busy) { restore() }
                link(L("Terms")) { Leave.web(c, AppConfig.apiBase + "/terms") }
                link(L("Privacy")) { Leave.web(c, AppConfig.apiBase + "/privacy") }
            }
            if (big) Column(horizontalAlignment = Alignment.CenterHorizontally) { links() } else Row(horizontalArrangement = Arrangement.spacedBy(24.dp)) { links() }
        }
    }

    Box(Modifier.fillMaxSize().background(Ember.char)) {
        Crossfade(step, animationSpec = Weight.fade(), label = "pro") { s ->
            when (s) {
                Step.offer -> if (Pro.notSold && Pro.plans.isEmpty()) Elsewhere(busy, ::restore) else Column(Modifier.fillMaxSize()) {
                    val top = WindowInsets.statusBars.asPaddingValues().calculateTopPadding()
                    // No empty stretch between the words and the prices: a tall phone has Pro's photo above the words, which stand right on the prices.
                    BoxWithConstraints(Modifier.weight(1f).fillMaxWidth()) {
                        val wide = maxWidth; val room = maxHeight
                        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                            Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().align(Alignment.CenterHorizontally).then(if (flows) Modifier else Modifier.heightIn(min = room)).padding(top = top).padding(horizontal = Theme.margin.dp).padding(bottom = if (short) 8.dp else 16.dp)) {
                                if (!short && !flows) {
                                    BoxWithConstraints(Modifier.fillMaxWidth().weight(1f)) { val h = maxHeight; if (h > 40.dp) OfferPhoto(wide, h + 56.dp, top) }
                                    Spacer(Modifier.height(56.dp))
                                }
                                Text(if (FriendsOffer.redeem != null) L("Your 25% off is ready") else L("Pick your Pro."),
                                    Modifier.semantics { heading() }.padding(top = if (short) 8.dp else if (flows) 64.dp else 0.dp).then(if (short) Modifier.heightIn(min = 40.dp).padding(start = 52.dp) else Modifier), style = TypoStep.Large.style, color = Ember.ink)
                                val spread = short && !flows
                                Spacer(Modifier.height(if (short) 12.dp else 16.dp))
                                perks(from, short).forEachIndexed { i, t ->
                                    if (i > 0 && !spread) Spacer(Modifier.height(12.dp))
                                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) { val lift = with(LocalDensity.current) { Typo.body.lineHeight.toDp() }
                                        Box(Modifier.height(lift).width(7.dp), Alignment.Center) { Box(Modifier.size(7.dp).background(Ember.ember, androidx.compose.foundation.shape.CircleShape)) }
                                        Text(t, style = Typo.body, color = Ember.ink) }
                                    if (spread) { Spacer(Modifier.height(8.dp)); Spacer(Modifier.weight(1f, fill = false).height(24.dp)) }
                                }
                                if (short || flows) { Spacer(Modifier.height(12.dp)); nearly() }
                                if (flows) { Spacer(Modifier.height(20.dp)); tiles(); Spacer(Modifier.height(24.dp)); buy(); Spacer(Modifier.navigationBarsPadding()) }
                            }
                        }
                    }
                    // The prices and the button are always in view, pinned under the page, except at the largest text sizes, where it would cover it.
                    if (!flows) Column(Modifier.widthIn(max = 640.dp).fillMaxWidth().align(Alignment.CenterHorizontally).background(Ember.char).padding(horizontal = Theme.margin.dp).padding(top = 12.dp).navigationBarsPadding(), Arrangement.spacedBy(if (short) 12.dp else 20.dp)) { tiles(); buy() }
                }
                Step.moment -> GoingProView(GoingPro.Kind.bought, after) { if (carriesOn || fromPicker) close() else step = Step.welcome }
                Step.welcome -> ProWelcome { if (fromPicker) close() else step = Step.finishes }
                Step.finishes -> Column(Modifier.fillMaxSize().statusBarsPadding()) { CompositionLocalProvider(LocalDismiss provides close) { FinishPicker() } }
            }
        }
        if (step == Step.offer || step == Step.welcome) IconCircle("xmark", L("Close"), Modifier.statusBarsPadding().padding(start = Theme.margin.dp, top = 8.dp)) { if (!busy) close() }
    }
    Alert(problem != null, { problem = null }, "Chili Pro", problem, listOf(DialogButton(L("OK"), ButtonKind.Cancel)))
}

/** What brought them here comes first, when it isn't one of the big four. */
private fun perks(from: ProFrom, short: Boolean): List<String> {
    val lead = when (from) {
        ProFrom.receipt -> L("Every receipt read for you"); ProFrom.list -> L("As many lists as you like"); ProFrom.filter -> L("Filters that work together")
        ProFrom.past -> L("Your past, further back than a year"); ProFrom.tab -> L("A tab with every friend, and whole trips settled"); ProFrom.hottakes -> L("Hot Takes any time of the year"); ProFrom.calendar -> L("Your calendar, for past visits and trips"); else -> null
    }
    return listOfNotNull(lead, L("Trip plans made for you"), L("Ask Chili as often as you like"), L("As many picks as you like").takeIf { lead == null || !short },
        L("Your calendar, for past visits and trips").takeIf { lead == null && !short },
        L("Your own guide, metal cards, new icons"), L("No limit on receipts, lists or filters").takeIf { lead == null && !short })
}

/** Nothing to buy here, so nothing is held back either. Whoever bought it elsewhere can still bring it over. */
@Composable
private fun Elsewhere(busy: Boolean, restore: () -> Unit) = Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 64.dp, bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
    Text(L("Everything is free in your country for now"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
    Text(L("Chili Pro isn't on sale in your country yet. Until it is, trips, Ask Chili, picks and your guide have no limits here."), style = Typo.body, color = Ember.ink)
    Box(Modifier.heightIn(min = 44.dp).rowPress(!busy, restore), Alignment.CenterStart) { Text(L("Restore"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) }
}

/** Whatever height is left over: the words start on its dark end. As wide as the page, whatever the column is. */
@Composable
private fun OfferPhoto(wide: Dp, tallHere: Dp, top: Dp) {
    val art = ImageBitmap.imageResource(R.drawable.ios_photo_scallops); val tall = tallHere + top + 40.dp; val whole = wide * (2868f / 1320f)
    if (tallHere <= 96.dp) return
    // It comes with the prices: before them its height isn't known yet.
    val shown by androidx.compose.animation.core.animateFloatAsState(if (Pro.plans.isEmpty() && Pro.loadingPlans) 0f else 1f, Weight.fade(), label = "photo")
    Canvas(Modifier.wrapContentSize(Alignment.TopCenter, unbounded = true).offset(y = -top).size(wide, tall).graphicsLayer { alpha = shown; compositingStrategy = CompositingStrategy.Offscreen }.clearAndSetSemantics {}) {
        val lift = min(max(0f, whole.toPx() * 0.36f - size.height * 0.45f), max(0f, whole.toPx() - size.height))
        // Kept off the last row: a height between two pixels leaves that one half outside the fade, and it shines as a line.
        clipRect(bottom = kotlin.math.floor(size.height) - 1f) { drawImage(art, dstOffset = IntOffset(0, -lift.toInt()), dstSize = IntSize(size.width.toInt(), whole.toPx().toInt()), filterQuality = FilterQuality.High) }
        drawRect(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.3f), Color.Transparent), 0f, size.height / 2))
        drawRect(Brush.verticalGradient(0.45f to Color.Black, 0.84f to Color.Black.copy(alpha = 0.2f), 1f to Color.Transparent), size = androidx.compose.ui.geometry.Size(size.width + 1f, size.height + 1f), blendMode = BlendMode.DstIn)
    }
}

/** The one to have: in the card's metal, and big. */
@Composable
private fun YearTile(p: Pro.Plan, on: Boolean, short: Boolean, big: Boolean, enabled: Boolean, pick: () -> Unit) {
    val shape = corner(Corner.tile); val mine = FriendsOffer.redeem != null; val art = ImageBitmap.imageResource(R.drawable.ios_card_street_pro)
    val note = if (mine) L("The usual price. Yours is a quarter less.") else listOfNotNull(p.aMonth?.let { L("%@ a month.", it) }, if (p.trial) p.free.note else null).joinToString(" ")
    val off = if (mine) L("25% off your first year") else p.saves?.let { L("Save %lld%%", it) }
    Column(Modifier.fillMaxWidth().pressable(enabled) { pick() }.semantics(mergeDescendants = true) { selected = on }.clip(shape).drawBehind {
        val w = size.width * 2.3f
        clipRect { drawImage(art, dstOffset = IntOffset((-0.18f * w).toInt(), (-0.27f * w).toInt()), dstSize = IntSize(w.toInt(), (w / MetalCardSize.RATIO).toInt()), filterQuality = FilterQuality.High) }
        drawRect(Brush.horizontalGradient(listOf(Color.Black.copy(alpha = 0.75f), Color.Black.copy(alpha = 0.15f))))
    }.border(if (on) 2.5.dp else 1.dp, if (on) Ember.cream else Ember.line, shape).padding(horizontal = 20.dp, vertical = if (short) 12.dp else 16.dp)) {
        val name = @Composable { Text(L("Yearly"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink.copy(alpha = 0.85f)) }
        val tag = @Composable { if (off != null) FitText(off, Typo.footnote.copy(fontWeight = FontWeight.SemiBold), Modifier.background(Ember.cream, Capsule).padding(horizontal = 12.dp, vertical = 4.dp), color = Ember.wine, minScale = 0.6f) }
        if (big) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { name(); tag() } else Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { name(); tag() }
        FitText(p.price, (if (short) TypoStep.Large else TypoStep.Hero).style.copy(letterSpacing = (-1.2).sp), Modifier.padding(top = if (short) 0.dp else 4.dp), color = Ember.ink, minScale = 0.5f)
        if (note.isNotEmpty()) Text(note, Modifier.padding(top = 4.dp), style = Typo.subheadline, color = Ember.ink.copy(alpha = 0.9f))
    }
}
@Composable
private fun PlanTile(p: Pro.Plan, on: Boolean, short: Boolean, enabled: Boolean, modifier: Modifier, pick: () -> Unit) {
    val shape = corner(Corner.tile)
    Column(modifier.pressable(enabled) { pick() }.semantics(mergeDescendants = true) { selected = on }.background(Ember.ink.copy(alpha = 0.055f), shape).border(if (on) 2.5.dp else 1.dp, if (on) Ember.cream else Ember.line, shape)
        .padding(horizontal = 16.dp, vertical = if (short) 8.dp else 12.dp), Arrangement.spacedBy(if (short) 0.dp else 4.dp)) {
        Text(if (p.lifetime) L("For good") else L("Monthly"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink.copy(alpha = 0.85f))
        FullName(p.price, step = TypoStep.Section)
        Text(if (p.lifetime) L("pay once") else if (p.trial) p.free.note else L("every month"), style = Typo.footnote, color = Ember.ink2)
    }
}

/** The button says what the chosen plan does. */
private fun word(p: Pro.Plan) = if (p.yearly && FriendsOffer.redeem != null) L("Get the yearly plan") else if (p.trial) p.free.button else if (p.lifetime) L("Keep it for good") else if (p.yearly) L("Get the yearly plan") else L("Start for %@", p.price)
private fun terms(p: Pro.Plan): String {
    if (p.trial) { val until = dayMonth(p.free.ends)
        return (if (p.yearly) L("Free until %@, then %@ a year.", until, p.price) else L("Free until %@, then %@ a month.", until, p.price)) + " " + L("Change your mind any time.") }
    if (p.lifetime) return L("%@ once. It never renews.", p.price)
    return if (p.yearly) L("%@ a year. Change your mind any time.", p.price) else L("%@ a month. Change your mind any time.", p.price)
}

/** Bought: the icons to try on straight away, then the card. */
@Composable
private fun ProWelcome(next: () -> Unit) = Column(Modifier.fillMaxSize().background(Ember.char)) {
    Column(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).statusBarsPadding().padding(horizontal = Theme.margin.dp).padding(bottom = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Box(Modifier.padding(top = 48.dp)) { CurrentIcon() }
        Text(L("Choose your app icon"), Modifier.padding(top = 24.dp).semantics { heading() }, style = TypoStep.Large.style, color = Ember.ember, textAlign = TextAlign.Center)
        Text(L("Start with the icon on your Home Screen."), Modifier.padding(top = 8.dp), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.Center)
        Spacer(Modifier.height(24.dp)); AppIconPicker()
    }
    EmberButton(L("Next: your card"), Modifier.background(Ember.char).padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding(), action = next)
}

/** Your subscription, your finish and your icon. */
@Composable
fun ProPage() {
    val c = LocalContext.current; val scope = rememberCoroutineScope()
    var picking by remember { mutableStateOf(false) }; var restoring by remember { mutableStateOf(false) }; var keeping by remember { mutableStateOf(false) }; var note by remember { mutableStateOf<String?>(null) }
    val now = Pro.current; val until = now?.expires?.let { Days.say(it.atZone(ZoneId.systemDefault()).toLocalDate(), "dMMMMyyyy") }
    val status = if (now == null) L("On your Chili account") else if (now.lifetime) L("Yours for good") else if (until == null) L("Active") else if (!now.renews) L("Ends %@", until) else if (now.trial) L("Free until %@", until) else L("Renews %@", until)
    LaunchedEffect(Unit) { ProTally.read(); ProTally.guideOpens()?.let { ProTally.guides(it) } }
    val lifetime = Pro.plans.firstOrNull { it.lifetime }
    SettingsPage("Chili Pro", lead = if (ProTally.done.isEmpty) null else ({ ProFilmTile() })) {
        section(foot = note ?: (if (now?.stillPaying == true) L("Pro is yours for good, but your subscription still renews. Cancel it in Manage subscription so you aren't charged again.") else if (now?.lifetime == true) L("Paid once. Nothing renews.") else null)
            ?: L("If you stop, everything you've logged stays, trips too. Your card and icon go back to the usual ones.")) {
            row { SettingsValue("Chili Pro", status) }
            row { SettingsButton(L("Card finish")) { picking = true } }
            // Pro that came with the account has no subscription to manage.
            if (now != null && (!now.lifetime || now.stillPaying)) row { SettingsButton(L("Manage subscription")) { ManagePro.open(c) } }
            if (now != null && !now.lifetime && lifetime != null) row { SettingsValue(L("Keep Pro for good"), lifetime.price, { scope.launch { keeping = true; (Pro.buy(lifetime, ProFrom.settings) as? Pro.Outcome.Failed)?.let { note = it.why }; keeping = false } }, !keeping) }
            if (!Pro.notSold) row { SettingsButton(L("Restore purchases"), enabled = !restoring, trailing = { if (restoring) Spinner() }) { scope.launch { restoring = true; note = Pro.restore(); restoring = false } } }
        }
        section(L("App icon")) { row { AppIconPicker() } }
    }
    Sheet(picking, { picking = false }) { FinishPicker() }
}

/** Google Play's own page for changing or leaving a subscription. */
object ManagePro { fun open(c: android.content.Context) = Leave.web(c, "https://play.google.com/store/account/subscriptions?package=" + c.packageName) }
