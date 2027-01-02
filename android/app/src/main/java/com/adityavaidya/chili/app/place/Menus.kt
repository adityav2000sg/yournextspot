package com.adityavaidya.chili.app.place

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.exifinterface.media.ExifInterface
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.MediaItem
import com.adityavaidya.chili.kit.art.MediaViewer
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import java.io.File
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.UUID

/*
 * MenuReader.swift's PlaceMenu and MenuStore, and MenuView.swift: a spot's menu on screen.
 *
 * Names and prices, how old they are in a sentence, and what you and your friends had marked on them. Since 30 December
 * 2026 the iPhone doesn't read restaurants' own sites (MenuReader.readsSites is off): a menu comes from your own photo of
 * it, read on the phone and kept there for you alone. Without one, the web search for their menu.
 */

@Serializable
data class PlaceMenu(
    /** Empty: there is a menu, but it couldn't be read cleanly. */
    val groups: List<MenuGroup>,
    /** The currency the menu itself says, as its code. */
    val currency: String? = null,
    /** "photo": the person's own photo of the menu. */
    val form: String = "photo",
    /** For your own photo, the day it was taken. Seconds since 1970. */
    val changed: Long? = null,
    val checked: Long,
) {
    val readable get() = groups.isNotEmpty()
    val dishes get() = groups.flatMap { it.dishes }
    /** The currency its prices are in: what it says, or what's paid where it is. */
    fun code(country: String) = currency ?: Currency.code(country) ?: ""

    private fun day(s: Long): String {
        val d = Instant.ofEpochSecond(s).atZone(ZoneId.systemDefault()).toLocalDate()
        val f = if (d.year == LocalDate.now().year) DateTimeFormatter.ofPattern("d MMMM") else DateTimeFormatter.ofPattern("d MMMM yyyy")
        return d.format(f.withLocale(java.util.Locale.getDefault()))
    }
    /** Older than six months: prices move, so it says so. */
    private val stale get() = (changed ?: checked) < Instant.now().minus(182, ChronoUnit.DAYS).epochSecond
    /** How far to trust it, in one sentence: where it's from and how old it is. */
    val trust: String get() {
        val read = day(checked)
        val c = changed ?: return if (stale) L("From a photo you added on %@. Prices may have changed.", read) else L("From a photo you added on %@.", read)
        return if (stale) L("From your photo on %@. Prices may have changed.", day(c)) else L("From your photo on %@.", day(c))
    }
}

/** "45", "12.50", or "from 12" when it comes in sizes. The currency is said once, above. */
fun MenuDish.shown(code: String): String {
    val p = price ?: return ""
    val whole = p == Math.rint(p)
    val n = java.text.NumberFormat.getNumberInstance().apply {
        val d = if (whole) 0 else maxOf(2, Currency.digitsOfCode(code)); minimumFractionDigits = d; maximumFractionDigits = d
    }.format(p)
    return if (more == true) L("from %@", n) else n
}

/** The same with its currency, where the price stands away from the menu. A menu that doesn't say which gets the bare number. */
fun MenuDish.priced(m: PlaceMenu, country: String): String {
    val p = price ?: return ""
    val c = m.currency ?: return shown(m.code(country))
    val s = Currency.symbols[c] ?: c
    val n = if (p == Math.rint(p)) Money.format(s, p) else Money.exact(s, p)
    return if (more == true) L("from %@", n) else n
}

object MenuIndexes {
    /** The last one made: the page, the sheet and the picker all ask about the same menu. */
    private var last: Pair<PlaceMenu, MenuIndex>? = null
    fun of(m: PlaceMenu): MenuIndex { last?.let { if (it.first == m) return it.second }; return MenuIndex(m.dishes).also { last = m to it } }
}

/** A dish you've had here. */
data class HadDish(val name: String, val times: Int, val star: Boolean) {
    val id get() = MenuReading.key(name)
    val line: String get() = when {
        star && times > 1 -> L("Your favourite. Had it %lld times.", times)
        star -> L("Your favourite")
        times > 1 -> L("Had it %lld times", times)
        else -> ""
    }
    companion object {
        /** "Negroni, Tiramisu" typed as one line is two dishes, as on their own pages (BestDish). */
        private fun split(name: String) = com.adityavaidya.chili.app.passport.BestDish.split(name).ifEmpty { listOf(name) }
        /** Favourites first, then what you keep ordering, then the latest. */
        fun of(history: List<Visit>): List<HadDish> {
            val out = mutableListOf<HadDish>()
            for (v in history) {
                val seen = HashSet<String>()
                for ((n, star) in v.orderItems.flatMap { item -> split(item.name).map { it to item.star } }) {
                    val k = MenuReading.key(n)
                    if (k.isEmpty()) continue
                    val i = out.indexOfFirst { it.id == k }
                    if (i >= 0) out[i] = out[i].copy(times = out[i].times + if (seen.add(k)) 1 else 0, star = out[i].star || star)
                    else { seen.add(k); out.add(HadDish(n, 1, star)) }
                }
            }
            return out.withIndex().sortedWith(compareBy({ !it.value.star }, { -it.value.times }, { it.index })).map { it.value }
        }
    }
}

/** A dish friends had here, as the menu says it. */
val com.adityavaidya.chili.app.surprise.FriendDishes.Dish.menuLine: String
    get() = if (who.size == 1) L("%@ had this", who[0]) else L("%@ have had this", Outing.list(who))

// Every spot's menu, kept on the phone

object MenuStore {
    enum class State { Looking, Found, None }
    /** By place id. */
    val states = mutableStateMapOf<String, State>()
    const val MOST_PHOTOS = 12

    /** Your own photos of a menu, and what they said. */
    @Serializable private data class Own(val files: List<String>, val menu: PlaceMenu? = null)
    private val folder get() = File(ChiliApp.instance.filesDir, "menu-photos")
    private val ownFile get() = File(folder, "menus.json")
    private val ser = MapSerializer(String.serializer(), Own.serializer())
    private var own: Map<String, Own> by mutableStateOf(runCatching { Api.json.decodeFromString(ser, ownFile.readText()) }.getOrDefault(emptyMap()))
    /** Goes up when somebody signs out, so nothing still being read lands on the next person's phone. */
    private var people = 0

    fun menu(p: Place): PlaceMenu? {
        if (AppConfig.demo && own[p.id] == null) return demo(p)
        return own[p.id]?.menu?.takeIf { it.readable }
    }

    /** What we know, at once. There's no site to ask any more (the iPhone switched that off), so it's yours or none. */
    fun look(p: Place) { states[p.id] = if (menu(p) != null) State.Found else State.None }

    /** Reads your photos of the menu, page by page in the order you took them. The photos are kept even when no dish could be. */
    suspend fun read(c: Context, photos: List<Uri>, taken: Instant?, p: Place): Boolean {
        if (photos.isEmpty()) return false
        val who = people
        val local = Currency.code(p.country) ?: ""
        val got = withContext(Dispatchers.IO) {
            val jpegs = mutableListOf<ByteArray>(); val pages = mutableListOf<List<MenuPiece>>()
            val reader = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
            try {
                for (u in photos.take(MOST_PHOTOS)) {
                    val img = sized(c, u) ?: continue
                    java.io.ByteArrayOutputStream().also { img.compress(Bitmap.CompressFormat.JPEG, 82, it); jpegs.add(it.toByteArray()) }
                    pages.add(words(reader, img))
                }
            } finally { reader.close() }
            jpegs to MenuLayout.menu(pages, local)
        }
        if (who != people) return false
        folder.mkdirs()
        val files = got.first.mapNotNull { d -> val f = name(p.id) + "-" + UUID.randomUUID() + ".jpg"; runCatching { File(folder, f).writeBytes(d); f }.getOrNull() }
        var mine = own[p.id] ?: Own(emptyList())
        // More pages of the menu in your hand, or a new menu months later, which takes the old one's place.
        val sameMenu = mine.menu?.let { Instant.now().epochSecond - it.checked < 3600 } ?: true
        if (!sameMenu && got.second != null) { remove(mine.files); mine = Own(emptyList()) }
        mine = mine.copy(files = mine.files + files)
        got.second?.let { text ->
            val all = MenuReading.join(listOfNotNull(mine.menu?.let { MenuText(it.groups, it.currency) }, text)) ?: text
            val changed = listOfNotNull(taken?.epochSecond, if (sameMenu) mine.menu?.changed else null).minOrNull()
            mine = mine.copy(menu = PlaceMenu(all.groups, all.currency, "photo", changed, Instant.now().epochSecond))
        }
        own = own + (p.id to mine)
        saveOwn()
        look(p)
        return got.second != null
    }

    /** Google's text reader, on the phone: each line's words and its four corners, in widths of the photo. */
    private suspend fun words(reader: com.google.mlkit.vision.text.TextRecognizer, img: Bitmap): List<MenuPiece> {
        val text = runCatching { reader.process(InputImage.fromBitmap(img, 0)).await() }.getOrNull() ?: return emptyList()
        val w = img.width.toDouble()
        fun at(p: android.graphics.Point) = V2(p.x / w, p.y / w)
        return MenuLayout.straight(text.textBlocks.flatMap { it.lines }.mapNotNull { l ->
            val c = l.cornerPoints ?: return@mapNotNull null
            if (c.size < 4 || (l.confidence > 0f && l.confidence < 0.3f)) return@mapNotNull null
            MenuBox(l.text, at(c[0]), at(c[1]), at(c[2]), at(c[3]))
        })
    }

    fun photos(p: Place): List<File> = (own[p.id]?.files ?: emptyList()).map { File(folder, it) }.filter { it.exists() }

    fun removePhotos(p: Place) {
        val mine = own[p.id] ?: return
        own = own - p.id
        remove(mine.files)
        saveOwn()
        look(p)
    }

    /** Signed out: your photos go, and what they said. */
    fun reset() {
        people++
        own = emptyMap()
        folder.deleteRecursively()
        states.clear()
    }

    private fun remove(files: List<String>) { files.forEach { File(folder, it).delete() } }
    private fun saveOwn() { runCatching { folder.mkdirs(); ownFile.writeText(Api.json.encodeToString(ser, own)) } }
    private fun name(id: String) = MessageDigest.getInstance("SHA-256").digest(id.toByteArray()).take(8).joinToString("") { "%02x".format(it) }

    /** Big enough to read small print, and no bigger, and the right way up. */
    private fun sized(c: Context, u: Uri): Bitmap? = runCatching {
        val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, o) }
        var sample = 1
        while (maxOf(o.outWidth, o.outHeight) / (sample * 2) >= 3000) sample *= 2
        val raw = c.contentResolver.openInputStream(u)?.use { BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample }) } ?: return null
        val turn = c.contentResolver.openInputStream(u)?.use { ExifInterface(it).rotationDegrees } ?: 0
        val side = maxOf(raw.width, raw.height)
        val scale = if (side > 3000) 3000f / side else 1f
        val m = android.graphics.Matrix().apply { postScale(scale, scale); postRotate(turn.toFloat()) }
        if (scale == 1f && turn == 0) raw else Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, m, true)
    }.getOrNull()

    /** The day the camera wrote on it. */
    fun taken(c: Context, u: Uri): Instant? = runCatching {
        val s = c.contentResolver.openInputStream(u)?.use { ExifInterface(it).getAttribute(ExifInterface.TAG_DATETIME_ORIGINAL) } ?: return null
        if (s.length < 10) return null
        val d = LocalDate.parse(s.take(10).replace(":", "-")).atStartOfDay(ZoneId.systemDefault()).toInstant()
        d.takeIf { it <= Instant.now().plus(1, ChronoUnit.DAYS) }
    }.getOrNull()

    /** Demo mode: one spot with a menu, the rest without. */
    private fun demo(p: Place): PlaceMenu? {
        if (p.id != "cicheti") return null
        fun group(title: String, vararg dishes: Pair<String, Double>) = MenuGroup(title, dishes.map { MenuDish(it.first, it.second) })
        val drinks = group("Drinks", "Negroni" to 24.0, "Aperol Spritz" to 22.0, "Limoncello" to 14.0).let { it.copy(dishes = it.dishes + MenuDish("House Red", 18.0, true)) }
        val changed = LocalDate.of(2026, 9, 23).atStartOfDay(ZoneId.systemDefault()).toEpochSecond()
        return PlaceMenu(listOf(group("To start", "Burrata" to 26.0, "Focaccia" to 9.0, "Beef Carpaccio" to 28.0, "Fried Zucchini Flowers" to 19.0, "Marinated Olives" to 8.0),
            group("Pasta", "Spaghetti alle Vongole" to 38.0, "Pappardelle al Ragù" to 34.0, "Ricotta Gnocchi" to 30.0, "Tagliatelle with Mushrooms" to 32.0, "Lasagne" to 33.0),
            drinks, group("Sweet", "Tiramisu" to 16.0, "Affogato" to 12.0, "Panna Cotta" to 14.0, "Lemon Tart" to 15.0)),
            Currency.code(p.country), "photo", changed, Instant.now().epochSecond)
    }
}

/** A dish: its name, a line about it, and the price in a column. */
@Composable
fun MenuDishRow(name: String, note: String = "", price: String = "", opens: Boolean = false, modifier: Modifier = Modifier) {
    Row(modifier.fillMaxWidth().padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
        Column(Modifier.weight(1f).alignByBaseline(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.body, color = Ember.ink)
            if (note.isNotEmpty()) Text(note, style = Typo.subheadline, color = Ember.ink2)
        }
        if (price.isNotEmpty()) Text(price, style = Typo.body.copy(fontFeatureSettings = "tnum"), color = Ember.ink, maxLines = 1, modifier = Modifier.alignByBaseline())
        if (opens) Box(Modifier.alignByBaseline()) { EmberChevron() }
    }
}

/** The search box over a long menu. */
@Composable
fun MenuSearchField(text: String, onText: (String) -> Unit, prompt: String) {
    val focus = LocalFocusManager.current
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).quiet(corner(Corner.tile)).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(sf("magnifyingglass"), null, tint = Ember.ink2, modifier = Modifier.size(17.dp))
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            if (text.isEmpty()) Text(prompt, style = Typo.body, color = Ember.ink3)
            BasicTextField(text, onText, singleLine = true, textStyle = Typo.body.copy(color = Ember.ink), cursorBrush = SolidColor(Ember.ember),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { focus.clearFocus() }),
                modifier = Modifier.fillMaxWidth().semantics { contentDescription = prompt })
        }
        if (text.isNotEmpty()) Box(Modifier.size(44.dp).pressable(feel = Feel.Light) { onText("") }.semantics { contentDescription = L("Clear search") }, Alignment.Center) {
            Icon(sf("xmark.circle.fill"), null, tint = Ember.ink3, modifier = Modifier.size(17.dp))
        }
    }
}

/** The whole menu, in its own sheet. */
@Composable
fun MenuSheet(show: Boolean, place: Place, had: List<HadDish>, friends: List<com.adityavaidya.chili.app.surprise.FriendDishes.Dish>, onDismiss: () -> Unit) {
    val context = LocalContext.current
    Sheet(show, onDismiss) {
        var query by remember { mutableStateOf("") }
        var group by remember { mutableStateOf<String?>(null) }
        val m = MenuStore.menu(place)
        LazyColumn(Modifier.fillMaxSize().background(Theme.ground), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 32.dp)) {
            item("bar") {
                Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.End) { CloseButton { onDismiss() } }
            }
            item("title") { Text(L("Menu"), style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.padding(bottom = 16.dp).semantics { heading() }) }
            if (m == null) {
                item("none") {
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text(L("We couldn't find one online."), style = Typo.body, color = Ember.ink2)
                        MenuPhotoButton(place)
                    }
                }
                return@LazyColumn
            }
            val index = MenuIndexes.of(m); val code = m.code(place.country); val q = MenuReading.key(query)
            val notes = HashMap<String, String>()
            for (f in friends) index.find(f.name)?.let { d -> if (notes[d.name] == null) notes[d.name] = f.menuLine }
            for (h in had.reversed()) index.find(h.name)?.let { d -> notes[d.name] = h.line.ifEmpty { L("You've had it once") } }
            val titles = m.groups.map { it.title }.filter { it.isNotEmpty() }
            item("about") {
                Column(Modifier.padding(bottom = 16.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(m.trust, style = Typo.subheadline, color = Ember.ink2)
                    m.currency?.let { Text(L("Prices in %@.", it), style = Typo.subheadline, color = Ember.ink2) }
                }
            }
            if (m.dishes.size > 12) item("search") { Box(Modifier.padding(bottom = 16.dp)) { MenuSearchField(query, { query = it }, L("Find a dish")) } }
            if (titles.size > 1 && query.isEmpty()) item("chips") {
                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()).padding(bottom = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Chip(L("All"), selected = group == null) { group = null }
                    titles.forEach { t -> Chip(t, selected = group == t) { group = t } }
                }
            }
            val shown = m.groups.mapNotNull { g ->
                if (query.isEmpty() && group != null && g.title != group) return@mapNotNull null
                val d = g.dishes.filter { index.matches(it, q) }
                if (d.isEmpty()) null else MenuGroup(g.title, d)
            }
            if (shown.isEmpty()) item("nothing") { Text(L("Nothing on the menu by that name."), style = Typo.body, color = Ember.ink2, modifier = Modifier.padding(vertical = 16.dp)) }
            shown.forEachIndexed { i, g ->
                if (g.title.isNotEmpty()) item("g$i") {
                    Text(g.title, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.padding(top = if (i == 0) 8.dp else 32.dp, bottom = 4.dp).semantics { heading() })
                }
                itemsIndexed(g.dishes, key = { j, _ -> "$i-$j" }) { j, d ->
                    MenuDishRow(d.name, notes[d.name] ?: "", d.shown(code))
                    if (j < g.dishes.size - 1) Hairline()
                }
            }
            item("foot") {
                Column(Modifier.padding(top = 16.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    Text(L("Chili reads names and prices only. For allergies, always ask them."), style = Typo.footnote, color = Ember.ink2)
                    MenuPhotoButton(place, L("Photograph it again"))
                }
            }
        }
    }
}

/** "Photograph the menu": scanned flat or picked from Photos, read on the phone, and kept there for you alone. */
@Composable
fun MenuPhotoButton(place: Place, title: String = L("Photograph the menu")) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var choosing by remember { mutableStateOf(false) }
    var reading by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var viewing by remember { mutableStateOf<Int?>(null) }
    val mine = MenuStore.photos(place)

    fun read(uris: List<Uri>, taken: Instant?) {
        if (uris.isEmpty()) { reading = false; return }
        reading = true
        scope.launch { val ok = MenuStore.read(context, uris, taken, place); reading = false; failed = !ok }
    }
    val pick = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(MenuStore.MOST_PHOTOS)) { uris ->
        // As old as the oldest of them, and only when every one says.
        val days = uris.map { MenuStore.taken(context, it) }
        read(uris, if (days.any { it == null }) null else days.filterNotNull().minOrNull())
    }
    val scan = com.adityavaidya.chili.app.money.rememberPaperScanner(MenuStore.MOST_PHOTOS, onScan = { read(it, Instant.now()) },
        onMissing = { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) })

    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        QuietButton(if (reading) L("Reading it…") else title, icon = if (reading) null else "camera", enabled = !reading) { choosing = true }
        Text(if (failed) L("Your photo is kept, but the dishes couldn't be read. Flat, without flash and filling the frame works best.")
             else L("Your phone reads the dishes, so logging is a tap. The photo stays on this phone."), style = Typo.subheadline, color = Ember.ink2)
        // Yours to see and to take away, whether or not it could be read.
        if (mine.isNotEmpty()) {
            QuietButton(L("Your photo of the menu"), Modifier.padding(top = 4.dp)) { viewing = 0 }
            Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).rowPress { failed = false; MenuStore.removePhotos(place) }, Alignment.Center) {
                Text(L("Remove your photo"), style = Typo.body, color = Ember.mark)
            }
        }
    }
    Choice(choosing, { choosing = false }, L("Add the menu"), buttons = listOf(
        DialogButton(L("Scan it now")) { scan() },
        DialogButton(L("Choose from Photos")) { pick.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) },
        DialogButton(L("Cancel"), ButtonKind.Cancel),
    ))
    MediaViewer(mine.map { MediaItem(it.name, MediaItem.Kind.Photo, file = it.path) }, viewing) { viewing = null }
}

/** On the log form, above what you had: only when there's a menu to pick from. */
@Composable
fun PickFromMenu(place: Place, dishes: List<OrderItem>, onDishes: (List<OrderItem>) -> Unit, bill: (Double, String) -> Unit) {
    val m = MenuStore.menu(place) ?: return
    var open by remember { mutableStateOf(false) }
    QuietButton(L("Pick from the menu")) { open = true }
    MenuPicker(open, place, m, dishes, onDishes, bill) { open = false }
}

@Composable
fun MenuPicker(show: Boolean, place: Place, menu: PlaceMenu, dishes: List<OrderItem>, onDishes: (List<OrderItem>) -> Unit, bill: (Double, String) -> Unit, onDismiss: () -> Unit) {
    var leaving by remember { mutableStateOf(false) }
    var had by remember(show) { mutableStateOf(dishes) }
    val was = remember(show) { dishes }
    var query by remember(show) { mutableStateOf("") }
    var useBill by remember(show) { mutableStateOf(false) }
    val index = MenuIndexes.of(menu); val code = menu.code(place.country)
    val typed = query.trim()
    fun onMenu(i: OrderItem) = index.find(i.name)
    val left = run {
        val taken = if (typed.isEmpty()) had.mapNotNull { onMenu(it)?.name }.toSet() else emptySet(); val q = MenuReading.key(typed)
        menu.groups.mapNotNull { g -> g.dishes.filter { it.name !in taken && index.matches(it, q) }.takeIf { it.isNotEmpty() }?.let { MenuGroup(g.title, it) } }
    }
    /** Typed and not added yet: a dish the menu doesn't have, or one of its own by its whole name. Part of a name is a search. */
    val pending: String? = when {
        typed.isEmpty() -> null
        index.find(typed) != null -> index.find(typed)!!.let { d -> if (had.any { onMenu(it) == d }) null else d.name }
        else -> if (left.isEmpty() && had.none { MenuReading.key(it.name) == MenuReading.key(typed) }) typed else null
    }
    val changed = had.map { it.name to it.qty } != was.map { it.name to it.qty } || pending != null
    /** The bill, only when every dish has one price on the menu: a sum with a guess in it isn't a bill. */
    val sum: Double? = had.map { i -> onMenu(i)?.let { if (it.more == true) null else it.price }?.times(i.qty) }.let { p -> if (p.isEmpty() || p.any { it == null }) null else p.filterNotNull().sum() }
    fun add(name: String) {
        val at = had.indexOfFirst { MenuReading.key(it.name) == MenuReading.key(name) }.takeIf { it >= 0 }
            ?: menu.dishes.firstOrNull { it.name == name }?.let { d -> had.indexOfFirst { onMenu(it) == d }.takeIf { it >= 0 } }
        had = if (at != null) had.toMutableList().also { it[at] = it[at].copy(qty = minOf(20, it[at].qty + 1)) } else had + OrderItem(name)
    }
    fun less(item: OrderItem) {
        val i = had.indexOfFirst { it.id == item.id }; if (i < 0) return
        had = had.toMutableList().also { if (it[i].qty > 1) it[i] = it[i].copy(qty = it[i].qty - 1) else it.removeAt(i) }
    }
    fun finish() {
        pending?.let { add(it) }
        // A dish half typed on the form lands there as this opens over it: it stays.
        onDishes(had + dishes.filter { d -> was.none { it.id == d.id } && had.none { MenuReading.key(it.name) == MenuReading.key(d.name) } })
        val s = sum
        if (useBill && s != null) bill(s, code)
        onDismiss()
    }
    Sheet(show, { if (changed) leaving = true else onDismiss() }) {
        val picked = had.mapNotNull { i -> onMenu(i)?.let { it.name to i } }.toMap()
        Column(Modifier.fillMaxSize().background(Theme.ground)) {
            LazyColumn(Modifier.weight(1f), contentPadding = PaddingValues(start = Theme.margin.dp, end = Theme.margin.dp, top = 8.dp, bottom = 24.dp)) {
                item("bar") { Row(Modifier.fillMaxWidth().padding(bottom = 8.dp), horizontalArrangement = Arrangement.End) { CloseButton { if (changed) leaving = true else onDismiss() } } }
                item("title") {
                    Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text(L("What did you have?"), style = TypoStep.Title.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
                        MenuSearchField(query, { query = it }, L("Find or type a dish"))
                    }
                }
                if (had.isNotEmpty() && typed.isEmpty()) {
                    item("had-title") { PickerHeading(L("You had"), true) }
                    itemsIndexed(had, key = { _, i -> "had-${i.id}" }) { _, i -> PickerRow(i.name, onMenu(i), code, i, { add(i.name) }, { less(i) }) }
                }
                // Not on it, or called something else: what you typed still counts.
                if (typed.isNotEmpty() && menu.dishes.none { MenuReading.key(it.name) == MenuReading.key(typed) }) item("typed") {
                    Row(Modifier.fillMaxWidth().rowPress { add(typed); query = "" }.padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Text(L("Add \u201C%@\u201D", typed), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink, modifier = Modifier.weight(1f))
                        PlusCircle()
                    }
                }
                left.forEachIndexed { n, g ->
                    item("lg$n") { PickerHeading(g.title.ifEmpty { L("On the menu") }, n == 0 && (had.isEmpty() || typed.isNotEmpty())) }
                    itemsIndexed(g.dishes, key = { j, _ -> "l$n-$j" }) { _, d -> PickerRow(d.name, d, code, picked[d.name], { add(d.name) }, { picked[d.name]?.let { less(it) } }) }
                }
            }
            Column(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 8.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
                val s = sum
                if (s != null && s > 0) Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(L("%@ on the menu", Money.precise(Currency.symbol(code), s)), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
                        Text(L("Before any tax or service"), style = Typo.secondary, color = Ember.ink2)
                    }
                    Chip(L("Use as the bill"), selected = useBill) { useBill = !useBill }
                }
                EmberButton(L("Done")) { finish() }
            }
        }
    }
    Choice(leaving, { leaving = false }, L("Leave without what you picked?"), buttons = listOf(
        DialogButton(L("Keep what I picked")) { finish() },
        DialogButton(L("Leave it"), ButtonKind.Destructive) { onDismiss() },
    ))
}

@Composable
private fun PickerHeading(t: String, first: Boolean) =
    Text(t, style = TypoStep.Group.style, color = Ember.ink, modifier = Modifier.padding(top = if (first) 8.dp else 24.dp, bottom = 4.dp).semantics { heading() })

@Composable
private fun PlusCircle() = Box(Modifier.size(44.dp).quiet(CircleShape), Alignment.Center) { Icon(sf("plus"), null, tint = Ember.ink, modifier = Modifier.size(17.dp)) }

@Composable
private fun PickerRow(name: String, d: MenuDish?, code: String, item: OrderItem?, add: () -> Unit, less: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(name, style = Typo.body, color = Ember.ink)
            d?.shown(code)?.takeIf { it.isNotEmpty() }?.let { Text(it, style = Typo.subheadline.copy(fontFeatureSettings = "tnum"), color = Ember.ink2) }
        }
        if (item != null) Row(Modifier.quiet(CircleShape), verticalAlignment = Alignment.CenterVertically) {
            Box(Modifier.size(44.dp).pressable(feel = Feel.Selection) { less() }.semantics { contentDescription = if (item.qty > 1) L("One less") else L("Remove %@", name) }, Alignment.Center) {
                Icon(sf("minus"), null, tint = Ember.ink, modifier = Modifier.size(15.dp))
            }
            Text("${item.qty}", style = Typo.body.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum"), color = Ember.ink, modifier = Modifier.widthIn(min = 20.dp))
            Box(Modifier.size(44.dp).pressable(feel = Feel.Selection) { add() }.semantics { contentDescription = L("One more") }, Alignment.Center) {
                Icon(sf("plus"), null, tint = Ember.ink, modifier = Modifier.size(15.dp))
            }
        } else Box(Modifier.pressable(feel = Feel.Selection) { add() }.semantics { contentDescription = L("Add %@", name) }) { PlusCircle() }
    }
}
