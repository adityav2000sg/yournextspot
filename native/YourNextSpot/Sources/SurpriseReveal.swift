import SwiftUI
import MapKit
import CoreLocation
import CoreHaptics

// MARK: - Surprise me, as a total surprise
//
// One tap, no questions. The pick always has a vote behind it (a friend's Obsessed or Go back, your own hit list,
// or a best-of list), is somewhere you haven't logged, and is near you or in the city you're in. The server ranks
// the vouched ones the same way Recommend me's are ranked (`/recs/rank`); without it, a local score does.
// Then a reveal: the screen drops to coal, rings of ember light stream out of the centre while a rumble builds,
// and on one hard thud the rings stop and the spot fades in.

@MainActor
enum TotalSurprise {
    /// One reason someone vouches for a place.
    struct Vote: Hashable {
        enum Kind: Int { case friend, mine, guide, other }
        let kind: Kind
        var who: String? = nil
        var rating: Rating? = nil
        var source: String? = nil
        var line: String = ""
        var url: String? = nil
    }
    struct Candidate {
        let place: Place
        var votes: [Vote]
        let metres: Double
    }
    enum Outcome {
        case found(Surprise.Pick, [Vote])
        /// Nothing vouched in reach: the nearest vouched place anywhere, when there is one.
        case nothing(Surprise.Nearest?)
    }

    /// Demo builds have no server, so no guide lists: the demo city's best-of lists, for a real-looking reason.
    private static let demoGuides: [String: String] = [
        "odette": "Asia's 50 Best Restaurants", "burnt-ends": "Asia's 50 Best Restaurants",
        "tippling": "Asia's 50 Best Bars", "candlenut": "the MICHELIN Guide", "chye-seng": "the city's best coffee lists",
    ]

    /// Where to start from: you, when you're in the city Home is showing, else its centre.
    static func here(_ store: Store) async -> CLLocation {
        let c = await CityClock.focus(store.city)
        return CLLocation(latitude: c.latitude, longitude: c.longitude)
    }

    /// Every vouched place you haven't been to, in reach of `here`, with all its votes merged.
    static func candidates(store: Store, here: CLLocation, skipping: Set<String>) -> [Candidate] {
        var votes: [String: (Place, [Vote])] = [:]
        func add(_ p: Place, _ v: Vote) {
            guard !store.visited(p) else { return }
            var e = votes[p.id] ?? (p, [])
            if !e.1.contains(v) { e.1.append(v) }
            votes[p.id] = e
        }
        for p in store.wantToGo { add(p, Vote(kind: .mine, line: "On your hit list")) }
        for v in store.friendVisits where v.rating.rawValue >= Rating.goBack.rawValue {
            add(v.place, Vote(kind: .friend, who: v.friend.name, rating: v.rating, line: "\(v.friend.name): \(v.rating.short)"))
        }
        for k in Experience.allCases {
            for f in GuidePicks.shared.places(in: store.city, kind: k) {
                add(f.place, Vote(kind: .guide, source: f.source, line: f.line, url: f.url))
            }
        }
        if AppConfig.demo {
            for (id, e) in votes { if let g = demoGuides[id] { votes[id] = (e.0, e.1 + [Vote(kind: .guide, source: g, line: "On \(g)")]) } }
        }
        let t = TastePrefs.shared
        return votes.values.compactMap { p, v in
            let metres = here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng))
            guard metres <= 40_000, !skipping.contains(p.id), !t.rejected.contains(p.id), !t.rejectedNames.contains(p.name),
                  RightNow.today(p) != .shut else { return nil }
            return Candidate(place: p, votes: v, metres: metres)
        }
    }

    /// Races `work` against a deadline; nil when the deadline wins.
    private static func capped<T>(_ seconds: Double, _ work: @escaping @MainActor () async -> T?) async -> T? {
        guard seconds > 0.05 else { return nil }
        return await withTaskGroup(of: T?.self) { g in
            g.addTask { @MainActor in await work() }
            g.addTask { try? await Task.sleep(for: .seconds(seconds)); return nil }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    /// Spots Apple Maps lists nearby (real venues, no chains or junk, new to you), for the server to find votes for:
    /// Google's crowd, people on Chili, the press. Only the ones it vouches for ever come back.
    private static func nearby(_ here: CLLocation, radius: Double, store: Store) async -> [Place] {
        var items: [MKMapItem] = []
        await withTaskGroup(of: [MKMapItem].self) { g in
            for cats in [[MKPointOfInterestCategory.restaurant], [.cafe, .bakery], [.nightlife, .brewery, .winery]] {
                g.addTask {
                    let r = MKLocalPointsOfInterestRequest(center: here.coordinate, radius: min(radius, 8000))
                    r.pointOfInterestFilter = MKPointOfInterestFilter(including: cats)
                    return (try? await MKLocalSearch(request: r).start().mapItems) ?? []
                }
            }
            for await batch in g { items += batch }
        }
        var seen = Set<String>()
        return items.compactMap { item -> Place? in
            let name = item.name ?? ""
            guard !name.isEmpty, !Surprise.isJunk(name), !Surprise.isChain(name), !Surprise.isMallUnit(item) else { return nil }
            let p = Place(item: item)
            guard seen.insert(p.id).inserted, !store.visited(p) else { return nil }
            return p
        }
    }

    /// Gather, rank, pick. `names` gets the real candidate names straight away, for the scan during the reveal.
    /// Answers within about 6 s of the tap: past that, the best of what's vouched on the phone.
    static func find(store: Store, skipping: Set<String>, names: @escaping ([String]) -> Void) async -> Outcome {
        let began = Date.now
        func left() -> Double { 6 - Date.now.timeIntervalSince(began) }
        // Best-of lists resolve in the background; give them a moment, then use whatever's ready.
        let hour = RightNow.hour
        let loader = Task { await GuidePicks.shared.load(city: store.city, kinds: RightNow.order(hour)) }
        _ = await capped(1.0) { await loader.value; return true }
        let here = await here(store)
        // Places you were shown in the last few days sit out, unless that leaves nothing.
        let recent = Set(RecentPick.load().filter { ($0.at ?? .distantPast) > Date.now.addingTimeInterval(-4 * 86_400) }.map(\.place.id))
        var all = candidates(store: store, here: here, skipping: skipping.union(recent))
        if all.isEmpty { all = candidates(store: store, here: here, skipping: skipping) }
        names(all.map(\.place.name).shuffled())

        // The kinds of place that suit the hour first (coffee by day, bars from 5 pm); anything if none do.
        let suits = RightNow.order(hour)
        let timely = all.filter { suits.contains($0.place.experience) }
        let pool0 = timely.isEmpty ? all : timely
        // Near you first: a walk, then a quick ride, then anywhere in the city.
        var radius = 40_000.0, pool = pool0
        for r in [3_000.0, 8_000] {
            let near = pool0.filter { $0.metres <= r }
            if !near.isEmpty { radius = r; pool = near; break }
        }
        if pool.isEmpty { radius = 3_000 }

        // The same ranking Recommend me uses, in surprise mode: every pick has a vote behind it, never one you've
        // logged, and any of the best five can win. Apple's nearby spots go along so Google's crowd and people on
        // Chili can vouch for them too.
        let t = TastePrefs.shared
        let out = t.rejected.union(skipping).union(recent)
        let found = await capped(min(2, left())) { await nearby(here, radius: radius, store: store) } ?? []
        let extras = found.filter { p in !out.contains(p.id) && !t.rejectedNames.contains(p.name) && suits.contains(p.experience)
            && !pool.contains { $0.place.id == p.id } }
        if all.count < 6, !extras.isEmpty { names((all.map(\.place.name) + extras.prefix(8).map(\.name)).shuffled()) }
        let sent = pool.map { ($0.place, false) } + extras.prefix(max(0, 40 - pool.count)).map { ($0, false) }
        var ranked: [SmartPicks.Ranked]?
        if !sent.isEmpty {
            ranked = await capped(left()) {
                await SmartPicks.rank(sent, store: store, openNow: true, alsoSkip: Array(skipping), here: here, radius: radius, surprise: true)
            }
        }

        var byID = Dictionary(pool.map { ($0.place.id, $0) }, uniquingKeysWith: { a, _ in a })
        for p in extras where byID[p.id] == nil {
            byID[p.id] = Candidate(place: p, votes: [], metres: here.distance(from: CLLocation(latitude: p.lat, longitude: p.lng)))
        }
        // The server's order (it already chose its lead from the best five); only ones with a vote, from it or us.
        var chosen: (Candidate, SmartPicks.Ranked?)?
        for r in ranked ?? [] {
            guard let c = byID[r.key], !store.visited(c.place), r.vouch != nil || !c.votes.isEmpty else { continue }
            chosen = (c, r); break
        }
        // No answer in time (or no server, as in demo): the best of the phone's own vouched places.
        if chosen == nil {
            let taste = Surprise.Taste(store)
            let local = pool.map { c -> (Candidate, Double) in
                var s = 0.0
                for v in c.votes {
                    switch v.kind {
                    case .friend: s += v.rating == .obsessed ? 3 : 2
                    case .mine: s += 2.5
                    case .guide: s += 2
                    case .other: s += 1
                    }
                }
                if let cz = c.place.realCuisine?.lowercased(), taste.lovedCuisines.contains(cz) { s += 1 }
                if let w = taste.experience[c.place.experience], w > 0 { s += w }
                s -= c.metres / radius * 1.5
                return (c, s)
            }
            .sorted { $0.1 > $1.1 }
            // Any of the best five, as the server does.
            if let c = local.prefix(5).randomElement()?.0 { chosen = (c, nil) }
        }
        guard let chosen else {
            return .nothing(await capped(4) { await Surprise.nearestVouched(from: here, store: store, filter: nil, beyond: 0, skipping: skipping) })
        }
        let (c, r) = chosen
        var votes = c.votes
        // What the server knows about who vouched, when it's a vote we didn't already have: a guide, Google's
        // crowd, people on Chili, the press. Unknown kinds count as "other", in their own words.
        if let v = r?.vouch {
            let kind: Vote.Kind = switch v.kind { case "friend": .friend; case "favourite": .mine; case "guide": .guide; default: .other }
            if kind == .guide || kind == .other, !votes.contains(where: { $0.kind == kind }) {
                votes.append(Vote(kind: kind, source: v.source, line: v.line, url: v.url))
            }
        }
        guard !votes.isEmpty else { return .nothing(nil) }
        let line = reason(votes)
        let lead = votes.min { $0.kind.rawValue < $1.kind.rawValue }
        let vouch = lead.map {
            SmartPicks.Vouch(kind: r?.vouch?.kind ?? ($0.kind == .friend ? "friend" : $0.kind == .mine ? "favourite" : "guide"),
                             line: line, source: $0.source, url: $0.url)
        }
        let pick = Surprise.Pick(place: c.place, reason: line, rating: r?.rating, ratingCount: r?.ratingCount, tags: r?.tags,
                                 signature: r?.signature, buzz: r?.buzz, mapsUri: r?.google?.mapsUri, priceLevel: r?.google?.priceLevel, vouch: vouch)
        return .found(pick, votes)
    }

    /// One line for why: a friend's verdict leads, then where it's listed, then any other vote in its own words
    /// (Google's crowd, people on Chili). "Priya's Obsessed, and it's on Asia's 50 Best Bars"; "On your hit list,
    /// and in the MICHELIN Guide"; "4.7 on Google from 2,300 people".
    static func reason(_ votes: [Vote]) -> String {
        let friends = votes.filter { $0.kind == .friend }.sorted { ($0.rating?.rawValue ?? 0) > ($1.rating?.rawValue ?? 0) }
        var lead: String?
        if let f = friends.first, let who = f.who {
            if friends.count > 1, let other = friends[1].who {
                lead = friends.prefix(2).allSatisfy({ $0.rating == .obsessed }) ? "\(who) and \(other) are Obsessed" : "\(who) and \(other) would go back"
            } else {
                lead = f.rating == .obsessed ? "\(who)'s Obsessed" : "\(who) would go back"
            }
        }
        // Where it's listed: a best-of list, then your own hit list.
        var on: [String] = []
        let guide = votes.first { $0.kind == .guide }
        if let s = guide?.source, !s.isEmpty { on.append((s.localizedCaseInsensitiveContains("guide") ? "in " : "on ") + s) }
        if votes.contains(where: { $0.kind == .mine }) { on.append("on your hit list") }
        // A vote in its own words: a guide with no list name, Google's crowd, people on Chili, the press.
        let own = ((guide?.source ?? "").isEmpty ? guide?.line : nil) ?? votes.first { $0.kind == .other }?.line
        func lower(_ s: String) -> String {
            guard let c = s.first, c.isUppercase, !s.hasPrefix("Chili"), s.dropFirst().first?.isUppercase != true else { return s }
            return c.lowercased() + s.dropFirst()
        }
        if let lead {
            if let first = on.first { return "\(lead), and it's \(first)" }
            if let own { return "\(lead), and \(lower(own))" }
            return lead
        }
        guard !on.isEmpty else { return own ?? "Someone you trust vouches for it" }
        let line = on.prefix(2).joined(separator: ", and ")
        return line.prefix(1).uppercased() + line.dropFirst()
    }
}

// MARK: - The rumble and the thud

/// A continuous rumble that rises in strength and sharpness, then one hard transient when the spot lands.
/// Without Core Haptics, a run of impacts that quicken and harden, then a heavy one.
@MainActor
final class RevealHaptics {
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?
    private var ticks: Task<Void, Never>?
    private let rich = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    private func ready() -> CHHapticEngine? {
        guard rich else { return nil }
        if let engine { try? engine.start(); return engine }
        guard let e = try? CHHapticEngine() else { return nil }
        e.playsHapticsOnly = true
        e.resetHandler = { [weak e] in try? e?.start() }
        try? e.start()
        engine = e
        return e
    }

    func rumble(over seconds: Double) {
        stop()
        guard let e = ready() else { fallback(over: seconds); return }
        let s = max(0.4, seconds)
        let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.12),
        ], relativeTime: 0, duration: 30)
        let intensity = CHHapticParameterCurve(parameterID: .hapticIntensityControl, controlPoints: [
            .init(relativeTime: 0, value: 0.12), .init(relativeTime: s * 0.45, value: 0.35),
            .init(relativeTime: s * 0.8, value: 0.7), .init(relativeTime: s, value: 1),
        ], relativeTime: 0)
        let sharp = CHHapticParameterCurve(parameterID: .hapticSharpnessControl, controlPoints: [
            .init(relativeTime: 0, value: 0), .init(relativeTime: s * 0.6, value: 0.2), .init(relativeTime: s, value: 0.55),
        ], relativeTime: 0)
        do {
            let p = try e.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameterCurves: [intensity, sharp]))
            try p.start(atTime: CHHapticTimeImmediate)
            player = p
        } catch {
            fallback(over: seconds)
        }
    }

    /// The landing: one hard hit, with a short low tail so it has weight.
    func thud() {
        stop()
        if let e = ready() {
            let hit = CHHapticEvent(eventType: .hapticTransient, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.75),
            ], relativeTime: 0)
            let tail = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.45),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.05),
            ], relativeTime: 0.01, duration: 0.14)
            if let p = try? e.makePlayer(with: CHHapticPattern(events: [hit, tail], parameters: [])), (try? p.start(atTime: CHHapticTimeImmediate)) != nil { return }
        }
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred(intensity: 1)
    }

    func stop() {
        ticks?.cancel(); ticks = nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }

    private func fallback(over seconds: Double) {
        ticks = Task { @MainActor in
            let soft = UIImpactFeedbackGenerator(style: .soft), rigid = UIImpactFeedbackGenerator(style: .rigid)
            soft.prepare(); rigid.prepare()
            let start = Date.now
            while !Task.isCancelled {
                let q = min(1, Date.now.timeIntervalSince(start) / max(0.4, seconds))
                (q < 0.6 ? soft : rigid).impactOccurred(intensity: 0.3 + 0.6 * q)
                try? await Task.sleep(for: .milliseconds(Int(150 - 90 * q)))
            }
        }
    }
}

// MARK: - The tunnel

/// Concentric rings of ember light streaming out of the centre, quickening as the reveal goes on.
/// Abstract light only: nothing here is a photo.
struct EmberTunnel: View {
    let start: Date
    /// How long the build-up lasts; after it the rings hold their top speed until the spot lands.
    let duration: Double
    var paused = false

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: paused)) { tl in
            Canvas { ctx, size in
                Self.draw(&ctx, size: size, t: max(0, tl.date.timeIntervalSince(start)), length: duration)
            }
        }
        .accessibilityHidden(true)
    }

    private static let rings = 18
    /// Distance travelled, in rings: a steady start that builds (the integral of a speed rising with t²).
    nonisolated static func travel(_ t: Double, _ length: Double) -> Double {
        let a = 3.5, b = 16.0, T = max(length, 0.4)
        if t <= T { return a * t + b * t * t * t / (3 * T * T) }
        return a * T + b * T / 3 + (a + b) * (t - T)
    }

    nonisolated static func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double, length: Double) {
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let reach = hypot(size.width, size.height) / 2 * 1.05
        let q = min(1, t / max(length, 0.4))
        let n = Double(rings)
        let phase = travel(t, length)
        ctx.blendMode = .plusLighter

        // The light at the far end, brightening as you near it.
        let core = 70 + 150 * q
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - core, y: c.y - core, width: core * 2, height: core * 2)),
                 with: .radialGradient(Gradient(colors: [Ember.emberHi.opacity(0.2 + 0.5 * q), Ember.ember.opacity(0.12 + 0.2 * q), Ember.emberLo.opacity(0)]),
                                       center: c, startRadius: 0, endRadius: core))

        var paths: [(Path, Color, CGFloat, Double)] = []
        for i in 0..<rings {
            let u = (Double(i) + phase).truncatingRemainder(dividingBy: n) / n
            let r = reach * pow(u, 2.4)
            guard r > 1.5 else { continue }
            let color = u < 0.25 ? Ember.emberHi : (u < 0.65 ? Ember.ember : Ember.emberLo)
            let alpha = min(1, u * 6) * (0.35 + 0.65 * q)
            paths.append((Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), color, 0.8 + 10 * u * u, alpha))
        }
        // The glow: the same rings, wide and blurred, under the sharp ones.
        ctx.drawLayer { g in
            g.addFilter(.blur(radius: 12))
            g.blendMode = .plusLighter
            for p in paths { g.stroke(p.0, with: .color(Ember.glow.opacity(p.3 * 0.7)), lineWidth: p.2 * 3.5) }
        }
        for p in paths { ctx.stroke(p.0, with: .color(p.1.opacity(p.3)), lineWidth: p.2) }
    }
}

// MARK: - Weight

/// Presses that feel heavy: a firm impact going down, a rigid click coming up, and a slow, damped settle.
struct HeavyPressStyle: ButtonStyle {
    /// Off for anything holding a photo: photos never zoom.
    var shrink = true
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(shrink && configuration.isPressed ? 0.97 : 1)
            .opacity(!enabled ? 0.45 : (configuration.isPressed && !shrink ? 0.85 : 1))
            .animation(configuration.isPressed ? .spring(response: 0.2, dampingFraction: 0.9) : .spring(response: 0.5, dampingFraction: 0.85),
                       value: configuration.isPressed)
            .sensoryFeedback(.impact(weight: .heavy, intensity: 0.8), trigger: configuration.isPressed) { _, new in new && enabled }
            .sensoryFeedback(.impact(flexibility: .rigid, intensity: 0.4), trigger: configuration.isPressed) { old, new in old && !new && enabled }
    }
}

// MARK: - The screen

/// Full screen: the reveal, then the spot. Home's Surprise and Find a spot's Surprise me both open this.
struct SurpriseReveal: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Open the place page (after this closes).
    var onOpen: (Place) -> Void
    /// "Nothing new with a vote behind it": the one way on, to find a spot.
    var onSearch: (() -> Void)? = nil

    #if DEBUG
    /// `-surpriseReveal` opens the reveal on launch; `-surpriseResult` goes straight to the card (screenshots).
    static var launchFlag: Bool { Launch.has("-surpriseReveal") || Launch.has("-surpriseResult") }
    #else
    static var launchFlag: Bool { false }
    #endif

    private enum Stage: Equatable { case tunnel, result, nothing }
    @State private var stage: Stage = .tunnel
    @State private var pick: Surprise.Pick?
    @State private var votes: [TotalSurprise.Vote] = []
    /// With nothing in reach: the nearest vouched place, to go to anyway.
    @State private var nearest: Surprise.Nearest?
    @State private var outcome: TotalSurprise.Outcome?
    @State private var names: [String] = []
    @State private var started = Date.now
    @State private var length = 2.5
    @State private var minimumDone = false
    @State private var skipped: Set<String> = []
    @State private var run = 0
    @State private var haptics = RevealHaptics()
    /// The whole screen fades in over what's under it, and out again: never a slide.
    @State private var shown = false

    private static let coal = Ember.c(0x0B0807)
    private static let cream = Ember.cream
    private let settle = Animation.spring(response: 0.5, dampingFraction: 0.85)

    var body: some View {
        ZStack {
            Self.coal.ignoresSafeArea()
            if !reduceMotion, length > 0 {
                EmberTunnel(start: started, duration: length, paused: stage != .tunnel)
                    .ignoresSafeArea()
                    .opacity(stage == .tunnel ? 1 : 0)
                    .animation(.easeOut(duration: 0.35), value: stage)
            }
            if stage == .tunnel {
                ScanNames(names: names, start: started)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 120)
                    .transition(.opacity)
            }
            if stage == .result, let pick {
                ResultCard(pick: pick, votes: votes, onGo: { go(pick.place) }, onOpen: { open(pick.place) },
                           onAnother: { another(after: pick) })
                    .transition(.opacity)
            }
            if stage == .nothing { nothing.transition(.opacity) }
        }
        .overlay(alignment: .topTrailing) {
            Button { close() } label: {
                Image(systemName: "xmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Self.cream)
                    .frame(width: 44, height: 44)
                    .background(Color.white.opacity(0.1), in: Circle())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityLabel("Close")
            .padding(.horizontal, Theme.margin).padding(.top, 8)
        }
        // Tap anywhere during the reveal to skip to the spot.
        .contentShape(Rectangle())
        .onTapGesture { if stage == .tunnel { skip() } }
        .accessibilityAction(named: "Skip") { if stage == .tunnel { skip() } }
        .opacity(shown ? 1 : 0)
        .presentationBackground(.clear)
        .environment(\.colorScheme, .dark)
        .statusBarHidden(stage == .tunnel)
        .onAppear {
            withAnimation(.easeOut(duration: 0.3)) { shown = true }
            guard run == 0 else { return }
            #if DEBUG
            if Launch.has("-surpriseResult") { start(length: 0); return }
            #endif
            start(length: 2.5)
        }
        .onDisappear { haptics.stop() }
    }

    // MARK: Running the reveal

    private func start(length: Double) {
        run += 1
        let id = run
        let d = reduceMotion ? min(length, 0.6) : length
        self.length = d
        started = .now
        minimumDone = d == 0
        outcome = nil
        names = []
        withAnimation(.easeOut(duration: 0.3)) { stage = .tunnel }
        if d > 0, !reduceMotion { haptics.rumble(over: d) }
        let skipping = skipped
        Task {
            let o = await TotalSurprise.find(store: store, skipping: skipping) { n in if id == run { names = n } }
            guard id == run else { return }
            outcome = o
            land(id)
        }
        if d > 0 {
            Task {
                try? await Task.sleep(for: .seconds(d))
                guard id == run else { return }
                minimumDone = true
                land(id)
            }
        }
    }

    /// The thud: when the pick is in and the build-up has run (or you tapped to skip). Nothing to show lands at once.
    private func land(_ id: Int) {
        guard id == run, stage == .tunnel, let outcome else { return }
        switch outcome {
        case .found(let p, let v):
            guard minimumDone else { return }
            haptics.thud()
            pick = p; votes = v
            _ = RecentPick.remember(p)
            withAnimation(settle) { stage = .result }
        case .nothing(let n):
            nearest = n
            haptics.stop()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            withAnimation(settle) { stage = .nothing }
        }
    }

    private func skip() {
        minimumDone = true
        land(run)
    }

    private func another(after p: Surprise.Pick) {
        skipped.insert(p.place.id)
        start(length: 1.2)
    }

    private func go(_ p: Place) {
        let m = MKMapItem(placemark: MKPlacemark(coordinate: p.coordinate))
        m.name = p.name
        m.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDefault])
    }

    /// Fade out, then leave without the cover's slide.
    private func close(then next: (() -> Void)? = nil) {
        haptics.stop()
        run += 1
        withAnimation(.easeOut(duration: 0.25)) { shown = false }
        Task {
            try? await Task.sleep(for: .milliseconds(250))
            var t = Transaction()
            t.disablesAnimations = true
            withTransaction(t) { dismiss() }
            next?()
        }
    }

    private func open(_ p: Place) {
        close { onOpen(p) }
    }

    // MARK: Nothing to show

    private var nothing: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            Text("Nothing new with a vote behind it near you yet")
                .font(Typo.display(30)).foregroundStyle(Self.cream)
                .fixedSize(horizontal: false, vertical: true)
            if let n = nearest {
                let how = n.metres > 1500 ? "by car" : "on foot"
                Text("Nearest with a vote: \(n.pick.place.name), \(n.minutes) min \(how).")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.75))
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("When a friend rates somewhere Obsessed or Go back, or you save a spot to your hit list, it can turn up here.")
                    .font(Typo.body).foregroundStyle(Self.cream.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button {
                if let n = nearest {
                    // That one, as the pick.
                    haptics.thud()
                    pick = n.pick; votes = []
                    _ = RecentPick.remember(n.pick)
                    withAnimation(settle) { stage = .result }
                } else {
                    close { onSearch?() }
                }
            } label: {
                Label(nearest == nil ? "Find a spot" : "Show me", systemImage: nearest == nil ? "magnifyingglass" : "arrow.right")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
        }
        .padding(Theme.margin)
    }
}

/// While the rings run: a few real candidate names, fading in and out in small type, as if being scanned.
private struct ScanNames: View {
    let names: [String]
    let start: Date
    @State private var index = 0
    var body: some View {
        ZStack {
            if !names.isEmpty {
                Text(names[index % names.count])
                    .font(Typo.caption)
                    .foregroundStyle(Ember.cream.opacity(0.55))
                    .lineLimit(1)
                    .id(index)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 40)
        .accessibilityHidden(true)
        .task(id: names) {
            index = 0
            guard names.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(340))
                withAnimation(.easeInOut(duration: 0.22)) { index += 1 }
            }
        }
    }
}

/// The spot: one big card on coal. Photo, name, what and where, and the one reason it was picked.
private struct ResultCard: View {
    let pick: Surprise.Pick
    let votes: [TotalSurprise.Vote]
    var onGo: () -> Void
    var onOpen: () -> Void
    var onAnother: () -> Void
    @EnvironmentObject var store: Store

    private var place: Place { pick.place }
    private static let cream = Ember.cream
    private static let card = Ember.c(0x1A1210)

    private var icon: String {
        switch votes.map(\.kind).min(by: { $0.rawValue < $1.rawValue }) {
        case .friend: "person.2.fill"
        case .mine: "bookmark.fill"
        case .guide: "book.closed.fill"
        case .other: pick.vouch?.kind == "crowd" ? "chart.line.uptrend.xyaxis" : pick.vouch?.kind == "chili" ? "flame.fill" : "checkmark.seal.fill"
        case nil: "checkmark.seal.fill"
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Button(action: onOpen) {
                    VStack(alignment: .leading, spacing: 14) {
                        PlaceThumb(place: place, size: CGSize(width: 900, height: 700), corner: 22, hero: true, googleMark: true)
                            .frame(height: 300)
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        VStack(alignment: .leading, spacing: 8) {
                            Text(place.name)
                                .font(Typo.display(40)).foregroundStyle(Self.cream)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text([place.realCuisine ?? place.experience.single.capitalized, place.area.isEmpty ? nil : place.area]
                                .compactMap { $0 }.joined(separator: " · "))
                                .font(Typo.secondary).foregroundStyle(Self.cream.opacity(0.65))
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .buttonStyle(HeavyPressStyle(shrink: false))
                .accessibilityHint("Opens the full page")

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: icon).scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.emberHi)
                    Text(pick.reason).font(Typo.body).foregroundStyle(Self.cream)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 6)
                .padding(.top, 16)
            }
            .padding(14)
            .padding(.bottom, 6)
            .background(Self.card, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(Ember.ember.opacity(0.22), lineWidth: 1))
            .shadow(color: Ember.glow.opacity(0.22), radius: 40, y: 10)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 64)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) { actions }
    }

    private var actions: some View {
        let saved = store.wantToGo.contains(place)
        return VStack(spacing: 12) {
            Button(action: onGo) {
                Label("Go", systemImage: "arrow.triangle.turn.up.right.diamond.fill")
                    .font(Typo.headline).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .emberFill(Capsule())
            }
            .buttonStyle(HeavyPressStyle())
            .accessibilityHint("Directions in Maps")
            HStack(spacing: 12) {
                Button { store.setHitList(place, on: !saved) } label: {
                    Label(saved ? "Saved" : "Save", systemImage: saved ? "bookmark.fill" : "bookmark")
                        .font(Typo.headline).foregroundStyle(saved ? Ember.emberHi : Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white.opacity(0.08), in: Capsule())
                        .contentTransition(.opacity)
                }
                .buttonStyle(HeavyPressStyle())
                .accessibilityValue(saved ? "On your hit list" : "")
                Button(action: onAnother) {
                    Label("Another", systemImage: "arrow.clockwise")
                        .font(Typo.headline).foregroundStyle(Self.cream)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(Color.white.opacity(0.08), in: Capsule())
                }
                .buttonStyle(HeavyPressStyle())
            }
        }
        .padding(.horizontal, Theme.margin)
        .padding(.top, 10).padding(.bottom, 8)
        .background(Ember.c(0x0B0807))
    }
}
