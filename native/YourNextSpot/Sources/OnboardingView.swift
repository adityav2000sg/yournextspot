import SwiftUI
import MapKit
import UserNotifications

// MARK: - Onboarding: build your map before you ever see an empty screen
//
// The old flow was five slides about features, then a sign-in wall. This one gets you to the moment
// Chili clicks (your own spots on your own map) inside a minute, then asks for the two things that
// bring you back: a nudge after you eat, and an account so the map is safe.
//
//   welcome → what you're into → how you keep track now → name the places you love
//   → rate your favourite → your map → nudges → save
//
// Every step past the first two can be skipped. Sign-in comes last, once there is something to keep.
// Screenshots: -demo -onboarding -step <name>, names as in Step below.

enum OnboardStep: String, CaseIterable {
    case welcome, into, taste, habit, manual, rate, reveal, nudges, save
    /// Position for the progress bar.
    var progress: Double { Double(Self.allCases.firstIndex(of: self) ?? 0) }
}

/// How people keep track today. Asked once; it makes the payoff personal ("Goodbye, Notes app").
enum TrackHabit: String, CaseIterable, Identifiable {
    case notes, maps, sheet, screenshots, memory
    var id: String { rawValue }
    var label: String {
        switch self {
        case .notes: "A list in my Notes app"
        case .maps: "Starred in Google Maps"
        case .sheet: "A spreadsheet, honestly"
        case .screenshots: "Screenshots, everywhere"
        case .memory: "In my head, mostly"
        }
    }
    var icon: String {
        switch self {
        case .notes: "note.text"
        case .maps: "star"
        case .sheet: "tablecells"
        case .screenshots: "photo.on.rectangle"
        case .memory: "brain"
        }
    }
    var goodbye: String {
        switch self {
        case .notes: "Goodbye, Notes app."
        case .maps: "Better than a sea of stars."
        case .sheet: "Retire the spreadsheet."
        case .screenshots: "Your screenshots can rest now."
        case .memory: "Now you'll never forget."
        }
    }
}

struct OnboardingView: View {
    var onFinish: () -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @StateObject private var search = PlaceSearch()

    @State private var step: OnboardStep = OnboardStep(rawValue: Launch.value("-step") ?? "") ?? .welcome
    @State private var history: [OnboardStep] = []
    @AppStorage("interests") private var interestsRaw = "restaurant,coffee,bar"
    @AppStorage("trackHabit") private var habitRaw = ""
    @State private var manual: [Place] = []
    @State private var favouriteID: String?
    @State private var rating: Rating = .obsessed
    @State private var mapped: [Place] = []          // what landed on your map, for the reveal
    @State private var signIn = false

    private var interests: Set<Experience> {
        Set(interestsRaw.split(separator: ",").compactMap { Experience(rawValue: String($0)) })
    }
    private var habit: TrackHabit? { TrackHabit(rawValue: habitRaw) }
    /// Everything you've said you've been to so far in this flow.
    private var candidates: [Place] {
        var seen = Set<String>(), out: [Place] = []
        for p in manual where seen.insert(p.id).inserted { out.append(p) }
        return out
    }
    private var favourite: Place? { candidates.first { $0.id == favouriteID } ?? candidates.first }

    var body: some View {
        ZStack {
            background.ignoresSafeArea()
            VStack(spacing: 0) {
                if step != .welcome { topBar.transition(.opacity) }
                page
                    .id(step)
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                            removal: .move(edge: .leading).combined(with: .opacity)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 24)
                            .onEnded { v in
                                // Swipe right from the left edge to go back, like everywhere else in iOS.
                                if v.startLocation.x < 40 && v.translation.width > 80 && abs(v.translation.height) < 80 { back() }
                            }
                    )
            }
        }
        .animation(.easeInOut(duration: 0.35), value: step)
        .sensoryFeedback(.selection, trigger: step)
        // Signed in: from the last step, or from "I already have an account" on the first (your map is coming
        // back from the account, so there's nothing to set up again).
        .onChange(of: session.user) { _, u in
            guard u != nil, step == .save || step == .welcome else { return }
            finish()
        }
        .sheet(isPresented: $signIn) { SignInSheet().presentationDetents([.height(300)]) }
        .task { prepareForScreenshot() }
    }

    // MARK: Chrome

    private var background: Color {
        switch step {
        case .welcome: Theme.primary
        case .reveal: Color(uiColor: UIColor(hex: 0x1E1A16))
        case .nudges: Theme.peach.opacity(0.55)
        default: Theme.ground
        }
    }
    private var onDark: Bool { step == .welcome || step == .reveal }

    private var topBar: some View {
        HStack(spacing: 14) {
            Button { back() } label: {
                Image(systemName: "chevron.left").font(.system(size: 17, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .foregroundStyle(onDark ? .white : Theme.ink)
                    .background(onDark ? Color.white.opacity(0.12) : Theme.card, in: Circle())
            }
            .accessibilityLabel("Back")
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
        .animation(.spring(duration: 0.5), value: step)
    }

    @ViewBuilder private var page: some View {
        switch step {
        case .welcome: WelcomeStep(start: { go(.into) }, signIn: { signIn = true })
        case .into: IntoStep(selected: Binding(get: { interests }, set: { interestsRaw = $0.map(\.rawValue).sorted().joined(separator: ",") }),
                             next: { go(.taste) })
        case .taste: TasteStep(next: { go(.habit) })
        case .habit: HabitStep(selected: habit) { h in
                habitRaw = h.rawValue
                Task { try? await Task.sleep(for: .milliseconds(320)); go(.manual) }
            }
        case .manual: ManualStep(search: search, added: $manual,
                                 next: { go(candidates.isEmpty ? .nudges : .rate) })
        case .rate: RateStep(candidates: candidates, favouriteID: Binding(get: { favourite?.id }, set: { favouriteID = $0 }),
                             rating: $rating, next: { Task { await commit(); go(.reveal) } })
        case .reveal: RevealStep(places: mapped, goodbye: habit?.goodbye ?? "Your map, started.", next: { go(.nudges) })
        case .nudges: NudgeStep(example: favourite?.name ?? mapped.first?.name ?? "Kiln", next: { go(session.user == nil ? .save : nil) })
        case .save: SaveStep(count: mapped.count, done: finish)
        }
    }

    // MARK: Moving around

    private func go(_ next: OnboardStep?) {
        guard let next else { finish(); return }
        withAnimation(.spring(duration: 0.45)) {
            history.append(step)
            step = next
        }
    }

    private func back() {
        let all = OnboardStep.allCases
        guard let prev = history.popLast() ?? all.firstIndex(of: step).flatMap({ $0 > 0 ? all[$0 - 1] : nil }) else { return }
        withAnimation(.spring(duration: 0.45)) { step = prev }
    }

    /// Puts the spots you kept on your map. Your favourite gets the verdict you slid to; the rest start at Solid
    /// (photographed it, went, liked it enough), and you can change any of them later.
    private func commit() async {
        // Safe to run again after going back and adding more: only new places are logged.
        let fav = favourite
        for p in manual where !mapped.contains(p) {
            let v = Visit(id: UUID().uuidString.lowercased(), place: p, visitDate: Calendar.current.startOfDay(for: .now), moment: "",
                          rating: p.id == fav?.id ? rating : .goBack, rank: nil, vibes: [], answers: [:], note: "", with: [])
            store.log(v, rankPosition: nil)
        }
        mapped = Self.unique(mapped + manual)
        let busiest = Dictionary(grouping: mapped.filter { !$0.city.isEmpty }, by: \.city).max { $0.value.count < $1.value.count }?.key
        if let busiest { store.cityID = busiest }
    }

    private static func unique(_ places: [Place]) -> [Place] {
        var seen = Set<String>()
        return places.filter { seen.insert($0.id).inserted }
    }

    private func finish() {
        Retention.schedule(spots: store.spotCount)
        onFinish()
    }

    /// For `-demo -onboarding -step X`: fill in what the earlier steps would have produced.
    private func prepareForScreenshot() {
        guard AppConfig.demo else { return }
        if step == .manual { search.query = "candlenut"; return }
        guard step.progress > OnboardStep.manual.progress else { return }
        habitRaw = TrackHabit.notes.rawValue
        manual = Array(Self.unique(store.visits.map(\.place)).filter { $0.city == "Singapore" }.prefix(5))
        if step.progress > OnboardStep.rate.progress { mapped = manual }
    }
}

// MARK: - 1. Welcome

private struct WelcomeStep: View {
    var start: () -> Void
    var signIn: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            TicketWall()
                .frame(maxHeight: .infinity)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                             .init(color: .black, location: 0.7), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image("Logo").resizable().scaledToFit().frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    Text("Chili").font(Typo.display(26))
                }
                Text("Never forget\na good meal.").font(Typo.display(46)).lineSpacing(-6)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Restaurants, coffee and bars, logged in seconds, in any city. Your own food map, growing with every bite.")
                    .font(Typo.body).opacity(0.9).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin + 4)
            .padding(.bottom, 24)
            VStack(spacing: 4) {
                Button(action: start) {
                    Text("Build my map").font(Typo.headline)
                        .frame(maxWidth: .infinity, minHeight: 56)
                        .foregroundStyle(Theme.primaryOnWhite)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.pressable)
                Button("I already have an account", action: signIn)
                    .font(Typo.secondary.weight(.medium)).foregroundStyle(.white.opacity(0.85)).frame(height: 44)
            }
            .padding(.horizontal, Theme.margin)
            .padding(.bottom, 8)
        }
    }
}

/// Three columns of spot tickets drifting past at different speeds. Real places, real verdicts, nothing tilted.
private struct TicketWall: View {
    private static let columns: [[(String, String, Experience, Rating)]] = [
        [("Kiln", "Soho, London", .restaurant, .obsessed), ("Atlas Coffeehouse", "Bukit Timah, Singapore", .coffee, .goBack),
         ("Bar Termini", "Soho, London", .bar, .obsessed), ("Burnt Ends", "Dempsey, Singapore", .restaurant, .goBack)],
        [("Monmouth", "Borough, London", .coffee, .solid), ("Candlenut", "Dempsey, Singapore", .restaurant, .obsessed),
         ("Satan's Whiskers", "Bethnal Green, London", .bar, .goBack), ("Tiong Bahru Bakery", "Tiong Bahru, Singapore", .coffee, .goBack)],
        [("Jigger & Pony", "Tanjong Pagar, Singapore", .bar, .obsessed), ("Brat", "Shoreditch, London", .restaurant, .goBack),
         ("Prufrock", "Farringdon, London", .coffee, .obsessed), ("Bao", "Soho, London", .restaurant, .solid)],
    ]
    var body: some View {
        TimelineView(.animation) { t in
            let time = t.date.timeIntervalSinceReferenceDate
            HStack(alignment: .top, spacing: 12) {
                ForEach(0..<3, id: \.self) { c in
                    let speed = [16.0, 11.0, 14.0][c]
                    let cycle = Double(Self.columns[c].count) * 146
                    let y = -(time * speed).truncatingRemainder(dividingBy: cycle) - (c == 1 ? 60 : 0)
                    VStack(spacing: 12) {
                        ForEach(0..<(Self.columns[c].count * 2), id: \.self) { i in
                            let s = Self.columns[c][i % Self.columns[c].count]
                            Ticket(name: s.0, area: s.1, experience: s.2, rating: s.3)
                        }
                    }
                    .offset(y: y)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
            .clipped()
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

// MARK: - 2. What you're into

private struct IntoStep: View {
    @Binding var selected: Set<Experience>
    var next: () -> Void
    var body: some View {
        StepScaffold(title: "What are you hunting for?", text: "Pick any. Chili keeps each one separate, with its own stats.") {
            VStack(spacing: 12) {
                ForEach(Array(Experience.allCases.enumerated()), id: \.element) { i, e in
                    let on = selected.contains(e)
                    Button {
                        withAnimation(.snappy) { if on { selected.remove(e) } else { selected.insert(e) } }
                    } label: {
                        HStack(spacing: 16) {
                            ExperienceIcon(experience: e, color: on ? e.color : .white)
                                .frame(width: 26, height: 26)
                                .frame(width: 56, height: 56)
                                .background(on ? Color.white : e.color, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(e.name).font(Typo.display(24))
                                Text(e.onboardLine).font(Typo.secondary).opacity(0.75)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.system(size: 24, weight: .medium))
                                .opacity(on ? 1 : 0.3)
                        }
                        .foregroundStyle(on ? .white : Theme.ink)
                        .padding(16)
                        .background(on ? e.color : Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.selection, trigger: on)
                    .modifier(StaggerIn(index: i, step: 0.07))
                }
            }
        } footer: {
            StepButton(title: "Continue", enabled: !selected.isEmpty, action: next)
        }
    }
}

extension Experience {
    var onboardLine: String {
        switch self {
        case .restaurant: "Long lunches to 3am noodles"
        case .coffee: "Flat whites, filter, the lot"
        case .bar: "Negronis to natural wine"
        }
    }
}

// MARK: - 3. How you keep track now

private struct HabitStep: View {
    let selected: TrackHabit?
    var pick: (TrackHabit) -> Void
    var body: some View {
        StepScaffold(title: "Where do your spots live right now?", text: "No judgement. Most people say a Notes list.") {
            VStack(spacing: 10) {
                ForEach(Array(TrackHabit.allCases.enumerated()), id: \.element) { i, h in
                    let on = selected == h
                    Button { pick(h) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: h.icon).font(.system(size: 18, weight: .medium))
                                .frame(width: 28).foregroundStyle(on ? .white : Theme.primaryText)
                            Text(h.label).font(Typo.body.weight(.medium))
                            Spacer()
                        }
                        .foregroundStyle(on ? .white : Theme.ink)
                        .padding(.horizontal, 18).frame(minHeight: 60)
                        .background(on ? Theme.primary : Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                    .sensoryFeedback(.selection, trigger: on)
                    .modifier(StaggerIn(index: i, step: 0.05))
                }
            }
        } footer: { EmptyView() }
    }
}

/// Three quick answers that make day-one picks good: budget, gems or classics, and whether you're new in town.
private struct TasteStep: View {
    @ObservedObject private var taste = TastePrefs.shared
    var next: () -> Void
    var body: some View {
        StepScaffold(title: "How do you like to eat out?", text: "So your first picks already feel like yours.") {
            VStack(alignment: .leading, spacing: 18) {
                row("Usually") {
                    ForEach(TastePrefs.Budget.allCases, id: \.self) { b in pill(b.title, on: taste.budget == b) { taste.budget = b } }
                }
                row("I'm into") {
                    ForEach(TastePrefs.Style.allCases, id: \.self) { st in pill(st.title, on: taste.style == st) { taste.style = st } }
                }
                row("In this city I'm") {
                    pill("A local", on: !taste.newcomer) { taste.newcomer = false }
                    pill("New in town", on: taste.newcomer) { taste.newcomer = true }
                }
            }
        } footer: {
            StepButton(title: "Continue", enabled: true, action: next)
        }
    }
    private func row<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Typo.headline).foregroundStyle(Theme.ink)
            HStack(spacing: 8) { c() }
        }
    }
    private func pill(_ t: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { tap() } } label: {
            Text(t).font(.system(.subheadline, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                .foregroundStyle(on ? Theme.onPrimary : Theme.ink)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(on ? Theme.primary : Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressable)
        .sensoryFeedback(.selection, trigger: on)
    }
}

// MARK: - 4. Add the places you love

private struct ManualStep: View {
    @ObservedObject var search: PlaceSearch
    @Binding var added: [Place]
    var next: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Name three places you love.").font(Typo.display(32)).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Anywhere in the world. The first ones that come to mind are usually the right ones.")
                    .font(Typo.body).foregroundStyle(Theme.ink.opacity(0.7))
            }
            .padding(.horizontal, Theme.margin + 4).padding(.top, 20)

            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").foregroundStyle(Theme.primaryText)
                TextField("Search restaurants, cafés, bars", text: $search.query)
                    .font(Typo.body).focused($focused).submitLabel(.search).autocorrectionDisabled()
                if search.loading { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 16).frame(height: 52)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .padding(.horizontal, Theme.margin).padding(.top, 18)

            if !added.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(added) { p in
                            Button { withAnimation(.snappy) { added.removeAll { $0.id == p.id } } } label: {
                                HStack(spacing: 6) {
                                    Text(p.name).lineLimit(1)
                                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                                }
                                .font(Typo.secondary.weight(.semibold)).foregroundStyle(.white)
                                .padding(.horizontal, 12).frame(height: 34)
                                .background(p.experience.color, in: Capsule())
                            }
                            .buttonStyle(.pressable)
                            .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .scrollIndicators(.hidden)
                .padding(.top, 12)
            }

            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(Array(search.items.prefix(12).enumerated()), id: \.offset) { i, item in
                        let p = Place(item: item)
                        let on = added.contains(p)
                        Button {
                            withAnimation(.snappy) { if on { added.removeAll { $0.id == p.id } } else { added.append(p) } }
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
                                    .font(.system(size: 24)).foregroundStyle(on ? p.experience.color : Theme.primaryText)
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

            VStack(spacing: 4) {
                StepButton(title: added.isEmpty ? "Add at least one" : "Put \(added.count) on my map", enabled: !added.isEmpty, action: next)
                Button("Skip for now", action: next)
                    .font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7)).frame(height: 44)
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .onAppear { if search.query.isEmpty { focused = true } }
    }
}

// MARK: - 6. Rate your favourite

private struct RateStep: View {
    let candidates: [Place]
    @Binding var favouriteID: String?
    @Binding var rating: Rating
    var next: () -> Void

    var body: some View {
        let fav = candidates.first { $0.id == favouriteID } ?? candidates.first
        StepScaffold(title: "Now, your favourite.", text: "Every spot gets a verdict. Slide it, and feel the difference between Solid and Obsessed.") {
            VStack(alignment: .leading, spacing: 14) {
                if candidates.count > 1 {
                    ScrollView(.horizontal) {
                        HStack(spacing: 8) {
                            ForEach(candidates) { p in
                                let on = p.id == fav?.id
                                Button { withAnimation(.snappy) { favouriteID = p.id } } label: {
                                    Text(p.name).font(Typo.secondary.weight(.semibold)).lineLimit(1)
                                        .foregroundStyle(on ? .white : Theme.ink)
                                        .padding(.horizontal, 14).frame(height: 38)
                                        .background(on ? Theme.primary : Theme.card, in: Capsule())
                                }
                                .buttonStyle(.pressable)
                            }
                        }
                    }
                    .scrollIndicators(.hidden)
                }
                if let fav, candidates.count == 1 {
                    HStack(spacing: 6) {
                        ExperienceIcon(experience: fav.experience, color: fav.experience.color).frame(width: 16, height: 16)
                        Text(fav.name).font(Typo.display(22)).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    .id(fav.id)
                    .transition(.opacity)
                }
                RatingSlider(rating: $rating)
            }
        } footer: {
            PrimaryButton(title: "Show me my map", action: next)
        }
    }
}

// MARK: - 7. The payoff: your map

private struct RevealStep: View {
    let places: [Place]
    let goodbye: String
    var next: () -> Void
    @State private var count = 0
    @State private var camera: MapCameraPosition = .automatic

    private var cities: Int { Set(places.map(\.city).filter { !$0.isEmpty }).count }
    private var areas: Int { Set(places.map { $0.city + "|" + $0.area }.filter { $0.count > 1 }).count }

    var body: some View {
        VStack(spacing: 0) {
            Map(position: $camera) {
                ForEach(places) { p in
                    Annotation(p.name, coordinate: p.coordinate, anchor: .center) { Pin(experience: p.experience) }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .environment(\.colorScheme, .dark)
            .allowsHitTesting(false)
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(alignment: .topLeading) {
                if let city = Self.mainCity(places) {
                    Text(city).font(Typo.secondary.weight(.semibold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(.white, in: Capsule())
                        .environment(\.colorScheme, .light)
                        .padding(14)
                }
            }
            .padding(.horizontal, 14).padding(.top, 14)
            .frame(maxHeight: .infinity)

            VStack(alignment: .leading, spacing: 6) {
                Text(goodbye).font(Typo.body.weight(.medium)).foregroundStyle(Color(uiColor: UIColor(hex: 0xF6D5D1)))
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(count)").font(Typo.display(84)).contentTransition(.numericText(value: Double(count)))
                    Text(places.count == 1 ? "spot on\nyour map" : "spots on\nyour map").font(Typo.display(24)).lineSpacing(-2)
                }
                HStack(spacing: 24) {
                    stat(cities, cities == 1 ? "city" : "cities")
                    stat(areas, areas == 1 ? "neighbourhood" : "neighbourhoods")
                }
                .padding(.top, 4)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin + 4).padding(.top, 22).padding(.bottom, 20)

            Button(action: next) {
                Text("Keep it growing").font(Typo.headline)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .foregroundStyle(Theme.onWhite)
                    .background(.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .buttonStyle(.pressable)
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .task(id: places.count) {
            camera = .region(Self.region(places))
            for i in 0...places.count {
                withAnimation(.snappy) { count = i }
                try? await Task.sleep(for: .milliseconds(places.count > 12 ? 40 : 90))
            }
        }
        .sensoryFeedback(.increase, trigger: count)
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("\(n)").font(Typo.display(26))
            Text(label).font(Typo.secondary).opacity(0.7)
        }
    }

    static func mainCity(_ places: [Place]) -> String? {
        Dictionary(grouping: places.filter { !$0.city.isEmpty }, by: \.city).max { $0.value.count < $1.value.count }?.key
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

// MARK: - 8. Nudges

private struct NudgeStep: View {
    let example: String
    var next: () -> Void
    @State private var shown = false
    var body: some View {
        StepScaffold(title: "We'll check in after you eat.", text: "One gentle nudge after a meal out, so nothing good slips away. Never more than that.") {
            VStack(spacing: 10) {
                notification(title: "How was \(example)?", body: "Two taps and it's on your map.", time: "now")
                    .opacity(shown ? 1 : 0).offset(y: shown ? 0 : -16)
                notification(title: "Eaten anywhere good lately?", body: "Your map's looking hungry. Log the next one in ten seconds.", time: "Sun")
                    .scaleEffect(0.95).opacity(shown ? 0.75 : 0).offset(y: shown ? 0 : -16)
            }
            .padding(.top, 10)
            .task {
                try? await Task.sleep(for: .milliseconds(AppConfig.demo ? 0 : 300))
                withAnimation(.spring(duration: 0.6, bounce: 0.35)) { shown = true }
            }
        } footer: {
            PrimaryButton(title: "Turn on nudges", icon: "bell") {
                Task {
                    _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
                    next()
                }
            }
            Button("Not now", action: next)
                .font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7)).frame(height: 44)
        }
    }

    private func notification(title: String, body: String, time: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image("Logo").resizable().scaledToFit().frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title).font(.system(.subheadline, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 4)
                    Text(time).font(Typo.caption).foregroundStyle(.secondary)
                }
                Text(body).font(.subheadline).fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(Theme.ink)
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 14, y: 6)
    }
}

// MARK: - 9. Save

private struct SaveStep: View {
    let count: Int
    var done: () -> Void
    var body: some View {
        StepScaffold(title: count > 0 ? "Keep your \(count) \(count == 1 ? "spot" : "spots") safe." : "Keep your spots safe.",
                     text: "Sign in to back up your map and photos, pick up on a new phone, and swap spots with friends.") {
            VStack(alignment: .leading, spacing: 14) {
                perk("lock.shield", "Backed up to your account, private to you")
                perk("iphone.gen3", "Restore everything on a new phone")
                perk("person.2", "See where your friends love")
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        } footer: {
            SignInButtons()
            Button("Not now, just let me log", action: done)
                .font(Typo.secondary.weight(.medium)).foregroundStyle(Theme.ink.opacity(0.7)).frame(height: 44)
        }
    }

    private func perk(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.primaryText).frame(width: 28)
            Text(text).font(Typo.body).foregroundStyle(Theme.ink)
        }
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
