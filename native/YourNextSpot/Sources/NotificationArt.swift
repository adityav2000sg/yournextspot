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
        // A friend's message: hold it and write back, without opening Chili. The name is the server's (server/src/lib/push.ts).
        let answer = UNTextInputNotificationAction(identifier: "reply", title: String(localized: "Reply"), options: [.authenticationRequired], icon: UNNotificationActionIcon(systemImageName: "arrowshape.turn.up.left"),
                                                   textInputButtonTitle: String(localized: "Send"), textInputPlaceholder: String(localized: "Message"))
        let chat = UNNotificationCategory(identifier: "chat", actions: [answer], intentIdentifiers: [], options: [])
        AlertLine.categories([walk, trip, howWas, chat])
    }

    /// The best picture we already have on the phone for a place. Never downloads anything (notifications fire in
    /// the background, with seconds to spare).
    static func cachedPhoto(_ p: Place) -> UIImage? {
        for s in [CGSize(width: 900, height: 600), CGSize(width: 720, height: 460), CGSize(width: 300, height: 200), CGSize(width: 200, height: 200)] {
            if let img = PlaceImages.shared.cached(p, size: s) { return img }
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

    static func postWalkPast(_ p: Place, metres: Double?) async {
        let mins = metres.map { max(1, Int(($0 / 80).rounded())) }
        let c = UNMutableNotificationContent()
        c.say(Say.nearby(p.name, minutes: mins, saved: HitSince.month(p.id), note: Said.note(p)))
        c.subtitle = [p.realCuisine.map(loc), p.area.isEmpty ? nil : p.area].compactMap { $0 }.joined(separator: " · ")
        c.sound = .default
        c.categoryIdentifier = walkCategory
        c.threadIdentifier = "walk-past"
        c.relevanceScore = 0.8
        c.interruptionLevel = .active
        c.userInfo = ["kind": "walk", "placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        let art = WalkPastCard(place: p, photo: cachedPhoto(p), minutes: mins, savedOn: nil)
        c.attachments = attachment(file(art, name: "walk"))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "walk-" + p.id, content: c, trigger: nil))
        NudgeBook.add("walk-" + p.id, .walkPast, place: p.id)
    }

    /// An old favourite, when you're back in its city after a long while.
    static func postFavourite(_ p: Place, last: Visit, metres: Double?) async {
        let mins = metres.map { max(1, Int(($0 / 80).rounded())) }
        let c = UNMutableNotificationContent()
        c.say(Say.favourite(p.name, minutes: mins, last: Said.last(last)))
        c.subtitle = p.area
        c.sound = .default
        c.categoryIdentifier = walkCategory
        c.threadIdentifier = "walk-past"
        c.relevanceScore = 0.7
        c.userInfo = ["kind": "walk", "placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        let art = WalkPastCard(place: p, photo: cachedPhoto(p), minutes: mins, savedOn: nil, badge: String(localized: "You said \(last.rating.word)"))
        c.attachments = attachment(file(art, name: "fav"))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "walk-" + p.id, content: c, trigger: nil))
        NudgeBook.add("walk-" + p.id, .favourites, place: p.id)
    }

    /// Still there 45 minutes later: you probably went in. Cancelled if you leave sooner or log it.
    static func scheduleDwell(_ p: Place, after seconds: TimeInterval = 45 * 60) {
        // Home asks too, in "Waiting on you", once the question is due.
        DwellLog.shared.record(p, at: Date.now.addingTimeInterval(max(60, seconds)))
        guard NudgeBook.may(.howWasIt) else { return }
        let c = UNMutableNotificationContent()
        c.say(Say.howWas(p.name, friends: Said.names(at: p)))
        c.sound = .default
        c.categoryIdentifier = TripNudge.category
        c.threadIdentifier = "nudges"
        c.userInfo = ["placeID": p.id, "place": (try? JSONEncoder().encode(p))?.base64EncodedString() ?? ""]
        c.attachments = attachment(howWasItArt(p))
        AlertLine.add(UNNotificationRequest(identifier: "dwell-" + p.id, content: c,
                                                                     trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(60, seconds), repeats: false)))
        NudgeBook.add("dwell-" + p.id, .howWasIt, place: p.id, at: .now.addingTimeInterval(max(60, seconds)))
    }

    /// Somewhere with several places around: no name, no verdict on the alert. The tap opens the list to pick from.
    @discardableResult static func scheduleStop(_ s: Stop, after seconds: TimeInterval = 45 * 60) -> Bool {
        guard NudgeBook.may(.howWasIt) else { return false }
        let c = UNMutableNotificationContent()
        c.say(Say.wereYouOut(s.area))
        c.sound = .default
        c.threadIdentifier = "nudges"
        c.userInfo = ["kind": "stop", "lat": s.lat, "lng": s.lng, "at": s.at.timeIntervalSince1970, "area": s.area ?? ""]
        AlertLine.add(UNNotificationRequest(identifier: Stops.note, content: c,
                                            trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(60, seconds), repeats: false)))
        NudgeBook.add(Stops.note, .howWasIt, at: .now.addingTimeInterval(max(60, seconds)))
        return true
    }

    static func cancelStop() {
        AlertLine.remove([Stops.note]); NudgeBook.remove(Stops.note)
        Stops.tookBack()
    }

    static func cancelDwell(_ placeID: String) {
        DwellLog.shared.remove(placeID)
        AlertLine.remove(["dwell-" + placeID]); NudgeBook.remove("dwell-" + placeID)
    }

    // MARK: Landing somewhere new

    /// Somewhere you loved there, or somewhere your friends do. Neither: nothing is sent. Says whether it was.
    @discardableResult static func postArrival(city: String, trip: Social.Trip?, mine: [Visit], here: CLLocation, at when: Date?) async -> Bool {
        let c = UNMutableNotificationContent()
        let spots = Set(mine.map(\.place.id)).count
        var lines: [(String, Color, String)] = []
        // Obsessed first, then the nearest.
        let loved = Said.loved(mine).sorted { a, b in
            if a.rating != b.rating { return a.rating.rawValue > b.rating.rawValue }
            return here.distance(from: CLLocation(latitude: a.place.lat, longitude: a.place.lng)) < here.distance(from: CLLocation(latitude: b.place.lat, longitude: b.place.lng))
        }
        let theirs = trip?.places.first { !ClosedPlaces.shared.isClosed($0.place.place) }
        if let best = loved.first {
            c.say(Say.backIn(locCity(city), loved: best.place.name, last: Said.last(best), more: trip?.places.count ?? 0))
            for v in loved.prefix(3) { lines.append((v.place.name, v.place.experience.color, v.rating.word)) }
        } else if let trip, let theirs {
            // Those who are obsessed, or else those who'd go back.
            let mad = theirs.friends.filter { $0.verdict == Rating.obsessed.rawValue }
            let who = (mad.isEmpty ? theirs.friends : mad).map(\.first)
            guard let line = Say.friendsIn(locCity(city), place: theirs.place.name, names: who, obsessed: !mad.isEmpty, kind: Said.kind(theirs.place.experience),
                                           area: theirs.place.area, note: Say.Quote(theirs.friends.count == 1 ? who.first : nil, theirs.note),
                                           more: trip.places.count - 1) else { return false }
            c.say(line)
            for p in trip.places.prefix(3) { lines.append((p.place.name, p.place.experience.color, p.friends.first?.first ?? "")) }
        } else {
            return false
        }
        c.sound = .default
        c.categoryIdentifier = tripCategory
        c.threadIdentifier = "trip"
        c.relevanceScore = 0.9
        c.userInfo = ["kind": "arrival", "city": city]
        let pill = spots > 0 ? String(localized: "\(spots) of your spots") : trip.map { String(localized: "\($0.places.count) spots from friends") } ?? String(localized: "New city")
        c.attachments = attachment(file(ArrivalCard(city: locCity(city), pill: pill, lines: lines), name: "arrival"))
        var trigger: UNNotificationTrigger?
        if let when {
            trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: when), repeats: false)
        }
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "arrival-" + city, content: c, trigger: trigger))
        NudgeBook.add("arrival-" + city, .arrival, at: when ?? .now)
        return true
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
                KindLight(kind: experience)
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
            Text("chili").font(Typo.fixedDisplay(15)).foregroundStyle(cream)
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
                Text(place.name).font(Typo.fixedDisplay(34)).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.6)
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
                Text(place.name).font(Typo.fixedDisplay(34)).foregroundStyle(.white).lineLimit(4).minimumScaleFactor(0.6)
                HStack(spacing: 8) { ForEach(Rating.allCases, id: \.self) { RatingMark(rating: $0, size: 28) } }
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
                Text(city).font(Typo.fixedDisplay(44)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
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
