package com.adityavaidya.chili.ui

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.Store
import kotlinx.coroutines.launch

@Composable
fun SettingsScreen(nav: Nav, appearance: Appearance, setAppearance: (Appearance) -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val me by store.me.collectAsState()
    val lists by store.lists.collectAsState()
    var name by remember(me) { mutableStateOf(me?.displayName ?: "") }
    var deleting by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    fun open(url: String) = runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url))) }

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding().navigationBarsPadding().verticalScroll(rememberScrollState())) {
        Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
            RoundAction(Icons.AutoMirrored.Filled.ArrowBack, "Back") { nav.pop() }
        }
        Text("You", style = MaterialTheme.typography.headlineLarge, color = E.ink, modifier = Modifier.padding(horizontal = 20.dp))
        me?.email?.let { Text(it, color = E.ink2, modifier = Modifier.padding(horizontal = 20.dp)) }

        Kicker("Your name", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 8.dp))
        Row(Modifier.padding(horizontal = 20.dp), verticalAlignment = Alignment.CenterVertically) {
            Field(name, { name = it.take(40) }, "What friends see", modifier = Modifier.weight(1f))
            if (name.isNotBlank() && name != me?.displayName) {
                Spacer(Modifier.width(10.dp))
                EmberButton("Save") { scope.launch { try { store.updateProfile(displayName = name.trim()) } catch (e: ApiException) { error = e.message } } }
            }
        }

        Kicker("Appearance", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 8.dp))
        Row(Modifier.padding(horizontal = 20.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Appearance.entries.forEach { a -> Chip(a.name, appearance == a) { setAppearance(a) } }
        }

        Kicker("Privacy", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 2.dp))
        Row(Modifier.padding(horizontal = 20.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text("Friends see my spots", color = E.ink, style = MaterialTheme.typography.bodyLarge)
                Text("Only people you've said yes to. Never the public.", color = E.ink2, style = MaterialTheme.typography.bodyMedium)
            }
            Switch(
                checked = me?.shareVisits ?: true,
                onCheckedChange = { v -> scope.launch { try { store.updateProfile(shareVisits = v) } catch (e: ApiException) { error = e.message } } },
                colors = SwitchDefaults.colors(checkedTrackColor = Ember.ember, checkedThumbColor = Color.White),
            )
        }
        Hairline(Modifier.padding(start = 20.dp))

        val want = lists.firstOrNull { it.name == Store.WANT_LIST }
        Kicker("Want to try", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 2.dp))
        if (want == null || want.items.isEmpty()) Text("Tap the bookmark on any spot to save it here.", color = E.ink2, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp))
        want?.items?.forEach { i -> PlaceRow(i.place, null) { nav.push(Route.Place(i.place)) } }

        Kicker("About", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 2.dp))
        LineRow("Privacy policy") { open(BuildConfig.API_BASE + "/privacy") }
        LineRow("Help and support") { open(BuildConfig.API_BASE + "/support") }
        LineRow("Map data", subtitle = "© OpenStreetMap contributors, OpenFreeMap") { open("https://www.openstreetmap.org/copyright") }
        LineRow("Version", value = BuildConfig.VERSION_NAME + " (" + BuildConfig.VERSION_CODE + ")", chevron = false)

        Kicker("Account", Modifier.padding(start = 20.dp, top = 24.dp, bottom = 2.dp))
        LineRow("Sign out", chevron = false) { store.signOut() }
        LineRow("Delete account", titleColor = Ember.ember, chevron = false) { deleting = true }
        if (error != null) Text(error!!, color = Ember.ember, modifier = Modifier.padding(20.dp))
        Spacer(Modifier.size(40.dp))
    }

    if (deleting) AlertDialog(
        onDismissRequest = { deleting = false },
        title = { Text("Delete your account?") },
        text = { Text("Every visit, list, photo and friend goes, on every phone, for good. This can't be undone.") },
        confirmButton = { TextButton({ deleting = false; scope.launch { try { store.deleteAccount() } catch (e: ApiException) { error = e.message } } }) { Text("Delete everything", color = Ember.ember) } },
        dismissButton = { TextButton({ deleting = false }) { Text("Keep my account") } },
    )
}
