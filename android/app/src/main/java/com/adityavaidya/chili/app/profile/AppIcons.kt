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
import android.content.ComponentName
import android.content.pm.PackageManager
import androidx.compose.ui.res.painterResource
import com.adityavaidya.chili.R
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.app.pro.ProCover
import com.adityavaidya.chili.app.pro.ProFrom
import com.adityavaidya.chili.app.pro.ProPill

/**
 * Home Screen icons in the card finishes (AppIcons.swift). The iPhone swaps the icon itself; on Android each icon is its own way in to
 * Chili (activity-alias in the manifest), and picking one turns that on and the others off.
 */
enum class AppIcon(val id: String?, val alias: String, val art: Int) {
    Chili(null, "IconChili", R.drawable.ios_look_app_icon), Night("AppIcon-Night", "IconNight", R.drawable.ios_look_app_icon_night), EmberIcon("AppIcon-Ember", "IconEmber", R.drawable.ios_look_app_icon_ember),
    Honey("AppIcon-Honey", "IconHoney", R.drawable.ios_look_app_icon_honey), Volt("AppIcon-Volt", "IconVolt", R.drawable.ios_look_app_icon_volt), Emerald("AppIcon-Emerald", "IconEmerald", R.drawable.ios_look_app_icon_emerald),
    Titanium("AppIcon-Titanium", "IconTitanium", R.drawable.ios_look_app_icon_titanium);
    val title: String get() = L(if (this == EmberIcon) "Ember" else name)
    /** The default is free. One you already had on before Pro stays yours for as long as you keep it. */
    val locked: Boolean get() = id != null && !Pro.active && this != current
    companion object {
        private fun part(i: AppIcon) = ComponentName(com.adityavaidya.chili.ChiliApp.instance.packageName, "com.adityavaidya.chili." + i.alias)
        private fun read(): AppIcon = runCatching { val m = com.adityavaidya.chili.ChiliApp.instance.packageManager; entries.firstOrNull { it != Chili && m.getComponentEnabledSetting(part(it)) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED } }.getOrNull() ?: Chili
        private var shown by mutableStateOf<AppIcon?>(null)
        val current: AppIcon get() = shown ?: read()
        fun use(i: AppIcon) {
            val m = com.adityavaidya.chili.ChiliApp.instance.packageManager; val was = current
            if (was == i) return
            // The new one first, so there is always an icon to open Chili from.
            runCatching {
                m.setComponentEnabledSetting(part(i), PackageManager.COMPONENT_ENABLED_STATE_ENABLED, PackageManager.DONT_KILL_APP)
                m.setComponentEnabledSetting(part(was), PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
                shown = i
            }
        }
    }
}

@Composable
fun AppIconPicker() {
    var looking by remember { mutableStateOf<AppIcon?>(null) }; val c = LocalContext.current; val on = AppIcon.current; val locked = AppIcon.entries.count { it.locked }
    fun pick(i: AppIcon) { if (i.locked) looking = i else { AppIcon.use(i); Haptics.play(c, Feel.Selection) } }
    Column(Modifier.fillMaxWidth().padding(vertical = 12.dp), Arrangement.spacedBy(16.dp)) {
        if (locked > 0 && !Pro.notSold) Row(Modifier.semantics(mergeDescendants = true) { }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(L("%lld more with", locked), style = Typo.subheadline, color = Ember.ink2); ProPill() }
        BoxWithConstraints {
            val n = maxOf(1, ((maxWidth.value + 16) / (72 + 16)).toInt()); val all = AppIcon.entries.filter { !Pro.notSold || !it.locked }
            Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
                for (line in all.chunked(n)) Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(16.dp)) {
                    for (i in line) Column(Modifier.weight(1f).pressable { pick(i) }.clearAndSetSemantics { contentDescription = if (i.locked) i.title + ", Chili Pro" else i.title; selected = on == i }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                        Box(Modifier.size(72.dp).border(2.5.dp, if (on == i) Ember.ember else Color.Transparent, corner(19f)), Alignment.Center) { IconPreview(i, 64.dp) }
                        Text(i.title, style = Typo.caption.copy(fontWeight = if (on == i) FontWeight.SemiBold else FontWeight.Normal), color = if (on == i) Ember.ink else Ember.ink2)
                    }
                    repeat(n - line.size) { Spacer(Modifier.weight(1f)) }
                }
            }
        }
    }
    SheetFor(looking, { looking = null }, Detent.Medium) { i -> IconLook(i) { AppIcon.use(i) } }
}
/** A locked icon, big, before anyone's asked to pay for it. */
@Composable
private fun ColumnScope.IconLook(i: AppIcon, bought: () -> Unit) {
    val close = LocalDismiss.current; var offering by remember { mutableStateOf(false) }; var did by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().fillMaxHeight(0.5f).padding(Theme.margin.dp).navigationBarsPadding(), Arrangement.spacedBy(20.dp), Alignment.CenterHorizontally) {
        Row(Modifier.fillMaxWidth()) { IconCircle("xmark", L("Close"), size = 44.dp) { close?.invoke() } }
        IconPreview(i, 136.dp, 32f)
        Row(Modifier.semantics(mergeDescendants = true) { }, Arrangement.spacedBy(10.dp), Alignment.CenterVertically) { Text(i.title, style = TypoStep.Section.style, color = Ember.ink); ProPill() }
        Spacer(Modifier.weight(1f))
        EmberButton(L("Use it with Pro")) { offering = true }
    }
    ProCover(offering, { offering = false; if (did) close?.invoke() }, ProFrom.settings, onBought = { did = true; bought() })
}
/** The icon you're using now, big, on the welcome screen. */
@Composable
fun CurrentIcon() = Crossfade(AppIcon.current, animationSpec = Weight.fade(), label = "icon") { i -> Box(Modifier.iosShadow(Ember.glow.copy(alpha = 0.45f), 34.dp, 10.dp, shape = corner(32f))) { IconPreview(i, 136.dp, 32f) } }
@Composable
private fun IconPreview(i: AppIcon, side: Dp, round: Float = 15f) = Image(painterResource(i.art), null, Modifier.size(side).iosShadow(Ember.shadow.copy(alpha = 0.2f), 6.dp, 3.dp, shape = corner(round)).clip(corner(round)))
