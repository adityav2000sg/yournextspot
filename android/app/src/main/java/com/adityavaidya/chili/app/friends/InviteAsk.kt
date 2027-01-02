package com.adityavaidya.chili.app.friends

import android.content.Context
import androidx.compose.animation.*
import androidx.compose.animation.core.animateFloatAsState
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

/** Somebody's link, opened with Chili set up and you signed in (InviteAskCard and showWaitingInvite in YourNextSpotApp.swift). Swiped away is the same as Not now. */
@Composable
fun InviteAskHost() {
    val waiting by InviteWaiting.changes.collectAsState(); val me = Session.user; var up by remember { mutableStateOf<InviteAsk?>(null) }
    /** One said yes to is on its way: it stays saved until the server has it, and isn't asked twice. */
    var going by remember { mutableStateOf(false) }
    fun join(a: InviteAsk, mine: Boolean = false) { Store.scope.launch { Crews.join(a, mine)?.let { Crews.show(it) }; going = false } }
    LaunchedEffect(waiting, me?.id) {
        val a = waiting ?: return@LaunchedEffect; if (me == null && !AppConfig.demo || up != null || going || Api.token == null && !AppConfig.demo) return@LaunchedEffect
        if (a.code.equals(me?.inviteCode ?: "", ignoreCase = true)) {
            // Your own crew link just opens the crew.
            if (a.crew == null) { InviteWaiting.clear(); Store.banner = L("That's your own invite. Send it to a friend.") } else { going = true; join(a, mine = true) }
            return@LaunchedEffect
        }
        AppRouter.tab = "friends"; up = a
    }
    SheetFor(up, { up?.let { InviteWaiting.clear(it.code) }; up = null }, Detent.Snug) { a ->
        InviteAskCard(a) { yes ->
            up = null
            if (!yes) InviteWaiting.clear(a.code)
            else { going = true; if (a.crew == null) Store.scope.launch { Store.acceptInvite(a.code, a.key); going = false } else join(a) }
        }
    }
}

/** Who wants to be friends, or which crew they want you in, and a yes or a Not now. */
@Composable
fun InviteAskCard(ask: InviteAsk, done: (Boolean) -> Unit) {
    var name by remember { mutableStateOf<String?>(null) }; var crew by remember { mutableStateOf<CrewLinkInfo?>(null) }
    // A crew link shows nothing until it's known which crew, so the words don't change under you.
    var looking by remember { mutableStateOf(ask.crew != null) }
    LaunchedEffect(ask) { ask.crew?.let { crew = CrewLinkInfo.load(it) }; if (crew == null) name = inviterName(ask.code); looking = false }
    val from = crew?.first ?: name; val who = from ?: L("Someone"); val c = crew?.crew
    val seen by animateFloatAsState(if (looking) 0f else 1f, Weight.fade(), label = "who")
    Column(Modifier.fillMaxWidth().padding(24.dp).navigationBarsPadding(), Arrangement.spacedBy(16.dp), Alignment.CenterHorizontally) {
        Avatar(Friend(ask.code, from ?: "?"), 64.dp)
        Box(Modifier.fillMaxWidth(), Alignment.Center) {
            Column(Modifier.alpha(seen), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                Text(if (c != null) L("%@ wants you in %@", who, c.name) else L("%@ wants to be friends on Chili", who), style = TypoStep.Section.style.copy(textAlign = TextAlign.Center), color = Theme.ink)
                Text(if (c != null) L("%lld of you so far.", c.count) + " " + L("You'll be friends with %@ and share a list, a map and whose turn it is to pick.", who) else L("Say yes and you'll see each other's spots. You can remove a friend any time."),
                    style = Typo.secondary.copy(textAlign = TextAlign.Center), color = Ember.ink2)
            }
            if (looking) Spinner()
        }
        Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
            EmberButton(if (crew == null) L("Accept") else L("Join the crew"), enabled = !looking) { done(true) }
            Box(Modifier.fillMaxWidth().heightIn(min = 44.dp).pressable(feel = null) { done(false) }, Alignment.Center) { Text(L("Not now"), style = Typo.headline, color = Ember.ink2) }
        }
    }
}
