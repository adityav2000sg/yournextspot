import SwiftUI

// MARK: - Usernames: pick one, and find people by theirs
//
// Optional. Only people who've picked a username can be found by typing it or their name (GET /people/search); everyone else is still
// added by code, link or contacts. Finding someone shows nothing but their name and photo until they've said yes.

enum Username {
    /// As it's kept: lower case, no @, no spaces.
    static func clean(_ s: String) -> String {
        String(s.lowercased().filter { !$0.isWhitespace && $0 != "@" }.prefix(20))
    }
    static func valid(_ s: String) -> Bool { s.range(of: "^[a-z0-9_.]{3,20}$", options: .regularExpression) != nil }
}

extension Session {
    /// Saves your username. nil when it worked, otherwise what to say.
    func setUsername(_ name: String) async -> String? {
        struct Body: Encodable { let username: String }
        struct R: Decodable { let user: MeUser }
        do {
            let (status, data) = try await API.sendReading("PATCH", "/me", body: Body(username: name))
            switch status {
            case 200..<300:
                guard let r = try? JSONDecoder.api.decode(R.self, from: data), r.user.username == name else { return APIError.decoding.errorDescription }
                save(r.user)
                return nil
            case 409: return String(localized: "That one's taken. Try another.")
            case 400, 422: return String(localized: "That one can't be used. Try another.")
            default: return APIError.busy
            }
        } catch { return error.localizedDescription }
    }
}

struct UsernamePage: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var saving = false
    @FocusState private var typing: Bool

    var body: some View {
        let name = Username.clean(text)
        SettingsPage(String(localized: "Username")) {
            Section {
                HStack(spacing: 4) {
                    Text(verbatim: "@").foregroundStyle(.secondary)
                    TextField("yourname", text: $text)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                        .submitLabel(.done).focused($typing)
                        .onSubmit { save() }
                        .onChange(of: text) { _, t in
                            let c = Username.clean(t)
                            if c != t { text = c }
                            problem = nil
                        }
                }
                Button { save() } label: {
                    HStack { Text("Save"); if saving { Spacer(); ProgressView() } }
                }
                .disabled(saving || !Username.valid(name) || name == session.user?.username)
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let problem { Text(problem).foregroundStyle(Color.red) }
                    Text("3 to 20 letters, numbers, dots or underscores. Once you pick one, anyone on Chili can find you by it or your name. They still have to ask, and you say yes.")
                }
            }
        }
        .onAppear { text = session.user?.username ?? ""; typing = text.isEmpty }
    }

    private func save() {
        let name = Username.clean(text)
        guard !saving, Username.valid(name), name != session.user?.username else { return }
        saving = true
        Task {
            problem = await session.setUsername(name)
            saving = false
            if problem == nil {
                Store.shared.banner = String(localized: "You're @\(name) on Chili.")
                dismiss()
            }
        }
    }
}

/// The search box at the top of Add friends, and whoever it finds.
struct PeopleSearch: View {
    @Binding var query: String
    @State private var people: [FriendOfFriend]?
    @State private var failed = false
    private var q: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var long: Bool { Username.clean(q).count >= 2 }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
                TextField("Search name or username", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.search)
                    .font(.system(.body))
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(Ember.ink3).frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear")
                }
            }
            .padding(.leading, 14).padding(.trailing, query.isEmpty ? 14 : 2)
            .frame(minHeight: 48)
            .emberSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
            if !query.isEmpty { results }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // Waits for a pause in the typing; a newer letter cancels the older search.
        .task(id: q) {
            people = nil; failed = false
            guard long else { return }
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            await search()
        }
    }

    @ViewBuilder private var results: some View {
        if !long {
            note("Type at least 2 letters.")
        } else if failed {
            LoadFailedRow { await search() }
        } else if let people {
            if people.isEmpty {
                note("Nobody found. Only people who picked a username show up here, so send your invite link instead.")
            } else {
                EmberRowGroup {
                    ForEach(people) { p in
                        FriendOfFriendRow(person: p) { s in
                            if let i = self.people?.firstIndex(where: { $0.id == p.id }) { self.people?[i].status = s }
                        }
                    }
                }
            }
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        }
    }

    private func note(_ t: LocalizedStringKey) -> some View {
        Text(t).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
    }

    private func search() async {
        struct R: Decodable { let people: Lossy<FriendOfFriend> }
        let asked = q
        do {
            let r: R = try await API.call("GET", "/people/search", query: ["q": asked])
            guard asked == q, !Task.isCancelled else { return }
            let blocked = Set(Store.shared.blocked.map(\.id))
            people = r.people.items.filter { !blocked.contains($0.id) }
            failed = false
        } catch {
            if asked == q, !Task.isCancelled { failed = true }
        }
    }
}
