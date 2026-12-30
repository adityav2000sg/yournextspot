import SwiftUI

// MARK: - Select mode: tick rows, then act on all of them from a solid bar at the bottom (lists and Your spots)

/// The tick at the start of a row in Select mode.
struct SelectCheck: View {
    let on: Bool
    var body: some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .scaledFont(24, .regular, cap: 1.35)
            .foregroundStyle(on ? Ember.ember : Ember.ink3)
            .contentTransition(.symbolEffect(.replace))
            .frame(width: 30)
            .accessibilityHidden(true)
    }
}

/// A row in Select mode: the tick, then the row as it always looks, and a tap ticks it.
struct SelectableRow<Content: View>: View {
    let on: Bool
    var toggle: () -> Void
    @ViewBuilder var content: Content
    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                SelectCheck(on: on)
                content.allowsHitTesting(false)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityHint(on ? "Unticks it" : "Ticks it")
    }
}

/// The bar under a page in Select mode: how many are ticked, then the two things to do with them. Solid, so the rows
/// never read through it.
struct SelectBar: View {
    let count: Int
    let noun: (one: String, many: String)   // "spots" or "visits", in English: it picks the sentence
    var moveTitle = String(localized: "Move to list")
    var onMove: () -> Void
    var onDelete: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text(count == 0 ? "Tick the ones you want" : noun.many == "visits" ? "\(count) visits ticked" : "\(count) spots ticked")
                .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                .contentTransition(.numericText())
                .animation(Weight.fade, value: count)
            HStack(spacing: 12) {
                Button(action: onMove) {
                    Label(moveTitle, systemImage: "folder.badge.plus").labelStyle(TightLabel()).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass(height: 50, wide: true))
                Button(action: onDelete) {
                    Label("Delete", systemImage: "trash").labelStyle(TightLabel()).frame(maxWidth: .infinity)
                }
                .buttonStyle(DeleteBarStyle())
            }
            .disabled(count == 0)
        }
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
        .frame(maxWidth: .infinity)
        .bottomGround()
        .transition(.opacity)
    }
}

/// Delete in the select bar: the hot red, cream text, the heavy press.
private struct DeleteBarStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .semibold))
            .foregroundStyle(Ember.cream)
            .padding(.horizontal, 20)
            .frame(minHeight: 50)
            .background(Ember.ember, in: Capsule())
            .contentShape(Capsule())
            .opacity(enabled ? 1 : 0.45)
            .weightedPress(configuration.isPressed, feel: PressFeel.firm)
    }
}

/// Pick a list to put ticked spots on: the Hit list, your lists, or a new one. `excluding` is the list they're on.
struct ListPickerSheet: View {
    let title: String
    var excluding: String? = nil
    var onPick: (_ id: String, _ name: String) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var ask: ProAsk?

    var body: some View {
        NavigationStack {
            ScrollView {
                EmberRowGroup {
                    if excluding != Store.hitListKey {
                        ListRow(icon: "bookmark.fill", name: String(localized: "Hit list"), count: store.wantToGo.count, progress: store.progress(Store.hitListKey), on: false) { pick(Store.hitListKey, String(localized: "Hit list")) }
                    }
                    ForEach(store.lists.filter { $0.id != excluding }) { l in
                        ListRow(icon: "folder.fill", name: l.name, count: l.placeIDs.count, progress: store.progress(l.id), on: false) { pick(l.id, l.name) }
                    }
                    Button { if FreeRules.canMakeList(store.lists) { naming = true } else { ask = .list(String(localized: "Use a list I have")) } } label: {
                        HStack(spacing: 12) {
                            IconTile(icon: "plus", side: 40)
                            Text("New list").font(Typo.headline).foregroundStyle(Theme.primaryText).words()
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.row)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16).padding(.vertical, 4)
                .clipShape(Corner.shape(Corner.card))   // a pressed row stays inside the card
                .plate(Corner.shape(Corner.card))
                .padding(.horizontal, Theme.margin).padding(.vertical, 12)
            }
            .background(Theme.ground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .proAsk($ask, then: { naming = true })
            .sheet(isPresented: $naming) {
                ListNameSheet(title: String(localized: "New list"), action: String(localized: "Create")) { name in
                    let id = store.newList(name)
                    pick(id, name)
                }
            }
        }
        .presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
    }

    private func pick(_ id: String, _ name: String) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        onPick(id, name)
        dismiss()
    }
}
