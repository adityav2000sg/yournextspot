package com.adityavaidya.chili.kit

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** A section title in Ember: Bricolage, with an optional count beside it (HomeEmber.swift). */
@Composable
fun EmberTitle(title: String, count: String? = null, modifier: Modifier = Modifier) = Row(modifier.semantics(mergeDescendants = true) { heading() }, Arrangement.spacedBy(8.dp)) {
    Text(title, Modifier.weight(1f, fill = false).alignByBaseline(), style = TypoStep.Section.style, color = Ember.ink)
    if (count != null) Text(count, Modifier.alignByBaseline(), style = Typo.subheadline, color = Ember.ink2)
}
