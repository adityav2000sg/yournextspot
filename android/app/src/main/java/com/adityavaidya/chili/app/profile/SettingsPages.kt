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
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.app.pro.FinishPicker

/* The pages of the You sheet (ProfileView.swift). */

/** Sign out and Delete account. Each question goes with its own button. */
@Composable
fun AccountPage(deleting: (Boolean) -> Unit, close: () -> Unit) {
    var signOut by remember { mutableStateOf(false) }; var everywhere by remember { mutableStateOf(false) }; var ending by remember { mutableStateOf(false) }; var delete by remember { mutableStateOf(false) }; var going by remember { mutableStateOf(false) }
    SettingsPage(L("Account")) {
        section { row { SettingsButton(L("Sign out"), enabled = !going) { signOut = true } } }
        section(foot = L("For a lost or stolen phone, or one you've given away.")) {
            row { SettingsButton(L("Sign out of all other devices"), enabled = !going && !ending, trailing = { if (ending) Spinner() }) { everywhere = true } }
        }
        section(foot = L("Deleting removes your account, visits, lists and friends from our servers and this phone. It can't be undone.")) {
            row { SettingsButton(L("Delete account"), enabled = !going, color = systemRed, trailing = { if (going) Spinner() }) { delete = true } }
        }
    }
    Choice(signOut, { signOut = false }, if (Store.unsent) L("Sign out? Some changes aren't backed up yet. They stay on this phone and go up when you sign in here again.") else L("Sign out? Your visits are backed up and come back when you sign in."),
        buttons = listOf(DialogButton(L("Sign out"), ButtonKind.Destructive) { Session.signOut(); close() }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
    Choice(everywhere, { everywhere = false }, L("Every phone and tablet signed in to your Chili is signed out, except this one."), buttons = listOf(DialogButton(L("Sign out the others"), ButtonKind.Destructive) {
        ending = true
        Session.scope.launch { if (Session.signOutEverywhere()) Store.banner = L("Every other device is signed out."); ending = false }
    }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
    Choice(delete, { delete = false }, L("Delete your account for good? Your visits, lists, friends and photos will be gone."), buttons = listOf(DialogButton(L("Delete everything"), ButtonKind.Destructive) {
        going = true; deleting(true)
        Session.scope.launch { if (Session.deleteAccount()) { PhotoIndex.wipe(); close() }; going = false; deleting(false) }
    }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
}

@Composable
fun PrivacyPage() {
    val pages = LocalPages.current; val c = LocalContext.current; val me = Session.user; var goingPublic by remember { mutableStateOf(false) }
    fun set(f: suspend () -> Unit) { Session.scope.launch { f() } }
    @Composable fun choice(icon: String, title: String, detail: String, on: Boolean, pick: () -> Unit) =
        Row(Modifier.fillMaxWidth().rowPress { if (!on) { Haptics.play(c, Feel.Selection); pick() } }.semantics { selected = on }.padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Box(Modifier.width(28.dp), Alignment.Center) { Icon(sf(icon), null, Modifier.size(20.dp), tint = Ember.ink) }
            Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); Text(detail, style = Typo.subheadline, color = Ember.ink2) }
            Tick(on)
        }
    SettingsPage(L("Privacy")) {
        if (me != null) {
            val visits = me.shareVisits; val follows = me.follows == true
            if (follows) section(L("Your account"), if (me.account == null) L("You haven't picked one, so only friends see your visits.") else AccountWords.closer) {
                // Going private happens at once; going public says first what opens up.
                row { choice("globe", L("Public account"), AccountWords.isPublic, me.account == "public") { goingPublic = true } }
                row { choice("lock.fill", L("Private account"), AccountWords.isPrivate, me.account == "private") { set { Session.update(account = "private") } } }
            } else section(L("Your account"), if (me.isPublic != me.photosShown) (if (me.photosShown) L("Right now friends see your photos, but can't open your friends list. Pick one to set both.") else L("Right now friends can open your friends list, but don't see your photos. Pick one to set both."))
                else L("Either way, people only see your visits once you're friends.")) {
                row { choice("person.2.fill", L("Public account"), if (visits) L("Friends see the photos and videos on your visits, and can open your friends list.") else L("Friends can open your friends list."), me.isPublic && me.photosShown) { set { Session.update(publicProfile = true) } } }
                row { choice("lock.fill", L("Private account"), if (visits) L("Friends still see where you went and how many friends you have. No photos, and your friends list stays closed.") else L("Friends only see how many friends you have. Your friends list stays closed."), !me.isPublic && !me.photosShown) { set { Session.update(publicProfile = false) } } }
            }
            section(L("Your visits"), (if (follows) L("When it's off, nobody can see where you've been, friends included.") else L("When it's off, friends can't see where you've been.")) + " " + L("Everyone on a shared visit sees all of it: photos, what you ordered, ratings, notes and the bill.")) {
                row { SettingsSwitch(if (follows) L("Let people see my visits") else L("Let friends see my visits"), visits) { v -> set { Session.update(shareVisits = v) } } }
            }
            if (visits) {
                section(L("On your visits"), if (follows) L("These are for friends only, people you follow back. They're off unless you turn them on.") else L("Friends always see your verdict, what it was, what you ordered and your note. These add more, and they're off unless you turn them on.")) {
                    row { SettingsSwitch(L("Friends see who you went with"), me.shareCompany ?: false) { v -> set { Session.update(shareCompany = v) } } }
                    row { SettingsSwitch(L("Friends see what you paid"), me.shareSpend ?: false) { v -> set { Session.update(shareSpend = v) } } }
                }
                if (me.asksMatches == true) section(L("Your lists"), com.adityavaidya.chili.app.friends.tellMatchesDetail + " " + L("When it's off, friends only hear about places on a list you've shared.")) {
                    row { SettingsSwitch(L("Tell friends when you both want to try a place"), me.tellMatches ?: false) { v -> set { Session.update(tellMatches = v); Social.refresh() } } }
                }
                section(L("Sharing"), L("Friends see how many new spots, cities and best-of list spots you've logged. Never which ones. You still see the board either way.")) {
                    row { SettingsSwitch(L("Show me on friends' leaderboards"), me.leaderboards ?: true) { v -> set { Session.update(leaderboards = v) } } }
                }
            }
            if (Chats.isOn) section(L("Chats"), L("When it's off, you can't see when others have read yours either.")) {
                row { SettingsSwitch(L("Show when I've read a message"), Chats.receipts) { on -> set { Chats.changeReceipts(on) } } }
            }
            // The page is closed to everyone while the account is private or nobody may see your visits, whatever was picked here.
            val closed = if (me.account == "private") L("It's off while your account is private.") else if (!visits) L("It's off while nobody can see your visits.") else null
            section(L("Your best spots, public"), closed ?: L("Anyone with the link sees your top 10 spots: names and areas only. Never dates, notes or who you were with.")) {
                row { SettingsSwitch(L("Public best-spots page"), closed == null && me.publicList == true, closed == null) { v -> set { Session.update(publicList = v) } } }
                val url = me.publicListUrl
                if (closed == null && me.publicList == true && url != null) {
                    row { SettingsButton(L("Share my best spots"), "square.and.arrow.up") { Leave.share(c, L("My best spots, on Chili") + " " + url) } }
                    // A link that lives in your Instagram or TikTok bio: every visitor sees your spots and the app.
                    row { SettingsButton(L("Copy link for your bio"), "link") { Leave.copy(c, url); Store.banner = L("Link copied. Paste it in your bio.") } }
                }
            }
            ProfileParts.phoneFind?.let { f -> section(foot = L("Friends who have your number in their contacts can find you on Chili.")) { row(f) } }
            section(L("Ask"), if (com.adityavaidya.chili.app.ask.AskConsent.isYes) L("Chili sends what you type in Ask and when you plan a trip, today's date, the city you ask about and places it could suggest to Claude, an AI made by Anthropic. Never your visits, your photos, your name or your exact location.") else L("Off, Ask matches your words on your phone.")) {
                row { SettingsSwitch(L("Let Claude read my questions"), com.adityavaidya.chili.app.ask.AskConsent.isYes) { com.adityavaidya.chili.app.ask.AskConsent.say(it) } }
            }
        }
        section(L("Good to know")) {
            val shares = me?.shareVisits != false
            row { SettingsLabel("lock.fill", when {
                shares && me?.account == "public" -> L("Your photos are backed up to your account. Anyone on Chili can see them on your visits, without where or when they were taken.")
                shares && me?.account == "private" -> L("Your photos are backed up to your account. Your followers can see them on your visits.")
                me?.photosShown == true && shares -> L("Your photos are backed up to your account. Friends can see them on your visits.")
                else -> L("Your photos are backed up to your account. Only you, and friends on a shared visit with you, can see them.")
            }, strong = false) }
            row { SettingsLabel("checkmark.shield.fill", L("We store your photos and videos securely, never sell them or use them for ads, and you can delete them at any time."), strong = false) }
            row { SettingsLabel("location.fill", L("Walk-past nudges watch your location on your phone. It never leaves it."), strong = false) }
        }
        if (Store.blocked.isNotEmpty()) section { row { SettingsButton(L("Blocked people (%lld)", Store.blocked.size), "person.slash", trailing = { EmberChevron() }) { pages.push(Sub("blocked") { BlockedView() }) } } }
        section {
            row { SettingsButton(L("Privacy policy"), "hand.raised") { Leave.web(c, AppConfig.apiBase + "/privacy") } }
            row { SettingsButton(L("Terms"), "doc.text") { Leave.web(c, AppConfig.apiBase + "/terms") } }
        }
    }
    Alert(goingPublic, { goingPublic = false }, L("Make your account public?"), (L("Anyone on Chili can see all your visits, with photos, verdicts and notes. \"Just me\" visits, what you paid and who you were with stay hidden.") + " " + Follows.waitingLine).trim(),
        listOf(DialogButton(L("Not now"), ButtonKind.Cancel), DialogButton(L("Go public")) { set { Session.update(account = "public"); Store.pullFriends() } }))
}
/** The phone's own switch, with the same room around its words as every other row. */
@Composable
fun SettingsSwitch(title: String, on: Boolean, enabled: Boolean = true, onChange: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
    Text(title, Modifier.weight(1f).padding(vertical = 12.dp), style = Typo.body, color = if (enabled) Ember.ink else Ember.ink2)
    Toggle(on, title, enabled = enabled, onChange = onChange)
}

@Composable
fun BlockedView() = SettingsGround(L("Blocked"), 0.dp) {
    if (Store.blocked.isEmpty()) Text(L("You haven't blocked anyone."), Modifier.fillMaxWidth().padding(top = 160.dp), style = Typo.secondary, color = Ember.ink2, textAlign = TextAlign.Center)
    for (f in Store.blocked) Column {
        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Avatar(f, 32.dp); Text(f.name, Modifier.weight(1f), style = Typo.body, color = Ember.ink); TextLink(L("Unblock"), chevron = false) { Store.unblock(f) }
        }
        Hairline()
    }
}

@Composable
fun AppearancePage() {
    val c = LocalContext.current; val prefs = remember { c.getSharedPreferences("chili.defaults", 0) }
    var look by remember { mutableIntStateOf(prefs.getInt("appearance", 2)) }; var picking by remember { mutableStateOf(false) }
    SettingsPage(L("Appearance")) {
        section {
            for ((n, name, icon) in listOf(Triple(0, L("System"), "circle.lefthalf.filled"), Triple(1, L("Light"), "sun.max.fill"), Triple(2, L("Dark"), "moon.fill")))
                row { Box(Modifier.semantics { selected = look == n }) { SettingsButton(name, icon, trailing = { Tick(look == n) }) { Haptics.play(c, Feel.Selection); look = n; prefs.edit().putInt("appearance", n).apply() } } }
        }
        section { row { SettingsButton(L("Card finish"), "creditcard", trailing = { EmberChevron() }) { picking = true } } }
        section(L("App icon")) { row { AppIconPicker() } }
    }
    Sheet(picking, { picking = false }) { FinishPicker() }
}

@Composable
fun DataPage() {
    var importing by remember { mutableStateOf(false) }
    SettingsPage(L("Your data")) {
        // The file is written when you share it, not every time this screen draws.
        section(foot = L("Every visit as a spreadsheet (CSV), and everything, lists included, as one file (JSON).")) { row { DownloadSpotsButton() } }
        view { BackupRows() }
        section(footer = {
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                if (ProfileParts.importLists != null) Text(L("Notes, Google or Apple Maps lists, screenshots, or a CSV."), style = Typo.footnote, color = Ember.ink2)
                Text(L("%lld spots", Store.spotCount) + ", " + L("%lld visits", Store.visits.size) + ". " + L("Backed up to your account when you're signed in."), style = Typo.footnote, color = Ember.ink2)
            }
        }) { row { SettingsButton(L("Bring your lists"), "square.and.arrow.down.on.square", enabled = ProfileParts.importLists != null) { importing = true } } }
    }
    ProfileParts.importLists?.let { v -> Sheet(importing, { importing = false }) { v() } }
}

@Composable
fun AboutPage(close: () -> Unit) {
    val c = LocalContext.current; var news by remember { mutableStateOf(false) }
    SettingsPage(L("About")) {
        if (ProfileParts.news != null) section { row { SettingsButton(L("See what's new again"), "play.circle") { news = true } } }
        section {
            for ((title, icon, path) in listOf(Triple(L("Help and support"), "questionmark.circle", "/support"), Triple(L("Privacy policy"), "hand.raised", "/privacy"), Triple(L("Terms"), "doc.text", "/terms"), Triple(L("For parents"), "figure.and.child.holdinghands", "/parents")))
                row { SettingsButton(title, icon) { Leave.web(c, AppConfig.apiBase + path) } }
        }
        // OpenStreetMap's licence asks for this credit wherever its data shows; the outlines' sources ask for their names too.
        section(footer = { Text(L("City outlines, city counts, neighbourhoods, opening hours and spot details © OpenStreetMap contributors. City outlines also from Overture Maps, Esri and geoBoundaries."),
            Modifier.pressable(feel = null) { Leave.web(c, "https://www.openstreetmap.org/copyright") }, style = Typo.footnote, color = Ember.ink2) }) {
            row { SettingsValue(L("Version"), "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})") }
        }
    }
    ProfileParts.news?.let { n -> FullCover(news, { news = false }) { n { news = false } } }
}
