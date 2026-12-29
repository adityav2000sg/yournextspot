import SwiftUI
import PassKit
import AuthenticationServices
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 2
    @State private var name = ""
    @State private var deleting = false
    @State private var copiedName = false
    @State private var copied = false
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
        guard let s = session.user?.signIns, !s.isEmpty else { return nil }
        let names = s.map { ["apple": "Apple", "google": "Google", "email": String(localized: "Email code")][$0] ?? $0.capitalized }
        return ListFormatter.localizedString(byJoining: names)
    }
    private var privacyNote: String? {
        guard session.user != nil else { return nil }
        return (session.user?.shareVisits ?? true) ? String(localized: "Friends see your visits") : String(localized: "Visits hidden from friends")
    }

    /// Get set up stays only while something in it is still to do.
    private var setupIncomplete: Bool {
        !session.signedIn || CalendarWatch.shared.canAsk || setupNote != nil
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
                    EmberSection(title: String(localized: "Make it yours")) {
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
                    EmberSection(title: String(localized: "Your data")) {
                        page("square.and.arrow.up.on.square.fill", String(localized: "Export and sync"), String(localized: "Download your spots, or bring your lists")) { DataPage() }
                        page("info.circle.fill", String(localized: "About Chili"), nil) { AboutPage(close: { dismiss() }) }
                        if session.user?.admin == true {
                            page("chart.bar.fill", "Chili stats", nil) { ChiliStatsView() }
                            page("flag.fill", "Reports", "Reported comments and people, and the backup check") { ModerationAdminView() }
                        }
                        if session.user?.admin == true || GrowthAdminView.demoData {
                            page("chart.line.uptrend.xyaxis", "Growth", "Users, retention, sources and crashes") { GrowthAdminView() }
                        }
                        if session.user != nil || SignInMethodsPage.demoData {
                            page("key.fill", String(localized: "Sign-in methods"), signInsNote) { SignInMethodsPage() }
                        }
                        if session.user != nil {
                            page("person.crop.circle.fill", String(localized: "Account"), String(localized: "Sign out or delete your account")) {
                                AccountPage(deleting: $deleting, close: { dismiss() })
                            }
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
            .navigationTitle("You")
            .presentationBackground(Theme.ground)
            // Sheets keep the look they opened with, and "nil" doesn't reset them, so System is resolved to the
            // phone's actual setting (the screen's trait isn't affected by the app's own override).
            .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark
                                  : (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarLeading) { CloseButton { dismiss() } } }
            .navigationDestination(isPresented: $openGrowth) { GrowthAdminView() }
            .navigationDestination(isPresented: $openSignIns) { SignInMethodsPage() }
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
                        TextField("Your name", text: $name)
                            .typo(.section)
                            .foregroundStyle(Ember.ink)
                            .submitLabel(.done)
                            .focused($editingName)
                            .onSubmit { saveName() }
                        Image(systemName: "pencil").scaledFont(14, .semibold, cap: 1.35).foregroundStyle(Ember.ink3)
                            .onTapGesture { editingName = true }
                            .accessibilityLabel("Edit your name")
                    }
                } else {
                    Text("Not signed in").typo(.section).foregroundStyle(Ember.ink)
                }
                let cities = store.cityCount
                Text("\(store.spotCount) spots across \(String(localized: "\(cities) cities"))").font(.system(.subheadline)).foregroundStyle(Ember.ink2)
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
        HStack(spacing: 14) {
            Group {
                if let a = types.current {
                    CardThumb(a: a)
                } else {
                    RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Ember.yes)
                }
            }
            .frame(width: 38, height: 53)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Chili card").font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                Text(types.current?.title ?? String(localized: "Your eating type")).font(.system(.subheadline)).foregroundStyle(Ember.ink2).lineLimit(1)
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
                    .confirmationDialog("Sign out? Your visits are backed up and come back when you sign in.", isPresented: $confirmSignOut, titleVisibility: .visible) {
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
    @ViewBuilder var content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View {
        // The same build as the You sheet these open from: titled groups, rows on one card each with hairlines,
        // and room between groups so a footer never runs into the next title.
        List { Group { content() }.listRowBackground(Theme.card) }
            .listStyle(.insetGrouped)
            .headerProminence(.increased)
            .listSectionSpacing(28)
            .listRowSeparatorTint(Ember.line)
            .environment(\.defaultMinListRowHeight, 52)
            .scrollContentBackground(.hidden)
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

struct SetupPage: View {
    @State private var sheet: SetupSheet?
    var body: some View {
        SettingsPage(String(localized: "Get set up")) {
            SetupSection(sheet: $sheet)
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .lists: ImportHistoryView()
            case .phone: PhoneVerifyView()
            case .calendar: CalendarInboxView()
            }
        }
    }
}

struct PrivacyPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    var body: some View {
        SettingsPage(String(localized: "Privacy")) {
            if let me = session.user {
                let visits = me.shareVisits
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
                Section {
                    Toggle("Let friends see my visits", isOn: Binding(
                        get: { session.user?.shareVisits ?? true },
                        set: { v in Task { await session.update(shareVisits: v) } }))
                        .tint(Ember.ember)
                } header: { Text("Your visits") } footer: { Text("When it's off, friends can't see where you've been.") }
                if session.user?.shareVisits ?? true {
                    Section {
                        Toggle("Friends see who you went with", isOn: Binding(
                            get: { session.user?.shareCompany ?? false },
                            set: { v in Task { await session.update(shareCompany: v) } }))
                        Toggle("Friends see what you paid", isOn: Binding(
                            get: { session.user?.shareSpend ?? false },
                            set: { v in Task { await session.update(shareSpend: v) } }))
                    } header: { Text("On your visits") } footer: {
                        Text("Friends always see your verdict, what it was, what you ordered and your note. These add more, and they're off unless you turn them on.")
                    }
                    .tint(Ember.ember)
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
                Section {
                    Toggle("Public best-spots page", isOn: Binding(
                        get: { session.user?.publicList ?? false },
                        set: { v in Task { await session.update(publicList: v) } }))
                        .tint(Ember.ember)
                    if session.user?.publicList == true, let s = session.user?.publicListUrl, let url = URL(string: s) {
                        ShareLink(item: url, message: Text("My best spots, on Chili")) {
                            Label("Share my best spots", systemImage: "square.and.arrow.up")
                        }
                        // A link that lives in your Instagram or TikTok bio: every visitor sees your spots and the app.
                        Button { UIPasteboard.general.url = url; Store.shared.banner = String(localized: "Link copied. Paste it in your bio.") } label: {
                            Label("Copy link for your bio", systemImage: "link")
                        }
                    }
                } header: { Text("Your best spots, public") } footer: { Text("Anyone with the link sees your top 10 spots: names and areas only. Never dates, notes or who you were with.") }
                if PhoneCheck.available {
                    Section { PhoneFindRow() } footer: { Text("Friends who have your number in their contacts can find you on Chili.") }
                }
            }
            Section {
                Label(session.user?.photosShown == true
                      ? "Your photos are backed up to your account. Friends can see them on your visits."
                      : "Your photos are backed up to your account and only you can see them.", systemImage: "lock.fill")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
                Label("We store your photos and videos securely, never sell them or use them for ads, and you can delete them at any time.", systemImage: "checkmark.shield.fill")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
                Label("Walk-past nudges watch your location on your phone. It never leaves it.", systemImage: "location.fill")
                    .font(Typo.secondary).foregroundStyle(Ember.ink2)
            } header: { Text("Good to know") }
            if !store.blocked.isEmpty {
                Section { NavigationLink("Blocked people (\(store.blocked.count))") { BlockedView() } }
            }
            Section {
                Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) { Label("Privacy policy", systemImage: "hand.raised") }
            }
        }
    }
}

extension PrivacyPage {
    /// One of the two kinds of account: its name, what friends get, and a tick on yours.
    fileprivate func account(_ open: Bool, _ title: String, _ detail: String) -> some View {
        // Photos and the list set apart in an older version: neither choice is true yet, so neither is ticked.
        let on = session.user.map { $0.isPublic == open && $0.photosShown == open } ?? false
        return Button { if !on { Task { await session.update(publicProfile: open) } } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: open ? "person.2.fill" : "lock.fill").scaledFont(15, .semibold, cap: 1.35)
                    .foregroundStyle(on ? Ember.ember : Ember.ink2).frame(width: 24)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(.body, weight: .semibold)).foregroundStyle(Ember.ink)
                    Text(detail).font(.system(.subheadline)).foregroundStyle(Ember.ink2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "checkmark").scaledFont(15, .bold, cap: 1.35).foregroundStyle(Ember.ember).opacity(on ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.vertical, 4).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            Picker("Appearance", selection: $appearance) {
                Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            #if !APPCLIP
            Section { Button("Card finish") { picking = true } }
                .sheet(isPresented: $picking) { FinishPicker() }
            Section("App icon") { AppIconPicker() }
            #endif
        }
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
            } footer: { Text("Notes, Google or Apple Maps lists, screenshots, or a CSV.") }
            Section {
                Text(String(localized: "\(store.spotCount) spots") + ", " + String(localized: "\(store.visits.count) visits"))
                    .foregroundStyle(Ember.ink2)
            } footer: { Text("Backed up to your account when you're signed in.") }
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
            }
            Section {
                LabeledContent("Version", value: "\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") (\(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""))")
            } footer: {
                // OpenStreetMap's licence asks for this credit wherever its data shows. City counts, opening hours
                // and the "good to know" details come from it.
                Link(destination: URL(string: "https://www.openstreetmap.org/copyright")!) {
                    Text("City counts, opening hours and spot details © OpenStreetMap contributors.")
                }
                .font(Typo.caption).foregroundStyle(Ember.ink2)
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
                    Button("Unblock") { Task { await store.unblock(f) } }.foregroundStyle(Theme.primaryText)
                }
                .listRowBackground(emberRow)
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.ground)
        .navigationTitle("Blocked")
    }
}

/// Apple first (required when offering other sign-ins), Google when configured.
struct SignInButtons: View {
    @EnvironmentObject var session: Session
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 12) {
            SignInWithAppleButton(.continue) { req in
                req.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                Task { await session.handleApple(result) }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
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
