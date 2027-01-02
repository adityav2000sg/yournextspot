package com.adityavaidya.chili.app.place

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
import com.adityavaidya.chili.ChiliApp
import android.net.Uri
import com.adityavaidya.chili.kit.map.*
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

/* Book a table, for free (Booking.swift). Finds a place's real booking page without any paid API: the venue's own website is read on
   the phone for the booking system it links to. If there isn't one, you can still ring them, open their site, or let Google Maps show its Reserve button. */

/** `platform`: "SevenRooms", or "their website" when the site has its own booking page. */
@Serializable data class BookingLink(val url: String, val platform: String)
/** What a place's own website says about booking: its page, and the number its WhatsApp button goes to. */
@Serializable data class SiteBooking(val link: BookingLink? = null, val whatsapp: String? = null)

object TableBooking {
    /** Booking systems, matched on the link's host. */
    private val platforms = listOf("sevenrooms.com" to "SevenRooms", "resy.com" to "Resy", "opentable." to "OpenTable", "chope.co" to "Chope", "tablecheck.com" to "TableCheck", "exploretock.com" to "Tock", "thefork." to "TheFork",
        "eatapp.co" to "Eat App", "dineout." to "Dineout", "eazydiner.com" to "EazyDiner", "inline.app" to "inline", "resdiary.com" to "ResDiary", "designmynight.com" to "DesignMyNight", "hungryhub.com" to "Hungry Hub",
        "formitable.com" to "Formitable", "tablein.com" to "Tablein", "libroreserve.com" to "Libro", "yelp.com/reservations" to "Yelp", "bookenda.com" to "Bookenda", "nowbookit.com" to "NowBookIt",
        "obee.com.au" to "Obee", "sevenrooms." to "SevenRooms", "zenchef.com" to "Zenchef", "guestonline." to "Guestonline")
    fun platform(url: String): String? { val host = Uri.parse(url).host?.lowercase() ?: return null; val s = url.lowercase(); return platforms.firstOrNull { (h, _) -> if ("/" in h) h in s else h in host }?.second }

    @Serializable private data class Kept(val found: SiteBooking, val at: Long)
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    fun cached(p: Place): SiteBooking? = prefs.getString("book2-" + p.id, null)?.let { runCatching { Api.json.decodeFromString<Kept>(it) }.getOrNull() }?.takeIf { System.currentTimeMillis() - it.at < 14L * 86_400_000 }?.found

    /** What its website says. Kept for a fortnight, misses included. */
    suspend fun read(p: Place, site: String?): SiteBooking {
        cached(p)?.let { return it }
        var found = SiteBooking(); var sure = site == null
        if (site != null) { val name = platform(site); if (name != null) { found = SiteBooking(BookingLink(site, name)); sure = true } else scan(site)?.let { found = it; sure = true } }
        // No answer (offline, a slow site) isn't "no booking page": it's looked at again next time.
        if (sure) prefs.edit().putString("book2-" + p.id, Api.json.encodeToString(Kept(found, System.currentTimeMillis()))).apply()
        return found
    }
    private val web by lazy { OkHttpClient.Builder().callTimeout(8, TimeUnit.SECONDS).build() }
    private suspend fun scan(site: String): SiteBooking? = withContext(Dispatchers.IO) { runCatching {
        web.newCall(Request.Builder().url(site).header("User-Agent", "Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36").build()).execute().use { r ->
            if (!r.isSuccessful) return@runCatching null
            val src = r.body.source(); src.request(1_500_000); val html = src.buffer.snapshot(minOf(1_500_000L, src.buffer.size).toInt()).utf8()
            SiteBooking(links(html, r.request.url.toString()), whatsapp(html))
        }
    }.getOrNull() }

    private val anyUrl = Regex("""https?://[^\s"'<>()\\]+"""); private val skip = listOf(".js", ".css", ".png", ".jpg", ".jpeg", ".svg", ".webp", ".gif", ".woff", ".ico")
    private val anchor = Regex("""<a[^>]+href=["']([^"'#]+)["'][^>]*>(?:\s|<[^>]+>)*(book a table|book now|book|reserve a table|reserve|reservations|make a reservation)\b""", RegexOption.IGNORE_CASE)
    /** A booking system's link wins, then the site's own "Book" page. */
    fun links(html: String, base: String): BookingLink? {
        var best: BookingLink? = null; var top = -1
        for (m in anyUrl.findAll(html).take(4000)) {
            val s = m.value.replace("&amp;", "&").trimEnd('.', ',', ';'); val name = platform(s) ?: continue; val l = s.lowercase()
            if (skip.any { it + "?" in l || l.endsWith(it) }) continue
            // Widget scripts and API calls aren't pages you can book on.
            if ("/api/" in l || "widget.js" in l || "/static/" in l) continue
            val score = (if ("reserv" in l || "book" in l || "/r/" in l || "venue" in l) 2 else 0) + if ((Uri.parse(s).path?.length ?: 0) > 1) 1 else 0
            if (score >= top) { top = score; best = BookingLink(s, name) }
        }
        if (best != null) return best
        val href = anchor.find(html)?.groupValues?.get(1)?.replace("&amp;", "&") ?: return null
        if (href.lowercase().let { it.startsWith("mailto:") || it.startsWith("tel:") }) return null
        val u = runCatching { java.net.URI(base).resolve(href.trim()).toString() }.getOrNull() ?: return null
        return BookingLink(u, platform(u) ?: "their website")
    }
    private val chat = listOf("""wa\.me/\+?(\d{8,15})\b""", """(?:api|web)\.whatsapp\.com/send/?\?(?:[^"'\s<>]*&)?phone=\+?(\d{8,15})\b""", """whatsapp://send/?\?(?:[^"'\s<>]*&)?phone=\+?(\d{8,15})\b""").map { Regex(it) }
    /** The number a website's own WhatsApp button goes to. A share button has no number, so it isn't one. */
    fun whatsapp(html: String): String? { val t = html.replace("&amp;", "&").replace("%2B", "").replace("\\/", "/"); return chat.firstNotNullOfOrNull { it.find(t)?.groupValues?.get(1) } }

    /** Google Maps search for the place, which shows Google's own Reserve button where a venue takes bookings. */
    fun google(p: Place, near: String): String = "https://www.google.com/maps/search/?api=1&query=" + Uri.encode("${p.name} $near")
    /** The website and phone Chili's own page about the place has, when Apple has none. */
    var info: suspend (Place) -> Pair<String?, String?> = { null to null }
}

/** The ways to book it, found while you look: their own page, the phone, their site, Google. */
@Composable
fun TableChooser(place: Place?, onDismiss: () -> Unit) = SheetFor(place, onDismiss, Detent.Medium) { p ->
    val map = remember { AppleMapControl() }; var looking by remember { mutableStateOf(true) }
    var link by remember { mutableStateOf<BookingLink?>(null) }; var phone by remember { mutableStateOf<String?>(null) }; var site by remember { mutableStateOf<String?>(null) }
    // Apple's own page about it is asked through Apple's map.
    if (looking && !AppConfig.demo) Box(Modifier.size(1.dp).alpha(0f)) { AppleMap(emptyList(), LocalDark.current, Modifier.fillMaxSize(), map, still = true, start = MapRegion(p.lat, p.lng, 0.05, 0.05)) }
    LaunchedEffect(p.id) {
        if (!AppConfig.demo) {
            val apple = withTimeoutOrNull(6000) { map.lookup(p.id) }; val own = TableBooking.info(p)
            phone = apple?.phone?.ifEmpty { null } ?: own.second; site = (apple?.url?.ifEmpty { null } ?: own.first)?.let { if (it.startsWith("http")) it else "https://$it" }
            link = TableBooking.read(p, site).link
        }
        looking = false
    }
    if (looking) WaitingHere(Modifier.fillMaxWidth().height(320.dp)) else BookSheet(p, link, phone, site, TableBooking.google(p, p.area.ifEmpty { p.city }))
}

/** "Book <place>": one big, readable row per way to book, only the ones that exist. */
@Composable
fun BookSheet(place: Place, link: BookingLink?, phone: String?, site: String?, google: String?) {
    val c = LocalContext.current; val close = LocalDismiss.current
    @Composable fun row(icon: String, title: String, sub: String, tap: () -> Unit) = Row(Modifier.fillMaxWidth().pressable { close(); tap() }.emberSurface(corner(Corner.tile)).heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        IconCircleLabel(icon, 40.dp, ember = true)
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.headline, color = Ember.ink); if (sub.isNotEmpty()) Text(sub, style = Typo.secondary, color = Ember.ink.copy(alpha = 0.75f), maxLines = 1, overflow = TextOverflow.Ellipsis) }
        Icon(sf("chevron.right"), null, Modifier.size(17.dp), tint = Ember.ink3)
    }
    fun host(u: String) = Uri.parse(u).host ?: ""
    Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(Theme.margin.dp).padding(top = 8.dp).navigationBarsPadding(), Arrangement.spacedBy(12.dp)) {
        Text(L("Book %@", place.name), style = TypoStep.Section.style, color = Ember.ink, maxLines = 4)
        Text(if (link == null) L("They don't list an online booking page we can find.") else L("Chili never charges for this."), Modifier.padding(bottom = 4.dp), style = Typo.secondary, color = Ember.ink2)
        if (link != null) row("calendar.badge.plus", if (link.platform == "their website") L("Book on their website") else L("Book on %@", link.platform), host(link.url)) { Leave.web(c, link.url) }
        if (phone != null) row("phone.fill", L("Call to book"), phone) { Leave.app(c, "tel:" + phone.filter { it in "+0123456789" }) }
        if (site != null && site != link?.url) row("safari.fill", L("Their website"), host(site).removePrefix("www.")) { Leave.web(c, site) }
        if (google != null) row("magnifyingglass", L("Find a table on Google"), L("See open times")) { Leave.app(c, google) }
    }
}
