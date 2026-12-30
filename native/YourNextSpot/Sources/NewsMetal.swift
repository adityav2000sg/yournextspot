#if !APPCLIP
import MetalKit
import SwiftUI

/// The liquid metal in the film after an update: Ask's own shader (AskShape.metal), driven by the film's clock instead of
/// by what somebody does. One frame for each frame of the film, and it gives up sharpness before it gives up smoothness.
@MainActor
final class NewsMetal: NSObject, MTKViewDelegate {
    let device = MTLCreateSystemDefaultDevice()
    /// The shader is built and the photo is loaded: the film can go past the logo.
    private(set) var ready = false

    private lazy var commands = device?.makeCommandQueue()
    private var shape: MTLRenderPipelineState?, finish: MTLRenderPipelineState?
    private var canvas: MTLTexture?, photo: MTLTexture?
    private var waiting = 0, sharp: CGFloat = 0, costs: [Double] = [], shown = -1.0, now = 0.0, unit: CGFloat = 1

    /// Built off the main thread, while the title is on screen.
    func prepare() async {
        guard !ready, let device, let lib = device.makeDefaultLibrary(), let picture = UIImage(named: "News-ramen")?.cgImage else { return }
        func pipeline(_ name: String, _ format: MTLPixelFormat) async throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.label = name
            d.vertexFunction = lib.makeFunction(name: "askVertex")
            d.fragmentFunction = lib.makeFunction(name: name)
            d.colorAttachments[0].pixelFormat = format
            return try await device.makeRenderPipelineState(descriptor: d)
        }
        do {
            photo = try await MTKTextureLoader(device: device).newTexture(cgImage: picture, options: [.SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue])
            shape = try await pipeline("askShape", .rgba8Unorm)
            finish = try await pipeline("askFinish", .bgra8Unorm)
            ready = true
        } catch { print("The film's metal didn't build: \(error)") }
    }

    fileprivate func show(_ t: Double, unit u: CGFloat, in view: MTKView) {
        // Sixty a second is plenty here, and a phone that shows a hundred and twenty draws every other one.
        guard ready, t > NewsFilm.lead, abs(t - shown) > 0.012, view.bounds.width > 1, view.bounds.height > 1, waiting < 2,
              UIApplication.shared.applicationState != .background else { return }
        shown = t; now = t; unit = u
        view.draw()
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { frame(view) } }

    private func frame(_ view: MTKView) {
        guard let shape, let finish, let photo, let commands else { return }
        let screen = view.window?.screen.scale ?? view.traitCollection.displayScale
        if sharp == 0 { sharp = screen * 0.7 }
        settle(screen)
        let size = CGSize(width: (view.bounds.width * sharp).rounded(), height: (view.bounds.height * sharp).rounded())
        if view.drawableSize != size { view.drawableSize = size }
        guard let target = target(Int(size.width), Int(size.height)), let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = commands.makeCommandBuffer() else { return }
        let u = NewsFilm.uniforms(now, pixelWidth: Float(target.width), pixelHeight: Float(target.height), unit: Float(unit * sharp))
        let first = MTLRenderPassDescriptor()
        first.colorAttachments[0].texture = target
        first.colorAttachments[0].loadAction = .dontCare
        first.colorAttachments[0].storeAction = .store
        for (d, p, t) in [(first, shape, photo), (pass, finish, target)] {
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
    }

    private func target(_ w: Int, _ h: Int) -> MTLTexture? {
        if let canvas, canvas.width == w, canvas.height == h { return canvas }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        canvas = device?.makeTexture(descriptor: d)
        return canvas
    }

    private func done(_ ms: Double) {
        waiting -= 1
        if ms > 0, ms < 500 { costs.append(ms) }
    }

    /// Judged by the chip's own time, never by frames a second: 11 ms of the 16.6 at most.
    private func settle(_ screen: CGFloat) {
        guard costs.count >= 8 else { return }
        let cost = costs.sorted()[costs.count / 2], info = ProcessInfo.processInfo
        let careful = info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical
        let ideal = min(max(sharp * CGFloat((11 / max(cost, 0.1)).squareRoot()), screen * 0.45), careful ? screen * 0.6 : screen)
        if ideal < sharp * 0.92 { sharp = ideal } else if ideal > sharp * 1.1 { sharp = min(ideal, sharp * 1.2) }
        costs.removeAll()
    }
}

struct NewsMetalView: UIViewRepresentable {
    let metal: NewsMetal
    let t: Double
    /// Points on this screen to one point of the drawing.
    let unit: CGFloat

    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: metal.device)
        v.delegate = metal
        v.colorPixelFormat = .bgra8Unorm
        (v.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        v.autoResizeDrawable = false
        v.isOpaque = true
        v.backgroundColor = UIColor(AskShapeView.ground)
        v.clearColor = MTLClearColor(red: 0.035, green: 0.027, blue: 0.024, alpha: 1)   // design-ok: the clear colour the metal draws on
        v.isUserInteractionEnabled = false
        // Drawn when the film says so, never on its own.
        v.enableSetNeedsDisplay = false
        v.isPaused = true
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) { metal.show(t, unit: unit, in: v) }
    static func dismantleUIView(_ v: MTKView, coordinator: ()) { v.delegate = nil }
}
#endif
