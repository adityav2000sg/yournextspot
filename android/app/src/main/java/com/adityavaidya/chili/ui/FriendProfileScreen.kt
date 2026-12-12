package com.adityavaidya.chili.ui

import android.widget.Toast
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.FriendProfile
import com.adityavaidya.chili.data.Person
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.parseDay
import com.adityavaidya.chili.data.pretty
import kotlinx.coroutines.launch

@Composable
fun FriendProfileScreen(nav: Nav, id: String, name: String) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var profile by remember { mutableStateOf<FriendProfile?>(null) }
    var error by remember { mutableStateOf<String?>(null) }
    var menu by remember { mutableStateOf(false) }
    var reporting by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf(false) }
    LaunchedEffect(id) { try { profile = store.friendProfile(id) } catch (e: ApiException) { error = e.message } }

    Box(Modifier.fillMaxSize().background(E.char)) {
        LazyColumn(contentPadding = PaddingValues(bottom = 60.dp)) {
            item {
                Column(Modifier.statusBarsPadding().padding(start = 20.dp, end = 20.dp, top = 70.dp)) {
                    Avatar(name, id, 84.dp)
                    Spacer(Modifier.size(14.dp))
                    Text(name, style = MaterialTheme.typography.headlineLarge, color = E.ink)
                    val p = profile
                    when {
                        error != null -> Text(error!!, color = E.ink2)
                        p == null -> CircularProgressIndicator(color = Ember.ember, modifier = Modifier.padding(top = 20.dp).size(26.dp))
                        !p.sharing -> Text("$name keeps their spots private.", color = E.ink2)
                        else -> {
                            val n = p.visits.map { it.place.key }.distinct().size
                            Text("$n spots" + if (p.bothBeenCount > 0) " · you've both been to ${p.bothBeenCount}" else "", color = E.ink2)
                        }
                    }
                }
            }
            profile?.takeIf { it.sharing }?.let { p ->
                item { Kicker("Their latest", Modifier.padding(start = 20.dp, top = 26.dp, bottom = 4.dp)) }
                items(p.visits, key = { it.visitId }) { v ->
                    LineRow(
                        v.place.name,
                        subtitle = listOfNotNull("${Verdict.of(v.verdict).word} · ${parseDay(v.visitDate).pretty()}", v.note?.takeIf { it.isNotBlank() }).joinToString("\n"),
                        leading = { SpotPhoto(v.place, Modifier.size(48.dp), corner = 12.dp, iconSize = 18.dp) },
                    ) { nav.push(Route.Place(v.place)) }
                }
            }
        }
        Row(Modifier.statusBarsPadding().padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back") { nav.pop() }
            Spacer(Modifier.weight(1f))
            Box {
                IconCircle(Icons.Filled.MoreHoriz, "More") { menu = true }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem(text = { Text("Report or block") }, onClick = { menu = false; reporting = true })
                    DropdownMenuItem(text = { Text("Remove friend") }, onClick = { menu = false; removing = true })
                }
            }
        }
    }
    if (reporting) ReportDialog(name, onDismiss = { reporting = false }) { reason, block ->
        scope.launch {
            runCatching { store.report(id, null, reason, null) }
            if (block) runCatching { store.block(id) }
            reporting = false
            Toast.makeText(context, if (block) "Reported and blocked" else "Thanks. We'll look at it within 24 hours.", Toast.LENGTH_SHORT).show()
            if (block) nav.pop()
        }
    }
    if (removing) AlertDialog(
        onDismissRequest = { removing = false },
        title = { Text("Remove $name?") },
        text = { Text("You'll stop seeing each other's spots.") },
        confirmButton = { TextButton({ removing = false; scope.launch { runCatching { store.removeFriend(Person(id, name)) }; nav.pop() } }) { Text("Remove", color = Ember.ember) } },
        dismissButton = { TextButton({ removing = false }) { Text("Cancel") } },
    )
}

private val reportReasons = listOf("inappropriate" to "Inappropriate", "spam" to "Spam", "harassment" to "Harassment", "misleading" to "Misleading", "other" to "Something else")

/** Report someone, with the option to block them too. */
@Composable
private fun ReportDialog(name: String, onDismiss: () -> Unit, send: (reason: String, block: Boolean) -> Unit) {
    var reason by remember { mutableStateOf("inappropriate") }
    var block by remember { mutableStateOf(true) }
    androidx.compose.material3.AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = E.char,
        title = { Text("Report $name", color = E.ink) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                reportReasons.forEach { (k, label) -> Chip(label, reason == k) { reason = k } }
                Spacer(Modifier.height(6.dp))
                Chip("Also block $name", block) { block = !block }
            }
        },
        confirmButton = { androidx.compose.material3.TextButton({ send(reason, block) }) { Text("Report", color = Ember.ember) } },
        dismissButton = { androidx.compose.material3.TextButton(onDismiss) { Text("Cancel", color = E.ink) } },
    )
}
