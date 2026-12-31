import SwiftUI
import PhotosUI

// MARK: - The moment (after saving)

/// After you save: the visit, finished. The spot's own light behind, the news in a few words, then one cream card with
/// the picture, the verdict landing on it, and everything you put in. Three numbers it moved, one button, and Done.
struct MomentView: View {
    let visit: Visit
    var result: LogResult
    /// Photos still on their way in from the library when it was logged.
    var coming = 0
    /// Saved by the verdict alone (QuickLogView): Undo is on the card, and so is everything there wasn't a form for.
    struct Quick { let change: UUID; let undo: () -> Void }
    var quick: Quick? = nil
    var onDone: () -> Void
    @EnvironmentObject var store: Store
    @ObservedObject private var coverPrefs = CoverPrefs.shared
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.requestReview) private var requestReview
    @State private var stage = Stage.start
    @State private var sharing = false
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
    /// The photo you picked for the cover, and any added from here.
    @State private var cover: String?
    @State private var added: [String] = []
    @State private var picking = false
    /// The last photo you picked couldn't be opened or saved.
    @State private var failed = false
    /// The full card, from a visit that only has its verdict so far.
    @State private var editing: Full?
    /// The visit as it was when the full card opened over it.
    @State private var opened: Visit?
    /// The sheet's own item says whether it's for splitting the bill: beside it, the first sheet was built with the old answer.
    private struct Full: Identifiable { let visit: Visit; let splitting: Bool; var id: String { visit.id } }
    @State private var seen: (ids: Set<String>, names: Set<String>) = ([], [])
    /// Undone or finished: nothing more is sent.
    @State private var closed = false
    @Environment(\.scenePhase) private var phase
    @ScaledMetric(relativeTo: .body) private var artBase: CGFloat = UIScreen.main.bounds.height < 700 ? 168 : 190
    /// The screen's height above the buttons, and the three parts around the picture: the words above it, what's written
    /// under it on the card, and the numbers. Measured apart from the picture, so its own height never feeds back into them.
    @State private var room: CGFloat = 0
    @State private var head: CGFloat = 0
    @State private var note: CGFloat = 0
    @State private var tail: CGFloat = 0
    /// The three numbers alone, without the year's goal under them.
    @State private var counts: CGFloat = 0
    /// The picture takes the room a short visit leaves, so the card and its numbers end just above the button. A long visit
    /// keeps the usual height and scrolls.
    /// On a short phone it gives up a little instead, when that's all it takes to show the numbers whole.
    private var artHeight: CGFloat {
        // The rows under it grow as you fill them in, and the picture stays put.
        // Lower on a short phone, so the rows you can fill in are all on the first screen.
        if quick != nil { return UIScreen.main.bounds.height < 700 ? 128 : artBase }
        guard room > 0, head > 0, note > 0, tail > 0 else { return artBase }
        let short = UIScreen.main.bounds.height < 700
        let all = (room - head - note - tail - 40).rounded(.down)
        // The goal can be scrolled to on a short phone. Numbers cut off from their words can't be read.
        let spare = short && all < artBase * 0.65 && counts > 0 ? min(artBase, (room - head - note - counts - 40).rounded(.down)) : all   // 40: 8 over the words, 16 over the card, 8 each side of the picture
        // A short phone gives up more: the ask for alerts (NudgeAsk) and what the critics said each take a row there.
        return spare >= artBase ? min(340, spare) : spare >= artBase * (short ? 0.65 : 0.78) ? spare : artBase
    }

    /// A short phone with plenty on the card: the numbers need the room. The verdict's own words were under the slider a moment ago.
    private var tight: Bool { UIScreen.main.bounds.height < 700 && !type.isAccessibilitySize && entries.count >= 3 }

    private enum Stage: Int, Comparable {
        case start, card, badge, words, numbers, done
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    /// The visit as it is now: on a quick log it grows while the card is up.
    private var live: Visit { quick == nil ? visit : store.visits.first { $0.id == visit.id } ?? visit }
    private var place: Place { live.place }
    private var low: Bool { VibeWords.low(live.rating) }
    /// The visit's photos, any added from here, and those that came in after it was logged.
    private var files: [String] {
        // Photos come and go on a quick log, so only what's on it now counts.
        if quick != nil { return live.photoFiles }
        let known = visit.photoFiles + added
        return known + (store.visits.first { $0.id == visit.id }?.photoFiles ?? []).filter { !known.contains($0) }
    }
    private var shown: Visit {
        var v = live
        v.photoFiles = files
        if let cover, let i = v.photoFiles.firstIndex(of: cover), i > 0 { v.photoFiles.remove(at: i); v.photoFiles.insert(cover, at: 0) }
        return v
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                top
                Group {
                    PosterText(news.title, step: UIScreen.main.bounds.height < 700 ? .title : .large).accessibilityAddTraits(.isHeader)
                    if !tight || line != visit.rating.line { Balanced { Text(line).font(.system(.body)).opacity(0.92) }.padding(.top, 8) }
                }
                .opacity(stage >= .words ? 1 : 0)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { head = $0 }
                // Solid from its first frame: it comes up from below the screen, never through a fade.
                card.padding(.top, 16)
                    // Moves as one piece: nothing inside it lags behind on the way up.
                    .geometryGroup()
                    .offset(y: stage >= .card ? dip : UIScreen.main.bounds.height)
                VStack(alignment: .leading, spacing: 0) {
                numbers.padding(.top, tight ? 12 : 20)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { counts = $0 }
                    .opacity(stage >= .numbers ? 1 : 0)
                // A new place this year, with a goal set: "Spot 9 of 27", or the goal itself.
                if result.firstTime {
                    YearGoalMoment(visit: visit, go: stage >= .done).padding(.top, 20).opacity(stage >= .numbers ? 1 : 0)
                }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tail = $0 }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin)
            .padding(.top, 8)
            .readableColumn()
        }
        // Already without the clock and the buttons: taking the insets off as well counted them twice.
        .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.height.rounded(.down) } action: { _, h in room = h }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        // Off the very top, so what scrolls stops below the clock instead of running through it.
        .padding(.top, 1)   // design-ok: only to end the scroll view below the clock
        .safeAreaInset(edge: .bottom) { buttons }
        .foregroundStyle(Ember.paper)
        .background { light }
        // Deep colour behind cream words in both modes, so the clock is light.
        .preferredColorScheme(.dark)
        // Undo waits while this is up. The share page covers it without closing it.
        .onAppear { store.holdUndo() }
        .onDisappear { if !sharing { store.releaseUndo() } }
        // Put away without Done: whoever's on it is told now, not whenever Chili is opened next.
        .onChange(of: phase) { _, p in if p == .background { tell() } }
        .sheet(item: $editing, onDismiss: edited) { f in LogVisitView(place: f.visit.place, editing: f.visit, splitting: f.splitting).environmentObject(store).chosenAppearance() }
        .fullScreenCover(isPresented: $sharing) { ShareComposer(content: posterContent).chosenAppearance() }
        // Whoever shows this screen does it from outside a NavigationStack: iOS refreshes what's in there as the picker opens.
        .sheet(isPresented: $picking) { OnePhoto { picked in
            picking = false
            switch picked {
            case .none: break
            case .failed: withAnimation(Weight.fade) { failed = true }
            case .photo(let data): Task { await add(data) }
            }
        }.ignoresSafeArea() }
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

    // MARK: Behind it all

    private var light: some View {
        GeometryReader { g in
            let origin = g.frame(in: .global).origin
            ZStack {
                KindLight(kind: place.experience, words: CGRect(x: 0, y: 48, width: g.size.width, height: 200))
                if waving {
                    // One soft ring of warmer light, out from the verdict and gone.
                    Circle()
                        .fill(RadialGradient(colors: [.clear, Ember.glow.opacity(0.7), .clear], center: .center, startRadius: 120, endRadius: 300))
                        .frame(width: 600, height: 600)
                        .scaleEffect(0.2 + wave * 2.6)
                        .opacity(1 - wave)
                        .position(x: badgeAt.x - origin.x, y: badgeAt.y - origin.y)
                }
                if fire { VerdictBurst(from: CGPoint(x: badgeAt.x - origin.x, y: badgeAt.y - origin.y)) }
                if visit.rating == .never { Color.black.opacity(stage >= .badge ? 0.2 : 0) }
            }
        }
        .clipped()
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    // MARK: Words

    private var top: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                logged.fixedSize()
                if quick == nil { Spacer(minLength: 16) }
                Text(when).fixedSize()
                if let quick { Spacer(minLength: 0); undoButton(quick) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) { logged; Text(when) }
                if let quick { Spacer(minLength: 0); undoButton(quick) }
            }
        }
        .font(.system(.subheadline)).opacity(0.9)
        .padding(.bottom, 16)
    }
    private func undoButton(_ q: Quick) -> some View {
        Button("Undo") { if !closed { closed = true; q.undo() } }
            .font(.system(.body, weight: .semibold)).fixedSize().tapTarget().buttonStyle(.pressable)
    }
    private var logged: some View {
        HStack(spacing: 8) { Image(systemName: "checkmark").font(.system(.footnote, weight: .bold)); Text("Logged") }
            .accessibilityElement(children: .combine)
    }
    /// "Monday dinner", or the date when it was more than a week ago.
    private var when: String {
        let d = live.visitDate, recent = Date.now.timeIntervalSince(d) < 6 * 86_400
        let day = d.formatted(recent ? .dateTime.weekday(.wide) : .dateTime.day().month(.wide))
        let m = loc(live.moment).lowercased()
        return m.isEmpty ? day : String(localized: "moment.when", defaultValue: "\(day) \(m)", comment: "Monday dinner: a day, then a time of day")
    }

    // MARK: The card

    private var card: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpotHero(place: place, detail: place.kindLine, own: ownPhoto, step: ownStep, clearing: 88)
                .frame(height: artHeight)
                .clipShape(Corner.shape(Corner.hero - 8))
                .padding(8)
                .accessibilityElement(children: .ignore).accessibilityLabel("\(place.name). \(place.kindLine)")
            VStack(alignment: .leading, spacing: 0) {
                Text(live.rating.word).typo(.section)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.trailing, 88).padding(.top, 8).padding(.bottom, 12)   // design-ok: clears the badge
                ForEach(Array(entries.enumerated()), id: \.element.id) { i, e in
                    VStack(alignment: .leading, spacing: 0) {
                        Hairline()
                        row(e)
                    }
                    .opacity(rows > i || quick != nil && stage == .done ? 1 : 0)
                }
                if let quick {
                    MomentExtras(visitID: visit.id, change: quick.change, seen: $seen) { splits in opened = live; editing = Full(visit: live, splitting: splits) }
                        .opacity(stage >= .words ? 1 : 0)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { note = $0 }
        }
        .foregroundStyle(Ember.ink)
        .background(Ember.paper)
        .clipShape(Corner.shape(Corner.hero))
        .overlay(alignment: .topTrailing) {
            badge.padding(.trailing, 16).offset(y: artHeight + 8 - 36)
        }
        // Cream paper day and night.
        .environment(\.colorScheme, .light)
    }

    private var badge: some View {
        RatingMark(rating: live.rating, size: 64)
            .padding(4).background(Circle().fill(Ember.paper))
            .onGeometryChange(for: CGPoint.self) { let f = $0.frame(in: .global); return CGPoint(x: f.midX, y: f.midY) } action: { badgeAt = $0 }
            .scaleEffect(stage >= .badge ? 1 : landing.from)
            .offset(y: stage >= .badge ? 0 : landing.drop)
            .opacity(stage >= .badge ? 1 : 0)
            .accessibilityHidden(true)
    }

    private struct Entry: Identifiable {
        enum Kind { case value(String), note(String), covers, photo, critics(String) }
        let id: String
        var label = ""
        let kind: Kind
    }

    /// Only what was put in, in the order you'd tell it.
    private var entries: [Entry] {
        var out: [Entry] = []
        let visit = live, quick = self.quick != nil
        let had = visit.orderItems.map(\.label)
        // On a quick log these four have rows of their own, to fill in.
        if quick {} else if !had.isEmpty { out.append(.init(id: "had", label: String(localized: "You had"), kind: .value(Outing.list(had)))) }
        else if let o = visit.answer("order"), !o.isEmpty { out.append(.init(id: "had", label: String(localized: "You had"), kind: .value(o))) }
        if !quick, let c = visit.answer("cost"), !c.isEmpty { out.append(.init(id: "paid", label: String(localized: "You paid"), kind: .value(Money.shown(c, country: visit.place.country)))) }
        // The headline has already said who, when it could name them all.
        let came = store.companyNames(visit)
        if !quick, !came.isEmpty, !(news.kind == .night && came.count <= 2) {
            out.append(.init(id: "with", label: String(localized: "With"), kind: .value(Outing.list(came))))
        }
        if !visit.vibes.isEmpty { out.append(.init(id: "was", label: String(localized: "It was"), kind: .value(visit.vibes.map { loc($0) }.joined(separator: ", ")))) }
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
        if shown.photoFiles.count > 1 { out.append(.init(id: "covers", kind: .covers)) }
        if !quick, shown.photoFiles.isEmpty { out.append(.init(id: "photo", label: String(localized: "Photo"), kind: .photo)) }
        return out
    }

    /// Only when you answered "Which one wins?" for this spot, and the headline isn't already the ranking.
    private var ranking: String? {
        guard result.compared, let s = frozen?.standing, s.list.count >= 3, news.kind != .favourite, news.kind != .topThree else { return nil }
        return RankLine.make(place.experience, pos: s.pos, of: s.list.count, country: s.country)
    }

    @ViewBuilder private func row(_ e: Entry) -> some View {
        switch e.kind {
        case .value(let v): pair(e.label) { Text(v).multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing) }
        case .note(let t): Text(t).font(.system(.body)).fixedSize(horizontal: false, vertical: true).padding(.vertical, 12)
        case .covers: covers.padding(.vertical, 12)
        case .critics(let v):
            Button { toCritics = true } label: {
                pair(e.label) { Text(v).fontWeight(.semibold).foregroundStyle(guides == 0 ? Ember.ink : Ember.link).multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing) }.contentShape(Rectangle())
            }
            .buttonStyle(.row).accessibilityIdentifier("moment.critics")
        case .photo where coming > 0:
            pair(e.label) { ProgressView().accessibilityLabel("Loading") }
        case .photo:
            Button { picking = true } label: {
                pair(e.label) { Text("Add one").fontWeight(.semibold).foregroundStyle(Ember.link) }.contentShape(Rectangle())
            }
            .buttonStyle(.row)
            if failed {
                Text("That photo couldn't be added. Try another.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 12).transition(.opacity)
            }
        }
    }
    @ViewBuilder private func pair(_ label: String, @ViewBuilder _ value: () -> some View) -> some View {
        let v = value().fixedSize(horizontal: false, vertical: true)
        Group {
            if type.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { Text(label).foregroundStyle(Ember.ink2); v }.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 24) {
                    Text(label).foregroundStyle(Ember.ink2).fixedSize()
                    v.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
        .font(.system(.body))
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var ownPhoto: UIImage? { shown.photoFiles.first.flatMap { PhotoCache.large($0) } }
    /// The name at 30 over a photo, 56 on its own. A step up in a taller picture, where it fits.
    private var ownStep: SpotHero.Steps {
        artHeight > artBase + 40 ? .init(photo: .large, plain: .poster) : .init(photo: .title, plain: artHeight < artBase * 0.78 ? .title : .hero)
    }

    /// Several photos: tap the one that leads.
    private var covers: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pick the cover").font(.system(.body)).foregroundStyle(Ember.ink2)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(files.enumerated()), id: \.element) { i, f in
                        let on = f == (cover ?? files[0])
                        Button { withAnimation(Weight.fade) { cover = f }; store.setCover(f, of: visit.id) } label: {
                            Color.clear.overlay { if let img = PhotoCache.large(f) { Image(uiImage: img).resizable().scaledToFill() } }
                                .frame(width: 56, height: 56)
                                .clipShape(Corner.shape(Corner.small))
                                .overlay(Corner.shape(Corner.small).strokeBorder(Ember.ink, lineWidth: on ? 3 : 0))
                                .opacity(on ? 1 : 0.75)
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Photo \(i + 1)").accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func add(_ data: Data) async {
        withAnimation(Weight.fade) { failed = false }
        guard let img = await PhotoLoad.image(data), let file = await Task.detached(priority: .userInitiated, operation: { Photos.save(img) }).value else {
            withAnimation(Weight.fade) { failed = true }
            return
        }
        var v = store.visits.first { $0.id == visit.id } ?? visit
        v.photoFiles.append(file)
        store.log(v, rankPosition: nil)
        withAnimation(Weight.settle) { added.append(file) }
    }

    // MARK: Numbers

    private struct Stat: Identifiable { let id: String; let n: Int; let from: Int; let words: (Int) -> String }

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
        var out = [all]
        if !c.name.isEmpty, inCity != all.n || all.n < 3 { out.append(city) }
        #if DEBUG
        // -mStats 1…3 and -mCity "…": the row with fewer numbers, or a long city name.
        if let m = Launch.value("-mCity") { out = [all, Stat(id: "city", n: inCity, from: inCity - new) { String(localized: "\($0) in \(m)") }] }
        #endif
        for s in here >= 3 ? [times, area, kind] : result.newArea || areas >= kinds ? [area, kind] : [kind, area] where out.count < 3 && s.n > 0 { out.append(s) }
        #if DEBUG
        if let n = Launch.value("-mStats").flatMap(Int.init) { return Array(out.prefix(n)) }
        #endif
        return out
    }

    /// Equal columns across exactly the card's width, everything centred, a hairline on each boundary.
    @ViewBuilder private var numbers: some View {
        let list = stats
        if type.isAccessibilitySize {
            VStack(spacing: 24) { ForEach(list) { stat($0) } }.frame(maxWidth: .infinity)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                ForEach(list) { stat($0).padding(.horizontal, 8).frame(maxWidth: .infinity) }
            }
            .overlay {
                GeometryReader { g in
                    ForEach(1..<max(list.count, 1), id: \.self) { i in
                        Rectangle().fill(Ember.paper.opacity(0.25)).frame(width: 1, height: g.size.height)
                            .position(x: g.size.width * CGFloat(i) / CGFloat(list.count), y: g.size.height / 2)
                    }
                }
            }
        }
    }
    private func stat(_ s: Stat) -> some View {
        let n = stage >= .numbers ? s.n : s.from
        return VStack(spacing: 4) {
            Text("\(n)").typo(.large).lineLimit(1).minimumScaleFactor(0.6).contentTransition(.numericText(value: Double(n)))
                .offset(x: inkShift(s.n))
            Text(Self.label(s.words(s.n), n: s.n)).font(.system(.subheadline)).opacity(0.9)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(s.words(s.n))
    }
    /// "7 in Washington, D.C." without its number: "in Washington, D.C."
    private static func label(_ words: String, n: Int) -> String {
        var t = words
        for d in [n.formatted(), "\(n)"] { if let r = t.range(of: d) { t.removeSubrange(r); break } }
        return t.trimmingCharacters(in: .whitespaces)
    }
    /// A 1 carries more empty room on one side than the other: moved so the digits you see are what's centred.
    private func inkShift(_ n: Int) -> CGFloat {
        let font = TypoStep.large.uiFont(UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(type)))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: n.formatted(), attributes: [.font: font, .kern: TypoStep.large.tracking]))
        let ink = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        return CTLineGetTypographicBounds(line, nil, nil, nil) / 2 - ink.midX
    }

    // MARK: Buttons

    private var buttons: some View {
        VStack(spacing: 4) {
            // Just me: nothing here asks you to show it to anyone.
            if live.isJustMe {
                Button(action: finish) { mainLabel(String(localized: "Done")) }.buttonStyle(.pressable)
            } else {
                // It talks about friends, so never after a visit you kept to yourself.
                NudgeAsk()
                // Side by side on a short phone, which leaves the card a whole button's height.
                let beside = UIScreen.main.bounds.height < 700 && !type.isAccessibilitySize
                let pair = beside ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(spacing: 4))
                pair {
                    Button { sharing = true } label: { mainLabel(low ? store.friends.isEmpty ? String(localized: "Share it") : String(localized: "Warn your friends") : String(localized: "Show it off")) }.buttonStyle(.pressable)
                    Button(action: finish) {
                        Text("Done").font(.system(.body, weight: .semibold)).frame(maxWidth: beside ? 96 : .infinity, minHeight: 50).contentShape(Rectangle())
                    }
                    .buttonStyle(.pressable)
                }
            }
        }
        // Its own height always: at the largest text the pill was squashed to fit.
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, UIScreen.main.bounds.height < 700 ? 12 : 4)
        .readableColumn()
        .background {
            // The foot of the light, darkened with the rest of the screen for a Never.
            let foot = visit.rating == .never ? place.experience.deep.mix(with: .black, by: 0.2) : place.experience.deep
            // Whatever scrolls under it has faded out completely 8 points before it reaches the button.
            VStack(spacing: 0) {
                LinearGradient(stops: [.init(color: foot.opacity(0), location: 0), .init(color: foot.opacity(0.85), location: 0.6), .init(color: foot, location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 24)
                foot
            }
                .ignoresSafeArea()
        }
        // On a quick log you can leave at once: the verdict is all you came to say.
        .opacity(stage >= (quick == nil ? .done : .card) ? 1 : 0)
    }
    private func mainLabel(_ t: String) -> some View {
        Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(place.experience.deep)
            .frame(maxWidth: .infinity, minHeight: 54).background(Ember.paper, in: Capsule())
    }

    // MARK: Closing it

    private func finish() {
        guard !closed else { return }
        closed = true
        tell()
        // Asked on the way out, not over what's being added.
        if quick != nil, ReviewAsk.due(rating: live.rating, logs: store.visits.count) { ReviewAsk.asked(); requestReview() }
        onDone()
    }

    /// Sends who came. Only here, so a face tapped by mistake never tells anybody.
    private func tell() {
        guard quick != nil, let v = store.visits.first(where: { $0.id == visit.id }), !v.isJustMe, !seen.ids.isEmpty || !seen.names.isEmpty else { return }
        guard !v.withIds.isEmpty || v.outingId != nil || store.sharedPartWaiting(v.id) else { return }
        store.shareOuting(v.id)
        seen = ([], [])
        if !v.withIds.isEmpty { PastVisits.shared.offerAfterTagging(v.withIds) }
    }

    /// Back from the full card: the verdict may be another one, or the visit gone.
    private func edited() {
        guard store.visits.contains(where: { $0.id == visit.id }) else {
            // Deleted there, with an Undo of its own.
            store.dropHeldUndo()
            closed = true; onDone()
            return
        }
        // The form sends who came itself. The same people as when it opened may be a Cancel, and then they've still to be
        // told on the way out; telling them twice changes nothing.
        if let o = opened, live.with != o.with || live.withIds != o.withIds { seen = ([], []) }
        let s = store.standing(of: place, place.experience)
        withAnimation(Weight.fade) { frozen = (s, work(s)) }
        rows = entries.count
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
            rating: live.rating, firstTime: result.firstTime, newOutlet: result.newOutlet, spotNumber: result.spotNumber,
            newArea: result.newArea, area: place.area, city: c.name, spotsInCity: store.spots(in: c), experience: place.experience,
            rankPos: s?.pos, rankedCount: s?.list.count ?? 0, rankedIn: s?.country,
            here: store.visits(at: place).filter { $0.id != visit.id }.count + 1,
            moment: live.moment, with: store.companyNames(live), vibes: live.vibes))
    }

    /// The line under the headline. A visit only you can see isn't told to tell everyone.
    private var line: String { visit.isJustMe && news.kind == .night ? String(localized: "This one's just for you.") : news.sub }

    private var posterContent: ShareCardContent { ShareCardContent.make(place: place, visit: shown, store: store, compared: result.compared) }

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
        return YearGoal.shared.goal(year) == spots.count && spots.contains { $0.id == visit.id }
    }

    private func play() async {
        // Once. Coming back from the photo picker or the share screen isn't a second landing.
        guard stage == .start, frozen == nil else { return }
        // Only when it's known already: a row that came in later would move everything under it.
        #if !APPCLIP
        if Critics.shared.say(visit) != nil { guides = Critics.shared.answer(place)?.lists.count }
        #endif
        let s = store.standing(of: place, place.experience)
        frozen = (s, work(s))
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
        if quick == nil, ReviewAsk.due(rating: visit.rating, logs: store.visits.count) {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled, !sharing else { return }
            ReviewAsk.asked()
            requestReview()
        }
    }
}

/// Apple's photo picker, one picture.
private struct OnePhoto: UIViewControllerRepresentable {
    /// Closed without one, one that wouldn't open, or its data.
    enum Picked { case none, failed, photo(Data) }
    var done: (Picked) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> PHPickerViewController {
        var c = PHPickerConfiguration()
        c.filter = .images; c.selectionLimit = 1
        let v = PHPickerViewController(configuration: c)
        v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: PHPickerViewController, context: Context) {}
    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let done: (Picked) -> Void
        init(done: @escaping (Picked) -> Void) { self.done = done }
        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard let p = results.first?.itemProvider else { done(.none); return }
            guard p.hasItemConformingToTypeIdentifier("public.image") else { done(.failed); return }
            let done = self.done
            p.loadDataRepresentation(forTypeIdentifier: "public.image") { data, _ in DispatchQueue.main.async { done(data.map { .photo($0) } ?? .failed) } }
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
