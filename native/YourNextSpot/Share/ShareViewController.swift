import UIKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import Intents

/// Share a TikTok, an Instagram post, any link or a screenshot to Chili. The extension only hands it over: it drops
/// what was shared in the app group and says so. The app finds the place the next time it opens (link reader,
/// then Apple Maps) and asks what to do with it: keep it, log it, or send it to a friend.
/// Apple doesn't let a share extension open its app, so "Open Chili" is up to you; it'll be waiting.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let model = HandOver(context: extensionContext)
        let host = UIHostingController(rootView: HandOverSheet(model: model))
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await model.run() }
    }
}

@MainActor
final class HandOver: ObservableObject {
    enum Phase { case saving, saved, nothing }
    @Published var phase: Phase = .saving
    private let context: NSExtensionContext?
    init(context: NSExtensionContext?) { self.context = context }

    /// Opened from a friend's face in the share row: who, as the app told iOS (ShareRowFaces).
    private var chat: INSendMessageIntent? { context?.intent as? INSendMessageIntent }
    var friend: String? { chat?.speakableGroupName?.spokenPhrase }

    func close() { context?.completeRequest(returningItems: nil) }

    func run() async {
        let (url, text, image) = await shared()
        let ok = ShareInbox.append(url: url?.absoluteString, text: text, imageData: image, to: chat?.conversationIdentifier)
        phase = ok ? .saved : .nothing
        try? await Task.sleep(for: .seconds(ok ? 2.6 : 3.2))
        close()
    }

    /// The first link, the text that came with it, and an image (as a JPEG no bigger than it needs to be to read).
    private func shared() async -> (URL?, String?, Data?) {
        let providers = (context?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        var url: URL?, text: String?, image: Data?
        for p in providers {
            if url == nil, p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               let u = try? await p.loadItem(forTypeIdentifier: UTType.url.identifier) as? URL {
                if u.isFileURL {
                    if image == nil, let d = Self.jpeg(at: u) { image = d }
                } else { url = u }
                continue
            }
            if text == nil, p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let t = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                text = t
                if url == nil { url = Self.firstURL(in: t) }
                continue
            }
            if image == nil, p.hasItemConformingToTypeIdentifier(UTType.image.identifier),
               let item = try? await p.loadItem(forTypeIdentifier: UTType.image.identifier) {
                if let u = item as? URL { image = Self.jpeg(at: u) }
                else if let d = item as? Data { image = Self.jpeg(d) }
                else if let i = item as? UIImage { image = i.jpegData(compressionQuality: 0.8) }
            }
        }
        return (url, text, image)
    }

    private static func firstURL(in s: String) -> URL? {
        let d = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        return d?.firstMatch(in: s, range: NSRange(s.startIndex..., in: s))?.url
    }

    /// Downsized through ImageIO, so a 48 MP photo never has to fit in the extension's small memory.
    private static func jpeg(at url: URL) -> Data? {
        CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(thumbnail)
    }
    private static func jpeg(_ data: Data) -> Data? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap(thumbnail)
    }
    private static func thumbnail(_ src: CGImageSource) -> Data? {
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 2200,
                                     kCGImageSourceCreateThumbnailWithTransform: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)
    }
}

/// Ember, small: a card from the bottom on the ground colour, one line of news, one button.
struct HandOverSheet: View {
    @ObservedObject var model: HandOver
    @State private var taps = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            VStack(alignment: .leading, spacing: 14) {
                Text("Chili").font(.subheadline.weight(.semibold)).foregroundStyle(SE.kicker)
                Group {
                    switch model.phase {
                    case .saving:
                        ProgressView().tint(SE.ink).frame(maxWidth: .infinity, minHeight: 90, alignment: .leading)
                    case .saved:
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Sent to Chili.").font(SE.display).foregroundStyle(SE.ink)
                            Text(model.friend.map { "Open Chili to send it to \($0)." } ?? "Open Chili to keep it, log it or send it to a friend.")
                                .font(.body).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    case .nothing:
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Nothing to read in that.").font(SE.display).foregroundStyle(SE.ink)
                            Text("Share a link, a caption or a screenshot of the place.")
                                .font(.body).foregroundStyle(SE.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .transition(.opacity)
                Button { taps += 1; model.close() } label: {
                    Text("Done").font(.headline).foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 52).background(SE.fill, in: Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .medium), trigger: taps)
                .padding(.top, 6)
            }
            .padding(24)
            .padding(.bottom, 12)
            .background(SE.ground, in: UnevenRoundedRectangle(topLeadingRadius: 32, topTrailingRadius: 32, style: .continuous))
        }
        .ignoresSafeArea(edges: .bottom)
        .animation(.easeOut(duration: 0.25), value: model.phase)
        .sensoryFeedback(.success, trigger: model.phase) { _, new in new == .saved }
    }
}

/// Ember tokens for the extension, night and day (the app's Ember.swift isn't compiled in here).
enum SE {
    static func d(_ dark: UInt32, _ light: UInt32, _ a: CGFloat = 1) -> Color {
        Color(uiColor: UIColor { t in
            let h = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((h >> 16) & 0xFF) / 255, green: CGFloat((h >> 8) & 0xFF) / 255, blue: CGFloat(h & 0xFF) / 255, alpha: a)
        })
    }
    static let ground = d(0x0B0807, 0xFFF5EA)
    static let ink = d(0xF7EEE6, 0x1E1A16)
    static let ink2 = d(0xF7EEE6, 0x1E1A16, 0.64)
    static let kicker = d(0xFF9A6E, 0xC2412A)
    static let fill = LinearGradient(colors: [Color(red: 1, green: 138 / 255, blue: 92 / 255), Color(red: 240 / 255, green: 67 / 255, blue: 58 / 255),
                                              Color(red: 163 / 255, green: 23 / 255, blue: 43 / 255)], startPoint: .topLeading, endPoint: .bottomTrailing)
    private static let registered: Void = BrandFace.register()
    static var display: Font { _ = registered; return .custom(BrandFace.name(for: 30), size: 30, relativeTo: .title) }
}
