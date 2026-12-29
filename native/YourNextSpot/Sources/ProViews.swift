#if !APPCLIP
import SwiftUI
import StoreKit

// MARK: - Chili Pro's screens: the offer, the finish picker, and the welcome

/// "Pro", small, beside something it unlocks.
struct ProPill: View {
    var body: some View {
        Text(verbatim: "Pro").scaledFont(12, .bold, cap: 1.5).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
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
    var body: some View {
        let f = CardWear.finish(key, own: nil, card: nil)
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        Color.clear
            .aspectRatio(MetalCard.ratio, contentMode: .fit)
            .overlay {
                CardArt(key: key, finish: f)
            }
            .overlay(alignment: .top) {
                if showsName {
                    HStack {
                        CardLogo(ink: f.ink)
                        Spacer()
                        Text(CardWear.name(key)).font(.system(size: 13, weight: .semibold)).foregroundStyle(f.sub)
                    }
                    .padding(.horizontal, 18).padding(.top, 13)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.35), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

/// The offer. Opened by tapping something Pro, and by itself only once, right after setup (see RootView).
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
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @Environment(\.dynamicTypeSize) private var size
    private enum Step { case offer, welcome, finishes }
    @State private var step: Step = Launch.has("-proWelcome") ? .welcome : .offer
    @State private var picked = Pro.yearlyID
    @State private var busy = false
    @State private var asked = false
    @State private var canRemind = false
    @State private var problem: String?

    /// An iPhone SE: one card instead of four, so all four perks fit above the price.
    private var short: Bool { UIScreen.main.bounds.height < 700 }
    private var plan: Pro.Plan? { pro.plans.first { $0.id == picked } ?? pro.plans.first }

    var body: some View {
        Group {
            switch step {
            case .offer: offer
            case .welcome: ProWelcome { if fromPicker { dismiss() } else { withAnimation(Weight.fade) { step = .finishes } } }
            case .finishes: FinishPicker()
            }
        }
        .overlay(alignment: .topTrailing) {
            if step != .finishes {
                // Not CloseButton: outside a toolbar iOS 26 draws that as the word.
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 40) { dismiss() }
                    .padding(.trailing, Theme.margin).padding(.top, 8).disabled(busy)
            }
        }
        .background(Ember.char.ignoresSafeArea())
        .sameInBothModes()
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(busy)
        .task { if step == .offer { ProSeen.count(.seen, from: from) } }
        .task { canRemind = await Pro.canRemind(); if pro.plans.isEmpty { await pro.loadPlans() } }
        // Bought here, restored, or a yes to Ask to Buy that came in while this was open.
        .onChange(of: pro.active) { _, on in
            guard on, step == .offer else { return }
            onBought()
            Haptics.unlocked()
            if carriesOn { dismiss() } else { withAnimation(Weight.fade) { step = .welcome } }
        }
        .alert("Chili Pro", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    private var offer: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                stack
                VStack(alignment: .leading, spacing: 8) {
                    (Text(verbatim: "Chili ").foregroundStyle(Ember.ink) + Text(verbatim: "Pro.").foregroundStyle(Ember.hotNight))
                        .font(Typo.display(44)).tracking(-1.4).accessibilityAddTraits(.isHeader)
                    Text("Your log, map and friends are always free.").font(.system(.body)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 4)
                VStack(spacing: 0) {
                    perk("dice", String(localized: "As many picks as you like, each with a vote behind it"))
                    perk("airplane", String(localized: "As many trips as you like"))
                    perk("creditcard", String(localized: "Every card finish, six more icons"))
                    perk("chart.bar", String(localized: "Your habits, year on year"), last: true)
                }
                .padding(.top, 12)
                if size.isAccessibilitySize { tiles.padding(.top, 20); buy.padding(.top, 24) }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 24)
            .readableColumn()
        }
        .scrollBounceBehavior(.basedOnSize)
        // The prices and the button are always in view, pinned under the page, except at the largest text sizes, where it would cover it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !size.isAccessibilitySize {
                VStack(spacing: 14) { tiles; buy }.padding(.horizontal, Theme.margin).padding(.top, 12).readableColumn().background(Ember.char.ignoresSafeArea())
            }
        }
    }

    /// Four finishes, one behind the other as in Wallet, the last fading into the page. On a small iPhone just the one.
    private var stack: some View {
        let keys = short ? ["cocktail"] : ["critic", "cafe", "gem", "cocktail"], step: CGFloat = 40
        return Color.clear.frame(height: short ? 70 : 214)
            .overlay(alignment: .top) {
                ZStack(alignment: .top) {
                    ForEach(Array(keys.enumerated()), id: \.offset) { i, k in
                        FinishPlate(key: k).shadow(color: .black.opacity(0.45), radius: 10, y: -4).offset(y: step * CGFloat(i))
                    }
                }
                // As tall as its width asks, past the bottom of the frame, where the mask fades it out.
                .fixedSize(horizontal: false, vertical: true)
            }
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.6), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
        .padding(.top, short ? 44 : 52)
        .padding(.bottom, short ? -4 : -10)
        .accessibilityHidden(true)
    }

    private func perk(_ icon: String, _ text: String, last: Bool = false) -> some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 14) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.kicker).frame(width: 24).accessibilityHidden(true)
                Text(text).font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.vertical, short ? 6 : 9)
            if last { Hairline() }
        }
    }

    // MARK: Plans

    @ViewBuilder private var tiles: some View {
        if pro.plans.isEmpty {
            if pro.loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 96)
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
                let terms = pro.plans.filter { !$0.lifetime }
                if !terms.isEmpty { row { ForEach(terms) { tile($0) } }.fixedSize(horizontal: false, vertical: true) }
                if let l = pro.plans.first(where: \.lifetime) { once(l) }
            }
            .sensoryFeedback(.selection, trigger: picked)
        }
    }

    private func tile(_ p: Pro.Plan) -> some View {
        let on = p.id == plan?.id
        let shape = RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)
        return Button { picked = p.id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(p.yearly ? "Yearly" : "Monthly").font(.system(.subheadline, weight: .semibold)).foregroundStyle(on ? Ember.kicker : Ember.ink2)
                Text(p.price).font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
                if let s = p.saves { Text("Save \(s)%").font(.system(.footnote)).foregroundStyle(Ember.ink2) }
                else if let m = p.aMonth { Text("\(m) a month").font(.system(.footnote)).foregroundStyle(Ember.ink2) }
                else { Text("every month").font(.system(.footnote)).foregroundStyle(Ember.ink2) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(shape.fill(Ember.ink.opacity(on ? 0.08 : 0.045)))
            .overlay(shape.strokeBorder(on ? AnyShapeStyle(Ember.hotNight) : AnyShapeStyle(Ember.line), lineWidth: on ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    /// Paid once: a slim row under the two that renew, so it's there without competing.
    private func once(_ p: Pro.Plan) -> some View {
        let on = p.id == plan?.id
        let shape = RoundedRectangle(cornerRadius: Corner.tile, style: .continuous)
        let row = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        return Button { picked = p.id } label: {
            row {
                Text("Once, for good").font(.system(.subheadline, weight: .semibold)).foregroundStyle(on ? Ember.kicker : Ember.ink2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(p.price).font(Typo.display(20)).tracking(-0.5).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 14).padding(.vertical, short ? 10 : 13).frame(minHeight: 44)
            .background(shape.fill(Ember.ink.opacity(on ? 0.08 : 0.045)))
            .overlay(shape.strokeBorder(on ? AnyShapeStyle(Ember.hotNight) : AnyShapeStyle(Ember.line), lineWidth: on ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.pressable)
        .disabled(busy)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }

    private var buy: some View {
        VStack(spacing: 10) {
            if asked {
                Text("Asked. Pro turns on by itself once they say yes.").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    .multilineTextAlignment(.center).frame(maxWidth: .infinity, minHeight: 52)
            } else if let plan {
                EmberButton(title: plan.trial ? String(localized: "Try a week free") : String(localized: "Get Chili Pro")) { Task { await buy(plan) } }
                    .disabled(busy)
                Text(terms(plan)).font(.system(.footnote)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let links = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 24))
            links {
                Button("Restore") { Task { busy = true; problem = await pro.restore(); busy = false } }.frame(minHeight: 44).disabled(busy)
                Link("Terms", destination: Self.termsURL).frame(minHeight: 44)
                Link("Privacy", destination: AppConfig.apiBase.appendingPathComponent("privacy")).frame(minHeight: 44)
            }
            .font(.system(.footnote, weight: .semibold)).tint(Ember.ink2).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity)
    }
    /// Apple's standard licence.
    static let termsURL = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!

    private func terms(_ p: Pro.Plan) -> String {
        if p.trial {
            let line = String(localized: "Free for a week, then \(p.price) a year until you cancel in Settings.")
            return canRemind ? line + " " + String(localized: "We'll remind you two days before.") : line
        }
        if p.lifetime { return String(localized: "\(p.price) once. It never renews.") }
        return p.yearly ? String(localized: "\(p.price) a year. Renews until you cancel in Settings.")
                        : String(localized: "\(p.price) a month. Renews until you cancel in Settings.")
    }

    private func buy(_ p: Pro.Plan) async {
        guard !busy else { return }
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
                CurrentIcon().padding(.top, 72)
                Text("You're Pro.").font(Typo.display(44)).tracking(-1.4).foregroundStyle(Ember.hotNight)
                    .padding(.top, 24).accessibilityAddTraits(.isHeader)
                Text("Start with the icon on your Home Screen.").font(.system(.body)).foregroundStyle(Ember.ink2)
                    .multilineTextAlignment(.center).padding(.top, 6)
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
        return mine + (InviteLadder.hasScoville ? ["scoville"] : []) + CardFinish.typeKeys.filter { $0 != own }
    }
    private func locked(_ k: String) -> Bool { !pro.active && k != own && k != "scoville" && k != CardWear.first }

    var body: some View {
        let key = looking ?? worn
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Pick your finish.").font(Typo.display(34)).tracking(-1).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    Group {
                        if let a = types.current {
                            MetalCard(a: a, name: session.user?.displayName ?? "", spots: Store.shared.spotCount, wearing: key)
                        } else { FinishPlate(key: key) }
                    }
                    .id(key).transition(.opacity)
                    .frame(maxWidth: 230).frame(maxWidth: .infinity)
                    HStack(spacing: 10) {
                        Text(CardWear.name(key)).font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink)
                        if locked(key) { ProPill() }
                        Spacer(minLength: 0)
                    }
                    .accessibilityElement(children: .combine)
                    // First Edition is always the one on the card, so there's nothing to swap it for.
                    if worn != CardWear.first {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 16) {
                            ForEach(keys, id: \.self) { k in tile(k, on: k == key) }
                        }
                    }
                    if size.isAccessibilitySize { ownIsFree }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .background(Theme.ground)
            .safeAreaInset(edge: .bottom) { action(key) }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { CloseButton { dismiss() } } }
        }
        .sensoryFeedback(.selection, trigger: looking)
        .task { await types.load() }
        .fullScreenCover(isPresented: $offering) {
            ChiliProView(onBought: { if let looking { pro.wear(looking) } }, fromPicker: true, from: .settings)
        }
    }

    private func tile(_ k: String, on: Bool) -> some View {
        Button { withAnimation(Weight.fade) { looking = k } } label: {
            VStack(spacing: 6) {
                FinishPlate(key: k, showsName: false, corner: 10)
                    .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(on ? Ember.ember : .clear, lineWidth: 2.5).padding(-4))
                Text(CardWear.name(k)).font(.system(.caption, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ember.ink : Ember.ink2)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
                if k == own { Text("Yours").font(.system(.caption, weight: .semibold)).foregroundStyle(Ember.kicker) }
                else if locked(k) { Text(verbatim: "Pro").font(.system(.caption, weight: .semibold)).foregroundStyle(Ember.ink3) }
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
                EmberButton(title: String(localized: "Wear it with Pro")) { offering = true }
            } else if key == worn {
                Label("On your card", systemImage: "checkmark.circle.fill").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink2)
                    .frame(maxWidth: .infinity, minHeight: 52)
            } else {
                EmberButton(title: String(localized: "Wear it")) {
                    withAnimation(Weight.fade) { pro.wear(key == own ? "" : key) }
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
                Button { offering = true } label: { EmberRowLabel(icon: "flame.fill", title: "Chili Pro", subtitle: String(localized: "Picks, trips, finishes, icons and habits")) }
            }
        }
        .buttonStyle(.row)
        .fullScreenCover(isPresented: $offering) { ChiliProView(from: .settings) }
        .sheet(isPresented: $picking) { FinishPicker() }
        #if DEBUG
        .task {
            // Once You has finished opening: a screen asked for while it's still sliding up never shows.
            try? await Task.sleep(for: .seconds(1.5))
            if Launch.once("-paywall") || Launch.once("-proWelcome") { offering = true }
            if Launch.once("-finishPicker") { picking = true }
        }
        #endif
    }
}

struct ProPage: View {
    @ObservedObject private var pro = Pro.shared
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
        SettingsPage("Chili Pro") {
            Section {
                LabeledContent("Chili Pro", value: status)
                Button("Card finish") { picking = true }
                if pro.current?.lifetime != true || pro.current?.stillPaying == true { Button("Manage subscription") { managing = true } }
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
        .sheet(isPresented: $picking) { FinishPicker() }
        .modifier(ManageSheet(open: $managing, group: pro.groupID))
        .onChange(of: managing) { _, open in if !open { Task { await pro.refresh() } } }
    }
    private struct ManageSheet: ViewModifier {
        @Binding var open: Bool
        let group: String?
        func body(content: Content) -> some View {
            if let group { content.manageSubscriptionsSheet(isPresented: $open, subscriptionGroupID: group) }
            else { content.manageSubscriptionsSheet(isPresented: $open) }
        }
    }
}
#endif
