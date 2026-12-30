#if !APPCLIP
import SwiftUI

// MARK: - Reels sent to @chili.app as a message

/// Instagram passes messages sent to @chili.app to Chili's server, which keeps the Reel until its place is picked. Each one
/// opens the same sheet as a shared link, once, by itself; after that it waits on this page. The server says whether any of
/// it is switched on, and until it is nothing here shows.
@MainActor
final class ReelInbox: ObservableObject {
    static let shared = ReelInbox()
    struct Reel: Decodable, Identifiable, Equatable { let id: String; let names: [String]; let city: String?; let link: String?; let createdAt: Date }
    private struct State: Decodable { let on: Bool; let connected: Bool; let reels: Lossy<Reel> }

    @Published private(set) var on = false
    @Published private(set) var connected = false
    @Published private(set) var reels: [Reel] = []
    @Published private(set) var failed = false
    private static let key = "reels.asked"
    /// Asked about once already: they don't open by themselves again.
    private var asked: Set<String> { Set(UserDefaults.standard.stringArray(forKey: Self.key) ?? []) }

    func load() async {
        #if DEBUG
        if Launch.has("-reelInbox") {
            on = true; connected = Launch.value("-reelInbox") != "new"
            reels = connected ? [Reel(id: "demo-1", names: ["Burnt Ends"], city: "Singapore", link: "https://www.instagram.com/reel/abc/", createdAt: .now),
                                 Reel(id: "demo-2", names: [], city: nil, link: "https://www.instagram.com/reel/def/", createdAt: .now)] : []
            return
        }
        #endif
        guard API.token != nil, !AppConfig.demo else { return }
        let who = Store.shared.owner
        guard let s: State = try? await API.call("GET", "/instagram"), Store.shared.owner == who, API.token != nil else { return }
        on = s.on; connected = s.connected; reels = s.reels.items
        let fresh = reels.filter { !asked.contains($0.id) }
        guard !fresh.isEmpty else { return }
        UserDefaults.standard.set(reels.map(\.id), forKey: Self.key)   // those still waiting; the rest are over
        ShareIn.shared.take(fresh.prefix(3).map(thing))
    }

    func thing(_ r: Reel) -> SharedThing {
        var t = SharedThing(url: r.link, text: r.names.isEmpty ? nil : r.names.joined(separator: "\n"))
        t.reel = r.id; t.city = r.city
        return t
    }

    /// Its place is picked, or it isn't wanted.
    func done(_ id: String) {
        reels.removeAll { $0.id == id }
        guard API.token != nil, !AppConfig.demo else { return }
        Task { _ = try? await API.send("POST", "/instagram/reels/\(id)/done") }   // escaped on the way
    }

    /// The address that opens @chili.app's messages in Instagram, tied to this account.
    func connect() async -> URL? {
        struct R: Decodable { let url: String }
        failed = false
        if let r: R = try? await API.call("POST", "/instagram/link"), let u = URL(string: r.url), u.scheme == "https" { return u }
        failed = true
        return nil
    }

    func disconnect() async {
        failed = false
        guard let status = try? await API.send("DELETE", "/instagram/link"), (200..<300).contains(status) else { failed = true; return }
        connected = false; reels = []
    }

    func reset() { on = false; connected = false; reels = []; failed = false; UserDefaults.standard.removeObject(forKey: Self.key) }
}

/// You, Instagram: connect it, see what's waiting, disconnect it.
struct ReelInboxPage: View {
    @ObservedObject private var inbox = ReelInbox.shared
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var busy = false
    /// The Profile sheet goes first: the place opens on what's under it.
    var close: () -> Void

    var body: some View {
        SettingsPage(String(localized: "Instagram")) {
            Section {
                if inbox.connected {
                    Label("Connected", systemImage: "checkmark.circle")
                    Button { act { await inbox.disconnect() } } label: { Label("Disconnect", systemImage: "xmark.circle") }.disabled(busy)
                } else {
                    Button { act { if let u = await inbox.connect() { openURL(u) } } } label: { Label("Connect Instagram", systemImage: "link") }.disabled(busy)
                }
            } footer: {
                VStack(alignment: .leading, spacing: 12) {
                    Text(inbox.connected ? String(localized: "Send a Reel to @chili.app as a message and it turns up here. Disconnecting deletes the Reels still waiting.")
                                         : String(localized: "Instagram opens on a message to @chili.app. Send it, and Reels you send there turn up in Chili."))
                    if inbox.failed { Text("That didn't work. Try again.").foregroundStyle(Ember.kicker) }
                }
            }
            if !inbox.reels.isEmpty {
                Section("Which place is it?") {
                    ForEach(inbox.reels) { r in
                        Button { close(); Task { try? await Task.sleep(for: .seconds(0.6)); ShareIn.shared.take([inbox.thing(r)]) } } label: {
                            Label {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(r.names.first ?? String(localized: "A Reel")).foregroundStyle(Ember.ink)
                                    Text(r.createdAt, format: .dateTime.weekday(.wide).hour().minute()).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                                }
                            } icon: { Image(systemName: "play.rectangle") }
                        }
                        .contextMenu { MenuItems { Button("Remove", systemImage: "trash", role: .destructive) { inbox.done(r.id) }.tint(.red) } }
                    }
                }
            }
        }
        .onChange(of: phase) { _, p in if p == .active { Task { await inbox.load() } } }
    }

    private func act(_ what: @escaping () async -> Void) {
        busy = true
        Task { await what(); busy = false }
    }
}
#endif
