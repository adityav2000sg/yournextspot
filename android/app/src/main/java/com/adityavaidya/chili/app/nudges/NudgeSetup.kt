package com.adityavaidya.chili.app.nudges

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Settings
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.adityavaidya.chili.app.home.NextUp
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.app.past.dayWords
import com.adityavaidya.chili.app.profile.ProfileParts
import com.adityavaidya.chili.app.profile.SettingsSection
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import kotlinx.coroutines.launch

/** Fills the doors other screens left for notes, once at start (SpotsSetup). */
object NudgeSetup {
    fun start() {
        Links.tripLogged = { p -> Trips.logged(p) }
        Links.nudgeLogged = { p -> NudgeBook.logged(p) }
        Links.hitSince = { ids, on -> HitSince.set(ids, on) }
        com.adityavaidya.chili.core.ChatPlans.schedule = { p, at, booking -> MorningAfter.schedule(p, at, at, booking, com.adityavaidya.chili.core.ChatPlans.chat(p, at)) }
        com.adityavaidya.chili.core.ChatPlans.cancel = { id -> MorningAfter.cancel(id) }
        CalendarWatch.comingUp = { p, booking, start, end, quiet ->
            TableTonight.plan(p, booking, start, end)
            if (!quiet) TableTonight.ask(p, booking, start, end)
        }
        CalendarWatch.tell = { b -> calendarFinds(b) }
        NextUp.walkPastOn = { WalkPast.enabled }
        NextUp.turnOnWalkPast = { WalkPast.turn(true) }
        NextUp.walkPastRefused = { defaults.getBoolean("walkPast.asked", false) && !Here.allowed }
        ProfileParts.notifications = { NotificationsPageBody() }
        WalkPast.wake()
        NudgeBook.settle()
        FriendWatch.schedule()
    }

    /** You're leaving Chili: the notes for later carry what's true now. */
    fun leaving() {
        if (AppConfig.demo) return
        MonthRecap.schedule(Store.visits)
        TableTonight.refresh()
        WalkPast.sync()
        FriendWatch.markSeen()
    }

    /** Sign-out: nothing about the last person's spots arrives later. */
    fun signedOut() { AlertLine.removeAll(); NudgeBook.reset(); FriendWatch.reset() }

    /** Bookings found in your calendar: one note for all of them. */
    private suspend fun calendarFinds(b: List<CalendarWatch.Booking>) {
        val first = b.firstOrNull() ?: return
        if (!NudgeBook.may(NotifyKind.howWasIt) || !defaults.getBoolean("onboarded", false)) return
        // With Chili open they're on the page already, and the question about notifications has its own moment, after a log.
        val now = android.app.ActivityManager.RunningAppProcessInfo().also { android.app.ActivityManager.getMyMemoryState(it) }
        if (now.importance == android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND) return
        val title = if (b.size == 1) L("You went to %@", first.place.name) else L("%lld spots from your calendar", b.size)
        val second = b[minOf(1, b.size - 1)].place.name
        val body = if (b.size == 1) L("On %@. How was it? Add it to your map.", first.at.dayWords)
            else if (b.size > 2) L("%@ and %@ and more are waiting to go on your map.", first.place.name, second)
            else L("%@ and %@ are waiting to go on your map.", first.place.name, second)
        // One booking: tapping opens its log screen on the booking's date, and it can be rated from the note. Several: the calendar list.
        val info = if (b.size == 1) mapOf("kind" to "calendar", "place" to Api.json.encodeToString(Place.serializer(), first.place),
            "date" to first.at.epochSecond.toString(), "booking" to first.id) else mapOf("kind" to "calendar")
        AlertLine.add(AlertNote("calendar-${first.id}", title, body, "calendar", if (b.size == 1) AlertLine.rateCategory else null, info = info))
    }
}

// MARK: - Profile > Notifications

private fun openNoteSettings(c: Context) = runCatching {
    c.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, c.packageName).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}
private fun openAppSettings(c: Context) = runCatching {
    c.startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", c.packageName, null)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
}

@Composable
fun NotificationsPageBody() {
    val c = LocalContext.current
    val scope = rememberCoroutineScope()
    var looks by remember { mutableIntStateOf(0) }
    LifecycleResumeEffect(Unit) { looks++; onPauseOrDispose { } }
    val needsSettings = remember(looks, WalkPast.enabled) { WalkPast.needsSettings }
    val off = remember(looks) { !AlertLine.allowed && defaults.getBoolean("alerts.asked", false) }
    Column(verticalArrangement = Arrangement.spacedBy(32.dp)) {
        // Smart nudges.
        SettingsSection(L("Nudges"), L("How was it? after you've settled into a restaurant, café or bar. A heads-up when you're steps from a spot on your hit list or an old favourite in another city, and a hello when you land somewhere new. Your phone does the watching; where you are never leaves it."),
            rows = listOfNotNull<@Composable () -> Unit>(
                { ToggleRow(L("Smart nudges"), WalkPast.enabled) { on -> if (on) defaults.edit().putBoolean("walkPast.asked", true).apply(); WalkPast.turn(on); looks++ } },
                if (needsSettings) ({ TextLink(L("Allow location “Always” in Settings"), chevron = false) { openAppSettings(c) } }) else null,
            ))
        var on by remember { mutableStateOf(NotifyKind.entries.associateWith { Notify.enabled(it) }) }
        var alerts by remember { mutableStateOf(FriendAlert.entries.associateWith { it.on }) }
        val rows = mutableListOf<@Composable () -> Unit>()
        if (off) rows += { TextLink(L("Turned off. Tap to allow it in Settings"), chevron = false) { openNoteSettings(c) } }
        for (k in NotifyKind.entries) {
            if (k == NotifyKind.walkPast) continue
            // Before a table reads the calendar: with no way to it, the switch would do nothing.
            if (k == NotifyKind.table && !com.adityavaidya.chili.app.pro.FreeRules.calendar) continue
            rows += {
                ToggleRow(k.title, on[k] ?: true, subtitle = k.detail) { v ->
                    on = on + (k to v); Notify.set(k, v); if (!v) NudgeBook.off(k)
                    if (v) scope.launch { Trips.ask() }
                    if (k == NotifyKind.friends) scope.launch { Links.pushUpload() }
                }
            }
            // What's in Friends, one by one.
            if (k == NotifyKind.friends && on[k] != false) for (a in FriendAlert.entries) rows += {
                ToggleRow(a.title, alerts[a] ?: true, Modifier.padding(start = 20.dp)) { v -> alerts = alerts + (a to v); a.set(v); scope.launch { Links.pushUpload() } }
            }
        }
        SettingsSection(L("Notifications"), L("About one a week from Chili, plus news from friends, your bookings, a new city and how it was. A kind you leave alone goes quiet by itself."), rows = rows)
    }
}
