import Combine
import SwiftUI
import UIKit

/// Banners live in their own window above everything, so one raised while a sheet is open shows on top of the
/// sheet instead of behind it. The window only catches touches on the banner itself.
@MainActor
final class ToastWindow {
    static let shared = ToastWindow()
    private var window: PassThroughWindow?
    private var watching: AnyCancellable?
    /// Where the banners are, in the window. Empty when there are none.
    var banners: CGRect = .zero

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
        // Watched from here, not from the banners: SwiftUI doesn't update a view whose window is hidden, so banners that
        // were meant to show their own window never did.
        watching = Store.shared.objectWillChange.map { _ in () }
            .merge(with: Connectivity.shared.objectWillChange.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in MainActor.assumeIsolated { self?.update() } }
        update()
    }

    private var hasNews: Bool {
        let s = Store.shared
        return s.banner != nil || s.undoOffer != nil || s.retryOffer != nil || !Connectivity.shared.online
    }

    /// Shown only while there's something to say, so an empty window never sits over the app.
    private func update() {
        guard let window else { return }
        if hasNews { window.isHidden = false; return }
        guard !window.isHidden else { return }
        Task {
            // Time for the last banner to leave.
            try? await Task.sleep(for: .seconds(0.4))
            if !hasNews { window.isHidden = true }
        }
    }

    final class PassThroughWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // Empty space belongs to the app underneath. It goes by where the banners are: SwiftUI answers with the same view
            // for a button and for nothing at all, and going by that sent Undo's taps through to the page.
            ToastWindow.shared.banners.contains(point) ? super.hitTest(point, with: event) : nil
        }
    }
}

/// Turns the clock and the battery light while something dark is under them on a light page. iOS asks the top window what
/// colour they should be, and SwiftUI has no way to say it for one screen, so this is a clear window that only answers that.
@MainActor
enum LightClock {
    private static var window: UIWindow?
    private static var asking: Set<UUID> = []
    /// Full-screen pages on top that settle the clock themselves.
    private static var covered: Set<UUID> = []

    static func cover(_ on: Bool, _ id: UUID) {
        if on { covered.insert(id) } else { covered.remove(id) }
        window?.isHidden = asking.isEmpty || !covered.isEmpty
    }

    static func set(_ on: Bool, _ id: UUID) {
        if on { asking.insert(id) } else { asking.remove(id) }
        if window == nil, on, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState != .unattached }) {
            let w = UIWindow(windowScene: scene)
            w.windowLevel = .normal + 1
            w.rootViewController = Clock()
            w.backgroundColor = .clear
            w.isUserInteractionEnabled = false
            w.accessibilityElementsHidden = true
            window = w
        }
        window?.isHidden = asking.isEmpty || !covered.isEmpty
    }

    private final class Clock: UIViewController {
        override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
        override func loadView() { let v = UIView(); v.backgroundColor = .clear; v.isUserInteractionEnabled = false; view = v }
    }
}

private struct LightClockModifier: ViewModifier {
    let on: Bool
    let shade: Bool
    @State private var id = UUID()
    @State private var here = false
    func body(content: Content) -> some View {
        content
            // A pale sky or a white wall would hide a white clock, so the top of a photo is darkened under it.
            .overlay {
                VStack(spacing: 0) {
                    LinearGradient(stops: [.init(color: .black.opacity(0.58), location: 0), .init(color: .black.opacity(0.48), location: 0.45), .init(color: .black.opacity(0), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                        .frame(height: 128)
                    Spacer(minLength: 0)
                }
                .ignoresSafeArea(edges: .top)
                .opacity(on && shade ? 1 : 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .onAppear { here = true; LightClock.set(on, id) }
            .onDisappear { here = false; LightClock.set(false, id) }
            .onChange(of: on) { _, now in if here { LightClock.set(now, id) } }
    }
}

private struct OwnClockModifier: ViewModifier {
    @State private var id = UUID()
    func body(content: Content) -> some View {
        content.onAppear { LightClock.cover(true, id) }.onDisappear { LightClock.cover(false, id) }
    }
}

extension View {
    /// A full-screen page that decides its own clock, whatever the page under it asked for.
    func ownClock() -> some View { modifier(OwnClockModifier()) }
    /// The clock is light while this is on screen and `on`; with `shade`, over a photo, the picture is darkened behind it.
    func lightClock(_ on: Bool, shade: Bool) -> some View { modifier(LightClockModifier(on: on, shade: shade)) }
}
