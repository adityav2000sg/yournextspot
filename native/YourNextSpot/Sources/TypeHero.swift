import SwiftUI
import PassKit

// MARK: - Your eating type, at the top of Passport
// The type's own art fills the top of the page (the engraved C in its colour), fading into the page; the type is
// set large over it, with its line and a way into the type page. The Wallet card is a small button under it.

typealias TypeCard = ArchetypeStore.Archetype.Card

/// The type's hero art for this mode, cached for the session. Falls back to the card's colour while it loads.
struct TypeArt: View {
    let key: String
    let card: TypeCard?
    /// Whether the art behind the words is dark (nil while it loads), so the words over it can follow the art, not
    /// the phone's mode.
    var onTone: ((Bool?) -> Void)? = nil
    @Environment(\.colorScheme) private var scheme
    @State private var image: UIImage?

    private static var cache: [String: (image: UIImage, dark: Bool)] = [:]
    private var url: URL? {
        // Light mode never borrows the dark art: a card saved before light art existed has no heroLight, so it's
        // worked out from the dark one's address (the server names them side by side).
        let light = card?.heroLight ?? card?.hero?.replacingOccurrences(of: "-hero@", with: "-herolight@")
        let s = scheme == .dark ? card?.hero : light
        // The one C, drawn again for 1.3.6: same names, one folder along.
        return s.flatMap { URL(string: $0.replacingOccurrences(of: "/brand/cards/", with: "/brand/cards2/")) }
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .top) {
                TypeColours.fallback(key: key, card: card, scheme: scheme)
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height, alignment: .top)
                        .clipped()
                        .transition(.opacity)
                }
            }
        }
        .animation(.easeOut(duration: 0.35), value: image != nil)
        .task(id: url) { await load() }
        .accessibilityHidden(true)
    }

    private func load() async {
        guard let url else { image = nil; onTone?(nil); return }
        if let hit = Self.cache[url.absoluteString] { image = hit.image; onTone?(hit.dark); return }
        image = nil
        onTone?(nil)
        guard let (data, resp) = try? await URLSession.shared.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: data) else { return }
        let dark = Self.isDark(img)
        Self.cache[url.absoluteString] = (img, dark)
        image = img
        onTone?(dark)
    }

    /// The average brightness of where the words sit (the left of the art, from a quarter of the way down), shrunk to
    /// 8 by 8 pixels: under 45% is dark.
    static func isDark(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return false }
        let crop = CGRect(x: 0, y: CGFloat(cg.height) * 0.22, width: CGFloat(cg.width) * 0.65, height: CGFloat(cg.height) * 0.45).integral
        guard let part = cg.cropping(to: crop) else { return false }
        let side = 8
        var px = [UInt8](repeating: 0, count: side * side * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(part, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard drawn else { return false }
        var sum = 0.0
        for i in stride(from: 0, to: px.count, by: 4) {
            sum += 0.299 * Double(px[i]) + 0.587 * Double(px[i + 1]) + 0.114 * Double(px[i + 2])
        }
        return sum / Double(side * side) / 255 < 0.45
    }
}

/// Colours for text and accents on a type's hero, in either mode.
enum TypeColours {
    static func finish(_ key: String, _ card: TypeCard?) -> CardFinish { CardFinish.of(key, card: card) }
    /// While the art loads: the card's own colour (dark), a wash of it on the page (light). A pale card is a wash in dark
    /// too: the words over it are cream there.
    @ViewBuilder static func fallback(key: String, card: TypeCard?, scheme: ColorScheme) -> some View {
        let f = finish(key, card)
        if scheme == .dark, CardFinish.solidSub[key] == nil { f.base } else { ZStack { Theme.ground; f.base.opacity(0.14) } }
    }
    /// Big numbers on the type page: the card's label colour on dark, the card's own colour on light (labels are pale).
    static func accent(_ key: String, _ card: TypeCard?, _ scheme: ColorScheme) -> Color {
        let f = finish(key, card)
        if scheme == .dark { return f.sub }
        // On the light page the label colours are too pale: the same hue, deepened.
        return f.sub.mix(with: .black, by: 0.45)
    }
    static func luminance(_ hex: String?) -> Double {
        guard var t = hex?.trimmingCharacters(in: .whitespaces) else { return 0 }
        if t.hasPrefix("#") { t.removeFirst() }
        guard t.count == 6, let v = UInt32(t, radix: 16) else { return 0 }
        return (0.299 * Double((v >> 16) & 0xFF) + 0.587 * Double((v >> 8) & 0xFF) + 0.114 * Double(v & 0xFF)) / 255
    }
}

/// The hero: art, faded into the page at the bottom, with the type set over it.
struct TypeHero<Accessory: View>: View {
    let key: String
    let title: String
    var line: String? = nil
    let card: TypeCard?
    var eyebrow = String(localized: "Your eating type")
    /// One quiet line under the type's line: "Also: Certified bar snob, Star collector." Plain text, no chips.
    var also: String? = nil
    var height: CGFloat = 520
    /// The title on one line (the type page) or wrapping after "The" (Passport).
    var oneLine = false
    var textTop: CGFloat = 190
    /// The page goes on 32 under the last line, over the foot of the art, however few lines there are.
    var hugs = false
    @ViewBuilder var accessory: Accessory
    @Environment(\.colorScheme) private var scheme
    /// The art's own tone once it's loaded: the words go light on dark art and dark on light art, whatever the mode.
    @State private var artDark: Bool?

    private var shownTitle: String {
        guard !oneLine, title.hasPrefix("The "), title.count > 10 else { return title }
        return "The\n" + title.dropFirst(4)
    }

    var body: some View {
        if hugs {
            words.frame(maxWidth: .infinity, alignment: .leading).background(alignment: .top) { art }
        } else {
            ZStack(alignment: .topLeading) { art; words }
                // At least this tall, and taller when the name and its lines need it, so they never run into what's under them.
                .frame(minHeight: height, alignment: .top)
                .frame(maxWidth: .infinity)
                .clipped()
        }
    }

    private var art: some View {
            TypeArt(key: key, card: card, onTone: { artDark = $0 })
                .frame(height: height)
                // On every phone the ring runs behind the words, so it's quietened there and the words stay readable.
                .overlay {
                    if UIScreen.main.bounds.width < 500 {
                        let shade = (artDark ?? (scheme == .dark)) ? Color.black : Color.white
                        LinearGradient(stops: [.init(color: shade.opacity(0.72), location: 0), .init(color: shade.opacity(0.6), location: 0.45),
                                               .init(color: shade.opacity(0), location: 0.72)], startPoint: .leading, endPoint: .trailing)
                            .mask(LinearGradient(stops: [.init(color: .clear, location: 0.12), .init(color: .black, location: 0.34)], startPoint: .top, endPoint: .bottom))
                            .allowsHitTesting(false)
                    }
                }
                // Fade the art itself away: the page shows through, no band drawn over it.
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.62),
                                             .init(color: .black.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom))
    }

    private var words: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(eyebrow).scaledFont(15, .semibold, cap: 1.8).opacity(0.75)
                // Wraps after "The", as before, but set tight and never shrunk.
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(shownTitle.split(separator: "\n").map(String.init), id: \.self) { PosterText($0, step: oneLine ? .large : .poster) }
                }
                .accessibilityElement(children: .combine)
                if let line, !line.isEmpty {
                    Text(line).scaledFont(17, cap: 1.8).frame(maxWidth: 270, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let also, !also.isEmpty {
                    Text(also).font(.system(.subheadline)).foregroundStyle(Ember.ink.opacity(0.7))
                        .frame(maxWidth: 300, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                }
                accessory.padding(.top, 8)
            }
            .foregroundStyle(Ember.ink)
            .padding(.horizontal, Theme.margin)
            .padding(.top, textTop)
            .padding(.bottom, 32)
            .environment(\.colorScheme, artDark.map { $0 ? ColorScheme.dark : ColorScheme.light } ?? scheme)
    }
}

extension TypeHero where Accessory == EmptyView {
    init(key: String, title: String, line: String? = nil, card: TypeCard?, eyebrow: String = String(localized: "Your eating type"),
         also: String? = nil, height: CGFloat = 520, oneLine: Bool = false, textTop: CGFloat = 190, hugs: Bool = false) {
        self.init(key: key, title: title, line: line, card: card, eyebrow: eyebrow, also: also, height: height, oneLine: oneLine,
                  textTop: textTop, hugs: hugs) { EmptyView() }
    }
}

/// "What makes you one >": the same link as every other, under the type's line.
struct WhatMakesYouButton: View {
    var body: some View {
        ZoomLink(value: Route.typePage) { LinkLabel(title: String(localized: "What makes you one")) }
            .buttonStyle(.textLink)
            .accessibilityHint("Opens your eating type")
    }
}

/// Under the hero: since when, and Add to Apple Wallet while the card isn't there yet.
struct CollectingSinceRow: View {
    let since: String
    @ObservedObject private var card = WalletCard.shared
    @EnvironmentObject var session: Session
    @State private var added = false
    var body: some View {
        HStack(spacing: 12) {
            Text(since).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink.opacity(0.6))
            Spacer(minLength: 0)
            if let pass = card.pass, card.canAdd, !card.inWallet, !card.otherInWallet, !added {
                // Apple's own button, as Apple requires.
                AddPassToWalletButton([pass]) { ok in
                    if ok { withAnimation(.easeOut(duration: 0.3)) { added = true }; card.added() }
                }
                .addPassToWalletButtonStyle(.black)
                .frame(width: 140, height: 36)
                .transition(.opacity)
            }
        }
        .frame(minHeight: 36)
        .task(id: session.user?.id) { if card.pass == nil, session.user != nil { await card.load() } }
    }
}

// MARK: - The type page

struct TypePageView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var types = ArchetypeStore.shared
    @ObservedObject private var card = WalletCard.shared
    @Environment(\.colorScheme) private var scheme
    @State private var added = false
    @State private var pickingFinish = false
    @AppStorage(InviteLadder.finishKey) private var finishKey = ""
    @State private var pastHero = false
    /// Room for the words on the art, more of it with larger text.
    @ScaledMetric(relativeTo: .body) private var heroText: CGFloat = 200
    @State private var openList: GuideProgress.Book?

    var body: some View {
        ScrollView {
            if let a = types.current {
                VStack(alignment: .leading, spacing: 0) {
                    TypeHero(key: a.key, title: a.title, line: a.line, card: a.card, height: 240 + min(max(heroText, 200), 360),
                             oneLine: true, textTop: 240, hugs: true)
                    // One gap between sections, all the way down, and the same one under the words on the art.
                    VStack(alignment: .leading, spacing: 32) {
                        why(a)
                        let creds = Cred.clean(a.creds)
                        if !creds.isEmpty { credRows(creds) }
                        yourCard(a)
                        allTypes(a)
                    }
                    .padding(.horizontal, Theme.margin)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, 48)
                .staysPut()
            }
        }
        .frame(maxWidth: .infinity)
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 240 } action: { _, past in
            pastHero = past
        }
        .background(Theme.ground)
        .toolbar(.hidden, for: .tabBar)
        // At the top the art runs behind the glass back button; scrolled past it, a solid bar with the type's name,
        // so headings slide cleanly under it instead of being cut in half.
        .navigationTitle(pastHero ? (types.current?.title ?? "") : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(pastHero ? .visible : .hidden, for: .navigationBar)
        .solidTopEdge(pastHero)
        .navigationDestination(item: $openList) { GuideBookView(book: $0) }
        .task {
            await types.load()
            if card.pass == nil, session.user != nil { await card.load() }
        }
    }

    private func name(_ a: ArchetypeStore.Archetype) -> String { a.title.replacingOccurrences(of: "The ", with: "") }

    /// One card, read top to bottom: how much, what kind, then when and where. Every part has the same padding.
    private func why(_ a: ArchetypeStore.Archetype) -> some View {
        let areas = store.stamps.count, mixed = Facts.mix(store.visits)
        let rows: [(String, String)] = [(String(localized: "Usually out"), Facts.peak(store.visits)?.label ?? ""), (String(localized: "Go-to"), store.goTo?.name ?? ""),
                                        (String(localized: "Your usual"), a.usual ?? "")].filter { !$0.1.isEmpty }
        return section(takesAn(name(a)) ? Text("Why you're an \(name(a))") : Text("Why you're a \(name(a))")) {
            panel {
                HStack(spacing: 0) {
                    stat(store.spotCount, countLabel(String(localized: "\(store.spotCount) spots")))
                    Divider().frame(height: 34)
                    stat(store.cityCount, countLabel(String(localized: "\(store.cityCount) cities")))
                    if areas > 0 {
                        Divider().frame(height: 34)
                        stat(areas, countLabel(String(localized: "\(areas) areas")))
                    }
                }
                .padding(.vertical, 16)
                if !store.visits.isEmpty {
                    line
                    mix(mixed).padding(.vertical, 16)
                }
                ForEach(rows, id: \.0) { title, value in
                    line
                    fact(title, value)
                }
                line
                ZoomLink(value: Route.eatingType) {
                    HStack(spacing: 12) {
                        Text("Your mix, your week and who you go with").font(.system(.body)).foregroundStyle(Ember.ink)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        EmberChevron()
                    }
                    .padding(.vertical, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.row)
            }
        }
    }

    /// Every section of this page: the same title, the same gap under it.
    private func section<C: View>(_ title: Text, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            title.typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func panel<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        VStack(spacing: 0) { content() }
            .padding(.horizontal, 16)
            .plate(Corner.shape(Corner.card))
    }

    private var line: some View { Rectangle().fill(Ember.line).frame(height: 1) }

    /// As on a friend's page: the number over its word, in the middle of its third.
    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 4) {
            Text(n.formatted()).typo(.section).foregroundStyle(Ember.ink)
            Text(label).font(Typo.secondary).foregroundStyle(Ember.ink2)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    /// Restaurants, cafés and bars as one bar, with what each part is underneath.
    private func mix(_ m: [(kind: Experience, visits: Int)]) -> some View {
        let parts = zip(m, Facts.percents(m.map(\.visits))).filter { $0.0.visits > 0 }.map { (kind: $0.0.kind, share: $0.1) }
        let key = ForEach(parts, id: \.kind) { e, share in
            HStack(spacing: 8) {
                Circle().fill(e.flat).frame(width: 8, height: 8)
                Text("\(e.name) \(share)%").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .lineLimit(1)
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Share of your visits").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            GeometryReader { g in
                let room = g.size.width - 3 * CGFloat(parts.count - 1)
                HStack(spacing: 4) {
                    ForEach(parts, id: \.kind) { e, share in
                        Capsule().fill(e.flat).frame(width: max(6, room * Double(share) / 100))
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { key }
                VStack(alignment: .leading, spacing: 4) { key }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// What it is on the left, the answer on the right; one above the other when they don't fit.
    private func fact(_ title: String, _ value: String) -> some View {
        let label = Text(title).font(.system(.body)).foregroundStyle(Ember.ink2)
        let answer = Text(value).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 16) {
                label.lineLimit(1)
                Spacer(minLength: 0)
                answer.lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 4) { label; answer }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 16)
        .accessibilityElement(children: .combine)
    }

    /// What the best-of lists say about you: the title, what's true, the joke. A row opens the list behind it
    /// (its strongest), titled with the list's own name.
    private func credRows(_ creds: [Cred]) -> some View {
        section(Text("From the best-of lists")) {
            panel {
                ForEach(Array(creds.enumerated()), id: \.element.id) { i, c in
                    let list = c.lists.first
                    if i > 0 { line }
                    Button {
                        guard let list else { return }
                        openList = GuideProgress.shared.book(for: list)
                    } label: {
                        HStack(alignment: .center, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.title.unbroken).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                if !c.fact.isEmpty { Text(c.fact).font(.system(.subheadline)).foregroundStyle(Ember.ink) }
                                if !c.quip.isEmpty { Text(c.quip).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
                            }
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            if list != nil { EmberChevron() }
                        }
                        .padding(.vertical, 16)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                    .disabled(list == nil)
                    .accessibilityElement(children: .combine)
                    .accessibilityHint(list.map { "Opens \($0.title)" } ?? "")
                }
            }
        }
    }

    private func walletButton(_ pass: PKPass, _ then: @escaping () -> Void) -> some View {
        AddPassToWalletButton([pass]) { ok in
            if ok { then(); card.added() }
        }
        .addPassToWalletButtonStyle(.black)
        .frame(width: 220, height: 44)
    }

    private func takesAn(_ name: String) -> Bool { "aeiou".contains(name.lowercased().first ?? "x") }

    private func yourCard(_ a: ArchetypeStore.Archetype) -> some View {
        let finish = CardWear.worn(finishKey, own: a.key), first = finish == CardWear.first
        return section(Text("Your Chili card")) {
            VStack(spacing: 16) {
            // The card itself, big, lit by its own colour: the thing you'd show someone.
            MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount)
                .frame(width: 260)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            VStack(spacing: 8) {
                Text(first ? "First Edition" : String(localized: "\(CardWear.name(finish)) finish")).typo(.group).foregroundStyle(Ember.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(first ? String(localized: "You were here at the start.")
                     : finish != a.key ? String(localized: "Your pick. It stays the same when your type changes, and keeps itself up to date in Wallet.")
                     : String(localized: "Every \(a.title.replacingOccurrences(of: "The ", with: "")) gets this one. It changes when your type does, and keeps itself up to date in Wallet."))
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            #if !APPCLIP
            GlassButton(title: String(localized: "Pick another finish"), icon: "creditcard", height: 52, wide: true) { pickingFinish = true }
                .sheet(isPresented: $pickingFinish) { FinishPicker() }
            #endif
            if let pass = card.pass, card.canAdd {
                VStack(spacing: 16) {
                    if added || card.inWallet {
                        Label("In your Wallet", systemImage: "checkmark.circle.fill").scaledFont(13, .semibold, cap: 1.8).foregroundStyle(Ember.ink2)
                        // First Edition and the eating type's card are two passes, so both can be in Wallet.
                        if let other = card.other, !card.otherInWallet {
                            Text(first ? String(localized: "Keep your \(a.title.replacingOccurrences(of: "The ", with: "")) card there too")
                                 : String(localized: "Keep First Edition there too"))
                                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                            walletButton(other) {}
                        }
                    } else {
                        walletButton(pass) { withAnimation(.easeOut(duration: 0.3)) { added = true } }
                    }
                }
                .frame(maxWidth: .infinity)
                .onChange(of: pass.serialNumber) { added = false }
            }
            }
        }
    }

    /// Every type as its own little card: its finish, its name, and what earns it. Yours is marked and comes into
    /// view first.
    private func allTypes(_ a: ArchetypeStore.Archetype) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("15 types, one is you").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            Text("Your type moves as you eat and drink. The strongest fit wins.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 12) {
                        ForEach(CardFinish.typeKeys, id: \.self) { k in typeCard(k, mine: k == a.key).id(k) }
                    }
                    .padding(.horizontal, Theme.margin)
                    .padding(.vertical, 8)
                }
                .padding(.horizontal, -Theme.margin)
                .onAppear { proxy.scrollTo(a.key, anchor: .center) }
            }
        }
    }

    private func typeCard(_ key: String, mine: Bool) -> some View {
        let f = CardFinish.of(key)
        let info = CardFinish.types[key]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(info?.finish ?? "").font(.system(.caption, weight: .semibold)).foregroundStyle(f.sub).lineLimit(1)
                Spacer(minLength: 4)
                if mine {
                    Text("You").font(.system(.caption, weight: .bold)).foregroundStyle(f.base)
                        .padding(.horizontal, 9).padding(.vertical, 3)
                        .background(f.ink, in: Capsule())
                }
            }
            Spacer(minLength: 0)
            Text(info?.title ?? key.capitalized).font(Typo.display(21)).tracking(-0.5).foregroundStyle(f.ink)
                .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            Text(info?.earns ?? "").font(.system(.footnote)).foregroundStyle(f.ink.opacity(0.78))
                .lineLimit(4).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(width: 172, height: 232, alignment: .topLeading)
        .background(f.background(endRadius: 200))
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(mine ? Ember.ink : Color.white.opacity(0.1), lineWidth: mine ? 2 : 1))
        .shadow(color: .black.opacity(mine ? 0.16 : 0.06), radius: mine ? 14 : 6, y: mine ? 8 : 3)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(mine ? "\(info?.title ?? key), you. \(info?.finish ?? "") finish. \(info?.earns ?? "")"
                                 : "\(info?.title ?? key). \(info?.finish ?? "") finish. \(info?.earns ?? "")")
    }
}
