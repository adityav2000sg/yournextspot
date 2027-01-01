package com.adityavaidya.chili.app.nudges

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.MainActivity
import com.adityavaidya.chili.R
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.kit.L
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString

/*
 * AlertLine.swift and the notification half of Trips.swift and NotificationArt.swift: every note Chili leaves on this phone.
 * Android has no notification centre that holds notes for later, so the ones for later wait here, each with an alarm.
 */

/** One note: shown now, or at `at` (milliseconds). `channel` is iOS's thread, `category` its actions. */
@Serializable
data class AlertNote(
    val id: String, val title: String, val body: String, val channel: String,
    val category: String? = null, val subtitle: String? = null,
    val info: Map<String, String> = emptyMap(), val at: Long? = null,
)

object AlertLine {
    const val walkCategory = "walk-past"
    const val tripCategory = "trip"
    const val rateCategory = "how-was-it"
    private const val fire = "com.adityavaidya.chili.alert.FIRE"
    const val act = "com.adityavaidya.chili.alert.ACT"
    const val open = "com.adityavaidya.chili.alert.OPEN"

    private val ctx: Context get() = ChiliApp.instance
    private val waiting get() = ctx.getSharedPreferences("chili.alerts", 0)
    private val alarms get() = ctx.getSystemService(AlarmManager::class.java)

    /** Chili may show notes: switched on for the app, and on Android 13 and later, allowed. */
    val allowed: Boolean get() = NotificationManagerCompat.from(ctx).areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 33 || ctx.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)

    fun add(n: AlertNote) {
        val at = n.at
        if (at == null || at <= System.currentTimeMillis() + 1000) { drop(n.id); post(n); return }
        waiting.edit().putString(n.id, Api.json.encodeToString(n)).apply()
        arm(n.id, at)
    }

    /** Taken back before it arrived. */
    fun remove(ids: List<String>) {
        if (ids.isEmpty()) return
        val e = waiting.edit()
        for (id in ids) { e.remove(id); alarms?.cancel(alarm(id)) }
        e.apply()
    }

    /** Sign-out: nothing about the last person's spots arrives later. */
    fun removeAll() {
        remove(waiting.all.keys.toList())
        NotificationManagerCompat.from(ctx).cancelAll()
    }

    /** Still waiting, for whoever asks what's planned. */
    fun pending(): List<AlertNote> = waiting.all.values.mapNotNull { (it as? String)?.let { s -> runCatching { Api.json.decodeFromString<AlertNote>(s) }.getOrNull() } }

    /** Its alarm went off. */
    internal fun fired(id: String) {
        val n = waiting.getString(id, null)?.let { runCatching { Api.json.decodeFromString<AlertNote>(it) }.getOrNull() } ?: return
        drop(id)
        post(n)
    }

    /** After the phone restarts every alarm is gone: set them again, and show what came due meanwhile. */
    internal fun rearm() {
        for (n in pending()) { val at = n.at ?: 0; if (at <= System.currentTimeMillis()) fired(n.id) else arm(n.id, at) }
    }

    private fun drop(id: String) { waiting.edit().remove(id).apply() }

    private fun alarm(id: String): PendingIntent =
        PendingIntent.getBroadcast(ctx, id.hashCode(), Intent(ctx, AlertReceiver::class.java).setAction(fire).putExtra("id", id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    private fun arm(id: String, at: Long) {
        // Not to the minute: Android lets an app wake the phone exactly only with a permission Chili doesn't need.
        runCatching { alarms?.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(id)) }
    }

    // MARK: Showing one

    private fun channel(id: String) {
        val m = ctx.getSystemService(NotificationManager::class.java) ?: return
        if (m.getNotificationChannel(id) != null) return
        val name = when (id) {
            "nudges" -> L("How was it?"); "walk-past" -> L("Walking past your hit list"); "plans" -> L("Before a table")
            "recap" -> L("Your best of the month"); "friends" -> L("Friends"); "trip" -> L("Landing somewhere new")
            "calendar" -> L("From your calendar"); "outings" -> L("Friends"); else -> "Chili"
        }
        m.createNotificationChannel(NotificationChannel(id, name, NotificationManager.IMPORTANCE_DEFAULT))
    }

    private fun intent(n: AlertNote, action: String): Intent = Intent(ctx, MainActivity::class.java).setAction(open)
        .putExtra("id", n.id).putExtra("action", action).putExtra("info", Api.json.encodeToString(n.info))
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    private fun opens(n: AlertNote, action: String): PendingIntent =
        PendingIntent.getActivity(ctx, (n.id + action).hashCode(), intent(n, action), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    /** Answered on the note itself: nothing opens. */
    private fun answers(n: AlertNote, action: String): PendingIntent =
        PendingIntent.getBroadcast(ctx, (n.id + action).hashCode(),
            Intent(ctx, AlertReceiver::class.java).setAction(act).putExtra("id", n.id).putExtra("action", action).putExtra("info", Api.json.encodeToString(n.info)),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

    fun post(n: AlertNote) {
        if (!allowed) return
        channel(n.channel)
        val b = NotificationCompat.Builder(ctx, n.channel)
            .setSmallIcon(R.drawable.ios_news_c)
            .setColor(0xFFA3172B.toInt())
            .setContentTitle(n.title).setContentText(n.body)
            .setAutoCancel(true)
            .setContentIntent(opens(n, "open"))
            .setGroup(n.channel)
        n.subtitle?.takeIf { it.isNotEmpty() }?.let { b.setSubText(it) }
        when (n.category) {
            // "How was it?": open it and give it a verdict without opening Chili. Tapping the note still opens the log.
            rateCategory -> {
                val big = RemoteViews(ctx.packageName, R.layout.alert_rate)
                big.setTextViewText(R.id.title, n.title); big.setTextViewText(R.id.body, n.body)
                for ((r, view) in listOf(Rating.Obsessed to R.id.rate5, Rating.GoBack to R.id.rate4, Rating.Solid to R.id.rate3, Rating.Meh to R.id.rate2, Rating.Never to R.id.rate1)) {
                    big.setTextViewText(view, r.word)
                    big.setOnClickPendingIntent(view, answers(n, "rate-${r.raw}"))
                }
                b.setStyle(NotificationCompat.DecoratedCustomViewStyle()).setCustomBigContentView(big)
            }
            walkCategory -> {
                b.setStyle(NotificationCompat.BigTextStyle().bigText(n.body))
                b.addAction(0, L("Take me there"), opens(n, "go"))
                b.addAction(0, L("Not today"), answers(n, "snooze"))
            }
            tripCategory -> {
                b.setStyle(NotificationCompat.BigTextStyle().bigText(n.body))
                b.addAction(0, L("See the list"), opens(n, "open"))
            }
            else -> b.setStyle(NotificationCompat.BigTextStyle().bigText(n.body))
        }
        runCatching { NotificationManagerCompat.from(ctx).notify(n.id.hashCode(), b.build()) }
    }

    /** A verdict was given on it: it goes. */
    internal fun clear(id: String) { NotificationManagerCompat.from(ctx).cancel(id.hashCode()) }
}

/** Alarms for notes that were waiting, answers given on a note, and the phone starting up again. */
class AlertReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AlertLine.act -> {
                val id = intent.getStringExtra("id") ?: return
                val info = intent.getStringExtra("info")?.let { runCatching { Api.json.decodeFromString<Map<String, String>>(it) }.getOrNull() } ?: emptyMap()
                AlertLine.clear(id)
                Trips.answered(id, intent.getStringExtra("action") ?: return, info)
            }
            else -> intent.getStringExtra("id")?.let(AlertLine::fired)
        }
    }
}

/** The phone started again, or Chili was updated: every alarm and watched place is gone, so they're set again. */
class AlertBoot : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_BOOT_COMPLETED && intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        AlertLine.rearm(); WalkPast.wake()
    }
}
