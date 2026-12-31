package com.adityavaidya.chili.app.year

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Leave
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

/** What was shared, as the server counts it (ShareSeen.swift). Links to lists, guides and invites are counted by the people they bring. */
enum class ShareWhat { visit, passport, hottakes, goal, taste, trip, type, other }

/** A count on the server, never who, which place or where it went. Nothing waits for it and nothing shows if it fails. */
object ShareSeen {
    enum class Did { sent, saved, opened }
    @Serializable private data class Body(val what: String, val did: String, val first: Boolean, val alert: Boolean)
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    /** When this phone last shared a card. */
    val last: Instant? get() = d.getLong("share.last", 0).takeIf { it > 0 }?.let(Instant::ofEpochMilli)
    /** The weekly note about a card worth sharing hears of it (Push is A's). */
    var onShared: () -> Unit = {}

    fun count(what: ShareWhat, did: Did, alert: Boolean = false) {
        if (AppConfig.demo) return
        if (did != Did.opened) { d.edit().putLong("share.last", System.currentTimeMillis()).apply(); onShared() }
        val me = Session.user?.id ?: return
        // This person's first this week, so people can be counted apart from cards.
        var first = false
        if (did != Did.opened) {
            val week = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY)).atStartOfDay(ZoneId.systemDefault()).toEpochSecond()
            first = d.getLong("share.week.$me", 0) != week; d.edit().putLong("share.week.$me", week).apply()
        }
        scope.launch { runCatching { Api.send("POST", "/shared", Api.body(Body(what.name, did.name, first, alert))) } }
    }
}

/**
 * One share sheet that gives every app what it can use (RichShare.swift): the picture with the words and the link beside it. Instagram takes
 * only the picture, so picking it puts the link on the clipboard for a Link sticker.
 */
object RichShare {
    fun present(c: Context, image: Bitmap?, url: String?, text: String, title: String, counts: ShareWhat? = null, alert: Boolean = false, sent: (() -> Unit)? = null) {
        val words = listOfNotNull(text.ifEmpty { null }, url?.takeIf { it !in text }).joinToString(" ")
        val i = Intent(Intent.ACTION_SEND).putExtra(Intent.EXTRA_TITLE, title)
        if (words.isNotEmpty()) i.putExtra(Intent.EXTRA_TEXT, words)
        if (image != null) { val u = Leave.file(c, image, "chili"); i.setType("image/png").putExtra(Intent.EXTRA_STREAM, u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).clipData = ClipData.newRawUri(null, u) } else i.type = "text/plain"
        open(c, i) { app ->
            if (image != null && url != null && app.contains("instagram")) { Leave.copy(c, url); Store.banner = L("Link copied. Add a Link sticker in Instagram to make it tappable.") }
            if (counts != null) ShareSeen.count(counts, ShareSeen.Did.sent, alert); sent?.invoke()
        }
    }
    /** A file, a video say, by its own type. */
    fun file(c: Context, uri: Uri, type: String, counts: ShareWhat) =
        open(c, Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION).apply { clipData = ClipData.newRawUri(null, uri) }) { ShareSeen.count(counts, ShareSeen.Did.sent) }

    private const val PICKED = "com.adityavaidya.chili.SHARED"
    private var waiting: BroadcastReceiver? = null
    /** Android says which app was picked, and says nothing when the sheet is closed: closing it isn't sharing. */
    private fun open(c: Context, i: Intent, picked: (app: String) -> Unit) {
        val app = c.applicationContext
        waiting?.let { runCatching { app.unregisterReceiver(it) } }
        val r = object : BroadcastReceiver() {
            override fun onReceive(context: Context, got: Intent) {
                runCatching { app.unregisterReceiver(this) }; waiting = null
                @Suppress("DEPRECATION") val name = got.getParcelableExtra<android.content.ComponentName>(Intent.EXTRA_CHOSEN_COMPONENT)
                picked(name?.packageName?.lowercase() ?: "")
            }
        }
        waiting = r
        // Android 13 wants it said that only Chili may answer; before that, the intent names Chili's own package.
        if (Build.VERSION.SDK_INT >= 33) app.registerReceiver(r, IntentFilter(PICKED), Context.RECEIVER_NOT_EXPORTED) else @Suppress("UnspecifiedRegisterReceiverFlag") app.registerReceiver(r, IntentFilter(PICKED))
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
        val back = PendingIntent.getBroadcast(app, 0, Intent(PICKED).setPackage(app.packageName), flags)
        runCatching { c.startActivity(Intent.createChooser(i, null, back.intentSender).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
}

/** A picture into the phone's photos, and whether it got there. Before Android 10 that needs a permission Chili doesn't ask for. */
object PhotoSaver {
    enum class End { saved, notAllowed, failed }
    suspend fun save(c: Context, image: Bitmap): End = withContext(Dispatchers.IO) {
        if (Build.VERSION.SDK_INT < 29) return@withContext End.notAllowed
        val r = c.contentResolver; val v = android.content.ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "chili-${System.currentTimeMillis()}.png"); put(MediaStore.Images.Media.MIME_TYPE, "image/png"); put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Chili"); put(MediaStore.Images.Media.IS_PENDING, 1)
        }
        val u = runCatching { r.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, v) }.getOrNull() ?: return@withContext End.failed
        val ok = runCatching { r.openOutputStream(u)!!.use { image.compress(Bitmap.CompressFormat.PNG, 100, it) } }.getOrDefault(false)
        if (!ok) { runCatching { r.delete(u, null, null) }; return@withContext End.failed }
        v.clear(); v.put(MediaStore.Images.Media.IS_PENDING, 0); runCatching { r.update(u, v, null, null) }; End.saved
    }
}

/** Something drawn at a fixed size, shown as large as there's room for: a preview of a card is the card itself. */
@Composable
fun Preview(width: Int, height: Int, modifier: Modifier = Modifier, content: @Composable () -> Unit) = BoxWithConstraints(modifier, Alignment.Center) {
    val k = minOf(maxWidth.value / width, maxHeight.value / height); val d = LocalDensity.current
    CompositionLocalProvider(LocalDensity provides Density(d.density * k, 1f)) { Box(Modifier.requiredSize(width.dp, height.dp)) { content() } }
}
