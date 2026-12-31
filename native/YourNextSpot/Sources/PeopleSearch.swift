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

/// Why a username didn't go through, in your language.
enum UsernameAnswer: Equatable {
    case fine, taken, refused, locked, failed(String)
    var problem: String? {
        switch self {
        case .fine: nil
        case .taken: String(localized: "That one's taken. Try another.")
        case .refused: String(localized: "That one can't be used. Try another.")
        case .locked: String(localized: "You already have a username, and it's yours for good.")
        case .failed(let m): m
        }
    }
}

extension Session {
    private struct Refusal: Decodable { let code: String? }

    /// Can you have this one? Asked before the confirm, so nobody confirms a name that's gone.
    /// `asking`: yours is set, and this is the one you'd like instead.
    func checkUsername(_ name: String, asking: Bool = false) async -> UsernameAnswer {
        struct R: Decodable { let ok: Bool; let error: String?; let code: String? }
        do {
            let r: R = try await API.call("GET", "/username/check", query: asking ? ["u": name, "ask": "1"] : ["u": name])
            if r.ok { return .fine }
            if r.code == "usernameLocked" { await refresh(); return .locked }
            return r.error?.contains("taken") == true ? .taken : .refused
        } catch { return .failed(error.localizedDescription) }
    }

    /// Saves your username, once and for good. Sending the same one again is harmless, so a lost answer can be retried.
    func setUsername(_ name: String) async -> UsernameAnswer {
        // `confirmUsername` is what locks it: they were told it's for good and said yes. 1.3.5 never asked, so never sent it.
        struct Body: Encodable { let username: String; let confirmUsername = true }
        struct R: Decodable { let user: MeUser }
        do {
            let (status, data) = try await API.sendReading("PATCH", "/me", body: Body(username: name))
            switch status {
            case 200..<300:
                guard let r = try? JSONDecoder.api.decode(R.self, from: data), r.user.username == name else {
                    return .failed(APIError.decoding.localizedDescription)
                }
                save(r.user)
                return .fine
            case 409:
                // Set already, maybe on another phone: show the one you have.
                if (try? JSONDecoder.api.decode(Refusal.self, from: data))?.code == "usernameLocked" { await refresh(); return .locked }
                return .taken
            case 400, 422: return .refused
            default: return .failed(APIError.busy)
            }
        } catch { return .failed(error.localizedDescription) }
    }
}

/// Where you type a username, wherever that is: asks if it's free after a pause in the typing, and says so underneath.
private struct UsernameField: View {
    @Binding var text: String
    /// nil while it's being looked up, or when it's too short to ask.
    @Binding var answer: UsernameAnswer?
    var asking = false
    var submit: () -> Void
    @EnvironmentObject var session: Session
    var body: some View {
        let name = Username.clean(text)
        HStack(spacing: 4) {
            Text(verbatim: "@").foregroundStyle(Ember.ink2).accessibilityHidden(true)
            TextField("yourname", text: $text)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                .submitLabel(asking ? .done : .continue)
                .onSubmit(submit)
                .onChange(of: text) { _, t in
                    let c = Username.clean(t)
                    if c != t { text = c }
                }
                .accessibilityLabel("Username")
                .accessibilityIdentifier(asking ? "newUsername" : "username")
        }
        .task(id: name) {
            answer = nil
            guard Username.valid(name), !(asking && name == session.user?.username) else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let a = await session.checkUsername(name, asking: asking)
            if !Task.isCancelled { answer = a }
        }
    }
}

/// "Nobody has this one yet." or "That one's taken. Try another.", under the field.
private struct UsernameLine: View {
    let name: String
    let answer: UsernameAnswer?
    var body: some View {
        if !name.isEmpty, Username.valid(name), let answer {
            Text(answer.problem ?? String(localized: "Nobody has this one yet."))
                .foregroundStyle(answer == .fine ? Ember.ink2 : Ember.mark)
                .accessibilityIdentifier("usernameLine")
        }
    }
}

/// Yours is set, and you'd like another: say which and why, and Chili answers yes or no. One ask at a time; a new one replaces it.
private struct UsernameAsk: View {
    @EnvironmentObject var session: Session
    private struct Asked: Decodable { let username: String; let status: String }
    private struct R: Decodable { let request: Asked? }
    @State private var asked: Asked?
    @State private var text = ""
    @State private var reason = ""
    @State private var answer: UsernameAnswer?
    @State private var problem: String?
    @State private var sending = false
    @FocusState private var writing: Bool

    private var name: String { Username.clean(text) }
    private var ready: Bool {
        guard Username.valid(name), name != session.user?.username, !sending else { return false }
        switch answer {
        case .taken, .refused: return false
        default: return true   // not answered yet: sending asks again
        }
    }

    var body: some View {
        Section {
            if let line {
                Text(line).fixedSize(horizontal: false, vertical: true).padding(.vertical, 16).accessibilityIdentifier("usernameAsked")
            }
            // The answer sits under the name itself: below the section, a small iPhone's keyboard covers it.
            VStack(alignment: .leading, spacing: 8) {
                UsernameField(text: $text, answer: $answer, asking: true) { send() }.disabled(sending)
                UsernameLine(name: name, answer: answer).font(.system(.footnote))
            }
            .padding(.vertical, 8)
            TextField("Why? (optional)", text: $reason, axis: .vertical).lineLimit(1...4).disabled(sending)
                .padding(.vertical, 12)
                .accessibilityIdentifier("whyUsername")
                // Return closes the keyboard: on a small iPhone it covers the button.
                .focused($writing).submitLabel(.done)
                .onChange(of: reason) { _, r in if r.contains("\n") { reason = r.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces); writing = false } }
            EmberButton(title: sending ? String(localized: "Sending…") : String(localized: "Send request")) { send() }
            .disabled(!ready)
            .padding(.vertical, 12)
            .accessibilityIdentifier("askUsername")
        } header: { Text("Need a different one?") } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let problem { Text(problem).foregroundStyle(Ember.mark) }
                Text("Only Chili can change it. Tell us which one you'd like, and we'll say yes or no.")
            }
        }
        .onChange(of: text) { problem = nil }
        .task {
            if let r: R = try? await API.call("GET", "/me/username-request") { asked = r.request }
            await session.refresh()
        }
    }

    private var line: String? {
        switch asked?.status {
        case "open": String(localized: "You asked for @\(asked?.username ?? ""). We'll get back to you.")
        case "declined": String(localized: "We couldn't change it to @\(asked?.username ?? "").")
        default: nil
        }
    }

    private func send() {
        guard ready else { return }
        struct Body: Encodable { let username: String; let reason: String }
        struct Refusal: Decodable { let code: String? }
        let body = Body(username: name, reason: String(reason.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300)))
        sending = true
        problem = nil
        Task {
            defer { sending = false }
            do {
                let (status, data) = try await API.sendReading("POST", "/me/username-request", body: body)
                if (200..<300).contains(status) {
                    asked = Asked(username: body.username, status: "open")
                    text = ""; reason = ""
                    Haptics.verdictSaved()
                    return
                }
                switch (try? JSONDecoder.api.decode(Refusal.self, from: data))?.code {
                case "taken": answer = .taken
                case "refused": answer = .refused
                case "reason": problem = String(localized: "Please say why in other words.")
                default: problem = APIError.busy
                }
            } catch { problem = error.localizedDescription }
        }
    }
}

/// Picking it: type one, we check it's free, then you confirm. Afterwards only Chili can change it, if you ask.
struct UsernamePage: View {
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var problem: String?
    @State private var answer: UsernameAnswer?
    @State private var checking = false
    @State private var confirming: Pick?
    @FocusState private var typing: Bool
    private struct Pick: Identifiable { let id: String }

    var body: some View {
        let name = Username.clean(text)
        SettingsPage(String(localized: "Username")) {
            if session.user?.hasFinalUsername == true, let mine = session.user?.username {
                Section {
                    HStack {
                        Text(verbatim: "@" + mine).fontWeight(.semibold)
                        Spacer()
                        Image(systemName: "lock.fill").foregroundStyle(Ember.ink2).accessibilityHidden(true)
                    }
                }
                UsernameAsk()
            } else {
                Section {
                    UsernameField(text: $text, answer: $answer) { check() }
                        .focused($typing)
                        .onChange(of: text) { problem = nil }
                        .disabled(checking)
                    EmberButton(title: checking ? String(localized: "Checking…") : String(localized: "Continue")) { check() }
                        .padding(.vertical, 12)
                    .disabled(checking || !Username.valid(name) || answer == .taken || answer == .refused)
                    .accessibilityIdentifier("pickUsername")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        if let problem { Text(problem).foregroundStyle(Ember.mark) } else { UsernameLine(name: name, answer: answer) }
                        if let mine = session.user?.username {
                            Text("You're @\(mine) for now. Keep it or change it, then it's yours for good.").fontWeight(.semibold)
                        } else {
                            Text("You only pick once, so choose one you'll keep.").fontWeight(.semibold)
                        }
                        Text(Follows.on ? "3 to 20 letters, numbers, dots or underscores. Once you pick one, anyone on Chili can find you by it or your name."
                             : "3 to 20 letters, numbers, dots or underscores. Once you pick one, anyone on Chili can find you by it or your name. They still have to ask, and you say yes.")
                    }
                }
            }
        }
        .onAppear {
            // Coming back from the confirm keeps what was typed.
            if text.isEmpty { text = session.user?.username ?? "" }
            if text.isEmpty { typing = true }
        }
        .sheet(item: $confirming, onDismiss: { if session.user?.hasFinalUsername == true { dismiss() } }) { p in
            UsernameConfirm(name: p.id) { why in problem = why }
        }
    }

    private func check() {
        let name = Username.clean(text)
        guard !checking, session.user?.hasFinalUsername != true, Username.valid(name) else { return }
        checking = true
        typing = false
        Task {
            let answer = await session.checkUsername(name)
            checking = false
            problem = answer.problem
            if answer == .fine { confirming = Pick(id: name) }
        }
    }
}

/// The second step: the name, big, and that it's for good. Only Confirm saves.
private struct UsernameConfirm: View {
    let name: String
    /// It didn't go through: back to the page, which says why.
    var failed: (String) -> Void
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(verbatim: "@" + name).typo(.large).foregroundStyle(Ember.ember)
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text("@\(name) is yours for good. After this, only Chili can change it, and you'd have to ask.")
                        .font(.system(.body)).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 12) {
                    EmberButton(title: saving ? String(localized: "Saving…") : String(localized: "Confirm")) { confirm() }
                    Button { dismiss() } label: { Text("Go back").frame(maxWidth: .infinity) }
                        .buttonStyle(.glass(height: 52))
                }
                .disabled(saving)
            }
            .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Theme.ground)
        .presentationDetents([.height(330), .large])
        .presentationDragIndicator(.visible)
        .interactiveDismissDisabled(saving)
    }

    private func confirm() {
        guard !saving else { return }
        saving = true
        Task {
            let answer = await session.setUsername(name)
            saving = false
            if let why = answer.problem { failed(why) } else {
                Haptics.verdictSaved()
                Store.shared.banner = String(localized: "You're @\(name) on Chili.")
            }
            dismiss()
        }
    }
}

/// "Set your username", at the top of Friends and Add friends until you've confirmed one. Not now puts it away for three days.
struct UsernameCard: View {
    @EnvironmentObject var session: Session
    @AppStorage("username.later") private var later = 0.0
    @State private var leaving = false
    @State private var picking = false
    private var resting: Bool { Date.now.timeIntervalSince1970 - later < 3 * 86_400 }

    /// No username, or one saved in 1.3.5 that was never confirmed.
    private var wanted: Bool { session.user.map { $0.username == nil || $0.usernameLocked == false } ?? false }

    var body: some View {
        // Stays while its sheet is open, so saving a username doesn't pull the sheet away mid-close.
        Group {
            if session.signedIn, let u = session.user, wanted || picking, !AppConfig.demo, !resting, !leaving {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(u.username.map { String(localized: "Keep @\($0)?") } ?? String(localized: "Set your username"))
                            .typo(.group).foregroundStyle(Ember.ink).fixedSize(horizontal: false, vertical: true)
                        Text(u.username == nil ? "It's how friends find you on Chili. You only pick once, so get yours before someone else does."
                                               : "Your username isn't final yet. Keep it or change it, then it's yours for good.")
                            .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 12) {
                        EmberButton(title: u.username == nil ? String(localized: "Pick yours") : String(localized: "Keep or change"), icon: "at", height: 44, wide: false) { picking = true }
                        Button("Not now") {
                            // A saved setting changes outside the animation, so it's written once the card has gone.
                            withAnimation(Weight.settle) { leaving = true } completion: { later = Date.now.timeIntervalSince1970; leaving = false }
                        }
                        .buttonStyle(.glass(height: 44))
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
                .transition(.opacity)
            }
        }
        .sheetClearOfPull(isPresented: $picking) {
            NavigationStack {
                UsernamePage()
                    .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { picking = false } } }
            }
            .presentationBackground(Theme.ground)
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
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass").scaledFont(15, .semibold, cap: 1.35).foregroundStyle(Ember.ink3).accessibilityHidden(true)
                TextField("", text: $query).hint("Search name or username", empty: query.isEmpty)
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
            .padding(.leading, 16).padding(.trailing, query.isEmpty ? 16 : 4)
            .frame(minHeight: 48)
            .emberSurface(RoundedRectangle(cornerRadius: Corner.tile, style: .continuous))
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
                if q.range(of: "^[A-Za-z]+[0-9]{4}$", options: .regularExpression) != nil {
                    note("Nobody has that username. If it's their friend code, clear this and tap Enter a code.")
                } else { note("Nobody found. Only people who picked a username show up here, so send your invite link instead.") }
            } else {
                EmberRowGroup {
                    ForEach(people) { p in
                        if Follows.on, p.relation != nil {
                            // Anyone's page opens, and one button follows them.
                            PersonRow(card: PersonCard(p)) { FollowButton(person: p.person, chosen: p.account != nil, last: p.relation) }
                        } else {
                            FriendOfFriendRow(person: p) { s in
                                if let i = self.people?.firstIndex(where: { $0.id == p.id }) { self.people?[i].status = s }
                            }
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
            for p in r.people.items { Follows.shared.learn(p.id, p.relation) }
            failed = false
        } catch {
            if asked == q, !Task.isCancelled { failed = true }
        }
    }
}
