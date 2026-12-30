import SwiftUI

// MARK: - Lists friends edit together (R2): the owner picks who can edit; they add and take off spots too

/// "Edit with friends": tick the friends who can add and take off spots. They get a push and see the list in theirs,
/// with your name on it. Owner only.
struct ListEditorsSheet: View {
    let listID: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picked: Set<String> = []
    @State private var saving = false
    @State private var taps = 0

    private var list: SpotList? { store.lists.first { $0.id == listID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("They can add spots and take them off. You stay the owner: only you can rename, share or delete it.")
                        .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                    if store.friends.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Poster(line: String(localized: "No friends on Chili yet."), step: .section)
                            Text("Add a friend first, then come back and make this a list you edit together.")
                                .font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 12)
                    } else {
                        EmberRowGroup {
                            ForEach(store.friends) { f in
                                Button { taps += 1; if picked.contains(f.id) { picked.remove(f.id) } else { picked.insert(f.id) } } label: {
                                    HStack(spacing: 16) {
                                        Avatar(friend: f, size: 40)
                                        Text(f.name).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                                            .frame(maxWidth: .infinity, alignment: .leading).words()
                                        Image(systemName: picked.contains(f.id) ? "checkmark.circle.fill" : "circle")
                                            .scaledFont(24).foregroundStyle(picked.contains(f.id) ? Ember.kicker : Ember.ink3)
                                            .contentTransition(.symbolEffect(.replace))
                                    }
                                    .padding(.vertical, 12)
                                    .frame(minHeight: 56)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.row)
                                .accessibilityAddTraits(picked.contains(f.id) ? .isSelected : [])
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            }
            .background(Theme.ground)
            .navigationTitle("Edit with friends")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } }
                if !store.friends.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button(saving ? "Saving…" : "Save") {
                            taps += 1
                            Task {
                                saving = true
                                let ok = await store.setEditors(listID, Array(picked))
                                saving = false
                                if ok { dismiss() }
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(saving || picked == Set((list?.collaborators ?? []).map(\.id)))
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: taps)
        }
        .presentationBackground(Theme.ground)
        .onAppear { picked = Set((list?.collaborators ?? []).map(\.id)) }
    }
}
