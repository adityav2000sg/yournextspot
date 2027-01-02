import SwiftUI
import UIKit

// MARK: - What Chili opens by itself, and only when nothing else is open

@MainActor
enum Reveal {
    /// The app is in front with nothing open over it.
    static var free: Bool {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard let page = scene?.windows.first(where: { $0.windowLevel == .normal && !$0.isHidden }) else { return false }
        return page.rootViewController?.presentedViewController == nil
    }
}

/// Something Chili opens by itself. When a tap opened something else in the same moment, neither came up, and what was
/// tapped stayed dead, or every sheet in Chili did. So taps wait while it opens, and one made just before goes first: then this doesn't open now.
@MainActor enum ByItself {
    private static var opening = false
    @discardableResult static func open(if free: @MainActor () -> Bool, _ go: @MainActor () -> Void) async -> Bool {
        guard !opening, free() else { return false }
        opening = true
        defer { opening = false }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).filter(\.isUserInteractionEnabled)
        windows.forEach { $0.isUserInteractionEnabled = false }
        defer { windows.forEach { $0.isUserInteractionEnabled = true } }
        // Long enough for a tap that just landed to have opened its sheet.
        try? await Task.sleep(for: .milliseconds(350))
        guard free() else { return false }
        go()
        // Until it's all the way up: a tap beside it while it's still coming closes it halfway, and then nothing opened any more.
        try? await Task.sleep(for: .milliseconds(500))
        for _ in 0..<20 where !windows.contains(where: { $0.rootViewController?.presentedViewController.map { !$0.isBeingPresented } == true }) {
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }
}
