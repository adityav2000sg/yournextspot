import SwiftUI
import MapKit
import PassKit

// MARK: - Passport, in Ember (docs/ember/EMBER.md, screen 05)
// No title over a card. The metal card is the hero; the numbers sit on the page in big type; every section is
// its own shape (a wine band, capsule bars, orbs, menu rows, a globe, a chip cloud, a 2×2 grid, a ring).

/// The eating type as a card: its finish, the Chili C drawn as a twist of light in the type's colour (the same art
/// as the Wallet card, bundled so it shows offline and in shared images). A type without art gets the metal plate:
/// the card colour with grain, an edge light, a sheen and the chili mark pressed in. No map on it. Tapping it opens
/// the eating type screen.
struct MetalCard: View {
    let a: Archetype
    var name: String
    var number: String
    /// The finish picker's preview: this finish, whatever the card is really wearing.
    var wearing: String? = nil
    /// How much of its glow it throws on the page: the first open brings it up from nothing.
    var glow: Double = 1
    @ObservedObject private var pro = Pro.shared
    /// The invite ladder: the Founding stamp (one friend brought) and the Scoville finish (ten, when picked).
    @ObservedObject private var session = Session.shared
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    var body: some View {
        let worn = wearing ?? CardWear.worn(finishKey, own: a.key)
        let f = CardWear.finish(worn, own: a.key, card: a.card)
        let shape = RoundedRectangle(cornerRadius: Corner.card, style: .continuous)
        ZStack(alignment: .topLeading) {
            if worn != "scoville", let art = UIImage(named: "Card-\(worn)") {
                f.base
                Image(uiImage: art).resizable().scaledToFill().accessibilityHidden(true)
            } else {
                plate(f)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("chili").font(Typo.fixedDisplay(24)).tracking(-0.8).foregroundStyle(f.ink)
                    Spacer()
                    Text(number).font(.system(size: 12.5, weight: .semibold).monospacedDigit()).foregroundStyle(f.sub)
                }
                Spacer(minLength: 20)
                Text(a.title).font(Typo.display(27)).tracking(-0.8).foregroundStyle(f.ink).lineLimit(2).minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 190, alignment: .leading)   // stays left of the C
                if !name.isEmpty || InviteLadder.hasFounding {
                    HStack(spacing: 10) {
                        if !name.isEmpty { Text(name).font(.system(size: 14, weight: .medium)).foregroundStyle(f.sub) }
                        if InviteLadder.hasFounding { FoundingStamp(ink: f.sub) }
                    }
                    .padding(.top, 4)
                }
            }
            .padding(20)
        }
        .aspectRatio(1.586, contentMode: .fit)
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
        .shadow(color: f.sub.opacity(0.35 * glow), radius: 30, y: 16)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(InviteLadder.hasFounding ? "Your eating type: \(a.title), Founding stamp" : "Your eating type: \(a.title)")
    }

    /// The plate for a type with no art: colour, edge light, sheen, grain and the pressed mark.
    @ViewBuilder private func plate(_ f: CardFinish) -> some View {
        ZStack(alignment: .topLeading) {
            f.base
            // A warm edge light at the top right, and a soft diagonal sheen.
            RadialGradient(colors: [f.top.opacity(0.9), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
            LinearGradient(stops: [.init(color: .clear, location: 0.25), .init(color: .white.opacity(0.10), location: 0.45),
                                   .init(color: .clear, location: 0.62)], startPoint: .topLeading, endPoint: .bottomTrailing)
            Grain().opacity(0.16).blendMode(.overlay)
            // The chili mark, pressed in: large and cropped at the right edge.
            Image("ChiliGlyph").renderingMode(.template).resizable().scaledToFit()
                .frame(height: 230)
                .foregroundStyle(f.ink.opacity(0.07))
                .shadow(color: Ember.shadow.opacity(0.35), radius: 0, x: -1, y: 1)
                .offset(x: 190, y: -10)
                .accessibilityHidden(true)
        }
    }
}

/// Fine film grain, drawn once.
private struct Grain: View {
    private static let image: UIImage = {
        let size = CGSize(width: 160, height: 160)
        return UIGraphicsImageRenderer(size: size).image { ctx in
            var rng = SystemRandomNumberGenerator()
            for _ in 0..<5200 {
                let x = CGFloat.random(in: 0..<size.width, using: &rng), y = CGFloat.random(in: 0..<size.height, using: &rng)
                UIColor(white: CGFloat.random(in: 0...1, using: &rng), alpha: 1).setFill()
                ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
            }
        }
    }()
    var body: some View { Image(uiImage: Self.image).resizable(resizingMode: .tile) }
}

/// A giant hot spot count, "spots, and a lot of opinions.", then visits, cities and areas split by hairlines.
struct EmberHeroNumbers: View {
    let filter: Experience?
    let d: PassportData
    private var number: some View {
        CountUp(value: d.spots, step: .poster).foregroundStyle(Ember.ember).lineLimit(1).fixedSize()
    }
    private var opinions: some View {
        Text(d.spots == 1 ? "spot,\nand an\nopinion." : "spots,\nand a lot\nof opinions.").typo(.section).foregroundStyle(Ember.ink)
    }
    var body: some View {
        ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter))) {
            VStack(alignment: .leading, spacing: 16) {
                // Side by side while the number is short; a long one stands on its own line. Never shrunk.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 16) { number; opinions.fixedSize() }
                    VStack(alignment: .leading, spacing: 8) { number; opinions }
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
            Text("\(n)").typo(.title).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText())
            Text(label).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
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
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(ready ? "December only" : "\(WrappedData.daysToGo) days to go")
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                    Text(WrappedData.title(year)).typo(.title).foregroundStyle(.white)
                    Text(ready ? "Your year, ranked and roasted." : "Served 1 December. Every spot you log until then counts.")
                        .scaledFont(15, cap: 1.8).foregroundStyle(.white.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if ready {
                    // On an ember band the button is the cream one, like Surprise me's icon: hot glyph, white glow.
                    Image(systemName: "play.fill").scaledFont(20, .bold, cap: 1.35).foregroundStyle(Ember.ember)
                        .offset(x: 2)
                        .frame(width: 58, height: 58)
                        .background(Circle().fill(.white))
                }
            }
            .padding(.horizontal, Theme.margin).padding(.vertical, 32)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .trailing) {
                Text(String(year)).font(Typo.fixedDisplay(150)).foregroundStyle(.white.opacity(0.12))   // design-ok: a drawing, fixed size
                    .fixedSize().offset(x: 60).accessibilityHidden(true)
            }
            .background {
                Rectangle().fill(Ember.emberLo)
            }
            .clipped()
            .sameInBothModes()
        }
        .buttonStyle(.pressable)
        .disabled(!ready)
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
        let word = Text(top.word.lowercased())
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Critic type").kicker()
                (top == .obsessed ? Text("You're an \(word) kind of person.") : Text("You're a \(word) kind of person."))
                    .typo(.title).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            HStack(alignment: .bottom, spacing: 12) {
                ForEach(Rating.allCases) { r in
                    let c = d.critic[r.rawValue - 1]
                    VStack(spacing: 8) {
                        Text("\(c)").typo(.group).foregroundStyle(r == top ? Ember.ink : Ember.ink2).monospacedDigit()
                        VerdictBar(rating: r).opacity(c == 0 ? 0.4 : 1)
                            .frame(height: grown ? CGFloat(c) / CGFloat(maxC) * 110 + 14 : 14)
                            .animation(Weight.settle.delay(0.15 + Double(r.rawValue) * 0.06), value: grown)
                        Text(r.short).scaledFont(13, r == top ? .semibold : .regular, cap: 1.3)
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
                Text(d.criticLine).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                ZoomLink(value: Route.verdicts(filter)) {
                    HStack(spacing: 4) { Text("Verdicts"); Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35) }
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
        VStack(alignment: .leading, spacing: 16) {
            Poster(kicker: d.hungerTitle, line: d.hungerMoment.prefix(1).uppercased() + d.hungerMoment.dropFirst() + ".")
            HStack(alignment: .center, spacing: 0) {
                ForEach(Array(order.enumerated()), id: \.element) { n, i in
                    let share = Double(d.days[i]) / Double(maxD)
                    VStack(spacing: 12) {
                        orb(share: share, peak: i == peak, empty: d.days[i] == 0)
                            .frame(width: 8 + 34 * (lit ? share : 0), height: 8 + 34 * (lit ? share : 0))
                            .frame(height: 46)
                            .animation(Weight.settle.delay(Double(n) * 0.05), value: lit)
                        Text(label(i)).scaledFont(13, i == peak ? .semibold : .regular, cap: 1.3)
                            .foregroundStyle(i == peak ? Ember.link : Ember.ink2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Visits by day")
            .accessibilityValue(order.map { "\(Calendar.current.standaloneWeekdaySymbols[($0 + 1) % 7]), \(d.days[$0])" }.joined(separator: "; "))
            if total > 0 {
                Text("\(String(d.days[peak])) of your \(total) visits landed on a \(dayName).")
                    .scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2)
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
                    HStack(alignment: .center, spacing: 16) {
                        Text(label(g.kind)).scaledFont(13, cap: 1.3).foregroundStyle(Ember.ink2).frame(width: 46, alignment: .leading)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(x.name).typo(.title).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
                            if !x.topPlace.isEmpty {
                                Text(x.places > 1 ? "Mostly at \(x.topPlace)" : "At \(x.topPlace)").scaledFont(13, cap: 1.5).foregroundStyle(Ember.ink2).lineLimit(3)
                            }
                        }
                        Spacer(minLength: 8)
                        Text("\(x.count)×").typo(.group).foregroundStyle(Ember.link).monospacedDigit()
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
        VStack(alignment: .leading, spacing: 16) {
            Poster(kicker: String(localized: "Your world"),
                   line: [String(localized: "\(rows.count) cities"), countries > 1 ? String(localized: "\(countries) countries") : nil].compactMap { $0 }.joined(separator: ", ") + ".")
            WorldGlobe(cities: rows.filter { !$0.city.id.isEmpty }.map { ($0.city, $0.row.spots) })
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: Corner.hero, style: .continuous))
            VStack(spacing: 0) {
                ForEach(rows, id: \.row.id) { r in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, city: r.row.id))) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .firstTextBaseline) {
                                Text([r.city.flag, r.city.name].filter { !$0.isEmpty }.joined(separator: " ")).typo(.section).foregroundStyle(Ember.ink)
                                Spacer()
                                // The bar is spots against your busiest city, so the number beside it is spots too.
                                Text("\(r.row.spots) spots").scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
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
                HStack(spacing: 4) { Text("By country, and by kind"); Image(systemName: "chevron.right").scaledFont(11, .bold, cap: 1.35) }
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
                        Text("\(c.name)  \(n)").scaledFont(13, .semibold, cap: 1.4).foregroundStyle(Ember.ink)
                            .padding(.horizontal, 12).frame(height: 26)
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
        VStack(alignment: .leading, spacing: 16) {
            Poster(kicker: filter == .coffee ? String(localized: "Cafés, by area") : filter == .bar ? String(localized: "Areas you've drunk in") : String(localized: "Areas you've explored"),
                   line: String(localized: "\(ranked.count) areas, and \(ranked.first?.stamp.area ?? "") is home."))
            FlowLayout(spacing: 8) {
                ForEach(Array(ranked.prefix(18).enumerated()), id: \.element.stamp.id) { i, a in
                    ZoomLink(value: Route.spotsIn(SpotsScope(kind: filter, area: a.stamp.area, areaCity: a.stamp.city))) {
                        HStack(spacing: 8) {
                            Text(a.stamp.area)
                            if a.n > 1 { Text("\(a.n)").opacity(0.75) }
                        }
                        .scaledFont(15, .semibold, cap: 1.8)
                        .foregroundStyle(i == 0 ? .white : Ember.ink)
                        .padding(.horizontal, 16).frame(minHeight: 34)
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
        VStack(alignment: .leading, spacing: 16) {
            Text("Personal bests").kicker().accessibilityAddTraits(.isHeader)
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
                                    Text(cells[i].1).typo(.group).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.85)
                                    Text(cells[i].2).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2).lineLimit(2)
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
            Text(d.crewTitle).kicker().accessibilityAddTraits(.isHeader)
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
                    Text(d.crewName).typo(.large).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(d.crewDetail).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2)
                }
            }
            .accessibilityElement(children: .combine)
            Text(d.crewFoot).scaledFont(15, cap: 1.8).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }
}
