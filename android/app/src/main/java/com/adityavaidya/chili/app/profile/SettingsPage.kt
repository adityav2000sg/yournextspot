package com.adityavaidya.chili.app.profile

import androidx.compose.animation.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import kotlinx.coroutines.*

/** One pushed page of the You sheet, whatever's on it. The key says which, so a double tap opens it once. */
class Sub(val key: String, val screen: @Composable () -> Unit) : Page {
    override fun equals(other: Any?) = other is Sub && other.key == key
    override fun hashCode() = key.hashCode()
}

class SettingsRows internal constructor() {
    internal val rows = mutableListOf<@Composable () -> Unit>()
    fun row(content: @Composable () -> Unit) { rows += content }
}
class SettingsList internal constructor() {
    internal val parts = mutableListOf<@Composable () -> Unit>()
    /** A card of rows with hairlines between them, its title above and its small print under it (Section). */
    fun section(title: String? = null, foot: String? = null, footer: (@Composable () -> Unit)? = null, rows: SettingsRows.() -> Unit) {
        val r = SettingsRows().apply(rows).rows
        parts += { SettingsSection(title, foot, footer, r) }
    }
    /** Sections someone else draws. */
    fun view(content: @Composable () -> Unit) { parts += content }
}

@Composable
fun SettingsSection(title: String?, foot: String?, footer: (@Composable () -> Unit)? = null, rows: List<@Composable () -> Unit>) = Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
    if (title != null) Text(title, Modifier.fillMaxWidth().semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
    Column(Modifier.fillMaxWidth().plate(corner(Corner.card)).clip(corner(Corner.card)).padding(horizontal = 16.dp, vertical = 4.dp)) {
        rows.forEachIndexed { i, r -> Lined(below = i < rows.size - 1) { Box(Modifier.fillMaxWidth().heightIn(min = 52.dp), Alignment.CenterStart) { r() } } }
    }
    if (foot != null) Text(foot, style = Typo.footnote, color = Ember.ink2)
    footer?.invoke()
}

/** The very cards of the You sheet these open from: the title at 20, rows on one card with hairlines, the footer under it. */
@Composable
fun SettingsPage(title: String, lead: (@Composable () -> Unit)? = null, content: SettingsList.() -> Unit) = SettingsGround(title) {
    lead?.invoke()
    SettingsList().apply(content).parts.forEach { it() }
}
@Composable
fun SettingsGround(title: String, spacing: Dp = 32.dp, content: @Composable () -> Unit) = Column(Modifier.fillMaxSize().background(Theme.ground)) {
    PageBar(title)
    TidyStack(Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding().padding(horizontal = Theme.margin.dp).padding(top = 12.dp, bottom = 48.dp), spacing, content)
}

/** The filled icon and the words, lined up as on the You sheet. */
@Composable
fun SettingsLabel(icon: String, title: String, modifier: Modifier = Modifier, detail: String? = null, strong: Boolean = true, trailing: @Composable () -> Unit = {}) =
    Row(modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Box(Modifier.width(28.dp), Alignment.Center) { Icon(sf(icon), null, Modifier.size(22.dp), tint = Ember.ink) }
        Column(Modifier.weight(1f).words(), Arrangement.spacedBy(4.dp)) {
            Text(title, style = if (strong) Typo.body.copy(fontWeight = FontWeight.SemiBold) else Typo.subheadline, color = Ember.ink)
            if (detail != null) Text(detail, style = Typo.footnote, color = Ember.ink2)
        }
        trailing()
    }
/** A row you can tap: all of its width, not just the words. */
@Composable
fun SettingsButton(title: String, icon: String? = null, detail: String? = null, enabled: Boolean = true, color: Color = Ember.ink, trailing: @Composable () -> Unit = {}, action: () -> Unit) =
    Box(Modifier.fillMaxWidth().rowPress(enabled) { action() }) {
        if (icon != null) SettingsLabel(icon, title, detail = detail, trailing = trailing)
        else Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
            Text(title, Modifier.weight(1f), style = Typo.body.copy(fontWeight = if (color == systemRed) FontWeight.Bold else FontWeight.SemiBold), color = if (enabled) color else Ember.ink2); trailing()
        }
    }
/** What it is, and on the right how it stands (LabeledContent). */
@Composable
fun SettingsValue(title: String, value: String, action: (() -> Unit)? = null, enabled: Boolean = true) =
    Row(Modifier.fillMaxWidth().then(if (action != null) Modifier.rowPress(enabled) { action() } else Modifier).heightIn(min = 52.dp).padding(vertical = 12.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
        Text(title, style = Typo.body.copy(fontWeight = if (action != null) FontWeight.SemiBold else FontWeight.Normal), color = if (enabled) Ember.ink else Ember.ink2)
        Text(value, Modifier.weight(1f), style = Typo.body, color = Ember.ink2, textAlign = TextAlign.End)
    }
@Composable
fun Tick(on: Boolean) = Icon(sf("checkmark"), null, Modifier.size(20.dp).alpha(if (on) 1f else 0f), tint = Ember.ember)
