package com.adityavaidya.chili.app.passport

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.core.OrderItem
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.nav.LocalPages
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * What someone had, one dish a row with how many on the right (VisitDishes in VisitView.swift). A dish opens every place you've had it.
 * [yours]: your own visit. On a friend's, a dish opens only when you've had it too.
 */
@Composable
fun VisitDishes(items: List<OrderItem>, title: String, modifier: Modifier = Modifier, yours: Boolean = false) {
    val pages = LocalPages.current; val visits = Store.visits
    // "Tawa Sea Bream, Okra Fries" typed as one line is two dishes, each on its own row.
    val dishes = remember(items) { items.flatMap { d -> val parts = BestDish.split(d.name); if (parts.size < 2) listOf(d) else parts.map { d.copy(name = it) } } }
    val had by produceState(emptyMap<String, BestDish>(), visits) { value = withContext(Dispatchers.Default) { BestDish.make(visits).associateBy { it.id } } }
    Column(modifier.fillMaxWidth(), Arrangement.spacedBy(4.dp)) {
        Text(title, Modifier.semantics { heading() }, style = TypoStep.Group.style, color = Ember.ink)
        Column { dishes.forEachIndexed { i, d -> val mine = had[BestDish.key(d.name)]
            if (i > 0) Hairline()
            Row(Modifier.fillMaxWidth().then(if (mine != null) Modifier.rowPress { pages.push(DishPage(mine)) } else Modifier).padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                    Text(d.name, style = Typo.body, color = Ember.ink)
                    if (d.star) StarredLine(yours)
                    if (mine != null && (mine.times > 1 || !yours)) Text(if (yours) mine.reason else L("You've had this too"), style = Typo.subheadline, color = Ember.ink2)
                }
                if (d.qty > 1) Text("×${d.qty}", style = Typo.subheadline.copy(fontWeight = FontWeight.SemiBold), color = Ember.ink2)
                if (mine != null) EmberChevron()
            }
        } }
    }
}
