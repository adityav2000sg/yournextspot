package com.adityavaidya.chili.ui

import android.Manifest
import android.content.pm.PackageManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.core.content.ContextCompat
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.data.ContactFinds
import com.adityavaidya.chili.data.ContactMatch
import kotlinx.coroutines.launch

/** From contacts: who's already on Chili, each with Add. Only a scrambled code of each contact leaves the phone. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun ContactsSheet(onDismiss: () -> Unit) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var state by remember { mutableStateOf("loading") }
    var found by remember { mutableStateOf<List<Pair<String, ContactMatch>>>(emptyList()) }
    fun lookUp() {
        state = "loading"
        scope.launch {
            val book = ContactFinds.read(context)
            runCatching { store.matchContacts(book.keys.take(3000)) }
                .onSuccess { people -> found = people.map { m -> (book[m.emailHash ?: ""] ?: m.name) to m }; state = "ready" }
                .onFailure { state = "failed" }
        }
    }
    val ask = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { ok -> if (ok) lookUp() else state = "denied" }
    LaunchedEffect(Unit) {
        if (store.demo) { state = "ready"; return@LaunchedEffect }
        if (ContextCompat.checkSelfPermission(context, Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED) lookUp()
        else ask.launch(Manifest.permission.READ_CONTACTS)
    }
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(bottom = 32.dp).verticalScroll(rememberScrollState()), verticalArrangement = Arrangement.spacedBy(14.dp)) {
            Box(Modifier.fillMaxWidth().height(44.dp), contentAlignment = Alignment.Center) {
                Text("From contacts", style = Typo.headline, color = E.ink)
                IconCircle(Icons.Filled.Close, "Close", Modifier.align(Alignment.CenterEnd), size = 36.dp, onClick = onDismiss)
            }
            Poster("Who's already here?", size = 30f)
            Text("We check your contacts against Chili. Only a scrambled code leaves your phone.", style = Typo.subheadline, color = E.ink2)
            when (state) {
                "loading" -> Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    CircularProgressIndicator(Modifier.size(16.dp), color = E.ink2, strokeWidth = 2.dp)
                    Text("Looking through your contacts.", style = Typo.subheadline, color = E.ink2)
                }
                "denied" -> Text("Contacts are off for Chili. You can switch them on in Settings, or use a code.", style = Typo.subheadline, color = E.ink2)
                "failed" -> Text("Couldn't check just now. Try again in a moment.", style = Typo.subheadline, color = E.ink2)
                else -> if (found.isEmpty()) Text("Nobody yet. You could be the one who brings them.", style = Typo.subheadline, color = E.ink2) else {
                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        found.forEach { (name, m) ->
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                Avatar(m.name, m.id, 40.dp)
                                Text(name, style = Typo.headline, color = E.ink, maxLines = 1, modifier = Modifier.weight(1f))
                                if (m.status == "none") EmberButton("Add", height = 34.dp) {
                                    found = found.map { if (it.second.id == m.id) it.first to it.second.copy(status = "requested") else it }
                                    scope.launch {
                                        val s = runCatching { store.requestFriend(m.id) }.getOrNull() ?: "none"
                                        found = found.map { if (it.second.id == m.id) it.first to it.second.copy(status = s) else it }
                                    }
                                } else Box(Modifier.height(34.dp).glass(CircleShape, shadow = false).padding(horizontal = 14.dp), contentAlignment = Alignment.Center) {
                                    Text(if (m.status == "friends") "Friends" else "Sent", style = Typo.subheadlineBold, color = E.ink2)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
