package com.adityavaidya.chili.data

import java.time.LocalDate

/** Sample spots for screenshots and the emulator check (debug builds only). No network, no account. */
object Demo {
    private fun p(key: String, name: String, kind: Experience, cuisine: String?, area: String, city: String, cc: String, lat: Double, lng: Double) =
        PlaceDto(key = "demo:$key", name = name, experience = kind.key, cuisine = cuisine, area = area, city = city, country = cc, lat = lat, lng = lng)

    private val places = listOf(
        p("1", "Burnt Ends", Experience.Restaurant, "Barbecue", "Dempsey", "Singapore", "SG", 1.3049, 103.8103),
        p("2", "Atlas", Experience.Bar, "Cocktails", "Bugis", "Singapore", "SG", 1.2989, 103.8565),
        p("3", "Common Man Coffee Roasters", Experience.Coffee, null, "Robertson Quay", "Singapore", "SG", 1.2915, 103.8396),
        p("4", "Candlenut", Experience.Restaurant, "Peranakan", "Dempsey", "Singapore", "SG", 1.3043, 103.8098),
        p("5", "Tian Tian Chicken Rice", Experience.Restaurant, "Hainanese", "Chinatown", "Singapore", "SG", 1.2805, 103.8446),
        p("6", "Native", Experience.Bar, "Cocktails", "Telok Ayer", "Singapore", "SG", 1.2806, 103.8483),
        p("7", "Tiong Bahru Bakery", Experience.Coffee, "Bakery", "Tiong Bahru", "Singapore", "SG", 1.2847, 103.8325),
        p("8", "Dishoom", Experience.Restaurant, "Indian", "Covent Garden", "London", "GB", 51.5124, -0.1268),
        p("9", "Prufrock Coffee", Experience.Coffee, null, "Clerkenwell", "London", "GB", 51.5198, -0.1094),
        p("10", "Lau Pa Sat", Experience.Restaurant, "Hawker", "Raffles Place", "Singapore", "SG", 1.2807, 103.8504),
        p("11", "Jigger & Pony", Experience.Bar, "Cocktails", "Tanjong Pagar", "Singapore", "SG", 1.2769, 103.8434),
    )

    val visits: List<VisitDto>
        get() {
            val today = LocalDate.now()
            val v = listOf(
                Triple(0, 5, 2), Triple(1, 5, 5), Triple(2, 4, 8), Triple(3, 4, 12), Triple(4, 5, 15), Triple(5, 3, 20),
                Triple(6, 4, 26), Triple(7, 5, 40), Triple(8, 3, 44), Triple(9, 2, 60), Triple(10, 4, 75), Triple(0, 5, 90),
                Triple(1, 4, 120), Triple(4, 5, 150), Triple(2, 3, 200),
            )
            return v.mapIndexed { i, (pi, verdict, ago) ->
                val pl = places[pi]
                VisitDto(
                    id = "dv$i", clientKey = "demo-$i", place = pl, visitDate = today.minusDays(ago.toLong()).toString(), verdict = verdict,
                    moment = pl.kind.moments[if (pl.kind == Experience.Bar) 4 else if (pl.kind == Experience.Coffee) 1 else 4],
                    answers = mapOf("order" to when (pl.kind) { Experience.Bar -> "Negroni"; Experience.Coffee -> "Flat white"; else -> "The pulled pork" }),
                    withNames = if (i % 3 == 0) listOf("Maya") else emptyList(),
                    note = if (i == 0) "Sit at the counter. Order the sanger." else null,
                )
            }
        }

    val me = Me(id = "demo-me", displayName = "Aditya", inviteCode = "ADITYA4821", inviteUrl = "https://example.invalid/invite/ADITYA4821", memberSince = "2026-12-05T00:00:00Z")

    val friends = FriendsResult(
        friends = listOf(Person("f1", "Maya", spots = 48, thisMonthSpots = 6), Person("f2", "Jonah", spots = 31, thisMonthSpots = 2), Person("f3", "Priya", spots = 77, thisMonthSpots = 9)),
        incoming = listOf(Person("f4", "Sam")),
    )

    val feed: List<FeedItem>
        get() {
            val now = java.time.Instant.now()
            return listOf(
                FeedItem("x1", Person("f1", "Maya"), places[3], 5, "The buah keluak ice cream. Trust me.", LocalDate.now().toString(), now.minusSeconds(3600).toString()),
                FeedItem("x2", Person("f3", "Priya"), places[5], 4, null, LocalDate.now().toString(), now.minusSeconds(5 * 3600).toString()),
                FeedItem("x3", Person("f2", "Jonah"), places[6], 3, "Croissant good, queue long.", LocalDate.now().toString(), now.minusSeconds(30 * 3600).toString()),
            )
        }
}
