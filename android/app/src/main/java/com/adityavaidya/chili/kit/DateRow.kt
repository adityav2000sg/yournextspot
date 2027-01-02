package com.adityavaidya.chili.kit

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import java.time.LocalDate
import java.time.YearMonth
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale

/** `DatePicker(title, selection:, displayedComponents: .date)`: the day in a small grey capsule, and a month to pick from. */
@Composable
fun DateRow(title: String, day: LocalDate, from: LocalDate? = null, to: LocalDate? = null, onDay: (LocalDate) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(title, Modifier.weight(1f), style = Typo.body, color = Ember.ink)
        Box(Modifier.pressable(feel = Feel.Light) { open = true }.background(Theme.fill, Capsule).padding(horizontal = 12.dp, vertical = 7.dp)) {
            Text(Days.say(day, "dMMMy"), style = Typo.body, color = if (open) Ember.ember else Ember.ink)
        }
    }
    if (open) MonthPicker(day, from, to, { open = false }) { onDay(it); open = false }
}

/** The month itself, over the page. A tap beside it closes it. */
@Composable
fun MonthPicker(day: LocalDate, from: LocalDate?, to: LocalDate?, close: () -> Unit, pick: (LocalDate) -> Unit) = Dialog(close, androidx.compose.ui.window.DialogProperties()) {
    var month by remember { mutableStateOf(YearMonth.from(day)) }
    val first = WeekFields.of(Locale.getDefault()).firstDayOfWeek; val today = LocalDate.now()
    Column(Modifier.widthIn(max = 340.dp).fillMaxWidth().iosShadow(Color.Black.copy(alpha = 0.25f), 30.dp, 12.dp, shape = corner(26f)).background(Ember.solidGlass, corner(26f)).padding(16.dp), Arrangement.spacedBy(4.dp)) {
        Row(Modifier.fillMaxWidth().padding(start = 8.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(Days.say(month.atDay(1), "LLLLyyyy").lineStart, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
            Arrow("chevron.left", L("The month before"), from == null || month > YearMonth.from(from)) { month = month.minusMonths(1) }
            Arrow("chevron.right", L("The month after"), to == null || month < YearMonth.from(to)) { month = month.plusMonths(1) }
        }
        Row { repeat(7) { i -> Text(first.plus(i.toLong()).getDisplayName(TextStyle.SHORT_STANDALONE, Days.locale).uppercase(Days.locale), Modifier.weight(1f), style = scaled(12f, FontWeight.SemiBold, 1.2f).copy(textAlign = TextAlign.Center), color = Ember.ink3, maxLines = 1) } }
        val lead = (month.atDay(1).dayOfWeek.value - first.value + 7) % 7
        (List<Int?>(lead) { null } + (1..month.lengthOfMonth())).chunked(7).forEach { w ->
            Row(Modifier.height(44.dp)) {
                repeat(7) { i ->
                    val d = w.getOrNull(i)?.let { month.atDay(it) }
                    Box(Modifier.weight(1f), Alignment.Center) {
                        if (d != null) {
                            val ok = (from == null || d >= from) && (to == null || d <= to); val on = d == day
                            Box(Modifier.pressable(ok, Feel.Selection) { pick(d) }.size(44.dp).alpha(if (ok) 1f else 0.35f).background(if (on) Ember.ember.copy(alpha = if (d == today) 1f else 0.18f) else Color.Transparent, CircleShape)
                                .semantics { contentDescription = Days.say(d, "EEEEdMMMM"); selected = on }, Alignment.Center) {
                                Text("${d.dayOfMonth}", style = scaled(20f, if (on) FontWeight.SemiBold else FontWeight.Normal, 1.2f), color = if (on && d == today) Color.White else if (on || d == today) Ember.ember else Ember.ink)
                            }
                        }
                    }
                }
            }
        }
    }
}
@Composable
private fun Arrow(icon: String, label: String, on: Boolean, go: () -> Unit) = Box(Modifier.pressable(on, Feel.Light) { go() }.size(44.dp).alpha(if (on) 1f else 0.3f).semantics { contentDescription = label }, Alignment.Center) {
    androidx.compose.material3.Icon(sf(icon), null, Modifier.size(24.dp), tint = Ember.ember)
}
