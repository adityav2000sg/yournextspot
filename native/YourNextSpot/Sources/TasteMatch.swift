import SwiftUI

// MARK: - Taste match on a friend's profile: the flagship moment.
// The number and why: which places you both love, where you disagree. TasteTalk.swift works the lines out.

enum TasteMatch {
    /// Shared places it takes before there's a number (the server's threshold too).
    static let threshold = 3

    struct Verdict { let name: String; let line: String }

    static func verdict(_ a: Int) -> Verdict {
        switch a {
        case 90...: Verdict(name: String(localized: "Very similar taste"), line: String(localized: "You like almost all the same places."))
        case 75..<90: Verdict(name: String(localized: "Similar taste"), line: String(localized: "You like most of the same places."))
        case 60..<75: Verdict(name: String(localized: "Fairly similar taste"), line: String(localized: "You agree more often than not."))
        case 40..<60: Verdict(name: String(localized: "Mixed taste"), line: String(localized: "You agree about half the time."))
        default: Verdict(name: String(localized: "Different taste"), line: String(localized: "You usually like different places."))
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

/// Why you match, straight on the page: the number, what it counts, the places you both love, where you disagree, and at most
/// two things the count shows about the two of you. Under three places in common, the ones there are and how many it takes.
struct TasteMatchPart: View {
    let friend: Friend
    let taste: FriendProfile.Taste
    /// Every place you've both been, loved first. Empty from an older server: then it's only what `taste` says.
    let both: [FriendProfile.Both]
    var onShare: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int
    @State private var landed = 0

    init(friend: Friend, taste: FriendProfile.Taste, both: [FriendProfile.Both], onShare: @escaping () -> Void) {
        self.friend = friend; self.taste = taste; self.onShare = onShare
        let rated = both.filter { $0.mine != nil && $0.theirs != nil }
        // The number and the lines under it always count the same places, or the lines stay away.
        self.both = rated.count == taste.shared ? rated : []
        let counts = !UIAccessibility.isReduceMotionEnabled && !TasteMatch.hasCounted(friend.id)
        _shown = State(initialValue: counts ? 0 : taste.agreement ?? 0)
    }

    private var them: String { TasteMatch.first(friend.name) }
    private var agreement: Int? { taste.shared >= TasteMatch.threshold ? taste.agreement : nil }
    private var talk: TasteTalk {
        TasteTalk(rows: both.map { .init(name: $0.place.name, kind: $0.place.experience.rawValue, mine: $0.mine ?? 0, theirs: $0.theirs ?? 0,
                                         myVisits: $0.myVisits ?? 1, theirVisits: $0.theirVisits ?? 1) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let a = agreement { match(a) } else { soon }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sensoryFeedback(.impact(weight: .medium), trigger: landed)
        .task(id: taste.agreement) { await countUp() }
    }

    // MARK: Three or more places in common

    @ViewBuilder private func match(_ a: Int) -> some View {
        let v = TasteMatch.verdict(a), t = talk
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                Text("You and \(them)").typo(.section).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                IconCircle(icon: "square.and.arrow.up", label: String(localized: "Share your match"), size: 44, action: onShare)
            }
            HStack(alignment: .center, spacing: 16) {
                number(a)
                VStack(alignment: .leading, spacing: 4) {
                    Text(v.name).typo(.group).foregroundStyle(Ember.ink)
                    Text(both.isEmpty ? String(localized: "Taste match, from \(taste.shared) places you've both been")
                         : t.same == taste.shared ? String(localized: "Same verdict at all \(taste.shared) places you've both been")
                         : t.same > 0 && t.close > 0 ? String(localized: "Of \(taste.shared) places you've both been, \(t.same) got the same verdict and \(t.close) a close one")
                         : String(localized: "Same verdict at \(t.same) of the \(taste.shared) places you've both been"))
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Taste match \(a) percent. \(v.name). From \(taste.shared) places you've both been")
        }
        let loved = t.loved.prefix(4).map { Shared(id: $0, both: both[$0]) }
        if !loved.isEmpty {
            part(t.bothObsessed ? String(localized: "You both love") : String(localized: "You'd both go back to")) {
                Pairs(items: loved) { s in
                    ZoomLink(value: Route.place(s.both.place.place)) {
                        SpotTile(place: s.both.place.place, line: s.both.place.city.map { locCity($0) }, height: 180, step: .group)
                            .frame(maxHeight: .infinity)
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        let apart = t.apart.prefix(3).map { Shared(id: $0, both: both[$0]) }
        if !apart.isEmpty {
            part(String(localized: "Where you disagree")) {
                if let h = t.lines.first(where: \.isHarder) {
                    Text(words(h).detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(apart) { s in
                        ZoomLink(value: Route.place(s.both.place.place)) { BothBeenRow(friend: friend, both: s.both) }.buttonStyle(.row)
                            .lineBelow(s.id != apart.last?.id)
                    }
                }
            }
        }
        ForEach(Array(t.lines.filter { apart.isEmpty || !$0.isHarder }.enumerated()), id: \.offset) { _, l in
            let w = words(l)
            VStack(alignment: .leading, spacing: 4) {
                Text(w.title).typo(.group).foregroundStyle(Ember.ink)
                Text(w.detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
        if both.count > loved.count + apart.count { all }
    }

    private struct Shared: Identifiable { let id: Int; let both: FriendProfile.Both }

    private func part<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private var all: some View {
        NavigationLink(value: Route.bothBeen(friend)) {
            LinkLabel(title: String(localized: "All \(both.count) places you've both been"))
        }
        .buttonStyle(.textLink)
    }

    private func words(_ l: TasteTalk.Line) -> (title: String, detail: String) {
        switch l {
        case .harder(let me, let n, let of):
            return (me ? String(localized: "You're harder to please") : String(localized: "\(them) is harder to please"),
                    n == of ? (me ? String(localized: "Every time your verdicts differ, yours is the lower one.") : String(localized: "Every time your verdicts differ, \(them)'s is the lower one."))
                    : me ? String(localized: "Your verdict is the lower one at \(n) of the \(of) places where they differ.")
                    : String(localized: "\(them)'s verdict is the lower one at \(n) of the \(of) places where they differ."))
        case .kinds(let best, let same, let of, let worst, let worstSame, let worstOf):
            let a = Experience(rawValue: best) ?? .restaurant, b = Experience(rawValue: worst) ?? .restaurant
            let title = switch a {
            case .restaurant: String(localized: "You agree most on restaurants")
            case .coffee: String(localized: "You agree most on cafés")
            case .bar: String(localized: "You agree most on bars")
            }
            return (title, String(localized: "\(a.name): same verdict at \(same) of \(of). \(b.name): \(worstSame) of \(worstOf)."))
        case .regular(let name, let theirs, let mine):
            return (String(localized: "\(them) goes to \(name) a lot"), String(localized: "\(theirs) visits to your \(mine)."))
        }
    }

    private func number(_ a: Int) -> some View {
        ZStack(alignment: .leading) {
            // The final width holds the space, so the line doesn't jump while it counts.
            Text(verbatim: "\(a)%").hidden()
            Text(verbatim: "\(shown)%")
        }
        .typo(.poster).monospacedDigit()
        .foregroundStyle(Ember.ember)
        .lineLimit(1).fixedSize()
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    // MARK: Fewer

    private var soon: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("You and \(them)").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            if taste.shared == 0 {
                Text("No places in common yet.").font(.system(.body)).foregroundStyle(Ember.ink)
            }
            if !both.isEmpty {
                VStack(spacing: 0) {
                    ForEach(both.indices, id: \.self) { i in
                        ZoomLink(value: Route.place(both[i].place.place)) { BothBeenRow(friend: friend, both: both[i]) }.buttonStyle(.row)
                            .lineBelow(i < both.count - 1)
                    }
                }
            }
            Text("After \(TasteMatch.threshold) places in common, you see how alike your taste is.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Count-up

    private func countUp() async {
        guard let a = agreement else { return }
        if reduceMotion || TasteMatch.hasCounted(friend.id) { shown = a; return }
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
