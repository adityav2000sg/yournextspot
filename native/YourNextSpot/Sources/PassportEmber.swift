import SwiftUI
import MapKit
import PassKit

// MARK: - Passport, in Ember (docs/ember/EMBER.md, screen 05)
// The type's art is the hero; the numbers sit on the page in big type; every section is
// its own shape (a wine band, capsule bars, orbs, menu rows, a globe, a chip cloud, a 2×2 grid, a ring).

/// The Chili card, the only one there is: 5:7, the C as a twist of light in the type's colour, and four things on it,
/// always in the same places: the logo, your spots, your type and your name. The same card as in Apple Wallet.
/// It's laid out at 360 x 504 and scaled to whatever width it gets, so every size of it is the same drawing.
/// First Edition is the same card in rose gold, with your eating type where the spots go.
/// With Chili Pro the card itself is solid: polished metal in the same colour, and the logo says so.
struct MetalCard: View {
    static let ratio: CGFloat = 5.0 / 7.0
    static let size = CGSize(width: 360, height: 504)
    static let corner: CGFloat = 22
    let a: Archetype
    var name: String
    var spots: Int
    /// The finish picker's preview: this finish, whatever the card is really wearing.
    var wearing: String? = nil
    /// Solid metal, as with Pro. nil: when you have it.
    var solid: Bool? = nil
    /// How much of its glow it throws on the page: the first open brings it up from nothing.
    var glow: Double = 1
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var session = Session.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""

    var body: some View {
        let worn = wearing ?? CardWear.worn(finishKey, own: a.key)
        let solid = solid ?? pro.active
        let f = CardWear.finish(worn, own: a.key, card: a.card, solid: solid)
        let first = worn == CardWear.first
        let title = first ? "First Edition" : a.title
        let corner = first ? a.title : String(localized: "\(spots) spots")
        Color.clear
            .aspectRatio(Self.ratio, contentMode: .fit)
            .overlay {
                GeometryReader { g in
                    // Laid out at its real size, never scaled up as a picture: scaling made the words soft.
                    face(worn, f, title: title, corner: corner, solid: solid, k: g.size.width / Self.size.width)
                        .frame(width: g.size.width, height: g.size.height)
                }
            }
            .shadow(color: CardWear.light(worn).opacity(0.22 * glow), radius: 30, y: 16)
            .shadow(color: .black.opacity(0.18 * glow), radius: 10, y: 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([title, corner, name].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    private func face(_ worn: String, _ f: CardFinish, title: String, corner: String, solid: Bool, k: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.corner * k, style: .continuous)
        return ZStack {
            CardArt(key: worn, finish: f, solid: solid)
            CardPrint(finish: f, title: title, corner: corner, name: name, seal: InviteLadder.hasSeal && wearing == nil, k: k, pro: solid ? 1 : 0)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(0.11), lineWidth: 1))
    }
}

/// Everything printed on the card, laid out at 360 x 504 times `k`. The parts can come up one after another.
struct CardPrint: View {
    let finish: CardFinish
    let title: String, corner: String, name: String
    var seal = false
    let k: CGFloat
    /// How much of the logo's "Pro" shows, of the rest of the top line, and of the words at the foot.
    var pro: Double = 0, top: Double = 1, foot: Double = 1

    var body: some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 6 * k) {
                CardLogo(ink: finish.ink, k: k, pro: pro, rest: top)
                Spacer(minLength: 8 * k)
                Text(corner).font(.system(size: 15 * k, weight: .semibold).monospacedDigit()).foregroundStyle(finish.ink).lineLimit(1).minimumScaleFactor(0.7)
                    .opacity(top)
            }
            .frame(height: 28 * k)
            .padding(20 * k)
            VStack(alignment: .leading, spacing: 6 * k) {
                Text(title).font(Typo.fixedDisplay(30 * k)).tracking(-0.4 * k).foregroundStyle(finish.ink)
                    .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 6 * k) {
                    Text(name).font(.system(size: 15 * k, weight: .medium)).foregroundStyle(finish.sub).lineLimit(1).minimumScaleFactor(0.7)
                    if seal, !name.isEmpty {
                        Image(systemName: "seal.fill").font(.system(size: 11 * k, weight: .semibold)).foregroundStyle(finish.sub)
                    }
                }
                .frame(minHeight: 20 * k)
            }
            .padding(20 * k)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .opacity(foot)
        }
        // A picture of a card: its words never grow with the phone's text size, or flip.
        .dynamicTypeSize(.large)
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The card's picture alone: no words. For thumbnails and the finish picker.
struct CardArt: View {
    let key: String
    let finish: CardFinish
    /// nil: solid when you have Pro.
    var solid: Bool? = nil
    var body: some View {
        // First Edition is solid already, so it has the one picture. App Clips carry only the light ones.
        let metal = "Card-\(key)-pro", name = (solid ?? Pro.shared.active) && UIImage(named: metal) != nil ? metal : "Card-\(key)"
        // The picture sits on a clear box, so it fills whatever frame it's given and never sets the size.
        Color.clear
            .overlay {
                if UIImage(named: name) != nil { CrispImage(name: name) }
                else { finish.background(endRadius: 260) }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// A picture from the app, filling its frame, prepared at exactly the pixels it's shown at. Left to the screen, a big picture
/// shown small is thinned out rather than smoothed, and its edges come out jagged.
struct CrispImage: View {
    let name: String
    var template = false
    @Environment(\.displayScale) private var scale
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        GeometryReader { g in
            if let picture = Self.picture(name, g.size, scale, opaque: !template) {
                Image(uiImage: picture).renderingMode(template ? .template : .original).resizable().interpolation(.high)
                    .scaledToFill().frame(width: g.size.width, height: g.size.height).clipped()
            }
        }
    }

    private static func picture(_ name: String, _ size: CGSize, _ scale: CGFloat, opaque: Bool) -> UIImage? {
        guard let full = UIImage(named: name) else { return nil }
        let w = (size.width * scale).rounded(), h = (size.height * scale).rounded()
        let fullW = full.size.width * full.scale, fullH = full.size.height * full.scale
        // Shown near its own size there's nothing to smooth.
        guard w >= 1, h >= 1, min(fullW / w, fullH / h) > 1.25 else { return full }
        let key = "\(name) \(Int(w))x\(Int(h))" as NSString
        if let done = cache.object(forKey: key) { return done }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        let fill = max(w / fullW, h / fullH), drawn = CGSize(width: fullW * fill, height: fullH * fill)
        let small = UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { ctx in
            ctx.cgContext.interpolationQuality = .high
            full.draw(in: CGRect(x: (w - drawn.width) / 2, y: (h - drawn.height) / 2, width: drawn.width, height: drawn.height))
        }
        let done = small.cgImage.map { UIImage(cgImage: $0, scale: scale, orientation: .up) } ?? small
        cache.setObject(done, forKey: key)
        return done
    }
}

/// The card, tiny: for a row in settings.
struct CardThumb: View {
    let a: ArchetypeStore.Archetype
    var width: CGFloat = 38
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var session = Session.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    var body: some View {
        let worn = CardWear.worn(finishKey, own: a.key)
        let shape = RoundedRectangle(cornerRadius: width * 0.15, style: .continuous)
        CardArt(key: worn, finish: CardWear.finish(worn, own: a.key, card: a.card))
            .frame(width: width, height: width / MetalCard.ratio)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.white.opacity(0.13), lineWidth: 1))
    }
}

/// The mark and the word, in the card's ink, as on the Wallet card. With Pro it reads "Chili Pro".
struct CardLogo: View {
    nonisolated static let size: CGFloat = 20, tracking: CGFloat = -0.4, gap: CGFloat = 2, space: CGFloat = 5
    nonisolated static let glyph = CGSize(width: 26 * 320.0 / 312.0, height: 26)
    let ink: Color
    var k: CGFloat = 1
    /// How much of "Pro" shows, and of the rest.
    var pro: Double = 0, rest: Double = 1
    var body: some View {
        HStack(spacing: Self.gap * k) {
            CrispImage(name: "CardGlyph", template: true).frame(width: Self.glyph.width * k, height: Self.glyph.height * k).opacity(rest)
            HStack(spacing: Self.space * k) {
                Text(verbatim: "Chili").opacity(rest)
                if pro > 0 { Text(verbatim: "Pro").opacity(pro) }
            }
            .font(Typo.fixedDisplay(Self.size * k)).tracking(Self.tracking * k).fixedSize()
        }
        .foregroundStyle(ink)
    }
}

/// The one number sized to the words beside it, not to the scale (docs/ember/SYSTEM.md, "The spot count"): its digits run
/// from the top of the tallest letter on the first line to the baseline of the last, whatever the language, text size or
/// number of lines. Drawn as an outline from the largest cut, so the edges are the digits' own and not a line box's.
struct BlockNumber<Words: View>: View {
    let value: Int
    let words: String
    @ViewBuilder var beside: Words
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var shown = 0.0

    /// The ink above the baseline on the first line, in the words' own face at the reader's text size.
    private var ink: CGFloat {
        let font = TypoStep.section.uiFont(UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize)))
        return Self.bounds(String(words.prefix { $0 != "\n" }), font).maxY
    }
    static func bounds(_ s: String, _ font: UIFont) -> CGRect {
        CTLineGetBoundsWithOptions(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: font])), .useGlyphPathBounds)
    }

    var body: some View {
        let box = Digits.outline(value).boundingBoxOfPath
        Beside(ink: ink, aspect: box.width / max(box.height, 1)) {
            Digits(shown: shown, final: value).fill(Ember.ember)
                .accessibilityElement().accessibilityLabel(Text("\(value)"))
            beside
        }
        .onAppear { if still { shown = Double(value) } else { withAnimation(.easeOut(duration: 0.8).delay(0.1)) { shown = Double(value) } } }
        .onChange(of: value) { _, v in withAnimation(still ? nil : Weight.settle) { shown = Double(v) } }
    }

    /// The digits' outline, filling the box the final number needs. Counts up as it animates.
    struct Digits: Shape {
        var shown: Double
        let final: Int
        var animatableData: Double { get { shown } set { shown = newValue } }

        static func outline(_ n: Int) -> CGPath {
            let size = BrandFace.drawn.last ?? 76
            let font = UIFont(name: BrandFace.name(for: size), size: size) ?? .systemFont(ofSize: size, weight: .semibold)
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: n.formatted(), attributes: [.font: font, .kern: BrandFace.tracking(size)]))   // design-ok: the spot count, sized to its words
            let path = CGMutablePath()
            for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
                let count = CTRunGetGlyphCount(run)
                var glyphs = [CGGlyph](repeating: 0, count: count), at = [CGPoint](repeating: .zero, count: count)
                CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &at)
                for (g, p) in zip(glyphs, at) {
                    if let o = CTFontCreatePathForGlyph(font, g, nil) { path.addPath(o, transform: CGAffineTransform(translationX: p.x, y: p.y)) }
                }
            }
            return path
        }
        func path(in rect: CGRect) -> Path {
            let end = Self.outline(final).boundingBoxOfPath
            guard end.height > 0 else { return Path() }
            let now = Self.outline(Int(shown.rounded())), k = rect.height / end.height
            // Its first digit starts exactly on the margin.
            let t = CGAffineTransform(a: k, b: 0, c: 0, d: -k, tx: rect.minX - now.boundingBoxOfPath.minX * k, ty: rect.maxY + end.minY * k)
            return Path(now).applying(t)
        }
    }

    /// The words at their own size, and the number in the room between their first line's ink and their last baseline.
    struct Beside: Layout {
        let ink: CGFloat, aspect: CGFloat
        private func measure(_ s: Subviews) -> (words: CGSize, top: CGFloat, number: CGSize) {
            let d = s[1].dimensions(in: .unspecified), first = d[.firstTextBaseline]
            let h = d[.lastTextBaseline] - first + ink
            return (CGSize(width: d.width, height: d.height), first - ink, CGSize(width: h * aspect, height: h))
        }
        func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
            let m = measure(subviews)
            return CGSize(width: m.number.width + 16 + m.words.width, height: m.words.height)
        }
        func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
            let m = measure(subviews)
            subviews[0].place(at: CGPoint(x: b.minX, y: b.minY + m.top), proposal: ProposedViewSize(m.number))
            subviews[1].place(at: CGPoint(x: b.minX + m.number.width + 16, y: b.minY), proposal: ProposedViewSize(m.words))
        }
    }
}

/// A giant hot spot count, "spots, and a lot of opinions.", then visits, cities and areas split by hairlines.
struct EmberHeroNumbers: View {
    let filter: Experience?
    let d: PassportData
    private var number: some View {
        CountUp(value: spots, step: .poster).foregroundStyle(Ember.ember).lineLimit(1).fixedSize()
    }
    private var spots: Int {
        #if DEBUG
        if let n = Launch.value("-heroSpots").flatMap(Int.init) { return n }
        #endif
        return d.spots
    }
    private var words: String {
        spots == 1 ? String(localized: "spot,\nand an\nopinion.") : String(localized: "\(countLabel(String(localized: "\(spots) spots"))),\nand a lot\nof opinions.")
    }
    private var opinions: some View {
        Text(words).typo(.section).foregroundStyle(Ember.ink).accessibilityLabel(words.replacingOccurrences(of: "\n", with: " "))
    }
    var body: some View {
        ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter))) {
            VStack(alignment: .leading, spacing: 16) {
                // Side by side the number is exactly as tall as the words; when they don't fit beside it, it stands on its own line.
                ViewThatFits(in: .horizontal) {
                    BlockNumber(value: spots, words: words) { opinions.fixedSize() }
                    VStack(alignment: .leading, spacing: 8) { number; opinions }
                }
                HStack(spacing: 0) {
                    fact(d.visits, String(localized: "\(d.visits) visits"))
                    Rectangle().fill(Ember.line).frame(width: 1, height: 40)
                    fact(d.cityCount, String(localized: "\(d.cityCount) cities")).padding(.leading, 16)
                    Rectangle().fill(Ember.line).frame(width: 1, height: 40)
                    fact(d.areas, String(localized: "\(d.areas) areas")).padding(.leading, 16)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Shows every spot")
    }
    /// The number big, its word under it: `counted` is the whole "3 visits", so the word always agrees with the number.
    private func fact(_ n: Int, _ counted: String) -> some View {
        let label = counted.trimmingCharacters(in: CharacterSet.letters.inverted)
        return VStack(alignment: .leading, spacing: 0) {
            Text("\(n)").typo(.title).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(label).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hot Takes in season (and the November teaser): a flat red band, edge to edge.
struct HotTakesBand: View {
    let year: Int
    var ready: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(WrappedData.title(year)).typo(.section).foregroundStyle(Ember.paper)
                    Text(ready ? String(localized: "Your year, ranked and roasted.") : String(localized: "Served 1 December, in \(WrappedData.daysToGo) days. Every spot you log until then counts."))
                        .font(.system(.subheadline)).foregroundStyle(Ember.paper.opacity(0.88))
                }
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if ready {
                    Image(systemName: "play.fill").scaledFont(18, .bold, cap: 1.35).foregroundStyle(Ember.emberLo)
                        .offset(x: 1.5)
                        .frame(width: 52, height: 52)
                        .background(Circle().fill(Ember.paper))
                }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Ember.emberLo)
            .sameInBothModes()
        }
        .buttonStyle(.pressable)
        .disabled(!ready)
    }
}

/// What kind of critic you are: one sentence, the count behind it, then your verdicts ripening left to right.
struct EmberCritic: View {
    let d: PassportData
    var filter: Experience? = nil
    @State private var grown = false
    private static let tall: CGFloat = 140
    var body: some View {
        let top = d.topRating
        let maxC = max(1, d.critic.max() ?? 1), total = d.critic.reduce(0, +)
        let word = top.word.lowercased()
        VStack(alignment: .leading, spacing: 0) {
            // Two of five is no kind of person: it takes half of them.
            Text(d.critic[top.rawValue - 1] * 2 < total ? "Your verdicts so far" : top == .obsessed ? "You're an \(word) kind of person." : "You're a \(word) kind of person.")
                .typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text("\(d.critic[top.rawValue - 1]) of your \(total) verdicts were \(top.word).")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true).padding(.top, 8)
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(Rating.allCases) { r in
                    let c = d.critic[r.rawValue - 1]
                    VStack(spacing: 8) {
                        Text("\(c)").typo(.section).foregroundStyle(c == 0 ? Ember.ink2 : Ember.ink).monospacedDigit()
                        VerdictBar(rating: r, empty: c == 0)
                            .frame(height: c == 0 || !grown ? 4 : max(16, CGFloat(c) / CGFloat(maxC) * Self.tall))
                            .animation(Weight.settle.delay(0.1 + Double(r.rawValue) * 0.05), value: grown)
                        Text(r.short).scaledFont(13, r == top ? .semibold : .regular, cap: 1.25)
                            .foregroundStyle(r == top ? Ember.ink : Ember.ink2).lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 24).padding(.bottom, 16)
            // One element for the chart: each verdict and how many.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your verdicts")
            .accessibilityValue(Rating.allCases.map { "\($0.word), \(d.critic[$0.rawValue - 1])" }.joined(separator: "; "))
            Hairline()
            ZoomLink(value: Route.verdicts(filter)) { PlainRowLabel(title: String(localized: "See all your verdicts")) }.buttonStyle(.row)
        }
        .onAppear { grown = true }
    }
}

/// A verdict's bar, flat, in the verdict's own colour: the same one its mark and the Verdicts page use.
struct VerdictBar: View {
    let rating: Rating
    var empty = false
    var body: some View { RoundedRectangle(cornerRadius: empty ? 2 : 10, style: .continuous).fill(empty ? Ember.line : rating.color) }
}

/// Your busiest day: its name, seven orbs sized by visits, then how many. The day named is always the biggest orb, and the
/// number is its visits. When no day stands out, the orbs stand alone and none is picked out.
struct EmberHunger: View {
    let d: PassportData
    @State private var lit = false
    private var order: [Int] { let s = (Calendar.current.firstWeekday + 5) % 7; return (0..<7).map { (s + $0) % 7 } }
    private func on(_ i: Int) -> Bool { d.peak?.weekdays.contains(i) == true }
    private func label(_ i: Int) -> String { Calendar.current.veryShortStandaloneWeekdaySymbols[(i + 1) % 7] }
    var body: some View {
        let maxD = max(1, d.days.max() ?? 1)
        let total = d.days.reduce(0, +)
        VStack(alignment: .leading, spacing: 16) {
            if let p = d.peak { Poster(line: p.label.prefix(1).uppercased() + p.label.dropFirst() + ".") }
            else { EmberTitle(title: String(localized: "When you go")) }
            HStack(alignment: .center, spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.element) { n, i in
                    let share = Double(d.days[i]) / Double(maxD)
                    VStack(spacing: 12) {
                        orb(share: share, peak: on(i), empty: d.days[i] == 0)
                            .frame(width: 8 + 34 * (lit ? share : 0), height: 8 + 34 * (lit ? share : 0))
                            .frame(height: 46)
                            .animation(Weight.settle.delay(Double(n) * 0.05), value: lit)
                        Text(label(i)).scaledFont(13, on(i) ? .semibold : .regular, cap: 1.3)
                            .foregroundStyle(on(i) ? Ember.mark : Ember.ink2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visits by day")
            .accessibilityValue(order.map { "\(Calendar.current.standaloneWeekdaySymbols[($0 + 1) % 7]), \(d.days[$0])" }.joined(separator: "; "))
            if let p = d.peak {
                Text(p.weekdays.count == 1 ? "Your busiest day, with \(p.visits) of your \(total) visits." : "Your busiest days, with \(p.visits) of your \(total) visits.")
                    .scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear { lit = true }
    }
    @ViewBuilder private func orb(share: Double, peak: Bool, empty: Bool) -> some View {
        if empty {
            Circle().strokeBorder(Ember.ink.opacity(0.2), lineWidth: 1.2)
        } else if peak {
            Circle().fill(Ember.yes)
        } else {
            Circle().fill(Ember.yes.opacity(0.25 + 0.35 * share))
        }
    }
}

/// What you order: menu rows. The kind on the left, the dish in big type, where, and how many times.
struct EmberCrave: View {
    let d: PassportData
    var filter: Experience? = nil
    @State private var open: Experience?
    private func label(_ e: Experience) -> String { e == .restaurant ? String(localized: "Food") : e == .coffee ? String(localized: "Café") : String(localized: "Drinks") }
    private func sheetTitle(_ e: Experience) -> String { e == .restaurant ? String(localized: "Food you order") : e == .coffee ? String(localized: "Your café orders") : String(localized: "Your drinks") }
    var body: some View {
        let groups = d.orders.filter { (filter == nil || $0.kind == filter) && !$0.dishes.isEmpty }
        VStack(alignment: .leading, spacing: 4) {
            EmberTitle(title: String(localized: "What you order")).padding(.bottom, 8)
            ForEach(Array(groups.enumerated()), id: \.element.kind) { i, g in
                if i > 0 { Hairline() }
                let x = g.dishes[0]
                Button { open = g.kind } label: {
                    HStack(alignment: .center, spacing: 16) {
                        // As wide as the widest of them in your language ("Kawiarnia"), so the dishes line up and no label is cut.
                        ZStack(alignment: .leading) {
                            ForEach(groups, id: \.kind) { Text(label($0.kind)).hidden() }
                            Text(label(g.kind))
                        }
                        .scaledFont(13, cap: 1.3).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
                        VStack(alignment: .leading, spacing: 4) {
                            FullName(x.name, step: .section).foregroundStyle(Ember.ink)
                            if !x.topPlace.isEmpty {
                                Text(x.places > 1 && x.tied ? "\(x.places) spots" : x.places > 1 ? "Mostly at \(x.topPlace)" : "At \(x.topPlace)").font(Typo.secondary).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        Spacer(minLength: 8)
                        if x.count > 1 { Text("\(x.count)×").typo(.group).foregroundStyle(Ember.mark).monospacedDigit() }
                    }
                    .padding(.vertical, 12)
                }
                .buttonStyle(.row)
                .accessibilityHint(g.kind == .restaurant ? "Shows everything in food" : g.kind == .coffee ? "Shows everything in café" : "Shows everything in drinks")
            }
        }
        .sheetClearOfPull(isPresented: Binding(get: { open != nil }, set: { if !$0 { open = nil } })) {
            if let e = open { AllDishesView(title: sheetTitle(e), dishes: d.orders.first { $0.kind == e }?.dishes ?? []) }
        }
    }
}

/// A place you've been a lot: its name, how much, a bar against your busiest, and a chevron, because it opens.
private struct TrackRow: View {
    let name: String
    let count: String
    /// Of your busiest one, 0 to 1.
    let share: Double
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(name).typo(.section).foregroundStyle(Ember.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(count).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize()
                }
                GeometryReader { g in
                    Capsule().fill(Ember.ink.opacity(0.1))
                        .overlay(alignment: .leading) { Capsule().fill(Ember.yes).frame(width: g.size.width * share).opacity(share > 0 ? 1 : 0) }
                }
                .frame(height: 4)
            }
            EmberChevron()
        }
        .padding(.vertical, 12).contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Your world: a poster, a map with a pin on each city, then city rows with a heat track.
struct EmberCities: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let d: PassportData
    var filter: Experience? = nil
    var body: some View {
        let countries = store.countryCount(store.visits.filter { filter == nil || $0.place.experience == filter })
        let rows = d.cities.map { row in (row: row, city: store.cities.first { $0.id == row.id } ?? .anywhere) }
        // Each track shows how much you eat in that city next to your busiest one, so a city you've barely
        // started never shows as a lone sliver.
        let most = max(1, rows.map(\.row.spots).max() ?? 1)
        VStack(alignment: .leading, spacing: 16) {
            Poster(line: [String(localized: "\(d.cityCount) cities"), countries > 1 ? String(localized: "\(countries) countries") : nil].compactMap { $0 }.joined(separator: ", ") + ".")
            WorldMap(cities: rows.filter { !$0.city.id.isEmpty && $0.city.id != Facts.nowhere }.map { ($0.city, $0.row.spots) })
                .frame(height: 300)
            VStack(spacing: 0) {
                ForEach(rows, id: \.row.id) { r in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, city: r.row.id))) {
                        // The bar is spots against your busiest city, so the number beside it is spots too.
                        TrackRow(name: [r.city.flag, MySpotsView.cityShown(r.city.name)].filter { !$0.isEmpty }.joined(separator: " "),
                                 count: String(localized: "\(r.row.spots) spots"), share: Double(r.row.spots) / Double(most))
                    }
                    .buttonStyle(.row)
                    .task { await store.loadIndex(for: r.city) }
                }
                ZoomLink(value: Route.coverage) {
                    LinkLabel(title: String(localized: "By country, and by kind"))
                }
                .buttonStyle(.textLink).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// The cities you've been to on Apple's map, each the app's own pin with how many spots you have there. The same on Passport,
/// on Trips before one is planned and in Hot Takes. No cities yet: the map alone.
struct WorldMap: View {
    /// Busiest first.
    let cities: [(City, Int)]
    /// A pin's head stands above its city, its name below.
    private static let above: CGFloat = 46, below: CGFloat = 28, side: CGFloat = 44
    /// How wide Apple draws the whole world at its smallest. A small card can't hold London and Singapore at that, so the map
    /// is laid out larger and shown smaller, as far as Apple's mark stays readable.
    private static let world: CGFloat = 1024, most: CGFloat = 1.6

    /// Everywhere you've logged, with your spots there.
    @MainActor static func been(_ store: Store) -> [(City, Int)] {
        let spots = Dictionary(grouping: store.visits, by: \.place.cityKey).mapValues { Facts.spots($0).count }
        return store.cities.compactMap { c in spots[c.id].flatMap { $0 > 0 && !c.id.isEmpty && c.id != Facts.nowhere ? (c, $0) : nil } }
    }

    private struct Pin: Identifiable { let city: City, spots: Int, named: Bool; var id: String { city.id } }
    private struct Frame { let rect: MKMapRect, k: CGFloat, pins: [Pin] }

    var body: some View {
        GeometryReader { g in
            let f = frame(g.size)
            Map(initialPosition: .rect(f.rect), interactionModes: []) {
                // The busiest last, so it lies on top.
                ForEach(f.pins.reversed()) { p in
                    // The name is part of what stands on the map, not hung over it: Apple's own words then make way for it.
                    let tall = StandingPin.height(30 * f.k), foot = p.named ? 18 * f.k : 0
                    Annotation(locCity(p.city.name), coordinate: p.city.center, anchor: UnitPoint(x: 0.5, y: tall / (tall + foot))) {
                        VStack(spacing: 0) {
                            StandingPin(face: .count(p.spots), size: 30 * f.k)
                            if p.named { name(p.city, f.k).frame(height: foot) }
                        }
                    }
                    .annotationTitles(.hidden)
                }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .frame(width: g.size.width * f.k, height: g.size.height * f.k)
            .scaleEffect(1 / f.k)
            .frame(width: g.size.width, height: g.size.height)
            // Framed once it knows its size, and again when a city is added.
            .id("\(Int(g.size.width)) \(Int(g.size.height)) \(cities.map(\.0.id).joined(separator: ","))")
        }
        .clipShape(Corner.shape(Corner.card))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func name(_ c: City, _ k: CGFloat) -> some View {
        Text(locCity(c.name)).font(.system(size: 13 * k, weight: .semibold)).foregroundStyle(Ember.ink)   // design-ok: part of the map's picture, drawn at the map's own scale
            .shadow(color: Theme.ground, radius: 1.5 * k).shadow(color: Theme.ground, radius: 1.5 * k)
            .fixedSize()
    }

    /// Everything that fits, the busiest first: a city too far round the world for the card is left to the list under it.
    private func frame(_ size: CGSize) -> Frame {
        let clear = CGRect(x: Self.side, y: Self.above, width: max(60, size.width - Self.side * 2), height: max(40, size.height - Self.above - Self.below))
        let unit = MKMapSize.world.width / Self.world
        func need(_ r: MKMapRect) -> CGFloat { max(r.width / clear.width, r.height / clear.height) / unit }
        var box = MKMapRect.null, shown: [(city: City, spots: Int, at: MKMapPoint)] = []
        for (c, n) in cities.prefix(30) {
            let at = MKMapPoint(c.center), wider = box.union(MKMapRect(origin: at, size: MKMapSize(width: 0, height: 0)))
            if need(wider) <= Self.most { box = wider; shown.append((c, n, at)) }
        }
        let middle = shown.isEmpty ? MKMapPoint(CLLocationCoordinate2D(latitude: 25, longitude: 40)) : MKMapPoint(x: box.midX, y: box.midY)
        // Near neighbours still show the part of the world they're in.
        let k = min(Self.most, max(1, need(box.isNull ? MKMapRect(origin: middle, size: MKMapSize(width: 0, height: 0)) : box) * 1.03))
        let scale = unit * max(shown.isEmpty ? 1 : 0.4, shown.isEmpty ? 1 : need(box) * 1.03)
        let rect = MKMapRect(x: middle.x - clear.midX * scale, y: middle.y - clear.midY * scale, width: size.width * scale, height: size.height * scale)
        var named: [MKMapPoint] = []
        let pins = shown.map { p in
            let free = !named.contains { abs($0.x - p.at.x) < 76 * scale && abs($0.y - p.at.y) < 40 * scale }
            if free { named.append(p.at) }
            return Pin(city: p.city, spots: p.spots, named: free)
        }
        return Frame(rect: rect, k: k, pins: pins)
    }
}

/// Every map on a page: one height, one corner, the streets and nothing else on them. Its pins are 30.
extension View {
    func mapOnPage() -> some View {
        mapStyle(.standard(pointsOfInterest: .excludingAll)).safeAreaPadding(.top, 16)   // a pin's head stands above its place
            .frame(height: 200).clipShape(Corner.shape(Corner.card))
    }
}

/// Areas: a poster, then the ones you go to most, as rows like the cities above them. Each opens your spots there.
struct EmberAreas: View {
    @EnvironmentObject var store: Store
    let filter: Experience?
    /// The rest are one tap further, or the page would be all areas.
    private static let shown = 5
    @State private var showAll = false
    var body: some View {
        let stamps = store.stamps(filter)
        let ranked = Self.rank(stamps)
        VStack(alignment: .leading, spacing: 16) {
            // Home is somewhere you keep going back to, more than anywhere else.
            Poster(line: (ranked.first?.n ?? 0) >= 3 && (ranked.count < 2 || ranked[1].n < ranked[0].n) ? String(localized: "\(ranked.count) areas, and \(ranked.first?.stamp.area ?? "") is home.")
                   : ranked.count == 1 ? String(localized: "\(ranked[0].stamp.area) is on your map.") : String(localized: "\(ranked.count) areas on your map."))
            VStack(spacing: 0) {
                ForEach(ranked.prefix(Self.shown), id: \.stamp.id) { a in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, area: a.stamp.area, areaCity: a.stamp.city))) {
                        TrackRow(name: a.stamp.area, count: String(localized: "\(a.n) visits"), share: Double(a.n) / Double(max(1, ranked.first?.n ?? 1)))
                    }
                    .buttonStyle(.row).accessibilityIdentifier("area.row")
                }
                if ranked.count > Self.shown {
                    TextLink(title: String(localized: "All \(ranked.count) areas")) { showAll = true }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .sheetClearOfPull(isPresented: $showAll) { AllAreasSheet(stamps: ranked.map(\.stamp), filter: filter) }
    }
}

extension EmberAreas {
    /// Areas by how much you've been there, most first; level, the one you were in last (as Facts counts them).
    static func rank(_ stamps: [AreaStamp]) -> [(stamp: AreaStamp, n: Int)] {
        stamps.map { ($0, $0.visits) }.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.last != $1.0.last ? $0.0.last > $1.0.last : $0.0.id < $1.0.id }
    }
}

/// Personal bests: a 2×2 grid split by hairlines, no boxes.
struct EmberBests: View {
    let d: PassportData
    var body: some View {
        let cells = Array(d.bests.prefix(4))
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: String(localized: "Personal bests"))
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<((cells.count + 1) / 2), id: \.self) { row in
                    if row > 0 { Hairline().gridCellColumns(2) }
                    GridRow(alignment: .firstTextBaseline) {
                        ForEach(0..<2, id: \.self) { col in
                            let i = row * 2 + col
                            if i < cells.count {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(cells[i].0).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                                    // One size for all four, small enough for a two-word name; a longer one takes a second line.
                                    FullName(cells[i].1, step: .group).foregroundStyle(Ember.ink)
                                    Text(cells[i].2).font(Typo.secondary).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                                .padding(.vertical, 16).padding(.leading, col == 1 ? 16 : 0).padding(.trailing, col == 0 ? 16 : 0)
                                .overlay(alignment: .leading) { if col == 1 { Rectangle().fill(Ember.line).frame(width: 1) } }
                            } else {
                                Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                            }
                        }
                    }
                }
            }
        }
    }
}

/// Partner in crime: a big face in a chili ring, the name big, and the lines under it.
struct EmberCrew: View {
    @EnvironmentObject var session: Session
    let d: PassportData
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            EmberTitle(title: d.crewTitle)
            HStack(spacing: 16) {
                Group {
                    if !d.crewTied.isEmpty { FaceStack(people: d.crewTied, size: 52) }
                    else if let f = d.crewFriend { Avatar(friend: f, size: 92) }
                    else { MyFace(size: 92) }
                }
                .frame(width: 92, height: 92)
                .padding(8)
                .overlay(Circle().strokeBorder(Ember.yes, lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 4) {
                    FullName(d.crewName, step: .title).foregroundStyle(Ember.ink)
                    Text(d.crewDetail).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            Text(d.crewFoot).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// "Because of you": how often a friend loved a spot they first saw on yours. Only on Passport once it's happened.
struct LedToLine: View {
    let times: Int
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            EmberTitle(title: String(localized: "Good taste travels"))
            Text("Friends have loved spots they first saw on yours \(times) times.")
                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
