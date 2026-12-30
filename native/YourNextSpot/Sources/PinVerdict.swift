import SwiftUI
import UIKit.UIGestureRecognizerSubclass

/// Press and hold a map pin: the five verdicts come up on a solid card at the foot of the map. Tap one to log it, with
/// Undo. A tick as each verdict lights, a thump when it's logged.
/// It listens on the whole map and says where the finger is, so a pin never keeps a pinch or a drag from the map.
/// The map picks a pin while the finger is still on it, before it's clear whether this is a tap or a hold, so `press`
/// says if a finger is down and `lifted` says it was only a tap after all.
struct PinHold: UIGestureRecognizerRepresentable {
    let press: Press
    var lifted: () -> Void
    var ended: () -> Void
    var hold: (CGPoint) -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> Recognizer {
        let g = Recognizer()
        g.press = press
        g.lifted = lifted
        g.minimumPressDuration = 0.35
        g.cancelsTouchesInView = false
        g.delegate = context.coordinator
        return g
    }
    func updateUIGestureRecognizer(_ g: Recognizer, context: Context) { g.lifted = lifted }
    func handleUIGestureRecognizerAction(_ g: Recognizer, context: Context) {
        switch g.state {
        case .began: press.waiting = nil; hold(context.converter.location(in: .global))
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
    @MainActor final class Press {
        var down = false
        /// The pin picked by a finger that hasn't lifted yet.
        var waiting: MapPick?
    }
    final class Recognizer: UILongPressGestureRecognizer {
        var press: Press?
        var lifted: (() -> Void)?
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            // A second finger makes it a pinch.
            if press?.down == true { press?.waiting = nil }
            press?.down = true
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesEnded(touches, with: event)
            press?.down = false
            lifted?()
        }
        /// Moved away, or taken over by a pinch: not a tap.
        override func reset() {
            super.reset()
            press?.down = false
            press?.waiting = nil
        }
    }
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

struct PinVerdictBar: View {
    let place: Place
    var close: () -> Void
    @EnvironmentObject var store: Store
    @State private var logged: Rating?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(logged.map { "Logged: \($0.word)" } ?? "How was it?").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker)
                        .contentTransition(.opacity)
                    Text(place.name).typo(.section).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                }
                Spacer()
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 34, action: close)
            }
            VerdictButtons(picked: logged) { log($0) }
        }
        .padding(.horizontal, 16).padding(.top, 16).padding(.bottom, 16)
        // Solid, so the map never shows through and the name always reads.
        .plate(Corner.shape(Corner.hero))
        .padding(.horizontal, 12).padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .medium), trigger: place.id)
    }

    private func log(_ r: Rating) {
        let v = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: .now, moment: place.experience.moment(at: .now),
                      rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
        store.undoable(String(localized: "Logged \(place.name): \(r.word)")) { _ = store.log(v, rankPosition: nil) }
        withAnimation(Weight.fade) { logged = r }
        Haptics.verdictSaved()
        Task { try? await Task.sleep(for: .seconds(0.9)); close() }
    }
}
