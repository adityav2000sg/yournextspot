package com.adityavaidya.chili.app.pro

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import java.time.Instant

/*
 * 25% off the first year of Pro for bringing three new friends (FriendsOffer.swift). The server says whether it's on, how many have joined
 * and whether there's still a place. A day it's shown is a day without a rating request (ProNudge): the two must never look like a trade.
 * What's earned is picked up in Apple's own sheet, so on Android there's nothing to pick up until Google Play has one too ([redeems]).
 */
object FriendsOffer {
    @Serializable data class State(val live: Boolean = false, val need: Int? = null, val joined: Int? = null, val left: Int? = null, val redeemUrl: String? = null)
    private var state by mutableStateOf<State?>(null)
    private var asked: Instant? = null; private var whose: String? = null
    /** Google Play can take the lower price. */
    var redeems = false
    /** `--ei friendsOffer 2` in a test build: joined so far; 3 for earned, 4 for earned with no link yet. */
    var test = -1

    suspend fun load() {
        if (test >= 0) { state = State(true, 3, test, 61, if (test == 3) "https://play.google.com" else null); return }
        val me = Session.user?.id
        if (AppConfig.demo || Api.token == null || me == null) { state = null; return }
        val now = Instant.now()
        if (whose == me && asked?.let { now.epochSecond - it.epochSecond < 60 } == true) return
        if (whose != me) state = null
        whose = me; asked = now
        try { val s = Api.call<State>("GET", "/me/invite-offer"); if (Session.user?.id == me) state = s } catch (e: CancellationException) { throw e } catch (_: Exception) {}
    }
    /** Theirs to use, at the lower price. */
    val redeem: String? get() = if (Pro.works || state?.live != true || !redeems) null else state?.redeemUrl?.takeIf { it.startsWith("https://") }
    /** Three have joined, but the way to pick it up isn't there yet: it's promised, and asked for again at the next opening. */
    val coming: Boolean get() = !Pro.works && redeem == null && state?.live == true && (state?.joined ?: 0) >= (state?.need ?: Int.MAX_VALUE)
    val shows: Boolean get() = redeem != null || coming || underway != null
    /** Still on the way: how many of how many, while there's a place left. */
    val underway: Pair<Int, Int>? get() {
        val s = state ?: return null; val need = s.need ?: return null; val joined = s.joined ?: return null
        return if (Pro.works || !s.live || redeem != null || (s.left ?: 0) <= 0 || joined >= need) null else joined to need
    }
}

/** A small card for each friend who joined, and an empty place for each still to come. */
@Composable
fun FriendSlots(joined: Int, need: Int, height: Float = 42f) = Row(Modifier.clearAndSetSemantics {}, Arrangement.spacedBy((height / 6).dp)) {
    val empty = Ember.ink3
    repeat(need) { i ->
        val shape = corner(height / 6); val box = Modifier.size((height * MetalCardSize.RATIO).dp, height.dp)
        if (i < joined) { val key = listOf("gem", "globetrotter", "street")[i % 3]; Box(box.clip(shape).border(1.dp, Color.White.copy(alpha = 0.25f), shape)) { CardArt(key, CardFinish.worn(key), true) } }
        else Box(box.drawBehind { val w = 1.5.dp.toPx(); drawRoundRect(empty, Offset(w / 2, w / 2), Size(size.width - w, size.height - w), CornerRadius(height / 6 * density), Stroke(w, pathEffect = PathEffect.dashPathEffect(floatArrayOf(3 * density, 3 * density)))) })
    }
}

/** At the top of Friends' invite card. */
@Composable
fun FriendsOfferRow() {
    var picking by remember { mutableStateOf(false) }
    LaunchedEffect(FriendsOffer.shows) { if (FriendsOffer.shows) ProNudge.discountShown() }
    @Composable fun row(title: String, line: String, joined: Int, need: Int, modifier: Modifier = Modifier) = Row(modifier.fillMaxWidth().padding(vertical = 8.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(title, style = Typo.headline, color = Ember.ink); Text(line, style = Typo.secondary, color = Ember.ink2) }
        FriendSlots(joined, need)
    }
    val on = FriendsOffer.underway
    if (FriendsOffer.redeem != null) row(L("Your 25% off is ready"), L("Your first year of Pro is 25% off. Pick it up here."), 3, 3, Modifier.rowPress { picking = true })
    else if (FriendsOffer.coming) row(L("You got 25% off."), L("Your 25% off is on its way."), 3, 3)
    else if (on != null) row(L("%lld more friends and your first year of Pro is 25%% off.", on.second - on.first), L("Friends who are new to Chili count."), on.first, on.second)
    ProCover(picking, { picking = false }, ProFrom.friends)
}
