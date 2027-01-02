package com.adityavaidya.chili.core

import java.time.Instant
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.Locale

/** Demo data for screenshots and store review (launched with `--ez demo true`). Never synced. Singapore's when the phone is set to Singapore, else London, New York and Tokyo (Sample.swift). */
object Sample {
    fun load() {
        val d = DemoSpots; val sg = d.singapore
        fun p(id: String) = d.place(id)
        fun v(place: String, daysAgo: Int, moment: String, r: Rating, vibes: List<String>, note: String, with: List<String> = emptyList(), order: String = ""): Visit {
            val at = p(place)
            return Visit.make("demo-$place-$daysAgo", at, ZonedDateTime.now(ZoneId.systemDefault()).minusDays(daysAgo.toLong()).toInstant(), moment, r, null, vibes, if (order.isEmpty()) emptyMap() else mapOf("order" to order), note, with)
        }
        val visits = listOf(
            v("cicheti", 2, "Dinner", Rating.Obsessed, listOf("Date night", "Worth the wait"), if (sg) "Crab spaghettini was unreal. Sit at the counter next time." else "Cacio e pepe was unreal. Sit at the bar next time.", listOf("Priya"), d.mainDish),
            v("atlas-bar", 4, "Evening", Rating.Obsessed, listOf("Cocktails", "Buzzy"), if (sg) "The room alone is worth it. Martini from the trolley." else "Eight seats. Let him pick the herbs and grind them for you.", listOf("Priya"), if (sg) "Atlas martini" else "Gimlet"),
            v("atlas-coffee", 6, "Morning", Rating.GoBack, listOf("Quiet", "Good food"), "Big windows, slow Sunday.", order = "Oat flat white"),
            v("jigger", 8, "Evening", Rating.GoBack, listOf("Buzzy", "Cocktails"), if (sg) "Ask for the off-menu sour." else "No menu. Tell them what you like.", listOf("Arjun", "Mei"), if (sg) "Negroni" else "Penicillin"),
            v("maxwell", 11, "Lunch", Rating.GoBack, listOf("Great value"), if (sg) "Tian Tian queue was 20 minutes. Worth it." else "The queue was 20 minutes. Worth it.", order = if (sg) "Chicken rice" else "Pastrami on rye"),
            v("firangi", 13, "Dinner", Rating.Solid, listOf("With friends", "Great service"), "", listOf("Mum", "Arjun")),
            v("common-man", 14, "Afternoon", Rating.Solid, listOf("Good for working", "Buzzy"), "", order = "Oat flat white"),
            v("atlas-coffee", 20, "Morning", Rating.Obsessed, listOf("Quiet"), "", order = "Oat flat white"),
            v("dishoom", 49, "Breakfast", Rating.Obsessed, listOf("Worth the wait", "With friends"), "Bacon naan roll. Every single time.", listOf("Arjun"), "Bacon naan roll"),
            v("termini", 50, "Late night", Rating.GoBack, listOf("Cocktails", "Quiet"), "Tiny, loud, perfect negroni.", order = "Negroni"),
            v("monmouth", 51, "Morning", Rating.GoBack, listOf("Great coffee", "Buzzy"), "", order = "Flat white"),
            v("kiln", 52, "Dinner", Rating.Obsessed, listOf("Worth the wait", "Hidden gem"), "Clay pot glass noodles. Counter seats only.", listOf("Priya"), "Glass noodles"),
            v("bao", 53, "Lunch", Rating.Meh, listOf("Great value"), "Fine, the queue isn't worth it.", order = "Classic bao"),
        ).map { x -> when (x.id) {
            // The first dinner was with Priya and Arjun: a shared visit, split by percentage.
            "demo-cicheti-2" -> x.copy(with = listOf("Priya", "Arjun"), withIds = listOf("f-priya", "f-arjun"), outingId = "demo-outing",
                bill = OutingBill(d.money, 186.0, OutingBill.Mode.Percent, listOf(OutingBill.Part("me", value = 40.0), OutingBill.Part("f-priya", value = 30.0), OutingBill.Part("f-arjun", value = 30.0))),
                answers = x.answers + mapOf("cost" to d.money + "74.40", "costTable" to d.money + "186", "dishes" to OrderItem.encode(listOf(OrderItem(d.mainDish, star = true), OrderItem("Burrata")))!!))
            // Standout dishes, for "Your best dishes" on Passport.
            "demo-kiln-52" -> x.copy(answers = x.answers + ("dishes" to OrderItem.encode(listOf(OrderItem("Glass noodles", star = true), OrderItem("Sour curry")))!!))
            "demo-jigger-8" -> x.copy(answers = x.answers + ("dishes" to OrderItem.encode(listOf(OrderItem(if (sg) "Negroni" else "Penicillin", 2)))!!))
            else -> x
        } }
        val priya = Friend("f-priya", "Priya"); val arjun = Friend("f-arjun", "Arjun"); val mei = Friend("f-mei", "Mei")
        fun f(id: String, who: Friend, at: String, ago: Long, r: Rating, note: String, social: VisitSocial? = null, made: Long = ago, withYou: Boolean? = null) =
            FriendVisit(id, who, p(at), Instant.now().minusSeconds(ago), Instant.now().minusSeconds(made), r, note, withYou = withYou, social = social)
        val feed = listOf(
            f("fv1", mei, "candlenut", 7_200, Rating.Obsessed, if (sg) "The buah keluak fried rice. Go." else "The fried chicken, in a takeaway box. Go.", VisitSocial(4, true, 3)),
            f("fv2", arjun, "level33", 90_000, Rating.Solid, if (sg) "View carries it, beer is fine." else "View carries it, drinks are fine.", VisitSocial(1, false, 0)),
            f("fv3", priya, "tiong-bahru", 260_000, Rating.GoBack, "Kouign-amann still the best in town."),
            f("fv4", priya, "cicheti", 172_800, Rating.Obsessed, "Counter seats, always.", made = 150_000, withYou = true))
        fun ps(vararg id: String) = id.map { p(it) }
        val lists = listOf(
            SpotList(id = "l1", name = "Date night", emoji = "🕯️", places = ps("cicheti", "kiln", "burnt-ends", "candlenut"), serverId = "demo-l1", shared = true, shareUrl = AppConfig.apiBase + "/l/demo"),
            SpotList(id = "l2", name = "Fancy-ish", emoji = "🥂", places = ps("tippling", "level33", "brat"), serverId = "demo-l2", role = "owner", collaborators = listOf(arjun)),
            // A list Priya owns and you edit with her.
            SpotList(id = Store.EDITOR_PREFIX + "demo-l5", name = "Birthday dinners", emoji = "🎂", places = ps("odette", "candlenut", "burnt-ends"), serverId = "demo-l5", role = "editor", owner = priya, collaborators = listOf(mei)),
            SpotList(id = "l3", name = "Cheap and cheerful", emoji = "🍜", places = ps("maxwell", "bao", "dishoom")),
            SpotList(id = "l4", name = "Laptop cafés", emoji = "💻", places = ps("common-man", "prufrock", "atlas-coffee")))
        Store.seedDemo(visits, ps("odette", "burnt-ends", "tippling", "candlenut", "chye-seng", "brat", "satans", "prufrock"), lists, listOf(priya, arjun, mei), feed,
            mapOf("Singapore" to CityIndex(restaurant = 9_800, coffee = 2_600, bar = 1_800), "London" to CityIndex(restaurant = 15_000, coffee = 4_600, bar = 4_200),
                "New York" to CityIndex(restaurant = 24_000, coffee = 4_000, bar = 5_500), "Tokyo" to CityIndex(restaurant = 80_000, coffee = 7_000, bar = 14_000)), d.homeCity)
    }
}

/** The spots demo mode shows, wherever it shows them. The ids are the same in both sets, so the demo's links between them hold. */
object DemoSpots {
    val singapore: Boolean by lazy { Locale.getDefault().country == "SG" }
    /** The city demo Home opens on. */
    val homeCity: String get() = if (singapore) "Singapore" else when (Locale.getDefault().country) { "GB" -> "London"; "JP" -> "Tokyo"; else -> "New York" }
    /** The currency the demo's shared bill and receipt are in. */
    val money: String get() = if (singapore) "S$" else "$"
    /** What was ordered at the shared dinner. */
    val mainDish: String get() = if (singapore) "Crab spaghettini" else "Cacio e pepe"
    fun place(id: String): Place = all[id] ?: all.getValue("kiln")

    private fun p(id: String, name: String, e: Experience, cuisine: String, area: String, lat: Double, lng: Double, city: String, country: String) =
        id to Place(id = id, name = name, experience = e, cuisine = cuisine, area = area, lat = lat, lng = lng, city = city, country = country)
    private val all: Map<String, Place> by lazy {
        val london = listOf(
            p("dishoom", "Dishoom Shoreditch", Experience.Restaurant, "Indian", "Shoreditch", 51.5245, -0.0768, "London", "GB"),
            p("kiln", "Kiln", Experience.Restaurant, "Thai", "Soho", 51.5118, -0.1357, "London", "GB"),
            p("bao", "Bao Soho", Experience.Restaurant, "Taiwanese", "Soho", 51.5133, -0.1353, "London", "GB"),
            p("monmouth", "Monmouth Coffee", Experience.Coffee, "Specialty coffee", "Borough", 51.5054, -0.0912, "London", "GB"),
            p("prufrock", "Prufrock Coffee", Experience.Coffee, "Specialty coffee", "Farringdon", 51.5197, -0.1093, "London", "GB"),
            p("satans", "Satan's Whiskers", Experience.Bar, "Cocktails", "Bethnal Green", 51.5296, -0.0565, "London", "GB"),
            p("termini", "Bar Termini", Experience.Bar, "Negronis and coffee", "Soho", 51.5136, -0.132, "London", "GB"),
            p("brat", "Brat", Experience.Restaurant, "Basque grill", "Shoreditch", 51.5241, -0.0774, "London", "GB"),
        )
        val rest = if (singapore) listOf(
            p("cicheti", "Bar Cicheti", Experience.Restaurant, "Italian", "Keong Saik", 1.2797, 103.842, "Singapore", "SG"),
            p("atlas-coffee", "Atlas Coffeehouse", Experience.Coffee, "Specialty coffee", "Bukit Timah", 1.327, 103.807, "Singapore", "SG"),
            p("firangi", "Firangi Superstar", Experience.Restaurant, "Indian", "Tanjong Pagar", 1.2785, 103.844, "Singapore", "SG"),
            p("burnt-ends", "Burnt Ends", Experience.Restaurant, "Modern BBQ", "Dempsey", 1.305, 103.81, "Singapore", "SG"),
            p("common-man", "Common Man Coffee Roasters", Experience.Coffee, "Specialty coffee", "Robertson Quay", 1.2925, 103.839, "Singapore", "SG"),
            p("maxwell", "Maxwell Food Centre", Experience.Restaurant, "Hawker", "Chinatown", 1.2803, 103.8448, "Singapore", "SG"),
            p("jigger", "Jigger & Pony", Experience.Bar, "Cocktails", "Tanjong Pagar", 1.277, 103.843, "Singapore", "SG"),
            p("level33", "Level33", Experience.Bar, "Craft brewery", "Marina Bay", 1.28, 103.854, "Singapore", "SG"),
            p("tippling", "The Tippling Club", Experience.Bar, "Cocktails", "Tanjong Pagar", 1.279, 103.8415, "Singapore", "SG"),
            p("chye-seng", "Chye Seng Huat Hardware", Experience.Coffee, "Roastery", "Jalan Besar", 1.3112, 103.8608, "Singapore", "SG"),
            p("candlenut", "Candlenut", Experience.Restaurant, "Peranakan", "Dempsey", 1.3045, 103.8115, "Singapore", "SG"),
            p("tiong-bahru", "Tiong Bahru Bakery", Experience.Coffee, "Bakery café", "Tiong Bahru", 1.2846, 103.83, "Singapore", "SG"),
            p("atlas-bar", "Atlas", Experience.Bar, "Gin and champagne", "Bugis", 1.2995, 103.8576, "Singapore", "SG"),
            p("odette", "Odette", Experience.Restaurant, "Modern French", "Civic District", 1.2903, 103.8515, "Singapore", "SG"),
            p("find-one", "Cloudstreet", Experience.Restaurant, "Modern", "Telok Ayer", 1.2811, 103.847, "Singapore", "SG"),
            p("find-two", "Apartment Coffee", Experience.Coffee, "Specialty coffee", "Lavender", 1.309, 103.859, "Singapore", "SG"),
        ) else listOf(
            p("cicheti", "Via Carota", Experience.Restaurant, "Italian", "West Village", 40.7333, -74.0036, "New York", "US"),
            p("atlas-coffee", "Koffee Mameya", Experience.Coffee, "Specialty coffee", "Omotesando", 35.6672, 139.7093, "Tokyo", "JP"),
            p("firangi", "Semma", Experience.Restaurant, "South Indian", "West Village", 40.734, -74.0003, "New York", "US"),
            p("burnt-ends", "Peter Luger", Experience.Restaurant, "Steakhouse", "Williamsburg", 40.7099, -73.9623, "New York", "US"),
            p("common-man", "Fuglen Tokyo", Experience.Coffee, "Specialty coffee", "Tomigaya", 35.6656, 139.6929, "Tokyo", "JP"),
            p("maxwell", "Katz's Delicatessen", Experience.Restaurant, "Deli", "Lower East Side", 40.7223, -73.9874, "New York", "US"),
            p("jigger", "Attaboy", Experience.Bar, "Cocktails", "Lower East Side", 40.7194, -73.991, "New York", "US"),
            p("level33", "New York Bar", Experience.Bar, "Cocktails and jazz", "Shinjuku", 35.6856, 139.6907, "Tokyo", "JP"),
            p("tippling", "Death & Co", Experience.Bar, "Cocktails", "East Village", 40.7259, -73.9843, "New York", "US"),
            p("chye-seng", "Devoción", Experience.Coffee, "Roastery", "Williamsburg", 40.7163, -73.9645, "New York", "US"),
            p("candlenut", "Den", Experience.Restaurant, "Modern Japanese", "Jingumae", 35.6731, 139.7125, "Tokyo", "JP"),
            p("tiong-bahru", "Dominique Ansel Bakery", Experience.Coffee, "Bakery café", "SoHo", 40.7251, -74.003, "New York", "US"),
            p("atlas-bar", "Bar Benfiddich", Experience.Bar, "Cocktails", "Nishi-Shinjuku", 35.6905, 139.6961, "Tokyo", "JP"),
            p("odette", "Le Bernardin", Experience.Restaurant, "French seafood", "Midtown", 40.7615, -73.9818, "New York", "US"),
            p("find-one", "The Four Horsemen", Experience.Restaurant, "Wine bar", "Williamsburg", 40.713, -73.9574, "New York", "US"),
            p("find-two", "Sey Coffee", Experience.Coffee, "Specialty coffee", "Bushwick", 40.7053, -73.9324, "New York", "US"),
        )
        (london + rest).toMap()
    }
}
