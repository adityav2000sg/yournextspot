import SwiftUI

// MARK: - Public lists (G2): share a list as a web page, and open someone's in Chili with "Save all to Chili"

struct SharedListRef: Identifiable { let id: String }   // the list's public token
struct WebRef: Identifiable { let id = UUID(); let url: URL }

enum PublicList {
    /// yournextspot://list/<token> or https://…/l/<token>.
    static func token(_ url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        let t: String? = url.scheme == "yournextspot" ? (url.host() == "list" ? parts.first : nil)
                                                      : (parts.first == "l" ? parts.dropFirst().first : nil)
        guard let t = t?.removingPercentEncoding, !t.isEmpty else { return nil }
        return String(t.prefix(40))
    }

    /// A shared list opened during onboarding: kept until you're in, then shown.
    static func wait(_ url: URL) {
        if let t = token(url) { UserDefaults.standard.set(t, forKey: "list.waiting") }
    }
    static func takeWaiting() -> String? {
        guard let t = UserDefaults.standard.string(forKey: "list.waiting") else { return nil }
        UserDefaults.standard.removeObject(forKey: "list.waiting")
        return t
    }

    /// https://…/h/<token>: someone's Hot Takes page.
    static func isHotTakes(_ url: URL) -> Bool {
        url.scheme != "yournextspot" && url.pathComponents.filter { $0 != "/" }.first == "h"
    }

    /// Turns the list's page on if it isn't yet, then opens the share sheet with its link (Messages and WhatsApp
    /// show the page's preview). Instagram gets the Chili logo and the link on the clipboard.
    @MainActor static func share(_ id: String, store: Store) async {
        guard var l = store.lists.first(where: { $0.id == id }) else { return }
        if !l.isShared {
            guard await store.setShared(id, on: true), let now = store.lists.first(where: { $0.id == id }) else { return }
            l = now
        }
        guard let s = l.shareUrl, let url = URL(string: s) else { return }
        let n = l.places.count
        RichShare.present(image: nil, url: url,
                          text: String(localized: "My list on Chili: \(l.name). \(n) spots worth stealing."),
                          title: String(localized: "\(l.name) on Chili"))
    }
}

/// Someone's shared list, read-only: its name, whose it is, the places, "Save all to Chili" (a new list of yours, or
/// your Hit list, your pick) and an add on each place.
struct SharedListView: View {
    let token: String
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss

    struct Shared: Decodable {
        struct Item: Decodable { let placeKey: String; let place: PlaceDTO }
        let name: String
        let owner: Friend?
        let items: Lossy<Item>
    }

    @State private var name = ""
    @State private var owner: Friend?
    @State private var places: [Place] = []
    @State private var state: Load = .loading
    @State private var choosing = Launch.has("-sharedListChoose")
    /// Where "Save all" put them: a list's ID, or the Hit list's.
    @State private var savedTo: String?
    @State private var taps = 0

    enum Load { case loading, ready, gone, failed }

    private var first: String { owner?.name.split(separator: " ").first.map(String.init) ?? String(localized: "A friend") }

    var body: some View {
        NavigationStack {
            ScrollView {
                Group {
                    switch state {
                    case .loading:
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 48)
                    case .gone:
                        message(String(localized: "This list is private now."), String(localized: "Its owner stopped sharing it."))
                    case .failed:
                        VStack(alignment: .leading, spacing: 16) {
                            message(String(localized: "Couldn't open the list."), String(localized: "Check your connection and try again."))
                            EmberButton(title: String(localized: "Try again"), icon: "arrow.clockwise") { taps += 1; Task { await load() } }
                        }
                    case .ready:
                        content
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 8).padding(.bottom, 48)
                .animation(Weight.fade, value: savedTo)
                .animation(Weight.fade, value: choosing)
            }
            .background(Theme.ground)
            .navigationTitle(state == .ready ? "\(first)'s list" : "")
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .sensoryFeedback(.impact(weight: .light), trigger: taps)
            .appDestinations()
        }
        .presentationBackground(Theme.ground)
        .task { await load() }
    }

    private func message(_ title: String, _ line: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Poster(line: title)
            Text(line).font(.system(.body)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 12) {
                if let owner {
                    HStack(spacing: 12) {
                        Avatar(friend: owner, size: 34)
                        Text("\(first)'s list on Chili").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text(name).typo(.title).foregroundStyle(Ember.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text("\(places.count) spots worth stealing.")
                    .font(.system(.body)).foregroundStyle(Ember.ink2)
            }
            if !places.isEmpty { saveAll }
            LazyVStack(spacing: 0) {
                ForEach(Array(places.enumerated()), id: \.element.id) { i, p in
                    row(p).lineBelow(i < places.count - 1)
                }
            }
        }
    }

    /// Save all, then the two places it can go as rows, then what happened.
    @ViewBuilder private var saveAll: some View {
        if let savedTo {
            HStack(spacing: 12) {
                Label(savedTo == Store.hitListKey ? "On your Hit list." : "Saved as a list of yours.", systemImage: "checkmark")
                    .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Spacer(minLength: 8)
                Button("Open it") {
                    taps += 1
                    let id = savedTo
                    dismiss()
                    Task { try? await Task.sleep(for: .milliseconds(400)); AppRouter.shared.openList = ListRef(id: id) }
                }
                .buttonStyle(.glass(height: 40))
            }
            .frame(minHeight: 52)
            .transition(.opacity)
        } else if choosing {
            VStack(alignment: .leading, spacing: 8) {
                Text("Save them where?").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
                EmberRowGroup {
                    Button { taps += 1; saveAsList() } label: {
                        EmberRowLabel(icon: "folder.fill", title: String(localized: "A new list of yours"), subtitle: String(localized: "\"\(name)\", all \(places.count) of them"))
                    }
                    .buttonStyle(.row)
                    Button { taps += 1; saveToHitList() } label: {
                        EmberRowLabel(icon: "bookmark.fill", title: String(localized: "Your Hit list"), subtitle: String(localized: "With the other spots you want to try"))
                    }
                    .buttonStyle(.row)
                }
            }
            .transition(.opacity)
        } else {
            EmberButton(title: String(localized: "Save all to Chili"), icon: "square.and.arrow.down") { taps += 1; choosing = true }
                .transition(.opacity)
        }
    }

    private func row(_ p: Place) -> some View {
        let on = store.isSaved(p) || store.visited(p)
        return HStack(spacing: 16) {
            ZoomLink(value: Route.place(p)) {
                HStack(spacing: 16) {
                    PlaceThumb(place: p, size: CGSize(width: 92, height: 92), corner: 12).frame(width: 46, height: 46)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p.name).font(Typo.headline).foregroundStyle(Ember.ink).lineLimit(4).fixedSize(horizontal: false, vertical: true)
                        Text(p.subtitle).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).words()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.row)
            Button {
                taps += 1
                withAnimation(Weight.settle) { store.setHitList(p, on: !store.wantToGo.contains(p)) }
            } label: {
                Image(systemName: store.wantToGo.contains(p) ? "bookmark.fill" : (store.visited(p) ? "checkmark" : "plus"))
                    .scaledFont(16, .semibold, cap: 1.35)
                    .foregroundStyle(on ? Ember.kicker : Ember.ink)
                    .frame(width: 44, height: 44)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.pressable)
            .disabled(store.visited(p) && !store.wantToGo.contains(p))
            .accessibilityLabel(store.wantToGo.contains(p) ? "Take \(p.name) off your Hit list"
                                : store.visited(p) ? "You've been to \(p.name)" : "Add \(p.name) to your Hit list")
        }
        .padding(.vertical, 12)
    }

    private func saveAsList() {
        let mine = store.lists.first { $0.name == name && Set($0.placeIDs) == Set(places.map(\.id)) }
        let id = mine?.id ?? store.newList(name, places: places)
        withAnimation(Weight.fade) { savedTo = id }
    }

    private func saveToHitList() {
        store.addToHitList(places.filter { !store.visited($0) })
        withAnimation(Weight.fade) { savedTo = Store.hitListKey }
    }

    private func load() async {
        state = .loading
        #if DEBUG
        if AppConfig.demo || token.hasPrefix("demo") {
            let l = store.lists.first
            name = l?.name ?? "Date night"; owner = Friend(id: "f-priya", name: "Priya")
            places = l?.places ?? Array(store.wantToGo.prefix(4))
            state = .ready
            return
        }
        #endif
        do {
            // As it is: API.call encodes the path. Encoded here too, every link with a - or _ in it read as private.
            let r: Shared = try await API.call("GET", "/lists/shared/\(token)", timeout: 12)
            name = r.name; owner = r.owner
            var seen = Set<String>()
            places = r.items.items.map(\.place.place).filter { seen.insert($0.id).inserted }
            state = .ready
        } catch APIError.server(let m) where m != APIError.busy {
            state = .gone
        } catch {
            state = .failed
        }
    }
}
