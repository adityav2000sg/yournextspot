import SwiftUI
import PhotosUI

// MARK: - What you can add on the finished card
//
// After a verdict saved a visit by itself, the finished card carries the rest: who came, what you had, what you paid and
// photos. Each goes onto the visit as you add it, and none of it has to be done. Friends hear about it when you close the
// card, so a wrong face can come off first.

extension Store {
    /// A visit as it is now, changed a little. Undo of the log it came from still takes the whole visit back.
    func amend(_ id: String, _ change: (inout Visit) -> Void) {
        guard let base = visits.first(where: { $0.id == id }) else { return }
        var v = base
        change(&v)
        _ = log(v, rankPosition: nil, from: base)
    }

    /// Everyone you go out with, the ones you see most first.
    var friendsByVisits: [Friend] {
        var times: [String: Int] = [:]
        for v in visits { for id in Set(v.withIds) { times[id, default: 0] += 1 } }
        return friends.enumerated().sorted { (times[$0.element.id] ?? 0, -$0.offset) > (times[$1.element.id] ?? 0, -$1.offset) }.map(\.element)
    }
}

/// The rows, in place of what a form would have filled in.
struct MomentExtras: View {
    let visitID: String
    let change: UUID
    /// Everyone who has been on it since it was logged: taken off again, they have to be said by name.
    @Binding var seen: (ids: Set<String>, names: Set<String>)
    /// The full card, for what doesn't fit here: splitting a bill, the vibe, a note, the ranking.
    /// True: to split the bill.
    var openFull: (Bool) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dynamicTypeSize) private var type
    @State private var choosing = false
    @State private var had = false
    /// As it was when the card came up, so faces don't jump about as you tap.
    @State private var order: [Friend] = []

    private var visit: Visit? { store.visits.first { $0.id == visitID } }

    var body: some View {
        if let v = visit {
            VStack(alignment: .leading, spacing: 0) {
                Hairline()
                who(v)
                Hairline()
                line(String(localized: "You had"), Outing.list(v.orderItems.map(\.label)).ifEmpty(v.answer("order") ?? "")) { had = true }
                    .accessibilityIdentifier("moment.had")
                Hairline()
                line(String(localized: "You paid"), Money.shown(v.answer("cost") ?? "", country: v.place.country)) { if split(v) { openFull(true) } else { had = true } }
                    .accessibilityIdentifier("moment.paid")
                Hairline()
                PhotoStrip(visitID: visitID, change: change)
                Hairline()
                Button { openFull(false) } label: {
                    HStack(spacing: 12) {
                        Text("Notes, vibe and ranking").fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").scaledFont(13, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
                    }
                    .font(.system(.body)).foregroundStyle(Ember.ink)
                    .padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.row)
            }
            .onAppear { if order.isEmpty { order = store.friendsByVisits } }
            .sheet(isPresented: $choosing) {
                WhoWasThereSheet(selected: Binding(get: { visit?.with ?? [] }, set: { set($0, visit?.withIds ?? []) }),
                                 friendIds: Binding(get: { visit?.withIds ?? [] }, set: { set(visit?.with ?? [], $0) }))
                    .environmentObject(store).chosenAppearance()
            }
            .sheet(isPresented: $had) { HadSheet(visitID: visitID, split: { had = false; Task { try? await Task.sleep(for: .milliseconds(450)); openFull(true) } }).environmentObject(store).chosenAppearance() }
        }
    }

    private func split(_ v: Visit) -> Bool { v.bill != nil || !(v.answer("costTable") ?? "").isEmpty }

    private func line(_ label: String, _ value: String, _ tap: @escaping () -> Void) -> some View {
        Button(action: tap) {
            let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 24))
            layout {
                Text(label).foregroundStyle(Ember.ink2).fixedSize()
                Group {
                    if value.isEmpty { Text("Add").fontWeight(.semibold).foregroundStyle(Ember.link) } else { Text(value).foregroundStyle(Ember.ink) }
                }
                .multilineTextAlignment(type.isAccessibilitySize ? .leading : .trailing).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: type.isAccessibilitySize ? .leading : .trailing)
            }
            .font(.system(.body)).padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.row)
    }

    // MARK: With

    @ViewBuilder private func who(_ v: Visit) -> some View {
        let guests = store.guestNames(v.with, tagged: v.withIds)
        if order.isEmpty, guests.isEmpty {
            line(String(localized: "With"), "") { choosing = true }.accessibilityIdentifier("moment.with")
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("With").font(.system(.body)).foregroundStyle(Ember.ink2)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(guests, id: \.self) { n in
                            face(Friend(id: "contact-" + n, name: n), beside: v.with, on: true) { set(v.with.filter { $0 != n }, v.withIds) }
                        }
                        ForEach(order) { f in
                            let on = v.withIds.contains(f.id)
                            face(f, beside: order.map(\.name), on: on) {
                                if on { set(v.with.filter { store.friend(named: $0)?.id != f.id && $0 != f.name }, v.withIds.filter { $0 != f.id }) }
                                else { set(v.with + [f.name], v.withIds + [f.id]) }
                            }
                        }
                        Button { choosing = true } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "plus").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink)
                                    .frame(width: 44, height: 44).quiet(Circle())
                                Text("Add").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                            }
                            .frame(minWidth: 52)
                        }
                        .buttonStyle(.pressable).accessibilityLabel("Add someone who came")
                    }
                    .padding(.vertical, 4)
                }
                .scrollClipDisabled()
                if !v.withIds.isEmpty {
                    // The same words as on the full form. It goes when you tap Done.
                    let told = store.friends.filter { v.withIds.contains($0.id) }.map { FirstName.of($0.name, beside: v.with) }
                    Text(told.count == 1 && v.withIds.count == 1 ? "\(told[0]) will get a notification to add their own rating."
                         : told.count == v.withIds.count && told.count < 4 ? "\(Outing.list(told)) will each get a notification to add their own rating."
                         : "They'll each get a notification to add their own rating.").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                        .fixedSize(horizontal: false, vertical: true).transition(.opacity)
                }
            }
            .padding(.vertical, 12)
        }
    }

    private func face(_ f: Friend, beside: [String], on: Bool, _ tap: @escaping () -> Void) -> some View {
        Button { withAnimation(Weight.settle, tap) } label: {
            VStack(spacing: 4) {
                Avatar(friend: f, size: 44).pickedFace(on)
                    .overlay(Circle().strokeBorder(on ? Ember.ember : .clear, lineWidth: 3).padding(-4))
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: "checkmark").scaledFont(10, .bold, cap: 1.35).foregroundStyle(.white)
                                .frame(width: 18, height: 18).background(Ember.ember, in: Circle())
                                .overlay(Circle().strokeBorder(Ember.paper, lineWidth: 2)).offset(x: 4, y: 4).transition(.opacity)
                        }
                    }
                Text(FirstName.of(f.name, beside: beside)).font(.system(.footnote)).foregroundStyle(on ? Ember.ink : Ember.ink2).fixedSize()
            }
            .frame(minWidth: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(f.name).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func set(_ names: [String], _ ids: [String]) {
        // A name that's a friend's is that friend, and a friend is on it by name as well.
        var names = names, ids = ids
        for n in names { if let f = store.friend(named: n), !ids.contains(f.id) { ids.append(f.id) } }
        // Taken out of the names (the sheet does one, then the other): off by id too.
        ids = ids.filter { id in
            guard let f = store.friends.first(where: { $0.id == id }) else { return true }
            return names.contains { $0 == f.name || store.friend(named: $0)?.id == f.id }
        }
        names = names.reduce(into: []) { out, n in if !out.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { out.append(n) } }
        guard let v = visit, v.with != names || v.withIds != ids else { return }
        seen.ids.formUnion(v.withIds + ids); seen.names.formUnion(v.with + names)
        let shared = v.outingId != nil || store.sharedPartWaiting(visitID)
        store.amend(visitID) { v in
            v.with = names; v.withIds = ids
            guard shared else { return }
            let off = seen.ids.subtracting(ids), gone = seen.names.subtracting(names)
            v.takenOff = off.isEmpty ? nil : Array(off)
            v.namesOff = gone.isEmpty ? nil : Array(gone)
        }
    }
}

// MARK: - Photos

/// Your latest photos in a row, in Apple's own picker: Chili is handed the ones you tap and never sees the others, so
/// nothing asks for your library.
struct PhotoStrip: View {
    /// Lives as long as a photo is still coming in: closing the card with Done doesn't lose it.
    @MainActor final class Picks: ObservableObject {
        @Published var picks: [PhotosPickerItem] = []
        @Published var files: [PhotosPickerItem: String] = [:]
        @Published var loading: Set<PhotosPickerItem> = []
        @Published var failed = false
    }
    let visitID: String
    let change: UUID
    @EnvironmentObject var store: Store
    @StateObject private var mine = Picks()
    @State private var settled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text("Photos").font(.system(.body)).foregroundStyle(Ember.ink2)
                Spacer(minLength: 0)
                if !mine.loading.isEmpty { ProgressView().accessibilityLabel("Loading") }
                else if !mine.files.isEmpty { Text("\(mine.files.count) added").font(.system(.subheadline)).foregroundStyle(Ember.ink2).contentTransition(.numericText()) }
            }
            // At the largest text settings Apple's row is one photo, zoomed until it's a blur: a button to the whole library instead.
            if UIApplication.shared.preferredContentSizeCategory.isAccessibilityCategory {
                PhotosPicker(selection: $mine.picks, maxSelectionCount: 10, selectionBehavior: .ordered, matching: .images, photoLibrary: .shared()) {
                    Text("Add").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.link)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
                }
                .accessibilityLabel("Photos").accessibilityIdentifier("moment.photos")
            } else {
            PhotosPicker(selection: $mine.picks, maxSelectionCount: 10, selectionBehavior: .continuous, matching: .images, preferredItemEncoding: .automatic, photoLibrary: .shared()) {
                Text("Photos")
            }
            .photosPickerStyle(.compact)
            .photosPickerDisabledCapabilities([.selectionActions, .collectionNavigation, .stagingArea])
            .photosPickerAccessoryVisibility(.hidden, edges: .all)
            .frame(height: 88)
            // Apple's row opens as a white box with a spinner. The card's own colour stays over it for its first moments.
            .overlay { Ember.plateBack.opacity(settled ? 0 : 1).allowsHitTesting(false) }
            .task { try? await Task.sleep(for: .seconds(1.5)); withAnimation(Weight.settle) { settled = true } }
            .clipShape(Corner.shape(Corner.small))
            .dynamicTypeSize(.large)
            .accessibilityIdentifier("moment.photos")
            }
            if mine.failed {
                Text("That photo couldn't be added. Try another.").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true).transition(.opacity)
            }
        }
        .padding(.vertical, 12)
        .onChange(of: mine.picks) { was, now in
            for i in now where !was.contains(i) { bring(i) }
            for i in was where !now.contains(i) { drop(i) }
        }
    }

    private func bring(_ item: PhotosPickerItem) {
        let mine = mine, store = store
        withAnimation(Weight.fade) { mine.failed = false; _ = mine.loading.insert(item) }
        Task {
            let more = LateMedia.keepGoing(); defer { more() }
            await LateMedia.slowly()
            let img = await PhotoLoad.image(item)
            let file = await Task.detached(priority: .userInitiated) { img.flatMap(Photos.save) }.value
            withAnimation(Weight.settle) {
                mine.loading.remove(item)
                guard let file else { mine.failed = true; return }
                // Tapped off again while it was coming in.
                guard mine.picks.contains(item) else { Photos.delete([file]); return }
                mine.files[item] = file
                store.addLate(photos: [file], clips: [], to: visitID, change: change)
            }
        }
    }

    private func drop(_ item: PhotosPickerItem) {
        guard let file = mine.files.removeValue(forKey: item) else { return }
        withAnimation(Weight.settle) { store.amend(visitID) { $0.photoFiles.removeAll { $0 == file } } }
        PhotoSync.shared.leave([file])
    }
}

// MARK: - What you had, and what it cost

struct HadSheet: View {
    let visitID: String
    /// The table's bill has more to it: that's on the full card.
    let split: () -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var dishes: [OrderItem] = []
    @State private var cost = ""
    @State private var loaded = false
    @Environment(\.scenePhase) private var phase

    private var visit: Visit? { store.visits.first { $0.id == visitID } }
    /// What you had here before and haven't put on this one.
    private var before: [HadDish] {
        guard let v = visit else { return [] }
        let on = Set(dishes.map { MenuReading.key($0.name) })
        return HadDish.of(store.visits(at: v.place).filter { $0.id != visitID }).filter { !on.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let v = visit {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("What did you have?").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                            PickFromMenu(place: v.place, dishes: $dishes) { sum, code in cost = Money.precise(Currency.symbol(code), sum) }
                            DishListEditor(items: $dishes, placeholder: String(localized: "Add a dish"), tint: Ember.ember)
                            if !before.isEmpty {
                                Text("What you've had here").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                FlowLayout(spacing: 8) {
                                    ForEach(before.prefix(6)) { d in
                                        Button { withAnimation(Weight.settle) { dishes.append(OrderItem(name: d.name)) } } label: { TagChip(text: d.name) }
                                            .buttonStyle(.pressable)
                                    }
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 12) {
                            Text("What did it cost?").typo(.section).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                            CostField(text: $cost, country: v.place.country, tint: v.place.experience.color)
                            Button("Split the bill") { finish(split) }.buttonStyle(.textLink).frame(minHeight: 44)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 32)
                    .readableColumn()
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .navigationTitle(visit?.place.name ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { finish { dismiss() } }.fontWeight(.semibold)
                }
            }
        }
        .presentationBackground(Theme.ground)
        .onAppear {
            guard !loaded, let v = visit else { return }
            loaded = true
            dishes = v.orderItems; cost = v.answer("cost") ?? ""
        }
        // Pulled down instead of Done: what you put in still counts.
        .onDisappear { keep() }
        .onChange(of: phase) { _, p in if p == .background { keep() } }
    }

    /// A dish still in its field counts: ending the typing hands it over, and that takes a moment.
    private func finish(_ then: @escaping () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task { try? await Task.sleep(for: .milliseconds(80)); keep(); then() }
    }

    private func keep() {
        guard loaded, let v = visit else { return }
        guard OrderItem.encode(dishes) != OrderItem.encode(v.orderItems) || cost != (v.answer("cost") ?? "") else { return }
        store.amend(visitID) { v in
            v.answers["dishes"] = OrderItem.encode(dishes)
            v.answers["order"] = dishes.isEmpty ? nil : OrderItem.text(dishes)
            // The table's bill opens the full card instead, so what's here is only ever yours.
            v.answers["cost"] = cost.isEmpty ? nil : cost
        }
    }
}
