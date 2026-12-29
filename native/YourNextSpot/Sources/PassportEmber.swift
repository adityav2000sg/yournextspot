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
    nonisolated static let size: CGFloat = 20, tracking: CGFloat = -0.4, gap: CGFloat = 4, space: CGFloat = 5
    nonisolated static let glyph = CGSize(width: 26 * 272.0 / 312.0, height: 26)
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

/// With the card in Wallet: a slim line to your eating type under the numbers.
struct EatingTypeRow: View {
    @ObservedObject private var types = ArchetypeStore.shared
    @EnvironmentObject var store: Store
    var body: some View {
        Group {
            if let a = types.current {
                ZoomLink(value: Route.eatingType) {
                    HStack(spacing: 6) {
                        Text("Your type:").foregroundStyle(Ember.ink2)
                        Text(a.title).fontWeight(.semibold).foregroundStyle(Ember.ink)
                        Spacer(minLength: 0)
                        EmberChevron()
                    }
                    .font(.system(.body))
                    .padding(.vertical, 14)
                    .overlay(alignment: .top) { Rectangle().fill(Ember.line).frame(height: 1) }
                    .overlay(alignment: .bottom) { Rectangle().fill(Ember.line).frame(height: 1) }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
            }
        }
        .task(id: store.spotCount) { await types.load() }
    }
}

/// A giant hot spot count, "spots, and a lot of opinions.", then visits, cities and areas split by hairlines.
struct EmberHeroNumbers: View {
    let filter: Experience?
    let d: PassportData
    var body: some View {
        ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter))) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 14) {
                    CountUp(value: d.spots, font: Typo.display(132))
                        .tracking(-5)
                        .hotText()
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text(d.spots == 1 ? "spot,\nand an\nopinion." : "spots,\nand a lot\nof opinions.")
                        .font(Typo.display(24)).tracking(-0.7).foregroundStyle(Ember.ink)
                        .fixedSize()
                }
                HStack(spacing: 0) {
                    fact(d.visits, String(localized: "\(d.visits) visits"))
                    Rectangle().fill(Ember.line).frame(width: 1, height: 40)
                    fact(d.cities.count, String(localized: "\(d.cities.count) cities")).padding(.leading, 16)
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
            Text("\(n)").font(Typo.display(28)).tracking(-0.8).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(label).scaledFont(13.5, cap: 1.8).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Hot Takes in season (and the November teaser): a full-bleed char band lit by an ember bloom, the year faint and giant.
struct HotTakesBand: View {
    let year: Int
    var ready: Bool
    var action: () -> Void
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        Button(action: action) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(ready ? "December only" : "\(WrappedData.daysToGo) days to go")
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    Text(WrappedData.title(year)).font(Typo.display(32)).tracking(-1).foregroundStyle(.white)
                    Text(ready ? "Your year, ranked and roasted." : "Served 1 December. Every spot you log until then counts.")
                        .scaledFont(14.5, cap: 1.8).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if ready {
                    // On an ember band the button is the cream one, like Surprise me's icon: hot glyph, white glow.
                    Image(systemName: "play.fill").scaledFont(20, .bold, cap: 1.35).foregroundStyle(Ember.ember)
                        .offset(x: 2)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(.white))
                        .shadow(color: .white.opacity(pulse ? 0.7 : 0.3), radius: pulse ? 18 : 8)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 30)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .trailing) {
                Text(String(year)).font(Typo.fixedDisplay(150)).tracking(-8).foregroundStyle(.white.opacity(0.12))
                    .fixedSize().offset(x: 60).accessibilityHidden(true)
            }
            .background {
                // The ember band, the same as Clink and Showdown.
                Rectangle().fill(Ember.band)
            }
            .clipped()
            .sameInBothModes()
        }
        .buttonStyle(.pressable)
        .disabled(!ready)
        .onAppear { if ready, !still { withAnimation(.easeInOut(duration: 1.2).repeatForever()) { pulse = true } } }
    }
}

/// Critic type: a poster with the word hot, then five capsule bars by verdict.
struct EmberCritic: View {
    let d: PassportData
    var filter: Experience? = nil
    @State private var grown = false
    var body: some View {
        let top = d.topRating
        let maxC = max(1, d.critic.max() ?? 1)
        let word = Text("\u{201C}\(top.word.lowercased())\u{201D}").foregroundStyle(Ember.hot)
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Critic type").kicker()
                (top == .obsessed ? Text("You're an \(word) kind of person.") : Text("You're a \(word) kind of person."))
                    .font(Typo.display(32)).tracking(-1).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(Rating.allCases) { r in
                    let c = d.critic[r.rawValue - 1]
                    VStack(spacing: 8) {
                        Text("\(c)").font(Typo.display(20)).foregroundStyle(r == top ? Ember.ink : Ember.ink2).monospacedDigit()
                        VerdictBar(rating: r).opacity(c == 0 ? 0.4 : 1)
                            .frame(height: grown ? CGFloat(c) / CGFloat(maxC) * 110 + 14 : 14)
                            .animation(Weight.settle.delay(0.15 + Double(r.rawValue) * 0.06), value: grown)
                        Text(r.short).scaledFont(12.5, r == top ? .semibold : .regular, cap: 1.3)
                            .foregroundStyle(r == top ? Ember.ink : Ember.ink2).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            // One element for the chart: each verdict and how many.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Your verdicts")
            .accessibilityValue(Rating.allCases.map { "\($0.word), \(d.critic[$0.rawValue - 1])" }.joined(separator: "; "))
            HStack(alignment: .firstTextBaseline) {
                Text(d.criticLine).scaledFont(14.5, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ZoomLink(value: Route.verdicts(filter)) {
                    HStack(spacing: 3) { Text("Verdicts"); Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35) }
                }
                .buttonStyle(.textLink)
            }
        }
        .onAppear { grown = true }
    }
}

/// A verdict's bar, flat, in the verdict's own colour: the same one its mark and the Verdicts page use.
struct VerdictBar: View {
    let rating: Rating
    var body: some View { Capsule().fill(rating.color) }
}

/// Peak hunger: a poster line, then seven orbs, sized by visits. The busiest day is solid, the rest step back.
struct EmberHunger: View {
    let d: PassportData
    @State private var lit = false
    private var order: [Int] { let s = (Calendar.current.firstWeekday + 5) % 7; return (0..<7).map { (s + $0) % 7 } }
    private func label(_ i: Int) -> String { Calendar.current.veryShortStandaloneWeekdaySymbols[(i + 1) % 7] }
    var body: some View {
        let peak = d.days.indices.max { d.days[$0] < d.days[$1] } ?? 5
        let maxD = max(1, d.days.max() ?? 1)
        let total = d.days.reduce(0, +)
        let dayName = Calendar.current.standaloneWeekdaySymbols[(peak + 1) % 7]
        VStack(alignment: .leading, spacing: 18) {
            Poster(kicker: d.hungerTitle, line: d.hungerMoment.prefix(1).uppercased() + d.hungerMoment.dropFirst() + ".", size: 32)
            HStack(alignment: .center, spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.element) { n, i in
                    let share = Double(d.days[i]) / Double(maxD)
                    VStack(spacing: 10) {
                        orb(share: share, peak: i == peak, empty: d.days[i] == 0)
                            .frame(width: 8 + 34 * (lit ? share : 0), height: 8 + 34 * (lit ? share : 0))
                            .frame(height: 46)
                            .animation(Weight.settle.delay(Double(n) * 0.05), value: lit)
                        Text(label(i)).scaledFont(12.5, i == peak ? .semibold : .regular, cap: 1.3)
                            .foregroundStyle(i == peak ? Ember.link : Ember.ink3)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visits by day")
            .accessibilityValue(order.map { "\(Calendar.current.standaloneWeekdaySymbols[($0 + 1) % 7]), \(d.days[$0])" }.joined(separator: "; "))
            if total > 0 {
                Text("\(String(d.days[peak])) of your \(total) visits landed on a \(dayName).")
                    .scaledFont(14.5, cap: 1.8).foregroundStyle(Ember.ink2)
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
            Text("What you order").kicker().padding(.bottom, 8)
            ForEach(Array(groups.enumerated()), id: \.element.kind) { i, g in
                if i > 0 { Hairline() }
                let x = g.dishes[0]
                Button { open = g.kind } label: {
                    HStack(alignment: .center, spacing: 14) {
                        Text(label(g.kind)).scaledFont(13, cap: 1.3).foregroundStyle(Ember.ink3).frame(width: 46, alignment: .leading)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.name).font(Typo.display(27)).tracking(-0.8).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
                            if !x.topPlace.isEmpty {
                                Text(x.places > 1 ? "Mostly at \(x.topPlace)" : "At \(x.topPlace)").scaledFont(13.5, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(3)
                            }
                        }
                        Spacer(minLength: 8)
                        Text("\(x.count)×").font(Typo.display(22)).foregroundStyle(Ember.link).monospacedDigit()
                    }
                    .padding(.vertical, 12)
                }
                .buttonStyle(.row)
                .accessibilityHint(g.kind == .restaurant ? "Shows everything in food" : g.kind == .coffee ? "Shows everything in café" : "Shows everything in drinks")
            }
        }
        .sheet(item: $open) { e in
            AllDishesView(title: sheetTitle(e), dishes: d.orders.first { $0.kind == e }?.dishes ?? [])
        }
    }
}

/// Your world: a poster, a dark globe with glowing cities, then city rows with a heat track.
struct EmberCities: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    let d: PassportData
    var filter: Experience? = nil
    var body: some View {
        let countries = Set(store.visits.filter { filter == nil || $0.place.experience == filter }.map { $0.place.country.uppercased() }.filter { !$0.isEmpty }).count
        let rows = d.cities.map { row in (row: row, city: store.cities.first { $0.id == row.id } ?? .anywhere) }
        // Each track shows how much you eat in that city next to your busiest one, so a city you've barely
        // started never shows as a lone sliver.
        let most = max(1, rows.map(\.row.spots).max() ?? 1)
        VStack(alignment: .leading, spacing: 18) {
            Poster(kicker: String(localized: "Your world"),
                   line: [String(localized: "\(rows.count) cities"), countries > 1 ? String(localized: "\(countries) countries") : nil].compactMap { $0 }.joined(separator: ", ") + ".", size: 32)
            WorldGlobe(cities: rows.filter { !$0.city.id.isEmpty }.map { ($0.city, $0.row.spots) })
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            VStack(spacing: 0) {
                ForEach(rows, id: \.row.id) { r in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, city: r.row.id))) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text([r.city.flag, r.city.name].filter { !$0.isEmpty }.joined(separator: " ")).font(Typo.display(25)).tracking(-0.7).foregroundStyle(Ember.ink)
                                Spacer()
                                // The bar is spots against your busiest city, so the number beside it is spots too.
                                Text("\(r.row.spots) spots").scaledFont(13.5, cap: 1.8).foregroundStyle(Ember.ink2)
                            }
                            GeometryReader { g in
                                Capsule().fill(Ember.ink.opacity(0.1))
                                    .overlay(alignment: .leading) {
                                        Capsule().fill(Ember.yes)
                                            .frame(width: g.size.width * Double(r.row.spots) / Double(most))
                                            .opacity(r.row.spots > 0 ? 1 : 0)
                                    }
                            }
                            .frame(height: 4)
                        }
                        .padding(.vertical, 12)
                    }
                    .buttonStyle(.row)
                    .task { await store.loadIndex(for: r.city) }
                }
            }
            ZoomLink(value: Route.coverage) {
                HStack(spacing: 3) { Text("By country, and by kind"); Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35) }
            }
            .buttonStyle(.textLink)
        }
    }
}

/// The globe: still, muted, with your cities glowing and labelled on glass.
struct WorldGlobe: View {
    let cities: [(City, Int)]
    var body: some View {
        let pts = cities.map { $0.0.center }
        let lat = pts.isEmpty ? 15 : pts.map(\.latitude).reduce(0, +) / Double(pts.count)
        let lng = pts.isEmpty ? 100 : pts.map(\.longitude).reduce(0, +) / Double(pts.count)
        Map(initialPosition: .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng), distance: 24_000_000)),
            interactionModes: []) {
            ForEach(cities, id: \.0.id) { c, n in
                Annotation(c.name, coordinate: c.center, anchor: .center) {
                    ZStack {
                        Circle().fill(Ember.yes).frame(width: 10, height: 10).overlay(Circle().strokeBorder(.white, lineWidth: 1.5))
                        Text("\(c.name)  \(n)").scaledFont(12, .semibold, cap: 1.4).foregroundStyle(Ember.ink)
                            .padding(.horizontal, 10).frame(height: 26)
                            .glass(Capsule(), dark: true, shadow: false)
                            .fixedSize()
                            .offset(y: -24)
                    }
                }
                .annotationTitles(.hidden)
            }
        }
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll))
        .mapControlVisibility(.hidden)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Areas: a poster, then a cloud of area chips. The top area is solid, the rest glass.
struct EmberAreas: View {
    @EnvironmentObject var store: Store
    let filter: Experience?
    @State private var showAll = false
    var body: some View {
        let stamps = store.stamps.filter { filter == nil || $0.experience == filter }
        let ranked = Self.rank(stamps)
        VStack(alignment: .leading, spacing: 18) {
            Poster(kicker: filter == .coffee ? String(localized: "Cafés, by area") : filter == .bar ? String(localized: "Areas you've drunk in") : String(localized: "Areas you've explored"),
                   line: String(localized: "\(ranked.count) areas, and \(ranked.first?.stamp.area ?? "") is home."), size: 32)
            FlowLayout(spacing: 8) {
                ForEach(Array(ranked.prefix(18).enumerated()), id: \.element.stamp.id) { i, a in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, area: a.stamp.area, areaCity: a.stamp.city))) {
                        HStack(spacing: 6) {
                            Text(a.stamp.area)
                            if a.n > 1 { Text("\(a.n)").opacity(0.75) }
                        }
                        .scaledFont(14.5, .semibold, cap: 1.8)
                        .foregroundStyle(i == 0 ? .white : Ember.ink)
                        .padding(.horizontal, 14).frame(minHeight: 34)
                        .background {
                            if i == 0 { EmberFill(shape: Capsule()) }
                            else { GlassFill(shape: Capsule(), shadow: false) }
                        }
                    }
                    .buttonStyle(.pressable)
                }
            }
            if stamps.count > 6 {
                TextLink(title: String(localized: "All \(stamps.count) areas")) { showAll = true }
            }
        }
        .sheet(isPresented: $showAll) { AllAreasSheet(stamps: stamps, filter: filter) }
    }
}

extension EmberAreas {
    /// Areas by how much you've been there, most first.
    static func rank(_ stamps: [AreaStamp]) -> [(stamp: AreaStamp, n: Int)] {
        var byArea: [String: (stamp: AreaStamp, n: Int)] = [:]
        for st in stamps {
            let k = st.city + "|" + st.area
            byArea[k] = (byArea[k]?.stamp ?? st, (byArea[k]?.n ?? 0) + max(1, st.spots))
        }
        return byArea.values.sorted { $0.n != $1.n ? $0.n > $1.n : $0.stamp.area < $1.stamp.area }
    }
}

/// Personal bests: a 2×2 grid split by hairlines, no boxes.
struct EmberBests: View {
    let d: PassportData
    var body: some View {
        let cells = Array(d.bests.prefix(4))
        VStack(alignment: .leading, spacing: 14) {
            Text("Personal bests").kicker().accessibilityAddTraits(.isHeader)
            Grid(horizontalSpacing: 0, verticalSpacing: 0) {
                ForEach(0..<((cells.count + 1) / 2), id: \.self) { row in
                    if row > 0 { Hairline().gridCellColumns(2) }
                    GridRow(alignment: .firstTextBaseline) {
                        ForEach(0..<2, id: \.self) { col in
                            let i = row * 2 + col
                            if i < cells.count {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(cells[i].0).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
                                    // One size for all four, small enough for a two-word name; a longer one takes a second line.
                                    Text(cells[i].1).font(Typo.display(19)).tracking(-0.5).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.85)
                                    Text(cells[i].2).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink3).lineLimit(2)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .combine)
                                .padding(.vertical, 14).padding(.leading, col == 1 ? 14 : 0).padding(.trailing, col == 0 ? 14 : 0)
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
            Text(d.crewTitle).kicker().accessibilityAddTraits(.isHeader)
            HStack(spacing: 18) {
                Group {
                    if !d.crewTied.isEmpty { FaceStack(people: d.crewTied, size: 52) }
                    else if let f = d.crewFriend { Avatar(friend: f, size: 92) }
                    else { MyFace(size: 92) }
                }
                .frame(width: 92, height: 92)
                .padding(6)
                .overlay(Circle().strokeBorder(Ember.yes, lineWidth: 2.5))
                VStack(alignment: .leading, spacing: 2) {
                    Text(d.crewName).font(Typo.display(42)).tracking(-1.3).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(d.crewDetail).scaledFont(14.5, cap: 1.8).foregroundStyle(Ember.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            Text(d.crewFoot).scaledFont(14.5, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
