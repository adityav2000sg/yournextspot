package com.adityavaidya.chili.kit.art

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.kit.*

/** The five verdicts in the order the logging card slides: Never on the left, Obsessed on the right (Plate.swift). Pick one and its mark fills in while the others step back. */
@Composable
fun VerdictButtons(picked: Rating?, modifier: Modifier = Modifier, said: Rating? = null, pick: (Rating) -> Unit) {
    // Accessibility sizes get a row each, so every word is readable.
    val tall = LocalDensity.current.fontScale >= 1.6f
    val faces: @Composable () -> Unit = {
        Rating.entries.sortedBy { it.raw }.forEach { r ->
            val on = (picked ?: said) == r
            val fade by animateFloatAsState(if (on || (picked ?: said) == null) 1f else if (picked == null) 0.5f else 0.28f, Weight.fade(), label = "verdict")
            // The same coloured marks as on the log form and everywhere a verdict shows, always with the word under it.
            val mark: @Composable () -> Unit = { RatingMark(r, 44.dp) }
            // Bold keeps its room, so the row never shifts when you pick.
            val word: @Composable () -> Unit = { val s = if (tall) 17f else 13f; val cap = if (tall) 1.4f else 1.2f
                Box(contentAlignment = Alignment.Center) { Text(r.short, Modifier.alpha(0f).clearAndSetSemantics { }, style = scaled(s, FontWeight.Bold, cap), maxLines = 1); Text(r.short, Modifier.clearAndSetSemantics { }, style = scaled(s, if (on) FontWeight.Bold else FontWeight.Medium, cap), color = Ember.ink, maxLines = 1) } }
            val m = (if (picked == null) Modifier.pressable { pick(r) } else Modifier).alpha(fade).semantics { contentDescription = r.word; selected = on }
            if (tall) Row(m.fillMaxWidth().heightIn(min = 48.dp), Arrangement.spacedBy(16.dp), Alignment.CenterVertically) { mark(); word() }
            else Column(m.heightIn(min = 62.dp), Arrangement.spacedBy(8.dp, Alignment.CenterVertically), Alignment.CenterHorizontally) { mark(); word() }
        }
    }
    if (tall) Column(modifier.fillMaxWidth()) { faces() } else ByWidth(modifier.fillMaxWidth(), faces)
}

/** A small button on a line of words: "Not yet", "Change". The shape says it can be tapped. */
@Composable
fun SmallPill(title: String, modifier: Modifier = Modifier, icon: String? = null) {
    Row(modifier.heightIn(min = 32.dp).clip(CircleShape).background(Ember.ink.copy(alpha = 0.08f)).padding(horizontal = 12.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) {
        if (icon != null) Icon(sf(icon), null, Modifier.size(13.dp), tint = Ember.ink)
        Text(title, style = Typo.secondary.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink)
    }
}

/** A row whose children get the room their words need, and an equal share of what's left. */
@Composable
private fun ByWidth(modifier: Modifier, content: @Composable () -> Unit) = Layout(content, modifier) { ms, c ->
    val own = ms.map { it.maxIntrinsicWidth(Constraints.Infinity) }; val all = own.sum().coerceAtLeast(1); val total = c.maxWidth
    val w = if (all > total) own.map { it * total / all } else own.map { it + (total - all) / own.size }
    val ps = ms.mapIndexed { i, m -> m.measure(Constraints(minWidth = w[i], maxWidth = w[i])) }
    val h = ps.maxOfOrNull { it.height } ?: 0
    layout(total, h) { var x = 0; ps.forEachIndexed { i, p -> p.placeRelative(x, (h - p.height) / 2); x += w[i] } }
}

/** A spot's photo with its name on the shade (PlaceHero). */
@Composable
fun PlaceHero(place: Place, title: String, subtitle: String, modifier: Modifier = Modifier, height: Dp = 216.dp, topInset: Dp = 0.dp, lead: @Composable () -> Unit = {}) = SameInBothModes {
    val scale = LocalDensity.current.fontScale; val d = LocalDensity.current
    var words by remember { mutableIntStateOf(0) }; var tall by remember { mutableIntStateOf(0) }
    Box(modifier.fillMaxWidth().heightIn(min = height).onSizeChanged { tall = it.height }.clipToBounds(), Alignment.BottomStart) {
        val from = if (words > 0 && tall > 0) (1 - (words + with(d) { 28.dp.toPx() }) / tall).coerceIn(0f, 1f) else if (scale > 1.2f) 0.2f else 0.3f
        PlaceThumb(place, Modifier.matchParentSize(), side = 260.dp, cornerRadius = 0f, hero = true, words = from)
        // A photo is darkened for the words; the street and the kind's light keep clear of them already.
        Box(Modifier.matchParentSize().background(androidx.compose.ui.graphics.Brush.verticalGradient(0f to Color.Transparent, (from - 0.1f).coerceAtLeast(0f) to Color.Black.copy(alpha = 0.05f), 1f to Color.Black.copy(alpha = 0.62f))))
        Column(Modifier.padding(top = topInset).fillMaxWidth().onSizeChanged { words = it.height }.padding(horizontal = 20.dp, vertical = 16.dp), Arrangement.spacedBy(4.dp)) {
            Box(Modifier.padding(bottom = 4.dp)) { lead() }
            FullName(title, step = TypoStep.Large, color = Ember.paper)
            Text(subtitle, style = scaled(15f, cap = 1.5f), color = Ember.paper.copy(alpha = 0.9f))
        }
    }
}

/** Back or Close over a page's picture (HeroBarLabel): glass on a photo, paper on a map, and a quiet wash once you've scrolled past. */
@Composable
fun HeroBarLabel(icon: String, label: String, quiet: Boolean, past: Boolean, street: Boolean = false, action: () -> Unit) {
    val ground = if (past) Modifier.background(Ember.wash, CircleShape)
        else if (street) Modifier.background(Theme.card, CircleShape).border(1.dp, Ember.ink.copy(alpha = 0.12f), CircleShape)
        else if (quiet) Modifier.background(Color.Black.copy(alpha = 0.17f), CircleShape)
        else Modifier.glass(CircleShape, dark = true, shadow = false)
    Box(Modifier.pressable(feel = Feel.Light, action = action).size(44.dp).then(ground).semantics { contentDescription = label; role = androidx.compose.ui.semantics.Role.Button }, Alignment.Center) {
        Icon(sf(icon), null, Modifier.size(22.dp), tint = if (past || street) Ember.ink else Ember.paper)
    }
}
