import SwiftUI
import CoreLocation

/// Save a spot to one or more of your lists, or start a new one.
struct SaveToListSheet: View {
    let place: Place
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var naming = false
    @State private var ask: ProAsk?

    var body: some View {
        NavigationStack {
            ScrollView {
                EmberRowGroup {
                    ListRow(icon: "bookmark.fill", name: String(localized: "Hit list"), count: store.wantToGo.count, progress: store.progress(Store.hitListKey), on: store.wantToGo.contains(place)) {
                        withAnimation(Weight.settle) {
                            let on = !store.wantToGo.contains(place)
                            store.undoable(on ? String(localized: "Added \(place.name) to your Hit list") : String(localized: "Took \(place.name) off your Hit list")) { store.setHitList(place, on: on) }
                        }
                    }
                    ForEach(store.lists) { l in
                        ListRow(icon: "folder.fill", name: l.name, count: l.placeIDs.count, progress: store.progress(l.id), on: l.placeIDs.contains(place.id)) {
                            withAnimation(Weight.settle) {
                                store.undoable(l.placeIDs.contains(place.id) ? String(localized: "Took \(place.name) off \(l.name)") : String(localized: "Added \(place.name) to \(l.name)")) { store.toggle(place, in: l) }
                            }
                        }
                    }
                    Button { if FreeRules.canMakeList(store.lists) { naming = true } else { ask = .list(String(localized: "Use a list I have")) } } label: {
                        HStack(spacing: 12) {
                            IconTile(icon: "plus", side: 40)
                            VStack(alignment: .leading, spacing: 4) {
                                Text("New list").font(Typo.headline).foregroundStyle(Ember.link).words()
                                Text("Name it, and \(place.name) goes straight in").font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(4)
                            }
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
            .navigationTitle("Save to a list")
            .toolbar { ToolbarItem(placement: .principal) { Text("Save to a list").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink).lineLimit(2).minimumScaleFactor(0.87).multilineTextAlignment(.center).accessibilityAddTraits(.isHeader) } }
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .proAsk($ask, then: { naming = true })
            .sheet(isPresented: $naming) {
                ListNameSheet(title: String(localized: "New list"), action: String(localized: "Create")) { name in
                    withAnimation(Weight.settle) { _ = store.undoable(String(localized: "Made \(name) with \(place.name) in it")) { store.newList(name, with: place) } }
                }
            }
        }
    }
}

/// Naming a list: a field, a few ideas to tap, and one button. Used for new lists and renames.
struct ListNameSheet: View {
    let title: String
    let action: String
    var initial = ""
    var onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    /// A second tap while the sheet closes would make the same list twice.
    @State private var finished = false
    @FocusState private var focused: Bool
    private let ideas = [String(localized: "Date night"), String(localized: "Laptop cafés"), String(localized: "Cheap and cheerful"), String(localized: "Out-of-towners"), String(localized: "Late night")]

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                TextField("Name your list", text: $name)
                    .typo(.section).focused($focused).submitLabel(.done).onSubmit(done)
                    .padding(16)
                    .quiet(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
                if initial.isEmpty {
                    Text("Or start with one of these").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    FlowLayout(spacing: 8) {
                        ForEach(ideas, id: \.self) { i in
                            Button { name = i } label: { TagChip(text: i, color: Theme.primary, selected: name == i) }
                                .buttonStyle(.pressable)
                        }
                    }
                }
                Spacer()
            }
            .padding(16)
            .background(Theme.ground)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action) { done() }.disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .onAppear { name = initial; focused = true }
        }
        .presentationDetents([.medium]).presentationBackground(Theme.ground)
        .presentationCornerRadius(28)
    }

    private func done() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !finished else { return }
        finished = true
        onDone(n)
        dismiss()
    }
}

struct ListRow: View {
    let icon: String
    let name: String
    let count: Int
    /// "4 of 12 done" in place of the count, once you've done any.
    var progress: ListProgress? = nil
    let on: Bool
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                IconTile(icon: icon, side: 40)
                VStack(alignment: .leading, spacing: 4) {
                    Text(name).font(Typo.headline)
                    Text(progress?.line ?? String(localized: "\(count) spots")).font(Typo.secondary).foregroundStyle(Ember.ink2)
                }
                .words()
                Spacer()
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .scaledFont(24, cap: 1.35).foregroundStyle(on ? Ember.yes : Ember.ring)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One of your lists, full size. The Hit list opens here too; it can't be renamed or deleted.
struct ListDetailView: View {
    let listID: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var confirmLeave = false
    /// Edit with friends. `-listEditors` opens it.
    @State private var editors = Launch.has("-listEditors")
    @State private var renaming = false
    @State private var adding = false
    /// Nothing of yours to add yet: find one.
    @State private var finding = false
    @State private var saving: Place?
    @State private var sharing: ShareCardContent?
    @State private var menuTaps = 0
    /// Select mode: tick spots, then move them to another list or take them off this one. `-selectList` starts in it.
    @State private var selecting = Launch.has("-selectList")
    @State private var picked: Set<String> = []
    @State private var moving = false
    /// Open now and Nearest first. "Where now?" on Home opens the Hit list with both on.
    @State private var openNow: Bool
    @State private var nearest: Bool
    @State private var here: CLLocationCoordinate2D?
    /// Bumped as hours land, so Open now re-reads them.
    @State private var hoursLoaded = 0
    @ObservedObject private var reasons = WantReasons.shared

    init(listID: String, whereNow: Bool = false) {
        self.listID = listID
        _openNow = State(initialValue: whereNow || Launch.has("-openNow"))
        _nearest = State(initialValue: whereNow || Launch.has("-openNow"))
    }

    private var isHitList: Bool { listID == Store.hitListKey }
    /// A list all in one city you know well enough to guide someone round: its Share offers the guide too.
    private var guideCity: String? {
        #if APPCLIP
        return nil
        #else
        let ps = store.places(inList: listID)
        guard let c = ps.first?.cityKey, ps.allSatisfy({ $0.cityKey == c }), GuideStore.cities().contains(c) else { return nil }
        return c
        #endif
    }

    /// The list as shown: open ones only when Open now is on, nearest first when that's on. A spot whose hours we don't have
    /// is never taken for shut: with Open now on it has a section of its own.
    private func shown(_ all: [Place], unknown: Bool = false) -> [Place] {
        _ = hoursLoaded
        var out = openNow ? all.filter { unknown ? WantNow.isUnknown($0) : WantNow.isOpen($0) } : all
        if nearest, let here { out.sort { WantNow.metres($0, from: here) < WantNow.metres($1, from: here) } }
        return out
    }

    private func toggle(_ id: String) {
        withAnimation(Weight.fade) { if picked.contains(id) { picked.remove(id) } else { picked.insert(id) } }
    }

    private func endSelecting() {
        withAnimation(Weight.fade) { selecting = false; picked = [] }
    }

    /// Ticked spots onto another list and off this one, as one change Undo takes back.
    private func move(to id: String, named target: String) {
        let chosen = store.places(inList: listID).filter { picked.contains($0.id) }
        guard !chosen.isEmpty else { return }
        withAnimation(Weight.settle) {
            store.undoable(String(localized: "Moved \(chosen.count) spots to \(target)")) {
                for p in chosen { store.set(p, inList: id, on: true); store.set(p, inList: listID, on: false) }
            }
        }
        endSelecting()
    }

    private func removePicked(from name: String) {
        let chosen = store.places(inList: listID).filter { picked.contains($0.id) }
        guard !chosen.isEmpty else { return }
        withAnimation(Weight.settle) {
            store.undoable(String(localized: "Took \(chosen.count) spots off \(name)")) { for p in chosen { store.set(p, inList: listID, on: false) } }
        }
        endSelecting()
    }

    private func remove(_ p: Place, from name: String) {
        withAnimation(Weight.settle) {
            store.undoable(String(localized: "Took \(p.name) off \(name)")) {
                // Ticked off the Hit list already: it's the tick that goes, your visits stay.
                if isHitList, !store.wantToGo.contains(p) { store.forgetTicked(p) } else { store.set(p, inList: listID, on: false) }
            }
        }
    }

    /// One spot: tap for its page, swipe or press for the rest. Done ones say your verdict and when.
    @ViewBuilder private func spotRow(_ p: Place, done: Visit?, name: String, last: Bool) -> some View {
        let row = ListSpotRow(place: p, been: store.visited(p), done: done,
                              reason: isHitList ? reasons.reason(p) : nil)
        if selecting {
            SelectableRow(on: picked.contains(p.id), toggle: { toggle(p.id) }) { row }
                .lineBelow(!last)
                .transition(.opacity)
        } else {
        ZoomLink(value: Route.place(p)) { row }
        .buttonStyle(.row)
        .lineBelow(!last)
        .swipeRow("list-\(p.id)", [
            .share { sharing = ShareCardContent.make(place: p, visit: store.visits(at: p).first, store: store) },
            .addToList { saving = p },
            .delete(String(localized: "Remove")) { remove(p, from: name) },
        ])
        .contextMenu {
            MenuItems {
                Button("Add to another list", systemImage: "folder.badge.plus") { saving = p }
                Button("Share", systemImage: "square.and.arrow.up") { sharing = ShareCardContent.make(place: p, visit: store.visits(at: p).first, store: store) }
                Button("Remove from \(name)", systemImage: "minus.circle", role: .destructive) { remove(p, from: name) }.tint(.red)
            }
        }
        }
    }

    var body: some View {
        let list = store.lists.first { $0.id == listID }
        let places = store.places(inList: listID)
        let progress = store.progress(listID)
        let name = isHitList ? String(localized: "Hit list") : (list?.name ?? String(localized: "List"))
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if isHitList || list != nil {
                    // A list you edit together: who with ("With Priya"), or whose it is.
                    if let list, let line = list.withLine(except: Session.shared.user?.id ?? (AppConfig.demo ? "demo" : nil)) {
                        let whose = !list.isEditor ? "" : " " + (list.owner.map { String(localized: "\(WantReasons.first($0.name))'s list.") } ?? String(localized: "Their list."))
                        Label("\(line)." + whose,
                              systemImage: "person.2.fill")
                            .font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.kicker)
                            .padding(.top, 4)
                    }
                    if progress.total == 0 {
                        VStack(alignment: .leading, spacing: 12) {
                            Poster(line: String(localized: "Nothing here yet."))
                            Text(isHitList ? "Spots you want to try land here." : "Fill it with spots you've been to or want to try.")
                                .font(.system(.body)).foregroundStyle(Ember.ink2)
                        }
                        .padding(.top, 24)
                    } else {
                        let todo = shown(progress.todo), done = shown(progress.done)
                        let unsure = openNow ? shown(progress.todo + (selecting && isHitList ? [] : progress.done), unknown: true) : []
                        let count = openNow ? String(localized: "\(todo.count + done.count) open now")
                            : progress.line ?? String(localized: "\(progress.total) spots")
                        WantNowBar(openNow: $openNow, nearest: $nearest)
                        Text(count).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                            .contentTransition(.numericText())
                        if !openNow, !progress.done.isEmpty {
                            ProgressView(value: Double(progress.done.count), total: Double(progress.total)).tint(Ember.ember)
                                .accessibilityHidden(true)   // the line above says it
                        }
                        if !openNow, progress.todo.isEmpty {
                            Text("Every spot ticked off.").typo(.group).foregroundStyle(Ember.ink)
                        }
                        if todo.isEmpty, done.isEmpty, unsure.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("Nothing open right now.").typo(.group).foregroundStyle(Ember.ink)
                                Text("Turn off Open now to see them all.")
                                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .transition(.opacity)
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(Array(todo.enumerated()), id: \.element.id) { i, p in
                                spotRow(p, done: nil, name: name, last: i == todo.count - 1)
                            }
                        }
                        // What you've done, under what's left. The Hit list's ticks aren't on it any more, so they can't be moved.
                        if !done.isEmpty, !(selecting && isHitList) {
                            EmberTitle(title: String(localized: "Been"), count: "\(done.count)").padding(.top, 16)
                                .accessibilityAddTraits(.isHeader)
                            LazyVStack(spacing: 0) {
                                ForEach(Array(done.enumerated()), id: \.element.id) { i, p in
                                    spotRow(p, done: store.latestVisit(p), name: name, last: i == done.count - 1)
                                }
                            }
                        }
                        if !unsure.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                EmberTitle(title: String(localized: "Opening hours unknown"), count: "\(unsure.count)").accessibilityAddTraits(.isHeader)
                                Text("They may be open. Check before you go.")
                                    .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.top, 16)
                            LazyVStack(spacing: 0) {
                                ForEach(Array(unsure.enumerated()), id: \.element.id) { i, p in
                                    spotRow(p, done: progress.done.contains(p) ? store.latestVisit(p) : nil, name: name, last: i == unsure.count - 1)
                                }
                            }
                        }
                    }
                    // Nothing of yours to pick from yet: straight to searching.
                    if !selecting { EmberButton(title: String(localized: "Add spots"), icon: "plus") { if store.visits.isEmpty, store.wantToGo.isEmpty { finding = true } else { adding = true } }.padding(.top, 8) }
                    #if !APPCLIP
                    // On your own: three to begin with, each with who vouches for it. Its page saves it here.
                    if isHitList, progress.total == 0, store.friends.isEmpty { FirstPicksShelf().padding(.horizontal, -Theme.margin).padding(.top, 24) }
                    #endif
                }
            }
            .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
            .readableColumn()
        }
        .background(Theme.ground)
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .groundBar()
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if selecting {
                SelectBar(count: picked.count, noun: ("spot", "spots"), onMove: { moving = true }, onDelete: { removePicked(from: name) })
                    .readableColumn()
            }
        }
        .sensoryFeedback(.selection, trigger: picked)
        .sensoryFeedback(.impact(weight: .light), trigger: selecting)
        // Pulled down: anything waiting goes up, and the server's copy of your lists comes back.
        .pullToRefresh { await store.refresh() }
        .sheet(isPresented: $moving) {
            ListPickerSheet(title: String(localized: "Move \(picked.count) spots to…"), excluding: listID) { id, target in move(to: id, named: target) }
        }
        .toolbar {
            if !places.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    if selecting {
                        Button("Done") { endSelecting() }.fontWeight(.semibold)
                    } else {
                        // The same mark as on Your spots.
                        Button { withAnimation(Weight.fade) { selecting = true } } label: { Image(systemName: "checkmark.circle").foregroundStyle(Ember.ink) }
                            .accessibilityLabel("Select")
                    }
                }
            }
            if !isHitList && !selecting {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        MenuItems {
                            if list?.isEditor == true {
                                // Someone else's list: you can add and take off spots, or step off it.
                                Button("Leave this list", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { confirmLeave = true }.tint(.red)
                            } else {
                            // A public page for the list: anyone with the link sees it, Chili users can save it all.
                            if let c = guideCity {
                                Menu("Share", systemImage: "square.and.arrow.up") {
                                    Button("This list", systemImage: "list.bullet") { menuTaps += 1; Task { await PublicList.share(listID, store: store) } }
                                    #if !APPCLIP
                                    Button("Your guide to \(c)", systemImage: "map") { menuTaps += 1; AppRouter.shared.makeGuide = GuideRef(id: c) }
                                    #endif
                                }
                            } else {
                            Button("Share this list", systemImage: "square.and.arrow.up") {
                                menuTaps += 1
                                Task { await PublicList.share(listID, store: store) }
                            }
                            }
                            // Friends who can add and take off spots with you.
                            Button("Edit with friends", systemImage: "person.2") { menuTaps += 1; editors = true }
                            Button("Rename", systemImage: "pencil") { renaming = true }
                            if list?.isShared == true {
                                Button("Stop sharing", systemImage: "eye.slash", role: .destructive) {
                                    menuTaps += 1
                                    Task { if await store.setShared(listID, on: false) { store.banner = String(localized: "The link doesn't open it any more.") } }
                                }
                                .tint(.red)
                            }
                            Button("Delete list", systemImage: "trash", role: .destructive) { confirmDelete = true }.tint(.red)
                            }
                        }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Ember.ink) }
                    .sensoryFeedback(.impact(weight: .light), trigger: menuTaps)
                    .accessibilityLabel("List options")
                    .confirmationDialog(list?.collaborators?.isEmpty == false ? "Delete this list? The people you edit it with lose it too."
                                                                               : "Delete this list? The spots stay in your history.",
                                        isPresented: $confirmDelete, titleVisibility: .visible) {
                        Button("Delete list", role: .destructive) { if let list { store.undoable(String(localized: "Deleted \(list.name)")) { store.deleteList(list) }; dismiss() } }
                    }
                    .confirmationDialog((list.map { String(localized: "Leave \($0.name)? It goes from your lists.") } ?? String(localized: "Leave this list? It goes from your lists."))
                                            + (list?.owner.map { " " + String(localized: "\(WantReasons.first($0.name)) keeps it.") } ?? ""),
                                        isPresented: $confirmLeave, titleVisibility: .visible) {
                        Button("Leave list", role: .destructive) { if let list { store.leaveList(list); store.banner = String(localized: "You've left \(list.name)."); dismiss() } }
                    }
                }
            }
        }
        .sheet(isPresented: $renaming) {
            ListNameSheet(title: String(localized: "Rename list"), action: String(localized: "Save"), initial: list?.name ?? "") { new in store.undoable(String(localized: "Renamed it \(new)")) { store.renameList(listID, to: new) } }
        }
        .sheet(isPresented: $adding) { AddSpotsSheet(listID: listID, name: name) }
        .fullScreenCover(isPresented: $finding) { SearchAddView().environmentObject(store).chosenAppearance() }
        .sheet(isPresented: $editors) { ListEditorsSheet(listID: listID) }
        // Nearest needs where you are, Open now needs hours: neither waits for the other. An answer to "may Chili see where
        // you are?" can take as long as you like.
        .task(id: nearest) { if nearest, here == nil { here = await Here.shared.coordinate() } }
        .task(id: openNow) { if openNow { await WantNow.loadHours(places, near: here ?? Here.shared.last) { hoursLoaded += 1 } } }
        .sheet(item: $saving) { p in
            SaveToListSheet(place: p).presentationDetents([.medium, .large]).presentationBackground(Theme.ground).presentationCornerRadius(28)
        }
        .fullScreenCover(item: $sharing) { c in ShareComposer(content: c) }
    }
}

/// A spot on a list page, straight on the page: its photo, its name, what and where it is, then what's useful
/// right now (open or not, from hours already on the phone; price; how far). Never a network call per row.
struct ListSpotRow: View {
    static let thumb: CGFloat = 56
    let place: Place
    var been = false
    /// Done: the visit to show, your verdict and the day, in place of what's useful for going.
    var done: Visit? = nil
    /// The clock where the spot is. No hours until it's known: the phone's own can be hours out.
    @State private var zone: TimeZone?
    /// Who it came from ("From Priya"), on the Hit list.
    var reason: String? = nil
    /// Fetched on first show so a row carries hours and a fact, not just a name.
    @State private var info: PlaceInfo?
    @ObservedObject private var closedPlaces = ClosedPlaces.shared
    private var gone: Bool { closedPlaces.isClosed(place) }

    var body: some View {
        HStack(spacing: 16) {
            PlaceThumb(place: place, size: CGSize(width: 120, height: 120), corner: 16)
                .frame(width: Self.thumb, height: Self.thumb)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(place.name).typo(.group).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                Text(what).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                if let reason {
                    Text(reason).font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker).lineLimit(1)
                }
                if let done { ticked(done) }
                if gone { ClosedForGoodLabel() } else if done == nil { facts }
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            EmberChevron()
        }
        // Closed for good: still there (you may want the memory), but dimmed.
        .opacity(gone ? 0.5 : 1)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task(id: place.id) {
            if let c = PlaceInfoStore.shared.cached(place) { info = c } else { info = await PlaceInfoStore.shared.info(for: place) }
            if info?.hours != nil { zone = await CityClock.known(place) }
        }
    }

    private var what: String {
        // As in Your spots: "Italian restaurant in Keong Saik".
        var p = place
        p.area = place.areaName ?? place.area
        return p.kindLine
    }

    /// "Open until 11 PM", from OpenStreetMap hours already cached; nil when there aren't any.
    private var hours: (open: Bool, state: String, detail: String?)? {
        guard let raw = (info ?? PlaceInfoStore.shared.cached(place))?.hours, let zone, let oh = OpeningHours(raw),
              let st = oh.status(in: zone) else { return nil }
        return (st.open, st.text, nil)
    }

    private var distance: String? {
        guard let me = Here.shared.last else { return nil }
        let m = CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: place.lat, longitude: place.lng))
        guard m < 200_000 else { return nil }
        return Measurement(value: m, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
    }

    /// A tick, your verdict and the day.
    private func ticked(_ v: Visit) -> some View {
        let thisYear = Calendar.current.isDate(v.visitDate, equalTo: .now, toGranularity: .year)
        let day = v.isUndated ? v.date : v.visitDate.formatted(thisYear ? .dateTime.day().month(.abbreviated) : .dateTime.day().month(.abbreviated).year())
        return Label { Text(verbatim: v.rating.word + ", " + day) } icon: { Image(systemName: "checkmark") }
            .labelStyle(TightLabel())
            .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker)
            .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 0)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([String(localized: "Been"), v.rating.word, day].joined(separator: ", "))
    }

    @ViewBuilder private var facts: some View {
        let h = hours
        let fact = h == nil ? (info ?? PlaceInfoStore.shared.cached(place))?.facts.first.map { loc($0.text) } : nil
        let rest = [h?.detail, place.price.isEmpty ? nil : place.price, distance, fact].compactMap { $0 }
        if been || h != nil || !rest.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if been {
                    Label("Been", systemImage: "checkmark").labelStyle(TightLabel())
                        .font(.system(.footnote, weight: .semibold)).foregroundStyle(Ember.kicker).fixedSize()
                    if h != nil || !rest.isEmpty { dot }
                }
                // One run of words, so a long one goes on to a second line instead of being cut.
                if let h {
                    (Text(h.state).font(.system(.footnote, weight: .semibold)).foregroundStyle(h.open ? Ember.ink : Ember.ink2)
                     + Text(verbatim: rest.map { " · " + $0 }.joined()).font(.system(.footnote)).foregroundStyle(Ember.ink2))
                } else if !rest.isEmpty {
                    Text(verbatim: rest.joined(separator: " · ")).font(.system(.footnote)).foregroundStyle(Ember.ink2)
                }
            }
            .multilineTextAlignment(.leading)
            .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .padding(.top, 0)
        }
    }

    private var dot: some View { Text("·").font(.system(.footnote)).foregroundStyle(Ember.ink2) }
}

/// Fill a list from your own spots and your hit list, with search.
struct AddSpotsSheet: View {
    let listID: String
    let name: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var searching = false

    var body: some View {
        let inList = Set(store.places(inList: listID).map(\.id))
        var seen = Set<String>()
        let pool = (store.wantToGo + store.places).filter { seen.insert($0.id).inserted }
        let shown = query.isEmpty ? pool : pool.filter { [$0.name, $0.area, $0.city].contains { $0.localizedCaseInsensitiveContains(query) } || SpotNames.sounds($0.name, like: query) }
        NavigationStack {
            List(shown) { p in
                let on = inList.contains(p.id)
                Button { withAnimation(Weight.settle) { store.undoable(on ? String(localized: "Took \(p.name) off") : String(localized: "Added \(p.name)")) { store.set(p, inList: listID, on: !on) } } } label: {
                    HStack(spacing: 12) {
                        PlaceThumb(place: p, size: CGSize(width: 88, height: 88), corner: 10).frame(width: 44, height: 44)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(p.name).font(Typo.headline).foregroundStyle(Theme.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                            Text(p.subtitle).font(Typo.secondary).foregroundStyle(Ember.ink2).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Image(systemName: on ? "checkmark.circle.fill" : "circle").scaledFont(22, cap: 1.35)
                            .foregroundStyle(on ? Ember.yes : Ember.ring)
                            .contentTransition(.symbolEffect(.replace))
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityAddTraits(on ? .isSelected : [])
                .listRowBackground(emberRow)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search your spots")
            .overlay {
                if pool.isEmpty {
                    VStack(spacing: 16) {
                        Text("Find somewhere you want to try and save it. It'll be here to add.").font(.system(.body)).foregroundStyle(Ember.ink2)
                            .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                        EmberButton(title: String(localized: "Search any spot"), wide: false) { searching = true }.accessibilityIdentifier("list.search")
                    }
                    .padding(.horizontal, 32)
                }
            }
            .fullScreenCover(isPresented: $searching) { SearchAddView().environmentObject(store).chosenAppearance() }
            .navigationTitle("Add to \(name)")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
        }
    }
}
