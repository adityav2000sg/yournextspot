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
    private var url: URL? { Self.address(card, scheme) }
    private static func address(_ card: TypeCard?, _ scheme: ColorScheme) -> URL? {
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

    /// Fetched ahead, for a page that's about to open: its art is there as it slides in.
    static func warm(_ card: TypeCard?) async {
        let scheme: ColorScheme = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.traitCollection.userInterfaceStyle == .light ? .light : .dark
        if let url = address(card, scheme) { _ = await fetch(url) }
    }

    private static func fetch(_ url: URL) async -> (image: UIImage, dark: Bool)? {
        if let hit = cache[url.absoluteString] { return hit }
        guard let (data, resp) = try? await URLSession.shared.data(from: url), (resp as? HTTPURLResponse)?.statusCode == 200,
              let img = UIImage(data: data) else { return nil }
        let got = (image: img, dark: isDark(img))
        cache[url.absoluteString] = got
        return got
    }

    private func load() async {
        guard let url else { image = nil; onTone?(nil); return }
        if let hit = Self.cache[url.absoluteString] { image = hit.image; onTone?(hit.dark); return }
        image = nil
        onTone?(nil)
        guard let got = await Self.fetch(url), !Task.isCancelled else { return }
        image = got.image
        onTone?(got.dark)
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

/// A type's art across the top of a page, quiet behind the words at its left and faded into the page at its foot.
struct TypeBackdrop: View {
    let key: String
    let card: TypeCard?
    let height: CGFloat
    /// The art's own tone once it's loaded, for the words over it.
    @Binding var artDark: Bool?
    @Environment(\.colorScheme) private var scheme

    var body: some View {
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

    private var art: some View { TypeBackdrop(key: key, card: card, height: height, artDark: $artDark) }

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
            Text(since).scaledFont(13, cap: 1.8).foregroundStyle(Ember.ink2)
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
    @State private var allOpen = Launch.once("-allTypes")

    var body: some View {
        ScrollView {
            if let a = types.current {
                VStack(alignment: .leading, spacing: 0) {
                    TypeHero(key: a.key, title: a.title, card: a.card, height: 240 + min(max(heroText, 200), 360), oneLine: true, textTop: 240, hugs: true)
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
        .navigationDestination(isPresented: $allOpen) { AllTypesView() }
        .task {
            await types.load()
            if card.pass == nil, session.user != nil { await card.load() }
        }
    }

    /// The reason first, counted from your own visits, then where, then what kind.
    private func why(_ a: ArchetypeStore.Archetype) -> some View {
        let went = store.visits.map(\.went), n = TypeFit.count(a.key, went)
        let areas = store.stamps.sorted { $0.visits != $1.visits ? $0.visits > $1.visits : $0.last > $1.last }.map(\.area)
        let cities = Facts.most(store.visits.filter { $0.place.cityKey != Facts.nowhere }.map { ($0.place.cityKey, $0) }).map { locCity($0.key) }
        return VStack(alignment: .leading, spacing: 32) {
            VStack(alignment: .leading, spacing: 16) {
                Text(n.flatMap { TypeWords.reason(a.key, $0.n, $0.of) } ?? CardFinish.types[a.key]?.earns ?? "").typo(.section).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if let n { CountStrip(n: n.n, of: n.of, tint: TypeWords.tint(a.key)) }
            }
            HStack(alignment: .top, spacing: 20) {
                if !areas.isEmpty { amount(areas.count, countLabel(String(localized: "\(areas.count) areas")), areas) }
                if !cities.isEmpty { amount(cities.count, countLabel(String(localized: "\(cities.count) cities")), cities) }
            }
            if !store.visits.isEmpty { mix(Facts.mix(store.visits)) }
        }
    }

    /// Every section of this page: the same title, the same gap under it.
    private func section<C: View>(_ title: Text, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            title.typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A big number, its word, and the first few by name.
    private func amount(_ n: Int, _ label: String, _ names: [String]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(n.formatted()).typo(.hero).foregroundStyle(Ember.ink)
            Text(label).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
            Text(names.count > 4 ? String(localized: "\(names.prefix(3).joined(separator: ", ")) and \(names.count - 3) more") : names.joined(separator: ", "))
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Restaurants, cafés and bars as wide as their share of your visits, each in its colour.
    private func mix(_ m: [(kind: Experience, visits: Int)]) -> some View {
        let parts = zip(m, Facts.percents(m.map(\.visits))).filter { $0.0.visits > 0 }.map { (kind: $0.0.kind, share: $0.1) }
        return section(Text("Restaurants, cafés and bars")) {
            VStack(alignment: .leading, spacing: 12) {
                GeometryReader { g in
                    let room = g.size.width - 4 * CGFloat(parts.count - 1)
                    HStack(spacing: 4) {
                        ForEach(parts, id: \.kind) { e, share in
                            KindLight(kind: e).frame(width: max(12, room * Double(share) / 100)).clipShape(Corner.shape(Corner.small))
                        }
                    }
                }
                .frame(height: 56).clipped().accessibilityHidden(true)
                FlowLayout(spacing: 16) {
                    ForEach(parts, id: \.kind) { e, share in
                        HStack(spacing: 8) {
                            Circle().fill(e.flat).frame(width: 8, height: 8)
                            Text("\(e.name) \(share)%").font(.system(.subheadline)).foregroundStyle(Ember.ink)
                        }
                    }
                }
                ZoomLink(value: Route.eatingType) { LinkLabel(title: String(localized: "Your week and who you go with")) }.buttonStyle(.textLink)
            }
        }
    }

    /// What the best-of lists say about you, each in the colour of what it's about. A tap opens the list behind it.
    private func credRows(_ creds: [Cred]) -> some View {
        section(Text("From the best-of lists")) {
            VStack(spacing: 12) {
                ForEach(creds) { c in
                    let list = c.lists.first, kind: Experience = c.key == "coffee" ? .coffee : c.key == "bars" ? .bar : .restaurant
                    Button {
                        guard let list else { return }
                        openList = GuideProgress.shared.book(for: list)
                    } label: {
                        HStack(alignment: .bottom, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(c.title.unbroken).typo(.section)
                                if !c.fact.isEmpty { Text(c.fact).font(.system(.subheadline)).opacity(0.92) }
                            }
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if list != nil {
                                Image(systemName: "chevron.right").scaledFont(17, .bold, cap: 1.2).foregroundStyle(Theme.inkOnLight)
                                    .frame(width: 44, height: 44).background(Ember.paper, in: Circle()).accessibilityHidden(true)
                            }
                        }
                        .foregroundStyle(Ember.paper).padding(16)
                        .frame(maxWidth: .infinity, minHeight: 128, alignment: .bottom)
                        .background { KindLight(kind: kind) }
                        .clipShape(Corner.shape(Corner.card))
                    }
                    .buttonStyle(.pressable)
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

    private func yourCard(_ a: ArchetypeStore.Archetype) -> some View {
        let finish = CardWear.worn(finishKey, own: a.key), first = finish == CardWear.first
        return section(Text("Your Chili card")) {
            VStack(spacing: 16) {
            // As wide as the page on a phone, lit by its own colour.
            MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount)
                .frame(maxWidth: 362)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 8)
            VStack(spacing: 8) {
                Text(first ? "First Edition" : String(localized: "\(CardWear.name(finish)) finish")).typo(.group).foregroundStyle(Ember.ink)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text(first ? String(localized: "For the first people on Chili.")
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

    /// The types as cards, yours first, and the way to all of them.
    private func allTypes(_ a: ArchetypeStore.Archetype) -> some View {
        let near = TypeFit.all(store.visits.map(\.went)).map(\.key).filter { $0 != a.key }.prefix(3)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("All eating types").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { allOpen = true } label: { LinkLabel(title: String(localized: "See all")) }.buttonStyle(.textLink).accessibilityIdentifier("types.all")
            }
            ScrollView(.horizontal) {
                HStack(spacing: 12) {
                    ForEach([a.key] + near, id: \.self) { k in
                        Button { allOpen = true } label: { TypeCardTile(key: k, mine: k == a.key).frame(width: 152) }.buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .scrollIndicators(.hidden).padding(.horizontal, -Theme.margin)
        }
    }
}

// MARK: - All fifteen

/// Every type: yours, the ones you're closest to with how far along you are, then the others.
struct AllTypesView: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var types = ArchetypeStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let mine = types.current?.key ?? "", fits = TypeFit.all(store.visits.map(\.went))
        let near = Array(fits.filter { $0.key != mine }.prefix(4)), shown = Set(near.map(\.key) + [mine])
        let rest = CardFinish.typeKeys.filter { !shown.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                Text("All eating types").typo(.large).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
                if CardFinish.types[mine] != nil { yours(mine, fits.first { $0.key == mine }) }
                if !near.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            EmberTitle(title: String(localized: "Closest to you"))
                            Text("The line on each bar is what that type needs.").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(spacing: 24) { ForEach(near, id: \.key) { row($0) } }
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    EmberTitle(title: String(localized: "Other types"))
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: typeSize.isAccessibilitySize ? 1 : 2), alignment: .leading, spacing: 24) {
                        ForEach(rest, id: \.self) { k in
                            VStack(alignment: .leading, spacing: 8) {
                                TypeCardTile(key: k)
                                Text(CardFinish.types[k]?.earns ?? "").font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationBarTitleDisplayMode(.inline).groundBar()
        .toolbar(.hidden, for: .tabBar)
    }

    private func yours(_ key: String, _ fit: TypeFit.Fit?) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 16))
        return layout {
            TypeCardTile(key: key, mine: true, named: false).frame(width: 152)
            VStack(alignment: .leading, spacing: 8) {
                Text(CardFinish.types[key]?.title ?? "").typo(.section).foregroundStyle(Ember.ink)
                Text(CardFinish.types[key]?.earns ?? "").font(.system(.body)).foregroundStyle(Ember.ink2)
                if let fit { Text(TypeWords.figure(fit)).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }

    private func row(_ f: TypeFit.Fit) -> some View {
        HStack(alignment: .top, spacing: 16) {
            TypeCardTile(key: f.key, named: false).frame(width: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text(CardFinish.types[f.key]?.title ?? "").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(CardFinish.types[f.key]?.earns ?? "").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                Text(TypeWords.figure(f)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                FitBar(strength: f.strength, tint: TypeWords.tint(f.key)).padding(.top, 8)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A type's card, small: the C on its own colour, with its name at the foot.
struct TypeCardTile: View {
    let key: String
    var mine = false
    var named = true
    var body: some View {
        let f = CardFinish.of(key), title = CardFinish.types[key]?.title ?? key.capitalized
        Color.clear.aspectRatio(MetalCard.ratio, contentMode: .fit)
            .overlay { CardArt(key: key, finish: f, solid: false) }
            .overlay(alignment: .bottomLeading) {
                if named { Text(title).typo(.group).foregroundStyle(f.ink).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).padding(12) }
            }
            .overlay(alignment: .topTrailing) {
                if mine {
                    Text("You").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Theme.inkOnLight)
                        .padding(.horizontal, 12).padding(.vertical, 4).background(Ember.paper, in: Capsule()).padding(8)
                }
            }
            .clipShape(Corner.shape(Corner.small))
            // The near-black ones have no edge of their own on a dark page.
            .overlay { Corner.shape(Corner.small).stroke(Ember.ink.opacity(0.14), lineWidth: 1) }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(mine ? "\(title), \(String(localized: "You"))" : title)
    }
}

/// One mark for each visit, the ones that count in colour. Too many to tell apart become one bar.
private struct CountStrip: View {
    let n: Int, of: Int
    let tint: Color
    var body: some View {
        Group {
            if of <= 50 {
                HStack(spacing: 4) {
                    ForEach(0..<of, id: \.self) { i in Capsule().fill(i < n ? tint : Ember.ink.opacity(0.14)) }
                }
            } else {
                GeometryReader { g in
                    HStack(spacing: 4) {
                        Capsule().fill(tint).frame(width: max(8, (g.size.width - 4) * Double(n) / Double(of)))
                        Capsule().fill(Ember.ink.opacity(0.14))
                    }
                }
            }
        }
        .frame(height: 44).accessibilityHidden(true)
    }
}

/// How far along, with a line where the type starts.
private struct FitBar: View {
    let strength: Double
    let tint: Color
    var body: some View {
        let top = max(1.35, strength)
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Ember.ink.opacity(0.14)).frame(height: 8)
                Capsule().fill(tint).frame(width: max(8, g.size.width * strength / top), height: 8)
                Rectangle().fill(Ember.ink).frame(width: 2, height: 20).offset(x: g.size.width / top - 1)
            }
            .frame(maxHeight: .infinity)
        }
        .frame(height: 20).accessibilityHidden(true)
    }
}

/// The types in words.
enum TypeWords {
    static func tint(_ key: String) -> Color { CardFinish.dot(key).mix(with: .black, by: 0.3) }

    static func reason(_ key: String, _ n: Int, _ of: Int) -> String? {
        switch key {
        case "night": String(localized: "\(n) of your \(of) visits were late at night, or to a bar in the evening")
        case "brunch": String(localized: "\(n) of your \(of) visits were for breakfast or brunch")
        case "ritual": String(localized: "\(n) of your \(of) visits were in the morning")
        case "cafe": String(localized: "\(n) of your \(of) visits were to cafés")
        case "cocktail": String(localized: "\(n) of your \(of) visits were to bars")
        case "explorer": String(localized: "\(n) of your \(of) visits were to a new place")
        case "loyalist": String(localized: "\(n) of your \(of) visits were to a place you'd been before")
        case "critic": String(localized: "\(n) of your \(of) ratings are Solid or lower")
        case "enthusiast": String(localized: "\(n) of your \(of) ratings are Obsessed")
        default: nil
        }
    }

    /// Your own number for a type.
    static func figure(_ f: TypeFit.Fit) -> String {
        let one = f.figure.formatted(.number.precision(.fractionLength(0...1)))
        return switch f.unit {
        case .percent: String(localized: "You're at \(Int(f.figure.rounded()))%")
        case .areas: String(localized: "Your areas: \(Int(f.figure))")
        case .cities: String(localized: "Your cities: \(Int(f.figure))")
        case .perPlace: String(localized: "Your visits per place: \(one)")
        case .rating: String(localized: "Your average rating: \(one) out of 5")
        }
    }
}

private extension Visit {
    var went: TypeFit.Went {
        .init(kind: place.experience.rawValue, moment: moment, verdict: rating.rawValue, city: place.cityKey == Facts.nowhere ? "" : place.cityKey,
              area: place.areaName ?? "", place: Outlet.key(place))
    }
}
