package com.adityavaidya.chili.app.year

import androidx.compose.runtime.*
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.core.Visit
import com.adityavaidya.chili.kit.FullCover

/** Sharing a spot from its page, a visit's page or the moment after logging: the composer, over everything. */
object SpotShare { var now by mutableStateOf<Pair<Place, Visit?>?>(null) }

@Composable
fun SpotShareCover() = FullCover(SpotShare.now != null, { SpotShare.now = null }) {
    val s = remember { SpotShare.now } ?: return@FullCover
    val c by produceState<ShareCardContent?>(null) { value = ShareCardContent.make(s.first, s.second) }
    c?.let { ShareComposer(it) }
}
