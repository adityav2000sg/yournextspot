package com.adityavaidya.chili.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ContentCopy
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.FeedItem
import com.adityavaidya.chili.data.parseInstant
import kotlinx.coroutines.launch
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

fun whenText(iso: String): String {
    val t = parseInstant(iso)
    val d = Duration.between(t, Instant.now())
    return when {
        d.toMinutes() < 60 -> "${d.toMinutes().coerceAtLeast(1)}m ago"
        d.toHours() < 24 -> "${d.toHours()}h ago"
        d.toDays() < 7 -> t.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("EEE"))
        else -> t.atZone(ZoneId.systemDefault()).format(DateTimeFormatter.ofPattern("d MMM"))
    }
}

fun shareInvite(context: Context, url: String?, code: String?) {
    val text = "Come rank spots with me on Chili. My code is ${code ?: ""}" + (url?.let { "\n$it" } ?: "")
    context.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), "Invite a friend"))
}

@Composable
fun FriendsScreen(nav: Nav, invite: String?, inviteHandled: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val me by store.me.collectAsState()
    val friends by store.friends.collectAsState()
    val feed by store.feed.collectAsState()
    var entering by remember { mutableStateOf(false) }
    var code by remember { mutableStateOf("") }
    var message by remember { mutableStateOf<String?>(null) }
    var reporting by remember { mutableStateOf<FeedItem?>(null) }

    LaunchedEffect(Unit) { store.refreshSocial() }
    LaunchedEffect(invite) {
        if (invite != null) {
            message = try {
                val r = store.addByCode(invite)
                if (r.status == "friends") "You and ${r.friend.name} are friends now." else "Asked ${r.friend.name}. You'll see their spots once they say yes."
            } catch (e: ApiException) { e.message }
            inviteHandled()
        }
    }

    LazyColumn(Modifier.fillMaxSize().background(E.char), contentPadding = PaddingValues(bottom = TabBarClearance)) {
        item {
            Column(Modifier.statusBarsPadding().padding(horizontal = 20.dp, vertical = 12.dp)) {
                Text("Friends", style = MaterialTheme.typography.headlineLarge, color = E.ink)
            }
        }
        // The friend code, as a heat hero.
        item {
            Column(Modifier.padding(horizontal = 20.dp).fillMaxWidth().clip(RoundedCornerShape(26.dp)).background(Ember.band).padding(22.dp)) {
                Text("Your friend code", color = Color.White.copy(alpha = 0.8f), style = MaterialTheme.typography.labelMedium)
                Text(me?.inviteCode ?: "…", fontFamily = Bricolage, fontSize = 40.sp, color = Color.White, letterSpacing = 1.sp)
                Text("Friends see each other's spots. Nobody else does.", color = Color.White.copy(alpha = 0.75f), style = MaterialTheme.typography.bodyMedium)
                Spacer(Modifier.height(16.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    WhitePill("Share", Icons.Filled.Share) { shareInvite(context, me?.inviteUrl, me?.inviteCode) }
                    WhitePill("Copy", Icons.Filled.ContentCopy) {
                        (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager).setPrimaryClip(ClipData.newPlainText("Chili code", me?.inviteCode ?: ""))
                        Toast.makeText(context, "Code copied", Toast.LENGTH_SHORT).show()
                    }
                    WhitePill("Got a code?", null) { entering = !entering }
                }
            }
        }
        if (entering) item {
            Row(Modifier.padding(20.dp), verticalAlignment = Alignment.CenterVertically) {
                Field(code, { code = it.uppercase() }, "Like MAYA4821", modifier = Modifier.weight(1f))
                Spacer(Modifier.width(10.dp))
                EmberButton("Add") {
                    scope.launch {
                        message = try {
                            val r = store.addByCode(code)
                            code = ""; entering = false
                            if (r.status == "friends") "You and ${r.friend.name} are friends now." else "Asked ${r.friend.name}. You'll see their spots once they say yes."
                        } catch (e: ApiException) { e.message }
                    }
                }
            }
        }
        if (message != null) item { Text(message!!, color = E.kicker, modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp)) }

        if (friends.incoming.isNotEmpty()) {
            item { Kicker("Want to be friends", Modifier.padding(start = 20.dp, top = 26.dp, bottom = 4.dp)) }
            items(friends.incoming, key = { "in" + it.id }) { p ->
                Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 10.dp), verticalAlignment = Alignment.CenterVertically) {
                    Avatar(p.name, p.id, 44.dp); Spacer(Modifier.width(12.dp))
                    Text(p.name, style = MaterialTheme.typography.titleMedium, color = E.ink, modifier = Modifier.weight(1f))
                    Text("Not now", color = E.ink2, modifier = Modifier.press({ scope.launch { runCatching { store.removeFriend(p) } } }).padding(10.dp))
                    EmberButton("Accept") { scope.launch { runCatching { store.accept(p) } } }
                }
            }
        }

        item { Kicker("Lately with friends", Modifier.padding(start = 20.dp, top = 26.dp, bottom = 4.dp)) }
        if (feed.isEmpty()) item {
            Text(
                if (friends.friends.isEmpty()) "Add a friend with their code and their spots show up here." else "Nothing new from friends yet.",
                color = E.ink2, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
        }
        items(feed, key = { it.visitId }) { f -> FeedRow(f, open = { nav.push(Route.Place(f.place)) }, friend = { nav.push(Route.Friend(f.friend.id, f.friend.name)) }, report = { reporting = f }) }

        if (friends.friends.isNotEmpty()) {
            item { Kicker("Your friends", Modifier.padding(start = 20.dp, top = 26.dp, bottom = 4.dp)) }
            items(friends.friends, key = { "f" + it.id }) { p ->
                LineRow(p.name, subtitle = p.spots?.let { "$it spots" + (p.thisMonthSpots?.takeIf { n -> n > 0 }?.let { n -> " · $n this month" } ?: "") }, leading = { Avatar(p.name, p.id, 40.dp) }) {
                    nav.push(Route.Friend(p.id, p.name))
                }
            }
        }
        if (friends.outgoing.isNotEmpty()) {
            item { Kicker("Waiting on them", Modifier.padding(start = 20.dp, top = 26.dp, bottom = 4.dp)) }
            items(friends.outgoing, key = { "out" + it.id }) { p -> LineRow(p.name, subtitle = "Asked", leading = { Avatar(p.name, p.id, 40.dp) }, chevron = false) }
        }
    }

    reporting?.let { f -> ReportDialog(f.friend.name, onDismiss = { reporting = null }) { reason, block ->
        scope.launch {
            runCatching { store.report(null, f.visitId, reason, null) }
            if (block) runCatching { store.block(f.friend.id) }
            reporting = null
            Toast.makeText(context, if (block) "Reported and blocked" else "Thanks. We'll look at it within 24 hours.", Toast.LENGTH_SHORT).show()
        }
    } }
}

@Composable
private fun WhitePill(text: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, onClick: () -> Unit) {
    Row(
        Modifier.height(40.dp).clip(RoundedCornerShape(20.dp)).background(Color.White.copy(alpha = 0.18f)).press(onClick).padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (icon != null) Icon(icon, null, tint = Color.White, modifier = Modifier.size(16.dp))
        Text(text, color = Color.White, style = MaterialTheme.typography.labelMedium)
    }
}

@Composable
fun FeedRow(f: FeedItem, open: () -> Unit, friend: () -> Unit, report: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().press(open, haptic = false).padding(horizontal = 20.dp, vertical = 12.dp)) {
        Box(Modifier.press(friend)) { Avatar(f.friend.name, f.friend.id, 40.dp) }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f)) {
            Text("${f.friend.name} · ${whenText(f.createdAt)}", color = E.ink2, style = MaterialTheme.typography.labelMedium)
            Text(f.place.name, style = MaterialTheme.typography.titleMedium, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(top = 4.dp)) { VerdictPill(f.rating) }
            f.note?.takeIf { it.isNotBlank() }?.let { Text(it, color = E.ink, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 6.dp)) }
        }
        SpotPhoto(f.place, Modifier.size(64.dp), corner = 14.dp, iconSize = 20.dp)
        Box {
            Icon(Icons.Filled.MoreHoriz, "More", tint = E.ink3, modifier = Modifier.padding(start = 6.dp).press({ menu = true }))
            DropdownMenu(menu, { menu = false }) {
                DropdownMenuItem(text = { Text("Report or block") }, onClick = { menu = false; report() })
            }
        }
    }
}

private val reasons = listOf("inappropriate" to "Inappropriate", "spam" to "Spam", "harassment" to "Harassment", "misleading" to "Misleading", "other" to "Something else")

@Composable
fun ReportDialog(name: String, onDismiss: () -> Unit, send: (reason: String, block: Boolean) -> Unit) {
    var reason by remember { mutableStateOf("inappropriate") }
    var block by remember { mutableStateOf(true) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text("Report $name") },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                reasons.forEach { (k, label) -> Chip(label, reason == k) { reason = k } }
                Spacer(Modifier.height(6.dp))
                Chip(if (block) "Also block $name ✓" else "Also block $name", block) { block = !block }
            }
        },
        confirmButton = { TextButton({ send(reason, block) }) { Text("Report", color = Ember.ember) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel") } },
    )
}
