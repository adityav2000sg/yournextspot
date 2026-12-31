import SwiftUI

// MARK: - A visit's own page
// A place, a visit, a person, a dish and a table each have one page, and wherever Chili names one, tapping it opens that page.
// (A visit used to open the place, and then waited further down it as a sheet. Boss, 31 December 2026.)

/// One of your visits, opened from anywhere by its id: always the visit as it is now, and gone when it's deleted.
struct VisitPage: View {
    let id: String
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var editing: Visit?
    @State private var sharing: ShareCardContent?
    /// It was here while this page was open, so when it goes, it was deleted from its form (or on your other phone).
    @State private var seen = false
    @State private var leaving = false
    /// Nothing is open over it. Gone while another page is on top, it closes when you come back to it, not under you.
    @State private var front = false
    private var here: Bool { store.visits.contains { $0.id == id } }

    var body: some View {
        Group {
            if let v = store.visits.first(where: { $0.id == id }) {
                VisitDetailView(visit: v, onEdit: { editing = v },
                                onShare: { sharing = ShareCardContent.make(place: v.place, visit: v, store: store) },
                                onDelete: {
                                    leaving = true
                                    dismiss()
                                    // Once the page has slid away, so it isn't seen empty.
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
                                        withAnimation { store.undoable(String(localized: "Deleted your visit to \(v.place.name)")) { store.deleteVisit(v) } }
                                    }
                                })
            } else if seen {
                Theme.ground.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 20) {
                    Text("This visit isn't here any more.").font(.system(.body)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center)
                    Button("Back") { dismiss() }.buttonStyle(QuietButtonStyle(height: 52))
                }
                .padding(.horizontal, Theme.margin)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.ground)
            }
        }
        .onAppear { front = true; if here { seen = true } else { leave() } }
        .onDisappear { front = false }
        .onChange(of: here) { _, now in if now { seen = true } else { leave() } }
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .background(SwipeBack())
        .sheet(item: $editing) { v in LogVisitView(place: v.place, editing: v) }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
        // The app's own cap (YourNextSpotApp) doesn't reach a page opened over it, from search or Explore.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Once the form has slid away: a page can't close under a sheet.
    private func leave() {
        guard seen, !leaving else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            guard !here, !leaving, front else { return }
            leaving = true; dismiss()
        }
    }
}

/// One dish of yours, by its key: every place you had it.
struct DishPage: View {
    let key: String
    var kind: Experience? = nil
    @EnvironmentObject private var store: Store
    @State private var dish: BestDish?
    @State private var looked = false
    var body: some View {
        VStack(spacing: 0) {
            if let dish { BestDishPlacesView(dish: dish) } else if looked {
                Text("None of your visits have this dish any more.").font(.system(.body)).foregroundStyle(Ember.ink2).multilineTextAlignment(.center).padding(.horizontal, Theme.margin)
            } else { Theme.ground }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
        .task(id: store.visits.count) { dish = BestDish.make(store.visits.filter { kind == nil || $0.place.experience == kind }, store: store).first { $0.id == key }; looked = true }
    }
}

/// Who came along, on a visit that isn't shared: a friend opens their page, any other name opens the times you went out together.
struct WentWith: View {
    let visit: Visit
    @EnvironmentObject private var store: Store
    var body: some View {
        let people = store.company(visit)
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Went with").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                VStack(spacing: 0) {
                    ForEach(Array(people.enumerated()), id: \.element.key) { i, p in
                        if i > 0 { Hairline() }
                        let friend = store.friends.first { "u:" + $0.id == p.key }
                        let n = store.visits.count { v in store.company(v).contains { $0.key == p.key } }
                        NavigationLink(value: friend.map(Route.friend) ?? Route.visitsWith(p.name, nil)) {
                            LinkRow(title: p.name, line: n > 1 ? String(localized: "\(n) outings together") : "") {
                                Avatar(friend: friend ?? Friend(id: "contact-" + p.name, name: p.name), size: 44)
                            }
                        }
                        .buttonStyle(.row)
                    }
                }
            }
        }
    }
}

/// On a place's page, under your last time there: the friends who came, each opening their page.
struct WhoCame: View {
    let visit: Visit
    @EnvironmentObject private var store: Store
    @ObservedObject private var outings = OutingStore.shared
    var body: some View {
        let faces = store.companyFaces(visit, on: visit.outingId.flatMap { outings.byId[$0] })
        let people = faces.compactMap { f in store.friends.first { $0.id == f.id } }
        if !people.isEmpty {
            FlowLayout(spacing: 8) {
                ForEach(people) { f in
                    NavigationLink(value: Route.friend(f)) {
                        HStack(spacing: 8) {
                            Avatar(friend: f, size: 32)
                            Text(FirstName.of(f.name)).font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink)
                            EmberChevron()
                        }
                        .padding(.leading, 8).padding(.trailing, 12).frame(minHeight: 44)
                        .quiet(Capsule())
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(f.name)
                }
            }
        }
    }
}

/// A picture, a name, a line under it and an arrow: a row that opens something.
struct LinkRow<Picture: View>: View {
    let title: String
    var line = ""
    @ViewBuilder var picture: Picture
    var body: some View {
        HStack(spacing: 12) {
            picture
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                if !line.isEmpty { Text(line).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            EmberChevron()
        }
        .padding(.vertical, 12).frame(minHeight: 60)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
