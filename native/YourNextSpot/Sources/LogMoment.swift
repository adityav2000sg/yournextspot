import SwiftUI

// MARK: - The moment (after saving)

/// After you save: the visit, finished. Your picture in the shape you took it, and everything under it on your verdict's own
/// colour, the one the slider filled with a moment ago. What you share is this same card (ShareCardView).
struct MomentView: View {
    let visit: Visit
    var result: LogResult
    /// Photos still on their way in from the library when it was logged.
    var coming = 0
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.requestReview) private var requestReview
    @State private var stage = Stage.start
    @State private var sharing = false
    /// Whether this card ends with the screen that offers to ask by itself next time (LeaveAsk), decided once as it opens.
    @State private var leaveAsk: Bool?
    @State private var asking = false
    /// How many best lists name it, known before this opened, and their page.
    @State private var guides: Int?
    @State private var toCritics = false
    /// The card's dip as the verdict lands, and the one wave of light it sends out.
    @State private var dip: CGFloat = 0
    @State private var wave: CGFloat = 0
    @State private var waving = false
    @State private var badgeAt = CGPoint.zero
    @State private var fire = false
    @State private var rows = 0
    /// The photo that leads: the one you left showing.
    @State private var cover: String?
    /// The spot's own photo, when you took none and it came before the card did.
    @State private var venue: UIImage?
    /// What's in each photo, cut out, by its file. The spot's own photo is under "".
    @State private var cuts: [String: FoodCut] = [:]
    /// What there is to lay out in, each part measured apart from the picture, so its height never feeds back into them.
    @State private var words: CGFloat = 0
    @State private var extra: CGFloat = 0
    @State private var foot: CGFloat = 0
    /// Scrolled until words would run under the clock.
    @State private var past = false

    /// Three lines or more under the numbers: there's no room to spare above the buttons.
    private var full: Bool { entries.count >= 3 }
    private var ink: Color { visit.rating.onGround }

    private enum Stage: Int, Comparable {
        case start, card, badge, words, numbers, done
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    private var place: Place { visit.place }
    private var low: Bool { VibeWords.low(visit.rating) }
    /// The visit's photos, and those that came in after it was logged.
    private var files: [String] {
        let known = visit.photoFiles
        return known + (store.visits.first { $0.id == visit.id }?.photoFiles ?? []).filter { !known.contains($0) }
    }
    private var shown: Visit {
        var v = visit
        v.photoFiles = files
        if let cover, let i = v.photoFiles.firstIndex(of: cover), i > 0 { v.photoFiles.remove(at: i); v.photoFiles.insert(cover, at: 0) }
        return v
    }

    var body: some View {
        GeometryReader { g in
            page(CGSize(width: g.size.width, height: g.size.height + g.safeAreaInsets.top), clock: g.safeAreaInsets.top)
        }
        .foregroundStyle(ink)
        .background { light }
        .overlay { if fire { GeometryReader { g in let o = g.frame(in: .global).origin; VerdictBurst(from: CGPoint(x: badgeAt.x - o.x, y: badgeAt.y - o.y)) }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) } }
        // The clock is light over a photo and over the deep colours, dark on straw and honey.
        .preferredColorScheme(visit.rating.pale && (!underClock || past) ? .light : .dark)
        // Undo waits while this is up. The share page covers it without closing it.
        .onAppear { store.holdUndo(); if leaveAsk == nil { leaveAsk = LeaveAsk.due } }
        .onDisappear { if !sharing { store.releaseUndo() } }
        .fullScreenCover(isPresented: $sharing) { ShareComposer(content: posterContent).chosenAppearance() }
        // Answered either way, it's Done: the question, this card and the form go together.
        .fullScreenCover(isPresented: $asking) { LeaveAskView(onClose: onDone).chosenAppearance() }
        #if !APPCLIP
        .sheet(isPresented: $toCritics) {
            NavigationStack {
                CriticsView(visit: visit).appDestinations()
                    .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { toCritics = false } } }
            }
            .plainPushes().chosenAppearance()
        }
        #endif
        .task { await play() }
    }

    // MARK: The page

    private func page(_ size: CGSize, clock: CGFloat) -> some View {
        let height = pictureHeight(size, clock: clock)
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                picture(CGSize(width: size.width, height: height), clock: clock)
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .center, spacing: 16) { said; badge.zIndex(-1) }
                        numbers.padding(.top, 20).opacity(stage >= .numbers ? 1 : 0)
                    }
                    .padding(.top, 24)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { words = $0 }
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in row(e).padding(.top, 12).opacity(rows > i ? 1 : 0) }
                        // A new place this year, for the year's challenge: "9 of 27 new places", or the goal itself.
                        if result.firstTime { YearGoalMoment(visit: visit, go: stage >= .done).padding(.top, 12).opacity(stage >= .numbers ? 1 : 0) }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { extra = $0 }
                    // With plenty on the card the ask for alerts comes after it all: over the buttons it hid what you'd just been shown.
                    if full, !visit.isJustMe, leaveAsk == false { NudgeAsk().padding(.top, 20).opacity(stage >= .done ? 1 : 0) }
                }
                .padding(.horizontal, Theme.margin)
                .readableColumn()
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity, minHeight: lead == nil ? nil : max(0, size.height - foot - height + Self.lap), alignment: .top)
                .background { if lead != nil { panel } }
                .padding(.top, lead == nil ? 0 : -Self.lap)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .animation(stage == .done ? Weight.settle : nil, value: height)
            // One solid piece, up from below the screen: nothing in it lags behind on the way.
            .geometryGroup()
            .offset(y: stage >= .card ? dip : size.height)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y > (lead == nil ? 1 : height - Self.lap - clock) } action: { _, now in past = now }
        .ignoresSafeArea(edges: .top)
        // Words that scroll up that far stop at the clock instead of running through it.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background { visit.rating.foot.ignoresSafeArea(edges: .top) }.opacity(past ? 1 : 0) }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 } }
    }

    // MARK: The picture

    private var ownPhoto: UIImage? { shown.photoFiles.first.flatMap { PhotoCache.large($0) } }
    private var lead: UIImage? { ownPhoto ?? venue }
    /// Upright pictures run up behind the clock. A wide one, or the name in its place, starts below it.
    private var underClock: Bool { lead.map { !PictureShape.wide($0) } ?? false }

    /// How far the panel's round corners come up over the picture.
    private static let lap = Corner.hero
    /// The verdict's colour, standing proud of the photo.
    private var panel: some View {
        VerdictLight(rating: visit.rating)
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: Self.lap, topTrailingRadius: Self.lap, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 20, y: -8)
    }

    /// The shape it was taken in, as wide as the screen. It gives up a little of its height when that's all it takes to show
    /// everything under it; with more than that, the page scrolls.
    private func pictureHeight(_ size: CGSize, clock: CGFloat) -> CGFloat {
        let short = UIScreen.main.bounds.height < 700
        guard let lead else {
            // No picture: the name takes whatever the rest leaves.
            return min(size.width * 1.1, max(size.width * (short ? 0.7 : 0.9), size.height - foot - words - extra - 16)).rounded()
        }
        // On an iPad or a wide window the picture never pushes the words off the screen.
        let whole = size.width / PictureShape.ratio(lead) + Self.lap + (underClock ? 0 : clock + 24 + CoverWord(visit.rating.word, across: size.width).size.height + 16)
        let most = min(size.height * 0.66, whole)
        guard words > 0, foot > 0, underClock else { return most.rounded() }
        let room = size.height - foot + Self.lap - 16
        let least = most * (short ? 0.72 : 0.86), all = room - words - extra
        return (all >= least ? min(most, all) : max(least, min(most, room - words))).rounded()
    }

    @ViewBuilder private func picture(_ size: CGSize, clock: CGFloat) -> some View {
        // Under the clock, and clear of the panel.
        let low = clock + 24, band = low...max(low, size.height - Self.lap - 130)
        if files.count > 1 {
            // Several: the one you leave showing is the cover.
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(files, id: \.self) { f in page(PhotoCache.large(f), cuts[f], size, band) }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollIndicators(.hidden).scrollPosition(id: $cover)
            .frame(height: size.height)
            .overlay(alignment: .bottom) { dots }
            .onChange(of: cover) { old, now in if let now, now != old ?? files.first { store.setCover(now, of: visit.id) } }
            .accessibilityIdentifier("moment.photos")
        } else if let lead {
            page(lead, cuts[files.first ?? ""], size, band)
        } else {
            // No picture: the name, as big as it goes.
            BigName(name: place.name, fit: .fit(place.name, from: .poster, width: min(size.width, Pad.column) - Theme.margin * 2, height: size.height - clock - 48, maxLines: 5,
                                                traits: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))))
                .padding(.horizontal, Theme.margin).padding(.top, clock + 24)
                .readableColumn()
                .frame(minHeight: size.height, alignment: .top)
        }
    }
    @ViewBuilder private func page(_ photo: UIImage?, _ cut: FoodCut?, _ size: CGSize, _ band: ClosedRange<CGFloat>) -> some View {
        if let photo { VerdictCover(photo: photo, cut: cut, word: visit.rating.word, size: size, band: band, ink: ink) }
        else { Color.clear.frame(width: size.width, height: size.height) }
    }
    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(files, id: \.self) { f in Circle().fill(.white.opacity(f == (cover ?? files.first) ? 1 : 0.5)).frame(width: 8, height: 8) }
        }
        .shadow(color: .black.opacity(0.4), radius: 4)
        .padding(.bottom, Self.lap + 12).allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: Behind it all

    @ViewBuilder private var light: some View {
        Group {
            if lead == nil {
                VerdictLight(rating: visit.rating)
                    .overlay(alignment: .topTrailing) { VerdictWatermark(rating: visit.rating, side: 420).offset(x: 110, y: 60) }
            } else if underClock {
                visit.rating.foot
            } else {
                VerdictLight(rating: visit.rating)
            }
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // MARK: Words

    /// Under a picture, the name: the word is on the picture. Without one the name is up there, and this is the verdict.
    private var said: some View {
        VStack(alignment: .leading, spacing: 4) {
            PosterText(lead == nil ? visit.rating.word : place.name, step: .title).accessibilityAddTraits(.isHeader)
            Group {
                Text(place.kindLine).fixedSize(horizontal: false, vertical: true)
                Text(line).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(.subheadline)).opacity(0.9)
        }
        .opacity(stage >= .words ? 1 : 0)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private var badge: some View {
        RatingMark(rating: visit.rating, size: 56, ground: true)
            .onGeometryChange(for: CGPoint.self) { let f = $0.frame(in: .global); return CGPoint(x: f.midX, y: f.midY) } action: { badgeAt = $0 }
            .scaleEffect(stage >= .badge ? 1 : landing.from)
            .offset(y: stage >= .badge ? 0 : landing.drop)
            .opacity(stage >= .badge ? 1 : 0)
            .background {
                if waving {
                    // One soft ring of warmer light, out from the verdict and gone.
                    Circle()
                        .fill(RadialGradient(colors: [.clear, Ember.glow.opacity(0.7), .clear], center: .center, startRadius: 120, endRadius: 300))
                        .frame(width: 600, height: 600)
                        .scaleEffect(0.2 + wave * 2.6)
                        .opacity(1 - wave)
                }
            }
            .accessibilityLabel("Logged")
    }

    private struct Entry: Identifiable {
        enum Kind { case value(String), note(String), photo, critics(String) }
        let id: String
        var label = ""
        let kind: Kind
    }

    /// Only what was put in, in the order you'd tell it.
    private var entries: [Entry] {
        var out: [Entry] = []
        let had = visit.orderItems.map(\.label)
        if !had.isEmpty { out.append(.init(id: "had", label: String(localized: "You had"), kind: .value(Outing.list(had)))) }
        else if let o = visit.answer("order"), !o.isEmpty { out.append(.init(id: "had", label: String(localized: "You had"), kind: .value(o))) }
        // The headline has already said who, when it could name them all.
        let came = store.companyNames(visit)
        if !came.isEmpty, !(news.kind == .night && came.count <= 2) {
            out.append(.init(id: "with", label: String(localized: "With"), kind: .value(Outing.list(came))))
        }
        if !visit.vibes.isEmpty { out.append(.init(id: "was", kind: .note(tags))) }
        let known: Set<String> = ["order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage"]
        for (k, v) in visit.answers.sorted(by: { $0.key < $1.key }) where !known.contains(k) && !v.trimmingCharacters(in: .whitespaces).isEmpty {
            out.append(.init(id: "a-" + k, label: Experience.answerLabel(k), kind: .value(loc(v))))
        }
        // A milestone that wasn't the headline (a bad night on spot 50) still gets its mention.
        if result.firstTime, news.kind != .milestone, let m = Milestone.line(result.spotNumber) { out.append(.init(id: "milestone", kind: .note(m))) }
        #if !APPCLIP
        if let guides { out.append(.init(id: "critics", label: String(localized: "The guides"), kind: .critics(Critics.guides(guides)))) }
        #endif
        if let r = ranking { out.append(.init(id: "rank", kind: .note(r))) }
        if let t = result.ticked { out.append(.init(id: "ticked", kind: .note(t))) }
        if !visit.note.isEmpty { out.append(.init(id: "note", kind: .note("\u{201C}" + visit.note + "\u{201D}"))) }
        if files.count > 1 { out.append(.init(id: "covers", kind: .note(String(localized: "Swipe the photos to pick the cover.")))) }
        // Only while one is still coming in: adding things belongs on the form, and this is the card to share.
        if coming > 0, shown.photoFiles.isEmpty { out.append(.init(id: "photo", label: String(localized: "Photo"), kind: .photo)) }
        return out
    }

    /// Only when you answered "Which one wins?" for this spot, and the headline isn't already the ranking.
    private var ranking: String? {
        guard result.compared, let s = frozen?.standing, s.list.count >= 3, news.kind != .favourite, news.kind != .topThree else { return nil }
        return RankLine.make(place.experience, pos: s.pos, of: s.list.count, country: s.country)
    }

    /// "Buzzy, good food, great coffee": one list, in one sentence's letters. Your own words stay as you wrote them.
    private var tags: String {
        let ours = Set(VibeWords.allSuggested(place.experience) + VibeWords.occasionWords)
        return visit.vibes.enumerated().map { i, v in i > 0 && ours.contains(v) ? loc(v).lowercased() : loc(v) }.joined(separator: ", ")
    }

    @ViewBuilder private func row(_ e: Entry) -> some View {
        switch e.kind {
        case .value(let v): pair(e.label, v)
        case .note(let t): Text(t).font(.system(.subheadline)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
        case .critics(let v):
            Button { toCritics = true } label: {
                HStack(spacing: 8) {
                    pair(e.label, v)
                    Image(systemName: "chevron.right").font(.system(.footnote, weight: .semibold)).opacity(0.9).accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }
            .buttonStyle(.pressable).accessibilityIdentifier("moment.critics")
        case .photo:
            HStack(spacing: 8) { Text(e.label).font(.system(.subheadline)); ProgressView().tint(ink).accessibilityLabel("Loading") }
        }
    }
    private func pair(_ label: String, _ value: String) -> some View {
        Text("\(Text(label + ":").fontWeight(.semibold)) \(value)").font(.system(.subheadline)).fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Numbers

    private struct Stat: Identifiable {
        let id: String; let n: Int; let from: Int
        /// Money, written out already, instead of a number that counts up.
        var money: String? = nil
        let words: (Int) -> String
    }

    /// What it cost you. With company that's your part of the bill: who paid at the table is something else, and may not be said yet.
    private var paid: Stat? {
        guard let c = visit.answer("cost"), !c.isEmpty else { return nil }
        let label = store.companyNames(visit).isEmpty ? String(localized: "You paid") : String(localized: "Your share")
        return Stat(id: "paid", n: 0, from: 0, money: Money.shown(c, country: visit.place.country)) { _ in label.prefix(1).lowercased() + label.dropFirst() }
    }

    /// Always good news, and never the same number twice.
    private var stats: [Stat] {
        let c = store.city(for: place), e = place.experience, new = result.firstTime ? 1 : 0
        let inCity = store.spots(in: c), here = store.visits(at: place).filter { $0.id != visit.id }.count + 1
        let areas = store.stamps.count, kinds = Set(store.visits.filter { $0.place.experience == e }.map { Outlet.key($0.place) }).count
        let all = Stat(id: "all", n: result.spotNumber, from: result.spotNumber - new) { String(localized: "\($0) spots so far") }
        let city = Stat(id: "city", n: inCity, from: inCity - new) { String(localized: "\($0) in \(locCity(c.name))") }
        let times = Stat(id: "here", n: here, from: here - 1) { String(localized: "\($0) times here") }
        let area = Stat(id: "areas", n: areas, from: areas - (result.newArea ? 1 : 0)) { String(localized: "\($0) areas") }
        let kind = Stat(id: "kind", n: kinds, from: kinds - new) { n in
            switch e {
            case .restaurant: String(localized: "\(n) restaurants tried")
            case .coffee: String(localized: "\(n) cafés tried")
            case .bar: String(localized: "\(n) bars tried")
            }
        }
        var out = [paid, all].compactMap { $0 }
        if !c.name.isEmpty, inCity != all.n || all.n < 3 { out.append(city) }
        #if DEBUG
        // -mStats 1…3 and -mCity "…": the row with fewer numbers, or a long city name.
        if let m = Launch.value("-mCity") { out = [paid, all].compactMap { $0 } + [Stat(id: "city", n: inCity, from: inCity - new) { String(localized: "\($0) in \(m)") }] }
        #endif
        for s in here >= 3 ? [times, area, kind] : result.newArea || areas >= kinds ? [area, kind] : [kind, area] where out.count < 3 && s.n > 0 { out.append(s) }
        #if DEBUG
        if let n = Launch.value("-mStats").flatMap(Int.init) { return Array(out.prefix(n)) }
        #endif
        return out
    }

    /// Equal columns from the words' own edge, under one line.
    @ViewBuilder private var numbers: some View {
        let list = stats
        VStack(alignment: .leading, spacing: 16) {
            Rectangle().fill(ink.opacity(0.22)).frame(height: 1)
            let columns = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            columns { ForEach(list) { stat($0).frame(maxWidth: .infinity, alignment: .leading) } }
        }
    }
    private func stat(_ s: Stat) -> some View {
        let n = stage >= .numbers ? s.n : s.from
        return VStack(alignment: .leading, spacing: 4) {
            Text(s.money ?? "\(n)").typo(.section).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText(value: Double(n)))
            Text(s.money == nil ? Self.label(s.words(s.n), n: s.n) : s.words(0)).font(.system(.subheadline)).opacity(0.9)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(s.money.map { "\(s.words(0)) \($0)" } ?? s.words(s.n))
    }
    /// "7 in Washington, D.C." without its number: "in Washington, D.C."
    private static func label(_ words: String, n: Int) -> String {
        var t = words
        for d in [n.formatted(), "\(n)"] { if let r = t.range(of: d) { t.removeSubrange(r); break } }
        return t.trimmingCharacters(in: .whitespaces)
    }

    // MARK: Buttons

    private func done() {
        if leaveAsk == true, LeaveAsk.due { asking = true } else { onDone() }
    }

    private var buttons: some View {
        VStack(spacing: 4) {
            // Just me: nothing here asks you to show it to anyone.
            if visit.isJustMe {
                Button(action: done) { mainLabel(String(localized: "Done")) }.buttonStyle(.pressable)
            } else {
                // It talks about friends, so never after a visit you kept to yourself.
                // Not when Done leads to the screen that asks for alerts and location together: never both.
                if !full, leaveAsk == false { NudgeAsk() }
                // Side by side, which leaves the picture a whole button's height.
                let beside = !type.isAccessibilitySize
                let pair = beside ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 4))
                pair {
                    Button { sharing = true } label: { mainLabel(low ? store.friends.isEmpty ? String(localized: "Share it") : String(localized: "Share with friends") : String(localized: "Share your card")) }.buttonStyle(.pressable)
                    Button(action: done) {
                        Text("Done").font(.system(.body, weight: .semibold)).frame(maxWidth: beside ? 96 : .infinity, minHeight: 52).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        // Its own height always: at the largest text the pill was squashed to fit.
        .fixedSize(horizontal: false, vertical: true)
        .opacity(stage >= .done ? 1 : 0)
        .padding(.horizontal, Theme.margin).padding(.top, 24).padding(.bottom, UIScreen.main.bounds.height < 700 ? 12 : 4)
        .readableColumn()
        .background {
            // Whatever scrolls under it has faded out completely 8 points before it reaches the button.
            VStack(spacing: 0) {
                LinearGradient(colors: [visit.rating.foot.opacity(0), visit.rating.foot], startPoint: .top, endPoint: .bottom).frame(height: 16)
                visit.rating.foot
            }
            .ignoresSafeArea()
            // There before the buttons and the card's lines are: what they'd cover is never shown first and then taken away.
            // Once the card has landed, or it slid up across the edge.
            .opacity(stage >= .badge ? 1 : 0)
        }
    }
    private func mainLabel(_ t: String) -> some View {
        Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(visit.rating.ground)
            .frame(maxWidth: .infinity, minHeight: 52).background(ink, in: Capsule())
    }

    // MARK: The news

    /// Worked out once, so nothing here changes while you look at it.
    @State private var frozen: (standing: Standing?, news: MomentHeadline)?
    private var news: MomentHeadline { frozen?.news ?? work(nil) }

    private func work(_ s: Standing?) -> MomentHeadline {
        let c = store.city(for: place)
        // A ranking only counts as news when you said so yourself.
        let s = result.compared ? s : nil
        return MomentHeadline.make(.init(
            rating: visit.rating, firstTime: result.firstTime, newOutlet: result.newOutlet, spotNumber: result.spotNumber,
            newArea: result.newArea, area: place.area, city: c.name, spotsInCity: store.spots(in: c), experience: place.experience,
            rankPos: s?.pos, rankedCount: s?.list.count ?? 0, rankedIn: s?.country,
            here: store.visits(at: place).filter { $0.id != visit.id }.count + 1,
            moment: visit.moment, with: store.companyNames(visit), vibes: visit.vibes))
    }

    /// The news in a sentence or two, and the day when it was more than a week ago. The verdict's own words would say it twice.
    private var line: String {
        var out = news.title
        if visit.isJustMe, news.kind == .night { out += " " + String(localized: "This one's just for you.") }
        else if news.sub != visit.rating.line { out += " " + news.sub }
        let d = visit.visitDate
        if Date.now.timeIntervalSince(d) >= 6 * 86_400 { out += " " + d.formatted(.dateTime.day().month(.wide)) + "." }
        return out
    }

    /// What you share is what you're looking at, also when this spot's cover elsewhere is its own photo.
    private var posterContent: ShareCardContent {
        var c = ShareCardContent.make(place: place, visit: shown, store: store, compared: result.compared)
        c.photo = lead ?? c.photo
        c.cut = cuts[shown.photoFiles.first ?? ""]
        return c
    }

    // MARK: The two seconds

    /// How each verdict comes down.
    private var landing: (from: CGFloat, drop: CGFloat, spring: Animation, dip: CGFloat) {
        switch visit.rating {
        case .obsessed: (2.4, -30, .spring(response: 0.24, dampingFraction: 0.62), 9)
        case .goBack: (1.8, -20, .spring(response: 0.28, dampingFraction: 0.72), 4)
        case .solid: (1.5, -14, .spring(response: 0.3, dampingFraction: 0.8), 2)
        case .meh: (1, -28, .easeIn(duration: 0.22), 0)
        case .never: (1.12, 0, .easeOut(duration: 0.14), 0)
        }
    }

    /// Only the rare ones: your first spot ever, the first in a new city, a milestone, the year's goal. Never on a low verdict.
    private var rare: Bool {
        guard !low, result.firstTime else { return false }
        if result.spotNumber == 1 || news.kind == .milestone || news.kind == .city { return true }
        let year = YearGoal.current(), spots = store.newSpots(in: year)
        return YearGoal.goal(year) == spots.count && spots.contains { $0.id == visit.id }
    }

    /// Cuts the leading photo while the screen slides up. Not ready by then, and the word stays on top of the photo: nothing
    /// moves once you're looking at it. The other photos follow when they can.
    private func cutOut() async {
        let first = files.first ?? "", rest = files.dropFirst()
        guard underClock, let cg = lead?.cgImage else { return }
        let work = Task { await FoodCut.of(cg) }
        var over = false
        Task { let c = await work.value; if !over { cuts[first] = c }; over = true }
        for _ in 0..<18 where !over { try? await Task.sleep(for: .milliseconds(50)) }
        over = true
        Task {
            for f in rest { if let p = PhotoCache.large(f), !PictureShape.wide(p), let cg = p.cgImage, let c = await FoodCut.of(cg) { cuts[f] = c } }
        }
    }

    private func play() async {
        // Once. Coming back from the photo picker or the share screen isn't a second landing.
        guard stage == .start, frozen == nil else { return }
        // Only when it's known already: a row that came in later would move everything under it.
        #if !APPCLIP
        if Critics.shared.say(visit) != nil { guides = Critics.shared.answer(place)?.lists.count }
        #endif
        // The spot's own photo, only if it's on this phone already. Yours can still be on its way in, and comes first.
        if files.isEmpty, coming == 0 { venue = await PlaceImages.shared.image(for: place, size: CGSize(width: 900, height: 810)) }
        let s = store.standing(of: place, place.experience)
        frozen = (s, work(s))
        await cutOut()
        if still {
            stage = .done; rows = entries.count
            Haptics.landed(visit.rating)
        } else {
            // Once the screen itself has finished sliding up, so the card's rise is seen.
            try? await Task.sleep(for: .milliseconds(420))
            withAnimation(.spring(response: 0.7, dampingFraction: 0.84)) { stage = .card }
            try? await Task.sleep(for: .milliseconds(520))
            withAnimation(landing.spring) { stage = .badge }
            try? await Task.sleep(for: .milliseconds(visit.rating == .meh ? 200 : 110))
            Haptics.landed(visit.rating)
            if landing.dip > 0 {
                withAnimation(.easeOut(duration: 0.09)) { dip = landing.dip } completion: {
                    withAnimation(.spring(response: 0.42, dampingFraction: 0.55)) { dip = 0 }
                }
            }
            if rare { fire = true }
            if visit.rating == .obsessed, !rare {
                waving = true
                withAnimation(.easeOut(duration: 1.1)) { wave = 1 } completion: { waving = false }
            }
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(Weight.settle) { stage = .words }
            for i in 0..<min(entries.count, 6) {
                try? await Task.sleep(for: .milliseconds(80))
                withAnimation(Weight.fade) { rows = i + 1 }
            }
            rows = max(rows, entries.count)
            withAnimation(Weight.settle) { stage = .numbers }
            try? await Task.sleep(for: .milliseconds(240))
            withAnimation(Weight.settle) { stage = .done }
        }
        if Launch.once("-share") { try? await Task.sleep(for: .milliseconds(900)); sharing = true; return }
        // A visit they loved, about a second and a half after saving: the one moment a rating ask feels earned.
        if ReviewAsk.due(rating: visit.rating, logs: store.visits.count) {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !sharing else { return }
            ReviewAsk.asked()
            requestReview()
        }
    }
}

/// "Your favourite of 3 restaurants in Singapore", "Second of your 5 restaurants in Singapore".
enum RankLine {
    static func make(_ e: Experience, pos: Int, of n: Int, country: String?) -> String {
        let s: String
        if pos == 0 {
            s = switch e {
            case .restaurant: String(localized: "Your favourite of \(n) restaurants")
            case .coffee: String(localized: "Your favourite of \(n) cafés")
            case .bar: String(localized: "Your favourite of \(n) bars")
            }
        } else {
            let place = ordinal(pos + 1)
            s = switch e {
            case .restaurant: String(localized: "\(place) of your \(n) restaurants")
            case .coffee: String(localized: "\(place) of your \(n) cafés")
            case .bar: String(localized: "\(place) of your \(n) bars")
            }
        }
        guard let country else { return s }
        return String(localized: "rank.in", defaultValue: "\(s) in \(country)", comment: "Second of your 7 restaurants, in Singapore.")
    }
    private static func ordinal(_ n: Int) -> String {
        switch n {
        case 2: return String(localized: "Second")
        case 3: return String(localized: "Third")
        case 4: return String(localized: "Fourth")
        case 5: return String(localized: "Fifth")
        default:
            let f = NumberFormatter(); f.numberStyle = .ordinal; f.locale = .current
            return f.string(from: n as NSNumber) ?? "\(n)"
        }
    }
}

/// One large burst from the verdict, for the rare ones: cream, honey and chili sparks that shoot out behind the card, slow
/// down, sink a little and go out. Drawn, so it's always centred on the verdict and never runs on.
struct VerdictBurst: View {
    let from: CGPoint
    @State private var start = Date.now
    @State private var over = false
    private static let life = 2.0
    private struct Spark { let angle, speed, size, life: Double; let colour: Int }
    private static let sparks: [Spark] = {
        var g = SeededRandom(seed: 7)
        return (0..<150).map { i in
            Spark(angle: (Double(i) + .random(in: -0.4...0.4, using: &g)) / 150 * 2 * .pi, speed: .random(in: 260...620, using: &g),
                  size: .random(in: 2.5...5, using: &g), life: .random(in: 0.65...1, using: &g), colour: i % 5)
        }
    }()
    private static let colours = [Ember.paper, Ember.c(0xF2A93B), Ember.paper, Ember.c(0xFF7A5C), Ember.c(0xFFD9A0)]   // design-ok: sparks, not surfaces
    var body: some View {
        TimelineView(.animation(paused: over)) { t in
            Canvas { ctx, _ in
                let now = t.date.timeIntervalSince(start) / Self.life
                guard now < 1 else { return }
                for s in Self.sparks {
                    let p = min(1, now / s.life)
                    guard p < 1 else { continue }
                    func at(_ p: Double) -> CGPoint {
                        let d = s.speed * (1 - pow(1 - p, 3))
                        return CGPoint(x: from.x + cos(s.angle) * d, y: from.y + sin(s.angle) * d + 70 * p * p)
                    }
                    var path = Path(); path.move(to: at(max(0, p - 0.05))); path.addLine(to: at(p))
                    // Out before it reaches the clock.
                    let clear = min(1, max(0, (at(p).y - 70) / 90))
                    ctx.opacity = (p < 0.6 ? 0.95 : 0.95 * (1 - p) / 0.4) * clear
                    ctx.stroke(path, with: .color(Self.colours[s.colour]), style: StrokeStyle(lineWidth: s.size * (1 - p * 0.5), lineCap: .round))
                }
            }
        }
        .task { try? await Task.sleep(for: .seconds(Self.life)); over = true }
    }
}
/// The same burst every time.
private struct SeededRandom: RandomNumberGenerator {
    var seed: UInt64
    mutating func next() -> UInt64 {
        seed &+= 0x9E3779B97F4A7C15
        var z = seed
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

#if DEBUG
/// Every ending of a log, for pictures: `-moment -verdict 1…5 -mWith "Priya,Arjun" -mHad "Crab" -mPaid "S$74" -mNote "…"
/// -mVibes "Date night" -mSpot 25 -mMe -mCompared -mOwn -mTicked`.
@MainActor enum DemoMoment {
    static func visit(_ spot: Place, moment: String) -> Visit {
        func list(_ k: String) -> [String] { Launch.value(k)?.components(separatedBy: ",").filter { !$0.isEmpty } ?? [] }
        var a: [String: String] = [:]
        if let p = Launch.value("-mPaid") { a["cost"] = p }
        let had = list("-mHad").map { OrderItem(name: $0) }
        if !had.isEmpty { a["dishes"] = OrderItem.encode(had); a["order"] = OrderItem.text(had) }
        var spot = spot
        if let n = Launch.value("-mName") { spot.name = n }
        var v = Visit(id: "demo-moment", place: spot, visitDate: .now, moment: Launch.has("-mQuick") ? "" : moment,
                      rating: Launch.value("-verdict").flatMap(Int.init).flatMap(Rating.init) ?? .obsessed,
                      vibes: list("-mVibes"), answers: a, note: Launch.value("-mNote") ?? "", with: list("-mWith"))
        if Launch.has("-mMe") { v.justMe = true }
        // -mOwn /path/a.jpg,/path/b.jpg: as if you'd taken them there.
        v.photoFiles = list("-mOwn").compactMap { UIImage(contentsOfFile: $0) }.compactMap(Photos.save)
        return v
    }
    static func result(_ store: Store) -> LogResult {
        LogResult(spotNumber: Launch.value("-mSpot").flatMap(Int.init) ?? store.spotCount, newArea: false, firstTime: true, visitsThisMonth: 1,
                  ticked: Launch.has("-mTicked") ? String(localized: "Ticked off your Hit list") : nil, compared: Launch.has("-mCompared"))
    }
}
#endif
