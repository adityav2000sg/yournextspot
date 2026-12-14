package com.adityavaidya.chili.data

import android.content.Context
import android.provider.CalendarContract
import android.provider.ContactsContract
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** A booking found in your calendar: the place and the day you went. */
data class Booking(val id: String, val place: PlaceDto, val date: LocalDate)

/**
 * Bookings you've made, found on your phone (the iPhone's CalendarWatch, first pass): events from the last year whose
 * title or notes read like a table booking. The venue's name is looked up on the map. Nothing leaves the phone except
 * the name, to find the place.
 */
object CalendarFinds {
    private val booking = Regex("(?i)(reservation|reserved|booking|booked|table for|opentable|resy|chope|sevenrooms|quandoo|thefork|tock|eatigo|dinner at|lunch at|brunch at|drinks at|breakfast at)")
    private val at = Regex("(?i)(?:reservation|booking|table|dinner|lunch|brunch|drinks|breakfast|meal)\\s+(?:at|@)\\s+(.+)")
    private val tail = Regex("(?i)\\s*([-–|:,(].*)?$")

    /** The venue's name in an event title: "Dinner at Burnt Ends" → Burnt Ends. */
    fun venue(title: String, location: String?): String? {
        at.find(title)?.groupValues?.get(1)?.let { return clean(it) }
        val t = title.replace(Regex("(?i)(your )?(reservation|booking|table for \\d+|confirmed|confirmation|at|with opentable|via chope|via resy)"), " ")
        val c = clean(t)
        if (c.length >= 2) return c
        return location?.split(",")?.firstOrNull()?.let(::clean)?.takeIf { it.length >= 2 }
    }

    private fun clean(s: String) = s.replace(tail, "").replace(Regex("\\s+"), " ").trim().trim('-', '–', ':', '|')

    suspend fun scan(context: Context, near: Pair<Double, Double>?): List<Booking> = withContext(Dispatchers.IO) {
        val from = Instant.now().minusSeconds(365L * 86400).toEpochMilli()
        val to = Instant.now().toEpochMilli()
        val found = ArrayList<Triple<String, String, LocalDate>>()
        runCatching {
            context.contentResolver.query(
                CalendarContract.Events.CONTENT_URI,
                arrayOf(CalendarContract.Events._ID, CalendarContract.Events.TITLE, CalendarContract.Events.EVENT_LOCATION, CalendarContract.Events.DESCRIPTION, CalendarContract.Events.DTSTART),
                "${CalendarContract.Events.DTSTART} >= ? AND ${CalendarContract.Events.DTSTART} <= ? AND ${CalendarContract.Events.DELETED} = 0",
                arrayOf("$from", "$to"), "${CalendarContract.Events.DTSTART} DESC",
            )?.use { c ->
                while (c.moveToNext() && found.size < 60) {
                    val title = c.getString(1) ?: continue
                    val loc = c.getString(2)
                    val notes = c.getString(3) ?: ""
                    if (!booking.containsMatchIn(title) && !booking.containsMatchIn(notes.take(400))) continue
                    val name = venue(title, loc) ?: continue
                    val day = Instant.ofEpochMilli(c.getLong(4)).atZone(ZoneId.systemDefault()).toLocalDate()
                    found.add(Triple(c.getString(0), name + (loc?.let { " $it" } ?: ""), day))
                }
            }
        }
        val out = ArrayList<Booking>()
        for ((id, query, day) in found.distinctBy { it.second.lowercase(Locale.ROOT) }.take(25)) {
            val p = runCatching { PlaceSearch.search(query.take(80), near?.first, near?.second).firstOrNull() }.getOrNull() ?: continue
            if (out.none { it.place.key == p.key }) out.add(Booking(id, p, day))
        }
        out
    }
}

/** A pasted list (Notes, a WhatsApp message, Google Maps names): one place per line, each looked up on the map. */
object PastedList {
    fun lines(text: String): List<String> = text.lines()
        .map { it.replace(Regex("^\\s*([-•*·]|\\d+[.)])\\s*"), "").replace(Regex("https?://\\S+"), "").trim() }
        .filter { it.length in 2..80 }
        .distinct()
        .take(40)

    suspend fun find(text: String, near: Pair<Double, Double>?): List<PlaceDto> {
        val out = ArrayList<PlaceDto>()
        for (l in lines(text)) {
            val p = runCatching { PlaceSearch.search(l, near?.first, near?.second).firstOrNull() }.getOrNull() ?: continue
            if (out.none { it.key == p.key }) out.add(p)
        }
        return out
    }
}

@Serializable data class ContactMatch(val id: String, val name: String, val avatarVersion: Long? = null, val emailHash: String? = null, var status: String = "none")
@Serializable data class MatchBody(val hashes: List<String>)
@Serializable data class MatchResult(val people: List<ContactMatch> = emptyList())
@Serializable data class RequestStatus(val status: String = "requested")

/**
 * Who's already here: every email and number in your contacts, hashed (SHA-256) on the phone, sent to see which belong
 * to people on Chili. Names, numbers and addresses never leave the phone.
 */
object ContactFinds {
    private val codes = mapOf("SG" to "65", "GB" to "44", "US" to "1", "IN" to "91", "AU" to "61", "HK" to "852", "MY" to "60", "AE" to "971", "CA" to "1", "ID" to "62", "PH" to "63", "TH" to "66", "JP" to "81", "KR" to "82", "DE" to "49", "FR" to "33", "NZ" to "64", "IE" to "353", "NL" to "31", "ES" to "34", "IT" to "39")

    fun sha(s: String): String = MessageDigest.getInstance("SHA-256").digest(s.toByteArray()).joinToString("") { "%02x".format(it) }

    fun e164(raw: String): String? {
        val t = raw.trim()
        var digits = t.filter { it.isDigit() }
        if (!t.startsWith("+")) {
            if (digits.startsWith("00")) digits = digits.drop(2)
            else {
                if (digits.startsWith("0")) digits = digits.drop(1)
                digits = (codes[Locale.getDefault().country] ?: "65") + digits
            }
        }
        return if (digits.length in 8..15) "+$digits" else null
    }

    /** Contact names by hash, read on the phone. */
    suspend fun read(context: Context): Map<String, String> = withContext(Dispatchers.IO) {
        val out = HashMap<String, String>()
        runCatching {
            context.contentResolver.query(
                ContactsContract.Data.CONTENT_URI,
                arrayOf(ContactsContract.Data.DISPLAY_NAME, ContactsContract.Data.MIMETYPE, ContactsContract.Data.DATA1),
                "${ContactsContract.Data.MIMETYPE} IN (?, ?)",
                arrayOf(ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE, ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE), null,
            )?.use { c ->
                while (c.moveToNext() && out.size < 3000) {
                    val name = c.getString(0) ?: continue
                    val v = c.getString(2) ?: continue
                    val h = if (c.getString(1) == ContactsContract.CommonDataKinds.Email.CONTENT_ITEM_TYPE) sha(v.trim().lowercase()) else e164(v)?.let(::sha) ?: continue
                    out[h] = name
                }
            }
        }
        out
    }
}
