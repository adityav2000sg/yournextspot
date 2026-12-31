import SwiftUI
import MapKit
import EventKit
import PassKit
import UserNotifications

// MARK: - Home, in Ember (docs/ember/EMBER.md, screens 01 and 03)
// The map is the screen. Search, filters and Tonight's pick float on glass over it; four round actions sit under it;
// then every section is its own shape: a photo row, a strip, a notification stack, a podium photo, decks, headlines, pills.

extension Rating {
    /// The verdict as a word on the page, hotter the better. Straw and ash are too pale for words, so those stay ink.
    var emberText: Color {
        switch self {
        case .never, .meh: Ember.ink2
        case .solid: Theme.coffeeText
        case .goBack, .obsessed: Ember.mark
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
                .accessibilityHint("Logs the place you're in, or asks which one")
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
        .modifier(RoundLabels(labels: [String(localized: "Log it"), String(localized: "Recommend"), String(localized: "Surprise"), String(localized: "Showdown")]))
    }
}

extension Visit {
    /// A photo of yours goes on its tile: from this visit, or another one there.
    @MainActor var hasPicture: Bool {
        (!CoverPrefs.shared.usesVenue(place.id) && photoFiles.first.flatMap(PhotoCache.thumb) != nil) || PlaceImages.shared.source(place) != nil
    }
}

/// A small tile about a visit: your photo with cream words on the fade. With no photo, a plain card with dark words and the
/// kind's mark, the same for every kind; there's no room on it for a map with Apple's name.
struct VisitTile<Words: View>: View {
    let visit: Visit
    /// Where the words start on a photo.
    var from: CGFloat
    var corner: CGFloat = Corner.card
    /// The mark stands at the top left; a tile whose words start there goes without.
    var mark = true
    @ViewBuilder var words: (_ pictured: Bool) -> Words
    @ObservedObject private var cover = CoverPrefs.shared
    @Environment(\.colorScheme) private var scheme
    /// Counts photos that came or went, so the tile looks again.
    @State private var looks = 0

    var body: some View {
        let pictured = looks >= 0 && visit.hasPicture
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        ZStack(alignment: .bottomLeading) {
            if pictured {
                Color.clear.overlay(VisitPhoto(visit: visit, corner: 0, words: from)).clipped()
            } else {
                Theme.ground.overlay(Ember.wash)
                if mark {
                    ExperienceIcon(experience: visit.place.experience, color: Ember.ink2).frame(width: 20, height: 20)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(16)
                }
            }
            words(pictured).padding(12)
        }
        .clipShape(shape)
        .overlay { if !pictured { shape.strokeBorder(Ember.line, lineWidth: 1) } }
        .environment(\.colorScheme, pictured ? .dark : scheme)
        .onReceive(PlaceImages.shared.changed) { id in if id == visit.place.id { looks += 1 } }
    }
}

/// A Lately tile: the name and verdict at its foot, who came at the top.
struct LatelyTile: View {
    let visit: Visit
    var elsewhere: String? = nil
    var body: some View {
        VisitTile(visit: visit, from: 0.42) { pictured in
            VStack(alignment: .leading, spacing: 4) {
                if let elsewhere { Text(elsewhere).scaledFont(13, .semibold, cap: 1.5).foregroundStyle(pictured ? Color.white.opacity(0.75) : Ember.ink2).lineLimit(1) }
                FullName(visit.place.name, step: .group).foregroundStyle(pictured ? Color.white : Ember.ink)
                HStack(spacing: 8) {
                    RatingMark(rating: visit.rating, size: 18)
                    Text(visit.rating.short).scaledFont(13, .semibold, cap: 1.8).foregroundStyle(pictured ? Ember.paper : Ember.ink).accessibilityLabel(visit.rating.word)
                }
            }
        }
        .frame(width: 132, height: 168)
        .overlay(alignment: .topTrailing) { VisitFaces(visit: visit).padding(12) }
        // A fixed tile: its type stops growing at the largest standard size, so the name still fits.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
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
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Every visit, day by day").font(Typo.headline).foregroundStyle(Ember.ink)
                    Spacer()
                    Text("\(store.visits.count)").font(.system(.subheadline, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink2)
                    Image(systemName: "chevron.right").scaledFont(12, .bold, cap: 1.35).foregroundStyle(Ember.ink3)
                }
                HStack(alignment: .bottom, spacing: 0) {
                    ForEach(Array(counts.enumerated()), id: \.offset) { _, n in
                        Capsule()
                            .fill(n == 0 ? Ember.ink.opacity(0.16) : Ember.yes)
                            .frame(width: 6, height: n == 0 ? 8 : n == 1 ? 28 : 48)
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
                .scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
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
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.deckA).frame(width: 112, height: 140).offset(y: -12)
                RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.deckB).frame(width: 124, height: 140).offset(y: -6)
                Group {
                    if !places.isEmpty {
                        ListCover(places: places)
                    } else {
                        RoundedRectangle(cornerRadius: Corner.card, style: .continuous).fill(Ember.yes)
                            .overlay(Image(systemName: icon).scaledFont(28, .semibold, cap: 1.35).foregroundStyle(.white.opacity(0.85)))
                    }
                }
                .frame(width: 136, height: 150)
                // The list says its own name first: read out, the places on its cover came before it.
                .accessibilityHidden(true)
                .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Corner.card, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
                .shadow(color: Ember.shadow.opacity(0.16), radius: 12, y: 6)
            }
            .padding(.top, 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                let n = count ?? places.count
                Text(progress?.line ?? (n == 0 ? String(localized: "Nothing yet") : String(localized: "\(n) spots"))).font(Typo.secondary).foregroundStyle(Ember.ink2)
                if let byline { Text(byline).font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.kicker).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .frame(width: 136, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A list's cover: the photos of its first spots, up to four. With no photos, what's on it, in dark words on a plain card.
private struct ListCover: View {
    let places: [Place]
    @State private var pictured: [Place] = []

    private var found: [Place] { Array(places.prefix(8).filter { PlaceImages.shared.source($0) != nil }.prefix(4)) }

    var body: some View {
        Group {
            switch pictured.count {
            case 0: names
            case 1: thumb(0, 280, 300)
            case 2: VStack(spacing: 2) { thumb(0, 280, 150); thumb(1, 280, 150) }   // design-ok: the seam between photos
            case 3: VStack(spacing: 2) { thumb(0, 280, 150); HStack(spacing: 2) { thumb(1, 140, 150); thumb(2, 140, 150) } }   // design-ok: the seam between photos
            default: VStack(spacing: 2) { HStack(spacing: 2) { thumb(0, 140, 150); thumb(1, 140, 150) }; HStack(spacing: 2) { thumb(2, 140, 150); thumb(3, 140, 150) } }   // design-ok: the seam between photos
            }
        }
        .background(Theme.ground)
        .onAppear { pictured = found }
        .onChange(of: places) { _, _ in pictured = found }
        .onReceive(PlaceImages.shared.changed) { id in
            if places.contains(where: { $0.id == id }) { withAnimation(Weight.fade) { pictured = found } }
        }
        .task(id: places.prefix(4).map(\.id)) {
            for p in places.prefix(4) { _ = await PlaceImages.shared.image(for: p, size: CGSize(width: 120, height: 120)) }
            if pictured != found { pictured = found }   // a photo of yours that's gone since: its spot's name again, not an empty square
        }
    }

    private func thumb(_ i: Int, _ w: CGFloat, _ h: CGFloat) -> some View {
        PlaceThumb(place: pictured[i], size: CGSize(width: w, height: h), corner: 0).frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
    }

    private var names: some View {
        Theme.ground.overlay(Ember.wash)
            .overlay(alignment: .bottomLeading) {
                ViewThatFits(in: .vertical) {
                    ForEach([3, 2, 1], id: \.self) { n in
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(places.prefix(n)) { Text($0.name).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
                .scaledFont(17, .semibold, cap: 1.2).foregroundStyle(Ember.ink).multilineTextAlignment(.leading)
                .padding(12)
            }
    }
}

extension EnvironmentValues {
    /// A page that leads with one line of its own (a spot's verdict) sets its other headings a step or two under it.
    @Entry var titleStep = TypoStep.section
}

/// A section title in Ember: Bricolage, with an optional count beside it.
struct EmberTitle: View {
    let title: String
    var count: String? = nil
    @Environment(\.titleStep) private var step
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).typo(step).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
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
    /// What it was last time, so the row under it doesn't come and go a moment after Home opens.
    @State private var notifications = (UserDefaults.standard.object(forKey: "alertsAllowed") as? Int).flatMap(UNAuthorizationStatus.init(rawValue:))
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
        UserDefaults.standard.set(notifications?.rawValue, forKey: "alertsAllowed")
    }

    var body: some View {
        let importing = ImportSuggestion.shows(store: store, queue: queue)
        let walking = !walk.enabled && (store.spotCount >= 1 || store.wantToGo.count >= 3) && !AppConfig.demo
        let bookings = calendar != .fullAccess && store.spotCount >= 1
        let alerts = notifications == .notDetermined || notifications == .denied
        let wallet = !walletAdded && session.user != nil && card.pass != nil && card.canAdd && !card.inWallet && !card.otherInWallet
        VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: String(localized: "Choose your card and icon"))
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
                                await Push.ask()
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
                        EmberRowLabel(icon: "figure.walk", title: String(localized: "Let Chili ask how it was"), subtitle: String(localized: "After you've been somewhere, plus a heads-up near your hit list"))
                    }
                    .buttonStyle(.row)
                }
                if wallet, let pass = card.pass {
                    EmberRowLabel(icon: "wallet.pass", title: String(localized: "Chili card in Wallet"), subtitle: String(localized: "Your eating type and spots, always on you")) {
                        AddPassToWalletButton([pass]) { ok in
                            if ok { withAnimation(Weight.fade) { walletAdded = true }; card.added() }
                        }
                        .addPassToWalletButtonStyle(.black)
                        .frame(width: 120, height: 38)
                    }
                }
                if !InviteReward.debugLocked, colours || store.friends.count >= InviteReward.goal {
                    Button { tryingColours = InviteReward.tryOn(store) } label: {
                        EmberRowLabel(icon: "paintpalette", title: String(localized: "Ember and Saffron"), subtitle: String(localized: "Unlocked card colours, yours for good")) {
                            HStack(spacing: -8) {
                                ForEach([CardPaint.ember, .saffron]) { p in
                                    Circle().fill(p.fill(for: nil)).frame(width: 26, height: 26)
                                        .overlay(Circle().strokeBorder(Ember.char, lineWidth: 2))
                                }
                            }
                            .accessibilityHidden(true)
                            EmberChevron()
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
