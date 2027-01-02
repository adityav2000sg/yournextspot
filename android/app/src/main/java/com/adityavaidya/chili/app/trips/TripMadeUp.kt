package com.adityavaidya.chili.app.trips

import java.time.Instant
import java.time.ZoneId

/** Made-up calendars and trips for a test build (TripMadeUp in TripMaker.swift): `--es tripCalendar gap`, `--es tripsMade many`. Real places, made-up plans. */
object TripMadeUp {
    fun events(which: String): List<TripEvent> {
        val home = ZoneId.systemDefault(); val rome = ZoneId.of("Europe/Rome"); val d0 = TripDay.today.adding(5)
        fun Instant.plusHours(h: Double) = plusSeconds((h * 3600).toLong())
        fun e(t: String, a: Instant, b: Instant, shared: Boolean = false) = TripEvent(t, t, start = a, end = b, shared = shared)
        fun hotel(t: String, a: Int, b: Int, at: String) = TripEvent(t, t, location = at, start = d0.adding(a).at(0.0, home), end = d0.adding(b).at(23.9, home), allDay = true)
        fun on(n: Int, h: Double, z: ZoneId = rome) = d0.adding(n).at(h, z)
        val out = e("EK 91 DXB-MXP", on(0, 12.7).plusHours(-6.5), on(0, 12.7)); val romeHome = e("EK 98 FCO-DXB", on(6, 20.5), on(6, 20.5).plusHours(5.5))
        val milan = hotel("Hotel Spadari", 0, 3, "Via Spadari 11, Milano"); val romeStay = hotel("Airbnb Trastevere", 3, 6, "Via della Scala, Roma")
        return when (which) {
            "gap" -> listOf(out, milan, romeHome)
            "full" -> listOf(out, milan, romeStay, romeHome)
            "booked" -> listOf(out, milan, romeStay, romeHome, e("Dinner at Trattoria Trippa", on(1, 20.0), on(1, 22.0)), e("Board call", on(2, 12.0), on(2, 15.0)))
            // No flight: a dinner and a conference with a place on the map, and a dinner that doesn't say where.
            "fits" -> listOf(e("Dinner with Ana", on(0, 20.0), on(0, 22.0)), e("Board dinner", on(1, 20.0), on(1, 22.0)).copy(lat = 45.4675, lng = 9.1905), e("Design summit", on(2, 9.0), on(2, 17.0)).copy(lat = 45.48, lng = 9.205))
            // A dinner in the middle of the trip that tripsMade one has already.
            "during" -> listOf(e("Board dinner", on(5, 20.0), on(5, 22.0)).copy(lat = 45.4675, lng = 9.1905))
            "oneway" -> listOf(out)
            // An invitation from the airline.
            "invite" -> on(0, 11.0, ZoneId.of("Asia/Kolkata")).let { listOf(e("IndiGo flight from Dubai to Delhi", it, it.plusHours(3.25), shared = true)) }
            "india" -> { val delhi = ZoneId.of("Asia/Kolkata")
                listOf(e("EK 510 DXB-DEL", on(0, 9.0, delhi).plusHours(-3.5), on(0, 9.0, delhi)), hotel("The Imperial", 0, 3, "Janpath, New Delhi"), hotel("Taj Mahal Palace", 3, 6, "Apollo Bunder, Mumbai"), e("EK 501 BOM-DXB", on(6, 20.0, delhi), on(6, 23.5, delhi))) }
            "two" -> listOf(out, e("EK 92 MXP-DXB", on(3, 15.0), on(3, 21.0)), e("EK 97 DXB-FCO", on(40, 8.0), on(40, 13.0)), e("EK 98 FCO-DXB", on(44, 15.0), on(44, 21.0)))
            // Milan and back, in another month than a trip nine days from now.
            "later" -> listOf(e("EK 91 DXB-MXP", on(40, 6.0), on(40, 12.7)), e("EK 92 MXP-DXB", on(43, 15.0), on(43, 21.0)))
            "theirs" -> listOf(e("EK 91 DXB-MXP", on(0, 6.0), on(0, 12.7), shared = true), e("EK 92 MXP-DXB", on(4, 15.0), on(4, 21.0), shared = true))
            else -> emptyList()
        }
    }

    private class P(val n: String, val k: String, val la: Double, val lo: Double)
    private class Town(val c: String, val la: Double, val lo: Double, val p: List<P>)
    private val towns = mapOf(
        "Milan" to Town("IT", 45.4642, 9.19, listOf(P("Pavé", "coffee", 45.4801, 9.205), P("Trattoria Trippa", "restaurant", 45.4522, 9.2036), P("Bar Basso", "bar", 45.479, 9.2217), P("Orsonero Coffee", "coffee", 45.479, 9.2046), P("Ratanà", "restaurant", 45.4853, 9.1926))),
        "Rome" to Town("IT", 41.9028, 12.4964, listOf(P("Faro", "coffee", 41.9092, 12.4977), P("Roscioli", "restaurant", 41.8941, 12.474), P("Armando al Pantheon", "restaurant", 41.8991, 12.4763), P("Sant'Eustachio Il Caffè", "coffee", 41.8983, 12.4754))),
        "Tokyo" to Town("JP", 35.6812, 139.7671, listOf(P("Fuglen Tokyo", "coffee", 35.6687, 139.6927), P("Butagumi", "restaurant", 35.6606, 139.7243), P("Bar Benfiddich", "bar", 35.6927, 139.6957))),
        "Paris" to Town("FR", 48.8566, 2.3522, listOf(P("Boot Café", "coffee", 48.8619, 2.3653), P("Septime", "restaurant", 48.8536, 2.3807))),
        "Lisbon" to Town("PT", 38.7223, -9.1393, listOf(P("Fábrica Coffee Roasters", "coffee", 38.7157, -9.1431), P("Taberna da Rua das Flores", "restaurant", 38.7107, -9.1428))),
        "Barcelona" to Town("ES", 41.3874, 2.1686, listOf(P("Nomad Coffee Lab", "coffee", 41.3869, 2.1757), P("Bar Cañete", "restaurant", 41.3797, 2.1733))),
        "London" to Town("GB", 51.5074, -0.1278, listOf(P("Monmouth Coffee", "coffee", 51.5144, -0.1268), P("St. John", "restaurant", 51.5204, -0.1013))),
        "Seoul" to Town("KR", 37.5665, 126.978, listOf(P("Fritz Coffee Company", "coffee", 37.5412, 126.9498), P("Mingles", "restaurant", 37.5252, 127.044))),
        "Bangkok" to Town("TH", 13.7563, 100.5018, listOf(P("Roots", "coffee", 13.7246, 100.5847), P("Raan Jay Fai", "restaurant", 13.7526, 100.5048))),
        "Istanbul" to Town("TR", 41.0082, 28.9784, listOf(P("Petra Roasting", "coffee", 41.0633, 28.9928), P("Çiya Sofrası", "restaurant", 40.9903, 29.0247))),
        "Mexico City" to Town("MX", 19.4326, -99.1332, listOf(P("Quentin Café", "coffee", 19.4146, -99.1717), P("Contramar", "restaurant", 19.4197, -99.1671))),
    )
    private fun spot(n: String, k: String, la: Double, lo: Double) = TripSpot("made-$n", n, k, la, lo, votes = listOf(TripSpot.Vote("list", "On the city's best lists")))
    /** many | one | now | done | cancelled */
    fun trips(which: String): List<BuiltTrip> {
        val today = TripDay.today
        fun trip(names: List<String>, start: Int, n: Int, off: Boolean = false): BuiltTrip {
            val cities = names.map { val t = towns.getValue(it); TripCity(it, t.c, t.la, t.lo) }
            val days = (0 until n).map { i ->
                val c = cities[minOf(cities.size - 1, i * cities.size / n)]; val p = towns.getValue(c.name).p; val used = HashSet<TripSlot>()
                val meals = (0 until minOf(3, p.size)).map { p[(i * 3 + it) % p.size] }.mapNotNull { x ->
                    val s = if (x.k == "coffee") TripSlot.morning else if (x.k == "bar" || TripSlot.lunch in used) TripSlot.evening else TripSlot.lunch
                    if (used.add(s)) TripMeal.of(s, spot(x.n, x.k, x.la, x.lo), c) else null
                }.sortedWith { a, b -> TripSlot.inOrder.compare(a.slot, b.slot) }
                TripDayPlan(today.adding(start + i), listOf(c), meals)
            }
            // Three more that aren't in it, so a place can be swapped.
            val c = cities[0]; val spare = listOf("Swapped Coffee" to "coffee", "Swapped Kitchen" to "restaurant", "Swapped Bar" to "bar").map { spot(it.first, it.second, c.lat!! + 0.002, c.lng!! + 0.002) }
            return BuiltTrip(country = c.country, first = today.adding(start), last = today.adding(start + n - 1), cities = cities, days = days, made = Instant.now().minusSeconds(86_400L * maxOf(3, 20 - start)), cancelled = if (off) Instant.now() else null, others = spare)
        }
        return when (which) {
            "now" -> listOf(trip(listOf("Milan"), -1, 5)); "one" -> listOf(trip(listOf("Milan"), 9, 4)); "done" -> listOf(trip(listOf("Rome"), -22, 4)); "cancelled" -> listOf(trip(listOf("Milan"), 9, 4, off = true))
            else -> listOf(trip(listOf("Milan", "Rome"), 9, 6), trip(listOf("Paris"), 31, 3), trip(listOf("Tokyo"), 52, 6), trip(listOf("Lisbon"), 76, 4), trip(listOf("Barcelona"), 98, 3), trip(listOf("London"), 120, 4), trip(listOf("Seoul"), 143, 5),
                trip(listOf("Bangkok"), 171, 4), trip(listOf("Istanbul"), 196, 3), trip(listOf("Mexico City"), 224, 5), trip(listOf("Rome"), -22, 4), trip(listOf("London"), -64, 3), trip(listOf("Paris"), -120, 3), trip(listOf("Lisbon"), -190, 4),
                trip(listOf("Barcelona"), 18, 3, off = true), trip(listOf("Tokyo"), -80, 5, off = true))
        }
    }
}
