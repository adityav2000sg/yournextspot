#if !APPCLIP
import SwiftUI
import MetalKit

/// Ask Chili's living shape, drawn live on the graphics chip (AskShape.metal) and moved by AskMotion.
///
/// It's careful with the battery: it stops drawing when it isn't on screen, when the app isn't in front, and once
/// nothing is moving. It draws thirty frames a second while it only breathes, and as many as the screen can show when
/// something happens. It lowers its own sharpness only when the chip is measurably behind, never below half the
/// screen's, and takes it back when it can.
struct AskShapeView: View {
    var pose: AskPose
    /// The photo that comes up through the metal, for `.photo`.
    var photo: UIImage?
    /// Room for the words underneath, in points on this screen.
    var lift: CGFloat = 0
    /// Nothing has been logged yet.
    var isSmall = false
    /// Goes up with each keystroke: the metal gives a little.
    var typed = 0
    /// False when its tab isn't the one showing.
    var isShowing = true
    /// What VoiceOver says it's doing.
    var spoken: LocalizedStringKey
    var onStats: ((AskShapeStats) -> Void)?

    /// The colour the picture fades into, for the page around it.
    static let ground = Color(.sRGB, red: 0.035, green: 0.027, blue: 0.024)

    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var finger: CGPoint?

    var body: some View {
        AskMetalView(pose: pose, photo: photo, lift: lift, isSmall: isSmall, typed: typed, isOn: isShowing && phase == .active,
                     reduceMotion: reduceMotion, finger: finger, onStats: onStats)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { finger = $0.location }.onEnded { _ in finger = nil })
            .background(AskShapeView.ground)
            .accessibilityElement()
            .accessibilityLabel(Text(spoken))
            .accessibilityAddTraits(.updatesFrequently)
    }

    /// Where the photo card sits in a view this size, so the real picture can lie exactly on top of the metal one.
    static func frame(of pose: AskPose, in size: CGSize) -> CGRect? {
        guard case .photo(let w, let h, let above) = pose else { return nil }
        let u = unit(size)
        return CGRect(x: size.width / 2 - CGFloat(w) * u / 2, y: size.height / 2 - CGFloat(above) * u - CGFloat(h) * u / 2,
                      width: CGFloat(w) * u, height: CGFloat(h) * u)
    }
    /// How many points one drawing point is.
    static func unit(_ size: CGSize) -> CGFloat { min(size.width / CGFloat(AskMotion.width), size.height / CGFloat(AskMotion.height)) }
}

/// What it's costing, for the test screen.
struct AskShapeStats: Equatable {
    var fps = 0, wanted = 0
    /// The chip's own time for one frame.
    var milliseconds = 0.0
    /// Pixels drawn per point, and how many the screen has.
    var sharpness = 0.0, screen = 0.0
    var isResting = false
}

private struct AskMetalView: UIViewRepresentable {
    var pose: AskPose
    var photo: UIImage?
    var lift: CGFloat
    var isSmall: Bool
    var typed: Int
    var isOn: Bool
    var reduceMotion: Bool
    var finger: CGPoint?
    var onStats: ((AskShapeStats) -> Void)?

    func makeCoordinator() -> AskRenderer { AskRenderer() }

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: context.coordinator.device)
        context.coordinator.attach(v)
        return v
    }

    func updateUIView(_ v: MTKView, context: Context) {
        let r = context.coordinator
        r.onStats = onStats
        r.lift = lift
        r.motion.isSmall = isSmall
        r.motion.reduceMotion = reduceMotion
        r.show(photo)
        if r.asked != pose { r.asked = pose; r.motion.set(pose); r.wake() }
        if r.typed != typed { r.typed = typed; r.motion.nudge(); r.wake() }
        r.touch(finger)
        r.isOn = isOn
    }

    static func dismantleUIView(_ v: MTKView, coordinator: AskRenderer) { coordinator.isOn = false; v.delegate = nil }
}

@MainActor
final class AskRenderer: NSObject, MTKViewDelegate {
    let device = MTLCreateSystemDefaultDevice()
    var motion = AskMotion()
    var asked: AskPose?
    var typed = 0
    var lift: CGFloat = 0 { didSet { if lift != oldValue { motion.stir(); wake() } } }
    var onStats: ((AskShapeStats) -> Void)?
    var isOn = false { didSet { if isOn != oldValue { if isOn { motion.stir(); wake() } else { rest() } } } }

    private weak var view: MTKView?
    private lazy var commands = device?.makeCommandQueue()
    private var shape: MTLRenderPipelineState?, finish: MTLRenderPipelineState?
    private var canvas: MTLTexture?, picture: MTLTexture?, blank: MTLTexture?
    private var shown: UIImage?, fingerWas: CGPoint?
    private var last: CFTimeInterval?, waiting = 0

    // How sharp and how often.
    private var sharp: CGFloat = 0
    private var costs: [Double] = [], since: CFTimeInterval = 0, frames = 0, wanted = 60, fast = false

    func attach(_ v: MTKView) {
        view = v
        v.delegate = self
        v.colorPixelFormat = .bgra8Unorm
        (v.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        v.autoResizeDrawable = false
        v.isOpaque = true
        v.backgroundColor = UIColor(AskShapeView.ground)
        v.clearColor = MTLClearColor(red: 0.035, green: 0.027, blue: 0.024, alpha: 1)   // design-ok: the clear colour the metal draws on
        v.isUserInteractionEnabled = false   // SwiftUI reads the touches
        v.enableSetNeedsDisplay = false
        v.isPaused = true
        guard let device, let lib = device.makeDefaultLibrary() else { return }
        blank = AskRenderer.onePixel(device)
        // Built off the main thread: opening the tab never waits for the shader.
        Task {
            func pipeline(_ name: String, _ format: MTLPixelFormat) async throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.label = name
                d.vertexFunction = lib.makeFunction(name: "askVertex")
                d.fragmentFunction = lib.makeFunction(name: name)
                d.colorAttachments[0].pixelFormat = format
                return try await device.makeRenderPipelineState(descriptor: d)
            }
            do {
                shape = try await pipeline("askShape", .rgba8Unorm)
                finish = try await pipeline("askFinish", .bgra8Unorm)
            } catch { print("Ask's shape didn't build: \(error)") }
            wake()
        }
    }

    private static func onePixel(_ d: MTLDevice) -> MTLTexture? {
        let t = d.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))
        t?.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [9, 7, 6, 255] as [UInt8], bytesPerRow: 4)
        return t
    }

    func wake() {
        guard isOn, shape != nil, finish != nil, let view, view.isPaused else { return }
        last = nil; since = 0; frames = 0
        view.isPaused = false
    }

    private func rest() {
        view?.isPaused = true
        // After this pass: it can be called while SwiftUI is still updating the view.
        let s = stats(fps: 0, resting: true)
        Task { onStats?(s) }
    }

    /// Finger on the glass, in this view's points.
    func touch(_ p: CGPoint?) {
        guard p != fingerWas, let view else { return }
        let began = fingerWas == nil
        fingerWas = p
        let u = AskShapeView.unit(view.bounds.size)
        guard u > 0 else { return }
        motion.touch(p.map { SIMD2(Float(($0.x - view.bounds.midX) / u), Float((view.bounds.midY - $0.y) / u)) }, began: began)
        wake()
    }

    func show(_ image: UIImage?) {
        guard image !== shown else { return }
        shown = image
        motion.hasPhoto = false
        guard let image, let device else { return }
        Task {
            // Big photos are made smaller first, away from the main thread.
            let side = max(image.size.width, image.size.height) * image.scale, k = min(1, 1200 / max(side, 1))
            let px = CGSize(width: image.size.width * image.scale * k, height: image.size.height * image.scale * k)
            guard let small = await image.byPreparingThumbnail(ofSize: px), let cg = small.cgImage else { return }
            let t = try? await MTKTextureLoader(device: device).newTexture(cgImage: cg, options: [.SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue])
            guard let t, shown === image else { return }
            picture = t
            motion.photoShape = Float(t.width) / Float(max(t.height, 1))
            motion.hasPhoto = true; motion.stir()
            wake()
        }
    }

    // MARK: Drawing

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { frame(view) } }

    private func frame(_ view: MTKView) {
        // Two frames on their way at most: the main thread never waits for the chip.
        guard isOn, waiting < 2, let shape, let finish, let commands, view.bounds.width > 1, view.bounds.height > 1,
              UIApplication.shared.applicationState != .background else { return }
        let now = CACurrentMediaTime()
        let screen = view.window?.screen.scale ?? view.traitCollection.displayScale
        if sharp == 0 { sharp = screen * 0.75 }
        size(view)
        pick(view, now)

        let unit = AskShapeView.unit(view.bounds.size)
        motion.lift = Float(lift / unit)
        motion.step(Float(last.map { now - $0 } ?? 1 / 60))
        last = now

        guard let target = canvas(view), let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = commands.makeCommandBuffer() else { return }
        let u = motion.uniforms(pixelWidth: Float(target.width), pixelHeight: Float(target.height), unit: Float(unit * sharp))
        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = target
        first.colorAttachments[0].loadAction = .dontCare
        first.colorAttachments[0].storeAction = .store
        for (d, p, t) in [(first, shape, picture ?? blank), (pass, finish, target)] {
            guard let e = buffer.makeRenderCommandEncoder(descriptor: d) else { return }
            e.setRenderPipelineState(p)
            u.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
            e.setFragmentTexture(t, index: 0)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            e.endEncoding()
        }
        waiting += 1
        buffer.addCompletedHandler { [weak self] b in
            let ms = (b.gpuEndTime - b.gpuStartTime) * 1000
            Task { @MainActor in self?.done(ms) }
        }
        buffer.present(drawable)
        buffer.commit()
        frames += 1
        if motion.isStill { rest() }
    }

    private func size(_ view: MTKView) {
        let s = CGSize(width: (view.bounds.width * sharp).rounded(), height: (view.bounds.height * sharp).rounded())
        if view.drawableSize != s { view.drawableSize = s }
    }

    private func canvas(_ view: MTKView) -> MTLTexture? {
        let w = Int(view.drawableSize.width), h = Int(view.drawableSize.height)
        if let canvas, canvas.width == w, canvas.height == h { return canvas }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        canvas = device?.makeTexture(descriptor: d)
        return canvas
    }

    // MARK: How sharp, how often

    private func done(_ ms: Double) {
        waiting -= 1
        if ms > 0, ms < 500 { costs.append(ms); if costs.count > 40 { costs.removeFirst() } }
    }

    /// The middle of the last frames' times, so one hiccup changes nothing.
    private var cost: Double { costs.isEmpty ? 0 : costs.sorted()[costs.count / 2] }

    private func pick(_ view: MTKView, _ now: CFTimeInterval) {
        let info = ProcessInfo.processInfo
        let careful = info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
        let top = view.window?.screen.maximumFramesPerSecond ?? 60
        // A hundred and twenty only when the chip has plenty in hand, and not flickering between the two.
        if costs.count >= 12 { fast = fast ? cost < 6.8 : cost < 5.5 }
        let want = careful || motion.isCalm ? 30 : top > 60 && fast ? 120 : 60
        if want != wanted || view.preferredFramesPerSecond != want { wanted = want; view.preferredFramesPerSecond = want }

        if since == 0 { since = now; frames = 0; return }
        guard now - since >= 0.5 else { return }
        onStats?(stats(fps: Int((Double(frames) / (now - since)).rounded()), resting: false))
        since = now; frames = 0

        // Judged by the chip's own time, never by frames a second: a phone can be held at thirty however fast it is.
        guard costs.count >= 12 else { return }
        let screen = view.window?.screen.scale ?? view.traitCollection.displayScale
        let low = screen * 0.5, high = careful ? screen * 0.6 : screen
        // Up to sixty it may use 11 ms of the 16.6. Going faster never costs sharpness.
        let ideal = min(max(sharp * CGFloat((11 / max(cost, 0.1)).squareRoot()), low), high)
        if ideal < sharp * 0.92 { sharp = ideal; costs.removeAll() }
        else if ideal > sharp * 1.1 { sharp = min(ideal, sharp * 1.25); costs.removeAll() }
    }

    private func stats(fps: Int, resting: Bool) -> AskShapeStats {
        AskShapeStats(fps: fps, wanted: wanted, milliseconds: cost, sharpness: Double(sharp),
                      screen: Double(view?.window?.screen.scale ?? 0), isResting: resting)
    }
}

#if DEBUG
/// The shape on its own, for a real iPhone (`-askShape`): every form and answer, what each costs, and the battery.
struct AskShapeLab: View {
    @State private var pose = AskPose.resting
    @State private var stats = AskShapeStats()
    @State private var text = ""
    @State private var typed = 0
    @State private var worst = 0.0
    @State private var started = Date.now
    @State private var battery: Float = -1
    @State private var photo = AskShapeLab.sample

    private static let sample: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 800, height: 1000)).image { c in
        for (i, k) in [UIColor.systemOrange, .systemRed, .systemYellow, .brown, .systemGreen].enumerated() {
            k.setFill(); c.fill(CGRect(x: 0, y: i * 200, width: 800, height: 200))
            UIColor.white.setFill(); c.cgContext.fillEllipse(in: CGRect(x: 80 + i * 120, y: i * 200 + 40, width: 120, height: 120))
        }
    }
    private var steps: [(String, AskPose)] {
        [("Rest", .resting), ("Look", .looking([.pin, .bowl])), ("Photo", .photo(width: 320, height: 290, above: -38)), ("Seven", .count(.cup, 7)),
         ("Twelve", .count(.coupe, 12)), ("Friends", .people([1, 0.6, 0.4, 0.2])), ("Split", .split(1, 0.3)), ("Trip", .holding(.suitcase)),
         ("Nothing", .holding(.ring)), ("No", .declining(.drop)), ("More", .declining(.question))]
            + AskForm.allCases.filter { $0 != .card }.map { ("\($0)", .holding($0)) }
    }

    var body: some View {
        VStack(spacing: 0) {
            AskShapeView(pose: pose, photo: photo, typed: typed, spoken: "Looking") { s in
                stats = s
                if s.milliseconds > worst { worst = s.milliseconds }
            }
            .frame(maxHeight: .infinity)
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: stats.isResting ? "Stopped drawing" : "\(stats.fps) of \(stats.wanted) a second")
                    .font(.headline).accessibilityIdentifier("askshape.fps")
                Text(verbatim: String(format: "%.1f ms a frame, worst %.1f. Sharpness %.2f of %.0f. Heat %d. Battery %@ in %d min.",
                                      stats.milliseconds, worst, stats.sharpness, stats.screen, ProcessInfo.processInfo.thermalState.rawValue,
                                      used, Int(Date.now.timeIntervalSince(started) / 60)))
                    .font(.subheadline).foregroundStyle(.secondary).accessibilityIdentifier("askshape.cost")
                TextField(text: $text, prompt: Text(verbatim: "Type coffee, pizza, ramen")) { Text(verbatim: "Ask") }
                    .textFieldStyle(.roundedBorder).accessibilityIdentifier("askshape.field")
                    .onChange(of: text) { typed += 1; pose = text.isEmpty ? .resting : .typing(AskWords.form(text)) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack { ForEach(steps.indices, id: \.self) { i in
                        Button { worst = 0; pose = steps[i].1 } label: { Text(verbatim: steps[i].0) }
                            .buttonStyle(.bordered).accessibilityIdentifier("askshape.\(steps[i].0)")
                    } }
                }
            }
            .padding(20)
        }
        .background(AskShapeView.ground).preferredColorScheme(.dark)
        .onAppear { UIDevice.current.isBatteryMonitoringEnabled = true; battery = UIDevice.current.batteryLevel; UIApplication.shared.isIdleTimerDisabled = true }
    }
    private var used: String { battery < 0 ? "unknown" : "\(Int(((battery - UIDevice.current.batteryLevel) * 100).rounded()))%" }
}
#endif
#endif
