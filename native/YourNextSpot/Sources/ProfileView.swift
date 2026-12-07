import SwiftUI
import AuthenticationServices
import UniformTypeIdentifiers

struct ProfileView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var session: Session
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = 2
    @State private var name = ""
    @State private var confirmDelete = false
    @State private var confirmSignOut = false
    @State private var deleting = false
    @State private var copied = false
    @State private var setupSheet: SetupSheet?
    @FocusState private var editingName: Bool

    private func saveName() {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, n != session.user?.displayName else { return }
        Task { await session.update(displayName: n) }
    }

    private var initial: String { String((session.user?.displayName ?? "").prefix(1)).uppercased() }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ProfilePhotoButton(size: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            if session.user != nil {
                                HStack(spacing: 6) {
                                    TextField("Your name", text: $name)
                                        .font(Typo.title)
                                        .submitLabel(.done)
                                        .focused($editingName)
                                        .onSubmit { saveName() }
                                    Image(systemName: "pencil").font(.system(size: 14, weight: .semibold)).foregroundStyle(.secondary)
                                        .onTapGesture { editingName = true }
                                }
                            } else {
                                Text("Not signed in").font(Typo.title)
                            }
                            let cities = store.cities.filter { !$0.id.isEmpty && store.spots(in: $0) > 0 }.count
                            Text("\(store.spotCount) spots across \(cities) \(cities == 1 ? "city" : "cities")").font(Typo.secondary).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                    .onChange(of: editingName) { _, on in if !on { saveName() } }
                } footer: {
                    if session.user != nil { Text("Tap your photo or name to change them. Friends see both.") }
                }

                if session.user == nil && !AppConfig.demo {
                    Section {
                        SignInButtons()
                    } header: { Text("Back up and add friends") } footer: {
                        Text("Everything you've logged so far comes with you, photos included.")
                    }
                }

                SetupSection(sheet: $setupSheet)

                Section("Privacy") {
                    if session.user != nil {
                        Toggle("Let friends see my visits", isOn: Binding(
                            get: { session.user?.shareVisits ?? true },
                            set: { v in Task { await session.update(shareVisits: v) } }))
                            .tint(Theme.primary)
                        PhoneFindRow()
                    }
                    Label("Your photos are backed up to your account and only you can see them.", systemImage: "lock.fill")
                        .font(Typo.secondary).foregroundStyle(.secondary)
                    CalendarFindsRow()
                    if !store.blocked.isEmpty {
                        NavigationLink("Blocked people (\(store.blocked.count))") { BlockedView() }
                    }
                }

                WalkPastSettings()
                NotificationSettings()

                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag(0); Text("Light").tag(1); Text("Dark").tag(2)
                    }
                    .pickerStyle(.segmented)
                    .tint(nil)
                }

                WalletCardSection()

                if let code = session.user?.inviteCode {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Your friend code").font(Typo.secondary).foregroundStyle(.secondary)
                                Text(code).font(Typo.display(26))
                            }
                            Spacer()
                            Button { UIPasteboard.general.string = code; copied = true } label: {
                                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                            }
                            .buttonStyle(.bordered).tint(Theme.ink)
                        }
                    } footer: { Text("Say it or text it: friends type it in Friends › Add code. It's different from a Showdown game code.") }
                }

                Section {
                    if session.user?.inviteUrl != nil {
                        InviteShareLink { Label("Bring a friend", systemImage: "person.badge.plus") }
                    }
                    // The file is written when you share it, not every time this screen draws.
                    ShareLink(item: ChiliExport(), preview: SharePreview("Chili export")) { Label("Export everything", systemImage: "square.and.arrow.up.on.square") }
                    Link(destination: AppConfig.apiBase.appendingPathComponent("support")) { Label("Help and support", systemImage: "questionmark.circle") }
                    Link(destination: AppConfig.apiBase.appendingPathComponent("privacy")) { Label("Privacy policy", systemImage: "hand.raised") }
                }

                if session.user != nil {
                    Section {
                        Button("Sign out") { confirmSignOut = true }
                        Button("Delete account", role: .destructive) { confirmDelete = true }
                    } footer: {
                        Text("Deleting removes your account, visits, lists and friends from our servers and this phone. It can't be undone.")
                    }
                }

                Section {
                    Text("Chili \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")")
                        .font(Typo.caption).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.ground)
            // Everything reads in plain ink (white in dark mode); only Delete account is red, so it stands out.
            .foregroundStyle(Theme.ink)
            .tint(Theme.ink)
            .navigationTitle("You")
            // Sheets keep the look they opened with, and "nil" doesn't reset them, so System is resolved to the
            // phone's actual setting (the screen's trait isn't affected by the app's own override).
            .preferredColorScheme(appearance == 1 ? .light : appearance == 2 ? .dark
                                  : (UIScreen.main.traitCollection.userInterfaceStyle == .dark ? .dark : .light))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { name = session.user?.displayName ?? "" }
            .onChange(of: session.user?.displayName) { _, n in name = n ?? "" }
            .disabled(deleting)
            .sheet(item: $setupSheet) { which in
                switch which {
                case .lists: ImportHistoryView()
                case .phone: PhoneVerifyView()
                case .calendar: CalendarFindsView()
                }
            }
            // Shown here too: an error raised while Profile is open would otherwise sit hidden under this sheet.
            .alert("Something went wrong", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(session.error ?? "") }
            .confirmationDialog("Sign out? Your visits are backed up and come back when you sign in.", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out", role: .destructive) { session.signOut(); dismiss() }
            }
            .confirmationDialog("Delete your account for good? Your visits, lists, friends and photos will be gone.", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete everything", role: .destructive) {
                    deleting = true
                    Task {
                        if await session.deleteAccount() { PhotoIndex.wipe(); dismiss() }
                        deleting = false
                    }
                }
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
        VStack(spacing: 10) {
            SignInWithAppleButton(.continue) { req in
                req.requestedScopes = [.fullName, .email]
            } onCompletion: { result in
                Task { await session.handleApple(result) }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .frame(height: 52)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if !AppConfig.googleClientID.isEmpty {
                Button { Task { await session.signInWithGoogle() } } label: {
                    HStack(spacing: 8) {
                        Text("G").font(.system(size: 19, weight: .bold))
                        Text("Continue with Google").font(.system(size: 19, weight: .medium))
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.ink.opacity(0.15)))
                }
                .buttonStyle(.plain)
            }
            if session.busy { ProgressView().padding(.top, 4) }
        }
        .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
    }
}

/// Everything you've logged, as one JSON file, written only when you share it.
struct ChiliExport: Transferable {
    struct Failed: Error {}
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { _ in
            guard let url = await MainActor.run(body: { Store.shared.exportFile() }) else { throw Failed() }
            return SentTransferredFile(url)
        }
    }
}
