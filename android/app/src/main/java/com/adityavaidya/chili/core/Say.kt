package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L

/*
 * Say.swift: every word of Chili's own notifications, in one file.
 * Each line is a true thing about one real place, useful even if nobody taps it. Facts go in, words come out; a fact
 * Chili doesn't have leaves the line shorter, and when there's nothing left there's no line (null) and nothing is sent.
 */
object Say {
    data class Line(val title: String, val body: String)

    /** A friend's own words about a place. `who` is null when it isn't certain whose they are. */
    class Quote private constructor(val who: String?, val text: String) {
        val line: String get() {
            val said = "“$text”" + if (text.endsWith("!") || text.endsWith("?")) "" else "."
            return who?.let { L("%@'s note says %@", it, said) } ?: said
        }
        companion object {
            const val longest = 90
            /** Short enough to read at a glance, or its first sentence if that is. A long note isn't cut off half way. */
            operator fun invoke(who: String?, note: String?): Quote? {
                fun tidy(s: String) = s.trim(' ', '.', ',', ';', ':', '"', '“', '”', '\n', '\t')
                val flat = (note ?: "").split(Regex("\\s+")).filter { it.isNotEmpty() }.joinToString(" ")
                val whole = tidy(flat)
                val first = tidy(flat.takeWhile { it !in ".!?" })
                val pick = if (whole.length <= longest) whole else first
                if (pick.length < 8 || pick.length > longest) return null
                return Quote(who, pick)
            }
        }
    }

    /** The last time you were there. `when` is "March", or "March 2025" when it wasn't this year. */
    data class Last(val `when`: String, val who: String? = null, val dish: String? = null, val verdict: String) {
        val line: String get() {
            val been = who?.let { L("You were there in %@ with %@.", `when`, it) } ?: L("You were there in %@.", `when`)
            return been + " " + (dish?.let { L("Your favourite was the %@.", it) } ?: L("You said %@.", verdict))
        }
    }

    enum class Kind { restaurant, cafe, bar }

    private fun say(vararg parts: String?) = parts.filterNotNull().joinToString(" ")

    private fun sort(k: Kind, area: String?): String? {
        if (area.isNullOrEmpty()) return null
        return when (k) {
            Kind.restaurant -> L("A restaurant in %@.", area)
            Kind.cafe -> L("A café in %@.", area)
            Kind.bar -> L("A bar in %@.", area)
        }
    }

    private fun away(name: String, minutes: Int?): String =
        if (minutes == null || minutes <= 1) L("%@ is a minute's walk away", name) else L("%@ is %lld minutes' walk away", name, minutes)

    // Near you

    /** Somewhere on your hit list, a few minutes on foot. `saved` is the month you saved it, when it's known and not this one. */
    fun nearby(name: String, minutes: Int?, saved: String?, note: Quote?) =
        Line(away(name, minutes), say(saved?.let { L("On your hit list since %@.", it) } ?: L("It's on your hit list."), note?.line))

    /** Somewhere you loved in another city, when you're near it again. */
    fun favourite(name: String, minutes: Int?, last: Last) = Line(away(name, minutes), last.line)

    // Before a table in your calendar

    /** Two hours before. Nothing worth adding to your own calendar: no line. */
    fun table(name: String, at: String, evening: Boolean, last: Last?, note: Quote?): Line? {
        if (last == null && note == null) return null
        return Line(if (evening) L("%@ tonight at %@", name, at) else L("%@ today at %@", name, at), say(last?.line, if (last == null) note?.line else null))
    }

    // Another city

    fun backIn(city: String, loved: String, last: Last, more: Int) =
        Line(L("Back in %@, where you loved %@", city, loved), say(last.line, if (more > 0) L("Your friends loved %lld places here too.", more) else null))

    /** The place most of your friends loved there. `names` are the ones who did. */
    fun friendsIn(city: String, place: String, names: List<String>, obsessed: Boolean, kind: Kind, area: String?, note: Quote?, more: Int): Line? {
        val who = people(names) ?: return null
        val title = if (names.size > 1) (if (obsessed) L("%@ love %@ in %@", who, place, city) else L("%@ would go back to %@ in %@", who, place, city))
            else (if (obsessed) L("%@ loves %@ in %@", who, place, city) else L("%@ would go back to %@ in %@", who, place, city))
        // One friend: the title has said who, so their words stand alone.
        val words = note?.let { Quote(if (names.size == 1) null else it.who, it.text) }
        return Line(title, say(sort(kind, area), words?.line, if (more > 0) L("Your list has %lld more from friends.", more) else null))
    }

    private fun people(names: List<String>): String? = when (names.size) {
        0 -> null
        1 -> names[0]
        2 -> L("%@ and %@", names[0], names[1])
        else -> L("%@ and %lld friends", names[0], names.size - 1)
    }

    // Friends

    /** A friend went to somewhere on your hit list. */
    fun friendWent(who: String, to: String, yesterday: Boolean, verdict: String, note: Quote?) =
        Line(if (yesterday) L("%@ went to %@ yesterday", who, to) else L("%@ went to %@", who, to),
            say(L("It's on your hit list, and the verdict was %@.", verdict), note?.let { Quote(null, it.text) }?.line))

    /** A friend loved somewhere near you that you haven't been. */
    fun friendLoved(who: String, name: String, obsessed: Boolean, kind: Kind, area: String?, note: Quote?): Line {
        val words = say(sort(kind, area), note?.let { Quote(null, it.text) }?.line)
        return Line(if (obsessed) L("%@ is obsessed with %@", who, name) else L("%@ would go back to %@", who, name),
            words.ifEmpty { L("You haven't been yet.") })
    }

    fun bothWant(who: String?, name: String, kind: Kind, area: String?) =
        Line(who?.let { L("You and %@ both want to try %@", it, name) } ?: L("You and a friend both want to try %@", name),
            say(sort(kind, area), L("Neither of you has been yet.")))

    // After a place

    enum class Ago { now, lastNight, yesterday, yesterdayMorning }

    /** Friends are named, never what they thought: nobody's verdict is shown before yours is in. */
    fun howWas(name: String, ago: Ago = Ago.now, friends: List<String> = emptyList()): Line {
        val title = when (ago) {
            Ago.now -> L("How was %@?", name)
            Ago.lastNight -> L("How was %@ last night?", name)
            Ago.yesterday -> L("How was %@ yesterday?", name)
            Ago.yesterdayMorning -> L("How was %@ yesterday morning?", name)
        }
        val body = when (friends.size) {
            0 -> L("Hold this to give your verdict.")
            1 -> L("%@ has been too. Hold this to rate it, then see what %@ said.", friends[0], friends[0])
            2 -> L("%@ and %@ have both been. Hold this to rate it, then see what they said.", friends[0], friends[1])
            else -> L("%@ and %lld friends have been. Hold this to rate it, then see what they said.", friends[0], friends.size - 1)
        }
        return Line(title, body)
    }

    // Once a week, once a month

    /** Somewhere you loved this week, its card ready to send. */
    fun share(name: String, day: String, verdict: String, dish: String?) =
        Line(L("%@, %@", name, day), say(L("You said %@.", verdict), dish?.let { L("Your favourite was the %@.", it) }, L("The card is ready to send.")))

    /** The 1st: last month's best place. */
    fun month(month: String, best: String, day: String, who: String?, spots: Int) =
        Line(L("Your best of %@ was %@", month, best),
            say(who?.let { L("You went on %@ with %@.", day, it) } ?: L("You went on %@.", day), if (spots > 1) L("You logged %lld spots that month.", spots) else null))
}
