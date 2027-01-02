package com.adityavaidya.chili.app.nudges

import android.Manifest
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.Theme
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.TypoStep
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.quiet
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.sf

// MARK: - After a logged place: should Chili ask by itself next time? (LeaveAsk.swift)

/**
 * One screen, once, after Done on a finished visit's card: alerts and location together, so the next place is asked about
 * without opening Chili. It takes the place of the "Hear what friends think" row on that card, so nobody is asked twice.
 */
object LeaveAsk {
    private const val key = "leaveAsk.shown"
    private var shownNow = false
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)

    /** Set by `--ez leaveAsk true`: once a launch whatever was answered before, for tests and pictures. */
    var testing = false

    /** Not asked before and not on already. */
    val due: Boolean get() {
        if (testing) return !shownNow
        if (AppConfig.demo || prefs.getBoolean(key, false)) return false
        return !WalkPast.enabled
    }

    fun shown() {
        shownNow = true
        prefs.edit().putBoolean(key, true).apply()
        // Pro isn't brought up on top of this one.
        com.adityavaidya.chili.app.pro.ProNudge.use()
    }
}

/**
 * Answered either way, [onClose] runs: whoever shows this takes everything away at once, so the finished card and then the
 * form don't each show again on the way out.
 */
@Composable
fun LeaveAskView(onClose: () -> Unit) {
    var busy by remember { mutableStateOf(false) }
    LaunchedEffect(Unit) { LeaveAsk.shown() }
    Column(Modifier.fillMaxSize().background(Theme.ground).statusBarsPadding().navigationBarsPadding()) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 32.dp, bottom = 16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(L("Want Chili to ask how it was after each place?"), Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink)
            Text(L("When you've been at a restaurant, café or bar for a while, Chili sends you an alert. Hold it, pick how it was, and the visit is logged."),
                Modifier.padding(top = 0.dp), style = Typo.body, color = Ember.ink2)
            Column(Modifier.padding(top = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Need("bell.badge", L("Alerts"), L("So the question can reach you."))
                Need("location", L("Location, set to Always"), L("So Chili can tell you stopped somewhere while it's closed. Where you go stays on your phone until you log it."))
            }
            // Android asks for both in turn, as iPhone does.
            Text(L("iPhone asks you for both next. You can turn this off in Chili's settings, under Notifications.").replace("iPhone", "Android"), style = Typo.subheadline, color = Ember.ink2)
        }
        Column(Modifier.padding(horizontal = Theme.margin.dp).padding(bottom = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            EmberButton(L("Yes, ask me"), working = busy) {
                if (busy) return@EmberButton
                busy = true
                // The demo has no permissions to give: the screen closes and nothing is asked.
                if (!AppConfig.demo) WalkPast.turn(true)
                onClose()
            }
            // The whole 44 dp take the tap, not only the words.
            Text(L("Not now"), Modifier.fillMaxWidth().heightIn(min = 44.dp).rowPress(enabled = !busy) { onClose() }.wrapContentHeight(),
                style = Typo.body.copy(fontWeight = androidx.compose.ui.text.font.FontWeight.SemiBold), color = Ember.link, textAlign = TextAlign.Center)
        }
    }
}

@Composable
private fun Need(icon: String, title: String, why: String) {
    Row(Modifier.fillMaxWidth().quiet(corner(Corner.tile)).padding(16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.Top) {
        Box(Modifier.width(24.dp), Alignment.Center) { Icon(sf(icon), null, Modifier.size(18.dp), tint = Ember.ink) }
        Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
            Text(title, style = Typo.headline, color = Ember.ink)
            Text(why, style = Typo.subheadline, color = Ember.ink2)
        }
    }
}
