import SwiftUI

/// Which picture a spot wears: your own photo (the default once you've added one) or the venue's photo.
@MainActor
final class CoverPrefs: ObservableObject {
    static let shared = CoverPrefs()
    private static let key = "cover.venue"
    /// Spots where you'd rather see the venue's photo than yours.
    @Published private(set) var venue: Set<String> = Set(UserDefaults.standard.stringArray(forKey: key) ?? [])

    func usesVenue(_ placeID: String) -> Bool { venue.contains(placeID) }
    func set(venue on: Bool, for placeID: String) {
        if on { venue.insert(placeID) } else { venue.remove(placeID) }
        UserDefaults.standard.set(Array(venue), forKey: Self.key)
        PlaceImages.shared.changed.send(placeID)
    }
}

/// "Your photo" or "The venue's", as a small two-way switch.
struct CoverChoice: View {
    let placeID: String
    var tint: Color = Theme.primary
    @ObservedObject private var prefs = CoverPrefs.shared
    var body: some View {
        HStack(spacing: 12) {
            Text("Cover").font(Typo.secondary).foregroundStyle(.secondary)
            HStack(spacing: 0) {
                option(String(localized: "Your photo"), on: !prefs.usesVenue(placeID)) { prefs.set(venue: false, for: placeID) }
                option(String(localized: "The venue's"), on: prefs.usesVenue(placeID)) { prefs.set(venue: true, for: placeID) }
            }
            .padding(4)
            .background(Theme.ink.opacity(0.07), in: Capsule())
            .sensoryFeedback(.selection, trigger: prefs.usesVenue(placeID))
        }
    }
    private func option(_ t: String, on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Weight.settle) { tap() } } label: {
            Text(t).font(.system(.footnote, weight: .semibold))
                .foregroundStyle(on ? Ember.selectedText : Theme.ink.opacity(0.7))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(on ? Ember.selectedFill : .clear, in: Capsule())
                .padding(.vertical, 8).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
