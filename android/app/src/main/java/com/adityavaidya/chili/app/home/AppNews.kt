package com.adityavaidya.chili.app.home

import android.content.Intent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.kit.*
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.install.model.UpdateAvailability
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.tasks.await
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request

/**
 * An update waiting in the store (AppNews in Growth.swift). Google Play says whether this phone can update; the
 * version's name comes from the same App Store lookup as the iPhone's, since both apps carry the same number and Play
 * only gives a build number.
 */
object AppNews {
    var available by mutableStateOf<String?>(null); private set
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    val version: String get() = BuildConfig.VERSION_NAME.substringBefore(" ").substringBefore("-")
    val storeUri get() = android.net.Uri.parse("https://play.google.com/store/apps/details?id=${ChiliApp.instance.packageName}")

    fun dismissUpdate() {
        available?.let { d.edit().putString("update.dismissed", it).apply() }
        available = null
    }

    /** At most once a day: what the store has, compared with this build. */
    suspend fun check() {
        if (AppConfig.demo) return
        val first = d.getLong("install.firstSeen", 0L)
        if (first == 0L) d.edit().putLong("install.firstSeen", System.currentTimeMillis()).apply()
        if (first == 0L || System.currentTimeMillis() - first < 86_400_000) return
        val last = d.getLong("update.checked", 0L)
        if (System.currentTimeMillis() - last < 86_400_000) {
            val v = d.getString("update.latest", null)
            if (v != null && newer(v, version) && d.getString("update.dismissed", null) != v) available = v
            return
        }
        // Only when Play has one for this phone: the iPhone's can come out first.
        val play = runCatching { AppUpdateManagerFactory.create(ChiliApp.instance).appUpdateInfo.await() }.getOrNull() ?: return
        if (play.updateAvailability() != UpdateAvailability.UPDATE_AVAILABLE) { d.edit().putLong("update.checked", System.currentTimeMillis()).remove("update.latest").apply(); return }
        val country = java.util.Locale.getDefault().country.ifEmpty { "us" }.lowercase()
        val v = withContext(Dispatchers.IO) {
            runCatching {
                OkHttpClient().newCall(Request.Builder().url("https://itunes.apple.com/lookup?id=6843389615&country=$country").build()).execute().use { r ->
                    json.decodeFromString<R>(r.body.string()).results.firstOrNull()?.version
                }
            }.getOrNull()
        } ?: return
        d.edit().putLong("update.checked", System.currentTimeMillis()).putString("update.latest", v).apply()
        if (newer(v, version) && d.getString("update.dismissed", null) != v) available = v
    }

    @Serializable private data class R(val results: List<App> = emptyList()) { @Serializable data class App(val version: String) }
    private val json = Json { ignoreUnknownKeys = true }

    /** "1.10" is newer than "1.9". */
    fun newer(a: String, than: String): Boolean {
        val x = a.split(".").map { it.toIntOrNull() ?: 0 }; val y = than.split(".").map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(x.size, y.size)) { val p = x.getOrElse(i) { 0 }; val q = y.getOrElse(i) { 0 }; if (p != q) return p > q }
        return false
    }
}

/** Home's top card: an update waiting in the store. It fades away when closed. */
@Composable
fun AppNewsCards(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    LaunchedEffect(Unit) { AppNews.check() }
    val v = AppNews.available
    AnimatedVisibility(v != null, modifier, enter = fadeIn(Weight.fade()), exit = fadeOut(Weight.fade())) {
        var shown by remember { mutableStateOf(v ?: "") }
        if (v != null) shown = v
        val shape = RoundedCornerShape(Corner.card.dp)
        Row(Modifier.fillMaxWidth().glass(shape).padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.Top) {
            Icon(sf("arrow.down.app.fill"), null, Modifier.size(26.dp), tint = Ember.link)
            Column(Modifier.weight(1f), Arrangement.spacedBy(8.dp)) {
                Text(L("Chili %@ is out", shown), style = Typo.headline, color = Ember.ink)
                Text(L("Fresh fixes and a few new tricks."), style = Typo.secondary, color = Ember.ink2)
                Box(Modifier.padding(top = 4.dp).height(34.dp).clip(androidx.compose.foundation.shape.CircleShape).emberFill(androidx.compose.foundation.shape.CircleShape)
                    .pressable { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, AppNews.storeUri).setPackage("com.android.vending")) }.onFailure { runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, AppNews.storeUri)) } } }
                    .padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
                    Text(L("Update"), style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Theme.onPrimary)
                }
            }
            Box(Modifier.size(30.dp).glass(androidx.compose.foundation.shape.CircleShape, shadow = false).pressable { AppNews.dismissUpdate() }.semantics { contentDescription = L("Dismiss") }, contentAlignment = Alignment.Center) {
                Icon(sf("xmark"), null, Modifier.size(12.dp), tint = Ember.ink2)
            }
        }
    }
}
