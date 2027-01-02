import XCTest

/// The spot's page and its menu: on the page, in full, picked from while logging, and when there isn't one. Runs on the
/// demo, whose one menu is made up; nothing reaches a restaurant's website.
final class MenuUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(_ args: [String], place: String = "cicheti") {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-place", place] + args
            + (ProcessInfo.processInfo.environment["CHILI_ARGS"] ?? "").split(separator: " ").map(String.init)
        app.launch()
    }

    /// TEST_RUNNER_LOG_OUT=/some/folder keeps a picture of every step.
    private func shot(_ name: String) {
        guard let out = ProcessInfo.processInfo.environment["LOG_OUT"] else { return }
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: out).appendingPathComponent(name + ".png"))
    }

    private func has(_ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }
    /// A third of a screen, held at the end so it doesn't run on past what we're looking for.
    private func down() {
        let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7)), to = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.38))
        from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .default, thenHoldForDuration: 0.3)
    }
    /// Scrolls until it's on screen, clear of the button at the bottom.
    private func find(_ e: XCUIElement, _ name: String, line: UInt = #line) {
        for _ in 0..<24 where !(e.exists && e.frame.maxY < app.frame.height - 130 && e.frame.minY > 90) { down() }
        XCTAssertTrue(e.exists, "\(name) isn't on the page", line: line)
    }
    /// Nothing runs off the side of the screen.
    private func fits(line: UInt = #line) {
        let w = app.frame.width
        for t in app.staticTexts.allElementsBoundByIndex.prefix(60) where t.exists {
            let f = t.frame
            guard f.minY > 0, f.maxY < app.frame.height, f.width > 0 else { continue }
            XCTAssertTrue(f.width <= w + 1, "Too wide: \(t.label)", line: line)
        }
    }

    /// The top picture: your photos, then the spot's own with whose it is. The name stays where it is.
    func testSwipeThroughYourPhotos() {
        launch(["-heroPhotos", "3", "-heroTheirs"])
        let photos = app.descendants(matching: .any)["spot-photos"].firstMatch, names = app.staticTexts.matching(identifier: "Bar Cicheti")
        XCTAssertTrue(photos.waitForExistence(timeout: 15)); XCTAssertTrue(names.firstMatch.waitForExistence(timeout: 5))
        // The bar at the top carries the name too, unseen until you scroll: the one on the picture is the lower one.
        let all = names.allElementsBoundByIndex, name = all.max { $0.frame.minY < $1.frame.minY }!
        print("NAMES", all.map(\.frame), "of", app.frame)
        XCTAssertGreaterThan(name.frame.minY, 150)
        XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 1 of 4", timeout: 5), photos.label); shot("p1")
        let was = name.frame
        func swipe(_ from: CGFloat, _ to: CGFloat, y: CGFloat = 0.2) {
            app.coordinate(withNormalizedOffset: CGVector(dx: from, dy: y)).press(forDuration: 0.03, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: to, dy: y)), withVelocity: .fast, thenHoldForDuration: 0)
        }
        XCTAssertFalse(has("Photo from").exists, "The spot's credit is under your own photo")
        swipe(0.8, 0.2); XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 2 of 4", timeout: 5), photos.label)
        // A swipe that starts on the name works too.
        let y = name.frame.midY / app.frame.height
        swipe(0.6, 0.1, y: y); XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 3 of 4", timeout: 5), photos.label); shot("p3")
        XCTAssertFalse(has("Photo from").exists)
        swipe(0.8, 0.2); XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 4 of 4", timeout: 5), photos.label)
        XCTAssertTrue(has("Photo from example.com").waitForExistence(timeout: 5), "The spot's photo doesn't say whose it is"); shot("p4-theirs")
        XCTAssertEqual(name.frame.minX, was.minX, accuracy: 1); XCTAssertEqual(name.frame.width, was.width, accuracy: 1); XCTAssertEqual(name.frame.maxY, was.maxY, accuracy: 1)
        swipe(0.2, 0.8); XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 3 of 4", timeout: 5), photos.label)
        XCTAssertTrue(app.buttons["Directions"].exists, "A swipe back through the photos left the page")
    }

    /// Pulled down past the top, nothing on the page grows or moves, on a photo and on a map: the screen while the finger is
    /// still down is the screen before.
    func testPullingDownMovesNothing() {
        for (n, args) in [("photo", ["-heroPhotos", "2"]), ("map", ["-streetSeen"])] {
            launch(args)
            XCTAssertTrue(app.staticTexts["Bar Cicheti"].firstMatch.waitForExistence(timeout: 15)); XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 10))
            if n == "map" { _ = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Street drawn'")).firstMatch.waitForExistence(timeout: 20) }
            sleep(3); shot("pull-\(n)-rest")
            let rest = Self.picture()
            var held: [UInt8] = []
            let taken = expectation(description: "a picture while it's held")
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { held = Self.picture(); self.shot("pull-\(n)-held"); taken.fulfill() }
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)), withVelocity: .fast, thenHoldForDuration: 5)
            wait(for: [taken], timeout: 10)
            XCTAssertEqual(rest.count, held.count)
            let off = zip(rest, held).filter { abs(Int($0) - Int($1)) > 24 }.count
            XCTAssertLessThan(Double(off) / Double(max(1, rest.count)), 0.01, "The page moved or grew while pulled down: \(n)")
        }
    }
    /// The screen in small greys, without the clock's row and the scroll bar at the side.
    private static func picture() -> [UInt8] {
        guard let i = XCUIScreen.main.screenshot().image.cgImage else { return [] }
        let w = 100, h = 200
        var px = [UInt8](repeating: 0, count: w * h)
        px.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?
                .draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        return (14..<h).flatMap { y in px[(y * w)..<(y * w + 94)] }
    }

    /// Out of a row or a tile: a pull down from the top moves nothing and never closes the page. Back and the edge swipe do.
    func testAPullFromTheTopStays() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-dayTwo", "-hitlist"]
        app.launch()
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Odette'")).firstMatch, page = app.buttons["Directions"]
        func pull(_ v: XCUIGestureVelocity, _ hold: Double = 0) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85)), withVelocity: v, thenHoldForDuration: hold)
        }
        XCTAssertTrue(row.waitForExistence(timeout: 25)); row.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 15)); sleep(3); shot("stays-open")
        let at = page.frame
        for (n, v) in [("slow", XCUIGestureVelocity.slow), ("usual", .default), ("fast", .fast), ("again", .fast)] {
            pull(v); shot("stays-\(n)")
            XCTAssertTrue(page.isHittable, "A \(n) pull closed the page"); XCTAssertEqual(page.frame.minY, at.minY, accuracy: 1, "It moved")
        }
        let rest = Self.picture()
        var held: [UInt8] = []
        let taken = expectation(description: "a picture while it's held")
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { held = Self.picture(); self.shot("stays-held"); taken.fulfill() }
        pull(.fast, 5); wait(for: [taken], timeout: 10)
        let off = zip(rest, held).filter { abs(Int($0) - Int($1)) > 24 }.count
        XCTAssertLessThan(Double(off) / Double(max(1, rest.count)), 0.01, "The page moved, or a band came over the picture")
        app.buttons["Back"].firstMatch.tap(); XCTAssertTrue(page.waitForNonExistence(timeout: 5)); XCTAssertTrue(row.isHittable)
        row.tap(); XCTAssertTrue(page.waitForExistence(timeout: 15)); sleep(2)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(page.waitForNonExistence(timeout: 5), "The swipe from the edge didn't close it")
    }

    /// Open now keeps the spots whose hours we don't have, apart; Nearest first changes only itself.
    func testOpenNowHidesNoSpotWithoutHours() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-hitlist"]
        app.launch()
        let open = app.buttons["Open now"], near = app.buttons["Nearest first"]
        XCTAssertTrue(open.waitForExistence(timeout: 25)); XCTAssertFalse(app.buttons["Where now?"].exists)
        near.tap(); XCTAssertTrue(near.isSelected); XCTAssertFalse(open.isSelected, "Nearest first turned Open now on")
        open.tap(); sleep(8); shot("hitlist-open")
        XCTAssertTrue(open.isSelected && near.isSelected)
        near.tap(); XCTAssertTrue(open.isSelected && !near.isSelected, "Nearest first turned Open now off")
    }

    /// Only to look at: the page's order of sizes, on a spot you've been to and one you haven't, with a photo and without.
    func testLookAtTheOrderOfSizes() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["LOG_OUT"] == nil, "Nothing to keep the pictures in")
        for (n, args, place) in [("been", ["-appearance", "1"], "cicheti"), ("been-photo", ["-appearance", "1", "-heroPhotos", "2"], "cicheti"), ("new", ["-appearance", "1"], "odette"), ("been-dark", ["-appearance", "2"], "cicheti")] {
            launch(args, place: place)
            XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15)); sleep(8); shot("order-\(n)"); fits()
            for i in 1...3 { down(); down(); shot("order-\(n)-\(i)") }
        }
    }

    /// No photo: the map of its street, light and dark, with the pin in sight. Without a signal the same page, and the name
    /// is where it is once a photo comes.
    func testTheStreetWithoutAPhoto() {
        var foot: CGFloat = 0
        // The app has its own light and dark, whatever the phone says.
        for (n, args) in [("light", ["-appearance", "1"]), ("dark", ["-appearance", "2"]), ("nosignal", ["-appearance", "2", "-noStreet"])] {
            launch(args + ["-streetSeen"])
            let street = app.staticTexts["street"].firstMatch
            XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15)); XCTAssertTrue(street.waitForExistence(timeout: 10), "No street at the top")
            if n == "nosignal" { sleep(3); XCTAssertEqual(street.label, "Street waiting") } else {
                let done = expectation(for: NSPredicate(format: "label BEGINSWITH 'Street drawn'"), evaluatedWith: street)
                XCTAssertEqual(XCTWaiter.wait(for: [done], timeout: 60), .completed, "Apple's map never came")
                print("STREET", n, street.label)
                let v = street.label.split(separator: " ").compactMap { Double($0) }
                XCTAssertEqual(v.count, 4)
                XCTAssertEqual(v[0], v[2] / 2, accuracy: v[2] * 0.2, "The pin is off to a side"); XCTAssertGreaterThan(v[1], (v[3] + 100) / 2 - 8, "The pin is up by the buttons"); XCTAssertLessThan(v[1], v[3] - 16)
            }
            sleep(1); shot("street-\(n)"); fits()
            let name = app.staticTexts.matching(identifier: "Bar Cicheti").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }!
            if foot == 0 { foot = name.frame.maxY } else { XCTAssertEqual(name.frame.maxY, foot, accuracy: 1) }
            print("NAME", n, name.frame, "of", app.frame)
            // Scrolled a little: Add photo is gone before it slides under the round buttons.
            let add = app.buttons["Add photo"], share = app.buttons["Share"].firstMatch
            XCTAssertTrue(add.isHittable, "No way to add a photo")
            for k in 0..<6 where add.exists && add.isHittable {
                XCTAssertGreaterThan(add.frame.minY, share.frame.maxY, "Add photo is under the round buttons")
                let from = app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7))
                from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 0, dy: -45)), withVelocity: .slow, thenHoldForDuration: 0.5); sleep(1)
                shot("street-\(n)-up-\(k)")
            }
            for _ in 0..<3 { down() }
            shot("street-\(n)-below")
        }
        launch(["-heroPhotos", "1"])
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15)); sleep(1); shot("street-photo")
        let name = app.staticTexts.matching(identifier: "Bar Cicheti").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }!
        XCTAssertEqual(name.frame.maxY, foot, accuracy: 1, "The name moves when a photo comes")
    }

    /// Only to look at: Home, the lists and search, where most spots have no photo.
    func testLookAtSpotsWithoutPhotos() throws {
        try XCTSkipIf(ProcessInfo.processInfo.environment["LOG_OUT"] == nil, "Nothing to keep the pictures in")
        for (look, mode) in [("light", "1"), ("dark", "2")] {
            for (n, args) in [("home", ["-tab", "home"]), ("friends", ["-tab", "friends"]), ("passport", ["-tab", "passport"]), ("spots", ["-spotsList"])] {
                app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-appearance", mode] + args
                app.launch(); sleep(5)
                for i in 0..<6 { shot("look-\(look)-\(n)-\(i)"); down(); sleep(2) }
            }
        }
    }

    /// Lately, Your lists: a tile with no photo is a plain card with dark words, light and dark, never a colour.
    func testTilesWithoutPhotos() {
        for (look, mode) in [("light", "1"), ("dark", "2")] {
            app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-tab", "home", "-appearance", mode]
            app.launch()
            find(app.staticTexts["Every visit, day by day"].firstMatch.exists ? app.staticTexts["Every visit, day by day"].firstMatch : has("Every visit, day by day"), "Every visit")
            sleep(1); shot("tiles-\(look)-lately")
            for _ in 0..<3 { down() }
            shot("tiles-\(look)-lists"); down(); down(); shot("tiles-\(look)-lists-2")
        }
    }

    func testOneAndManyPhotos() {
        launch(["-heroPhotos", "1"])
        XCTAssertTrue(app.staticTexts["Bar Cicheti"].firstMatch.waitForExistence(timeout: 15)); sleep(1); shot("one")
        XCTAssertFalse(app.descendants(matching: .any)["spot-photos"].exists, "Nothing to swipe with one photo")
        launch(["-heroPhotos", "12"])
        let photos = app.descendants(matching: .any)["spot-photos"].firstMatch
        XCTAssertTrue(photos.waitForExistence(timeout: 15)); XCTAssertTrue(photos.wait(for: \.label, toEqual: "Photo 1 of 12", timeout: 5), photos.label)
        XCTAssertTrue(has("1 of 12").exists); shot("twelve")
    }

    func testThePageAfterAVisit() {
        launch([])
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["Menu"].wait(for: \.isEnabled, toEqual: true, timeout: 10), "The menu button never came on")
        shot("1-top")
        find(has("What you've had"), "What you've had")
        find(has("Your favourite"), "Your favourite")
        find(has("last changed"), "How old the menu is"); fits(); shot("2-menu")
        find(app.buttons["Visit options"].firstMatch, "A visit"); shot("3-visits")
        find(has("Address"), "The address"); shot("4-details")
    }

    func testTheWholeMenu() {
        launch([])
        let menu = app.buttons["Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        XCTAssertTrue(menu.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        menu.tap()
        let search = app.textFields["Find a dish"]
        XCTAssertTrue(search.waitForExistence(timeout: 8), "The menu didn't open")
        XCTAssertTrue(has("Marinated Olives").exists)
        sleep(1); fits(); shot("5-sheet")
        app.buttons["Sweet"].tap()
        XCTAssertTrue(has("Lemon Tart").waitForExistence(timeout: 4), "Sweet doesn't show the sweets")
        XCTAssertFalse(has("Marinated Olives").exists, "Sweet still shows the starters")
        search.tap(); search.typeText("negr")
        XCTAssertTrue(has("Negroni").waitForExistence(timeout: 4), "Search only looks in one part")
        app.buttons["Clear search"].tap()
        search.typeText("zzz")
        XCTAssertTrue(has("Nothing on the menu by that name.").waitForExistence(timeout: 4)); shot("6-nothing")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Directions"].firstMatch.wait(for: \.isHittable, toEqual: true, timeout: 8), "Not back on the page")
    }

    /// Every group shows its dishes, not only the first: they were once blank from the second on.
    func testEveryGroupHasItsDishes() {
        launch([])
        let menu = app.buttons["Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        XCTAssertTrue(menu.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        menu.tap()
        XCTAssertTrue(app.textFields["Find a dish"].waitForExistence(timeout: 8), "The menu didn't open")
        for (i, dish) in ["Ricotta Gnocchi", "Negroni", "Affogato"].enumerated() {
            find(has(dish), dish); shot("5\("bcd".map(String.init)[i])-\(dish.prefix(4))")
        }
    }

    func testLogFromTheMenu() {
        launch(["-log"])
        let pick = app.buttons["Pick from the menu"]
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 15))
        find(pick, "Pick from the menu"); shot("7-form")
        pick.tap()
        let burrata = app.buttons["Add Burrata"]
        XCTAssertTrue(burrata.waitForExistence(timeout: 8), "Nothing to pick from")
        burrata.tap()
        XCTAssertTrue(app.buttons["One more"].waitForExistence(timeout: 4), "Burrata wasn't added")
        app.buttons["One more"].tap()
        XCTAssertTrue(has("52 on the menu").waitForExistence(timeout: 4), "Two at 26 isn't 52")
        app.buttons["Use as the bill"].tap()
        sleep(1); fits(); shot("8-picked")
        find(app.buttons["Add Ricotta Gnocchi"], "The second group's dishes"); shot("8b-second-group")
        app.buttons["picked"].tap()
        XCTAssertTrue(pick.waitForExistence(timeout: 6))
        let cost = app.textFields["cost"]
        for _ in 0..<8 where !cost.exists { app.swipeDown(velocity: .slow) }
        XCTAssertEqual(cost.value as? String, "52", "The bill wasn't filled in"); shot("9-bill")
    }

    /// Before a visit, with a friend who loved it and no menu online.
    func testNoMenu() {
        launch([], place: "candlenut")
        XCTAssertTrue(has("Mei is obsessed.").waitForExistence(timeout: 15), "The friend who went isn't up top"); shot("10-before")
        XCTAssertTrue(app.buttons["Menu"].isEnabled, "No way to a menu")
        find(has("What friends had"), "What friends had")
        find(app.buttons["Search the web for their menu"], "Search the web"); find(app.buttons["Photograph the menu"], "Photograph the menu"); fits(); shot("11-none")
        app.buttons["Search the web for their menu"].tap()
        XCTAssertTrue(app.buttons["Search the web for their menu"].wait(for: \.isHittable, toEqual: false, timeout: 10), "Nothing opened"); sleep(3); shot("11-web")
    }

    /// The spot's own photo on Home's big card, with whose it is.
    func testTheirPhotoOnACard() {
        app.launchArguments = ["-demo", "-city", "singapore", "-onboarded", "YES", "-whatsnew.seen", "1.3.6", "-tab", "home", "-heroTheirs"]
        app.launch(); sleep(3); shot("card-0")
        let whose = has("Photo from example.com")
        for i in 1..<14 where !(whose.exists && whose.frame.minY > 60 && whose.frame.maxY < app.frame.height - 130) { down(); shot("card-\(i)") }
        XCTAssertTrue(whose.exists, "No card says whose photo it is"); fits(); shot("card-theirs")
        XCTAssertLessThanOrEqual(whose.frame.maxX, app.frame.width)
    }

    /// There is one, but only as a picture.
    func testMenuToOpen() {
        launch(["-menuPicture"])
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15))
        find(app.buttons["Open their menu"], "Open their menu"); shot("12-open")
        XCTAssertFalse(has("See all").exists, "Offers dishes nobody could read")
    }

    /// They have several and none is named for here: you're asked, and nobody else's prices are shown.
    func testWhichBranch() {
        launch(["-menuBranches"])
        XCTAssertTrue(app.buttons["Directions"].waitForExistence(timeout: 15))
        find(app.buttons["Marina menu"], "The other branch"); shot("16-branches")
        XCTAssertTrue(app.buttons["Orchard menu"].exists)
        XCTAssertFalse(app.buttons["Open their menu"].exists)
    }

    /// Closing asks first, and a dish typed but not added is kept by Done.
    func testNothingPickedIsLost() {
        launch(["-log"])
        let pick = app.buttons["Pick from the menu"], add = app.buttons["Add Burrata"], close = app.buttons["Close"].firstMatch
        XCTAssertTrue(app.buttons["Log it"].waitForExistence(timeout: 15))
        find(pick, "Pick from the menu"); pick.tap()
        XCTAssertTrue(add.waitForExistence(timeout: 8)); add.tap()
        close.tap()
        let keep = app.buttons["Keep what I picked"]
        XCTAssertTrue(keep.waitForExistence(timeout: 5), "Closing dropped it without a word"); shot("17-leaving")
        keep.tap()
        XCTAssertTrue(pick.wait(for: \.isHittable, toEqual: true, timeout: 8)); pick.tap()
        XCTAssertTrue(app.buttons["Remove Burrata"].waitForExistence(timeout: 8), "What was kept isn't there")
        let field = app.textFields["Find or type a dish"]
        field.tap(); field.typeText("Off the board")
        app.buttons["picked"].tap()
        XCTAssertTrue(pick.wait(for: \.isHittable, toEqual: true, timeout: 8)); pick.tap()
        XCTAssertTrue(app.buttons["Remove Off the board"].waitForExistence(timeout: 8), "What was typed is gone")
        // A dish of theirs, typed in full, counts too.
        field.tap(); field.typeText("Lasagne")
        app.buttons["picked"].tap()
        XCTAssertTrue(pick.wait(for: \.isHittable, toEqual: true, timeout: 8)); pick.tap()
        XCTAssertTrue(app.buttons["Remove Lasagne"].waitForExistence(timeout: 8), "A dish typed in full is gone")
    }

    func testBiggestTextInPolish() {
        launch(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL", "-AppleLanguages", "(pl)", "-AppleLocale", "pl_PL"])
        let menu = app.buttons["Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 15))
        XCTAssertTrue(menu.wait(for: \.isEnabled, toEqual: true, timeout: 10))
        shot("13-pl"); fits()
        find(has("Twoje dania"), "What you've had, in Polish"); fits(); shot("14-pl")
        find(has("ostatnia zmiana"), "How old the menu is, in Polish"); fits(); shot("15-pl")
    }
}
