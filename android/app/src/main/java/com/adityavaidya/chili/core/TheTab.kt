package com.adityavaidya.chili.core

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*
import java.time.Instant
import kotlin.math.abs

/*
 * The tab: who owes whom, added up over shared bills (TheTab.swift). A bill counts once somebody has said who paid it. Whoever
 * paid ticks a share off when it arrives; whoever owes can say they've paid, and it's still owed until the other one agrees.
 * Chili only keeps the sums. Ticking off one bill is free, and so is the first friend's tab opened, for good; a tab with
 * everyone and a whole trip settled at once are Pro. Server: server/src/routes/tab.ts.
 */

/** "u:<user id>" for somebody on Chili, "n:<name in small letters>" for a name typed in: the server's own spelling. */
object TabKey {
    fun of(userId: String?, name: String?): String = if (userId != null) "u:$userId" else "n:" + (name ?: "").lowercase().split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
    val me: String get() = "u:" + if (AppConfig.demo) "me" else Session.user?.id ?: ""
}

@Serializable
data class TabPerson(
    val key: String, val userId: String? = null, val name: String? = null, val avatarVersion: Long? = null, val totals: List<Total> = emptyList(),
    val claimed: Boolean = false, @Serializable(with = InstantSerializer::class) val settledAt: Instant? = null, val bills: List<Bill> = emptyList(),
) {
    @Serializable data class Total(val currency: String, val country: String? = null, val amount: Double) { val words: String get() = Money.exact(currency, abs(amount), country ?: "") }
    /** `amount`: + they owe you. `left` is what's still to pay of it. */
    @Serializable
    data class Bill(val outingId: String, val clientKey: String? = null, val place: String, val country: String? = null, @Serializable(with = InstantSerializer::class) val visitDate: Instant,
                    val currency: String, val amount: Double, val left: Double, val youPaid: Boolean, val claimed: Boolean = false, val settled: Boolean = false) {
        val words: String get() = (if (amount < 0) "−" else "") + plain
        val plain: String get() = Money.exact(currency, abs(if (settled) amount else left), country ?: "")
    }
    val full: String get() = name?.let(::loc) ?: L("Someone")
    val first: String get() = if (userId == null) full else FirstName.of(full)
    val friend: Friend get() = Friend(userId ?: "contact-$full", full, avatarVersion)
    /** Every sum goes one way, or there's nothing left. */
    val owesYou: Boolean get() = totals.isNotEmpty() && totals.all { it.amount > 0 }
    val youOwe: Boolean get() = totals.isNotEmpty() && totals.all { it.amount < 0 }
    val square: Boolean get() = totals.isEmpty()
}

object TabStore {
    var people by mutableStateOf(listOf<TabPerson>()); private set
    /** Whose tab is free for good: the first one sent or settled. Looking uses nothing up. */
    var free by mutableStateOf<String?>(null); private set
    var loaded by mutableStateOf(false); private set
    /** Nothing to show and no answer. */
    var failed by mutableStateOf(false); private set
    var problem by mutableStateOf<String?>(null)
    private var whose = ""

    val unsettled: List<TabPerson> get() = people.filter { !it.square }
    val shows: Boolean get() = people.isNotEmpty()
    fun person(key: String) = people.firstOrNull { it.key == key }

    /** Everyone together, in the money there's most of. */
    val sums: List<TabPerson.Total> get() {
        val by = LinkedHashMap<String, TabPerson.Total>()
        for (t in people.flatMap { it.totals }) {
            val k = t.currency + if (Currency.digits(t.currency, t.country ?: "") == 0) "0" else "2"
            by[k] = TabPerson.Total(t.currency, t.country, (((by[k]?.amount ?: 0.0) + t.amount) * 100).swRounded() / 100)
        }
        return by.values.filter { it.amount != 0.0 }.sortedByDescending { abs(it.amount) }
    }
    fun reset() { people = emptyList(); free = null; loaded = false; failed = false }

    suspend fun load() {
        val me = Session.user?.id ?: ""
        if (whose != me) { reset(); whose = me }
        if (AppConfig.demo) { if (!loaded) { people = demo(); loaded = true }; return }
        if (Api.token == null) return
        val r = quiet { Api.call<JsonElement>("GET", "/tab") }
        if ((Session.user?.id ?: "") != me) return
        failed = r == null && !loaded
        if (r == null) return
        val got = lossyList<TabPerson>(r.field("people"))
        FirstName.meet(got.filter { it.userId != null }.map { it.friend })
        people = got; free = r.str("free"); loaded = true
    }

    /** This one opens without Pro: theirs is the free one, there isn't one yet, or you're the one who owes. */
    fun opens(key: String): Boolean = person(key)?.youOwe == true || ProGate.active() || !ProGate.canBuy() || free == null || free == key
    fun used(key: String) {
        if (free != null || ProGate.active() || !(ProGate.canBuy() || AppConfig.demo)) return
        free = key
        if (AppConfig.demo) return
        Store.scope.launch { quiet { Api.call<JsonElement>("POST", "/tab/free", buildJsonObject { put("with", key) }) }?.let { free = it.str("free") } }
    }
    val freeName: String? get() = free?.let { person(it)?.first }

    // MARK: Changes

    private suspend fun change(go: suspend () -> Unit): Boolean = try { go(); load(); true } catch (e: CancellationException) { throw e }
        catch (e: Exception) { problem = (e as? ApiError)?.text ?: L("That didn't go through. Try again."); false }

    suspend fun payer(who: String, outing: String) = onBill(outing, { it.copy(paidBy = who, paid = emptyList(), claimed = emptyList()) }) { Api.empty("PUT", "/outings/$outing/payer", buildJsonObject { put("who", who) }) }
    suspend fun paid(who: String, on: Boolean, outing: String, sure: Boolean) = onBill(outing, { o ->
        val paid = (o.paid ?: emptyList()) - who; val said = (o.claimed ?: emptyList()) - who
        o.copy(paid = if (on && sure) paid + who else paid, claimed = if (on && !sure) said + who else said)
    }) { Api.empty("PUT", "/outings/$outing/paid", buildJsonObject { put("who", who); put("paid", on) }) }

    /** Shown at once, and saved one after another so two quick taps can't arrive the wrong way round. */
    private val saving = Mutex()
    private var waiting = 0
    private val saved = HashMap<String, Outing?>()
    private suspend fun onBill(outing: String, shown: (Outing) -> Outing, save: suspend () -> Unit) {
        if (waiting == 0) saved.clear()
        if (outing !in saved) saved[outing] = OutingStore.byId[outing]
        OutingStore.patch(outing, shown)
        if (AppConfig.demo) return
        waiting++
        try {
            saving.withLock {
                // It didn't save: back to what's true, not what was tapped.
                if (change(save)) saved[outing] = OutingStore.get(outing)
                else saved[outing]?.let { was -> OutingStore.patch(outing) { it.copy(paidBy = was.paidBy, paid = was.paid, claimed = was.claimed) } }
            }
        } finally { waiting-- }
    }

    /** Everything between the two of you. Gives back what Undo needs. */
    suspend fun settle(key: String): String? {
        if (AppConfig.demo) {
            val p = person(key) ?: return null
            demoBefore = p
            people = people.map { if (it.key != key) it else p.copy(totals = if (p.youOwe) p.totals else emptyList(), claimed = p.youOwe, settledAt = if (p.youOwe) null else Instant.now(),
                bills = p.bills.map { b -> b.copy(left = if (p.youOwe) b.left else 0.0, claimed = p.youOwe, settled = !p.youOwe) }) }
            return "demo"
        }
        var batch: String? = null
        change { batch = Api.call<JsonElement>("POST", "/tab/settle", buildJsonObject { put("with", key) }).str("batch") }
        return batch
    }
    private var demoBefore: TabPerson? = null
    suspend fun undo(batch: String): Boolean {
        if (AppConfig.demo) { demoBefore?.let { b -> people = people.map { if (it.key == b.key) b else it } }; return true }
        return change { Api.empty("POST", "/tab/undo", buildJsonObject { put("batch", batch) }) }
    }
    suspend fun link(key: String): String? = if (AppConfig.demo) AppConfig.apiBase + "/t/demo" else quiet { Api.call<JsonElement>("POST", "/tab/link", buildJsonObject { put("with", key) }) }?.str("url")

    /** Made-up friends and dinners, for the demo. */
    private fun demo(): List<TabPerson> {
        val c = DemoSpots.money; val land = DemoSpots.place("cicheti").country
        fun bill(id: String, days: Long, amount: Double, mine: Boolean) = TabPerson.Bill("demo-tab-$id-$days", null, DemoSpots.place(id).name, land, Instant.now().minusSeconds(86_400 * days), c, amount, amount, mine)
        fun who(id: String, name: String, bills: List<TabPerson.Bill>): TabPerson {
            val sum = (bills.sumOf { it.left } * 100).swRounded() / 100
            return TabPerson("u:$id", id, name, totals = if (sum == 0.0) emptyList() else listOf(TabPerson.Total(c, land, sum)), bills = bills)
        }
        return listOf(who("f-arjun", "Arjun", listOf(bill("cicheti", 2, 55.8, true), bill("burnt-ends", 11, 62.0, true), bill("cicheti", 18, -24.5, false))),
            who("f-priya", "Priya", listOf(bill("cicheti", 2, 55.8, true), bill("burnt-ends", 20, 28.4, true))), who("f-mei", "Mei", listOf(bill("burnt-ends", 5, -28.4, false))))
    }
}

/** Whether Chili Pro is on, and can be bought at all here (Pro and FreeRules on the iPhone). The Pro screens fill it in; until then nothing is locked. */
object ProGate {
    var active: () -> Boolean = { false }
    var canBuy: () -> Boolean = { false }
    /** FreeRules.canScan and scanned(): one receipt is free, then it's Pro's. */
    var canScan: () -> Boolean = { true }
    var scanned: () -> Unit = {}
    /** The way on without Pro, offered under the plans while they're open ("type it in"). */
    var other: (() -> Unit)? = null
}
