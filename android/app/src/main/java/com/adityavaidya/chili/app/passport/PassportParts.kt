package com.adityavaidya.chili.app.passport

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import com.adityavaidya.chili.core.Experience
import com.adityavaidya.chili.kit.nav.Page
import com.adityavaidya.chili.app.spots.SpotsIn
import com.adityavaidya.chili.app.spots.SpotsScope

/** What Passport opens or shows that another part of the app builds. Each is filled where it's built; until then that part isn't there. */
object PassportParts {
    /** Your spots, narrowed to a kind, a city or an area (SpotsScope). */
    var spots: (kind: Experience?, city: String?, area: String?, areaCity: String?) -> Page = { k, c, a, ac -> SpotsIn(SpotsScope(k, c, a, ac)) }
    /** Your taste twin among your friends, and what you've spent (MoneyAndTwin.swift). Nothing to say: draw nothing. */
    var tasteTwin: (@Composable (Modifier) -> Unit)? = null
    var money: (@Composable (Modifier) -> Unit)? = null
    /** Asked for when Passport opens. */
    var loadTwin: suspend () -> Unit = {}
    /** A best-of list you've ticked places on. */
    var openGuideBook: ((Cred.ListRef) -> Unit)? = null
    /** Cities with enough in them for a guide, and making one (GuideStore). */
    var guideCities: () -> List<String> = { emptyList() }
    var makeGuide: (String) -> Unit = {}
    /** What each visit cost, all in one currency (MoneyData): the symbol, whether some were changed from another, and the amounts by visit. */
    var costs: () -> Costs? = { null }
    class Costs(val symbol: String, val approx: Boolean, val byVisit: Map<String, Double>, val format: (Double) -> String)
}
