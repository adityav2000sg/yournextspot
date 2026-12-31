import AVKit
import SwiftUI
import MapKit
import AVFoundation
import CoreVideo

// MARK: - "My year on the map" (R3): a 15-second 1080 x 1920 H.264 video for Reels, TikTok and Stories.
// A dark map per city, pins fading in in the order you went, city by city, the counters ticking up, then the Chili
// card and the App Store link (ct=story). Fades only: no slides, no zoom, no Ken Burns. Drawn off the main thread.

/// What goes in the video, read from your visits on the main actor, so the rest can run anywhere.
struct YearVideoPlan: Sendable {
    struct Pin: Sendable { let lat: Double; let lng: Double; let country: String }
    struct CityStop: Sendable { let name: String; let pins: [Pin] }
    let year: Int
    let cities: [CityStop]
    let totalSpots: Int
    let totalCities: Int
    let totalCountries: Int

    /// The year's visits with a map position, grouped by city in the order you first went. At most 6 cities
    /// (the ones with most spots) and 30 pins each, so every city gets time on screen.
    @MainActor static func make(store: Store, year: Int) -> YearVideoPlan? {
        let vs = store.visits.filter { !$0.isJustMe && $0.year == year && ($0.place.lat != 0 || $0.place.lng != 0) }
            .sorted { $0.visitDate < $1.visitDate }
        guard !vs.isEmpty else { return nil }
        var order: [String] = []
        var byCity: [String: [Place]] = [:]
        var seen = Set<String>()
        for v in vs {
            let key = Outlet.key(v.place)
            guard seen.insert(key).inserted else { continue }
            let c = v.place.cityKey
            if byCity[c] == nil { order.append(c) }
            byCity[c, default: []].append(v.place)
        }
        let keep = Set(order.sorted { (byCity[$0]?.count ?? 0) > (byCity[$1]?.count ?? 0) }.prefix(6))
        let stops = order.filter(keep.contains).map { c in
            CityStop(name: c == "Elsewhere" ? String(localized: "On the road") : c,
                     pins: (byCity[c] ?? []).prefix(30).map { Pin(lat: $0.lat, lng: $0.lng, country: $0.country) })
        }
        let countries = store.countryCount(vs)
        return YearVideoPlan(year: year, cities: stops, totalSpots: seen.count,
                             totalCities: Facts.cities(vs).count,
                             totalCountries: countries)
    }

    /// DEBUG `-yearVideo` in demo with nothing logged this year: a believable trip, so the file can be checked.
    static var sample: YearVideoPlan {
        func pins(_ c: (Double, Double), _ n: Int, _ cc: String) -> [Pin] {
            (0..<n).map { i in Pin(lat: c.0 + Double((i * 37) % 11 - 5) * 0.004, lng: c.1 + Double((i * 53) % 13 - 6) * 0.005, country: cc) }
        }
        let stops = [CityStop(name: "Singapore", pins: pins((1.2903, 103.8519), 14, "SG")),
                     CityStop(name: "Tokyo", pins: pins((35.6762, 139.6503), 9, "JP")),
                     CityStop(name: "Bangkok", pins: pins((13.7563, 100.5018), 6, "TH")),
                     CityStop(name: "London", pins: pins((51.5072, -0.1276), 5, "GB"))]
        return YearVideoPlan(year: Facts.thisYear, cities: stops, totalSpots: 34, totalCities: 4, totalCountries: 4)
    }
}

enum YearVideo {
    static let width = 1080, height = 1920, fps: Int32 = 30, seconds = 15.0
    static var size: CGSize { CGSize(width: width, height: height) }

    enum Failure: LocalizedError {
        case nothing, writer
        var errorDescription: String? {
            switch self {
            case .nothing: String(localized: "Log a spot this year first, then there's a map to show.")
            case .writer: String(localized: "Couldn't make the video. Try again.")
            }
        }
    }

    /// Makes the video and returns the file. `progress` runs on the main actor, 0...1.
    @MainActor static func make(store: Store, session: Session, year: Int = Facts.thisYear,
                                sample: Bool = false, progress: @escaping @MainActor (Double) -> Void) async throws -> URL {
        guard let plan = sample ? YearVideoPlan.sample : YearVideoPlan.make(store: store, year: year) else { throw Failure.nothing }
        let end = endCard(plan: plan, session: session)
        progress(0.02)
        // One dark snapshot per city, framed on its pins. MapKit does this off the main thread.
        var maps: [CGImage] = []
        for (i, stop) in plan.cities.enumerated() {
            maps.append(await snapshot(stop))
            progress(0.02 + 0.28 * Double(i + 1) / Double(max(1, plan.cities.count)))
        }
        let snaps = maps
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Chili-\(plan.year)-on-the-map.mp4")
        try await Task.detached(priority: .userInitiated) {
            try await write(plan: plan, maps: snaps, end: end, to: url) { p in
                Task { @MainActor in progress(0.3 + 0.7 * p) }
            }
        }.value
        progress(1)
        return url
    }

    // MARK: Map snapshots

    /// The city's pins in view with room around them, in the map's night colours, no labels for shops.
    @MainActor private static func snapshot(_ stop: YearVideoPlan.CityStop) async -> CGImage {
        let o = MKMapSnapshotter.Options()
        let lats = stop.pins.map(\.lat), lngs = stop.pins.map(\.lng)
        let center = CLLocationCoordinate2D(latitude: ((lats.min() ?? 0) + (lats.max() ?? 0)) / 2, longitude: ((lngs.min() ?? 0) + (lngs.max() ?? 0)) / 2)
        // Tall frame: keep the pins in the middle band, clear of the title above and the counters below.
        let latSpan = max(0.025, ((lats.max() ?? 0) - (lats.min() ?? 0)) * 2.6)
        let lngSpan = max(0.02, ((lngs.max() ?? 0) - (lngs.min() ?? 0)) * 1.5)
        o.region = MKCoordinateRegion(center: center, span: MKCoordinateSpan(latitudeDelta: min(latSpan, 120), longitudeDelta: min(lngSpan, 300)))
        o.size = CGSize(width: 360, height: 640)
        o.scale = 3
        o.mapType = .mutedStandard
        o.pointOfInterestFilter = .excludingAll
        o.showsBuildings = false
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        let snap = try? await MKMapSnapshotter(options: o).start()
        // Pins sit where the snapshot puts them; without one (offline), a plain char ground with the pins spread out.
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        let img = UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            UIColor(hex: 0x0B0807).setFill(); ctx.fill(CGRect(origin: .zero, size: size))
            if let snap { snap.image.draw(in: CGRect(origin: .zero, size: size)) }
            // Char over the map so the pins and type carry, heavier at the top and foot.
            // .normal, because fill replaces what's under it otherwise, and the map was gone.
            UIColor(hex: 0x0B0807).withAlphaComponent(0.28).setFill(); ctx.fill(CGRect(origin: .zero, size: size), blendMode: .normal)
            let cs = CGColorSpaceCreateDeviceRGB()
            let char = UIColor(hex: 0x0B0807)
            if let g = CGGradient(colorsSpace: cs, colors: [char.withAlphaComponent(0.92).cgColor, char.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: 560), options: [])
                ctx.cgContext.drawLinearGradient(g, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: 0, y: size.height - 700), options: [])
            }
            // The pins' spots, for the writer: drawn there frame by frame, so stash them in the image's own space.
        }
        pinPoints[stop.name] = stop.pins.map { p in
            if let snap {
                let pt = snap.point(for: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lng))
                return CGPoint(x: pt.x * 3, y: pt.y * 3)
            }
            // No map: lay them out from their coordinates inside the middle band.
            let x = (p.lng - (lngs.min() ?? 0)) / max(0.0001, (lngs.max() ?? 0) - (lngs.min() ?? 0))
            let y = 1 - (p.lat - (lats.min() ?? 0)) / max(0.0001, (lats.max() ?? 0) - (lats.min() ?? 0))
            return CGPoint(x: 200 + x * 680, y: 700 + y * 600)
        }
        return img.cgImage!
    }

    /// Where each city's pins land on its map, filled in by `snapshot`.
    @MainActor private static var pinPoints: [String: [CGPoint]] = [:]

    // MARK: The end card: the Chili card and the way to get the app

    @MainActor private static func endCard(plan: YearVideoPlan, session: Session) -> CGImage {
        let first = session.user?.displayName?.split(separator: " ").first.map(String.init) ?? ""
        let view = YearVideoEndCard(plan: plan, type: ArchetypeStore.shared.current, name: first,
                                    number: session.memberNumberText ?? "", link: ShareLinks.appStore(.story))
        let r = ImageRenderer(content: view)
        r.scale = 3
        return r.cgImage ?? UIGraphicsImageRenderer(size: size).image { _ in }.cgImage!
    }

    // MARK: Frames

    private struct Segment { let start: Double; let end: Double; let city: Int }

    /// The time line: a title over the first map, then each city's share of 11.6 s, then 3.4 s of end card.
    private static func segments(_ n: Int) -> [Segment] {
        let mapsEnd = 11.6
        let each = (mapsEnd - 0.4) / Double(max(1, n))
        return (0..<n).map { i in Segment(start: 0.4 + Double(i) * each, end: 0.4 + Double(i + 1) * each, city: i) }
    }

    private static func write(plan: YearVideoPlan, maps: [CGImage], end: CGImage, to url: URL,
                              progress: @escaping @Sendable (Double) -> Void) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 10_000_000, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferCGImageCompatibilityKey as String: true, kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        guard writer.canAdd(input) else { throw Failure.writer }
        writer.add(input)
        guard writer.startWriting() else { throw Failure.writer }
        writer.startSession(atSourceTime: .zero)

        let points = await MainActor.run { plan.cities.map { pinPoints[$0.name] ?? [] } }
        let segs = segments(plan.cities.count)
        let total = Int(seconds * Double(fps))
        let drawer = FrameDrawer(plan: plan, maps: maps, points: points, end: end, segments: segs)
        for i in 0..<total {
            while !input.isReadyForMoreMediaData {
                // Stopped by the phone (Chili left halfway, say): it's never ready again, so say so rather than wait for ever.
                guard writer.status == .writing else { throw Failure.writer }
                try await Task.sleep(for: .milliseconds(4))
            }
            guard let pool = adaptor.pixelBufferPool else { throw Failure.writer }
            var buf: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buf)
            guard let buf else { throw Failure.writer }
            drawer.draw(t: Double(i) / Double(fps), into: buf)
            if !adaptor.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps)) { throw Failure.writer }
            if i % 10 == 0 { progress(Double(i) / Double(total)) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw Failure.writer }
    }

    /// Draws one frame: the city map (cross-faded into the next), its pins fading in in visit order, the city's
    /// name, the counters, and at the end the card. Everything is an opacity change; nothing moves or scales.
    private struct FrameDrawer {
        let plan: YearVideoPlan
        let maps: [CGImage]
        let points: [[CGPoint]]
        let end: CGImage
        let segments: [Segment]
        private let fade = 0.35
        private let endStart = 11.6

        init(plan: YearVideoPlan, maps: [CGImage], points: [[CGPoint]], end: CGImage, segments: [Segment]) {
            self.plan = plan; self.maps = maps; self.points = points; self.end = end; self.segments = segments
        }

        private func ramp(_ t: Double, from a: Double, over d: Double) -> CGFloat { CGFloat(min(1, max(0, (t - a) / d))) }

        func draw(t: Double, into buf: CVPixelBuffer) {
            CVPixelBufferLockBaseAddress(buf, [])
            defer { CVPixelBufferUnlockBaseAddress(buf, []) }
            guard let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: YearVideo.width, height: YearVideo.height, bitsPerComponent: 8,
                                      bytesPerRow: CVPixelBufferGetBytesPerRow(buf), space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return }
            // UIKit's top-left origin, so text and images draw the right way up.
            ctx.translateBy(x: 0, y: CGFloat(YearVideo.height)); ctx.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(ctx)
            defer { UIGraphicsPopContext() }
            let full = CGRect(origin: .zero, size: YearVideo.size)
            UIColor(hex: 0x0B0807).setFill(); ctx.fill(full)

            // Maps: the current city, with the previous one fading out over the first moments.
            let current = segments.lastIndex { t >= $0.start } ?? 0
            let shownCity = t < segments.first?.start ?? 0 ? 0 : current
            func image(_ i: Int, alpha: CGFloat) {
                guard maps.indices.contains(i), alpha > 0 else { return }
                ctx.saveGState(); ctx.setAlpha(alpha)
                ctx.translateBy(x: 0, y: full.height); ctx.scaleBy(x: 1, y: -1)
                ctx.draw(maps[i], in: full)
                ctx.restoreGState()
            }
            let mapIn = ramp(t, from: 0, over: 0.5)
            if shownCity > 0, segments.indices.contains(shownCity) {
                let a = ramp(t, from: segments[shownCity].start, over: fade)
                image(shownCity - 1, alpha: mapIn * (1 - a))
                image(shownCity, alpha: mapIn * a)
            } else {
                image(0, alpha: mapIn)
            }

            // Pins, in visit order across the city's time. A soft glow, an ember dot and a cream ring, faded in.
            var spotsSoFar = 0
            var countries = Set<String>()
            for (ci, seg) in segments.enumerated() where ci <= shownCity {
                let pins = plan.cities[ci].pins
                let pts = points.indices.contains(ci) ? points[ci] : []
                let span = max(0.4, (seg.end - seg.start) - 0.6)
                for (pi, pin) in pins.enumerated() {
                    let at = seg.start + 0.25 + span * Double(pi) / Double(max(1, pins.count))
                    guard t >= at else { continue }
                    spotsSoFar += 1
                    if !pin.country.isEmpty { countries.insert(pin.country) }
                    // The city on screen, and the one before it while its map fades out.
                    let swap = segments.indices.contains(shownCity) && shownCity > 0 ? ramp(t, from: segments[shownCity].start, over: fade) : 1
                    let cityAlpha: CGFloat = ci == shownCity ? swap : (ci == shownCity - 1 ? 1 - swap : 0)
                    guard cityAlpha > 0, pts.indices.contains(pi) else { continue }
                    let a = ramp(t, from: at, over: 0.25) * cityAlpha * mapIn
                    let p = pts[pi]
                    ctx.saveGState(); ctx.setAlpha(a)
                    UIColor(hex: 0xF0433A).withAlphaComponent(0.28).setFill()
                    ctx.fillEllipse(in: CGRect(x: p.x - 34, y: p.y - 34, width: 68, height: 68))
                    UIColor(hex: 0xFFF3E8).setFill()
                    ctx.fillEllipse(in: CGRect(x: p.x - 19, y: p.y - 19, width: 38, height: 38))
                    UIColor(hex: 0xF0433A).setFill()
                    ctx.fillEllipse(in: CGRect(x: p.x - 14, y: p.y - 14, width: 28, height: 28))
                    ctx.restoreGState()
                }
            }
            let citiesSoFar = segments.filter { t >= $0.start + 0.25 }.count

            // Title and city name, top; counters, foot. Faded together with the maps, out before the end card.
            let out = 1 - ramp(t, from: endStart, over: 0.5)
            let textIn = ramp(t, from: 0.2, over: 0.6) * out
            if textIn > 0 {
                ctx.saveGState(); ctx.setAlpha(textIn)
                text(String(localized: "My \(String(plan.year)) on the map"), at: CGPoint(x: 80, y: 250), size: 46, color: UIColor(hex: 0xFFC49A), weight: .semibold)
                if plan.cities.indices.contains(shownCity) {
                    let cityIn = shownCity == 0 ? 1 : ramp(t, from: segments[shownCity].start, over: fade)
                    ctx.setAlpha(textIn * cityIn)
                    text(plan.cities[shownCity].name, at: CGPoint(x: 80, y: 310), size: 112, color: UIColor(hex: 0xFFF3E8), display: true)
                }
                ctx.setAlpha(textIn)
                let ys: CGFloat = CGFloat(YearVideo.height) - 420
                counter(spotsSoFar, countWord(spotsSoFar, String(localized: "\(spotsSoFar) spots")), x: 80, y: ys)
                counter(min(citiesSoFar, plan.totalCities == 0 ? citiesSoFar : plan.totalCities), countWord(citiesSoFar, String(localized: "\(citiesSoFar) cities")), x: 420, y: ys)
                counter(countries.count, countWord(countries.count, String(localized: "\(countries.count) countries")), x: 740, y: ys)
                ctx.restoreGState()
            }

            // The end card, faded in over the last map.
            let endIn = ramp(t, from: endStart + 0.2, over: 0.6)
            if endIn > 0 {
                ctx.saveGState(); ctx.setAlpha(endIn)
                ctx.translateBy(x: 0, y: full.height); ctx.scaleBy(x: 1, y: -1)
                ctx.draw(end, in: full)
                ctx.restoreGState()
            }
        }

        private func counter(_ n: Int, _ label: String, x: CGFloat, y: CGFloat) {
            text("\(n)", at: CGPoint(x: x, y: y), size: 132, color: UIColor(hex: 0xFF8A5C), display: true)
            text(label, at: CGPoint(x: x + 4, y: y + 160), size: 40, color: UIColor(hex: 0xFFF3E8).withAlphaComponent(0.75), weight: .medium)
        }

        private func text(_ s: String, at p: CGPoint, size: CGFloat, color: UIColor, weight: UIFont.Weight = .regular, display: Bool = false) {
            let font = display ? (UIFont(name: BrandFace.name(for: size), size: size) ?? .systemFont(ofSize: size, weight: .semibold))
                : UIFont.systemFont(ofSize: size, weight: weight)
            let para = NSMutableParagraphStyle(); para.lineBreakMode = .byTruncatingTail
            NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: display ? -size * 0.03 : 0, .paragraphStyle: para])
                .draw(with: CGRect(x: p.x, y: p.y, width: CGFloat(YearVideo.width) - p.x - 60, height: size * 1.4),
                      options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
        }
    }
}

/// The video's last 3 seconds: the year in three numbers, the Chili card, and where to get the app.
struct YearVideoEndCard: View {
    let plan: YearVideoPlan
    let type: Archetype?
    let name: String
    let number: String
    let link: URL
    private let ink = Ember.cream

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Spacer(minLength: 0)
            Text("My \(String(plan.year)) on Chili").font(Typo.fixedDisplay(38)).tracking(-1).foregroundStyle(Ember.hotNight)
            Text([String(localized: "\(plan.totalSpots) spots"), String(localized: "\(plan.totalCities) cities"),
                  String(localized: "\(plan.totalCountries) countries")].joined(separator: " · "))
                .font(.system(size: 17, weight: .semibold)).foregroundStyle(ink.opacity(0.8))
            if let type {
                MetalCard(a: type, name: name, spots: plan.totalSpots).frame(width: 210, alignment: .leading).padding(.vertical, 10)
            } else {
                Text("chili").font(Typo.fixedDisplay(96)).tracking(-3).foregroundStyle(ink).padding(.vertical, 20)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text("Get Chili on the App Store").font(Typo.fixedDisplay(24)).foregroundStyle(ink)
                Text((link.host ?? "") + link.path + (link.query.map { "?" + $0 } ?? ""))
                    .font(.system(size: 13, weight: .medium)).foregroundStyle(ink.opacity(0.6)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Ember.ember.opacity(0.16), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Ember.ember.opacity(0.45), lineWidth: 1))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28)
        .padding(.top, 90).padding(.bottom, 130)   // clear of Stories' and Reels' own bars
        .frame(width: 360, height: 640)
        .background(
            ZStack(alignment: .topTrailing) {
                Color(uiColor: UIColor(hex: 0x0B0807))
                Circle().fill(Ember.ember.opacity(0.32)).frame(width: 340).blur(radius: 100).offset(x: 130, y: -40)
                Circle().fill(Ember.wine.opacity(0.30)).frame(width: 300).blur(radius: 110).offset(x: -200, y: 520)
            }
        )
        .environment(\.colorScheme, .dark)
        .dynamicTypeSize(.large)
    }
}

// MARK: - Making it: a sheet with progress, then the video to watch, and a button to share it

struct YearVideoSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    var year = Facts.thisYear
    @State private var progress = 0.0
    @State private var file: URL?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(file == nil ? "Drawing your year on the map" : "Your video is ready").typo(.section).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text("15 seconds, every city in the order you went, ending on your Chili card. Made for Reels, TikTok and Stories.")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                // The video in its own shape, the same size while it's being drawn, so nothing jumps when it's done.
                frame.aspectRatio(CGFloat(YearVideo.width) / CGFloat(YearVideo.height), contentMode: .fit)
                    .clipShape(Corner.shape(Corner.card))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if failure != nil {
                    Button("Try again") { Task { await run() } }.buttonStyle(.ember)
                } else {
                    Button { if let file { YearVideo.share(file) } } label: { Label("Share video", systemImage: "square.and.arrow.up") }
                        .buttonStyle(.ember).disabled(file == nil).opacity(file == nil ? 0.4 : 1)
                }
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.ground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .toolbarBackground(Theme.ground, for: .navigationBar)
        }
        .animation(Weight.fade, value: file)
        .animation(Weight.fade, value: failure)
        .presentationDetents([.large])
        .presentationBackground(Theme.ground)
        .sensoryFeedback(.success, trigger: file)
        .task { await run() }
    }

    @ViewBuilder private var frame: some View {
        if let file {
            YearVideoPlayer(file: file)
        } else {
            ZStack {
                Color.black
                if let failure {
                    Text(failure).font(.system(.subheadline, weight: .medium)).foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
                } else {
                    ProgressView(value: progress).tint(Ember.ember).padding(.horizontal, 32)
                        .accessibilityLabel("Making your video")
                        .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
                }
            }
        }
    }

    private func run() async {
        guard file == nil else { return }
        failure = nil; progress = 0
        do {
            // Seen first, then shared: it never goes straight to the share sheet.
            file = try await YearVideo.make(store: store, session: session, year: year) { progress = $0 }
        } catch {
            failure = (error as? LocalizedError)?.errorDescription ?? YearVideo.Failure.writer.errorDescription
        }
    }
}

/// The finished video, going round and round. No sound of its own, so music that's playing carries on.
private struct YearVideoPlayer: View {
    let file: URL
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    var body: some View {
        ZStack {
            Color.black
            if let player { VideoPlayer(player: player) }
        }
        .onAppear {
            if player == nil {
                let p = AVQueuePlayer()
                p.isMuted = true
                looper = AVPlayerLooper(player: p, templateItem: AVPlayerItem(url: file))
                player = p
            }
            // With Reduce Motion it waits for the play button.
            if !still { player?.play() }
        }
        .onDisappear { player?.pause() }
    }
}

extension YearVideo {
    /// The share sheet with the file, over whatever is on top.
    @MainActor static func share(_ file: URL) {
        let vc = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        vc.count(.hottakes)
        guard var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        vc.anchorPopover(in: top.view)   // iPad: a share sheet needs a place to sit, or the app stops
        top.present(vc, animated: true)
    }

    /// Whether there's anything to put on the map this year.
    @MainActor static func available(store: Store, year: Int = Facts.thisYear) -> Bool {
        let cal = Calendar.current
        return store.visits.contains { !$0.isJustMe && $0.year == year && ($0.place.lat != 0 || $0.place.lng != 0) }
    }

    #if DEBUG
    /// DEBUG `-yearVideo`: writes the video to the app's tmp folder on launch and logs the path, to check the file.
    @MainActor static func debugWrite(store: Store, session: Session) async {
        let sample = !available(store: store)
        do {
            let url = try await make(store: store, session: session, sample: sample) { _ in }
            print("YearVideo written: \(url.path)")
        } catch {
            print("YearVideo failed: \(error)")
        }
    }
    #endif
}

/// Passport's one row for the video.
struct YearVideoRow: View {
    var year = Facts.thisYear
    @State private var making = false
    var body: some View {
        VStack(spacing: 0) {
            Button { making = true } label: { PlainRowLabel(title: year == Facts.thisYear ? String(localized: "My year on the map") : String(localized: "\(String(year)) on the map"), subtitle: String(localized: "A 15-second video of every city, for Reels, TikTok and Stories")) }
                .buttonStyle(.row)
        }
        .sheetClearOfPull(isPresented: $making) { YearVideoSheet(year: year).environmentObject(Store.shared).environmentObject(Session.shared) }
    }
}

/// The same, as a quiet second action under Hot Takes' share button.
struct YearVideoButton: View {
    var year: Int
    @State private var making = false
    var body: some View {
        Button { making = true } label: {
            Label("Make my year on the map video", systemImage: "film").font(.system(.subheadline, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.textLink)
        .sheetClearOfPull(isPresented: $making) { YearVideoSheet(year: year).environmentObject(Store.shared).environmentObject(Session.shared) }
    }
}
