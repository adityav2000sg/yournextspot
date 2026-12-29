import SwiftUI

/// Press and hold a map pin: the five verdicts come up on a solid card at the foot of the map. Tap one to log it, with
/// Undo. A tick as each verdict lights, a thump when it's logged.
/// It listens on the whole map and says where the finger is, so a pin never keeps a pinch or a drag from the map.
struct PinHold: UIGestureRecognizerRepresentable {
    var ended: () -> Void
    var hold: (CGPoint) -> Void
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }
    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0.35
        g.cancelsTouchesInView = false
        g.delegate = context.coordinator
        return g
    }
    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        switch g.state {
        case .began: hold(context.converter.location(in: .global))
        case .ended, .cancelled, .failed: ended()
        default: break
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
