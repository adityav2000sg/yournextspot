package com.adityavaidya.chili.app.onboarding

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedVisibility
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.app.home.EmberTitle
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.app.profile.ProfileParts
import com.adityavaidya.chili.app.profile.SettingsPage
import com.adityavaidya.chili.app.year.CalendarReader
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.*
import com.adityavaidya.chili.kit.art.KindLight
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/*
 * Setup.swift's SetupPage and SignInMethods.swift: Profile's "Get set up" and "Sign-in methods".
 */
object SetupPages {
    fun register() {
        ProfileParts.setup = { SetupPage() }
        // "3 to log": what's left to check in your calendar.
        ProfileParts.setupNote = { CalendarWatch.unlogged.size.takeIf { it > 0 }?.let { L("%lld to log", it) } }
        // Get set up stays only while something in it is still to do.
        ProfileParts.setupLeft = {
            Session.user == null || CalendarWatch.canAsk || CalendarWatch.unlogged.isNotEmpty() ||
                ((ProfileParts.phoneFind != null) && Session.user?.phoneVerified != true)
        }
        ProfileParts.signIns = { SignInMethodsPage() }
    }
}

/** Profile: the same setup steps, always here, so dismissing them from Home never loses them. The calendar leads, with what's
 *  left to check in it; then each kind of list on its own row. */
@Composable
fun SetupPage() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var sheet by remember { mutableStateOf<String?>(null) }
    val prefs = remember { context.getSharedPreferences("chili.defaults", 0) }
    var skipped by remember { mutableStateOf(prefs.getString("setup.skipped", "") ?: "") }
    var asked by remember { mutableIntStateOf(0) }
    val access = remember(asked, CalendarReader.asked) { CalendarReader.access }
    val signedIn = Session.user != null
    var ask by remember { mutableStateOf<com.adityavaidya.chili.app.pro.ProAsk?>(null) }
    // It leads while there's something in it to do. Without Pro it's one row, after what's free.
    val calendarFirst = com.adityavaidya.chili.app.pro.FreeRules.calendar || CalendarWatch.unlogged.isNotEmpty()
    fun connect() { scope.launch { CalendarWatch.connect(); asked++ } }

    @Composable fun row(icon: String, title: String, sub: String, enabled: Boolean = true, tap: () -> Unit) =
        Box(Modifier.rowPress(enabled = enabled) { tap() }) { EmberRowLabel(icon, title, sub) }

    @Composable fun lead(title: String, line: String, tap: () -> Unit) {
        @Composable fun mark(icon: String) = Box(Modifier.size(44.dp).clip(CircleShape).background(Ember.paper), Alignment.Center) {
            Icon(sf(icon), null, tint = Theme.inkOnLight, modifier = Modifier.size(17.dp))
        }
        Box(Modifier.fillMaxWidth().clip(corner(Corner.hero)).pressable { tap() }) {
            KindLight(Experience.Restaurant, Modifier.matchParentSize())
            Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(24.dp)) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    mark("calendar")
                    Text(line, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.paper, modifier = Modifier.weight(1f))
                }
                Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    Text(title, style = TypoStep.Title.style, color = Ember.paper, modifier = Modifier.weight(1f))
                    mark("chevron.right")
                }
            }
        }
    }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar("")
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(32.dp)) {
            Column(verticalArrangement = Arrangement.spacedBy(24.dp)) {
                Text(L("Get set up"), style = TypoStep.Large.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                val left = CalendarWatch.unlogged.size
                // Found while it was connected: still theirs to answer.
                if (calendarFirst) if (!com.adityavaidya.chili.app.pro.FreeRules.calendar) lead(L("%lld visits to check", left), L("From your calendar")) { sheet = "calendar" } else when {
                    access == CalendarReader.Access.yes && left == 0 -> row("calendar", L("Calendar connected"), L("No visits to check")) { sheet = "calendar" }
                    access == CalendarReader.Access.yes -> lead(L("%lld visits to check", left), L("Calendar connected")) { sheet = "calendar" }
                    access == CalendarReader.Access.ask -> lead(L("Connect your calendar"), L("Chili finds your bookings and reminds you to log them.")) {
                        connect()
                    }
                    else -> lead(L("Allow calendar access"), L("It's turned off in Settings.")) {
                        runCatching { context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))) }
                    }
                }
            }
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                EmberTitle(L("Add places from your lists"))
                Column {
                    row("note.text", "Apple Notes", L("Copy a note and paste it")) { com.adityavaidya.chili.app.past.ImportDoor.now = com.adityavaidya.chili.app.past.ImportDoor.Open() }
                    Hairline()
                    row("map", "Google Maps", L("Choose screenshots of a list")) { com.adityavaidya.chili.app.past.ImportDoor.now = com.adityavaidya.chili.app.past.ImportDoor.Open(com.adityavaidya.chili.app.past.ImportDoor.From.Screenshots) }
                    Hairline()
                    row("location", "Apple Maps", L("Choose screenshots of a guide")) { com.adityavaidya.chili.app.past.ImportDoor.now = com.adityavaidya.chili.app.past.ImportDoor.Open(com.adityavaidya.chili.app.past.ImportDoor.From.Screenshots) }
                    Hairline()
                    row("doc", L("A file"), L("CSV, Excel or a Google Maps export")) { com.adityavaidya.chili.app.past.ImportDoor.now = com.adityavaidya.chili.app.past.ImportDoor.Open(com.adityavaidya.chili.app.past.ImportDoor.From.File) }
                }
            }
            if (!calendarFirst) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                EmberTitle(L("Calendar"))
                Box(Modifier.rowPress { ask = com.adityavaidya.chili.app.pro.ProAsk.calendar(trip = false) }) {
                    EmberRowLabel("calendar", L("Connect your calendar"), L("Chili finds your bookings and reminds you to log them.")) { Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) { com.adityavaidya.chili.app.pro.ProPill(); EmberChevron() } }
                }
            }
            if ((ProfileParts.phoneFind != null)) Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                EmberTitle(L("Friends"))
                val note = when {
                    !signedIn -> L("Sign in first")
                    Session.user?.phoneVerified == true -> prefs.getString("phone.last4", null)?.let { L("On, number ending %@", it) } ?: L("On")
                    else -> L("Confirm your number with a one-time code")
                }
                row("phone", L("Let friends find you by phone"), note, enabled = signedIn && Session.user?.phoneVerified != true) { sheet = "phone" }
            }
            if (skipped.isNotEmpty()) QuietButton(L("Show these on Home again"), height = 44.dp) { prefs.edit().putString("setup.skipped", "").apply(); skipped = "" }
        }
    }
    com.adityavaidya.chili.app.pro.ProAsking(ask, { ask = null }) { connect() }
    Sheet(sheet == "phone", { sheet = null }) { ProfileParts.phoneFind?.invoke() }
    Sheet(sheet == "calendar", { sheet = null }) { com.adityavaidya.chili.app.past.WalkBackView() }
}

/** Sign-in methods: every way into this account, and Link for the ones it doesn't have yet. Android can't ask Apple for a
 *  sign-in, so Apple's row only says whether it's linked; link it from an iPhone. */
@Composable
fun SignInMethodsPage() {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf<String?>(null) }
    var failure by remember { mutableStateOf<Pair<String, String>?>(null) }
    val feel = rememberFeel()
    LaunchedEffect(Unit) { Session.refresh() }

    fun linkGoogle() {
        failure = null
        scope.launch {
            try {
                val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
                val req = GetCredentialRequest.Builder().addCredentialOption(option).build()
                val cred = CredentialManager.create(context).getCredential(context as Activity, req).credential
                if (cred !is CustomCredential || cred.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) return@launch
                busy = "google"
                Session.link("google", GoogleIdTokenCredential.createFrom(cred.data).idToken)
                feel(Feel.Success)
            } catch (e: androidx.credentials.exceptions.GetCredentialCancellationException) {
                // Cancelled: nothing to say.
            } catch (e: ApiError) { failure = "google" to e.text
            } catch (e: Exception) { failure = "google" to L("That didn't link. Try again.")
            } finally { busy = null }
        }
    }

    val have = Session.user?.signIns
    SettingsPage(L("Sign-in methods")) {
        if (have != null) {
            section(foot = L("Link the others and any of them opens this same Chili, on iPhone, iPad or Android. Nothing is shared with Apple or Google.")) {
                row { MethodRow("apple", "apple.logo", "Apple", "apple" in have, busy, failure, null) }
                if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isNotEmpty()) row { MethodRow("google", "g.circle.fill", "Google", "google" in have, busy, failure) { linkGoogle() } }
            }
        } else section {
            row { LoadFailedRow(title = L("Couldn't check your sign-ins."), subtitle = L("Check your connection, then try again.")) { Session.refresh() } }
        }
    }
}

@Composable
private fun MethodRow(provider: String, icon: String, title: String, on: Boolean, busy: String?, failure: Pair<String, String>?, link: (() -> Unit)?) {
    Column(Modifier.padding(vertical = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.size(32.dp), Alignment.Center) { Icon(sf(icon), null, tint = Ember.ink, modifier = Modifier.size(22.dp)) }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(title, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                Text(if (on) L("Linked") else L("Not linked yet"), style = Typo.subheadline, color = Ember.ink2)
            }
            when {
                on -> Icon(sf("checkmark.circle.fill"), null, tint = Theme.green, modifier = Modifier.size(20.dp))
                busy == provider -> Box(Modifier.widthIn(min = 72.dp).heightIn(min = 36.dp), Alignment.Center) { Spinner() }
                link != null -> EmberButton(L("Link"), height = 44.dp, wide = false, enabled = busy == null) { link() }
            }
        }
        AnimatedVisibility(failure?.first == provider, enter = fadeIn(), exit = fadeOut()) {
            Text(failure?.second ?: "", style = Typo.footnote.copy(fontWeight = FontWeight.Medium), color = Ember.mark)
        }
    }
}
