package com.adityavaidya.chili.app.passport

import androidx.compose.animation.core.*
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.app.past.PastMap
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.decodeFromJsonElement
import java.net.URLEncoder
import java.time.Instant
import java.time.ZoneId

/*
 * Guide progress: "6 of Asia's 50 Best Bars" (GuideProgress.swift). The server matches your visits against each published list
 * (GET /guides/progress); one list in full, in its own order, comes from GET /guides/progress/:id. In demo mode both are made up.
 */
object GuideProgress {
    @Serializable
    data class Book(val id: String, val title: String = L("Best-of list"), val kind: String = "restaurant", val year: Int? = null, val total: Int = 0, val been: Int = 0,
                    val cities: List<String> = emptyList(), val yours: Boolean = false) {
        val share: Float get() = if (total > 0) minOf(1f, been / total.toFloat()) else 0f
    }
    @Serializable
    data class Row(val name: String = "", val city: String = "", val rank: Int? = null, val kind: String = "restaurant", val been: Boolean = false,
                   @Serializable(with = InstantSerializer::class) val firstAt: Instant? = null) {
        val id: String get() = "${rank ?: 0}|$name|$city"
        val experience: Experience get() = Experience.entries.firstOrNull { it.raw == kind } ?: Experience.Restaurant
    }
    class Detail(val book: Book, val places: List<Row>)

    @Serializable private class Books(val guides: List<JsonElement> = emptyList())
    @Serializable private class Whole(val book: Book, val places: List<JsonElement> = emptyList())
    /** One bad entry doesn't sink the list. */
    private inline fun <reified T> each(l: List<JsonElement>): List<T> = l.mapNotNull { e -> runCatching { Api.json.decodeFromJsonElement<T>(e) }.getOrNull() }

    private var books: List<Book> = emptyList(); private var loaded = false; private var details = HashMap<String, Detail>(); private var fetchedAt = Instant.EPOCH

    /** Sign-out: these were the last person's ticks. */
    fun reset() { books = emptyList(); loaded = false; details = HashMap(); fetchedAt = Instant.EPOCH }

    suspend fun load() {
        if (AppConfig.demo) { books = demoBooks; loaded = true; return }
        if (!Session.signedIn || loaded && Instant.now().epochSecond - fetchedAt.epochSecond < 300) return
        val who = Session.user?.id
        val r = try { Api.call<Books>("GET", "/guides/progress") } catch (e: CancellationException) { throw e } catch (_: Exception) { return }
        if (Session.user?.id != who) return
        books = each(r.guides); loaded = true; fetchedAt = Instant.now(); details = HashMap()
    }

    suspend fun detail(id: String): Detail {
        if (AppConfig.demo) return demoDetail(id)
        details[id]?.let { return it }
        val r = Api.call<Whole>("GET", "/guides/progress/" + URLEncoder.encode(id, "UTF-8").replace("+", "%20"))
        return Detail(r.book, each<Row>(r.places).filter { it.name.isNotEmpty() }).also { details[id] = it }
    }

    /** The list behind a cred, as the list screen wants it: the loaded one if we have it, else enough to open it by id. */
    fun book(ref: Cred.ListRef): Book = books.firstOrNull { it.id == ref.id } ?: (if (AppConfig.demo) demoBooks.firstOrNull { it.id == ref.id } else null)
        ?: Book(ref.id, ref.title.ifEmpty { L("Best-of list") }, been = ref.been, yours = true)

    /** Apple Maps for a list place by name and city: the spot page needs a real place. */
    suspend fun find(row: Row): Place? {
        if (AppConfig.demo) return Store.places.firstOrNull { it.name == row.name }
        return PastMap.use {
            if (!PastMap.ready()) return@use null
            val items = PastMap.control.search(if (row.city.isEmpty()) row.name else "${row.name}, ${row.city}", PlaceSearch.fallback) ?: return@use null
            ListedName.pick(items, row.name, row.city)?.let { Place.of(it).copy(experience = row.experience) }
        }
    }

    // MARK: Demo

    private val demoBars = listOf("Bar Leone" to "Hong Kong", "Zest" to "Seoul", "Jigger & Pony" to "Singapore", "Coa" to "Hong Kong", "Sago House" to "Singapore", "Mostly Harmless" to "Hong Kong", "Atlas" to "Singapore",
        "BKK Social Club" to "Bangkok", "Argo" to "Hong Kong", "Bar Benfiddich" to "Tokyo", "Analogue Initiative" to "Singapore", "Penicillin" to "Hong Kong", "The Cocktail Club" to "Jakarta", "Mahaniyom" to "Bangkok",
        "Nutmeg & Clove" to "Singapore", "The SG Club" to "Tokyo", "Bar Trigona" to "Kuala Lumpur", "Caretaker" to "Seoul", "Hope & Sesame" to "Guangzhou", "Virtù" to "Tokyo")
    private val demoRestaurants = listOf("Sézanne" to "Tokyo", "Gaggan" to "Bangkok", "Odette" to "Singapore", "Florilège" to "Tokyo", "Burnt Ends" to "Singapore", "Den" to "Tokyo", "Le Du" to "Bangkok", "Mingles" to "Seoul",
        "Nusara" to "Bangkok", "Potong" to "Bangkok", "The Chairman" to "Hong Kong", "Labyrinth" to "Singapore", "Meta" to "Singapore", "Wing" to "Hong Kong", "Sorn" to "Bangkok", "La Cime" to "Osaka", "Born" to "Singapore", "Narisawa" to "Tokyo")
    private val demoCoffee = listOf("Common Man Coffee Roasters", "Tiong Bahru Bakery", "Nylon Coffee Roasters", "Glyph Supply Co", "Apartment Coffee", "Chye Seng Huat Hardware", "Atlas Coffeehouse", "Homeground Coffee Roasters", "Alchemist", "Tanamera").map { it to "Singapore" }
    /** Outside Singapore's demo, a coffee guide for its London, New York and Tokyo spots. */
    private val demoWorldCoffee = listOf("Koffee Mameya" to "Tokyo", "Fuglen Tokyo" to "Tokyo", "Onibus Coffee" to "Tokyo", "Glitch Coffee" to "Tokyo", "Prufrock Coffee" to "London", "Monmouth Coffee" to "London", "Origin Coffee" to "London",
        "Devoción" to "New York", "Sey Coffee" to "New York", "Abraço" to "New York")
    private val sg get() = DemoSpots.singapore
    private val demoBooks: List<Book> get() = listOf(
        Book("asia-bars-2026", "Asia's 50 Best Bars 2026", "bar", 2026, 50, if (sg) 10 else 1, listOf("Hong Kong", "Singapore", "Tokyo"), true),
        if (sg) Book("sg-coffee-2026", "Singapore's best coffee 2026", "coffee", 2026, 10, 3, listOf("Singapore"), true)
        else Book("world-coffee-2026", "Coffee worth the trip 2026", "coffee", 2026, 10, 2, listOf("Tokyo", "London", "New York"), true),
        Book("asia-restaurants-2026", "Asia's 50 Best Restaurants 2026", "restaurant", 2026, 50, if (sg) 3 else 0, listOf("Tokyo", "Bangkok", "Singapore"), true),
        Book("world-restaurants-2026", "The World's 50 Best Restaurants 2026", "restaurant", 2026, 50, 0, listOf("Lima", "Copenhagen", "Paris")),
        Book("world-bars-2026", "The World's 50 Best Bars 2026", "bar", 2026, 50, 0, listOf("Barcelona", "London", "Mexico City")),
        Book("north-america-bars-2026", "North America's 50 Best Bars 2026", "bar", 2026, 50, 0, listOf("New York", "Mexico City", "Toronto")),
    )
    private fun demoDetail(id: String): Detail {
        val book = demoBooks.firstOrNull { it.id == id } ?: demoBooks[0]
        val (names, been) = when (book.kind) {
            "bar" -> (if (book.id == "asia-bars-2026") demoBars else emptyList()) to
                (if (sg) setOf("Jigger & Pony", "Atlas", "Sago House", "Analogue Initiative", "Nutmeg & Clove", "Bar Leone", "Coa", "Mostly Harmless", "Argo", "Penicillin") else setOf("Bar Benfiddich"))
            "coffee" -> (if (sg) demoCoffee else demoWorldCoffee) to (if (sg) setOf("Common Man Coffee Roasters", "Atlas Coffeehouse", "Nylon Coffee Roasters") else setOf("Fuglen Tokyo", "Koffee Mameya"))
            else -> (if (book.id == "asia-restaurants-2026") demoRestaurants else emptyList()) to (if (sg) setOf("Odette", "Burnt Ends", "Gaggan") else emptySet())
        }
        return Detail(book, names.mapIndexed { i, (n, c) -> Row(n, c, if (book.kind == "coffee") null else i + 1, book.kind, n in been, if (n in been) Instant.now().minusSeconds(n.length * 7 * 86_400L) else null) })
    }
}

/** One best-of list, opened from a cred on the type page or from the critics. */
data class GuideBook(val book: GuideProgress.Book) : Page

/** The track on a best-of list: flat chili on a breath of ink. */
@Composable
private fun GuideBar(share: Float) {
    var lit by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { lit = true }
    val w by animateFloatAsState(if (lit) share else 0f, tween(700, easing = LinearOutSlowInEasing), label = "bar")
    BoxWithConstraints(Modifier.fillMaxWidth().height(5.dp).background(Ember.ink.copy(alpha = 0.1f), Capsule).clearAndSetSemantics {}) {
        if (share > 0) Box(Modifier.width(maxOf(6.dp, maxWidth * w)).fillMaxHeight().background(Ember.yes, Capsule))
    }
}

/** One list, in its own order. */
@Composable
fun GuideBookView(book: GuideProgress.Book) {
    val pages = LocalPages.current; val feel = rememberFeel(); val scope = rememberCoroutineScope()
    var detail by remember { mutableStateOf<GuideProgress.Detail?>(null) }; var failed by remember { mutableStateOf(false) }
    var opening by remember { mutableStateOf<String?>(null) }; var missing by remember { mutableStateOf<String?>(null) }; var last by remember { mutableStateOf("") }
    LaunchedEffect(book.id) { try { detail = GuideProgress.detail(book.id) } catch (e: CancellationException) { throw e } catch (_: Exception) { failed = true } }
    val b = detail?.book ?: book; val d = detail
    fun open(r: GuideProgress.Row) {
        feel(Feel.Selection); if (opening != null) return
        opening = r.id
        scope.launch { val p = try { GuideProgress.find(r) } finally { opening = null }; if (p != null) pages.push(Route.Place(p)) else { last = r.name; missing = r.name } }
    }
    ListPage(b.title, top = 12.dp, hidesTabBar = false) {
        item {
            Column(Modifier.padding(bottom = 16.dp), Arrangement.spacedBy(8.dp)) {
                Text(b.title, Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
                // Opened from a cred, the total arrives with the list: no "of 0" in the meantime.
                if (b.total > 0) {
                    Row(Modifier.semantics(mergeDescendants = true) {}, Arrangement.spacedBy(8.dp)) {
                        Text("${b.been}", Modifier.alignByBaseline(), style = TypoStep.Hero.style, color = Ember.ember)
                        Text(L("of %lld places been", b.total), Modifier.alignByBaseline(), style = TypoStep.Group.style, color = Ember.ink2)
                    }
                    GuideBar(b.share)
                }
            }
        }
        if (d != null) {
            items(d.places.size) { i -> if (i > 0) Hairline(); BookRow(d.places[i], opening == d.places[i].id) { open(d.places[i]) } }
            if (d.places.isEmpty()) item { Text(L("This list's places aren't here yet."), style = Typo.body, color = Ember.ink2) }
        } else if (failed) item { Text(L("Couldn't load this list. Check your connection and come back."), style = Typo.subheadline, color = Ember.ink2) }
        else item { val said = L("Loading the list"); Column(Modifier.clearAndSetSemantics { contentDescription = said }) { repeat(6) { i -> if (i > 0) Hairline(); PlaceholderRow() } } }
    }
    Alert(missing != null, { missing = null }, L("Couldn't find it on Maps"), L("%@ didn't turn up on Apple Maps. Try searching for it yourself.", last), listOf(DialogButton(L("OK"), ButtonKind.Cancel)))
}

@Composable
private fun BookRow(r: GuideProgress.Row, busy: Boolean, open: () -> Unit) {
    val hint = if (r.been) L("Opens its spot page") else L("Finds it, so you can add it to your hit list")
    val under = r.firstAt?.takeIf { r.been }?.let { L("%@, first went %@", r.city, Days.say(it.atZone(ZoneId.systemDefault()).toLocalDate(), "MMMyyyy")) } ?: r.city
    Row(Modifier.fillMaxWidth().rowPress { open() }.heightIn(min = 60.dp).padding(vertical = 12.dp).semantics(mergeDescendants = true) { onClick(hint, null) }, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Text(r.rank?.toString() ?: "", Modifier.widthIn(min = 28.dp), style = TypoStep.Group.style.copy(fontFeatureSettings = "tnum"), color = Ember.ink2)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(r.name, style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink); Text(under, style = Typo.subheadline, color = Ember.ink2) }
        val size = scaled(22f, cap = 1.4f).fontSize.let { with(androidx.compose.ui.platform.LocalDensity.current) { it.toDp() } }
        if (busy) Spinner() else if (r.been) Box(Modifier.size(size), Alignment.Center) { Box(Modifier.padding(3.dp).fillMaxSize().background(Color.White, CircleShape)); Icon(sf("checkmark.circle.fill"), L("Been"), Modifier.fillMaxSize(), tint = Ember.ember) }
        else Icon(sf("circle"), L("Not yet"), Modifier.size(size), tint = Ember.ink3)
    }
}
