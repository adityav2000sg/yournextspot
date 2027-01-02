package com.adityavaidya.chili.core

import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.L10n
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/** Dates written the way your language writes them (Swift's `.formatted(.dateTime…)`), and the words for a day nearby. */
object DayText {
    val locale: Locale get() = Locale.forLanguageTag(L10n.language)
    fun day(i: Instant): LocalDate = i.atZone(ZoneId.systemDefault()).toLocalDate()
    /** `skeleton`: the parts wanted, "EEEEdMMMM". Their order is the language's own. */
    fun text(i: Instant, skeleton: String): String =
        DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, skeleton), locale).format(i.atZone(ZoneId.systemDefault()))
    fun text(d: LocalDate, skeleton: String): String = DateTimeFormatter.ofPattern(android.text.format.DateFormat.getBestDateTimePattern(locale, skeleton), locale).format(d)
    /** "14 December" */
    fun dayMonth(i: Instant) = text(i, "dMMMM")
    /** "Sunday 14 December" */
    fun full(i: Instant) = text(i, "EEEEdMMMM")
    /** "Thursday 1 January", and "1 January 2026" once that could be taken for another year's. */
    fun dayWords(i: Instant): String {
        val near = day(i).year == LocalDate.now().year || kotlin.math.abs(java.time.Duration.between(i, Instant.now()).seconds) < 180L * 86_400
        return if (near) full(i) else text(i, "dMMMMyyyy")
    }
    /** "19:30", as the phone is set. */
    fun time(i: Instant): String = android.text.format.DateFormat.getTimeFormat(com.adityavaidya.chili.ChiliApp.instance).format(java.util.Date.from(i))
    fun hour(i: Instant) = i.atZone(ZoneId.systemDefault()).hour

    /** "last night", "tonight", "yesterday", "on Sunday", "on 3 Dec": for the middle of a sentence. */
    fun whenWords(i: Instant): String {
        val evening = hour(i) >= 17; val d = day(i); val t = LocalDate.now()
        if (d == t) return if (evening) L("tonight") else L("today")
        if (d == t.minusDays(1)) return if (evening) L("last night") else L("yesterday")
        return L("on %@", name(i))
    }
    /** "Sunday" within the last week, "3 Dec" before that. */
    private fun name(i: Instant) = if (Instant.now().epochSecond - i.epochSecond < 6 * 86400) text(i, "EEEE") else text(i, "dMMM")
    /** The same, to start a line: "Last night", "Sunday", "3 Dec". */
    fun whenStart(i: Instant): String {
        val d = day(i); val t = LocalDate.now()
        return (if (d == t || d == t.minusDays(1)) whenWords(i) else name(i)).replaceFirstChar { it.uppercase(locale) }
    }
}
