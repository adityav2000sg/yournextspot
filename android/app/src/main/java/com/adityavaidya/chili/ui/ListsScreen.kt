package com.adityavaidya.chili.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.RadioButtonUnchecked
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.Route
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.areaName
import com.adityavaidya.chili.data.cityName

/**
 * The iPhone's ListDetailView: an inline title, "8 spots", then each spot straight on the page with its photo, a
 * Bricolage name, what and where it is, and Been when you have. Add spots at the foot; your own lists rename and
 * delete from the ••• menu.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun ListDetailScreen(nav: Nav, id: String) {
    val store = ChiliApp.store
    val lists by store.myLists.collectAsState()
    val wants by store.wantToGo.collectAsState()
    val visits by store.visits.collectAsState()
    val hit = id == Store.HIT_LIST
    val list = lists.firstOrNull { it.id == id }
    val places = if (hit) wants else list?.places.orEmpty()
    val name = if (hit) "Hit list" else list?.name ?: "List"
    val been = remember(visits) { visits.map { it.place.key }.toSet() }
    var menu by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    var deleting by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    var removing by remember { mutableStateOf<PlaceDto?>(null) }

    Column(Modifier.fillMaxSize().background(E.char).statusBarsPadding()) {
        Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).height(48.dp), contentAlignment = Alignment.Center) {
            IconCircle(Icons.AutoMirrored.Filled.ArrowBack, "Back", Modifier.align(Alignment.CenterStart), size = 44.dp) { nav.pop() }
            Text(name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.padding(horizontal = 60.dp))
            if (!hit && list != null) Box(Modifier.align(Alignment.CenterEnd)) {
                IconCircle(Icons.Filled.MoreHoriz, "List options", size = 44.dp) { menu = true }
                DropdownMenu(menu, { menu = false }) {
                    DropdownMenuItem({ Text("Rename") }, { menu = false; renaming = true })
                    DropdownMenuItem({ Text("Delete list", color = Ember.emberLo) }, { menu = false; deleting = true })
                }
            }
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding()
                .padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            if (hit || list != null) {
                if (places.isEmpty()) {
                    Column(Modifier.padding(top = 24.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        Poster("Nothing here yet.", size = 30f)
                        Text(
                            if (hit) "Spots you want to try land here." else "Fill it with spots you've been to or want to try.",
                            style = Typo.body, color = E.ink2,
                        )
                    }
                } else {
                    Text(if (places.size == 1) "1 spot" else "${places.size} spots", style = Typo.subheadline, color = E.ink2)
                    Column {
                        places.forEachIndexed { i, p ->
                            Box(
                                Modifier.combinedClickable(
                                    interactionSource = remember { MutableInteractionSource() }, indication = null,
                                    onClick = { nav.push(Route.Place(p)) }, onLongClick = { removing = p },
                                )
                            ) { ListSpotRow(p, p.key in been) }
                            if (i < places.size - 1) Hairline(Modifier.padding(start = 88.dp))
                        }
                    }
                }
                EmberButton("Add spots", Modifier.padding(top = 6.dp), icon = Icons.Filled.Add, wide = true) { adding = true }
            }
        }
    }

    if (renaming && list != null) NameDialog("Rename list", "Name your list", initial = list.name, action = "Save", onDismiss = { renaming = false }) {
        store.renameList(id, it); renaming = false
    }
    if (deleting) AlertDialog(
        onDismissRequest = { deleting = false },
        text = { Text("Delete this list? The spots stay in your history.") },
        confirmButton = { TextButton({ deleting = false; store.deleteList(id); nav.pop() }) { Text("Delete list", color = Ember.emberLo) } },
        dismissButton = { TextButton({ deleting = false }) { Text("Cancel") } },
        containerColor = E.card,
    )
    removing?.let { p ->
        AlertDialog(
            onDismissRequest = { removing = null },
            title = { Text(p.name) },
            confirmButton = {
                TextButton({
                    removing = null
                    if (hit) store.setHitList(p, false) else store.setInList(id, p, false)
                }) { Text("Remove from $name", color = Ember.emberLo) }
            },
            dismissButton = { TextButton({ removing = null }) { Text("Cancel") } },
            containerColor = E.card,
        )
    }
    if (adding) AddSpotsSheet(id, name) { adding = false }
}

/** A spot on a list page: its photo, its name, what and where it is, then Been and its price band. */
@Composable
fun ListSpotRow(place: PlaceDto, been: Boolean) {
    val what = listOfNotNull(place.realCuisine ?: place.kind.single, (place.areaName ?: place.cityName).ifEmpty { null }).joinToString(" · ")
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        PlaceThumb(place, Modifier.size(72.dp), corner = 16.dp)
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(place.name, style = display(21f, -0.6f), color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(what, style = Typo.subheadline, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (been) Row(Modifier.padding(top = 1.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
                Icon(Icons.Filled.Check, null, tint = E.kicker, modifier = Modifier.size(13.dp))
                Text("Been", style = Typo.sys(13f, FontWeight.SemiBold), color = E.kicker)
            }
        }
        Icon(Icons.AutoMirrored.Filled.KeyboardArrowRight, null, tint = E.ink3, modifier = Modifier.size(22.dp))
    }
}

/** Fill a list from your own spots and your hit list, with search. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun AddSpotsSheet(listId: String, name: String, onDismiss: () -> Unit) {
    val store = ChiliApp.store
    val lists by store.myLists.collectAsState()
    val wants by store.wantToGo.collectAsState()
    val visits by store.visits.collectAsState()
    var query by remember { mutableStateOf("") }
    val hit = listId == Store.HIT_LIST
    val inList = (if (hit) wants else lists.firstOrNull { it.id == listId }?.places.orEmpty()).map { it.key }.toSet()
    val pool = (wants + visits.map { it.place }).distinctBy { it.key }
    val shown = if (query.isBlank()) pool else pool.filter { p -> listOfNotNull(p.name, p.area, p.city).any { it.contains(query.trim(), ignoreCase = true) } }
    BackHandler(onBack = onDismiss)
    ModalBottomSheet(onDismiss, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true), containerColor = E.char) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Box(Modifier.fillMaxWidth().height(44.dp), contentAlignment = Alignment.Center) {
                Text("Add to $name", style = Typo.headline, color = E.ink, maxLines = 1)
                IconCircle(Icons.Filled.Close, "Close", Modifier.align(Alignment.CenterEnd), size = 36.dp, onClick = onDismiss)
            }
            Row(
                Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(14.dp)).padding(horizontal = 12.dp, vertical = 10.dp),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                Icon(Icons.Filled.Search, null, tint = E.ink2, modifier = Modifier.size(18.dp))
                Box(Modifier.weight(1f)) {
                    if (query.isEmpty()) Text("Search your spots", style = Typo.body, color = E.ink3)
                    BasicTextField(query, { query = it }, singleLine = true, textStyle = Typo.body.copy(color = E.ink), cursorBrush = SolidColor(Ember.ember), modifier = Modifier.fillMaxWidth())
                }
            }
            if (pool.isEmpty()) Text("Log or save a spot first, then add it here.", style = Typo.subheadline, color = E.ink2, modifier = Modifier.padding(vertical = 24.dp))
            Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(20.dp)).verticalScroll(rememberScrollState())) {
                shown.forEachIndexed { i, p ->
                    val on = p.key in inList
                    Row(
                        Modifier.fillMaxWidth().rowPress {
                            if (hit) store.setHitList(p, !on) else store.setInList(listId, p, !on)
                        }.padding(horizontal = 14.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        PlaceThumb(p, Modifier.size(44.dp), corner = 10.dp)
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(p.name, style = Typo.headline, color = E.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
                            Text(p.subtitle, style = Typo.caption, color = E.ink2, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        }
                        Icon(
                            if (on) Icons.Filled.CheckCircle else Icons.Filled.RadioButtonUnchecked, if (on) "In the list" else "Not in the list",
                            tint = if (on) Ember.emberLo else E.ink3, modifier = Modifier.size(24.dp),
                        )
                    }
                    if (i < shown.size - 1) Hairline(Modifier.padding(start = 70.dp))
                }
            }
            Spacer(Modifier.height(8.dp))
        }
    }
}
