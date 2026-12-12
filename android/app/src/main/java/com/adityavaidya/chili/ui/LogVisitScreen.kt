package com.adityavaidya.chili.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.data.ApiException
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.VisitInput
import com.adityavaidya.chili.data.pretty
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset

@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
fun LogVisitScreen(nav: Nav, place: PlaceDto, editing: VisitDto?) {
    val store = ChiliApp.store
    val scope = rememberCoroutineScope()
    val kind = place.kind
    var verdict by remember { mutableStateOf(editing?.rating) }
    var day by remember { mutableStateOf(editing?.date ?: LocalDate.now()) }
    var moment by remember { mutableStateOf(editing?.moment ?: kind.momentAt(LocalTime.now().hour)) }
    var order by remember { mutableStateOf(editing?.order ?: "") }
    var cost by remember { mutableStateOf(editing?.cost ?: "") }
    var with by remember { mutableStateOf(editing?.withNames?.joinToString(", ") ?: "") }
    var note by remember { mutableStateOf(editing?.note ?: "") }
    val vibes = remember { mutableStateListOf<String>().apply { addAll(editing?.vibes ?: emptyList()) } }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var picking by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize().statusBarsPadding().imePadding().verticalScroll(rememberScrollState()).padding(bottom = 120.dp)) {
            Row(Modifier.padding(14.dp), verticalAlignment = Alignment.CenterVertically) {
                RoundAction(Icons.Filled.Close, "Close") { nav.pop() }
                Spacer(Modifier.weight(1f))
                if (editing != null) Text("Delete", color = E.link, modifier = Modifier.press({ confirmDelete = true }).padding(10.dp))
            }
            Column(Modifier.padding(horizontal = 20.dp)) {
                Kicker(if (editing == null) "Log it" else "Edit visit")
                Text(place.name, style = MaterialTheme.typography.headlineLarge, color = E.ink)
                Spacer(Modifier.height(20.dp))
                Text("How was it?", style = MaterialTheme.typography.titleLarge, color = E.ink)
                Spacer(Modifier.height(12.dp))
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                    Verdict.entries.forEach { v ->
                        val on = verdict == v
                        val s by animateFloatAsState(if (on) 1.12f else 1f, label = "v")
                        Column(Modifier.width(64.dp).press({ verdict = v }), horizontalAlignment = Alignment.CenterHorizontally) {
                            Box(Modifier.scale(s)) {
                                Box(Modifier.clip(RoundedCornerShape(50)).then(if (on) Modifier.border(2.dp, E.ink, RoundedCornerShape(50)) else Modifier).padding(3.dp)) {
                                    VerdictMark(v, 48.dp)
                                }
                            }
                            Spacer(Modifier.height(6.dp))
                            Text(v.short, style = MaterialTheme.typography.labelSmall, color = if (on) E.ink else E.ink2, textAlign = TextAlign.Center)
                        }
                    }
                }
                Text(verdict?.line ?: " ", color = E.kicker, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 10.dp))

                Section("When")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    val today = LocalDate.now()
                    Chip("Today", day == today) { day = today }
                    Chip("Yesterday", day == today.minusDays(1)) { day = today.minusDays(1) }
                    Chip(if (day.isBefore(today.minusDays(1))) day.pretty() else "Pick a date", day.isBefore(today.minusDays(1))) { picking = true }
                }
                Spacer(Modifier.height(10.dp))
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    kind.moments.forEach { m -> Chip(m, moment == m) { moment = m } }
                }

                Section(kind.orderLabel)
                Field(order, { order = it }, kind.orderHint, singleLine = false)
                Section("What did it cost?")
                Field(cost, { cost = it }, "Roughly, in whatever you paid in", KeyboardType.Text)
                Section("Who were you with?")
                Field(with, { with = it }, "Names, separated by commas")
                Section("The vibe")
                FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    kind.vibes.forEach { v -> Chip(v, v in vibes) { if (v in vibes) vibes.remove(v) else vibes.add(v) } }
                }
                Section("Notes")
                Field(note, { note = it }, "Anything to remember for next time", singleLine = false, minLines = 3)
                if (error != null) Text(error!!, color = Ember.ember, modifier = Modifier.padding(top = 12.dp))
            }
        }
        Box(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(androidx.compose.ui.graphics.Brush.verticalGradient(listOf(Color.Transparent, E.char))).navigationBarsPadding().padding(20.dp)) {
            EmberButton(if (editing == null) "Save" else "Save changes", Modifier.fillMaxWidth(), enabled = verdict != null, busy = busy) {
                val v = verdict ?: return@EmberButton
                busy = true; error = null
                scope.launch {
                    try {
                        val answers = buildMap {
                            editing?.answers?.let { putAll(it) }
                            listOf("The dish", "Your order", "Your poison", "The damage").forEach { remove(it) }
                            if (order.isNotBlank()) put("order", order.trim()) else remove("order")
                            if (cost.isNotBlank()) put("cost", cost.trim()) else remove("cost")
                        }
                        store.saveVisit(
                            editing?.clientKey,
                            VisitInput(
                                place = editing?.place ?: place,
                                visitDate = Instant.from(day.atTime(12, 0).atOffset(ZoneOffset.UTC)).toString(),
                                verdict = v.value,
                                moment = moment,
                                vibes = vibes.toList(),
                                answers = answers,
                                withNames = with.split(",").map { it.trim() }.filter { it.isNotEmpty() },
                                note = note.trim().ifEmpty { null },
                            ),
                        )
                        nav.pop()
                    } catch (e: ApiException) { error = e.message }
                    busy = false
                }
            }
        }
    }

    if (picking) {
        val state = rememberDatePickerState(initialSelectedDateMillis = day.atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli(), selectableDates = object : androidx.compose.material3.SelectableDates {
            override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= System.currentTimeMillis()
        })
        DatePickerDialog(
            onDismissRequest = { picking = false },
            confirmButton = { TextButton({ state.selectedDateMillis?.let { day = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate() }; picking = false }) { Text("Done") } },
            dismissButton = { TextButton({ picking = false }) { Text("Cancel") } },
        ) { DatePicker(state) }
    }
    if (confirmDelete && editing != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text("Delete this visit?") },
            text = { Text("It comes off your map and your stats, on every phone.") },
            confirmButton = { TextButton({ confirmDelete = false; scope.launch { runCatching { store.deleteVisit(editing) }; nav.pop() } }) { Text("Delete", color = Ember.ember) } },
            dismissButton = { TextButton({ confirmDelete = false }) { Text("Keep it") } },
        )
    }
}

@Composable
private fun Section(title: String) {
    Text(title, style = MaterialTheme.typography.titleMedium, color = E.ink, modifier = Modifier.padding(top = 26.dp, bottom = 10.dp))
}
