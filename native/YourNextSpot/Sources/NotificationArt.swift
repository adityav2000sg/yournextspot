import SwiftUI
import MapKit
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
        let go = UNNotificationAction(identifier: "go", title: "Take me there", options: [.foreground],
                                      icon: UNNotificationActionIcon(systemImageName: "figure.walk"))
        let later = UNNotificationAction(identifier: "snooze", title: "Not today", options: [],
                                         icon: UNNotificationActionIcon(systemImageName: "moon.zzz"))
        let walk = UNNotificationCategory(identifier: walkCategory, actions: [go, later], intentIdentifiers: [],
                                          hiddenPreviewsBodyPlaceholder: "A spot on your hit list is nearby", options: [])
        let open = UNNotificationAction(identifier: "open", title: "See the list", options: [.foreground],
                                        icon: UNNotificationActionIcon(systemImageName: "list.star"))
        let trip = UNNotificationCategory(identifier: tripCategory, actions: [open], intentIdentifiers: [], options: [])
        let howWas = UNNotificationCategory(identifier: TripNudge.category, actions: [], intentIdentifiers: [], options: [])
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
            ("\(p.name) is right here", "It's on your hit list. Today could be the day."),
            ("Psst. \(p.name) is round the corner", "You saved it for a reason. Go and find out why."),
            ("You're steps from \(p.name)", "The one on your hit list. Hungry?"),
        ]
        let pick = lines[Int(UInt(bitPattern: p.id.hashValue) % UInt(lines.count))]
        c.title = pick.0
        c.body = pick.1
        c.subtitle = [p.realCuisine, p.area.isEmpty ? nil : p.area, mins.map { "\($0) min walk" }].compactMap { $0 }.joined(separator: " · ")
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

    // MARK: Travel

    static func postTrip(_ t: Social.Trip) async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let names = Array(Set(t.places.flatMap { $0.friends.map(\.first) })).sorted()
        let who: String
        switch names.count {
        case 0: who = "Your friends"
        case 1: who = names[0]
        case 2: who = "\(names[0]) and \(names[1])"
        default: who = "\(names[0]) and \(names.count - 1) friends"
        }
        let c = UNMutableNotificationContent()
        c.title = "Welcome to \(t.city)"
        c.body = "\(who) left you \(t.places.count) \(t.places.count == 1 ? "spot" : "spots") worth eating at. Your list is ready."
        c.sound = .default
        c.categoryIdentifier = tripCategory
        c.threadIdentifier = "trip"
        c.relevanceScore = 0.9
        c.userInfo = ["kind": "trip", "city": t.city]
        c.attachments = attachment(file(TripCard(trip: t), name: "trip"))
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "trip-" + t.city, content: c, trigger: nil))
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
                HeroArt(experience: experience)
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
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CardBackdrop(experience: place.experience, photo: photo)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Pill(text: "On your hit list")
                    if let minutes { Pill(text: "\(minutes) min walk", fill: .white.opacity(0.22)) }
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
    }
    private var detail: String {
        let saved = savedOn.map { "Saved \($0.formatted(.dateTime.month(.wide).year()))" }
        return [place.realCuisine, place.area.isEmpty ? nil : place.area, saved].compactMap { $0 }.joined(separator: " · ")
    }
}

struct HowWasItCard: View {
    let place: Place
    let photo: UIImage?
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CardBackdrop(experience: place.experience, photo: photo)
            VStack(alignment: .leading, spacing: 8) {
                Pill(text: "How was it?")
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
    }
}

struct TripCard: View {
    let trip: Social.Trip
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack(alignment: .topTrailing) {
                night
                Circle().fill(chili.opacity(0.55)).frame(width: 300).blur(radius: 80).offset(x: 110, y: -120)
                Image(systemName: "airplane").font(.system(size: 120, weight: .bold)).foregroundStyle(.white.opacity(0.06))
                    .offset(x: -20, y: 30)
            }
            VStack(alignment: .leading, spacing: 10) {
                Pill(text: "\(trip.places.count) \(trip.places.count == 1 ? "spot" : "spots") from friends")
                Text(trip.city).font(Typo.display(44)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.5)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(trip.places.prefix(3)) { p in
                        HStack(spacing: 8) {
                            Circle().fill(p.place.experience.color).frame(width: 6, height: 6)
                            Text(p.place.name).font(.system(size: 14, weight: .semibold)).foregroundStyle(cream).lineLimit(1)
                            Text(p.friends.first.map { "· \($0.first)" } ?? "").font(.system(size: 13)).foregroundStyle(cream.opacity(0.6)).lineLimit(1)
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
    }
}
