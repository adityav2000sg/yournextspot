import SwiftUI
import UIKit

// MARK: - The reveal: everyone's verdict on a shared visit turns over together, once yours is in.
// Shown once, by itself, a moment after you rate a visit a friend tagged you on. It asks for nothing.

@MainActor
enum Reveal {
    private static var shown: Set<String> = []

    /// The visit as it is now that yours is in. Nothing when nobody else has rated it: there's nothing to turn over.
    static func offer(_ o: Outing) {
        let takes = o.takes
        guard !shown.contains(o.id), takes.contains(where: { $0.isMe && $0.rating != nil }),
              takes.contains(where: { !$0.isMe && $0.rating != nil }) else { return }
        shown.insert(o.id)
        Task {
            // Whatever you rated it from closes first, and the full form has its own moment after a log: ten
            // minutes, for whoever stays there to share it.
            for _ in 0..<1200 {
                try? await Task.sleep(for: .milliseconds(500))
                if free, await ByItself.open(if: { free }, { AppRouter.shared.reveal = OutingRef(id: o.id) }) { return }
            }
        }
    }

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

struct RevealSheet: View {
    let outingId: String
    @ObservedObject private var outings = OutingStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false
    @State private var height: CGFloat = 320
    /// The bar with Close and the spot's name, above what's measured.
    private static let bar: CGFloat = 64

    var body: some View {
        NavigationStack {
            ScrollView {
                if let o = outings.byId[outingId] { page(o) }
            }
            .frame(maxWidth: .infinity)
            .scrollBounceBehavior(.basedOnSize)
            .background(Theme.ground)
            .navigationTitle(outings.byId[outingId]?.place.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .solidTopEdge()
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
        }
        .presentationBackground(Theme.ground)
        .presentationDragIndicator(.visible)
        .presentationDetents([.height(height + Self.bar), .large])
        .sensoryFeedback(.impact(weight: .medium), trigger: shown)
        .task {
            // Long enough to see whose cards they are.
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(700)) }
            withAnimation(reduceMotion ? nil : Weight.settle) { shown = true }
            if let o = outings.byId[outingId], let line = TableTake.agreement(o.takes) {
                UIAccessibility.post(notification: .announcement, argument: line)
            }
        }
    }

    private func page(_ o: Outing) -> some View {
        let takes = o.takes
        return VStack(alignment: .leading, spacing: 20) {
            Text(o.names.count > 3 ? String(localized: "You and \(o.names.count) others") : String(localized: "You and \(Outing.list(o.names))"))
                .typo(.title).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            TakeGrid(takes: takes, shown: shown)
            if let line = TableTake.agreement(takes) {
                Text(line).font(.system(.headline)).foregroundStyle(Ember.ink).opacity(shown ? 1 : 0)
            }
        }
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
    }
}

/// On the app's root.
struct RevealHost: ViewModifier {
    @ObservedObject var router: AppRouter
    func body(content: Content) -> some View {
        content.sheet(item: $router.reveal) { RevealSheet(outingId: $0.id) }
    }
}
