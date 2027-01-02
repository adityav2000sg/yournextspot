import SwiftUI
import AVKit

// MARK: - A visit's photos and videos: a swipeable strip, and a full-screen viewer that swipes across all of them.

/// One photo or video on a visit: a file on this phone, or a link (a friend's, from the server).
struct MediaItem: Identifiable, Hashable {
    enum Kind: Hashable { case photo, video }
    let id: String
    let kind: Kind
    var file: String? = nil
    var url: URL? = nil

    /// Your own visit's photos, in the order you added them.
    static func of(_ v: Visit) -> [MediaItem] {
        v.photoFiles.map { MediaItem(id: $0, kind: .photo, file: $0) }
            + v.videoFiles.map { MediaItem(id: $0, kind: .video, url: Videos.url($0)) }
    }
    /// One on a shared visit, from the server.
    static func of(_ m: Outing.Media) -> MediaItem? {
        MediaFetch.resolve(m.url).map { MediaItem(id: m.id, kind: m.kind == "video" ? .video : .photo, url: $0) }
    }
}

/// The picture for a photo or a video's first frame, from this phone or the server.
struct MediaPicture: View {
    let item: MediaItem
    var fill = true
    var maxSide = 1600
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: fill ? .fill : .fit)
            } else {
                // The frame holds its size while the photo comes in: a quiet wash, no spinner.
                Rectangle().fill(Ember.ink.opacity(0.06))
            }
        }
        .task(id: item.id) { await load() }
    }

    private func load() async {
        if item.kind == .photo, let f = item.file {
            image = PhotoCache.image(f, maxSide: maxSide)
        } else if item.kind == .photo, let url = item.url {
            if let data = await MediaFetch.data(url) { image = UIImage(data: data) }
        } else if let url = item.url {
            let gen = AVAssetImageGenerator(asset: MediaFetch.asset(url))
            gen.appliesPreferredTrackTransform = true
            gen.maximumSize = CGSize(width: maxSide, height: maxSide)
            if let cg = try? await gen.image(at: .zero).image { image = UIImage(cgImage: cg) }
        }
        if image == nil { failed = true }
    }
}

/// Page dots for a strip of photos: the current one a little wider. Quiet white on imagery.
struct PageDots: View {
    let count: Int
    let page: Int
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { i in
                Capsule().fill(.white.opacity(i == page ? 1 : 0.5))
                    .frame(width: i == page ? 16 : 6, height: 6)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 8)
        .background(.black.opacity(0.25), in: Capsule())
        .animation(Weight.fade, value: page)
        .accessibilityElement()
        .accessibilityLabel("Photo \(page + 1) of \(count)")
    }
}

/// A visit's photos and videos, full width: swipe through them, tap one to open it full screen.
struct MediaCarousel: View {
    let items: [MediaItem]
    var height: CGFloat = 340
    var onOpen: (Int) -> Void
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                MediaPicture(item: item)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                    .overlay { if item.kind == .video { PlayMark() } }
                    .contentShape(Rectangle())
                    .onTapGesture { onOpen(i) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityLabel(item.kind == .video ? "Video" : "Photo")
                    .accessibilityHint("Opens it full screen")
                    .tag(i)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: height)
        .overlay(alignment: .bottom) {
            if items.count > 1 { PageDots(count: items.count, page: page).padding(.bottom, 12).allowsHitTesting(false) }
        }
        .sensoryFeedback(.selection, trigger: page)
    }
}

/// The play button on a video's first frame.
struct PlayMark: View {
    var size: CGFloat = 56
    var body: some View {
        Image(systemName: "play.fill")
            .font(.system(size: size * 0.4, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(.black.opacity(0.4), in: Circle())
            .allowsHitTesting(false)
    }
}

/// Every photo and video on a visit, full screen on black. Swipe sideways for the next one, pinch or double-tap
/// to zoom a photo, swipe down to close.
struct MediaViewer: View {
    let items: [MediaItem]
    @State var page: Int
    @Environment(\.dismiss) private var dismiss
    @State private var drop: CGFloat = 0
    @State private var zoomed = false
    @State private var closes = 0

    init(items: [MediaItem], start: Int) {
        self.items = items
        _page = State(initialValue: min(max(0, start), max(0, items.count - 1)))
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.opacity(1 - min(0.7, drop / 500)).ignoresSafeArea()
            TabView(selection: $page) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    Group {
                        // Below Close and the count: a player's own buttons sit in its top corners, right where those are.
                        if item.kind == .video {
                            VideoPage(item: item, active: page == i).padding(.top, 60) // design-ok: the 44 button above it, with 8 on each side
                        }
                        else { ZoomablePhoto(item: item, zoomed: $zoomed, onPull: { drop = $0 }, onDismiss: close) }
                    }
                    .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .ignoresSafeArea()
            HStack {
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 44, overImagery: true) { dismiss() }
                Spacer()
                if items.count > 1 {
                    Text("\(page + 1) of \(items.count)")
                        .font(.system(.subheadline, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.black.opacity(0.35), in: Capsule())
                }
            }
            .padding(.horizontal, 16).padding(.top, 8)
            .allowsHitTesting(drop == 0)
            .opacity(drop > 0 ? max(0, 1 - drop / 150) : 1)
        }
        .statusBarHidden()
        .ownClock()
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.impact(weight: .light), trigger: closes)
        .onChange(of: page) { _, _ in zoomed = false; drop = 0 }
    }

    private func close() { closes += 1; dismiss() }
}

/// One full-screen photo you can pinch, pan and double-tap.
private struct ZoomablePhoto: View {
    let item: MediaItem
    @Binding var zoomed: Bool
    var onPull: (CGFloat) -> Void
    var onDismiss: () -> Void
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image { ZoomingImage(image: image, zoomed: $zoomed, onPull: onPull, onDismiss: onDismiss) }
            else { ProgressView().tint(.white).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: item.id) {
            if let f = item.file { image = PhotoCache.image(f, maxSide: 2400) }
            else if let url = item.url, let data = await MediaFetch.data(url) { image = UIImage(data: data) }
        }
        .accessibilityLabel("Photo")
    }
}

/// UIKit's zooming scroll view: real pinch, pan when zoomed, double-tap in and out, and pull down to close.
/// (A SwiftUI drag on the pager would stop it paging, so the pull lives here.)
private struct ZoomingImage: UIViewRepresentable {
    let image: UIImage
    @Binding var zoomed: Bool
    var onPull: (CGFloat) -> Void
    var onDismiss: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UIScrollView {
        let s = UIScrollView()
        s.delegate = context.coordinator
        s.minimumZoomScale = 1
        s.maximumZoomScale = 4
        s.showsHorizontalScrollIndicator = false
        s.showsVerticalScrollIndicator = false
        s.contentInsetAdjustmentBehavior = .never
        s.alwaysBounceVertical = true
        s.isDirectionalLockEnabled = true
        s.backgroundColor = .clear
        let iv = UIImageView(image: image)
        iv.contentMode = .scaleAspectFit
        iv.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        iv.isUserInteractionEnabled = true
        s.addSubview(iv)
        context.coordinator.imageView = iv
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.doubleTap(_:)))
        tap.numberOfTapsRequired = 2
        s.addGestureRecognizer(tap)
        return s
    }

    func updateUIView(_ s: UIScrollView, context: Context) {
        context.coordinator.parent = self
        if s.zoomScale == 1, let iv = context.coordinator.imageView, iv.frame.size != s.bounds.size {
            iv.frame = CGRect(origin: .zero, size: s.bounds.size)
            s.contentSize = s.bounds.size
        }
        if !zoomed, s.zoomScale > 1 { s.setZoomScale(1, animated: true) }
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var parent: ZoomingImage
        weak var imageView: UIImageView?
        private let haptic = UIImpactFeedbackGenerator(style: .light)
        init(_ parent: ZoomingImage) { self.parent = parent }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

        func scrollViewDidScroll(_ s: UIScrollView) {
            guard s.zoomScale <= 1.01 else { return }
            parent.onPull(max(0, -s.contentOffset.y))
        }

        func scrollViewWillEndDragging(_ s: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
            guard s.zoomScale <= 1.01 else { return }
            if -s.contentOffset.y > 110 || (velocity.y < -1.6 && -s.contentOffset.y > 30) { parent.onDismiss() }
        }

        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
            let z = scale > 1.01
            if parent.zoomed != z { DispatchQueue.main.async { self.parent.zoomed = z } }
        }

        @objc func doubleTap(_ g: UITapGestureRecognizer) {
            guard let s = g.view as? UIScrollView else { return }
            haptic.impactOccurred()
            if s.zoomScale > 1 {
                s.setZoomScale(1, animated: true)
            } else {
                let p = g.location(in: imageView)
                let size = CGSize(width: s.bounds.width / 2.5, height: s.bounds.height / 2.5)
                s.zoom(to: CGRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }
}

/// One full-screen video: plays when you land on it, pauses when you swipe away. Until it moves you see its first
/// frame: a player on its own is plain black for as long as the video takes to start.
private struct VideoPage: View {
    let item: MediaItem
    let active: Bool
    @State private var player: AVPlayer?
    @State private var moving = false

    var body: some View {
        ZStack {
            if let player { VideoPlayer(player: player) }
            if !moving {
                ZStack {
                    Color.black
                    MediaPicture(item: item, fill: false)
                    ProgressView().tint(.white).padding(16).background(.black.opacity(0.4), in: Circle())
                }
                .allowsHitTesting(false)
            }
        }
        .task(id: item.id) {
            if player == nil, let url = item.url { player = AVPlayer(playerItem: AVPlayerItem(asset: MediaFetch.asset(url))) }
            if active { player?.play() }
            // It can't be played (no signal, say): the player shows that itself.
            while let p = player, !moving, !Task.isCancelled {
                if p.currentTime().seconds > 0.05 || p.currentItem?.status == .failed { moving = true; return }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        .onChange(of: active) { _, on in if on { player?.play() } else { player?.pause() } }
        .onDisappear { player?.pause() }
        .accessibilityLabel("Video")
    }
}

// MARK: - Your visit, to look at (Edit is a button on it, not what a tap does)

struct VisitDetailView: View {
    let visit: Visit
    var onEdit: () -> Void
    var onShare: () -> Void
    var onDelete: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.dismiss) private var dismiss
    @State private var opening: Int?
    @State private var deleting = false
    /// Past the photo: the buttons get a solid bar under them, so chips don't scroll through them half-cut.
    @State private var scrolled = false
    @ObservedObject private var outings = OutingStore.shared
    @EnvironmentObject private var store: Store
    @State private var heroPhoto = false
    /// The picture is the map of its street, in the page's own light or dark.
    private var onStreet: Bool { media.isEmpty && !heroPhoto && visit.place.hasStreet }
    /// The time you went before this one.
    private var before: Visit? {
        let all = store.visits(at: visit.place)
        guard let i = all.firstIndex(where: { $0.id == visit.id }), i + 1 < all.count else { return nil }
        return all[i + 1]
    }

    /// Yours first, then everyone else's from a shared visit. Whose each one is, is under Together.
    private var media: [MediaItem] { MediaItem.of(visit) + (outing?.media ?? []).filter { $0.mine != true }.compactMap(MediaItem.of) }
    private var occasions: [String] { visit.vibes.filter(VibeWords.isOccasion) }
    private var vibes: [String] { visit.vibes.filter { !VibeWords.isOccasion($0) } }
    private var cost: String? { visit.answer("cost").map { Money.shown($0, country: visit.place.country) } }
    private var others: [(String, String)] {
        visit.answers.filter { !["order", "dishes", "cost", "costTable", "The dish", "Your order", "Your poison", "The damage"].contains($0.key) }
            .filter { !$0.value.trimmingCharacters(in: .whitespaces).isEmpty }
            .sorted { $0.key < $1.key }
            .map { (Experience.answerLabel($0.key), $0.value) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                top
                VStack(alignment: .leading, spacing: 0) {
                    heading
                    if !visit.vibes.isEmpty { chips.padding(.top, 16) }
                    if !visit.note.isEmpty {
                        Text("\u{201C}\(visit.note)\u{201D}").font(.system(.body)).foregroundStyle(Ember.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 20)
                    }
                    TidyStack(spacing: 32) {
                        if !visit.orderItems.isEmpty { VisitDishes(items: visit.orderItems, title: String(localized: "What you had"), yours: true) }
                        facts
                        // A shared visit: who else came, how they rated it, their photos and the split.
                        if visit.outingId != nil { TogetherSection(visit: visit) } else {
                            // A friend who looks like they were there: one tap links it for both of you. Never on a
                            // visit that's just yours.
                            if !visit.isJustMe {
                                WentWith(visit: visit)
                                PastVisitLine(visitID: visit.id)
                                GuestLinksSection(visit: visit)
                            }
                        }
                        // Friends' chilis and comments on it, once there are any.
                        OwnVisitConversation(clientKey: visit.id)
                        if let b = before {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("The time before").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                                NavigationLink(value: Route.visit(b.id)) {
                                    LinkRow(title: b.dayAndMeal, line: b.rating.word) { VisitPhoto(visit: b).frame(width: 56, height: 56).accessibilityHidden(true) }
                                }
                                .buttonStyle(.row)
                            }
                        }
                        HStack(spacing: 12) {
                            Button("Share") { onShare() }.buttonStyle(QuietButtonStyle(height: 52))
                            // Asked right here, on the button you pressed, before the visit closes.
                            Button("Delete") { deleting = true }.buttonStyle(QuietButtonStyle(height: 52, tint: .red))
                                .confirmationDialog(Outing.deleteQuestion(visit), isPresented: $deleting, titleVisibility: .visible) {
                                    Button("Delete", role: .destructive) { onDelete() }
                                }
                        }
                    }
                    .padding(.top, 32)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 20)
                .padding(.bottom, 48)
            }
            .readableColumn()
        }
        .ignoresSafeArea(edges: .top)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > (media.isEmpty ? heroHeight - 40 : 420) - 80 } action: { _, s in
            withAnimation(Weight.fade) { scrolled = s }
        }
        // No edge until the bar has a ground of its own: over the photo it drew a grey strip.
        .solidTopEdge(scrolled)
        .lightClock(!scrolled && !onStreet, shade: !media.isEmpty || heroPhoto)
        .background(Theme.ground)
        .task { if visit.outingId == nil { await PastVisits.shared.load() } }
        .overlay(alignment: .top) {
            HStack {
                IconCircle(icon: "chevron.left", label: String(localized: "Back"), size: 44, overImagery: !scrolled) { dismiss() }
                Spacer()
                Button { onEdit() } label: {
                    // In the largest text the name between the buttons needs the room the word takes.
                    if scrolled, typeSize.isAccessibilitySize { Image(systemName: "pencil").accessibilityLabel("Edit") } else { Label("Edit", systemImage: "pencil") }
                }
                    .buttonStyle(GlassButtonStyle(height: 44, wide: false, dark: false))
                    .accessibilityHint("Change this visit")
            }
            .overlay {
                if scrolled {
                    Text(visit.place.name).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.87).multilineTextAlignment(.center)
                        .frame(maxWidth: 170)
                        .accessibilityAddTraits(.isHeader)
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 4).padding(.bottom, 8)
            .background {
                if scrolled {
                    VStack(spacing: 0) { Theme.ground; Hairline() }
                        .ignoresSafeArea(edges: .top)
                        .transition(.opacity)
                }
            }
        }
        .fullScreenCover(item: Binding(get: { opening.map(Opening.init) }, set: { opening = $0?.index })) { o in
            MediaViewer(items: media, start: o.index)
        }
        .sensoryFeedback(.selection, trigger: opening)
    }

    private struct Opening: Identifiable { let index: Int; var id: Int { index } }

    /// Room for the name and the line under it at the largest text, clear of the buttons.
    private var heroHeight: CGFloat { typeSize.isAccessibilitySize ? 500 : 340 }

    @ViewBuilder private var top: some View {
        if media.isEmpty {
            ZoomLink(value: Route.place(visit.place)) {
                SpotHero(place: visit.place, size: CGSize(width: 900, height: 680), detail: visit.place.kindLine, topInset: typeSize.isAccessibilitySize ? 130 : 100, credited: true, hasPhoto: $heroPhoto)
                    .frame(height: heroHeight).frame(maxWidth: .infinity).clipped()
                    // The street map takes no taps of its own, so the whole picture has to be named as the button.
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "chevron.right").scaledFont(13, .bold, cap: 1.35).foregroundStyle(onStreet ? Ember.ink3 : Ember.paper).padding(.horizontal, 20).padding(.vertical, 24).accessibilityHidden(true)
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(HeavyPressStyle(shrink: false))
            .accessibilityHint("Opens \(visit.place.name)")
        } else {
            MediaCarousel(items: media, height: 420) { opening = $0 }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !media.isEmpty {
                NavigationLink(value: Route.place(visit.place)) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(visit.place.name).typo(.title).foregroundStyle(Ember.ink)
                            Text(visit.place.kindLine).font(Typo.secondary).foregroundStyle(Ember.ink2)
                        }
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        EmberChevron()
                    }
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                    .accessibilityElement(children: .combine)
                }
                .buttonStyle(.row)
                .accessibilityHint("Opens \(visit.place.name)")
            }
            // Side by side when both fit, else the day goes underneath: squeezed, the verdict broke in the middle of a word.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { verdict; day }
                VStack(alignment: .leading, spacing: 8) { verdict; day }
            }
            if let o = outing, let e = o.edited, e.by.id != Session.shared.user?.id {
                let who = FirstName.of(e.by.name)
                Text("\(who) changed \(e.words) \(e.at.formatted(.relative(presentation: .named))).")
                    .font(Typo.caption).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            if visit.isJustMe {
                Label("Just me", systemImage: "lock.fill").font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink2)
                    .accessibilityLabel("Only you can see this visit")
            }
        }
    }

    /// Opens every visit you gave that verdict.
    private var verdict: some View {
        NavigationLink(value: Route.visitsOf(SpotsScope(ratings: [visit.rating]))) {
            HStack(spacing: 8) {
                RatingMark(rating: visit.rating, size: 18)
                Text(visit.rating.word).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                EmberChevron()
            }
            .padding(.horizontal, 12).frame(minHeight: 44)
            .quiet(Capsule())
        }
        .buttonStyle(.pressable)
        .accessibilityHint("Opens your other visits like this")
        .accessibilityIdentifier("visit.verdict")
    }

    private var day: some View {
        Text(visit.dayAndMeal).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink2)
    }

    /// What it was and how it felt. Each opens your visits with the same word, which is what you gave it for.
    private var chips: some View {
        FlowLayout(spacing: 8) {
            ForEach(occasions + vibes, id: \.self) { w in
                NavigationLink(value: Route.visitsOf(SpotsScope(vibes: [w]))) {
                    HStack(spacing: 8) { Text(loc(w)).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink); EmberChevron() }
                        .padding(.horizontal, 12).frame(minHeight: 44)
                        .quiet(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityHint("Opens your other visits like this")
                .accessibilityIdentifier("visit.word")
            }
        }
    }

    /// The visit as everyone sees it, once it's shared and loaded.
    private var outing: Outing? { visit.outingId.flatMap { outings.byId[$0] } }

    @ViewBuilder private var facts: some View {
        // Said once: the bill and who came have their own parts further down.
        let billed = outing?.bill != nil
        // Who came is under Together on a shared visit, and has its own rows on any other, unless the shared part isn't here yet.
        let company = visit.outingId != nil && outing == nil ? store.companyNames(visit) : []
        let rows: [(String, String, String)] = [
            billed ? nil : cost.map { ("creditcard.fill", String(localized: "Paid"), $0) },
            company.isEmpty ? nil : ("person.2.fill", String(localized: "Went with"), Outing.list(company)),
        ].compactMap { $0 } + others.map { ("text.quote", $0.0, $0.1) }
        if !rows.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: r.0).font(.system(.subheadline)).foregroundStyle(Ember.ink2).frame(width: 22)
                        Text(r.1).font(.system(.subheadline)).foregroundStyle(Ember.ink2).words()
                        Spacer(minLength: 12)
                        Text(r.2).font(.system(.subheadline, weight: .medium)).foregroundStyle(Ember.ink).multilineTextAlignment(.trailing)
                    }
                    .padding(.horizontal, 16).padding(.vertical, 12)
                    .lineBelow(i < rows.count - 1)
                }
            }
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
        }
    }
}

/// What someone had, one dish a row with how many on the right.
struct VisitDishes: View {
    let items: [OrderItem]
    var title: String
    /// Your own visit. On a friend's, a dish opens only when you've had it too.
    var yours = false
    @EnvironmentObject private var store: Store
    @State private var had: [String: BestDish] = [:]

    /// "Tawa Sea Bream, Okra Fries" typed as one line is two dishes, each on its own row.
    private var dishes: [OrderItem] {
        items.flatMap { d in
            let parts = BestDish.split(d.name)
            return parts.count < 2 ? [d] : parts.map { p in var one = d; one.id = UUID(); one.name = p; return one }
        }
    }

    var body: some View {
        let dishes = self.dishes
        VStack(alignment: .leading, spacing: 4) {
            Text(title).typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                ForEach(Array(dishes.enumerated()), id: \.offset) { i, d in
                    if i > 0 { Hairline() }
                    if let mine = had[BestDish.key(d.name)] {
                        NavigationLink(value: Route.dish(mine.id)) { row(d, mine) }.buttonStyle(.row)
                    } else {
                        row(d, nil)
                    }
                }
            }
        }
        // Its own dishes too: one added in Edit opens straight away.
        .task(id: "\(store.visits.count)|" + items.map(\.name).joined(separator: "|")) { had = Dictionary(BestDish.make(store.visits, store: store).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }
    }

    private func row(_ d: OrderItem, _ mine: BestDish?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(d.name).font(.system(.body)).foregroundStyle(Ember.ink)
                if d.star { StarredLine(mine: yours) }
                if let mine, mine.times > 1 || !yours {
                    Text(yours ? mine.reason : String(localized: "You've had this too")).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if d.qty > 1 { Text("×\(d.qty)").font(.system(.subheadline, weight: .semibold)).monospacedDigit().foregroundStyle(Ember.ink2) }
            if mine != nil { EmberChevron() }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
