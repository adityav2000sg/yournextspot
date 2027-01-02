import SwiftUI
import PassKit
import AuthenticationServices
import UniformTypeIdentifiers

struct ProfileView: View {
    #if !APPCLIP
    @ObservedObject private var reels = ReelInbox.shared
    #endif
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 2
    @State private var name = ""
    @State private var deleting = false
    @State private var copiedName = false
    @State private var copied = false
    #if !APPCLIP
    @State private var how = Launch.value("-how") != nil
    #endif
    /// DEBUG `-demo -profile -growthAdmin`: opens straight on the Growth screen.
    @State private var openGrowth = GrowthAdminView.demoData && Launch.once("-growthAdmin")
    /// DEBUG `-demo -profile -signIns`: opens straight on Sign-in methods.
    @State private var openSignIns = SignInMethodsPage.demoData && Launch.once("-signIns")
    @ObservedObject private var card = WalletCard.shared
    @ObservedObject private var diet = Dietary.shared
    @FocusState private var editingName: Bool

    private func saveName() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != session.user?.displayName else { return }
        Task { await session.update(displayName: n) }
    }

    private var initial: String { String((session.user?.displayName ?? "").prefix(1)).uppercased() }

    private var setupNote: String? {
        CalendarWatch.shared.unlogged.isEmpty ? nil : String(localized: "\(CalendarWatch.shared.unlogged.count) to log")
    }
    private var signInsNote: String? {
        if SignInMethodsPage.demoData { return "Apple" }
        guard let s = session.user?.signIns?.filter({ $0 != "email" }), !s.isEmpty else { return nil }   // Codes by email can't be sent.
        let names = s.map { ["apple": "Apple", "google": "Google"][$0] ?? $0.capitalized }
        return ListFormatter.localizedString(byJoining: names)
    }
    private var privacyNote: String? {
        guard session.user != nil else { return nil }
        if session.user?.shareVisits != false, let a = session.user?.account {
            return a == "public" ? String(localized: "Public account") : String(localized: "Private account")
        }
        return (session.user?.shareVisits ?? true) ? String(localized: "Friends see your visits") : String(localized: "Visits hidden from friends")
    }

    /// Get set up stays only while something in it is still to do.
    private var setupIncomplete: Bool {
        #if DEBUG
        if Launch.has("-setupLeft") { return true }   // UI tests: the demo has nothing left to set up
        #endif
        return !session.signedIn || CalendarWatch.shared.canAsk || setupNote != nil
            || (session.signedIn && PhoneCheck.available && session.user?.phoneVerified != true)
    }

    private func page<D: View>(_ icon: String, _ title: String, _ note: String?, @ViewBuilder _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            EmberRowLabel(icon: icon, title: title, subtitle: note)
        }
        .buttonStyle(.row)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    if session.user == nil && !AppConfig.demo {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Back up and add friends").typo(.group).foregroundStyle(Ember.ink)
                            SignInButtons()
                            Text("Everything you've logged so far comes with you, photos included.").font(.system(.footnote)).foregroundStyle(Ember.ink2)
                        }
                    }
                    if setupIncomplete {
                        page("sparkles", String(localized: "Get set up"), setupNote ?? String(localized: "A few steps left")) { SetupPage() }
                    }
                    if let code = session.user?.inviteCode {
                        EmberSection(title: String(localized: "You"), footer: session.user?.hasFinalUsername == true
                                     ? String(localized: "Friends find you by either one, in Friends › Add friends.") : String(localized: "Friends type it in Friends › Add friends › Enter a code.")) {
                            EmberRowLabel(icon: "person.badge.plus", title: code, subtitle: String(localized: "Your friend code")) {
                                HStack(spacing: 8) {
                                    IconCircle(icon: copied ? "checkmark" : "doc.on.doc", label: copied ? String(localized: "Copied") : String(localized: "Copy your friend code"), size: 40) {
                                        UIPasteboard.general.string = code; copied = true; copiedName = false
                                    }
                                    if session.user?.inviteUrl != nil {
                                        InviteShareLink { IconCircleLabel(icon: "square.and.arrow.up", size: 40) }
                                            .buttonStyle(.circle)
                                            .accessibilityLabel("Share your invite")
                                    }
                                }
                            }
                            // Confirmed once: after that it's shown, ready to copy, and the pencil opens the page to ask for another.
                            if session.user?.hasFinalUsername == true, let mine = session.user?.username {
                                EmberRowLabel(icon: "at", title: "@" + mine, subtitle: String(localized: "Your username, for good")) {
                                    HStack(spacing: 8) {
                                    IconCircle(icon: copiedName ? "checkmark" : "doc.on.doc", label: copiedName ? String(localized: "Copied") : String(localized: "Copy your username"), size: 40) {
                                        UIPasteboard.general.string = "@" + mine; copiedName = true; copied = false
                                    }
                                    NavigationLink { UsernamePage() } label: { IconCircleLabel(icon: "pencil", size: 40) }
                                        .buttonStyle(.circle)
                                        .accessibilityLabel("Ask for a different username")
                                    }
                                }
                            } else {
                                page("at", session.user?.username.map { "@" + $0 } ?? String(localized: "Set your username"),
                                     session.user?.username == nil ? String(localized: "So friends can find you. You only pick once.") : String(localized: "Not final yet. Keep it or change it.")) { UsernamePage() }
                            }
                        }
                    }
                    // Three groups, not a title over every row.
                    EmberSection(title: String(localized: "Preferences")) {
                        #if !APPCLIP
                        ProProfileRow()
                        #endif
                        if card.pass != nil || WalletCard.demoPreview, card.canAdd { WalletRow() }
                        page("fork.knife", String(localized: "What you eat"), diet.summary) { DietarySettingsView() }
                        page("circle.lefthalf.filled", String(localized: "Appearance"), [String(localized: "System"), String(localized: "Light"), String(localized: "Dark")][min(max(appearance, 0), 2)]) { AppearancePage() }
                    }
                    EmberSection(title: String(localized: "Notifications and privacy")) {
                        page("bell.fill", String(localized: "Notifications"), String(localized: "What Chili tells you, and when")) { NotificationsPage() }
                        page("hand.raised.fill", String(localized: "Privacy"), privacyNote) { PrivacyPage() }
                    }
                    EmberSection(title: String(localized: "Your account")) {
                        page("square.and.arrow.up.on.square.fill", String(localized: "Export and sync"), String(localized: "Download your spots, or bring your lists")) { DataPage() }
                        #if !APPCLIP
                        if reels.on {
                            page("play.rectangle.fill", String(localized: "Instagram"), reels.connected ? String(localized: "Connected") : String(localized: "Send Reels to @chili.app")) { ReelInboxPage(close: { dismiss() }) }
                        }
                        #endif
                        if session.user != nil || SignInMethodsPage.demoData {
                            page("key.fill", String(localized: "Sign-in methods"), signInsNote) { SignInMethodsPage() }
                        }
                        if session.user != nil {
                            page("person.crop.circle.fill", String(localized: "Account"), String(localized: "Sign out or delete your account")) {
                                AccountPage(deleting: $deleting, close: { dismiss() })
                            }
                        }
                    }
                    EmberSection(title: String(localized: "Help")) {
                        #if !APPCLIP
                        Button { how = true } label: {
                            EmberRowLabel(icon: "rectangle.stack.fill", title: String(localized: "How Chili works"), subtitle: String(localized: "Eight quick cards"))
                        }
                        .buttonStyle(.row)
                        .accessibilityIdentifier("profile.how")
                        #endif
                        Link(destination: ShareLinks.writeReview) {
                            EmberRowLabel(icon: "star.fill", title: String(localized: "Rate Chili"), subtitle: String(localized: "Leave a review on the App Store"))
                        }
                        .buttonStyle(.row)
                        page("info.circle.fill", String(localized: "About Chili"), nil) { AboutPage(close: { dismiss() }) }
                        if session.user?.admin == true {
                            page("chart.bar.fill", "Chili stats", nil) { ChiliStatsView() }
                            page("flag.fill", "Reports", "Reported comments and people, and the backup check") { ModerationAdminView() }
                        }
                        if session.user?.admin == true || GrowthAdminView.demoData {
                            page("chart.line.uptrend.xyaxis", "Growth", "Users, retention, sources and crashes") { GrowthAdminView() }
                        }
                    }
                    Text("Chili \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).frame(maxWidth: .infinity)
                }
                .padding(.horizontal, Theme.margin)
                .padding(.top, 4)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .background(Theme.ground)
            .tint(Theme.ink)
            .navigationTitle("Settings")
            .presentationBackground(Theme.ground)
            // Sheets keep the look they opened with, and "nil" doesn't reset them, so System is resolved to the
            // phone's actual setting (the screen's trait isn't affected by the app's own override).
            .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark
                                  : (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
            .navigationBarTitleDisplayMode(.inline)
            .groundBar()
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .navigationDestination(isPresented: $openGrowth) { GrowthAdminView() }
            .navigationDestination(isPresented: $openSignIns) { SignInMethodsPage() }
            #if !APPCLIP
            .fullScreenCover(isPresented: $how) { HowChiliWorks(finish: { how = false }, skip: { how = false }, close: { how = false }).alwaysDarkScreen() }
            #endif
            .onAppear { name = session.user?.displayName ?? "" }
            .task(id: session.user?.id) { await card.load() }
            .onChange(of: session.user?.displayName) { _, n in name = n ?? "" }
            .disabled(deleting)
            // Shown here too: an error raised while Profile is open would otherwise sit hidden under this sheet.
            .alert("Something went wrong", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(session.error ?? "") }
        }
    }

    /// Photo, name (tap to edit), spots and cities, and the sync line. Compact, right under the title.
    private var header: some View {
        HStack(spacing: 16) {
            ProfilePhotoButton(size: 68)
            VStack(alignment: .leading, spacing: 4) {
                if session.user != nil {
                    HStack(spacing: 8) {
                        // As wide as the name, so the pencil sits right beside it; the whole row once you're typing.
                        Text(verbatim: name.isEmpty ? String(localized: "Your name") : name).typo(.section).lineLimit(1)
                            .padding(.trailing, 4).hidden()
                            .frame(maxWidth: editingName ? .infinity : nil, alignment: .leading)
                            .overlay {
                                TextField("Your name", text: $name)
                                    .typo(.section)
                                    .foregroundStyle(Ember.ink)
                                    .submitLabel(.done)
                                    .focused($editingName)
                                    .onSubmit { saveName() }
                            }
                        if !editingName {
                            Button { editingName = true } label: {
                                Image(systemName: "pencil").scaledFont(16, .semibold, cap: 1.35).foregroundStyle(Ember.ink2)
                            }
                            .buttonStyle(.plain).tapTarget()
                            .accessibilityLabel("Edit your name")
                            Spacer(minLength: 0)
                        }
                    }
                } else {
                    Text("Not signed in").typo(.section).foregroundStyle(Ember.ink)
                }
                if store.spotCount > 0 {
                    let cities = store.cityCount
                    Text("\(store.spotCount) spots across \(String(localized: "\(cities) cities"))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                SyncLine()
            }
        }
        .onChange(of: editingName) { _, on in if !on { saveName() } }
    }
}

/// The Chili card, small: a thumbnail of the card, its name, and Apple's Add to Apple Wallet (or In Wallet).
struct WalletRow: View {
    @EnvironmentObject var session: Session
    @ObservedObject private var card = WalletCard.shared
    @ObservedObject private var types = ArchetypeStore.shared
    @State private var added = false
    var body: some View {
        HStack(spacing: 16) {
            Group {
                if let a = types.current {
                    CardThumb(a: a, width: 28)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Ember.yes)
                }
            }
            .frame(width: 28, height: 39)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Chili card").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(types.current?.title ?? String(localized: "Your eating type")).font(.system(.subheadline)).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading).words()
            if added || card.inWallet {
                Label("In Wallet", systemImage: "checkmark.circle.fill").font(.system(.subheadline, weight: .semibold)).foregroundStyle(Ember.ink2)
            } else if let pass = card.pass {
                // Apple's own button, as Apple asks.
                AddPassToWalletButton([pass]) { ok in
                    if ok { withAnimation(Weight.fade) { added = true }; card.added() }
                }
                .addPassToWalletButtonStyle(.black)
                .frame(width: 120, height: 38)
            }
        }
        .padding(.vertical, 12)
        .onChange(of: card.pass?.serialNumber) { added = false }
        .task { await types.load() }
    }
}

/// Sign out and Delete account. Each question is attached to its own button on this page, so it opens from
/// that button and goes with it: attached to the Profile list underneath, it was left floating over that
/// list after going back.
struct AccountPage: View {
    @EnvironmentObject var session: Session
    @Binding var deleting: Bool
    var close: () -> Void
    @State private var confirmSignOut = false
    @State private var confirmEverywhere = false
    @State private var endingOthers = false
    @State private var confirmDelete = false
    var body: some View {
        SettingsPage(String(localized: "Account")) {
            Section {
                Button("Sign out") { confirmSignOut = true }
                    .disabled(deleting)
                    .confirmationDialog(Store.shared.unsent ? "Sign out? Some changes aren't backed up yet. They stay on this phone and go up when you sign in here again."
                                        : "Sign out? Your visits are backed up and come back when you sign in.", isPresented: $confirmSignOut, titleVisibility: .visible) {
                        Button("Sign out", role: .destructive) { session.signOut(); close() }
                    }
            }
            Section {
                Button { confirmEverywhere = true } label: {
                    HStack {
                        Text("Sign out of all other devices")
                        if endingOthers { Spacer(); ProgressView() }
                    }
                }
                .disabled(deleting || endingOthers)
                .confirmationDialog("Every phone and tablet signed in to your Chili is signed out, except this one.", isPresented: $confirmEverywhere, titleVisibility: .visible) {
                    Button("Sign out the others", role: .destructive) {
                        endingOthers = true
                        Task {
                            if await session.signOutEverywhere() { Store.shared.banner = String(localized: "Every other device is signed out.") }
                            endingOthers = false
                        }
                    }
                }
            } footer: { Text("For a lost or stolen phone, or one you've given away.") }
            Section {
                Button(role: .destructive) { confirmDelete = true } label: {
                    Text("Delete account").fontWeight(.bold).foregroundStyle(Color.red)
                }
                .disabled(deleting)
                .confirmationDialog("Delete your account for good? Your visits, lists, friends and photos will be gone.", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete everything", role: .destructive) {
                        deleting = true
                        Task {
                            if await session.deleteAccount() { PhotoIndex.wipe(); close() }
                            deleting = false
                        }
                    }
                }
            } footer: {
                Text("Deleting removes your account, visits, lists and friends from our servers and this phone. It can't be undone.")
            }
        }
        // Leaving the page closes any question still open, so nothing is left behind.
        .onDisappear { confirmSignOut = false; confirmEverywhere = false; confirmDelete = false }
    }
}

/// The rounded-square icon on each Profile row.
struct SettingsIcon: View {
    let name: String
    init(_ name: String) { self.name = name }
    var body: some View {
        IconTile(icon: name, side: 30, glyph: 14)
    }
}

/// One pushed Profile page: a grouped list on the app's own background.
struct SettingsPage<Content: View>: View {
    let title: String
    /// A picture above the cards, with no card of its own (the film on the Chili Pro page).
    let lead: AnyView?
    @ViewBuilder var content: () -> Content
    init(_ title: String, lead: AnyView? = nil, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.lead = lead; self.content = content }
    var body: some View {
        // The very cards of the You sheet these open from: the title at 20, rows on one card with hairlines, the footer
        // under it, and room between groups so a footer never runs into the next title.
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                if let lead { lead }
                ForEach(sections: content()) { s in
                    VStack(alignment: .leading, spacing: 12) {
                        s.header.typo(.group).foregroundStyle(Ember.ink).textCase(nil)
                            .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                        VStack(spacing: 0) {
                            ForEach(subviews: s.content) { row in
                                row.frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                                    .lineBelow(row.id != s.content.last?.id)
                            }
                        }
                        .padding(.horizontal, 16).padding(.vertical, 4)
                        .clipShape(Corner.shape(Corner.card))
                        .plate(Corner.shape(Corner.card))
                        s.footer.font(.system(.footnote)).foregroundStyle(Ember.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .buttonStyle(SettingsRowStyle())
            .labelStyle(SettingsLabelStyle())
            .toggleStyle(SettingsToggleStyle())
            .padding(.horizontal, Theme.margin).padding(.top, 12).padding(.bottom, 48)
            .readableColumn()
        }
        .background(Theme.ground)
        .foregroundStyle(Theme.ink)
        .tint(Theme.ink)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .scrollDismissesKeyboard(.immediately)   // a row under the keyboard is a scroll away
        .solidTopEdge()
    }
}

private extension EnvironmentValues {
    /// The row has already left room above and below its words.
    @Entry var rowHasRoom = false
}

/// A settings row you can tap: all of its width, not just the words. It leaves the room above and below whatever is in it, so
/// a second line or larger text never touches the hairline or the card's edge.
private struct SettingsRowStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.body, weight: .semibold)).foregroundStyle(enabled ? Ember.ink : Ember.ink2)
            .multilineTextAlignment(.leading)
            .environment(\.rowHasRoom, true)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
            .contentShape(Rectangle())
            .background(Ember.press.opacity(configuration.isPressed ? 1 : 0).padding(.horizontal, -16))   // design-ok: the press fills the card, whose padding is 16
            .weightedPress(configuration.isPressed, feel: PressFeel.row, shrink: false, darken: false)
    }
}

/// The filled icon and the words, lined up as on the You sheet.
private struct SettingsLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { Row(configuration: configuration) }
    private struct Row: View {
        let configuration: LabelStyleConfiguration
        @Environment(\.rowHasRoom) private var hasRoom
        var body: some View {
        HStack(spacing: 16) {
            configuration.icon.symbolVariant(.fill).scaledFont(17, .semibold, cap: 1.35).foregroundStyle(Ember.ink).frame(width: 28)
                .accessibilityHidden(true)
            configuration.title.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true).words()
        }
        .padding(.vertical, hasRoom ? 0 : 12)
        }
    }
}

/// iOS's own switch, with the same room around its words as every other row.
private struct SettingsToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { configuration.label.fixedSize(horizontal: false, vertical: true).padding(.vertical, 12) }
            .toggleStyle(.switch)
    }
}

struct PrivacyPage: View {
    @EnvironmentObject var store: Store
    @ObservedObject private var chats = Chats.shared
    @EnvironmentObject var session: Session
    @State fileprivate var goingPublic = false
    var body: some View {
        SettingsPage(String(localized: "Privacy")) {
            if let me = session.user {
                let visits = me.shareVisits
                if me.follows == true {
                    Section {
                        kind("public", String(localized: "Public account"), AccountWords.isPublic)
                        kind("private", String(localized: "Private account"), AccountWords.isPrivate)
                    } header: { Text("Your account") } footer: {
                        Text(me.account == nil ? String(localized: "You haven't picked one, so only friends see your visits.") : AccountWords.closer)
                    }
                    .sensoryFeedback(.selection, trigger: me.account)
                    .alert("Make your account public?", isPresented: $goingPublic) {
                        Button("Go public") { Task { await session.update(account: "public"); await store.pullFriends() } }
                        Button("Not now", role: .cancel) {}
                    } message: { Text((String(localized: "Anyone on Chili can see all your visits, with photos, verdicts and notes. \"Just me\" visits, what you paid and who you were with stay hidden.") + " " + store.waitingLine).trimmingCharacters(in: .whitespaces)) }
                } else {
                Section {
                    account(true, String(localized: "Public account"), visits
                            ? String(localized: "Friends see the photos and videos on your visits, and can open your friends list.")
                            : String(localized: "Friends can open your friends list."))
                    account(false, String(localized: "Private account"), visits
                            ? String(localized: "Friends still see where you went and how many friends you have. No photos, and your friends list stays closed.")
                            : String(localized: "Friends only see how many friends you have. Your friends list stays closed."))
                } header: { Text("Your account") } footer: {
                    if me.isPublic != me.photosShown {
                        Text(me.photosShown ? "Right now friends see your photos, but can't open your friends list. Pick one to set both."
                                            : "Right now friends can open your friends list, but don't see your photos. Pick one to set both.")
                    } else {
                        Text("Either way, people only see your visits once you're friends.")
                    }
                }
                    .sensoryFeedback(.selection, trigger: me.isPublic)
                }
                Section {
                    Toggle(me.follows == true ? "Let people see my visits" : "Let friends see my visits", isOn: Binding(
                        get: { session.user?.shareVisits ?? true },
                        set: { v in Task { await session.update(shareVisits: v) } }))
                        .tint(Ember.ember)
                } header: { Text("Your visits") } footer: {
                    Text((me.follows == true ? String(localized: "When it's off, nobody can see where you've been, friends included.") : String(localized: "When it's off, friends can't see where you've been."))
                         + " " + String(localized: "Everyone on a shared visit sees all of it: photos, what you ordered, ratings, notes and the bill."))
                }
                if session.user?.shareVisits ?? true {
                    Section {
                        Toggle("Friends see who you went with", isOn: Binding(
                            get: { session.user?.shareCompany ?? false },
                            set: { v in Task { await session.update(shareCompany: v) } }))
                        Toggle("Friends see what you paid", isOn: Binding(
                            get: { session.user?.shareSpend ?? false },
                            set: { v in Task { await session.update(shareSpend: v) } }))
                    } header: { Text("On your visits") } footer: {
                        Text(me.follows == true ? "These are for friends only, people you follow back. They're off unless you turn them on." : "Friends always see your verdict, what it was, what you ordered and your note. These add more, and they're off unless you turn them on.")
                    }
                    .tint(Ember.ember)
                    if session.user?.asksMatches == true {
                    Section {
                        Toggle("Tell friends when you both want to try a place", isOn: Binding(
                            get: { session.user?.tellMatches ?? false },
                            set: { v in Task { await session.update(tellMatches: v); await Social.shared.refresh() } }))
                            .tint(Ember.ember)
                    } header: { Text("Your lists") } footer: {
                        Text(TellMatchesQuestion.detail + " " + String(localized: "When it's off, friends only hear about places on a list you've shared."))
                    }
                    }
                    Section {
                        Toggle("Show me on friends' leaderboards", isOn: Binding(
                            get: { session.user?.leaderboards ?? true },
                            set: { v in Task { await session.update(leaderboards: v) } }))
                            .tint(Ember.ember)
                            .sensoryFeedback(.selection, trigger: session.user?.leaderboards)
                    } header: { Text("Sharing") } footer: {
                        Text("Friends see how many new spots, cities and best-of list spots you've logged. Never which ones. You still see the board either way.")
                    }
                }
                if Chats.isOn {
                    Section {
                        Toggle("Show when I've read a message", isOn: Binding(get: { chats.receipts }, set: { on in Task { await chats.setReceipts(on) } }))
                            .tint(Ember.ember)
                    } header: { Text("Chats") } footer: { Text("When it's off, you can't see when others have read yours either.") }
                }
                // The page is closed to everyone while the account is private or nobody may see your visits, whatever was picked here.
                let closed: String? = me.account == "private" ? String(localized: "It's off while your account is private.")
                    : !me.shareVisits ? String(localized: "It's off while nobody can see your visits.") : nil
                Section {
                    Toggle("Public best-spots page", isOn: Binding(
                        get: { closed == nil && session.user?.publicList == true },
                        set: { v in Task { await session.update(publicList: v) } }))
                        .tint(Ember.ember)
                        .disabled(closed != nil)
                    if closed == nil, session.user?.publicList == true, let s = session.user?.publicListUrl, let url = URL(string: s) {
                        ShareLink(item: url, message: Text("My best spots, on Chili")) {
                            Label("Share my best spots", systemImage: "square.and.arrow.up")
                        }
                        // A link that lives in your Instagram or TikTok bio: every visitor sees your spots and the app.
                        Button { UIPasteboard.general.url = url; Store.shared.banner = String(localized: "Link copied. Paste it in your bio.") } label: {
                            Label("Copy link for your bio", systemImage: "link")
                        }
                    }
                } header: { Text("Your best spots, public") } footer: { if let closed { Text(closed) } else { Text("Anyone with the link sees your top 10 spots: names and areas only. Never dates, notes or who you were with.") } }
                if PhoneCheck.available {
                    Section { PhoneFindRow() } footer: { Text("Friends who have your number in their contacts can find you on Chili.") }
                }
            }
            #if !APPCLIP
            if session.user != nil { AskConsentRow() }
            #endif
            Section {
                Label(session.user?.shareVisits != false && session.user?.account == "public" ? "Your photos are backed up to your account. Anyone on Chili can see them on your visits, without where or when they were taken."
                      : session.user?.shareVisits != false && session.user?.account == "private" ? "Your photos are backed up to your account. Your followers can see them on your visits."
                      : session.user?.photosShown == true && session.user?.shareVisits != false
                      ? "Your photos are backed up to your account. Friends can see them on your visits."
                      : "Your photos are backed up to your account. Only you, and friends on a shared visit with you, can see them.", systemImage: "lock.fill")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink)
                Label("We store your photos and videos securely, never sell them or use them for ads, and you can delete them at any time.", systemImage: "checkmark.shield.fill")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink)
                Label("Walk-past nudges watch your location on your phone. It never leaves it.", systemImage: "location.fill")
                    .font(.system(.subheadline)).foregroundStyle(Ember.ink)
            } header: { Text("Good to know") }
            if !store.blocked.isEmpty {
                Section { NavigationLink { BlockedView() } label: {
                    HStack(spacing: 16) { Label("Blocked people (\(store.blocked.count))", systemImage: "person.slash"); Spacer(minLength: 0); EmberChevron() }
                } }
            }
            Section {
                Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) { Label("Privacy policy", systemImage: "hand.raised") }
                Link(destination: AppConfig.apiBase.appendingPathComponent("terms")) { Label("Terms", systemImage: "doc.text") }
            }
        }
    }
}

extension PrivacyPage {
    /// Public or private. Going private happens at once; going public says first what opens up.
    fileprivate func kind(_ value: String, _ title: String, _ detail: String) -> some View {
        choice(value == "public" ? "globe" : "lock.fill", title, detail, on: session.user?.account == value) {
            if value == "public" { goingPublic = true } else { Task { await session.update(account: value) } }
        }
        .accessibilityIdentifier("account.\(value)")
    }

    /// One of the two kinds of account: its name, what friends get, and a tick on yours.
    fileprivate func account(_ open: Bool, _ title: String, _ detail: String) -> some View {
        // Photos and the list set apart in an older version: neither choice is true yet, so neither is ticked.
        let on = session.user.map { $0.isPublic == open && $0.photosShown == open } ?? false
        return choice(open ? "person.2.fill" : "lock.fill", title, detail, on: on) { Task { await session.update(publicProfile: open) } }
    }

    private func choice(_ icon: String, _ title: String, _ detail: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button { if !on { pick() } } label: {
            HStack(spacing: 16) {
                Image(systemName: icon).scaledFont(16, .semibold, cap: 1.35)
                    .foregroundStyle(Ember.ink).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ember).opacity(on ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 12).contentShape(Rectangle())
        }
        .buttonStyle(.row)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

struct NotificationsPage: View {
    var body: some View {
        SettingsPage(String(localized: "Notifications")) {
            WalkPastSettings()
            NotificationSettings()
        }
    }
}

struct AppearancePage: View {
    @State private var picking = false
    @AppStorage("appearance") private var appearance = 2
    var body: some View {
        SettingsPage(String(localized: "Appearance")) {
            Section {
                look(0, String(localized: "System"), "circle.lefthalf.filled")
                look(1, String(localized: "Light"), "sun.max.fill")
                look(2, String(localized: "Dark"), "moon.fill")
            }
            #if !APPCLIP
            Section {
                Button { picking = true } label: {
                    HStack(spacing: 16) { Label("Card finish", systemImage: "creditcard"); Spacer(minLength: 0); EmberChevron() }
                }
            }
            Section("App icon") { AppIconPicker() }
            #endif
        }
        #if !APPCLIP
        .sheet(isPresented: $picking) { FinishPicker() }
        #endif
        .sensoryFeedback(.selection, trigger: appearance)
    }

    private func look(_ n: Int, _ name: String, _ icon: String) -> some View {
        Button { appearance = n } label: {
            HStack(spacing: 16) {
                Label(name, systemImage: icon)
                Spacer(minLength: 0)
                Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ember).opacity(appearance == n ? 1 : 0)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(appearance == n ? .isSelected : [])
    }
}

struct DataPage: View {
    @EnvironmentObject var store: Store
    @State private var importing = false
    var body: some View {
        SettingsPage(String(localized: "Your data")) {
            Section {
                // The file is written when you share it, not every time this screen draws.
                DownloadSpotsButton()
            } footer: { Text("Every visit as a spreadsheet (CSV), and everything, lists included, as one file (JSON).") }
            BackupRows()
            Section {
                Button { importing = true } label: { Label("Bring your lists", systemImage: "square.and.arrow.down.on.square") }
            } footer: {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Notes, Google or Apple Maps lists, screenshots, or a CSV.")
                    Text(String(localized: "\(store.spotCount) spots") + ", " + String(localized: "\(store.visits.count) visits") + ". "
                         + String(localized: "Backed up to your account when you're signed in."))
                }
            }
        }
        .sheet(isPresented: $importing) { ImportHistoryView() }
    }
}

struct AboutPage: View {
    /// Closes Settings: a tap in what's new goes to the real thing, behind it.
    var close: () -> Void = {}
    #if !APPCLIP
    @State private var news: NewsShow?
    #endif
    var body: some View {
        SettingsPage(String(localized: "About")) {
            #if !APPCLIP
            if let latest = NewsRelease.latest {
                Section {
                    Button { news = latest } label: { Label("See what's new again", systemImage: "play.circle") }
                        .fullScreenCover(item: $news) { show in
                            NewsOpening(show: show) { picked in
                                news = nil
                                guard let picked else { return }
                                // The film goes first: two covers closing at once can leave one behind.
                                Task {
                                    try? await Task.sleep(for: .seconds(0.5))
                                    close()
                                    picked.open()
                                }
                            }
                        }
                }
            }
            #endif
            Section {
                Link(destination: AppConfig.apiBase.appendingPathComponent("support")) { Label("Help and support", systemImage: "questionmark.circle") }
                Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) { Label("Privacy policy", systemImage: "hand.raised") }
                Link(destination: AppConfig.apiBase.appendingPathComponent("terms")) { Label("Terms", systemImage: "doc.text") }
                Link(destination: AppConfig.apiBase.appendingPathComponent("parents")) { Label("For parents", systemImage: "figure.and.child.holdinghands") }
            }
            Section {
                LabeledContent("Version", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
            } footer: {
                // OpenStreetMap's licence asks for this credit wherever its data shows. The outlines drawn while a trip
                // is made, city counts, neighbourhoods in Dubai, New York and London, opening hours and the "good to know" details come from it. The outlines reach us through
                // Overture Maps, some of them from Esri and geoBoundaries, whose licences ask for their names too.
                Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                    Text("City outlines, city counts, neighbourhoods, opening hours and spot details © OpenStreetMap contributors. City outlines also from Overture Maps, Esri and geoBoundaries.")
                        .font(.system(.footnote)).foregroundStyle(Ember.ink2).multilineTextAlignment(.leading)
                }
                .buttonStyle(.plain)   // small print, not a row
            }
        }
    }
}

struct BlockedView: View {
    @EnvironmentObject var store: Store
    var body: some View {
        List {
            ForEach(store.blocked) { f in
                HStack {
                    Avatar(friend: f, size: 32)
                    Text(f.name)
                    Spacer()
                    Button("Unblock") { Task { await store.unblock(f) } }.foregroundStyle(Ember.link)
                }
                .listRowBackground(emberRow)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .overlay {
            if store.blocked.isEmpty { Text("You haven't blocked anyone.").font(Typo.secondary).foregroundStyle(Ember.ink2).padding(.horizontal, Theme.margin) }
        }
        .navigationTitle("Blocked")
    }
}

/// Apple first (required when offering other sign-ins), Google when configured.
struct SignInButtons: View {
    /// They've said they already have an account.
    var returning = false
    @EnvironmentObject var session: Session
    @Environment(\.colorScheme) private var scheme
    #if !APPCLIP
    /// Watched, because Apple's answer can come while this is on screen.
    @AppStorage(AgeBand.key) private var band = ""
    #endif
    var body: some View {
        #if !APPCLIP
        // An account is for 16 and over. Known when their Apple Account shares it; everyone is told below the buttons.
        if AgeBand.stopsNewAccount(returning: returning) { tooYoung.id(band) }
        else {
            // The server found no account. The buttons stay: theirs may be with the other one, Apple or Google.
            if session.tooYoung { tooYoung.padding(.bottom, 8) }
            // Everybody new, once. Not somebody who says they already have an account.
            buttons.asksAge(!returning && session.user == nil, everyone: true)
        }
        #else
        buttons
        #endif
    }
    private var tooYoung: some View {
        Text("Accounts are for people aged 16 and over. What you log stays on this phone.")
            .font(Typo.body).foregroundStyle(Ember.ink2).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Said before anyone signs in, with the terms one tap away.
    private var agreement: AttributedString {
        let s = String(localized: "By continuing, you say you're 16 or older and agree to the [Terms](\(AppConfig.apiBase.appendingPathComponent("terms").absoluteString)).")
        return (try? AttributedString(markdown: s)) ?? AttributedString(s)
    }
    private var buttons: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.continue) { req in
                req.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                Task { await session.handleApple(result) }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            // Apple's button keeps the colour it was first drawn in: a new one when the mode turns.
            .id(scheme)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
            if !AppConfig.googleClientID.isEmpty {
                Button { Task { await session.signInWithGoogle() } } label: {
                    HStack(spacing: 8) {
                        Text("G").font(.system(.title3, weight: .bold)).accessibilityHidden(true)   // design-ok: the size Apple draws its own button in, just above
                        Text("Continue with Google").font(.system(.title3, weight: .medium))   // design-ok: as above
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .emberSurface(RoundedRectangle(cornerRadius: Corner.small, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Corner.small, style: .continuous).strokeBorder(Theme.ink.opacity(0.15)))
                }
                .buttonStyle(.plain)
            }
            Text(agreement).font(.system(.footnote)).foregroundStyle(Ember.ink2).tint(Ember.link).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
            if session.busy { ProgressView().padding(.top, 4) }
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
    }
}

/// Everything you've logged, as one JSON file, written only when you share it.
/// Where your changes are: on this phone, on their way, or saved everywhere. Quiet when there's nothing to say.
struct SyncLine: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @EnvironmentObject var net: Connectivity
    var body: some View {
        let n = store.unsynced
        Group {
            if session.user == nil {
                Label("Saved on this phone only", systemImage: "iphone")
            } else if n > 0 && !net.online {
                Label("Saved on this phone, syncs when you're back online", systemImage: "icloud.slash")
            } else if n > 0 || store.syncing {
                Label("Saved on this phone, syncing", systemImage: "arrow.triangle.2.circlepath")
                    .symbolEffect(.rotate, isActive: store.syncing)
            } else {
                Label("Saved on this phone and synced", systemImage: "checkmark.icloud")
            }
        }
        .scaledFont(13, .medium, cap: 1.8)
        .foregroundStyle(Ember.ink2)
        .animation(Weight.fade, value: n)
        .accessibilityElement(children: .combine)
    }
}

struct ChiliExport: Transferable {
    struct Failed: Error {}
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { _ in
            guard let url = await MainActor.run(body: { Store.shared.exportFile() }) else { throw Failed() }
            return SentTransferredFile(url)
        }
    }
}
