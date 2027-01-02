package com.adityavaidya.chili.app.money

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.geometry.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.*
import androidx.compose.ui.text.style.*
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.app.friends.*
import androidx.compose.foundation.text.*
import androidx.compose.ui.focus.*
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.TextStyle
import com.adityavaidya.chili.app.outings.*

// What a visit cost, in which money (CostField.swift), and how a table's bill is split (BillSplitEditor, Outings.swift).

/** A box for a figure. `selects`: there's always a number in it, so what you type replaces it. */
@Composable
fun NumberField(value: String, onValue: (String) -> Unit, hint: String, modifier: Modifier = Modifier, style: TextStyle = Typo.body, align: TextAlign = TextAlign.Start, selects: Boolean = false, label: String = hint, color: Color = Ember.ink, onFocus: (Boolean) -> Unit = {}) {
    var tf by remember { mutableStateOf(TextFieldValue(value)) }; var focused by remember { mutableStateOf(false) }
    if (tf.text != value) tf = TextFieldValue(value, TextRange(value.length))
    val focus = LocalFocusManager.current; val scope = rememberCoroutineScope(); val st = style.copy(color = color, textAlign = align, fontFeatureSettings = "tnum")
    BasicTextField(tf, { new -> val changed = new.text != tf.text; tf = new; if (changed) onValue(new.text) }, modifier.onFocusChanged { f ->
        if (f.isFocused == focused) return@onFocusChanged
        focused = f.isFocused; onFocus(focused)
        // After the tap has put its cursor down, or it would undo this.
        if (focused && selects) scope.launch { delay(60); if (focused) tf = tf.copy(selection = TextRange(0, tf.text.length)) }
    }.semantics { contentDescription = label }, textStyle = st, singleLine = true, cursorBrush = SolidColor(Ember.ember),
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal, imeAction = ImeAction.Done), keyboardActions = KeyboardActions { focus.clearFocus() },
        decorationBox = { field -> Box(contentAlignment = if (align == TextAlign.End) Alignment.CenterEnd else Alignment.CenterStart) { if (tf.text.isEmpty()) Text(hint, style = st, color = Ember.ink3, maxLines = 1); field() } })
}

object CostText {
    private val thousands = Regex("""^\D*\d{1,3}(?:[.,]\d{3})+\D*$""")
    /** The box after a change. Pasted, "1,412.00" is over a thousand, not 1.41. Two quick taps stay as typed. */
    fun entered(new: String, old: String, decimals: Int): String {
        val typed = clean(new, decimals); val v = Money.parse(new)?.second
        if (decimals <= 0 || new.length <= old.length + 1 || v == null || kotlin.math.abs(v - (typed.toDoubleOrNull() ?: 0.0)) < 1) return typed
        return clean(String.format(java.util.Locale.US, "%.2f", v), decimals)
    }
    /** Digits and one decimal point, two places at most (none in yen). A comma counts as the point. */
    fun clean(raw: String, places: Int = 2): String {
        var s = raw.figures; val out = StringBuilder(); var dot = false; var decimals = 0; var figures = 0
        // "45.000" and "1,650" where there are no cents: those separate thousands.
        if (places == 0 && thousands.containsMatchIn(s)) s = s.filter { it != '.' && it != ',' }
        for (ch in s.replace(',', '.')) {
            if (ch in '0'..'9') {
                // Room for billions (rupiah).
                if (dot) { if (decimals >= places) continue; decimals++ } else { if (figures >= 10) continue; figures++ }
                out.append(ch)
            } else if (ch == '.' && !dot) { dot = true; if (places > 0) out.append(if (out.isEmpty()) "0." else ".") }
        }
        return out.toString()
    }
}

/** What it cost and in which currency. `country`: the spot's, so the currency starts right. `onCurrency`: told which one, also before there's an amount. */
@Composable
fun CostField(text: String, onText: (String) -> Unit, country: String, modifier: Modifier = Modifier, onCurrency: (String) -> Unit = {}, onFocus: (Boolean) -> Unit = {}) {
    val local = remember(country) { Currency.preferred(country) ?: Currency.code(forCountry = country) ?: Currency.home }
    var code by remember { mutableStateOf(local) }; var amount by remember { mutableStateOf("") }; var choosing by remember { mutableStateOf(false) }
    // What this box last sent out itself.
    var sent by remember { mutableStateOf<String?>(null) }
    val composed = { a: String, c: String -> a.toDoubleOrNull()?.takeIf { it > 0 }?.let { Money.precise(Currency.written(c, country), it) } ?: "" }
    // Something else filled it in (a receipt): show that. Not what this box sent a moment ago.
    LaunchedEffect(text) {
        if (text == sent || (text == composed(amount, code) && text.isNotEmpty())) return@LaunchedEffect
        sent = null; val m = Money.parse(text)
        if (m != null) { code = Currency.code(m.first, country) ?: local; amount = if (m.second == Math.rint(m.second)) m.second.toLong().toString() else String.format(java.util.Locale.US, "%.2f", m.second) } else if (text.isEmpty()) amount = ""
    }
    fun push() { val now = composed(amount, code); if (now != text) { sent = now; onText(now) } }
    val large = LocalDensity.current.fontScale >= 1.6f; val sym = Currency.symbol(code); val digits = Currency.digitsOfCode(code)
    val money: @Composable () -> Unit = {
        Row(Modifier.pressable { choosing = true }.quiet(corner(Corner.small)).heightIn(min = 52.dp).padding(horizontal = 12.dp).semantics(mergeDescendants = true) { contentDescription = L("Currency, %@", Currency.name(code)) }, Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            Text(sym, style = scaled(17f, FontWeight.SemiBold, 1.35f), color = Ember.ink)
            // Dirhams have no sign of their own here, and "AED AED" reads as a mistake.
            if (sym != code) Text(code, style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink.copy(alpha = 0.7f), maxLines = 1)
            Icon(sf("chevron.down"), null, Modifier.size(14.dp), tint = Ember.ink.copy(alpha = 0.6f))
        }
    }
    val box: @Composable (Modifier) -> Unit = { m -> Box(m.quiet(corner(Corner.small)).heightIn(min = 52.dp).padding(horizontal = 16.dp), Alignment.CenterStart) {
        NumberField(amount, { amount = CostText.entered(it, amount, digits); push() }, if (digits == 0) "0" else "0.00", Modifier.fillMaxWidth(), TypoStep.Section.style, onFocus = onFocus) } }
    if (large) Column(modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) { money(); box(Modifier.fillMaxWidth()) } else Row(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { money(); box(Modifier.weight(1f)) }
    CurrencyPicker(choosing, { choosing = false }, code, Currency.code(forCountry = country)) { c ->
        code = c; Currency.prefer(c, country); amount = CostText.clean(amount, Currency.digitsOfCode(c)); push(); onCurrency(Currency.written(c, country)) }
}

/** The spot's currency, your recent ones, then every currency, searchable. */
@Composable
fun CurrencyPicker(show: Boolean, onDismiss: () -> Unit, selected: String, local: String?, onPick: (String) -> Unit) = Sheet(show, onDismiss) {
    var q by remember { mutableStateOf("") }; val s = q.trim().lowercase()
    val suggested = remember { (listOfNotNull(local) + Currency.recent + Currency.home).distinct() }
    val matches = if (s.isEmpty()) Currency.all else Currency.all.filter { s in it.lowercase() || s in Currency.name(it).lowercase() || Currency.symbol(it).lowercase() == s }
    @Composable fun row(c: String, note: String? = null) = Column { Row(Modifier.fillMaxWidth().rowPress { Haptics.play(com.adityavaidya.chili.ChiliApp.instance, Feel.Selection); Currency.used(c); onPick(c); onDismiss() }.padding(vertical = 10.dp).semantics { this.selected = c == selected }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(Currency.symbol(c), Modifier.widthIn(min = 44.dp), style = scaled(17f, FontWeight.Bold, 1.35f), color = Ember.ink)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(Currency.name(c), style = Typo.body, color = Ember.ink); Text(if (note == null) c else "$c, $note", style = Typo.caption, color = Ember.ink2) }
        if (c == selected) Icon(sf("checkmark"), null, Modifier.size(20.dp), tint = Ember.link)
    }; Hairline() }
    val head: @Composable (String) -> Unit = { Text(it, Modifier.padding(top = 20.dp, bottom = 4.dp), style = Typo.subheadline, color = Ember.ink2) }
    SheetBar(L("Paid in"))
    SearchField(q, { q = it }, L("Pounds, yen, EUR"), Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp))
    LazyColumn(Modifier.weight(1f).imePadding(), contentPadding = PaddingValues(Theme.margin.dp, 0.dp, Theme.margin.dp, 48.dp)) {
        if (s.isEmpty()) { item { head(L("Suggested")) }; items(suggested, key = { "s$it" }) { row(it, if (it == local) L("Where you ate") else null) } }
        item { head(if (s.isEmpty()) L("All currencies") else L("Results")) }
        if (matches.isEmpty()) item { Text(L("No matches."), style = Typo.secondary, color = Ember.ink2) }
        items(matches, key = { it }) { row(it) }
    }
}

// MARK: - The split

/** Someone at the table. `id`: "me", "u:<friend id>", "n:<name>" or "x:<n>" for someone not named. `stranger`: named, but not one of your friends. */
data class SplitPerson(val id: String, val label: String, val stranger: Boolean = false)

/**
 * How the table's bill is split: evenly, by % or by amount, to the cent. The form holds the shares ([values]) and the names being typed ([names]), so
 * saving mid-word still counts them. [invite]: the visit a link for someone who isn't a friend yet leads to; null when it's just for you.
 */
@Composable
fun BillSplitEditor(
    people: List<SplitPerson>, currency: String, country: String, total: Double?, mode: OutingBill.Mode, values: Map<String, String>, names: Map<String, String>, modifier: Modifier = Modifier,
    problem: String? = null, invite: GuestInvite? = null, onMode: (OutingBill.Mode) -> Unit, onEdit: (String, String) -> Unit, onDone: () -> Unit, onNames: (Map<String, String>) -> Unit,
    onName: (String, String) -> Unit, onAdd: () -> Unit, onSeen: (Boolean) -> Unit = {},
) {
    val feel = rememberFeel(); val large = LocalDensity.current.fontScale >= 1.6f; val scale = LocalDensity.current.fontScale; val view = LocalView.current; val focus = LocalFocusManager.current
    val digits = Currency.digits(currency, country)
    // As wide as the longest share asks for, the same on every line so the figures stay in one column.
    val wide = (84 * scale * minOf(1.75f, maxOf(1f, (people.maxOfOrNull { (values[it.id] ?: "").length } ?: 0) / 8f))).dp
    val even = total?.let { t -> OutingBill(currency, t, OutingBill.Mode.Even, people.map { OutingBill.Part(name = it.label) }).amounts(digits) }
    val commit = { id: String -> names[id]?.let { onName(id, it) } }
    val who: @Composable (SplitPerson, Modifier) -> Unit = { p, m ->
        if (p.id.startsWith("x:")) {
            var had by remember { mutableStateOf(false) }
            PlainField(names[p.id] ?: "", { onNames(names + (p.id to it)) }, L("Add their name"), m.heightIn(min = 44.dp).wrapContentHeight().onFocusChanged { if (had && !it.isFocused) commit(p.id); had = it.isFocused },
                caps = KeyboardCapitalization.Words, correct = false, action = ImeAction.Done, onAction = { commit(p.id); focus.clearFocus() })
        } else Column(m.padding(vertical = if (p.stranger) 8.dp else 0.dp), Arrangement.spacedBy(4.dp)) {
            Text(p.label, style = Typo.body.copy(fontWeight = if (p.id == "me") FontWeight.SemiBold else FontWeight.Normal), color = Ember.ink, maxLines = 1, overflow = TextOverflow.Ellipsis)
            // Someone who isn't a friend yet gets a link.
            if (p.stranger && invite != null) GuestLinkMenu(invite.visitID, p.label, invite.place, onMade = invite.onMade) {
                val go: @Composable () -> Unit = { Text(L("Invite"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.link, maxLines = 1, softWrap = false) }
                Box(Modifier.heightIn(min = 28.dp), Alignment.CenterStart) { FirstThatFits(Modifier, { Row { Text(L("Not in your friends yet") + ", ", style = Typo.footnote, color = Ember.ink2, maxLines = 1, softWrap = false); go() } }, go) }
            }
        }
    }
    val share: @Composable (Int, SplitPerson) -> Unit = { i, p ->
        if (mode == OutingBill.Mode.Even) Text(even?.getOrNull(i)?.let { Money.exact(currency, it, country) } ?: "1/${people.size}", style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink2, maxLines = 1)
        else Row(Modifier.background(Ember.ink.copy(alpha = 0.05f), corner(10f)).heightIn(min = 36.dp).padding(horizontal = 12.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
            if (mode == OutingBill.Mode.Amount) Text(currency, style = Typo.subheadline, color = Ember.ink2, maxLines = 1)
            NumberField(values[p.id] ?: "", { onEdit(p.id, it) }, if (mode == OutingBill.Mode.Amount && digits > 0) "0.00" else "0", if (large) Modifier.weight(1f) else Modifier.width(wide), Typo.body.copy(fontWeight = FontWeight.Medium), TextAlign.End, selects = true,
                label = if (p.id == "me") L("Your share") else L("%@'s share", p.label)) { if (!it) onDone() }
            if (mode == OutingBill.Mode.Percent) Text("%", style = Typo.subheadline, color = Ember.ink2)
        }
    }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        val tabs: @Composable (Modifier) -> Unit = { m -> OutingBill.Mode.entries.forEach { o -> val on = o == mode
            Box(m.heightIn(min = 40.dp).background(if (on) Ember.selectedFill else Ember.ink.copy(alpha = 0.06f), Capsule).pressable(feel = Feel.Selection, shrink = false) { if (!on) onMode(o) }.semantics { selected = on }, Alignment.Center) {
                Text(o.label, style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = if (on) Ember.selectedText else Ember.ink, maxLines = 1) } } }
        if (large) Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { tabs(Modifier.fillMaxWidth()) } else Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { tabs(Modifier.weight(1f)) }
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.small)).animateContentSize(Weight.settle())) {
            people.forEachIndexed { i, p -> key(p.id) { Column {
                if (large) Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp)) { who(p, Modifier.fillMaxWidth()); share(i, p) }
                else Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { who(p, Modifier.weight(1f)); share(i, p) }
                if (i < people.size - 1) Hairline(Modifier.padding(horizontal = 16.dp))
            } } }
            if (people.size < 20) { Hairline(Modifier.padding(horizontal = 16.dp))
                Row(Modifier.fillMaxWidth().rowPress { feel(Feel.Selection); onAdd() }.heightIn(min = 48.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf("plus"), null, Modifier.size(18.dp), tint = Ember.link); Text(L("Add someone"), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.link) } }
        }
        if (mode != OutingBill.Mode.Even) {
            var seen by remember { mutableStateOf(false) }
            DisposableEffect(Unit) { onDispose { onSeen(false) } }
            Row(Modifier.onGloballyPositioned { val b = it.boundsInWindow(); val now = it.size.height > 0 && b.height >= it.size.height * 0.9f && b.bottom <= view.rootView.height; if (now != seen) { seen = now; onSeen(now) } }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                val tint = if (problem == null) Ember.good else Ember.ember
                Icon(sf(if (problem == null) "checkmark.circle.fill" else "exclamationmark.circle.fill"), null, Modifier.size(20.dp), tint = tint)
                Text(problem ?: if (mode == OutingBill.Mode.Amount) L("Comes to %@.", Money.exact(currency, total ?: 0.0, country)) else L("Adds up to 100%"), style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = tint)
            }
        }
    }
}
