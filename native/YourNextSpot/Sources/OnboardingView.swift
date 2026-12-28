import SwiftUI
import MapKit
import EventKit
import UserNotifications

// MARK: - Onboarding, in Ember: seven beats, the magic first, questions never
//
//   1 hook (an ember map with spots igniting; your friend's face if their invite brought you)
//   2 bring them in (three glass doors: calendar, a pasted list, name a few)
//   3 rate (three cards, the heat slider)      4 which one wins? (up to three rounds)
//   5 reveal (counts, eating type, the metal card, your top three to share)
//   6 your people (friends at once if invited, else a code)
//   7 keep it safe (Apple, Google or later; the camera pulls back into Home's map)
//
// Restaurant, café or bar comes from the place itself, never a question. No notification prompt here: it's asked
// after your first real log (NudgeAsk, on the celebration screen). Location only when a screen needs it.
// Screenshots: -demo -onboarding -step <name>, names as in OnboardStep.

enum OnboardStep: String, CaseIterable {
    case welcome, bring, starter, rate, rank, reveal, diet, friends, save
    /// Position for the progress bar.
    var progress: Double { Double(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// A spot brought in during onboarding: from a calendar booking (with its date), a pasted list or a search.
struct OnboardFind: Identifiable, Equatable {
    let id: String
    let place: Place
    var date: Date = Calendar.current.startOfDay(for: .now)
    /// Already on your map (rated from the import screen, or demo data): shown and ranked, never logged twice.
    var logged = false
}

@MainActor private func buzz(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
    UIImpactFeedbackGenerator(style: style).impactOccurred()
}

struct OnboardingView: View {
    var onFinish: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session

    @State private var step: OnboardStep = OnboardStep(rawValue: Launch.value("-step") ?? "") ?? .welcome
    @State private var history: [OnboardStep] = []
    @State private var found: [OnboardFind] = []
    /// Best first, after "Which one wins?". At most three.
    @State private var podium: [Place] = []
    /// Your verdicts from the rate step, by place.
    @State private var ratings: [String: Rating] = [:]
    @State private var committed = Set<String>()
    @State private var mapped: [Place] = []
    @State private var signIn = false
    /// The last beat: the camera pulling back into Home's map before the cover goes.
    @State private var leaving = false

    /// One entry per place, the ones you've been to most first (several bookings at one spot say a lot).
    private var places: [Place] {
        var count: [String: Int] = [:], first: [String: Place] = [:], order: [String] = []
        for f in found {
            count[f.place.id, default: 0] += 1
            if first[f.place.id] == nil { first[f.place.id] = f.place; order.append(f.place.id) }
        }
        return order.enumerated().sorted { a, b in
            let ca = count[a.element]!, cb = count[b.element]!
            return ca != cb ? ca > cb : a.offset < b.offset
        }.compactMap { first[$0.element] }
    }

    var body: some View {
        ZStack {
            Theme.ground.ignoresSafeArea()
            VStack(spacing: 0) {
                if step != .welcome && step != .save { topBar.transition(.opacity) }
                page
                    .id(step)
                    .transition(.opacity)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { v in
                                if v.startLocation.x < 40 && v.translation.width > 80 && abs(v.translation.height) < 80 { back() }
                            }
                    )
            }
            // iPad: one centred column on the full-screen cover, not a stretched phone (the welcome map fills the screen).
            .readableColumn(step == .welcome ? .infinity : Pad.column)
        }
        .animation(.easeInOut(duration: 0.35), value: step)
        .sensoryFeedback(.selection, trigger: step)
        .onChange(of: session.user) { _, u in
            guard u != nil else { return }
            signIn = false
            // From the last step, or "I already have an account" on the first: your map comes back from the account.
            if step == .save { leave() } else if step == .welcome { finish() }
        }
        .sheet(isPresented: $signIn) { SignInSheet().presentationDetents([.height(300)]) }
        .task { prepareForScreenshot() }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 14) {
            // The passport is built by then: going back would log the same spots twice.
            IconCircle(icon: "chevron.left", label: String(localized: "Back"), size: 40) { back() }
                .opacity(step == .reveal ? 0 : 1)
                .disabled(step == .reveal)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Ember.ink.opacity(0.12))
                    Capsule().fill(Ember.fill)
                        .frame(width: max(10, g.size.width * step.progress / Double(OnboardStep.allCases.count - 1)))
                        .shadow(color: Ember.glow.opacity(0.6), radius: 6)
                }
            }
            .frame(height: 6)
            Color.clear.frame(width: 40, height: 40)
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 6)
        .animation(.easeInOut(duration: 0.4), value: step)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: HookStep(start: { go(.bring) }, signIn: { signIn = true })
        case .bring: BringStep(found: $found, places: places, next: {
                if places.isEmpty { go(.starter) } else { go(.rate) }
            })
        // Nothing brought in: the 60-second start, a grid of the city's well-known spots to tap, then a verdict each.
        case .starter: StarterFlow { been, verdicts in
                guard !been.isEmpty else { go(.diet); return }
                found = been.map { OnboardFind(id: $0.id, place: $0) }
                ratings.merge(verdicts) { _, new in new }
                // Your top three by verdict (ties keep the order you tapped), so the reveal has a podium without another round.
                podium = Array(been.enumerated().sorted { (verdicts[$0.element.id]?.rawValue ?? 0, -$0.offset) > (verdicts[$1.element.id]?.rawValue ?? 0, -$1.offset) }
                    .map(\.element).prefix(3))
                commit()
                go(.reveal)
            }
        case .rate: RateStep(pool: Array(places.prefix(3)), ratings: $ratings, next: {
                if places.count > 1 { go(.rank) } else { podium = Array(places.prefix(1)); commit(); go(.reveal) }
            })
        case .rank: RankStep(pool: Array(places.prefix(3)), ratings: ratings, podium: $podium, next: { commit(); go(.reveal) })
        case .reveal: RevealStep(places: mapped, podium: podium, next: { go(.diet) })
        case .diet: DietStep(next: { go(.friends) })
        case .friends: FriendsStep(next: { if session.user == nil { go(.save) } else { go(.save) } }, signIn: { signIn = true })
        case .save: SaveStep(count: mapped.count, places: mapped.isEmpty ? store.visits.map(\.place) : mapped, leaving: leaving,
                             signedIn: session.user != nil, done: leave)
        }
    }

    // MARK: Moving around

    private func go(_ next: OnboardStep?) {
        guard let next else { finish(); return }
        withAnimation(.easeInOut(duration: 0.35)) {
            history.append(step)
            step = next
        }
    }

    private func back() {
        guard step != .reveal else { return }
        let all = OnboardStep.allCases
        guard let prev = history.popLast() ?? all.firstIndex(of: step).flatMap({ $0 > 0 ? all[$0 - 1] : nil }) else { return }
        withAnimation(.easeInOut(duration: 0.35)) { step = prev == .reveal ? .diet : prev }
    }

    /// Puts what you brought in on your map. The three you rated get your verdicts; the rest Solid (you went, it
    /// was fine); any of them can change later. Calendar finds keep their booking's date, so the calendar marks them done.
    private func commit() {
        var rankedNext: [String: Int] = [:]
        var placedRank = Set<String>()
        // The podium goes in last, each at its place in its own list (each kind ranks apart, country by country).
        let ordered = found.filter { f in !podium.contains { $0.id == f.place.id } } + found.filter { f in podium.contains { $0.id == f.place.id } }
            .sorted { a, b in (podium.firstIndex { $0.id == a.place.id } ?? 0) < (podium.firstIndex { $0.id == b.place.id } ?? 0) }
        for f in ordered where !f.logged && !committed.contains(f.id) {
            committed.insert(f.id)
            let onPodium = podium.contains { $0.id == f.place.id }
            let r: Rating = ratings[f.place.id] ?? (onPodium ? .goBack : .solid)
            var position: Int?
            if onPodium, placedRank.insert(f.place.id).inserted {
                let shelf = RankStep.shelf(f.place)
                position = rankedNext[shelf, default: 0]
                rankedNext[shelf, default: 0] += 1
            }
            let v = Visit(id: UUID().uuidString.lowercased(), place: f.place, visitDate: f.date, moment: "",
                          rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
            store.log(v, rankPosition: position)
            RateQueue.shared.remove(f.place)
        }
        mapped = places
        if let busiest = Dictionary(grouping: mapped.filter { !$0.city.isEmpty }, by: \.city).max(by: { $0.value.count < $1.value.count })?.key {
            store.cityID = busiest
        }
    }

    /// The camera pulls back, then the cover fades into Home's map.
    private func leave() {
        guard !leaving else { return }
        withAnimation(.easeInOut(duration: 1.1)) { leaving = true }
        Task {
            try? await Task.sleep(for: .milliseconds(AppConfig.demo ? 0 : 1100))
            finish()
        }
    }

    private func finish() {
        Retention.schedule(spots: store.spotCount)
        CheckIn.schedule(visits: store.visits, spots: store.spotCount)
        onFinish()
    }

    /// For `-demo -onboarding -step X`: fill in what the earlier steps would have produced.
    private func prepareForScreenshot() {
        guard AppConfig.demo, step != .welcome else { return }
        var seen = Set<String>()
        let mine = store.visits.map(\.place).filter { (!DemoSpots.singapore || $0.city == "Singapore") && seen.insert($0.id).inserted }
        found = mine.prefix(step == .bring ? 9 : 6).map { OnboardFind(id: $0.id, place: $0, logged: true) }
        if step.progress > OnboardStep.rank.progress {
            podium = Array(places.prefix(3))
            mapped = places
        }
    }
}

// MARK: - 1. The hook

private struct HookStep: View {
    var start: () -> Void
    var signIn: () -> Void
    @State private var invite: InviteAsk? = HookStep.waiting
    @State private var inviter: String?
    /// The crew the link leads into, once the server has said.
    @State private var crew: CrewLinkInfo?
    @State private var mayPaste = false

    private static var waiting: InviteAsk? {
        AppConfig.demo && Launch.has("-crewInvite") ? InviteAsk(code: "DEMO", key: nil, crew: "demodemodemodemo") : InviteWaiting.ask
    }
    private var startTitle: String {
        if let c = crew?.crew { return String(localized: "Join \(c.name)") }
        guard invite != nil else { return String(localized: "Start my list") }
        return inviter.map { String(localized: "Join \($0)") } ?? String(localized: "Join them")
    }

    /// The spot the verdict card is showing; its pin glows on the map.
    @State private var focus = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let spots = IgnitingMap.spots
        ZStack(alignment: .bottom) {
            IgnitingMap(focus: focus % spots.count)
                .ignoresSafeArea()
                .overlay {
                    // Night falls from the top and pools under the words; an ember glow sits behind the card.
                    ZStack {
                        RadialGradient(colors: [Ember.glow.opacity(0.18), .clear], center: UnitPoint(x: 0.5, y: 0.62), startRadius: 10, endRadius: 300)
                        LinearGradient(stops: [.init(color: Theme.ground.opacity(0.85), location: 0), .init(color: .clear, location: 0.16),
                                               .init(color: .clear, location: 0.42), .init(color: Theme.ground.opacity(0.94), location: 0.64),
                                               .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                    }
                    .ignoresSafeArea().allowsHitTesting(false)
                }

            VStack(alignment: .leading, spacing: 0) {
                // The brand, small, up top.
                HStack(spacing: 9) {
                    Image("Logo").resizable().scaledToFit().frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("Chili").font(Typo.display(20)).foregroundStyle(Ember.ink)
                }
                .padding(.top, 6)

                Spacer(minLength: 12)


                VStack(alignment: .leading, spacing: 16) {
                    if let invite {
                        // Someone sent you: their face first.
                        HStack(spacing: 12) {
                            InviterFace(name: inviter, size: 44)
                            Text(inviter.map { String(localized: "\($0) saved you a seat") } ?? String(localized: "A friend saved you a seat")).font(.system(.headline)).foregroundStyle(Ember.ink)
                        }
                        .padding(.leading, 6).padding(.trailing, 18).frame(height: 56)
                        .glass(Capsule())
                        .transition(.opacity)
                        .task(id: invite) {
                            crew = nil
                            if let t = invite.crew, let c = await CrewLinkInfo.load(t) { inviter = c.first; crew = c } else { inviter = await InviterFace.name(invite.code) }
                        }
                    }
                    VStack(alignment: .leading, spacing: -6) {
                        Text("Never forget").foregroundStyle(Ember.ink)
                        Text("a good spot.").hotText()
                            .shadow(color: Ember.glow.opacity(0.5), radius: 22)
                    }
                    .font(Typo.display(56)).tracking(-2)
                    .minimumScaleFactor(0.8).lineLimit(1)
                    .accessibilityElement(children: .combine)
                    Text("The restaurants, cafés and bars you loved, ranked by you, in every city you've been.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    VStack(spacing: 6) {
                        EmberButton(title: startTitle, height: 58) { start() }
                        if invite == nil && mayPaste {
                            // A link copied from Messages before the install: one tap to bring it in.
                            PasteButton(payloadType: String.self) { strings in
                                guard let found = strings.lazy.compactMap({ InviteAsk(text: $0) }).first else { return }
                                Task { @MainActor in
                                    InviteWaiting.save(found)
                                    Attribution.noteInvite(found.code)
                                    buzz(.medium)
                                    withAnimation(.easeOut(duration: 0.4)) { invite = found }
                                }
                            }
                            .labelStyle(.titleAndIcon)
                            .buttonBorderShape(.capsule)
                            .tint(Ember.solidGlass)
                            .frame(height: 50)
                            .accessibilityLabel("Use my invite")
                        }
                        TextLink(title: String(localized: "I already have an account")) { signIn() }.frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin + 4)
            .padding(.bottom, 8)
            .readableColumn()   // iPad: the map fills the screen, the words and buttons keep to a column
        }
        // The hook is a poster: night in both modes, like the share cards (and the status bar with it).
        .sameInBothModes()
        .preferredColorScheme(.dark)
        // The link that opened Chili can land just after this screen does.
        .onReceive(NotificationCenter.default.publisher(for: InviteWaiting.changed).receive(on: RunLoop.main)) { _ in
            if invite != InviteWaiting.ask { withAnimation(.easeOut(duration: 0.4)) { invite = InviteWaiting.ask } }
        }
        .task {
            guard !AppConfig.demo, !still else { return }
            // The pins light first, then the verdicts start.
            try? await Task.sleep(for: .milliseconds(3600))
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(2600))
                withAnimation(.easeInOut(duration: 0.5)) { focus += 1 }
            }
        }
        .task {
            // Only ask iOS whether the clipboard might hold a link: nothing is read until you tap Paste.
            guard invite == nil, UIPasteboard.general.hasURLs || UIPasteboard.general.hasStrings else { return }
            if let found = try? await UIPasteboard.general.detectedPatterns(for: [\.probableWebURL]), found.contains(\.probableWebURL) {
                withAnimation(.easeOut(duration: 0.4)) { mayPaste = true }
            }
        }
    }
}

/// The friend who invited you: their initial in an ember circle. Their first name comes from the server.
struct InviterFace: View {
    let name: String?
    var size: CGFloat = 48
    var body: some View {
        Text(String((name ?? "").prefix(1)).uppercased().ifEmpty("+"))
            .font(.system(size: size * 0.42, weight: .bold, design: .rounded)).foregroundStyle(Ember.ink)
            .frame(width: size, height: size)
            .emberFill(Circle())
    }

    /// The first name behind an invite code, or nil (offline, or the server doesn't say yet).
    static func name(_ code: String) async -> String? {
        struct R: Decodable { let name: String? }
        let r: R? = try? await API.call("GET", "/invite/\(code.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? code)", timeout: 6)
        return r?.name?.split(separator: " ").first.map(String.init)
    }
}

/// A spot and its verdict, in glass: the whole app in one glance.
private struct VerdictCallout: View {
    let spot: IgnitingMap.Spot
    var body: some View {
        HStack(spacing: 12) {
            RatingMark(rating: spot.r, size: 44)
                .shadow(color: spot.r.color.opacity(0.6), radius: 12)
            VStack(alignment: .leading, spacing: 0) {
                Text("\(spot.name) · \(spot.e.single)").scaledFont(13, .semibold, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(1)
                Text(spot.r.word).font(Typo.display(30)).tracking(-1).hotText().lineLimit(1).minimumScaleFactor(0.6)
            }
            Spacer(minLength: 0)
        }
        .padding(.leading, 12).padding(.trailing, 16).padding(.vertical, 12)
        .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Ember.glow.opacity(0.35), radius: 26, y: 10)
        .accessibilityElement(children: .combine)
    }
}

/// A dark map of real spots, igniting one by one into ember pins. Nothing tilts, nothing zooms.
private struct IgnitingMap: View {
    var focus: Int? = nil
    struct Spot { let name: String; let lat: Double; let lng: Double; let e: Experience; let r: Rating }
    private static let london: [Spot] = [
        Spot(name: "Kiln", lat: 51.5126, lng: -0.1357, e: .restaurant, r: .obsessed),
        Spot(name: "Bar Termini", lat: 51.5140, lng: -0.1316, e: .bar, r: .obsessed),
        Spot(name: "Monmouth", lat: 51.5055, lng: -0.0910, e: .coffee, r: .goBack),
        Spot(name: "Prufrock", lat: 51.5197, lng: -0.1095, e: .coffee, r: .obsessed),
        Spot(name: "Satan's Whiskers", lat: 51.5303, lng: -0.0556, e: .bar, r: .goBack),
        Spot(name: "Brat", lat: 51.5246, lng: -0.0769, e: .restaurant, r: .obsessed),
        Spot(name: "St. JOHN", lat: 51.5203, lng: -0.1016, e: .restaurant, r: .goBack),
    ]
    private static let singapore: [Spot] = [
        Spot(name: "Burnt Ends", lat: 1.3053, lng: 103.8103, e: .restaurant, r: .obsessed),
        Spot(name: "Atlas", lat: 1.3005, lng: 103.8590, e: .bar, r: .obsessed),
        Spot(name: "Tiong Bahru Bakery", lat: 1.2840, lng: 103.8326, e: .coffee, r: .goBack),
        Spot(name: "Jigger & Pony", lat: 1.2770, lng: 103.8460, e: .bar, r: .goBack),
        Spot(name: "Labyrinth", lat: 1.2897, lng: 103.8555, e: .restaurant, r: .obsessed),
        Spot(name: "Common Man", lat: 1.2905, lng: 103.8380, e: .coffee, r: .solid),
    ]
    private static let tokyo: [Spot] = [
        Spot(name: "Den", lat: 35.6731, lng: 139.7125, e: .restaurant, r: .obsessed),
        Spot(name: "Bar Benfiddich", lat: 35.6905, lng: 139.6961, e: .bar, r: .obsessed),
        Spot(name: "Koffee Mameya", lat: 35.6672, lng: 139.7093, e: .coffee, r: .goBack),
        Spot(name: "Fuglen", lat: 35.6656, lng: 139.6929, e: .coffee, r: .obsessed),
        Spot(name: "New York Bar", lat: 35.6856, lng: 139.6907, e: .bar, r: .goBack),
        Spot(name: "Florilège", lat: 35.6669, lng: 139.7186, e: .restaurant, r: .solid),
    ]
    private static let newYork: [Spot] = [
        Spot(name: "Via Carota", lat: 40.7333, lng: -74.0036, e: .restaurant, r: .obsessed),
        Spot(name: "Attaboy", lat: 40.7194, lng: -73.9910, e: .bar, r: .obsessed),
        Spot(name: "Katz's", lat: 40.7223, lng: -73.9874, e: .restaurant, r: .goBack),
        Spot(name: "Devoción", lat: 40.7163, lng: -73.9645, e: .coffee, r: .obsessed),
        Spot(name: "Death & Co", lat: 40.7259, lng: -73.9843, e: .bar, r: .goBack),
        Spot(name: "Semma", lat: 40.7340, lng: -74.0003, e: .restaurant, r: .obsessed),
        Spot(name: "Dominique Ansel", lat: 40.7251, lng: -74.0030, e: .coffee, r: .solid),
    ]
    /// Singapore's spots for a phone set to Singapore (or Singapore's demo), else the nearest of Tokyo, New York and London.
    static let spots: [Spot] = {
        if DemoSpots.singapore { return singapore }
        let zone = TimeZone.current.identifier
        if zone.hasPrefix("Asia/") || zone.hasPrefix("Australia/") || zone.hasPrefix("Pacific/") { return tokyo }
        if zone.hasPrefix("America/") { return newYork }
        return london
    }()
    private let spots = IgnitingMap.spots
    @State private var lit = 0
    @Environment(\.accessibilityReduceMotion) private var still


    @State private var laidOut = 0

    var body: some View {
        let lats = spots.map(\.lat), lngs = spots.map(\.lng)
        let center = CLLocationCoordinate2D(latitude: (lats.max()! + lats.min()!) / 2 - (lats.max()! - lats.min()!) * 0.55, longitude: (lngs.max()! + lngs.min()!) / 2)
        let span = max(lats.max()! - lats.min()!, lngs.max()! - lngs.min()!) * 2.3
        MapReader { proxy in
            // The city at night in ember: the map is turned to charcoal and warmed, so nothing on it is blue or purple.
            // The pins sit above it at full colour.
            Map(initialPosition: .region(MKCoordinateRegion(center: center, span: .init(latitudeDelta: span, longitudeDelta: span))),
                interactionModes: [])
                .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
                .mapControlVisibility(.hidden)
                .saturation(0).contrast(1.25).brightness(-0.04)
                .colorMultiply(Ember.c(0xFFA77E))
                .onMapCameraChange(frequency: .onEnd) { _ in laidOut += 1 }
                .overlay {
                    GeometryReader { g in
                        let _ = laidOut
                        ZStack(alignment: .topLeading) {
                            ForEach(Array(spots.enumerated()), id: \.offset) { i, s in
                                if let pt = proxy.convert(CLLocationCoordinate2D(latitude: s.lat, longitude: s.lng), to: .local) {
                                    ZStack {
                                        // The spot the card is talking about: a soft ring of heat around its pin.
                                        Circle().fill(Ember.glow.opacity(0.45)).frame(width: 54, height: 54).blur(radius: 10)
                                            .opacity(focus == i ? 1 : 0)
                                        Circle().strokeBorder(Ember.c(0xFF8E5E), lineWidth: 2).frame(width: 34, height: 34)
                                            .opacity(focus == i ? 1 : 0)
                                        EmberPin(experience: s.e, rating: s.r).scaleEffect(1.25)
                                    }
                                    .opacity(i < lit ? 1 : 0)
                                    .scaleEffect(i < lit ? 1 : 0.6)
                                    .position(pt)
                                }
                            }
                            // The verdict, hanging over its pin like a map callout. It fades from spot to spot.
                            if let focus, spots.indices.contains(focus), focus < lit,
                               let pt = proxy.convert(CLLocationCoordinate2D(latitude: spots[focus].lat, longitude: spots[focus].lng), to: .local) {
                                let w: CGFloat = min(270, g.size.width - 40)
                                VerdictCallout(spot: spots[focus])
                                    .frame(width: w)
                                    .position(x: min(max(pt.x, w / 2 + 20), g.size.width - w / 2 - 20), y: pt.y - 66)
                                    .id(focus)
                                    .transition(.opacity)
                            }
                        }
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                        .animation(.easeInOut(duration: 0.5), value: focus)
                    }
                }
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            laidOut += 1
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger: lit)
        .task {
            if AppConfig.demo || still { lit = spots.count; return }
            try? await Task.sleep(for: .milliseconds(500))
            for i in 1...spots.count {
                withAnimation(.spring(duration: 0.5, bounce: 0.35)) { lit = i }
                try? await Task.sleep(for: .milliseconds(420))
            }
        }
    }
}

// MARK: - 2. Bring your spots in

private struct BringStep: View {
    @Binding var found: [OnboardFind]
    let places: [Place]
    var next: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var calendar = CalendarWatch.shared
    @StateObject private var search = PlaceSearch()
    @State private var mode: Mode = .choose
    @State private var calendarOff = false
    @State private var usingCalendar = false
    @State private var importing = false
    @State private var importingBeli = false
    @State private var before: (visits: Set<String>, queued: Set<String>) = ([], [])
    @State private var shownCount = 0
    @FocusState private var focused: Bool

    enum Mode { case choose, calendar, search }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Bring them in").kicker()
                Text(mode == .search ? "Name a few you love." : "Where are your spots now?")
                    .font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text(mode == .search ? "Anywhere in the world. The first ones that come to mind are usually the right ones."
                                     : "Chili works out what's a restaurant, a café or a bar.")
                    .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Theme.margin + 4).padding(.top, 18)

            if !found.isEmpty {
                FindsMap(places: places, count: shownCount)
                    .frame(height: mode == .search ? 150 : 210)
                    .padding(.horizontal, Theme.margin).padding(.top, 16)
                    .transition(.opacity)
            }

            if mode == .search {
                searchPanel
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        // Three glass doors, side by side: each one a way in.
                        HStack(spacing: 10) {
                            door(icon: "calendar", title: String(localized: "My calendar"), busy: calendar.scanning, action: checkCalendar)
                            door(icon: "doc.on.clipboard", title: String(localized: "Paste a list"), busy: false) {
                                before = (Set(store.visits.map(\.place.id)), Set(RateQueue.shared.places.map(\.id)))
                                importing = true
                            }
                            door(icon: "magnifyingglass", title: String(localized: "Name a few"), busy: false) {
                                withAnimation(.easeInOut(duration: 0.3)) { mode = .search }
                                focused = true
                            }
                        }
                        Text(calendarLine).scaledFont(14, cap: 1.8).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true).contentTransition(.opacity)
                            .padding(.horizontal, 4)
                        // Your rankings live somewhere else: bring the whole list, scores and order.
                        Button {
                            buzz()
                            before = (Set(store.visits.map(\.place.id)), Set(RateQueue.shared.places.map(\.id)))
                            importingBeli = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "list.number").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ember)
                                    .frame(width: 36, height: 36).background(Ember.ember.opacity(0.12), in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Coming from Beli?").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                    Text("Bring your list with its scores and order.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                                Spacer(minLength: 0)
                                EmberChevron()
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                            .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.pressable)
                    }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 16)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }

            VStack(spacing: 4) {
                StepButton(title: places.isEmpty ? String(localized: "Bring in at least one") : String(localized: "Put \(places.count) on my map"), enabled: !places.isEmpty) { next() }
                TextLink(title: mode == .search ? String(localized: "Other ways to bring them in") : String(localized: "Skip for now")) {
                    if mode == .search { withAnimation(.easeInOut(duration: 0.3)) { mode = .choose } } else { next() }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .animation(.easeInOut(duration: 0.3), value: found.isEmpty)
        .onChange(of: places.count, initial: true) { _, n in
            withAnimation(.snappy) { shownCount = n }
        }
        .onReceive(calendar.$unlogged) { bookings in
            guard usingCalendar else { return }
            let have = Set(found.map(\.id))
            let new = bookings.filter { !have.contains("cal-" + $0.id) }
            guard !new.isEmpty else { return }
            withAnimation(.easeOut(duration: 0.5)) {
                found += new.reversed().map { OnboardFind(id: "cal-" + $0.id, place: $0.place, date: $0.date) }
            }
        }
        .sheet(isPresented: $importing, onDismiss: collectImport) { ImportHistoryView() }
        .sheet(isPresented: $importingBeli, onDismiss: collectImport) { ImportHistoryView(startWithBeli: true) }
        .sensoryFeedback(.increase, trigger: shownCount)
    }

    private var calendarLine: String {
        if calendarOff { return String(localized: "Calendar's off for Chili. Try a list, or name a few.") }
        if calendar.scanning { return calendar.total > 0 ? String(localized: "Looking through \(calendar.total) events. Keep going whenever you like.") : String(localized: "Looking through your calendar.") }
        if mode == .calendar { return places.isEmpty ? String(localized: "No bookings found. Try a list, or name a few.") : String(localized: "Done. The rest turn up on Home as we find them.") }
        return String(localized: "Bookings you've made, found on your phone. Nothing leaves it.")
    }

    private func checkCalendar() {
        mode = .calendar
        usingCalendar = true
        calendarOff = false
        Task {
            if EKEventStore.authorizationStatus(for: .event) == .fullAccess {
                await CalendarWatch.shared.scan(store: store)
            } else {
                await CalendarWatch.shared.connect(store: store)
            }
            if EKEventStore.authorizationStatus(for: .event) != .fullAccess { calendarOff = true; mode = .choose; return }
            // Anything found on an earlier look is already here.
            let have = Set(found.map(\.id))
            let old = calendar.unlogged.filter { !have.contains("cal-" + $0.id) }
            withAnimation(.easeOut(duration: 0.5)) {
                found += old.map { OnboardFind(id: "cal-" + $0.id, place: $0.place, date: $0.date) }
            }
        }
    }

    /// After the import screen: what it queued to rate (new), and anything you rated there (already logged).
    private func collectImport() {
        var add: [OnboardFind] = []
        for p in RateQueue.shared.places where !before.queued.contains(p.id) {
            add.append(OnboardFind(id: "imp-" + p.id, place: p))
        }
        for v in store.visits where !before.visits.contains(v.place.id) && !add.contains(where: { $0.place.id == v.place.id }) {
            add.append(OnboardFind(id: "imp-" + v.id, place: v.place, date: v.visitDate, logged: true))
        }
        let have = Set(found.map(\.id))
        withAnimation(.easeOut(duration: 0.5)) { found += add.filter { !have.contains($0.id) } }
    }

    /// A tall glass door: icon on top, the way in under it.
    private func door(icon: String, title: String, busy: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    if busy { ProgressView().tint(Ember.ink) } else {
                        Image(systemName: icon).scaledFont(20, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                    }
                }
                .frame(width: 44, height: 44).emberFill(Circle(), glow: false)
                Spacer(minLength: 24)
                Text(title).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .glass(RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.pressable)
    }

    private var searchPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ember.ink2)
                TextField("Search restaurants, cafés, bars", text: $search.query)
                    .font(Typo.body).focused($focused).submitLabel(.search).autocorrectionDisabled()
                if search.loading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 18).frame(height: 50)
            .glass(Capsule())
            .padding(.horizontal, Theme.margin).padding(.top, 14)

            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(search.items.prefix(12).enumerated()), id: \.offset) { i, item in
                        let p = Place(item: item)
                        let on = found.contains { $0.place.id == p.id }
                        Button {
                            buzz()
                            withAnimation(.easeOut(duration: 0.4)) {
                                if on { found.removeAll { $0.place.id == p.id && !$0.logged } } else { found.append(OnboardFind(id: "s-" + p.id, place: p)) }
                            }
                        } label: {
                            HStack(spacing: 12) {
                                PlaceThumb(place: p, item: item, size: CGSize(width: 100, height: 100), corner: 10)
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1)
                                    Text([p.subtitle, p.city].filter { !$0.isEmpty }.joined(separator: ", "))
                                        .font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark" : "plus")
                                    .scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ink)
                                    .accessibilityHidden(true)
                                    .frame(width: 34, height: 34)
                                    .background { if on { Circle().fill(Ember.fill) } else { Circle().fill(Ember.ink.opacity(0.08)) } }
                                    .contentTransition(.symbolEffect(.replace))
                            }
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { Hairline() }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        .modifier(StaggerIn(index: i, step: 0.03))
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

/// Your spots landing on a small map: the first few as their photos, the rest as pins, with the running count.
private struct FindsMap: View {
    let places: [Place]
    let count: Int
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $camera) {
            ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                    // Photos for the first six only: each is a Google photo, and those are rationed.
                    if i < 6 { PhotoPin(place: p) } else { EmberPin(experience: p.experience, rating: .goBack, breathe: false) }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("We found").font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink2)
                Text("\(count)").font(Typo.display(22)).hotText().contentTransition(.numericText(value: Double(count)))
                Text(countWord(count, String(localized: "\(count) places"))).font(Typo.secondary.weight(.medium)).foregroundStyle(Ember.ink2)
            }
            .padding(.horizontal, 14).frame(height: 40)
            .glass(Capsule(), dark: true)
            .padding(12)
        }
        .onChange(of: places.map(\.id), initial: true) { _, _ in
            withAnimation(.easeInOut(duration: 0.6)) { camera = .region(RevealStep.region(places)) }
        }
    }
}

private struct PhotoPin: View {
    let place: Place
    @State private var on = false
    var body: some View {
        PlaceThumb(place: place, size: CGSize(width: 90, height: 90), corner: 22, hero: true)
            .frame(width: 40, height: 40)
            // Under the photo while it loads, or if there isn't one: the spot's colour and icon, never an empty ring.
            .background { Pin(experience: place.experience).frame(width: 40, height: 40).background(place.experience.color, in: Circle()) }
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Ember.c(0xFF8E5E), lineWidth: 2.5))
            .shadow(color: Ember.glow.opacity(0.55), radius: 8)
            .opacity(on ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.5)) { on = true } }
    }
}

// MARK: - 3. Rate them

/// Your first three, one card at a time: the photo, the name, and the heat slider. Solid turns into Obsessed under
/// your thumb.
private struct RateStep: View {
    let pool: [Place]
    @Binding var ratings: [String: Rating]
    var next: () -> Void
    @State private var i = 0

    var body: some View {
        if pool.indices.contains(i) {
            let p = pool[i]
            StepScaffold(kicker: pool.count > 1 ? String(localized: "\(i + 1) of \(pool.count)") : String(localized: "Your verdict"), title: String(localized: "How good is \(p.name)?"),
                         text: String(localized: "Every spot gets a verdict. Slide it.")) {
                VStack(alignment: .leading, spacing: 18) {
                    PlaceThumb(place: p, size: CGSize(width: 700, height: 500), corner: 28, hero: true)
                        .frame(height: 230).frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .overlay(alignment: .bottomLeading) {
                            Text([loc(p.experience.single), p.areaName ?? p.city].filter { !$0.isEmpty }.joined(separator: " · "))
                                .scaledFont(13, .semibold, cap: 1.8).foregroundStyle(Ember.ink)
                                .padding(.horizontal, 12).frame(height: 30).glass(Capsule(), shadow: false).padding(12)
                        }
                    RatingSlider(rating: Binding(get: { ratings[p.id] ?? .goBack }, set: { ratings[p.id] = $0 }))
                }
                .id(p.id)
                .transition(.opacity)
            } footer: {
                PrimaryButton(title: i + 1 < pool.count ? String(localized: "Next") : pool.count > 1 ? String(localized: "Which one wins?") : String(localized: "Build my passport")) {
                    buzz(.medium)
                    if ratings[p.id] == nil { ratings[p.id] = .goBack }
                    if i + 1 < pool.count { withAnimation(.easeInOut(duration: 0.3)) { i += 1 } } else { next() }
                }
            }
            .animation(.easeInOut(duration: 0.3), value: i)
        }
    }
}

// MARK: - 3. Which one wins?

/// How Chili ranks, taught by doing it: two of your spots, tap the better one. Three spots take up to three rounds.
/// The verdicts were set on the step before, so only spots of one kind, in one country, with the same verdict are asked
/// about; the rest fall into place by verdict.
private struct RankStep: View {
    let pool: [Place]
    let ratings: [String: Rating]
    @Binding var podium: [Place]
    var next: () -> Void

    @State private var sorted: [Place] = []
    @State private var waiting: [Place] = []
    @State private var lo = 0
    @State private var hi = 0
    @State private var picked: String?
    @State private var started = false
    @State private var round = 1

    private var challenger: Place? { waiting.first }
    /// The ones already in order that the challenger can fairly be compared with, best first.
    private var rivals: [Place] { challenger.map { c in sorted.filter { alike($0, c) } } ?? [] }
    private var rival: Place? { let r = rivals; return lo < hi && r.indices.contains((lo + hi) / 2) ? r[(lo + hi) / 2] : nil }
    /// Kind and country: each has a ranking of its own.
    static func shelf(_ p: Place) -> String { p.experience.rawValue + "|" + Store.shared.countryKey(p) }
    private func verdict(_ p: Place) -> Int { (ratings[p.id] ?? .goBack).rawValue }
    private func alike(_ a: Place, _ b: Place) -> Bool { verdict(a) == verdict(b) && Self.shelf(a) == Self.shelf(b) }
    /// Three alike take up to three rounds, two take one.
    private var rounds: Int {
        Dictionary(grouping: pool) { "\(verdict($0))|" + Self.shelf($0) }.values.reduce(0) { $0 + ($1.count == 3 ? 3 : $1.count - 1) }
    }
    /// The next one up. Nobody to compare it with: straight in, under everything with as good a verdict.
    private func deal() {
        while let c = challenger {
            lo = 0; hi = rivals.count
            if hi > 0 { return }
            sorted.insert(c, at: sorted.firstIndex { verdict($0) < verdict(c) } ?? sorted.count)
            waiting.removeFirst()
        }
    }
    private var deciding: Bool { challenger != nil && rival != nil }

    var body: some View {
        Group {
            if deciding, let a = challenger, let b = rival {
                StepScaffold(kicker: String(localized: "Round \(round) of \(max(round, rounds))"), title: String(localized: "Which one wins?"),
                             text: String(localized: "Tap the one you'd go back to first. This is how Chili ranks your spots.")) {
                    HStack(spacing: 12) {
                        contender(b)
                        contender(a)
                    }
                    .id(a.id + b.id)
                    .transition(.opacity)
                } footer: { EmptyView() }
            } else if sorted.count == pool.count, !pool.isEmpty {
                // Settled: the podium, then on.
                StepScaffold(kicker: String(localized: "Your top \(sorted.count)"), title: String(localized: "That's the order."), text: String(localized: "You can always change it later, a round at a time.")) {
                    VStack(spacing: 0) {
                        ForEach(Array(sorted.enumerated()), id: \.element.id) { i, p in
                            HStack(spacing: 14) {
                                Text("\(i + 1)").font(Typo.display(i == 0 ? 44 : 30)).tracking(-1)
                                    .foregroundStyle(i == 0 ? AnyShapeStyle(Ember.hot) : AnyShapeStyle(Ember.ink3)).frame(width: 40, alignment: .leading)
                                PlaceThumb(place: p, size: CGSize(width: 120, height: 120), corner: 14).frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                Text(p.name).font(.system(.headline)).foregroundStyle(Ember.ink).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 12)
                            .overlay(alignment: .bottom) { if i < sorted.count - 1 { Hairline() } }
                            .staggerIn(i, step: 0.08)
                        }
                    }
                } footer: {
                    PrimaryButton(title: String(localized: "Build my passport")) { podium = sorted; next() }
                }
                .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.35), value: sorted.map(\.id))
        .onChange(of: pool.map(\.id), initial: true) { _, _ in
            guard !started, !pool.isEmpty else { return }
            started = true
            sorted = Array(pool.prefix(1))
            waiting = Array(pool.dropFirst())
            deal()
        }
    }

    private func contender(_ p: Place) -> some View {
        Button { choose(p) } label: {
            VStack(alignment: .leading, spacing: 10) {
                PlaceThumb(place: p, size: CGSize(width: 400, height: 520), corner: 22, hero: true)
                    .frame(maxWidth: .infinity).frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                Text(p.name).font(Typo.display(21)).tracking(-0.4).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text([loc(p.experience.single), p.areaName ?? p.city].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(Typo.caption).foregroundStyle(Ember.ink2).lineLimit(1)
            }
            .padding(.bottom, 6)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .overlay(alignment: .top) {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Ember.c(0xFF8E5E), lineWidth: picked == p.id ? 3 : 0)
                    .frame(height: 260)
                    .shadow(color: Ember.glow.opacity(picked == p.id ? 0.8 : 0), radius: 16)
            }
            .opacity(picked != nil && picked != p.id ? 0.45 : 1)
        }
        .buttonStyle(.pressable)
        .disabled(picked != nil)
    }

    /// One step of a binary insertion: the challenger beats the rival (moves up) or doesn't (moves down).
    private func choose(_ p: Place) {
        guard let a = challenger, rival != nil else { return }
        withAnimation(.easeOut(duration: 0.2)) { picked = p.id }
        Task {
            try? await Task.sleep(for: .milliseconds(380))
            let mid = (lo + hi) / 2
            if p.id == a.id { hi = mid } else { lo = mid + 1 }
            if lo >= hi {
                let r = rivals
                let at = lo < r.count ? sorted.firstIndex { $0.id == r[lo].id } : r.last.flatMap { l in sorted.firstIndex { $0.id == l.id } }.map { $0 + 1 }
                sorted.insert(a, at: at ?? sorted.count)
                Haptics.ranked()
                waiting.removeFirst()
                deal()
            }
            picked = nil
            if deciding { round += 1 }
        }
    }
}

// MARK: - 4. Your passport builds itself

private struct RevealStep: View {
    let places: [Place]
    let podium: [Place]
    var next: () -> Void
    @State private var count = 0
    @State private var cityCount = 0
    @State private var areaCount = 0
    @State private var mixOn = false
    @State private var typeOn = false
    @State private var cardOn = false
    @EnvironmentObject var session: Session

    private var cities: Int { Set(places.map(\.city).filter { !$0.isEmpty }).count }
    private var areas: Int { Set(places.compactMap { p in p.areaName.map { p.cityKey + "|" + $0 } }).count }
    private var mix: [(Experience, Int)] {
        Experience.allCases.map { e in (e, places.filter { $0.experience == e }.count) }
    }
    private var type: (String, String) { Self.earlyType(places) }
    /// A 4.7" iPhone (SE): a smaller number and card, so the whole card sits above Keep going.
    private var compact: Bool { UIScreen.main.bounds.height < 700 }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 12 : 18) {
                    Text("Your passport").kicker()
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(count)").font(Typo.display(compact ? 72 : 96)).tracking(-3).hotText()
                            .shadow(color: Ember.glow.opacity(0.45), radius: 24)
                            .contentTransition(.numericText(value: Double(count)))
                        Text(countWord(count, String(localized: "\(count) spots on\nyour map"))).font(Typo.display(24)).lineSpacing(-2).foregroundStyle(Ember.ink)
                    }
                    HStack(spacing: 24) {
                        stat(cityCount, countWord(cities, String(localized: "\(cities) cities")))
                        stat(areaCount, countWord(areas, String(localized: "\(areas) neighbourhoods")))
                    }
                    mixBar
                    VStack(alignment: .leading, spacing: 14) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Your eating type, so far").kicker()
                            Text(type.0).font(Typo.display(30)).tracking(-0.8).foregroundStyle(Ember.ink)
                            if !compact { Text(type.1).font(Typo.body).foregroundStyle(Ember.ink2) }
                        }
                        MetalCard(a: Self.archetype(places), name: session.user?.displayName?.split(separator: " ").first.map(String.init) ?? "",
                                  number: String(localized: "\(places.count) spots"))
                            // Drawn at full size and scaled down (its type is laid out for a wide card), small enough that the
                            // whole card sits above Keep going, on the smallest iPhone too.
                            .frame(width: 340, height: 340 / 1.586)
                            .scaleEffect(compact ? 0.56 : 0.72)
                            .frame(width: 340 * (compact ? 0.56 : 0.72), height: 340 / 1.586 * (compact ? 0.56 : 0.72))
                            .frame(maxWidth: .infinity)
                        Text(session.user == nil ? "It goes in Apple Wallet once you're signed in." : "Add it to Apple Wallet from your Passport.")
                            .scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink3).frame(maxWidth: .infinity)
                    }
                    .opacity(typeOn ? 1 : 0)
                    if !podium.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            TopThreeCard(podium: podium, fixed: false)
                            if let img = Self.render(podium) {
                                ShareLink(item: Image(uiImage: img), preview: SharePreview("My top three, so far", image: Image(uiImage: img))) {
                                    Label("Share my top three", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(GlassButtonStyle(height: 50, wide: true))
                            }
                        }
                        .opacity(cardOn ? 1 : 0)
                    }
                }
                .foregroundStyle(Ember.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin + 4).padding(.top, 18).padding(.bottom, 16)
                .aura(0.5, size: 460)
            }
            .scrollIndicators(.hidden)
            // What's below scrolls softly under the button: the ground fades up behind it over 80pt.
            .safeAreaInset(edge: .bottom, spacing: 0) {
                PrimaryButton(title: String(localized: "Keep going")) { next() }
                    .padding(.horizontal, Theme.margin).padding(.bottom, 8).padding(.top, 24)
                    .background {
                        LinearGradient(stops: [.init(color: Theme.ground.opacity(0), location: 0), .init(color: Theme.ground, location: 0.4)],
                                       startPoint: .top, endPoint: .bottom)
                            .padding(.top, -56)
                            .ignoresSafeArea(edges: .bottom)
                            .allowsHitTesting(false)
                    }
            }
        }
        .task(id: places.count) {
            if AppConfig.demo { count = places.count; cityCount = cities; areaCount = areas; mixOn = true; typeOn = true; cardOn = true; return }
            let n = places.count
            for i in 0...n {
                withAnimation(.snappy) { count = i }
                try? await Task.sleep(for: .milliseconds(n > 20 ? 35 : 80))
            }
            for i in 0...cities { withAnimation(.snappy) { cityCount = i }; try? await Task.sleep(for: .milliseconds(120)) }
            for i in 0...areas { withAnimation(.snappy) { areaCount = i }; try? await Task.sleep(for: .milliseconds(70)) }
            withAnimation(.easeOut(duration: 0.8)) { mixOn = true }
            try? await Task.sleep(for: .milliseconds(600))
            withAnimation(.easeOut(duration: 0.6)) { typeOn = true }
            buzz(.medium)
            try? await Task.sleep(for: .milliseconds(500))
            withAnimation(.easeOut(duration: 0.6)) { cardOn = true }
        }
        .sensoryFeedback(.increase, trigger: count)
    }

    private var mixBar: some View {
        let total = max(1, places.count)
        return VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                HStack(spacing: 3) {
                    ForEach(mix.filter { $0.1 > 0 }, id: \.0) { e, n in
                        Capsule().fill(e == .restaurant ? AnyShapeStyle(Ember.fill) : e == .coffee ? AnyShapeStyle(Ember.c(0xFFB25E)) : AnyShapeStyle(Ember.c(0x9E1B2C)))
                            .frame(width: max(8, (g.size.width - 6) * CGFloat(n) / CGFloat(total) * (mixOn ? 1 : 0.02)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                ForEach(mix.filter { $0.1 > 0 }, id: \.0) { e, n in
                    HStack(spacing: 5) {
                        Circle().fill(e == .restaurant ? Ember.c(0xF0433A) : e == .coffee ? Ember.c(0xFFB25E) : Ember.c(0x9E1B2C)).frame(width: 8, height: 8)
                        Text(e.counted(n)).font(Typo.caption).opacity(0.8)
                    }
                }
            }
            .opacity(mixOn ? 1 : 0)
        }
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n)").font(Typo.display(26)).contentTransition(.numericText(value: Double(n)))
            Text(label).font(Typo.secondary).opacity(0.7)
        }
    }

    /// A first guess from the mix, before the server has enough to name your real eating type.
    static func earlyType(_ places: [Place]) -> (String, String) {
        let n = Double(max(1, places.count))
        let share = { (e: Experience) in Double(places.filter { $0.experience == e }.count) / n }
        if places.count >= 2, share(.bar) >= 0.5 { return (String(localized: "The Night Owl"), String(localized: "Always knows where the second round is.")) }
        if places.count >= 2, share(.coffee) >= 0.5 { return (String(localized: "The Café Regular"), String(localized: "On first-name terms with a barista or three.")) }
        if share(.restaurant) >= 0.7 { return (String(localized: "The Table Hunter"), String(localized: "Has the booking before anyone asks.")) }
        return (String(localized: "The All-Rounder"), String(localized: "Coffee at nine, a table at eight, a nightcap after."))
    }

    /// The metal card's colour for the early read, from the server's own palette.
    static func archetype(_ places: [Place]) -> ArchetypeStore.Archetype {
        let t = earlyType(places)
        let key = t.0 == String(localized: "The Night Owl") ? "night" : t.0 == String(localized: "The Café Regular") ? "cafe"
            : t.0 == String(localized: "The Table Hunter") ? "street" : "cocktail"
        return ArchetypeStore.Archetype(key: key, title: t.0, line: t.1, mix: nil, facts: nil, card: nil)
    }

    @MainActor static func render(_ podium: [Place]) -> UIImage? {
        let r = ImageRenderer(content: TopThreeCard(podium: podium, fixed: true).frame(width: 360, height: 450))
        r.scale = 3
        return r.uiImage
    }

    /// Frames the busiest city, so one trip abroad doesn't zoom the map out to the whole planet.
    static func region(_ places: [Place]) -> MKCoordinateRegion {
        let groups = Dictionary(grouping: places, by: \.city)
        let main = groups.max { $0.value.count < $1.value.count }?.value ?? places
        guard !main.isEmpty else { return MKCoordinateRegion(center: .init(latitude: 51.51, longitude: -0.12), span: .init(latitudeDelta: 0.2, longitudeDelta: 0.2)) }
        let lats = main.map(\.lat), lngs = main.map(\.lng)
        let span = max(0.03, max(lats.max()! - lats.min()!, lngs.max()! - lngs.min()!) * 1.6)
        return MKCoordinateRegion(center: .init(latitude: (lats.max()! + lats.min()!) / 2, longitude: (lngs.max()! + lngs.min()!) / 2),
                                  span: .init(latitudeDelta: span, longitudeDelta: span))
    }
}

/// "My top three, so far": char with an ember glow, cream type, the winner in hot ember. On screen and as the picture you share.
private struct TopThreeCard: View {
    let podium: [Place]
    let fixed: Bool
    private let cream = Color(uiColor: UIColor(hex: 0xF6EEE6))
    private func display(_ s: CGFloat) -> Font { fixed ? Typo.fixedDisplay(s) : Typo.display(s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image("Logo").resizable().scaledToFill().frame(width: 26, height: 26).accessibilityHidden(true)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("chili").font(display(18))
                Spacer()
            }
            Text("My top three,\nso far").font(display(30)).lineSpacing(-4)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(podium.prefix(3).enumerated()), id: \.element.id) { i, p in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(display(i == 0 ? 34 : 26)).frame(width: 30, alignment: .leading)
                            .foregroundStyle(i == 0 ? AnyShapeStyle(Ember.hot) : AnyShapeStyle(cream.opacity(0.5)))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(display(21)).lineLimit(1).minimumScaleFactor(0.7)
                            Text([loc(p.experience.single), p.areaName ?? p.city].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(fixed ? .system(size: 13) : Typo.caption).opacity(0.65).lineLimit(1)
                        }
                    }
                }
            }
            if fixed { Spacer(minLength: 0) }
        }
        .foregroundStyle(cream)
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background {
            ZStack(alignment: .bottomTrailing) {
                Ember.char
                Circle().fill(Ember.glow.opacity(0.45)).frame(width: 260, height: 260).blur(radius: 70).offset(x: 80, y: 80)
            }
            .clipShape(RoundedRectangle(cornerRadius: fixed ? 0 : 28, style: .continuous))
        }
        .overlay { if !fixed { RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Ember.line, lineWidth: 1) } }
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - 4b. What you eat (skippable)

private struct DietStep: View {
    var next: () -> Void
    @ObservedObject private var diet = Dietary.shared
    var body: some View {
        StepScaffold(kicker: String(localized: "Your taste"), title: String(localized: "Anything you don't eat?"),
                     text: String(localized: "Pick any that apply and picks lean your way. Nothing picked means anything goes.")) {
            DietaryChips()
        } footer: {
            PrimaryButton(title: String(localized: "Continue")) { next() }
            TextLink(title: String(localized: "Skip for now")) { next() }.frame(maxWidth: .infinity, minHeight: 44)
        }
    }
}

// MARK: - 5. Friends

private struct FriendsStep: View {
    var next: () -> Void
    var signIn: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @StateObject private var contacts = FindFriendsModel()
    @State private var wantContacts = false
    @State private var code = ""
    @State private var codeNote: String?
    @FocusState private var typing: Bool

    /// The invite that brought you here, if one did. Read once: accepting it clears it, and this page stays put.
    @State private var invite: InviteAsk? = AppConfig.demo && Launch.has("-crewInvite") ? InviteAsk(code: "DEMO", key: nil, crew: "demodemodemodemo") : InviteWaiting.ask
    @State private var inviter: String?
    @State private var crew: CrewLinkInfo?
    @State private var befriended = false
    @State private var joined = false

    private var invitedTitle: String {
        if let c = crew?.crew { return joined ? String(localized: "You're in the \(c.name) crew.") : String(localized: "Join \(c.name)") }
        return inviter.map { String(localized: "\($0)'s already here.") } ?? String(localized: "Your friend's already here.")
    }
    private var invitedText: String {
        if let c = crew?.crew, !befriended {
            let who = crew?.first ?? String(localized: "Your friend")
            return session.user == nil ? String(localized: "You'll be in the moment you're signed in: friends with \(who), with a shared list, a map and whose turn it is to pick.")
                                       : String(localized: "Getting you into \(c.name)…")
        }
        if joined { return String(localized: "A shared list, a map of where you've all been, and whose turn it is to pick.") }
        return session.user == nil ? String(localized: "You'll be friends the moment you're signed in. Their spots, verdicts and the where-should-we-go debate, all here.")
                                   : befriended ? String(localized: "You're friends now. Their spots are on your map.") : String(localized: "Making you friends…")
    }

    var body: some View {
        if let invite {
            // Invited: you're friends with whoever sent it, no code to type.
            StepScaffold(kicker: String(localized: "Your people"), title: invitedTitle, text: invitedText) {
                HStack(spacing: -16) {
                    InviterFace(name: inviter, size: 84)
                    MyFace(size: 84).overlay(Circle().strokeBorder(Theme.ground, lineWidth: 4))
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)
                .aura(0.6, size: 300)
                // One invite waits at a time: a typed code would push the crew's out.
                if invite.crew == nil { codeCard }
            } footer: {
                PrimaryButton(title: String(localized: "Continue")) { next() }
            }
            .task {
                if let t = invite.crew, let c = await CrewLinkInfo.load(t) { inviter = c.first; crew = c } else { inviter = await InviterFace.name(invite.code) }
                guard session.user != nil, !befriended else { return }
                if invite.crew != nil {
                    // In: its page is where onboarding ends.
                    if let id = await Crews.shared.join(invite) { AppRouter.shared.show(crew: id); withAnimation { joined = true; befriended = true } }
                    else if InviteWaiting.ask == nil { withAnimation { crew = nil; befriended = true } }   // full or run out: friends all the same
                } else if await store.acceptInvite(invite.code, key: invite.key) {
                    withAnimation { befriended = true }
                }
            }
        } else {
            // Who do you eat with? One person from Contacts (the system picker: nothing is uploaded) or your link in
            // the share sheet, both with the words filled in. Skippable, and nothing waits on it.
            StepScaffold(kicker: String(localized: "Your people"), title: String(localized: "Who do you eat with?"), text: String(localized: "Bring them along. See their spots, swap verdicts, settle the where-should-we-go debate.")) {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(spacing: 0) {
                        TextAFriendRow {
                            row(icon: "message", title: String(localized: "Text a friend"), text: String(localized: "Pick someone from Contacts. Your invite's written for you."))
                                .padding(.horizontal, 14)
                        }
                        Hairline().padding(.leading, 72)
                        InviteShareLink {
                            row(icon: "square.and.arrow.up", title: String(localized: "Share your invite link"), text: String(localized: "WhatsApp, Instagram, wherever your people are."))
                                .padding(.horizontal, 14)
                        }
                        .buttonStyle(.row)
                    }
                    .emberSurface(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Bring friends, get perks").font(Typo.headline).foregroundStyle(Ember.ink)
                        LadderRows(count: InviteLadder.count, actions: false)
                    }
                    .padding(.horizontal, 4)
                    contactsCard
                    codeCard
                }
            } footer: {
                PrimaryButton(title: String(localized: "Continue")) { next() }
                TextLink(title: String(localized: "Skip for now")) { next() }.frame(maxWidth: .infinity, minHeight: 44)
            }
            .onChange(of: session.user) { _, u in
                // Signed in to look through contacts: carry on where you were.
                if u != nil, wantContacts { Task { await contacts.start(allowed: true) } }
            }
        }
    }

    @ViewBuilder private var contactsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                buzz()
                wantContacts = true
                if session.user == nil { signIn() } else { Task { await contacts.start(allowed: true) } }
            } label: {
                row(icon: "person.crop.circle.badge.checkmark", title: String(localized: "Who's already here?"),
                    text: session.user == nil ? String(localized: "Sign in, then we'll check your contacts. Only a scrambled code leaves your phone.")
                                              : String(localized: "We'll check your contacts. Only a scrambled code leaves your phone."),
                    busy: contacts.state == .loading || contacts.state == .asking)
            }
            .buttonStyle(.pressable)
            switch contacts.state {
            case .denied:
                note(String(localized: "Contacts are off for Chili. You can switch them on in Settings, or use a code."))
            case .failed:
                note(String(localized: "Couldn't check just now. Try again in a moment."))
            case .ready where contacts.onChili.isEmpty:
                note(String(localized: "Nobody yet. You could be the one who brings them."))
            case .ready:
                VStack(spacing: 8) {
                    ForEach(contacts.onChili.prefix(8), id: \.match.id) { c, m in
                        HStack(spacing: 12) {
                            Avatar(friend: m.friend, size: 38)
                            Text(c).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(1)
                            Spacer()
                            if m.status == "none" {
                                EmberButton(title: String(localized: "Add"), height: 34) { Task { await contacts.add(m) } }.fixedSize()
                            } else {
                                Text(m.status == "friends" ? "Friends" : "Sent").font(Typo.secondary.weight(.semibold)).foregroundStyle(Ember.ink2)
                                    .padding(.horizontal, 14).frame(height: 34).glass(Capsule(), shadow: false)
                            }
                        }
                    }
                }
            default: EmptyView()
            }
        }
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "number").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                TextField("Got a friend's code?", text: $code)
                    .font(Typo.body).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .focused($typing).submitLabel(.send).onSubmit(sendCode)
                if !code.trimmingCharacters(in: .whitespaces).isEmpty {
                    EmberButton(title: String(localized: "Add"), height: 36) { sendCode() }.fixedSize()
                }
            }
            .padding(.leading, 18).padding(.trailing, 6).frame(height: 50)
            .glass(Capsule())
            if let codeNote { note(codeNote) }
        }
    }

    private func sendCode() {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return }
        buzz(.medium)
        code = ""
        typing = false
        if session.user != nil {
            Task { await store.acceptInvite(c) }
            withAnimation { codeNote = String(localized: "Request sent to \(c).") }
        } else {
            // The same place an invite link opened before sign-in waits: it lands once you're in.
            InviteWaiting.save(InviteAsk(code: c, key: nil))
            withAnimation { codeNote = String(localized: "Saved. It goes through the moment you sign in.") }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(Typo.caption).foregroundStyle(Ember.ink2).padding(.horizontal, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(icon: String, title: String, text: String, busy: Bool = false) -> some View {
        HStack(spacing: 14) {
            IconCircleLabel(icon: icon, size: 44)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.headline).foregroundStyle(Ember.ink)
                Text(text).font(Typo.caption).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if busy { ProgressView().controlSize(.small) }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - 7. Keep it safe

/// Your spots on a dark map behind Sign in with Apple, Google, or Later. Either way, the camera pulls back into
/// Home's map before the cover fades.
private struct SaveStep: View {
    let count: Int
    let places: [Place]
    let leaving: Bool
    let signedIn: Bool
    var done: () -> Void
    @State private var camera: MapCameraPosition = .automatic

    var body: some View {
        ZStack(alignment: .bottom) {
            Map(position: $camera) {
                ForEach(places.prefix(40), id: \.id) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) { EmberPin(experience: p.experience, rating: .goBack) }
                        .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false)
            .ignoresSafeArea()
            .overlay {
                LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: Theme.ground.opacity(0.9), location: 0.55),
                                       .init(color: Theme.ground, location: 1)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea().allowsHitTesting(false)
                    .opacity(leaving ? 0 : 1)
            }
            VStack(alignment: .leading, spacing: 16) {
                Text("Keep it safe").kicker()
                Text(count > 0 ? "Keep your \(count) spots." : "Keep your spots.")
                    .font(Typo.display(40)).tracking(-1.2).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Text("Backed up, private to you, back on any phone you pick up next, and ready to swap with friends.")
                    .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 6) {
                    if signedIn {
                        PrimaryButton(title: String(localized: "Show me my map")) { done() }
                    } else {
                        SignInButtons()
                        TextLink(title: String(localized: "Later")) { done() }.frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.top, 6)
            }
            .padding(.horizontal, Theme.margin + 4).padding(.bottom, 8)
            .opacity(leaving ? 0 : 1)
        }
        .onAppear { camera = .region(Self.close(places)) }
        .onChange(of: leaving) { _, l in
            guard l else { return }
            withAnimation(.easeInOut(duration: 1.1)) { camera = .region(RevealStep.region(places)) }
        }
    }

    /// Close in on your best spot to start, so pulling back reveals the rest.
    static func close(_ places: [Place]) -> MKCoordinateRegion {
        let r = RevealStep.region(places)
        guard let p = places.first else { return r }
        return MKCoordinateRegion(center: p.coordinate, span: .init(latitudeDelta: r.span.latitudeDelta / 4, longitudeDelta: r.span.longitudeDelta / 4))
    }
}

// MARK: - After your first real log: the nudge, asked when it makes sense

/// On the celebration screen, until notifications are answered one way or the other.
struct NudgeAsk: View {
    var tint: Color
    @AppStorage("nudge.ask.dismissed") private var dismissed = false
    @State private var undecided = false

    var body: some View {
        Group {
            if undecided && !dismissed && !AppConfig.demo {
                HStack(spacing: 12) {
                    Image(systemName: "bell").scaledFont(17, .semibold, cap: 1.35)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Want a nudge next time you're out?").font(Typo.headline)
                        Text("One check-in after you've been somewhere. Never more.").font(.footnote).opacity(0.7)
                    }
                    Spacer(minLength: 4)
                    Button {
                        buzz()
                        Task {
                            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                            withAnimation { undecided = false }
                        }
                    } label: {
                        Text("Yes").font(Typo.secondary.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 34)
                            .emberFill(Capsule(), glow: false)
                    }
                    .buttonStyle(.pressable)
                    Button { buzz(); withAnimation { dismissed = true } } label: {
                        Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).frame(width: 30, height: 34).tapTarget()
                    }
                    .accessibilityLabel("No thanks")
                }
                .foregroundStyle(Ember.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .transition(.opacity)
            }
        }
        .task {
            undecided = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
        }
    }
}


/// "I already have an account" from the first screen.
private struct SignInSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome back.").font(Typo.display(32)).tracking(-0.8).foregroundStyle(Ember.ink)
            Text("Sign in and your map comes straight back.").font(Typo.body).foregroundStyle(Ember.ink2)
            SignInButtons()
        }
        .padding(Theme.margin + 4)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Theme.ground)
    }
}


// MARK: - Layout shared by the steps

private struct StepScaffold<Content: View, Footer: View>: View {
    var kicker: String? = nil
    let title: String
    let text: String
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        if let kicker { Text(kicker).kicker() }
                        Text(title).font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(text).font(Typo.body).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    content
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 20)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            VStack(spacing: 4) { footer }
                .padding(.horizontal, Theme.margin)
                .padding(.bottom, 8)
        }
    }
}

/// The main button on a step. When it can't be used yet it turns into a quiet glass placeholder
/// instead of fading white text on faded red.
private struct StepButton: View {
    let title: String
    let enabled: Bool
    var action: () -> Void
    var body: some View {
        if enabled {
            PrimaryButton(title: title, action: action)
        } else {
            Text(title).font(Typo.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
                .foregroundStyle(Ember.ink3)
                .glass(Capsule(), shadow: false)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Pick something first")
        }
    }
}
