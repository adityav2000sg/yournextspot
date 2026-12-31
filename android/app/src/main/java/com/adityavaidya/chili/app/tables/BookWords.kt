package com.adityavaidya.chili.app.tables

import com.adityavaidya.chili.app.trips.TripAsk
import com.adityavaidya.chili.app.trips.TripCities
import com.adityavaidya.chili.app.trips.TripDay
import java.net.URI
import java.net.URLDecoder
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlinx.serialization.Serializable

/*
 * Booking a table: the parts that are only words and links (BookWords.swift). Plain Kotlin on purpose, so it's tested without a phone.
 */

/** What a table is asked for with. Null or zero is what they haven't said yet. */
@Serializable
data class TableWant(@Serializable(with = TripDayText::class) val day: TripDay? = null, /** Minutes since midnight, at the place. */ val minutes: Int? = null, val party: Int = 0) {
    val isWhole: Boolean get() = day != null && minutes != null && party > 0
    /** "19:00", as the server and the booking pages write it. */
    val clock: String? get() = minutes?.let { String.format(Locale.ROOT, "%02d:%02d", it / 60, it % 60) }
    fun date(zone: ZoneId): Instant? = if (day != null && minutes != null) day.at(minutes / 60.0, zone) else null
    /** It has already been, or is in the next ten minutes: nobody can book that. */
    fun isPast(now: Instant, zone: ZoneId): Boolean = date(zone)?.let { it < now.plusSeconds(600) } ?: day?.let { it < TripDay.of(now, zone) } ?: false
    companion object {
        fun minutes(clock: String): Int? { val p = clock.split(":").mapNotNull { it.toIntOrNull() }; return if (p.size == 2 && p[0] in 0..23 && p[1] in 0..59) p[0] * 60 + p[1] else null }
        fun day(s: String): TripDay? = TripDay.of(s)
    }
}
/** "2026-12-14". */
object TripDayText : kotlinx.serialization.KSerializer<TripDay?> {
    override val descriptor = kotlinx.serialization.descriptors.PrimitiveSerialDescriptor("TripDayText", kotlinx.serialization.descriptors.PrimitiveKind.STRING)
    override fun serialize(encoder: kotlinx.serialization.encoding.Encoder, value: TripDay?) = encoder.encodeString(value?.toString() ?: "")
    override fun deserialize(decoder: kotlinx.serialization.encoding.Decoder): TripDay? = TripDay.of(decoder.decodeString())
}

// MARK: - The booking page, with the details filled in

object BookingPage {
    private class Keys(val day: String, val time: String?, val party: String, val joined: Boolean = false)
    private fun uri(s: String) = runCatching { URI(s) }.getOrNull()
    private fun host(s: String) = uri(s)?.host?.lowercase() ?: ""
    /** The address's own parts, as they're written: name=value, still escaped. */
    private fun query(s: String): List<Pair<String, String>> = (uri(s)?.rawQuery ?: "").split("&").filter { it.isNotEmpty() }.map { it.substringBefore("=") to it.substringAfter("=", "") }

    /**
     * Whether the page takes the day, time and people from its link. Only companies that say so themselves, or where another developer
     * has shown it works. Everywhere else the person types them again, and is told so.
     */
    fun fills(url: String) = keys(url) != null
    /** Resy takes the day and the people, and no time. */
    fun takesTime(url: String) = keys(url)?.let { it.joined || it.time != null } ?: false

    private fun keys(url: String): Keys? {
        val host = host(url); val path = uri(url)?.path?.lowercase() ?: ""
        fun on(h: String) = host == h || host.endsWith(".$h")
        return when {
            host.startsWith("opentable.") || ".opentable." in host -> if ("/restref/" in path) Keys("datetime", null, "partysize", true) else Keys("dateTime", null, "covers", true)
            on("resy.com") -> Keys("date", null, "seats")
            on("sevenrooms.com") -> Keys("date", "start_time", "party_size")
            // Both of these are in the company's own help pages.
            on("bookings.zenchef.com") -> Keys("day", "slot", "pax")
            on("resdiary.com") -> Keys("date", "time", "partySize")
            else -> null
        }
    }

    /** The same page, opened on their day, time and people. A page that doesn't take them comes back as it was. */
    fun filled(raw: String, w: TableWant): String {
        val url = page(raw); val k = keys(url) ?: return url; val day = w.day ?: return url
        if (w.party <= 0) return url
        val to = search(url); val add = mutableListOf(k.party to "${w.party}")
        if (k.joined) add += k.day to "${day}T${w.clock ?: "19:00"}" else { add += k.day to "$day"; val c = w.clock; if (k.time != null && c != null) add += k.time to c }
        val mine = add.map { it.first.lowercase() }.toSet()
        return to.substringBefore("#").substringBefore("?") + "?" + (query(to).filter { it.first.lowercase() !in mine } + add).joinToString("&") { "${it.first}=${it.second}" }
    }

    /**
     * SevenRooms has two pages for a place. Tried by hand on 30 Dec 2026: the plain one ignored the details at Cipriani, La Petite Maison
     * and FOC, and the search page took them at all three. A page for a group of places has no search page we know of, so it stays.
     */
    fun search(url: String): String {
        val host = host(url); if (host != "sevenrooms.com" && !host.endsWith(".sevenrooms.com")) return url
        val parts = (uri(url)?.path ?: "").split("/").filter { it.isNotEmpty() }
        if (parts.size < 2 || parts[0] != "reservations") return url
        val venues = query(url).firstOrNull { it.first == "venues" }?.second?.let { URLDecoder.decode(it, "UTF-8").split(",") }
        if (venues != null && parts[1] !in venues) return url
        return "https://www.sevenrooms.com/explore/${parts[1]}/reservations/create/search/"
    }

    /** OpenTable's button on a website is a script. The page behind it is the same restaurant's number on another address. */
    fun page(url: String): String {
        val host = host(url); if ("opentable." !in host || "/widget/" !in (uri(url)?.path ?: "")) return url
        val rid = query(url).firstOrNull { it.first.lowercase() == "rid" }?.second?.takeIf { it.toLongOrNull() != null } ?: return url
        return "https://$host/restref/client?rid=$rid&restref=$rid"
    }
}

// MARK: - WhatsApp

object BookingChat {
    /** A number somebody typed on a map: "+971 50 123 4567", or already a wa.me address. */
    fun number(typed: String): String? {
        com.adityavaidya.chili.app.place.TableBooking.whatsapp(typed)?.let { return it }
        val d = typed.filter { it in '0'..'9' }
        // Without the country in front it could ring somebody else.
        return if (typed.trim().startsWith("+") && d.length in 8..15) d else null
    }
    /** In the language of the place when Chili speaks it, otherwise in English: it's them who read it. */
    fun language(country: String, theirs: String): String {
        val spoken = when (country.uppercase()) { "ES", "MX", "AR", "CO", "CL", "PE", "UY" -> "es"; "BR", "PT" -> "pt"; "PL" -> "pl"; else -> null }
        return if (spoken != null && spoken == theirs.take(2)) spoken else "en"
    }
    fun message(w: TableWant, name: String, also: String = "", language: String): String {
        val day = w.day ?: return ""; val m = w.minutes ?: return ""
        fun say(pattern: String, l: String) = DateTimeFormatter.ofPattern(pattern, Locale.forLanguageTag(l)).format(day.local)
        val clock = if (language == "en") english(m) else w.clock ?: ""; val who = name.trim(); val n = w.party
        return when (language) {
            "es" -> listOf("Hola, ¿podría reservar una mesa para $n el ${say("EEEE, d 'de' MMMM", "es-ES")} a las $clock?", if (who.isEmpty()) null else "A nombre de $who.", if (also.isEmpty()) null else "Importante: $also.", "Gracias.")
            "pt" -> listOf("Olá, posso reservar uma mesa para $n em ${say("EEEE, d 'de' MMMM", "pt-PT")}, às $clock?", if (who.isEmpty()) null else "Em nome de $who.", if (also.isEmpty()) null else "Importante: $also.", "Agradeço desde já.")
            "pl" -> listOf("Dzień dobry, chcę zarezerwować stolik. Liczba osób: $n. Termin: ${say("EEEE, d MMMM", "pl-PL")}, $clock.", if (who.isEmpty()) null else "Rezerwacja na: $who.", if (also.isEmpty()) null else "Ważne: $also.", "Dziękuję.")
            else -> listOf("Hello, could I book a table for $n on ${say("EEEE d MMMM", "en-GB")} at $clock?", if (who.isEmpty()) null else "The name is $who.", if (also.isEmpty()) null else "Please note: $also.", "Thank you.")
        }.filterNotNull().joinToString(" ")
    }
    private fun english(m: Int) = "${if (m / 60 % 12 == 0) 12 else m / 60 % 12}${if (m % 60 == 0) "" else String.format(Locale.ROOT, ":%02d", m % 60)} ${if (m < 720) "am" else "pm"}"
    /** Everything but plain letters and digits is escaped: a plus would arrive as a space. */
    fun url(number: String, text: String): String = "https://wa.me/$number?text=" + text.toByteArray().joinToString("") { b -> val c = b.toInt().toChar(); if (b > 0 && (c in 'a'..'z' || c in 'A'..'Z' || c in '0'..'9')) "$c" else String.format(Locale.ROOT, "%%%02X", b) }
}

// MARK: - "Book Zuma for 4 tomorrow at 7", read on the phone

/**
 * Only used when the server can't read it: offline, no yes to Claude, or slow. In the five languages Chili speaks.
 * [place]: as they wrote it, or "" when no name could be told apart from the rest.
 */
data class BookingAsk(val what: What, val want: TableWant = TableWant(), val place: String = "") {
    enum class What { new, change, cancel, show }

    /** What's left of the sentence as its parts are taken out. */
    class Rest(var s: String) {
        fun take(pattern: String): List<String>? { val m = Regex(pattern, RegexOption.IGNORE_CASE).find(s) ?: return null; s = s.replaceRange(m.range, " | "); return m.groupValues }
    }

    companion object {
        private val verbs = listOf("book", "reserve", "reservar", "reserva", "resérvame", "resérvanos", "reservame", "marca mesa", "marcar mesa", "zarezerwuj", "zarezerwować", "rezerwacja", "rezerwację", "rezerwacji")
        private val tables = listOf("table", "booking", "reservation", "mesa", "reserva", "stolik", "rezerwacja", "rezerwację", "rezerwacji")
        private val others = listOf("hotel", "flight", "flights", "taxi", "uber", "train", "ticket", "tickets", "vuelo", "tren", "voo", "comboio", "trem", "lot", "pociąg", "bilet", "recommendation", "recommendations", "book club")
        private fun says(q: String, vararg words: String): Boolean { val t = " " + TripCities.fold(q) + " "; return words.any { " " + TripCities.fold(it) + " " in t } }

        /** Null when it isn't about booking a table. */
        fun read(q: String, today: TripDay): BookingAsk? {
            if (says(q, *others.toTypedArray()) || says(q, "do i need to", "do we need to", "should i", "need to book", "without booking", "without a reservation", "hace falta reservar", "sin reserva", "preciso reservar", "sem reserva", "bez rezerwacji", "booked") && !says(q, "what have i booked", "what have we booked")) return null
            val table = says(q, *tables.toTypedArray())
            val what = when {
                table && says(q, "cancel", "cancela", "cancelar", "anula", "anular", "desmarca", "desmarcar", "odwołaj", "anuluj") -> What.cancel
                table && says(q, "move", "change", "push", "make it", "cambia", "cambiar", "mueve", "muda", "mudar", "altera", "alterar", "zmień", "przesuń", "przełóż") -> What.change
                says(q, "what have i booked", "what have we booked", "my bookings", "my reservations", "mis reservas", "as minhas reservas", "minhas reservas", "moje rezerwacje") || table && says(q, "when is", "what time is", "cuándo es", "a qué hora es", "quando é", "a que horas é", "kiedy mam", "o której mam") -> What.show
                says(q, *verbs.toTypedArray()) || says(q, "table for", "get a table", "get us a table", "get me a table", "mesa para", "stolik dla", "stolik na") -> What.new
                else -> return null
            }
            val rest = Rest(" $q "); val minutes = clock(rest); val party = party(rest)
            val day = if (says(q, "tonight", "this evening", "esta noche", "hoje à noite", "esta noite", "dziś wieczorem")) today else TripAsk.read(rest.s, today).first
            return BookingAsk(what, TableWant(day, minutes, party), name(rest.s))
        }

        private const val HOURS = "one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve"
        fun clock(r: Rest): Int? {
            val morning = says(r.s, "morning", "breakfast", "am", "desayuno", "mañana por la mañana", "de la mañana", "pequeno-almoço", "da manhã", "café da manhã", "rano", "śniadanie"); val brunch = says(r.s, "brunch")
            fun hour(s: String) = s.toIntOrNull() ?: numbers[s.lowercase()]
            if (r.take("""\b(?:at\s+)?(?:noon|midday|mediod[ií]a|meio-dia|w południe)\b""") != null) return 720
            r.take("""\bhalf (?:past )?($HOURS|\d{1,2})\b""")?.let { p -> hour(p[1])?.let { return after(it, 30, morning, brunch) } }
            val tail = """(?!\s*(?:people|persons|of us|guests|personas|pessoas|osób|osoby|os\b|/|\.\d))"""
            // "7pm", "7:30", "19h", "7.30 pm": a number that can only be a time.
            r.take("""(?:\b(?:at|around|for|about|like|by|a las|a la|às|as|pelas|o|około)\s+)?\b(\d{1,2})(?:[:.h](\d{2}))?\s*(a\.?m\.?|p\.?m\.?|h)(?![\p{L}\d])""")?.let { p ->
                val h = p[1].toInt(); val m = p[2].toIntOrNull() ?: 0
                if (h < 25) return when (p[3].lowercase().first()) { 'p' -> (h % 12 + 12) * 60 + m; 'a' -> h % 12 * 60 + m; else -> if (h > 12) h % 24 * 60 + m else after(h, m, morning, brunch) }
            }
            r.take("""\b(\d{1,2}):(\d{2})\b""")?.let { p -> val h = p[1].toInt(); val m = p[2].toInt(); if (h < 24 && m < 60) return after(h, m, morning, brunch) }
            // "at 7", "a las 9", "às 20", "o 19".
            r.take("""(?<![\p{L}\d])(?:at|around|about|a las|a la|às|as|pelas|o|około)\s+(?:like\s+|around\s+|about\s+)?(\d{1,2}|$HOURS)(?![\p{L}\d:])""" + tail)?.let { p -> hour(p[1])?.takeIf { it < 25 }?.let { return after(it, 0, morning, brunch) } }
            // "Move my table to 9."
            r.take("""\b(?:make it|to|para las|para as|na)\s+(\d{1,2})(?![\p{L}\d:])""" + tail)?.let { p -> p[1].toInt().takeIf { it < 25 }?.let { return after(it, 0, morning, brunch) } }
            return null
        }
        /** "At 7" is dinner. Only a morning, or a late brunch, makes it anything else. */
        private fun after(hour: Int, m: Int, morning: Boolean, brunch: Boolean): Int {
            val h = hour % 24
            return if (h == 0 || h > 12 || morning || (brunch && h > 8)) h * 60 + m else if (h == 12) 720 + m else (h + 12) * 60 + m
        }

        private val numbers = mapOf("one" to 1, "two" to 2, "three" to 3, "four" to 4, "five" to 5, "six" to 6, "seven" to 7, "eight" to 8, "nine" to 9, "ten" to 10, "eleven" to 11, "twelve" to 12, "uno" to 1, "una" to 1, "dos" to 2, "tres" to 3, "cuatro" to 4, "cinco" to 5, "seis" to 6, "siete" to 7, "ocho" to 8, "um" to 1, "uma" to 1, "dois" to 2, "duas" to 2, "três" to 3, "quatro" to 4, "sete" to 7, "oito" to 8, "dwóch" to 2, "dwojga" to 2, "dwie" to 2, "trzech" to 3, "trojga" to 3, "trzy" to 3, "czterech" to 4, "czworga" to 4, "cztery" to 4, "pięciu" to 5, "sześciu" to 6, "jednej" to 1)
        fun party(r: Rest): Int {
            val n = """(\d{1,2}|""" + numbers.keys.sortedByDescending { it.length }.joinToString("|") + ")"
            fun count(x: String) = (x.toIntOrNull() ?: numbers[x.lowercase()] ?: 0).takeIf { it in 1..50 } ?: 0
            r.take("""\bme and """ + n + """\s+(?:friends|others|people|mates)\b""")?.let { return count(it[1]) + 1 }
            r.take("""(?<![\p{L}\d])(?:for\s+|para\s+|pra\s+|dla\s+|we're\s+|we are\s+|somos\s+)?""" + n + """\s*(?:people|persons|guests|of us|personas|pessoas|osób|osoby|osobe)(?![\p{L}\d])""")?.let { return count(it[1]) }
            r.take("""(?<![\p{L}\d])(?:for|para|pra|dla)\s+""" + n + """(?![\p{L}\d:]|\.\d|\s*(?:pm|am|h\b|days?|nights?|january|february|march|april|may|june|july|august|september|october|november|december))""")?.let { return count(it[1]) }
            // The name has to be written big, so this one minds its letters.
            if (Regex("""\bfor (?:me and my|the two of us|me and \p{Lu}\p{L}+)(?![\p{L}])""").find(r.s)?.also { r.s = r.s.replaceRange(it.range, " | ") } != null) return 2
            return 0
        }

        private val small = setOf("a", "an", "at", "the", "table", "me", "us", "my", "our", "hey", "hi", "chili", "please", "can", "you", "could", "for", "on", "in", "to", "it", "this", "that", "restaurant", "place", "cafe", "bar", "somewhere", "get", "make", "book", "reserve", "reservation", "booking", "cancel", "move", "change", "when", "is", "what", "have", "i", "booked", "tonight", "today", "tomorrow", "next", "evening", "lunch", "dinner", "brunch", "breakfast", "from", "and", "with", "of", "by", "like", "around", "instead", "we", "want", "need", "would", "like", "new", "there", "time", "date", "birthday", "una", "un", "mesa", "para", "el", "la", "en", "de", "del", "mi", "por", "favor", "quiero", "reservar", "reserva", "reservame", "reservanos", "cancela", "cancelar", "anula", "cambia", "cambiar", "manana", "hoy", "esta", "noche", "a", "las", "restaurante", "cuando", "es", "uma", "um", "no", "na", "em", "o", "os", "as", "do", "da", "minha", "pra", "marca", "marcar", "hoje", "amanha", "noite", "quero", "muda", "quando", "e", "zarezerwuj", "zarezerwowac", "stolik", "w", "we", "na", "dla", "jutro", "dzis", "wieczorem", "moja", "moj", "rezerwacje", "rezerwacja", "rezerwacji", "odwolaj", "anuluj", "zmien", "przesun", "prosze", "chce", "do", "z", "restauracji", "kiedy", "mam", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "lunes", "martes", "miercoles", "jueves", "viernes", "sabado", "domingo", "segunda", "terca", "quarta", "quinta", "sexta", "poniedzialek", "wtorek", "sroda", "srode", "czwartek", "piatek", "sobota", "sobote", "niedziela", "niedziele", "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december", "enero", "febrero", "marzo", "abril", "junio", "julio", "agosto", "septiembre", "octubre", "noviembre", "diciembre", "janeiro", "fevereiro", "marco", "maio", "junho", "julho", "setembro", "outubro", "novembro", "dezembro", "stycznia", "lutego", "marca", "kwietnia", "maja", "czerwca", "lipca", "sierpnia", "wrzesnia", "pazdziernika", "listopada", "grudnia")
        private val calendar = setOf("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "january", "february", "march", "april", "june", "july", "august", "september", "october", "november", "december", "chili", "i")
        /**
         * What's left once the day, the time and the people are taken out: the longest run of words that isn't small talk. "Bar Cicheti"
         * keeps its "Bar" and "The Coconut Club" its "The", because a small word beside a name is part of it when written big.
         */
        fun name(s: String): String {
            val runs = mutableListOf(mutableListOf<String>()); var opens = true
            for (piece in s.split("|")) {
                for (raw in piece.split(Regex("\\s+")).filter { it.isNotEmpty() }) {
                    val w = raw.trim { it in ",.?!;:\"\u201C\u201D" }; val k = TripCities.fold(w)
                    // The first word of a sentence is always written big.
                    val first = opens; if (k.isNotEmpty()) opens = false
                    if (k.isEmpty()) { if (w == "&" && runs.last().isNotEmpty()) runs.last() += w; continue }
                    val big = w.first().isUpperCase() && !first; val number = k.toIntOrNull() != null
                    // "at the Ivy", "book a table": small words start nothing unless they're written big.
                    if (k in small || number) {
                        if (big && k !in calendar || number && runs.last().isNotEmpty()) runs.last() += w else if (runs.last().isNotEmpty()) runs += mutableListOf<String>()
                    } else runs.last() += w
                    if (raw.last() in ",;?!" && runs.last().isNotEmpty()) runs += mutableListOf<String>()
                }
                if (runs.last().isNotEmpty()) runs += mutableListOf<String>()
            }
            // Only small words written big ("Bar", "Book") name nothing.
            return (runs.filter { r -> r.any { TripCities.fold(it) !in small } }.maxByOrNull { it.size } ?: emptyList()).joinToString(" ")
        }
    }
}
