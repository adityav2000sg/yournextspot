package com.adityavaidya.chili.app.log

import android.content.Context
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import androidx.compose.runtime.*
import com.adityavaidya.chili.app.money.SplitPerson
import com.adityavaidya.chili.app.outings.GuestInvite
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.L
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.util.UUID
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Everything on the log form (LogVisitView.swift) and the rules behind it: who came, the bill and its split, what it
 * cost, and saving. The screen itself is LogFormView.
 */
class LogForm(
    val place: Place,
    val editing: Visit? = null,
    /** When it happened, if we already know (a booking from your calendar). */
    val date: Instant? = null,
    /** A friend logged this with you: your own rating of their shared visit. */
    val joining: Outing? = null,
    /** Opened to split the bill: the whole table's is picked, and in view. */
    val splitting: Boolean = false,
    /** The verdict saved it a moment ago (Log it in two taps), and this is the rest of it. */
    val fresh: Fresh? = null,
) {
    class Fresh(val result: LogResult?, val undo: () -> Unit)

    var over by mutableStateOf(false)
    var visitDate by mutableStateOf(Instant.now())
    var result by mutableStateOf<LogResult?>(null)
    /** Null until you say. Nothing is ever saved with a verdict nobody gave. */
    var rating by mutableStateOf<Rating?>(null)
    /** Save tapped with no verdict yet: goes back up to the question. */
    var asked by mutableIntStateOf(0)
    var rank by mutableStateOf<Int?>(null)
    /** You answered "Which one wins?" on this form: only then is the ranking worth a line afterwards. */
    var compared by mutableStateOf(false)
    var moment by mutableStateOf("")
    var momentTouched by mutableStateOf(false)
    var vibes by mutableStateOf(setOf<String>())
    var answers by mutableStateOf(listOf("", ""))
    var dishes by mutableStateOf(listOf<OrderItem>())
    /** Those the last receipt put there. */
    var billDishes = listOf<OrderItem>()
    var note by mutableStateOf("")
    var with by mutableStateOf(listOf<String>())
    /** The Chili friends among them, by id: they're tagged and get a notification. */
    var withIds by mutableStateOf(listOf<String>())
    /** The friends already on it when the form opened: first in the row, fixed from then on. */
    var firstInRow by mutableStateOf(setOf<String>())
    var changingWho by mutableStateOf(false)
    /** Only you see this visit. Null until it's been chosen. */
    var justMe by mutableStateOf<Boolean?>(null)
    var initialTag = ""
    var hadBill by mutableStateOf(false)
    var left by mutableStateOf(listOf<String>())
    var shownIds by mutableStateOf(setOf<String>())
    var shownNames by mutableStateOf(setOf<String>())
    var openedBill by mutableStateOf<OutingBill?>(null)
    var tableBill by mutableStateOf<OutingBill?>(null)
    var tableCost by mutableStateOf<String?>(null)
    var ownCost by mutableStateOf<String?>(null)
    var shareShown by mutableStateOf<String?>(null)
    var notInBill by mutableStateOf(listOf<SplitPerson>())
    var putIn by mutableStateOf(listOf<SplitPerson>())
    var sameDayPeople by mutableStateOf(listOf<String>())
    var sameDayBill by mutableStateOf<OutingBill?>(null)
    var splitMode by mutableStateOf(OutingBill.Mode.Even)
    var splitValues by mutableStateOf(mapOf<String, String>())
    var totalLeads = false
    var splitTyped by mutableStateOf(listOf<String>())
    var gaveWay by mutableStateOf(setOf<String>())
    var splitWhole by mutableStateOf<Double?>(null)
    var splitNames by mutableStateOf(mapOf<String, String>())
    var newID by mutableStateOf(UUID.randomUUID().toString().lowercase())
    var linked by mutableStateOf(setOf<String>())
    /** New photos, written to the phone as they come in. */
    var photos by mutableStateOf(listOf<String>())
    var loadingPhotos by mutableIntStateOf(0)
    var keptPhotos by mutableStateOf(listOf<String>())
    var videos by mutableStateOf(listOf<String>())
    var keptVideos by mutableStateOf(listOf<String>())
    var loadingVideos by mutableIntStateOf(0)
    var clipsSaved = false
    var savedVisit by mutableStateOf<Visit?>(null)
    /** Already logged here that day: the question in place of Log it, and whether you chose to log it separately. */
    var sameDay by mutableStateOf<Visit?>(null)
    var separate by mutableStateOf(false)
    var saving by mutableStateOf(false)
    var numberPad by mutableStateOf(false)
    var loaded = false
    var costIsTable by mutableStateOf(false)
    var tableSize by mutableIntStateOf(2)
    var costSymbol by mutableStateOf<String?>(null)
    /** The table's total as a receipt had it, once one was scanned: "Just mine" then starts from your part of the bill. */
    var receiptTable by mutableStateOf<String?>(null)
    var baseline by mutableStateOf<String?>(null)
    var typedDish by mutableStateOf("")
    val typingDish: Boolean get() = typedDish.isNotBlank()
    var quietly = false
    var restored by mutableStateOf(false)
    /** The kind you corrected it to, or null for the place's own. */
    var kind by mutableStateOf<Experience?>(null)

    /** The place as it'll be saved: with your corrected kind, now or on an earlier visit. */
    val spot: Place get() {
        val known = if (editing == null) Store.visits(place).firstOrNull()?.place?.experience else null
        return place.filed(kind ?: known ?: place.experience)
    }

    val fingerprint: String get() = listOf(
        visitDate.epochSecond.toString(), (rating?.raw ?: 0).toString(), (if (compared) rank ?: -1 else -1).toString(), moment, vibes.sorted().joinToString(","),
        answers.joinToString("\u0001"), OrderItem.text(dishes), dishes.joinToString("") { if (it.star) "1" else "0" }, note, with.joinToString(","),
        (photos.size + loadingPhotos).toString(), keptPhotos.joinToString(","), (keptVideos + videos).joinToString(",") + "/$loadingVideos",
        costIsTable.toString(), tableSize.toString(), splitMode.name, splitValues.toSortedMap().entries.joinToString(",") { it.key + "=" + it.value },
        kind?.raw ?: "", if (justMe == true) "me" else "",
    ).joinToString("\u0002")
    val changed: Boolean get() = baseline?.let { it != fingerprint } ?: false

    private fun day(i: Instant): LocalDate = i.atZone(ZoneId.systemDefault()).toLocalDate()

    val dayWord: String get() {
        val d = day(visitDate); val today = LocalDate.now()
        if (d == today) return L("Today")
        if (d == today.minusDays(1)) return L("Yesterday")
        val days = ChronoUnit.DAYS.between(d, today)
        if (days < 7) return L("%lld days ago", days)
        if (days < 14) return L("Last week")
        if (days < 28) return L("%lld weeks ago", days / 7)
        val months = ChronoUnit.MONTHS.between(d.withDayOfMonth(1), today.withDayOfMonth(1))
        if (months <= 1) return L("Last month")
        return d.format(java.time.format.DateTimeFormatter.ofPattern("LLLL yyyy", java.util.Locale.forLanguageTag(com.adityavaidya.chili.kit.L10n.language)))
    }
    val people: Int get() = if (costIsTable) max(tableSize, seated.size) else 1

    // MARK: The split

    val myID: String get() = Session.user?.id ?: if (AppConfig.demo) "me" else ""
    private val members: List<Outing.Member> get() = outingNow?.people ?: emptyList()
    private fun member(named: String) = members.firstOrNull { it.answers(named) }

    /** Everyone splitting the bill, you first: tagged friends, the other names, then anyone not named. */
    val splitPeople: List<SplitPerson> get() {
        val out = seated.toMutableList()
        val extra = max(0, people - out.size)
        if (extra > 0) out += (1..extra).map { SplitPerson("x:$it", if (extra == 1) L("Someone else") else L("Someone else %lld", it)) }
        return out
    }

    /** The ones with a name in the split: everyone on the visit, but not who its bill leaves out. */
    val seated: List<SplitPerson> get() = onVisit.filter { !leftOutOfBill(it) }

    fun leftOutOfBill(p: SplitPerson): Boolean {
        if (notInBill.any { it.id == p.id }) return true
        if (p.id == "me" || notInBill.isEmpty()) return false
        val here = onVisit.map { it.id }.toSet()
        return notInBill.any { it.id != "me" && it.id !in here && PastVisits.sameName(it.label, p.label) }
    }

    /** One more in the split: somebody on the visit the bill leaves out, or a row for a name. */
    fun addToSplit() {
        val next = onVisit.firstOrNull(::leftOutOfBill)
        if (next == null) { tableSize = people + 1; splitPeopleChanged(); return }
        val count = people
        putInBill(next)
        tableSize = count + 1
        splitPeopleChanged()
    }

    /** One fewer: a row without a name goes first, then whoever you put in last. */
    fun takeFromSplit() {
        val count = people
        if (count <= seated.size) {
            val i = putIn.indexOfLast(::canLeave)
            if (i < 0) return
            val p = putIn[i]
            putIn = putIn.toMutableList().also { it.removeAt(i) }
            notInBill = notInBill + p
        }
        tableSize = count - 1
        splitPeopleChanged()
    }

    private fun canLeave(p: SplitPerson) = seated.any { it.id == p.id }
    /** The fewest the split can go down to. */
    val fewest: Int get() = min(20, max(2, seated.size - putIn.count(::canLeave)))

    private fun putInBill(p: SplitPerson) {
        val here = onVisit.map { it.id }.toSet()
        putIn = putIn + p
        notInBill = notInBill.filter { !(it.id == p.id || (it.id !in here && PastVisits.sameName(it.label, p.label))) }
    }

    val onVisit: List<SplitPerson> get() {
        // Your friends, then anyone else on the shared visit (a friend's friend): both are people on Chili, by id.
        val mine = Store.friends.filter { it.id in withIds }
        val tagged = mine + members.filter { m -> m.id in withIds && mine.none { it.id == m.id } }.map { it.friend }
        val named = with.filter { n -> tagged.none { PastVisits.sameName(n, it.name) } }
        val out = mutableListOf(SplitPerson("me", L("You")))
        out += tagged.map { SplitPerson("u:" + it.id, it.name) }
        out += named.map { n -> SplitPerson("n:$n", n, stranger = member(n) == null && Store.friend(n) == null) }
        return out
    }

    val costRow: Int? get() = spot.experience.questions.indexOfFirst { it.key == "cost" }.takeIf { it >= 0 && it < answers.size }

    private fun setAnswer(i: Int, v: String) { answers = answers.toMutableList().also { it[i] = v } }

    /**
     * What the whole table paid: what "What did it cost?" says, typed or put there by the receipt. A scanned total was kept
     * beside it once, and a total put right by hand afterwards was ignored: 1000 in the field, 1,225 saved.
     */
    val tableTotal: Pair<String, Double>? get() {
        if (!costIsTable) return null
        val i = costRow ?: return null
        return Money.parse(answers[i])
    }

    /** What the bill is in: the total's, or before there is one, what's picked beside "What did it cost?". */
    val billSymbol: String get() = tableTotal?.first ?: costSymbol ?: Currency.symbol(Currency.code(spot.country) ?: "")

    val currentBill: OutingBill? get() {
        if (!costIsTable) return null
        val table = splitPeople
        val typed = table.map { p -> if (splitMode == OutingBill.Mode.Even) null else OutingBill.share(splitValues[p.id]) }
        var total = tableTotal
        var values: List<Double?> = typed
        when (splitMode) {
            OutingBill.Mode.Even -> {}
            OutingBill.Mode.Amount -> {
                // By amount, the shares ARE the bill: the total follows whatever you type, and a blank share is nothing.
                // Emptied by hand, there's no bill until it's typed again, or a share is.
                if (totalLeads && total == null) return null
                values = typed.map { it ?: 0.0 }
                val sum = values.sumOf { it ?: 0.0 }
                // A total typed under what somebody's share already is stays as typed, and the split says it doesn't add up. The
                // shares' own sum was saved over it without a word: 120.50 typed, and Owen still owed 852.17.
                val near = if (splitDigits == 0) 1.0 else 0.01 * max(1, values.size)
                if (sum > 0 && (!totalLeads || total?.let { abs(it.second - sum) <= near } != false)) total = billSymbol to Math.round(sum * 100) / 100.0
            }
            OutingBill.Mode.Percent -> {
                // One share left blank takes whatever's left of 100%.
                if (typed.count { it == null } == 1) {
                    val rest = 100 - typed.sumOf { it ?: 0.0 }
                    if (rest >= 0) values = typed.map { it ?: rest }
                }
            }
        }
        val t = total ?: return null
        if (t.second <= 0) return null
        val extras = table.count { it.id.startsWith("x:") }
        val parts = table.zip(values).map { (p, v) ->
            when (p.id.take(2)) {
                "u:" -> OutingBill.Part(userId = p.id.drop(2), value = v)
                "n:" -> OutingBill.Part(name = p.id.drop(2), value = v)
                // Saved in English.
                else -> if (p.id == "me") (if (myID.isEmpty()) OutingBill.Part(name = "You", value = v) else OutingBill.Part(userId = myID, value = v))
                        else OutingBill.Part(name = if (extras == 1) "Someone else" else "Someone else ${p.id.drop(2)}", value = v)
            }
        }
        return OutingBill(t.first, t.second, splitMode, parts)
    }

    /** By amount, the table's total is the shares added up: written back into "What did it cost?" as you type. */
    fun totalFollowsShares() {
        if (!costIsTable || splitMode != OutingBill.Mode.Amount || totalLeads) return
        val b = currentBill ?: return
        tableTotal?.second?.let { if (sameMoney(it, b.total)) return }
        val text = Money.precise(b.currency, b.total)
        costRow?.let { i -> if (answers[i] != text) setAnswer(i, text) }
    }

    /** What stops saving: a split that doesn't add up. */
    val splitProblem: String? get() {
        if (!costIsTable || splitMode == OutingBill.Mode.Even) return null
        val b = currentBill ?: return if (splitMode == OutingBill.Mode.Amount) L("Add what the table paid to split it by amount.") else L("Add what the table paid to split it by %.")
        return b.problem
    }

    companion object {
        fun sameMoney(a: Double, b: Double) = abs(a - b) < 0.005
        fun sameCost(a: String?, b: String?): Boolean {
            val x = Money.parse(a ?: ""); val y = Money.parse(b ?: "")
            if (x != null && y != null) return x.first == y.first && sameMoney(x.second, y.second)
            return (a ?: "") == (b ?: "")
        }
    }

    fun chooseSplitMode(m: OutingBill.Mode) {
        splitMode = m
        splitValues = emptyMap()
        splitTyped = emptyList(); gaveWay = emptySet(); totalLeads = false
        splitWhole = if (m == OutingBill.Mode.Amount) tableTotal?.second else null
        settleSplit()
    }

    /** Everyone you haven't set a share for splits what's left. By amount with no total there's nothing to fit to. */
    fun settleSplit(editing: String? = null) {
        if (!costIsTable || splitMode == OutingBill.Mode.Even) return
        val whole = if (splitMode == OutingBill.Mode.Percent) 100.0 else splitWhole ?: return
        val (values, typed) = OutingBill.settle(splitPeople.map { it.id }, splitValues, splitTyped, editing, whole, splitMode, splitDigits)
        if (editing != null) gaveWay = (gaveWay + splitTyped) - typed.toSet() - editing
        splitTyped = typed
        if (values != splitValues) splitValues = values
    }

    /** Somebody came into the split or left it. What's been typed for the others stays as it is. */
    fun splitPeopleChanged() {
        if (!costIsTable || splitMode == OutingBill.Mode.Even) return
        val whole = splitWhole ?: (if (splitMode == OutingBill.Mode.Percent) 100.0 else return)
        totalLeads = false
        val ids = splitPeople.map { it.id }
        var typed = splitTyped.filter { it in ids }
        // Somebody new: only the shares nobody has set make room for them.
        if (ids.any { splitValues[it] == null }) {
            typed = ids.filter { it in gaveWay && it !in typed } + typed
            splitTyped = typed
        }
        fun sum(who: Collection<String>) = who.sumOf { OutingBill.share(splitValues[it]) ?: 0.0 }
        if (splitMode == OutingBill.Mode.Amount) {
            // Typed past the bill while somebody was at nothing: the total has followed the shares.
            val all = sum(splitValues.keys)
            if (all > whole + 0.005) splitWhole = all
            if (ids.all { it in typed }) {
                splitTyped = typed
                splitWhole = sum(ids)
                splitValues = splitValues.filterKeys { it in ids }
                return
            }
        }
        settleSplit()
        // Percentages still have to make 100, so one gives way, but it's no less yours for that.
        if (ids.all { it in typed }) splitTyped = typed
    }

    /** The total was changed by hand (or by a receipt): the shares are fitted to the new one. */
    fun totalChanged(t: Double?) {
        if (!costIsTable || splitMode != OutingBill.Mode.Amount) return
        if (t != null && sameMoney(t, splitValues.values.mapNotNull { OutingBill.share(it) }.sum())) return
        totalLeads = true
        splitWhole = t
        // Emptied: the shares nobody typed go with it.
        if (t == null) splitValues = splitValues.filterKeys { it in splitTyped }
        settleSplit()
    }

    /** A name for someone in the split who had none: they're on the visit now, with the share they had. */
    fun nameInSplit(id: String, name0: String) {
        splitNames = splitNames - id
        val name = name0.trim()
        val n = id.drop(2).toIntOrNull()
        if (name.isEmpty() || n == null) return
        val friend = Store.friend(name)
        val shown = friend?.name ?: name
        // Already at the table: nothing to add.
        if (splitPeople.any { !it.id.startsWith("x:") && it.id != "me" && PastVisits.sameName(it.label, shown) }) {
            Store.banner = L("%@ is already in the split.", shown); return
        }
        val count = people
        val extras = splitPeople.count { it.id.startsWith("x:") }
        var key = "n:$shown"
        val p = onVisit.firstOrNull { it.id != "me" && leftOutOfBill(it) && PastVisits.sameName(it.label, shown) }
        if (p != null) { putInBill(p); key = p.id }
        else {
            with = with + shown
            if (friend != null && justMe != true) {
                if (friend.id !in withIds) withIds = withIds + friend.id
                key = "u:" + friend.id
            }
        }
        tableSize = max(tableSize, count)
        // Their share comes along, and the ones still without a name close up behind them.
        fun move(from: String, to: String) {
            val v = splitValues.toMutableMap(); val had = v.remove(from); if (had != null) v[to] = had else v.remove(to); splitValues = v
            splitTyped = splitTyped.map { if (it == from) to else it }
            if (from in gaveWay) gaveWay = gaveWay - from + to
            val nm = splitNames.toMutableMap(); val hn = nm.remove(from); if (hn != null) nm[to] = hn else nm.remove(to); splitNames = nm
        }
        move(id, key)
        if (n < extras) for (k in n until extras) move("x:${k + 1}", "x:$k")
    }

    /** The visit this form saves to. Known from the start, so a link for someone who was there can lead to it already. */
    val saveID: String get() = editing?.id ?: newID

    /** A link for someone here who isn't a friend yet. None on a visit that's just for you. */
    val guestInvite: GuestInvite? get() = if (justMe == true) null else GuestInvite(saveID, spot.name) { linked = linked + it }
    /** A link went out to someone on this visit: it's shared, even with no friend tagged. */
    val sentLink: Boolean get() = justMe != true && with.any { n -> linked.any { it.equals(n, ignoreCase = true) } }

    /** Decimals the bill's money has: two, or none in yen. */
    val splitDigits: Int get() = Currency.digits(billSymbol, spot.country)

    fun tidySplit(typing: String? = null) {
        val t = OutingBill.tidy(splitValues, splitMode, splitDigits, typing)
        if (t != splitValues) splitValues = t
    }

    /** A share as it's typed: the others follow at once, and a letter or a third decimal doesn't stick. */
    fun editShare(id: String, share: String) {
        totalLeads = false
        val clean = com.adityavaidya.chili.app.money.CostText.clean(share, if (splitMode == OutingBill.Mode.Percent) 1 else splitDigits)
        splitValues = splitValues + (id to clean)
        settleSplit(id)
        totalFollowsShares()
    }

    val tagFingerprint: String get() {
        val b = currentBill?.let { runCatching { Api.json.encodeToString(OutingBill.serializer(), it) }.getOrNull() } ?: ""
        return listOf(withIds.sorted().joinToString(","), with.joinToString(","), b).joinToString("|")
    }

    /** Who came, tidied so each person is there once, a typed friend's name becomes that friend, and you're never on your own list. */
    fun normalizeWho() {
        val names = mutableListOf<String>()
        val ids = withIds.filter { it != myID }.toMutableList()
        for (n in with) {
            val t = n.trim()
            if (t.isEmpty()) continue
            val f = Store.friend(t)
            if (f != null) {
                if (f.name !in names) names += f.name
                if (f.id !in ids && justMe != true) ids += f.id
            } else {
                val g = Store.friends.firstOrNull { it.id in ids && PastVisits.sameName(t, it.name) }
                if (g != null) { if (g.name !in names) names += g.name }
                else if (names.none { it.equals(t, ignoreCase = true) }) names += t
            }
        }
        for (id in ids) Store.friends.firstOrNull { it.id == id }?.let { if (it.name !in names) names += it.name }
        if (names != with) with = names
        if (ids != withIds) withIds = ids
    }

    /** A bill saved with the visit, back into the form. */
    fun loadSplit(b: OutingBill) {
        costIsTable = true
        notInBill = emptyList(); putIn = emptyList()
        tableSize = max(2, b.parts.size)
        splitMode = b.mode
        val values = HashMap<String, String>()
        var extra = 0
        val named = onVisit; val table = named.map { it.id }.toSet()
        val keys = HashSet<String>()
        // Someone by id we can't put a name to yet takes one of the names nobody else in the bill has.
        val spare = with.filter { n -> "n:$n" in table && b.parts.none { it.name == n } }.toMutableList()
        for (p in b.parts) {
            val u = p.userId; val n = p.name
            val key = when {
                u != null && u != myID && u != "me" && "u:$u" !in table && spare.isNotEmpty() -> "n:" + spare.removeAt(0)
                u != null -> if (u == myID || u == "me") "me" else "u:$u"
                n != null && Store.friends.firstOrNull { it.id in withIds && PastVisits.sameName(n, it.name) } != null ->
                    "u:" + Store.friends.first { it.id in withIds && PastVisits.sameName(n, it.name) }.id
                n != null && n in with -> "n:$n"
                n == "You" && b.parts.none { it.userId == myID || it.userId == "me" } -> "me"
                n != null && named.firstOrNull { it.id != "me" && it.id !in keys && (it.label.equals(n, true) || PastVisits.sameName(n, it.label)) } != null ->
                    named.first { it.id != "me" && it.id !in keys && (it.label.equals(n, true) || PastVisits.sameName(n, it.label)) }.id
                else -> { extra += 1; "x:$extra" }
            }
            keys += key
            p.value?.let { values[key] = String.format(java.util.Locale.US, "%.2f", it) }
        }
        notInBill = named.filter { it.id !in keys }
        splitValues = OutingBill.tidy(values, b.mode, Currency.digits(b.currency, spot.country))
        gaveWay = emptySet()
        splitTyped = if (b.mode == OutingBill.Mode.Even) emptyList() else splitPeople.map { it.id }.filter { values[it] != null }
        splitWhole = if (b.mode == OutingBill.Mode.Amount) b.total else null
        costRow?.let { setAnswer(it, Money.precise(b.currency, b.total)) }
    }

    /** Ten photos a visit, three clips. */
    val photoRoom: Int get() = max(0, 10 - photos.size - keptPhotos.size - loadingPhotos)
    val videoRoom: Int get() = max(0, Videos.perVisit - videos.size - keptVideos.size - loadingVideos)
    val isEdit: Boolean get() = editing != null

    val outingNow: Outing? get() = joining ?: editing?.outingId?.let { OutingStore.byId[it] }

    // MARK: Kept while it isn't saved (FormDraft)

    /** The same log: this visit, your side of this shared one, or a new one here (for that booking's day, when it has one). */
    val draftKey: String get() = editing?.let { "edit|" + it.id } ?: joining?.let { "join|" + it.id } ?: ("new|" + place.id + (date?.let { "|" + Visit.dayKey(it) } ?: ""))

    /** What's on the form, or null when there's nothing to lose. */
    fun snap(): FormDraft? {
        if (!changed && !typingDish) return null
        val keys = spot.experience.questions.map { it.key }
        return FormDraft(
            visitID = saveID, base = editing, place = if (editing == null && joining == null) spot else null, shared = FormDraft.stamp(outingNow),
            visitDate = visitDate, rating = rating, rank = rank, compared = compared, moment = moment, momentTouched = momentTouched,
            vibes = vibes.sorted(), kind = kind,
            answers = keys.zip(answers).groupBy({ it.first }, { it.second }).mapValues { it.value.first() },
            dishes = dishes.map(FormDraft.Dish::of), typing = typedDish, note = note, photos = photos, clips = videos, keptPhotos = keptPhotos, keptVideos = keptVideos,
            with = with, withIds = withIds, justMe = justMe, left = left, changingWho = changingWho,
            shownIds = shownIds.toList(), shownNames = shownNames.toList(), linked = linked.toList(),
            costIsTable = costIsTable, tableSize = tableSize, costSymbol = costSymbol,
            receiptTable = receiptTable,
            splitMode = splitMode, splitValues = splitValues, splitTyped = splitTyped, gaveWay = gaveWay.toList(),
            splitWhole = splitWhole, totalLeads = totalLeads, splitNames = splitNames, notInBill = notInBill.map(FormDraft.Person::of), putIn = putIn.map(FormDraft.Person::of),
            openedBill = openedBill, tableBill = tableBill, tableCost = tableCost, ownCost = ownCost, shareShown = shareShown, hadBill = hadBill,
        )
    }

    /** What was on it when Chili closed, put back over what the form opens with. */
    suspend fun bringBack() {
        if (changed || savedVisit != null) return
        val d = FormDrafts.load(draftKey) ?: return
        // Saved after all, or logged another way since: it never becomes a second visit.
        if (!isEdit && Store.visits.any { it.id == d.visitID || joining != null && it.outingId == joining.id }) { FormDrafts.finish(draftKey, saved = true); return }
        // Changed since on another phone or by a friend: only what you'd touched goes on top.
        val base = if (isEdit && !FormDraft.same(d.base, editing)) d.base else null
        fun <T> mine(now: T, was: (Visit) -> T): Boolean = base?.let { was(it) != now } ?: true

        if (!isEdit) newID = d.visitID
        momentTouched = d.momentTouched
        kind = d.kind
        if (mine(d.visitDate) { it.visitDate }) visitDate = minOf(d.visitDate, Instant.now())
        if (mine(d.moment) { it.moment }) moment = d.moment
        if (mine(d.rating) { it.rating }) { rating = d.rating; rank = d.rank; compared = d.compared }
        if (mine(d.vibes.toSet()) { it.vibes.toSet() }) vibes = d.vibes.toSet()
        if (mine(d.note) { it.note }) note = d.note
        if (mine(d.dishes.map { it.item.label }) { v -> v.orderItems.map { it.label } } || d.typing.isNotBlank()) dishes = d.dishes.map { it.item }
        if (d.typing.isNotBlank()) dishes = dishes + OrderItem(name = d.typing.trim())
        // What was taken off stays off; what came since stays on.
        val photosThen = d.base?.photoFiles?.toSet() ?: emptySet(); val videosThen = d.base?.videoFiles?.toSet() ?: emptySet()
        keptPhotos = keptPhotos.filterNot { it in photosThen && it !in d.keptPhotos }
        keptVideos = keptVideos.filterNot { it in videosThen && it !in d.keptVideos }
        photos = photos + d.photos.filter { Photos.has(it) && it !in photos }
        videos = videos + d.clips.filter { java.io.File(Videos.root, it).exists() && it !in videos }

        // Who came and the bill are everyone's on a shared visit: put back only over what they were typed on.
        val whole = base == null && d.shared == FormDraft.stamp(outingNow)
        val qs = spot.experience.questions
        val own = qs.map { it.key }.zip(answers).toMap()
        answers = qs.map { q ->
            if (q.key == "cost" && !whole) own[q.key] ?: ""
            else { val now = d.answers[q.key] ?: ""; if (mine(now) { it.answer(q.key) ?: "" }) now else own[q.key] ?: "" }
        }
        if (whole) {
            justMe = d.justMe; left = d.left; changingWho = d.changingWho
            shownIds = shownIds + d.shownIds; shownNames = shownNames + d.shownNames; linked = d.linked.toSet()
            with = d.with; withIds = d.withIds
            costSymbol = d.costSymbol; receiptTable = d.receiptTable
            notInBill = d.notInBill.map { it.person }; putIn = d.putIn.map { it.person }; hadBill = d.hadBill
            openedBill = d.openedBill; tableBill = d.tableBill; tableCost = d.tableCost; ownCost = d.ownCost; shareShown = d.shareShown
            costIsTable = d.costIsTable; tableSize = d.tableSize; splitNames = d.splitNames
            putSplit(d)
        }
        restored = true
        if (!whole || !d.costIsTable) return
        // The split's own rules ran as people came back into it: the shares are what was typed.
        kotlinx.coroutines.delay(60)
        putSplit(d)
        val i = costRow; val c = d.answers["cost"]
        if (i != null && c != null) answers = answers.toMutableList().also { it[i] = c }
    }

    private fun putSplit(d: FormDraft) {
        splitMode = d.splitMode; splitWhole = d.splitWhole; totalLeads = d.totalLeads ?: false
        splitTyped = d.splitTyped; gaveWay = d.gaveWay.toSet(); splitValues = d.splitValues
    }

    fun prefill() {
        if (loaded) return
        loaded = true
        val booked = date
        if (editing == null && booked != null) {
            visitDate = minOf(booked, Instant.now())
            moment = com.adityavaidya.chili.app.past.CalendarWatch.moment(spot, booked) ?: spot.experience.moment(booked)
        }
        val v = editing
        val o = joining
        if (v != null) {
            visitDate = v.visitDate
            rating = v.rating
            moment = v.moment
            momentTouched = true
            vibes = v.vibes.toSet()
            answers = spot.experience.questions.map { v.answer(it.key) ?: "" }
            dishes = v.orderItems
            note = v.note
            with = v.with
            withIds = v.withIds
            justMe = v.justMe
            takeShared(v)
            keptPhotos = v.photoFiles
            keptVideos = v.videoFiles
        } else if (o != null) {
            // Their shared visit: the day, the time of day and who came are already set. The rating's yours.
            if (rating == null) rating = o.youSaid
            answers = spot.experience.questions.map { "" }
            visitDate = o.visitDate
            moment = o.moment?.ifEmpty { null } ?: spot.experience.moment(o.visitDate)
            momentTouched = true
            // Whole names, as the short form saves them: two people called Ana stay two.
            with = o.people.map { m -> Store.friends.firstOrNull { it.id == m.id }?.name ?: m.name } + o.guestNames
            withIds = o.people.map { it.id }
            shownIds = withIds.toSet(); shownNames = with.toSet()
            normalizeWho()
            o.bill?.let { loadSplit(it) }
        } else {
            answers = spot.experience.questions.map { "" }
            moment = spot.experience.defaultMoment
        }
        if (splitting && !costIsTable) wholeTable()
        firstInRow = withIds.toSet()
        initialTag = tagFingerprint
        openedBill = currentBill
    }

    /** Who came and the bill on a visit being edited. Shared, they're everyone's: what the others see is where the edit starts. */
    fun takeShared(v: Visit) {
        var bill = v.bill
        val id = v.outingId
        val o = id?.let { OutingStore.byId[it] }
        if (o != null && !Store.sharedPartWaiting(v.id)) {
            bill = o.bill
            // Taken off since, on another phone or by a friend: saving this one doesn't invite them again.
            val gone = Store.friends.filter { f ->
                o.people.none { it.id == f.id } && o.guestNames.none { PastVisits.sameName(it, f.name) } &&
                    (f.id in withIds || with.any { Store.friend(it)?.id == f.id })
            }
            fun isGone(n: String) = o.people.none { it.answers(n) } && gone.any { it.name == n || it.id == Store.friend(n)?.id }
            withIds = withIds.filter { wid -> o.people.any { it.id == wid } }
            left = with.filter(::isGone)
            with = with.filterNot(::isGone)
            shownNames = shownNames + with
            with = with.map { n -> o.people.firstOrNull { it.was != null && it.answers(n) }?.name ?: n }
            for (m in o.people) if (m.id !in withIds) { withIds = withIds + m.id; if (with.none { PastVisits.sameName(it, m.name) }) with = with + m.name }
            for (g in o.guestNames) if (with.none { it.equals(g, true) }) with = with + g
        }
        shownIds = shownIds + withIds; shownNames = shownNames + with
        normalizeWho()
        // An amount you typed yourself is yours, whatever the table's bill says.
        val own = v.outingId != null && !(v.answer("cost") ?: "").isEmpty() && (v.answer("costTable") ?: "").isEmpty()
        if (own) {
            tableBill = if (v.clearBill == true) null else bill ?: v.outingId?.let { OutingStore.byId[it]?.bill }
            bill = null
        }
        hadBill = bill != null
        bill?.let { loadSplit(it) }
    }

    /** "Just mine": your own amount, starting from your part of the bill. */
    fun justMine() {
        if (!costIsTable) return
        val i = costRow; val was = openedBill; val t = tableTotal
        val asOpened = was != null && t != null && t.first == was.currency && sameMoney(t.second, was.total)
        if (i != null && (receiptTable != null || asOpened)) {
            tableCost = answers[i]
            val share = costAnswers()["cost"] ?: ""
            shareShown = if (ownCost == null) share else null
            setAnswer(i, ownCost ?: share)
        }
        costIsTable = false
    }

    fun wholeTable() {
        if (costIsTable) return
        tableBill?.let { b ->
            costRow?.let { ownCost = answers[it] }
            tableBill = null
            loadSplit(b)
            openedBill = currentBill
            return
        }
        val i = costRow; val t = tableCost
        if (i != null && t != null) {
            ownCost = if (answers[i] == shareShown) null else answers[i]
            setAnswer(i, t)
            tableCost = null
        }
        costIsTable = true
        tableSize = max(tableSize, seated.size)
    }

    /** Nobody else has rated this shared visit yet, so its bill is only yours to take off. */
    val billOnlyYours: Boolean get() {
        val id = editing?.outingId ?: return true
        return OutingStore.byId[id]?.people?.all { !it.joined } ?: false
    }

    /** There's a bill on the shared visit that "Just mine" leaves alone. */
    val billStays: Boolean get() = !costIsTable && (tableBill != null || hadBill && !billOnlyYours || joining != null && openedBill != null)

    /** The shared copy, fetched as the form opens: taken only while nothing on the form has been touched. */
    suspend fun refreshShared() {
        joining?.let { return refreshBill(it) }
        val v = editing ?: return
        val id = v.outingId ?: return
        if (AppConfig.demo) return
        val had = OutingStore.byId[id]?.updatedAt
        val o = OutingStore.get(id) ?: return
        if (had == o.updatedAt || changed || numberPad) return
        costIsTable = false; splitValues = emptyMap(); splitTyped = emptyList(); splitMode = OutingBill.Mode.Even; notInBill = emptyList(); putIn = emptyList()
        tableBill = null; tableCost = null; ownCost = null; shareShown = null
        costRow?.let { setAnswer(it, v.answer("cost") ?: "") }
        with = v.with; withIds = v.withIds
        shownIds = emptySet(); shownNames = emptySet()
        takeShared(v)
        initialTag = tagFingerprint
        openedBill = currentBill
        baseline = fingerprint
    }

    /** Their split, on a visit you've just said yes to: the invitation comes without it. Never over a cost you've typed. */
    private suspend fun refreshBill(o: Outing) {
        if (o.bill != null) return
        val b = OutingStore.billAfterYes(o.id) ?: return
        if (costIsTable || costAnswers().isNotEmpty() || numberPad) return
        val was = changed; val tags = tagFingerprint
        loadSplit(b)
        openedBill = currentBill
        if (tags == initialTag) initialTag = tagFingerprint
        if (!was) baseline = fingerprint
    }

    /** A different kind: its own questions (keeping answers that carry over) and a fresh ranking against that list. */
    fun chooseKind(e: Experience) {
        if (e == spot.experience) return
        val old = spot.experience.questions.map { it.key }.zip(answers).toMap()
        kind = e
        answers = e.questions.map { old[it.key] ?: "" }
        rank = null
        if (!momentTouched) moment = e.moment(visitDate)
    }

    /** Your visit to this place on the day you picked, if there is one (a new log only). */
    val sameDayVisit: Visit? get() {
        if (isEdit || joining != null) return null
        val d = day(visitDate)
        return Store.visits.firstOrNull { it.place.id == spot.id && day(it.visitDate) == d }
    }

    /** Something typed here and something on that visit already: a visit keeps one. */
    fun twoBills(v: Visit): String? {
        val new = costAnswers()
        val typed = (new["costTable"] ?: new["cost"])?.let { Money.parse(it) } ?: return null
        val shared = v.outingId?.let { OutingStore.byId[it]?.bill } ?: sameDayBill ?: v.bill
        val there = shared?.let { it.currency to it.total } ?: (v.answers["costTable"] ?: v.answer("cost"))?.let { Money.parse(it) } ?: return null
        if (there.second <= 0) return null
        val amount = Money.exact(there.first, there.second, v.place.country)
        // As addToSameDay does: a bill for the table stays unless this one is for the table too.
        if (currentBill == null && (shared != null || v.answers["costTable"] != null)) return L("The %@ bill already on it stays. Log separately to keep both.", amount)
        if (typed.first == there.first && sameMoney(typed.second, there.second)) return null
        return L("This replaces the %@ already on it. Log separately to keep both.", amount)
    }

    /** People already on that visit who aren't in the bill on this form. */
    fun leftOut(v: Visit): List<String> {
        if (currentBill == null) return emptyList()
        val out = mutableListOf<String>()
        for (n in Store.companyNames(v) + sameDayPeople) if ((with + out).none { PastVisits.sameName(it, n) }) out += n
        return out
    }

    /** Your part of an even split, in the currency's own decimals. */
    private fun evenShare(m: Pair<String, Double>): Double {
        val unit = if (Currency.digits(m.first, spot.country) == 0) 1.0 else 100.0
        return Math.round(m.second / people * unit) / unit
    }

    /** What it cost, as it's saved: your share under "cost", and the whole table's total beside it. */
    fun costAnswers(): Map<String, String?> {
        val a = HashMap<String, String?>()
        val i = costRow
        if (i != null) {
            val typed = answers[i].trim()
            if (typed.isEmpty()) return emptyMap()
            a["cost"] = typed
            if (costIsTable) {
                Money.parse(typed)?.let { m ->
                    // A bill for the whole table is kept as the table total, and your cost becomes your fair share.
                    a["costTable"] = typed
                    a["cost"] = Money.precise(m.first, evenShare(m))
                }
            }
        }
        // Split by % or amount: what you paid is your part of it.
        val bill = currentBill
        if (bill != null && bill.mode != OutingBill.Mode.Even && bill.problem == null) bill.amounts(splitDigits).firstOrNull()?.let { mine ->
            a["cost"] = Money.precise(bill.currency, mine)
            a["costTable"] = Money.precise(bill.currency, bill.total)
        }
        // A bill you're not in isn't what you spent: that stays as it was.
        if (costIsTable && notInBill.any { it.id == "me" }) a["cost"] = editing?.answers?.get("cost")
        return a
    }

    /** Adds this log's new photos, clips, note, dishes, people and bill to the visit already there that day, as one change Undo takes back. */
    fun addToSameDay(v: Visit, done: () -> Unit) {
        if (saving) return
        saving = true
        normalizeWho()
        val cost = costAnswers(); val bill = currentBill
        val names = with; val ids = withIds
        var merged = Store.visits.firstOrNull { it.id == v.id } ?: v
        val photoRoom = max(0, 10 - merged.photoFiles.size)
        Photos.delete(photos.drop(photoRoom))
        val clipRoom = max(0, Videos.perVisit - merged.videoFiles.size)
        Videos.delete(videos.drop(clipRoom))
        merged = merged.copy(photoFiles = merged.photoFiles + photos.take(photoRoom), videoFiles = merged.videoFiles + videos.take(clipRoom))
        clipsSaved = true
        val before = merged
        // The bill on this phone may be older than the one everyone sees, so it isn't sent along with new people.
        if (bill == null && merged.outingId != null && !Store.sharedPartWaiting(v.id)) merged = merged.copy(bill = null)
        val addNames = names.filter { n -> Store.companyNames(merged).none { it.equals(n, true) } }
        merged = merged.copy(with = merged.with + addNames)
        if (!merged.isJustMe) merged = merged.copy(withIds = merged.withIds + ids.filter { it !in merged.withIds })
        // A whole-table bill already on that visit stays, unless this log has one of its own.
        if (cost.isNotEmpty() && (bill != null || (merged.bill == null && merged.answers["costTable"] == null && merged.outingId?.let { OutingStore.byId[it]?.bill } == null))) {
            val a = merged.answers.toMutableMap()
            cost["cost"]?.let { a["cost"] = it } ?: a.remove("cost")
            cost["costTable"]?.let { a["costTable"] = it } ?: a.remove("costTable")
            merged = merged.copy(answers = a)
        }
        if (bill != null) {
            val knew = merged.bill != null || merged.outingId?.let { OutingStore.byId[it]?.bill } != null
            merged = merged.copy(bill = bill, clearBill = null, newBill = if (!knew && merged.outingId != null) true else null)
        }
        // Logged as Just me, so what's added here mustn't end up on a visit friends can see.
        if (justMe == true) merged = merged.copy(justMe = true, outingId = null, withIds = emptyList())
        val n = note.trim()
        if (n.isNotEmpty() && !merged.note.contains(n)) merged = merged.copy(note = if (merged.note.isEmpty()) n else merged.note + "\n\n" + n)
        val items = merged.orderItems.toMutableList()
        for (d in dishes) if (d.name.isNotBlank()) {
            val i = items.indexOfFirst { it.name.equals(d.name, true) }
            if (i >= 0) items[i] = items[i].copy(qty = items[i].qty + d.qty, star = items[i].star || d.star) else items += d
        }
        if (items.isNotEmpty()) merged = merged.copy(answers = merged.answers + mapOf("dishes" to (OrderItem.encode(items) ?: ""), "order" to OrderItem.text(items)))
        val final = merged
        Store.undoable(L("Added to your visit to %@", spot.name)) { Store.log(final, null, before) }
        // New people or a new bill go to the shared visit too.
        if (!final.isJustMe && (final.withIds.isNotEmpty() || final.outingId != null || sentLink) &&
            (final.withIds != before.withIds || final.with != before.with || bill != null || sentLink)) Store.shareOuting(final.id)
        Store.saveNow()
        saving = false
        done()
    }

    /**
     * Saves the visit. Returns false when it couldn't yet (no verdict, or the same-day question to answer first).
     * `close` ends the form; otherwise the card to share comes up (savedVisit).
     */
    fun save(close: () -> Unit): Boolean {
        if (saving) return false
        val rating = rating
        if (rating == null) { asked += 1; return false }
        // A name still being typed in the split counts: the last one first, as naming one moves up those after it.
        if (costIsTable) for ((id, name) in splitNames.entries.sortedByDescending { it.key }) nameInSplit(id, name)
        // Already logged here that day: ask first (once), in place of the button.
        if (!separate && sameDay == null) sameDayVisit?.let { sameDay = it; return false }
        normalizeWho()
        saving = true
        // Nothing added since the verdict: there's nothing to save again.
        val f = fresh; val e = editing
        if (f != null && e != null && !changed) {
            result = f.result
            clipsSaved = true; saving = false
            if (quietly) { close(); return true }
            savedVisit = Store.visits.firstOrNull { it.id == e.id } ?: e
            return true
        }
        finishSave(rating, keptPhotos + photos, close)
        return true
    }

    private fun finishSave(rating: Rating, files0: List<String>, close: () -> Unit) {
        val e = editing
        // Photos and clips that reached this visit while its form was open stay on it.
        var files = files0; var clips = keptVideos + videos
        if (e != null) Store.visits.firstOrNull { it.id == e.id }?.let { now ->
            files = files + now.photoFiles.filter { it !in e.photoFiles && it !in files }
            clips = clips + now.videoFiles.filter { it !in e.videoFiles && it !in clips }
        }
        // The order as rows, plus readable text for older builds.
        val qs = spot.experience.questions
        qs.indexOfFirst { it.key == "order" }.takeIf { it >= 0 && it < answers.size }?.let { setAnswer(it, OrderItem.text(dishes)) }
        val a = HashMap<String, String>()
        // Keep answers to questions older builds asked, so editing never loses anything.
        if (e != null) {
            val current = qs.flatMap { listOf(it.key) + it.legacy }.toSet()
            for ((k, v) in e.answers) if (k !in current) a[k] = v
        }
        qs.forEachIndexed { i, q -> if (i < answers.size && answers[i].isNotBlank()) a[q.key] = answers[i].trim() }
        // An amount of your own isn't part of a bill any more.
        if (e != null && !costIsTable && (hadBill || !sameCost(a["cost"], e.answer("cost")))) a.remove("costTable")
        for ((k, v) in costAnswers()) if (v == null) a.remove(k) else a[k] = v
        OrderItem.encode(dishes)?.let { a["dishes"] = it } ?: a.remove("dishes")
        if (dishes.isEmpty()) a.remove("order")
        val bill = currentBill
        // Just me: the names stay on your visit, but nobody is tagged or told. It leaves a visit it was shared on, too.
        val alone = justMe == true
        val tagged = if (alone) emptyList() else withIds
        // A link made from this form may have shared the visit since it opened.
        val sharedAs = e?.let { x -> Store.visits.firstOrNull { it.id == x.id }?.outingId } ?: e?.outingId
        var visit = Visit(
            id = saveID, place = spot, visitDate = visitDate, moment = moment, rating = rating, rank = rank?.let { it + 1 },
            vibes = e?.takeIf { it.vibes.toSet() == vibes }?.vibes ?: vibes.sorted(), answers = a, note = note.trim(),
            with = with + left.filter { n -> with.none { it == n || PastVisits.sameName(it, n) } }, photoFiles = files, videoFiles = clips,
            outingId = if (alone) null else joining?.id ?: sharedAs, withIds = tagged, bill = bill,
            // Back to "Just mine" on a shared visit that had a bill: it comes off, unless a friend is in it by now.
            clearBill = if (!alone && bill == null && e?.outingId != null && (hadBill && billOnlyYours || e.clearBill == true)) true else null,
            justMe = justMe,
        ).settled()
        var unsent = false
        if (!alone) {
            // Said by name, so nobody else goes: a phone that hasn't heard of somebody doesn't take them off.
            val before = e?.let { x -> Store.visits.firstOrNull { it.id == x.id } }
            val off = (shownIds + (before?.takenOff ?: emptyList())) - tagged.toSet()
            val names = (shownNames + (before?.namesOff ?: emptyList())) - with.toSet()
            visit = visit.copy(takenOff = off.toList().ifEmpty { null }, namesOff = names.toList().ifEmpty { null })
            // Untouched here, it stays as everyone has it: this one may be older.
            val waiting = before?.let { Store.sharedPartWaiting(it.id) } ?: false
            visit = visit.copy(newBill = if (bill != null && visit.outingId != null && (openedBill == null || waiting && before?.newBill == true)) true else null)
            // Shared while the form was open (a link sent from it), nobody else has it yet, so it goes along.
            val nobodyHasIt = e != null && e.outingId == null && visit.outingId?.let { OutingStore.byId[it]?.bill } == null
            if (visit.outingId != null && bill == openedBill && !waiting && !nobodyHasIt) visit = visit.copy(bill = null)
            unsent = visit.outingId != null && visit.bill != null && nobodyHasIt
        }
        val tag = (tagged.isNotEmpty() || visit.outingId != null) && tagFingerprint != initialTag || sentLink || unsent
        clipsSaved = true
        val k = kind
        val write: () -> LogResult = {
            // You changed the kind here: every visit and list with this place follows.
            if (k != null) Store.setExperience(k, place.id)
            Store.log(visit, rank, e)
        }
        val f = fresh
        result = if (f != null) { val now = write(); f.result ?: now }
                 else Store.undoable(if (isEdit) L("Saved your changes to %@", spot.name) else L("Logged %@", spot.name), held = !isEdit, change = write)
        result = result?.let { it.copy(compared = compared && rank != null && rating.raw >= Rating.Solid.raw) }
        if (tag) Store.shareOuting(visit.id)
        // On the phone before the next screen is drawn.
        Store.saveNow()
        joining?.let { OutingStore.joined(it.id) }
        // Tagged a friend: offer to link the older visits with them too, once this screen closes.
        val newlyTagged = tagged.filter { it !in (editing?.withIds ?: emptyList()) }
        if (newlyTagged.isNotEmpty()) com.adityavaidya.chili.app.past.PastLinks.offerAfterTagging(newlyTagged)
        // Logged somewhere today in another city: you're there, so Home follows you.
        if (!isEdit && day(visitDate) == LocalDate.now() && Store.city.id != spot.cityKey) Store.cityID = spot.cityKey
        saving = false
        if (isEdit && f == null) { close(); com.adityavaidya.chili.app.past.PastLinks.logScreenClosed() }
        else if (quietly) close() else savedVisit = visit
    }

    // MARK: Photos and clips

    /** Photos picked: each written to the phone, shrunk, in the order picked. */
    suspend fun addPhotos(context: Context, uris: List<Uri>) {
        val take = uris.take(photoRoom)
        loadingPhotos += take.size
        for (u in take) {
            val name = withContext(Dispatchers.IO) { PhotoWrite.save(context, u) }
            loadingPhotos = max(0, loadingPhotos - 1)
            if (name != null) photos = photos + name
        }
    }

    /** Clips: a minute at most each, three a visit. */
    suspend fun addClips(context: Context, uris: List<Uri>) {
        val take = uris.take(videoRoom)
        if (uris.size > take.size) Store.banner = L("Three videos a visit. The first %lld are in.", Videos.perVisit)
        loadingVideos += take.size
        for (u in take) {
            val name = withContext(Dispatchers.IO) { PhotoWrite.clip(context, u) }
            loadingVideos = max(0, loadingVideos - 1)
            if (name != null) videos = videos + name else Store.banner = L("That video couldn't be added.")
        }
    }

    /** Closed without saving: the clips and photos written for this log go too (saved ones belong to the visit). */
    fun discardMedia() {
        if (clipsSaved) return
        Photos.delete(photos); Videos.delete(videos)
    }
}

/** Writing a picked photo or clip into Chili's own folder on the phone. */
object PhotoWrite {
    /** The photo, at most 2048 px on its long side, as JPEG. Returns its name. */
    fun save(context: Context, uri: Uri): String? = runCatching {
        val bmp: Bitmap = if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(context.contentResolver, uri)) { d, info, _ ->
                val s = info.size; val long = max(s.width, s.height)
                if (long > 2048) { val f = 2048f / long; d.setTargetSize((s.width * f).toInt(), (s.height * f).toInt()) }
                d.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            }
        } else {
            @Suppress("DEPRECATION") val b = MediaStore.Images.Media.getBitmap(context.contentResolver, uri)
            val long = max(b.width, b.height)
            if (long > 2048) Bitmap.createScaledBitmap(b, b.width * 2048 / long, b.height * 2048 / long, true) else b
        }
        val name = UUID.randomUUID().toString().uppercase() + ".jpg"
        Photos.file(name).outputStream().use { bmp.compress(Bitmap.CompressFormat.JPEG, 82, it) }
        name
    }.getOrNull()

    /** The clip, copied as it is when it's a minute or less. Returns its name. */
    fun clip(context: Context, uri: Uri): String? = runCatching {
        val ms = MediaMetadataRetriever().run { setDataSource(context, uri); val d = extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull(); release(); d } ?: 0
        if (ms > 61_000) return null
        val name = UUID.randomUUID().toString().uppercase() + ".mp4"
        val out = File(Videos.root, name)
        context.contentResolver.openInputStream(uri)?.use { i -> out.outputStream().use { i.copyTo(it) } } ?: return null
        name
    }.getOrNull()
}
