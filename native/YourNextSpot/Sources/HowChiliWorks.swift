#if !APPCLIP
import MapKit
import SwiftUI

// MARK: - How Chili works: eight cards, one idea each
//
// Behind "Take a look" on the first screen, and in Profile for good. Every card is finished when it arrives: nothing to wait
// for, nothing to fill in, and a tap, a swipe or Next moves on. The people and places are examples that live only here; none of
// it is saved, sent or looked up.
//
// Two of them can be played with: the verdict slider, which first runs through its whole range once, and the board's tabs.
// See them: -demo -onboarding -how 3 opens on the third.

struct HowChiliWorks: View {
    /// The words on the last card's button, and at the top right of every card.
    var last = String(localized: "Done")
    var leave = String(localized: "Done")
    /// The last button.
    var finish: () -> Void
    /// The words at the top right.
    var skip: () -> Void
    /// Back, from the first card.
    var close: () -> Void

    enum Page: Int, CaseIterable, Identifiable {
        case search, rate, logged, friends, board, ask, pick, passport
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .search: String(localized: "Find any place in the world.")
            case .rate: String(localized: "Rate the place with the slider.")
            case .logged: String(localized: "Save where you went, who with and what you had.")
            case .friends: String(localized: "See where your friends go.")
            case .board: String(localized: "Who's been to the most?")
            case .ask: String(localized: "Ask where to go next.")
            case .pick: String(localized: "Or let Chili pick.")
            case .passport: String(localized: "Your Passport shows everywhere you've been.")
            }
        }
        var line: String {
            switch self {
            case .search: String(localized: "Every restaurant, café and bar, in every city. Search a name, a city or a dish.")
            case .rate: String(localized: "From Never again to Obsessed. Have a go, and Chili learns what you like.")
            case .logged: String(localized: "Who came, your photos, what you had and the bill are on one page. Only how it was is needed.")
            case .friends: String(localized: "Find them by name or username. Once you're connected, their places show up here.")
            case .board: String(localized: "See which friend has been to the most new places, by month, year or all time.")
            case .ask: String(localized: "In your own words. It only names places somebody rates highly.")
            case .pick: String(localized: "Tap Find a spot on Home for one good place near you, and who's behind it.")
            case .passport: String(localized: "Every spot, visit and city, what you spent, and what kind of eater they make you.")
            }
        }
    }

    @State private var at = min(Page.allCases.count, max(1, Launch.value("-how").flatMap(Int.init) ?? 1)) - 1
    /// How far the finger has pulled the card sideways.
    @State private var pull: CGFloat = 0
    /// Where the slider is: a finger that starts on it moves the verdict, never the page.
    @State private var slider = CGRect.zero
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    @AccessibilityFocusState private var heading: Int?

    private var pages: [Page] { Page.allCases }
    private var end: Bool { at == pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            top.padding(.horizontal, Theme.margin).padding(.top, 4)
            GeometryReader { g in
                ZStack {
                    // The one you're on and its neighbours, so a map or the metal is drawn before you get to it.
                    ForEach(pages.filter { abs($0.rawValue - at) <= 1 }) { p in
                        page(p).frame(width: g.size.width, height: g.size.height)
                            .offset(x: still ? 0 : CGFloat(p.rawValue - at) * g.size.width + pull)
                            .opacity(still && p.rawValue != at ? 0 : 1)
                            .allowsHitTesting(p.rawValue == at)
                            .accessibilityHidden(p.rawValue != at)
                    }
                }
                .frame(width: g.size.width, height: g.size.height).clipped()
                .contentShape(Rectangle())
                .onTapGesture { if !end { go(at + 1) } }
                .simultaneousGesture(swipe(g.size.width))
            }
            foot.padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
        }
        .readableColumn()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Ember.bandA.ignoresSafeArea())
        // The same night in both looks, like the film before it.
        .sameInBothModes()
        .preferredColorScheme(.dark)   // and the clock and battery light, wherever it's opened from
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .sensoryFeedback(.selection, trigger: at)
        .accessibilityAction(.escape) { skip() }
    }

    // MARK: Moving

    private func go(_ to: Int) {
        guard pages.indices.contains(to), to != at else { withAnimation(Weight.settle) { pull = 0 }; return }
        withAnimation(still ? Weight.fade : Weight.settle) { at = to; pull = 0 }
        heading = to
    }

    private func swipe(_ width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 16, coordinateSpace: .global)
            .onChanged { v in
                guard !still, mine(v) else { return }
                let x = v.translation.width
                // Nothing before the first or after the last: it gives a little, and comes back.
                pull = (at == 0 && x > 0) || (end && x < 0) ? x / 4 : x
            }
            .onEnded { v in
                guard mine(v) else { return }
                let x = v.predictedEndTranslation.width
                go(x < -width * 0.35 ? at + 1 : x > width * 0.35 ? at - 1 : at)
            }
    }
    private func mine(_ v: DragGesture.Value) -> Bool {
        abs(v.translation.width) > abs(v.translation.height) && !(pages[at] == .rate && slider.contains(v.startLocation))
    }

    // MARK: The frame round every card

    private var top: some View {
        HStack(spacing: 16) {
            HStack(spacing: 4) {
                ForEach(pages) { p in Capsule().fill(Ember.cream.opacity(p.rawValue <= at ? 1 : 0.24)).frame(height: 4) }
            }
            .accessibilityElement().accessibilityLabel("\(at + 1) of \(pages.count)")
            Button(action: skip) {
                Text(leave).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.cream).lineLimit(1).fixedSize()
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("how.leave")
        }
    }

    private var foot: some View {
        HStack(spacing: 12) {
            IconCircle(icon: "chevron.left", label: String(localized: "Back"), size: 52) { at == 0 ? close() : go(at - 1) }
            Button { end ? finish() : go(at + 1) } label: {
                Text(end ? last : String(localized: "Next")).multilineTextAlignment(.center).padding(.vertical, 8).frame(maxWidth: .infinity)
            }
            .buttonStyle(CreamButtonStyle(height: 52))
            .accessibilityIdentifier("how.next")
        }
    }

    @ViewBuilder private func page(_ p: Page) -> some View {
        let words = VStack(alignment: .leading, spacing: 8) {
            Text(p.title).typo(.title).foregroundStyle(Ember.cream)
                .accessibilityAddTraits(.isHeader).accessibilityFocused($heading, equals: p.rawValue)
                .accessibilityIdentifier("how.title")
            Text(p.line).font(Typo.body).foregroundStyle(Ember.cream.opacity(0.78))
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.margin)
        // Large words need the room: then the picture is under them, a scroll away.
        if type.isAccessibilitySize {
            ScrollView {
                VStack(spacing: 20) { words; picture(p).frame(height: 440) }.frame(maxWidth: .infinity).padding(.top, 8).padding(.bottom, 12)
            }
            .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize)
        } else {
            VStack(spacing: 20) { words; picture(p).frame(maxHeight: 620) }.padding(.top, 8)
        }
    }

    private func picture(_ p: Page) -> some View {
        GeometryReader { g in
            Group {
                switch p {
                case .search: HowSearch(size: g.size)
                case .rate: HowRate(size: g.size, on: at == p.rawValue, frame: $slider)
                case .logged: HowLogged(size: g.size)
                case .friends: HowFriends(size: g.size)
                case .board: HowBoard(size: g.size)
                case .ask: HowAsk(size: g.size, on: at == p.rawValue)
                case .pick: HowPick(size: g.size)
                case .passport: HowPassport(size: g.size)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .background(p == .logged ? Ember.yes : Ember.night)
            .clipShape(Corner.shape(Corner.hero))
            .overlay(Corner.shape(Corner.hero).strokeBorder(Ember.line, lineWidth: 1).allowsHitTesting(false))
        }
        .padding(.horizontal, Theme.margin)
        // A picture of a screen: its own words stay a picture's size.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

// MARK: - The people and places in the pictures

private enum HowSample {
    static let priya = Friend(id: "how-priya", name: "Priya"), arjun = Friend(id: "how-arjun", name: "Arjun"), mei = Friend(id: "how-mei", name: "Mei")

    static func place(_ name: String, _ e: Experience, _ cuisine: String, in area: String = "", _ city: String) -> Place {
        Place(id: "how-" + name, name: name, experience: e, cuisine: cuisine, area: area.isEmpty ? locCity(city) : area, lat: 1.3043, lng: 103.8100, city: city)
    }
    static let jigger = place("Jigger & Pony", .bar, "Cocktail bar", in: "Tanjong Pagar", "Singapore")
    static let candlenut = place("Candlenut", .restaurant, "Peranakan", in: "Dempsey", "Singapore")
    static let atlas = place("Atlas", .bar, "Cocktail bar", in: "Bugis", "Singapore")
    static let benfiddich = place("Bar Benfiddich", .bar, "Cocktail bar", "Tokyo")
    static let belles = place("Ten Belles", .coffee, "", "Paris")
}

/// A place's picture: its kind's colour and mark.
private struct HowTile: View {
    let kind: Experience
    var side: CGFloat = 48
    var body: some View {
        KindLight(kind: kind)
            .overlay { ExperienceIcon(experience: kind, color: .white).frame(width: side * 0.42, height: side * 0.42) }
            .frame(width: side, height: side).clipShape(Corner.shape(Corner.small))
            .accessibilityHidden(true)
    }
}

/// Faces side by side, the second over the edge of the first.
private struct HowFaces: View {
    let friends: [Friend]
    let ground: Color
    var body: some View {
        HStack(spacing: -8) {   // design-ok: faces overlap
            ForEach(friends) { f in Avatar(friend: f, size: 32).overlay(Circle().inset(by: -1).stroke(ground, lineWidth: 2)) }
        }
    }
}

/// The app's own tabs, with the one this lives on lit: where to find it later.
private struct HowTabs: View {
    let on: String
    private var tabs: [(String, String, String)] {
        [("home", "map", String(localized: "Home")), ("ask", "sparkle", String(localized: "Ask")), ("trips", "suitcase", String(localized: "Trips")),
         ("friends", "person.2", String(localized: "Friends")), ("passport", "globe.europe.africa", String(localized: "Passport"))]
    }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(tabs, id: \.0) { id, icon, name in
                VStack(spacing: 4) {
                    Image(systemName: icon).symbolVariant(.fill).font(.system(size: 17, weight: .medium)).frame(height: 20)
                    Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                .foregroundStyle(id == on ? Ember.link : Ember.ink2)
                .frame(maxWidth: .infinity).frame(height: 52)
                .background { if id == on { Capsule().fill(Ember.wash) } }
            }
        }
        .padding(4)
        .background(Ember.nightCard, in: Capsule())
        .overlay(Capsule().strokeBorder(Ember.line, lineWidth: 1))
        .padding(.horizontal, 12).padding(.bottom, 12)
        .accessibilityHidden(true)
    }
    /// With its room above.
    static let height: CGFloat = 84
    /// Whether a picture this tall has room for them.
    static func fit(_ size: CGSize) -> Bool { size.height > 470 }
}

// MARK: - 1. Search

private struct HowSearch: View {
    let size: CGSize
    private static let row: CGFloat = 68, field: CGFloat = 76
    var body: some View {
        // As many finds as leave the world room to be seen: large words on a small phone leave it one, or none.
        let least = size.height >= 348 ? 2 : size.height >= 280 ? 1 : 0
        let rows = min(4, max(least, Int((size.height - Self.field - 168) / Self.row)))
        let list = Self.field + CGFloat(rows) * Self.row
        let world = max(0, size.height - list)
        ZStack(alignment: .bottom) {
            // Its foot goes under the search bar.
            CityGlobe(t: FilmBeat.rest, landed: .zero, corner: .zero, top: 12 + (world + 90) * 0.05, wordsTop: world + 90, day: false)
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    Image(systemName: "magnifyingglass").scaledFont(17, .medium, cap: 1.35)
                    Text("A spot, a city or a dish").font(.system(.body)).lineLimit(1).minimumScaleFactor(0.8)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Ember.ink2)
                .padding(.horizontal, 16).frame(height: 52)
                .background(Ember.nightCard, in: Corner.shape(Corner.tile))
                .overlay(Corner.shape(Corner.tile).strokeBorder(Ember.line, lineWidth: 1))
                .padding(.top, 12).frame(height: Self.field, alignment: .top)
                ForEach(finds.prefix(rows)) { p in
                    HStack(spacing: 12) {
                        HowTile(kind: p.experience)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                            Text(p.kindLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        }
                        .lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .frame(height: Self.row, alignment: .top)
                }
            }
            .padding(.horizontal, 16)
            .frame(height: list, alignment: .top)
            .background(Ember.night)
        }
        .accessibilityElement(children: .combine)
    }
    private var finds: [Place] {
        [HowSample.place("Jigger & Pony", .bar, "Cocktail bar", "Singapore"), HowSample.place("Café de Flore", .coffee, "", "Paris"),
         HowSample.place("Bird Land", .restaurant, "Yakitori", "Tokyo"), HowSample.place("Orfali Bros Bistro", .restaurant, "", "Dubai")]
    }
}

// MARK: - 2. The verdict

private struct HowRate: View {
    let size: CGSize
    /// This card is the one in front.
    let on: Bool
    @Binding var frame: CGRect
    @State private var rating: Rating? = .never
    /// It has shown its range, or a finger got there first.
    @State private var done = false
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.accessibilityVoiceOverEnabled) private var spoken

    /// Large words leave a short card: the place gives way, so it keeps clear of the edge.
    private var tight: Bool { size.height < 352 }

    var body: some View {
        VStack(alignment: .leading, spacing: tight ? 8 : 20) {
            HStack(spacing: 12) {
                HowTile(kind: .bar, side: tight ? 44 : 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: HowSample.jigger.name).typo(.section).foregroundStyle(Ember.ink)
                    Text(HowSample.jigger.kindLine).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 4)
            .accessibilityElement(children: .combine)
            RatingSlider(rating: $rating, onTouch: { done = true })
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        }
        .padding(.horizontal, 12)
        .task(id: on) { if on { await sweep() } }
    }

    /// Never again to Obsessed, once: the card's colour is the answer, so all five are seen.
    private func sweep() async {
        guard !done else { return }
        if still || spoken { rating = .obsessed; done = true; return }
        rating = .never
        try? await Task.sleep(for: .milliseconds(650))
        for r in Rating.allCases.dropFirst() {
            guard !Task.isCancelled, !done else { return }
            withAnimation(.easeInOut(duration: 0.35)) { rating = r }
            try? await Task.sleep(for: .milliseconds(680))
        }
        if !Task.isCancelled { done = true }
    }
}

// MARK: - 3. A night, logged

private struct HowLogged: View {
    let size: CGSize
    /// A short phone: the verdict goes on the photo, or there'd be no photo to see.
    private var short: Bool { size.height < 430 }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Label("Logged, tonight", systemImage: "checkmark").font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.cream.opacity(0.86))
                Text("Drinks are logged").typo(.title).foregroundStyle(Ember.cream).lineLimit(1).minimumScaleFactor(0.7)
            }
            .padding(.horizontal, 8)
            card
        }
        .padding(12).padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            // The photo takes whatever room the lines under it leave.
            Color.clear
                .overlay { Image("Photo-old-fashioned").resizable().scaledToFill() }
                .overlay { LinearGradient(colors: [.clear, .black.opacity(0.66)], startPoint: .center, endPoint: .bottom) }
                .clipShape(Corner.shape(Corner.tile))
                .overlay(alignment: .topLeading) {
                    Label("Your photo", systemImage: "camera.fill").font(.system(.footnote, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 12).frame(height: 32).background(.black.opacity(0.5), in: Capsule()).padding(12)
                }
                .overlay(alignment: .topTrailing) { if short { RatingMark(rating: .obsessed, size: 32).padding(12) } }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: HowSample.jigger.name).typo(.section)
                        Text(HowSample.jigger.kindLine).font(.system(.subheadline))
                    }
                    .lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(.white).padding(12)
                }
            VStack(spacing: 0) {
                if !short {
                    HStack(spacing: 12) {
                        RatingMark(rating: .obsessed, size: 28)
                        Text(Rating.obsessed.word).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Spacer(minLength: 0)
                    }
                    .frame(height: 52)
                    Hairline()
                }
                line(String(localized: "With")) {
                    HowFaces(friends: [HowSample.priya, HowSample.mei], ground: Ember.paper)
                    Text(ListFormatter.localizedString(byJoining: ["Priya", "Mei"])).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                }
                Hairline()
                line(String(localized: "You paid")) {
                    Text(verbatim: "$64").typo(.group).monospacedDigit().foregroundStyle(Ember.ink)
                }
            }
            .padding(.horizontal, 12)
        }
        .padding(8)
        .background(Ember.paper, in: Corner.shape(Corner.card))
        // Cream in both looks, like the finished card in the app.
        .environment(\.colorScheme, .light)
    }

    private func line<V: View>(_ name: String, @ViewBuilder _ value: () -> V) -> some View {
        HStack(spacing: 8) {
            Text(name).font(.system(.body)).foregroundStyle(Ember.ink2)
            Spacer(minLength: 8)
            value()
        }
        .lineLimit(1).minimumScaleFactor(0.8).frame(height: 52)
    }
}

// MARK: - 4. Friends' places

private struct HowFriends: View {
    let size: CGSize
    private struct Row: Identifiable { let friend: Friend, place: Place, rating: Rating, days: Int; var id: String { place.id } }
    private var rows: [Row] {
        [Row(friend: HowSample.arjun, place: HowSample.benfiddich, rating: .obsessed, days: 0), Row(friend: HowSample.priya, place: HowSample.belles, rating: .solid, days: 1),
         Row(friend: HowSample.mei, place: HowSample.candlenut, rating: .obsessed, days: 3), Row(friend: HowSample.priya, place: HowSample.place("3 Fils", .restaurant, "", "Dubai"), rating: .goBack, days: 4)]
    }
    var body: some View {
        let tabs = HowTabs.fit(size)
        let room = size.height - 72 - (tabs ? HowTabs.height : 12)
        VStack(alignment: .leading, spacing: 0) {
            Text("From your friends").typo(.title).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7)
                .padding(.horizontal, 4).frame(height: 72)
            ForEach(Array(rows.prefix(max(2, Int(room / 88))).enumerated()), id: \.element.id) { i, r in row(r, saved: i == 0) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .overlay(alignment: .bottom) { if tabs { HowTabs(on: "friends") } }
        .accessibilityElement(children: .combine)
    }

    private func row(_ r: Row, saved: Bool) -> some View {
        HStack(spacing: 12) {
            HowTile(kind: r.place.experience, side: 52)
                .overlay(alignment: .bottomTrailing) { Avatar(friend: r.friend, size: 24).overlay(Circle().inset(by: -1).stroke(Ember.night, lineWidth: 2)).offset(x: 4, y: 4) }
            VStack(alignment: .leading, spacing: 4) {
                Text(r.place.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                HStack(spacing: 4) { RatingMark(rating: r.rating, size: 15); Text(r.rating.word).font(.system(.subheadline)).foregroundStyle(Ember.ink) }
                Text(verbatim: "\(r.friend.name), \(FriendListRow.ago(Calendar.current.date(byAdding: .day, value: -r.days, to: .now) ?? .now))").font(.system(.footnote)).foregroundStyle(Ember.ink2)
            }
            .lineLimit(1).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            Text(saved ? String(localized: "On your Hit list") : String(localized: "Add to Hit list")).font(.system(.subheadline, weight: .semibold))
                .foregroundStyle(saved ? Ember.emberLo : Ember.ink).lineLimit(1).fixedSize()
                .padding(.horizontal, 12).frame(height: 40)
                .background(saved ? Ember.cream : Ember.wash, in: Capsule())
        }
        .frame(height: 88)
        .overlay(alignment: .bottom) { Hairline() }
    }
}

// MARK: - 5. The board

private struct HowBoard: View {
    let size: CGSize
    @State private var period = BoardPeriod.month
    private struct Row: Identifiable { let friend: Friend, me: Bool, count: Int, place: Place, days: Int; var id: String { friend.id } }

    private var rows: [Row] {
        let counts: [BoardPeriod: [Int]] = [.month: [4, 3, 2, 1], .year: [12, 31, 9, 18], .all: [30, 64, 22, 40]]
        let c = counts[period] ?? [4, 3, 2, 1]
        return [Row(friend: Friend(id: "how-you", name: String(localized: "You")), me: true, count: c[0], place: HowSample.jigger, days: 0),
                Row(friend: HowSample.priya, me: false, count: c[1], place: HowSample.belles, days: 1),
                Row(friend: HowSample.arjun, me: false, count: c[2], place: HowSample.benfiddich, days: 0),
                Row(friend: HowSample.mei, me: false, count: c[3], place: HowSample.candlenut, days: 3)].sorted { $0.count > $1.count }
    }

    var body: some View {
        let tabs = size.height > 500, titled = size.height > 440
        let taken: CGFloat = (titled ? 108 : 56) + (tabs ? HowTabs.height : 0)
        let room = max(3, Int((size.height - taken) / 76))
        VStack(alignment: .leading, spacing: 0) {
            if titled {
                Text("Friends").typo(.title).foregroundStyle(Ember.ink).frame(height: 60, alignment: .bottom).accessibilityHidden(true)
            }
            LineTabs(options: BoardPeriod.allCases.map { ($0, $0.short) }, selection: $period) {
                Text(BoardMetric.newSpots.label).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1).fixedSize()
            }
            .padding(.top, titled ? 0 : 8)
            // A short phone has room for three: you're always one of them.
            ForEach(Array(rows.prefix(room).enumerated()), id: \.element.id) { i, r in
                FriendRankRow(rank: i + 1, count: r.count, name: r.friend.name,
                              line: "\(r.place.name), \(FriendListRow.ago(Calendar.current.date(byAdding: .day, value: -r.days, to: .now) ?? .now))", top: r.me || i == 0) {
                    Avatar(friend: r.friend, size: 48)
                }
                .lineBelow(i < rows.count - 1)
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .frame(height: size.height, alignment: .top)
        .overlay(alignment: .bottom) { if tabs { HowTabs(on: "friends") } }
    }
}

// MARK: - 6. Ask

private struct HowAsk: View {
    let size: CGSize
    let on: Bool
    var body: some View {
        let tabs = HowTabs.fit(size), foot: CGFloat = 148 + (tabs ? HowTabs.height : 0), head: CGFloat = 60
        let room = max(0, size.height - foot - head)
        // The app's own metal, in its own proportions. It turns into the glass as the card arrives.
        let w = min(size.width, room * 1.5), whole = CGSize(width: size.width, height: size.width * CGFloat(AskMotion.height / AskMotion.width))
        ZStack(alignment: .topLeading) {
            AskShapeView.ground
            AskShapeView(pose: on ? .holding(.coupe) : .resting, spoken: "Ready for a question")
                .frame(width: whole.width, height: whole.height)
                .scaleEffect(min(1, max(0.4, w / size.width)))
                .position(x: size.width / 2, y: head + room / 2)
                .allowsHitTesting(false).accessibilityHidden(true)
            // Words never lie on the metal's floor.
            LinearGradient(stops: [.init(color: AskShapeView.ground.opacity(0), location: 0), .init(color: AskShapeView.ground, location: 0.2)], startPoint: .top, endPoint: .bottom)
                .frame(height: foot + 24).frame(maxHeight: .infinity, alignment: .bottom).allowsHitTesting(false)
            Text("“A proper martini in Singapore”").font(.system(.body)).foregroundStyle(Ember.ink).lineLimit(2)
                .padding(.horizontal, 20).padding(.top, 20)
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: HowSample.atlas.name).typo(.title).foregroundStyle(Ember.ink)
                Text(HowSample.atlas.kindLine).font(.system(.body)).foregroundStyle(Ember.ink2)
                HStack(spacing: 8) {
                    Avatar(friend: HowSample.priya, size: 32)
                    Text("Priya had the martini and loved it").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.87)
                }
                .padding(.top, 8)
            }
            .padding(.horizontal, 20)
            .frame(height: foot - (tabs ? HowTabs.height : 0) - 12, alignment: .top)
            .padding(.bottom, tabs ? HowTabs.height : 12)
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .overlay(alignment: .bottom) { if tabs { HowTabs(on: "ask") } }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - 7. Recommend

private struct HowPick: View {
    let size: CGSize
    var body: some View {
        let tabs = HowTabs.fit(size), p = HowSample.candlenut
        VStack(alignment: .leading, spacing: 0) {
            Map(initialPosition: .region(.init(center: p.coordinate, latitudinalMeters: 1100, longitudinalMeters: 1100))) {
                Annotation(p.name, coordinate: p.coordinate, anchor: .bottom) { StandingPin(face: .been(p.experience), size: 40) }
            }
            .mapStyle(.standard(pointsOfInterest: .excludingAll))
            .mapControlVisibility(.hidden)
            .allowsHitTesting(false).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text("Best match").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.link)
                Text(verbatim: p.name).typo(.title).foregroundStyle(Ember.ink)
                Text(p.kindLine).font(.system(.body)).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 8) {
                    HowFaces(friends: [HowSample.mei, HowSample.arjun], ground: Ember.night)
                    Text("Mei and Arjun, obsessed").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.87)
                }
                .padding(.top, 8)
                HStack(spacing: 8) {
                    pill(String(localized: "Save"), .white, Ember.yes)
                    pill(String(localized: "Directions"), Ember.ink, Ember.wash)
                }
                .padding(.top, 12)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, tabs ? HowTabs.height + 4 : 20)   // design-ok: over the tabs
        }
        .overlay(alignment: .bottom) { if tabs { HowTabs(on: "home") } }
        .accessibilityElement(children: .combine)
    }
    private func pill(_ t: String, _ ink: Color, _ fill: Color) -> some View {
        Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: 44).background(fill, in: Capsule())
    }
}

// MARK: - 8. Passport

private struct HowPassport: View {
    let size: CGSize
    var body: some View {
        let tabs = HowTabs.fit(size)
        let type = ArchetypeStore.Archetype(key: "explorer", title: CardFinish.types["explorer"]?.title ?? "", line: "", mix: nil, facts: nil, card: nil)
        let foot: CGFloat = 116 + (tabs ? HowTabs.height : 0)
        let tall = max(120, size.height - foot - 40), w = min(tall * MetalCard.ratio, size.width - 80, 300)
        VStack(spacing: 0) {
            MetalCard(a: type, name: "", spots: 12, wearing: "explorer", solid: false)
                .frame(width: w, height: w / MetalCard.ratio)
                .dynamicTypeSize(.large)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.top, 8)
            VStack(alignment: .leading, spacing: 12) {
                Text("Rarely the same place twice, always somewhere new.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .lineLimit(2).minimumScaleFactor(0.87).fixedSize(horizontal: false, vertical: true)
                HStack(alignment: .top, spacing: 12) {
                    fact(14, String(localized: "\(14) visits"))
                    fact(4, String(localized: "\(4) cities"))
                    fact(9, String(localized: "\(9) areas"))
                }
            }
            .padding(.horizontal, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: foot - (tabs ? HowTabs.height : 0), alignment: .top)
            .padding(.bottom, tabs ? HowTabs.height : 0)
        }
        .overlay(alignment: .bottom) { if tabs { HowTabs(on: "passport") } }
        .accessibilityElement(children: .combine)
    }
    /// The number, and its word under it out of the whole "14 visits", so the two always agree.
    private func fact(_ n: Int, _ counted: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: "\(n)").typo(.section).foregroundStyle(Ember.ink)
            Text(counted.trimmingCharacters(in: CharacterSet.letters.inverted)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1).minimumScaleFactor(0.87)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
