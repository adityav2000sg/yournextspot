import SwiftUI

#if !APPCLIP
// MARK: - 6. Your username, straight after signing in for the first time

/// Prefilled with a free one from your own name (or the one saved in 1.3.5, which was never final), so it's one tap.
/// The words say it's for good, so there's no second confirm here; Profile's own page keeps one.
struct UsernameStep: View {
    /// Kept one, or Later. The step stays up, busy, until setup has gone.
    var done: () -> Void
    @EnvironmentObject var session: Session
    @State private var text = ""
    /// What's known about the name in the field: nil while it's being looked up, or when it's too short to ask.
    @State private var answer: UsernameAnswer?
    @State private var touched = false
    @State private var saving = false
    @State private var leaving = false
    @FocusState private var typing: Bool

    private var name: String { Username.clean(text) }
    private var ready: Bool {
        guard Username.valid(name) else { return false }
        switch answer {
        case .taken, .refused: return false
        default: return true   // not answered yet, or no connection to ask: saving asks again
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("This is you on Chili.").font(Typo.display(36)).tracking(-1).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Friends find you by this name. You only pick once, so change it now if you'd like another.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -8)
                    field
                    if let line {
                        Text(line.text).font(Typo.secondary).foregroundStyle(line.bad ? Ember.link : Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 18).padding(.top, -6)
                            .accessibilityIdentifier("usernameLine")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 32).padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 6) {
                PrimaryButton(title: saving ? String(localized: "Saving…") : name.isEmpty ? String(localized: "Continue") : String(localized: "Keep @\(name)")) { keep() }
                    .disabled(!ready || saving || leaving)
                    .opacity(ready ? 1 : 0.45)
                    .accessibilityIdentifier("keepUsername")
                TextLink(title: String(localized: "Later")) { leave() }.frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(saving || leaving)
                    .accessibilityIdentifier("later")
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .animation(Weight.fade, value: line?.text)
        .task { await suggest() }
        // Asked after a pause in the typing; a newer letter drops the older question.
        .task(id: name) {
            answer = nil
            guard Username.valid(name) else { return }
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled else { return }
            let asked = name, a = await session.checkUsername(asked)
            guard !Task.isCancelled, asked == name else { return }
            if a == .locked { leave() } else { answer = a }
        }
    }

    private var field: some View {
        HStack(spacing: 2) {
            Text(verbatim: "@").foregroundStyle(Ember.ink2).accessibilityHidden(true)
            TextField("yourname", text: $text)
                .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.asciiCapable)
                .submitLabel(.done).focused($typing)
                .onChange(of: text) { _, t in
                    let c = Username.clean(t)
                    if c != t { text = c }
                }
                .onChange(of: typing) { _, on in if on { touched = true } }
                .accessibilityLabel("Username")
                .accessibilityIdentifier("username")
                .disabled(saving || leaving)
        }
        .font(.system(.title3, weight: .semibold)).foregroundStyle(Ember.ink)
        .padding(.horizontal, 18).frame(minHeight: 56)
        .glass(Capsule())
        .contentShape(Capsule())
        .onTapGesture { typing = true }
    }

    private var line: (text: String, bad: Bool)? {
        guard !name.isEmpty else { return nil }
        guard Username.valid(name) else { return (String(localized: "3 to 20 letters, numbers, dots or underscores."), false) }
        switch answer {
        case nil: return nil
        case .fine: return (session.user?.username == name ? String(localized: "This one's already yours.") : String(localized: "Nobody has this one yet."), false)
        case let a?: return a.problem.map { ($0, true) }
        }
    }

    private func suggest() async {
        if let mine = session.user?.username { text = mine; return }
        struct R: Decodable { let username: String? }
        let r: R? = try? await API.call("GET", "/username/suggest", timeout: 3)
        // Already typing: theirs stands.
        guard text.isEmpty, !touched else { return }
        if let u = r?.username { text = Username.clean(u) } else { typing = true }
    }

    private func keep() {
        guard ready, !saving, !leaving else { return }
        saving = true
        typing = false
        Task {
            let a = await session.setUsername(name)
            if a == .fine { Haptics.verdictSaved() }
            // `locked`: picked already, on another phone. There's nothing left to choose.
            if a == .fine || a == .locked { leave() } else { saving = false; answer = a }
        }
    }

    private func leave() {
        guard !leaving else { return }
        leaving = true
        typing = false
        done()
    }
}
#endif
