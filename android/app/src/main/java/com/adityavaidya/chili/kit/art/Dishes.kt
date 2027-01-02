package com.adityavaidya.chili.kit.art

import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.core.Rating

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
