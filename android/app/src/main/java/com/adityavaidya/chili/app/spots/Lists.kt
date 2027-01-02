package com.adityavaidya.chili.app.spots

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.home.EmberTitle
import com.adityavaidya.chili.app.place.PlaceDoors
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.nav.HideTabBar
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.launch
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

// Lists: the page for one list (or the Hit list), saving a spot to lists, naming a list, adding spots. ListsView.swift.

/** The Hit list opened from "Where now?" on Home: Open now and Nearest first both on. */
data class ListWhereNow(val id: String) : com.adityavaidya.chili.kit.nav.Page

/** What lists need from pages that live elsewhere. */
object ListDoors {
    /** Edit with friends: the owner picks who can edit (ListEditorsSheet). */
    var editors: @Composable (listId: String, close: () -> Unit) -> Unit = { id, close -> ListEditorsSheet(id, close) }
    /** "Your guide to <city>" from a list's Share, where a guide can be made. Null: no guide offered. */
    var guideCity: (List<Place>) -> String? = { null }
    var makeGuide: (String) -> Unit = {}
    /** Three first picks, on an empty Hit list with no friends yet (FirstPicksShelf). */
    var firstPicks: @Composable () -> Unit = {}
}

/** Save a spot to one or more of your lists, or start a new one. */
@Composable
fun SaveToListSheet(place: Place, onDismiss: () -> Unit) {
    var naming by remember { mutableStateOf(false) }
    Sheet(true, onDismiss, detent = Detent.Medium) {
        SheetBar(L("Save to a list"), close = onDismiss)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
            Column(Modifier.fillMaxWidth().clip(corner(Corner.card)).plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                val onHit = Store.wantToGo.contains(place)
                ListRow("bookmark.fill", L("Hit list"), Store.wantToGo.size, Store.progress(Store.HIT_LIST_KEY), onHit) {
                    val on = !Store.wantToGo.contains(place)
                    Store.undoable(if (on) L("Added %@ to your Hit list", place.name) else L("Took %@ off your Hit list", place.name)) { Store.setHitList(place, on) }
                }
                for (l in Store.lists) {
                    val inIt = place.id in l.placeIDs
                    ListRow("folder.fill", l.name, l.places.size, Store.progress(l.id), inIt) {
                        Store.undoable(if (inIt) L("Took %@ off %@", place.name, l.name) else L("Added %@ to %@", place.name, l.name)) { Store.set(place, l.id, !inIt) }
                    }
                }
                Row(Modifier.fillMaxWidth().rowPress { naming = true }.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconTile("plus", side = 40.dp)
                    Column(Modifier.weight(1f).words(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(L("New list"), style = Typo.headline, color = Ember.link)
                        Text(L("Name it, and %@ goes straight in", place.name), style = Typo.secondary, color = Ember.ink2, maxLines = 4)
                    }
                }
            }
        }
    }
    if (naming) ListNameSheet(L("New list"), L("Create"), onDismiss = { naming = false }) { name ->
        Store.undoable(L("Made %@ with %@ in it", name, place.name)) { Store.newList(name, place) }
    }
}

/** Naming a list: a field, a few ideas to tap, and one button. Used for new lists and renames. */
@Composable
fun ListNameSheet(title: String, action: String, initial: String = "", onDismiss: () -> Unit, onDone: (String) -> Unit) {
    var name by remember { mutableStateOf(initial) }
    // A second tap while the sheet closes would make the same list twice.
    var finished by remember { mutableStateOf(false) }
    val ideas = listOf(L("Date night"), L("Laptop cafés"), L("Cheap and cheerful"), L("Out-of-towners"), L("Late night"))
    fun done() {
        val n = name.trim()
        if (n.isEmpty() || finished) return
        finished = true
        onDone(n); onDismiss()
    }
    Sheet(true, onDismiss, detent = Detent.Medium) {
        SheetBar(title, close = null, trailing = {
            Text(action, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.link,
                modifier = Modifier.alpha(if (name.isBlank()) 0.4f else 1f).heightIn(min = 44.dp).wrapContentHeight().pressable(enabled = name.isNotBlank()) { done() }.padding(horizontal = 8.dp))
        })
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Row(Modifier.fillMaxWidth()) {
                Text(L("Cancel"), style = Typo.body, color = Ember.link, modifier = Modifier.pressable { onDismiss() })
            }
            val focus = remember { androidx.compose.ui.focus.FocusRequester() }
            PlainField(name, { name = it }, L("Name your list"), Modifier.fillMaxWidth().quiet(corner(Corner.tile)).padding(16.dp), style = TypoStep.Section.style,
                action = androidx.compose.ui.text.input.ImeAction.Done, focus = focus, onAction = { done() })
            LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
            if (initial.isEmpty()) {
                Text(L("Or start with one of these"), style = Typo.secondary, color = Ember.ink2)
                Flow(spacing = 8.dp) { for (i in ideas) Chip(i, selected = name == i) { name = i } }
            }
        }
    }
}

/** Fill a list from your own spots and your hit list, with search. */
@Composable
fun AddSpotsSheet(listId: String, name: String, onDismiss: () -> Unit) {
    var query by remember { mutableStateOf("") }
    var searching by remember { mutableStateOf(false) }
    val inList = Store.places(listId).map { it.id }.toSet()
    val seen = HashSet<String>()
    val pool = (Store.wantToGo + Store.visits.map { it.place }).filter { seen.add(it.id) }
    val shown = if (query.isEmpty()) pool else pool.filter { p -> listOf(p.name, p.area, p.city).any { it.contains(query, true) } }
    Sheet(true, onDismiss) {
        SheetBar(L("Add to %@", name), close = onDismiss)
        if (pool.isEmpty()) {
            Column(Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 48.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
                Text(L("Find somewhere you want to try and save it. It'll be here to add."), style = Typo.body, color = Ember.ink2, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                EmberButton(L("Search any spot"), wide = false) { searching = true }
            }
        } else {
            SearchField(query, { query = it }, L("Search your spots"), Modifier.padding(horizontal = Theme.margin.dp, vertical = 8.dp))
            LazyColumn(Modifier.fillMaxWidth().weight(1f), contentPadding = PaddingValues(horizontal = Theme.margin.dp, vertical = 8.dp)) {
                itemsIndexed(shown, key = { _, p -> p.id }) { i, p ->
                    val on = p.id in inList
                    Lined(below = i < shown.size - 1) {
                        Row(Modifier.fillMaxWidth().rowPress {
                            Store.undoable(if (on) L("Took %@ off", p.name) else L("Added %@", p.name)) { Store.set(p, listId, !on) }
                        }.padding(vertical = 10.dp).semantics { selected = on }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                            PlaceThumb(p, Modifier.size(44.dp), side = 88.dp, cornerRadius = 10f)
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                                Text(p.subtitle, style = Typo.secondary, color = Ember.ink2, maxLines = 3)
                            }
                            Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(22.dp), tint = if (on) Ember.yes else Ember.ring)
                        }
                    }
                }
            }
        }
    }
    com.adityavaidya.chili.app.search.SearchAddCover(searching, { searching = false })
}

/** "Edit with friends": tick the friends who can add and take off spots. Owner only. (SharedLists.swift) */
@Composable
fun ListEditorsSheet(listId: String, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val list = Store.lists.firstOrNull { it.id == listId }
    val start = remember { (list?.collaborators ?: emptyList()).map { it.id }.toSet() }
    var picked by remember { mutableStateOf(start) }
    var saving by remember { mutableStateOf(false) }
    Sheet(true, onDismiss) {
        SheetBar(L("Edit with friends"), close = onDismiss, trailing = {
            if (Store.friends.isNotEmpty()) {
                val off = saving || picked == start
                Text(if (saving) L("Saving…") else L("Save"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.link,
                    modifier = Modifier.alpha(if (off) 0.4f else 1f).heightIn(min = 44.dp).wrapContentHeight().pressable(enabled = !off) {
                        Haptics.play(context, Feel.Selection)
                        scope.launch { saving = true; val ok = Store.setEditors(listId, picked.toList()); saving = false; if (ok) onDismiss() }
                    }.padding(horizontal = 8.dp))
            }
        })
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(L("They can add spots and take them off. You stay the owner: only you can rename, share or delete it."), style = Typo.secondary, color = Ember.ink2)
            if (Store.friends.isEmpty()) {
                Column(Modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Poster(L("No friends on Chili yet."), step = TypoStep.Section)
                    Text(L("Add a friend first, then come back and make this a list you edit together."), style = Typo.body, color = Ember.ink2)
                }
            } else {
                Column(Modifier.fillMaxWidth().clip(corner(Corner.card)).plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                    for (f in Store.friends) {
                        val on = f.id in picked
                        Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).rowPress { Haptics.play(context, Feel.Selection); picked = if (on) picked - f.id else picked + f.id }
                            .padding(vertical = 12.dp).semantics { selected = on }, horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
                            Avatar(f, 40.dp)
                            Text(f.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, modifier = Modifier.weight(1f).words())
                            Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (on) Ember.kicker else Ember.ink3)
                        }
                    }
                }
            }
        }
    }
}

/** Turns the list's page on if it isn't yet, then opens the share sheet with its link. (PublicList.share) */
suspend fun shareList(context: android.content.Context, id: String) {
    var l = Store.lists.firstOrNull { it.id == id } ?: return
    if (!l.isShared) {
        if (!Store.setShared(id, true)) return
        l = Store.lists.firstOrNull { it.id == id } ?: return
    }
    val url = l.shareUrl ?: return
    Leave.share(context, L("My list on Chili: %@. It has %lld spots.", l.name, l.places.size) + " " + url, L("%@ on Chili", l.name))
}

@Composable
fun ListDetailView(listId: String, whereNow: Boolean = false) {
    HideTabBar()
    val pages = LocalPages.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmLeave by remember { mutableStateOf(false) }
    var editors by remember { mutableStateOf(false) }
    var renaming by remember { mutableStateOf(false) }
    var adding by remember { mutableStateOf(false) }
    // Nothing of yours to add yet: find one.
    var finding by remember { mutableStateOf(false) }
    var saving by remember { mutableStateOf<Place?>(null) }
    var selecting by remember { mutableStateOf(false) }
    var picked by remember { mutableStateOf(setOf<String>()) }
    var moving by remember { mutableStateOf(false) }
    // Open now and Nearest first. "Where now?" on Home opens the Hit list with both on.
    var openNow by rememberSaveableBool(whereNow)
    var nearest by rememberSaveableBool(whereNow)
    var here by remember { mutableStateOf<Pair<Double, Double>?>(null) }
    // Bumped as hours land, so Open now re-reads them.
    var hoursLoaded by remember { mutableIntStateOf(0) }

    val isHitList = listId == Store.HIT_LIST_KEY
    val list = Store.lists.firstOrNull { it.id == listId }
    val places = Store.places(listId)
    val progress = Store.progress(listId)
    val name = if (isHitList) L("Hit list") else list?.name ?: L("List")

    // The list as shown: open ones only when Open now is on, nearest first when that's on.
    fun shown(all: List<Place>, unknown: Boolean = false): List<Place> {
        @Suppress("UNUSED_EXPRESSION") hoursLoaded
        var out = if (openNow) all.filter { if (unknown) WantNow.isUnknown(it) else WantNow.isOpen(it) } else all
        val h = here
        if (nearest && h != null) out = out.sortedBy { WantNow.metres(it, h.first, h.second) }
        return out
    }
    fun toggle(id: String) { picked = if (id in picked) picked - id else picked + id }
    fun endSelecting() { selecting = false; picked = emptySet() }
    // Ticked spots onto another list and off this one, as one change Undo takes back.
    fun move(id: String, target: String) {
        val chosen = Store.places(listId).filter { it.id in picked }
        if (chosen.isEmpty()) return
        Store.undoable(L("Moved %lld spots to %@", chosen.size, target)) { for (p in chosen) { Store.set(p, id, true); Store.set(p, listId, false) } }
        endSelecting()
    }
    fun removePicked() {
        val chosen = Store.places(listId).filter { it.id in picked }
        if (chosen.isEmpty()) return
        Store.undoable(L("Took %lld spots off %@", chosen.size, name)) { for (p in chosen) Store.set(p, listId, false) }
        endSelecting()
    }
    fun remove(p: Place) {
        Store.undoable(L("Took %@ off %@", p.name, name)) {
            // Ticked off the Hit list already: it's the tick that goes, your visits stay.
            if (isHitList && !Store.wantToGo.contains(p)) Store.forgetTicked(p) else Store.set(p, listId, false)
        }
    }

    // Nearest needs where you are; Open now needs hours, fetched for the spots that have none yet, nearest first.
    LaunchedEffect(openNow, nearest) {
        if ((openNow || nearest) && here == null) here = com.adityavaidya.chili.app.map.MapHere.coordinate(false)
        if (openNow) WantNow.loadHours(places, here) { hoursLoaded++ }
    }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(name) {
            if (places.isNotEmpty()) {
                if (selecting) Text(L("Done"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink,
                    modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().pressable { endSelecting() }.padding(horizontal = 8.dp))
                // The word, as on Your spots: a tick on its own read as "done".
                else Text(L("Select"), style = Typo.body, color = Ember.ink,
                    modifier = Modifier.heightIn(min = 44.dp).wrapContentHeight().pressable { Haptics.play(context, Feel.Light); selecting = true }.padding(horizontal = 8.dp))
            }
            if (!isHitList && !selecting) {
                Spacer(Modifier.width(8.dp))
                val items = mutableListOf<MenuItem>()
                if (list?.isEditor == true) {
                    // Someone else's list: you can add and take off spots, or step off it.
                    items += MenuItem(L("Leave this list"), "rectangle.portrait.and.arrow.right", destructive = true) { confirmLeave = true }
                } else {
                    // A public page for the list: anyone with the link sees it, Chili users can save it all.
                    val city = ListDoors.guideCity(places)
                    if (city != null) {
                        items += MenuItem(L("This list"), "list.bullet") { scope.launch { shareList(context, listId) } }
                        items += MenuItem(L("Your guide to %@", city), "map") { ListDoors.makeGuide(city) }
                    } else items += MenuItem(L("Share this list"), "square.and.arrow.up") { scope.launch { shareList(context, listId) } }
                    // Friends who can add and take off spots with you.
                    items += MenuItem(L("Edit with friends"), "person.2") { editors = true }
                    items += MenuItem(L("Rename"), "pencil") { renaming = true }
                    if (list?.isShared == true) items += MenuItem(L("Stop sharing"), "eye.slash", destructive = true) {
                        scope.launch { if (Store.setShared(listId, false)) Store.banner = L("The link doesn't open it any more.") }
                    }
                    items += MenuItem(L("Delete list"), "trash", destructive = true) { confirmDelete = true }
                }
                TapMenu(items, L("List options")) { IconCircleLabel("ellipsis", size = 44.dp) }
            }
        }
        Box(Modifier.weight(1f)) {
            // Pulled down: anything waiting goes up, and the server's copy of your lists comes back.
            PullToRefresh({ Store.refresh() }) {
                LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 32.dp)) {
                    if (isHitList || list != null) {
                        // A list you edit together: who with ("With Priya"), or whose it is.
                        val me = Session.user?.id ?: if (AppConfig.demo) "demo" else null
                        val line = list?.withLine(me)
                        if (list != null && line != null) item("with") {
                            val whose = if (!list.isEditor) "" else " " + (list.owner?.let { L("%@'s list.", WantReasons.first(it.name)) } ?: L("Their list."))
                            Row(Modifier.padding(top = 4.dp, bottom = 16.dp), horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                                Icon(sf("person.2.fill"), null, Modifier.size(16.dp), tint = Ember.kicker)
                                Text("$line.$whose", style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker)
                            }
                        }
                        if (progress.total == 0) item("nothing") {
                            Column(Modifier.padding(top = 24.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                                Poster(L("Nothing here yet."))
                                Text(if (isHitList) L("Spots you want to try land here.") else L("Fill it with spots you've been to or want to try."), style = Typo.body, color = Ember.ink2)
                            }
                        } else {
                            val todo = shown(progress.todo); val done = shown(progress.done)
                            // Spots whose hours aren't known may be open: under their own heading, never hidden.
                            val unsure = if (openNow) shown(progress.todo + (if (selecting && isHitList) emptyList() else progress.done), unknown = true) else emptyList()
                            val count = if (openNow) L("%lld open now", todo.size + done.size) else progress.line ?: L("%lld spots", progress.total)
                            item("bar") {
                                Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                                    WantNowBar(openNow, { openNow = it }, nearest, { nearest = it })
                                    Text(count, style = Typo.secondary, color = Ember.ink2)
                                    if (!openNow && progress.done.isNotEmpty()) {
                                        LinearProgressIndicator({ progress.done.size.toFloat() / progress.total }, Modifier.fillMaxWidth().clearAndSetSemantics { },
                                            color = Ember.ember, trackColor = Ember.wash, drawStopIndicator = {})
                                    }
                                    if (!openNow && progress.todo.isEmpty()) Text(L("Every spot ticked off."), style = TypoStep.Group.style, color = Ember.ink)
                                    if (todo.isEmpty() && done.isEmpty() && unsure.isEmpty()) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Text(L("Nothing open right now."), style = TypoStep.Group.style, color = Ember.ink)
                                        Text(L("Turn off Open now to see them all."), style = Typo.secondary, color = Ember.ink2)
                                    }
                                }
                                Spacer(Modifier.height(16.dp))
                            }
                            listRows(todo, null, "todo", isHitList, selecting, picked, ::toggle, { saving = it }, ::remove, name) { pages.push(Route.Place(it)) }
                            // What you've done, under what's left. The Hit list's ticks aren't on it any more, so they can't be moved.
                            if (done.isNotEmpty() && !(selecting && isHitList)) {
                                item("done-title") { EmberTitle(L("Been"), Modifier.padding(top = 32.dp, bottom = 16.dp), count = "${done.size}") }
                                listRows(done, { Store.latestVisit(it) }, "done", isHitList, selecting, picked, ::toggle, { saving = it }, ::remove, name) { pages.push(Route.Place(it)) }
                            }
                            if (unsure.isNotEmpty()) {
                                item("unsure-title") {
                                    Column(Modifier.padding(top = 16.dp, bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                        EmberTitle(L("Opening hours unknown"), Modifier.semantics { heading() }, count = "${unsure.size}")
                                        Text(L("They may be open. Check before you go."), style = Typo.subheadline, color = Ember.ink2)
                                    }
                                }
                                listRows(unsure, { p -> if (p in progress.done) Store.latestVisit(p) else null }, "unsure", isHitList, selecting, picked, ::toggle, { saving = it }, ::remove, name) { pages.push(Route.Place(it)) }
                            }
                        }
                        // Nothing of yours to pick from yet: straight to searching.
                        if (!selecting) item("add") {
                            EmberButton(L("Add spots"), Modifier.padding(top = 24.dp), icon = "plus") { if (Store.visits.isEmpty() && Store.wantToGo.isEmpty()) finding = true else adding = true }
                        }
                        // On your own: three to begin with, each with who vouches for it. Its page saves it here.
                        if (isHitList && progress.total == 0 && Store.friends.isEmpty()) item("first") {
                            Box(Modifier.padding(top = 24.dp).layout { m, c ->
                                val w = c.maxWidth + 2 * Theme.margin.dp.roundToPx()
                                val p = m.measure(c.copy(minWidth = w, maxWidth = w)); layout(c.maxWidth, p.height) { p.place(-Theme.margin.dp.roundToPx(), 0) }
                            }) { ListDoors.firstPicks() }
                        }
                    }
                }
            }
        }
        AnimatedVisibility(selecting, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
            SelectBar(picked.size, "spots", onMove = { moving = true }, onDelete = ::removePicked)
        }
    }

    if (moving) ListPickerSheet(L("Move %lld spots to…", picked.size), excluding = listId, onDismiss = { moving = false }) { id, target -> move(id, target) }
    if (renaming) ListNameSheet(L("Rename list"), L("Save"), initial = list?.name ?: "", onDismiss = { renaming = false }) { new ->
        Store.undoable(L("Renamed it %@", new)) { Store.renameList(listId, new) }
    }
    if (adding) AddSpotsSheet(listId, name) { adding = false }
    com.adityavaidya.chili.app.search.SearchAddCover(finding, { finding = false })
    if (editors) ListDoors.editors(listId) { editors = false }
    saving?.let { p -> SaveToListSheet(p) { saving = null } }
    Choice(confirmDelete, { confirmDelete = false },
        if (list?.collaborators?.isNotEmpty() == true) L("Delete this list? The people you edit it with lose it too.") else L("Delete this list? The spots stay in your history."),
        buttons = listOf(DialogButton(L("Delete list"), ButtonKind.Destructive) {
            if (list != null) { Store.undoable(L("Deleted %@", list.name)) { Store.deleteList(list) }; pages.pop() }
        }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
    Choice(confirmLeave, { confirmLeave = false },
        (list?.let { L("Leave %@? It goes from your lists.", it.name) } ?: L("Leave this list? It goes from your lists.")) +
            (list?.owner?.let { " " + L("%@ keeps it.", WantReasons.first(it.name)) } ?: ""),
        buttons = listOf(DialogButton(L("Leave list"), ButtonKind.Destructive) {
            if (list != null) { Store.leaveList(list); Store.banner = L("You've left %@.", list.name); pages.pop() }
        }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
}

@Composable
private fun rememberSaveableBool(start: Boolean) = androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(start) }

/** One spot: tap for its page, swipe or hold for the rest. Done ones say your verdict and when. */
private fun LazyListScope.listRows(
    ps: List<Place>, done: ((Place) -> Visit?)?, key: String, isHitList: Boolean, selecting: Boolean, picked: Set<String>, toggle: (String) -> Unit,
    save: (Place) -> Unit, remove: (Place) -> Unit, name: String, open: (Place) -> Unit,
) {
    itemsIndexed(ps, key = { _, p -> "$key-${p.id}" }) { i, p ->
        val row = @Composable { ListSpotRow(p, been = Store.visited(p), done = done?.invoke(p), reason = if (isHitList) WantReasons.reason(p) else null) }
        Lined(below = i < ps.size - 1) {
            if (selecting) SelectableRow(p.id in picked, { toggle(p.id) }) { row() }
            else SwipeRow("list-${p.id}", listOf(
                SwipeAction.share { PlaceDoors.share(p, Store.visits(p).firstOrNull()) },
                SwipeAction.addToList { save(p) },
                SwipeAction.delete(L("Remove")) { remove(p) },
            )) {
                HoldMenu(listOf(
                    MenuItem(L("Add to another list"), "folder.badge.plus") { save(p) },
                    MenuItem(L("Share"), "square.and.arrow.up") { PlaceDoors.share(p, Store.visits(p).firstOrNull()) },
                    MenuItem(L("Remove from %@", name), "minus.circle", destructive = true) { remove(p) },
                )) { Box(Modifier.rowPress { open(p) }) { row() } }
            }
        }
    }
}

/** The two controls over a list: Open now and Nearest. Plain chips, side by side. */
@Composable
fun WantNowBar(openNow: Boolean, onOpenNow: (Boolean) -> Unit, nearest: Boolean, onNearest: (Boolean) -> Unit) {
    val context = LocalContext.current
    Flow(Modifier.fillMaxWidth(), spacing = 8.dp) {
        Chip(L("Open now"), Modifier.semantics { selected = openNow }, selected = openNow) { Haptics.play(context, Feel.Selection); onOpenNow(!openNow) }
        Chip(L("Nearest first"), Modifier.semantics { selected = nearest }, selected = nearest) { Haptics.play(context, Feel.Selection); onNearest(!nearest) }
    }
}

/**
 * A spot on a list page, straight on the page: its photo, its name, what and where it is, then what's useful right
 * now (open or not, from hours already on the phone; price; how far). Never a network call per row beyond the cached look.
 */
@Composable
fun ListSpotRow(place: Place, been: Boolean = false, done: Visit? = null, reason: String? = null) {
    var info by remember(place.id) { mutableStateOf(PlaceInfoStore.cached(place)) }
    LaunchedEffect(place.id) { if (info == null) info = PlaceInfoStore.info(place) }
    val gone = ClosedPlaces.isClosed(place)
    Row(Modifier.fillMaxWidth().alpha(if (gone) 0.5f else 1f).padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(16.dp), verticalAlignment = Alignment.CenterVertically) {
        PlaceThumb(place, Modifier.size(56.dp), side = 120.dp, cornerRadius = 16f)
        Column(Modifier.weight(1f).words(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(place.name, style = TypoStep.Group.style, color = Ember.ink, maxLines = 4)
            // As in Your spots: "Italian restaurant in Keong Saik".
            Text(listOfNotNull(loc(place.experience.single), place.realCuisine?.let(::loc), (place.areaName ?: place.area).ifEmpty { null }).distinct().joinToString(", "),
                style = Typo.secondary, color = Ember.ink2, maxLines = 3)
            if (reason != null) Text(reason, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker, maxLines = 1)
            if (done != null) Ticked(done)
            if (gone) Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(sf("xmark.circle"), null, Modifier.size(13.dp), tint = Ember.ink2)
                Text(L("Closed for good"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
            } else if (done == null) Facts(place, info, been)
        }
        EmberChevron()
    }
}

/** A tick, your verdict and the day. */
@Composable
private fun Ticked(v: Visit) {
    val d = v.visitDate.atZone(ZoneId.systemDefault()).toLocalDate()
    val day = d.format(DateTimeFormatter.ofPattern(if (d.year == LocalDate.now().year) "d MMM" else "d MMM yyyy", Locale.forLanguageTag(L10n.language)))
    Row(Modifier.clearAndSetSemantics { contentDescription = listOf(L("Been"), v.rating.word, day).joinToString(", ") },
        horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        Icon(sf("checkmark"), null, Modifier.size(12.dp), tint = Ember.kicker)
        Text(v.rating.word + ", " + day, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker, maxLines = 2)
    }
}

@Composable
private fun Facts(place: Place, info: PlaceInfo?, been: Boolean) {
    val h = info?.hours?.let { OpeningHours(it) }?.let { oh -> CityClock.ready(place)?.let { oh.status(zone = it) } }
    val fact = if (h == null) info?.facts?.firstOrNull()?.let { loc(it.text) } else null
    val rest = listOfNotNull(place.price.ifEmpty { null }, fact)
    if (!been && h == null && rest.isEmpty()) return
    val ink2 = Ember.ink2; val ink = Ember.ink; val kicker = Ember.kicker
    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Top) {
        if (been) {
            Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                Icon(sf("checkmark"), null, Modifier.size(12.dp), tint = kicker)
                Text(L("Been"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = kicker, maxLines = 1)
            }
            if (h != null || rest.isNotEmpty()) Text("·", style = Typo.footnote, color = ink2)
        }
        // One run of words, so a long one goes on to a second line instead of being cut.
        if (h != null || rest.isNotEmpty()) Text(buildAnnotatedString {
            if (h != null) {
                withStyle(SpanStyle(color = if (h.first) ink else ink2, fontWeight = FontWeight.SemiBold)) { append(h.second) }
                withStyle(SpanStyle(color = ink2)) { append(rest.joinToString("") { " · $it" }) }
            } else withStyle(SpanStyle(color = ink2)) { append(rest.joinToString(" · ")) }
        }, style = Typo.footnote, maxLines = 3)
    }
}
