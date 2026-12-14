package com.adityavaidya.chili.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.BackHand
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CloudDone
import androidx.compose.material.icons.filled.CloudOff
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.Contrast
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.IosShare
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.PhoneAndroid
import androidx.compose.material.icons.filled.PlaylistAdd
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.cityKey
import kotlinx.coroutines.launch
import java.io.File

// The You sheet, like ProfileView.swift: your photo and name, then titled sections on cards, each row opening a page.

private enum class YouPage { Setup, Notifications, Privacy, Appearance, Data, About, Account }

@Composable
fun SettingsScreen(nav: Nav, appearance: Appearance, setAppearance: (Appearance) -> Unit) {
    val store = ChiliApp.store
    val me by store.me.collectAsState()
    val signedIn by store.signedIn.collectAsState()
    var page by remember { mutableStateOf<YouPage?>(null) }
    BackHandler(page != null) { page = null }

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding().navigationBarsPadding()) {
        // The sheet's bar: title in the middle, close on the right (or back on a page).
        Box(Modifier.fillMaxWidth().height(64.dp).padding(horizontal = 16.dp)) {
            if (page != null) IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.align(Alignment.CenterStart), size = 44.dp) { page = null }
            Text(page?.let { pageTitle(it) } ?: "You", style = Typo.headline, color = E.ink, modifier = Modifier.align(Alignment.Center))
            if (page == null) IconCircle(Icons.Filled.Close, "Close", Modifier.align(Alignment.CenterEnd), size = 44.dp) { nav.pop() }
        }
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(top = 4.dp, bottom = 32.dp)) {
            when (page) {
                null -> YouHome(nav, signedIn, appearance) { page = it }
                YouPage.Setup -> SetupPage(nav)
                YouPage.Notifications -> NotificationsPage()
                YouPage.Privacy -> PrivacyPage()
                YouPage.Appearance -> AppearancePage(appearance, setAppearance)
                YouPage.Data -> DataPage(nav)
                YouPage.About -> AboutPage()
                YouPage.Account -> AccountPage { nav.pop() }
            }
        }
    }
}

private fun pageTitle(p: YouPage) = when (p) {
    YouPage.Setup -> "Get set up"; YouPage.Notifications -> "Notifications"; YouPage.Privacy -> "Privacy"
    YouPage.Appearance -> "Appearance"; YouPage.Data -> "Your data"; YouPage.About -> "About"; YouPage.Account -> "Account"
}

@Composable
private fun YouHome(nav: Nav, signedIn: Boolean, appearance: Appearance, open: (YouPage) -> Unit) {
    val store = ChiliApp.store
    val me by store.me.collectAsState()
    val context = LocalContext.current
    var copied by remember { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(28.dp)) {
        Header()
        if (!signedIn && !store.demo) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text("Back up and add friends", style = display(20f, -0.4f), color = E.ink)
                SignInButtons()
                Text("Everything you've logged so far comes with you.", style = Typo.footnote, color = E.ink3)
            }
            Section("Get set up") { Rows(listOf { PageRow(Icons.Filled.AutoAwesome, "Get set up", "A few steps left") { open(YouPage.Setup) } }) }
        }
        me?.inviteCode?.let { code ->
            Section("You", footer = "Friends type it in Friends › Enter a code.") {
                Rows(listOf {
                    EmberRowLabel(Icons.Filled.PersonAdd, code, subtitle = "Your friend code") {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            IconCircle(if (copied) Icons.Filled.Check else Icons.Filled.ContentCopy, if (copied) "Copied" else "Copy your friend code", size = 40.dp) {
                                (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Chili code", code)); copied = true
                            }
                            me?.inviteUrl?.let { url -> IconCircle(Icons.Filled.IosShare, "Share your invite", size = 40.dp) { shareText(context, "Add me on Chili: $url (code $code)") } }
                        }
                    }
                })
            }
        }
        Section("Notifications and privacy") {
            Rows(listOf(
                { PageRow(Icons.Filled.Notifications, "Notifications", "What Chili tells you, and when") { open(YouPage.Notifications) } },
                { PageRow(Icons.Filled.BackHand, "Privacy", if (me == null) null else if (me?.shareVisits != false) "Friends see your visits" else "Visits hidden from friends") { open(YouPage.Privacy) } },
            ))
        }
        Section("Appearance") { Rows(listOf { PageRow(Icons.Filled.Contrast, "Appearance", appearance.name) { open(YouPage.Appearance) } }) }
        Section("Your data") { Rows(listOf { PageRow(Icons.Filled.Download, "Export and sync", "Download your spots, or bring your lists") { open(YouPage.Data) } }) }
        Section("About") {
            val rows = mutableListOf<@Composable () -> Unit>({ PageRow(Icons.Filled.Info, "About Chili", null) { open(YouPage.About) } })
            if (signedIn) rows += { PageRow(Icons.Filled.AccountCircle, "Account", "Sign out or delete your account") { open(YouPage.Account) } }
            Rows(rows)
        }
        Text("Chili ${BuildConfig.VERSION_NAME}", style = Typo.footnote, color = E.ink3, modifier = Modifier.fillMaxWidth(), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
    }
}

/** Photo, name (tap to edit), spots and cities, and the sync line. */
@Composable
private fun Header() {
    val store = ChiliApp.store
    val me by store.me.collectAsState()
    val visits by store.visits.collectAsState()
    val scope = rememberCoroutineScope()
    var name by remember(me?.displayName) { mutableStateOf(me?.displayName.orEmpty()) }
    fun save() { val n = name.trim(); if (n.isNotEmpty() && n != me?.displayName) scope.launch { runCatching { store.updateProfile(displayName = n) } } }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Box(Modifier.size(72.dp)) {
            Box(Modifier.size(68.dp).emberFill(CircleShape, glow = false), contentAlignment = Alignment.Center) {
                val initial = me?.displayName?.firstOrNull()
                if (initial != null) Text(initial.uppercase(), style = display(30f), color = Color.White)
                else Icon(Icons.Filled.Person, null, tint = Color.White, modifier = Modifier.size(34.dp))
            }
            Box(
                Modifier.align(Alignment.BottomEnd).offset(x = 2.dp, y = 2.dp).size(28.dp).clip(CircleShape).background(E.char).padding(3.dp)
                    .emberFill(CircleShape, glow = false),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Filled.CameraAlt, null, tint = Color.White, modifier = Modifier.size(14.dp)) }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            if (me != null) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                BasicTextField(
                    name, { name = it.take(40) }, Modifier.weight(1f, fill = false),
                    textStyle = display(26f, -0.6f).copy(color = E.ink), singleLine = true, cursorBrush = SolidColor(Ember.ember),
                    keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { save() }),
                    decorationBox = { inner -> Box { if (name.isEmpty()) Text("Your name", style = display(26f, -0.6f), color = E.ink3); inner() } },
                )
                Icon(Icons.Filled.Edit, "Edit your name", tint = E.ink3, modifier = Modifier.size(16.dp))
            } else Text("Not signed in", style = display(26f), color = E.ink)
            val cities = visits.map { it.place.cityKey }.filter { it.isNotEmpty() && it != "Elsewhere" }.toSet().size
            Text("${store.spotCount} spots across $cities ${if (cities == 1) "city" else "cities"}", style = Typo.subheadline, color = E.ink2)
            SyncLine()
        }
    }
}

@Composable
fun SyncLine() {
    val store = ChiliApp.store
    val signedIn by store.signedIn.collectAsState()
    store.visits.collectAsState().value
    val n = store.unsynced
    val (icon, text) = when {
        !signedIn -> Icons.Filled.PhoneAndroid to "Saved on this phone only"
        n > 0 -> Icons.Filled.Sync to "Saved on this phone, syncing"
        else -> Icons.Filled.CloudDone to "Saved on this phone and synced"
    }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(icon, null, tint = E.ink3, modifier = Modifier.size(15.dp))
        Text(text, style = Typo.sys(13f, FontWeight.Medium), color = E.ink3)
    }
}

/** A titled section on a card: Bricolage title, then the rows on a soft surface. */
@Composable
private fun Section(title: String, footer: String? = null, content: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        EmberTitle(title)
        Box(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(24.dp)).padding(horizontal = 16.dp)) { content() }
        if (footer != null) Text(footer, style = Typo.footnote, color = E.ink3, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun Rows(rows: List<@Composable () -> Unit>) = EmberRowGroup(rows)

@Composable
private fun PageRow(icon: ImageVector, title: String, subtitle: String?, onClick: () -> Unit) {
    EmberRowLabel(icon, title, Modifier.rowPress(onClick), subtitle = subtitle)
}

/** A plain row on a page: a label and something on the right. */
@Composable
private fun PlainRow(title: String, modifier: Modifier = Modifier, color: Color = E.ink, sub: String? = null, trailing: (@Composable () -> Unit)? = null) {
    Row(modifier.fillMaxWidth().heightIn(min = 54.dp).padding(vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = Typo.body, color = color)
            if (sub != null) Text(sub, style = Typo.footnote, color = E.ink3)
        }
        trailing?.invoke()
    }
}

@Composable
private fun Card(footer: String? = null, rows: List<@Composable () -> Unit>) {
    Column(Modifier.padding(bottom = 22.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(24.dp)).padding(horizontal = 16.dp)) {
            rows.forEachIndexed { i, r -> if (i > 0) Hairline(); r() }
        }
        if (footer != null) Text(footer, style = Typo.footnote, color = E.ink3, modifier = Modifier.padding(horizontal = 4.dp))
    }
}

@Composable
private fun EmberSwitch(on: Boolean, onChange: (Boolean) -> Unit) =
    Switch(on, onChange, colors = SwitchDefaults.colors(checkedTrackColor = Ember.ember, checkedThumbColor = Color.White, checkedBorderColor = Color.Transparent))

private fun shareText(context: Context, text: String) =
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))

private fun openUrl(context: Context, url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }

// ---------- Pages ----------

@Composable
private fun SetupPage(nav: Nav) {
    Card(rows = listOf(
        { EmberRowLabel(Icons.Filled.PlaylistAdd, "Bring in your lists", Modifier.rowPress { nav.push(Route.PasteList) }, subtitle = "Notes, Google Maps, anything with names") },
        { EmberRowLabel(Icons.Filled.CalendarMonth, "Find bookings in your calendar", Modifier.rowPress { nav.push(Route.Calendar) }, subtitle = "Chili asks how it was after you go") },
    ))
}

@Composable
private fun NotificationsPage() {
    val prefs = LocalContext.current.getSharedPreferences("chili.notify", Context.MODE_PRIVATE)
    @Composable
    fun toggle(key: String, title: String, sub: String): @Composable () -> Unit = {
        var on by remember { mutableStateOf(prefs.getBoolean(key, true)) }
        PlainRow(title, sub = sub) { EmberSwitch(on) { on = it; prefs.edit().putBoolean(key, it).apply() } }
    }
    Card("Chili asks once, at the time you usually log, and never more than once a day.", listOf(
        toggle("checkin", "Evening check-in", "How was it, at your usual log time"),
        toggle("run", "Your weekly run", "Sunday: keep your N-week run going"),
        toggle("recap", "Last week, rated", "Monday's recap of your week"),
    ))
    Card("Only from people you've said yes to.", listOf(
        toggle("friends", "Friends", "Requests, and when friends log a spot"),
        toggle("showdown", "Showdown invites", "When a friend starts a room"),
    ))
}

@Composable
private fun PrivacyPage() {
    val store = ChiliApp.store
    val me by store.me.collectAsState()
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var error by remember { mutableStateOf<String?>(null) }
    me?.let { m ->
        Card("When it's off, friends can't see where you've been.", listOf {
            PlainRow("Let friends see my visits") { EmberSwitch(m.shareVisits) { v -> scope.launch { try { store.updateProfile(shareVisits = v) } catch (e: ApiException) { error = e.message } } } }
        })
        val rows = mutableListOf<@Composable () -> Unit>({
            PlainRow("Public best-spots page") { EmberSwitch(m.publicList) { v -> scope.launch { try { store.updateProfile(publicList = v) } catch (e: ApiException) { error = e.message } } } }
        })
        if (m.publicList && m.publicListUrl != null) {
            rows += { PlainRow("Share my best spots", Modifier.rowPress { shareText(context, "My best spots, on Chili: ${m.publicListUrl}") }, color = E.link) }
            rows += { PlainRow("Copy link for your bio", Modifier.rowPress {
                (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Chili", m.publicListUrl))
            }, color = E.link) }
        }
        Card("Anyone with the link sees your top 10 spots: names and areas only. Never dates, notes or who you were with.", rows)
    }
    Card(rows = listOf(
        { Row(Modifier.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) { Icon(Icons.Filled.Lock, null, tint = E.ink3, modifier = Modifier.size(16.dp)); Text("Your photos stay on this phone, and only you can see them.", style = Typo.subheadline, color = E.ink2) } },
    ))
    Card(rows = listOf { PlainRow("Privacy policy", Modifier.rowPress { openUrl(context, BuildConfig.API_BASE + "/privacy") }, color = E.link) })
    error?.let { Text(it, color = Ember.ember, style = Typo.footnote) }
}

@Composable
private fun AppearancePage(appearance: Appearance, setAppearance: (Appearance) -> Unit) {
    Card(rows = Appearance.entries.map { a ->
        { PlainRow(a.name, Modifier.rowPress { setAppearance(a) }) { if (a == appearance) Icon(Icons.Filled.Check, null, tint = E.link, modifier = Modifier.size(20.dp)) } }
    })
}

@Composable
private fun DataPage(nav: Nav) {
    val store = ChiliApp.store
    val visits by store.visits.collectAsState()
    val context = LocalContext.current
    Card("Every visit as a spreadsheet (CSV).", listOf { PlainRow("Download my spots", Modifier.rowPress { exportCsv(context) }, color = E.link) })
    Card("Notes, Google or Apple Maps lists, or anything with names in it.", listOf { PlainRow("Bring your lists", Modifier.rowPress { nav.push(Route.PasteList) }, color = E.link) })
    Card("Backed up to your account when you're signed in.", listOf {
        PlainRow("${store.spotCount} ${if (store.spotCount == 1) "spot" else "spots"} · ${visits.size} ${if (visits.size == 1) "visit" else "visits"}", color = E.ink2)
    })
}

private fun exportCsv(context: Context) {
    fun q(s: String?) = "\"" + (s ?: "").replace("\"", "\"\"") + "\""
    val rows = listOf("date,place,kind,area,city,country,verdict,moment,order,cost,with,vibes,note") + ChiliApp.store.visits.value.sortedBy { it.visitDate }.map { v ->
        listOf(v.visitDate.take(10), v.place.name, v.place.kind.single, v.place.area, v.place.city, v.place.country, v.rating.word, v.moment, v.order, v.cost, v.withNames.joinToString("; "), v.vibes.joinToString("; "), v.note).joinToString(",") { q(it) }
    }
    val dir = File(context.cacheDir, "export").apply { mkdirs() }
    val f = File(dir, "chili-spots.csv").apply { writeText(rows.joinToString("\n")) }
    val uri = FileProvider.getUriForFile(context, context.packageName + ".files", f)
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/csv").putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION), null))
}

@Composable
private fun AboutPage() {
    val context = LocalContext.current
    Card(rows = listOf(
        { PlainRow("Help and support", Modifier.rowPress { openUrl(context, BuildConfig.API_BASE + "/support") }, color = E.link) },
        { PlainRow("Privacy policy", Modifier.rowPress { openUrl(context, BuildConfig.API_BASE + "/privacy") }, color = E.link) },
    ))
    Card("City counts, opening hours and spot details © OpenStreetMap contributors. Maps by OpenFreeMap.", listOf {
        PlainRow("Version") { Text("${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", style = Typo.body, color = E.ink2) }
    })
}

@Composable
private fun AccountPage(close: () -> Unit) {
    val store = ChiliApp.store
    val scope = rememberCoroutineScope()
    var ask by remember { mutableStateOf<String?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    Card("Deleting removes your account, visits, lists and friends from our servers and this phone. It can't be undone.", listOf(
        { PlainRow("Sign out", Modifier.rowPress { ask = "out" }) },
        { PlainRow("Delete account", Modifier.rowPress { ask = "delete" }, color = Color(0xFFFF453A)) },
    ))
    error?.let { Text(it, color = Ember.ember, style = Typo.footnote) }
    val confirmLabel = if (ask == "out") "Sign out" else "Delete everything"
    if (ask != null) AlertDialog(
        onDismissRequest = { ask = null },
        containerColor = E.solidGlass,
        title = { Text(if (ask == "out") "Sign out?" else "Delete your account for good?", color = E.ink) },
        text = { Text(if (ask == "out") "Your visits are backed up and come back when you sign in." else "Your visits, lists, friends and photos will be gone.", color = E.ink2) },
        confirmButton = {
            TextButton({
                val which = ask; ask = null
                if (which == "out") { store.signOut(); close() }
                else scope.launch { try { store.deleteAccount(); close() } catch (e: ApiException) { error = e.message } }
            }) { Text(confirmLabel, color = Color(0xFFFF453A)) }
        },
        dismissButton = { TextButton({ ask = null }) { Text("Cancel", color = E.ink) } },
    )
}
