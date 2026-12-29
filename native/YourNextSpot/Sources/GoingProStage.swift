#if !APPCLIP
import SwiftUI
import MetalKit
import AVFoundation
import CoreText

// MARK: - What the going-Pro moment is drawn with: the colours of the solid cards, the picture behind the words, the word, the sound

/// A card's metal, for the one moment it turns solid in front of you. The same numbers as tools/card-art/finishes.js, which
/// draws the solid cards themselves (ProCards.xcassets).
struct GoingProLook {
    let plate: [UInt32], metal: [UInt32], front: [UInt32], back: [UInt32]
    /// A pale card, with dark words on it.
    var light = false

    static func of(_ key: String) -> GoingProLook { all[key] ?? all["street"]! }
    private static let all: [String: GoingProLook] = [
        "explorer": .init(plate: [0x1E2B0A, 0x090D04], metal: [0x070D04, 0x0F1A07, 0x1B2C0C, 0x5E7D35], front: [0x5FB51E, 0xA8E02E, 0xF2F27A], back: [0x2C6A12, 0x8CC026]),
        "cafe": .init(plate: [0x3A1E07, 0x140A03], metal: [0x150B03, 0x2A1605, 0x472809, 0x96662A], front: [0xE8761A, 0xFFAE2E, 0xFFE39A], back: [0x8A420C, 0xE0922A]),
        "street": .init(plate: [0x5E0A10, 0x25030A], metal: [0x2A040A, 0x4C0810, 0x780F18, 0xB8443C], front: [0xE3202A, 0xFF5A2E, 0xFFC06A], back: [0x8E0F1C, 0xE8402E]),
        "cocktail": .init(plate: [0x430A1A, 0x16030A], metal: [0x1A040C, 0x330815, 0x560F24, 0xA8475F], front: [0xF0336E, 0xFF6A5A, 0xFFC27A], back: [0x9A1240, 0xF0527A]),
        "gem": .init(plate: [0x07301F, 0x02120B], metal: [0x02130C, 0x052619, 0x0A4029, 0x327F5E], front: [0x0FA860, 0x4FD98A, 0xD6FFC2], back: [0x0A5E38, 0x2EB872]),
        "night": .init(plate: [0x2A0710, 0x060304], metal: [0x0A0507, 0x170A0E, 0x2B1017, 0x83505A], front: [0xD81E46, 0xFF4A62, 0xFFB49A], back: [0x7A0C28, 0xD8304E]),
        "ritual": .init(plate: [0x2E1B10, 0x100905], metal: [0x150C07, 0x28180E, 0x432A19, 0x8C6646], front: [0xA8622E, 0xE0A25E, 0xFFE6C2], back: [0x6A3E20, 0xB8783E]),
        "connoisseur": .init(plate: [0x1E1A10, 0x080706], metal: [0x070605, 0x12100B, 0x221E14, 0x7A6A42], front: [0xA07A2E, 0xE0BC68, 0xFFF0C6], back: [0x5A4418, 0xA8843A]),
        "globetrotter": .init(plate: [0x4A140E, 0x1A0504], metal: [0x200706, 0x3E100B, 0x681E12, 0xB05A3A], front: [0xF0466E, 0xFF7A4A, 0xFFC46A], back: [0xA02A34, 0xF0603E]),
        "loyalist": .init(plate: [0x4A0C1C, 0x1C040B], metal: [0x1E050C, 0x390A17, 0x5C1226, 0xA25A50], front: [0xB87258, 0xEBB496, 0xFFECDC], back: [0x7E4030, 0xC08468]),
        "critic": .init(plate: [0x303033, 0x111113], metal: [0x1C1C1F, 0x35353A, 0x505057, 0x787880], front: [0x8A8A92, 0xCFCFD6, 0xFFFFFF], back: [0x4A4A50, 0x9A9AA2]),
        "enthusiast": .init(plate: [0xE2481A, 0xA8240C], metal: [0x7E1606, 0xB0300F, 0xD2481A, 0xCF5A24], front: [0xFFA03A, 0xFFD86A, 0xFFF6D2], back: [0xD8641E, 0xFFB04A]),
        "newcomer": .init(plate: [0xFFF9F2, 0xF5E8DA], metal: [0xC6B39F, 0xDECDBA, 0xF3E8DB, 0xFFFFFF], front: [0xE0302E, 0xFF6A4A, 0xFFA27A], back: [0xB81E24, 0xF0705A], light: true),
        "brunch": .init(plate: [0xFFEFD2, 0xF6CE94], metal: [0xB98243, 0xD9A661, 0xF2CD93, 0xFFF4DC], front: [0xE8541A, 0xFF8A22, 0xFFC040], back: [0xB83C0E, 0xF0782A], light: true),
        "aesthete": .init(plate: [0xFFFDFA, 0xEEE6DE], metal: [0xB4ADA9, 0xCFC9C5, 0xEBE6E2, 0xFFFFFF], front: [0xFF6E9C, 0xFF9E6E, 0x5CD09A], back: [0xD04A7A, 0x58C090], light: true),
        "first": .init(plate: [0xE3B5A6, 0xD4A192], metal: [0xB0705E, 0xCB8F7E, 0xE9BBA9, 0xFFF0E8], front: [0xA5121E, 0xC21A28, 0xE23A3A], back: [0x7E0C18, 0xB0141F], light: true),
        "scoville": .init(plate: [0x8A0C12, 0x3A040A], metal: [0x2E0308, 0x5A070D, 0x8E1014, 0xC9482C], front: [0xFF3A22, 0xFF7A2A, 0xFFD88A], back: [0xC4141C, 0xFF5A2A]),
    ]

    static func rgb(_ h: UInt32, _ k: Float = 1) -> SIMD4<Float> {
        SIMD4(Float((h >> 16) & 0xFF) / 255 * k, Float((h >> 8) & 0xFF) / 255 * k, Float(h & 0xFF) / 255 * k, 1)
    }
    /// The colour of the light behind it: its C's.
    var glow: SIMD4<Float> { plate == Self.all["first"]!.plate ? SIMD4(1, 0.62, 0.47, 1) : Self.rgb(front[1], 0.87) }
    fileprivate var colours: [SIMD4<Float>] {
        [glow] + (plate + metal + front + back).map { Self.rgb($0) } + [light ? SIMD4(0.165, 0.039, 0.031, 0.62) : SIMD4(0, 0, 0, 0.8)]
    }
}

/// One frame of the picture, in the order GoingPro.metal reads it. In units of a card 300 wide.
struct GoingProPicture {
    var centre = CGPoint.zero, half = CGSize(width: 150, height: 210), corner = 20.0, shows = 0.0
    var behind = 0.0, top = 0.75
    var strike = CGPoint.zero, spread = 0.0, ring = 0.0
    var flood = 0.0, rim = 0.0, sealed = 0.0, solid = 0.0
    var lamp = CGPoint(x: 0.8, y: 0.1), wordGlow = 0.0, word = CGPoint.zero
    var turn = 0.0
}

struct GoingProStage: UIViewRepresentable {
    let look: GoingProLook
    /// Points in one of the picture's units.
    let unit: CGFloat
    let picture: GoingProPicture

    func makeCoordinator() -> GoingProRenderer { .shared }
    func makeUIView(context: Context) -> MTKView {
        let v = MTKView(frame: .zero, device: context.coordinator.device)
        context.coordinator.attach(v)
        return v
    }
    func updateUIView(_ v: MTKView, context: Context) {
        let p = picture
        func f(_ a: CGFloat, _ b: CGFloat = 0, _ c: CGFloat = 0, _ d: CGFloat = 0) -> SIMD4<Float> { SIMD4(Float(a), Float(b), Float(c), Float(d)) }
        context.coordinator.unit = unit
        context.coordinator.numbers = [
            f(p.centre.x, p.centre.y, p.half.width, p.half.height), f(p.corner, p.shows, p.behind, p.top), f(p.strike.x, p.strike.y, p.spread, p.ring),
            f(p.flood, p.rim, p.sealed, p.solid), f(p.lamp.x, p.lamp.y, p.wordGlow), f(p.word.x, p.word.y, 230, 150),
        ] + look.colours + [f(p.turn)]
        // Drawn now, not by its own clock: the picture and the words on it always land on the screen together.
        v.draw()
    }
    static func dismantleUIView(_ v: MTKView, coordinator: GoingProRenderer) { v.delegate = nil; coordinator.numbers = [] }
}

@MainActor
final class GoingProRenderer: NSObject, MTKViewDelegate {
    static let shared = GoingProRenderer()
    let device = MTLCreateSystemDefaultDevice()
    var unit: CGFloat = 1
    var numbers: [SIMD4<Float>] = []
    private lazy var commands = device?.makeCommandQueue()
    private var stage: MTLRenderPipelineState?, ribbon: MTLRenderPipelineState?, behind: MTLDepthStencilState?, nearest: MTLDepthStencilState?
    private var shadow: MTLTexture?
    private var asked = false
    private(set) var failed = false
    var ready: Bool { stage != nil && ribbon != nil && shadow != nil }

    /// Built before it's needed, off the main thread.
    func warmUp() {
        guard !asked else { return }
        asked = true
        guard let device, let lib = device.makeDefaultLibrary(), let art = UIImage(named: "ProShadow")?.cgImage else { failed = true; return }
        let d = MTLDepthStencilDescriptor()
        d.depthCompareFunction = .always; d.isDepthWriteEnabled = false
        behind = device.makeDepthStencilState(descriptor: d)
        d.depthCompareFunction = .less; d.isDepthWriteEnabled = true
        nearest = device.makeDepthStencilState(descriptor: d)
        Task {
            func pipeline(_ v: String, _ f: String, blends: Bool) async throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.label = f
                d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f)
                d.rasterSampleCount = 4
                d.depthAttachmentPixelFormat = .depth32Float
                let c = d.colorAttachments[0]!
                c.pixelFormat = .bgra8Unorm
                if blends {
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                    c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
                }
                return try await device.makeRenderPipelineState(descriptor: d)
            }
            do {
                stage = try await pipeline("goingProScreen", "goingProStage", blends: false)
                ribbon = try await pipeline("goingProRibbon", "goingProC", blends: true)
                shadow = Self.grey(art, device)
                if shadow == nil { failed = true }
            } catch { failed = true }
        }
    }

    /// The C's shadow, copied in by hand: MTKTextureLoader can't decode a grey picture out of the asset catalog.
    private static func grey(_ art: CGImage, _ device: MTLDevice) -> MTLTexture? {
        let w = art.width, h = art.height
        var px = [UInt8](repeating: 0, count: w * h)
        let space = art.colorSpace.flatMap { $0.model == .monochrome ? $0 : nil } ?? CGColorSpaceCreateDeviceGray()
        let drawn = px.withUnsafeMutableBytes { b -> Bool in
            guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: space, bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            c.draw(art, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: w, height: h, mipmapped: false)
        d.usage = .shaderRead
        guard drawn, let t = device.makeTexture(descriptor: d) else { return nil }
        t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: px, bytesPerRow: w)
        return t
    }

    func attach(_ v: MTKView) {
        warmUp()
        v.delegate = self
        v.colorPixelFormat = .bgra8Unorm
        v.depthStencilPixelFormat = .depth32Float
        v.sampleCount = 4
        v.clearDepth = 1
        v.clearColor = MTLClearColor(red: 0.043, green: 0.031, blue: 0.027, alpha: 1)
        v.isOpaque = true
        v.backgroundColor = UIColor(hex: 0x0B0807)
        v.isUserInteractionEnabled = false
        v.isPaused = true
        v.enableSetNeedsDisplay = false
        if let l = v.layer as? CAMetalLayer {
            l.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            l.presentsWithTransaction = true
        }
    }

    nonisolated func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    nonisolated func draw(in view: MTKView) { MainActor.assumeIsolated { frame(view) } }

    private func frame(_ view: MTKView) {
        guard let stage, let ribbon, let shadow, !numbers.isEmpty, view.bounds.width > 1, view.window != nil,
              UIApplication.shared.applicationState != .background,
              let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let buffer = commands?.makeCommandBuffer(), let e = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        let w = Float(view.drawableSize.width), h = Float(view.drawableSize.height)
        let all = [SIMD4<Float>(w, h, w / Float(view.bounds.width) * Float(unit), 0)] + numbers
        all.withUnsafeBytes {
            e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
            e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        e.setRenderPipelineState(stage)
        e.setDepthStencilState(behind)
        e.setFragmentTexture(shadow, index: 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if numbers[3].w > 0 {
            e.setRenderPipelineState(ribbon)
            e.setDepthStencilState(nearest)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 420 * 24 * 6)
        }
        e.endEncoding()
        buffer.commit()
        buffer.waitUntilScheduled()
        drawable.present()
    }
}

// MARK: - The word

/// "Pro" as a shape, so it's as sharp filling the screen as it is on the card.
enum GoingProWord {
    /// In ems: centred on what's drawn, not on the letters' boxes.
    static let shape: (path: Path, size: CGSize) = {
        let em: CGFloat = 1000, l = line("Pro", em, -0.012 * em)
        let all = CGMutablePath()
        for run in CTLineGetGlyphRuns(l) as! [CTRun] {
            let n = CTRunGetGlyphCount(run)
            var glyphs = [CGGlyph](repeating: 0, count: n), at = [CGPoint](repeating: .zero, count: n)
            CTRunGetGlyphs(run, CFRange(), &glyphs); CTRunGetPositions(run, CFRange(), &at)
            for i in 0..<n {
                if let g = CTFontCreatePathForGlyph(font(em), glyphs[i], nil) { all.addPath(g, transform: CGAffineTransform(translationX: at[i].x, y: at[i].y)) }
            }
        }
        let b = all.boundingBoxOfPath
        let move = CGAffineTransform(translationX: -b.midX, y: -b.midY).concatenating(CGAffineTransform(scaleX: 1 / em, y: -1 / em))
        return (Path(all).applying(move), CGSize(width: b.width / em, height: b.height / em))
    }()

    /// Where "Pro" sits in the card's logo, and how big it is there, on a card 360 wide: the word lands exactly on it.
    static let onCard: (centre: CGPoint, size: CGFloat) = {
        let size = CardLogo.size, f = font(size), pro = line("Pro", size, CardLogo.tracking)
        let b = CTLineGetBoundsWithOptions(pro, .useGlyphPathBounds)
        let chili = CTLineGetTypographicBounds(line("Chili", size, CardLogo.tracking), nil, nil, nil)
        let tall = CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f)
        let x = 20 + CardLogo.glyph.width + CardLogo.gap + chili + CardLogo.space + b.midX
        return (CGPoint(x: x, y: 34 - tall / 2 + CTFontGetAscent(f) - b.midY), size)
    }()

    private static func font(_ size: CGFloat) -> CTFont { CTFontCreateWithName("BricolageDisplay-SemiBold" as CFString, size, nil) }
    private static func line(_ s: String, _ size: CGFloat, _ tracking: CGFloat) -> CTLine {
        CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font(size), .kern: tracking]))
    }
}

// MARK: - The sound

/// A rise under the word, one low hit, and a warm tail. Silent when the phone is, and it never stops your music.
@MainActor
final class GoingProSound {
    private var player: AVAudioPlayer?

    func prepare() {
        guard player == nil, let url = Bundle.main.url(forResource: "going-pro", withExtension: "m4a") else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
    }
    func play() {
        prepare()
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        player?.currentTime = 0
        player?.play()
    }
    func hush() { player?.setVolume(0, fadeDuration: 0.15) }
}
#endif
