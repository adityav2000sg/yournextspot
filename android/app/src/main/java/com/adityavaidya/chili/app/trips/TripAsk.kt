package com.adityavaidya.chili.app.trips

import java.util.Locale
import kotlin.math.max

/* TripAsk.swift: "I'm going to Italy next week. Make me a food trip." Pure, in the five languages Chili speaks. */

data class TripAsk(
    /** ISO code, when a country (or a city's country) was named. */
    var country: String? = null, var city: TripCity? = null,
    /** "Delhi and Mumbai": all of them, in the order said, when there's more than one in the country. */
    var cities: List<TripCity> = emptyList(),
    /** "Instead of Milan". */
    var instead: List<TripCity> = emptyList(),
    var first: TripDay? = null, var last: TripDay? = null,
    /** "for 5 days" with no start: kept, so only the start is asked. */
    var length: Int? = null,
    /** "In February", with no day: never a date. It's the month the dates open on, and which trips in the calendar count. */
    var around: TripDay? = null,
    /** "a day later", "two days earlier": days the whole trip moves by. Never a length. */
    var shift: Int? = null,
    /** "a day longer", "one more day", "home a day earlier": days added at the end, or taken off it. */
    var grow: Int? = null,
) {
    val hasPlace: Boolean get() = country != null
    val hasDates: Boolean get() = first != null && last != null

    companion object {
        private fun rx(s: String, vararg o: RegexOption) = Regex(s, o.toSet())
        private val commas = rx("[,;&+/]")

        fun read(text: String, today: TripDay, also: List<TripCity> = emptyList()): TripAsk {
            val a = TripAsk()
            // A comma between two cities is an "and".
            val row = commas.replace(text, " and "); val all = TripCities.find(row, also)
            // Where they come from, and what it's instead of, isn't where they're going: "from Dubai to Milan". Alone, it's all there is.
            val hits = all.filter { !isLeft(row, it.start) }.ifEmpty { all }
            // "Nice", "Bath" and "Split" count here: someone writing where they're going means the place, if nothing surer is said.
            val c = countryIn(text)
            if (c != null) { a.country = c; a.city = hits.lastOrNull { it.city.country == c && it.sure }?.city }
            else (hits.lastOrNull { it.sure } ?: hits.lastOrNull())?.let { a.city = it.city; a.country = it.city.country }
            // "Goa" is a word too, but not in "Goa and Mumbai".
            val words = TripCities.words(row); val joins = setOf("and", "then", "y", "e", "i", "luego", "depois", "potem")
            fun listed(h: TripCities.Hit): Boolean = hits.any { o ->
                val gap = if (o.start >= h.end) h.end until o.start else o.end until max(o.end, h.start)
                o.city != h.city && gap.count() in 1..2 && gap.all { words[it] in joins }
            }
            val named = hits.filter { (it.sure || listed(it)) && it.city.country == a.country }.map { it.city }.distinct()
            if (named.size > 1) a.cities = named
            a.instead = all.filter { it.sure && isLeft(row, it.start, from = false) }.map { it.city }
            dates(text, today, a)
            return a
        }
        /** The word before the city says it's not one they're going to. */
        private fun isLeft(text: String, i: Int, from: Boolean = true): Boolean {
            val w = TripCities.words(text)
            if (i !in w.indices) return false
            if (i >= 1 && w[i - 1] in (if (from) listOf("from", "desde", "zamiast") else listOf("zamiast"))) return true
            return i >= 2 && "${w[i - 2]} ${w[i - 1]}" in listOf("instead of", "en vez de", "em vez de", "vez de", "lugar de")
        }

        // MARK: Countries

        private val extra: Map<String, String> by lazy { mapOf("uk" to "GB", "england" to "GB", "scotland" to "GB", "wales" to "GB", "britain" to "GB", "great britain" to "GB", "inglaterra" to "GB", "escocia" to "GB", "anglia" to "GB", "anglii" to "GB",
        "usa" to "US", "us" to "US", "the states" to "US", "america" to "US", "estados unidos" to "US", "eua" to "US", "stany" to "US", "stanow" to "US", "uae" to "AE", "emirates" to "AE", "emiratos" to "AE", "holland" to "NL", "holanda" to "NL", "holandia" to "NL", "holandii" to "NL",
        "turkey" to "TR", "turkiye" to "TR", "korea" to "KR", "south korea" to "KR", "corea" to "KR", "coreia" to "KR", "czech republic" to "CZ", "hong kong" to "HK", "macau" to "MO", "bali" to "ID", "sicily" to "IT", "sardinia" to "IT", "tuscany" to "IT", "sicilia" to "IT", "toscana" to "IT", "cerdena" to "IT", "puglia" to "IT", "amalfi" to "IT", "amalfi coast" to "IT",
        "rajasthan" to "IN", "kerala" to "IN", "provence" to "FR", "andalusia" to "ES", "andalucia" to "ES", "basque country" to "ES", "algarve" to "PT", "bavaria" to "DE", "hokkaido" to "JP", "california" to "US", "texas" to "US", "florida" to "US", "hawaii" to "US",
        // Polish names its countries differently after "do".
        "wloch" to "IT", "wloszech" to "IT", "wlochy" to "IT", "hiszpanii" to "ES", "portugalii" to "PT", "francji" to "FR", "niemiec" to "DE", "grecji" to "GR", "japonii" to "JP", "turcji" to "TR", "tajlandii" to "TH", "chorwacji" to "HR", "wietnamu" to "VN", "meksyku" to "MX", "indii" to "IN", "chin" to "CN", "maroka" to "MA", "szwajcarii" to "CH", "austrii" to "AT", "belgii" to "BE", "danii" to "DK", "szwecji" to "SE", "norwegii" to "NO", "irlandii" to "IE", "indonezji" to "ID", "singapuru" to "SG") }
        private val countries: Map<String, String> by lazy {
            val m = HashMap<String, String>()
            for (l in listOf("pl", "pt-PT", "pt-BR", "es", "en")) {
                val loc = Locale.forLanguageTag(l)
                for (r in Locale.getISOCountries()) { val n = Locale("", r).getDisplayCountry(loc); if (n.isNotEmpty() && n != r) m[TripCities.fold(n)] = r }
            }
            m.putAll(extra); m
        }
        private val capitalUS = rx("\\b(US|U\\.S\\.)")
        fun countryIn(text: String): String? {
            val w = TripCities.words(text)
            for (n in 4 downTo 1) if (w.size >= n) for (i in 0..(w.size - n)) {
                val s = w.subList(i, i + n).joinToString(" ")
                // "us" is a country only in capitals: "find us somewhere".
                if (s == "us" && !capitalUS.containsMatchIn(text)) continue
                countries[s]?.let { return it }
            }
            return null
        }

        // MARK: Dates

        private fun numbered(all: List<String>): Map<String, Int> = all.flatMapIndexed { i, l -> l.split(" ").map { it to i + 1 } }.toMap()
        private val months = numbered(listOf("january jan enero ene janeiro styczen stycznia styczniu", "february feb febrero fevereiro fev luty lutego lutym", "march mar marzo marco marzec marca marcu", "april apr abril abr kwiecien kwietnia kwietniu", "may mayo maio maj maja maju", "june jun junio junho czerwiec czerwca czerwcu",
                         "july jul julio julho lipiec lipca lipcu", "august aug agosto ago sierpien sierpnia sierpniu", "september sep sept septiembre setembro set wrzesien wrzesnia wrzesniu", "october oct octubre outubro out pazdziernik pazdziernika pazdzierniku", "november nov noviembre novembro listopad listopada listopadzie", "december dec diciembre dic dezembro dez grudzien grudnia grudniu"))
        private val weekdays = numbered(listOf("sunday sun domingo niedziela niedziele niedzieli", "monday mon lunes segunda poniedzialek poniedzialku", "tuesday tue tues martes terca wtorek wtorku", "wednesday wed miercoles quarta sroda srode srody", "thursday thu thurs jueves quinta czwartek czwartku", "friday fri viernes sexta piatek piatku", "saturday sat sabado sobota sobote soboty"))
        private val numbers = mapOf("a" to 1, "one" to 1, "two" to 2, "three" to 3, "four" to 4, "five" to 5, "six" to 6, "seven" to 7, "ten" to 10, "un" to 1, "una" to 1, "uma" to 1, "um" to 1, "dos" to 2, "dois" to 2, "duas" to 2, "tres" to 3, "cuatro" to 4, "quatro" to 4, "cinco" to 5, "dwa" to 2, "trzy" to 3, "cztery" to 4, "piec" to 5)
        private val units = mapOf("day" to 1, "days" to 1, "dia" to 1, "dias" to 1, "dzien" to 1, "dni" to 1, "week" to 7, "weeks" to 7, "semana" to 7, "semanas" to 7, "tydzien" to 7, "tygodnie" to 7, "tygodni" to 7)
        private val ends = setOf("end", "ends", "ending", "finish", "home", "return", "returning", "coming", "come", "stay", "until", "termina", "terminar", "acaba", "acabar", "vuelve", "volver", "vuelvo", "vuelta", "regreso", "regresa", "regresar", "volta", "voltar", "volto", "regressa", "regressar", "regresso", "koniec", "skoncz", "zakoncz", "konczy", "wroc", "wracam", "wracamy", "powrot")
        private val more = setOf("more", "extra", "another", "additional", "mas", "otro", "otra", "mais", "outro", "outra", "dodatkowy", "dodatkowe", "wiecej"); private val fewer = setOf("less", "fewer", "menos", "mniej")
        private val add = setOf("add", "anade", "agrega", "adiciona", "acrescenta", "dodaj"); private val drop = setOf("drop", "remove", "quita", "tira", "usun")
        private val on = setOf("delay", "postpone", "push", "move", "shift", "retrasa", "retrasalo", "pospon", "aplaza", "atrasa", "adia", "przesun", "opoznij"); private val forward = setOf("forward", "adelanta", "adelantalo", "antecipa", "adianta", "przyspiesz")
        // "Three days, more coffee" asks for coffee, not for days.
        private val after = setOf("", "in", "at", "and", "or", "please", "to", "en", "y", "o", "por", "para", "em", "no", "na", "e", "w", "i", "albo", "prosze")

        /**
         * What a day or a week is measured against: later, earlier, longer or shorter than the trip already is.
         * Answers which words were spent on it, so they aren't read as a length or a date again.
         */
        private fun relative(w: List<String>, a: TripAsk): Set<Int> {
            val spent = HashSet<Int>(); var from = 0
            for (i in w.indices) {
                val unit = units[w[i]] ?: continue
                fun at(k: Int) = w.getOrNull(k) ?: ""
                fun count(s: String): Int? = if (s == "jeden") 1 else s.toIntOrNull() ?: numbers[s]
                val beside = at(i - 1) in more || at(i - 1) in fewer
                val k = if (count(at(i - 1)) != null) i - 1 else if (beside && count(at(i - 2)) != null) i - 2 else i
                val n = (if (k < i) count(w[k])!! else 1) * unit
                // "More days" and "move the day" don't say how many.
                val counted = k < i || w[i] in listOf("dzien", "tydzien")
                if (n <= 0 || n >= 60 || !(counted || w[i] in listOf("day", "week", "dia", "semana"))) continue
                val word = if (beside) at(i - 1) else at(k - 1); val next = at(i + 1); val then = at(i + 2)
                val before = w.subList(from, max(from, k)).toSet(); val out = before.none { it in ends }
                var move: Int? = null; var long: Int? = null
                when {
                    next in listOf("later", "despues", "depois", "pozniej") || (next in listOf("mas", "mais") && then == "tarde") || (next in listOf("after", "afterwards") && then.isEmpty()) -> move = n
                    next in listOf("earlier", "sooner", "early", "antes", "wczesniej") || (next in listOf("mas", "mais") && then in listOf("temprano", "pronto", "cedo")) -> move = -n
                    next in listOf("longer", "dluzej") || (next in more && then in after) || (next == "a" && then == "mais") -> long = n
                    next in listOf("shorter", "krocej") || (next in fewer && then in after) || (next == "a" && then == "menos") -> long = -n
                    (counted && before.any { it in forward }) || next == "forward" -> move = -n
                    counted && before.any { it in on } -> move = n
                    word in fewer || (counted && before.any { it in drop }) -> long = -n
                    word in more || (counted && before.any { it in add }) -> long = n
                }
                if (move == null && long == null) continue
                if (move != null) { if (out) a.shift = move else a.grow = move } else a.grow = long
                spent += k; spent += i; from = i + 1
            }
            return spent
        }

        private val lengths = setOf("day", "days", "dia", "dias", "dni", "dzien", "night", "nights", "noche", "noches", "noite", "noites", "noc", "noce", "nocy", "week", "weeks", "semana", "semanas", "tydzien", "tygodnie", "tygodni")
        private val into = setOf("in", "during", "this", "next", "early", "mid", "middle", "late", "end", "beginning", "start", "around", "until", "to", "for", "en", "durante", "este", "proximo", "principios", "mediados", "finales", "fines", "para", "em", "neste", "inicio", "meados", "final", "fim", "w", "we", "na", "poczatek", "poczatku", "polowie", "koniec", "koncu")
        /** "May", "mar" and "Marco" are words and names too: those need an "in" before them. "February" doesn't, only not "with April". */
        private fun bare(x: String, prev: String): Boolean =
            prev in into || (x.length > 3 && x !in listOf("marco", "marca", "mayo", "julio") && prev !in listOf("with", "con", "com", "z", "and", "y", "e", "i"))
        /** The month itself, or what's left of it: "late March" opens on the 21st. One that has gone by is next year's. */
        private fun month(m: Int, year: Int?, w: List<String>, i: Int, today: TripDay): TripDay {
            val near = w.subList(max(0, i - 3), i)
            val d = if (near.any { it in listOf("late", "end", "finales", "fines", "final", "fim", "koniec", "koncu") }) 21 else if (near.any { it in listOf("mid", "middle", "mediados", "meados", "polowie") }) 11 else 1
            val day = TripDay(year ?: if (m < today.m) today.y + 1 else today.y, m, d)
            return if (day > today) day else today.adding(1)
        }

        /** "12/1" is the first of December only where people write the month first. */
        var monthFirst = Locale.getDefault().country == "US"
        private val names = listOf("january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december")
        private val iso = rx("\\b(20\\d\\d)-(\\d{1,2})-(\\d{1,2})\\b")
        private val slashed = rx("\\b(\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?\\b(?!/|\\s*(?:people|person|of|personas|pessoas|osob))", RegexOption.IGNORE_CASE)
        private val dotted = rx("\\b(\\d{1,2})\\.(\\d{1,2})\\.(\\d{4})\\b")
        /** "12/1/2027", "15/1" and "2027-01-12" as words the rest can read: "12 january 2027". */
        private fun written(text: String): String {
            fun say(d: Int?, m: Int?, y: String): String? =
                if (d == null || m == null || d !in 1..31 || m !in 1..12) null else "$d ${names[m - 1]}" + (if (y.isEmpty()) "" else " " + (if (y.length == 2) "20$y" else y)) + " "
            fun swap(s: String, r: Regex, make: (List<String>) -> String?) = r.replace(s) { m -> make(m.groupValues.drop(1)) ?: m.value }
            var out = swap(text, iso) { say(it[2].toIntOrNull(), it[1].toIntOrNull(), it[0]) }
            // Not "24/7", and not "2/3 people".
            out = swap(out, slashed) { b ->
                if (b[0] == "24" && b[1] == "7") return@swap null
                val x = b[0].toIntOrNull(); val y = b[1].toIntOrNull()
                if (monthFirst) say(y, x, b[2]) ?: say(x, y, b[2]) else say(x, y, b[2]) ?: say(y, x, b[2])
            }
            return swap(out, dotted) { say(it[0].toIntOrNull(), it[1].toIntOrNull(), it[2]) }
        }
        private val till = setOf("until", "till", "til", "through", "thru", "hasta", "ate")
        private val dayWord = rx("^[0-9]{1,2}(st|nd|rd|th)?$")
        private val notDays = setOf("am", "pm", "people", "of", "floor", "street", "avenue", "ave", "st", "anniversary", "birthday", "time", "personas", "pessoas", "osob", "h")
        /** "from the 5th to the 9th", "del 5 al 9", with no month: the next time those days come round. */
        private fun daysAlone(w: List<String>, today: TripDay): Pair<TripDay, TripDay?>? {
            fun day(i: Int): Int? {
                val x = w.getOrNull(i) ?: return null
                if (!dayWord.matches(x)) return null
                val d = x.takeWhile { it.isDigit() }.toInt()
                // A clock, a party, a price or a street.
                val next = w.getOrNull(i + 1) ?: ""
                return if (d !in 1..31 || next in notDays || next in lengths) null else d
            }
            fun next(d: Int, from: TripDay): TripDay? {
                var y = from.y; var m = from.m
                repeat(3) {
                    val x = TripDay(y, m, d)
                    // The 31st waits for a month that has one.
                    if (x >= from && x.adding(1).adding(-1) == x) return x
                    m += 1; if (m > 12) { m = 1; y += 1 }
                }
                return null
            }
            fun ordinal(i: Int) = w[i].last().isLetter()
            fun both(d: Int, e: Int): Pair<TripDay, TripDay>? { val a = next(d, today) ?: return null; val b = next(e, a) ?: return null; return if (a.days(b) <= 60) a to b else null }
            for (i in w.indices) {
                val d = day(i) ?: continue
                var j = i + 1
                if (j < w.size && (w[j] in listOf("to", "and", "al", "a", "ao", "do") || w[j] in till)) {
                    val joint = w[j]; j += 1
                    if (j < w.size && w[j] in listOf("the", "el", "o")) j += 1
                    val opens = i > 0 && (w[i - 1] in listOf("from", "del", "de", "od") || (w[i - 1] in listOf("the", "el", "o") && i > 1 && w[i - 2] in listOf("from", "de", "desde")))
                    val e = day(j)
                    if (e != null && (ordinal(i) || ordinal(j) || (opens && joint != "and"))) both(d, e)?.let { return it }
                }
                // "5th-9th"
                if (ordinal(i)) { val e = day(i + 1); if (e != null && ordinal(i + 1)) both(d, e)?.let { return it } }
                if (ordinal(i) && i > 0 && w[i - 1] in listOf("the", "el", "o")) next(d, today)?.let { return it to null }
            }
            return null
        }

        private val suffix = rx("(st|nd|rd|th|o)$")
        private class Found(val d: Int, var m: Int?, var y: Int?)
        private val dayUnits = setOf("day", "days", "dias", "dia", "dni"); private val nightUnits = setOf("night", "nights", "noches", "noche", "noites", "noite", "noce", "nocy"); private val weekUnits = setOf("week", "weeks", "semana", "semanas", "tygodnie", "tydzien")
        private val counted = setOf("day", "days", "dias", "dia", "dni", "night", "nights", "noches", "noites", "nocy", "noce", "week", "weeks", "semanas", "tygodnie", "people")

        private fun dates(said: String, today: TripDay, a: TripAsk) {
            val w = TripCities.words(written(said)); val t = " " + w.joinToString(" ") + " "
            fun has(vararg all: String) = all.any { " $it " in t }
            fun num(s: String): Int? = suffix.replace(s, "").toIntOrNull() ?: numbers[s]

            val spent = relative(w, a)
            // "for 5 days", "a week", "10 nights", "por una semana".
            for (i in 0 until w.size - 1) {
                if (i + 1 in spent) continue
                val n = num(w[i]) ?: continue
                if (n <= 0 || n >= 60) continue
                val u = w[i + 1]; val before = w.getOrNull(i - 1) ?: ""
                if (before in listOf("in", "en", "em", "za", "dentro", "daqui") || (before == "de" && i > 1 && w[i - 2] == "dentro")) {
                    // "in 5 days", "in two weeks": when it starts.
                    if (u in dayUnits) a.first = today.adding(n)
                    if (u in weekUnits) a.first = today.adding(n * 7)
                    continue
                }
                if (u in dayUnits) a.length = n
                if (u in nightUnits) a.length = n + 1
                if (u in weekUnits) a.length = n * 7
            }

            // Written days: "3 to 10 January", "Jan 3-10", "3 Jan to 2 Feb", "del 3 al 10 de enero".
            val found = mutableListOf<Found>()
            for ((i, x) in w.withIndex()) {
                if (i in spent) continue
                val m = months[x]
                if (m != null) {
                    // "may" and "mar" alone are words: a month here sits beside a number.
                    val prev = if (i > 0) (if (w[i - 1] in listOf("de", "of") && i > 1) w[i - 2] else w[i - 1]) else ""
                    val next = w.getOrNull(i + 1) ?: ""
                    val year = w.drop(i + 1).take(3).mapNotNull { it.toIntOrNull() }.firstOrNull { it in 2001..2099 }
                    val d = num(next)
                    if (num(prev) != null && prev.first().isDigit()) {
                        for (f in found) if (f.m == null) f.m = m
                        if (year != null) for (f in found) f.y = year
                    } else if (d != null && next.first().isDigit() && d <= 31 && (i + 2 >= w.size || w[i + 2] !in lengths)) found += Found(d, m, year)
                    else if (a.around == null && bare(x, prev) && (i > 0 || next.isNotEmpty())) a.around = month(m, year, w, i, today)
                } else if (x.first().isDigit()) {
                    val d = num(x)
                    if (d != null && d in 1..31 && (i + 1 >= w.size || w[i + 1] !in counted)) {
                        // The number already taken as "Jan 3".
                        if (i > 0 && months[w[i - 1]] != null && found.lastOrNull()?.d == d) continue
                        found += Found(d, null, null)
                    }
                }
            }
            // "Jan 3-10": the second day borrows the first one's month.
            for (k in 1 until found.size) if (found[k].m == null) { found[k].m = found[k - 1].m; found[k].y = found[k - 1].y }
            val real = found.mapNotNull { f -> f.m?.let { m -> val d = TripDay(f.y ?: today.y, m, f.d); if (f.y == null && d < today.adding(-30)) d.copy(y = d.y + 1) else d } }
            // "Until 5 January", "until Sunday": they're there already, or go now.
            val ends = w.indices.any { i -> w[i] in till && i + 1 < w.size && (if (w[i + 1] in listOf("the", "el", "o") && i + 2 < w.size) w[i + 2] else w[i + 1]).let { num(it) != null || months[it] != null } }
            val onDays = w.indices.filter { weekdays[w[it]] != null }
            // "Friday to Sunday": two days of the week, with only a small word between them.
            val span = onDays.zipWithNext().firstOrNull { (i, j) -> j - i == 1 || (j - i == 2 && (w[i + 1] in listOf("to", "a", "al", "ao", "do", "and", "y", "e", "i") || w[i + 1] in till)) }
            fun until(day: Int, from: TripDay = today) = (day - from.weekday + 7) % 7
            val r0 = real.firstOrNull()
            if (r0 != null && real.size == 1 && ends && a.length == null && r0 >= today) { a.first = today; a.last = r0 }
            else if (r0 != null) {
                a.first = r0
                if (real.size > 1) { var l = real[1]; if (l < r0) l = l.copy(y = l.y + 1); if (r0.days(l) <= 90) a.last = l }
            } else if (a.first == null) {
                val monday = today.adding(((9 - today.weekday) % 7).let { if (it == 0) 7 else it })
                val saturday = today.adding(until(7))
                val alone by lazy { daysAlone(w, today) }
                when {
                    has("next weekend", "proximo fim de semana", "proximo fin de semana", "przyszly weekend") -> { a.first = saturday.adding(7); a.last = saturday.adding(8) }
                    has("weekend", "fin de semana", "fim de semana", "finde") -> { a.first = if (today.weekday == 1) today else saturday; a.last = if (today.weekday == 1) today else saturday.adding(1) }
                    has("next week", "la proxima semana", "proxima semana", "semana que viene", "semana que vem", "przyszlym tygodniu", "przyszly tydzien") -> { a.first = monday; if (a.length == null) a.last = monday.adding(6) }
                    has("tomorrow", "manana", "amanha", "jutro") -> a.first = today.adding(1)
                    has("today", "hoy", "hoje", "dzis", "dzisiaj", "tonight", "this evening", "right now", "here now", "esta noche", "esta noite", "ahora", "agora", "teraz") -> {
                        a.first = today
                        // "Tonight until Sunday", "in Rome right now, leaving Sunday".
                        if (a.length == null && onDays.size == 1) a.last = today.adding(until(weekdays[w[onDays[0]]]!!).let { if (it == 0) 7 else it })
                    }
                    span != null && weekdays[w[span.first]] != weekdays[w[span.second]] -> {
                        val from = weekdays[w[span.first]]!!; val to = weekdays[w[span.second]]!!
                        a.first = today.adding(until(from)); a.last = a.first!!.adding((to - from + 7) % 7)
                    }
                    onDays.isNotEmpty() && onDays[0] > 0 && w[onDays[0] - 1] in till && a.length == null -> { a.first = today; a.last = today.adding(until(weekdays[w[onDays[0]]]!!).let { if (it == 0) 7 else it }) }
                    alone != null -> { a.first = alone!!.first; a.last = alone!!.second }
                    onDays.isNotEmpty() && !has("sun", "sat") -> a.first = today.adding(until(weekdays[w[onDays[0]]]!!).let { if (it == 0) 7 else it })
                }
            }
            if (a.around == null && has("next month", "proximo mes", "mes que viene", "mes que entra", "mes que vem", "mes seguinte", "przyszlym miesiacu", "przyszly miesiac", "nastepnym miesiacu")) a.around = if (today.m == 12) TripDay(today.y + 1, 1, 1) else TripDay(today.y, today.m + 1, 1)
            if (a.first != null) a.around = null
            val f = a.first; val n = a.length
            if (f != null && a.last == null && n != null) a.last = f.adding(n - 1)
        }
    }
}

/** What they already know of a country's food: every spot, in every city, each counted once. */
data class TripTaste(val level: Level = Level.none, val count: Int = 0, val cities: List<String> = emptyList(),
    /** What they love most of it, best first. */
    val dishes: List<String> = emptyList()) {
    enum class Level { deep, some, taste, none }
    data class Had(val key: String, val name: String, val cuisine: String, val city: String, val verdict: Int, val loved: List<String> = emptyList())

    companion object {
        /** Cuisine words per country, as Chili's own cuisine field writes them. */
        val cuisines: Map<String, List<String>> = mapOf(
        "IT" to listOf("italian", "pizza", "pasta", "sicilian", "roman", "neapolitan", "trattoria", "osteria"), "JP" to listOf("japanese", "sushi", "ramen", "izakaya", "udon", "soba", "yakitori", "omakase", "tempura", "yakiniku"), "FR" to listOf("french", "bistro francais", "brasserie", "crepes"),
        "ES" to listOf("spanish", "tapas", "basque", "catalan", "paella"), "PT" to listOf("portuguese"), "GR" to listOf("greek"), "TR" to listOf("turkish"), "MX" to listOf("mexican", "tacos", "taqueria"), "IN" to listOf("indian", "south indian", "north indian"), "TH" to listOf("thai"), "VN" to listOf("vietnamese", "pho", "banh mi"), "KR" to listOf("korean", "korean bbq"),
        "CN" to listOf("chinese", "sichuan", "cantonese", "dim sum", "hotpot", "hot pot", "dumplings"), "HK" to listOf("cantonese", "dim sum", "chinese"), "TW" to listOf("taiwanese"), "ID" to listOf("indonesian", "balinese"), "MY" to listOf("malaysian", "malay", "nyonya", "peranakan"), "SG" to listOf("singaporean", "peranakan", "hawker"), "PH" to listOf("filipino"),
        "LB" to listOf("lebanese"), "AE" to listOf("emirati"), "MA" to listOf("moroccan"), "PE" to listOf("peruvian"), "BR" to listOf("brazilian", "churrascaria"), "AR" to listOf("argentinian", "argentine"), "US" to listOf("american", "burgers", "burger", "bbq", "barbecue", "southern"), "GB" to listOf("british", "english", "fish and chips", "gastropub"), "DE" to listOf("german"), "PL" to listOf("polish"), "GE" to listOf("georgian"), "ET" to listOf("ethiopian"), "LK" to listOf("sri lankan"), "PK" to listOf("pakistani"),
        )

        fun read(all: List<Had>, country: String): TripTaste {
            val words = cuisines[country] ?: return TripTaste()
            // One spot is one spot however often they've been; its best verdict counts.
            val spots = LinkedHashMap<String, Had>()
            for (h in all) {
                val c = TripCities.fold(h.cuisine)
                if (words.none { c == it || " $it " in " $c " }) continue
                val o = spots[h.key]
                spots[h.key] = o?.copy(verdict = max(o.verdict, h.verdict), loved = o.loved + h.loved) ?: h
            }
            if (spots.isEmpty()) return TripTaste()
            val mine = spots.values.toList(); val loved = mine.count { it.verdict >= 4 }
            val level = if (mine.size >= 20 && loved * 2 > mine.size) Level.deep else if (mine.size >= 5) Level.some else Level.taste
            val cities = mine.filter { it.city.isNotEmpty() }.groupingBy { it.city }.eachCount().entries.sortedWith(compareByDescending<Map.Entry<String, Int>> { it.value }.thenBy { it.key }).map { it.key }
            val dishes = LinkedHashMap<String, Pair<String, Int>>()
            for (d in mine.flatMap { it.loved }) { val k = TripCities.fold(d); val was = dishes[k]; dishes[k] = (was?.first ?: d) to (was?.second ?: 0) + 1 }
            return TripTaste(level, mine.size, cities, dishes.values.sortedWith(compareByDescending<Pair<String, Int>> { it.second }.thenBy { it.first }).map { it.first })
        }
    }
}
