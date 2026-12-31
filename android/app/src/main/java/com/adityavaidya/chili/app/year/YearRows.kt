package com.adityavaidya.chili.app.year

import com.adityavaidya.chili.app.passport.LookBackRow
import com.adityavaidya.chili.app.pro.FreeRules
import com.adityavaidya.chili.app.pro.Pro
import com.adityavaidya.chili.core.Store
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.nav.Route

/** Passport's ways to look back, in the iPhone's order. */
object YearRows {
    /** Set by the row for the year's video, which opens over Passport rather than as a page. */
    var video = androidx.compose.runtime.mutableStateOf(false)
    val all: List<LookBackRow> = listOf(
        LookBackRow({ L("My year on the map") }, { L("A 15-second video of every city, for Reels, TikTok and Stories") }, { YearVideo.available() && Store.visits.size >= 5 }) { video.value = true },
        LookBackRow({ L("This year and last year") }, { L("What changed in how you eat and drink") }, { HabitCompare.years(Store.visits).size > 1 }, { !Pro.works }) { it.push(Route.YearHabits) },
        LookBackRow({ L("More Hot Takes") }, { L("Any year, and every city you know well") }, { HotTakesShelf.available }, { !FreeRules.open }) { it.push(Route.HotTakes) },
        LookBackRow({ L("Your past") }, { L("Places you went to before Chili") }, { true }) { it.push(Route.YourPast) },
    )
}
