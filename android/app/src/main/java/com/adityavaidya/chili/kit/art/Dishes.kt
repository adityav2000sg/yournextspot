package com.adityavaidya.chili.kit.art

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.OrderItem
import com.adityavaidya.chili.core.Rating
import com.adityavaidya.chili.kit.*

/** What someone had, one dish a row with how many on the right (VisitDishes in VisitView.swift). */
@Composable
fun VisitDishes(items: List<OrderItem>, title: String, modifier: Modifier = Modifier) {
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(12.dp)) {
        Text(title, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        Column(Modifier.fillMaxWidth().emberSurface(corner(Corner.tile))) {
            items.forEachIndexed { i, d ->
                Row(Modifier.padding(horizontal = 16.dp, vertical = 12.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                    Text(d.name, Modifier.weight(1f), style = Typo.body, color = Ember.ink)
                    if (d.qty > 1) Text("×${d.qty}", style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                }
                if (i < items.size - 1) Hairline(Modifier.padding(start = 16.dp))
            }
        }
    }
}

/** The words offered on the log screen (VibeWords in LogVisitView.swift). Praise only shows on a good visit, the let-downs only on a bad one. */
object VibeWords {
    val occasionWords = listOf("Date night", "With friends", "With family", "Solo", "Work", "Celebration")
    /** Occasion words older builds saved, still counted as occasions. */
    val oldOccasions = setOf("Work meal")
    /** Your own occasion words (OwnWords), once the log form keeps them. */
    var own: () -> List<String> = { emptyList() }
    fun occasions(e: Experience): List<String> = occasionWords + own().filter { it !in occasionWords }
    val praise = setOf("Hidden gem", "Worth the wait", "Great service", "Great value", "Great coffee", "Good food", "Splurge")
    fun gripes(e: Experience): List<String> = when (e) {
        Experience.Restaurant -> listOf("Overpriced", "Overhyped", "Slow service", "Small portions", "Bland", "Too loud", "Not worth the wait")
        Experience.Coffee -> listOf("Weak coffee", "Overpriced", "Slow", "Too crowded", "Nowhere to sit")
        Experience.Bar -> listOf("Weak drinks", "Overpriced", "Too loud", "Too crowded", "Slow service")
    }
    fun low(r: Rating?) = r == Rating.Meh || r == Rating.Never
    /** Everything not an occasion: what a change of score clears when it no longer fits. */
    fun vibes(e: Experience, rating: Rating?): List<String> {
        val occ = occasionWords.toSet() + oldOccasions
        val neutral = e.vibes.filter { it !in occ && it !in praise }; val good = e.vibes.filter { it in praise }
        return when (rating) {
            // No verdict yet: the good words, as most visits are. A bad score swaps them.
            null -> good + neutral
            Rating.Meh, Rating.Never -> gripes(e) + neutral
            Rating.Solid -> good.filter { it in setOf("Great value", "Good food", "Great coffee", "Great service") } + neutral + listOf("Overpriced", if (e == Experience.Coffee) "Slow" else "Slow service")
            else -> good + neutral
        }
    }
    fun isOccasion(v: String) = v in occasionWords || v in oldOccasions || v in own()
    /** Every word we ever offer for this kind of spot, at any score. */
    fun allSuggested(e: Experience): List<String> = e.vibes + gripes(e) + praise
}
