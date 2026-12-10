import SwiftUI
import UIKit
import LinkPresentation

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
        init(_ image: UIImage, alwaysImage: Bool) { self.image = image; self.alwaysImage = alwaysImage }
        func activityViewControllerPlaceholderItem(_ c: UIActivityViewController) -> Any { image }
        func activityViewController(_ c: UIActivityViewController, itemForActivityType t: UIActivity.ActivityType?) -> Any? {
            // With a link to share, only Instagram (and "Save Image") take the picture; with no link, everyone does.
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
    @MainActor static func present(image: UIImage?, url: URL?, text: String, title: String) {
        var items: [Any] = []
        if let image { items.append(ImageItem(image, alwaysImage: url == nil)) }
        if let url { items.append(LinkItem(url, title: title, icon: image ?? UIImage(named: "Logo"))) }
        if !text.isEmpty { items.append(TextItem(text)) }
        let vc = UIActivityViewController(activityItems: items, applicationActivities: nil)
        guard var top = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first?.rootViewController else { return }
        while let p = top.presentedViewController { top = p }
        vc.popoverPresentationController?.sourceView = top.view
        top.present(vc, animated: true)
    }
}

/// A button that opens the RichShare sheet. The picture is made when tapped, so nothing renders until then.
struct RichShareButton<Label: View>: View {
    var image: @MainActor () -> UIImage?
    var url: URL?
    var text: String
    var title: String
    @ViewBuilder var label: () -> Label
    var body: some View {
        Button { RichShare.present(image: image(), url: url, text: text, title: title) } label: { label() }
    }
}
