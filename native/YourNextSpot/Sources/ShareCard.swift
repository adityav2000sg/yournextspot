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

/// The shape a picture was taken in, and what that means for a card.
enum PictureShape {
    /// Width over height. Never narrower than a phone's own upright photo, or wider than a film.
    static func ratio(_ i: UIImage) -> CGFloat { i.size.height > 0 ? min(1.78, max(0.75, i.size.width / i.size.height)) : 1 }
    /// Lying down: shown whole, with colour above it, instead of cut to an upright one.
    static func wide(_ i: UIImage) -> Bool { ratio(i) > 1.15 }
}

/// What colour the card is. The verdict's own, or cream; the other two are earned.
enum CardPaint: String, CaseIterable, Identifiable {
    case rating, cream
    /// Unlocked by bringing three friends.
    case ember, saffron
    var id: String { rawValue }
    func fill(for r: Rating?) -> Color {
        switch self {
        case .rating: r?.ground ?? Ember.emberLo
        case .cream: Ember.paper
        case .ember: Color(uiColor: UIColor(hex: 0x3A1410))
        case .saffron: Color(uiColor: UIColor(hex: 0x8A4A0C))
        }
    }
    func ink(for r: Rating?) -> Color {
        switch self {
        case .rating: r?.onGround ?? Ember.paper
        case .cream: Theme.inkOnLight
        case .ember, .saffron: Ember.paper
        }
    }
    /// What the colour's called, for VoiceOver.
    var name: String {
        switch self {
        case .rating: String(localized: "Verdict colour")
        case .cream: String(localized: "Cream")
        case .ember: String(localized: "Ember")
        case .saffron: String(localized: "Saffron")
        }
    }
}

/// The card itself: 360 × 640 points, rendered at 3x (1080 × 1920) for Stories. The finished card after a log (MomentView),
/// in a story's shape: the picture with nothing printed on it, then the verdict, the name and where it is.
/// Instagram draws over the top 87 points and the bottom 64: only picture and colour up there, only the logo down here.
struct ShareCardView: View {
    let content: ShareCardContent
    var paint: CardPaint = .rating
    var showOrder = true

    private var bg: Color { paint.fill(for: content.rating) }
    private var ink: Color { paint.ink(for: content.rating) }
    private static let side: CGFloat = 24, width: CGFloat = 360

    var body: some View {
        let wide = content.photo.map(PictureShape.wide) ?? false
        VStack(alignment: .leading, spacing: 0) {
            // The picture takes whatever the words leave, so the words never get squeezed or cut off at the bottom.
            if let photo = content.photo, !wide {
                Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }.frame(maxHeight: .infinity).clipped()
            } else {
                // A wide picture, whole, with the name above it. No picture: the name takes its room.
                let tall = Self.width / (content.photo.map(PictureShape.ratio) ?? 1)
                bigName(height: content.photo == nil ? 340 : max(56, 440 - tall - 112), lines: content.photo == nil ? 5 : 3)
                    .padding(.top, 96)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: content.photo == nil ? .topLeading : .bottomLeading)
                    .padding(.bottom, 16)
                if let photo = content.photo {
                    Color.clear.overlay { Image(uiImage: photo).resizable().scaledToFill() }.frame(height: tall).clipped()
                }
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Text(content.rating?.word ?? String(localized: "Next on my list")).font(Typo.fixedDisplay(52)).tracking(-0.8)
                        .lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    if let r = content.rating {
                        // On its own colour the symbol is cut out of the words' colour; on cream and the earned ones it keeps its own.
                        RatingMark(rating: r, size: 48, ground: paint == .rating)
                    }
                }
                if content.photo != nil, !wide {
                    Text(content.place.name).font(.system(size: 19, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                }
                Text([content.place.area, content.place.city].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.system(size: 15)).opacity(0.9).lineLimit(1).minimumScaleFactor(0.8).padding(.top, 4)
                if let fact { Text(fact).font(.system(size: 15)).opacity(0.9).lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.top, 4) }
                HStack(spacing: 8) {
                    Image("Logo").resizable().scaledToFill().frame(width: 26, height: 26).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Text("chili").font(Typo.fixedDisplay(20))
                }
                .padding(.top, 20)
            }
            .padding(.horizontal, Self.side).padding(.top, 16).padding(.bottom, 28)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ink)
        .frame(width: Self.width, height: 640)
        .background(bg)
        .clipped()
        .environment(\.colorScheme, .light)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    private func bigName(height: CGFloat, lines: Int) -> some View {
        BigName(name: content.place.name, fit: .fit(content.place.name, from: content.photo == nil ? .poster : .hero, width: Self.width - Self.side * 2, height: height, maxLines: lines,
                                                    traits: UITraitCollection(preferredContentSizeCategory: .large)))
            .padding(.horizontal, Self.side)
    }

    /// One thing worth passing on: what to order, or where you rank it.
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
                    Circle().fill(p.fill(for: content.rating))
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
                    // Its colour and what's on it, in one row under it.
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 16) { colours; chips }
                        VStack(spacing: 16) { colours; chips }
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
                withAnimation { appear = true }
                if content.photo == nil {
                    venuePhoto = await PlaceImages.shared.image(for: content.place, size: CGSize(width: 900, height: 810))
                }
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
