package com.adityavaidya.chili.app.pro

import androidx.compose.foundation.layout.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.core.Api
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Connectivity
import com.adityavaidya.chili.core.Place
import com.adityavaidya.chili.kit.*
import kotlinx.serialization.Serializable
import java.time.LocalDate

// MARK: - Free picks: the one place that counts them
//
// Recommend's top pick and Surprise share three picks a month on the house; after that they're part of Chili Pro until
// the next calendar month, on the phone's own clock. Opening Recommend is one pick however much you change in it, and
// each Another is one. A pick is used when a real place with a vote behind it is on screen, never for an empty answer or
// while you're offline, and the same place again the same day is the same pick. Kept on the phone, through signing out.

const val freePicks = 3
/** The offer, once, straight after setup. False here switches it off everywhere. */
const val offersAfterSetup = true

/** Another pick can be shown. With no plan to buy, nothing locks: picks go on counting, and the lock starts once there are prices. */
val Pro.canPick: Boolean get() = works || PickCount.used < freePicks || PickCount.off || !canBuy
/** The free ones are gone and the prices are still on their way: worth a moment's wait before choosing. */
val Pro.worthWaiting: Boolean get() = !works && !canBuy && loadingPlans && !PickCount.off && PickCount.used >= freePicks
/** This one can: you've already had it today, or there's one left. */
fun Pro.canPick(p: Place): Boolean = canPick || PickCount.had(p)
/** It's on screen, with its vote. */
fun Pro.usedPick(p: Place) { if (active) PickCount.tally.picked(p) else if (!notSold) PickCount.use(p) }
/** Asking Chili shares the same three, one for each conversation however long it goes on (AskTalk.isPaid). The same question again the same day is the same one. */
fun Pro.canAsk(q: String): Boolean = canPick || PickCount.had(asking = q)
/** True when one of the free ones really went on it. */
fun Pro.usedAsk(q: String): Boolean {
    if (active) { PickCount.tally.asked(q); return false }
    return !notSold && PickCount.use(asking = q)
}
/** The one that will use up the last of them, for a page that's made ready before it's on screen. */
fun Pro.willBeLastFree(p: Place): Boolean = !works && canBuy && !notSold && !PickCount.off && PickCount.counts && PickCount.used == freePicks - 1 && !PickCount.had(p)
/** The one that used up the last of them: say so on it. */
fun Pro.wasLastFree(p: Place): Boolean = !works && !canPick && PickCount.isLast(p)

object PickCount {
    /** What Pro's own tally counts (ProTally), filled in by whoever owns it. */
    interface Tally { fun picked(p: Place) {}; fun asked(q: String) {} }
    var tally: Tally = object : Tally {}

    /** `month` is the latest one a pick was used in, as months since year 0. Only a later one starts again. */
    @Serializable private data class Kept(val used: Int = 0, val day: String = "", val today: List<String> = emptyList(), val last: List<String> = emptyList(), val month: Int? = null)
    private const val key = "picks.free"
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var kept by mutableStateOf(load())
    /** Screenshots have no account: they don't count. */
    val off: Boolean get() = AppConfig.demo

    private fun load(): Kept {
        var k = runCatching { Api.json.decodeFromString(Kept.serializer(), d.getString(key, null) ?: "{}") }.getOrDefault(Kept())
        if (k.month == null && k.used > 0) {
            val p = k.day.split("-").mapNotNull { it.toIntOrNull() }
            k = k.copy(month = if (p.size == 3) minOf(p[0] * 12 + p[1], month) else month)
        }
        return k
    }

    val used: Int get() = if (newMonth) 0 else kept.used
    private val newMonth: Boolean get() = kept.month?.let { month > it } ?: false
    /** One place can come from Apple, a guide or a friend under different ids, so its name counts too. */
    private fun keys(p: Place) = listOf(p.id, p.name.lowercase())
    private val day: String get() = LocalDate.now().let { "${it.year}-${it.monthValue}-${it.dayOfMonth}" }
    val month: Int get() = LocalDate.now().let { it.year * 12 + it.monthValue }
    fun had(p: Place): Boolean = kept.day == day && keys(p).any { it in kept.today }
    private fun keys(q: String) = listOf("ask|" + q.lowercase().trim())
    fun had(asking: String): Boolean = kept.day == day && keys(asking)[0] in kept.today
    fun isLast(p: Place): Boolean = !newMonth && kept.day == day && keys(p).any { it in kept.last }

    /** Looked at in passing on the way to Surprise me, which counts its own: the one just used isn't. */
    fun giveBack(p: Place) {
        if (off || newMonth || kept.used <= 0 || !had(p)) return
        val gone = keys(p).toSet()
        val k = kept.copy(today = kept.today.filter { it !in gone }, last = kept.last.filter { it !in gone }, used = kept.used - 1)
        kept = k
        d.edit().putString(key, Api.json.encodeToString(Kept.serializer(), k)).apply()
    }

    /** Not while you're offline. */
    val counts: Boolean get() = Connectivity.online
    internal fun use(p: Place): Boolean = use(keys(p), had(p))
    internal fun use(asking: String): Boolean = use(keys(asking), had(asking = asking))
    private fun use(keys: List<String>, had: Boolean): Boolean {
        if (off || !counts || had || used >= freePicks) return false
        var k = kept
        if (newMonth) k = k.copy(used = 0, last = emptyList())
        k = k.copy(month = maxOf(k.month ?: 0, month))
        if (k.day != day) k = k.copy(day = day, today = emptyList())
        k = k.copy(today = k.today + keys, used = k.used + 1)
        if (k.used == freePicks) k = k.copy(last = keys)
        kept = k
        d.edit().putString(key, Api.json.encodeToString(Kept.serializer(), k)).apply()
        return true
    }
}

/** Where Recommend's top pick would be, once the free ones are used: one quiet row. Everything under it is as it was. */
@Composable
fun MorePicksRow(onOffer: () -> Unit) {
    Column(Modifier.fillMaxWidth().rowPress(action = onOffer)) {
        Hairline()
        Row(Modifier.padding(vertical = 16.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) {
                Text(L("As many picks as you like"), style = Typo.headline, color = Ember.ink)
                Text(L("You've had your three free ones this month."), style = Typo.secondary, color = Ember.ink2)
            }
            com.adityavaidya.chili.app.money.ProPill()
            Icon(sf("chevron.right"), null, Modifier.size(14.dp), tint = Ember.ink2)
        }
        Hairline()
    }
}
