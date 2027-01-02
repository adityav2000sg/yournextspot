package com.adityavaidya.chili.core

import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.kit.L10n
import java.time.*
import java.time.format.DateTimeFormatter
import java.util.Locale


/** Times of day the way this phone writes them: 24-hour or with AM and PM, as set on the phone. */
object Clock {
    private val locale get() = Locale.forLanguageTag(L10n.language)
    private val full get() = runCatching { android.text.format.DateFormat.is24HourFormat(ChiliApp.instance) }.getOrDefault(true)
    /** `short`: on the hour, "7 PM" instead of "7:00 PM". By the 24-hour clock it's always "19:00". */
    fun time(t: LocalTime, short: Boolean = false): String =
        java.time.format.DateTimeFormatter.ofPattern(if (full) "HH:mm" else if (short) "h a" else "h:mm a", locale).format(t)
    fun time(at: Instant, zone: ZoneId? = null, short: Boolean = false): String = time(ZonedDateTime.ofInstant(at, zone ?: ZoneId.systemDefault()).toLocalTime(), short)
}
