import SwiftUI
import UIKit

/// Banners live in their own window above everything, so one raised while a sheet is open shows on top of the
/// sheet instead of behind it. The window only catches touches on the banner itself.
@MainActor
final class ToastWindow {
    static let shared = ToastWindow()
    private var window: PassThroughWindow?

    func install<V: View>(_ content: V) {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = .clear
        let w = PassThroughWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.rootViewController = host
        w.backgroundColor = .clear
        w.isHidden = true
        window = w
    }

    /// Shown only while there's something to say, so an empty window never sits over the app.
    func show(_ on: Bool) { window?.isHidden = !on }

    final class PassThroughWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            guard let hit = super.hitTest(point, with: event) else { return nil }
            // Empty space belongs to the app underneath.
            return hit == rootViewController?.view ? nil : hit
        }
    }
}
