import UIKit
import SwiftUI
import ImageIO
import UniformTypeIdentifiers
import Intents
import MapKit

/// Share a TikTok, an Instagram post, any link or a screenshot to Chili, and settle it here, without leaving the other
/// app: "Add to Hit list", "I've been", or send it to a friend. A place sent to a friend goes from here. The rest is written
/// down for the app, which does it the next time it opens (ShareIn). Apple gives a share card no way to open its app.
/// Chili not opened since this version came, or nobody signed in: it only hands the thing over, and the app asks.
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
    enum Phase: Equatable {
        case reading
        /// Sure of the place.
        case sure(SharedPlace)
        case which([SharedPlace])
        /// Type its name. `linkOnly`: the other app gave the link and nothing else.
        case ask(linkOnly: Bool)
        case sending(SharedPlace, String)
        case done(title: String, text: String)
        /// The old way: handed over, and the app asks.
        case saved
        case nothing
    }
    @Published var phase: Phase = .reading
    @Published var source = "From a note"
    /// Couldn't be sent to them: said above the choices, which stay.
    @Published var problem: String?
    @Published var results: [SharedPlace] = []
    @Published var looking = false
    private(set) var feed: ShareCardFeed?
    private var url: URL?
    private let context: NSExtensionContext?
    init(context: NSExtensionContext?) { self.context = context }

    /// Opened from a friend's face in the share row: who, as the app told iOS (ShareRowFaces).
    private var chat: INSendMessageIntent? { context?.intent as? INSendMessageIntent }
    var friend: String? { chat?.speakableGroupName?.spokenPhrase }

    /// Whoever's face was tapped comes first.
    var friends: [ShareCardFeed.Person] {
        let all = feed?.friends ?? [], first = chat?.conversationIdentifier
        return all.filter { $0.id == first } + all.filter { $0.id != first }
    }
    private var near: CLLocationCoordinate2D? {
        guard let a = feed?.lat, let b = feed?.lng else { return nil }
        return .init(latitude: a, longitude: b)
    }

    func close() { context?.completeRequest(returningItems: nil) }

    func run() async {
        let (url, text, image) = await shared()
        self.url = url
        guard url != nil || !(text ?? "").isEmpty || image != nil else { await say(.nothing, 3.2); return }
        guard let feed = ShareCardFeed.read(), feed.demo == true || ShareAccess.get() != nil else {
            let ok = ShareInbox.append(url: url?.absoluteString, text: text, imageData: image, to: chat?.conversationIdentifier)
            await say(ok ? .saved : .nothing, ok ? 2.6 : 3.2)
            return
        }
        self.feed = feed
        source = SpotFinder.source(url: url, image: url == nil && image != nil)
        #if DEBUG
        if feed.demo == true || feed.local != nil, url?.host() == "example.com", let q = url?.query() { demo(q); return }
        #endif
        await find(url, text, image, feed)
    }

    private func say(_ p: Phase, _ seconds: Double) async {
        phase = p
        #if DEBUG
        // The demo leaves it up longer: a busy Mac's test can take more than two seconds to look.
        let seconds = feed?.demo == true ? max(seconds, 10) : seconds
        #endif
        try? await Task.sleep(for: .seconds(seconds))
        close()
    }

    /// The same order the app goes by: a maps link's own name, the server's reader, then the words, the page's title or
    /// the lines in a screenshot.
    private func find(_ url: URL?, _ text: String?, _ image: Data?, _ feed: ShareCardFeed) async {
        var names: [String] = [], near = near, words = text ?? ""
        if let url {
            words = words.replacingOccurrences(of: url.absoluteString, with: " ")
            let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            if url.host()?.hasSuffix("maps.apple.com") == true {
                if let n = q.first(where: { ["name", "q"].contains($0.name) })?.value, !n.isEmpty { names = [n] }
                if let at = q.first(where: { ["coordinate", "ll"].contains($0.name) })?.value?.split(separator: ",").compactMap({ Double($0) }), at.count == 2 {
                    near = .init(latitude: at[0], longitude: at[1])
                }
            } else if let p = await ShareServer.known(url, feed) {
                phase = .sure(p); return
            } else if !SpotFinder.isMeta(url), let r = await ShareServer.read(url, feed) {
                names = r.names + SpotFinder.names(in: r.caption)
                if let c = r.city, !c.isEmpty, let at = try? await CLGeocoder().geocodeAddressString(c).first?.location { near = at.coordinate }
            }
        }
        if names.isEmpty {
            if let url, words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let t = await SpotFinder.pageTitle(url) { words = t }
            if let image {
                let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).jpg")
                if (try? image.write(to: file)) != nil {
                    words += "\n" + (await SpotFinder.read(image: file)).prefix(12).joined(separator: "\n")
                    try? FileManager.default.removeItem(at: file)
                }
            }
            names = SpotFinder.names(in: words)
        }
        names = names.reduce(into: []) { a, n in if !a.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { a.append(n) } }
        guard !names.isEmpty else { phase = .ask(linkOnly: image == nil && url.map(SpotFinder.isMeta) == true); return }
        let found = await ShareSpots.find(names, near: near)
        if found.sure, let p = found.places.first { phase = .sure(p) } else if found.places.isEmpty { phase = .ask(linkOnly: false) } else { phase = .which(found.places) }
    }

    /// As you type: Apple Maps, a moment after the last letter.
    func look(_ query: String) async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 2 else { results = []; looking = false; return }
        looking = true
        try? await Task.sleep(for: .seconds(0.3))
        guard !Task.isCancelled else { return }
        let found = Array(await ShareSpots.search(q, near: near).prefix(6))
        guard !Task.isCancelled else { return }
        results = found; looking = false
    }

    // MARK: The three choices

    private func note(_ p: SharedPlace, _ choice: SharedThing.Choice) -> SharedThing {
        SharedThing(url: url?.scheme == "https" ? url?.absoluteString : nil, choice: choice, place: p, owner: feed?.owner, source: source)
    }
    func isWanted(_ p: SharedPlace) -> Bool { feed?.wants.contains(p.id) == true }

    func want(_ p: SharedPlace) async {
        guard ShareInbox.put(note(p, .want)) else { problem = String(localized: "That didn't work. Try again."); return }
        await say(.done(title: String(localized: "On your Hit list"), text: p.name), 2.4)
    }

    func been(_ p: SharedPlace) async {
        guard ShareInbox.put(note(p, .been)) else { problem = String(localized: "That didn't work. Try again."); return }
        await say(.done(title: String(localized: "Kept for you"), text: String(localized: "Chili asks how it was the next time you open it.")), 2.6)
    }

    func send(_ p: SharedPlace, to f: ShareCardFeed.Person) async {
        guard let feed, case .sure = phase else { return }
        problem = nil
        var t = note(p, .sent)
        t.to = f.id; t.message = UUID().uuidString.lowercased()
        // Written down first: if this is closed halfway, the app sends it, under the same id.
        let kept = ShareInbox.put(t)
        phase = .sending(p, f.id)
        let sent: ShareServer.Sent
        #if DEBUG
        if feed.demo == true { try? await Task.sleep(for: .seconds(0.5)); sent = .yes } else {
            sent = await ShareServer.send(p, link: t.url, id: t.message!, to: f.id, want: !feed.been.contains(p.id), feed)
        }
        #else
        sent = await ShareServer.send(p, link: t.url, id: t.message!, to: f.id, want: !feed.been.contains(p.id), feed)
        #endif
        switch sent {
        case .yes:
            ShareInbox.went(t.id)
            await say(.done(title: String(localized: "Sent to \(f.first)"), text: p.name), 2.4)
        case .later where kept:
            await say(.done(title: String(localized: "Not sent yet"), text: String(localized: "It goes to \(f.first) the next time you open Chili.")), 3.2)
        default:
            ShareInbox.take(t.id)
            problem = String(localized: "That couldn't be sent to \(f.first).")
            phase = .sure(p)
        }
    }

    #if DEBUG
    /// Tests, with a page called …?chili=one, which, ask or real: made-up places, no server.
    private func demo(_ q: String) {
        let one = SharedPlace(id: "demo-burnt", name: "Burnt Ends", kind: "restaurant", area: "Dempsey", city: "Singapore", country: "SG", lat: 1.3053, lng: 103.8103)
        let two = SharedPlace(id: "demo-atlas", name: "Atlas", kind: "bar", area: "Bugis", city: "Singapore", country: "SG", lat: 1.3005, lng: 103.8590)
        source = "From Instagram"
        if q.contains("which") { phase = .which([one, two]) } else if q.contains("ask") { phase = .ask(linkOnly: true) } else { phase = .sure(one) }
    }
    #endif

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
