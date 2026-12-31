package com.adityavaidya.chili.kit.art

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.LocalPages
import com.adityavaidya.chili.kit.nav.Route

/** A question about one spot (QuestionCard in Plate.swift): its photo with the name on the shade, then the answer, on a plate with up to two behind it. */
@Composable
fun QuestionCard(
    place: Place, title: String, subtitle: String, modifier: Modifier = Modifier, behind: Int = 0,
    openPhoto: (() -> Unit)? = null, photoHeight: Dp = 216.dp,
    lead: @Composable () -> Unit = {}, answer: @Composable ColumnScope.() -> Unit,
) {
    val pages = LocalPages.current
    val shape = corner(Corner.hero)
    val backs = behind.coerceIn(0, 2)
    Box(modifier.fillMaxWidth().padding(bottom = (backs * 10).dp)) {
        // The edges of the ones waiting behind.
        if (backs > 1) Box(Modifier.align(Alignment.BottomCenter).padding(horizontal = 24.dp).offset(y = 20.dp).fillMaxWidth().height(90.dp).plate(shape, depth = 2))
        if (backs > 0) Box(Modifier.align(Alignment.BottomCenter).padding(horizontal = 12.dp).offset(y = 10.dp).fillMaxWidth().height(90.dp).plate(shape, depth = 1))
        Column(Modifier.fillMaxWidth().plate(shape).clip(shape)
            // The photo's own top edge catches the light, as the plate's does.
            .border(1.dp, Brush.verticalGradient(0f to Color.White.copy(alpha = 0.32f), 0.1f to Color.Transparent), shape)) {
            Box(Modifier.fillMaxWidth().pressable(shrink = false) { openPhoto?.invoke() ?: pages.push(Route.Place(place)) }.semantics { contentDescription = "$title. $subtitle" }) {
                PlaceHero(place, title, subtitle, Modifier.fillMaxWidth(), height = photoHeight, lead = lead)
            }
            Column(Modifier.fillMaxWidth().padding(16.dp), Arrangement.spacedBy(12.dp), content = answer)
        }
    }
}

/** "How was it?" on the left, a way out ("I wasn't there") on the right. */
@Composable
fun QuestionLine(decline: String, question: String = L("How was it?"), hidden: Boolean = false, action: () -> Unit) {
    Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
        Text(question, Modifier.weight(1f), style = Typo.headline, color = Ember.ink)
        Text(decline, Modifier.alpha(if (hidden) 0f else 1f).pressable(enabled = !hidden, action = action).padding(vertical = 8.dp), style = Typo.secondary.copy(fontWeight = FontWeight.Medium), color = Ember.ink2)
    }
}
