#if !APPCLIP
import SwiftUI
import StoreKit

// MARK: - Chili Pro's screens: the offer, the finish picker, and the welcome

extension Text {
    /// Big words set close together. The last letter of a line keeps its own room: closed up like the rest, the text is
    /// measured narrower than it's drawn, and the last letter loses its right edge.
    init(tight s: String, _ by: CGFloat) {
        var a = AttributedString()
        for (i, c) in s.enumerated() {
            let next = s.dropFirst(i + 1).first
            var one = AttributedString(String(c))
            if let next, next != "\n" { one.tracking = by }
            a += one
        }
        self.init(a)
    }
}

/// "Pro", small, beside something it unlocks.
struct ProPill: View {
    var body: some View {
        Text(verbatim: "Pro").scaledFont(13, .bold, cap: 1.5).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Ember.yes, in: Capsule())
            .fixedSize()
            .accessibilityLabel("Chili Pro")
    }
}

/// A finish as a bare card: its art, the wordmark, and its name.
private struct FinishPlate: View {
    let key: String
    var showsName = true
    var corner: CGFloat = 20
    /// The metal one, as it is with Pro.
    var solid = true
    var body: some View {
        let f = CardWear.finish(key, own: nil, card: nil)
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Color.clear
            .aspectRatio(MetalCard.ratio, contentMode: .fit)
            .overlay {
                CardArt(key: key, finish: f, solid: solid)
            }
            .overlay(alignment: .top) {
                if showsName {
                    HStack {
                        CardLogo(ink: f.ink, pro: solid ? 1 : 0)
                        Spacer()
                        Text(CardWear.name(key)).font(.system(size: 13, weight: .semibold)).foregroundStyle(f.sub)
                    }
                    .padding(.horizontal, 20).padding(.top, 12)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// The offer. Opened by tapping something Pro, and by itself right after setup (see RootView) and now and then (see ProNudge).
struct ChiliProView: View {
    /// Straight after buying: put on the finish or the icon they were looking at.
    var onBought: () -> Void = {}
    /// Opened from the finish picker, "Next: your card" goes back to it.
    var fromPicker = false
    /// Opened on the way to something (a pick): once bought it closes, and that carries on.
    var carriesOn = false
    /// What they were after, for the count of what sells Pro.
    var from: ProFrom = .other
    @ObservedObject private var pro = Pro.shared
    /// 25% off for having brought three friends.
    @ObservedObject private var friends = FriendsOffer.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var size
    private enum Step { case offer, moment, welcome, finishes }
    @State private var step: Step = Launch.has("-proWelcome") ? .welcome : .offer
    @State private var picked = Pro.yearlyID
    @State private var busy = false
    @State private var asked = false
    @State private var restored = false
    @State private var canRemind = false
    @State private var problem: String?

    /// An iPhone SE: everything a little closer together, so it all fits.
    private var short: Bool { UIScreen.main.bounds.height < 700 }
    /// Text too big for the prices to stay pinned: the whole page scrolls instead.
    private var flows: Bool { size.isAccessibilitySize || short && size > .xLarge }
    private var plan: Pro.Plan? { pro.plans.first { $0.id == picked } ?? pro.plans.first }

    var body: some View {
        Group {
            switch step {
            case .offer: if pro.notSold, pro.plans.isEmpty { elsewhere } else { offer }
            case .moment:
                GoingProView(kind: .bought, button: after) { _ in
                    if carriesOn || fromPicker { dismiss() } else { withAnimation(Weight.fade) { step = .welcome } }
                }
            case .welcome: ProWelcome { if fromPicker { dismiss() } else { withAnimation(Weight.fade) { step = .finishes } } }
            case .finishes: FinishPicker()
            }
        }
        .overlay(alignment: .topLeading) {
            if step == .offer || step == .welcome {
                // Not CloseButton: outside a toolbar iOS 26 draws that as the word.
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40) { dismiss() }
                    .padding(.leading, Theme.margin).padding(.top, 8).disabled(busy)
            }
        }
        .background(Ember.char.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(busy)
        .task { if step == .offer { ProNudge.shared.priceShown(); if from != .open { ProSeen.count(.seen, from: from) } } }
        .task { await friends.load(); if friends.shows { ProNudge.shared.discountShown() } }
        .task { canRemind = await Pro.canRemind(); if pro.plans.isEmpty { await pro.loadPlans() } }
        // Bought here, restored, or a yes to Ask to Buy that came in while this was open.
        .onChange(of: pro.active) { _, on in
            guard on, step == .offer else { return }
            // Whatever went wrong before it came through no longer matters, and would keep this screen from closing.
            problem = nil
            onBought()
            // Pro they already had, back on this phone, is no surprise.
            guard !restored else {
                Haptics.unlocked()
                if carriesOn { dismiss() } else { withAnimation(Weight.fade) { step = .welcome } }
                return
            }
            GoingPro.shared.saw(.bought)
            withAnimation(Weight.fade) { step = .moment }
        }
        .alert("Chili Pro", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    /// The moment's one button: back to what they were buying.
    private var after: String {
        guard carriesOn else { return fromPicker ? String(localized: "Back to your card") : String(localized: "Choose your card and icon") }
        return switch from {
        case .trip: String(localized: "Back to my trip")
        case .picks: String(localized: "Get my pick")
        case .guide: String(localized: "Back to the guide")
        case .ask: String(localized: "Show me the answer")
        case .receipt: String(localized: "Read my receipt")
        case .list: String(localized: "Name my list")
        case .hottakes: String(localized: "Show me")
        default: String(localized: "Carry on")
        }
    }

    /// Nothing to buy in their country, so nothing is held back either. Whoever bought it elsewhere can still bring it over.
    private var elsewhere: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Everything is free in your country for now").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("pro.elsewhere")
                Text("Chili Pro isn't on sale in your country yet. Until it is, trips, Ask Chili, picks and your guide have no limits here.")
                    .font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Button("Restore") { Task { busy = true; restored = true; problem = await pro.restore(); restored = pro.active; busy = false } }
                    .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink2).frame(minHeight: 44).disabled(busy)
            }
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.margin).padding(.top, 64).padding(.bottom, 24).readableColumn()   // design-ok: under the close button
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// No empty stretch between the words and the prices: a tall iPhone has Pro's photo above the words, which stand right on the
    /// prices; a small one spreads its lines over the room there is.
    private var offer: some View {
        GeometryReader { g in
            let room = g.size.height, big = flows
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if !short, !big { photo(under: g.safeAreaInsets.top) }
                    Text(friends.redeem != nil ? "Your 25% off is ready" : "Pick your Pro.").typo(.large).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                        // design-ok: beside the close button on a small iPhone, under it on the rest
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: short ? 40 : nil).padding(.leading, short ? 52 : 0).padding(.top, short ? 8 : big ? 64 : 0)
                    perks.padding(.top, short ? 12 : 16)
                    if short || big { nearly.padding(.top, 12) }
                    if big { tiles.padding(.top, 20); buy.padding(.top, 24) }
                }
                .padding(.bottom, short ? 8 : 16)
                // As wide as the prices under it, or the words sit in the middle on a wide iPhone.
                .frame(maxWidth: .infinity, minHeight: big ? nil : room, alignment: .topLeading)
                .padding(.horizontal, Theme.margin)
                .readableColumn()
            }
            .scrollClipDisabled()
        }
        .scrollBounceBehavior(.basedOnSize)
        // The prices and the button are always in view, pinned under the page, except at the largest text sizes, where it would cover it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !flows {
                VStack(spacing: short ? 12 : 20) { tiles; buy }.padding(.horizontal, Theme.margin).padding(.top, 12).readableColumn().background(Ember.char.ignoresSafeArea())
            }
        }
    }

    /// What brought them here comes first, when it isn't one of the big four.
    private var lead: String? {
        switch from {
        case .receipt: String(localized: "Every receipt read for you")
        case .list: String(localized: "As many lists as you like")
        case .filter: String(localized: "Filters that work together")
        case .past: String(localized: "Your past, further back than a year")
        case .tab: String(localized: "A tab with every friend, and whole trips settled")
        case .hottakes: String(localized: "Hot Takes any time of the year")
        case .calendar: String(localized: "Your calendar, for past visits and trips")
        default: nil
        }
    }

    private var perks: some View {
        var all = [String(localized: "Trip plans made for you"), String(localized: "Ask Chili as often as you like")]
        if let lead { all.insert(lead, at: 0) }
        if lead == nil || !short { all.append(String(localized: "As many picks as you like")) }
        if lead == nil, !short { all.append(String(localized: "Your calendar, for past visits and trips")) }
        all.append(String(localized: "Your own guide, metal cards, new icons"))
        if lead == nil, !short { all.append(String(localized: "No limit on receipts, lists or filters")) }
        let spread = short && !flows
        return VStack(alignment: .leading, spacing: spread ? 0 : 12) {
            ForEach(all, id: \.self) { t in
                perk(t)
                if spread { Spacer(minLength: 8).frame(maxHeight: 32) }
            }
        }
    }

    /// Whatever height is left over. Too little for a picture, and it's only the room under the close button.
    private func photo(under top: CGFloat) -> some View {
        Color.clear.frame(minHeight: 56).overlay {
            GeometryReader { g in
                // The words start on its dark end. As wide as the page, whatever the column is.
                let wide = UIScreen.main.bounds.width, tall = g.size.height + top + 40, whole = wide * 2868 / 1320
                if g.size.height > 96 {
                    Image("Photo-scallops").resizable().interpolation(.high).frame(width: wide, height: whole)
                        .offset(y: -min(max(0, whole * 0.36 - tall * 0.45), max(0, whole - tall)))
                        .frame(width: wide, height: tall, alignment: .top).clipped()
                        .overlay(LinearGradient(colors: [.black.opacity(0.3), .clear], startPoint: .top, endPoint: .center))
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .black.opacity(0.2), location: 0.84), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .position(x: g.size.width / 2, y: tall / 2 - top)
                }
            }
        }
        // It comes with the prices: before them its height isn't known yet.
        .opacity(pro.plans.isEmpty && pro.loading ? 0 : 1).animation(Weight.fade, value: pro.plans.isEmpty)
        .accessibilityHidden(true).allowsHitTesting(false)
    }

    private func perk(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Circle().fill(Ember.ember).frame(width: 7, height: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }.accessibilityHidden(true)
            Text(text).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// On the way to the friends discount.
    @ViewBuilder private var nearly: some View {
        if let o = friends.underway {
            HStack(spacing: 12) {
                FriendSlots(joined: o.joined, need: o.need, height: 28)
                Text("\(o.need - o.joined) more friends take 25% off.").font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        } else if friends.coming {
            HStack(spacing: 12) {
                FriendSlots(joined: 3, need: 3, height: 28)
                Text("You got 25% off. We'll send it to you soon.").font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }

    // MARK: Plans

    @ViewBuilder private var tiles: some View {
        if pro.plans.isEmpty {
            if pro.loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: size.isAccessibilitySize ? 96 : short ? 176 : 240)   // about the prices' own height, so the page stands still when they come
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text("The App Store isn't answering, so there's no price to show.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    TextLink(title: String(localized: "Try again"), chevron: false) { Task { await pro.loadPlans() } }.frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
            VStack(spacing: 12) {
                if let y = pro.plans.first(where: \.yearly) { year(y) }
                let others = pro.plans.filter { !$0.yearly }
                if !others.isEmpty { row { ForEach(others) { tile($0) } }.fixedSize(horizontal: false, vertical: true) }
                if !short, !size.isAccessibilitySize { nearly }
            }
            .sensoryFeedback(.selection, trigger: picked)
        }
    }

    /// The one to have: in the card's metal, and big.
    private func year(_ p: Pro.Plan) -> some View {
        let on = p.id == plan?.id
        let shape = RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)
        let mine = friends.redeem != nil
        let note = mine ? String(localized: "The usual price. Yours is a quarter less.") : [p.aMonth.map { String(localized: "\($0) a month.") }, p.trial ? p.free.note : nil].compactMap { $0 }.joined(separator: " ")
        return Button { picked = p.id } label: {
            VStack(alignment: .leading, spacing: 0) {
                let top = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(alignment: .top))
                top {
                    Text("Yearly").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink.opacity(0.85))
                    if !size.isAccessibilitySize { Spacer(minLength: 8) }
                    if let s = mine ? String(localized: "25% off your first year") : p.saves.map({ String(localized: "Save \($0)%") }) {
                        Text(s).font(.system(.footnote, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.6).foregroundStyle(Ember.wine).padding(.horizontal, 12).padding(.vertical, 4).background(Ember.cream, in: Capsule())
                    }
                }
                Text(tight: p.price, -1.2).font((short ? TypoStep.large : .hero).font).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.5).padding(.top, short ? 0 : 4)
                if !note.isEmpty { Text(note).font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.9)).padding(.top, 4).fixedSize(horizontal: false, vertical: true) }
            }
            .padding(.horizontal, 20).padding(.vertical, short ? 12 : 16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { g in
                    let w = g.size.width * 2.3
                    Image("Card-street-pro").resizable().interpolation(.high).frame(width: w, height: w / MetalCard.ratio).offset(x: -0.18 * w, y: -0.27 * w)
                        .frame(width: g.size.width, height: g.size.height, alignment: .topLeading).clipped()
                        .overlay(LinearGradient(colors: [Color.black.opacity(0.75), Color.black.opacity(0.15)], startPoint: .leading, endPoint: .trailing))
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(on ? Ember.cream : Ember.line, lineWidth: on ? 2.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func tile(_ p: Pro.Plan) -> some View {
        let on = p.id == plan?.id
        let shape = RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)
        return Button { picked = p.id } label: {
            VStack(alignment: .leading, spacing: short ? 0 : 4) {
                Text(p.lifetime ? "For good" : "Monthly").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink.opacity(0.85))
                Text(p.price).typo(.section).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
                Text(p.lifetime ? String(localized: "pay once") : p.trial ? p.free.note : String(localized: "every month")).font(.system(.footnote)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 16).padding(.vertical, short ? 8 : 12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(Ember.ink.opacity(0.055)))
            .overlay(shape.strokeBorder(on ? Ember.cream : Ember.line, lineWidth: on ? 2.5 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var buy: some View {
        VStack(spacing: 8) {
            if asked {
                Text("Asked. Pro turns on by itself once they say yes.").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 52)
            } else if let plan {
                EmberButton(title: word(plan), height: 52) { Task { await buy(plan) } }
                    .disabled(busy).accessibilityIdentifier("pro.buy")
                Text(terms(plan)).font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let links = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 24))
            links {
                Button("Restore") { Task { busy = true; restored = true; problem = await pro.restore(); restored = pro.active; busy = false } }.frame(minHeight: 44).disabled(busy)
                Link("Terms", destination: Self.termsURL).frame(minWidth: 44, minHeight: 44)
                Link("Privacy", destination: AppConfig.apiBase.appendingPathComponent("privacy")).frame(minHeight: 44)
            }
            .font(.system(.footnote, weight: .semibold)).tint(Ember.ink2).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity)
    }
    /// Apple's standard licence.
    /// Chili's own; they lead to Apple's licence, which applies too.
    static let termsURL = AppConfig.apiBase.appendingPathComponent("terms")

    /// The button says what the chosen plan does.
    private func word(_ p: Pro.Plan) -> String {
        if p.yearly, friends.redeem != nil { return String(localized: "Get the yearly plan") }
        return p.trial ? p.free.button : p.lifetime ? String(localized: "Keep it for good") : p.yearly ? String(localized: "Get the yearly plan") : String(localized: "Start for \(p.price)")
    }
    private func terms(_ p: Pro.Plan) -> String {
        if p.yearly, friends.redeem != nil { return String(localized: "Apple shows your exact price before you pay. After the first year, \(p.price) a year.") }
        if p.trial {
            let until = p.free.ends.formatted(.dateTime.day().month(.wide))
            return (p.yearly ? String(localized: "Free until \(until), then \(p.price) a year.") : String(localized: "Free until \(until), then \(p.price) a month.")) + " " + (canRemind ? String(localized: "We'll remind you before then.") : String(localized: "Change your mind any time."))
        }
        if p.lifetime { return String(localized: "\(p.price) once. It never renews.") }
        return p.yearly ? String(localized: "\(p.price) a year. Change your mind any time.") : String(localized: "\(p.price) a month. Change your mind any time.")
    }

    private func buy(_ p: Pro.Plan) async {
        guard !busy else { return }
        // Apple's own sheet, at the lower price. What's bought there comes in by itself (Pro.start).
        if p.yearly, let link = friends.redeem { openURL(link); return }
        guard let product = p.product else {
            #if DEBUG
            pro.buyDemo()
            #endif
            return
        }
        busy = true
        defer { busy = false }
        do {
            switch await pro.finish(try await purchase(product, options: pro.purchaseOptions), from: from) {
            case .waiting: asked = true
            case .failed(let m): problem = m
            case .bought, .cancelled: break
            }
        } catch StoreKitError.userCancelled {
        } catch {
            problem = String(localized: "That didn't go through, and you haven't been charged. Try again in a moment.")
        }
    }
}

/// Bought: the six icons to try on straight away, then the card.
struct ProWelcome: View {
    var next: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                CurrentIcon().padding(.top, 48)
                Text("Choose your app icon").typo(.large).foregroundStyle(Ember.ember).multilineTextAlignment(.center)
                    .padding(.top, 24).accessibilityAddTraits(.isHeader)
                Text("Start with the icon on your Home Screen.").font(.system(.body)).foregroundStyle(Ember.ink2)
                    .multilineTextAlignment(.center).padding(.top, 8)
                AppIconPicker().padding(.top, 24)
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 24)
            .frame(maxWidth: .infinity)
            .readableColumn()
        }
        .safeAreaInset(edge: .bottom) {
            EmberButton(title: String(localized: "Next: your card"), action: next)
                .padding(.horizontal, Theme.margin).padding(.vertical, 12).readableColumn().background(Ember.char.ignoresSafeArea())
        }
    }
}

// MARK: - The finish picker

struct FinishPicker: View {
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var session = Session.shared
    @AppStorage(InviteLadder.finishKey) private var choice = ""
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var looking: String?
    @State private var offering = false

    private var own: String? { types.current?.key }
    private var worn: String { CardWear.worn(choice, own: own ?? "newcomer") }
    private var keys: [String] {
        let mine = own.map { [$0] } ?? []
        return (CardWear.hasFirst ? [CardWear.first] : []) + mine + (InviteLadder.hasScoville ? ["scoville"] : []) + CardFinish.typeKeys.filter { $0 != own && !(pro.notSold && locked($0)) }
    }
    /// As it would be if you wore it: the ones that come with Pro are metal.
    private func solid(_ k: String) -> Bool { pro.active || locked(k) }
    private func locked(_ k: String) -> Bool { !pro.active && k != own && k != "scoville" && k != CardWear.first }

    var body: some View {
        let key = looking ?? worn
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Choose how your card looks").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Group {
                        if let a = types.current {
                            MetalCard(a: a, name: session.user?.displayName ?? "", spots: Store.shared.spotCount, wearing: key, solid: solid(key))
                        } else { FinishPlate(key: key, solid: solid(key)) }
                    }
                    .id(key).transition(.opacity)
                    // Smaller on an iPhone SE, so the finishes to pick from are in view under it.
                    .frame(maxWidth: UIScreen.main.bounds.height < 700 ? 156 : 230).frame(maxWidth: .infinity)
                    HStack(spacing: 8) {
                        Text(CardWear.name(key)).typo(.section).foregroundStyle(Ember.ink)
                        if locked(key) { ProPill() }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: size.isAccessibilitySize ? 2 : 3), spacing: 16) {
                        ForEach(keys, id: \.self) { k in tile(k, on: k == key) }
                    }
                    if size.isAccessibilitySize { ownIsFree }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom) { action(key) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .toolbarBackground(Theme.ground, for: .navigationBar).toolbarBackground(.visible, for: .navigationBar)
        }
        .sensoryFeedback(.selection, trigger: looking)
        .task { await types.load() }
        .fullScreenCover(isPresented: $offering) {
            ChiliProView(onBought: { if let looking { pro.wear(looking) } }, fromPicker: true, from: .settings)
        }
    }

    private func tile(_ k: String, on: Bool) -> some View {
        Button { withAnimation(Weight.fade) { looking = k } } label: {
            VStack(spacing: 8) {
                FinishPlate(key: k, showsName: false, corner: 10, solid: solid(k))
                    .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(on ? Ember.ember : .clear, lineWidth: 2.5).padding(-4))
                Text(CardWear.name(k)).font(.system(.footnote, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ember.ink : Ember.ink2)
                    .multilineTextAlignment(.center).lineLimit(size.isAccessibilitySize ? nil : 2).minimumScaleFactor(0.8)
                if k == own { Text("Yours").font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker) }
                else if locked(k) { Text(verbatim: "Pro").font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.ink2) }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private func action(_ key: String) -> some View {
        VStack(spacing: 8) {
            if locked(key) {
                EmberButton(title: String(localized: "Use this card with Pro")) { offering = true }
            } else if key == worn {
                Label("On your card", systemImage: "checkmark.circle.fill").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink2)
                    .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                EmberButton(title: String(localized: "Use this card")) {
                    withAnimation(Weight.fade) { pro.wear(CardWear.choice(for: key, own: own)) }
                    Haptics.unlocked()
                }
            }
            if !size.isAccessibilitySize { ownIsFree }
        }
        .padding(.horizontal, Theme.margin).padding(.vertical, 12)
        .readableColumn()
        .background(Theme.ground.ignoresSafeArea())
    }

    @ViewBuilder private var ownIsFree: some View {
        if let own, !pro.active, worn != CardWear.first {
            Text("Your own finish, \(CardWear.name(own)), is always free.").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Profile

/// Profile's one row: the offer, or your subscription once you have it.
struct ProProfileRow: View {
    @ObservedObject private var pro = Pro.shared
    /// DEBUG `-demo -profile` with `-paywall`, `-proWelcome` or `-finishPicker`: opens straight on that screen.
    @State private var offering = false
    @State private var picking = false
    var body: some View {
        Group {
            if pro.active {
                NavigationLink { ProPage() } label: { EmberRowLabel(icon: "flame.fill", title: "Chili Pro", subtitle: String(localized: "Your finish, icon and subscription")) }
            } else {
                Button { offering = true } label: { EmberRowLabel(icon: "flame.fill", title: "Chili Pro", subtitle: String(localized: "Trips, Ask Chili, your guide and unlimited picks")) }
            }
        }
        .buttonStyle(.row)
        .fullScreenCover(isPresented: $offering) { ChiliProView(from: .settings) }
        .sheet(isPresented: $picking) { FinishPicker() }
        #if DEBUG
        .task {
            // Once You has finished opening: a screen asked for while it's still sliding up never shows.
            try? await Task.sleep(for: .seconds(1.5))
            // A slow Mac can take longer than that.
            let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first(where: \.isKeyWindow)
            for _ in 0..<40 {
                if let you = window?.rootViewController?.presentedViewController, !you.isBeingPresented, you.transitionCoordinator == nil { break }
                try? await Task.sleep(for: .seconds(0.25))
            }
            if Launch.once("-paywall") || Launch.once("-proWelcome") { offering = true }
            if Launch.once("-finishPicker") { picking = true }
        }
        #endif
    }
}

struct ProPage: View {
    @ObservedObject private var pro = Pro.shared
    @ObservedObject private var tally = ProTally.shared
    @State private var managing = false
    @State private var picking = false
    @State private var restoring = false
    @State private var note: String?
    @State private var keeping = false
    @Environment(\.purchase) private var purchase

    /// From a subscription to paid once.
    private func keep(_ p: Product) async {
        keeping = true
        defer { keeping = false }
        do {
            if case .failed(let m) = await pro.finish(try await purchase(p, options: pro.purchaseOptions), from: .settings) { note = m }
        } catch StoreKitError.userCancelled {
        } catch { note = String(localized: "That didn't go through, and you haven't been charged. Try again in a moment.") }
    }

    private var status: String {
        guard let c = pro.current else { return String(localized: "On your Chili account") }
        if c.lifetime { return String(localized: "Yours for good") }
        guard let d = c.expires?.formatted(date: .long, time: .omitted) else { return String(localized: "Active") }
        if !c.renews { return String(localized: "Ends \(d)") }
        return c.trial ? String(localized: "Free until \(d)") : String(localized: "Renews \(d)")
    }

    var body: some View {
        SettingsPage("Chili Pro", lead: tally.done.isEmpty ? nil : AnyView(ProFilmTile())) {
            Section {
                LabeledContent("Chili Pro", value: status)
                Button("Card finish") { picking = true }
                // Pro that came with the account has no subscription to manage.
                if let c = pro.current, !c.lifetime || c.stillPaying { Button("Manage subscription") { managing = true } }
                if let c = pro.current, !c.lifetime, let l = pro.plans.first(where: \.lifetime), let p = l.product {
                    Button { Task { await keep(p) } } label: { LabeledContent("Keep Pro for good", value: l.price) }.disabled(keeping)
                }
                Button { Task { restoring = true; note = await pro.restore(); restoring = false } } label: {
                    HStack { Text("Restore purchases"); if restoring { Spacer(); ProgressView() } }
                }
                .disabled(restoring)
            } footer: {
                Text(note ?? (pro.current?.stillPaying == true ? String(localized: "Pro is yours for good, but your subscription still renews. Cancel it in Manage subscription so you aren't charged again.") : pro.current?.lifetime == true ? String(localized: "Paid once. Nothing renews.") : nil) ?? String(localized: "If you stop, everything you've logged stays, trips too. Your card and icon go back to the usual ones."))
            }
            Section("App icon") { AppIconPicker() }
        }
        .task {
            ProTally.shared.read()
            let guides = GuideStore.shared
            await guides.load()
            if guides.loaded { ProTally.shared.guides(opened: guides.out.reduce(0) { $0 + $1.opens }) }
        }
        .sheet(isPresented: $picking) { FinishPicker() }
        .modifier(ManageProSheet(open: $managing, group: pro.groupID))
        .onChange(of: managing) { _, open in if !open { Task { await pro.refresh() } } }
    }
}
#endif
