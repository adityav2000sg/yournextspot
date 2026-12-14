import Foundation

/// Demo data for screenshots and App Review (launch with `-demo`). Never synced.
@MainActor
enum Sample {
    static func load(into store: Store) {
        func p(_ id: String, _ name: String, _ e: Experience, _ cuisine: String, _ area: String, _ lat: Double, _ lng: Double, ldn: Bool = false) -> Place {
            Place(id: id, name: name, experience: e, cuisine: cuisine, area: area, lat: lat, lng: lng,
                  city: ldn ? "London" : "Singapore", country: ldn ? "GB" : "SG")
        }
        let cicheti = p("cicheti", "Bar Cicheti", .restaurant, "Italian", "Keong Saik", 1.2797, 103.8420)
        let atlasCoffee = p("atlas-coffee", "Atlas Coffeehouse", .coffee, "Specialty coffee", "Bukit Timah", 1.3270, 103.8070)
        let firangi = p("firangi", "Firangi Superstar", .restaurant, "Indian", "Tanjong Pagar", 1.2785, 103.8440)
        let burnt = p("burnt-ends", "Burnt Ends", .restaurant, "Modern BBQ", "Dempsey", 1.3050, 103.8100)
        let commonMan = p("common-man", "Common Man Coffee Roasters", .coffee, "Specialty coffee", "Robertson Quay", 1.2925, 103.8390)
        let maxwell = p("maxwell", "Maxwell Food Centre", .restaurant, "Hawker", "Chinatown", 1.2803, 103.8448)
        let jigger = p("jigger", "Jigger & Pony", .bar, "Cocktails", "Tanjong Pagar", 1.2770, 103.8430)
        let level33 = p("level33", "Level33", .bar, "Craft brewery", "Marina Bay", 1.2800, 103.8540)
        let tippling = p("tippling", "The Tippling Club", .bar, "Cocktails", "Tanjong Pagar", 1.2790, 103.8415)
        let chye = p("chye-seng", "Chye Seng Huat Hardware", .coffee, "Roastery", "Jalan Besar", 1.3112, 103.8608)
        let candlenut = p("candlenut", "Candlenut", .restaurant, "Peranakan", "Dempsey", 1.3045, 103.8115)
        let tiong = p("tiong-bahru", "Tiong Bahru Bakery", .coffee, "Bakery café", "Tiong Bahru", 1.2846, 103.8300)
        let dishoom = p("dishoom", "Dishoom Shoreditch", .restaurant, "Indian", "Shoreditch", 51.5245, -0.0768, ldn: true)
        let kiln = p("kiln", "Kiln", .restaurant, "Thai", "Soho", 51.5118, -0.1357, ldn: true)
        let bao = p("bao", "Bao Soho", .restaurant, "Taiwanese", "Soho", 51.5133, -0.1353, ldn: true)
        let monmouth = p("monmouth", "Monmouth Coffee", .coffee, "Specialty coffee", "Borough", 51.5054, -0.0912, ldn: true)
        let prufrock = p("prufrock", "Prufrock Coffee", .coffee, "Specialty coffee", "Farringdon", 51.5197, -0.1093, ldn: true)
        let satans = p("satans", "Satan's Whiskers", .bar, "Cocktails", "Bethnal Green", 51.5296, -0.0565, ldn: true)
        let termini = p("termini", "Bar Termini", .bar, "Negronis and coffee", "Soho", 51.5136, -0.1320, ldn: true)
        let atlasBar = p("atlas-bar", "Atlas", .bar, "Gin and champagne", "Bugis", 1.2995, 103.8576)
        let odette = p("odette", "Odette", .restaurant, "Modern French", "Civic District", 1.2903, 103.8515)
        let brat = p("brat", "Brat", .restaurant, "Basque grill", "Shoreditch", 51.5241, -0.0774, ldn: true)

        func v(_ place: Place, _ daysAgo: Int, _ moment: String, _ r: Rating, _ vibes: [String], _ note: String, _ with: [String] = [], order: String = "") -> Visit {
            Visit(id: "demo-\(place.id)-\(daysAgo)", place: place,
                  visitDate: Calendar.current.date(byAdding: .day, value: -daysAgo, to: .now)!, moment: moment, rating: r, rank: nil,
                  vibes: vibes, answers: order.isEmpty ? [:] : ["order": order], note: note, with: with)
        }
        let visits = [
            v(cicheti, 2, "Dinner", .obsessed, ["Date night", "Worth the wait"], "Crab spaghettini was unreal. Sit at the counter next time.", ["Priya"], order: "Crab spaghettini"),
            v(atlasBar, 4, "Evening", .obsessed, ["Cocktails", "Buzzy"], "The room alone is worth it. Martini from the trolley.", ["Priya"], order: "Atlas martini"),
            v(atlasCoffee, 6, "Morning", .goBack, ["Quiet", "Good food"], "Big windows, slow Sunday.", order: "Oat flat white"),
            v(jigger, 8, "Evening", .goBack, ["Buzzy", "Cocktails"], "Ask for the off-menu sour.", ["Arjun", "Mei"], order: "Negroni"),
            v(maxwell, 11, "Lunch", .goBack, ["Great value"], "Tian Tian queue was 20 minutes. Worth it.", order: "Chicken rice"),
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
                v.bill = OutingBill(currency: "S$", total: 186, mode: .percent,
                                    parts: [.init(userId: "me", value: 40), .init(userId: "f-priya", value: 30), .init(userId: "f-arjun", value: 30)])
                v.answers["cost"] = "S$74.40"
                v.answers["costTable"] = "S$186"
                v.answers["dishes"] = OrderItem.encode([OrderItem(name: "Crab spaghettini", star: true), OrderItem(name: "Burrata")])
            }
            // Standout dishes, for "Your best dishes" on Passport.
            if v.id == "demo-kiln-52" { v.answers["dishes"] = OrderItem.encode([OrderItem(name: "Glass noodles", star: true), OrderItem(name: "Sour curry")]) }
            if v.id == "demo-jigger-8" { v.answers["dishes"] = OrderItem.encode([OrderItem(name: "Negroni", qty: 2)]) }
            #if DEBUG
            // -demoPhotos: the photos already on this simulator go on the first demo visit, to try the photo viewer.
            if ProcessInfo.processInfo.arguments.contains("-demoPhotos"), v.id == "demo-cicheti-2" {
                let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Photos")
                v.photoFiles = ((try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasSuffix(".jpg") }.sorted()
                return v
            }
            #endif
            return v
        }
        let friends = [Friend(id: "f-priya", name: "Priya"), Friend(id: "f-arjun", name: "Arjun"), Friend(id: "f-mei", name: "Mei")]
        let feed = [
            FriendVisit(id: "fv1", friend: friends[2], place: candlenut, visitDate: .now.addingTimeInterval(-7200), createdAt: .now.addingTimeInterval(-7200), rating: .obsessed, note: "The buah keluak fried rice. Go."),
            FriendVisit(id: "fv2", friend: friends[1], place: level33, visitDate: .now.addingTimeInterval(-90000), createdAt: .now.addingTimeInterval(-90000), rating: .solid, note: "View carries it, beer is fine."),
            FriendVisit(id: "fv3", friend: friends[0], place: tiong, visitDate: .now.addingTimeInterval(-260000), createdAt: .now.addingTimeInterval(-260000), rating: .goBack, note: "Kouign-amann still the best in town."),
            FriendVisit(id: "fv4", friend: friends[0], place: cicheti, visitDate: .now.addingTimeInterval(-172800), createdAt: .now.addingTimeInterval(-150000), rating: .obsessed, note: "Counter seats, always.", withYou: true),
        ]
        let lists = [
            SpotList(id: "l1", name: "Date night", emoji: "🕯️", places: [cicheti, kiln, burnt, candlenut]),
            SpotList(id: "l2", name: "Fancy-ish", emoji: "🥂", places: [tippling, level33, brat]),
            SpotList(id: "l3", name: "Cheap and cheerful", emoji: "🍜", places: [maxwell, bao, dishoom]),
            SpotList(id: "l4", name: "Laptop cafés", emoji: "💻", places: [commonMan, prufrock, atlasCoffee]),
        ]
        store.seedDemo(visits: visits, wants: [odette, burnt, tippling, candlenut, chye, brat, satans, prufrock], lists: lists, friends: friends, feed: feed,
                       indexes: ["Singapore": CityIndex(restaurant: 9_800, coffee: 2_600, bar: 1_800), "London": CityIndex(restaurant: 15_000, coffee: 4_600, bar: 4_200)])
    }
}
