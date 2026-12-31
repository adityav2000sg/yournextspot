package com.adityavaidya.chili.app.spots

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.PlaceThumb
import com.adityavaidya.chili.kit.nav.AppRouter
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.PageBar
import com.adityavaidya.chili.kit.nav.PageStack
import com.adityavaidya.chili.kit.nav.Route
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.jsonPrimitive

// MARK: - Someone's shared list, and a list of yours opened from anywhere (PublicLists.swift, YourNextSpotApp's sheets)

/** The sheets AppRouter.openSharedList and AppRouter.openList open. Lives in LogHost, over everything. */
@Composable
fun ListSheetsHost() {
    val token = AppRouter.openSharedList
    var shown by remember { mutableStateOf("") }
    if (token != null) shown = token
    Sheet(token != null, { AppRouter.openSharedList = null }) { SheetPages { SharedListView(shown) { AppRouter.openSharedList = null } } }
    val list = AppRouter.openList
    var listShown by remember { mutableStateOf("") }
    if (list != null) listShown = list
    Sheet(list != null, { AppRouter.openList = null }) {
        // The list's own page, its Back closing the sheet as the iPhone's close button does.
        val stack = remember(listShown) { PageStack() }
        var pushed by remember(listShown) { mutableStateOf(false) }
        LaunchedEffect(listShown) { if (listShown.isNotEmpty()) { stack.push(Route.ListOf(listShown)); pushed = true } }
        LaunchedEffect(pushed, stack.isEmpty) { if (pushed && stack.isEmpty) AppRouter.openList = null }
        SheetPages(stack) { Box(Modifier.fillMaxSize().background(Theme.ground)) }
    }
}

private enum class Load { Loading, Ready, Gone, Failed }

/**
 * Someone's shared list, read-only: its name, whose it is, the places, "Save all to Chili" (a new list of yours, or
 * your Hit list, your pick) and an add on each place.
 */
@Composable
fun SharedListView(token: String, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var name by remember { mutableStateOf("") }
    var owner by remember { mutableStateOf<Friend?>(null) }
    var places by remember { mutableStateOf(listOf<Place>()) }
    var state by remember { mutableStateOf(Load.Loading) }
    var choosing by remember { mutableStateOf(false) }
    /** Where "Save all" put them: a list's ID, or the Hit list's. */
    var savedTo by remember { mutableStateOf<String?>(null) }
    val first = owner?.name?.split(" ")?.firstOrNull()?.ifEmpty { null } ?: L("A friend")
    val tap = { Haptics.play(context, Feel.Light) }

    suspend fun load() {
        state = Load.Loading
        if (AppConfig.demo || token.startsWith("demo")) {
            val l = Store.lists.firstOrNull()
            name = l?.name ?: "Date night"; owner = Friend("f-priya", "Priya")
            places = l?.places ?: Store.wantToGo.take(4)
            state = Load.Ready
            return
        }
        try {
            val r = Api.call<JsonElement>("GET", "/lists/shared/$token", timeoutSeconds = 12)
            name = r.field("name")?.jsonPrimitive?.content ?: ""
            owner = r.field("owner")?.let { runCatching { Api.json.decodeFromJsonElement(Friend.serializer(), it) }.getOrNull() }
            val seen = HashSet<String>()
            places = lossyList<Item>(r.field("items")).map { it.place.place }.filter { seen.add(it.id) }
            state = Load.Ready
        } catch (e: ApiError.Server) {
            state = if (e.said != ApiError.BUSY) Load.Gone else Load.Failed
        } catch (e: Exception) {
            state = Load.Failed
        }
    }
    LaunchedEffect(token) { load() }

    Column(Modifier.fillMaxSize().background(Theme.ground)) {
        PageBar(if (state == Load.Ready) L("%@'s list", first) else "", leading = { IconCircle("xmark", L("Close"), size = 44.dp) { close() } }, back = null)
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 48.dp)) {
            when (state) {
                Load.Loading -> Box(Modifier.fillMaxWidth().padding(top = 48.dp), contentAlignment = Alignment.Center) { Spinner() }
                Load.Gone -> Message(L("This list is private now."), L("Its owner stopped sharing it."))
                Load.Failed -> Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                    Message(L("Couldn't open the list."), L("Check your connection and try again."))
                    EmberButton(L("Try again"), icon = "arrow.clockwise") { tap(); scope.launch { load() } }
                }
                Load.Ready -> Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        owner?.let { o ->
                            Row(Modifier.clearAndSetSemantics { contentDescription = L("%@'s list on Chili", first) }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                Avatar(o, 34.dp)
                                Text(L("%@'s list on Chili", first), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                            }
                        }
                        Text(name, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
                        Text(L("%lld spots worth stealing.", places.size), style = Typo.body, color = Ember.ink2)
                    }
                    if (places.isNotEmpty()) {
                        // Save all, then the two places it can go as rows, then what happened.
                        val step = when { savedTo != null -> 2; choosing -> 1; else -> 0 }
                        AnimatedContent(step, transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "saveAll") { s ->
                            when (s) {
                                2 -> Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                                    Icon(sf("checkmark"), null, Modifier.size(18.dp), tint = Ember.ink)
                                    Text(if (savedTo == Store.HIT_LIST_KEY) L("On your Hit list.") else L("Saved as a list of yours."), Modifier.weight(1f),
                                        style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                                    GlassButton(L("Open it"), height = 44.dp) {
                                        tap(); val id = savedTo; close()
                                        Store.scope.launch { delay(400); AppRouter.openList = id }
                                    }
                                }
                                1 -> Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text(L("Save them where?"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                                    Column {
                                        Box(Modifier.rowPress {
                                            tap()
                                            val mine = Store.lists.firstOrNull { it.name == name && it.placeIDs.toSet() == places.map { p -> p.id }.toSet() }
                                            savedTo = mine?.id ?: Store.newList(name, places)
                                        }) { EmberRowLabel("folder.fill", L("A new list of yours"), L("\"%@\", all %lld of them", name, places.size)) }
                                        Hairline()
                                        Box(Modifier.rowPress {
                                            tap(); Store.addToHitList(places.filter { !Store.visited(it) }); savedTo = Store.HIT_LIST_KEY
                                        }) { EmberRowLabel("bookmark.fill", L("Your Hit list"), L("With the other spots you want to try")) }
                                    }
                                }
                                else -> EmberButton(L("Save all to Chili"), icon = "square.and.arrow.down") { tap(); choosing = true }
                            }
                        }
                    }
                    Column {
                        places.forEachIndexed { i, p ->
                            SharedRow(p) { tap() }
                            if (i < places.size - 1) Hairline()
                        }
                    }
                }
            }
        }
    }
}

@kotlinx.serialization.Serializable private data class Item(val placeKey: String = "", val place: PlaceDTO)

@Composable
private fun Message(title: String, line: String) {
    Column(Modifier.fillMaxWidth().padding(top = 24.dp), Arrangement.spacedBy(8.dp)) {
        Poster(title)
        Text(line, style = Typo.body, color = Ember.ink2)
    }
}

@Composable
private fun SharedRow(p: Place, tap: () -> Unit) {
    val pages = LocalPages.current
    val onList = Store.wantToGo.contains(p); val been = Store.visited(p)
    Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Row(Modifier.weight(1f).rowPress { pages.push(Route.Place(p)) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            PlaceThumb(p, Modifier.size(46.dp), side = 92.dp, cornerRadius = 12f)
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(p.name, style = Typo.headline, color = Ember.ink, maxLines = 4)
                Text(p.subtitle, style = Typo.subheadline, color = Ember.ink2)
            }
        }
        val label = if (onList) L("Take %@ off your Hit list", p.name) else if (been) L("You've been to %@", p.name) else L("Add %@ to your Hit list", p.name)
        Box(Modifier.size(44.dp).pressable(enabled = !(been && !onList)) { tap(); Store.setHitList(p, !onList) }.semantics { contentDescription = label }, contentAlignment = Alignment.Center) {
            AnimatedContent(if (onList) "bookmark.fill" else if (been) "checkmark" else "plus", transitionSpec = { fadeIn(Weight.fade()) togetherWith fadeOut(Weight.fade()) }, label = "add") { icon ->
                Icon(sf(icon), null, Modifier.size(18.dp), tint = Ember.ink)
            }
        }
    }
}
