package com.adityavaidya.chili.app.spots

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.ListProgress
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.*

// Select mode: tick rows, then act on all of them from a solid bar at the bottom (lists and Your spots). SelectMode.swift.

/** The tick at the start of a row in Select mode. */
@Composable
fun SelectCheck(on: Boolean) {
    Box(Modifier.width(30.dp), Alignment.Center) {
        Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (on) Ember.ember else Ember.ink3)
    }
}

/** A row in Select mode: the tick, then the row as it always looks, and a tap ticks it. */
@Composable
fun SelectableRow(on: Boolean, toggle: () -> Unit, content: @Composable () -> Unit) {
    Row(Modifier.fillMaxWidth().rowPress { toggle() }.semantics { selected = on }, horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        SelectCheck(on)
        Box(Modifier.weight(1f)) { content() }
    }
}

/**
 * The bar under a page in Select mode: how many are ticked, then the two things to do with them. Solid, so the rows
 * never read through it. `noun` is "spots" or "visits", in English: it picks the sentence.
 */
@Composable
fun SelectBar(count: Int, noun: String, moveTitle: String = L("Move to list"), onMove: () -> Unit, onDelete: () -> Unit) {
    Column(Modifier.fillMaxWidth().bottomGround().navigationBarsPadding().padding(start = Theme.margin.dp, end = Theme.margin.dp, top = 12.dp, bottom = 8.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(if (count == 0) L("Tick the ones you want") else if (noun == "visits") L("%lld visits ticked", count) else L("%lld spots ticked", count),
            style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            GlassButton(moveTitle, Modifier.weight(1f), icon = "folder.badge.plus", height = 52.dp, wide = true, enabled = count > 0) { onMove() }
            // Delete: the hot red, cream text, the heavy press.
            Row(Modifier.weight(1f).heightIn(min = 50.dp).alpha(if (count > 0) 1f else 0.45f).clip(CircleShape).background(Color(0xFFFF383C))
                .pressable(enabled = count > 0, feel = Feel.Firm) { onDelete() }.padding(horizontal = 20.dp),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), verticalAlignment = Alignment.CenterVertically) {
                Icon(sf("trash"), null, Modifier.size(18.dp), tint = Color.White)
                Text(L("Delete"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Color.White)
            }
        }
    }
}

/** A list in a picker: its tile, name and count (or progress), and a tick. */
@Composable
fun ListRow(icon: String, name: String, count: Int, progress: ListProgress? = null, on: Boolean, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().rowPress { action() }.padding(vertical = 12.dp).semantics { selected = on },
        horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
        IconTile(icon, side = 40.dp)
        Column(Modifier.weight(1f).words(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.headline, color = Ember.ink)
            Text(progress?.line ?: L("%lld spots", count), style = Typo.secondary, color = Ember.ink2)
        }
        Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (on) Ember.yes else Ember.ring)
    }
}

/** Pick a list to put ticked spots on: the Hit list, your lists, or a new one. `excluding` is the list they're on. */
@Composable
fun ListPickerSheet(title: String, excluding: String? = null, onDismiss: () -> Unit, onPick: (id: String, name: String) -> Unit) {
    val context = LocalContext.current
    var naming by remember { mutableStateOf(false) }
    var name by remember { mutableStateOf("") }
    fun pick(id: String, n: String) { Haptics.play(context, Feel.Medium); onPick(id, n); onDismiss() }
    Sheet(true, onDismiss, detent = Detent.Medium) {
        SheetBar(title, close = onDismiss)
        Column(Modifier.verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp, vertical = 12.dp)) {
            Column(Modifier.fillMaxWidth().clip(corner(Corner.card)).plate(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
                if (excluding != Store.HIT_LIST_KEY) {
                    ListRow("bookmark.fill", L("Hit list"), Store.wantToGo.size, Store.progress(Store.HIT_LIST_KEY), false) { pick(Store.HIT_LIST_KEY, L("Hit list")) }
                }
                for (l in Store.lists.filter { it.id != excluding }) {
                    ListRow("folder.fill", l.name, l.places.size, Store.progress(l.id), false) { pick(l.id, l.name) }
                }
                Row(Modifier.fillMaxWidth().rowPress { name = ""; naming = true }.padding(vertical = 12.dp), horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    IconTile("plus", side = 40.dp)
                    Text(L("New list"), style = Typo.headline, color = Ember.link, modifier = Modifier.weight(1f).words())
                }
            }
        }
    }
    Alert(naming, { naming = false }, L("New list"), buttons = listOf(
        DialogButton(L("Cancel"), ButtonKind.Cancel),
        DialogButton(L("Create"), enabled = name.isNotBlank()) { val n = name.trim(); val id = Store.newList(n); pick(id, n) },
    )) { BoxField(name, { name = it }, L("Name")) }
}
