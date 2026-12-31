package com.adityavaidya.chili.kit

import android.icu.text.DateIntervalFormat
import android.icu.util.DateInterval
import android.text.format.DateFormat
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * Dates in words, as Swift's `.formatted(.dateTime...)` writes them: the app's language, in the order the phone's region uses.
 * `skeleton` says which parts ("dMMM", "EEEEdMMMM"); Android picks the order.
 */
object Days {
    val locale: Locale get() {
        val l = Locale.forLanguageTag(L10n.language)
        return if (l.country.isEmpty()) Locale.Builder().setLocale(l).setRegion(Locale.getDefault().country.takeIf { it.length == 2 } ?: "").build() else l
    }
    private val made = HashMap<String, DateTimeFormatter>()
    fun say(d: LocalDate, skeleton: String): String {
        val l = locale
        return made.getOrPut("$skeleton|$l") { DateTimeFormatter.ofPattern(DateFormat.getBestDateTimePattern(l, skeleton), l) }.format(d)
    }
    /** "3 – 8 Mar", "28 Feb – 3 Mar 2028". */
    fun through(a: LocalDate, b: LocalDate, skeleton: String): String {
        fun noon(d: LocalDate) = d.atTime(12, 0).toInstant(ZoneOffset.UTC).toEpochMilli()
        val f = DateIntervalFormat.getInstance(skeleton, locale)
        f.timeZone = android.icu.util.TimeZone.getTimeZone("UTC")
        return f.format(DateInterval(noon(a), noon(b)))
    }
}

/** A line of its own. Spanish, Portuguese and Polish write days with a small letter, but not at the start of one. */
val String.lineStart: String get() = replaceFirstChar { it.uppercase(Days.locale) }
