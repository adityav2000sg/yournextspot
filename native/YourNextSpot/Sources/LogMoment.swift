import SwiftUI

// MARK: - The moment (after saving)

/// After you save: your photo going over into your verdict's own colour, the verdict, the name and where; what this visit
/// changed, in two lines at most; and one thing to do. Everything else you put in is on the visit's page. What you share is
/// this same card in a story's shape (ShareCardView).
struct MomentView: View {
    let visit: Visit
    var result: LogResult
    /// Photos still on their way in from the library when it was logged.
    var coming = 0
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    #if !APPCLIP
    @ObservedObject private var tab = TabStore.shared
    #endif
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
    /// Who owes whom over this one, as it was when it opened, and the tab it's on.
    @State private var owed: BillBetween?
    @State private var toTab = false
    /// The card's dip as the verdict lands.
    @State private var dip: CGFloat = 0
    @State private var badgeAt = CGPoint.zero
    @State private var fire = false
    /// The photo that leads: the one you left showing.
    @State private var cover: String?
    /// The spot's own photo, when you took none and it came before the card did.
    @State private var venue: UIImage?
    /// How tall the words, the lines under them and the buttons are. The photo and the name take what's left.
    @State private var block: CGFloat = 0
    @State private var lines: CGFloat = 0
    @State private var foot: CGFloat = 0
    /// More on it than the screen holds, and scrolled until words would run under the clock.
    @State private var long = false
    @State private var past = false

    private var ink: Color { visit.rating.onGround }

    private enum Stage: Int, Comparable {
        case start, card, badge, lines, done
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    private var place: Place { visit.place }
    private var low: Bool { VibeWords.low(visit.rating) }
    /// Worth sending a friend to: only then does sharing lead. Just me: nothing here asks you to show it to anyone.
    private var shares: Bool { !low && !visit.isJustMe }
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
        .background { VerdictGround(rating: visit.rating, lit: lead == nil).ignoresSafeArea() }
        .overlay { if fire { GeometryReader { g in let o = g.frame(in: .global).origin; VerdictBurst(from: CGPoint(x: badgeAt.x - o.x, y: badgeAt.y - o.y)) }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true) } }
        // The clock is light over a photo and over the deep colours, dark on straw and honey.
        .preferredColorScheme(visit.rating.pale && (lead == nil || past) ? .light : .dark)
        // Undo waits while this is up. The share page covers it without closing it.
        .onAppear { store.holdUndo(); if leaveAsk == nil { leaveAsk = LeaveAsk.due } }
        .onDisappear { if !sharing { store.releaseUndo() } }
        .fullScreenCover(isPresented: $sharing) { ShareComposer(content: posterContent).chosenAppearance() }
        // Answered either way, it's Done: the question, this card and the form go together.
        .fullScreenCover(isPresented: $asking) { LeaveAskView(onClose: onDone).chosenAppearance() }
        #if !APPCLIP
        .sheet(isPresented: $toTab) {
            NavigationStack {
                TabPersonView(key: owed?.key ?? "")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { toTab = false } } }
            }
            .chosenAppearance()
        }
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
        let room = size.height - foot, solid = VerdictFade.solid(visit.rating.pale)
        // The shape it was taken in, as wide as the screen, down to where the words start.
        let whole = lead.map { size.width / PictureShape.ratio($0) } ?? 0
        let picture = min(whole, max(size.height * 0.34, room - block + solid)).rounded()
        // What the photo leaves for the name, beside the lines around it.
        let free = room - lines - 140 - (lead == nil ? clock + 24 : whole - solid)
        return ScrollView {
            ZStack(alignment: .top) {
                if lead != nil { photos(CGSize(width: size.width, height: picture), clock: clock) }
                VStack(alignment: .leading, spacing: 0) {
                    Spacer(minLength: lead == nil ? clock + 24 : max(0, picture - solid))
                    VStack(alignment: .leading, spacing: 0) {
                        lockup(width: min(size.width, Pad.column) - Theme.margin * 2, free: free)
                        // With nothing above it the name stands in the middle of its room.
                        if lead == nil { Spacer(minLength: 0) }
                        VStack(alignment: .leading, spacing: 0) {
                            if !rows.isEmpty { list.padding(.top, 20) }
                            // The year's goal, reached with this one: its card.
                            if result.firstTime { YearGoalMoment(visit: visit, go: stage >= .done).padding(.top, 20) }
                        }
                        .opacity(stage >= .lines ? 1 : 0)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { lines = $0 }
                    }
                    .padding(.horizontal, Theme.margin)
                    .readableColumn()
                    .padding(.bottom, 8)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { block = $0 }
                }
                .frame(minHeight: max(0, room), alignment: .bottom)
            }
            .frame(maxWidth: .infinity)
            // One solid piece, up from below the screen: nothing in it lags behind on the way.
            .geometryGroup()
            .offset(y: stage >= .card ? dip : size.height)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .onScrollGeometryChange(for: Bool.self) { g in g.contentSize.height > g.containerSize.height - g.contentInsets.bottom + 1 } action: { _, now in long = now }
        .onScrollGeometryChange(for: Bool.self) { g in g.contentOffset.y > (lead == nil ? 1 : picture - solid - clock) } action: { _, now in past = now }
        .ignoresSafeArea(edges: .top)
        // Words that scroll up that far stop at the clock instead of running through it.
        .overlay(alignment: .top) { Color.clear.frame(height: 0).background { visit.rating.ground.ignoresSafeArea(edges: .top) }.opacity(past ? 1 : 0) }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { foot = $0 } }
    }

    // MARK: The photo

    private var lead: UIImage? { shown.photoFiles.first.flatMap { PhotoCache.large($0) } ?? venue }

    private func photos(_ size: CGSize, clock: CGFloat) -> some View {
        Group {
            if files.count > 1 {
                // Several: the one you leave showing is the cover.
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(files, id: \.self) { f in
                            if let p = PhotoCache.large(f) { CoverPhoto(image: p, size: size) } else { Color.clear.frame(width: size.width, height: size.height) }
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging).scrollIndicators(.hidden).scrollPosition(id: $cover)
                .onChange(of: cover) { old, now in if let now, now != old ?? files.first { store.setCover(now, of: visit.id) } }
                .accessibilityIdentifier("moment.photos")
            } else if let lead {
                CoverPhoto(image: lead, size: size)
            }
        }
        .frame(width: size.width, height: size.height)
        // Under the clock.
        .overlay(alignment: .top) {
            LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom).frame(height: clock + 48).allowsHitTesting(false)
        }
        .overlay { VerdictFade(ground: visit.rating.ground, pale: visit.rating.pale) }
        .overlay(alignment: .top) { if files.count > 1 { dots.padding(.top, clock + 12) } }
    }
    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(files, id: \.self) { f in Circle().fill(.white.opacity(f == (cover ?? files.first) ? 1 : 0.5)).frame(width: 8, height: 8) }
        }
        .shadow(color: .black.opacity(0.4), radius: 4).allowsHitTesting(false).accessibilityHidden(true)
    }

    // MARK: The verdict, the name and where

    private func lockup(width: CGFloat, free: CGFloat) -> some View {
        let big = free > 180
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: visit.rating.symbol).font(.system(.title3, weight: .bold)).accessibilityHidden(true)
                    .onGeometryChange(for: CGPoint.self) { let f = $0.frame(in: .global); return CGPoint(x: f.midX, y: f.midY) } action: { badgeAt = $0 }
                    .scaleEffect(stage >= .badge ? 1 : landing.from)
                    .offset(y: stage >= .badge ? 0 : landing.drop)
                Text(visit.rating.word).typo(.group).fixedSize(horizontal: false, vertical: true)
            }
            .opacity(stage >= .badge ? 1 : 0)
            BigName(name: place.name, fit: .fit(place.name, from: big ? .poster : .large, width: width, height: max(130, free), maxLines: big ? 5 : 3,
                                                traits: UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type))))
                .accessibilityAddTraits(.isHeader)
            Text(line).font(.system(.body)).opacity(0.9).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "Coffee with Anousha, City Walk", and the day when it was more than a week ago.
    private var line: String {
        var out = [MomentHeadline.occasion(facts(nil)), place.area.isEmpty ? locCity(store.city(for: place).name) : place.area]
        let d = visit.visitDate
        if Date.now.timeIntervalSince(d) >= 6 * 86_400 { out.append(d.formatted(.dateTime.day().month(.wide))) }
        let said = out.filter { !$0.isEmpty }.joined(separator: ", ")
        return visit.isJustMe ? said + ". " + String(localized: "This one's just for you.") : said
    }

    // MARK: What it changed

    private struct Row: Identifiable {
        enum Mark { case symbol(String), face(Friend), loading }
        let id: String
        let mark: Mark
        let title: String
        var sub: String? = nil
        var value: String? = nil
        var go: (() -> Void)? = nil
    }

    /// Two at most: the money, then the best news.
    private var rows: [Row] {
        var out = [money, news, ticked, critics, tally].compactMap { $0 }
        // Only while one is still coming in: adding things belongs on the form, and this is the card to share.
        if coming > 0, shown.photoFiles.isEmpty { out.insert(Row(id: "photo", mark: .loading, title: String(localized: "Photo")), at: 0) }
        return Array(out.prefix(2))
    }

    /// Who owes whom, or what it cost you.
    private var money: Row? {
        if let o = owed {
            let of = o.half ? String(localized: "Half of \(o.total)") : o.people > 1 ? String(localized: "\(o.people) people") : String(localized: "Out of \(o.total)")
            let title = o.key == nil ? String(localized: "Your friends owe you") : o.youOwe ? String(localized: "moment.youOwe", defaultValue: "You owe \(o.name)", comment: "A friend's name, with the amount beside it") : String(localized: "\(o.name) owes you")
            // Only once the bill has reached the tab: before that there'd be nothing behind it.
            #if APPCLIP
            let there = false
            #else
            let there = o.key.map { k in tab.person(k)?.bills.contains { $0.outingId == store.visits.first { $0.id == visit.id }?.outingId } ?? false } ?? false
            #endif
            return Row(id: "owed", mark: o.friend.map { .face($0) } ?? .symbol(o.people > 1 ? "person.2.fill" : "person.fill"), title: title, sub: of, value: o.amount, go: there ? { toTab = true } : nil)
        }
        guard let c = visit.answer("cost"), !c.isEmpty else { return nil }
        return Row(id: "paid", mark: .symbol("creditcard.fill"), title: store.companyNames(visit).isEmpty ? String(localized: "You paid") : String(localized: "Your share"),
                   value: Money.shown(c, country: place.country))
    }

    private var news: Row? {
        // Everything Chili picks for you is somewhere you haven't been.
        if visit.rating == .never { return Row(id: "never", mark: .symbol("nosign"), title: String(localized: "Chili won't suggest it again")) }
        let n = frozen?.news ?? MomentHeadline.make(facts(nil))
        let symbol: String
        switch n.kind {
        case .milestone, .city, .area: symbol = "mappin"
        case .favourite, .topThree: symbol = "trophy.fill"
        case .regular, .low, .night: return again
        }
        return Row(id: "news", mark: .symbol(symbol), title: Self.bare(n.title), sub: Self.bare(n.sub))
    }

    /// Back again: which time, and what you said the last one.
    private var again: Row? {
        let before = store.visits(at: place).filter { $0.id != visit.id && $0.visitDate <= visit.visitDate }.max { $0.visitDate < $1.visitDate }
        guard let before else { return nil }
        let here = store.visits(at: place).filter { $0.id != visit.id }.count + 1
        let year = Calendar.current.isDate(before.visitDate, equalTo: visit.visitDate, toGranularity: .year)
        let when = before.visitDate.formatted(year ? .dateTime.month(.wide) : .dateTime.month(.wide).year())
        return Row(id: "again", mark: .symbol("arrow.counterclockwise"), title: here == 2 ? String(localized: "Your second visit") : Self.bare(MomentHeadline.round(here)),
                   sub: String(localized: "moment.before", defaultValue: "\(before.rating.word) in \(when)", comment: "What you said the last time and when: Meh in October"))
    }

    /// "Ticked off your Hit list"
    private var ticked: Row? { result.ticked.map { Row(id: "ticked", mark: .symbol("checkmark"), title: $0) } }

    private var critics: Row? {
        #if APPCLIP
        return nil
        #else
        return guides.map { n in Row(id: "critics", mark: .symbol("list.star"), title: Critics.guides(n), go: { toCritics = true }) }
        #endif
    }

    /// Your map, one spot bigger.
    private var tally: Row? {
        let all = result.spotNumber, c = store.city(for: place), there = store.spots(in: c)
        guard all > 1 else { return nil }
        let city = c.name.isEmpty || there == all ? nil : String(localized: "\(there) of them in \(locCity(c.name))")
        return Row(id: "spots", mark: .symbol("mappin"), title: String(localized: "\(all) spots on your map"), sub: (result.firstTime ? YearGoalMoment.line(visit, store) : nil) ?? city)
    }

    /// A line of its own needs no full stop.
    private static func bare(_ s: String) -> String { s.hasSuffix(".") ? String(s.dropLast()) : s }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                if let go = r.go { Button(action: go) { row(r) }.buttonStyle(.pressable).accessibilityIdentifier("moment." + r.id) }
                else { row(r).accessibilityElement(children: .combine).accessibilityIdentifier("moment." + r.id) }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 4)
        .background(.white.opacity(visit.rating.pale ? 0.24 : 0.1), in: Corner.shape(Corner.card))
    }

    private func row(_ r: Row) -> some View {
        let beside = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 12) {
            mark(r.mark).frame(width: 40, height: 40)
            beside {
                VStack(alignment: .leading, spacing: 0) {
                    Text(r.title).font(.system(.body, weight: .semibold))
                    if let s = r.sub { Text(s).font(.system(.subheadline)).opacity(0.9) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let v = r.value { Text(v).font(.system(.body, weight: .semibold)).monospacedDigit().fixedSize() }
            }
            .multilineTextAlignment(.leading)
            if r.go != nil { Image(systemName: "chevron.right").font(.system(.footnote, weight: .bold)).opacity(0.7).accessibilityHidden(true) }
        }
        .padding(.vertical, 12).frame(maxWidth: .infinity, minHeight: 64).contentShape(Rectangle())
    }

    @ViewBuilder private func mark(_ m: Row.Mark) -> some View {
        switch m {
        case .face(let f): Avatar(friend: f, size: 40)
        case .loading: ProgressView().tint(ink).accessibilityLabel("Loading")
        case .symbol(let s): Image(systemName: s).font(.system(size: 17, weight: .semibold)).frame(width: 40, height: 40).background(ink.opacity(0.14), in: Circle()).accessibilityHidden(true)
        }
    }

    // MARK: Buttons

    private func done() {
        if leaveAsk == true, LeaveAsk.due { asking = true } else { onDone() }
    }

    private var buttons: some View {
        VStack(spacing: 12) {
            // It talks about friends, so never after a visit you kept to yourself. Not when Done leads to the screen that asks
            // for alerts and location together: never both.
            if !visit.isJustMe, leaveAsk == false { NudgeAsk() }
            let beside = type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            beside {
                if shares {
                    Button { sharing = true } label: { pill(String(localized: "Share"), lead: true) }.buttonStyle(.pressable).accessibilityLabel("Share your card")
                    Button(action: done) { pill(String(localized: "Done"), lead: false).frame(maxWidth: type.isAccessibilitySize ? .infinity : 116) }.buttonStyle(.pressable)
                } else {
                    Button(action: done) { pill(String(localized: "Done"), lead: true) }.buttonStyle(.pressable)
                }
            }
        }
        // Its own height always: at the largest text the pill was squashed to fit.
        .fixedSize(horizontal: false, vertical: true)
        .opacity(stage >= .done ? 1 : 0)
        .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, UIScreen.main.bounds.height < 700 ? 12 : 4)
        .readableColumn()
        .background {
            // Whatever scrolls under it has faded out before it reaches the button. Nothing to scroll: the card's own colour.
            VStack(spacing: 0) {
                LinearGradient(colors: [visit.rating.foot.opacity(0), visit.rating.foot], startPoint: .top, endPoint: .bottom).frame(height: 8)
                visit.rating.foot
            }
            .ignoresSafeArea().opacity(long && stage >= .badge ? 1 : 0)
        }
    }
    private func pill(_ t: String, lead: Bool) -> some View {
        Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(lead ? visit.rating.ground : ink)
            .frame(maxWidth: .infinity, minHeight: 52).background(lead ? ink : ink.opacity(0.14), in: Capsule()).contentShape(Capsule())
    }

    // MARK: The news

    /// Worked out once, so nothing here changes while you look at it.
    @State private var frozen: (standing: Standing?, news: MomentHeadline)?
    private var headline: MomentHeadline.Kind? { frozen?.news.kind }

    private func facts(_ s: Standing?) -> MomentHeadline.Facts {
        let c = store.city(for: place)
        // A ranking only counts as news when you said so yourself.
        let s = result.compared ? s : nil
        return .init(
            rating: visit.rating, firstTime: result.firstTime, newOutlet: result.newOutlet, spotNumber: result.spotNumber,
            newArea: result.newArea, area: place.area, city: c.name, spotsInCity: store.spots(in: c), experience: place.experience,
            rankPos: s?.pos, rankedCount: s?.list.count ?? 0, rankedIn: s?.country,
            here: store.visits(at: place).filter { $0.id != visit.id }.count + 1,
            moment: visit.moment, with: store.companyNames(visit), vibes: visit.vibes)
    }

    /// What you share is what you're looking at, also when this spot's cover elsewhere is its own photo.
    private var posterContent: ShareCardContent {
        var c = ShareCardContent.make(place: place, visit: shown, store: store, compared: result.compared)
        c.photo = lead ?? c.photo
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
        if result.spotNumber == 1 || headline == .milestone || headline == .city { return true }
        let year = YearGoal.current(), spots = store.newSpots(in: year)
        return YearGoal.goal(year) == spots.count && spots.contains { $0.id == visit.id }
    }

    private func play() async {
        // Once. Coming back from the photo picker or the share screen isn't a second landing.
        guard stage == .start, frozen == nil else { return }
        // Only when it's known already: a row that came in later would move everything under it.
        #if !APPCLIP
        if Critics.shared.say(visit) != nil { guides = Critics.shared.answer(place)?.lists.count }
        #endif
        owed = BillBetween(store.visits.first { $0.id == visit.id } ?? visit)
        // The spot's own photo, only if it's on this phone already. Yours can still be on its way in, and comes first.
        if files.isEmpty, coming == 0 { venue = await PlaceImages.shared.image(for: place, size: CGSize(width: 900, height: 810)) }
        let s = store.standing(of: place, place.experience)
        frozen = (s, MomentHeadline.make(facts(s)))
        if still {
            stage = .done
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
            try? await Task.sleep(for: .milliseconds(260))
            withAnimation(Weight.settle) { stage = .lines }
            try? await Task.sleep(for: .milliseconds(240))
            withAnimation(Weight.settle) { stage = .done }
        }
        #if !APPCLIP
        if owed?.key != nil { Task { await findTab() } }
        #endif
        if Launch.once("-share") { try? await Task.sleep(for: .milliseconds(900)); sharing = true; return }
        // A visit they loved, about a second and a half after saving: the one moment a rating ask feels earned.
        if ReviewAsk.due(rating: visit.rating, logs: store.visits.count) {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !sharing else { return }
            ReviewAsk.asked()
            requestReview()
        }
    }

    #if !APPCLIP
    /// The bill is still on its way up when this opens: a few looks, further apart each time.
    private func findTab() async {
        for wait in [0, 2, 4, 8] {
            try? await Task.sleep(for: .seconds(wait))
            await tab.load()
            if money?.go != nil { return }
        }
    }
    #endif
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
        // -mBill 112, split evenly with everyone in -mWith: you paid it, or with -mTheirs the first of them did.
        if let t = Launch.value("-mBill").flatMap(Double.init) {
            let came = list("-mWith").map { n in OutingBill.Part(userId: Store.shared.friends.first { PastVisits.sameName($0.name, n) }?.id, name: n) }
            v.bill = OutingBill(currency: "AED", total: t, mode: .even, parts: [OutingBill.Part(userId: "me")] + came)
            v.paidBy = Launch.has("-mTheirs") ? came.first.map { TabKey.of(userId: $0.userId, name: $0.name) } : TabKey.me
        }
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
