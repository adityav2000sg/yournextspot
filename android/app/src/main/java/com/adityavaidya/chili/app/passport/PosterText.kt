package com.adityavaidya.chili.app.passport

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import com.adityavaidya.chili.kit.*
import kotlin.math.roundToInt

/** Bigger type sits tighter (NameFit.leading). */
private fun leading(points: Float) = if (points >= 56) 0.9f else if (points >= 30) 1f else 1.1f

/** A headline of a few words, set tight and never cut or broken mid-word, across whatever width it's given (KindLight.swift). Not inside an IntrinsicSize. */
@Composable
fun PosterText(text: String, step: TypoStep, modifier: Modifier = Modifier, color: Color = Ember.ink) {
    val styles: List<Pair<TextStyle, Float>> = TypoStep.all.filter { it.size <= step.size }.map { it.style to it.size } +
        listOf(17f, 15f, 13f).map { TextStyle(fontSize = fixedSp(it * LocalDensity.current.fontScale), fontWeight = FontWeight.SemiBold) to it }
    val measurer = rememberTextMeasurer(); val density = LocalDensity.current
    BoxWithConstraints(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = text }) {
        val wide = constraints.maxWidth
        val (style, lines) = remember(text, step, wide, density) {
            val words = text.split(Regex("\\s+")).filter { it.isNotEmpty() }
            fun w(s: String, t: TextStyle) = measurer.measure(s, t, softWrap = false, maxLines = 1).size.width
            fun set(t: TextStyle) = words.fold(listOf<String>()) { l, x -> val last = l.lastOrNull(); if (last != null && w("$last $x", t) <= wide) l.dropLast(1) + "$last $x" else l + x }
            styles.firstNotNullOfOrNull { (t, _) -> set(t).takeIf { l -> l.size <= 3 && words.all { w(it, t) <= wide } }?.let { t to it } } ?: styles.last().first.let { it to set(it) }
        }
        val points = with(density) { style.fontSize.toDp().value }
        Column { lines.forEach { l ->
            Box(Modifier.height((points * leading(points)).roundToInt().toFloat().let { androidx.compose.ui.unit.Dp(it) }), Alignment.CenterStart) {
                Text(l, Modifier.wrapContentHeight(unbounded = true), style = style, color = color, maxLines = 1, softWrap = false)
            }
        } }
    }
}
