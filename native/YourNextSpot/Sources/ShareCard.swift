import SwiftUI
import StoreKit
import CoreImage.CIFilterBuiltins
import Photos

// MARK: - Share cards: a story-sized poster of a spot, coloured by how much you loved it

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
    /// "No. 0001" on the founder's own card, nil for everyone else; small in the corner by the App Store line.
    var memberNo: String? = nil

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
                                photo: CoverPrefs.shared.usesVenue(place.id) ? nil : visit?.photoFiles.first.flatMap(Photos.load),
                                memberNo: Session.shared.memberNumberText)
    }

    var kicker: String {
        switch rating {
        case .obsessed: String(localized: "Officially obsessed with")
        case .goBack: String(localized: "Would go back to")
        case .solid: String(localized: "Solid spot alert")
        case .meh: String(localized: "Honest review: meh")
        case .never: String(localized: "Never again")
        case nil: String(localized: "Next on my list")
        }
    }
}

/// Backgrounds to choose from. The default follows the rating.
enum CardPaint: String, CaseIterable, Identifiable {
    // Only colours that sit well under the photo's dark fade: the rating's own, chilli red and burgundy.
    case rating, chilli, burgundy
    /// Unlocked by bringing three friends.
    case ember, saffron
    var id: String { rawValue }
    func fill(for r: Rating?) -> Color {
        switch self {
        // The hot ratings keep their own red; cooler verdicts (grey, green, gold) clash with the fade, so use chilli.
        case .rating: (r.map { $0.rawValue >= Rating.goBack.rawValue } ?? false) ? r!.color : Color(uiColor: UIColor(hex: 0xC21E2B))
        case .chilli: Color(uiColor: UIColor(hex: 0xC21E2B))
        case .burgundy: Color(uiColor: UIColor(hex: 0x8E0F1E))
        case .ember: Color(uiColor: UIColor(hex: 0x3A1410))
        case .saffron: Color(uiColor: UIColor(hex: 0x8A4A0C))
        }
    }
    var lightPaper: Bool { false }
    /// What the colour's called, under the row of dots.
    var name: String {
        switch self {
        case .rating: String(localized: "Verdict colour")
        case .chilli: String(localized: "Chilli red")
        case .burgundy: String(localized: "Burgundy")
        case .ember: String(localized: "Ember")
        case .saffron: String(localized: "Saffron")
        }
    }
}

/// The poster itself: 360 × 640 points, rendered at 3x (1080 × 1920) for Stories.
struct ShareCardView: View {
    let content: ShareCardContent
    var paint: CardPaint = .rating
    var showOrder = true
    var link: URL
    /// A colour picked from the photo, in place of the paint.
    var custom: UIColor? = nil

    private var bg: Color { custom.map(Color.init(uiColor:)) ?? paint.fill(for: content.rating) }
    private var ink: Color { paint.lightPaper ? Color(uiColor: UIColor(hex: 0x1E1A16)) : .white }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1. The photo, edge to edge, like an album cover.
            ZStack(alignment: .bottomLeading) {
                if let photo = content.photo {
                    Color.clear.overlay(Image(uiImage: photo).resizable().scaledToFill())
                } else {
                    // No photo: the name fills the room one would have, as it does on the spot's page.
                    KindLight(kind: content.place.experience)
                    BigName(name: content.place.name, fit: NameFit.fit(content.place.name, from: .poster, width: 316, height: 240, maxLines: 4,
                                                                      traits: UITraitCollection(preferredContentSizeCategory: .large)))
                        .foregroundStyle(.white).dynamicTypeSize(.large)
                        .padding(.horizontal, 22).padding(.bottom, content.rating == nil ? 16 : 44)
                        .zIndex(1)
                }
                // The logo and the date sit in the first 48 points: shade that holds that far, so they read on a white photo too.
                LinearGradient(stops: [.init(color: .black.opacity(0.62), location: 0), .init(color: .black.opacity(0.58), location: 0.36), .init(color: .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .frame(height: 144).frame(maxHeight: .infinity, alignment: .top)
                // Melt into the poster colour so the photo and the text read as one piece, not two glued together.
                LinearGradient(colors: [.clear, bg], startPoint: UnitPoint(x: 0.5, y: 0.7), endPoint: .bottom)
            }
            // The photo takes whatever the words leave, so the words never get squeezed or cut off at the bottom.
            .frame(maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
            .clipped()
            .overlay(alignment: .top) {
                HStack(spacing: 8) {
                    Image("Logo").resizable().scaledToFill().frame(width: 28, height: 28)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Text("chili").font(Typo.fixedDisplay(20))
                    Spacer()
                    if let d = content.dateLine { Text(d).font(.system(size: 13, weight: .semibold)) }
                }
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.3), radius: 6)
                .padding(20)
            }
            .overlay(alignment: .bottomLeading) {
                if let r = content.rating {
                    HStack(spacing: 7) {
                        RatingMark(rating: r, size: 18)
                        Text(r.word).font(.system(size: 15, weight: .bold))
                    }
                    .foregroundStyle(Color(uiColor: UIColor(hex: 0x1E1A16)))
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.white, in: Capsule())
                    .shadow(color: .black.opacity(0.15), radius: 8, y: 4)
                    .padding(.leading, 22)
                    .offset(y: 18)
                }
            }
            .zIndex(1)

            // 2. The verdict. The pill above already says it, so the kicker only shows when there's no rating.
            VStack(alignment: .leading, spacing: 0) {
                if content.rating == nil {
                    Text(content.kicker).font(.system(size: 15, weight: .semibold)).opacity(0.85).padding(.bottom, 2)
                }
                if content.photo != nil {
                    Text(content.place.name).font(Typo.fixedDisplay(nameSize))
                        .lineLimit(2).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
                }
                Text([content.place.area, content.place.city].filter { !$0.isEmpty }.joined(separator: ", "))
                    .font(.system(size: 15)).opacity(0.8).lineLimit(1)
                    .padding(.top, 4)

                // 3. Two facts side by side, like a ticket stub.
                let facts = cardFacts
                if !facts.isEmpty {
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(Array(facts.enumerated()), id: \.offset) { i, f in
                            if i > 0 { Rectangle().fill(ink.opacity(0.2)).frame(width: 1).padding(.horizontal, 14) }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(f.0).font(.system(size: 12, weight: .medium)).opacity(0.7)
                                Text(f.1).font(.system(size: 15, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 18)
                }

                // 4. The way in for whoever sees it.
                HStack(spacing: 12) {
                    QRCode(text: link.absoluteString).frame(width: 42, height: 42)
                        .padding(5).background(.white, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Keep score of every spot").font(.system(size: 14, weight: .semibold))
                        Text("Chili on the App Store").font(.system(size: 12)).opacity(0.8)
                    }
                    Spacer(minLength: 0)
                    if let n = content.memberNo {
                        Text(n).font(.system(size: 12, weight: .semibold).monospacedDigit()).tracking(0.4).opacity(0.7)
                            .accessibilityLabel("Member number \(n.dropFirst(4))")
                    }
                }
                .padding(.top, 16)
                .overlay(alignment: .top) { Rectangle().fill(ink.opacity(0.18)).frame(height: 1) }
                .padding(.top, 20)
            }
            .padding(.horizontal, 22)
            .padding(.top, content.rating == nil ? 22 : 32)
            .padding(.bottom, 24)
            .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(ink)
        .frame(width: 360, height: 640)
        .background(bg)
        .clipped()
        .environment(\.colorScheme, .light)
        // Drawn at a fixed size: the text never grows with Dynamic Type.
        .dynamicTypeSize(.large)
    }

    /// Big for short names, smaller for long ones, so most names sit on one line.
    private var nameSize: CGFloat {
        switch content.place.name.count {
        case ..<13: 40
        case ..<20: 34
        default: 30
        }
    }

    private var cardFacts: [(String, String)] {
        var out: [(String, String)] = []
        if showOrder, let o = OrderText.summary(content.order) { out.append((String(localized: "Get the"), o.prefix(1).uppercased() + o.dropFirst())) }
        if let r = content.rankLine { out.append((String(localized: "Ranked"), r)) }
        return out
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
    /// One of the photo's own colours, when picked (nil is a Chili red).
    @State private var custom: UIColor?
    @State private var photoColours: [UIColor] = []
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

    /// Obsessed already paints the card chilli red, so don't offer the same red twice.
    private var swatches: [CardPaint] {
        CardPaint.allCases.filter { !($0 == .burgundy && content.rating == .obsessed) && (InviteReward.unlocked || ($0 != .ember && $0 != .saffron)) }
    }

    private var message: String {
        let link = ShareLinks.download(session).absoluteString
        if let r = content.rating { return String(localized: "\(content.place.name). \(r.word). I keep score of every spot on Chili: \(link)") }
        return String(localized: "\(content.place.name). I keep score of every spot on Chili: \(link)")
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    // Colour and what's on it, as one quiet row of controls.
                    HStack(spacing: 8) {
                        ForEach(swatches) { p in
                            Button { withAnimation(Weight.settle) { custom = nil; paint = p } } label: {
                                Circle().fill(p.fill(for: content.rating))
                                    .frame(width: 26, height: 26)
                                    .overlay(Circle().strokeBorder(Theme.ink.opacity(0.12), lineWidth: 1))
                                    .padding(3)
                                    .overlay(Circle().strokeBorder(custom == nil && paint == p ? Theme.ink : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.pressable)
                            .accessibilityLabel(p.name)
                        }
                        if !photoColours.isEmpty {
                            Rectangle().fill(Theme.ink.opacity(0.15)).frame(width: 1, height: 22)
                            ForEach(Array(photoColours.enumerated()), id: \.offset) { i, c in
                                Button { withAnimation(Weight.settle) { custom = c } } label: {
                                    Circle().fill(Color(uiColor: c))
                                        .frame(width: 26, height: 26)
                                        .overlay(Circle().strokeBorder(Theme.ink.opacity(0.12), lineWidth: 1))
                                        .padding(3)
                                        .overlay(Circle().strokeBorder(custom == c ? Theme.ink : .clear, lineWidth: 2))
                                }
                                .buttonStyle(.pressable)
                                .accessibilityLabel("Colour \(i + 1) from the photo")
                            }
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .glass(Capsule(), shadow: false)
                    .sensoryFeedback(.selection, trigger: paint)
                    // Which colour that is: the dots alone don't say.
                    Text(custom != nil ? String(localized: "From your photo") : (paint == .rating ? "\(paint.name)\(content.rating.map { ": \($0.word)" } ?? "")" : paint.name))
                        .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                        .contentTransition(.opacity)
                        .animation(Weight.settle, value: paint)

                    HStack(spacing: 8) {
                        if content.photo != nil || venuePhoto != nil { ToggleChip(title: String(localized: "Photo"), on: $usePhoto) }
                        if content.order != nil { ToggleChip(title: String(localized: "What I had"), on: $showOrder) }
                    }
                    .buttonStyle(.pressable)
                    ShareCardView(content: effective, paint: paint, showOrder: showOrder, link: ShareLinks.download(session), custom: custom)
                        .scaleEffect(0.74)
                        .frame(width: 360 * 0.74, height: 640 * 0.74)
                        // Scaling doesn't shrink what a view catches: the full-size card sat over the colour dots and
                        // chips above it and swallowed their taps. The preview is only a picture.
                        .allowsHitTesting(false)
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                        .shadow(color: .black.opacity(0.15), radius: 22, y: 12)
                        .scaleEffect(appear ? 1 : 0.9)
                        .opacity(appear ? 1 : 0)
                        .animation(Weight.settle, value: paint)
                        .animation(Weight.fade, value: custom)

                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Theme.margin)
                .padding(.vertical, 12)
            }
            .background(Theme.ground.ignoresSafeArea())
            .navigationTitle("Show it off")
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
            .onChange(of: custom) { _, _ in render() }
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
            // The photo's own colours, worked out again whenever the photo changes.
            let photo = effective.photo
            let colours = photo.map { PhotoPalette.colors(from: $0) } ?? []
            if colours.map(\.description) != photoColours.map(\.description) {
                photoColours = colours
                if let c = custom, !colours.contains(c) { custom = nil }
            }
            let r = ImageRenderer(content: ShareCardView(content: effective, paint: paint, showOrder: showOrder, link: ShareLinks.download(session), custom: custom))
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
