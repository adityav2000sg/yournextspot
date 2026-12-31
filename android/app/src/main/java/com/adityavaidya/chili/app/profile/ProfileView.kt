package com.adityavaidya.chili.app.profile

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import android.graphics.BitmapFactory
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.animation.core.animateFloat
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.friends.UsernamePage
import com.adityavaidya.chili.app.friends.rememberInvite
import com.adityavaidya.chili.app.onboarding.SignInButtons
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.ProProfileRow
import kotlinx.serialization.Serializable

/* Your own sheet: you, how Chili looks, notifications, privacy, your data and the account (ProfileView.swift). */

/** Rows and pages of settings that other parts of Chili build. A row with nothing behind it isn't shown. */
object ProfileParts {
    /** Get set up (SetupPage), how much of it waits ("3 to log"), and whether anything in it is still to do. */
    var setup: (@Composable () -> Unit)? = null
    var setupNote: () -> String? = { null }
    var setupLeft: () -> Boolean = { false }
    /** The walk-past and alert switches (WalkPastSettings, NotificationSettings): sections, on the Notifications page. */
    var notifications: (@Composable () -> Unit)? = null
    /** Bring your lists (ImportHistoryView), in a sheet. */
    var importLists: (@Composable () -> Unit)? = null
    /** Instagram (ReelInboxPage): its page, and how it stands. */
    var reels: (@Composable () -> Unit)? = null
    var reelsOn: () -> Boolean = { false }
    var reelsNote: () -> String = { L("Send Reels to @chili.app") }
    /** Every way into this account (SignInMethodsPage). */
    var signIns: (@Composable () -> Unit)? = null
    /** Find me by my number (PhoneFindRow). */
    var phoneFind: (@Composable () -> Unit)? = null
    /** Ask Chili's permission to send your question (AskConsentRow): a section. */
    var askConsent: (@Composable () -> Unit)? = null
    /** See what's new again (NewsOpening), and the eight cards of How Chili works. */
    var news: (@Composable (close: () -> Unit) -> Unit)? = null
    var how: (@Composable (close: () -> Unit) -> Unit)? = null
}

@Composable
fun ProfileView() = SheetPages { You() }

@Composable
private fun You() {
    val pages = LocalPages.current; val close = LocalDismiss.current; val c = LocalContext.current; val u = Session.user
    val prefs = remember { c.getSharedPreferences("chili.defaults", 0) }; val invite = rememberInvite()
    var copied by remember { mutableStateOf(false) }; var copiedName by remember { mutableStateOf(false) }; var how by remember { mutableStateOf(false) }; var deleting by remember { mutableStateOf(false) }
    fun open(key: String, screen: @Composable () -> Unit) = pages.push(Sub(key, screen))
    fun row(icon: String, title: String, note: String?, key: String, screen: @Composable () -> Unit): @Composable () -> Unit =
        { Box(Modifier.rowPress { open(key, screen) }) { EmberRowLabel(icon, title, note) } }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        SheetBar(L("You"), close = { close?.invoke() })
        TidyStack(Modifier.weight(1f).verticalScroll(rememberScrollState(), !deleting).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 4.dp, bottom = 32.dp), 24.dp) {
            Head()
            if (u == null && !AppConfig.demo) Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Text(L("Back up and add friends"), style = TypoStep.Group.style, color = Ember.ink)
                SignInButtons()
                Text(L("Everything you've logged so far comes with you, photos included."), style = Typo.footnote, color = Ember.ink2)
            }
            // Get set up stays only while something in it is still to do.
            ProfileParts.setup?.let { s -> if (ProfileParts.setupLeft()) row("sparkles", L("Get set up"), ProfileParts.setupNote() ?: L("A few steps left"), "setup") { s() }() }
            u?.inviteCode?.let { code ->
                EmberSection(L("You"), if (u.hasFinalUsername) L("Friends find you by either one, in Friends › Add friends.") else L("Friends type it in Friends › Add friends › Enter a code."), listOf(
                    {
                        EmberRowLabel("person.badge.plus", code, L("Your friend code")) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                IconCircle(if (copied) "checkmark" else "doc.on.doc", if (copied) L("Copied") else L("Copy your friend code")) { Leave.copy(c, code); copied = true; copiedName = false }
                                if (u.inviteUrl != null) IconCircle("square.and.arrow.up", L("Share your invite")) { invite() }
                            }
                        }
                    },
                    {
                        val mine = u.username
                        // Confirmed once: after that it's shown, ready to copy, and the pencil opens the page to ask for another.
                        if (u.hasFinalUsername && mine != null) EmberRowLabel("at", "@$mine", L("Your username, for good")) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                IconCircle(if (copiedName) "checkmark" else "doc.on.doc", if (copiedName) L("Copied") else L("Copy your username")) { Leave.copy(c, "@$mine"); copiedName = true; copied = false }
                                IconCircle("pencil", L("Ask for a different username")) { open("username") { UsernamePage() } }
                            }
                        } else row("at", mine?.let { "@$it" } ?: L("Set your username"), if (mine == null) L("So friends can find you. You only pick once.") else L("Not final yet. Keep it or change it."), "username") { UsernamePage() }()
                    },
                ))
            }
            // Three groups, not a title over every row.
            val look = listOf(L("System"), L("Light"), L("Dark"))[prefs.getInt("appearance", 2).coerceIn(0, 2)]
            EmberSection(L("Choose your card and icon"), rows = listOfNotNull(
                // Nothing on sale here, so nothing to offer (Pro.notSold).
                if (Pro.active || !Pro.notSold) ({ ProProfileRow() }) else null,
                row("fork.knife", L("What you eat"), Dietary.summary, "diet") { DietarySettingsView() },
                row("circle.lefthalf.filled", L("Appearance"), look, "appearance") { AppearancePage() },
            ))
            EmberSection(L("Notifications and privacy"), rows = listOfNotNull(
                ProfileParts.notifications?.let { n -> row("bell.fill", L("Notifications"), L("What Chili tells you, and when"), "notifications") { SettingsPage(L("Notifications")) { view(n) } } },
                row("hand.raised.fill", L("Privacy"), privacyNote(u), "privacy") { PrivacyPage() },
            ))
            EmberSection(L("Your data"), rows = listOfNotNull(
                row("square.and.arrow.up.on.square.fill", L("Export and sync"), L("Download your spots, or bring your lists"), "data") { DataPage() },
                ProfileParts.reels?.takeIf { ProfileParts.reelsOn() }?.let { r -> row("play.rectangle.fill", "Instagram", ProfileParts.reelsNote(), "reels") { r() } },
                ProfileParts.how?.let { { Box(Modifier.rowPress { how = true }) { EmberRowLabel("rectangle.stack.fill", L("How Chili works"), L("Eight quick cards")) } } },
                // Google Play's own page for Chili, where the iPhone opens the App Store's.
                { Box(Modifier.rowPress { Leave.app(c, "market://details?id=" + c.packageName) }) { EmberRowLabel("star.fill", L("Rate Chili"), L("Leave a review on Google Play")) } },
                row("info.circle.fill", L("About Chili"), null, "about") { AboutPage { close?.invoke() } },
                ProfileParts.signIns?.let { s -> if (u != null) row("key.fill", L("Sign-in methods"), signInsNote(u), "signins") { s() } else null },
                if (u != null) row("person.crop.circle.fill", L("Account"), L("Sign out or delete your account"), "account") { AccountPage({ deleting = it }) { close?.invoke() } } else null,
            ))
            Text("Chili " + BuildConfig.VERSION_NAME, Modifier.fillMaxWidth(), style = Typo.footnote, color = Ember.ink2, textAlign = TextAlign.Center)
        }
    }
    ProfileParts.how?.let { h -> FullCover(how, { how = false }) { CompositionLocalProvider(LocalDark provides true) { h { how = false } } } }
    // Shown here too: an error raised while this is open would otherwise sit hidden under the sheet.
    Alert(Session.error != null, { Session.error = null }, L("Something went wrong"), Session.error ?: "", listOf(DialogButton(L("OK"), ButtonKind.Cancel) { Session.error = null }))
}
private fun privacyNote(u: MeUser?): String? {
    if (u == null) return null
    val a = u.account
    if (u.shareVisits != false && a != null) return if (a == "public") L("Public account") else L("Private account")
    return if (u.shareVisits) L("Friends see your visits") else L("Visits hidden from friends")
}
private fun signInsNote(u: MeUser): String? = u.signIns?.filter { it != "email" }?.map { mapOf("apple" to "Apple", "google" to "Google")[it] ?: it.replaceFirstChar { x -> x.uppercase() } }?.takeIf { it.isNotEmpty() }?.joinToString(", ")

/** Photo, name (tap to edit), spots and cities, and the sync line. */
@Composable
private fun Head() {
    val u = Session.user; val scope = rememberCoroutineScope(); val focus = remember { FocusRequester() }; val focuses = LocalFocusManager.current
    var name by remember(u?.displayName) { mutableStateOf(u?.displayName ?: "") }; var editing by remember { mutableStateOf(false) }
    fun save() { val n = name.trim(); if (n.isNotEmpty() && n != Session.user?.displayName) Session.scope.launch { Session.update(displayName = n) } }
    Row(horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        ProfilePhotoButton(68.dp)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            if (u != null) Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                // As wide as the name, so the pencil sits right beside it; the whole row once you're typing.
                PlainField(name, { name = it }, L("Your name"), Modifier.weight(1f, fill = editing).then(if (editing) Modifier else Modifier.width(IntrinsicSize.Min)).onFocusChanged { if (editing && !it.isFocused) save(); editing = it.isFocused },
                    style = TypoStep.Section.style, action = ImeAction.Done, focus = focus) { save(); focuses.clearFocus() }
                if (!editing) Box(Modifier.size(44.dp).pressable { focus.requestFocus() }.semantics { contentDescription = L("Edit your name") }, Alignment.Center) { Icon(sf("pencil"), null, Modifier.size(20.dp), tint = Ember.ink2) }
            } else Text(L("Not signed in"), style = TypoStep.Section.style, color = Ember.ink)
            if (Store.spotCount > 0) Text(L("%lld spots across %@", Store.spotCount, L("%lld cities", Store.cityCount)), style = Typo.subheadline, color = Ember.ink2)
            SyncLine()
        }
    }
}

/** Where your changes are: on this phone, on their way, or saved everywhere. */
@Composable
fun SyncLine() {
    val n = Store.unsynced
    val (icon, words) = if (Session.user == null) "iphone" to L("Saved on this phone only")
        else if (n > 0 && !Connectivity.online) "icloud.slash" to L("Saved on this phone, syncs when you're back online")
        else if (n > 0 || Store.syncing) "arrow.triangle.2.circlepath" to L("Saved on this phone, syncing")
        else "checkmark.icloud" to L("Saved on this phone and synced")
    Row(Modifier.semantics(mergeDescendants = true) { }, Arrangement.spacedBy(6.dp), Alignment.CenterVertically) {
        val turn = if (Store.syncing && !LocalReduceMotion.current) androidx.compose.animation.core.rememberInfiniteTransition(label = "sync").let { t ->
            val a by t.animateFloat(0f, 360f, androidx.compose.animation.core.infiniteRepeatable(androidx.compose.animation.core.tween(1200, easing = androidx.compose.animation.core.LinearEasing)), label = "turn"); a
        } else 0f
        Icon(sf(icon), null, Modifier.size(16.dp).rotate(turn), tint = Ember.ink2)
        Text(words, style = scaled(13f, FontWeight.Medium, 1.8f), color = Ember.ink2)
    }
}

// MARK: Your photo (ProfilePhoto.swift)

@Serializable private data class Jpeg(val jpeg: String)
@Serializable private data class UserAnswer(val user: MeUser)
/** Null takes it away. */
suspend fun setAvatar(jpeg: ByteArray?) {
    try {
        val r = if (jpeg != null) Api.call<UserAnswer>("PUT", "/me/avatar", Api.body(Jpeg(android.util.Base64.encodeToString(jpeg, android.util.Base64.NO_WRAP)))) else Api.call<UserAnswer>("DELETE", "/me/avatar")
        if (jpeg != null) Session.user?.id?.let { AvatarStore.put(jpeg, it, r.user.avatarVersion) }
        Session.save(r.user)
    } catch (e: ApiError) {
        if (e.retryable) Store.couldntSave { setAvatar(jpeg); Session.error == null && Store.retryOffer == null } else Session.error = e.text
    }
}
/** Your own photo (or initial) with a camera badge; tap to choose or remove. */
@Composable
fun ProfilePhotoButton(size: Dp = 72.dp) {
    val c = LocalContext.current; val u = Session.user; val scope = rememberCoroutineScope(); var working by remember { mutableStateOf(false) }
    val photo = u?.let { AvatarStore.image(it.id, it.avatarVersion) }
    LaunchedEffect(u?.avatarVersion) { if (u != null) AvatarStore.load(u.id, u.avatarVersion) }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) scope.launch {
            working = true
            val jpeg = withContext(Dispatchers.IO) { runCatching { upright(c, uri)?.let { AvatarStore.squareJpeg(it) } }.getOrNull() }
            if (jpeg != null) setAvatar(jpeg)
            working = false
        }
    }
    val face = @Composable {
        Box(Modifier.size(size)) {
            Box(Modifier.fillMaxSize().clip(CircleShape), Alignment.Center) {
                if (photo != null) Image(photo, null, Modifier.fillMaxSize(), contentScale = androidx.compose.ui.layout.ContentScale.Crop)
                else if (u == null) Box(Modifier.fillMaxSize().background(Ember.ink.copy(alpha = 0.08f)), Alignment.Center) { Icon(sf("person.fill"), null, Modifier.size(size * 0.5f), tint = Ember.ink2) }
                else Monogram((u.displayName ?: "").take(1).uppercase(), PersonColour.hue("me"), size)
                if (working) Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.35f)), Alignment.Center) { Spinner(color = Color.White) }
            }
            // Only once there's an account to put a photo on.
            if (u != null) Box(Modifier.align(Alignment.BottomEnd).size(26.dp).emberFill(CircleShape, glow = false).border(2.dp, Theme.card, CircleShape), Alignment.Center) { Icon(sf("camera.fill"), null, Modifier.size(14.dp), tint = Theme.onPrimary) }
        }
    }
    if (u == null || working) face() else TapMenu(listOfNotNull(
        MenuItem(if (photo == null) L("Add a photo") else L("Change photo"), "photo") { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
        if (u.avatarVersion != null) MenuItem(L("Remove photo"), "trash", destructive = true) { scope.launch { working = true; setAvatar(null); working = false } } else null,
    ), L("Profile photo")) { face() }
}
/** A picked photo the right way up, no larger than it needs to be. */
internal fun upright(c: android.content.Context, uri: android.net.Uri, side: Int = 1600): android.graphics.Bitmap? {
    val bytes = c.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
    val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }; BitmapFactory.decodeByteArray(bytes, 0, bytes.size, o)
    var k = 1; while (minOf(o.outWidth, o.outHeight) / (k * 2) >= side / 2 && maxOf(o.outWidth, o.outHeight) / (k * 2) >= side) k *= 2
    val b = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = k }) ?: return null
    val turn = runCatching { when (android.media.ExifInterface(bytes.inputStream()).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 1)) { 3 -> 180f; 6 -> 90f; 8 -> 270f; else -> 0f } }.getOrDefault(0f)
    return if (turn == 0f) b else android.graphics.Bitmap.createBitmap(b, 0, 0, b.width, b.height, android.graphics.Matrix().apply { postRotate(turn) }, true)
}

// MARK: What you eat (Dietary.swift)

/** The seven as chips. Tap to toggle; nothing picked means anything goes. */
@Composable
fun DietaryChips() = Flow(spacing = 8.dp) { for (n in Dietary.Need.entries) Chip(n.title, selected = n in Dietary.needs) { Dietary.toggle(n) } }
@Composable
fun DietarySettingsView() = SettingsGround(L("What you eat"), 16.dp) {
    Text(L("Picks lean towards places that suit you, and away from ones that don't. Nothing is hidden: a place that clearly fits says so on its page."), style = Typo.subheadline, color = Ember.ink2)
    DietaryChips()
}
/** On a place page, under its name, when the place itself says it suits what you eat. */
@Composable
fun FitsYouChip() = Row(Modifier.heightIn(min = 26.dp).background(Ember.ink.copy(alpha = 0.08f), Capsule).padding(horizontal = 12.dp).clearAndSetSemantics { contentDescription = L("Fits what you eat") }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
    Icon(sf("checkmark.seal.fill"), null, Modifier.size(16.dp), tint = Ember.ink); Text(L("Fits you"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
}
