package com.adityavaidya.chili.app.money

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.ui.focus.onFocusChanged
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
import com.adityavaidya.chili.app.pro.ProAsk
import com.adityavaidya.chili.app.pro.ProAsking
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.app.friends.*
import android.app.Activity
import android.content.ContextWrapper
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.tasks.await

// Snap the receipt (Receipt.swift): scan it or pick a photo taken earlier, then check it and split it in a sheet. The photo never leaves the phone.

/** Reads one or more photos of the same receipt (long receipts can be scanned in parts, top to bottom). */
suspend fun readReceipt(c: Context, pictures: List<Uri>): ReceiptRead = withContext(Dispatchers.Default) {
    val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS); val pages = mutableListOf<List<ReceiptReader.Piece>>()
    try {
        for (p in pictures) {
            val image = quiet { InputImage.fromFilePath(c, p) } ?: continue
            // Upright, whichever way the phone was held.
            val turned = image.rotationDegrees % 180 != 0; val wide = (if (turned) image.height else image.width).coerceAtLeast(1).toDouble(); val tall = (if (turned) image.width else image.height).coerceAtLeast(1).toDouble()
            val found = quiet { reader.process(image).await() }?.textBlocks?.flatMap { it.lines } ?: continue
            // A reader that says nothing about how sure it is says 0 to every line.
            val rated = found.any { it.confidence > 0f }
            pages += found.mapNotNull { l -> val k = l.cornerPoints ?: return@mapNotNull null; if (k.size < 4) return@mapNotNull null
                // Top left, top right, bottom right, bottom left; measured from the bottom, as the rules have it.
                val y = k.map { 1 - it.y / tall }; val run = (k[2].x - k[3].x) / wide
                ReceiptReader.Piece((k.minOf { it.x } + k.maxOf { it.x }) / 2.0 / wide, y.sum() / 4, y[0] - y[3], run, if (run > 0.02) (y[2] - y[3]) / run else 0.0, l.text, if (rated) l.confidence else 1f) }
        }
    } finally { reader.close() }
    val lines = ReceiptReader.lined(pages)
    if (lines.isEmpty()) ReceiptRead() else ReceiptReader.parse(lines)
}

/** Google's paper scanner: finds the edges and flattens it, on the phone. Null: this phone hasn't got it. */
@Composable
fun rememberPaperScanner(most: Int = 4, onScan: (List<Uri>) -> Unit, onMissing: () -> Unit): () -> Unit {
    val c = LocalContext.current
    val go = rememberLauncherForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r -> onScan(GmsDocumentScanningResult.fromActivityResultIntent(r.data)?.pages?.map { it.imageUri } ?: emptyList()) }
    return {
        var at: Context? = c; while (at is ContextWrapper && at !is Activity) at = at.baseContext
        val activity = at as? Activity
        if (activity == null) onMissing() else GmsDocumentScanning.getClient(GmsDocumentScannerOptions.Builder().setGalleryImportAllowed(false).setPageLimit(most)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_JPEG).setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL).build()).getStartScanIntent(activity)
            .addOnSuccessListener { go.launch(IntentSenderRequest.Builder(it).build()) }.addOnFailureListener { onMissing() }
    }
}

/** What's typed on the bill. */
private class ReceiptDraft(val read: ReceiptRead) {
    var items by mutableStateOf(read.items); var charges by mutableStateOf(read.charges); var totalText by mutableStateOf(read.total?.let(ReceiptReader::plain) ?: "")
    var step by mutableIntStateOf(0); var pickMine by mutableStateOf(false); var mine by mutableStateOf(setOf<String>())
    var adding by mutableStateOf(false); var addingCharge by mutableStateOf(false)
    var newName by mutableStateOf(""); var newPrice by mutableStateOf(""); var newDiscount by mutableStateOf(false)
    val changed get() = items != read.items || charges != read.charges || totalText != (read.total?.let(ReceiptReader::plain) ?: "") || newName.isNotEmpty()
    fun newRow(price: Double? = null) { newName = ""; newPrice = price?.let(ReceiptReader::plain) ?: ""; newDiscount = false }
}

/** "Snap the receipt" on the log form. `people`: everyone at the table, you included (1 when it's just your bill). `onDone` fills the form in, and says how many dishes were new there. */
@Composable
fun ReceiptButton(country: String, people: Int, shared: Boolean, modifier: Modifier = Modifier, tint: Color = Ember.ember, onDone: (ReceiptResult) -> Int) {
    val keys = LocalSoftwareKeyboardController.current; val hold = LocalFocusManager.current; val c = LocalContext.current; val scope = rememberCoroutineScope()
    var choosing by remember { mutableStateOf(false) }; var reading by remember { mutableStateOf(false) }; var failed by remember { mutableStateOf(false) }
    var draft by remember { mutableStateOf<ReceiptDraft?>(null) }; var ask by remember { mutableStateOf<ProAsk?>(null) }; // Another split, another share: "100.00 USD for you" stayed when 50 of it was yours.
    var result by remember(shared, people) { mutableStateOf<String?>(null) }
    fun read(p: List<Uri>) {
        if (p.isEmpty()) return
        reading = true
        scope.launch {
            val got = readReceipt(c, p)
            // Most bills don't print their currency, and "Rs" is four of them: the spot's country says.
            val r = got.copy(currency = Currency.printed(got.currency, country)); reading = false
            if (r.unreadable) failed = true else { ProGate.scanned(); draft = ReceiptDraft(r) }
        }
    }
    // Long receipt photographed in parts? Pick up to four, top to bottom.
    val photos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(4)) { read(it.take(4)) }
    val pick = { photos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }
    val scan = rememberPaperScanner(onScan = ::read, onMissing = { pick() })
    fun snap() {
        if (!AppConfig.demo) { choosing = true; return }
        ProGate.scanned()
        draft = ReceiptDraft(if (DemoSpots.singapore) ReceiptRead(listOf(ReceiptItem("Crab spaghettini", 38.0), ReceiptItem("Burrata", 26.0), ReceiptItem("Negroni", 24.0, true), ReceiptItem("Tiramisu", 16.0)), 124.70, "S$", 104.0,
            listOf(ReceiptItem("Service charge 10%", 10.40), ReceiptItem("GST 9%", 10.30)))
        else ReceiptRead(listOf(ReceiptItem("Cacio e pepe", 28.0), ReceiptItem("Burrata", 22.0), ReceiptItem("Negroni", 18.0, true), ReceiptItem("Tiramisu", 14.0)), 89.28, "$", 82.0, listOf(ReceiptItem("Sales tax 8.875%", 7.28))))
    }
    val type = { draft = ReceiptDraft(ReceiptRead.typed(country)) }
    // Typing a dish when you reach for the bill: the keyboard came back up over it afterwards.
    Row(modifier.pressable(enabled = !reading) { hold.clearFocus(); keys?.hide(); if (ProGate.canScan()) snap() else ask = ProAsk.receipt }.fillMaxWidth().emberSurface(corner(Corner.tile)).padding(12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Box(Modifier.size(40.dp).quiet(CircleShape), Alignment.Center) { Icon(sf("doc.text.viewfinder"), null, Modifier.size(24.dp), tint = tint) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(if (reading) L("Reading it…") else L("Snap the receipt"), style = Typo.headline, color = Ember.ink); Text(result ?: L("Scan it, or pick a photo you took earlier."), style = Typo.secondary, color = Ember.ink2) }
        if (reading) Spinner()
    }
    Choice(choosing, { choosing = false }, L("Add the receipt"), L("Scanning flattens it best. A photo you took earlier, or a screenshot, works too."),
        listOf(DialogButton(L("Scan it now")) { scan() }, DialogButton(L("Choose from Photos")) { pick() }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
    Choice(failed, { failed = false }, L("We couldn't read that one"), L("Lay the receipt flat, turn the flash off and fill the frame."),
        listOf(DialogButton(L("Try again")) { choosing = true }, DialogButton(L("Just enter the total")) { type() }, DialogButton(L("Cancel"), ButtonKind.Cancel)))
    val d = draft; var last by remember { mutableStateOf(d) }; if (d != null) last = d
    Sheet(d != null, { draft = null }, hold = d != null && (d.changed || !d.read.typed)) { last?.let { box -> ReceiptSheet(box, people, shared, tint) { res ->
        draft = null; Haptics.verdictSaved(c)
        val added = onDone(res)
        result = if (added == 0) L("Added %@ for you.", Money.exact(res.currency, res.yourCost)) else L("Added %lld items, %@ for you.", added, Money.exact(res.currency, res.yourCost))
    } } }
    ProAsking(ask, { ask = null }, { type() }) { snap() }
}

private sealed interface Check { object Good : Check; object None : Check; class Short(val have: Double, val want: Double) : Check; class Over(val have: Double, val want: Double) : Check }

/** The receipt, checked: every item and price, a way to add what it missed, the total, then (for a shared bill) split evenly or pick what you had. */
@Composable
private fun ColumnScope.ReceiptSheet(d: ReceiptDraft, people: Int, shared: Boolean, tint: Color, onSave: (ReceiptResult) -> Unit) {
    val close = LocalDismiss.current; val read = d.read; val cur = read.currency; var leaving by remember { mutableStateOf(false) }
    val food = d.items.sumOf { it.price }; val rest = d.charges.sumOf { it.price }; val total = Money.number(d.totalText.trim())
    // What's still unexplained between the lines and the total (charges the receipt didn't print, or we missed).
    val leftover = maxOf(0.0, (total ?: 0.0) - food - rest); val bill = if (total != null && total > 0) total else food + rest
    // Tax, service and discounts, spread over items in proportion, so picked items carry their fair share of each.
    val share = if (d.pickMine) d.items.sumOf { i -> i.each * i.units.count { it in d.mine } } * (if (bill > 0 && food > 0) bill / food else 1.0) else bill / maxOf(1, people)
    val unsure = d.items.count { it.unsure }
    // The receipt checking itself. Items should match the printed subtotal; without one, they can't be more than the total.
    val check: Check = run {
        if (d.items.isEmpty()) return@run Check.None
        val sub = read.subtotal
        if (sub != null && kotlin.math.abs(food - sub) >= 0.05) return@run if (food < sub) Check.Short(food, sub) else Check.Over(food, sub)
        // With the charges listed, food plus charges should land on the total to the cent.
        if (total != null && d.charges.isNotEmpty()) { val s = food + rest; return@run if (kotlin.math.abs(s - total) < 0.05) Check.Good else if (s < total) Check.Short(s, total) else Check.Over(s, total) }
        if (sub != null) return@run Check.Good
        // Tax and service rarely add more than about 30%; a bigger gap usually means a line was missed.
        if (total != null) if (food > total + 0.05) Check.Over(food, total) else if (food < total / 1.32) Check.Short(food, total) else Check.Good else Check.None
    }
    val leave = { if (d.step == 1) d.step = 0 else if (d.changed) leaving = true else close() }
    androidx.activity.compose.BackHandler { leave() }
    Box(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 16.dp)) {
        Box(Modifier.align(Alignment.CenterStart).heightIn(min = 44.dp).pressable(action = leave).padding(horizontal = 4.dp), Alignment.Center) { Text(if (d.step == 1) L("Back") else L("Cancel"), style = Typo.body, color = Ember.link) }
        Text(if (d.step == 1) L("Your share") else if (read.typed) L("The bill") else L("Your receipt"), Modifier.align(Alignment.Center).semantics { heading() }, style = Typo.headline, color = Ember.ink)
    }
    val head: @Composable (String) -> Unit = { Text(it, Modifier.padding(start = 16.dp, top = 24.dp, bottom = 8.dp), style = Typo.subheadline, color = Ember.ink2) }
    val foot: @Composable (String, Color) -> Unit = { t, k -> Text(t, Modifier.padding(horizontal = 16.dp, vertical = 8.dp), style = Typo.footnote, color = k) }
    val card = Modifier.fillMaxWidth().clip(corner(Corner.small)).background(Theme.card)
    val line: @Composable (String, Double) -> Unit = { t, v -> Row(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) { Text(t, Modifier.weight(1f), style = Typo.body, color = Ember.ink); Text(Money.exact(cur, v), style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink) }; Hairline(Modifier.padding(start = 16.dp)) }
    val add = { d.newRow(); d.adding = true }
    @Composable fun entry(it: ReceiptItem, hint: String, charge: Boolean, set: (ReceiptItem) -> Unit, drop: () -> Unit) = Column {
        SwipeRow("receipt-" + it.id, listOf(SwipeAction.delete(run = drop))) {
            Column(Modifier.fillMaxWidth().background(Theme.card).background(if (it.unsure) Theme.amber.copy(alpha = 0.14f) else Color.Transparent).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(4.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                    PlainField(it.name, { n -> set(it.copy(name = n, unsure = it.unsure && charge)) }, hint, Modifier.weight(1f)); PriceField(it, cur) { v -> set(it.copy(price = v, unsure = false)) }
                }
                if (it.qty > 1) Text("${it.qty} × ${Money.exact(cur, it.each)}", style = Typo.caption.copy(fontFeatureSettings = "tnum"), color = Ember.ink2)
                if (it.unsure && !charge) Text(L("Hard to read. Check the name and price."), style = Typo.caption, color = Theme.amberText)
            }
        }
        Hairline(Modifier.padding(start = 16.dp))
    }
    @Composable fun button(icon: String, t: String, bold: Boolean, go: () -> Unit) = Row(Modifier.fillMaxWidth().rowPress(action = go).heightIn(min = 48.dp).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf(icon), null, Modifier.size(22.dp), tint = tint); Text(t, style = if (bold) Typo.headline else Typo.secondary, color = tint) }

    // The keyboard is up: Save steps aside then, or it covers the very number being typed, and the total stays in sight.
    val typing = WindowInsets.ime.getBottom(LocalDensity.current) > 0; var onTotal by remember { mutableStateOf(false) }; val sight = remember { androidx.compose.foundation.relocation.BringIntoViewRequester() }
    LaunchedEffect(onTotal, typing) { if (onTotal) { delay(350); sight.bringIntoView() } }
    LaunchedEffect(leftover > 0.01) { if (onTotal) { delay(100); sight.bringIntoView() } }
    Column(Modifier.weight(1f).imePadding().verticalScroll(rememberScrollState()).padding(horizontal = 16.dp).padding(bottom = 24.dp)) {
        if (d.step == 0) {
            val note: @Composable (String, String, Color) -> Unit = { icon, t, k -> Row(card.padding(16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Icon(sf(icon), null, Modifier.size(20.dp), tint = k); Text(t, style = Typo.secondary, color = k) } }
            val wrong: @Composable (String, String, Boolean) -> Unit = { t, s, fix -> Column(card.padding(16.dp), Arrangement.spacedBy(8.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) { Icon(sf("exclamationmark.triangle.fill"), null, Modifier.size(20.dp), tint = Theme.amberText); Text(t, style = Typo.headline, color = Theme.amberText) }
                Text(s, style = Typo.secondary, color = Ember.ink2); if (fix) Text(L("Add what's missing"), Modifier.pressable(action = add).padding(vertical = 4.dp), style = Typo.headline, color = tint) } }
            when {
                check is Check.Good && unsure == 0 -> note("checkmark.seal.fill", L("The receipt adds up."), Theme.green)
                check is Check.Short -> wrong(L("Something's missing"), L("The lines add up to %@, the receipt says %@. A line may be bent out of view or faded.", Money.exact(cur, check.have), Money.exact(cur, check.want)), true)
                check is Check.Over -> wrong(L("Doesn't add up"), 
                    // Points at highlighted lines only when there are some.
                    if ((d.items + d.charges).any { it.unsure }) L("The lines come to %@, more than the %@ printed. A price was probably misread. Check the highlighted ones.", Money.exact(cur, check.have), Money.exact(cur, check.want))
                    else L("The lines come to %@, more than the total of %@. Check the prices and the total.", Money.exact(cur, check.have), Money.exact(cur, check.want)), false)
                unsure > 0 -> note("eye.fill", L("%lld lines were hard to read. Give them a quick look.", unsure), Theme.amberText)
                d.items.isEmpty() -> Text(L("Type the total below, and add items if you want them in your stats."), card.padding(16.dp), style = Typo.secondary, color = Ember.ink2)
            }
            head(if (read.typed) L("What you had") else L("What's on the receipt"))
            Column(card) {
                d.items.forEach { i -> key(i.id) { entry(i, L("Item"), false, { n -> d.items = d.items.map { if (it.id == n.id) n else it } }) { d.items = d.items.filter { it.id != i.id } } } }
                button("plus.circle.fill", if (read.typed) L("Add a dish or a drink") else L("Missed anything? Add it"), true, add)
            }
            if (d.items.isNotEmpty()) foot(L("Swipe left to remove a line. Tap a name or price to fix it."), Ember.ink2)
            if (d.charges.isNotEmpty() || leftover > 0.01) {
                head(L("Service, tax and the rest"))
                Column(card) {
                    d.charges.forEach { i -> key(i.id) { entry(i, L("Charge"), true, { n -> d.charges = d.charges.map { if (it.id == n.id) n else it } }) { d.charges = d.charges.filter { it.id != i.id } } } }
                    button("plus.circle", L("Add service, tax or a discount"), false) { d.newRow(leftover.takeIf { it > 0.01 }); d.addingCharge = true }
                }
                foot(L("Each charge on its own, as the receipt prints it. Discounts count as minus."), Ember.ink2)
            }
            Column(Modifier.padding(top = 24.dp).then(card)) {
                line(L("Food and drinks"), food)
                if (d.charges.isNotEmpty()) line(L("Service, tax and the rest"), rest)
                if (leftover > 0.01 && d.items.isNotEmpty()) line(if (d.charges.isEmpty() && read.subtotal != read.total) L("Tax and service (not listed)") else L("Not listed"), leftover)
                Row(Modifier.bringIntoViewRequester(sight).onFocusChanged { onTotal = it.hasFocus }.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Text(L("Total"), Modifier.weight(1f), style = Typo.headline, color = Ember.ink); if (!Money.after(cur)) Text(cur, style = Typo.body, color = Ember.ink2)
                    // To the cent, like every amount: "286.001" was taken as typed. "¥" could be yuan.
                    NumberField(d.totalText, { d.totalText = CostText.entered(it, d.totalText, if (cur == "¥") 2 else Currency.digits(cur)) }, "0.00", Modifier.width(IntrinsicSize.Min).widthIn(min = 72.dp), Typo.headline, TextAlign.End, label = L("Total"))
                    if (Money.after(cur)) Text(cur, style = Typo.body, color = Ember.ink2)
                }
            }
            if (read.total == null && !read.typed) foot(L("Couldn't read the total. Check the bottom of the receipt and type it in."), Theme.amberText)
        } else {
            head(L("How do you want to split it?"))
            val choice: @Composable (String, String, Boolean, () -> Unit) -> Unit = { t, s, on, go -> Row(Modifier.fillMaxWidth().rowPress(action = go).padding(16.dp).semantics(mergeDescendants = true) { selected = on }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Icon(sf(if (on) "largecircle.fill.circle" else "circle"), null, Modifier.size(24.dp), tint = if (on) tint else Ember.ink3); Column(verticalArrangement = Arrangement.spacedBy(4.dp)) { Text(t, style = Typo.headline, color = Ember.ink); Text(s, style = Typo.secondary, color = Ember.ink2) } } }
            Column(card) {
                choice(L("Split it evenly"), L("%@ between %lld: %@ each", Money.exact(cur, bill), people, Money.exact(cur, bill / maxOf(1, people))), !d.pickMine) { d.pickMine = false }; Hairline(Modifier.padding(start = 16.dp))
                choice(L("Pick what I had"), L("Service, tax and the rest shared out in proportion"), d.pickMine) { d.pickMine = true }
            }
            if (d.pickMine) { head(L("Tap what you had")); Column(card) { /* Two steaks are two rows: one each. */ val units = d.items.flatMap { i -> i.units.map { it to i } }; units.forEachIndexed { i, (id, it) -> val on = id in d.mine
                Row(Modifier.fillMaxWidth().rowPress { d.mine = if (on) d.mine - id else d.mine + id }.heightIn(min = 48.dp).padding(horizontal = 16.dp).semantics(mergeDescendants = true) { selected = on }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                    Icon(sf(if (on) "checkmark.circle.fill" else "circle"), null, Modifier.size(24.dp), tint = if (on) tint else Ember.ink3); Text(it.name, Modifier.weight(1f), style = Typo.body, color = Ember.ink); Text(Money.exact(cur, it.each), style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink2) }
                if (i < units.size - 1) Hairline(Modifier.padding(start = 16.dp))
            } } }
            // Your share, big: the number the whole sheet is for.
            Column(Modifier.padding(top = 24.dp).then(card).padding(horizontal = 16.dp, vertical = 20.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) { Text(L("Your share"), style = Typo.subheadline, color = Ember.ink2); FitText(Money.exact(cur, share), TypoStep.Hero.style, color = Ember.ember, minScale = 0.5f) }
        }
    }
    if (!typing) Box(Modifier.bottomGround().padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding()) {
        val next = shared && d.step == 0
        EmberButton(if (next) L("Next: your share") else L("Save"), enabled = !((d.items.isEmpty() && total == null) || (d.step == 1 && d.pickMine && d.mine.isEmpty()))) {
            if (next) d.step = 1 else onSave(ReceiptResult(d.items.mapNotNull { i -> val n = if (shared && d.pickMine) i.units.count { it in d.mine } else i.qty; if (n > 0) OrderItem(i.name, n) else null }, if (shared) share else bill, if (shared) bill else null, cur))
        }
    }
    Sheet(d.adding, { d.adding = false }, Detent.Snug) { AddReceiptItem(d, cur, false) { d.items = d.items + it } }
    Sheet(d.addingCharge, { d.addingCharge = false }, Detent.Snug) { AddReceiptItem(d, cur, true) { d.charges = d.charges + it } }
    Choice(leaving, { leaving = false }, L("Discard your changes?"), null, listOf(DialogButton(L("Discard changes"), ButtonKind.Destructive) { close() }, DialogButton(L("Keep editing"), ButtonKind.Cancel)))
}

/** A price you can tap to fix. */
@Composable
private fun PriceField(item: ReceiptItem, currency: String, set: (Double) -> Unit) {
    var text by remember(item.id) { mutableStateOf(ReceiptReader.plain(item.price)) }
    Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
        if (currency.isNotEmpty() && !Money.after(currency)) Text(currency, style = Typo.body, color = Ember.ink2)
        NumberField(text, { t -> text = t; Money.number(t.trim())?.let { if (kotlin.math.abs(it - item.price) > 0.001) set(it) } }, "0.00", Modifier.width(IntrinsicSize.Min).widthIn(min = 72.dp), align = TextAlign.End, label = L("Price"))
        if (Money.after(currency)) Text(currency, style = Typo.body, color = Ember.ink2)
    }
}

/** "What did we miss?": one item (or one charge: service, tax, tip, discount), its price, save. */
@Composable
private fun AddReceiptItem(d: ReceiptDraft, currency: String, charge: Boolean, onSave: (ReceiptItem) -> Unit) {
    val close = LocalDismiss.current; val focus = remember { androidx.compose.ui.focus.FocusRequester() }; val amount = Money.number(d.newPrice.trim()); val name = d.newName.trim()
    LaunchedEffect(Unit) { runCatching { focus.requestFocus() } }
    SnugColumn(Modifier.padding(Theme.margin.dp)) { Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
        Text(if (charge) L("Add a charge") else L("Add an item"), style = TypoStep.Section.style, color = Ember.ink)
        if (charge) Row(Modifier.horizontalScroll(rememberScrollState()), Arrangement.spacedBy(8.dp)) { listOf("Service charge", "GST", "VAT", "Tax", "Tip", "Discount").forEach { p -> val on = d.newName == loc(p)
            Text(loc(p), Modifier.pressable { d.newName = loc(p); d.newDiscount = p == "Discount" }.background(if (on) Ember.selectedFill else Ember.solidGlass, Capsule).padding(horizontal = 12.dp, vertical = 8.dp), style = Typo.secondary, color = if (on) Ember.selectedText else Ember.ink) } }
        BoxField(d.newName, { d.newName = it }, if (charge) L("Service charge 10%") else L("What was it?"), focus = focus)
        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).quiet(corner(Corner.small)).padding(horizontal = 16.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(currency.ifEmpty { L("Price") }, style = Typo.body, color = Ember.ink2); NumberField(d.newPrice, { d.newPrice = it }, "0.00", Modifier.weight(1f), label = L("Price")) }
        if (charge) ToggleRow(L("Takes money off (a discount)"), d.newDiscount) { d.newDiscount = it }
        EmberButton(L("Save"), enabled = name.isNotEmpty() && amount != null) { val v = kotlin.math.abs(amount ?: 0.0); onSave(ReceiptItem(name, if (charge && d.newDiscount) -v else v)); d.newRow(); close() }
    } }
}
