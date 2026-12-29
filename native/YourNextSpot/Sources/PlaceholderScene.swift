import SwiftUI
import UIKit
import Lottie

// MARK: - No-photo placeholders: a cook, a barista and a bartender at work
// Three free LottieFiles animations (Lottie Simple License: commercial use and edits allowed, no credit needed),
// recoloured to Ember: stove-stir (Dev Ashish Deval), coffee bar (Charl Justine Santiago), bar friends (Panda Pixels).
// Sources and the recolour tools: docs/kind-lottie on the design branch.
//
// Big enough to read (120 pt and up), on screen, and without Reduce Motion: it plays, looping. Anything smaller
// (list thumbnails), Reduce Motion and rendered-once pictures (share cards) get one still frame, drawn once per
// kind and kept. The animations are transparent; the backdrop here gives them the Ember card colour.

struct PlaceholderScene: View {
    let kind: Experience
    /// Set false for pictures that are rendered once (share cards): always the still frame.
    var animates = true
    /// Room kept clear above the drawing (the backdrop still fills it).
    var topInset: CGFloat = 0
    /// And below it, for a name that sits over the bottom.
    var bottomInset: CGFloat = 0

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @State private var onScreen = false

    var body: some View {
        GeometryReader { g in
            let big = g.size.height >= 120
            let live = animates && big && !reduceMotion && onScreen
            let spec = KindLottie.spec(kind)
            ZStack {
                backdrop
                if live, let anim = KindLottie.animation(kind) {
                    ContentFrame(canvas: anim.size, box: spec.content, fill: false, pad: 0.05) {
                        LottieView(animation: anim)
                            .playbackMode(.playing(.fromProgress(0, toProgress: 1, loopMode: .loop)))
                            .resizable()
                    }
                    .padding(.top, topInset).padding(.bottom, bottomInset)
                    .transition(.opacity)
                } else if let still = KindLottie.still(kind) {
                    // Thumbnails fill their square with the action; heroes show the whole scene.
                    ContentFrame(canvas: still.size, box: spec.content, fill: !big, pad: big ? 0.05 : 0) {
                        Image(uiImage: still).resizable()
                    }
                    .padding(.top, topInset).padding(.bottom, bottomInset)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(.easeInOut(duration: 0.25), value: live)
        }
        .onAppear { onScreen = true }
        .onDisappear { onScreen = false }
        .accessibilityHidden(true)
    }

    /// The Ember card colour behind the scene: warm char and wine at night, cream by day.
    private var backdrop: some View {
        let dark = scheme == .dark
        return LinearGradient(colors: dark ? [Color(uiColor: UIColor(hex: 0x231210)), Color(uiColor: UIColor(hex: 0x170B0A))]
                                           : [Color(uiColor: UIColor(hex: 0xFBF2E8)), Color(uiColor: UIColor(hex: 0xF1E3D3))],
                              startPoint: .top, endPoint: .bottom)
    }
}

/// The three animations: which file, and where the action sits on its canvas (unit coordinates, measured across the
/// whole loop with -lottieBounds), so the scene is framed by its content and not by the canvas's empty margins.
enum KindLottie {
    struct Spec { let file: String; let content: CGRect }

    static func spec(_ kind: Experience) -> Spec {
        switch kind {
        case .restaurant: Spec(file: "cook-stove-stir-ember", content: CGRect(x: 0.04, y: 0.25, width: 0.93, height: 0.69))
        case .coffee: Spec(file: "cafe-coffee-bar-ember", content: CGRect(x: 0.18, y: 0.19, width: 0.63, height: 0.81))
        case .bar: Spec(file: "bar-friends-ember", content: CGRect(x: 0.11, y: 0.04, width: 0.79, height: 0.92))
        }
    }

    /// Where the still frame is taken: mid-action.
    static let stillProgress: AnimationProgressTime = 0.4

    @MainActor private static var animations: [Experience: LottieAnimation] = [:]
    @MainActor private static var stills: [Experience: UIImage] = [:]

    @MainActor static func animation(_ kind: Experience) -> LottieAnimation? {
        if let a = animations[kind] { return a }
        guard let a = LottieAnimation.named(spec(kind).file, bundle: .main, subdirectory: nil) else { return nil }
        animations[kind] = a
        return a
    }

    /// One frame, drawn once with the main-thread renderer (which can draw into a context) at about 900 px wide.
    @MainActor static func still(_ kind: Experience) -> UIImage? {
        if let s = stills[kind] { return s }
        guard let a = animation(kind), a.size.width > 0 else { return nil }
        let scale = min(1, 900 / a.size.width)
        let size = CGSize(width: a.size.width * scale, height: a.size.height * scale)
        let view = LottieAnimationView(animation: a, configuration: LottieConfiguration(renderingEngine: .mainThread))
        view.frame = CGRect(origin: .zero, size: size)
        view.contentMode = .scaleToFill
        view.currentProgress = stillProgress
        view.forceDisplayUpdate()
        view.layoutIfNeeded()
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        format.opaque = false
        let img = UIGraphicsImageRenderer(size: size, format: format).image { ctx in view.layer.render(in: ctx.cgContext) }
        stills[kind] = img
        return img
    }
}

/// Lays a canvas out so that one part of it (`box`, in unit coordinates) fits (or fills) the space, centred.
private struct ContentFrame<Content: View>: View {
    let canvas: CGSize
    let box: CGRect
    let fill: Bool
    let pad: CGFloat
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { g in
            let avail = CGSize(width: g.size.width * (1 - 2 * pad), height: g.size.height * (1 - 2 * pad))
            let bw = max(box.width * canvas.width, 1), bh = max(box.height * canvas.height, 1)
            let s = fill ? max(avail.width / bw, avail.height / bh) : min(avail.width / bw, avail.height / bh)
            let w = canvas.width * s, h = canvas.height * s
            let cx = box.midX * canvas.width * s, cy = box.midY * canvas.height * s
            content()
                .frame(width: w, height: h)
                .position(x: g.size.width / 2 + (w / 2 - cx), y: g.size.height / 2 + (h / 2 - cy))
        }
        .clipped()
    }
}

#if DEBUG
extension KindLottie {
    /// -lottieBounds: logs where each animation's visible pixels sit across its loop (unit coordinates), to set `content`.
    @MainActor static func logBounds() {
        for k in Experience.allCases {
            guard let a = animation(k) else { continue }
            let scale = min(1, 400 / a.size.width)
            let size = CGSize(width: (a.size.width * scale).rounded(), height: (a.size.height * scale).rounded())
            var minX = 1.0, minY = 1.0, maxX = 0.0, maxY = 0.0
            for i in 0..<20 {
                let v = LottieAnimationView(animation: a, configuration: LottieConfiguration(renderingEngine: .mainThread))
                v.frame = CGRect(origin: .zero, size: size); v.contentMode = .scaleToFill
                v.currentProgress = AnimationProgressTime(i) / 20; v.forceDisplayUpdate(); v.layoutIfNeeded()
                let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
                let img = UIGraphicsImageRenderer(size: size, format: f).image { v.layer.render(in: $0.cgContext) }
                guard let cg = img.cgImage, let data = cg.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else { continue }
                let w = cg.width, h = cg.height, bpr = cg.bytesPerRow
                for y in 0..<h { for x in 0..<w where ptr[y * bpr + x * 4 + 3] > 12 {
                    minX = min(minX, Double(x) / Double(w)); maxX = max(maxX, Double(x) / Double(w))
                    minY = min(minY, Double(y) / Double(h)); maxY = max(maxY, Double(y) / Double(h))
                } }
            }
            print("LOTTIEBOUNDS \(k.rawValue) x \(String(format: "%.3f", minX))-\(String(format: "%.3f", maxX)) y \(String(format: "%.3f", minY))-\(String(format: "%.3f", maxY))")
        }
    }
}

/// Screenshots: -kindScenes shows the three scenes at hero size, then a list of thumbnails.
struct KindScenesPreview: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                ForEach(Experience.allCases, id: \.self) { k in
                    PlaceholderScene(kind: k).frame(height: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
                ForEach(Experience.allCases, id: \.self) { k in
                    HStack(spacing: 12) {
                        PlaceholderScene(kind: k).frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(k == .restaurant ? "Kiln" : k == .coffee ? "Nylon Coffee" : "Jigger & Pony").font(Typo.headline).foregroundStyle(Theme.ink)
                            Text(k.single).font(Typo.secondary).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            }
            .padding(16).padding(.top, 48)
        }
        .background(Theme.ground.ignoresSafeArea())
    }
}
#endif
