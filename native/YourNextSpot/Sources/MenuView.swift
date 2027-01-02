import SwiftUI
import PhotosUI
import VisionKit

// MARK: - A spot's menu on screen
//
// Names and prices, how old they are in a sentence, and what you and your friends had marked on them. When it can't be read
// cleanly, the restaurant's own page opens instead. With none at all, your own photo of the menu does the job.

extension PlaceMenu {
    /// The currency its prices are in: what it says, or what's paid where it is.
    func code(in country: String) -> String { currency ?? Currency.code(forCountry: country) ?? "" }

    private static func day(_ d: Date) -> String {
        Calendar.current.isDate(d, equalTo: .now, toGranularity: .year) ? d.formatted(.dateTime.day().month(.wide)) : d.formatted(.dateTime.day().month(.wide).year())
    }
    /// Older than six months: prices move, so it says so.
    private var stale: Bool { (changed ?? (form == .photo ? checked : .now)) < Date.now.addingTimeInterval(-182 * 86_400) }

    /// How far to trust it, in one sentence: where it's from and how old it is.
    var trust: String {
        let today = Calendar.current.isDateInToday(checked), read = Self.day(checked)
        if form == .photo {
            guard let changed else {
                return stale ? String(localized: "From a photo you added on \(read). Prices may have changed.") : String(localized: "From a photo you added on \(read).")
            }
            let day = Self.day(changed)
            return stale ? String(localized: "From your photo on \(day). Prices may have changed.") : String(localized: "From your photo on \(day).")
        }
        if asks { return String(localized: "They have more than one menu. Pick the one for this place.") }
        guard readable else {
            return form == .page ? String(localized: "Their menu is on their website.") : String(localized: "Their menu is a file on their website.")
        }
        if let changed {
            if stale { return String(localized: "Their menu is from \(changed.formatted(.dateTime.month(.wide).year())). Prices may have changed.") }
            return today ? String(localized: "On their website today, last changed \(Self.day(changed)).") : String(localized: "On their website on \(read), last changed \(Self.day(changed)).")
        }
        return today ? String(localized: "On their website today. They don't say when it last changed.") : String(localized: "On their website on \(read). They don't say when it last changed.")
    }
}

extension MenuDish {
    /// "45", "12.50", or "from 12" when it comes in sizes. The currency is said once, above.
    func shown(_ code: String) -> String {
        guard let price else { return "" }
        let n = price.formatted(.number.precision(.fractionLength(price == price.rounded() ? 0 : max(2, Currency.digits(code: code)))))
        return more == true ? String(localized: "from \(n)") : n
    }

    /// The same with its currency, where the price stands away from the menu. A menu that doesn't say which gets the bare number.
    func priced(_ m: PlaceMenu, in country: String) -> String {
        guard let price, let c = m.currency else { return shown(m.code(in: country)) }
        let n = Money.paid(Currency.symbols[c] ?? c, price)
        return more == true ? String(localized: "from \(n)") : n
    }
}

extension MenuIndex {
    /// The last one made: the page, the sheet and the picker all ask about the same menu.
    @MainActor private static var last: (menu: PlaceMenu, index: MenuIndex)?
    @MainActor static func of(_ m: PlaceMenu) -> MenuIndex {
        if let last, last.menu == m { return last.index }
        let i = MenuIndex(m.dishes)
        last = (m, i)
        return i
    }
}

/// A dish and its own place in a list of groups. The group is part of the id: a lazy list that
/// numbers each group's dishes from nought draws the second group blank.
struct MenuRow: Identifiable {
    let id: String
    let n: Int
    let dish: MenuDish
    static func of(_ g: MenuGroup, at group: Int) -> [MenuRow] {
        g.dishes.enumerated().map { MenuRow(id: "\(group)-\($0.offset)", n: $0.offset, dish: $0.element) }
    }
}

/// A dish: its name, a line about it, and the price in a column.
struct MenuDishRow: View {
    let name: String
    var note = ""
    var price = ""
    /// It opens every place you've had it, or the friend's visit it was on.
    var opens = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(.body)).foregroundStyle(Ember.ink)
                if !note.isEmpty { Text(note).font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
            }
            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !price.isEmpty { Text(price).font(.system(.body)).monospacedDigit().foregroundStyle(Ember.ink).fixedSize() }
            if opens { EmberChevron() }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What was had here

/// A dish friends had here, and who.
struct FriendDish: Identifiable {
    var name: String
    var who: [String]
    /// The first friend's visit it was on, to open.
    let visit: FriendVisit
    var id: String { MenuReading.key(name) }
    var line: String { who.count == 1 ? String(localized: "\(who[0]) had this") : String(localized: "\(Outing.list(who)) have had this") }
}

@MainActor
enum FriendDishes {
    private static var kept: [String: [String]] = [:]

    /// What your friends ordered on their last visits here, most ordered first, from the ones who'd eat here again: a friend
    /// who found it meh isn't recommending anything. Asked for once each while Chili is open.
    static func at(_ place: Place, visits: [FriendVisit]) async -> [FriendDish] {
        var out: [FriendDish] = []
        for v in FriendVisit.latest(visits.filter { $0.place.id == place.id }).filter({ $0.rating.rawValue >= Rating.solid.rawValue }).prefix(4) {
            guard !Task.isCancelled else { return [] }
            if kept[v.id] == nil {
                if AppConfig.demo { kept[v.id] = FriendVisitView.demo(v).dishes?.map(\.name) ?? [] }
                else if let d = try? await API.call("GET", "/friends/\(v.friend.id)/visits/\(v.id)", as: FriendVisitDetail.self) { kept[v.id] = (d.visit.dishes ?? []).map(\.name) }
            }
            let who = FirstName.of(v.friend.name)
            for n in kept[v.id] ?? [] {
                if let i = out.firstIndex(where: { MenuReading.exact($0.name) == MenuReading.exact(n) }) { if !out[i].who.contains(who) { out[i].who.append(who) } } else { out.append(FriendDish(name: n, who: [who], visit: v)) }
            }
        }
        return out.enumerated().sorted { ($1.element.who.count, $0.offset) < ($0.element.who.count, $1.offset) }.map(\.element)
    }
    static func reset() { kept = [:] }
}

/// A dish you've had here.
struct HadDish: Identifiable, Hashable {
    var name: String
    /// How many of your visits it was on.
    var times: Int
    var star: Bool
    var id: String { MenuReading.key(name) }
    var line: String {
        switch (star, times > 1) {
        case (true, true): String(localized: "Your favourite. Had it \(times) times.")
        case (true, false): String(localized: "Your favourite")
        case (false, true): String(localized: "Had it \(times) times")
        case (false, false): ""
        }
    }

    /// Favourites first, then what you keep ordering, then the latest.
    static func of(_ history: [Visit]) -> [HadDish] {
        var out: [HadDish] = []
        for v in history {
            var seen = Set<String>()
            // "Negroni, Tiramisu" typed as one line is two dishes, as on their own pages (BestDish).
            for (n, star) in v.orderItems.flatMap({ item in BestDish.split(item.name).map { ($0, item.star) } }) {
                let k = MenuReading.key(n)
                guard !k.isEmpty else { continue }
                if let i = out.firstIndex(where: { $0.id == k }) {
                    if seen.insert(k).inserted { out[i].times += 1 }
                    out[i].star = out[i].star || star
                } else { seen.insert(k); out.append(HadDish(name: n, times: 1, star: star)) }
            }
        }
        return out.enumerated().sorted { a, b in
            if a.element.star != b.element.star { return a.element.star }
            if a.element.times != b.element.times { return a.element.times > b.element.times }
            return a.offset < b.offset
        }.map(\.element)
    }
}

// MARK: - The whole menu

struct MenuSheet: View {
    let place: Place
    var had: [HadDish] = []
    var friends: [FriendDish] = []
    @ObservedObject private var store = MenuStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var group: String?
    @State private var web: WebPage?
    @State private var choosing = false

    private var menu: PlaceMenu? { store.menu(place) }
    private var looking: Bool { store.states[place.id] == .looking }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Menu").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    if let menu, !looking {
                        about(menu)
                        if menu.asks { MenuBranches(place: place, menu: menu) }
                        if menu.readable { list(menu) }
                        foot(menu)
                    } else if looking {
                        Text("Reading their menu…").font(.system(.body)).foregroundStyle(Ember.ink2)
                        PlaceholderLines(lines: 6)
                    } else {
                        Text("We couldn't find one online.").font(.system(.body)).foregroundStyle(Ember.ink2)
                        MenuPhotoButton(place: place)
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 32)
                .frame(maxWidth: .infinity, alignment: .leading)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .groundBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { CloseButton { dismiss() } } }
            .appDestinations()
        }
        .plainPushes()
        .sheet(item: $web) { SafariView(url: $0.url).ignoresSafeArea() }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// Where it's from, how old it is, what the prices are in, and a way out when it's another branch's.
    @ViewBuilder private func about(_ m: PlaceMenu) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let t = m.title { Text(t).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink) }
            Text(m.trust).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
            // Said only when the menu says it.
            if m.readable, let c = m.currency { Text("Prices in \(c).").font(.system(.subheadline)).foregroundStyle(Ember.ink2) }
        }
        .fixedSize(horizontal: false, vertical: true)
        if !m.others.isEmpty, !m.asks {
            Button { choosing = true } label: { LinkLabel(title: String(localized: "Not this branch?")) }
                .buttonStyle(.textLink)
                .confirmationDialog("Which one are you looking at?", isPresented: $choosing, titleVisibility: .visible) {
                    ForEach(m.others, id: \.self) { o in Button(o.title) { group = nil; Task { await store.choose(o, for: place) } } }
                }
        }
    }

    @ViewBuilder private func list(_ m: PlaceMenu) -> some View {
        let index = MenuIndex.of(m), notes = self.notes(index), yours = self.yours(index), q = MenuReading.key(query)
        let code = m.code(in: place.country), titles = m.groups.map(\.title).filter { !$0.isEmpty }
        if m.dishes.count > 12 { MenuSearchField(text: $query, prompt: String(localized: "Find a dish")) }
        if titles.count > 1, query.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button { group = nil } label: { Chip(text: String(localized: "All"), selected: group == nil) }.buttonStyle(.pressable)
                    ForEach(Array(titles.enumerated()), id: \.offset) { _, t in
                        Button { group = t } label: { Chip(text: t, selected: group == t) }.buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, Theme.margin)
            }
            .padding(.horizontal, -Theme.margin)
        }
        let shown = m.groups.compactMap { g -> MenuGroup? in
            guard query.isEmpty ? group == nil || g.title == group : true else { return nil }
            let d = g.dishes.filter { index.matches($0, q) }
            return d.isEmpty ? nil : MenuGroup(title: g.title, dishes: d)
        }
        if shown.isEmpty { Text("Nothing on the menu by that name.").font(.system(.body)).foregroundStyle(Ember.ink2).padding(.vertical, 16) }
        // Lazy: a long menu opens as fast as a short one.
        LazyVStack(alignment: .leading, spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.offset) { i, g in
                if !g.title.isEmpty {
                    Text(g.title).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, i == 0 ? 8 : 32).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
                }
                ForEach(MenuRow.of(g, at: i)) { r in
                    let j = r.n, d = r.dish
                    if let mine = yours[d.name] {
                        NavigationLink(value: Route.dish(BestDish.key(mine))) { MenuDishRow(name: d.name, note: notes[d.name] ?? "", price: d.shown(code), opens: true) }
                            .buttonStyle(.row)
                    } else {
                        MenuDishRow(name: d.name, note: notes[d.name] ?? "", price: d.shown(code))
                    }
                    if j < g.dishes.count - 1 { Hairline() }
                }
            }
        }
    }

    /// The dishes on it you've had, by the menu's name for them.
    private func yours(_ index: MenuIndex) -> [String: String] {
        var out: [String: String] = [:]
        for h in had.reversed() { if let d = index.find(h.name) { out[d.name] = h.name } }
        return out
    }

    /// What to say under a dish, by its name: yours first, then theirs.
    private func notes(_ index: MenuIndex) -> [String: String] {
        var out: [String: String] = [:]
        for f in friends { if let d = index.find(f.name), out[d.name] == nil { out[d.name] = f.line } }
        for h in had.reversed() { if let d = index.find(h.name) { out[d.name] = h.line.isEmpty ? String(localized: "You've had it once") : h.line } }
        return out
    }

    @ViewBuilder private func foot(_ m: PlaceMenu) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if m.readable {
                Text("Chili reads names and prices only. For allergies, always ask them.").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let s = m.source { Button("Open it on their website") { web = WebPage(url: s) }.buttonStyle(.quiet) }
            MenuPhotoButton(place: place, title: m.form == .photo ? String(localized: "Photograph it again") : String(localized: "Photograph the menu"))
        }
        .padding(.top, 16)
    }
}

/// They have several, and only you know which one you mean.
struct MenuBranches: View {
    let place: Place
    let menu: PlaceMenu
    var body: some View {
        VStack(spacing: 12) {
            ForEach(menu.others, id: \.self) { o in Button(o.title) { Task { await MenuStore.shared.choose(o, for: place) } }.buttonStyle(.quiet) }
        }
    }
}

struct MenuSearchField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var on: Bool
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").scaledFont(17, .medium, cap: 1.35).foregroundStyle(Ember.ink2).accessibilityHidden(true)
            TextField(prompt, text: $text).font(.system(.body)).foregroundStyle(Ember.ink).focused($on).autocorrectionDisabled().submitLabel(.done)
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3).tapTarget() }
                    .buttonStyle(.plain).accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .quiet(Corner.shape(Corner.tile))
    }
}

// MARK: - Your own photo of it

/// "Photograph the menu": scanned flat or picked from Photos, read on the phone, and kept there for you alone.
struct MenuPhotoButton: View {
    let place: Place
    var title = String(localized: "Photograph the menu")
    @State private var choosing = false
    @State private var scanning = false
    @State private var showPhotos = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var reading = false
    @State private var failed = false
    @State private var viewing = false
    @ObservedObject private var store = MenuStore.shared

    var body: some View {
        let mine = store.photos(place)
        VStack(alignment: .leading, spacing: 8) {
            Button { if VNDocumentCameraViewController.isSupported { choosing = true } else { showPhotos = true } } label: {
                HStack(spacing: 8) {
                    if reading { ProgressView().tint(Ember.ink2) } else { Image(systemName: "camera").scaledFont(17, .semibold, cap: 1.35).accessibilityHidden(true) }
                    Text(reading ? String(localized: "Reading it…") : title)
                }
            }
            .buttonStyle(.quiet).disabled(reading)
            .confirmationDialog("Add the menu", isPresented: $choosing, titleVisibility: .visible) {
                Button("Scan it now") { scanning = true }
                Button("Choose from Photos") { showPhotos = true }
                Button("Cancel", role: .cancel) {}
            }
            Text(failed ? String(localized: "Your photo is kept, but the dishes couldn't be read. Flat, without flash and filling the frame works best.")
                        : String(localized: "Your phone reads the dishes, so logging is a tap. The photo stays on this phone."))
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            // Yours to see and to take away, whether or not it could be read.
            if !mine.isEmpty {
                Button("Your photo of the menu") { viewing = true }.buttonStyle(.quiet).padding(.top, 4)
                Button("Remove your photo", role: .destructive) { withAnimation(Weight.fade) { failed = false; store.removePhotos(place) } }
                    .font(.system(.body)).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .fullScreenCover(isPresented: $viewing) {
            MediaViewer(items: mine.map { MediaItem(id: $0.lastPathComponent, kind: .photo, url: $0) }, start: 0)
        }
        .fullScreenCover(isPresented: $scanning) {
            ReceiptCamera(most: MenuStore.mostPhotos) { imgs in scanning = false; read(imgs, taken: .now) }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $showPhotos, selection: $picked, maxSelectionCount: MenuStore.mostPhotos, selectionBehavior: .ordered, matching: .images)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            reading = true
            Task {
                var imgs: [UIImage] = [], days: [Date?] = []
                for i in items { if let d = try? await i.loadTransferable(type: Data.self), let img = UIImage(data: d) { imgs.append(img); days.append(Self.taken(d)) } }
                picked = []
                // As old as the oldest of them, and only when every one says.
                read(imgs, taken: days.contains { $0 == nil } ? nil : days.compactMap { $0 }.min())
            }
        }
    }

    /// The day the camera wrote on it.
    private static func taken(_ d: Data) -> Date? {
        guard let src = CGImageSourceCreateWithData(d as CFData, nil), let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let s = (p[kCGImagePropertyExifDictionary] as? [CFString: Any])?[kCGImagePropertyExifDateTimeOriginal] as? String, s.count >= 10 else { return nil }
        let day = MenuHTML.day(s.prefix(10).replacingOccurrences(of: ":", with: "-"))
        return day.flatMap { $0 <= .now.addingTimeInterval(86_400) ? $0 : nil }
    }

    private func read(_ imgs: [UIImage], taken: Date?) {
        guard !imgs.isEmpty else { reading = false; return }
        reading = true
        Task {
            let ok = await MenuStore.shared.read(photos: imgs, taken: taken, for: place)
            withAnimation(Weight.fade) { reading = false; failed = !ok }
        }
    }
}

// MARK: - Logging from it

/// On the log form, above what you had: only when there's a menu to pick from.
struct PickFromMenu: View {
    let place: Place
    @Binding var dishes: [OrderItem]
    /// Puts what was picked into "What did it cost?": the sum, and its currency's code.
    var bill: (Double, String) -> Void
    @ObservedObject private var store = MenuStore.shared
    @State private var open = false
    var body: some View {
        if let m = store.menu(place), m.readable {
            Button("Pick from the menu") { open = true }
                .buttonStyle(.quiet)
                .sheet(isPresented: $open) { MenuPicker(place: place, menu: m, dishes: $dishes, bill: bill) }
        }
    }
}

struct MenuPicker: View {
    let place: Place
    let menu: PlaceMenu
    @Binding var dishes: [OrderItem]
    var bill: (Double, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var had: [OrderItem] = []
    /// What was on the form when this opened.
    @State private var was: [OrderItem] = []
    @State private var query = ""
    @State private var useBill = false
    @State private var loaded = false
    @State private var leaving = false

    private var code: String { menu.code(in: place.country) }
    private var typed: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private func onMenu(_ i: OrderItem) -> MenuDish? { MenuIndex.of(menu).find(i.name) }
    /// Typed and not added yet: a dish the menu doesn't have, or one of its own by its whole name. Part of a name is a search.
    private var pending: String? {
        guard !typed.isEmpty else { return nil }
        if let d = MenuIndex.of(menu).find(typed) { return had.contains { onMenu($0) == d } ? nil : d.name }
        return left.isEmpty && !had.contains { MenuReading.key($0.name) == MenuReading.key(typed) } ? typed : nil
    }
    private var changed: Bool { loaded && (OrderItem.encode(had) != OrderItem.encode(was) || pending != nil) }
    /// The bill, only when every dish has one price on the menu: a sum with a guess in it isn't a bill.
    private var sum: Double? {
        let prices = had.map { i in onMenu(i).flatMap { $0.more == true ? nil : $0.price }.map { $0 * Double(i.qty) } }
        return prices.isEmpty || prices.contains { $0 == nil } ? nil : prices.compactMap { $0 }.reduce(0, +)
    }

    var body: some View {
        let left = self.left, picked = Dictionary(had.compactMap { i in onMenu(i).map { ($0.name, i) } }, uniquingKeysWith: { a, _ in a })
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("What did you have?").typo(.title).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
                    MenuSearchField(text: $query, prompt: String(localized: "Find or type a dish"))
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if !had.isEmpty, typed.isEmpty {
                            heading(String(localized: "You had"), first: true)
                            ForEach(had) { i in row(i.name, onMenu(i), i) }
                        }
                        // Not on it, or called something else: what you typed still counts.
                        if !typed.isEmpty, !menu.dishes.contains(where: { MenuReading.key($0.name) == MenuReading.key(typed) }) {
                            Button { add(typed); query = "" } label: {
                                HStack(spacing: 16) {
                                    Text("Add \u{201C}\(typed)\u{201D}").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).multilineTextAlignment(.leading)
                                    Spacer(minLength: 0)
                                    plus
                                }
                                .padding(.vertical, 8).contentShape(Rectangle())
                            }
                            .buttonStyle(.row)
                        }
                        ForEach(Array(left.enumerated()), id: \.offset) { n, g in
                            heading(g.title.isEmpty ? String(localized: "On the menu") : g.title, first: n == 0 && (had.isEmpty || !typed.isEmpty))
                            ForEach(MenuRow.of(g, at: n)) { r in row(r.dish.name, r.dish, picked[r.dish.name]) }
                        }
                    }
                }
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 24)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.ground)
            .groundBar()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    CloseButton { if changed { leaving = true } else { dismiss() } }
                        .confirmationDialog("Leave without what you picked?", isPresented: $leaving, titleVisibility: .visible) {
                            Button("Keep what I picked") { finish() }
                            Button("Leave it", role: .destructive) { dismiss() }
                        }
                }
            }
            .safeAreaInset(edge: .bottom) { foot }
        }
        .tint(Ember.ink)
        // A swipe down can't lose what you picked either.
        .interactiveDismissDisabled(changed)
        .onAppear { if !loaded { had = dishes; was = dishes; loaded = true } }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The menu, without what's already in "You had" (unless you're searching for it).
    private var left: [MenuGroup] {
        let taken = typed.isEmpty ? Set(had.compactMap { onMenu($0)?.name }) : [], q = MenuReading.key(typed), index = MenuIndex.of(menu)
        return menu.groups.compactMap { g in
            let d = g.dishes.filter { !taken.contains($0.name) && index.matches($0, q) }
            return d.isEmpty ? nil : MenuGroup(title: g.title, dishes: d)
        }
    }

    private func heading(_ t: String, first: Bool) -> some View {
        Text(t).typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
            .padding(.top, first ? 8 : 24).padding(.bottom, 4).accessibilityAddTraits(.isHeader)
    }
    private var plus: some View {
        Image(systemName: "plus").scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 44, height: 44).quiet(Circle())
    }

    private func row(_ name: String, _ d: MenuDish?, _ item: OrderItem?) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(.body)).foregroundStyle(Ember.ink)
                if let p = d?.shown(code), !p.isEmpty { Text(p).font(.system(.subheadline)).monospacedDigit().foregroundStyle(Ember.ink2) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let item {
                HStack(spacing: 0) {
                    Button { less(item) } label: { Image(systemName: "minus").scaledFont(15, .semibold, cap: 1.35).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel(item.qty > 1 ? "One less" : "Remove \(name)")
                    Text("\(item.qty)").font(.system(.body, weight: .semibold)).monospacedDigit().frame(minWidth: 20).contentTransition(.numericText())
                    Button { add(name) } label: { Image(systemName: "plus").scaledFont(15, .semibold, cap: 1.35).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("One more")
                }
                .buttonStyle(.plain).foregroundStyle(Ember.ink).quiet(Capsule())
                .sensoryFeedback(.selection, trigger: item.qty)
            } else {
                Button { add(name) } label: { plus }.buttonStyle(.pressable).accessibilityLabel("Add \(name)")
            }
        }
        .padding(.vertical, 8)
    }

    private func add(_ name: String) {
        withAnimation(Weight.fade) {
            let at = had.firstIndex { MenuReading.key($0.name) == MenuReading.key(name) } ?? menu.dishes.first { $0.name == name }.flatMap { d in had.firstIndex { onMenu($0) == d } }
            if let at { had[at].qty = min(20, had[at].qty + 1) } else { had.append(OrderItem(name: name)) }
        }
    }
    private func less(_ item: OrderItem) {
        guard let i = had.firstIndex(where: { $0.id == item.id }) else { return }
        withAnimation(Weight.fade) { if had[i].qty > 1 { had[i].qty -= 1 } else { had.remove(at: i) } }
    }

    private func finish() {
        if let pending { add(pending) }
        // A dish half typed on the form lands there as this opens over it: it stays.
        dishes = had + dishes.filter { d in !was.contains { $0.id == d.id } && !had.contains { MenuReading.key($0.name) == MenuReading.key(d.name) } }
        if useBill, let sum { bill(sum, code) }
        dismiss()
    }

    private var foot: some View {
        VStack(spacing: 12) {
            if let sum, sum > 0 {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(Money.precise(Currency.symbol(code), sum)) on the menu").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                        Text("Before any tax or service").font(Typo.secondary).foregroundStyle(Ember.ink2)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { useBill.toggle() } label: { Chip(text: String(localized: "Use as the bill"), selected: useBill) }.buttonStyle(.pressable)
                }
            }
            PrimaryButton(title: String(localized: "Done")) {
                finish()
            }
            .accessibilityIdentifier("picked")
        }
        .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 8)
        .readableColumn()
        .bottomGround()
    }
}
