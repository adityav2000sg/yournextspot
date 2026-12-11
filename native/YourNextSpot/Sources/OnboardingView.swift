import SwiftUI
import MapKit
import EventKit
import UserNotifications

// MARK: - Onboarding: the magic first, questions never
//
// Six screens, about a minute and a half. You see your own spots on your own map before Chili asks for anything:
//
//   hook → bring your spots in (calendar, a pasted list, or name a few) → which one wins? → your passport
//   → friends → keep it (sign in)
//
// Restaurant, café or bar comes from the place itself, never a question. Notifications are asked after your
// first real log (NudgeAsk, on the celebration screen), location only when a screen needs it.
// Screenshots: -demo -onboarding -step <name>, names as in OnboardStep.

enum OnboardStep: String, CaseIterable {
    case welcome, bring, rank, reveal, friends, save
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
    @State private var rating: Rating = .obsessed
    @State private var committed = Set<String>()
    @State private var mapped: [Place] = []
    @State private var signIn = false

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
            background.ignoresSafeArea()
            VStack(spacing: 0) {
                if step != .welcome { topBar.transition(.opacity) }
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
        }
        .animation(.easeInOut(duration: 0.35), value: step)
        .sensoryFeedback(.selection, trigger: step)
        .onChange(of: session.user) { _, u in
            guard u != nil else { return }
            signIn = false
            // From the last step, or "I already have an account" on the first: your map comes back from the account.
            if step == .save || step == .welcome { finish() }
        }
        .sheet(isPresented: $signIn) { SignInSheet().presentationDetents([.height(300)]) }
        .task { prepareForScreenshot() }
    }

    // MARK: Chrome

    private static let night = Color(uiColor: UIColor(hex: 0x1E1A16))
    private var background: Color {
        switch step {
        case .welcome: Theme.primary
        case .reveal: Self.night
        default: Theme.ground
        }
    }
    private var onDark: Bool { step == .welcome || step == .reveal }

    private var topBar: some View {
        HStack(spacing: 14) {
            // The passport is built by then: going back would log the same spots twice.
            Button { buzz(); back() } label: {
                Image(systemName: "chevron.left").scaledFont(17, .semibold, cap: 1.35)
                    .frame(width: 40, height: 40)
                    .foregroundStyle(onDark ? .white : Theme.ink)
                    .background(onDark ? Color.white.opacity(0.12) : Theme.card, in: Circle())
            }
            .accessibilityLabel("Back")
            .opacity(step == .reveal ? 0 : 1)
            .disabled(step == .reveal)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(onDark ? Color.white.opacity(0.18) : Theme.ink.opacity(0.1))
                    Capsule().fill(onDark ? Color.white : Theme.primary)
                        .frame(width: max(10, g.size.width * step.progress / Double(OnboardStep.allCases.count - 1)))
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
                if places.isEmpty { go(.friends) } else { go(.rank) }
            })
        case .rank: RankStep(pool: Array(places.prefix(3)), podium: $podium, rating: $rating,
                             next: { commit(); go(.reveal) })
        case .reveal: RevealStep(places: mapped, podium: podium, next: { go(.friends) })
        case .friends: FriendsStep(next: { go(session.user == nil ? .save : nil) }, signIn: { signIn = true })
        case .save: SaveStep(count: mapped.count, done: finish)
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
        withAnimation(.easeInOut(duration: 0.35)) { step = prev == .reveal ? .friends : prev }
    }

    /// Puts what you brought in on your map. The winner gets the verdict you slid to, the other two on the podium
    /// Would go back, the rest Solid (you went, it was fine); any of them can change later. Calendar finds keep
    /// their booking's date, so the calendar marks them done.
    private func commit() {
        let winner = podium.first?.id
        var rankedNext: [Experience: Int] = [:]
        var placedRank = Set<String>()
        // The podium goes in last, each at its place in its own list (restaurants, cafés and bars rank apart).
        let ordered = found.filter { f in !podium.contains { $0.id == f.place.id } } + found.filter { f in podium.contains { $0.id == f.place.id } }
            .sorted { a, b in (podium.firstIndex { $0.id == a.place.id } ?? 0) < (podium.firstIndex { $0.id == b.place.id } ?? 0) }
        for f in ordered where !f.logged && !committed.contains(f.id) {
            committed.insert(f.id)
            let onPodium = podium.contains { $0.id == f.place.id }
            let r: Rating = f.place.id == winner ? rating : onPodium ? .goBack : .solid
            var position: Int?
            if onPodium, placedRank.insert(f.place.id).inserted {
                position = rankedNext[f.place.experience, default: 0]
                rankedNext[f.place.experience, default: 0] += 1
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

    private func finish() {
        Retention.schedule(spots: store.spotCount)
        onFinish()
    }

    /// For `-demo -onboarding -step X`: fill in what the earlier steps would have produced.
    private func prepareForScreenshot() {
        guard AppConfig.demo, step != .welcome else { return }
        var seen = Set<String>()
        let mine = store.visits.map(\.place).filter { $0.city == "Singapore" && seen.insert($0.id).inserted }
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
    var body: some View {
        VStack(spacing: 0) {
            FadingTickets()
                .frame(maxHeight: .infinity)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.75), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image("Logo").resizable().scaledToFit().frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Chili").font(Typo.display(26))
                }
                Text("Never forget\na good spot.").font(Typo.display(46)).lineSpacing(-6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("The restaurants, cafés and bars you loved, ranked by you, in every city you've been.")
                    .font(Typo.body).opacity(0.9).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin + 4)
            .padding(.bottom, 24)
            VStack(spacing: 4) {
                Button { buzz(.medium); start() } label: {
                    Text("Start my list").font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(Theme.primaryOnWhite)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.pressable)
                Button { buzz(); signIn() } label: {
                    Text("I already have an account").font(Typo.secondary.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
        }
    }
}

/// Real spots with their verdicts, fading in one by one, then quietly swapping for others. Nothing moves or tilts.
private struct FadingTickets: View {
    private static let spots: [(String, String, Experience, Rating)] = [
        ("Kiln", "Soho, London", .restaurant, .obsessed), ("Atlas Coffeehouse", "Bukit Timah, Singapore", .coffee, .goBack),
        ("Bar Termini", "Soho, London", .bar, .obsessed), ("Monmouth", "Borough, London", .coffee, .solid),
        ("Candlenut", "Dempsey, Singapore", .restaurant, .obsessed), ("Jigger & Pony", "Tanjong Pagar, Singapore", .bar, .goBack),
        ("Burnt Ends", "Dempsey, Singapore", .restaurant, .goBack), ("Prufrock", "Farringdon, London", .coffee, .obsessed),
        ("Satan's Whiskers", "Bethnal Green, London", .bar, .goBack), ("Tiong Bahru Bakery", "Tiong Bahru, Singapore", .coffee, .goBack),
        ("Brat", "Shoreditch, London", .restaurant, .obsessed), ("Bao", "Soho, London", .restaurant, .solid),
    ]
    @State private var slots: [Int] = Array(0..<6)
    @State private var shown = 0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(0..<6, id: \.self) { i in
                let s = Self.spots[slots[i]]
                ZStack {
                    Ticket(name: s.0, area: s.1, experience: s.2, rating: s.3)
                        .id(slots[i])
                        .transition(.opacity)
                }
                .opacity(i < shown ? 1 : 0)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 30)
        .frame(maxHeight: .infinity, alignment: .top)
        .clipped()
        .task {
            if AppConfig.demo || still { shown = 6; return }
            for i in 1...6 {
                try? await Task.sleep(for: .milliseconds(i == 1 ? 250 : 320))
                withAnimation(.easeOut(duration: 0.6)) { shown = i }
            }
            var next = 6
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.2))
                let slot = Int.random(in: 0..<6)
                withAnimation(.easeInOut(duration: 0.8)) { slots[slot] = next % Self.spots.count }
                next += 1
                while slots.filter({ $0 == next % Self.spots.count }).count > 0 { next += 1 }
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
    @State private var before: (visits: Set<String>, queued: Set<String>) = ([], [])
    @State private var shownCount = 0
    @FocusState private var focused: Bool

    enum Mode { case choose, calendar, search }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text(mode == .search ? "Name a few you love." : "Where are your spots now?")
                    .font(Typo.display(32)).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                Text(mode == .search ? "Anywhere in the world. The first ones that come to mind are usually the right ones."
                                     : "Bring them in. Chili works out what's a restaurant, a café or a bar.")
                    .font(Typo.body).foregroundStyle(Theme.ink.opacity(0.7)).fixedSize(horizontal: false, vertical: true)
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
                    VStack(spacing: 10) {
                        option(icon: "calendar", title: "Check my calendar", text: calendarLine, busy: calendar.scanning, action: checkCalendar)
                        option(icon: "doc.on.clipboard", title: "Paste a Google Maps or Notes list",
                               text: "Or a screenshot of one. We'll match every spot.", busy: false) {
                            before = (Set(store.visits.map(\.place.id)), Set(RateQueue.shared.places.map(\.id)))
                            importing = true
                        }
                        option(icon: "magnifyingglass", title: "Name a few", text: "Search for the ones you'd send a friend to.", busy: false) {
                            withAnimation(.easeInOut(duration: 0.3)) { mode = .search }
                            focused = true
                        }
                    }
                    .padding(.horizontal, Theme.margin).padding(.vertical, 16)
                }
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
            }

            VStack(spacing: 4) {
                StepButton(title: places.isEmpty ? "Bring in at least one" : "Put \(places.count) on my map", enabled: !places.isEmpty) { buzz(.medium); next() }
                Button { buzz(); if mode == .search { withAnimation(.easeInOut(duration: 0.3)) { mode = .choose } } else { next() } } label: {
                    Text(mode == .search ? "Other ways to bring them in" : "Skip for now").font(Typo.secondary.weight(.medium))
                        .foregroundStyle(Theme.ink.opacity(0.7)).frame(maxWidth: .infinity, minHeight: 44)
                }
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
        .sensoryFeedback(.increase, trigger: shownCount)
    }

    private var calendarLine: String {
        if calendarOff { return "Calendar's off for Chili. Try a list, or name a few." }
        if calendar.scanning { return calendar.total > 0 ? "Looking through \(calendar.total) events. Keep going whenever you like." : "Looking through your calendar." }
        if mode == .calendar { return places.isEmpty ? "No bookings found. Try a list, or name a few." : "Done. The rest turn up on Home as we find them." }
        return "Bookings you've made, found on your phone. Nothing leaves it."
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

    private func option(icon: String, title: String, text: String, busy: Bool, action: @escaping () -> Void) -> some View {
        Button { buzz(); action() } label: {
            HStack(spacing: 14) {
                Image(systemName: icon).scaledFont(19, .semibold, cap: 1.35).foregroundStyle(Theme.primaryText)
                    .frame(width: 46, height: 46)
                    .background(Theme.peach, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(Typo.headline).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                    Text(text).font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.65)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .contentTransition(.opacity)
                }
                Spacer(minLength: 0)
                if busy { ProgressView().controlSize(.small) } else {
                    Image(systemName: "chevron.right").scaledFont(13, .bold, cap: 1.35).foregroundStyle(Theme.ink.opacity(0.35))
                }
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.pressable)
    }

    private var searchPanel: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.primaryText)
                TextField("Search restaurants, cafés, bars", text: $search.query)
                    .font(Typo.body).focused($focused).submitLabel(.search).autocorrectionDisabled()
                if search.loading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 16).frame(height: 52)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Theme.margin).padding(.top, 14)

            ScrollView {
                LazyVStack(spacing: 8) {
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
                                    Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text([p.subtitle, p.city].filter { !$0.isEmpty }.joined(separator: ", "))
                                        .font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: on ? "checkmark.circle.fill" : "plus.circle")
                                    .scaledFont(24).foregroundStyle(on ? p.experience.color : Theme.primaryText)
                            }
                            .padding(10)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.pressable)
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
                    if i < 6 { PhotoPin(place: p) } else { Pin(experience: p.experience) }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
        .allowsHitTesting(false)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("We found").font(Typo.secondary.weight(.medium))
                Text("\(count)").font(Typo.display(22)).contentTransition(.numericText(value: Double(count)))
                Text(count == 1 ? "place" : "places").font(Typo.secondary.weight(.medium))
            }
            .foregroundStyle(Theme.onWhite)
            .padding(.horizontal, 14).frame(height: 40)
            .background(.white, in: Capsule())
            .padding(12)
            .environment(\.colorScheme, .light)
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
            .overlay(Circle().strokeBorder(.white, lineWidth: 2.5))
            .shadow(color: .black.opacity(0.2), radius: 4, y: 2)
            .opacity(on ? 1 : 0)
            .onAppear { withAnimation(.easeOut(duration: 0.5)) { on = true } }
    }
}

// MARK: - 3. Which one wins?

/// Chili's Better or worse, taught by doing it: two of your spots, tap the better one. Three spots take two or
/// three taps. Then the verdict slider on the winner.
private struct RankStep: View {
    let pool: [Place]
    @Binding var podium: [Place]
    @Binding var rating: Rating
    var next: () -> Void

    @State private var sorted: [Place] = []
    @State private var waiting: [Place] = []
    @State private var lo = 0
    @State private var hi = 0
    @State private var picked: String?
    @State private var started = false

    private var challenger: Place? { waiting.first }
    private var rival: Place? { sorted.indices.contains((lo + hi) / 2) && lo < hi ? sorted[(lo + hi) / 2] : nil }
    private var deciding: Bool { challenger != nil && rival != nil }

    var body: some View {
        Group {
            if deciding, let a = challenger, let b = rival {
                StepScaffold(title: "Which one wins?", text: "Tap the one you'd go back to first. This is how Chili ranks your spots.") {
                    HStack(spacing: 12) {
                        contender(b)
                        contender(a)
                    }
                    .id(a.id + b.id)
                    .transition(.opacity)
                } footer: { EmptyView() }
            } else if let winner = sorted.first {
                StepScaffold(title: "Now, how good is \(winner.name)?", text: "Every spot gets a verdict. Slide it, and feel Solid turn into Obsessed.") {
                    VStack(alignment: .leading, spacing: 18) {
                        PlaceThumb(place: winner, size: CGSize(width: 600, height: 400), corner: 22, hero: true)
                            .frame(height: 190).frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        RatingSlider(rating: $rating)
                    }
                } footer: {
                    PrimaryButton(title: "Build my passport") { buzz(.medium); podium = sorted; next() }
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
            lo = 0; hi = sorted.count
        }
    }

    private func contender(_ p: Place) -> some View {
        Button { choose(p) } label: {
            VStack(alignment: .leading, spacing: 10) {
                PlaceThumb(place: p, size: CGSize(width: 400, height: 520), corner: 18, hero: true)
                    .frame(maxWidth: .infinity).frame(height: 210)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                HStack(spacing: 6) {
                    ExperienceIcon(experience: p.experience, color: p.experience.color).frame(width: 14, height: 14)
                    Text(p.experience.single).font(Typo.caption.weight(.semibold)).foregroundStyle(p.experience.color)
                }
                Text(p.name).font(Typo.display(20)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text(p.areaName ?? p.city).font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.6)).lineLimit(1)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Theme.primary, lineWidth: picked == p.id ? 3 : 0))
            .opacity(picked != nil && picked != p.id ? 0.45 : 1)
        }
        .buttonStyle(.pressable)
        .disabled(picked != nil)
    }

    /// One step of a binary insertion: the challenger beats the rival (moves up) or doesn't (moves down).
    private func choose(_ p: Place) {
        guard let a = challenger, rival != nil else { return }
        buzz(.medium)
        withAnimation(.easeOut(duration: 0.2)) { picked = p.id }
        Task {
            try? await Task.sleep(for: .milliseconds(380))
            let mid = (lo + hi) / 2
            if p.id == a.id { hi = mid } else { lo = mid + 1 }
            if lo >= hi {
                sorted.insert(a, at: lo)
                waiting.removeFirst()
                lo = 0; hi = sorted.count
            }
            picked = nil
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

    private var cities: Int { Set(places.map(\.city).filter { !$0.isEmpty }).count }
    private var areas: Int { Set(places.compactMap { p in p.areaName.map { p.city + "|" + $0 } }).count }
    private var mix: [(Experience, Int)] {
        Experience.allCases.map { e in (e, places.filter { $0.experience == e }.count) }
    }
    private var type: (String, String) { Self.earlyType(places) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Your passport").font(Typo.secondary.weight(.semibold)).foregroundStyle(Color(uiColor: UIColor(hex: 0xF6D5D1)))
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text("\(count)").font(Typo.display(84)).contentTransition(.numericText(value: Double(count)))
                        Text(count == 1 ? "spot on\nyour map" : "spots on\nyour map").font(Typo.display(24)).lineSpacing(-2)
                    }
                    HStack(spacing: 24) {
                        stat(cityCount, cities == 1 ? "city" : "cities")
                        stat(areaCount, areas == 1 ? "neighbourhood" : "neighbourhoods")
                    }
                    mixBar
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Early read").font(Typo.caption.weight(.semibold)).opacity(0.6)
                        Text(type.0).font(Typo.display(28))
                        Text(type.1).font(Typo.body).opacity(0.8)
                    }
                    .opacity(typeOn ? 1 : 0)
                    if !podium.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            TopThreeCard(podium: podium, fixed: false)
                            if let img = Self.render(podium) {
                                ShareLink(item: Image(uiImage: img), preview: SharePreview("My top three, so far", image: Image(uiImage: img))) {
                                    Label("Share it", systemImage: "square.and.arrow.up").font(Typo.headline)
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .foregroundStyle(.white)
                                        .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .simultaneousGesture(TapGesture().onEnded { buzz() })
                            }
                        }
                        .opacity(cardOn ? 1 : 0)
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin + 4).padding(.top, 18).padding(.bottom, 16)
            }
            .scrollIndicators(.hidden)

            Button { buzz(.medium); next() } label: {
                Text("Keep going").font(Typo.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Theme.onWhite)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.pressable)
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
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
                        Capsule().fill(e.color)
                            .frame(width: max(8, (g.size.width - 6) * CGFloat(n) / CGFloat(total) * (mixOn ? 1 : 0.02)))
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 10)
            HStack(spacing: 14) {
                ForEach(mix.filter { $0.1 > 0 }, id: \.0) { e, n in
                    HStack(spacing: 5) {
                        Circle().fill(e.color).frame(width: 8, height: 8)
                        Text("\(n) \(n == 1 ? e.single.lowercased() : e.name.lowercased())").font(Typo.caption).opacity(0.8)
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
        if places.count >= 2, share(.bar) >= 0.5 { return ("The Night Owl", "Always knows where the second round is.") }
        if places.count >= 2, share(.coffee) >= 0.5 { return ("The Café Regular", "On first-name terms with a barista or three.") }
        if share(.restaurant) >= 0.7 { return ("The Table Hunter", "Has the booking before anyone asks.") }
        return ("The All-Rounder", "Coffee at nine, a table at eight, a nightcap after.")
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

/// "My top three, so far": burgundy, cream type, no photos. On screen and as the picture you share.
private struct TopThreeCard: View {
    let podium: [Place]
    let fixed: Bool
    private let cream = Color(uiColor: UIColor(hex: 0xF6EEE6))
    private func display(_ s: CGFloat) -> Font { fixed ? Typo.fixedDisplay(s) : Typo.display(s) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Image("Logo").resizable().scaledToFill().frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("chili").font(display(18))
                Spacer()
            }
            Text("My top three,\nso far").font(display(30)).lineSpacing(-4)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(Array(podium.prefix(3).enumerated()), id: \.element.id) { i, p in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(display(26)).frame(width: 24, alignment: .leading).opacity(0.6)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(p.name).font(display(21)).lineLimit(1).minimumScaleFactor(0.7)
                            Text([p.experience.single, p.areaName ?? p.city].filter { !$0.isEmpty }.joined(separator: " · "))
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
        .background(Color(uiColor: UIColor(hex: 0x5C1A1F)), in: RoundedRectangle(cornerRadius: fixed ? 0 : 24, style: .continuous))
        .environment(\.colorScheme, .dark)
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

    var body: some View {
        StepScaffold(title: "Chili's better with friends who have taste.", text: "See their spots, swap verdicts, settle the where-should-we-go debate.") {
            VStack(spacing: 12) {
                contactsCard
                codeCard
                InviteShareLink {
                    row(icon: "paperplane", title: "Invite someone", text: "Send your invite card. They land straight on your profile.")
                }
                .simultaneousGesture(TapGesture().onEnded { buzz() })
                .buttonStyle(.pressable)
            }
        } footer: {
            PrimaryButton(title: "Continue") { buzz(.medium); next() }
            Button { buzz(); next() } label: {
                Text("Skip for now").font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .onChange(of: session.user) { _, u in
            // Signed in to look through contacts: carry on where you were.
            if u != nil, wantContacts { Task { await contacts.start(allowed: true) } }
        }
    }

    @ViewBuilder private var contactsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                buzz()
                wantContacts = true
                if session.user == nil { signIn() } else { Task { await contacts.start(allowed: true) } }
            } label: {
                row(icon: "person.crop.circle.badge.checkmark", title: "Who's already here?",
                    text: session.user == nil ? "Sign in, then we'll check your contacts. Only a scrambled code leaves your phone."
                                              : "We'll check your contacts. Only a scrambled code leaves your phone.",
                    busy: contacts.state == .loading || contacts.state == .asking)
            }
            .buttonStyle(.pressable)
            switch contacts.state {
            case .denied:
                note("Contacts are off for Chili. You can switch them on in Settings, or use a code.")
            case .failed:
                note("Couldn't check just now. Try again in a moment.")
            case .ready where contacts.onChili.isEmpty:
                note("Nobody yet. You could be the one who brings them.")
            case .ready:
                VStack(spacing: 8) {
                    ForEach(contacts.onChili.prefix(8), id: \.match.id) { c, m in
                        HStack(spacing: 12) {
                            Avatar(friend: m.friend, size: 38)
                            Text(c).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            Button {
                                buzz()
                                Task { await contacts.add(m) }
                            } label: {
                                Text(m.status == "none" ? "Add" : m.status == "friends" ? "Friends" : "Sent")
                                    .font(Typo.secondary.weight(.semibold))
                                    .foregroundStyle(m.status == "none" ? Theme.onPrimary : Theme.ink)
                                    .padding(.horizontal, 14).frame(height: 34)
                                    .background(m.status == "none" ? Theme.primary : Theme.peach, in: Capsule())
                            }
                            .disabled(m.status != "none")
                            .buttonStyle(.pressable)
                        }
                    }
                }
                .padding(12)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            default: EmptyView()
            }
        }
    }

    private var codeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: "number").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Theme.primaryText)
                    .frame(width: 46, height: 46)
                    .background(Theme.peach, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                TextField("Got a friend's code?", text: $code)
                    .font(Typo.body).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    .focused($typing).submitLabel(.send).onSubmit(sendCode)
                if !code.trimmingCharacters(in: .whitespaces).isEmpty {
                    Button { sendCode() } label: {
                        Text("Add").font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.onPrimary)
                            .padding(.horizontal, 14).frame(height: 34)
                            .background(Theme.primary, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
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
            withAnimation { codeNote = "Request sent to \(c)." }
        } else {
            // The same place an invite link opened before sign-in waits: it lands once you're in.
            UserDefaults.standard.set([c, ""], forKey: "invite.waiting")
            withAnimation { codeNote = "Saved. It goes through the moment you sign in." }
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.65)).padding(.horizontal, 6)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func row(icon: String, title: String, text: String, busy: Bool = false) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).scaledFont(18, .semibold, cap: 1.35).foregroundStyle(Theme.primaryText)
                .frame(width: 46, height: 46)
                .background(Theme.peach, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
                Text(text).font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.65)).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            if busy { ProgressView().controlSize(.small) }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - 6. Keep it

private struct SaveStep: View {
    let count: Int
    var done: () -> Void
    var body: some View {
        StepScaffold(title: count > 0 ? "Keep your \(count) \(count == 1 ? "spot" : "spots")." : "Keep your spots.",
                     text: "Sign in and they're backed up, on any phone you pick up next, and ready to swap with friends.") {
            VStack(alignment: .leading, spacing: 14) {
                perk("lock.shield", "Backed up to your account, private to you")
                perk("iphone.gen3", "Everything back on a new phone")
                perk("person.2", "See where your friends love")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } footer: {
            SignInButtons()
            Button { buzz(); done() } label: {
                Text("Not now").font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }

    private func perk(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).scaledFont(18, .medium, cap: 1.35).foregroundStyle(Theme.primaryText).frame(width: 28)
            Text(text).font(Typo.body).foregroundStyle(Theme.ink)
        }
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
                            .background(tint, in: Capsule())
                    }
                    .buttonStyle(.pressable)
                    Button { buzz(); withAnimation { dismissed = true } } label: {
                        Image(systemName: "xmark").scaledFont(12, .bold, cap: 1.35).frame(width: 30, height: 34)
                    }
                    .accessibilityLabel("No thanks")
                }
                .foregroundStyle(tint)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(.white, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .transition(.opacity)
            }
        }
        .task {
            undecided = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined
        }
    }
}

private struct Ticket: View {
    let name: String, area: String, experience: Experience, rating: Rating
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ExperienceIcon(experience: experience, color: .white)
                .frame(width: 16, height: 16)
                .frame(width: 32, height: 32)
                .background(experience.color, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(name).font(Typo.display(17)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.85)
            Text(area.components(separatedBy: ",").first ?? area).font(Typo.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
            Text(rating.short).font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(rating.color, in: Capsule())
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 134, alignment: .topLeading)
        .background(Color(uiColor: UIColor(hex: 0xFFF5EA)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .environment(\.colorScheme, .light)
    }
}


/// "I already have an account" from the first screen.
private struct SignInSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome back.").font(Typo.display(30))
            Text("Sign in and your map comes straight back.").font(Typo.body).foregroundStyle(.secondary)
            SignInButtons()
        }
        .padding(Theme.margin + 4)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(Theme.ground)
    }
}


// MARK: - Layout shared by the steps

private struct StepScaffold<Content: View, Footer: View>: View {
    let title: String
    let text: String
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(title).font(Typo.display(32)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(text).font(Typo.body).foregroundStyle(Theme.ink.opacity(0.7))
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

/// The main button on a step. When it can't be used yet it turns into a quiet, readable placeholder
/// (ink on a card) instead of fading white text on faded red.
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
                .foregroundStyle(Theme.ink.opacity(0.55))
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Pick something first")
        }
    }
}
