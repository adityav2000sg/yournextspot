import SwiftUI
import MapKit
import EventKit
import PassKit
import UserNotifications

// MARK: - Home, in Ember (docs/ember/EMBER.md, screens 01 and 03)
// The map is the screen. Search, filters and Tonight's pick float on glass over it; four round actions sit under it;
// then every section is its own shape: a photo row, a strip, a notification stack, a podium photo, decks, headlines, pills.

extension Rating {
    /// The verdict's word colour on char, hotter the better.
    var emberText: Color {
        switch self {
        case .never: Ember.ink3
        case .meh: Ember.d(UIColor(hex: 0xA89892), UIColor(hex: 0x7A6A62))
        case .solid: Ember.d(UIColor(hex: 0xFFC46B), UIColor(hex: 0x9A5B0E))
        case .goBack: Ember.d(UIColor(hex: 0xFF9A6E), UIColor(hex: 0xC2412A))
        case .obsessed: Ember.d(UIColor(hex: 0xFF6A5A), UIColor(hex: 0xA3172B))
        }
    }
}

extension Experience {
    /// Map pins only: lit from the top-left.
    var pinGradient: RadialGradient {
        let stops: [UInt32] = switch self {
        case .restaurant: [0xFFB199, 0xF0433A, 0xA3172B]
        case .coffee: [0xFFE2A8, 0xF2A93B, 0xB8761A]   // honey
        case .bar: [0xE6FFB4, 0xB6F03C, 0x6FA80F]      // electric lime
        }
        return RadialGradient(colors: stops.map(Ember.c), center: UnitPoint(x: 0.35, y: 0.3), startRadius: 0, endRadius: 12)
    }
    var pinGlow: Color { self == .restaurant ? Ember.glow : self == .coffee ? Ember.c(0xF2A93B) : Ember.c(0xB6F03C) }
}

/// A glowing map pin in the kind's colour. The better you rated it, the more it glows; it breathes.
struct EmberPin: View {
    let experience: Experience
    var rating: Rating? = nil
    var hollow = false
    var breathe = true
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var lit = false
    private var heat: Double {
        switch rating { case .obsessed?: 0.7; case .goBack?: 0.5; case .solid?: 0.35; default: 0.22 }
    }
    var body: some View {
        Group {
            if hollow {
                Circle().strokeBorder(experience.pinGlow, lineWidth: 2.5)
                    .background(Circle().fill(Ember.char.opacity(0.6)))
                    .frame(width: 14, height: 14)
            } else {
                Circle().fill(experience.pinGradient)
                    .overlay(Circle().strokeBorder(.white.opacity(0.85), lineWidth: 2))
                    .frame(width: 18, height: 18)
                    .shadow(color: experience.pinGlow.opacity(lit ? min(1, heat + 0.25) : heat), radius: 8)
                    .scaleEffect(lit ? 1.08 : 1)
            }
        }
        .onAppear {
            guard breathe, !still, !hollow else { return }
            withAnimation(.easeInOut(duration: 2.4).repeatForever(autoreverses: true).delay(Double.random(in: 0...1.2))) { lit = true }
        }
    }
}

/// The best few spots on the map: their photo in an ember ring, with a small point.
/// Only a real photo goes in: with none, the kind's mark, never a street view or a tiny map on top of the map.
struct PhotoBubble: View {
    let place: Place
    private static let size = CGSize(width: 120, height: 120)
    @State private var photo: UIImage?
    var body: some View {
        VStack(spacing: -4) {
            ZStack {
                Circle().fill(place.experience.pinGradient)
                Image("exp-\(place.experience.rawValue)").renderingMode(.template).resizable().scaledToFit().foregroundStyle(place.experience.onColor).frame(width: 24, height: 24)
                if let photo { Image(uiImage: photo).resizable().scaledToFill().transition(.opacity) }
            }
                .task(id: place.id) {
                    let img = await PlaceImages.shared.image(for: place, size: Self.size)
                    guard PlaceImages.isReal(PlaceImages.shared.source(place, size: Self.size)) else { return }
                    withAnimation(.easeOut(duration: 0.3)) { photo = img }
                }
                .frame(width: 50, height: 50)
                .clipShape(Circle())
                .padding(3)
                .background(Circle().fill(Ember.fill))
                .shadow(color: Ember.glow.opacity(0.55), radius: 12, y: 4)
            Rectangle().fill(Ember.ember).frame(width: 10, height: 10).rotationEffect(.degrees(45))
                .zIndex(-1)
        }
    }
}

/// The four round actions under the map. They carry Surprise and Showdown, so nothing from "Can't decide?" is lost.
struct HomeActions: View {
    @EnvironmentObject var sd: Showdown
    var onLog: () -> Void
    var onRecommend: () -> Void
    var onSurprise: () -> Void
    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            RoundAction(icon: "plus", label: String(localized: "Log it"), primary: true, action: onLog)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Find a spot and log it")
            RoundAction(icon: "safari", label: String(localized: "Recommend"), action: onRecommend)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Explore spots near you or in any area, with a top pick")
            RoundAction(icon: "dice", label: String(localized: "Surprise"), action: onSurprise)
                .zoomTile("surprise", corner: 0)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Choose how far you'll go and what you're after, then we pick")
            RoundAction(icon: "flag", label: String(localized: "Showdown")) { sd.open() }
                .zoomTile("showdown", corner: 0)
                .frame(maxWidth: .infinity)
                .accessibilityHint("Everyone swipes and one spot wins")
        }
    }
}

/// A Lately photo tile: the picture, with the name and verdict on the fade.
struct LatelyTile: View {
    let visit: Visit
    var elsewhere: String? = nil
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear.overlay(VisitPhoto(visit: visit, corner: 0, poster: true)).frame(width: 132, height: 168).clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                if let elsewhere { Text(elsewhere).scaledFont(12, .semibold, cap: 1.5).foregroundStyle(.white.opacity(0.75)).lineLimit(1) }
                Text(visit.place.name).font(Typo.display(17)).tracking(-0.4).foregroundStyle(.white).lineLimit(2)
                Text(visit.rating.short).scaledFont(13, .semibold, cap: 1.8).foregroundStyle(visit.rating.emberText).accessibilityLabel(visit.rating.word)
            }
            .padding(12)
        }
        .frame(width: 132, height: 168)
        .overlay(alignment: .topTrailing) { VisitFaces(visit: visit).padding(10) }
        // A fixed photo tile: its type stops growing at the largest standard size, so the name still fits.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .sameInBothModes()
        .accessibilityElement(children: .combine)
    }
}

/// "Every visit, day by day" as a strip of the last 35 days: quiet days short and grey, busy days tall and hot.
struct VisitStrip: View {
    @EnvironmentObject var store: Store
    private static let days = 35

    private static func perDay(_ visits: [Visit], since start: Date) -> [Date: Int] {
        var byDay: [Date: Int] = [:]
        for v in visits {
            if v.visitDate < start { break }
            byDay[Calendar.current.startOfDay(for: v.visitDate), default: 0] += 1
        }
        return byDay
    }
    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let start = cal.date(byAdding: .day, value: -(Self.days - 1), to: today)!
        // Visits newest first: count the last 35 days by day in one pass and stop at the first older one, instead of
        // checking every visit for each of the 35 days.
        let byDay = Self.perDay(store.visits, since: start)
        let counts: [Int] = (0..<Self.days).reversed().map { back in byDay[cal.date(byAdding: .day, value: -back, to: today)!] ?? 0 }
        let new = store.newThisMonth
        NavigationLink(value: Route.visits) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Every visit, day by day").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                    Spacer()
                    Text("\(store.visits.count)").font(.system(.subheadline, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink2)
                    Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                }
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(counts.enumerated()), id: \.offset) { _, n in
                        Capsule()
                            .fill(n == 0 ? AnyShapeStyle(Ember.ink.opacity(0.16)) : n == 1 ? AnyShapeStyle(Ember.c(0xFF6A3D)) : AnyShapeStyle(Ember.fill))
                            .frame(width: 6, height: n == 0 ? 8 : n == 1 ? 28 : 48)
                            .shadow(color: Ember.glow.opacity(n >= 2 ? 0.6 : 0), radius: 6)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 48, alignment: .bottom)
                HStack {
                    Text(start.formatted(.dateTime.day().month(.abbreviated)))
                    Spacer()
                    // Places you'd never logged before this month. Nothing new yet says nothing.
                    if new > 0 {
                        Text("\(new) new spots this month")
                            .scaledFont(13, .semibold, cap: 1.8).foregroundStyle(Theme.primary)
                        Spacer()
                    }
                    Text("Today")
                }
                .scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink3)
            }
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(String(localized: "Every visit, day by day. \(store.visits.count) visits.") + (new > 0 ? " " + String(localized: "\(new) new spots this month.") : ""))
        .accessibilityAddTraits(.isButton)
    }
}

/// A list as a deck: its first photo with two darker layers peeking out above.
struct ListDeck: View {
    let name: String
    let places: [Place]
    var count: Int? = nil
    /// How much of it you've done: "4 of 12 done" in place of the count, once you've done any.
    var progress: ListProgress? = nil
    var icon = "bookmark.fill"
    /// "With Priya", on a list you edit with friends.
    var byline: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Ember.deckA).frame(width: 112, height: 140).offset(y: -12)
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Ember.deckB).frame(width: 124, height: 140).offset(y: -6)
                Group {
                    if let p = places.first {
                        PlaceThumb(place: p, size: CGSize(width: 280, height: 300), corner: 24)
                    } else {
                        RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Ember.fill)
                            .overlay(Image(systemName: icon).scaledFont(28, .semibold, cap: 1.35).foregroundStyle(.white.opacity(0.85)))
                    }
                }
                .frame(width: 136, height: 150)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
                .shadow(color: Ember.shadow.opacity(0.16), radius: 12, y: 6)
            }
            .padding(.top, 12)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(1)
                let n = count ?? places.count
                Text(progress?.line ?? String(localized: "\(n) spots")).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                if let byline { Text(byline).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker).lineLimit(1) }
            }
        }
        .frame(width: 136, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A section title in Ember: Bricolage, with an optional count beside it.
struct EmberTitle: View {
    let title: String
    var count: String? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.8)
            if let count { Text(count).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Make it yours": every set-up step that's still useful, as full-width rows with a line saying what each does.
/// A step that's done drops out; Invite friends always stays.
struct MakeItYoursPills: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var queue = RateQueue.shared
    @ObservedObject private var walk = WalkPast.shared
    @EnvironmentObject var session: Session
    @ObservedObject private var card = WalletCard.shared
    @State private var calendar = EKEventStore.authorizationStatus(for: .event)
    @State private var notifications: UNAuthorizationStatus? = nil
    @State private var walletAdded = false
    /// Bringing three friends unlocks two card colours; they stay here, ready to use, after the Friends card is put away.
    @AppStorage("reward.colours") private var colours = false
    @State private var tryingColours: ShareCardContent?
    @ObservedObject private var router = AppRouter.shared
    @Environment(\.scenePhase) private var phase
    @Environment(\.openURL) private var openURL
    var onImport: () -> Void

    private func checkNotifications() async {
        notifications = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    var body: some View {
        let importing = ImportSuggestion.shows(store: store, queue: queue)
        let walking = !walk.enabled && (store.spotCount >= 1 || store.wantToGo.count >= 3) && !AppConfig.demo
        let bookings = calendar != .fullAccess && store.spotCount >= 1
        let alerts = notifications == .notDetermined || notifications == .denied
        let wallet = !walletAdded && session.user != nil && card.pass != nil && card.canAdd && !card.inWallet
        VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: String(localized: "Make it yours"))
            EmberRowGroup {
                if importing {
                    Button { onImport() } label: {
                        EmberRowLabel(icon: "square.and.arrow.down", title: String(localized: "Bring in your lists"), subtitle: String(localized: "From Google Maps, Apple Maps or Notes"))
                    }
                    .buttonStyle(.row)
                }
                if bookings {
                    Button { AppRouter.shared.openCalendar = true } label: {
                        EmberRowLabel(icon: "calendar", title: String(localized: "Find bookings in your calendar"), subtitle: String(localized: "Chili asks how it was after you go"))
                    }
                    .buttonStyle(.row)
                }
                if alerts {
                    Button {
                        if notifications == .denied {
                            if let u = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(u) }
                        } else {
                            Task {
                                _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                                await checkNotifications()
                            }
                        }
                    } label: {
                        EmberRowLabel(icon: "bell.badge", title: String(localized: "Evening check-in"), subtitle: String(localized: "One nudge on days you haven't logged, and your Monday recap"))
                    }
                    .buttonStyle(.row)
                }
                if walking {
                    Button { walk.setEnabled(true) } label: {
                        EmberRowLabel(icon: "figure.walk", title: String(localized: "Walk-past nudges"), subtitle: String(localized: "A heads-up when you pass a spot on your hit list"))
                    }
                    .buttonStyle(.row)
                }
                if wallet, let pass = card.pass {
                    EmberRowLabel(icon: "wallet.pass", title: String(localized: "Chili card in Wallet"), subtitle: String(localized: "Your eating type and spots, always on you")) {
                        AddPassToWalletButton([pass]) { ok in
                            if ok { withAnimation(.easeOut(duration: 0.3)) { walletAdded = true }; card.added() }
                        }
                        .addPassToWalletButtonStyle(.black)
                        .frame(width: 120, height: 38)
                    }
                }
                if !InviteReward.debugLocked, colours || store.friends.count >= InviteReward.goal {
                    Button { tryingColours = InviteReward.tryOn(store) } label: {
                        EmberRowLabel(icon: "paintpalette", title: String(localized: "Ember and Saffron"), subtitle: String(localized: "Unlocked card colours, yours for good")) {
                            HStack(spacing: -6) {
                                ForEach([CardPaint.ember, .saffron]) { p in
                                    Circle().fill(p.fill(for: nil)).frame(width: 26, height: 26)
                                        .overlay(Circle().strokeBorder(Ember.char, lineWidth: 2))
                                }
                            }
                            .accessibilityHidden(true)
                        }
                    }
                    .buttonStyle(.row)
                }
                InviteShareLink {
                    EmberRowLabel(icon: "person.2", title: String(localized: "Invite friends"), subtitle: String(localized: "See each other's spots and settle where to go"))
                }
                .buttonStyle(.row)
            }
        }
        .fullScreenCover(item: $tryingColours) { ShareComposer(content: $0, paint: .ember) }
        .onChange(of: store.friends.count, initial: true) { _, _ in InviteReward.note() }
        .task(id: session.user?.id) { if card.pass == nil, session.user != nil { await card.load() } }
        .task { await checkNotifications() }
        .onChange(of: phase) { _, p in if p == .active { Task { await checkNotifications() } } }
        .onChange(of: router.openCalendar) { calendar = EKEventStore.authorizationStatus(for: .event) }
    }
}

extension Store {
    /// Each place's best verdict, by place id.
    var bestRatings: [String: Rating] {
        var best: [String: Rating] = [:]
        for v in visits where (best[v.place.id]?.rawValue ?? 0) < v.rating.rawValue { best[v.place.id] = v.rating }
        return best
    }
}
