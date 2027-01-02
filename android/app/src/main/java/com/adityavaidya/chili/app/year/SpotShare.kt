package com.adityavaidya.chili.app.year

import androidx.compose.runtime.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*

/** Sharing a spot from its page, a visit's page or the moment after logging: the composer, over everything. */
object SpotShare {
    var now by mutableStateOf<Pair<Place, Visit?>?>(null)
    internal var trying = false

    /** The two colours three friends unlock, tried on your newest visit you'd show (InviteReward.tryOn). */
    fun tryColours() {
        val v = Store.visits.filter { !it.isJustMe }.maxByOrNull { it.visitDate }
        trying = true
        now = if (v != null) v.place to v else Place(id = "reward-demo", name = L("Your favourite spot"), area = L("Your city")) to null
    }
}

@Composable
fun SpotShareCover() = FullCover(SpotShare.now != null, { SpotShare.now = null; SpotShare.trying = false }) {
    val s = remember { SpotShare.now } ?: return@FullCover
    val trying = remember { SpotShare.trying }
    val c by produceState<ShareCardContent?>(null) {
        value = ShareCardContent.make(s.first, s.second).let { if (trying && s.second == null) it.rated(Rating.Obsessed) else it }
    }
    c?.let { ShareComposer(it, if (trying) CardPaint.ember else CardPaint.rating) }
}
