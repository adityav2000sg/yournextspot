package com.adityavaidya.chili.app.ask

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import java.time.Instant
import java.time.ZoneId

/**
 * Whether Claude, made by Anthropic, may read this person's questions (AskConsent.swift). Kept on this phone for each account. Until
 * there's a yes, AskTalk.understand and TripMaker.online send nothing, and they're the only things that send a sentence anywhere.
 */
object AskConsent {
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** `2`: what is sent grew with conversations (the city, and the places Chili could suggest), so a yes from before is asked for again. */
    private fun key(user: String) = "ask.claude.2.$user"
    private fun first(user: String) = "ask.claude.$user"
    private var changes by mutableIntStateOf(0)
    /** Tests about everything else start with a yes. */
    var testYes = false

    /** Null: never asked. Nobody signed in has said nothing either. */
    val said: Boolean? get() {
        changes
        val me = Session.user?.id ?: return null
        if (testYes) return true
        if (d.contains(key(me))) return d.getBoolean(key(me), false)
        // A no from before still stands.
        return if (d.contains(first(me)) && !d.getBoolean(first(me), false)) false else null
    }
    val isYes: Boolean get() = said == true
    fun say(yes: Boolean) { val me = Session.user?.id ?: return; d.edit().putBoolean(key(me), yes).apply(); changes += 1 }
}

/** Before the first question goes anywhere: what is sent, to whom, and a yes or a no. */
@Composable
fun AskConsentWords() = Column {
    Text(L("Before we start"), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
    Text(L("To understand you and choose well, Chili sends what you type here and when you plan a trip, today's date, the city you ask about and places it could suggest to Claude, an AI made by Anthropic. Never your visits, your photos, your name or your exact location."),
        Modifier.padding(top = 8.dp), style = Typo.body, color = Ember.ink.copy(alpha = 0.85f))
}

/** The yes, the no and the privacy policy, at the foot of the page in the text box's place: all in sight whatever the size of the words above. */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun AskConsentButtons(done: (Boolean) -> Unit) = Column(Modifier.fillMaxWidth().background(AskGround).padding(horizontal = Theme.margin.dp, vertical = 8.dp), Arrangement.spacedBy(8.dp)) {
    val c = LocalContext.current
    EmberButton(L("Sounds good")) { done(true) }
    // Side by side, or one under the other when the words are too large for that.
    FlowRow(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), maxItemsInEachRow = 2) {
        Box(Modifier.weight(1f).pressable { done(false) }.heightIn(min = 44.dp), Alignment.Center) { Text(L("Not now"), style = Typo.body, color = Ember.ink2) }
        Box(Modifier.weight(1f).pressable { Leave.web(c, AppConfig.apiBase + "/privacy") }.heightIn(min = 44.dp), Alignment.Center) { Text(L("Privacy policy"), style = Typo.body, color = Ember.link) }
    }
}

/**
 * When Ask may bring up Pro by itself (AskOffer.swift): once an answer has been useful, they opened a place from it and came back. Never in
 * a visit to Chili where the price has been up already, and once a day at most, whatever ProNudge lets through when Chili opens.
 */
object AskOffer {
    data class Moment(
        /** It really answered something: not "I can't help", an allergy, "nothing found" or no signal. */
        val answered: Boolean,
        /** It came with something Ask couldn't vouch for. That's no time to sell. */
        val cautious: Boolean,
        /** They opened a place from this answer, not an earlier one. */
        val opened: Boolean,
        /** Told in this visit to Chili that the free ones are gone. */
        val limited: Boolean,
        /** When Ask last brought it up by itself. */
        val last: Instant?,
        /** ProNudge says one may come up at all. */
        val allowed: Boolean,
        /** Their account and the prices were read while they were on the place's page. Later would land on them mid-sentence. */
        val ready: Boolean,
        /** Asking something else already, or something is on top. */
        val busy: Boolean,
    )
    fun shows(m: Moment, now: Instant, zone: ZoneId = ZoneId.systemDefault()): Boolean {
        val today = m.last?.let { it.atZone(zone).toLocalDate() == now.atZone(zone).toLocalDate() } ?: false
        return m.answered && !m.cautious && m.opened && !m.limited && !today && m.allowed && m.ready && !m.busy
    }
}
