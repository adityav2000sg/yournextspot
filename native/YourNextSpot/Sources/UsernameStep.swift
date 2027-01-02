import SwiftUI

#if !APPCLIP
// MARK: - 6. Your username, straight after signing in for the first time

/// Prefilled with a free one from your own name (or the one saved in 1.3.5, which was never final), so it's one tap.
/// The words say it's for good, so there's no second confirm here; Profile's own page keeps one.
struct UsernameStep: View {
    /// The ones on your card, for what friends see.
    var places: [Place] = []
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
    /// Off, as on Instagram, so a new account starts public and this says so. On for anyone Apple says is under 18.
    @State private var hidden = AgeBand.isMinor
    @State private var chose = false
    /// Somebody who saved a username in an older version was promised that only friends see their visits: they're asked
    /// separately (AccountChoice), not switched here.
    @State private var choosesAccount = false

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
                VStack(alignment: .leading, spacing: 16) {
                    Text("Your username").typo(.large).foregroundStyle(Ember.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text("Friends type it to find you. You can only choose it once.")
                        .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -8)
                    field
                    if let line {
                        Text(line.text).font(Typo.secondary).foregroundStyle(line.bad ? Ember.mark : Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.horizontal, 16).padding(.top, -8)
                            .accessibilityIdentifier("usernameLine")
                    }
                    if !typing { seen.padding(.top, 16).transition(.opacity) }
                    if choosesAccount { accountSwitch.padding(.top, 8) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.margin).padding(.top, 16).padding(.bottom, 16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 8) {
                PrimaryButton(title: saving ? String(localized: "Saving…") : name.isEmpty ? String(localized: "Continue") : String(localized: "Use @\(name)")) { keep() }
                    .disabled(!ready || saving || leaving)
                    .accessibilityIdentifier("keepUsername")
                TextLink(title: String(localized: "Later")) { leave() }.frame(maxWidth: .infinity, minHeight: 44)
                    .disabled(saving || leaving)
                    .accessibilityIdentifier("later")
            }
            .padding(.horizontal, Theme.margin).padding(.bottom, 8)
        }
        .animation(Weight.fade, value: line?.text)
        .animation(Weight.fade, value: typing)
        .onAppear { choosesAccount = session.user.map { $0.follows == true && $0.account == nil && $0.username == nil } ?? false }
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

    /// You, as a friend finds you.
    private var seen: some View {
        let type = RevealStep.earlyType(places), cities = Set(places.map(\.cityKey)).subtracting([Facts.nowhere])
        return VStack(alignment: .leading, spacing: 12) {
            Text("What friends see").typo(.group).foregroundStyle(Ember.ink).accessibilityAddTraits(.isHeader)
            HStack(spacing: 16) {
                MetalCard(a: RevealStep.archetype(places), name: "", spots: places.count, glow: 0)
                    .frame(width: 72, height: 72 / MetalCard.ratio).dynamicTypeSize(.large).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "@" + name).font(.headline).foregroundStyle(Ember.ink)
                    if !places.isEmpty {
                        Text(type.0).font(.subheadline).foregroundStyle(Ember.ink2)
                        Text(cities.count == 1 ? String(localized: "\(places.count) spots in \(locCity(cities.first!))") : String(localized: "\(places.count) spots"))
                            .font(.subheadline).foregroundStyle(Ember.ink2)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .emberSurface(Corner.shape(Corner.card))
            .accessibilityElement(children: .combine)
        }
    }

    /// What people can see from now on, in a line, and the way to change it right beside it.
    private var accountSwitch: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Private account", isOn: $hidden).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink).tint(Ember.ember)
                .disabled(saving || leaving)
                .accessibilityIdentifier("privateAccount")
            Text(hidden ? AccountWords.isPrivate : AccountWords.isPublic)
                .font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("accountLine")
        }
        .padding(16)
        .emberSurface(RoundedRectangle(cornerRadius: Corner.card, style: .continuous))
        .animation(Weight.fade, value: hidden)
        .onChange(of: hidden) { chose = true }
        .sensoryFeedback(.selection, trigger: hidden)
    }

    private var field: some View {
        HStack(spacing: 4) {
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
        .font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
        .padding(.horizontal, 16).frame(minHeight: 56)
        .glass(Capsule())
        .contentShape(Capsule())
        .onTapGesture { typing = true }
    }

    private var line: (text: String, bad: Bool)? {
        guard !name.isEmpty else { return nil }
        guard Username.valid(name) else { return (String(localized: "3 to 20 letters, numbers, dots or underscores."), false) }
        switch answer {
        case nil: return nil
        case .fine: return (session.user?.username == name ? String(localized: "This one's already yours.") : String(localized: "Nobody else has it."), false)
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
        guard choosesAccount else { done(); return }
        // Later is about the name: the account is what the switch says, and it was on screen. If it doesn't get through,
        // nothing is open and AccountChoice asks another day.
        Task {
            // Apple's answer on their age can come after this page opened. Unless they moved the switch themselves, it decides.
            await session.update(account: hidden || (AgeBand.isMinor && !chose) ? "private" : "public")
            done()
        }
    }
}
#endif
