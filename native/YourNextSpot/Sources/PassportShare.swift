#if !APPCLIP
import SwiftUI

/// Share, on Passport: the card as it will be sent, and a guide to each city with enough in it.
struct PassportShareSheet: View {
    let cities: [String]
    let share: () -> Void
    /// Opens once this sheet is gone.
    let guide: (String) -> Void
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @ObservedObject private var types = ArchetypeStore.shared
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct City: Identifiable { let id: String }
    var body: some View {
        SnugSheet {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 24) {
                    Text("Share").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(spacing: 20))
                    layout {
                        if let a = types.current { MetalCard(a: a, name: session.user?.displayName ?? "", spots: store.spotCount).frame(width: 132) }
                        VStack(alignment: .leading, spacing: 16) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Your Passport card").typo(.group).foregroundStyle(Ember.ink)
                                Text("A picture of your eating type and your number of spots").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            Button("Share the card", action: share).buttonStyle(QuietButtonStyle(height: 44)).accessibilityIdentifier("share.card")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                VStack(alignment: .leading, spacing: 12) {
                    EmberTitle(title: String(localized: "Your city guides"))
                    Pairs(items: cities.map(City.init)) { c in
                        Button { guide(c.id) } label: {
                            MapTile(id: c.id, at: store.visits.filter { $0.place.cityKey == c.id }.points, title: locCity(c.id), step: .group, map: 112, city: true) {
                                Image(systemName: "chevron.right").scaledFont(15, .bold, cap: 1.2).accessibilityHidden(true)
                            }
                        }
                        .buttonStyle(.pressable)
                    }
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 24)
            .readableColumn()
        }
        .presentationDragIndicator(.visible)
    }
}
#endif
