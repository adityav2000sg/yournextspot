package com.adityavaidya.chili.app.home

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId

// MARK: - After the first open: one quiet card at a time (NextUp.swift)
//
// What used to be asked on the way in (your list, your bookings, a friend, what you don't eat) is offered here instead,
// one card, never a stack. Closing one is a no for good, and the next waits for another day. All of it stays in Profile and Friends.

object NextUp {
    enum class Step(val raw: String) { HowWasIt("howWasIt"), Lists("lists"), SignIn("signIn"), Friend("friend"), Calendar("calendar"), Diet("diet"), Phone("phone") }

    /** Parts other screens build: "how was it" alerts (WalkPast), places waiting to be rated (RateQueue), the phone check. */
    var walkPastOn: () -> Boolean = { true }
    var turnOnWalkPast: () -> Unit = {}
    /** Location was refused, so it can't start by itself: only Settings can put it right. */
    var walkPastRefused: () -> Boolean = { false }
    var rateQueueEmpty: () -> Boolean = { true }
    var phoneCheckAvailable: () -> Boolean = { false }
    var phoneVerify: @Composable (done: () -> Unit) -> Unit = {}

    private val box get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    // Steps skipped one by one in earlier builds stay skipped, and so does the whole section if it was closed.
    var closed by mutableStateOf(((box.getString("nextUp.closed", "") ?: "").split(",") + (box.getString("setup.skipped", "") ?: "").split(",")).filter { it.isNotEmpty() }.toSet())
        private set
    /** Nothing more today: you just closed or finished one. */
    var restUntil by mutableLongStateOf(box.getLong("nextUp.rest", 0L))
        private set

    fun close(s: Step) {
        closed = closed + s.raw
        box.edit().putString("nextUp.closed", closed.sorted().joinToString(",")).apply()
        rest()
    }
    fun rest() {
        restUntil = LocalDate.now().plusDays(1).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
        box.edit().putLong("nextUp.rest", restUntil).apply()
    }

    fun current(skipping: Step? = null): Step? {
        if (AppConfig.demo || box.getBoolean("setup.closed", false) || System.currentTimeMillis() < restUntil) return null
        return Step.entries.firstOrNull { s ->
            if (s.raw in closed || s == skipping) return@firstOrNull false
            when (s) {
                // After your first log, before anything else: the alert that names the place is what brings the second one.
                Step.HowWasIt -> Store.visits.isNotEmpty() && !walkPastOn()
                Step.SignIn -> !Session.signedIn
                Step.Lists -> Store.visits.size + Store.wantToGo.size < 8 && rateQueueEmpty()
                Step.Friend -> Session.signedIn && Store.friends.isEmpty()
                Step.Calendar -> CalendarWatch.canAsk
                // Anyone who has been here a while has had this question already.
                Step.Diet -> Dietary.needs.isEmpty() && Store.visits.size < 15
                Step.Phone -> Session.signedIn && phoneCheckAvailable() && Session.user?.phoneVerified != true
            }
        }
    }
}

@Composable
fun NextUpCard(modifier: Modifier = Modifier, listsAsked: Boolean = false) {
    val scope = rememberCoroutineScope()
    var sheet by remember { mutableStateOf<String?>(null) }
    val s = NextUp.current(if (listsAsked) NextUp.Step.Lists else null)
    AnimatedVisibility(s != null, modifier, enter = fadeIn(tween(350)), exit = fadeOut(tween(350))) {
        var last by remember { mutableStateOf(s) }
        if (s != null) last = s
        val step = last ?: return@AnimatedVisibility
        val (icon, title, sub) = words(step)
        Row(Modifier.fillMaxWidth().emberSurface(corner(Theme.radius)), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).pressable {
                when (step) {
                    // Refused earlier: it went on without a word and never asked about anything.
                    NextUp.Step.HowWasIt -> if (NextUp.walkPastRefused()) sheet = "locationOff" else { NextUp.turnOnWalkPast(); NextUp.rest() }
                    NextUp.Step.SignIn -> HomeDoors.profile()
                    NextUp.Step.Lists -> HomeDoors.import()
                    NextUp.Step.Friend -> sheet = "friend"
                    NextUp.Step.Calendar -> scope.launch { CalendarWatch.connect(); NextUp.rest() }
                    NextUp.Step.Diet -> sheet = "diet"
                    NextUp.Step.Phone -> sheet = "phone"
                }
            }.padding(start = 16.dp, top = 12.dp, bottom = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                Box(Modifier.size(42.dp).background(Ember.wash, CircleShape), Alignment.Center) { Icon(sf(icon), null, Modifier.size(19.dp), tint = Ember.link) }
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(title, style = Typo.headline, color = Ember.ink)
                    Text(sub, style = Typo.secondary, color = Ember.ink2)
                }
            }
            Box(Modifier.size(48.dp).pressable(feel = Feel.Light) { NextUp.close(step) }.semantics { contentDescription = L("Close") }, Alignment.Center) {
                Icon(sf("xmark"), null, Modifier.size(13.dp), tint = Ember.ink3)
            }
        }
    }
    com.adityavaidya.chili.app.friends.AddFriendsSheet(sheet == "friend") { sheet = null }
    Sheet(sheet == "diet", { sheet = null }, Detent.Medium) { DietSheet { sheet = null; NextUp.close(NextUp.Step.Diet) } }
    Sheet(sheet == "phone", { sheet = null }) { NextUp.phoneVerify { sheet = null } }
    val context = androidx.compose.ui.platform.LocalContext.current
    Alert(sheet == "locationOff", { sheet = null }, L("Location is off for Chili. Turn it on in Settings and Chili can ask how it was."), null, listOf(
        DialogButton(L("Open Settings")) { com.adityavaidya.chili.app.friends.openAppSettings(context) },
        DialogButton(L("Not now"), ButtonKind.Cancel) {},
    ))
}

private fun words(s: NextUp.Step): Triple<String, String, String> = when (s) {
    NextUp.Step.HowWasIt -> Triple("moon.stars.fill", L("Let Chili ask how it was"), L("It notices when you're at a restaurant, café or bar, and you rate it from your lock screen."))
    NextUp.Step.SignIn -> Triple("person.crop.circle.fill", L("Keep your spots safe"), L("Sign in and they're on any phone you pick up next."))
    NextUp.Step.Lists -> Triple("list.bullet", L("Bring in your list"), L("Notes, Google or Apple Maps, or a screenshot."))
    NextUp.Step.Friend -> Triple("person.badge.plus", L("Add a friend"), L("See their spots and settle where to go."))
    NextUp.Step.Calendar -> Triple("calendar", L("Find your bookings"), L("From your calendar, on this phone only."))
    NextUp.Step.Diet -> Triple("leaf", L("Anything you don't eat?"), L("Picks lean your way."))
    NextUp.Step.Phone -> Triple("phone.fill", L("Let friends find you"), L("Confirm your number so friends see you in their contacts"))
}

/** Never two asks on Home at once. */
@Composable
fun NextOrFirstThree(modifier: Modifier = Modifier) {
    if (NextUp.current() != null) NextUpCard(modifier) else FirstThreeCard(modifier)
}

@Composable
private fun ColumnScope.DietSheet(done: () -> Unit) {
    Column(Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 24.dp), Arrangement.spacedBy(16.dp)) {
        Text(L("Anything you don't eat?"), style = TypoStep.Title.style, color = Ember.ink)
        Text(L("Pick any that apply and picks lean your way. Nothing picked means anything goes."), style = Typo.body, color = Ember.ink2)
        com.adityavaidya.chili.app.profile.DietaryChips()
    }
    Box(Modifier.padding(horizontal = Theme.margin.dp).padding(top = 16.dp, bottom = 12.dp).navigationBarsPadding()) { EmberButton(L("Done"), action = done) }
}

/** "Your first three": one restaurant, one café and one bar, and Chili starts to know your taste (GrowthCards.swift). */
@Composable
fun FirstThreeCard(modifier: Modifier = Modifier) {
    val box = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    var closed by remember { mutableStateOf(box.getBoolean("firstThree.closed", false)) }
    fun done(e: Experience) = Store.visits.any { it.place.experience == e }
    val count = Experience.entries.count(::done)
    AnimatedVisibility(!closed && Store.visits.size < 6 && count < 3, modifier, enter = fadeIn(tween(300)), exit = fadeOut(tween(300))) {
        Column(Modifier.fillMaxWidth().glass(corner(Corner.card), dark = false).padding(16.dp), Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(L("Your first three"), Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
                Text(L("%lld of 3", count), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Theme.primaryText)
                Box(Modifier.size(36.dp).pressable(feel = Feel.Light) { closed = true; box.edit().putBoolean("firstThree.closed", true).apply() }.semantics { contentDescription = L("Close") }, Alignment.Center) {
                    Icon(sf("xmark"), null, Modifier.size(13.dp), tint = Ember.ink2)
                }
            }
            Text(L("Log one restaurant, one café and one bar, and Chili starts to know your taste."), style = Typo.secondary, color = Ember.ink2)
            for (e in Experience.entries) {
                val ok = done(e)
                Row(Modifier.fillMaxWidth().heightIn(min = 44.dp).pressable(enabled = !ok) { HomeDoors.search(e) }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Box(Modifier.size(34.dp).background(if (ok) Theme.primary else e.color.copy(alpha = 0.14f), CircleShape), Alignment.Center) {
                        Icon(sf(if (ok) "checkmark" else e.icon), null, Modifier.size(15.dp), tint = if (ok) Theme.onPrimary else e.textColor)
                    }
                    Text(if (ok) when (e) { Experience.Restaurant -> L("Restaurant logged"); Experience.Coffee -> L("Café logged"); Experience.Bar -> L("Bar logged") }
                         else when (e) { Experience.Restaurant -> L("The last good meal you had"); Experience.Coffee -> L("Your go-to café"); Experience.Bar -> L("The last bar worth a second round") },
                        Modifier.weight(1f), style = Typo.body, color = if (ok) Ember.ink2 else Ember.ink)
                    if (!ok) Icon(sf("chevron.right"), null, Modifier.size(13.dp), tint = Ember.ink3)
                }
            }
        }
    }
}

/** Home, when you're somewhere none of your spots are: say so, and what we're showing instead (AwayCard in Coverage.swift). */
@Composable
fun AwayCard(modifier: Modifier = Modifier) {
    if (Whereabouts.nearby != false) return
    Row(modifier.fillMaxWidth().glass(corner(Corner.card), dark = false).padding(12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(38.dp).glass(CircleShape, dark = false, shadow = false), Alignment.Center) { Icon(sf("location.fill"), null, Modifier.size(17.dp), tint = Ember.link) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(Whereabouts.hereName?.let { L("Nothing logged in %@ yet", it) } ?: L("Nothing logged around here yet"), style = Typo.headline, color = Ember.ink)
            Text(L("Showing %@, your nearest. Found somewhere good? Add it.", locCity(Store.city.name)), style = Typo.secondary, color = Ember.ink2)
        }
        Box(Modifier.size(44.dp).emberFill(CircleShape).pressable { HomeDoors.search(null) }.semantics { contentDescription = L("Add a spot here") }, Alignment.Center) {
            Icon(sf("plus"), null, Modifier.size(16.dp), tint = Theme.onPrimary)
        }
    }
}
