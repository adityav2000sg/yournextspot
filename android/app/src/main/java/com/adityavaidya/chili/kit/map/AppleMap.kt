package com.adityavaidya.chili.kit.map

import android.annotation.SuppressLint
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.webkit.WebViewAssetLoader
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.kit.L10n
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import java.time.Instant
import java.util.concurrent.atomic.AtomicInteger

/**
 * Apple's map, as on the iPhone. Apple's terms let its places be shown only on Apple's map, so Android draws Apple's map
 * with MapKit JS in a web view served from the app's own files (the origin the server's token is made for), and asks
 * Apple's search through that same map. With the server switch off (no Maps key yet), [MapKitToken.on] is false and the
 * caller shows the old map instead.
 */
object MapKitToken {
    @Serializable private data class Answer(val on: Boolean = false, val token: String? = null, val until: String? = null)

    private val lock = Mutex()
    private var token: String? = null
    private var until: Instant = Instant.EPOCH
    /** Null until the server has answered once. */
    var on by mutableStateOf<Boolean?>(null)
        private set
    /** Test pictures without the web map, which can take the emulator down. */
    fun closeForDemo() { if (com.adityavaidya.chili.core.AppConfig.demo) on = false }

    suspend fun get(): String? = lock.withLock {
        if (token != null && until.isAfter(Instant.now().plusSeconds(120))) return token
        val a = runCatching { Api.call<Answer>("GET", "/mapkit/token") }.getOrNull() ?: return null
        on = a.on
        token = a.token.takeIf { a.on }
        until = a.until?.let { runCatching { Instant.parse(it) }.getOrNull() } ?: Instant.now().plusSeconds(600)
        token
    }
}

/** A pin as the app draws it (PinArt): the page only places it, foot on the spot. [size] is the head, in points. */
data class MapPin(
    val id: String, val lat: Double, val lng: Double, val face: com.adityavaidya.chili.kit.art.PinFace, val size: Float = 30f,
    val title: String = "", val on: Boolean = false, val cluster: Boolean = true,
)

@Serializable private data class PinOut(
    val id: String, val lat: Double, val lng: Double, val art: String, val w: Float, val h: Float, val below: Float,
    val title: String, val on: Boolean, val cluster: Boolean, val sig: String,
)

data class MapRegion(val lat: Double, val lng: Double, val dLat: Double, val dLng: Double)

/** One of Apple's places from a search. */
@Serializable
data class ApplePlace(
    val id: String? = null, val name: String = "", val lat: Double = 0.0, val lng: Double = 0.0, val address: String = "",
    val city: String = "", val country: String = "", val category: String = "", val area: String = "",
    val street: String = "", val region: String = "", val url: String = "", val phone: String = "", val postcode: String = "",
)

/** One of Apple's suggestions while typing. */
@Serializable
data class AppleSuggestion(val lines: List<String> = emptyList(), val lat: Double? = null, val lng: Double? = null)

/** What a screen holds to drive its map: move it and search Apple's places through it. */
class AppleMapControl {
    internal var web: WebView? = null
    internal val asks = HashMap<Int, CompletableDeferred<String>>()
    private val next = AtomicInteger(1)
    internal var ready = false
    private val waiting = ArrayList<String>()

    internal fun run(js: String) {
        val w = web
        if (w == null || !ready) { waiting += js; return }
        w.evaluateJavascript(js, null)
    }
    internal fun flush() { val list = waiting.toList(); waiting.clear(); list.forEach { run(it) } }

    fun show(region: MapRegion, animated: Boolean = true) =
        run("chili.region(${region.lat},${region.lng},${region.dLat},${region.dLng},$animated)")

    private suspend fun ask(js: (Int) -> String): String? {
        val n = next.getAndIncrement()
        val d = CompletableDeferred<String>()
        asks[n] = d
        run(js(n))
        return withTimeoutOrNull(12_000) { d.await() }.also { asks.remove(n) }
    }
    private fun q(s: String) = Json.encodeToString(String.serializer(), s)

    /** Apple's places for some words, around [near] ([span] degrees; 0 means anywhere). Null when Apple didn't answer. */
    suspend fun search(text: String, near: MapRegion, span: Double = 0.0, food: Boolean = true): List<ApplePlace>? {
        val got = ask { n -> "chili.search($n,${q(text)},${near.lat},${near.lng},$span,$food)" } ?: return null
        if (got == "null") return null
        return runCatching { json.decodeFromString<List<ApplePlace>>(got) }.getOrNull()
    }

    suspend fun complete(text: String, near: MapRegion): List<AppleSuggestion> =
        runCatching { json.decodeFromString<List<AppleSuggestion>>(ask { n -> "chili.complete($n,${q(text)},${near.lat},${near.lng})" } ?: "[]") }.getOrDefault(emptyList())

    /** Where a town or area is, to look round it. */
    suspend fun geocode(text: String): ApplePlace? =
        runCatching { json.decodeFromString<List<ApplePlace>>(ask { n -> "chili.geocode($n,${q(text)})" } ?: "[]").firstOrNull() }.getOrNull()

    /** What's at a point: its city, country, neighbourhood. Null when Apple didn't answer. */
    suspend fun reverse(lat: Double, lng: Double): ApplePlace? =
        runCatching { json.decodeFromString<List<ApplePlace>>(ask { n -> "chili.reverse($n,$lat,$lng)" } ?: "[]").firstOrNull() }.getOrNull()

    /** Minutes from one point to another, walking or driving. Null when Apple didn't answer. */
    suspend fun eta(lat: Double, lng: Double, toLat: Double, toLng: Double, walk: Boolean): Double? =
        ask { n -> "chili.eta($n,$lat,$lng,$toLat,$toLng,$walk)" }?.toDoubleOrNull()

    /** Everything of some kinds around a point ([cats]: Apple's category names, such as Restaurant or Cafe). Null when Apple didn't answer. */
    suspend fun nearby(lat: Double, lng: Double, radius: Double, cats: List<String>): List<ApplePlace>? {
        val list = Json.encodeToString(kotlinx.serialization.builtins.ListSerializer(String.serializer()), cats)
        val got = ask { n -> "chili.nearby($n,$lat,$lng,$radius,$list)" } ?: return null
        if (got == "null") return null
        return runCatching { json.decodeFromString<List<ApplePlace>>(got) }.getOrNull()
    }

    /** One place by Apple's own id. */
    suspend fun lookup(id: String): ApplePlace? {
        val got = ask { n -> "chili.lookup($n,${q(id)})" } ?: return null
        if (got == "null") return null
        return runCatching { json.decodeFromString<ApplePlace>(got) }.getOrNull()
    }

    companion object { internal val json = Json { ignoreUnknownKeys = true } }
}

@SuppressLint("SetJavaScriptEnabled")
@Composable
fun AppleMap(
    pins: List<MapPin>,
    dark: Boolean,
    modifier: Modifier = Modifier,
    control: AppleMapControl = remember { AppleMapControl() },
    start: MapRegion? = null,
    topInset: Dp = 0.dp,
    bottomInset: Dp = 0.dp,
    onTap: (String) -> Unit = {},
    onHold: (Double, Double) -> Unit = { _, _ -> },
    onRegion: (MapRegion) -> Unit = {},
    onFailed: () -> Unit = {},
    /** A picture of the street, not a map to move: no touches, no other places on it. */
    still: Boolean = false,
) {
    val tap by rememberUpdatedState(onTap)
    val hold by rememberUpdatedState(onHold)
    val moved by rememberUpdatedState(onRegion)
    val failed by rememberUpdatedState(onFailed)
    val main = remember { Handler(Looper.getMainLooper()) }
    var tokenAsked by remember { mutableStateOf(0) }

    AndroidView(
        modifier = modifier,
        factory = { context ->
            val loader = WebViewAssetLoader.Builder()
                .addPathHandler("/assets/", WebViewAssetLoader.AssetsPathHandler(context))
                .build()
            WebView(context).apply {
                setBackgroundColor(Color.TRANSPARENT)
                // Drawn on a surface of its own: under rounded corners and the tab bar's glass, Android closes the app otherwise.
                setLayerType(android.view.View.LAYER_TYPE_HARDWARE, null)
                if (still) { isClickable = false; isFocusable = false; setOnTouchListener { _, _ -> true } }
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.allowFileAccess = false
                settings.allowContentAccess = false
                isVerticalScrollBarEnabled = false
                isHorizontalScrollBarEnabled = false
                overScrollMode = WebView.OVER_SCROLL_NEVER
                webViewClient = object : WebViewClient() {
                    override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse? =
                        loader.shouldInterceptRequest(request.url)
                    // Nothing on the map opens another page inside it.
                    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                        request.url.host != "appassets.androidplatform.net"
                }
                addJavascriptInterface(object {
                    @JavascriptInterface fun language(): String = L10n.language
                    @JavascriptInterface fun needToken() { main.post { tokenAsked++ } }
                    @JavascriptInterface fun ready() { main.post { control.ready = true; control.flush() } }
                    @JavascriptInterface fun failed(status: String) { main.post { failed() } }
                    @JavascriptInterface fun tapped(id: String) { main.post { tap(id) } }
                    @JavascriptInterface fun held(lat: Double, lng: Double) { main.post { hold(lat, lng) } }
                    @JavascriptInterface fun region(lat: Double, lng: Double, dLat: Double, dLng: Double) {
                        main.post { moved(MapRegion(lat, lng, dLat, dLng)) }
                    }
                    @JavascriptInterface fun results(ask: Int, json: String) { main.post { control.asks.remove(ask)?.complete(json) } }
                }, "ChiliBridge")
                control.web = this
                loadUrl("https://appassets.androidplatform.net/assets/mapkit/map.html")
            }
        },
        onRelease = { it.destroy(); control.web = null; control.ready = false },
    )

    LaunchedEffect(tokenAsked) {
        if (tokenAsked == 0) return@LaunchedEffect
        val t = MapKitToken.get()
        if (t == null) { failed(); return@LaunchedEffect }
        control.web?.evaluateJavascript("chiliToken(${Json.encodeToString(String.serializer(), t)})", null)
    }
    LaunchedEffect(dark, topInset, bottomInset) {
        control.run("chili.look($dark,${topInset.value},${bottomInset.value})")
    }
    LaunchedEffect(still) { if (still) control.run("chili.still()") }
    LaunchedEffect(start) { start?.let { control.show(it, animated = false) } }
    LaunchedEffect(pins, dark) {
        val out = pins.map {
            val art = com.adityavaidya.chili.kit.art.PinArt.dataUrl(it.face, it.size, dark)
            val a = com.adityavaidya.chili.kit.art.PinArt
            PinOut(it.id, it.lat, it.lng, art, it.size * 2, a.height(it.size) + a.ABOVE + a.BELOW, a.BELOW, it.title, it.on, it.cluster,
                "${it.face}|${it.size}|$dark|${it.on}|${it.lat}|${it.lng}")
        }
        control.run("chili.pins(${AppleMapControl.json.encodeToString(ListSerializer(PinOut.serializer()), out)})")
    }
}
