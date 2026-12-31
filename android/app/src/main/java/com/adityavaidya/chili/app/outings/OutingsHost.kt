package com.adityavaidya.chili.app.outings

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
import com.adityavaidya.chili.app.chats.ChatStage
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.json.*
import com.adityavaidya.chili.app.friends.*

/*
 * What shared visits do on the app's root (YourNextSpotApp.swift): a tag opens by itself once, a guest link becomes a visit, everyone's
 * verdicts turn over once yours is in, and friends' news arrives within seconds.
 */
object GuestVisit {
    private const val key = "outing.waiting"
    private val prefs get() = com.adityavaidya.chili.ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    val waiting: String? get() = prefs.getString(key, null)
    private var claiming = false

    /** A guest link opened: https://…/o/TOKEN. Signed out or still setting up, it waits. True when it was one. */
    fun link(uri: android.net.Uri, onboarding: Boolean): Boolean {
        val p = uri.pathSegments; val token = (if (uri.host == "outing") p.firstOrNull() else if (p.firstOrNull() == "o") p.getOrNull(1) else null) ?: return false
        if ((Api.token == null && !AppConfig.demo) || onboarding) {
            prefs.edit().putString(key, token).apply()
            if (Api.token == null && !onboarding) Store.banner = L("Sign in from your profile and their visit will be waiting.")
        } else claim(token)
        return true
    }

    /** Opens its shared visit to add your rating, or the server's words when it can't. Kept until the server has answered (`again`: by itself, later). */
    fun claim(token: String, again: Boolean = false) {
        if ((Api.token == null && !AppConfig.demo) || claiming) return
        claiming = true
        if (!AppConfig.demo) prefs.edit().putString(key, token).apply()
        Store.scope.launch {
            val r = try { OutingStore.claim(token) } finally { claiming = false }
            if (r.unsent) { if (!again) r.error?.let(Store::fail); return@launch }
            if (waiting == token) prefs.edit().remove(key).apply()
            // Come up by itself while you're in the middle of something: it's in Waiting on you.
            if (again && SomethingOpen.now) { Store.pullFriends(); return@launch }
            if (r.outingId != null) { Store.pullFriends(); AppRouter.openOuting = r.outingId } else r.error?.let(Store::fail)
        }
    }
}

/** Invitations that were already waiting when one opened. A new one still opens by itself. */
private var held = setOf<String>()

/** A friend tagged you on a visit in the last week and you haven't seen it: open it, once. If something else is up, it waits for the next check. */
private suspend fun openNewOutingInvite() {
    if (AppConfig.demo || Session.user == null || Api.token == null) return
    OutingStore.load()
    val o = OutingInviteNudge.next(OutingStore.invites.filter { it.id !in held }) ?: return
    val free = { AppRouter.openOuting == null && !AppRouter.quickLog && !AppRouter.openCalendar && AppRouter.fullCard == null && !AppRouter.stack(AppRouter.showing).hidesTabBar }
    SomethingOpen.byItself(free) { OutingInviteNudge.opened(o.id); held = held + OutingStore.invites.map { it.id }; AppRouter.openOuting = o.id }
}

/** Inside the tabs, past setup. `resumed`: Chili is on screen. */
@Composable
fun OutingsHost(resumed: Boolean) {
    val r = AppRouter
    OutingInviteSheet(r.openOuting) { r.openOuting = null }
    RevealSheet(r.reveal) { r.reveal = null }
    com.adityavaidya.chili.app.friends.InviteAskHost()
    com.adityavaidya.chili.app.chats.ShareInSheet()
    com.adityavaidya.chili.app.chats.SendPlaceSheet(ChatStage.sending) { ChatStage.sending = null }
    // Chats: whether they're open where you are, and what's new, while Chili is on screen.
    LaunchedEffect(Session.user?.id, resumed) { ChatStage.on = resumed; if (!resumed) return@LaunchedEffect
        while (true) { ChatCountry.look(); Chats.load(); if (AppConfig.demo) return@LaunchedEffect; Chats.flush(); ChatTrips.flush(); ReelInbox.load(); delay(30_000) } }
    // "Add photos, dishes and the bill", from a question or an invite: the full card for that visit.
    LaunchedEffect(r.fullCard) { val f = r.fullCard ?: return@LaunchedEffect; r.fullCard = null
        val v = f.visitId?.let { id -> Store.visits.firstOrNull { it.id == id } }; val o = f.outingId?.let { OutingStore.byId[it] }; val p = v?.place ?: o?.place?.place ?: f.place ?: return@LaunchedEffect
        com.adityavaidya.chili.app.log.LogFormDoors.open(com.adityavaidya.chili.app.log.LogFormStart(p, editing = v, date = f.date, joining = if (v == null) o else null)) }
    var all by remember { mutableStateOf(false) }
    Sheet(all, { all = false }) { WaitingAllView(WaitingInbox.openImports) }
    SideEffect { com.adityavaidya.chili.app.home.HomeDoors.onYourPlate = { m -> OnYourPlate(m, WaitingInbox.openImports) { all = true } } }
    LaunchedEffect(Session.user?.id, resumed) { if (!resumed) return@LaunchedEffect; GuestVisit.waiting?.let { GuestVisit.claim(it) }; delay(2500); openNewOutingInvite() }
    // Within seconds when something about your people changed: a new friend, a tag, their visit.
    LaunchedEffect(resumed) {
        if (!resumed || AppConfig.demo) return@LaunchedEffect
        while (true) {
            val b = Pulse.beat()
            // Just opened: Chili's own first load goes ahead, and nothing opens over the launch.
            if (b.first) delay(3000)
            if (b.changed || Store.friendsLoadFailed) { Store.pullFriends(); FriendProfiles.changed(); openNewOutingInvite() }
            // A visit's link opened with no signal: it goes up as soon as there is one.
            GuestVisit.waiting?.let { GuestVisit.claim(it, again = true) }
            delay((b.wait * 1000).toLong())
        }
    }
}
