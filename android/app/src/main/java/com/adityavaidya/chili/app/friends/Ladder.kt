package com.adityavaidya.chili.app.friends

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

// The invite ladder on Friends (InviteLadder.swift).

private val scovilleWords get() = L("A deep chili card, for bringing ten.")

/** The three rungs as rows: done, or how many to go. Shared by Friends and the onboarding step. */
@Composable
fun LadderRows(count: Int, coloursGot: Boolean = false, actions: Boolean = true, tryColours: () -> Unit = {}) {
    var picking by remember { mutableStateOf(false) }
    @Composable fun row(goal: Int, icon: String, title: String, text: String, done: (@Composable () -> Unit)?) {
        val got = InviteLadder.isFounder || count >= goal || (goal == InviteLadder.colours && coloursGot)
        Row(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Box(Modifier.semantics { contentDescription = if (got) L("Earned") else L("Locked") }) {
                Box(Modifier.size(40.dp).background(if (got) Ember.yes else Ember.wash, CircleShape), Alignment.Center) {
                    Icon(sf(if (got) "$icon.fill" else icon), null, Modifier.size(20.dp), tint = if (got) Color.White else Ember.ink2)
                }
                // Earned: said by the tick, not by the colour alone.
                if (got) Box(Modifier.align(Alignment.BottomEnd).offset(4.dp, 4.dp).size(18.dp).iosShadow(Ember.shadow.copy(alpha = 0.2f), 2.dp, 1.dp, shape = CircleShape).background(Ember.paper, CircleShape), Alignment.Center) {
                    Icon(sf("checkmark"), null, Modifier.size(12.dp), tint = Theme.inkOnLight)
                }
            }
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
                    Text(title, Modifier.weight(1f), style = Typo.headline, color = if (got) Ember.ink else Ember.ink2)
                    if (got) done?.invoke() else Row(horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Icon(sf("lock.fill"), null, Modifier.size(13.dp), tint = Ember.ink2)
                        Text(L("%lld to go", goal - count), style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                    }
                }
                Text(text, style = Typo.subheadline, color = Ember.ink2)
            }
        }
    }
    Column {
        row(InviteLadder.seal, "seal", L("Host seal"), if (count >= InviteLadder.seal || InviteLadder.isFounder) L("It's by your name on your Chili card.") else L("By your name on your Chili card, once someone you invited joins."),
            if (actions) ({ TextLink(L("See it"), chevron = false) { AppRouter.tab = "passport" } }) else null)
        Hairline()
        row(InviteLadder.colours, "paintpalette", L("Ember and Saffron"), L("Two share card colours, yours for good."),
            if (actions && Slots.tryColours != null) ({ TextLink(L("Try"), chevron = false) { tryColours() } }) else null)
        Hairline()
        // Chili's founder wears it already. Anyone who earned it puts it on where every finish is picked.
        row(InviteLadder.scoville, "flame", L("Scoville finish"), scovilleWords,
            if (actions && Session.user?.founder != true && Slots.finishPicker != null) ({ TextLink(L("See it"), chevron = false) { picking = true } }) else null)
    }
    Slots.finishPicker?.let { p -> Sheet(picking, { picking = false }) { p() } }
}

/** Friends: the ladder as one card with rows, and one way to invite. */
@Composable
fun InviteLadderCard(modifier: Modifier = Modifier) {
    val n = InviteLadder.count; val invite = rememberInvite()
    var invited by remember { mutableStateOf<InvitedPeople?>(null) }
    LaunchedEffect(n) { InviteReward.note() }
    // Again when your friends change: someone new may have just come through your link.
    LaunchedEffect(Store.friends.size) { InvitedPeople.load()?.let { invited = it } }
    Column(modifier.fillMaxWidth().emberSurface().padding(16.dp), Arrangement.spacedBy(8.dp)) {
        Text(L("Bring friends, get perks"), style = TypoStep.Group.style, color = Ember.ink)
        Text(if (n == 0) L("Bring someone in and these are yours.") else L("%lld people joined Chili through you.", n), style = Typo.subheadline, color = Ember.ink2)
        val who = invited; val names = who?.names(maxOf(n, who.count))
        if (who != null && names != null) Row(Modifier.padding(top = 4.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            FaceStack(who.people, 26.dp, 4)
            Text(names, style = Typo.subheadline.copy(fontWeight = FontWeight.Medium), color = Ember.ink)
        }
        Slots.friendsOffer?.invoke()
        Box(Modifier.padding(top = 8.dp)) { LadderRows(n, InviteReward.unlocked, tryColours = { Slots.tryColours?.invoke() }) }
        // With no friends yet, the invite is already the button at the top of the page.
        if (Store.friends.isNotEmpty()) EmberButton(L("Invite a friend"), Modifier.padding(top = 8.dp), icon = "person.badge.plus") { invite() }
    }
}
