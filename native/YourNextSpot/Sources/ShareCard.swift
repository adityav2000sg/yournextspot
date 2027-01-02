import SwiftUI
import StoreKit
import CoreImage.CIFilterBuiltins
import Photos

// MARK: - Share cards: the finished card after a log, in a story's shape

enum ShareLinks {
    /// Where an App Store link was shared from, as App Store Connect's campaign (`ct`), so App Analytics can say
    /// which card, link or page brought each download.
    enum Source: String, CaseIterable {
        case invite, guest, list, city, hottakes, venue, showdown, clip, shareCard = "share-card", story
    }

    /// Chili on the App Store. Every App Store link in the app comes from here, tagged with where it was shared.
    static func appStore(_ source: Source) -> URL {
        var c = URLComponents(string: "https://apps.apple.com/app/id6843389615")!
        // Apple counts a campaign only with the provider token beside it. Public: it's in every campaign link.
        c.queryItems = [URLQueryItem(name: "pt", value: "128683636"), URLQueryItem(name: "ct", value: source.rawValue), URLQueryItem(name: "mt", value: "8")]
        return c.url!
    }

    /// The plain App Store page (for updating, not for sharing: an update isn't a download to attribute).
    static let appStorePage = URL(string: "https://apps.apple.com/app/id6843389615")!

    /// Chili's review form on the App Store. Only behind a row somebody taps, and never with anything offered for it.
    static let writeReview = URL(string: "https://apps.apple.com/app/id6843389615?action=write-review")!

    /// A spot's share card: every poster, card and recap carries a link, so whoever sees one can get the app.
    static var appStore: URL? { appStore(.shareCard) }

    /// The App Clip's "Get Chili" sheet, tagged the same way.
    static func clipOverlay(_ source: Source) -> SKOverlay.AppClipConfiguration {
        let c = SKOverlay.AppClipConfiguration(position: .bottom)
        c.campaignToken = source.rawValue
        c.providerToken = "128683636"
        return c
    }

    @MainActor static func download(_ session: Session, from source: Source = .shareCard) -> URL {
        // Posters are public: never your invite link (it carries a key that makes whoever opens it a friend).
        appStore(source)
    }
}

struct ShareCardContent: Identifiable {
    var id = UUID()
    let place: Place
    var rating: Rating?
    var order: String?
    var rankLine: String?
    var dateLine: String?
    var photo: UIImage?

    @MainActor
    static func make(place: Place, visit: Visit?, store: Store, compared: Bool? = nil) -> ShareCardContent {
        // The kind it's saved as (a tea house re-filed as a café), not whatever the map said.
        let kind = visit?.place.experience ?? store.places.first { $0.id == place.id }?.experience ?? place.experience
        let s = store.standing(of: place, kind)
        // A rank is only worth showing when you gave it one: you picked it over others with the same verdict. Never under
        // a bad verdict, or one that isn't the verdict it's ranked by.
        func ranked(_ s: Standing) -> Bool {
            guard let r = visit?.rating, r.rawValue >= Rating.solid.rawValue, r == store.verdict(place), s.list.count > 1 else { return false }
            return compared ?? s.list.contains { !Outlet.same($0, place) && store.verdict($0) == r }
        }
        return ShareCardContent(place: place, rating: visit?.rating, order: visit?.order,
                                rankLine: s.flatMap { ranked($0) ? kind.rankLine($0.pos + 1, of: $0.list.count).inCountry($0.country) : nil },
                                dateLine: visit?.visitDate.formatted(.dateTime.day().month(.wide).year()),
                                // Chose the venue's photo as this spot's cover: the poster uses it too.
                                photo: CoverPrefs.shared.usesVenue(place.id) ? nil : visit?.photoFiles.first.flatMap(Photos.load))
    }

}

/// What colour the card is: the verdict's own. The other two are earned.
enum CardPaint: String, CaseIterable, Identifiable {
    case rating
    /// Unlocked by bringing three friends.
    case ember, saffron
    var id: String { rawValue }
    /// Nil: the verdict's.
    var fill: Color? {
        switch self {
        case .rating: nil
        case .ember: Color(uiColor: UIColor(hex: 0x3A1410))
        case .saffron: Color(uiColor: UIColor(hex: 0x8A4A0C))
        }
    }
    /// What the colour's called, for VoiceOver.
    var name: String {
        switch self {
        case .rating: String(localized: "Verdict colour")
        case .ember: String(localized: "Ember")
        case .saffron: String(localized: "Saffron")
        }
    }
}

/// The card itself: 360 × 640 points, rendered at 3x (1080 × 1920) for Stories. The finished card after a log (MomentView) in
/// a story's shape, for somebody who looks for two seconds: the photo, the verdict, the name, where it is, what to order.
/// Never the bill or who came. Instagram draws over the top 87 points and the bottom 96: only picture and colour there.
struct ShareCardView: View {
    let content: ShareCardContent
    var paint: CardPaint = .rating
    var showOrder = true

    private static let side: CGFloat = 24, size = CGSize(width: 360, height: 640), foot: CGFloat = 96, top: CGFloat = 88
    private var pale: Bool { paint == .rating && content.rating?.pale ?? false }
    private var ink: Color { paint == .rating ? content.rating?.onGround ?? Ember.paper : Ember.paper }

    var body: some View {
        let solid = VerdictFade.solid(pale)
        let whole = content.photo.map { Self.size.width / PictureShape.ratio($0) } ?? 0
        let picture = min(whole, Self.size.height - Self.foot - words + solid).rounded()
        ZStack(alignment: .topLeading) {
            VerdictGround(rating: content.rating, paint: paint.fill, lit: content.photo == nil)
            if let photo = content.photo {
                CoverPhoto(image: photo, size: CGSize(width: Self.size.width, height: picture))
                    .overlay(alignment: .top) { LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom).frame(height: 100) }
                    .overlay { VerdictFade(ground: paint.fill ?? (content.rating ?? .obsessed).ground, pale: pale) }
            }
            lockup
                .padding(.horizontal, Self.side).padding(.top, Self.top).padding(.bottom, Self.foot)
                .frame(width: Self.size.width, height: Self.size.height, alignment: content.photo == nil ? .leading : .bottomLeading)
            HStack(spacing: 6) {
                Image("Logo").resizable().scaledToFill().frame(width: 24, height: 24).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                Text("chili").font(Typo.fixedDisplay(20)).fixedSize()
            }
            .padding(.trailing, Self.side).padding(.bottom, Self.foot)
            .frame(width: Self.size.width, height: Self.size.height, alignment: .bottomTrailing)
        }
        .foregroundStyle(ink)
        .frame(width: Self.size.width, height: Self.size.height)
        .clipped()
        .environment(\.colorScheme, .light)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    private var whereabouts: String { [content.place.area, content.place.city].filter { !$0.isEmpty }.joined(separator: ", ") }

    private var lockup: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                if let r = content.rating { Image(systemName: r.symbol).font(.system(size: 20, weight: .bold)) }
                Text(content.rating?.word ?? String(localized: "Next on my list")).font(Typo.fixedDisplay(20)).fixedSize()
            }
            .frame(height: 24)
            BigName(name: content.place.name, fit: name)
            VStack(alignment: .leading, spacing: 0) {
                if !whereabouts.isEmpty { Text(whereabouts) }
                if let fact { Text(fact).fixedSize(horizontal: false, vertical: true) }
            }
            .font(.system(size: 15)).lineLimit(2).frame(width: Self.aside, alignment: .leading).opacity(0.9)
        }
    }

    /// Clear of Chili's mark at the right.
    private static let aside: CGFloat = 220

    private var name: NameFit {
        let whole = content.photo.map { Self.size.width / PictureShape.ratio($0) } ?? 0
        // What a wide photo, or none, leaves for the name.
        let free = Self.size.height - Self.foot - 100 - max(Self.top, whole), big = free > 160
        return .fit(content.place.name, from: big ? .poster : .large, width: Self.size.width - Self.side * 2, height: big ? min(free, 300) : 126, maxLines: big ? 5 : 3,
                    traits: UITraitCollection(preferredContentSizeCategory: .large))
    }

    /// How tall the words are, worked out and not measured: this is drawn once, straight into a picture.
    private var words: CGFloat {
        let p: CGFloat = switch name.face { case .step(let s): s.size; case .text(let s): s }
        func tall(_ t: String) -> CGFloat {
            (t as NSString).boundingRect(with: CGSize(width: Self.aside, height: 40), options: .usesLineFragmentOrigin, attributes: [.font: UIFont.systemFont(ofSize: 15)], context: nil).height.rounded(.up)
        }
        return 24 + 16 + CGFloat(name.lines.count) * (p * NameFit.leading(p)).rounded() + (whereabouts.isEmpty ? 0 : tall(whereabouts)) + (fact.map(tall) ?? 0)
    }

    /// What to order, or where you rank it.
    private var fact: String? {
        if showOrder, let o = OrderText.summary(content.order) { return String(localized: "Get the") + " " + o }
        return content.rankLine
    }
}

/// An on/off chip that reads clearly either way: a tick and solid ink when on, an outline when off.
struct ToggleChip: View {
    let title: String
    @Binding var on: Bool
    var body: some View {
        Button { withAnimation(Weight.settle) { on.toggle() } } label: {
            HStack(spacing: 6) {
                Image(systemName: on ? "checkmark" : "plus").scaledFont(12, .bold, cap: 1.35).accessibilityHidden(true)
                Text(title).scaledFont(14, .semibold, cap: 1.8)
            }
            // Ember chip: glass off, solid selected, the same as every other filter chip.
            .padding(.horizontal, 14).frame(minHeight: 34)
            .foregroundStyle(on ? Ember.selectedText : Ember.ink)
            .background {
                if on { Capsule().fill(Ember.selectedFill).shadow(color: Ember.shadow.opacity(0.22), radius: 6, y: 3) }
                else { GlassFill(shape: Capsule(), dark: true, shadow: false) }
            }
        }
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct CardFact: View {
    let icon: String, text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon).scaledFont(13, .semibold, cap: 1.35).frame(width: 18)
            Text(text).scaledFont(15, .medium, cap: 1.5).lineLimit(1)
        }
    }
}

struct QRCode: View {
    let text: String
    var body: some View {
        if let img = Self.make(text) {
            Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
        } else {
            Color.clear
        }
    }
    static func make(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - The composer: pick a colour, see it, send it

struct ShareComposer: View {
    let content: ShareCardContent
    /// Opened by the weekly "worth sharing" note.
    private let alert: Bool
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var paint: CardPaint = .rating
    @State private var showOrder = true
    @State private var venuePhoto: UIImage?
    @State private var usePhoto = true
    @State private var rendered: UIImage?
    @State private var appear = false
    @State private var saved = false
    @State private var photosOff = false
    @State private var notSaved = false
    @State private var copied = false

    /// `paint` picks the colour it opens on (the colour reward opens on Ember).
    init(content: ShareCardContent, paint: CardPaint = .rating, alert: Bool = false) {
        self.content = content
        self.alert = alert
        _paint = State(initialValue: paint)
    }

    private var effective: ShareCardContent {
        var c = content
        c.photo = usePhoto ? (content.photo ?? venuePhoto) : nil
        return c
    }

    private var swatches: [CardPaint] { CardPaint.allCases.filter { InviteReward.unlocked || ($0 != .ember && $0 != .saffron) } }

    private var message: String {
        let link = ShareLinks.download(session).absoluteString
        if let r = content.rating { return String(localized: "\(content.place.name). \(r.word). I keep score of every spot on Chili: \(link)") }
        return String(localized: "\(content.place.name). I keep score of every spot on Chili: \(link)")
    }

    /// As big as the screen has room for, above the colours and the buttons.
    private var scale: CGFloat { min(0.83, max(0.58, (UIScreen.main.bounds.height - 344) / 640)) }

    private var colours: some View {
        HStack(spacing: 4) {
            ForEach(swatches) { p in
                Button { withAnimation(Weight.fade) { paint = p } } label: {
                    Circle().fill(p.fill ?? content.rating?.ground ?? Ember.emberLo)
                        .overlay(Circle().strokeBorder(Ember.line, lineWidth: 1))
                        .frame(width: 28, height: 28)
                        .overlay(Circle().inset(by: -4).strokeBorder(paint == p ? Ember.ink : .clear, lineWidth: 2))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(p.name).accessibilityAddTraits(paint == p ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: paint)
    }
    private var chips: some View {
        HStack(spacing: 8) {
            if content.photo != nil || venuePhoto != nil { ToggleChip(title: String(localized: "Photo"), on: $usePhoto) }
            if content.order != nil { ToggleChip(title: String(localized: "What I had"), on: $showOrder) }
        }
        .buttonStyle(.pressable)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    ShareCardView(content: effective, paint: paint, showOrder: showOrder)
                        .scaleEffect(scale)
                        .frame(width: 360 * scale, height: 640 * scale)
                        // Scaling doesn't shrink what a view catches: the full-size card sat over the colours and
                        // chips and swallowed their taps. The preview is only a picture.
                        .allowsHitTesting(false)
                        .clipShape(Corner.shape(Corner.card))
                        .overlay(Corner.shape(Corner.card).strokeBorder(Ember.line, lineWidth: 1))
                        .scaleEffect(appear ? 1 : 0.95)
                        .opacity(appear ? 1 : 0)
                        .animation(Weight.fade, value: paint)
                        .accessibilityElement().accessibilityLabel("\(content.rating?.word ?? String(localized: "Next on my list")), \(content.place.name)").accessibilityAddTraits(.isImage)
                    // What's on it, and its colour once you've earned others, in one row under it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { if swatches.count > 1 { colours }; chips }
                        VStack(spacing: 16) { if swatches.count > 1 { colours }; chips }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 12)
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Share your card")
            .ownClock()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    if let rendered {
                        // Instagram and Stories get the picture alone; Messages and the rest get it with the words.
                        RichShareButton(image: { rendered }, url: nil, text: message, title: content.place.name, counts: .visit, alert: alert) {
                            Label("Share to your story", systemImage: "square.and.arrow.up")
                                .font(Typo.headline).foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .emberFill(Capsule())
                        }
                        .buttonStyle(.pressable)
                        HStack(spacing: 10) {
                            QuickAction(icon: saved ? "checkmark" : "square.and.arrow.down", title: saved ? String(localized: "Saved") : String(localized: "Save image")) {
                                Task {
                                    switch await PhotoSaver.save(rendered) {
                                    case .saved:
                                        if !saved { ShareSeen.count(.visit, .saved, alert: alert) }
                                        withAnimation(Weight.settle) { saved = true }
                                    case .notAllowed: photosOff = true
                                    case .failed: notSaved = true
                                    }
                                }
                            }
                            QuickAction(icon: copied ? "checkmark" : "link", title: copied ? String(localized: "Copied") : String(localized: "Copy link")) {
                                UIPasteboard.general.string = message
                                withAnimation(Weight.settle) { copied = true }
                            }
                        }
                        .sensoryFeedback(.success, trigger: saved || copied)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, minHeight: 52)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 6)
                .background {
                    LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground, Theme.ground], startPoint: .top, endPoint: .bottom)
                        .padding(.top, -20).ignoresSafeArea()
                }
            }
            .alert("Photos is off for Chili. Turn it on in Settings to save the picture.", isPresented: $photosOff) {
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                Button("Not now", role: .cancel) {}
            }
            .alert("The picture couldn't be saved. Check that your iPhone has room.", isPresented: $notSaved) { Button("OK", role: .cancel) {} }
            .task {
                if content.photo == nil {
                    venuePhoto = await PlaceImages.shared.image(for: content.place, size: CGSize(width: 900, height: 810))
                }
                withAnimation(Weight.fade) { appear = true }
                render()
            }
            .onChange(of: paint) { _, _ in render() }
            .onChange(of: usePhoto) { _, _ in render() }
            .onChange(of: showOrder) { _, _ in render() }
        }
    }

    /// Quick taps through the paints render once, for the one you land on. (ImageRenderer has to run on the main thread.)
    @State private var renderTask: Task<Void, Never>?
    private func render() {
        renderTask?.cancel()
        saved = false   // it's another picture now
        renderTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let r = ImageRenderer(content: ShareCardView(content: effective, paint: paint, showOrder: showOrder))
            r.scale = 3
            rendered = r.uiImage
        }
    }
}

/// A picture into Photos, and whether it got there: the button said "Saved" after a "Don't Allow" too.
enum PhotoSaver {
    enum End { case saved, notAllowed, failed }

    nonisolated static func save(_ image: UIImage) async -> End {
        let may = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard may == .authorized || may == .limited else { return .notAllowed }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in _ = PHAssetCreationRequest.creationRequestForAsset(from: image) }
            return .saved
        } catch { return .failed }
    }
}

struct QuickAction: View {
    let icon: String, title: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .scaledFont(15, .semibold, cap: 1.8)
                .foregroundStyle(Ember.ink)
                .frame(maxWidth: .infinity, minHeight: 46)
                .glass(Capsule(), dark: true, shadow: false)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.pressable)
    }
}
