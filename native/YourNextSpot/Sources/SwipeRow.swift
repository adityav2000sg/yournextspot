import SwiftUI
import UIKit

// MARK: - Swipe actions for rows that sit straight on a page (a ScrollView, not a List)
//
// Swipe a row left and its actions show behind it, the way Mail does it. A sideways pan only starts when the finger
// is clearly moving sideways, so scrolling up and down, and the edge swipe back, keep working. One row open at a time;
// tapping an open row closes it. VoiceOver gets the same actions from the rotor.

struct SwipeAction: Identifiable {
    var id: String { title }
    let title: String
    let icon: String
    var tint: Color = Ember.wine
    let run: () -> Void

    /// Delete (or take off a list): the hot red, always last, nearest the thumb.
    static func delete(_ title: String = String(localized: "Delete"), run: @escaping () -> Void) -> SwipeAction {
        SwipeAction(title: title, icon: "trash", tint: Ember.ember, run: run)
    }
    static func addToList(_ run: @escaping () -> Void) -> SwipeAction {
        SwipeAction(title: String(localized: "Add to list"), icon: "folder.badge.plus", tint: Ember.emberLo, run: run)
    }
    static func share(_ run: @escaping () -> Void) -> SwipeAction {
        SwipeAction(title: String(localized: "Share"), icon: "square.and.arrow.up", tint: Ember.wine, run: run)
    }
}

/// Which row is open, so opening one closes the last.
@MainActor
final class SwipeRows: ObservableObject {
    static let shared = SwipeRows()
    @Published var open: String?
}

extension View {
    /// Swipe left for these actions (left to right on screen as given). `id` must be unique on the screen.
    func swipeRow(_ id: String, _ actions: [SwipeAction], enabled: Bool = true) -> some View {
        modifier(SwipeRowModifier(id: id, actions: enabled ? actions : []))
    }
}

private struct SwipeRowModifier: ViewModifier {
    let id: String
    let actions: [SwipeAction]
    @ObservedObject private var rows = SwipeRows.shared
    @State private var offset: CGFloat = 0
    @State private var start: CGFloat = 0
    @State private var opened = 0
    @ScaledMetric(relativeTo: .footnote) private var slot: CGFloat = 76

    private var reveal: CGFloat { slot * CGFloat(actions.count) }
    private var isOpen: Bool { offset < 0 }

    func body(content: Content) -> some View {
        if actions.isEmpty {
            content
        } else {
            content
                .offset(x: offset)
                // An open row: a tap anywhere on it just closes it.
                .overlay {
                    if isOpen {
                        Color.clear.contentShape(Rectangle())
                            .onTapGesture { close() }
                            .offset(x: offset)
                    }
                }
                .overlay(alignment: .trailing) { buttons }
                .gesture(SidewaysPan(open: isOpen, onChange: changed, onEnd: ended))
                .onChange(of: rows.open) { _, now in if now != id, isOpen { close(announce: false) } }
                .sensoryFeedback(.impact(weight: .light), trigger: opened)
                .accessibilityActions {
                    ForEach(actions) { a in Button(a.title) { a.run() } }
                }
                #if DEBUG
                // Screenshots: `-swipeOpen` opens the first row that appears.
                .task {
                    guard Launch.once("-swipeOpen") else { return }
                    try? await Task.sleep(for: .milliseconds(700))
                    rows.open = id
                    withAnimation(Weight.settle) { offset = -reveal }
                    start = -reveal
                }
                #endif
        }
    }

    /// The actions, only as wide as the row has moved, so nothing peeks out while it's closed.
    private var buttons: some View {
        let shown = max(0, -offset)
        return HStack(spacing: 0) {
            ForEach(actions) { a in
                Button {
                    close(announce: false)
                    // Let the row settle before a sheet or the undo toast comes up.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { a.run() }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: a.icon).scaledFont(18, .semibold, cap: 1.35)
                        Text(a.title).font(.system(.footnote, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(Ember.cream)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(a.tint)
                    .contentShape(Rectangle())
                }
                .buttonStyle(SwipeButtonStyle())
            }
        }
        .frame(width: shown)
        .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
        .padding(.vertical, 8)
        .opacity(shown > 1 ? 1 : 0)
        .accessibilityHidden(true)
    }

    private func changed(_ dx: CGFloat) {
        if dx != 0, rows.open != id, !isOpen { rows.open = id }
        let raw = start + dx
        // Past the actions it gives a little, then stops; it never goes right of closed.
        offset = raw < -reveal ? -reveal + (raw + reveal) * 0.25 : min(0, raw)
    }

    private func ended(_ dx: CGFloat, _ velocity: CGFloat) {
        let target: CGFloat
        if velocity < -400 { target = -reveal }
        else if velocity > 400 { target = 0 }
        else { target = offset < -reveal / 2 ? -reveal : 0 }
        withAnimation(Weight.settle) { offset = target }
        if target < 0 { if start == 0 { opened += 1 }; rows.open = id } else if rows.open == id { rows.open = nil }
        start = target
    }

    private func close(announce: Bool = true) {
        withAnimation(Weight.settle) { offset = 0 }
        start = 0
        if announce, rows.open == id { rows.open = nil }
    }
}

/// The action buttons: a haptic going down, a slight darken while held.
private struct SwipeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? -0.08 : 0)
            .weightedPress(configuration.isPressed, feel: PressFeel.secondary, shrink: false, darken: false)
    }
}

/// A pan that only begins when the finger moves sideways (left, or either way once open), so it never steals a
/// vertical scroll or the back swipe.
private struct SidewaysPan: UIGestureRecognizerRepresentable {
    var open: Bool
    var onChange: (CGFloat) -> Void
    var onEnd: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.delegate = context.coordinator
        g.maximumNumberOfTouches = 1
        return g
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.open = open
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        let dx = g.translation(in: g.view).x
        switch g.state {
        case .changed: onChange(dx)
        case .ended, .cancelled, .failed: onEnd(dx, g.velocity(in: g.view).x)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var open = false
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let p = g as? UIPanGestureRecognizer else { return false }
            let v = p.velocity(in: p.view)
            guard abs(v.x) > abs(v.y) * 1.4 else { return false }
            return open || v.x < 0
        }
    }
}
