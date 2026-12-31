package com.adityavaidya.chili.app.onboarding

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable

/*
 * ShareThree.swift: 7. Share your favourite places, once there's an account to share them from.
 *
 * The places you named in setup, sent to friends on your own invite link (server lib/three.ts). Whoever opens it sees
 * them, and is your friend once they've joined. The server switches this step off by itself (MeUser.shareThree).
 */
object ShareThree {
    /** The city, if they're all in one. */
    fun city(places: List<Place>): String? {
        val c = places.map { it.city }.toSet()
        return if (c.size == 1) c.first().takeIf { it.isNotEmpty() }?.let { locCity(it) } else null
    }

    fun message(places: List<Place>): String {
        val city = city(places)
        if (places.size == 1) return city?.let { L("This is my favourite place in %@. What's yours?", it) } ?: L("This is my favourite place. What's yours?")
        return city?.let { L("These are my favourite places in %@. What are yours?", it) } ?: L("These are my favourite places. What are yours?")
    }

    fun storyTitle(places: List<Place>): String {
        val city = city(places)
        if (places.size == 1) return city?.let { L("My favourite place in %@", it) } ?: L("My favourite place")
        return city?.let { L("My favourite places in %@", it) } ?: L("My favourite places")
    }

    @Serializable private data class P(val name: String, val experience: String, val cuisine: String, val area: String, val city: String)
    @Serializable private data class B(val places: List<P>)
    @Serializable private data class R(val url: String)

    suspend fun makeLink(places: List<Place>): String? {
        if (AppConfig.demo) return AppConfig.apiBase + "/invite/DEMO"
        val b = B(places.map { p -> P(p.name.take(80), p.experience.raw, p.cuisine.take(40), (p.areaName ?: p.area).take(60), p.city.take(60)) })
        return runCatching { Api.call<R>("PUT", "/three", body = Api.json.encodeToJsonElement(B.serializer(), b), timeoutSeconds = 6).url }.getOrNull()
    }

    /** WhatsApp, where several chats can be picked at once. False without WhatsApp on this phone. */
    fun whatsApp(c: Context, text: String): Boolean = runCatching {
        c.startActivity(Intent(Intent.ACTION_SEND).setType("text/plain").setPackage("com.whatsapp").putExtra(Intent.EXTRA_TEXT, text).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true
    }.getOrDefault(false)

    fun hasWhatsApp(c: Context): Boolean = runCatching { c.packageManager.getPackageInfo("com.whatsapp", 0); true }.getOrDefault(false)
}

@Composable
fun ShareThreeStep(places: List<Place>, done: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var busy by remember { mutableStateOf(false) }
    var shared by remember { mutableStateOf(false) }
    var link by remember { mutableStateOf<String?>(null) }
    val hasWhatsApp = remember { ShareThree.hasWhatsApp(context) }
    val code = Session.user?.inviteCode ?: ""
    val title = ShareThree.storyTitle(places)
    val shoot = rememberShot(360, 640) { com.adityavaidya.chili.app.year.ThreeStory(places, title, code) }

    fun sent() { shared = true; SetupSteps.reached(SetupSteps.Step.Shared) }

    /** Makes the link the first time. Without a connection it's the plain invite, which still makes you friends. */
    fun send(go: suspend (String, String) -> Unit) {
        if (busy) return
        busy = true
        scope.launch {
            if (link == null && Connectivity.online) link = ShareThree.makeLink(places)
            busy = false
            val url = link ?: Session.user?.inviteUrl
            if (url == null) { Store.fail(L(ApiError.BUSY)); return@launch }
            go(ShareThree.message(places), url)
        }
    }
    fun sheet(text: String, url: String) {
        scope.launch {
            com.adityavaidya.chili.app.year.RichShare.present(context, shoot(), url, text, title) { sent() }
        }
    }

    Column(Modifier.fillMaxSize()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(if (places.size == 1) L("Share your favourite place") else L("Share your %lld favourite places", places.size),
                style = TypoStep.Large.style, color = Ember.ink, modifier = Modifier.semantics { heading() })
            Text(if (places.size == 1) L("Send it to 5 friends and ask for theirs.") else L("Send them to 5 friends and ask for theirs."),
                style = Typo.body, color = Ember.ink2, modifier = Modifier.offset(y = (-8).dp))
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) { places.forEach { ThreeRow(it) } }
        }
        Column(Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp).navigationBarsPadding(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            if (hasWhatsApp) {
                EmberButton(L("Share on WhatsApp"), enabled = !busy) { send { text, url -> if (ShareThree.whatsApp(context, text + "\n" + url)) sent() else sheet(text, url) } }
                QuietButton(L("Share another way"), enabled = !busy) { send { text, url -> sheet(text, url) } }
            } else {
                EmberButton(L("Share"), enabled = !busy) { send { text, url -> sheet(text, url) } }
            }
            Box(Modifier.fillMaxWidth().heightIn(min = 44.dp), Alignment.Center) {
                TextLink(if (shared) L("Done") else L("Skip"), chevron = false) { if (!busy) done() }
            }
        }
    }
}

/** One of them: its kind's colour, its name, and what and where it is. */
@Composable
private fun ThreeRow(place: Place) {
    val area = place.areaName ?: place.area
    val line = listOf(L(place.experience.single), if (area.isEmpty()) locCity(place.city) else area).filter { it.isNotEmpty() }.joinToString(", ")
    Box(Modifier.fillMaxWidth().clip(corner(Corner.card))) {
        KindLight(place.experience, Modifier.matchParentSize())
        Row(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            ExperienceIcon(place.experience, Color.White, Modifier.size(24.dp))
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                FullName(place.name, color = Color.White)
                Text(line, style = Typo.secondary, color = place.experience.lightText)
            }
        }
    }
}
