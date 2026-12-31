package com.adityavaidya.chili.app.passport

import kotlinx.serialization.Serializable
import java.time.Instant

/* Your guide: one city, in your name. What goes in it, worked out from your own visits (GuideDraft.swift). No screens and no
 * network here, so the rules about what may leave the phone can be tested on their own. */

/** One place as the page shows it. Dates and who you were with have no field here, so they can't be sent. */
@Serializable
data class GuidePlace(
    val key: String, val name: String, val kind: String, val cuisine: String? = null, val area: String? = null, val lat: Double? = null, val lng: Double? = null,
    val verdict: Int, val order: String? = null, val vibe: String? = null, val note: String? = null, val price: Int? = null, val photoId: String? = null,
)

/** A visit, cut down to what a guide could use. */
data class GuideVisit(
    val key: String, val name: String, val kind: String, val cuisine: String? = null, val area: String? = null, val lat: Double = 0.0, val lng: Double = 0.0,
    val verdict: Int, val at: Instant, val justMe: Boolean = false, val dishes: List<Pair<String, Boolean>> = emptyList(), val vibes: List<String> = emptyList(),
    val note: String = "", val price: Int? = null,
    /** Photos already backed up to the account, by their id there. Newest visit first, in the order they were added. */
    val photoIds: List<String> = emptyList(),
)

/** What you've decided about one city's guide. Kept on this phone. */
@Serializable
data class GuideChoices(
    val photos: Boolean = false, val notes: Boolean = false, val intro: String = "",
    /** Taken out by hand: never back unless you start again. */
    val out: Set<String> = emptySet(),
    /** Your order, best first until you move something. */
    val sequence: List<String> = emptyList(),
    /** What to order, in your words. Empty: nothing said. */
    val orders: Map<String, String> = emptyMap(),
    /** Your line about a place, when it isn't your visit's note. */
    val lines: Map<String, String> = emptyMap(),
)

object GuideDraft {
    const val lowest = 3
    const val freePlaces = 5
    private fun clip(s: String, n: Int): String { val t = s.trim(); return if (t.codePointCount(0, t.length) <= n) t else t.substring(0, t.offsetByCodePoints(0, n)) }
    private fun some(s: String?): String? = s?.ifEmpty { null }
    private fun open(visits: List<GuideVisit>) = visits.filter { !it.justMe }.groupBy { it.key }.mapValues { e -> e.value.sortedByDescending { it.at } }

    /**
     * The whole guide, best first. "Just me" visits are gone before anything else happens. A place whose latest verdict fell below Solid
     * isn't one you'd send a friend to.
     */
    fun places(visits: List<GuideVisit>, c: GuideChoices, rank: Map<String, Int> = emptyMap()): List<GuidePlace> {
        val all = open(visits).mapNotNull { (key, vs) ->
            val last = vs.first(); if (key in c.out || last.verdict < lowest) return@mapNotNull null
            GuidePlace(
                key, clip(last.name, 160), last.kind, last.cuisine?.let { some(clip(it, 60)) }, last.area?.let { some(clip(it, 80)) },
                last.lat.takeIf { it != 0.0 }, last.lng.takeIf { it != 0.0 }, minOf(5, vs.maxOf { it.verdict }),
                order = some(clip(c.orders[key] ?: dish(vs) ?: "", 120)), vibe = vs.firstNotNullOfOrNull { it.vibes.firstOrNull() }?.let { clip(it, 60) },
                // A line written for the guide is meant for it. A visit's own note goes only when notes are on.
                note = some(clip(c.lines[key] ?: if (c.notes) vs.firstOrNull { it.note.isNotBlank() }?.note ?: "" else "", 240)),
                price = vs.firstNotNullOfOrNull { it.price }?.coerceIn(1, 4), photoId = if (c.photos) vs.firstNotNullOfOrNull { it.photoIds.firstOrNull() } else null,
            ) to last.at
        }
        val at = HashMap<String, Int>(); c.sequence.forEachIndexed { i, k -> at.putIfAbsent(k, i) }
        return all.sortedWith { a, b ->
            val x = at[a.first.key]; val y = at[b.first.key]; val ra = rank[a.first.key] ?: Int.MAX_VALUE; val rb = rank[b.first.key] ?: Int.MAX_VALUE
            when {
                x != null && y != null -> x.compareTo(y)
                x != null -> -1
                y != null -> 1
                a.first.verdict != b.first.verdict -> b.first.verdict.compareTo(a.first.verdict)
                ra != rb -> ra.compareTo(rb)
                a.second != b.second -> b.second.compareTo(a.second)
                else -> a.first.name.compareTo(b.first.name)
            }
        }.map { it.first }
    }

    /** The one you starred, else the one you keep having. */
    fun dish(vs: List<GuideVisit>): String? {
        val all = vs.flatMap { it.dishes }.filter { it.first.length > 1 }
        all.firstOrNull { it.second }?.let { return it.first }
        return all.groupBy { it.first.lowercase() }.values.map { it.first().first to it.size }.sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first }).firstOrNull()?.first
    }

    /** Exactly what is sent, and so exactly what anyone with the link can see. Without Pro: the first five, no photos. */
    fun goesOut(all: List<GuidePlace>, pro: Boolean): List<GuidePlace> = if (pro) all.take(100) else all.take(freePlaces).map { it.copy(photoId = null) }

    /**
     * A guide that's already out, brought in line with your visits. It only ever takes away: nothing you haven't seen in the guide appears
     * on a page people can open, not a new place, nor a newer visit's photo, note or dish. [known]: places and photos this phone has had.
     * On a new phone the visits arrive after the guide does, and a place that isn't here yet hasn't been deleted.
     */
    fun trimmed(out: List<GuidePlace>, visits: List<GuideVisit>, c: GuideChoices, known: Set<String>): List<GuidePlace> {
        val open = open(visits); val seen = known + visits.map { it.key } + visits.flatMap { it.photoIds }
        return out.mapNotNull { was ->
            val vs = open[was.key] ?: return@mapNotNull if (was.key in seen) null else was
            if (vs.first().verdict < lowest) return@mapNotNull null
            var p = was.copy(verdict = minOf(5, vs.maxOf { it.verdict }))
            was.photoId?.let { i -> if (i in seen && vs.none { i in it.photoIds }) p = p.copy(photoId = null) }
            was.note?.let { n -> if (c.lines[was.key]?.let { clip(it, 240) } != n && vs.none { clip(it.note, 240) == n }) p = p.copy(note = null) }
            was.order?.let { o -> if (c.orders[was.key]?.let { clip(it, 120) } != o && vs.none { v -> v.dishes.any { clip(it.first, 120).equals(o, ignoreCase = true) } }) p = p.copy(order = null) }
            was.vibe?.let { w -> if (vs.none { v -> v.vibes.any { clip(it, 60) == w } }) p = p.copy(vibe = null) }
            p
        }
    }
}

/** How a guide is set out: the first three big, then two by two. A place with something said about it gets the whole width. */
object GuideLayout {
    const val first = 3
    fun rows(places: List<GuidePlace>): List<List<GuidePlace>> {
        val out = mutableListOf<List<GuidePlace>>(); var wait: GuidePlace? = null
        for (p in places) {
            val w = wait; val wide = p.note != null
            when { w != null && wide -> { out += listOf(w); out += listOf(p); wait = null }; w != null -> { out += listOf(w, p); wait = null }; wide -> out += listOf(p); else -> wait = p }
        }
        wait?.let { out += listOf(it) }
        return out
    }
}
