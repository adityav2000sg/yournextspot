package com.adityavaidya.chili.app.home

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.material3.Text
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.past.CalendarWatch
import com.adityavaidya.chili.core.*
import com.adityavaidya.chili.kit.*
import com.adityavaidya.chili.kit.art.QuestionCard
import com.adityavaidya.chili.kit.art.QuestionLine
import com.adityavaidya.chili.kit.art.VerdictButtons
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.Instant

// MARK: - "Been there?": spots near you that friends have logged and you haven't. One tap on a verdict logs it (BeenThere.swift).

object BeenThere {
    @Serializable data class Spot(val place: PlaceDTO, val friends: List<Social.Person> = emptyList(), val best: Int = 0, val distanceM: Int = 0) {
        val id: String get() = place.applePlaceId ?: place.key
    }
    @Serializable private data class R(val places: List<Spot> = emptyList())

    var spots by mutableStateOf(listOf<Spot>()); private set
    private var askedAt: Pair<Double, Double>? = null
    private var asked = 0L
    private const val skippedKey = "beenThere.skipped"
    private val prefs get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    private var skipped by mutableStateOf((prefs.getString(skippedKey, "") ?: "").split("\u001F").filter { it.isNotEmpty() })

    /** Asks for what's around you, again only once you've moved 400 m or an hour has gone by. */
    suspend fun load() {
        if (AppConfig.demo) {
            if (spots.isNotEmpty()) return
            val mine = Store.visits.map { Outlet.key(it.place) }.toSet()
            val seen = HashSet<String>()
            spots = Store.friendVisits.filter { Outlet.key(it.place) !in mine && seen.add(it.place.id) }.take(4).mapIndexed { i, v ->
                Spot(PlaceDTO.of(v.place), listOf(Social.Person(v.friend.id, v.friend.name, v.friend.avatarVersion, v.rating.raw)), v.rating.raw, 180 + i * 240)
            }
            return
        }
        if (Api.token == null || Store.friends.isEmpty()) return
        val c = Here.coordinate(ask = false) ?: return
        val a = askedAt
        if (a != null && System.currentTimeMillis() - asked < 3_600_000 && metres(a.first, a.second, c.first, c.second) < 400) return
        val who = Store.owner
        // Two decimals is about a kilometre: the neighbourhood, never exactly where you are. Distances are worked out here.
        val q = mapOf("lat" to "%.2f".format(java.util.Locale.US, c.first), "lng" to "%.2f".format(java.util.Locale.US, c.second), "km" to "2.5")
        val r = runCatching { Api.call<R>("GET", "/friends/nearby", query = q) }.getOrNull() ?: return
        if (Store.owner != who || Api.token == null) return
        askedAt = c; asked = System.currentTimeMillis()
        spots = r.places.map { it.copy(distanceM = metres(c.first, c.second, it.place.lat ?: 0.0, it.place.lng ?: 0.0).toInt()) }
            .filter { it.distanceM <= 1600 }.sortedBy { it.distanceM }
    }

    /** What's left to ask about: not logged since, not skipped, not shut for good. */
    fun open(): List<Spot> {
        if (spots.isEmpty()) return emptyList()
        val mine = Store.visits.map { Outlet.key(it.place) }.toSet()
        return spots.filter { it.id !in skipped && Outlet.key(it.place.place) !in mine && !ClosedPlaces.isClosed(it.place.place) }
    }

    fun skip(s: Spot) {
        skipped = (skipped + s.id).takeLast(400)
        prefs.edit().putString(skippedKey, skipped.joinToString("\u001F")).apply()
    }

    /** Sign-out: these were the last person's friends and answers. */
    fun reset() { spots = emptyList(); skipped = emptyList(); askedAt = null; asked = 0; prefs.edit().remove(skippedKey).apply() }

    fun distance(m: Int): String = if (m < 1000) L("%lld m away", maxOf(50, (m / 50) * 50)) else L("%@ km away", "%.1f".format(m / 1000.0))
    fun who(s: Spot): String {
        val n = s.friends.map { it.first }
        return when (n.size) {
            0 -> L("A friend's been")
            1 -> L("%@'s been", n[0])
            2 -> L("%@ and %@ have been", n[0], n[1])
            else -> L("%@ and %lld others have been", n[0], n.size - 1)
        }
    }
}

/** One spot at a time: where, who's been, the five verdicts, and "Not yet". */
@Composable
fun BeenThereCard(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var picked by remember { mutableStateOf<Rating?>(null) }
    LaunchedEffect(Store.friends.size, Session.user?.id) { BeenThere.load() }
    val open = BeenThere.open()
    val s = open.firstOrNull() ?: return
    val reduce = LocalReduceMotion.current
    Column(modifier, Arrangement.spacedBy(16.dp)) {
        EmberTitle(L("Been there?"), Modifier.padding(horizontal = Theme.margin.dp), count = if (open.size > 1) L("%lld near you", open.size) else null)
        // The next card comes up from behind the one you answered.
        AnimatedContent(s, Modifier.padding(horizontal = Theme.margin.dp), transitionSpec = {
            (if (reduce) fadeIn(tween(220)) else scaleIn(tween(450), 0.94f, TransformOrigin(0.5f, 1f)) + fadeIn(tween(450))) togetherWith fadeOut(tween(220))
        }, contentKey = { it.id }, label = "been") { spot ->
            QuestionCard(spot.place.place, spot.place.name,
                listOf(loc(spot.place.place.realCuisine ?: spot.place.experience.single), BeenThere.distance(spot.distanceM), BeenThere.who(spot)).joinToString(", "),
                behind = open.size - 1, lead = { FaceStack(spot.friends.map { it.friend }, 34.dp) }) {
                QuestionLine(L("Not yet"), hidden = picked != null) { BeenThere.skip(spot) }
                // The pick shows for a moment, lands with a thud, and the next spot comes up.
                VerdictButtons(picked) { r ->
                    if (picked != null) return@VerdictButtons
                    picked = r
                    Haptics.play(context, Feel.Heavy)
                    scope.launch {
                        delay(320)
                        Store.undoable(L("%@ logged: %@", spot.place.name, r.word)) { CalendarWatch.quickRate(spot.place.place, r, Instant.now()) }
                        picked = null
                    }
                }
                Text(L("Tap one to log a visit for today. You can change the day later."), Modifier.padding(horizontal = 8.dp), style = Typo.caption, color = Ember.ink2)
            }
        }
    }
}
