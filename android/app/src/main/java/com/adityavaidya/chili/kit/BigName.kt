package com.adityavaidya.chili.kit

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.wrapContentWidth
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/*
 * KindLight.swift's NameFit, BigName and PosterText: a name or headline set line by line, so nothing is left to chance:
 * no word is split, nothing ends in dots, and big type sits tight (each line 0.9 of the size from 56 points, 1.0 from 30,
 * 1.1 below), as the iPhone sets it rather than Android's looser lines.
 */
object NameFit {
    /** Bigger type sits tighter. */
    fun leading(size: Float): Float = if (size >= 56) 0.9f else if (size >= 30) 1.0f else 1.1f
}

/**
 * The biggest step from [top] down (then 17, 15, 13) whose every word fits the width, in no more than [maxLines] lines and
 * no taller than [maxHeight]. The last resort always fits by wrapping further, never by cutting.
 */
@Composable
fun BigName(name: String, top: TypoStep, modifier: Modifier = Modifier, color: Color = Ember.ink, maxLines: Int = 3, maxHeight: Dp = Dp.Infinity) {
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val faces: List<TextStyle> = TypoStep.all.filter { it.size <= top.size }.map { it.style } +
        listOf(17f, 15f, 13f).map { scaled(it, FontWeight.SemiBold, 1.8f) }
    BoxWithConstraints(modifier.fillMaxWidth().clearAndSetSemantics { contentDescription = name }) {
        val width = constraints.maxWidth
        val words = name.split(Regex("\\s+")).filter { it.isNotEmpty() }
        var chosen = faces.last() to words
        if (words.isNotEmpty() && width > 0) for (f in faces) {
            fun w(s: String) = measurer.measure(s, f, softWrap = false, maxLines = 1).size.width + 1
            val lines = mutableListOf<String>()
            for (word in words) { val l = lines.lastOrNull(); if (l != null && w("$l $word") <= width) lines[lines.size - 1] = "$l $word" else lines += word }
            chosen = f to lines
            val size = with(density) { f.fontSize.toDp().value }
            val tall = (lines.size * size * NameFit.leading(size)).dp
            if (lines.size <= maxLines && words.all { w(it) <= width } && (maxHeight == Dp.Infinity || tall <= maxHeight)) break
        }
        val (style, lines) = chosen
        val size = with(density) { style.fontSize.toDp().value }
        val line = Math.round(size * NameFit.leading(size)).toFloat().dp
        Column {
            for (l in lines.ifEmpty { listOf(name) }) Box(Modifier.height(line), Alignment.CenterStart) {
                Text(l, Modifier.wrapContentWidth(Alignment.Start, unbounded = true), style = style, color = color, softWrap = false, maxLines = 1, overflow = TextOverflow.Visible)
            }
        }
    }
}

/** A headline of a few words, set tight and never cut or broken mid-word, across whatever width it's given. */
@Composable
fun PosterText(text: String, step: TypoStep, modifier: Modifier = Modifier, color: Color = Ember.ink) =
    BigName(text, step, modifier, color, maxLines = 3)
