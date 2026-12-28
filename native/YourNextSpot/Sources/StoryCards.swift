import SwiftUI

// MARK: - Instagram story cards
// Three 1080 x 1920 looks for the invite story (360 x 640 pt, rendered at 3x): Your type, Taste match and Steal my list.
// Share opens on Your type; swiping picks another, and Share sends the one showing. Everything readable sits between
// Instagram's top bar (the top 260 px) and its reply bar (the bottom 360 px); the hue backdrop fills the whole canvas.
// The look: a deep plate, three big soft blobs of colour, a faint grain, frosted glass for the pills and the list.

enum StoryKind: String, CaseIterable, Identifiable {
    case type, match, list, year
    var id: String { rawValue }
    var name: String {
        switch self { case .type: String(localized: "Your type"); case .match: String(localized: "Taste match"); case .list: String(localized: "Steal my list"); case .year: String(localized: "Your year") }
    }
}

/// What the cards show, gathered once from the store and the session.
struct StoryData {
    struct Spot: Hashable { let name: String; let kind: Experience; let verdict: Rating }
    var first: String
    var code: String
    var number: String? = nil   // "No. 0142", the founding number
    var spots: Int
    var cities: Int
    var countries: Int
    var archetype: ArchetypeStore.Archetype?
    var avatar: UIImage?
    var top: [Spot]          // best first, up to 5
    var rated: Int           // spots with a verdict
    /// Set when the card is a year's goal (YearGoal).
    var goal: Goal? = nil
    struct Goal { let year: Int; let target: Int; let count: Int; let latest: [Spot] }

    var kinds: [StoryKind] {
        if goal != nil { return [.year] }
        var k: [StoryKind] = []
        if archetype != nil { k.append(.type) }
        k.append(.match)
        if top.count >= 4 { k.append(.list) }
        return k
    }

    @MainActor static func current(_ session: Session) -> StoryData {
        let store = Store.shared
        let first = session.user?.displayName?.split(separator: " ").first.map(String.init) ?? ""
        // Each place once, with its best verdict; ordered by verdict, then by where you ranked it in its kind.
        var best: [String: (Place, Rating)] = [:]
        // For your story, so Just me visits stay out of it.
        let open = store.visits.filter { !$0.isJustMe }
        for v in open {
            let k = Outlet.key(v.place)
            if let b = best[k], b.1.rawValue >= v.rating.rawValue { continue }
            best[k] = (v.place, v.rating)
        }
        var order: [String: Int] = [:]
        for e in Experience.allCases { for (i, p) in store.ranked(e).enumerated() { order[Outlet.key(p)] = i } }
        let top = best.sorted { a, b in
            a.value.1.rawValue != b.value.1.rawValue ? a.value.1.rawValue > b.value.1.rawValue
                : (order[a.key] ?? .max) < (order[b.key] ?? .max)
        }
        .prefix(5).map { Spot(name: $0.value.0.name, kind: $0.value.0.experience, verdict: $0.value.1) }
        let avatar = session.user.flatMap { AvatarStore.shared.image(for: $0.id, version: $0.avatarVersion) }
        return StoryData(first: first, code: session.user?.inviteCode ?? "", number: session.memberNumberText,
                         spots: best.count,
                         cities: Set(open.map(\.place.cityKey)).count,
                         countries: Set(open.map(\.place.country).filter { !$0.isEmpty }).count,
                         archetype: ArchetypeStore.shared.current, avatar: avatar, top: Array(top), rated: best.count)
    }

    /// The same person, with a year's goal. Just me visits count for you, never on a card: they're left out here.
    @MainActor func with(goalYear year: Int) -> StoryData {
        var d = self
        let open = Store.shared.newSpots(in: year).filter { !$0.isJustMe }
        d.goal = Goal(year: year, target: YearGoal.shared.goal(year) ?? YearGoal.number(year), count: open.count,
                      latest: open.suffix(3).reversed().map { Spot(name: $0.place.name, kind: $0.place.experience, verdict: $0.rating) })
        return d
    }

    @MainActor func render(_ kind: StoryKind) -> UIImage? {
        let r = ImageRenderer(content: StoryCard(kind: kind, d: self))
        r.scale = 3
        return r.uiImage
    }
}

// MARK: The canvas

private enum S {
    static let size = CGSize(width: 360, height: 640)
    static let top: CGFloat = 260 / 3, bottom: CGFloat = 360 / 3, side: CGFloat = 80 / 3
    static func c(_ hex: UInt32, _ a: Double = 1) -> Color { Color(uiColor: UIColor(hex: hex)).opacity(a) }
    static let cream = c(0xFFF0E8)
    static func bric(_ s: CGFloat) -> Font { Typo.fixedDisplay(s) }
    static func sans(_ s: CGFloat, _ w: Font.Weight = .medium) -> Font { .system(size: s, weight: w) }
}

struct StoryCard: View {
    let kind: StoryKind
    let d: StoryData

    var body: some View {
        ZStack {
            backdrop
            Grain().opacity(0.07).blendMode(.overlay)
            VStack(spacing: 0) {
                content
                Spacer(minLength: 10)
                CTA(hook: hook, code: d.code)
            }
            .padding(.top, S.top).padding(.bottom, S.bottom + 8).padding(.horizontal, S.side)
        }
        .frame(width: S.size.width, height: S.size.height)
        .foregroundStyle(S.cream)
        .environment(\.colorScheme, .dark)
    }

    private var hook: String {
        switch kind { case .type: String(localized: "What's your type?"); case .match: String(localized: "Find out on Chili"); case .list: String(localized: "Get my list on Chili"); case .year: String(localized: "Set yours on Chili") }
    }

    // MARK: Backdrops

    private var backdrop: some View {
        let (ground, blobs) = palette
        return ZStack {
            ground
            ForEach(blobs.indices, id: \.self) { i in
                let b = blobs[i]
                Ellipse()
                    .fill(RadialGradient(colors: [b.color.opacity(b.alpha), b.color.opacity(b.alpha * 0.45), .clear],
                                         center: .center, startRadius: 0, endRadius: b.size.width / 2))
                    .frame(width: b.size.width, height: b.size.height)
                    .position(b.at)
            }
        }
        .frame(width: S.size.width, height: S.size.height)
        .clipped()
    }

    private struct Blob { let color: Color; let at: CGPoint; let size: CGSize; let alpha: Double }

    private var palette: (Color, [Blob]) {
        switch kind {
        case .type:
            // From the card's own colour family: its bright accent, honey, and a deep version of the accent.
            let key = d.archetype?.key ?? "cocktail"
            let accent = CardFinish.dot(key)
            return (S.c(0x150206), [
                Blob(color: accent, at: CGPoint(x: 290, y: 230), size: CGSize(width: 420, height: 420), alpha: 0.62),
                Blob(color: S.c(0xFFAA3C), at: CGPoint(x: 40, y: 400), size: CGSize(width: 360, height: 360), alpha: 0.34),
                Blob(color: accent.mix(with: .black, by: 0.6), at: CGPoint(x: 190, y: 600), size: CGSize(width: 460, height: 380), alpha: 0.8),
            ])
        case .match:
            return (S.c(0x120403), [
                Blob(color: S.c(0xF0433A), at: CGPoint(x: 120, y: 200), size: CGSize(width: 420, height: 420), alpha: 0.55),
                Blob(color: S.c(0xFFAA3C), at: CGPoint(x: 300, y: 360), size: CGSize(width: 380, height: 380), alpha: 0.42),
                Blob(color: S.c(0x8E0F1E), at: CGPoint(x: 160, y: 600), size: CGSize(width: 460, height: 380), alpha: 0.8),
            ])
        case .year:
            return (S.c(0x150503), [
                Blob(color: S.c(0xF0433A), at: CGPoint(x: 180, y: 250), size: CGSize(width: 480, height: 480), alpha: 0.6),
                Blob(color: S.c(0xFFAA3C), at: CGPoint(x: 320, y: 110), size: CGSize(width: 340, height: 340), alpha: 0.36),
                Blob(color: S.c(0x5A0A12), at: CGPoint(x: 120, y: 600), size: CGSize(width: 480, height: 400), alpha: 0.85),
            ])
        case .list:
            return (S.c(0x140803), [
                Blob(color: S.c(0xFFAA3C), at: CGPoint(x: 280, y: 170), size: CGSize(width: 420, height: 420), alpha: 0.5),
                Blob(color: S.c(0xF0433A), at: CGPoint(x: 60, y: 420), size: CGSize(width: 380, height: 380), alpha: 0.42),
                Blob(color: S.c(0x4A0F08), at: CGPoint(x: 200, y: 610), size: CGSize(width: 460, height: 380), alpha: 0.9),
            ])
        }
    }

    // MARK: Content

    @ViewBuilder private var content: some View {
        switch kind {
        case .type: yourType
        case .match: tasteMatch
        case .list: stealList
        case .year: yearGoal
        }
    }

    private var yourType: some View {
        let a = d.archetype
        let f = CardFinish.of(a?.key, card: a?.card)
        return VStack(spacing: 0) {
            Text(d.first.isEmpty ? "I'm" : "\(d.first) is").font(S.sans(12, .semibold)).opacity(0.7).padding(.top, 18)
            Text(a?.title ?? "").font(S.bric(36)).tracking(-1.4).multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.6).padding(.top, 4)
            Text(a?.line ?? "").font(S.sans(11.3)).lineSpacing(2).multilineTextAlignment(.center).opacity(0.72)
                .lineLimit(3).frame(maxWidth: 250).padding(.top, 7)
            // The person's own lit card.
            ZStack(alignment: .topLeading) {
                f.base
                if let key = a?.key, let art = UIImage(named: "Card-\(key)") {
                    Image(uiImage: art).resizable().scaledToFill()
                } else {
                    f.background()
                }
                LinearGradient(stops: [.init(color: .white.opacity(0), location: 0.35), .init(color: .white.opacity(0.10), location: 0.48),
                                       .init(color: .white.opacity(0), location: 0.6)], startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack {
                    Text("chili").font(S.bric(10)).tracking(-0.2).foregroundStyle(f.ink.opacity(0.9))
                    Spacer()
                    if let n = d.number { Text(n).font(S.sans(7.5, .semibold).monospacedDigit()).foregroundStyle(f.sub) }
                }
                .padding(.horizontal, 15).padding(.top, 13)
                VStack(alignment: .leading, spacing: 1) {
                    Text(d.first).font(S.sans(11.3, .semibold)).foregroundStyle(f.ink)
                    if let n = a?.card?.name, !n.isEmpty { Text(n).font(S.sans(8)).foregroundStyle(f.sub) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.leading, 15).padding(.bottom, 13)
            }
            .frame(width: 290, height: 183)
            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
            .shadow(color: CardFinish.dot(a?.key ?? "cocktail").opacity(0.32), radius: 30, y: 20)
            .shadow(color: .black.opacity(0.5), radius: 10, y: 8)
            .padding(.top, 24)
            Stats(d: d).padding(.top, 20)
        }
    }

    private var tasteMatch: some View {
        VStack(spacing: 0) {
            Who(first: d.first)
            Text("How close is your taste to mine?").font(S.bric(31)).tracking(-1.2).multilineTextAlignment(.center)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 270).padding(.top, 14)
            HStack(spacing: 0) {
                StoryAvatar(image: d.avatar, first: d.first)
                Capsule().fill(LinearGradient(colors: [S.c(0xFFAA3C), S.c(0xF0433A)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: 34, height: 1.6)
                    .shadow(color: S.c(0xF0433A).opacity(0.9), radius: 4)
                    .padding(.horizontal, 3)
                Circle().strokeBorder(S.cream.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .frame(width: 66, height: 66)
                    .overlay(Text("You").font(S.sans(13.5, .semibold)).opacity(0.85))
            }
            .padding(.top, 20)
            Text("?%").font(S.bric(104)).tracking(-4)
                .foregroundStyle(LinearGradient(colors: [S.c(0xFFB347), S.c(0xF0433A)], startPoint: .top, endPoint: .bottom))
                .shadow(color: S.c(0xF0433A).opacity(0.35), radius: 20, y: 6)
                .padding(.top, 4)
            Text("Add me, rate a few spots, and Chili works out our match.").font(S.sans(11.3)).lineSpacing(2)
                .multilineTextAlignment(.center).opacity(0.72).lineLimit(2).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 240)
            Stats(d: d).padding(.top, 14)
        }
    }

    private var stealList: some View {
        let more = max(d.rated - 3, 0)
        return VStack(spacing: 0) {
            Who(first: d.first)
            Text("Steal my list.").font(S.bric(40)).tracking(-1.6).padding(.top, 16)
            Text("My \(d.rated) favourite spots in \(String(localized: "\(d.cities) cities")), ranked.")
                .font(S.sans(11.3)).opacity(0.72).padding(.top, 6)
            VStack(spacing: 0) {
                ForEach(Array(d.top.prefix(3).enumerated()), id: \.offset) { i, s in
                    row(i + 1, s)
                    Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 40)
                }
                ZStack {
                    VStack(spacing: 0) {
                        ForEach(Array(d.top.dropFirst(3).prefix(2).enumerated()), id: \.offset) { i, s in row(i + 4, s) }
                    }
                    .blur(radius: 5).opacity(0.7)
                    if more > 0 {
                        Text("+ \(more) more when you add me").font(S.sans(10.5, .semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(Capsule().fill(LinearGradient(colors: [S.c(0xF0563A), S.c(0xC21E2B)], startPoint: .top, endPoint: .bottom)))
                            .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                            .shadow(color: S.c(0xF0433A).opacity(0.5), radius: 10, y: 4)
                    }
                }
            }
            .padding(.vertical, 4)
            .glass(radius: 16)
            .padding(.top, 20)
        }
    }

    @ViewBuilder private var yearGoal: some View {
        if let g = d.goal {
            VStack(spacing: 0) {
                Who(first: d.first)
                Spacer(minLength: 10)
                if g.count == 0 {
                    // Before the first one: the dare.
                    Text("\(g.target)").font(S.bric(150)).tracking(-7).goalInk().lineLimit(1).minimumScaleFactor(0.6)
                    Text("in \(String(g.year))").font(S.bric(50)).tracking(-2).lineLimit(1).minimumScaleFactor(0.6).padding(.top, -14)
                    Text("\(g.target) new restaurants, cafés and bars. Who's in?").font(S.sans(14)).lineSpacing(3).opacity(0.8)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 230).padding(.top, 16)
                    Spacer(minLength: 10)
                } else {
                    Text("\(g.count)").font(S.bric(124)).tracking(-6).goalInk().lineLimit(1).minimumScaleFactor(0.6)
                    Text("of \(g.target)").font(S.bric(38)).tracking(-1.4).padding(.top, -12)
                    Text("new restaurants, cafés and bars in \(String(g.year))").font(S.sans(12)).opacity(0.76)
                        .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 230).padding(.top, 10)
                    GeometryReader { r in
                        Capsule().fill(.white.opacity(0.16))
                        Capsule().fill(LinearGradient(colors: [S.c(0xFFB347), S.c(0xF0433A)], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(6, r.size.width * min(1, Double(g.count) / Double(max(g.target, 1)))))
                    }
                    .frame(width: 230, height: 6).padding(.top, 16)
                    Spacer(minLength: 10)
                    VStack(spacing: 0) {
                        ForEach(Array(g.latest.enumerated()), id: \.offset) { i, s in
                            if i > 0 { Rectangle().fill(.white.opacity(0.08)).frame(height: 0.5).padding(.leading, 40) }
                            row(g.count - i, s)
                        }
                    }
                    .padding(.vertical, 4).glass(radius: 16)
                }
            }
        }
    }

    private func row(_ n: Int, _ s: StoryData.Spot) -> some View {
        HStack(spacing: 0) {
            Text("\(n)").font(S.bric(16)).opacity(0.6).frame(width: 28, alignment: .center)
            VStack(alignment: .leading, spacing: 2) {
                Text(s.name).font(S.sans(13, .semibold)).lineLimit(4).minimumScaleFactor(0.75)
                HStack(spacing: 4) {
                    Circle().fill(dot(s.kind)).frame(width: 4, height: 4)
                    Text(loc(s.kind.single)).font(S.sans(8.5)).opacity(0.62)
                }
            }
            .padding(.leading, 8)
            Spacer(minLength: 8)
            Text(s.verdict.word).font(S.sans(9.3, .semibold))
                .foregroundStyle(s.verdict == .obsessed ? S.c(0xFF7A5C) : S.cream.opacity(0.62))
        }
        .padding(.horizontal, 12).frame(height: 42)
    }

    private func dot(_ k: Experience) -> Color {
        switch k { case .restaurant: S.c(0xF0433A); case .coffee: S.c(0xF2A93B); case .bar: S.c(0xB6F03C) }
    }
}

// MARK: Pieces

private struct Who: View {
    let first: String
    var body: some View {
        HStack(spacing: 6) {
            Image("Logo").resizable().frame(width: 20, height: 20).clipShape(RoundedRectangle(cornerRadius: 4.7, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 3, y: 2)
            Text(first.isEmpty ? "On Chili" : "\(first) on Chili").font(S.sans(10, .semibold)).opacity(0.78)
        }
        .padding(.top, 8)
    }
}

private struct StoryAvatar: View {
    let image: UIImage?
    let first: String
    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                LinearGradient(colors: [S.c(0xF0563A), S.c(0xB01A26)], startPoint: .top, endPoint: .bottom)
                Text(first.prefix(1).uppercased()).font(S.bric(36)).foregroundStyle(S.cream)
            }
        }
        .frame(width: 78, height: 78)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(S.cream, lineWidth: 1.6))
        .shadow(color: S.c(0xF0433A).opacity(0.55), radius: 16)
    }
}

private struct Stats: View {
    let d: StoryData
    var body: some View {
        HStack(spacing: 5) {
            pill(d.spots, countWord(d.spots, String(localized: "\(d.spots) spots")))
            pill(d.cities, countWord(d.cities, String(localized: "\(d.cities) cities")))
            if d.countries > 0 { pill(d.countries, countWord(d.countries, String(localized: "\(d.countries) countries"))) }
        }
    }
    private func pill(_ n: Int, _ l: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text("\(n)").font(S.bric(11.5))
            Text(l).font(S.sans(10, .semibold))
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .glass(radius: 100)
    }
}

private struct CTA: View {
    let hook: String
    let code: String
    var body: some View {
        HStack(spacing: 8) {
            Image("Logo").resizable().frame(width: 33, height: 33).clipShape(RoundedRectangle(cornerRadius: 7.7, style: .continuous))
                .shadow(color: .black.opacity(0.35), radius: 4, y: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(hook).font(S.bric(12.7)).tracking(-0.2)
                Text("Free on the App Store").font(S.sans(8)).opacity(0.66)
            }
            Spacer(minLength: 6)
            if !code.isEmpty {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Add me").font(S.sans(7.3)).opacity(0.62)
                    Text(code).font(S.bric(14.7)).tracking(-0.1).lineLimit(1).minimumScaleFactor(0.6)
                }
            }
        }
        .padding(.leading, 9).padding(.trailing, 11)
        .frame(height: 50)
        .glass(radius: 13)
    }
}

private extension View {
    /// The big number: honey into ember.
    func goalInk() -> some View {
        foregroundStyle(LinearGradient(colors: [S.c(0xFFD08A), S.c(0xFF6A3D), S.c(0xF0433A)], startPoint: .top, endPoint: .bottom))
            .shadow(color: S.c(0xF0433A).opacity(0.35), radius: 20, y: 6)
    }
    /// Frosted glass that survives ImageRenderer (no live blur): a white wash, a hairline and a top highlight.
    func glass(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background(shape.fill(LinearGradient(colors: [.white.opacity(0.13), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom)))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.24), .white.opacity(0.10)], startPoint: .top, endPoint: .bottom), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.28), radius: 10, y: 8)
    }
}

/// A fixed, faint film grain: the same specks every time, so two renders match.
private struct Grain: View {
    var body: some View {
        Canvas { c, size in
            var seed: UInt64 = 0x9E3779B97F4A7C15
            func next() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) }
            for _ in 0..<14_000 {
                let r = CGRect(x: next() * size.width, y: next() * size.height, width: 0.4, height: 0.4)
                c.fill(Path(r), with: .color(next() > 0.5 ? .white : .black))
            }
        }
        .allowsHitTesting(false)
    }
}

// MARK: - The share screen: swipe to pick a card, then Share

struct StoryShareSheet: View {
    let url: URL?
    let text: String
    let title: String
    /// Shares a year's goal instead of the invite cards.
    var goalYear: Int? = nil
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var data: StoryData?
    @State private var images: [StoryKind: UIImage] = [:]
    @State private var page: StoryKind = .type

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Share your card").font(Typo.display(24)).foregroundStyle(Ember.ink)
                Spacer()
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 32) { dismiss() }
            }
            .padding(.horizontal, 20).padding(.top, 12)
            if let data {
                let kinds = data.kinds
                TabView(selection: $page) {
                    ForEach(kinds) { k in
                        Group {
                            if let img = images[k] {
                                Image(uiImage: img).resizable().scaledToFit()
                            } else {
                                StoryCard(kind: k, d: data).scaleEffect(0.001).hidden()
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
                        .padding(.horizontal, 36).padding(.vertical, 8)
                        .tag(k)
                        .accessibilityLabel("\(k.name) card")
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .sensoryFeedback(.selection, trigger: page)
                HStack(spacing: 7) {
                    ForEach(kinds) { k in
                        Circle().fill(k == page ? Ember.ink : Ember.ink3).frame(width: 7, height: 7)
                    }
                }
                .accessibilityHidden(true)
                Text(page.name).font(Typo.headline).foregroundStyle(Ember.ink2).padding(.top, 8)
                Button {
                    // Steal my list: your biggest shared list's page, when you have one, in place of the invite.
                    if page == .list, let l = Store.shared.bestSharedList, let u = l.shareUrl.flatMap(URL.init(string:)) {
                        RichShare.present(image: images[page] ?? data.render(page), url: u,
                                          text: String(localized: "Steal my list on Chili: \(l.name)."), title: String(localized: "\(l.name) on Chili"))
                    } else {
                        RichShare.present(image: images[page] ?? data.render(page), url: url, text: text, title: title)
                    }
                } label: {
                    Label("Share to your story", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.ember)
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
            } else {
                Spacer()
            }
        }
        .background(Ember.char.ignoresSafeArea())
        .task {
            if let u = session.user { await AvatarStore.shared.load(u.id, version: u.avatarVersion) }
            if ArchetypeStore.shared.current == nil { _ = await ArchetypeStore.shared.load() }
            var d = StoryData.current(session)
            if let goalYear { d = d.with(goalYear: goalYear) }
            data = d
            page = d.kinds.first ?? .match
            for k in d.kinds { images[k] = d.render(k) }
        }
    }
}
