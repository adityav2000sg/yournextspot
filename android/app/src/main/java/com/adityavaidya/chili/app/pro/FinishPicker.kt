package com.adityavaidya.chili.app.pro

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
import com.adityavaidya.chili.app.passport.ArchetypeStore
import com.adityavaidya.chili.app.passport.finishName
import com.adityavaidya.chili.app.profile.AppIconPicker
import com.adityavaidya.chili.app.profile.SettingsButton
import com.adityavaidya.chili.app.profile.SettingsPage
import com.adityavaidya.chili.app.profile.SettingsValue
import com.adityavaidya.chili.app.profile.Sub

/* The finishes to pick from, and Chili Pro's row and page in settings (ProViews.swift). */

@Composable
fun ProPill() = Text("Pro", Modifier.background(Ember.yes, Capsule).padding(horizontal = 8.dp, vertical = 4.dp).clearAndSetSemantics { contentDescription = "Chili Pro" }, style = scaled(13f, FontWeight.Bold, 1.5f), color = Color.White, maxLines = 1, softWrap = false)

/** A finish as a bare card: its art, the wordmark, and its name. */
@Composable
fun FinishPlate(key: String, modifier: Modifier = Modifier, showsName: Boolean = true, round: Float = 20f, solid: Boolean = true) {
    val f = CardFinish.worn(key); val shape = corner(round)
    Box(modifier.aspectRatio(MetalCardSize.RATIO).clip(shape).border(1.dp, Brush.verticalGradient(listOf(Color.White.copy(alpha = 0.35f), Color.White.copy(alpha = 0.04f))), shape)) {
        CardArt(key, f, solid)
        if (showsName) Row(Modifier.fillMaxWidth().padding(horizontal = 20.dp).padding(top = 12.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { CardLogo(f.ink, pro = if (solid) 1f else 0f); Text(finishName(key), style = androidx.compose.ui.text.TextStyle(fontSize = fixedSp(13f), fontWeight = FontWeight.SemiBold), color = f.sub) }
    }
}

/** Pick your card's finish: your own is free, another type's comes with Pro. Goes in a sheet. */
@Composable
fun ColumnScope.FinishPicker() {
    val c = LocalContext.current; val big = LocalDensity.current.fontScale > 1.5f; val close = LocalDismiss.current
    var looking by remember { mutableStateOf<String?>(null) }; var offering by remember { mutableStateOf(false) }
    val type = ArchetypeStore.current; val own = type?.key; val worn = CardWear.worn(CardWear.choice, own ?: "newcomer"); val key = looking ?: worn
    fun locked(k: String) = !Pro.active && k != own && k != "scoville" && k != CardWear.first
    /** As it would be if you wore it: the ones that come with Pro are metal. */
    fun solid(k: String) = Pro.active || locked(k)
    val keys = listOfNotNull(CardWear.first.takeIf { CardWear.hasFirst }, own, "scoville".takeIf { CardWear.hasScoville }) + CardFinish.typeKeys.filter { it != own && !(Pro.notSold && locked(it)) }
    LaunchedEffect(Unit) { ArchetypeStore.load() }
    val ownIsFree = @Composable { if (own != null && !Pro.active && worn != CardWear.first && !Pro.notSold) Text(L("Your own finish, %@, is always free.", finishName(own)), Modifier.fillMaxWidth(), style = Typo.footnote, color = Ember.ink2, textAlign = TextAlign.Center) }
    SheetBar("", close = { close?.invoke() })
    Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(horizontal = Theme.margin.dp).padding(top = 8.dp, bottom = 24.dp), Arrangement.spacedBy(20.dp)) {
        Text(L("Choose how your card looks"), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
        Box(Modifier.fillMaxWidth(), Alignment.Center) { Crossfade(key, Modifier.widthIn(max = if (LocalConfiguration.current.screenHeightDp < 700) 156.dp else 230.dp), Weight.fade(), label = "finish") { k ->
            if (type != null) MetalCard(type.key, type.title, Session.user?.displayName ?: "", Store.spotCount, worn = k, solid = solid(k), background = type.card?.background, foreground = type.card?.foreground, label = type.card?.label) else FinishPlate(k, solid = solid(k))
        } }
        Row(Modifier.semantics(mergeDescendants = true) { }, Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Text(finishName(key), style = TypoStep.Section.style, color = Ember.ink); if (locked(key)) ProPill() }
        val n = if (big) 2 else 3
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) { for (line in keys.chunked(n)) Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            for (k in line) { val on = k == key
                Column(Modifier.weight(1f).pressable { if (looking != k) Haptics.play(c, Feel.Selection); looking = k }.semantics(mergeDescendants = true) { selected = on }, Arrangement.spacedBy(8.dp), Alignment.CenterHorizontally) {
                    Box(Modifier.border(2.5.dp, if (on) Ember.ember else Color.Transparent, corner(Corner.small)).padding(4.dp)) { FinishPlate(k, Modifier.fillMaxWidth(), showsName = false, round = 10f, solid = solid(k)) }
                    Text(finishName(k), style = Typo.footnote.copy(fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal), color = if (on) Ember.ink else Ember.ink2, textAlign = TextAlign.Center, maxLines = if (big) Int.MAX_VALUE else 2)
                    if (k == own) Text(L("Yours"), style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.kicker) else if (locked(k)) Text("Pro", style = Typo.footnote.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                } }
            repeat(n - line.size) { Spacer(Modifier.weight(1f)) }
        } }
        if (big) ownIsFree()
    }
    Column(Modifier.fillMaxWidth().background(Theme.ground).padding(horizontal = Theme.margin.dp, vertical = 12.dp).navigationBarsPadding(), Arrangement.spacedBy(8.dp)) {
        if (locked(key)) EmberButton(L("Use this card with Pro")) { offering = true }
        else if (key == worn) Row(Modifier.fillMaxWidth().heightIn(min = 52.dp), Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally), Alignment.CenterVertically) { Icon(sf("checkmark.circle.fill"), null, Modifier.size(20.dp), tint = Ember.ink2); Text(L("On your card"), style = Typo.body.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2) }
        else EmberButton(L("Use this card")) { Pro.wear(CardWear.choiceFor(key, own)); Haptics.play(c, Feel.Success) }
        if (!big) ownIsFree()
    }
    ProCover(offering, { offering = false }, ProFrom.settings, fromPicker = true, onBought = { looking?.let { Pro.wear(it) } })
}

/** Profile's one row: the offer, or your subscription once you have it. Nothing on sale here and no Pro: no row. */
@Composable
fun ProProfileRow() {
    val pages = LocalPages.current; var offering by remember { mutableStateOf(false) }
    if (Pro.active) Box(Modifier.rowPress { pages.push(Sub("pro") { ProPage() }) }) { EmberRowLabel("flame.fill", "Chili Pro", L("Your finish, icon and subscription")) }
    else Box(Modifier.rowPress { offering = true }) { EmberRowLabel("flame.fill", "Chili Pro", L("Trips, Ask Chili, your guide and unlimited picks")) }
    ProCover(offering, { offering = false }, ProFrom.settings)
}
