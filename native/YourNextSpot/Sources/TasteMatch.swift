import SwiftUI

// MARK: - Taste match on a friend's profile: the flagship moment.
// An ember band with both of you, the match counting up, a named verdict, what you both love and the one you'll argue
// about. Under it: plan a night out together, or share the match as a story card.

enum TasteMatch {
    /// Shared places it takes before there's a number (the server's threshold too).
    static let threshold = 3

    struct Verdict { let name: String; let line: String }

    static func verdict(_ a: Int) -> Verdict {
        switch a {
        case 90...: Verdict(name: "Taste twins", line: "You'd share a tasting menu without a fight.")
        case 75..<90: Verdict(name: "Same wavelength", line: "You can order for each other and nobody sulks.")
        case 60..<75: Verdict(name: "Mostly aligned", line: "Agree on dinner, debate dessert.")
        case 40..<60: Verdict(name: "Agree to disagree", line: "Split the starters. Argue about the mains.")
        default: Verdict(name: "Opposites attract", line: "One of you is wrong. Dinner will settle it.")
        }
    }

    static func first(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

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

/// A press that shrinks a little and ticks, for tiles and the number.
struct TastePressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.45), value: configuration.isPressed)
            .sensoryFeedback(.selection, trigger: configuration.isPressed) { _, new in new }
    }
}

struct TasteMatchHero: View {
    let friend: Friend
    let taste: FriendProfile.Taste
    let summary: FriendSummary
    var onTogether: () -> Void
    var onShare: () -> Void

    @EnvironmentObject var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int
    @State private var landed = 0
    @State private var replays = 0

    init(friend: Friend, taste: FriendProfile.Taste, summary: FriendSummary,
         onTogether: @escaping () -> Void, onShare: @escaping () -> Void) {
        self.friend = friend; self.taste = taste; self.summary = summary
        self.onTogether = onTogether; self.onShare = onShare
        let a = taste.agreement ?? 0
        let counts = !UIAccessibility.isReduceMotionEnabled && !TasteMatch.hasCounted(friend.id)
        _shown = State(initialValue: counts ? 0 : a)
    }

    private var them: String { TasteMatch.first(friend.name) }
    private var agreement: Int? { taste.shared >= TasteMatch.threshold ? taste.agreement : nil }
    private let cream = Ember.cream

    var body: some View {
        VStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 22) {
                top
                if let a = agreement { score(a) } else { locked }
                if !taste.bothLoved.isEmpty { bothObsessed }
                if agreement != nil, let split = taste.splits.first(where: { $0.mine != $0.theirs }) ?? taste.splits.first {
                    argue(split)
                }
                if agreement == nil, !starters.isEmpty { startWith }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ember.band, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .environment(\.colorScheme, .dark)

            EmberButton(title: "Where should we go?", icon: "fork.knife", action: onTogether)
            if agreement != nil {
                Button(action: onShare) {
                    Label("Share your match", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.cream)
                .overlay(Capsule().strokeBorder(Ember.emberLo.opacity(0.28), lineWidth: 1))
            }
        }
        .sensoryFeedback(.impact(weight: .medium), trigger: landed)
        .task(id: taste.agreement) { await countUp(force: false) }
    }

    // MARK: Parts

    private var top: some View {
        HStack(spacing: 12) {
            HStack(spacing: -14) {
                MyFace(size: 46).overlay(Circle().strokeBorder(Ember.bandA, lineWidth: 3))
                Avatar(friend: friend, size: 46).overlay(Circle().strokeBorder(Ember.bandA, lineWidth: 3))
            }
            .accessibilityHidden(true)
            Text("You and \(them)").font(.system(.headline)).foregroundStyle(cream)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func score(_ a: Int) -> some View {
        let v = TasteMatch.verdict(a)
        return VStack(alignment: .leading, spacing: 6) {
            Text("Taste match").font(.system(.subheadline, weight: .semibold)).foregroundStyle(cream.opacity(0.78))
            number(a)
            Text(v.name).font(Typo.display(28)).foregroundStyle(cream)
                .fixedSize(horizontal: false, vertical: true)
            Text(v.line).font(.system(.body)).foregroundStyle(.white.opacity(0.82))
                .fixedSize(horizontal: false, vertical: true)
            Text("Based on \(taste.shared) places you've both been.").font(.system(.footnote)).foregroundStyle(.white.opacity(0.62))
                .padding(.top, 2)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Taste match \(a) percent. \(v.name). \(v.line)")
    }

    @ViewBuilder private func number(_ a: Int) -> some View {
        let text = ZStack(alignment: .leading) {
            // The final width holds the space, so the line doesn't jump while it counts.
            Text("\(a)%").hidden()
            Text("\(shown)%")
        }
        .font(Typo.display(96)).tracking(-3).monospacedDigit()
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
        return VStack(alignment: .leading, spacing: 12) {
            Text("Taste match").font(.system(.subheadline, weight: .semibold)).foregroundStyle(cream.opacity(0.78))
            Text("\(short) more \(short == 1 ? "place" : "places") in common unlocks your match")
                .font(Typo.display(28)).foregroundStyle(cream)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ForEach(0..<TasteMatch.threshold, id: \.self) { i in
                    let on = i < min(taste.shared, TasteMatch.threshold)
                    Circle().fill(on ? cream : .white.opacity(0.18))
                        .overlay(Circle().strokeBorder(.white.opacity(on ? 0 : 0.35), lineWidth: 1.5))
                        .frame(width: 14, height: 14)
                }
                Text("\(min(taste.shared, TasteMatch.threshold)) of \(TasteMatch.threshold)")
                    .font(.system(.footnote, weight: .semibold)).foregroundStyle(.white.opacity(0.7)).padding(.leading, 4)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(taste.shared) of \(TasteMatch.threshold) places in common")
        }
    }

    private func heading(_ t: String) -> some View {
        Text(t).font(.system(.headline)).foregroundStyle(cream).accessibilityAddTraits(.isHeader)
    }

    private var bothObsessed: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Both obsessed")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(Array(taste.bothLoved.prefix(10).enumerated()), id: \.offset) { _, s in
                        tile(name: s.name, place: resolve(s.name, s.city), caption: s.city)
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private func argue(_ s: TasteTwin.Split) -> some View {
        let p = resolve(s.name, s.city)
        let mine = Rating(rawValue: s.mine), theirs = Rating(rawValue: s.theirs)
        let row = HStack(alignment: .center, spacing: 12) {
            thumb(name: s.name, place: p, side: 64)
            VStack(alignment: .leading, spacing: 8) {
                Text(s.name).font(.system(.headline)).foregroundStyle(cream).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { chips(mine, theirs) }
                    VStack(alignment: .leading, spacing: 6) { chips(mine, theirs) }
                }
            }
            Spacer(minLength: 0)
            if p != nil {
                Image(systemName: "chevron.right").font(.system(.footnote, weight: .semibold)).foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(12)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        return VStack(alignment: .leading, spacing: 10) {
            heading("The one you'll argue about")
            if let p {
                NavigationLink(value: Route.place(p)) { row }.buttonStyle(TastePressStyle())
                    .accessibilityHint("Opens \(s.name)")
            } else {
                row
            }
        }
    }

    @ViewBuilder private func chips(_ mine: Rating?, _ theirs: Rating?) -> some View {
        if let mine { chip("You: \(mine.short)", strong: false) }
        if let theirs { chip("\(them): \(theirs.short)", strong: true) }
    }

    private func chip(_ t: String, strong: Bool) -> some View {
        Text(t).font(.system(.footnote, weight: .semibold))
            .foregroundStyle(strong ? Ember.emberLo : cream)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(strong ? AnyShapeStyle(cream) : AnyShapeStyle(Color.white.opacity(0.14)), in: Capsule())
            .lineLimit(1)
    }

    /// Their Obsessed spots you haven't logged, for when there's no number yet.
    private var starters: [Place] {
        let mine = Set(store.visits.map { Outlet.key($0.place) })
        let ids = Set(store.visits.map(\.place.id))
        return Array(summary.favourites.filter { !ids.contains($0.id) && !mine.contains(Outlet.key($0)) }.prefix(3))
    }

    private var startWith: some View {
        VStack(alignment: .leading, spacing: 10) {
            heading("Start with \(them)'s picks")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(starters) { p in tile(name: p.name, place: p, caption: p.area.ifEmpty(p.city)) }
                }
            }
            .scrollClipDisabled()
        }
    }

    // MARK: Tiles

    @ViewBuilder private func tile(name: String, place: Place?, caption: String?) -> some View {
        let content = VStack(alignment: .leading, spacing: 6) {
            thumb(name: name, place: place, side: 116)
            Text(name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(cream)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if let caption, !caption.isEmpty {
                Text(caption).font(.system(.caption)).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
        }
        .frame(width: 116, alignment: .leading)
        .contentShape(Rectangle())
        if let place {
            NavigationLink(value: Route.place(place)) { content }.buttonStyle(TastePressStyle())
                .accessibilityHint("Opens \(name)")
        } else {
            content.accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private func thumb(name: String, place: Place?, side: CGFloat) -> some View {
        if let place {
            PlaceThumb(place: place, size: CGSize(width: side * 2, height: side * 2), corner: 14).frame(width: side, height: side)
        } else {
            Text(String(name.prefix(1)).uppercased())
                .font(.system(size: side * 0.42, weight: .semibold, design: .rounded)).foregroundStyle(cream)
                .frame(width: side, height: side)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityHidden(true)
        }
    }

    /// A name from the match as one of the places on this phone: yours first, then theirs.
    private func resolve(_ name: String, _ city: String?) -> Place? {
        let pool = store.visits.map(\.place) + summary.visits.map(\.place) + summary.favourites + summary.bothBeen.map(\.place.place)
        let named = pool.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        guard let city, !city.isEmpty else { return named.first }
        return named.first { $0.city == city || $0.cityKey == city } ?? named.first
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
                Text("chili").font(Typo.fixedDisplay(20))
                Spacer()
                Text("Taste match").font(.system(size: 14, weight: .semibold)).opacity(0.85)
            }
            Spacer(minLength: 24)
            HStack(spacing: -16) {
                initial(me, hue: meHue)
                initial(friend.initials, hue: friend.hue)
            }
            Text("\(me) and \(them)").font(Typo.fixedDisplay(28)).lineLimit(2).minimumScaleFactor(0.7)
                .padding(.top, 16)
            Text("\(agreement)%").font(Typo.fixedDisplay(150)).tracking(-5).lineLimit(1).minimumScaleFactor(0.5)
                .padding(.top, -6)
            Text(v.name).font(Typo.fixedDisplay(40)).lineLimit(1).minimumScaleFactor(0.6)
            Text(v.line).font(.system(size: 17)).opacity(0.85).fixedSize(horizontal: false, vertical: true).padding(.top, 6)
            if !loved.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Both obsessed").font(.system(size: 14, weight: .semibold)).opacity(0.75)
                    ForEach(loved.prefix(3), id: \.self) { n in
                        Text(n).font(Typo.fixedDisplay(22)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
                .padding(.top, 26)
            }
            Spacer(minLength: 24)
            HStack(spacing: 12) {
                if let url = ShareLinks.appStore {
                    QRCode(text: url.absoluteString).frame(width: 42, height: 42)
                        .padding(5).background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Find your taste match").font(.system(size: 14, weight: .semibold))
                    Text("Chili on the App Store").font(.system(size: 12)).opacity(0.8)
                }
                Spacer(minLength: 0)
            }
            .padding(.top, 16)
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.2)).frame(height: 1) }
        }
        .foregroundStyle(Ember.cream)
        .padding(24)
        .frame(width: 360, height: 640)
        .background(Ember.band)
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }

    private func initial(_ text: String, hue: Double) -> some View {
        Text(String(text.prefix(1)).uppercased())
            .font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
            .frame(width: 62, height: 62)
            .background(Theme.avatar(hue), in: Circle())
            .overlay(Circle().strokeBorder(Ember.bandA, lineWidth: 3))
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
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .shadow(color: .black.opacity(0.25), radius: 20, y: 8)
            EmberButton(title: "Share your match", icon: "square.and.arrow.up") { onShare() }
                .padding(.horizontal, Theme.margin)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
        .overlay(alignment: .topTrailing) { CloseButton { dismiss() }.padding(16) }
    }
}
