import SwiftUI
import UIKit
import LinkPresentation
import UniformTypeIdentifiers

/// One share sheet that gives every app what it can use: Instagram (and its Stories) gets the picture, since it
/// can't take a link; Messages, WhatsApp, Mail and the rest get the link (with its rich preview) and the words.
enum RichShare {
    static func isInstagram(_ t: UIActivity.ActivityType?) -> Bool {
        guard let t else { return false }
        return t.rawValue.lowercased().contains("instagram")
    }
    /// Apps that want the picture as well as the link.
    static func wantsImageToo(_ t: UIActivity.ActivityType?) -> Bool {
        guard let t else { return false }
        return [.saveToCameraRoll, .airDrop, .copyToPasteboard].contains(t) == false && isInstagram(t) == false
            && (t.rawValue.lowercased().contains("facebook") || t.rawValue.lowercased().contains("snapchat"))
    }

    final class ImageItem: NSObject, UIActivityItemSource {
        let image: UIImage
        let alwaysImage: Bool
        /// Picked Instagram: what to do as it hands off (the invite link goes on the clipboard for a Link sticker).
        var onInstagram: (() -> Void)?
        let title: String
        init(_ image: UIImage, alwaysImage: Bool, title: String, onInstagram: (() -> Void)? = nil) {
            self.image = image; self.alwaysImage = alwaysImage; self.title = title; self.onInstagram = onInstagram
        }
        /// The picture and its name at the top of the sheet. With no link to say it, that was an empty square.
        func activityViewControllerLinkMetadata(_ c: UIActivityViewController) -> LPLinkMetadata? {
            guard alwaysImage else { return nil }
            let m = LPLinkMetadata()
            m.title = title.isEmpty ? "Chili" : title
            m.iconProvider = NSItemProvider(object: image); m.imageProvider = NSItemProvider(object: image)
            return m
        }
        func activityViewControllerPlaceholderItem(_ c: UIActivityViewController) -> Any { image }
        func activityViewController(_ c: UIActivityViewController, itemForActivityType t: UIActivity.ActivityType?) -> Any? {
            // With a link to share, only Instagram (and "Save Image") take the picture; with no link, everyone does.
            if isInstagram(t), let onInstagram { DispatchQueue.main.async(execute: onInstagram) }
            if alwaysImage || isInstagram(t) || t == .saveToCameraRoll || wantsImageToo(t) { return image }
            return nil
        }
    }

    final class LinkItem: NSObject, UIActivityItemSource {
        let url: URL
        let title: String
        let icon: UIImage?
        init(_ url: URL, title: String, icon: UIImage?) { self.url = url; self.title = title; self.icon = icon }
        func activityViewControllerPlaceholderItem(_ c: UIActivityViewController) -> Any { url }
        func activityViewController(_ c: UIActivityViewController, itemForActivityType t: UIActivity.ActivityType?) -> Any? {
            isInstagram(t) || t == .saveToCameraRoll ? nil : url
        }
        func activityViewControllerLinkMetadata(_ c: UIActivityViewController) -> LPLinkMetadata? {
            let m = LPLinkMetadata()
            m.originalURL = url; m.url = url; m.title = title
            if let icon { m.iconProvider = NSItemProvider(object: icon); m.imageProvider = NSItemProvider(object: icon) }
            return m
        }
    }

    final class TextItem: NSObject, UIActivityItemSource {
        let text: String
        init(_ text: String) { self.text = text }
        func activityViewControllerPlaceholderItem(_ c: UIActivityViewController) -> Any { text }
        func activityViewController(_ c: UIActivityViewController, itemForActivityType t: UIActivity.ActivityType?) -> Any? {
            isInstagram(t) || t == .saveToCameraRoll ? nil : text
        }
    }

    /// Opens the share sheet over whatever is on screen.
    @MainActor static func present(image: UIImage?, url: URL?, text: String, title: String, counts what: ShareWhat? = nil, alert: Bool = false, sent: (() -> Void)? = nil) {
        var items: [Any] = []
        if let image {
            // Instagram can't take a link, but its Link sticker offers whatever is on the clipboard: put the link there.
            let copy: (() -> Void)? = url.map { u in {
                UIPasteboard.general.setItems([[UTType.url.identifier: u, UTType.utf8PlainText.identifier: u.absoluteString]])
                Store.shared.banner = String(localized: "Link copied. Add a Link sticker in Instagram to make it tappable.")
            } }
            items.append(ImageItem(image, alwaysImage: url == nil, title: title, onInstagram: copy))
        }
        if let url { items.append(LinkItem(url, title: title, icon: image ?? UIImage(named: "Logo"))) }
        if !text.isEmpty { items.append(TextItem(text)) }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let what { vc.count(what, alert: alert) }
        else if let sent { vc.completionWithItemsHandler = { _, done, _, _ in if done { Task { @MainActor in sent() } } } }
        guard var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        vc.anchorPopover(in: top.view)   // iPad: a share sheet needs a place to sit, or the app stops
        top.present(vc, animated: true)
    }
}

extension UIActivityViewController {
    /// Counts the card once it has really gone somewhere: closing the sheet isn't sharing.
    func count(_ what: ShareWhat, alert: Bool = false) {
        completionWithItemsHandler = { type, done, _, _ in
            guard done else { return }
            let kept = type == .saveToCameraRoll || type == .copyToPasteboard
            Task { @MainActor in ShareSeen.count(what, kept ? .saved : .sent, alert: alert) }
        }
    }
}

/// A button that opens the RichShare sheet. The picture is made when tapped, so nothing renders until then.
struct RichShareButton<Label: View>: View {
    var image: @MainActor () -> UIImage?
    var url: URL?
    var text: String
    var title: String
    var counts: ShareWhat? = nil
    var alert = false
    @ViewBuilder var label: () -> Label
    var body: some View {
        Button { RichShare.present(image: image(), url: url, text: text, title: title, counts: counts, alert: alert) } label: { label() }
    }
}
