import Foundation

/// Demo data for screenshots and App Review (launch with `-demo`). Never synced. Singapore's when the phone is set to
/// Singapore or `-city singapore` is passed (the screenshot scripts do), else London, New York and Tokyo.
@MainActor
enum Sample {
    static func load(into store: Store) {
        let d = DemoSpots.self
        let cicheti = d.place("cicheti"), atlasCoffee = d.place("atlas-coffee"), firangi = d.place("firangi")
        let burnt = d.place("burnt-ends"), commonMan = d.place("common-man"), maxwell = d.place("maxwell")
        let jigger = d.place("jigger"), level33 = d.place("level33"), tippling = d.place("tippling")
        let chye = d.place("chye-seng"), candlenut = d.place("candlenut"), tiong = d.place("tiong-bahru")
        let atlasBar = d.place("atlas-bar"), odette = d.place("odette")
        let dishoom = d.place("dishoom"), kiln = d.place("kiln"), bao = d.place("bao"), monmouth = d.place("monmouth")
        let prufrock = d.place("prufrock"), satans = d.place("satans"), termini = d.place("termini"), brat = d.place("brat")
        let sg = d.singapore

        func v(_ place: Place, _ daysAgo: Int, _ moment: String, _ r: Rating, _ vibes: [String], _ note: String, _ with: [String] = [], order: String = "") -> Visit {
            Visit(id: "demo-\(place.id)-\(daysAgo)", place: place,
                  visitDate: Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)!, moment: moment, rating: r, rank: nil,
                  vibes: vibes, answers: order.isEmpty ? [:] : ["order": order], note: note, with: with)
        }
        var visits = [
            v(cicheti, 2, "Dinner", .obsessed, ["Date night", "Worth the wait"], sg ? "Crab spaghettini was unreal. Sit at the counter next time." : "Cacio e pepe was unreal. Sit at the bar next time.", ["Priya"], order: d.mainDish),
            v(atlasBar, 4, "Evening", .obsessed, ["Cocktails", "Buzzy"], sg ? "The room alone is worth it. Martini from the trolley." : "Eight seats. Let him pick the herbs and grind them for you.", ["Priya"], order: sg ? "Atlas martini" : "Gimlet"),
            v(atlasCoffee, 6, "Morning", .goBack, ["Quiet", "Good food"], "Big windows, slow Sunday.", order: "Oat flat white"),
            v(jigger, 8, "Evening", .goBack, ["Buzzy", "Cocktails"], sg ? "Ask for the off-menu sour." : "No menu. Tell them what you like.", ["Arjun", "Mei"], order: sg ? "Negroni" : "Penicillin"),
            v(maxwell, 11, "Lunch", .goBack, ["Great value"], sg ? "Tian Tian queue was 20 minutes. Worth it." : "The queue was 20 minutes. Worth it.", order: sg ? "Chicken rice" : "Pastrami on rye"),
            v(firangi, 13, "Dinner", .solid, ["With friends", "Great service"], "", ["Mum", "Arjun"]),
            v(commonMan, 14, "Afternoon", .solid, ["Good for working", "Buzzy"], "", order: "Oat flat white"),
            v(atlasCoffee, 20, "Morning", .obsessed, ["Quiet"], "", order: "Oat flat white"),
            v(dishoom, 49, "Breakfast", .obsessed, ["Worth the wait", "With friends"], "Bacon naan roll. Every single time.", ["Arjun"], order: "Bacon naan roll"),
            v(termini, 50, "Late night", .goBack, ["Cocktails", "Quiet"], "Tiny, loud, perfect negroni.", order: "Negroni"),
            v(monmouth, 51, "Morning", .goBack, ["Great coffee", "Buzzy"], "", order: "Flat white"),
            v(kiln, 52, "Dinner", .obsessed, ["Worth the wait", "Hidden gem"], "Clay pot glass noodles. Counter seats only.", ["Priya"], order: "Glass noodles"),
            v(bao, 53, "Lunch", .meh, ["Great value"], "Fine, the queue isn't worth it.", order: "Classic bao"),
        ].map { v -> Visit in
            var v = v
            // Bar Cicheti was with Priya and Arjun: a shared visit, split by percentage.
            if v.id == "demo-cicheti-2" {
                v.with = ["Priya", "Arjun"]
                v.withIds = ["f-priya", "f-arjun"]
                v.outingId = "demo-outing"
                v.bill = OutingBill(currency: d.money, total: 186, mode: .percent,
                                    parts: [.init(userId: "me", value: 40), .init(userId: "f-priya", value: 30), .init(userId: "f-arjun", value: 30)])
                v.answers["cost"] = "\(d.money)74.40"
                v.answers["costTable"] = "\(d.money)186"
                v.answers["dishes"] = OrderItem.encode([OrderItem(name: d.mainDish, star: true), OrderItem(name: "Burrata")])
            }
            // Standout dishes, for "Your best dishes" on Passport.
            if v.id == "demo-kiln-52" { v.answers["dishes"] = OrderItem.encode([OrderItem(name: "Glass noodles", star: true), OrderItem(name: "Sour curry")]) }
            if v.id == "demo-jigger-8" { v.answers["dishes"] = OrderItem.encode([OrderItem(name: sg ? "Negroni" : "Penicillin", qty: 2)]) }
            #if DEBUG
            // -costs: every sample visit has a cost, in three currencies, for the Money screen.
            if Launch.has("-costs"), v.answers["cost"] == nil {
                let n = v.id.unicodeScalars.reduce(0) { $0 + Int($1.value) }
                v.answers["cost"] = [d.money, "£", "€"][n % 3] + ["18.50", "124", "1,240", "42.10"][n % 4]
            }
            // -heroPhotos 5: that many made-up photos, on the demo visit to Cicheti, to swipe through on its page.
            if let n = Launch.value("-heroPhotos").flatMap(Int.init), v.id == "demo-cicheti-2" {
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                for i in stride(from: 1, through: n, by: 1) where !Photos.has("hero-\(i).jpg") { try? HeroAlbum.madeUp(i).jpegData(compressionQuality: 0.8)?.write(to: dir.appendingPathComponent("hero-\(i).jpg")) }
                v.photoFiles = stride(from: 1, through: n, by: 1).map { "hero-\($0).jpg" }
                return v
            }
            // -demoPhotos: the photos already on this simulator go on the first demo visit, to try the photo viewer.
            if ProcessInfo.processInfo.arguments.contains("-demoPhotos"), v.id == "demo-cicheti-2" {
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos")
                v.photoFiles = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".jpg") }.sorted()
                return v
            }
            #endif
            return v
        }
        #if DEBUG
        visits += Launch.has("-messy") ? messy { v($0, $1, $2, $3, $4, $5, $6, order: $7) } : []
        #endif
        let friends = [Friend(id: "f-priya", name: "Priya"), Friend(id: "f-arjun", name: "Arjun"), Friend(id: "f-mei", name: "Mei")]
        let feed = [
            FriendVisit(id: "fv1", friend: friends[2], place: candlenut, visitDate: .now.addingTimeInterval(-7200), createdAt: .now.addingTimeInterval(-7200), rating: .obsessed, note: sg ? "The buah keluak fried rice. Go." : "The fried chicken, in a takeaway box. Go.", social: VisitSocial(chilis: 4, chilied: true, comments: 3)),
            FriendVisit(id: "fv2", friend: friends[1], place: level33, visitDate: .now.addingTimeInterval(-90000), createdAt: .now.addingTimeInterval(-90000), rating: .solid, note: sg ? "View carries it, beer is fine." : "View carries it, drinks are fine.", social: VisitSocial(chilis: 1, chilied: false, comments: 0)),
            FriendVisit(id: "fv3", friend: friends[0], place: tiong, visitDate: .now.addingTimeInterval(-260000), createdAt: .now.addingTimeInterval(-260000), rating: .goBack, note: "Kouign-amann still the best in town."),
            FriendVisit(id: "fv4", friend: friends[0], place: cicheti, visitDate: .now.addingTimeInterval(-172800), createdAt: .now.addingTimeInterval(-150000), rating: .obsessed, note: "Counter seats, always.", withYou: true),
        ]
        let lists = [
            SpotList(id: "l1", name: "Date night", emoji: "🕯️", places: [cicheti, kiln, burnt, candlenut],
                     serverId: "demo-l1", shared: true, shareUrl: AppConfig.apiBase.appending(path: "l/demo").absoluteString),
            SpotList(id: "l2", name: "Fancy-ish", emoji: "🥂", places: [tippling, level33, brat],
                     serverId: "demo-l2", role: "owner", collaborators: [friends[1]]),
            // A list Priya owns and you edit with her.
            SpotList(id: Store.editorPrefix + "demo-l5", name: "Birthday dinners", emoji: "🎂", places: [odette, candlenut, burnt],
                     serverId: "demo-l5", role: "editor", owner: friends[0], collaborators: [friends[2]]),
            SpotList(id: "l3", name: "Cheap and cheerful", emoji: "🍜", places: [maxwell, bao, dishoom]),
            SpotList(id: "l4", name: "Laptop cafés", emoji: "💻", places: [commonMan, prufrock, atlasCoffee]),
        ]
        #if DEBUG
        let noFriends = Launch.has("-noFriends")
        // Ten made-up people with a K, to see and test a long row of names (FriendBubbles).
        let more = Launch.has("-manyK") ? ["Kabir Shah", "Kai Tan", "Karim Haddad", "Kate Moore", "Kavya Rao", "Keiko Mori", "Kenji Ito", "Khalid Aziz", "Kim Park", "Kofi Mensah"].map { Friend(id: "f-" + $0, name: $0) } : []
        #else
        let noFriends = false, more: [Friend] = []
        #endif
        #if DEBUG
        // Somebody new and on their own: -dayOne has nothing at all, -dayTwo their first two visits, one of them alone.
        if Launch.has("-dayOne") || Launch.has("-dayTwo") {
            store.seedDemo(visits: Launch.has("-dayTwo") ? visits.filter { ["demo-atlas-bar-4", "demo-atlas-coffee-6"].contains($0.id) } : [], wants: Launch.has("-dayTwo") ? [odette] : [], lists: [], friends: [], feed: [], indexes: [:])
            return
        }
        #endif
        store.seedDemo(visits: visits, wants: [odette, burnt, tippling, candlenut, chye, brat, satans, prufrock], lists: lists, friends: noFriends ? [] : friends + more, feed: noFriends ? [] : feed,
                       indexes: ["Singapore": CityIndex(restaurant: 9_800, coffee: 2_600, bar: 1_800), "London": CityIndex(restaurant: 15_000, coffee: 4_600, bar: 4_200),
                                 "New York": CityIndex(restaurant: 24_000, coffee: 4_000, bar: 5_500), "Tokyo": CityIndex(restaurant: 80_000, coffee: 7_000, bar: 14_000)])
    }

    #if DEBUG
    /// -messy: the visits that trip up a count. A chain at two outlets (level on visits with Atlas Coffeehouse), a Just me visit,
    /// a spot with no city, one that went from Obsessed to Never, and one either side of midnight on New Year's Eve.
    private static func messy(_ v: (Place, Int, String, Rating, [String], String, [String], String) -> Visit) -> [Visit] {
        func p(_ id: String, _ name: String, _ e: Experience, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double, _ city: String, _ country: String) -> Place {
            Place(id: "messy-" + id, name: name, experience: e, cuisine: cuisine, area: area, lat: lat, lng: lng, city: city, country: country)
        }
        var secret = v(p("secret", "Just Me Bar", .bar, "Cocktail bar", "Hidden Lane", 1.3010, 103.8600, "Singapore", "SG"), 9, "Late night", .obsessed, ["Quiet"], "Nobody knows.", ["Mei"], "Secret sour")
        secret.justMe = true
        let turned = p("turned", "Turncoat", .restaurant, "Thai", "Joo Chiat", 1.3130, 103.9010, "Singapore", "SG")
        let eve = p("eve", "Countdown", .restaurant, "Korean", "Marina Bay", 1.2830, 103.8600, "Singapore", "SG")
        func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int) -> Date { Calendar.current.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: 30))! }
        func when(_ d: Date, _ r: Rating, _ id: String) -> Visit {
            Visit(id: id, place: eve, visitDate: d, moment: "Late night", rating: r, vibes: [], answers: [:], note: "", with: [])
        }
        return [
            v(p("chain-a", "Ember Coffee (Raffles Place)", .coffee, "Specialty coffee", "Raffles Place", 1.2840, 103.8510, "Singapore", "SG"), 5, "Morning", .solid, [], "", [], ""),
            v(p("chain-b", "Ember Coffee - Joo Chiat", .coffee, "Specialty coffee", "Joo Chiat", 1.3125, 103.9015, "Singapore", "SG"), 16, "Morning", .goBack, [], "", [], ""),
            secret,
            v(p("nowhere", "Beach Shack", .restaurant, "Seafood", "", 3.2000, 73.2200, "", ""), 25, "Lunch", .goBack, [], "", [], ""),
            v(turned, 30, "Dinner", .obsessed, [], "", [], ""), v(turned, 3, "Dinner", .never, [], "", [], ""),
            when(at(2025, 12, 31, 23), .solid, "messy-eve-1"), when(at(2026, 1, 1, 0), .goBack, "messy-eve-2"),
        ]
    }
    #endif
}

/// The spots demo mode shows, wherever it shows them: Sample, shared visits, onboarding.
/// The ids are the same in both sets, so the demo's links between them (a shared visit, a friend's post) hold.
/// `-longNames` (test builds): every demo spot and suggestion gets a long real-world name, to see that none is cut short.
enum LongNames {
    private static let names = ["The Restaurant at Meadowood", "Arabian Tea House Restaurant & Cafe Al Fahidi", "Restaurant Gordon Ramsay at The Savoy",
                                "Konditorei Schwarzwaldstube", "Confeitaria Nacional da Praça da Figueira"]
    static func stretch(_ name: String, _ id: String) -> String {
        #if DEBUG
        if Launch.has("-longNames") { return names[id.unicodeScalars.reduce(0) { $0 + Int($1.value) } % names.count] }
        #endif
        return name
    }
}

enum DemoSpots {
    /// Singapore's demo: the phone's region is Singapore, or `-city singapore` asked for it.
    static let singapore: Bool = {
        if let c = Launch.value("-city") { return c.lowercased() == "singapore" }
        return Locale.current.region?.identifier == "SG"
    }()

    /// The city demo Home opens on.
    static var homeCity: String {
        if singapore { return "Singapore" }
        switch Locale.current.region?.identifier {
        case "GB": return "London"
        case "JP": return "Tokyo"
        default: return "New York"
        }
    }
    /// The currency the demo's shared bill and receipt are in.
    static var money: String { singapore ? "S$" : "$" }
    /// What was ordered at the shared dinner.
    static var mainDish: String { singapore ? "Crab spaghettini" : "Cacio e pepe" }

    static func place(_ id: String) -> Place { all[id] ?? all["kiln"]! }

    private static let all: [String: Place] = {
        func p(_ id: String, _ name: String, _ e: Experience, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double,
               _ city: String, _ country: String) -> (String, Place) {
            (id, Place(id: id, name: LongNames.stretch(name, id), experience: e, cuisine: cuisine, area: area, lat: lat, lng: lng, city: city, country: country))
        }
        let london = [
            p("dishoom", "Dishoom Shoreditch", .restaurant, "Indian", "Shoreditch", 51.5245, -0.0768, "London", "GB"),
            p("kiln", "Kiln", .restaurant, "Thai", "Soho", 51.5118, -0.1357, "London", "GB"),
            p("bao", "Bao Soho", .restaurant, "Taiwanese", "Soho", 51.5133, -0.1353, "London", "GB"),
            p("monmouth", "Monmouth Coffee", .coffee, "Specialty coffee", "Borough", 51.5054, -0.0912, "London", "GB"),
            p("prufrock", "Prufrock Coffee", .coffee, "Specialty coffee", "Farringdon", 51.5197, -0.1093, "London", "GB"),
            p("satans", "Satan's Whiskers", .bar, "Cocktails", "Bethnal Green", 51.5296, -0.0565, "London", "GB"),
            p("termini", "Bar Termini", .bar, "Negronis and coffee", "Soho", 51.5136, -0.1320, "London", "GB"),
            p("brat", "Brat", .restaurant, "Basque grill", "Shoreditch", 51.5241, -0.0774, "London", "GB"),
        ]
        let rest = singapore ? [
            p("cicheti", "Bar Cicheti", .restaurant, "Italian", "Keong Saik", 1.2797, 103.8420, "Singapore", "SG"),
            p("atlas-coffee", "Atlas Coffeehouse", .coffee, "Specialty coffee", "Bukit Timah", 1.3270, 103.8070, "Singapore", "SG"),
            p("firangi", "Firangi Superstar", .restaurant, "Indian", "Tanjong Pagar", 1.2785, 103.8440, "Singapore", "SG"),
            p("burnt-ends", "Burnt Ends", .restaurant, "Modern BBQ", "Dempsey", 1.3050, 103.8100, "Singapore", "SG"),
            p("common-man", "Common Man Coffee Roasters", .coffee, "Specialty coffee", "Robertson Quay", 1.2925, 103.8390, "Singapore", "SG"),
            p("maxwell", "Maxwell Food Centre", .restaurant, "Hawker", "Chinatown", 1.2803, 103.8448, "Singapore", "SG"),
            p("jigger", "Jigger & Pony", .bar, "Cocktails", "Tanjong Pagar", 1.2770, 103.8430, "Singapore", "SG"),
            p("level33", "Level33", .bar, "Craft brewery", "Marina Bay", 1.2800, 103.8540, "Singapore", "SG"),
            p("tippling", "The Tippling Club", .bar, "Cocktails", "Tanjong Pagar", 1.2790, 103.8415, "Singapore", "SG"),
            p("chye-seng", "Chye Seng Huat Hardware", .coffee, "Roastery", "Jalan Besar", 1.3112, 103.8608, "Singapore", "SG"),
            p("candlenut", "Candlenut", .restaurant, "Peranakan", "Dempsey", 1.3045, 103.8115, "Singapore", "SG"),
            p("tiong-bahru", "Tiong Bahru Bakery", .coffee, "Bakery café", "Tiong Bahru", 1.2846, 103.8300, "Singapore", "SG"),
            p("atlas-bar", "Atlas", .bar, "Gin and champagne", "Bugis", 1.2995, 103.8576, "Singapore", "SG"),
            p("odette", "Odette", .restaurant, "Modern French", "Civic District", 1.2903, 103.8515, "Singapore", "SG"),
            p("find-one", "Cloudstreet", .restaurant, "Modern", "Telok Ayer", 1.2811, 103.8470, "Singapore", "SG"),
            p("find-two", "Apartment Coffee", .coffee, "Specialty coffee", "Lavender", 1.3090, 103.8590, "Singapore", "SG"),
        ] : [
            p("cicheti", "Via Carota", .restaurant, "Italian", "West Village", 40.7333, -74.0036, "New York", "US"),
            p("atlas-coffee", "Koffee Mameya", .coffee, "Specialty coffee", "Omotesando", 35.6672, 139.7093, "Tokyo", "JP"),
            p("firangi", "Semma", .restaurant, "South Indian", "West Village", 40.7340, -74.0003, "New York", "US"),
            p("burnt-ends", "Peter Luger", .restaurant, "Steakhouse", "Williamsburg", 40.7099, -73.9623, "New York", "US"),
            p("common-man", "Fuglen Tokyo", .coffee, "Specialty coffee", "Tomigaya", 35.6656, 139.6929, "Tokyo", "JP"),
            p("maxwell", "Katz's Delicatessen", .restaurant, "Deli", "Lower East Side", 40.7223, -73.9874, "New York", "US"),
            p("jigger", "Attaboy", .bar, "Cocktails", "Lower East Side", 40.7194, -73.9910, "New York", "US"),
            p("level33", "New York Bar", .bar, "Cocktails and jazz", "Shinjuku", 35.6856, 139.6907, "Tokyo", "JP"),
            p("tippling", "Death & Co", .bar, "Cocktails", "East Village", 40.7259, -73.9843, "New York", "US"),
            p("chye-seng", "Devoción", .coffee, "Roastery", "Williamsburg", 40.7163, -73.9645, "New York", "US"),
            p("candlenut", "Den", .restaurant, "Modern Japanese", "Jingumae", 35.6731, 139.7125, "Tokyo", "JP"),
            p("tiong-bahru", "Dominique Ansel Bakery", .coffee, "Bakery café", "SoHo", 40.7251, -74.0030, "New York", "US"),
            p("atlas-bar", "Bar Benfiddich", .bar, "Cocktails", "Nishi-Shinjuku", 35.6905, 139.6961, "Tokyo", "JP"),
            p("odette", "Le Bernardin", .restaurant, "French seafood", "Midtown", 40.7615, -73.9818, "New York", "US"),
            p("find-one", "The Four Horsemen", .restaurant, "Wine bar", "Williamsburg", 40.7130, -73.9574, "New York", "US"),
            p("find-two", "Sey Coffee", .coffee, "Specialty coffee", "Bushwick", 40.7053, -73.9324, "New York", "US"),
        ]
        return Dictionary(uniqueKeysWithValues: london + rest)
    }()
}
