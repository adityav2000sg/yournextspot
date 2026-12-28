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
    private static let order: [Rating] = [.never, .meh, .solid, .goBack, .obsessed]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(logged.map { "Logged: \($0.word)" } ?? "How was it?").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker)
                        .contentTransition(.opacity)
                    Text(place.name).font(Typo.display(24)).tracking(-0.6).foregroundStyle(Ember.ink).lineLimit(1)
                }
                Spacer()
                IconCircle(icon: "xmark", label: String(localized: "Close"), size: 34, action: close)
            }
            HStack(spacing: 8) {
                ForEach(Self.order) { r in
                    Button { log(r) } label: {
                        VStack(spacing: 6) {
                            Circle()
                                .fill(r == .obsessed ? AnyShapeStyle(Ember.fill) : AnyShapeStyle(r.emberText))
                                .frame(width: 22, height: 22)
                                .shadow(color: Ember.glow.opacity(r == .obsessed ? 0.5 : 0), radius: 8)
                            Text(r.short).scaledFont(12, .semibold, cap: 1.5).foregroundStyle(Ember.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityLabel(r.word)
                        }
                        .frame(maxWidth: .infinity, minHeight: 58)
                        .background(Ember.wash.opacity(logged == r ? 3 : 1), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.circle)
                    .accessibilityLabel(r.word)
                    .disabled(logged != nil)
                }
            }
        }
        .padding(16)
        // Solid, so the map never shows through and the name always reads.
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Ember.line, lineWidth: 1))
        .shadow(color: Ember.shadow.opacity(0.18), radius: 16, y: 6)
        .padding(.horizontal, 12).padding(.bottom, 8)
        .sensoryFeedback(.impact(weight: .medium), trigger: place.id)
    }

    private func log(_ r: Rating) {
        let v = Visit(id: UUID().uuidString.lowercased(), place: place, visitDate: .now, moment: place.experience.moment(at: .now),
                      rating: r, rank: nil, vibes: [], answers: [:], note: "", with: [])
        store.undoable(String(localized: "Logged \(place.name): \(r.word)")) { _ = store.log(v, rankPosition: nil) }
        withAnimation(.easeOut(duration: 0.2)) { logged = r }
        Haptics.verdictSaved()
        Task { try? await Task.sleep(for: .seconds(0.9)); close() }
    }
}
