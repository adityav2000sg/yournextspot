package com.adityavaidya.chili.data

import java.time.Instant
import java.time.LocalDate

/**
 * Sample data for screenshots and the emulator check (debug and QA builds only): the iPhone app's own Sample.swift,
 * spot for spot, so the two apps can be compared screen by screen. No network, no account.
 */
object Demo {
    private fun p(id: String, name: String, e: Experience, cuisine: String, area: String, lat: Double, lng: Double, ldn: Boolean = false) =
        PlaceDto(key = id, name = name, experience = e.key, cuisine = cuisine, area = area, city = if (ldn) "London" else "Singapore", country = if (ldn) "GB" else "SG", lat = lat, lng = lng)

    private val cicheti = p("cicheti", "Bar Cicheti", Experience.Restaurant, "Italian", "Keong Saik", 1.2797, 103.8420)
    private val atlasCoffee = p("atlas-coffee", "Atlas Coffeehouse", Experience.Coffee, "Specialty coffee", "Bukit Timah", 1.3270, 103.8070)
    private val firangi = p("firangi", "Firangi Superstar", Experience.Restaurant, "Indian", "Tanjong Pagar", 1.2785, 103.8440)
    private val burnt = p("burnt-ends", "Burnt Ends", Experience.Restaurant, "Modern BBQ", "Dempsey", 1.3050, 103.8100)
    private val commonMan = p("common-man", "Common Man Coffee Roasters", Experience.Coffee, "Specialty coffee", "Robertson Quay", 1.2925, 103.8390)
    private val maxwell = p("maxwell", "Maxwell Food Centre", Experience.Restaurant, "Hawker", "Chinatown", 1.2803, 103.8448)
    private val jigger = p("jigger", "Jigger & Pony", Experience.Bar, "Cocktails", "Tanjong Pagar", 1.2770, 103.8430)
    private val level33 = p("level33", "Level33", Experience.Bar, "Craft brewery", "Marina Bay", 1.2800, 103.8540)
    private val tippling = p("tippling", "The Tippling Club", Experience.Bar, "Cocktails", "Tanjong Pagar", 1.2790, 103.8415)
    private val chye = p("chye-seng", "Chye Seng Huat Hardware", Experience.Coffee, "Roastery", "Jalan Besar", 1.3112, 103.8608)
    private val candlenut = p("candlenut", "Candlenut", Experience.Restaurant, "Peranakan", "Dempsey", 1.3045, 103.8115)
    private val tiong = p("tiong-bahru", "Tiong Bahru Bakery", Experience.Coffee, "Bakery café", "Tiong Bahru", 1.2846, 103.8300)
    private val dishoom = p("dishoom", "Dishoom Shoreditch", Experience.Restaurant, "Indian", "Shoreditch", 51.5245, -0.0768, ldn = true)
    private val kiln = p("kiln", "Kiln", Experience.Restaurant, "Thai", "Soho", 51.5118, -0.1357, ldn = true)
    private val bao = p("bao", "Bao Soho", Experience.Restaurant, "Taiwanese", "Soho", 51.5133, -0.1353, ldn = true)
    private val monmouth = p("monmouth", "Monmouth Coffee", Experience.Coffee, "Specialty coffee", "Borough", 51.5054, -0.0912, ldn = true)
    private val prufrock = p("prufrock", "Prufrock Coffee", Experience.Coffee, "Specialty coffee", "Farringdon", 51.5197, -0.1093, ldn = true)
    private val satans = p("satans", "Satan's Whiskers", Experience.Bar, "Cocktails", "Bethnal Green", 51.5296, -0.0565, ldn = true)
    private val termini = p("termini", "Bar Termini", Experience.Bar, "Negronis and coffee", "Soho", 51.5136, -0.1320, ldn = true)
    private val atlasBar = p("atlas-bar", "Atlas", Experience.Bar, "Gin and champagne", "Bugis", 1.2995, 103.8576)
    private val odette = p("odette", "Odette", Experience.Restaurant, "Modern French", "Civic District", 1.2903, 103.8515)
    private val brat = p("brat", "Brat", Experience.Restaurant, "Basque grill", "Shoreditch", 51.5241, -0.0774, ldn = true)

    private fun v(place: PlaceDto, daysAgo: Long, moment: String, r: Verdict, vibes: List<String>, note: String, with: List<String> = emptyList(), order: String = "") =
        VisitDto(
            id = "demo-${place.key}-$daysAgo", clientKey = "demo-${place.key}-$daysAgo", place = place,
            visitDate = Store.isoDay(LocalDate.now().minusDays(daysAgo)), verdict = r.value, moment = moment, vibes = vibes,
            answers = if (order.isEmpty()) emptyMap() else mapOf("order" to order), withNames = with, note = note.ifEmpty { null },
        )

    val visits: List<VisitDto>
        get() = listOf(
            v(cicheti, 2, "Dinner", Verdict.Obsessed, listOf("Date night", "Worth the wait"), "Crab spaghettini was unreal. Sit at the counter next time.", listOf("Priya"), order = "Crab spaghettini"),
            v(atlasBar, 4, "Evening", Verdict.Obsessed, listOf("Cocktails", "Buzzy"), "The room alone is worth it. Martini from the trolley.", listOf("Priya"), order = "Atlas martini"),
            v(atlasCoffee, 6, "Morning", Verdict.GoBack, listOf("Quiet", "Good food"), "Big windows, slow Sunday.", order = "Oat flat white"),
            v(jigger, 8, "Evening", Verdict.GoBack, listOf("Buzzy", "Cocktails"), "Ask for the off-menu sour.", listOf("Arjun", "Mei"), order = "Negroni"),
            v(maxwell, 11, "Lunch", Verdict.GoBack, listOf("Great value"), "Tian Tian queue was 20 minutes. Worth it.", order = "Chicken rice"),
            v(firangi, 13, "Dinner", Verdict.Solid, listOf("With friends", "Great service"), "", listOf("Mum", "Arjun")),
            v(commonMan, 14, "Afternoon", Verdict.Solid, listOf("Good for working", "Buzzy"), "", order = "Oat flat white"),
            v(atlasCoffee, 20, "Morning", Verdict.Obsessed, listOf("Quiet"), "", order = "Oat flat white"),
            v(dishoom, 49, "Breakfast", Verdict.Obsessed, listOf("Worth the wait", "With friends"), "Bacon naan roll. Every single time.", listOf("Arjun"), order = "Bacon naan roll"),
            v(termini, 50, "Late night", Verdict.GoBack, listOf("Cocktails", "Quiet"), "Tiny, loud, perfect negroni.", order = "Negroni"),
            v(monmouth, 51, "Morning", Verdict.GoBack, listOf("Great coffee", "Buzzy"), "", order = "Flat white"),
            v(kiln, 52, "Dinner", Verdict.Obsessed, listOf("Worth the wait", "Hidden gem"), "Clay pot glass noodles. Counter seats only.", listOf("Priya"), order = "Glass noodles"),
            v(bao, 53, "Lunch", Verdict.Meh, listOf("Great value"), "Fine, the queue isn't worth it.", order = "Classic bao"),
        )

    val wants = listOf(odette, burnt, tippling, candlenut, chye, brat, satans, prufrock)

    val lists = listOf(
        SpotList("l1", "Date night", "🕯️", listOf(cicheti, kiln, burnt, candlenut)),
        SpotList("l2", "Fancy-ish", "🥂", listOf(tippling, level33, brat)),
        SpotList("l3", "Cheap and cheerful", "🍜", listOf(maxwell, bao, dishoom)),
        SpotList("l4", "Laptop cafés", "💻", listOf(commonMan, prufrock, atlasCoffee)),
    )

    val me = Me(id = "demo-me", displayName = "Aditya", inviteCode = "ADITYA4821", inviteUrl = "https://example.invalid/invite/ADITYA4821", memberSince = "2026-12-05T00:00:00Z")

    private val priya = Person("f-priya", "Priya", spots = 48, thisMonthSpots = 6)
    private val arjun = Person("f-arjun", "Arjun", spots = 31, thisMonthSpots = 2)
    private val mei = Person("f-mei", "Mei", spots = 77, thisMonthSpots = 9)

    val friends = FriendsResult(friends = listOf(priya, arjun, mei))

    val feed: List<FeedItem>
        get() {
            val now = Instant.now()
            return listOf(
                FeedItem("fv1", mei, candlenut, 5, "The buah keluak fried rice. Go.", now.minusSeconds(7200).toString(), now.minusSeconds(7200).toString()),
                FeedItem("fv2", arjun, level33, 3, "View carries it, beer is fine.", now.minusSeconds(90000).toString(), now.minusSeconds(90000).toString()),
                FeedItem("fv3", priya, tiong, 4, "Kouign-amann still the best in town.", now.minusSeconds(260000).toString(), now.minusSeconds(260000).toString()),
            )
        }

    /** The onboarding's sample city: what "-demo -onboarding" shows on iPhone. */
    val singapore get() = visits.map { it.place }.filter { it.city == "Singapore" }.distinctBy { it.key }
}
