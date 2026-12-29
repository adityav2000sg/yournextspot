package com.adityavaidya.chili.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.provider.ContactsContract
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.horizontalScroll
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
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.outlined.AddPhotoAlternate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.SelectableDates
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.Nav
import com.adityavaidya.chili.data.Experience
import com.adityavaidya.chili.data.LogResult
import com.adityavaidya.chili.data.Outlet
import com.adityavaidya.chili.data.PlaceDto
import com.adityavaidya.chili.data.Store
import com.adityavaidya.chili.data.Verdict
import com.adityavaidya.chili.data.VisitDto
import com.adityavaidya.chili.data.cityKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale
import java.util.UUID

/** The words offered on the log screen: occasions for every kind of spot; the rest follow the score. */
object VibeWords {
    val occasionWords = listOf("Date night", "With friends", "With family", "Solo", "Work", "Celebration")
    val oldOccasions = setOf("Work meal")
    val praise = setOf("Hidden gem", "Worth the wait", "Great service", "Great value", "Great coffee", "Good food", "Splurge")
    fun gripes(e: Experience) = when (e) {
        Experience.Restaurant -> listOf("Overpriced", "Overhyped", "Slow service", "Small portions", "Bland", "Too loud", "Not worth the wait")
        Experience.Coffee -> listOf("Weak coffee", "Overpriced", "Slow", "Too crowded", "Nowhere to sit")
        Experience.Bar -> listOf("Weak drinks", "Overpriced", "Too loud", "Too crowded", "Slow service")
    }
    fun low(r: Verdict) = r == Verdict.Meh || r == Verdict.Never
    fun vibes(e: Experience, r: Verdict): List<String> {
        val occ = occasionWords.toSet() + oldOccasions
        val neutral = e.vibes.filter { it !in occ && it !in praise }
        val good = e.vibes.filter { it in praise }
        return when (r) {
            Verdict.Meh, Verdict.Never -> gripes(e) + neutral
            Verdict.Solid -> good.filter { it in setOf("Great value", "Good food", "Great coffee", "Great service") } + neutral + listOf("Overpriced", if (e == Experience.Coffee) "Slow" else "Slow service")
            else -> good + neutral
        }
    }
    fun isOccasion(v: String) = v in occasionWords || v in oldOccasions
}

/** A typed amount: its symbol (or code) and number. */
object Money {
    fun parse(s: String): Pair<String, Double>? {
        val m = Regex("([0-9]+(?:[.,][0-9]{1,2})?)").find(s.replace(",", "")) ?: return null
        val v = m.value.replace(",", ".").toDoubleOrNull() ?: return null
        val sym = s.substring(0, s.indexOf(m.value.take(1)).coerceAtLeast(0)).trim()
        return sym to v
    }
    fun format(sym: String, v: Double): String = sym + (if (v % 1.0 == 0.0) v.toLong().toString() else String.format(Locale.US, "%.2f", v))
}

/** Photos you add are kept on this phone, shrunk to at most 2048px. */
object Photos {
    fun dir(c: android.content.Context) = File(c.filesDir, "photos").apply { mkdirs() }
    fun file(c: android.content.Context, name: String) = File(dir(c), name)
    fun save(c: android.content.Context, uri: Uri): String? = runCatching {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / sample > 2048) sample *= 2
        val bmp = c.contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } ?: return null
        val name = UUID.randomUUID().toString().lowercase() + ".jpg"
        file(c, name).outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 85, it) }
        name
    }.getOrNull()
}

/**
 * Log it (the iPhone's LogVisitView): who came, the heat slider, Better or worse, when, what it was, the vibe, the
 * bill, what you had, photos and notes. Saving plays the celebration.
 */
@OptIn(ExperimentalLayoutApi::class, ExperimentalMaterial3Api::class)
@Composable
fun LogVisitScreen(nav: Nav, place: PlaceDto, editing: VisitDto?) {
    val store = ChiliApp.store
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val friends by store.friends.collectAsState()
    val me by store.me.collectAsState()

    var kind by remember { mutableStateOf(editing?.place?.kind ?: place.kind) }
    val spot = if (kind == place.kind) place else place.copy(experience = kind.key, cuisine = if (place.cuisine == place.kind.single) kind.single else place.cuisine)
    var day by remember { mutableStateOf(editing?.date ?: LocalDate.now()) }
    var rating by remember { mutableStateOf(editing?.rating ?: Verdict.GoBack) }
    var rank by remember { mutableStateOf(editing?.let { e -> store.ranked(e.place.kind).indexOfFirst { Outlet.same(it, e.place) }.takeIf { it >= 0 } }) }
    var moment by remember { mutableStateOf(editing?.moment ?: kind.defaultMoment) }
    var momentTouched by remember { mutableStateOf(editing != null) }
    val vibes = remember { mutableStateListOf<String>().apply { addAll(editing?.vibes ?: emptyList()) } }
    var order by remember { mutableStateOf(editing?.order ?: "") }
    var cost by remember { mutableStateOf(editing?.answers?.get("costTable") ?: editing?.cost ?: "") }
    var note by remember { mutableStateOf(editing?.note ?: "") }
    val with = remember { mutableStateListOf<String>().apply { addAll(editing?.withNames ?: emptyList()) } }
    val photos = remember { mutableStateListOf<String>().apply { addAll(editing?.photoFiles ?: emptyList()) } }
    var costIsTable by remember { mutableStateOf(editing?.answers?.containsKey("costTable") == true) }
    var tableSize by remember { mutableIntStateOf(maxOf(2, (editing?.withNames?.size ?: 0) + 1)) }
    var pickingDate by remember { mutableStateOf(false) }
    var choosingKind by remember { mutableStateOf(false) }
    var naming by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    var confirmDiscard by remember { mutableStateOf(false) }
    var saved by remember { mutableStateOf<Pair<VisitDto, LogResult>?>(null) }
    val tint = kind.tint
    val people = if (costIsTable) maxOf(tableSize, with.size + 1) else 1
    val start = remember { listOf(day, rating, moment, order, cost, note).hashCode() }
    val changed = listOf(day, rating, moment, order, cost, note).hashCode() != start || vibes.size != (editing?.vibes?.size ?: 0) || with.size != (editing?.withNames?.size ?: 0)

    val pickContact = rememberLauncherForActivityResult(ActivityResultContracts.PickContact()) { uri ->
        if (uri != null) {
            val name = runCatching {
                context.contentResolver.query(uri, arrayOf(ContactsContract.Contacts.DISPLAY_NAME), null, null, null)?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
            }.getOrNull()
            if (!name.isNullOrBlank() && name !in with) with.add(name)
        }
    }
    val pickPhotos = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(10)) { uris ->
        scope.launch {
            val room = 10 - photos.size
            val names = withContext(Dispatchers.IO) { uris.take(room).mapNotNull { Photos.save(context, it) } }
            photos.addAll(names)
        }
    }

    fun save() {
        val a = HashMap<String, String>()
        editing?.answers?.forEach { (k, v) -> if (k !in setOf("order", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage")) a[k] = v }
        if (order.isNotBlank()) a["order"] = order.trim()
        if (cost.isNotBlank()) {
            val m = Money.parse(cost)
            if (costIsTable && m != null) { a["costTable"] = cost.trim(); a["cost"] = Money.format(m.first, m.second / people) } else a["cost"] = cost.trim()
        }
        val v = VisitDto(
            id = editing?.id, clientKey = editing?.clientKey ?: Store.newKey(), place = spot, visitDate = Store.isoDay(day), verdict = rating.value,
            rank = rank?.plus(1), moment = moment, vibes = vibes.sorted(), answers = a, withNames = with.toList(),
            note = note.trim().ifEmpty { null }, photoFiles = photos.toList(),
        )
        val r = store.log(v, rank)
        if (editing == null && day == LocalDate.now() && store.cityId.value != spot.cityKey) store.setCity(spot.cityKey)
        if (editing != null) { store.banner.value = "Updated ${spot.name}."; nav.pop() } else saved = v to r
    }

    saved?.let { (v, r) ->
        MomentScreen(v, rank?.plus(1), r) { nav.pop() }
        return
    }

    BackHandler { if (changed) confirmDiscard = true else nav.pop() }

    Box(Modifier.fillMaxSize().background(E.char)) {
        Column(Modifier.fillMaxSize().statusBarsPadding().imePadding()) {
            // The bar: Cancel on glass, the title in the middle.
            Box(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp), contentAlignment = Alignment.Center) {
                Box(Modifier.align(Alignment.CenterStart).height(40.dp).press({ if (changed) confirmDiscard = true else nav.pop() }).glass(CircleShape, shadow = false).padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    Text("Cancel", style = Typo.body, color = E.primaryText)
                }
                Text(if (editing != null) "Edit visit" else "How'd it go?", style = Typo.headline, color = E.ink)
            }
            Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(top = 8.dp, bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(28.dp)) {
                // The place, and its kind (Apple files some tea shops as restaurants).
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    PlaceThumb(spot, Modifier.size(56.dp), corner = 14.dp)
                    Column(verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        Text(spot.name, style = display(24f), color = E.ink)
                        Text(spot.subtitle, style = Typo.subheadline, color = E.ink2)
                        Text("${kind.single} · change", style = Typo.subheadlineBold, color = E.primaryText, modifier = Modifier.heightIn(min = 30.dp).padding(top = 4.dp).press({ choosingKind = true }, scale = 1f))
                    }
                }
                FormField("Who came along?") {
                    Row(Modifier.horizontalScroll(rememberScrollState()).padding(vertical = 4.dp), horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
                        friends.friends.forEach { f ->
                            val on = f.name in with
                            Face(f.name, f.id, on) { if (on) with.remove(f.name) else with.add(f.name) }
                        }
                        with.filter { n -> friends.friends.none { it.name == n } }.forEach { n -> Face(n, "contact-$n", true) { with.remove(n) } }
                        Column(Modifier.width(62.dp).press({ runCatching { pickContact.launch(null) }.onFailure { naming = true } }), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            Box(Modifier.size(52.dp).clip(CircleShape).background(tint.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                                Icon(Icons.Filled.Add, "Add", tint = tint, modifier = Modifier.size(22.dp))
                            }
                            Text("Add", style = Typo.footnote, color = E.ink2)
                        }
                    }
                    val strangers = with.filter { n -> friends.friends.none { it.name == n } }
                    if (strangers.isNotEmpty() && me?.inviteUrl != null) {
                        val who = if (strangers.size == 1) "Invite ${strangers[0].split(" ").first()} to Chili" else "Invite them to Chili"
                        Text(who, style = Typo.sys(15f, FontWeight.SemiBold), color = tint, modifier = Modifier.press({ shareInvite(context, me?.inviteUrl) }, scale = 1f))
                    }
                }
                // The score, then where it lands in your ranking.
                Column(verticalArrangement = Arrangement.spacedBy(20.dp)) {
                    RatingSlider(rating, { r ->
                        rating = r
                        val fits = VibeWords.vibes(kind, r).toSet()
                        vibes.removeAll { !VibeWords.isOccasion(it) && it !in fits }
                    })
                    Column(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(20.dp)).padding(18.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        RankCompare(spot, rank) { rank = it }
                        Text("Not the same kind of place?", style = Typo.sys(13f, FontWeight.SemiBold), color = E.primaryText, modifier = Modifier.heightIn(min = 32.dp).padding(top = 6.dp).press({ choosingKind = true }, scale = 1f))
                    }
                }
                FormField("When'd you go?") {
                    Row(
                        Modifier.fillMaxWidth().press({ pickingDate = !pickingDate }).emberSurface(RoundedCornerShape(16.dp)).padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(tint.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                            Icon(Icons.Filled.CalendarMonth, null, tint = tint, modifier = Modifier.size(19.dp))
                        }
                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(1.dp)) {
                            Text(dayWord(day), style = Typo.footnote, color = E.ink2)
                            Text(day.format(DateTimeFormatter.ofPattern("EEEE d MMMM", Locale.getDefault())), style = Typo.headline, color = E.ink)
                        }
                        Icon(Icons.Filled.KeyboardArrowDown, null, tint = E.ink2, modifier = Modifier.size(20.dp))
                    }
                    AnimatedVisibility(pickingDate) {
                        val state = rememberDatePickerState(
                            initialSelectedDateMillis = day.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli(),
                            selectableDates = object : SelectableDates { override fun isSelectableDate(utcTimeMillis: Long) = utcTimeMillis <= System.currentTimeMillis() },
                        )
                        LaunchedEffect(state.selectedDateMillis) {
                            val ms = state.selectedDateMillis ?: return@LaunchedEffect
                            val d = Instant.ofEpochMilli(ms).atZone(ZoneOffset.UTC).toLocalDate()
                            if (d != day) {
                                day = d
                                if (!momentTouched) moment = kind.momentAt(java.time.LocalTime.now().hour)
                                pickingDate = false
                            }
                        }
                        DatePicker(
                            state, Modifier.emberSurface(RoundedCornerShape(16.dp)), title = null, headline = null, showModeToggle = false,
                            colors = DatePickerDefaults.colors(containerColor = Color.Transparent, selectedDayContainerColor = tint, todayDateBorderColor = tint, todayContentColor = tint),
                        )
                    }
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        kind.moments.forEach { m -> Chip(m, moment == m) { momentTouched = true; moment = m } }
                    }
                }
                FormField("What was it?") {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        (VibeWords.occasionWords + vibes.filter { it in VibeWords.oldOccasions }).forEach { v -> Chip(v, v in vibes) { if (v in vibes) vibes.remove(v) else vibes.add(v) } }
                    }
                }
                FormField(if (VibeWords.low(rating)) "What let it down?" else "The vibe") {
                    val offered = VibeWords.vibes(kind, rating)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        (offered + vibes.filter { !VibeWords.isOccasion(it) && it !in offered }).forEach { v -> Chip(v, v in vibes) { if (v in vibes) vibes.remove(v) else vibes.add(v) } }
                    }
                }
                FormField("The bill") {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        BillOption("Just mine", Icons.Filled.Person, !costIsTable, tint, Modifier.weight(1f)) { costIsTable = false }
                        BillOption("Whole table", Icons.Filled.Groups, costIsTable, tint, Modifier.weight(1f)) { costIsTable = true; tableSize = maxOf(tableSize, with.size + 1) }
                    }
                    if (costIsTable) {
                        Row(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(14.dp)).padding(horizontal = 14.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                            Text("Split between $people people", style = Typo.body, color = E.ink, modifier = Modifier.weight(1f))
                            Stepper(onMinus = { if (tableSize > maxOf(2, with.size + 1)) tableSize-- }, onPlus = { if (tableSize < 20) tableSize++ })
                        }
                    }
                    Text("What did it cost?", style = Typo.subheadlineBold, color = E.ink2, modifier = Modifier.padding(top = 4.dp))
                    SurfaceField(cost, { cost = it }, "Roughly, in whatever you paid in")
                    if (costIsTable) Money.parse(cost)?.let { m ->
                        Text("That's about ${Money.format(m.first, m.second / people)} each, split $people ways.", style = Typo.footnote, color = E.ink2)
                    }
                }
                FormField(kind.orderLabel) {
                    SurfaceField(order, { order = it }, if (VibeWords.low(rating)) "So nobody orders it again" else kind.orderHint)
                }
                FormField("Pics or it didn't happen") {
                    if (photos.isEmpty()) {
                        Column(
                            Modifier.fillMaxWidth().heightIn(min = 150.dp).press({ pickPhotos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })
                                .clip(RoundedCornerShape(20.dp)).background(tint.copy(alpha = 0.08f))
                                .drawBehind {
                                    drawRoundRect(tint.copy(alpha = 0.35f), style = Stroke(1.5.dp.toPx(), pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 5.dp.toPx()))), cornerRadius = androidx.compose.ui.geometry.CornerRadius(20.dp.toPx()))
                                },
                            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterVertically),
                        ) {
                            Icon(Icons.Outlined.AddPhotoAlternate, null, tint = tint, modifier = Modifier.size(30.dp))
                            Text("Add photos", style = Typo.headline, color = tint)
                            Text("The food, the table, the view", style = Typo.footnote, color = E.ink2)
                        }
                    } else {
                        Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            photos.toList().forEach { f ->
                                Box(Modifier.size(130.dp, 150.dp).clip(RoundedCornerShape(16.dp))) {
                                    LocalPhoto(f, Modifier.fillMaxSize())
                                    Box(Modifier.align(Alignment.TopEnd).padding(10.dp).size(24.dp).clip(CircleShape).background(Color.Black.copy(alpha = 0.5f)).press({ photos.remove(f) }), contentAlignment = Alignment.Center) {
                                        Icon(Icons.Filled.Close, "Remove photo", tint = Color.White, modifier = Modifier.size(13.dp))
                                    }
                                }
                            }
                            if (photos.size < 10) Box(
                                Modifier.size(100.dp, 150.dp).press({ pickPhotos.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })
                                    .clip(RoundedCornerShape(16.dp)).background(tint.copy(alpha = 0.08f)),
                                contentAlignment = Alignment.Center,
                            ) { Icon(Icons.Filled.Add, "Add photos", tint = tint) }
                        }
                    }
                }
                FormField("Notes to future you") {
                    SurfaceField(note, { note = it }, "What to order, what to skip, where to sit", singleLine = false, minLines = 3)
                }
                if (editing != null) {
                    Text("Delete this visit", style = Typo.body, color = Color(0xFFE5484D), modifier = Modifier.fillMaxWidth().heightIn(min = 44.dp).padding(top = 10.dp).press({ confirmDelete = true }, scale = 1f), textAlign = androidx.compose.ui.text.style.TextAlign.Center)
                }
            }
            Box(Modifier.fillMaxWidth().background(E.char).navigationBarsPadding().padding(horizontal = 20.dp, vertical = 12.dp)) {
                EmberButton(if (editing != null) "Save changes" else "Log it", wide = true) { save() }
            }
        }
    }

    if (choosingKind) AlertDialog(
        onDismissRequest = { choosingKind = false },
        title = { Text("What kind of place is it?") },
        text = {
            Column {
                Experience.entries.forEach { e ->
                    Text(e.single, style = Typo.body, color = E.ink, modifier = Modifier.fillMaxWidth().press({
                        if (e != kind) { kind = e; rank = null; if (!momentTouched) moment = e.defaultMoment }
                        choosingKind = false
                    }, scale = 1f).padding(vertical = 14.dp))
                }
            }
        },
        confirmButton = { TextButton({ choosingKind = false }) { Text("Cancel", color = E.primaryText) } },
        containerColor = E.card,
    )
    if (naming) NameDialog("Who came along?", "Their name", onDismiss = { naming = false }) { n -> naming = false; if (n.isNotBlank() && n !in with) with.add(n.trim()) }
    if (confirmDelete) AlertDialog(
        onDismissRequest = { confirmDelete = false },
        title = { Text("Delete this visit and its photos?") },
        confirmButton = { TextButton({ confirmDelete = false; editing?.let { store.deleteVisit(it); store.banner.value = "Deleted your visit to ${it.place.name}." }; nav.pop() }) { Text("Delete", color = Color(0xFFE5484D)) } },
        dismissButton = { TextButton({ confirmDelete = false }) { Text("Cancel", color = E.ink) } },
        containerColor = E.card,
    )
    if (confirmDiscard) AlertDialog(
        onDismissRequest = { confirmDiscard = false },
        title = { Text("Discard your changes?") },
        confirmButton = { TextButton({ confirmDiscard = false; nav.pop() }) { Text("Discard changes", color = Color(0xFFE5484D)) } },
        dismissButton = { TextButton({ confirmDiscard = false }) { Text("Keep editing", color = E.ink) } },
        containerColor = E.card,
    )
}

private fun dayWord(d: LocalDate): String {
    val today = LocalDate.now()
    val days = ChronoUnit.DAYS.between(d, today)
    return when {
        days <= 0L -> "Today"
        days == 1L -> "Yesterday"
        days < 7 -> "$days days ago"
        days < 14 -> "Last week"
        days < 28 -> "${days / 7} weeks ago"
        ChronoUnit.MONTHS.between(d, today) <= 1 -> "Last month"
        else -> d.format(DateTimeFormatter.ofPattern("MMMM yyyy", Locale.getDefault()))
    }
}

/** Someone who came: their face, a ring and a tick when they're in. */
@Composable
private fun Face(name: String, id: String, on: Boolean, onClick: () -> Unit) {
    Column(Modifier.width(62.dp).press(onClick), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(Modifier.size(60.dp), contentAlignment = Alignment.Center) {
            if (on) Box(Modifier.size(60.dp).border(3.dp, E.primary, CircleShape))
            Avatar(name, id, 52.dp, Modifier.alpha(if (on) 1f else 0.55f))
            if (on) Box(
                Modifier.align(Alignment.BottomEnd).offset(x = (-1).dp, y = (-1).dp).size(20.dp).clip(CircleShape).background(E.primary).border(2.dp, E.char, CircleShape),
                contentAlignment = Alignment.Center,
            ) { Icon(Icons.Filled.Check, null, tint = Color.White, modifier = Modifier.size(11.dp)) }
        }
        Text(name.split(" ").first(), style = Typo.footnote, color = if (on) E.ink else E.ink2, maxLines = 1)
    }
}

@Composable
private fun BillOption(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector, on: Boolean, tint: Color, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        modifier.heightIn(min = 54.dp).press(onClick).clip(shape).background(if (on) tint else E.solidGlass).border(1.dp, if (on) Color.Transparent else E.ink.copy(alpha = 0.1f), shape),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
    ) {
        Icon(icon, null, tint = if (on) Color.White else E.ink, modifier = Modifier.size(18.dp))
        Text(title, style = Typo.headline, color = if (on) Color.White else E.ink)
    }
}

@Composable
private fun Stepper(onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.clip(RoundedCornerShape(9.dp)).background(E.ink.copy(alpha = 0.08f))) {
        Box(Modifier.size(46.dp, 32.dp).press(onMinus, scale = 1f), contentAlignment = Alignment.Center) { Text("−", style = Typo.sys(20f), color = E.ink) }
        Box(Modifier.width(1.dp).height(18.dp).align(Alignment.CenterVertically).background(E.line))
        Box(Modifier.size(46.dp, 32.dp).press(onPlus, scale = 1f), contentAlignment = Alignment.Center) { Text("+", style = Typo.sys(20f), color = E.ink) }
    }
}

/** A text field on a quiet surface (padding 14, radius 14), as on iPhone. */
@Composable
fun SurfaceField(value: String, onChange: (String) -> Unit, placeholder: String, modifier: Modifier = Modifier, singleLine: Boolean = true, minLines: Int = 1, caps: Boolean = false) {
    BasicTextField(
        value, onChange,
        modifier.fillMaxWidth(),
        singleLine = singleLine, minLines = minLines,
        textStyle = Typo.body.copy(color = E.ink),
        cursorBrush = SolidColor(E.primary),
        keyboardOptions = KeyboardOptions(capitalization = if (caps) KeyboardCapitalization.Characters else KeyboardCapitalization.Sentences),
        decorationBox = { inner ->
            Box(Modifier.fillMaxWidth().emberSurface(RoundedCornerShape(14.dp)).padding(14.dp)) {
                if (value.isEmpty()) Text(placeholder, style = Typo.body, color = E.ink3)
                inner()
            }
        },
    )
}

/** A photo kept on this phone. */
@Composable
fun LocalPhoto(name: String, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val bmp = remember(name) { runCatching { BitmapFactory.decodeFile(Photos.file(context, name).path, BitmapFactory.Options().apply { inSampleSize = 4 })?.asImageBitmap() }.getOrNull() }
    if (bmp != null) androidx.compose.foundation.Image(bmp, null, modifier, contentScale = ContentScale.Crop)
    else Box(modifier.background(E.wash))
}

/** One line of text in a dialog: a list name, someone's name. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun NameDialog(title: String, placeholder: String, initial: String = "", ideas: List<String> = emptyList(), action: String = "Done", onDismiss: () -> Unit, onDone: (String) -> Unit) {
    var name by remember { mutableStateOf(initial) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(title, style = display(24f), color = E.ink) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                SurfaceField(name, { name = it.take(40) }, placeholder)
                if (ideas.isNotEmpty()) {
                    Text("Or start with one of these", style = Typo.subheadline, color = E.ink2)
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        ideas.forEach { i -> Chip(i, name == i) { name = i } }
                    }
                }
            }
        },
        confirmButton = { TextButton({ if (name.isNotBlank()) onDone(name.trim()) }) { Text(action, color = E.primaryText, fontWeight = FontWeight.SemiBold) } },
        dismissButton = { TextButton(onDismiss) { Text("Cancel", color = E.ink) } },
        containerColor = E.char,
    )
}

/** "New list": a name, or one of a few ideas. */
@Composable
fun ListNameDialog(onDismiss: () -> Unit, onDone: (String) -> Unit) =
    NameDialog("New list", "Name your list", ideas = listOf("Date night", "Laptop cafés", "Cheap and cheerful", "Out-of-towners", "Late night"), action = "Create", onDismiss = onDismiss, onDone = onDone)
