import SwiftUI

// MARK: - Taste match on a friend's profile: the flagship moment.
// A short ember band: both of you, the match counting up, a named verdict and a share button. Short on purpose, so their
// latest spots are on the first screen.

enum TasteMatch {
    /// Shared places it takes before there's a number (the server's threshold too).
    static let threshold = 3

    struct Verdict { let name: String; let line: String }

    static func verdict(_ a: Int) -> Verdict {
        switch a {
        case 90...: Verdict(name: String(localized: "Taste twins"), line: String(localized: "You'd share a tasting menu without a fight."))
        case 75..<90: Verdict(name: String(localized: "Same wavelength"), line: String(localized: "You can order for each other and nobody sulks."))
        case 60..<75: Verdict(name: String(localized: "Mostly aligned"), line: String(localized: "Agree on dinner, debate dessert."))
        case 40..<60: Verdict(name: String(localized: "Agree to disagree"), line: String(localized: "Split the starters. Argue about the mains."))
        default: Verdict(name: String(localized: "Opposites attract"), line: String(localized: "One of you is wrong. Dinner will settle it."))
        }
    }

    static func first(_ name: String) -> String { FirstName.of(name) }

    // MARK: First appearance, per friend

    private static let seenKey = "tasteMatch.counted"
    static func hasCounted(_ id: String) -> Bool {
        #if DEBUG
        if Launch.has("-tasteReplay") { return false }
        #endif
        return (UserDefaults.standard.stringArray(forKey: seenKey) ?? []).contains(id)
    }
    static func markCounted(_ id: String) {
        var all = UserDefaults.standard.stringArray(forKey: seenKey) ?? []
        guard !all.contains(id) else { return }
        all.append(id)
        UserDefaults.standard.set(Array(all.suffix(500)), forKey: seenKey)
    }

    #if DEBUG
    /// -tasteSplit: a close call with a split. -tasteNone: not enough places in common yet.
    static func debugOverride(_ t: FriendProfile.Taste?) -> FriendProfile.Taste? {
        if Launch.has("-tasteNone") {
            return .init(shared: 1, agreement: nil, bothLoved: [], splits: [])
        }
        if Launch.has("-tasteSplit") {
            return .init(shared: 9, agreement: 48,
                         bothLoved: [.init(name: "Atlas", city: "Singapore"), .init(name: "Kiln", city: "London")],
                         splits: [.init(name: "Bao Soho", city: "London", mine: 2, theirs: 5),
                                  .init(name: "Bar Cicheti", city: "Singapore", mine: 5, theirs: 3)])
        }
        return t
    }
    #endif
}

/// A press that gives a little and taps, for tiles and the number.
struct TastePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .weightedPress(configuration.isPressed, feel: PressFeel.secondary)
    }
}

struct TasteMatchHero: View {
    let friend: Friend
    let taste: FriendProfile.Taste
    var onShare: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int
    @State private var landed = 0

    init(friend: Friend, taste: FriendProfile.Taste, onShare: @escaping () -> Void) {
        self.friend = friend; self.taste = taste; self.onShare = onShare
        let a = taste.agreement ?? 0
        let counts = !UIAccessibility.isReduceMotionEnabled && !TasteMatch.hasCounted(friend.id)
        _shown = State(initialValue: counts ? 0 : a)
    }

    private var them: String { TasteMatch.first(friend.name) }
    private var agreement: Int? { taste.shared >= TasteMatch.threshold ? taste.agreement : nil }
    private let cream = Ember.cream

    var body: some View {
        Group {
            if let a = agreement { score(a) } else { locked }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.colorScheme, .dark)
        .background(Ember.yes, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .sensoryFeedback(.impact(weight: .medium), trigger: landed)
        .task(id: taste.agreement) { await countUp(force: false) }
    }

    // MARK: Parts

    private var faces: some View {
        HStack(spacing: -12) {
            MyFace(size: 38).overlay(Circle().strokeBorder(Ember.cream, lineWidth: 2))
            Avatar(friend: friend, size: 38).overlay(Circle().strokeBorder(Ember.cream, lineWidth: 2))
        }
        .accessibilityHidden(true)
    }

    private func score(_ a: Int) -> some View {
        let v = TasteMatch.verdict(a)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                faces
                Text("You and \(them)").font(.system(.headline)).foregroundStyle(cream).lineLimit(1)
                Spacer(minLength: 0)
                Button(action: onShare) { IconCircleLabel(icon: "square.and.arrow.up", size: 38) }
                    .buttonStyle(.circle(.light))
                    .accessibilityLabel("Share your match")
            }
            HStack(alignment: .center, spacing: 16) {
                number(a)
                VStack(alignment: .leading, spacing: 4) {
                    Text(v.name).typo(.group).foregroundStyle(cream).fixedSize(horizontal: false, vertical: true)
                    Text("Taste match, from \(taste.shared) places you've both been").font(Typo.secondary).foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)   // no Spacer: its gap cost the words a third line on a small iPhone
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Taste match \(a) percent. \(v.name). From \(taste.shared) places you've both been")
        }
    }

    @ViewBuilder private func number(_ a: Int) -> some View {
        let text = ZStack(alignment: .leading) {
            // The final width holds the space, so the line doesn't jump while it counts.
            Text("\(a)%").hidden()
            Text("\(shown)%")
        }
        .typo(.hero).monospacedDigit()
        .foregroundStyle(cream)
        .lineLimit(1).minimumScaleFactor(0.5)
        #if DEBUG
        // DEBUG: tap the number to watch it count again.
        Button { Task { await countUp(force: true) } } label: { text }.buttonStyle(TastePressStyle())
        #else
        text
        #endif
    }

    private var locked: some View {
        let short = max(1, TasteMatch.threshold - taste.shared)
        return HStack(spacing: 12) {
            faces
            VStack(alignment: .leading, spacing: 4) {
                Text("Taste match").font(.system(.headline)).foregroundStyle(cream)
                Text("\(short) more places in common unlocks it").font(.system(.subheadline)).foregroundStyle(.white.opacity(0.82))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Count-up

    private func countUp(force: Bool) async {
        guard let a = agreement else { return }
        if reduceMotion { shown = a; return }
        if !force && TasteMatch.hasCounted(friend.id) { shown = a; return }
        TasteMatch.markCounted(friend.id)
        shown = 0
        try? await Task.sleep(for: .milliseconds(250))
        let steps = 40
        for i in 1...steps {
            try? await Task.sleep(for: .milliseconds(28))
            if Task.isCancelled { shown = a; return }
            let t = Double(i) / Double(steps)
            shown = Int((Double(a) * (1 - pow(1 - t, 3))).rounded())
        }
        shown = a
        landed += 1
    }
}

// MARK: - The story card: 9:16, ember, initials only (never a photo of a person).

struct TasteShareCard: View {
    let me: String
    let meHue: Double
    let friend: Friend
    let agreement: Int
    let loved: [String]

    var body: some View {
        let v = TasteMatch.verdict(agreement)
        let them = TasteMatch.first(friend.name)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image("Logo").resizable().scaledToFill().frame(width: 28, height: 28)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text("chili").font(Typo.fixedDisplay(20))   // design-ok: share poster
                Spacer()
                Text("Taste match").font(.system(size: 15, weight: .semibold)).opacity(0.85)
            }
            Spacer(minLength: 24)
            HStack(spacing: -16) {
                initial(me, hue: meHue)
                initial(friend.initials, hue: friend.hue)
            }
            Text("\(me) and \(them)").font(Typo.fixedDisplay(28)).lineLimit(2).minimumScaleFactor(0.7)   // design-ok: share poster
                .padding(.top, 16)
            Text("\(agreement)%").font(Typo.fixedDisplay(150)).lineLimit(1).minimumScaleFactor(0.5)   // design-ok: share poster
                .padding(.top, -8)
            Text(v.name).font(Typo.fixedDisplay(40)).lineLimit(1).minimumScaleFactor(0.6)   // design-ok: share poster
            Text(v.line).font(.system(size: 17)).opacity(0.85).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            if !loved.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Both obsessed").font(.system(size: 15, weight: .semibold)).opacity(0.75)
                    ForEach(loved.prefix(3), id: \.self) { n in
                        Text(n).font(Typo.fixedDisplay(22)).lineLimit(1).minimumScaleFactor(0.7)   // design-ok: share poster
                    }
                }
                .padding(.top, 24)
            }
            Spacer(minLength: 24)
            HStack(spacing: 12) {
                QRCode(text: ShareLinks.appStore(.shareCard).absoluteString).frame(width: 42, height: 42)
                    .padding(4).background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Find your taste match").font(.system(size: 15, weight: .semibold))
                    Text("Chili on the App Store").font(.system(size: 13)).opacity(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.2)).frame(height: 1) }
        }
        .foregroundStyle(Ember.cream)
        .padding(24)
        .frame(width: 360, height: 640)
        .background(Ember.emberLo)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private func initial(_ text: String, hue: Double) -> some View {
        Monogram(initial: String(text.prefix(1)).uppercased(), hue: hue, size: 62)
            .overlay(Circle().strokeBorder(Ember.cream, lineWidth: 2))
    }

    @MainActor static func image(_ card: TasteShareCard) -> UIImage? {
        let r = ImageRenderer(content: card)
        r.scale = 3
        return r.uiImage
    }
}

/// DEBUG -tasteShare: the story card on screen, as it'll be shared.
struct TasteSharePreview: View {
    let card: TasteShareCard
    var onShare: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 20) {
            card
                .clipShape(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            EmberButton(title: String(localized: "Share your match"), icon: "square.and.arrow.up") { onShare() }
                .padding(.horizontal, Theme.margin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
        .overlay(alignment: .topLeading) { IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44) { dismiss() }.padding(.horizontal, Theme.margin).padding(.top, 16) }
    }
}
