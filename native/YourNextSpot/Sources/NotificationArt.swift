import SwiftUI
import MapKit
import CoreLocation
import UserNotifications

// MARK: - Notifications that look like Chili

/// Every Chili notification carries a picture: the place's photo (or its calm brand art) with the name set in
/// our display font, so a long-press opens a proper card instead of a wall of grey text.
@MainActor
enum NotificationArt {
    static let walkCategory = "walk-past"
    static let tripCategory = "trip"

    /// Actions on the notifications. Registered once at launch.
    static func registerCategories() {
        let go = UNNotificationAction(identifier: "go", title: String(localized: "Take me there"), options: [.foreground],
                                      icon: UNNotificationActionIcon(systemImageName: "figure.walk"))
        let later = UNNotificationAction(identifier: "snooze", title: String(localized: "Not today"), options: [],
                                         icon: UNNotificationActionIcon(systemImageName: "moon.zzz"))
        let walk = UNNotificationCategory(identifier: walkCategory, actions: [go, later], intentIdentifiers: [],
                                          hiddenPreviewsBodyPlaceholder: String(localized: "A spot on your hit list is nearby"), options: [])
        let open = UNNotificationAction(identifier: "open", title: String(localized: "See the list"), options: [.foreground],
                                        icon: UNNotificationActionIcon(systemImageName: "list.star"))
        let trip = UNNotificationCategory(identifier: tripCategory, actions: [open], intentIdentifiers: [], options: [])
        // "How was it?": hold the banner and give it a verdict without opening Chili. Tapping the banner still opens the log screen.
        let verdicts: [(Rating, String)] = [(.obsessed, "heart.fill"), (.goBack, "arrow.uturn.backward"), (.solid, "hand.thumbsup"),
                                            (.meh, "minus.circle"), (.never, "xmark.circle")]
        let rate = verdicts.map { r, icon in
            UNNotificationAction(identifier: "rate-\(r.rawValue)", title: r.word, options: [], icon: UNNotificationActionIcon(systemImageName: icon))
        }
        let howWas = UNNotificationCategory(identifier: TripNudge.category, actions: rate, intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([walk, trip, howWas])
    }

    /// The best picture we already have on the phone for a place. Never downloads anything (notifications fire in
    /// the background, and a paid photo shouldn't be fetched for a banner).
    static func cachedPhoto(_ p: Place) -> UIImage? {
        for s in [CGSize(width: 900, height: 600), CGSize(width: 720, height: 460), CGSize(width: 300, height: 200), CGSize(width: 200, height: 200)] {
            if let img = PlaceImages.shared.cached(p, size: s), PlaceImages.isReal(PlaceImages.shared.source(p, size: s)) { return img }
        }
        return nil
    }

    /// Renders a card to a temporary file the notification can carry.
    static func file<V: View>(_ view: V, name: String) -> URL? {
        let r = ImageRenderer(content: view)
        r.scale = 3
        guard let img = r.uiImage, let data = img.jpegData(compressionQuality: 0.9) else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString.prefix(8)).jpg")
        do { try data.write(to: url) } catch { return nil }
        return url
    }

    static func attachment(_ url: URL?) -> [UNNotificationAttachment] {
        guard let url, let a = try? UNNotificationAttachment(identifier: url.lastPathComponent, url: url, options: nil) else { return [] }
        return [a]
    }

    // MARK: Walk past

    static func postWalkPast(_ p: Place, metres: Double?, savedOn: Date?) async {
        let mins = metres.map { max(1, Int(($0 / 80).rounded())) }
        let c = UNMutableNotificationContent()
        let lines: [(String, String)] = [
            (String(localized: "\(p.name) is right here"), String(localized: "It's on your hit list. Today could be the day.")),
            (String(localized: "Psst. \(p.name) is round the corner"), String(localized: "You saved it for a reason. Go and find out why.")),
            (String(localized: "You're steps from \(p.name)"), String(localized: "The one on your hit list. Got a minute?")),
        ]
        let pick = lines[Int(UInt(bitPattern: p.id.hashValue) % UInt(lines.count))]
        c.title = pick.0
        c.body = pick.1
        c.subtitle = [p.realCuisine.map(loc), p.area.isEmpty ? nil : p.area, mins.map { String(localized: "\($0) min walk") }].compactMap { $0 }.joined(separator: " · ")
        c.sound = .default
        c.categoryIdentifier = walkCategory
        c.threadIdentifier = "walk-past"
        c.relevanceScore = 0.8
        c.interruptionLevel = .active
        c.userInfo = ["kind": "walk", "placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        let art = WalkPastCard(place: p, photo: cachedPhoto(p), minutes: mins, savedOn: savedOn)
        c.attachments = attachment(file(art, name: "walk"))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "walk-" + p.id, content: c, trigger: nil))
    }

    /// An old favourite, when you're back in its city after a long while.
    static func postFavourite(_ p: Place, rating: Rating, lastVisit: Date, metres: Double?) async {
        let mins = metres.map { max(1, Int(($0 / 80).rounded())) }
        let sameYear = Calendar.current.isDate(lastVisit, equalTo: .now, toGranularity: .year)
        let since = lastVisit.formatted(sameYear ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Long time no see")
        c.body = String(localized: "You called \(p.name) \(rating.word) and haven't been back since \(since).")
        c.subtitle = [p.area.isEmpty ? nil : p.area, mins.map { String(localized: "\($0) min walk") }].compactMap { $0 }.joined(separator: " · ")
        c.sound = .default
        c.categoryIdentifier = walkCategory
        c.threadIdentifier = "walk-past"
        c.relevanceScore = 0.7
        c.userInfo = ["kind": "walk", "placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        let art = WalkPastCard(place: p, photo: cachedPhoto(p), minutes: mins, savedOn: nil, badge: String(localized: "You said \(rating.word)"))
        c.attachments = attachment(file(art, name: "fav"))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "walk-" + p.id, content: c, trigger: nil))
    }

    /// Still there 45 minutes later: you probably went in. Cancelled if you leave sooner or log it.
    static func scheduleDwell(_ p: Place, after seconds: TimeInterval = 45 * 60) {
        // Home asks too, in "Waiting on you", once the question is due.
        DwellLog.shared.record(p, at: Date.now.addingTimeInterval(max(60, seconds)))
        let c = UNMutableNotificationContent()
        c.title = String(localized: "So... how was \(p.name)?")
        c.body = switch p.experience {
        case .restaurant: String(localized: "Rate it before the food coma wins.")
        case .coffee: String(localized: "Rate it while the caffeine's still talking.")
        case .bar: String(localized: "Rate it while you still remember the order.")
        }
        c.sound = .default
        c.categoryIdentifier = TripNudge.category
        c.threadIdentifier = "nudges"
        c.userInfo = ["placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        c.attachments = attachment(howWasItArt(p))
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "dwell-" + p.id, content: c,
                                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(60, seconds), repeats: false)))
    }

    static func cancelDwell(_ placeID: String) {
        DwellLog.shared.remove(placeID)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["dwell-" + placeID])
    }

    // MARK: Landing somewhere new

    /// Three versions: you've been before, friends have picks, or a blank map.
    static func postArrival(city: String, trip: Social.Trip?, mine: [Visit], here: CLLocation, at when: Date?) async {
        let c = UNMutableNotificationContent()
        let spots = Set(mine.map(\.place.id)).count
        let names = Array(Set((trip?.places ?? []).flatMap { $0.friends.map(\.first) })).sorted()
        let who: String
        switch names.count {
        case 0: who = String(localized: "Your friends")
        case 1: who = names[0]
        case 2: who = String(localized: "\(names[0]) and \(names[1])")
        default: who = String(localized: "\(names[0]) and \(names.count - 1) friends")
        }
        var lines: [(String, Color, String)] = []
        if spots > 0 {
            let loved = mine.filter { $0.rating.rawValue >= Rating.goBack.rawValue }.map(\.place)
            let best = (loved.isEmpty ? mine.map(\.place) : loved)
                .min { here.distance(from: CLLocation(latitude: $0.lat, longitude: $0.lng)) < here.distance(from: CLLocation(latitude: $1.lat, longitude: $1.lng)) }
            c.title = String(localized: "\(city), round two.")
            var body = [String(localized: "Your \(spots) spots are still here.")]
            if let best {
                let mins = Int((here.distance(from: CLLocation(latitude: best.lat, longitude: best.lng)) / 80).rounded())
                body.append(mins <= 30 ? String(localized: "\(best.name) is \(max(1, mins)) minutes away.")
                            : String(localized: "\(best.name) still has your name on it."))
            }
            if let trip { body.append(String(localized: "Plus \(trip.places.count) from \(who).")) }
            c.body = body.joined(separator: " ")
            var seen = Set<String>()
            for v in mine where seen.insert(v.place.id).inserted && lines.count < 3 { lines.append((v.place.name, v.place.experience.color, v.rating.word)) }
        } else if let trip {
            c.title = String(localized: "Welcome to \(city).")
            c.body = String(localized: "\(who) left you \(trip.places.count) spots worth the trip. Your list is ready.")
            for p in trip.places.prefix(3) { lines.append((p.place.name, p.place.experience.color, p.friends.first?.first ?? "")) }
        } else {
            c.title = String(localized: "Landed in \(city).")
            c.body = String(localized: "Your map here is blank. Let's fix that.")
        }
        c.sound = .default
        c.categoryIdentifier = tripCategory
        c.threadIdentifier = "trip"
        c.relevanceScore = 0.9
        c.userInfo = ["kind": "arrival", "city": city]
        let pill = spots > 0 ? String(localized: "\(spots) of your spots") : trip.map { String(localized: "\($0.places.count) spots from friends") } ?? String(localized: "New city")
        c.attachments = attachment(file(ArrivalCard(city: city, pill: pill, lines: lines), name: "arrival"))
        var trigger: UNNotificationTrigger?
        if let when {
            trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "arrival-" + city, content: c, trigger: trigger))
    }

    // MARK: How was it

    /// The "How was it?" nudge, with the place's picture.
    static func howWasItArt(_ p: Place) -> URL? {
        file(HowWasItCard(place: p, photo: cachedPhoto(p)), name: "howwas")
    }
}

// MARK: - The cards (400 × 260 points, rendered at 3x)

private let cream = Color(uiColor: UIColor(hex: 0xF6EEE6))
private let chili = Color(uiColor: UIColor(hex: 0xE0353D))
private let night = Color(uiColor: UIColor(hex: 0x0F0C0B))

/// Photo or brand art, darkened at the bottom so type sits on it cleanly.
private struct CardBackdrop: View {
    let experience: Experience
    let photo: UIImage?
    var body: some View {
        ZStack {
            if let photo {
                Color.clear.overlay(Image(uiImage: photo).resizable().scaledToFill())
            } else {
                HeroArt(experience: experience, animates: false)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.0), location: 0.25), .init(color: .black.opacity(0.78), location: 1)],
                           startPoint: .top, endPoint: .bottom)
        }
        .clipped()
    }
}

private struct BrandTag: View {
    var body: some View {
        HStack(spacing: 6) {
            Image("Logo").resizable().scaledToFill().frame(width: 20, height: 20)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            Text("chili").font(Typo.display(15)).foregroundStyle(cream)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(.black.opacity(0.35), in: Capsule())
    }
}

private struct Pill: View {
    let text: String
    var fill = chili
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(fill, in: Capsule())
    }
}

struct WalkPastCard: View {
    let place: Place
    let photo: UIImage?
    let minutes: Int?
    let savedOn: Date?
    var badge = String(localized: "On your hit list")
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CardBackdrop(experience: place.experience, photo: photo)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Pill(text: badge)
                    if let minutes { Pill(text: String(localized: "\(minutes) min walk"), fill: .white.opacity(0.22)) }
                }
                Text(place.name).font(Typo.display(34)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.6)
                Text(detail).font(.system(size: 14, weight: .medium)).foregroundStyle(cream.opacity(0.85)).lineLimit(1)
            }
            .padding(20)
        }
        .overlay(alignment: .topLeading) { BrandTag().padding(14) }
        .frame(width: 400, height: 260)
        .background(night)
        .environment(\.colorScheme, .dark)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }
    private var detail: String {
        let saved = savedOn.map { String(localized: "Saved \($0.formatted(.dateTime.month(.wide).year()))") }
        return [place.realCuisine.map(loc), place.area.isEmpty ? nil : place.area, saved].compactMap { $0 }.joined(separator: " · ")
    }
}

struct HowWasItCard: View {
    let place: Place
    let photo: UIImage?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CardBackdrop(experience: place.experience, photo: photo)
            VStack(alignment: .leading, spacing: 8) {
                Pill(text: String(localized: "How was it?"))
                Text(place.name).font(Typo.display(34)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.6)
                HStack(spacing: 0) {
                    ForEach(Rating.allCases, id: \.self) { r in
                        Capsule().fill(r.color).frame(height: 6).padding(.horizontal, 2)
                    }
                }
                .frame(width: 180)
            }
            .padding(20)
        }
        .overlay(alignment: .topLeading) { BrandTag().padding(14) }
        .frame(width: 400, height: 260)
        .background(night)
        .environment(\.colorScheme, .dark)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }
}

/// Landing card: the city large, a pill, and up to three spots.
struct ArrivalCard: View {
    let city: String
    let pill: String
    let lines: [(String, Color, String)]
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack(alignment: .topTrailing) {
                Color(uiColor: UIColor(hex: 0x5E0A14))
                Circle().fill(chili.opacity(0.55)).frame(width: 320).blur(radius: 80).offset(x: 110, y: -120)
                Image(systemName: "airplane").font(.system(size: 120, weight: .bold)).foregroundStyle(.white.opacity(0.06))
                    .offset(x: -20, y: 30)
            }
            VStack(alignment: .leading, spacing: 10) {
                Pill(text: pill, fill: .white.opacity(0.2))
                Text(city).font(Typo.display(44)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
                if !lines.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                            HStack(spacing: 8) {
                                Circle().fill(l.1).frame(width: 6, height: 6)
                                Text(l.0).font(.system(size: 14, weight: .semibold)).foregroundStyle(cream).lineLimit(1)
                                if !l.2.isEmpty { Text("· \(l.2)").font(.system(size: 13)).foregroundStyle(cream.opacity(0.65)).lineLimit(1) }
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .overlay(alignment: .topLeading) { BrandTag().padding(14) }
        .frame(width: 400, height: 260)
        .clipped()
        .environment(\.colorScheme, .dark)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }
}
