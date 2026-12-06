import SwiftUI

/// Save a spot to one or more of your lists, or start a new one.
struct SaveToListSheet: View {
    let place: Place
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var newEmoji = "✨"
    @FocusState private var naming: Bool
    private let emojis = ["✨", "🔥", "🍝", "🍣", "🍸", "☕️", "🎂", "🌶️"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ListRow(emoji: "📌", name: "Hit list", count: store.wantToGo.count, on: store.wantToGo.contains(place)) {
                        withAnimation(.snappy) { store.setHitList(place, on: !store.wantToGo.contains(place)) }
                    }
                    ForEach(store.lists) { l in
                        ListRow(emoji: l.emoji, name: l.name, count: l.placeIDs.count, on: l.placeIDs.contains(place.id)) {
                            withAnimation(.snappy) { store.toggle(place, in: l) }
                        }
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text(newEmoji).font(.system(size: 24))
                                .frame(width: 48, height: 48)
                                .background(Theme.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            TextField("New list: Birthday dinners, Spicy…", text: $newName)
                                .font(Typo.body).focused($naming).submitLabel(.done)
                                .onSubmit(create)
                        }
                        if naming || !newName.isEmpty {
                            HStack(spacing: 8) {
                                ForEach(emojis, id: \.self) { e in
                                    Button { newEmoji = e } label: {
                                        Text(e).font(.system(size: 22)).frame(width: 36, height: 36)
                                            .background(e == newEmoji ? Theme.primary.opacity(0.15) : .clear, in: Circle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(16)
            }
            .background(Theme.ground)
            .navigationTitle("Save \(place.name) to…")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { create(); dismiss() } } }
        }
    }

    private func create() {
        let name = newName.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        withAnimation(.snappy) { store.addList(name, emoji: newEmoji, with: place) }
        newName = ""
    }
}

struct ListRow: View {
    let emoji: String
    let name: String
    let count: Int
    let on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(emoji).font(.system(size: 24))
                    .frame(width: 48, height: 48)
                    .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(Typo.headline)
                    Text("\(count) spots").font(Typo.secondary).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 24)).foregroundStyle(on ? Theme.primary : Color.secondary.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .padding(12)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

/// A list on Home: a little mosaic of its spots plus the name.
struct ListCard: View {
    let list: SpotList
    @EnvironmentObject var store: Store
    var body: some View {
        let places = Array(list.places.prefix(4))
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 3), GridItem(.flexible())], spacing: 3) {
                    ForEach(0..<4, id: \.self) { i in
                        if !places.isEmpty {
                            Color.clear.frame(height: 52)
                                .overlay(PlaceThumb(place: places[i % places.count], size: CGSize(width: 150, height: 104), corner: 0))
                                .clipped()
                        } else {
                            Rectangle().fill(Theme.fill).frame(height: 52)
                        }
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                Text(list.emoji).font(.system(size: 18))
                    .frame(width: 32, height: 32)
                    .background(Theme.card, in: Circle())
                    .padding(6)
            }
            Text(list.name).font(Typo.headline).lineLimit(1)
            Text("\(list.placeIDs.count) spots").font(Typo.secondary).foregroundStyle(.secondary)
        }
        .frame(width: 150, alignment: .leading)
    }
}

/// One of your lists, full size.
struct ListDetailView: View {
    let listID: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    var body: some View {
        let list = store.lists.first { $0.id == listID }
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if let list {
                    if list.places.isEmpty {
                        Text("Nothing here yet. Tap the bookmark on any spot to add it.")
                            .font(Typo.body).foregroundStyle(.secondary).padding(.vertical, 40)
                    }
                    ForEach(list.places) { p in
                        NavigationLink(value: Route.place(p)) {
                            ResultRow(experience: p.experience, title: p.name, subtitle: p.subtitle, badge: store.visited(p) ? "Been" : nil)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Remove from \(list.name)", systemImage: "minus.circle") { store.toggle(p, in: list) }
                        }
                    }
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                }
            }
            .padding(16)
        }
        .background(Theme.ground)
        .navigationTitle(list.map { "\($0.emoji) \($0.name)" } ?? "List")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Delete list", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } label: { Image(systemName: "ellipsis.circle") }
            }
        }
        .confirmationDialog("Delete this list? The spots stay in your history.", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete list", role: .destructive) { if let list { store.deleteList(list); dismiss() } }
        }
    }
}
