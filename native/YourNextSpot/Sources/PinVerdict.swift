import SwiftUI

/// Press and hold a map pin: the five verdicts come up on a solid card at the foot of the map. Tap one to log it, with
/// Undo. A tick as each verdict lights, a thump when it's logged.
extension View {
    func pinHold(_ place: Place, _ hold: @escaping (Place) -> Void) -> some View {
        // Sequenced with a drag so MapKit hands the touch over once the hold is recognised (a bare long press
        // inside an annotation never fired).
        simultaneousGesture(
            LongPressGesture(minimumDuration: 0.35).sequenced(before: DragGesture(minimumDistance: 0))
                // `.first(true)` arrives as the finger lands, so a plain tap used to ask for a verdict. Held is `.second`.
                .onChanged { if case .second(true, nil) = $0 { hold(place) } }
        )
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
                VStack(alignment: .leading, spacing: 2) {
                    Text(logged.map { "Logged: \($0.word)" } ?? "How was it?").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker)
                        .contentTransition(.opacity)
                    Text(place.name).font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(4).minimumScaleFactor(0.75)
                }
                Spacer()
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 34, action: close)
            }
            VerdictButtons(picked: logged) { log($0) }
        }
        .padding(.horizontal, 14).padding(.top, 16).padding(.bottom, 14)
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
