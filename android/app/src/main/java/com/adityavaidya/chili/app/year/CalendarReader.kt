package com.adityavaidya.chili.app.year

import android.Manifest
import android.annotation.SuppressLint
import android.content.ContentUris
import android.content.pm.PackageManager
import android.provider.CalendarContract
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.app.trips.TripCities
import com.adityavaidya.chili.app.trips.TripEvent
import com.adityavaidya.chili.core.Here
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * The phone's calendar, for a trip (CalendarWatch.tripAccess, askForTrip and tripEvents). Read off this phone and handed to
 * TripCalendar and nowhere else: nothing in it ever leaves the phone.
 */
object CalendarReader {
    /** `pro`: Chili may not read it, or ask to, without Chili Pro. Only ever said of trips, by tripAccess. */
    enum class Access { yes, ask, no, pro }
    private val d get() = ChiliApp.instance.getSharedPreferences("chili.defaults", 0)
    /** `--es tripAccess yes|ask|no` and `--es tripCalendar gap|full|...` in a test build. */
    var testAccess: Access? = null
    var testEvents: (() -> List<TripEvent>)? = null

    /** Bumped after an answer, so a screen that shows the access reads it again. */
    var asked by mutableStateOf(0)
        private set

    val access: Access get() = testAccess ?: when {
        ChiliApp.instance.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED -> Access.yes
        // Android has no "asked before" of its own to read: refused once, the way back is Settings, as on the iPhone.
        d.getBoolean("calendar.asked", false) -> Access.no
        else -> Access.ask
    }

    /** The same, for a trip. */
    val tripAccess: Access get() = if (com.adityavaidya.chili.app.pro.FreeRules.calendar) access else Access.pro

    suspend fun ask(): Boolean {
        if (!com.adityavaidya.chili.app.pro.FreeRules.calendar) return false
        if (testAccess != null) { testAccess = Access.yes; asked += 1; return true }
        val ok = Here.ask(arrayOf(Manifest.permission.READ_CALENDAR))
        d.edit().putBoolean("calendar.asked", true).apply(); asked += 1
        return ok || access == Access.yes
    }

    private val columns = arrayOf(
        CalendarContract.Instances.EVENT_ID, CalendarContract.Instances.TITLE, CalendarContract.Instances.EVENT_LOCATION, CalendarContract.Instances.DESCRIPTION,
        CalendarContract.Instances.BEGIN, CalendarContract.Instances.END, CalendarContract.Instances.ALL_DAY, CalendarContract.Instances.STATUS,
        CalendarContract.Instances.SELF_ATTENDEE_STATUS, CalendarContract.Instances.CALENDAR_DISPLAY_NAME, CalendarContract.Instances.ORGANIZER,
        CalendarContract.Instances.OWNER_ACCOUNT, CalendarContract.Instances.CALENDAR_ACCESS_LEVEL, CalendarContract.Instances.AVAILABILITY, CalendarContract.Instances.VISIBLE, CalendarContract.Instances.RRULE,
    )

    /** Everything from a month ago to a year ahead, copied into plain rows. */
    @SuppressLint("MissingPermission")
    suspend fun tripEvents(): List<TripEvent> {
        if (!com.adityavaidya.chili.app.pro.FreeRules.calendar) return emptyList()
        testEvents?.let { return it() }
        if (access != Access.yes) return emptyList()
        return withContext(Dispatchers.IO) {
            val now = LocalDate.now(); val zone = ZoneId.systemDefault()
            val uri = CalendarContract.Instances.CONTENT_URI.buildUpon().also {
                ContentUris.appendId(it, now.minusDays(30).atStartOfDay(zone).toInstant().toEpochMilli())
                ContentUris.appendId(it, now.plusDays(400).atStartOfDay(zone).toInstant().toEpochMilli())
            }.build()
            val out = mutableListOf<TripEvent>()
            runCatching {
                ChiliApp.instance.contentResolver.query(uri, columns, null, null, CalendarContract.Instances.BEGIN + " ASC")?.use { c ->
                    while (c.moveToNext()) {
                        if (c.getInt(7) == CalendarContract.Events.STATUS_CANCELED && !c.isNull(7)) continue
                        val me = if (c.isNull(8)) 0 else c.getInt(8)
                        if (me == CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED) continue
                        val owner = c.getString(11) ?: ""; val book = c.getString(9) ?: ""
                        // Birthdays come from the contacts: Google keeps them in a calendar of its own.
                        if ("contacts@group" in owner) continue
                        // A holiday calendar or a family one: what's in it may be somebody else's.
                        val family = families.any { it in TripCities.fold(book) }
                        val organizer = c.getString(10) ?: ""
                        val theirs = organizer.isNotEmpty() && !organizer.equals(owner, true) && me != CalendarContract.Attendees.ATTENDEE_STATUS_ACCEPTED && me != CalendarContract.Attendees.ATTENDEE_STATUS_NONE
                        val readOnly = !c.isNull(12) && c.getInt(12) <= CalendarContract.Calendars.CAL_ACCESS_READ
                        val allDay = c.getInt(6) == 1
                        // Android keeps a whole day in UTC: it's that same day here, wherever the phone is.
                        fun at(ms: Long): Instant = Instant.ofEpochMilli(ms).let { if (allDay) it.atZone(ZoneOffset.UTC).toLocalDate().atStartOfDay(zone).toInstant() else it }
                        val start = at(c.getLong(4)); val end = at(c.getLong(5))
                        out += TripEvent(id = "${c.getLong(0)}@${start.epochSecond}", title = c.getString(1) ?: "", location = c.getString(2) ?: "", notes = (c.getString(3) ?: "").take(600),
                            start = start, end = end, allDay = allDay, shared = family || theirs || readOnly, free = !c.isNull(13) && c.getInt(13) == CalendarContract.Events.AVAILABILITY_FREE, repeats = !c.getString(15).isNullOrEmpty())
                    }
                }
            }
            out
        }
    }
    private val families = listOf("family", "familia", "rodzin", "shared", "compartid", "partilhad", "compartilhad")
}
