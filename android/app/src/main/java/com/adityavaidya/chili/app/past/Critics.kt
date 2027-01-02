package com.adityavaidya.chili.app.past

import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.*
import androidx.compose.ui.layout.*
import androidx.compose.ui.platform.*
import androidx.compose.ui.semantics.*
import androidx.compose.ui.text.*
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import com.adityavaidya.chili.app.friends.countLabel
import com.adityavaidya.chili.app.pro.*
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.*
import com.adityavaidya.chili.kit.nav.*
import com.adityavaidya.chili.app.passport.Cred
import com.adityavaidya.chili.app.passport.GuideBook
import com.adityavaidya.chili.app.passport.GuideProgress
import com.adityavaidya.chili.app.year.ShareCardContent
import com.adityavaidya.chili.app.year.ShareComposer
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.ZoneId

/*
 * You against the critics (Critics.swift, CriticsMath.swift). For anyone with nobody to compare with: your verdict goes in first, then you
 * see which published best lists name the place. The server gets the names, never what you thought of them. A list only says a place is on
 * it: nothing here pretends to know what a critic thought of a table.
 */

/** One of your places, once per brand, with your latest verdict (1 to 5) and what the published lists say. [lists]: how many name it, null when not known yet. [covered]: the lists know this city for this kind of place, so being on none says something. */
data class CriticsSpot(val key: String, val name: String, val kind: String, val rating: Int, val lists: Int?, val covered: Boolean = false) { val isLoved: Boolean get() = rating >= 4 }

/** What your verdict on one place says about the lists: on one and you didn't care for it, on one and you loved it, on one and it was solid, or loved and on none in a city they know. */
enum class CriticsSay { wrong, agree, close, first;
    companion object { fun of(rating: Int, lists: Int, covered: Boolean): CriticsSay? = if (lists > 0) (if (rating <= 2) wrong else if (rating >= 4) agree else close) else if (covered && rating >= 4) first else null } }

class CriticsScore(spots: List<CriticsSpot>) {
    data class Kind(val kind: String, val loved: Int, val been: Int) { val share: Double get() = loved / been.toDouble() }
    private val listed = spots.filter { (it.lists ?: 0) > 0 }
    /** Places on a best list you've been to, and how many of them you loved. */
    val been = listed.size; val loved = listed.count { it.isLoved }
    /** The kind you're hardest on: at least three listed ones been to, and tougher than on something else. */
    val toughest: Kind? = listed.groupBy { it.kind }.map { (k, l) -> Kind(k, l.count { it.isLoved }, l.size) }.let { all ->
        all.filter { it.been >= 3 }.sortedWith(compareBy<Kind> { it.share }.thenByDescending { it.been }.thenBy { it.kind }).firstOrNull()?.takeIf { k -> all.any { it.share > k.share } } }
    /** Loved by you and on no list, best first. */
    val unlisted: List<String> = spots.filter { it.lists == 0 && it.covered && it.isLoved }.sortedWith(compareByDescending<CriticsSpot> { it.rating }.thenBy { it.name }).map { it.name }
}

object Critics {
    @Serializable data class Book(val id: String, val title: String)
    @Serializable data class Answer(val lists: List<Book> = emptyList(), val covered: Boolean = false)
    private var known by mutableStateOf(mapOf<String, Answer>())
    /** The last ask didn't come through, so an empty page can say so. */
    var failed by mutableStateOf(false); private set
    private val turn = Mutex(); private var since = Instant.now()
    /** Sign-out: these were the last person's places. */
    fun reset() { known = emptyMap(); failed = false }
    private fun key(p: Place) = Outlet.key(p) + "|" + p.experience.raw
    fun answer(p: Place): Answer? = known[key(p)]
    @Serializable private class P(val name: String, val kind: String, val city: String)
    @Serializable private class Ask(val places: List<P>)
    @Serializable private class Out(val places: List<Answer> = emptyList())

    /** Asks about the places it doesn't know yet, one ask after another. The lists change once a year, so a day is fresh enough. */
    suspend fun learn(places: List<Place>) = turn.withLock {
        if (Instant.now().epochSecond - since.epochSecond > 86_400) { known = emptyMap(); since = Instant.now() }
        val new = LinkedHashMap<String, Place>(); for (p in places) if (key(p) !in known) new[key(p)] = p
        if (new.isEmpty()) { failed = false; return@withLock }
        if (AppConfig.demo) { known = known + new.mapValues { demo(it.value) }; return@withLock }
        if (Api.token == null) return@withLock
        val who = Session.user?.id
        // The server takes 500 at a time.
        for (part in new.entries.chunked(500)) {
            val out = try { Api.call<Out>("POST", "/critics", Api.body(Ask(part.map { (_, p) -> P(p.name.take(160), p.experience.raw, p.cityKey.take(100)) })), timeoutSeconds = 12) } catch (e: CancellationException) { throw e } catch (_: Exception) { null }
            // Somebody else is signed in now.
            if (Session.user?.id != who) return@withLock
            if (out == null || out.places.size != part.size) { failed = true; return@withLock }
            known = known + part.mapIndexed { i, e -> e.key to out.places[i] }
        }
        failed = false
    }
    /** Your places once each, with your latest verdict. */
    fun spots(): List<CriticsSpot> = Facts.spots(Store.visits).map { r -> val a = answer(r.place); CriticsSpot(Outlet.key(r.place), r.place.name, r.place.experience.raw, r.rating.raw, a?.lists?.size, a?.covered ?: false) }
    fun say(v: Visit): CriticsSay? = answer(v.place)?.let { CriticsSay.of(v.rating.raw, it.lists.size, it.covered) }
    fun guides(n: Int): String = if (n == 0) L("Not on a list yet") else if (n == 1) L("On 1 best list") else L("On %lld best lists", n)

    /** Made up for the demo, from the same lists its guide pages show. */
    private fun demo(p: Place): Answer {
        val bars = Book("asia-bars-2026", "Asia's 50 Best Bars 2026"); val tables = Book("asia-restaurants-2026", "Asia's 50 Best Restaurants 2026"); val world = Book("world-bars-2026", "The World's 50 Best Bars 2026"); val coffee = Book("sg-coffee-2026", "Singapore's best coffee 2026")
        return Answer(mapOf("atlas-bar" to listOf(world, bars), "jigger" to listOf(bars), "odette" to listOf(tables), "burnt-ends" to listOf(tables), "common-man" to listOf(coffee), "atlas-coffee" to listOf(coffee), "chye-seng" to listOf(coffee), "tiong-bahru" to listOf(coffee))[p.id] ?: emptyList(), p.city == "Singapore" || p.city == "London")
    }

    fun rows(s: CriticsScore): List<Pair<String, String>> = buildList {
        if (s.been > 0) add((if (s.loved == 0) (if (s.been == 1) L("You didn't love the one you tried") else L("You loved none of their %lld", s.been)) else L("You loved %lld of their %lld", s.loved, s.been)) to L("Places on a best list that you've been to"))
        s.toughest?.let { t -> add((when (t.kind) { "coffee" -> L("You're toughest on cafés"); "bar" -> L("You're toughest on bars"); else -> L("You're toughest on restaurants") }) to L("You loved %lld of %lld", t.loved, t.been)) }
        s.unlisted.firstOrNull()?.let { a -> val more = s.unlisted.size - 2; add(L("Loved by you, on no list yet") to (if (s.unlisted.size == 1) a else if (more > 0) L("%@, %@ and %lld more", a, s.unlisted[1], more) else Facts.andList(listOf(a, s.unlisted[1])))) }
    }
}

/** [visit]: a visit just logged. Null: everything so far. */
@Composable
fun CriticsView(visit: Visit? = null) {
    val visits = Store.visits; val score = CriticsScore(Critics.spots()); var sharing by remember { mutableStateOf(false) }; var loaded by remember { mutableStateOf(false) }; val pages = LocalPages.current
    LaunchedEffect(visits.size) { Critics.learn(visits.map { it.place } + listOfNotNull(visit?.place)); loaded = true; GuideProgress.load() }
    val title = when (visit?.let { Critics.say(it) }) { null -> L("You against the critics"); CriticsSay.wrong -> L("You liked it less than the critics did."); CriticsSay.agree -> L("You and the critics agree."); CriticsSay.close -> L("The critics like it more."); CriticsSay.first -> L("The critics missed one.") }
    val under = if (visit == null) L("Your verdicts beside the published best lists.") else { val day = Days.say(visit.visitDate.atZone(ZoneId.systemDefault()).toLocalDate(), "dMMMM"); val m = loc(visit.moment); if (m.isEmpty()) "${visit.place.name}, $day." else L("%@ at %@, %@.", m, visit.place.name, day) }
    // Just me stays just you.
    val foot: (@Composable () -> Unit)? = if (visit != null && !visit.isJustMe) ({ Box(Modifier.fillMaxWidth().background(Theme.ground).navigationBarsPadding().padding(horizontal = Theme.margin.dp, vertical = 12.dp)) { EmberButton(L("Share my verdict")) { sharing = true } } }) else null
    ListPage("", top = 12.dp, bottom = 32.dp, hidesTabBar = visit != null, foot = foot) {
        item { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { Text(title, Modifier.semantics { heading() }, style = TypoStep.Large.style, color = Ember.ink); Text(under, style = Typo.body, color = Ember.ink2) } }
        val a = visit?.let { Critics.answer(it.place) }
        if (visit != null && a != null) item { Column(Modifier.padding(top = 24.dp)) {
            Row(Modifier.fillMaxWidth().plate(corner(Corner.card)).padding(20.dp), Arrangement.spacedBy(16.dp)) { listOf(L("You") to visit.rating.word, L("The guides") to Critics.guides(a.lists.size)).forEach { (who, said) -> Column(Modifier.weight(1f).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) { Text(who, style = Typo.subheadline, color = Ember.ink2); Text(said, style = TypoStep.Group.style, color = Ember.ink) } } }
            Column(Modifier.padding(top = if (a.lists.isEmpty()) 0.dp else 8.dp)) { a.lists.forEachIndexed { i, b -> Lined(below = i < a.lists.lastIndex) { Box(Modifier.rowPress { pages.push(GuideBook(GuideProgress.book(Cred.ListRef(b.id, b.title, 1)))) }) { PlainRowLabel(b.title) } } } }
        } }
        item { Box(Modifier.padding(top = 32.dp)) { SoFar(score, visit, loaded) } }
        if (visit == null && score.been > 0) {
            // Each listed place you've been to, the ones you disagree on first.
            val all = Facts.spots(visits).filter { !Critics.answer(it.place)?.lists.isNullOrEmpty() }.sortedWith(compareBy({ it.rating.raw }, { it.place.name }))
            item { Text(L("Their picks, your verdicts"), Modifier.padding(top = 32.dp, bottom = 12.dp).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink) }
            items(all.size) { i -> val r = all[i]; Hairline()
                Row(Modifier.fillMaxWidth().rowPress { pages.push(Route.Place(r.place)) }.padding(vertical = 12.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(16.dp), Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), Arrangement.spacedBy(4.dp)) { Text(r.place.name, style = Typo.headline, color = Ember.ink); Text(Critics.answer(r.place)?.lists?.firstOrNull()?.title ?: "", style = Typo.subheadline, color = Ember.ink2) }; RatingMark(r.rating, 28.dp) } }
        }
    }
    if (visit != null) FullCover(sharing, { sharing = false }) { val c by produceState<ShareCardContent?>(null) { value = ShareCardContent.make(visit.place, visit) }; c?.let { ShareComposer(it) } }
}

@Composable
private fun SoFar(s: CriticsScore, visit: Visit?, loaded: Boolean) {
    val rows = Critics.rows(s)
    if (rows.isNotEmpty()) Column { Text(L("So far"), Modifier.padding(bottom = 12.dp).semantics { heading() }, style = TypoStep.Section.style, color = Ember.ink)
        rows.forEach { (a, b) -> Hairline(); Column(Modifier.fillMaxWidth().padding(vertical = 16.dp).semantics(mergeDescendants = true) {}, Arrangement.spacedBy(4.dp)) { Text(a, style = Typo.headline, color = Ember.ink); Text(b, style = Typo.subheadline, color = Ember.ink2) } } }
    else if (Store.visits.isEmpty()) Text(L("Log somewhere you've been. If a guide has it too, you'll see who's right."), style = Typo.body, color = Ember.ink2)
    else if (visit == null && (Critics.failed || loaded && Critics.spots().all { it.lists != null })) Text(if (Critics.failed) L("The lists didn't load. Check your connection and come back.") else L("None of your spots are on a best list yet. When one is, you'll see who's right."), style = Typo.body, color = Ember.ink2)
}

/** Friends, before you have any: how your taste compares with the published lists, and the way to the whole page. */
@Composable
fun CriticsCard() {
    val visits = Store.visits; val rows = Critics.rows(CriticsScore(Critics.spots())); val pages = LocalPages.current
    LaunchedEffect(visits.size) { Critics.learn(visits.map { it.place }) }
    Column(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp)) {
        Text(L("No friends here yet. Compare your ratings with the critics."), Modifier.semantics { heading() }, style = TypoStep.Title.style, color = Ember.ink)
        Text(if (visits.isEmpty()) L("Log somewhere you've been. If a guide has it too, you'll see who's right.") else L("Your verdicts beside the published best lists."), style = Typo.body, color = Ember.ink2)
        if (visits.isNotEmpty()) Column(Modifier.padding(top = 8.dp)) {
            if (rows.isEmpty()) Box(Modifier.rowPress { pages.push(Route.Critics) }) { PlainRowLabel(L("You against the critics")) }
            rows.forEachIndexed { i, r -> if (i > 0) Hairline(); Box(Modifier.rowPress { pages.push(Route.Critics) }) { PlainRowLabel(r.first, r.second) } }
        }
    }
}

/** Home, just starting: shown once a place you've logged is on a list. */
@Composable
fun CriticsRow(modifier: Modifier = Modifier) {
    val visits = Store.visits; val row = Critics.rows(CriticsScore(Critics.spots())).firstOrNull(); val pages = LocalPages.current
    LaunchedEffect(visits.size) { Critics.learn(visits.map { it.place }) }
    if (row != null) Box(modifier.rowPress { pages.push(Route.Critics) }) { PlainRowLabel(L("You against the critics"), row.first) }
}
